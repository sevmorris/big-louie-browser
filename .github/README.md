<!-- FORK(seven): Big Louie Browser's front page. GitHub shows .github/README.md ahead of the
root README.md, which stays upstream's, so this file never conflicts in a rebase. -->

# Big Louie Browser

A private web browser for the Mac with no AI, no telemetry and no nudges. It is a modified
build of [DuckDuckGo for Mac](https://github.com/duckduckgo/apple-browsers): the same tracker
blocking and privacy protections, with everything that talks back or sells something taken out.

**Big Louie Browser is not affiliated with or endorsed by DuckDuckGo.**

## Download

Get the DMG from the latest release on the
[Releases page](https://github.com/sevmorris/big-louie-browser/releases/latest), open it and drag
Big Louie Browser to Applications. Each release is signed with a Developer ID and notarized by
Apple, so it opens without a Gatekeeper warning.

Requires macOS 12.3 or later.

The browser checks this repository for updates and installs them itself. Updates are signed with
this project's own key, and it accepts no others.

## What's different from DuckDuckGo for Mac

- **Its own name and icon.**
- **No AI features.** Duck.ai, AI chat and the AI settings are gone, and DuckDuckGo's remote
  configuration can't turn them back on.
- **No telemetry.** No usage pixels, install statistics or crash reports are sent.
- **No nudges.** No promotions, surveys, onboarding, remote messages, "Site not working?" prompts
  or subscription offers. The notice that an update is available stays.
- **Fewer services.** No Sync & Backup, Email Protection, Duck Player or subscription features
  (VPN, Personal Information Removal).
- **Updates from here.** Updates come from this repository's releases instead of DuckDuckGo's.

## What stays the same

Tracker and ad blocking, cookie pop-up handling, protection from malicious sites, the Fire button,
the privacy dashboard, the password manager and the rest of the browser work as they do in
DuckDuckGo for Mac. To do that, Big Louie still downloads DuckDuckGo's tracker blocklists and
privacy configuration from DuckDuckGo's servers. Its default search engine is DuckDuckGo search.

## Report a problem

In the app, choose **Help > Report a Problem** (from 1.222.0.2), or open the
[report form](https://github.com/sevmorris/big-louie-browser/issues/new?template=bug_report.yml).
You need a GitHub account, and reports are public. For a security problem, please
[report it privately](https://github.com/sevmorris/big-louie-browser/security/advisories/new).

## Source

This repository is a fork of [duckduckgo/apple-browsers](https://github.com/duckduckgo/apple-browsers).
The `seven` branch is Big Louie Browser; `main` follows upstream. Every change is marked in the
code with a `FORK(seven)` comment, and `FORK.md` describes them along with the release and rebase
procedures. Only the macOS browser is built; the iOS app is upstream's, untouched.

## License

DuckDuckGo for Mac is © DuckDuckGo, Inc. and licensed under the
[Apache License 2.0](https://github.com/sevmorris/big-louie-browser/blob/seven/LICENSE.md). Big Louie Browser's changes are released under the same
license. Every release ships DuckDuckGo's license, and the app's About pane carries the
attribution.
