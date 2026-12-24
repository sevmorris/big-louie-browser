<!-- FORK(seven): how the fork works. Upstream has no FORK.md, so this never conflicts. -->

# Big Louie Browser: the fork

Big Louie Browser is a fork of DuckDuckGo for Mac
([duckduckgo/apple-browsers](https://github.com/duckduckgo/apple-browsers)). "Scweg" is its
developer name: the bundle ID `com.sevmorris.scwegbrowser`, the Sparkle key account `scweg`, and
the `FORK(seven)` tags that mark every change.

- **Branches:** `seven` is the fork and the GitHub default branch; `main` mirrors upstream.
- **Remotes:** `origin` is `sevmorris/big-louie-browser`, `upstream` is DuckDuckGo's.
- **What's built:** only the macOS browser (`macOS/`). `iOS/` is never touched.
- **Public face:** [`.github/README.md`](.github/README.md). The root `README.md` is upstream's
  and stays untouched.
- **Problem reports:** GitHub issues, through the form in `.github/ISSUE_TEMPLATE/bug_report.yml`. Help >
  Report a Problem opens it with the versions filled in (`URL.scwegReportProblem`), so the form's file
  name and its `version` and `macos` ids can't change without the app. Security problems go to a private
  GitHub report. `.github/CONTRIBUTING.md` says so; the root one is upstream's and names DuckDuckGo.

## What changes, and why

Each change is the smallest patch at a choke point, so a rebase touches as few upstream lines as
possible. Settings go in `.xcconfig` files rather than the Xcode project.

| Goal | How |
|---|---|
| **Updates only from this fork** | `Sparkle.xcconfig` points every configuration at `releases/latest/download/appcast.xml` on this repository and trusts only the `scweg` EdDSA key. The feed itself has to be signed with that key too (`SURequireSignedFeed` and `SUVerifyUpdateBeforeExtraction` in Info.plist), so changing the file on GitHub isn't enough to change what copies are offered or told. It doesn't stop an older signed feed being put back, which would hide a newer version. Automatic checks stay on (upstream forces them on), so the update-available notice works. It shows as soon as the update has downloaded: `scwegForcedOff` holds `moreProminentUpdates`, whose ramp showed nothing for 48 hours, and `SparkleUpdateController.NotificationDelay.externalRegular` is 0 rather than two days. |
| **Its own identity** | The bundle ID, team and Developer ID profile are set in the xcconfigs. `PRODUCT_NAME_PREFIX` makes the app `Big Louie Browser.app`. In Info.plist, `CFBundleName` is "Big Louie" (the menu bar) and `CFBundleDisplayName` is "Big Louie Browser". The encryption key's keychain account is Scweg's own, so it never reads DuckDuckGo's database key. The app groups and keychain groups all carry Scweg names too (`DeveloperID.xcconfig`); the VPN's IPC group stays short (`com.scweg.ipc`) because its Unix socket path is capped at 104 bytes. |
| **No telemetry** | PixelKit always runs in dry run (`AppDelegate.sendsNoPixels`), and its request handler refuses to send. Wide events default to mock requests (`WideEvent.swift`). `StatisticsLoader` never requests an ATB, and its `load` stops there, so a profile that has one (a test copy from before the patch) sends no retention request either. `CrashReporter.start` returns at once: no crash pixels, no consent prompt, no upload. `FeedbackSender.sendsNoFeedback` stops the feedback form's own request, which doesn't go through PixelKit. The wide-event, ad-click and failed-compilation stores use files named after Big Louie's bundle ID: upstream's fixed `com.duckduckgo.…` names are shared with DuckDuckGo's app, which would send what Big Louie left there. |
| **No AI** | `AIChatPreferencesStorage`'s `isAIFeaturesEnabled` is always false, and the setter is ignored. Every AI surface checks remote config *and* this switch, so remote config can't bring AI back. `FeatureFlag.scwegForcedOff` forces the 69 AI flags off, which also covers the surfaces that ignore the switch. `ScwegGuaranteesTests` fails if any Duck.ai flag, including one a rebase adds, isn't forced off. The Duck.ai settings pane is gone. Nothing asks duck.ai for its models (`AIChatModelsService.scwegRequestsNoModels`): upstream's New Tab Page does so whenever it opens, without checking the switch, so `AIChatModelsServiceTests`, a package test nothing here runs, would fail. The duck.ai website gets no special treatment: it asks for the microphone like any other site (`DuckAiVoiceChatPermissionOverride.scwegGrantsDuckAiMicrophone`), where upstream allows it without asking and hides it in the site's permissions. `embed_llama_framework.sh` no longer bundles llama.cpp (13 MB). On first launch, `AppDelegate.applySearchPageNoAIDefaultsOnce` sets DuckDuckGo search's Search Assist to never (`kbe=0`) and hides AI images (`kbj=1`). |
| **No nudges** | `PromoServiceFactory.scwegKilledPromoIDs` removes 21 queued promos. Promos that show themselves are switched off at the source: remote messages (`RemoteMessagingClient`), "Site not working?" (`NavigationBarViewController`), the Fire-window subscription promo, the VPN toolbar button, and all but two New Tab Page Next Steps cards (`scwegKeptCards`). `scwegForcedOff` also holds 14 nudge flags (quit surveys, contextual onboarding, win-back and seasonal campaigns, declared age, free PIR, the cookie pop-up opt-in, password manager extension promos) plus `newSyncEntryPoints`, and `moreProminentUpdates` (see Updates above). Onboarding is skipped (`MainWindowController.scwegSkipsOnboarding`). Subscription purchase, What's New and the dashboard's report links are hidden, Send Feedback is Report a Problem and opens this repository's form, and so is every report that would go nowhere: after a failed import, on the tab-crash page and in the YouTube ad blocking popover. The YouTube settings' notes that errors are detected anonymously are hidden too, since nothing is reported. **Kept:** the update-available and browser-updated promos, session restore, the cookie pop-up animation, and the sync-favicons and autofill-import prompts. |
| **No DuckDuckGo services that need an account or are its products** | Sync & Backup (`SyncFeatureFlags` is always `.unavailable`), Email Protection (`ContentScopeFeatureFlagging`, the Settings pane, the More Options item), Duck Player (`DuckPlayer.scwegHasDuckPlayer`, the Settings section), the VPN/PIR helpers (not embedded; their XPC clients don't reconnect), the App Store requests for DuckDuckGo's subscriptions (`DefaultStorePurchaseManager.scwegSellsNothing`; upstream makes them at every launch, and its package's `StorePurchaseManagerTests`, which nothing here runs, would fail) and the Bitwarden app integration (`PasswordManager.scwegOffersNativeBitwarden`). That one couldn't work: Bitwarden writes its connection file only into DuckDuckGo's folders, never Big Louie's. With it gone the built-in password manager is the only one, so Settings shows no choice; a Bitwarden choice saved by 1.219.0.1 reads as the built-in one. The Bitwarden browser extension (macOS 15.4+) is unaffected. |
| **No DuckDuckGo branding of the browser** | New icon (`AppIcons/AppIcon.icon`, from `~/Projects/scweg-assets`), fixed so themes can't change it (`AppIconChanger.keepsBundleIcon`). Logo assets are replaced. DuckDuckGo's offline games, new in 1.221.0 and full of Dax, are off (`offlineGames` in `scwegForcedOff`); clearing data still erases scores saved by 1.221.0.1 and 1.221.0.2. About shows the attribution in place of the slogan and links. 67 browser-naming `UserText` strings say Big Louie, and so do the Info.plist names in all nine languages. Web pages: `scweg_patch_web_pages.py` renames strings in the New Tab, Release Notes and error pages at build time, and injected CSS hides the logos those pages draw inline. **Left alone on purpose:** the user agent, and wording that names DuckDuckGo's services (search, the privacy dashboard's text). The Bitwarden app integration's strings still say DuckDuckGo, but nothing shows them now that the integration is gone, and several quote Bitwarden's own setting, "Allow integration with DuckDuckGo". |
| **Attribution in every build** | `NSHumanReadableCopyright` and the About pane say: "modified version of DuckDuckGo for Mac … Not affiliated with or endorsed by DuckDuckGo". Every DMG carries `LICENSE.md` and `ABOUT-BIG-LOUIE.txt`. |

**Kept on purpose**, because these fetches make the protections work:
- the privacy configuration (`macos-config.json`)
- the tracker blocklist
- the HTTPS-upgrade bloom filter, surrogates and autoconsent rules
- malicious-site protection (datasets plus hash-prefix lookups at `duckduckgo.com/api/protection`)
- the YouTube sponsor-skip list (hash prefixes of videos with segments, from
  `protection.duckduckgo.com/api/protection/segmentSkip`)
- search suggestions and favicons

These all go to DuckDuckGo's servers, which is fine at this scale. Revisit if the browser ever has
a real user base.

## Patch points

```bash
git grep -n "FORK(seven)"
```

The command lists about 260 markers in about 95 files: `// FORK(seven): <why>` in code,
`<!-- FORK(seven) -->` in plists, and `/* FORK(seven) */` in `project.pbxproj`. By area:

- **Build settings:**
  - `macOS/Configuration/Common.xcconfig` (team)
  - `DeveloperID.xcconfig` (bundle ID prefix, app-group names)
  - `App/DuckDuckGo.xcconfig` (product name, Release profile, icon)
  - `App/AppTargetsBase.xcconfig` (icon)
  - `App/Sparkle.xcconfig` (feed and key)
  - `Tests/*.xcconfig` (`TEST_HOST`)
- **Xcode project:** `project.pbxproj` has two marked edits (VPN/PIR helpers not embedded), and
  `LocalPackages/BuildToolPlugins/.../InputFilesChecker.swift` matches them. Upstream's
  `scripts/validate-vpn-embeds.sh` (from 1.221.0) skips its macOS check for the same reason.
- **App plists:**
  - `DuckDuckGo/Info.plist`
  - `InfoPlist.xcstrings`
  - `Localization/DeveloperID.xcstrings`
  - `Localization/Localizable.xcstrings`, which has no marker (see below)
  - `DuckDuckGo.entitlements`, where four entitlements the profile doesn't grant are commented out
- **Feature-flag choke point:** `LocalPackages/FeatureFlags-macOS/.../FeatureFlag.swift`.
  `scwegForcedOff` holds the forced-off flags, and the original switch is renamed `upstreamConfig`.
- **Promo choke point:** `DuckDuckGo/Promotions/PromoServiceFactory.swift`.
- **Updates:** `LocalPackages/AppUpdater/.../SparkleUpdateController.swift` (no delay before the
  update-available popover), with two upstream tests of that delay disabled in
  `SparkleUpdateControllerPromptStageTests.swift`. `AppDelegate.initializeUpdateController` starts
  no updater in the unit-test host, which would otherwise download the live release and show its
  update item in the menus the tests count.
- **Telemetry:**
  - `Application/AppDelegate.swift`
  - `SharedPackages/WideEvent/.../WideEvent.swift`
  - `Statistics/ATB/StatisticsLoader.swift`
  - `LocalPackages/CrashReporting/.../CrashReporter.swift`
  - `Feedback/Model/FeedbackSender.swift`, with the import window's `DataImportViewModel.swift` and
    `NewImportSummaryView.swift`
  - the stores' file names: `SharedPackages/WideEvent/.../WideEventStoring.swift`, and
    `AdClickAttributionCounterStore.swift` and `FailedCompilationsStore.swift` in BrowserServicesKit
- **AI:**
  - `SharedPackages/AIChat/.../AIChatPreferencesStorage.swift`
  - `SharedPackages/AIChat/.../AIChatModelsService.swift` (no request to duck.ai)
  - `Preferences/Model/PreferencesSidebarModel.swift`
  - `macOS/scripts/embed_llama_framework.sh`
  - `AppDelegate.applySearchPageNoAIDefaultsOnce`
  - duck.ai's microphone: `AIChat/DuckAiVoiceChatPermissionOverride.swift` holds the switch, and
    `DuckAiVoiceChatShieldScope.swift`, `AIChatMessageHandler.swift`, `PermissionType.swift`,
    `AddressBarButtonsViewController.swift` and `AppDelegate.swift` read it
- **Nudges:**
  - `RemoteMessaging/RemoteMessagingClient.swift`
  - `NavigationBar/View/NavigationBarViewController.swift`
  - `NavigationBar/View/MoreOptionsMenu.swift`
  - `Menus/MainMenu.swift`, with `Menus/MainMenuActions.swift` and `Common/Extensions/URLExtension.swift`
    (Report a Problem)
  - `NewTabPage/Features/NextSteps/NewTabPageNextStepsSingleCardProvider.swift`
  - `HomePage/View/VPNSubscriptionPromo/SubscriptionPromoViewModel.swift`
  - `SharedPackages/Subscription/.../StorePurchaseManager.swift` (no App Store requests)
  - `NetworkProtection/.../NetworkProtectionNavBarButtonModel.swift`
  - `MainWindow/MainWindowController.swift`
  - `PrivacyDashboard/View/PrivacyDashboardViewController.swift`
  - `Preferences/Model/PreferencesSection.swift`
  - `Preferences/View/PreferencesAboutView.swift`
  - `ErrorPage/ErrorPageHTMLFactory.swift` (tab-crash page) and `AdBlocking/YouTubeAdBlockPopover.swift`
  - `Preferences/Model/YouTubeAdBlockingPreferences.swift` (no reporting notes, no consent)
- **Removed services:**
  - `SharedPackages/BrowserServicesKit/Sources/DDGSync/{DDGSync,SyncFeatureFlags}.swift`
  - `Tab/Model/ContentScopeFeatureFlagging.swift`
  - `YoutubePlayer/DuckPlayer.swift`
  - `Preferences/View/PreferencesYouTubeAdBlockingView.swift`
  - the VPN and PIR XPC clients (`VPNControllerXPCClient`, `DataBrokerProtectionIPCClient`)
  - `Preferences/Model/AutofillPreferences.swift` and `AutofillPreferencesModel.swift` (Bitwarden app integration)
- **Brand:**
  - `Common/Localizables/UserText.swift` (67 strings)
  - `Application/AppIconChanger.swift`
  - `Preferences/View/PreferencesAppearanceView.swift`
  - `Application/DockCustomizer.swift`
  - `VisualRefresh/SettingsIconsProviding.swift`
  - `NewTabPage/NewTabPageWebViewModel.swift` (CSS)
  - `Tab/UserScripts/UserScripts.swift` (CSS)
  - `macOS/scripts/scweg_patch_web_pages.py`
  - `LocalPackages/LetsMove/.../PFMoveApplication.m`
  - `Common/FileSystem/EncryptionKeys/EncryptionKeyStore.swift` (the keychain account)
- **Release:** `scripts/scweg-release.sh`, `scripts/scweg-release/`, `release-notes/`.
- **Tests of the promises as a whole:** `macOS/UnitTests/Fork/ScwegGuaranteesTests.swift` checks
  from outside the patches that every AI flag is forced off, the AI switch can't turn on, the crash
  reporter does nothing, a sample of the killed nudge flags stays off, the update prompt ramp is off,
  and the update feed and key are this fork's and the feed has to be signed. It also checks that pixels, wide events, ATB and
  feedback make no request to a DuckDuckGo host, that no report is offered, that no telemetry store
  is shared with DuckDuckGo's app, that duck.ai isn't given the microphone, and that Sync and Email Protection stay off with every feature on
  in the config.

### Changes that can't carry a tag

These files are JSON or images, so the grep doesn't find them. Check them by name:

- **`macOS/DuckDuckGo/AppIcons/AppIcon.icon/`:** the whole icon (`icon.json` and `Assets/`), from
  `~/Projects/scweg-assets/Scweg-tuxedo.icon`.
- **Image sets** under `macOS/DuckDuckGo/Assets.xcassets/Images/`: `AboutPageLogo`,
  `HomeFavicon`, `HomePage/HomePageLogo`, `Logo`, `DaxLockScreenLogo` and
  `DuckDuckGo-Response-Alert-Feature-96`. Each has a cat PNG and its `Contents.json`, and
  DuckDuckGo's original art has been deleted. The PNGs are renders of the compiled icon, so they
  keep its margin.
- **`Localization/Localizable.xcstrings`:** the translations of the renamed `UserText` strings and
  Info.plist names, in all nine languages. The catalog is JSON with no room for comments.
  Edit it with `indent=2`, separators `(',', ' : ')` and no trailing newline, so diffs stay small.
- **`InfoPlist.xcstrings` and `DeveloperID.xcstrings`:** the same, but these do carry markers.

### Strings and selectors that depend on upstream's web pages

These come from the vendored `content-scope-scripts` package, pinned in
`SharedPackages/BrowserServicesKit/Package.swift`. A bump can rename any of them:

- **Strings** (`scweg_patch_web_pages.py`, `PAGES`):
  - new-tab: `stats_noActivity`, `stats_noActivityAdsAndTrackers`,
    `stats_feedCountBlockedSingular`, `nextStepsList_bringStuff_title`,
    `nextStepsList_addAppToDockMac_summary`, `nextStepsList_defaultApp_title`,
    `nextStepsList_defaultApp_summary`, `nextStepsList_defaultApp_actionText` and
    `nextSteps_addAppDockMac_summary`
  - release-notes: `browserUpToDate`, `updateBrowser` and `thankyou`
  - special-error: `malwareWarningText`, `phishingWarningText`, `scamWarningText` and
    `sslAdvancedInfoHeading`
  - `contentScopeIsolated.js`: the "Add to DuckDuckGo" button on Chrome Web Store pages
    (`chrome-store-strings.json`, compiled in for each language), and DuckDuckGo's logo on it and on
    YouTube's skip button (`SCRIPT_LOGOS`)

  The build fails if a listed key is missing or still says DuckDuckGo.
- **The logo on the error page** (`errorpage/index.html`, shown when a site can't be loaded or a tab
  crashes): the same script removes the inline `<img class="watermark">`. The build fails if the
  markup changed, and the brand gate and `ScwegGuaranteesTests` check that the page has no image.
- **The New Tab Page's older art:** `next-steps-list/*.png` shows Dax. `isRebrandEnabled` is always
  true (`NewTabPageActionsManagerExtension`), so the page uses the newer art in `icons/`.
- **CSS selectors.** Nothing fails if one of these stops matching: the logo just comes back.
  - `.Omnibar_logo` on the New Tab Page (`NewTabPageWebViewModel.scwegHideNewTabPageLogo`)
  - `.DuckDuckGoLogo_logo` and `a[href="https://duckduckgo.com/updates"]` on Release Notes
    (`ScwegHideReleaseNotesLogoUserScript`)
  - `[data-testid="protectionHeader"] .text--center` in the privacy dashboard
    (`PrivacyDashboardViewController.scwegHideDashboardReportLink`)

### Tests skipped because the behaviour is gone

Each skip is an `XCTSkip("FORK(seven): …")`, placed at the end of `setUp` so `tearDown` still runs, or at the top of a test that has no `setUp`:

| Test class | Skipped |
|---|---|
| `StatisticsLoaderTests` | 15 |
| `NewTabPageNextStepsSingleCardProviderTests` | 32 |
| `MoreOptionsMenuTests` | 13 |
| `SubscriptionPromoViewModelTests` | 17 |
| `NetworkProtectionNavBarButtonModelTests` | 8 |
| `DuckPlayerTests` | 5 |
| `NewTabPageAIChatShortcutSettingProviderTests` | 2 |
| `PromoServiceFactoryTests` | 1 |
| `AutofillPreferencesTests` | 2 |
| `AutofillPreferencesModelTests` | 1 |
| `DataImportViewModelTests` | 1 |
| `ErrorPageHTMLFactoryTests` | 1 |
| `YouTubeAdBlockingPreferencesTests` | 1 |
| `DuckAiVoiceChatShieldScopeTests` | 4 |
| `DuckAiVoiceChatPermissionOverrideTests` | 1 |
| `PermissionTypeTests` | 1 |
| `PermissionCenterViewModelTests` | 5 |
| `WebsitePermissionDetailViewModelTests` | 1 |
| `WebsitePermissionsViewModelTests` | 1 |
| `AIChatUserScriptHandlerTests` (Swift Testing, `.disabled`, not in the release list) | 1 |

## Release procedure

1. **Write the notes:** `release-notes/v<version>.md`, a line or two, then `- ` bullets. The bullets
   become the in-app "What's new" list, which the app reads from the appcast as an
   `<h3>What's new</h3><ul>`. The whole file becomes the GitHub release text. Commit it.
2. **Run the script** on a clean `seven`:

   ```bash
   scripts/scweg-release.sh
   ```

   It works out the version as `<upstream marketing>.<revision>` (build
   `<upstream build>.<revision>`), with the revision one above the highest published tag for that
   upstream version. So the first release after a rebase is `.1`. Then it:
   - runs preflight
   - runs the tests of what the fork changes: the classes in
     `scripts/scweg-release/test-classes.txt`, with the CI configuration, about four minutes on
     a cold build. It stops on a failure, or when a listed class runs no tests. Actions is off
     here, so this is the only place the tests run. `--skip-tests` is for an emergency.
     `PreferencesSidebarModelTests` can crash now and then at `PixelDataStore.swift:57` (an
     upstream background task reaching the app database, which unit tests don't have); it
     passes alone, so run the script again once before looking further (it did for 1.221.0.2)
   - archives and exports for Developer ID
   - runs the brand gate
   - notarizes and staples the app
   - builds the DMG, then signs, notarizes and staples it
   - generates `appcast.xml`, with the DMG's signature and its own, both by the `scweg` key, and checks both

   It publishes nothing. Everything lands in `build/release/<tag>/`. Keep `work/*.xcarchive`, which
   holds the dSYMs.
3. **Push** `seven` so the commit is on GitHub.
4. **Publish** with the `gh release create` command the script prints. It targets the full SHA,
   because GitHub rejects a short one. Attach both the DMG and `appcast.xml`. Make it a normal
   release, not a pre-release or draft. Installed copies read
   `releases/latest/download/appcast.xml`, so every release must carry the appcast.
5. **Check** that `releases/latest/download/appcast.xml` returns the new appcast.

**Never edit a published `appcast.xml` by hand, or publish a release without one.** Every copy released after
1.222.0.3 refuses a feed whose signature is missing or wrong: it reports an error and stays on its version. To
repair one, sign it again (`sign_update --account scweg appcast.xml`) and replace the release's file. The
same goes for deleting the latest release when the one before it is 1.222.0.3 or older, whose feed isn't
signed. As a last resort Sparkle accepts an update from an unverified feed after 20 days of failures
(`SUSignedFeedFailureExpirationInterval`, left at its default for that reason), if its DMG is signed with the `scweg` key or by the same team.
Older copies ignore the signature, which is a comment at the end of the file.

Secrets never enter the repository. They live in the login keychain:
- the Developer ID certificate
- the `notarytool` profile
- the Sparkle private key (`https://sparkle-project.org`, account `scweg`)

**Back up the Sparkle key.** Every installed copy trusts only that key, and a lost key means no
copy can ever update again. Export it with
`generate_keys --account scweg -x <file>` (in `build/release/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/`)
into your password manager or an encrypted backup, never into the repository.

The appcast keeps earlier releases' items. `generate_appcast` starts from the published appcast and
keeps its last three versions (`--maximum-versions`, default 3). Only the newest item matters to
users.

## Rebase procedure

```bash
git checkout seven
git branch seven-before-rebase   # one-command undo: git reset --hard seven-before-rebase
git fetch upstream
git rebase <newest tag>          # such as 1.222.0-912+macos: git tag -l '*+macos' --sort=-creatordate | head
git submodule update SnapshotReferences
```

The newest macOS release tag is the target, not `upstream/main`, which also holds commits that
DuckDuckGo hasn't shipped yet. If the "Merge 1.2xx.0-… into main" commit has landed, the tag is
already in `main`'s history. Rebase about once per upstream release, not on every
upstream commit, so each rebase lands on code upstream shipped and conflicts are resolved once per
release. `git config rerere.enabled true` makes git remember a conflict's resolution and reapply it
when the same conflict comes back.

Resolve conflicts with the rules below, run the post-rebase checklist, build, run the targeted
tests, then push. A rebase rewrites `seven`, so pushing it needs `git push --force-with-lease
origin seven`. Release tags keep the old commits reachable. The repository's one ruleset, "seven and
main: no deletion" (2026-12-01), only blocks deleting those branches, so the force-push works.
That's decided: `repo-standards` lists the repository as rebased (`REBASED` in its audit), so it
asks only for that ruleset. Never add a no-force-push rule here, since it would block every
rebase. Merging upstream (`git merge upstream/main`) would avoid the force-push, at the cost of
burying the fork's changes among merge commits.

Also fast-forward the mirror with `git push origin upstream/main:main`.

**Conflict rules:** keep Seven's version of `AppIcon.icon`, `AppIconChanger.swift`,
`Sparkle.xcconfig`, the replaced image sets and every `FORK(seven)` hunk, then re-apply
upstream's surrounding change by hand. If upstream rewrote a choke point (`FeatureFlag.config`,
`PromoServiceFactory.makeAllPromos`, `setUpPixelKit`), re-create the patch in the new code
rather than resurrecting the old.

Build and test the way upstream's CI does:

```bash
xcodebuild build -project macOS/DuckDuckGo-macOS.xcodeproj -scheme "macOS Browser" -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData -skipPackagePluginValidation -skipMacroValidation CODE_SIGNING_ALLOWED=NO
```

```bash
SPM_FORCE_DEBUG=1 xcodebuild test -project macOS/DuckDuckGo-macOS.xcodeproj -scheme "macOS Browser" -configuration CI -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData-CI -skipPackagePluginValidation -skipMacroValidation CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=true ONLY_ACTIVE_ARCH=YES -only-testing:"Unit Tests/<Class>"
```

The Debug configuration's tests don't link, and the CI configuration needs `SPM_FORCE_DEBUG=1`.
An unsigned Debug app crashes on its first launch from Finder (no group container), so launch it
once from the shell. `swift test` rewrites `Package.resolved` files, so revert those.

## Post-rebase checklist

Upstream adds features, promos and art all the time. After every rebase:

1. **Every patch point survived:** `git grep -c "FORK(seven)"` gives about the same count as
   before, and each choke point still does its job.
2. **New AI flags:** `grep -n "case aiChat\|case .*[Aa][Ii]\b\|duckAi" macOS/LocalPackages/FeatureFlags-macOS/Sources/FeatureFlags/FeatureFlag.swift`.
   Add each new AI flag to `scwegForcedOff`, explicitly. `ScwegGuaranteesTests` catches a flag in
   the Duck.ai category or named `aiChat…`; the grep is for the ones named otherwise. Also look for new readers of AI state
   that skip `isAIFeaturesEnabled`.
   A flag that upstream **removed** leaves its feature on, and `scwegForcedOff` won't compile until
   the name goes: check that what it guarded still checks the switch. In 1.222.0 six went, and one,
   the duck.ai microphone, needed a patch of its own.
3. **New promos:** list the promo IDs in `PromoServiceFactory+*.swift`, and decide for each new one
   whether it goes into `scwegKilledPromoIDs`. A new promo that shows itself needs its own
   switch. Check new Next Steps cards, new remote-messaging surfaces and new flags for surveys,
   campaigns or onboarding.
4. **New telemetry senders:** grep for new `URLSession`/`APIRequest` targets at
   `improving.duckduckgo.com`, `duckduckgo.com/atb`, `/exti`, `/crash`, `/feedback.js` and `/t/`.
   Then start the Debug copy with `CFNETWORK_DIAGNOSTICS=3` and read its hosts in the unified log
   (`subsystem == "com.apple.CFNetwork"`): at launch, only `staticcdn.duckduckgo.com`, `duckduckgo.com`
   and GitHub. That's how the duck.ai request was found. App Store requests are made by `storekitagent`, so look for the
   Debug bundle ID in that process's log too: there should be no product request. A new host belongs in the README's Privacy section.
   Make sure new pixel or wide-event code still goes through PixelKit and `WideEvent`. Also grep for
   `suiteName: "com.duckduckgo` in new stores: a fixed name is shared with DuckDuckGo's app.
5. **New brand art or strings:**
   - new image sets with DuckDuckGo's logo or the Dax mascot
   - new `UserText` values that name the browser "DuckDuckGo"
   - new Info.plist strings
   - new content-scope-scripts pages
   - new built-in pages with their own art, as the offline games were
6. **Upstream touched Seven's files:** if `AppIcon.icon`, `AppIconChanger.swift` or
   `Sparkle.xcconfig` changed upstream, keep Seven's version.
7. **The web pages after a content-scope-scripts bump:** the build fails if a patched key moved.
   Then open the New Tab Page, `duck://release-notes`, a page that can't be loaded and the privacy dashboard and check that the
   three CSS selectors above still hide the logos and the report link.
8. **Entitlements and the Xcode project:** no new entitlement the Developer ID profile doesn't
   grant, and no new embedded helper app or login item.
9. **New iOS lockfiles:** the repository's Dependabot rule "iOS/ isn't built by the fork"
   (Settings → Advanced Security → Dependabot rules) dismisses alerts for `iOS/` by exact path,
   because GitHub's `manifest:` filter takes no wildcards. Compare
   `git ls-files iOS | grep -E '(Gemfile\.lock|package-lock\.json|Package\.resolved)$'` with the
   rule's list and add any new file, or its alerts come through.
10. **The release's test list:** `scripts/scweg-release/test-classes.txt` holds the test class
    of every file with a `FORK(seven)` marker. Add the class for any newly tagged file, and fix
    any upstream renamed: the release stops when a listed class runs no tests.
11. **Release dry run:** `scripts/scweg-release.sh` runs the tests, then the brand gate, before
    it notarizes anything, so a build that broke a fork change or lost its branding stops there.
