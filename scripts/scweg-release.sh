#!/usr/bin/env zsh
# FORK(seven): scweg-release.sh builds, notarizes and packages a Big Louie Browser release.
#
# Usage: scripts/scweg-release.sh [--skip-tests]
#
# Before building it runs the unit-test classes listed in scripts/scweg-release/test-classes.txt,
# the tests of what the fork changes, since Actions is off here. --skip-tests is for an emergency.
#
# It publishes nothing and pushes nothing. Everything lands in build/release/<tag>/:
#
#   Big-Louie-Browser-<version>.dmg   notarized and stapled, holding the app, LICENSE.md and
#                                     ABOUT-BIG-LOUIE.txt
#   appcast.xml                       the Sparkle feed, signed with the `scweg` key
#   release-notes.md                  the GitHub release text
#
# and the last thing it prints is the `gh release create` command that publishes them.
#
# Versions. Sparkle needs a CFBundleVersion that only ever goes up, including for two releases
# built on the same upstream version, so each release appends a fork revision to upstream's
# numbers (macOS/Configuration/Version.xcconfig and BuildNumber.xcconfig):
#
#   CFBundleVersion             <upstream build>.<revision>       890.1
#   CFBundleShortVersionString  <upstream marketing>.<revision>   1.219.0.1
#   tag and title               v1.219.0.1, "Big Louie Browser 1.219.0.1"
#
# The revision is one more than the highest published tag for that upstream version, so it
# starts at 1 after every rebase. Both numbers reach the build as xcodebuild overrides; nothing
# is committed.
#
# Requires: Xcode, the "Developer ID Application" certificate and the "Scweg Developer ID"
# provisioning profile, the notarytool keychain profile, the Sparkle EdDSA key in the keychain
# under the account `scweg`, and python3 with dmgbuild. Preflight checks each one.

set -euo pipefail

REPO="sevmorris/big-louie-browser"
WORK_BRANCH="seven"
APP_NAME="Big Louie Browser"
BUNDLE_ID="com.sevmorris.scwegbrowser"
TEAM_ID="T9RLNAXPWU"
IDENTITY="Developer ID Application: Seven Morris (${TEAM_ID})"
PROFILE_NAME="Scweg Developer ID"
SPARKLE_ACCOUNT="scweg"
# The keychain profile every sibling release script uses. A profile can't be exported, so a new
# Mac needs: xcrun notarytool store-credentials notarytool --apple-id <email> --team-id T9RLNAXPWU
NOTARY_PROFILE="${NOTARY_PROFILE:-notarytool}"

SKIP_TESTS=0
if [[ $# -eq 1 && "$1" == "--skip-tests" ]]; then
    SKIP_TESTS=1
elif [[ $# -ne 0 ]]; then
    echo "Usage: $0 [--skip-tests]"
    echo "  Tests what the fork changes, then builds, notarizes and packages the next Big Louie Browser"
    echo "  release into build/release/<tag>/. Publishes nothing: it ends by printing the gh release"
    echo "  create command. --skip-tests is for an emergency only."
    exit 1
fi

ROOT="${0:A:h:h}"
MACOS_DIR="$ROOT/macOS"
PROJECT="$MACOS_DIR/DuckDuckGo-macOS.xcodeproj"
SCHEME="macOS Browser"
ASSETS="$ROOT/scripts/scweg-release"
LICENSE_FILE="$ROOT/LICENSE.md"
ABOUT_FILE="$ASSETS/ABOUT-BIG-LOUIE.txt"
DMG_SETTINGS="$ASSETS/dmg-settings.py"
# The unit-test classes run before every release: the tests of what the fork changes.
TEST_CLASSES_FILE="$ASSETS/test-classes.txt"
# Kept between releases, like DERIVED_DATA, so the test build is incremental after the first.
TEST_DERIVED_DATA="$ROOT/build/release/DerivedData-tests"
SPARKLE_XCCONFIG="$MACOS_DIR/Configuration/App/Sparkle.xcconfig"
# Kept between releases so Swift packages aren't fetched from scratch each time. The archive
# step cleans the build products first, so every release is still a clean build.
DERIVED_DATA="$ROOT/build/release/DerivedData"
SPARKLE_BIN="$DERIVED_DATA/SourcePackages/artifacts/sparkle/Sparkle/bin"

# Set once the release is complete. Until then the EXIT trap deletes the DMG and appcast from
# the output folder, so a failed run never leaves something that looks ready to upload.
SUCCEEDED=0

# ── Helpers ───────────────────────────────────────────────────────────────────
step()  { echo "\n▶ $*"; }
ok()    { echo "  ✓ $*"; }
fail()  { echo "\n  ✗ $*" >&2; exit 1; }
warn()  { echo "  ! $*" >&2; }

cleanup() {
    if [[ -n "${MOUNT:-}" && -d "${MOUNT:-}" ]]; then
        hdiutil detach "$MOUNT" -quiet 2>/dev/null || hdiutil detach "$MOUNT" -force -quiet 2>/dev/null || true
        rmdir "$MOUNT" 2>/dev/null || true
    fi
    if (( ! ${SUCCEEDED:-0} )) && [[ -n "${OUT:-}" ]]; then
        rm -f -- "${OUT}/${DMG_NAME:-none}" "${OUT}/appcast.xml" "${OUT}/release-notes.md" 2>/dev/null || true
    fi
}
# A zsh EXIT trap doesn't fire on a signal, so INT and TERM exit and let it run. POSIX_TRAPS
# keeps the EXIT trap in force inside functions; zsh reads it when the trap is set.
trap 'exit 130' INT
trap 'exit 143' TERM
setopt POSIX_TRAPS
trap cleanup EXIT

# True when this user's console session is locked (notarytool's keychain locks with it).
screen_locked() {
    local plist i uid
    plist=$(ioreg -n Root -d1 -a 2>/dev/null) || return 1
    for i in 0 1 2 3 4 5 6 7; do
        uid=$(plutil -extract "IOConsoleUsers.$i.kCGSSessionUserIDKey" raw -o - - <<<"$plist" 2>/dev/null) || return 1
        [[ "$uid" == "$(id -u)" ]] || continue
        [[ "$(plutil -extract "IOConsoleUsers.$i.CGSSessionScreenIsLocked" raw -o - - <<<"$plist" 2>/dev/null)" == true ]]
        return
    done
    return 1
}

# Submits a file for notarization and waits. notarytool can exit 0 for a rejected submission,
# so the verdict is read from its output, and on a rejection Apple's log is printed.
notarize() {
    local file="$1" log="$2" id
    xcrun notarytool submit "$file" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1 | tee "$log" \
        || fail "notarytool could not submit $(basename "$file")"
    if ! grep -q "status: Accepted" "$log"; then
        id=$(grep -m1 -E '^ *id: ' "$log" | awk '{print $2}' || true)
        if [[ -n "$id" ]]; then
            xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2 || true
        fi
        fail "Apple did not accept $(basename "$file") for notarization (see above)"
    fi
}

plist_value() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || true; }

# ── Preflight ─────────────────────────────────────────────────────────────────
step "Preflight checks"
for cmd in xcodebuild xcrun codesign git python3 ditto hdiutil security curl spctl; do
    command -v $cmd &>/dev/null || fail "'$cmd' not found in PATH"
done
python3 -c "import dmgbuild" 2>/dev/null \
    || fail "python3 module 'dmgbuild' isn't installed: run python3 -m pip install dmgbuild"
# Importing dmgbuild doesn't prove it can run: a Python built against an SDK newer than this
# macOS imports it and then crashes on dmgbuild's first hdiutil call.
python3 -c "import subprocess; subprocess.run(['/usr/bin/true'], check=True)" &>/dev/null \
    || fail "$(command -v python3) can't start a subprocess, so dmgbuild would crash: rebuild that Python against an SDK no newer than this macOS"
ok "Tools present ($(xcodebuild -version 2>/dev/null | sed -n 1p))"

cd "$ROOT"

CURRENT_BRANCH=$(git branch --show-current)
[[ "$CURRENT_BRANCH" == "$WORK_BRANCH" ]] \
    || fail "Releases are built from '$WORK_BRANCH'; HEAD is on '${CURRENT_BRANCH:-a detached HEAD}'"
[[ -z "$(git status --porcelain)" ]] \
    || fail "Working tree isn't clean: commit, stash or move aside what git status lists, then re-run"
RELEASE_SHA=$(git rev-parse HEAD)
ok "Clean tree on $WORK_BRANCH at ${RELEASE_SHA:0:10}"

[[ -f "$LICENSE_FILE" ]] && grep -q "Apache License" "$LICENSE_FILE" \
    || fail "LICENSE.md is missing from the repository root, or isn't DuckDuckGo's Apache 2.0 license"
[[ -f "$ABOUT_FILE" ]] || fail "Missing ${ABOUT_FILE#$ROOT/}"
[[ -f "$DMG_SETTINGS" ]] || fail "Missing ${DMG_SETTINGS#$ROOT/}"
[[ -f "$TEST_CLASSES_FILE" ]] || fail "Missing ${TEST_CLASSES_FILE#$ROOT/}"
ok "LICENSE.md, the DMG's files and the test list present"

security find-identity -v -p codesigning | grep -qF "\"$IDENTITY\"" \
    || fail "No valid '$IDENTITY' certificate in the keychain"
ok "Developer ID certificate present"

# The Release configuration signs with this profile (macOS/Configuration/App/DuckDuckGo.xcconfig).
PROFILE_STATUS=$(python3 - "$PROFILE_NAME" "$TEAM_ID.$BUNDLE_ID" <<'EOF'
import datetime, glob, os, plistlib, subprocess, sys
name, app_id = sys.argv[1], sys.argv[2]
dirs = ["~/Library/Developer/Xcode/UserData/Provisioning Profiles", "~/Library/MobileDevice/Provisioning Profiles"]
found = "missing"
for d in dirs:
    for path in glob.glob(os.path.join(os.path.expanduser(d), "*.provisionprofile")):
        raw = subprocess.run(["security", "cms", "-D", "-i", path], capture_output=True).stdout
        try:
            p = plistlib.loads(raw)
        except Exception:
            continue
        if p.get("Name") != name:
            continue
        if p.get("Entitlements", {}).get("com.apple.application-identifier") != app_id:
            found = "wrong-app"
            continue
        if p["ExpirationDate"] < datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
            found = "expired"
            continue
        print("ok " + p["ExpirationDate"].strftime("%Y-%m-%d"))
        sys.exit()
print(found)
EOF
)
case "$PROFILE_STATUS" in
    ok\ *)      ok "Provisioning profile '$PROFILE_NAME' installed (expires ${PROFILE_STATUS#ok })" ;;
    expired)    fail "Provisioning profile '$PROFILE_NAME' has expired: renew it at developer.apple.com and install it" ;;
    wrong-app)  fail "Provisioning profile '$PROFILE_NAME' isn't for $TEAM_ID.$BUNDLE_ID" ;;
    *)          fail "Provisioning profile '$PROFILE_NAME' isn't installed: download it from developer.apple.com and double-click it" ;;
esac

if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" &>/dev/null; then
    screen_locked && fail "The screen is locked, so notarytool can't read its keychain profile '$NOTARY_PROFILE': unlock the Mac and re-run"
    fail "notarytool profile '$NOTARY_PROFILE' is missing, rejected or unreachable: create it with xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <email> --team-id $TEAM_ID"
fi
ok "notarytool profile '$NOTARY_PROFILE' works"

# Looked up without -w, so the private key itself is never read here.
security find-generic-password -s "https://sparkle-project.org" -a "$SPARKLE_ACCOUNT" &>/dev/null \
    || fail "No Sparkle key for the account '$SPARKLE_ACCOUNT' in the keychain: every installed copy trusts only that key, so restore it from your backup (generate_keys --account $SPARKLE_ACCOUNT -f <file>)"
ok "Sparkle key '$SPARKLE_ACCOUNT' present"

FEED_URL=$(sed -n 's|^SPARKLE_SCWEG_FEED_URL = ||p' "$SPARKLE_XCCONFIG" | sed 's|\$()||')
PUBLIC_EDKEY=$(sed -n 's|^SPARKLE_SCWEG_PUBLIC_EDKEY = ||p' "$SPARKLE_XCCONFIG")
[[ "$FEED_URL" == "https://github.com/$REPO/releases/latest/download/appcast.xml" ]] \
    || fail "Sparkle.xcconfig's feed is '$FEED_URL', not this repository's releases/latest/download/appcast.xml"
[[ -n "$PUBLIC_EDKEY" ]] || fail "Sparkle.xcconfig has no SPARKLE_SCWEG_PUBLIC_EDKEY"

step "Resolving Swift packages"
mkdir -p "$DERIVED_DATA"
xcodebuild -resolvePackageDependencies -project "$PROJECT" -scheme "$SCHEME" \
    -derivedDataPath "$DERIVED_DATA" -skipPackagePluginValidation > "$ROOT/build/release/resolve.log" 2>&1 \
    || { tail -30 "$ROOT/build/release/resolve.log" >&2; fail "Resolving Swift packages failed"; }
[[ -x "$SPARKLE_BIN/generate_appcast" ]] || fail "Sparkle's tools aren't at ${SPARKLE_BIN#$ROOT/}"
ok "Packages resolved; Sparkle tools at ${SPARKLE_BIN#$ROOT/}"

# The keychain key has to be the one the app trusts, or the appcast would be signed with a key
# no installed copy accepts and every update would fail its signature check.
KEYCHAIN_PUBLIC=$("$SPARKLE_BIN/generate_keys" --account "$SPARKLE_ACCOUNT" -p 2>/dev/null) \
    || fail "generate_keys couldn't read the '$SPARKLE_ACCOUNT' key (was a keychain prompt declined?)"
[[ "$KEYCHAIN_PUBLIC" == "$PUBLIC_EDKEY" ]] \
    || fail "The keychain's '$SPARKLE_ACCOUNT' key ($KEYCHAIN_PUBLIC) isn't the one Sparkle.xcconfig trusts ($PUBLIC_EDKEY)"
ok "Sparkle key matches the public key the app ships"

# ── Version ───────────────────────────────────────────────────────────────────
step "Deriving the version"
UPSTREAM_MARKETING=$(sed -n 's|^MARKETING_VERSION = ||p' "$MACOS_DIR/Configuration/Version.xcconfig")
UPSTREAM_BUILD=$(sed -n 's|^CURRENT_PROJECT_VERSION = ||p' "$MACOS_DIR/Configuration/BuildNumber.xcconfig")
[[ "$UPSTREAM_MARKETING" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Unexpected upstream MARKETING_VERSION '$UPSTREAM_MARKETING'"
[[ "$UPSTREAM_BUILD" =~ ^[0-9]+$ ]] || fail "Unexpected upstream CURRENT_PROJECT_VERSION '$UPSTREAM_BUILD'"

# Published tags are the record, so the remote's are read, not just this clone's.
REMOTE_TAGS=$(git ls-remote --tags origin "refs/tags/v${UPSTREAM_MARKETING}.*") \
    || fail "Couldn't read tags from origin ($REPO)"
LOCAL_TAGS=$(git tag --list "v${UPSTREAM_MARKETING}.*")
LAST_REVISION=$(printf '%s\n%s\n' "$REMOTE_TAGS" "$LOCAL_TAGS" \
    | sed -n "s|.*v${UPSTREAM_MARKETING//./\\.}\.\([0-9][0-9]*\)$|\1|p" | sort -n | tail -1)
REVISION=$(( ${LAST_REVISION:-0} + 1 ))
VERSION="${UPSTREAM_MARKETING}.${REVISION}"
BUILD_VERSION="${UPSTREAM_BUILD}.${REVISION}"
TAG="v${VERSION}"
ok "Upstream $UPSTREAM_MARKETING ($UPSTREAM_BUILD), fork revision $REVISION"
ok "Version $VERSION, build $BUILD_VERSION, tag $TAG"

OUT="$ROOT/build/release/$TAG"
WORK="$OUT/work"
DMG_NAME="Big-Louie-Browser-${VERSION}.dmg"
NOTES_FILE="$ROOT/release-notes/${TAG}.md"
DOWNLOAD_PREFIX="https://github.com/$REPO/releases/download/$TAG/"

# The curated notes feed both the GitHub release and the in-app "What's new" list, which reads
# the appcast for an <h3>What's new</h3> heading followed by a list (ReleaseNotesParser).
[[ -f "$NOTES_FILE" ]] || fail "No release notes: write ${NOTES_FILE#$ROOT/} (a line or two, then '- ' bullets for What's new)"
grep -q '^- ' "$NOTES_FILE" || fail "${NOTES_FILE#$ROOT/} has no '- ' bullets for the in-app What's new list"
ok "Release notes: ${NOTES_FILE#$ROOT/}"

rm -rf -- "$OUT"
mkdir -p "$WORK/appcast"

# The appcast keeps the releases before this one, and Sparkle only offers a version higher than
# the installed one, so the new build number must beat every one already in the feed.
FEED_STATUS=$(curl -sSL -o "$WORK/appcast/appcast.xml" -w '%{http_code}' "$FEED_URL") \
    || fail "Couldn't download the current appcast from $FEED_URL"
case "$FEED_STATUS" in
    200)
        HIGHEST_IN_FEED=$(python3 - "$WORK/appcast/appcast.xml" <<'EOF'
import sys, xml.etree.ElementTree as ET
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
versions = []
for item in ET.parse(sys.argv[1]).getroot().iter("item"):
    v = item.findtext(ns + "version") or (item.find("enclosure").get(ns + "version") if item.find("enclosure") is not None else None)
    if v:
        versions.append(v)
print(max(versions, key=lambda v: [int(x) for x in v.split(".")]) if versions else "")
EOF
)
        if [[ -n "$HIGHEST_IN_FEED" ]]; then
            python3 -c "import sys; a,b=sys.argv[1:]; sys.exit(0 if [int(x) for x in a.split('.')] > [int(x) for x in b.split('.')] else 1)" \
                "$BUILD_VERSION" "$HIGHEST_IN_FEED" \
                || fail "Build $BUILD_VERSION isn't higher than $HIGHEST_IN_FEED, already in the published appcast, so Sparkle would never offer it"
        fi
        ok "Published appcast found; its highest build is ${HIGHEST_IN_FEED:-none}"
        ;;
    404)
        rm -f "$WORK/appcast/appcast.xml"
        ok "No published appcast yet: this is the first release"
        ;;
    *)
        fail "Downloading the appcast from $FEED_URL returned HTTP $FEED_STATUS"
        ;;
esac

# gh release create tags the commit on GitHub, so the commit has to be there.
ON_ORIGIN=0
ORIGIN_SHA=$(git ls-remote origin "refs/heads/$WORK_BRANCH" | awk '{print $1}')
if [[ -n "$ORIGIN_SHA" ]] && git cat-file -e "${ORIGIN_SHA}^{commit}" 2>/dev/null \
        && git merge-base --is-ancestor "$RELEASE_SHA" "$ORIGIN_SHA"; then
    ON_ORIGIN=1
    ok "HEAD is on origin/$WORK_BRANCH"
else
    warn "HEAD isn't on origin/$WORK_BRANCH yet: push it before running the gh command printed at the end"
fi

# ── Tests ─────────────────────────────────────────────────────────────────────
# Actions is off in this repository (it carries upstream's workflows), so nothing else runs the
# tests. This runs the tests of what the fork changes, before the long archive and notarization,
# the way upstream's CI does: the CI configuration, with SPM_FORCE_DEBUG, unsigned. (Debug fails
# to link the test host, and CI without SPM_FORCE_DEBUG fails to compile SyncUI's tests.)
# Clean, like the archive: when Xcode builds on old output it can patch the bundled web pages first and
# copy the originals over them after, and testErrorPagesShowNoDuckDuckGoLogo then fails. The compile
# cache survives a clean, so this costs little.
if (( SKIP_TESTS )); then
    step "Tests"
    warn "Skipped (--skip-tests): this release is untested"
else
    step "Testing what the fork changes (clean build)"
    TEST_CLASSES=("${(@f)$(grep -v -E '^[[:space:]]*(#|$)' "$TEST_CLASSES_FILE" | tr -d '[:blank:]')}")
    (( ${#TEST_CLASSES} > 0 )) || fail "No test classes listed in ${TEST_CLASSES_FILE#$ROOT/}"
    TEST_LOG="$WORK/tests.log"
    ONLY_TESTING=()
    for class in "${TEST_CLASSES[@]}"; do
        ONLY_TESTING+=(-only-testing:"Unit Tests/$class")
    done
    if ! SPM_FORCE_DEBUG=1 xcodebuild clean test \
            -project "$PROJECT" \
            -scheme "$SCHEME" \
            -configuration CI \
            -destination 'platform=macOS,arch=arm64' \
            -derivedDataPath "$TEST_DERIVED_DATA" \
            -skipPackagePluginValidation \
            -skipMacroValidation \
            CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=true ONLY_ACTIVE_ARCH=YES \
            "${ONLY_TESTING[@]}" \
            > "$TEST_LOG" 2>&1; then
        grep -E "error:|Test Case .* failed|\*\* (TEST|BUILD) FAILED" "$TEST_LOG" | sort -u | head -30 >&2 || true
        fail "Tests failed: see ${TEST_LOG#$ROOT/}. Nothing was built"
    fi
    # -only-testing runs nothing for a class that doesn't exist, without an error, so check that
    # every listed class ran: upstream renaming or deleting one must not drop it silently.
    MISSING_CLASSES=()
    for class in "${TEST_CLASSES[@]}"; do
        if ! grep -q -E "Test Suite '$class' (passed|failed)" "$TEST_LOG"; then
            MISSING_CLASSES+=("$class")
        fi
    done
    if (( ${#MISSING_CLASSES} )); then
        fail "No tests ran for ${MISSING_CLASSES[*]}: update ${TEST_CLASSES_FILE#$ROOT/}"
    fi
    TEST_SUMMARY=$(grep -E "Executed [0-9]+ tests?" "$TEST_LOG" | tail -1 | sed -E 's/^[[:space:]]*//; s/ in [0-9.]+ \([0-9.]+\) seconds//' || true)
    ok "${#TEST_CLASSES} test classes: ${TEST_SUMMARY:-passed}"
fi

# ── Build ─────────────────────────────────────────────────────────────────────
# An archive, not `xcodebuild build`: a plain build signs in the get-task-allow entitlement,
# which notarization rejects. Exporting the archive for Developer ID re-signs without it.
step "Archiving (clean, Release) — this takes a while"
ARCHIVE="$WORK/$APP_NAME.xcarchive"
xcodebuild clean archive \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$ARCHIVE" \
    -derivedDataPath "$DERIVED_DATA" \
    -skipPackagePluginValidation \
    -skipMacroValidation \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_VERSION" \
    > "$WORK/archive.log" 2>&1 \
    || { grep -E "error:|\*\* ARCHIVE FAILED" "$WORK/archive.log" | head -30 >&2 || true; fail "Archive failed: see ${WORK#$ROOT/}/archive.log"; }
ok "Archived"

step "Exporting for Developer ID"
EXPORT_OPTIONS="$WORK/ExportOptions.plist"
cat > "$EXPORT_OPTIONS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>destination</key>
	<string>export</string>
	<key>method</key>
	<string>developer-id</string>
	<key>signingStyle</key>
	<string>manual</string>
	<key>teamID</key>
	<string>${TEAM_ID}</string>
	<key>signingCertificate</key>
	<string>Developer ID Application</string>
	<key>provisioningProfiles</key>
	<dict>
		<key>${BUNDLE_ID}</key>
		<string>${PROFILE_NAME}</string>
	</dict>
</dict>
</plist>
EOF
xcodebuild -exportArchive \
    -archivePath "$ARCHIVE" \
    -exportPath "$WORK/export" \
    -exportOptionsPlist "$EXPORT_OPTIONS" \
    > "$WORK/export.log" 2>&1 \
    || { grep -E "error" "$WORK/export.log" | head -30 >&2 || true; fail "Export failed: see ${WORK#$ROOT/}/export.log"; }
APP="$WORK/export/$APP_NAME.app"
[[ -d "$APP" ]] || fail "The export didn't produce $APP_NAME.app"
ok "Exported $APP_NAME.app"

# ── Verify the app ────────────────────────────────────────────────────────────
step "Verifying the app's signature, entitlements and version"
codesign --verify --deep --strict "$APP" 2>&1 || fail "codesign --verify failed on the exported app"
SIGN_INFO=$(codesign -dvv "$APP" 2>&1)
grep -q "^TeamIdentifier=$TEAM_ID$" <<<"$SIGN_INFO" || fail "The app isn't signed by team $TEAM_ID"
grep -q "^Authority=Developer ID Application: " <<<"$SIGN_INFO" || fail "The app isn't signed with a Developer ID certificate"
grep -qE "flags=.*runtime" <<<"$SIGN_INFO" || fail "The app isn't signed with the hardened runtime"
ENTITLEMENTS=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null)
if grep -q "get-task-allow" <<<"$ENTITLEMENTS"; then
    fail "The app carries com.apple.security.get-task-allow, which notarization rejects"
fi
ok "Developer ID, team $TEAM_ID, hardened runtime, no get-task-allow"

INFO="$APP/Contents/Info.plist"
[[ "$(plist_value "$INFO" CFBundleIdentifier)" == "$BUNDLE_ID" ]] || fail "Bundle identifier is '$(plist_value "$INFO" CFBundleIdentifier)', not $BUNDLE_ID"
[[ "$(plist_value "$INFO" CFBundleShortVersionString)" == "$VERSION" ]] || fail "CFBundleShortVersionString is '$(plist_value "$INFO" CFBundleShortVersionString)', not $VERSION"
[[ "$(plist_value "$INFO" CFBundleVersion)" == "$BUILD_VERSION" ]] || fail "CFBundleVersion is '$(plist_value "$INFO" CFBundleVersion)', not $BUILD_VERSION"
[[ "$(plist_value "$INFO" SUFeedURL)" == "$FEED_URL" ]] || fail "SUFeedURL is '$(plist_value "$INFO" SUFeedURL)', not $FEED_URL"
[[ "$(plist_value "$INFO" SUPublicEDKey)" == "$PUBLIC_EDKEY" ]] || fail "SUPublicEDKey isn't the Scweg key"
# Both or neither: with only the first, Sparkle's updater doesn't start and no copy could update again.
for key in SURequireSignedFeed SUVerifyUpdateBeforeExtraction; do
    [[ "$(plist_value "$INFO" $key)" == "true" ]] || fail "$key isn't true in the app's Info.plist"
done
MIN_MACOS=$(plist_value "$INFO" LSMinimumSystemVersion)
[[ "$MIN_MACOS" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || fail "The app has no usable LSMinimumSystemVersion ('$MIN_MACOS')"
ok "$BUNDLE_ID $VERSION ($BUILD_VERSION), updates from this repository's feed and key, macOS $MIN_MACOS+"

# ── Brand gate ────────────────────────────────────────────────────────────────
# No public release may show DuckDuckGo branding of the browser (Phase 7 of the fork). This
# checks the source for the brand work and the built app for what people see; a rebase that
# dropped any of it stops here, before anything is packaged.
step "Brand gate"
BRAND_PROBLEMS=()

# Brand art the fork replaced must still differ from upstream's.
UPSTREAM_BASE=$(git merge-base HEAD upstream/main 2>/dev/null) \
    || fail "No upstream/main to compare the brand art against: git remote add upstream https://github.com/duckduckgo/apple-browsers && git fetch upstream"
for art in \
    macOS/DuckDuckGo/AppIcons/AppIcon.icon \
    macOS/DuckDuckGo/Assets.xcassets/Images/AboutPageLogo.imageset \
    macOS/DuckDuckGo/Assets.xcassets/Images/HomeFavicon.imageset \
    macOS/DuckDuckGo/Assets.xcassets/Images/HomePage/HomePageLogo.imageset \
    macOS/DuckDuckGo/Assets.xcassets/Images/Logo.imageset \
    macOS/DuckDuckGo/Assets.xcassets/Images/DaxLockScreenLogo.imageset \
    macOS/DuckDuckGo/Assets.xcassets/Images/DuckDuckGo-Response-Alert-Feature-96.imageset; do
    if git diff --quiet "$UPSTREAM_BASE" HEAD -- "$art"; then
        BRAND_PROBLEMS+=("$art is DuckDuckGo's original")
    fi
done

# The code that keeps DuckDuckGo's logos off screen.
for marker in keepsBundleIcon scwegHideNewTabPageLogo ScwegHideReleaseNotesLogoUserScript scwegHideDashboardReportLink; do
    if ! git grep -q "$marker" -- macOS/DuckDuckGo; then BRAND_PROBLEMS+=("$marker is gone from macOS/DuckDuckGo"); fi
done

# DuckDuckGo's offline games (Dax on the no-connection page, "Games from DuckDuckGo") are off.
if ! sed -n '/static let scwegForcedOff/,/^    \]/p' "$MACOS_DIR/LocalPackages/FeatureFlags-macOS/Sources/FeatureFlags/FeatureFlag.swift" \
    | grep -qE '^ +\.offlineGames,?$'; then
    BRAND_PROBLEMS+=("offlineGames isn't in FeatureFlag.scwegForcedOff")
fi

# Names in Info.plist, in every language.
if ! [[ "$(plist_value "$INFO" CFBundleName)" == "Big Louie" ]]; then BRAND_PROBLEMS+=("CFBundleName is '$(plist_value "$INFO" CFBundleName)'"); fi
if ! [[ "$(plist_value "$INFO" CFBundleDisplayName)" == "$APP_NAME" ]]; then BRAND_PROBLEMS+=("CFBundleDisplayName is '$(plist_value "$INFO" CFBundleDisplayName)'"); fi
if [[ "$(plist_value "$INFO" NSHumanReadableCopyright)" != *"Not affiliated with or endorsed by DuckDuckGo"* ]]; then
    BRAND_PROBLEMS+=("NSHumanReadableCopyright lacks the not-affiliated note")
fi
for strings_file in "$APP"/Contents/Resources/*.lproj/InfoPlist.strings(N); do
    for key in CFBundleName CFBundleDisplayName; do
        value=$(plutil -extract "$key" raw -o - "$strings_file" 2>/dev/null || true)
        if [[ "$value" == *DuckDuckGo* ]]; then BRAND_PROBLEMS+=("${strings_file#$APP/} $key is '$value'"); fi
    done
done

# Menu and About names, by key: the English values in UserText.swift (what was just built) and
# every language's compiled table. Not by searching the binary: optimized Swift keeps strings of
# 15 bytes or fewer, such as "Quit Big Louie", inline in the machine code, where strings(1)
# can't see them.
for key in about.app_name main-menu.app.hide-duck-duck-go main-menu.app.quit-duck-duck-go preferences.about.about-duckduckgo; do
    english=$(sed -n "s|.*NSLocalizedString(\"$key\", value: \"\([^\"]*\)\".*|\1|p" "$MACOS_DIR/DuckDuckGo/Common/Localizables/UserText.swift")
    if [[ "$english" != *"Big Louie"* || "$english" == *DuckDuckGo* ]]; then
        BRAND_PROBLEMS+=("UserText.swift $key is '$english'")
    fi
done
# plutil -extract reads the dots in these keys as a path, so the tables are read in Python.
TABLE_PROBLEMS=$(python3 - "$APP/Contents/Resources" <<'EOF'
import glob, json, os, subprocess, sys
keys = ["about.app_name", "main-menu.app.hide-duck-duck-go", "main-menu.app.quit-duck-duck-go",
        "preferences.about.about-duckduckgo"]
tables = sorted(glob.glob(os.path.join(sys.argv[1], "*.lproj", "Localizable.strings")))
if not tables:
    print("no compiled Localizable.strings tables")
for table in tables:
    # UTF-16 XML, which plistlib refuses; plutil converts it.
    data = json.loads(subprocess.run(["plutil", "-convert", "json", "-o", "-", table],
                                     check=True, capture_output=True).stdout)
    for key in keys:
        value = data.get(key)
        if value is not None and ("Big Louie" not in value or "DuckDuckGo" in value):
            print(f"{os.path.relpath(table, sys.argv[1])} {key} is {value!r}")
EOF
)
if [[ -n "$TABLE_PROBLEMS" ]]; then BRAND_PROBLEMS+=("${(f)TABLE_PROBLEMS}"); fi

# The About pane's attribution is long enough to sit in the binary as plain text.
APP_STRINGS="$WORK/app-strings.txt"
strings -n 6 "$APP/Contents/MacOS/$APP_NAME" > "$APP_STRINGS"
if ! grep -qF "Not affiliated with or endorsed by DuckDuckGo" "$APP_STRINGS"; then
    BRAND_PROBLEMS+=("the app binary lacks the About pane's not-affiliated note")
fi

# The bundled web pages' strings that name the browser (scweg_patch_web_pages.py's list).
WEB_PROBLEMS=$(python3 - "$MACOS_DIR/scripts/scweg_patch_web_pages.py" "$APP/Contents/Resources" <<'EOF'
import importlib.util, json, os, sys
spec = importlib.util.spec_from_file_location("patch", sys.argv[1])
patch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(patch)
pages = os.path.join(sys.argv[2], "ContentScopeScripts_ContentScopeScripts.bundle", "Contents", "Resources", "pages")
for page, keys in patch.PAGES.items():
    path = os.path.join(pages, page, "locales", "en", page + ".json")
    if not os.path.isfile(path):
        print(f"{page}: English strings missing")
        continue
    data = json.load(open(path, encoding="utf-8"))
    for key in keys:
        entry = data.get(key)
        title = entry.get("title") if isinstance(entry, dict) else entry
        if not isinstance(title, str) or "DuckDuckGo" in title or patch.NAME not in title:
            print(f"{page}: {key} is {title!r}")
# The page for a crashed tab or a site that can't be loaded: no DuckDuckGo logo.
path = os.path.join(pages, "errorpage", "index.html")
page = open(path, encoding="utf-8").read() if os.path.isfile(path) else ""
if "error-container" not in page:
    print("errorpage: index.html is missing or changed")
elif "<img" in page or "<svg" in page:
    print("errorpage: index.html has an image, DuckDuckGo's logo")
# The buttons on Chrome Web Store pages and YouTube.
path = os.path.join(os.path.dirname(pages), patch.STORE_SCRIPT)
script = open(path, encoding="utf-8").read() if os.path.isfile(path) else ""
strings = patch.STORE_STRINGS.findall(script)
if not strings:
    print(f"{patch.STORE_SCRIPT}: the web store button's strings are missing")
elif any("DuckDuckGo" in s for s in strings):
    print(f"{patch.STORE_SCRIPT}: the web store button names DuckDuckGo")
for variable, icon in patch.SCRIPT_LOGOS.items():
    if f"var {variable} = '{icon}'" not in script:
        print(f"{patch.STORE_SCRIPT}: {variable} is DuckDuckGo's logo")
EOF
)
if [[ -n "$WEB_PROBLEMS" ]]; then BRAND_PROBLEMS+=("${(f)WEB_PROBLEMS}"); fi

# No AI model bundled (llama.cpp is removed at build time).
if [[ -e "$APP/Contents/Frameworks/llama.framework" ]]; then BRAND_PROBLEMS+=("llama.framework is bundled"); fi

if (( ${#BRAND_PROBLEMS} )); then
    for problem in "${BRAND_PROBLEMS[@]}"; do echo "    - $problem" >&2; done
    fail "Brand gate failed: ${#BRAND_PROBLEMS} problem(s) above. Nothing was packaged"
fi
ok "Names, attribution, icon, logos and web pages are Big Louie's"

# ── Notarize the app ──────────────────────────────────────────────────────────
# The app gets its own ticket, so it opens without a network check once it's been dragged out
# of the DMG, which is the only form anyone runs.
step "Notarizing the app (usually a few minutes)"
ditto -c -k --keepParent "$APP" "$WORK/app-for-notarization.zip"
notarize "$WORK/app-for-notarization.zip" "$WORK/notarize-app.log"
xcrun stapler staple "$APP" >/dev/null || fail "Stapling the app failed"
xcrun stapler validate "$APP" >/dev/null || fail "The app has no valid stapled ticket"
rm -f "$WORK/app-for-notarization.zip"
ok "App notarized and stapled"

# ── DMG ───────────────────────────────────────────────────────────────────────
step "Building the DMG"
DMG="$OUT/$DMG_NAME"
# dmgbuild shells out to bare `sync`, so /bin comes first; python3 is resolved beforehand so the
# interpreter that has dmgbuild is the one that runs.
PY_BIN=$(command -v python3)
PATH="/bin:/usr/bin:$PATH" "$PY_BIN" -m dmgbuild \
    -s "$DMG_SETTINGS" \
    -D app="$APP" \
    -D license="$LICENSE_FILE" \
    -D about="$ABOUT_FILE" \
    "$APP_NAME" "$DMG" > "$WORK/dmgbuild.log" 2>&1 \
    || { tail -20 "$WORK/dmgbuild.log" >&2; fail "dmgbuild failed"; }
[[ -f "$DMG" ]] || fail "dmgbuild didn't produce $DMG_NAME"
# Signed as well as notarized: an unsigned image reports "no usable signature" to Gatekeeper
# even with a ticket stapled.
codesign --force --timestamp --sign "$IDENTITY" "$DMG" || fail "Signing the DMG failed"
ok "Built and signed $DMG_NAME ($(du -h "$DMG" | cut -f1))"

step "Notarizing the DMG"
notarize "$DMG" "$WORK/notarize-dmg.log"
xcrun stapler staple "$DMG" >/dev/null || fail "Stapling the DMG failed"
xcrun stapler validate "$DMG" >/dev/null || fail "The DMG has no valid stapled ticket"
ok "DMG notarized and stapled"

step "Checking what the DMG holds"
MOUNT=$(mktemp -d "${TMPDIR:-/tmp}/biglouie-dmg.XXXXXX")
hdiutil attach "$DMG" -mountpoint "$MOUNT" -nobrowse -readonly -quiet || fail "Couldn't mount the DMG"
DMG_PROBLEMS=()
if ! [[ -d "$MOUNT/$APP_NAME.app" ]]; then DMG_PROBLEMS+=("no $APP_NAME.app"); fi
if ! [[ "$(plist_value "$MOUNT/$APP_NAME.app/Contents/Info.plist" CFBundleVersion)" == "$BUILD_VERSION" ]]; then DMG_PROBLEMS+=("the app isn't build $BUILD_VERSION"); fi
if ! xcrun stapler validate "$MOUNT/$APP_NAME.app" >/dev/null 2>&1; then DMG_PROBLEMS+=("the app inside has no stapled ticket"); fi
if ! cmp -s "$MOUNT/LICENSE.md" "$LICENSE_FILE"; then DMG_PROBLEMS+=("LICENSE.md is missing or differs"); fi
if ! cmp -s "$MOUNT/$(basename "$ABOUT_FILE")" "$ABOUT_FILE"; then DMG_PROBLEMS+=("$(basename "$ABOUT_FILE") is missing or differs"); fi
if ! [[ -L "$MOUNT/Applications" ]]; then DMG_PROBLEMS+=("no Applications link"); fi
if ! [[ -f "$MOUNT/.DS_Store" ]]; then DMG_PROBLEMS+=("no installer window layout (.DS_Store)"); fi
hdiutil detach "$MOUNT" -quiet || hdiutil detach "$MOUNT" -force -quiet
rmdir "$MOUNT" 2>/dev/null || true
MOUNT=""
if (( ${#DMG_PROBLEMS} )); then
    for problem in "${DMG_PROBLEMS[@]}"; do echo "    - $problem" >&2; done
    fail "The DMG isn't right"
fi
spctl -a -t install "$DMG" 2>/dev/null || fail "Gatekeeper rejects the DMG (spctl -a -vvv -t install)"
spctl -a "$APP" 2>/dev/null || fail "Gatekeeper rejects the app (spctl -a -vvv)"
ok "App (stapled), LICENSE.md, $(basename "$ABOUT_FILE") and the Applications link; Gatekeeper accepts both"

# ── Appcast ───────────────────────────────────────────────────────────────────
step "Generating the appcast"
APPCAST_DIR="$WORK/appcast"
cp "$DMG" "$APPCAST_DIR/"
# Release notes beside the archive, with the same name. An HTML fragment (no DOCTYPE or body) is
# embedded in the item's description, where the app's What's new list reads it.
python3 - "$NOTES_FILE" "$APPCAST_DIR/${DMG_NAME%.dmg}.html" <<'EOF'
import html, re, sys
items = [l[2:].strip() for l in open(sys.argv[1], encoding="utf-8") if l.startswith("- ")]
def inline(text):
    text = html.escape(text, quote=False)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    return re.sub(r"\[([^\]]+)\]\((https?://[^)\s]+)\)", r'<a href="\2">\1</a>', text)
with open(sys.argv[2], "w", encoding="utf-8") as f:
    f.write("<h3>What's new</h3>\n<ul>\n")
    for item in items:
        f.write(f"<li>{inline(item)}</li>\n")
    f.write("</ul>\n")
EOF
echo "  macOS may ask whether generate_appcast can use the '$SPARKLE_ACCOUNT' key in your keychain: choose Allow."
"$SPARKLE_BIN/generate_appcast" \
    --account "$SPARKLE_ACCOUNT" \
    --download-url-prefix "$DOWNLOAD_PREFIX" \
    --embed-release-notes \
    --link "https://github.com/$REPO" \
    "$APPCAST_DIR" > "$WORK/generate_appcast.log" 2>&1 \
    || { cat "$WORK/generate_appcast.log" >&2; fail "generate_appcast failed"; }

# The new item must point at this release's DMG, carry this build and a signature, and say
# What's new; older items stay as they were.
APPCAST_CHECK=$(python3 - "$APPCAST_DIR/appcast.xml" "$BUILD_VERSION" "$VERSION" "$DOWNLOAD_PREFIX$DMG_NAME" "$MIN_MACOS" <<'EOF'
import sys, xml.etree.ElementTree as ET
path, build, version, url, min_macos = sys.argv[1:]
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
items = [i for i in ET.parse(path).getroot().iter("item") if (i.findtext(ns + "version") or "") == build]
if len(items) != 1:
    sys.exit(f"expected one item for build {build}, found {len(items)}")
item = items[0]
enc = item.find("enclosure")
problems = []
if enc is None:
    sys.exit("the new item has no enclosure")
if enc.get("url") != url:
    problems.append(f"enclosure url is {enc.get('url')}")
if not enc.get(ns + "edSignature"):
    problems.append("enclosure has no edSignature")
if (item.findtext(ns + "shortVersionString") or "") != version:
    problems.append(f"shortVersionString is {item.findtext(ns + 'shortVersionString')}")
if (item.findtext(ns + "minimumSystemVersion") or "") != min_macos:
    problems.append(f"minimumSystemVersion is {item.findtext(ns + 'minimumSystemVersion')}")
if "<h3>What's new</h3>" not in (item.findtext("description") or ""):
    problems.append("description has no What's new list")
if problems:
    sys.exit("; ".join(problems))
print(enc.get(ns + "edSignature"))
EOF
) || fail "The appcast isn't right: $APPCAST_CHECK"
"$SPARKLE_BIN/sign_update" --account "$SPARKLE_ACCOUNT" --verify "$DMG" "$APPCAST_CHECK" &>/dev/null \
    || fail "The appcast's signature doesn't verify against the DMG"
cp "$APPCAST_DIR/appcast.xml" "$OUT/appcast.xml"
# generate_appcast signs the feed itself, since the app requires it. Copies that have the setting refuse a
# feed with no signature or a wrong one, so the file to publish is the one checked.
"$SPARKLE_BIN/sign_update" --account "$SPARKLE_ACCOUNT" --verify "$OUT/appcast.xml" >/dev/null 2>&1 \
    || fail "appcast.xml itself isn't signed with the '$SPARKLE_ACCOUNT' key; installed copies would refuse it"
ok "appcast.xml: build $BUILD_VERSION at ${DOWNLOAD_PREFIX}${DMG_NAME}, DMG and feed signatures verified"

# ── GitHub release text ───────────────────────────────────────────────────────
NOTES_OUT="$OUT/release-notes.md"
{
    cat "$NOTES_FILE"
    echo ""
    echo "---"
    echo "Big Louie Browser is a modified version of DuckDuckGo for Mac, licensed under the Apache License 2.0. Not affiliated with or endorsed by DuckDuckGo."
    echo ""
    echo "Requires macOS ${MIN_MACOS} or later."
    echo "<!-- minimum-macos: ${MIN_MACOS} -->"
} > "$NOTES_OUT"

SUCCEEDED=1

# ── Hand-off ──────────────────────────────────────────────────────────────────
echo "\n✓ Big Louie Browser $VERSION is built, notarized and ready in ${OUT#$ROOT/}/"
echo "    $DMG_NAME"
echo "    appcast.xml"
echo "    release-notes.md"
echo "\nNothing has been published. To publish:"
if (( ! ON_ORIGIN )); then
    echo "\n  git push origin $WORK_BRANCH"
fi
echo "\n  gh release create $TAG --repo $REPO --target $RELEASE_SHA --title '$APP_NAME $VERSION' --notes-file ${(q)NOTES_OUT} ${(q)DMG} ${(q)OUT}/appcast.xml"
echo "\nEvery release must carry appcast.xml: installed copies read releases/latest/download/appcast.xml."
echo "Publish it exactly as it is: any edit breaks its signature, and installed copies refuse it."
