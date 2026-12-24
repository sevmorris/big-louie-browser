#!/usr/bin/env python3
# FORK(seven): Big Louie names itself in DuckDuckGo's bundled web pages.
#
# The New Tab Page, Release Notes and special error pages come from the vendored
# content-scope-scripts package. Their text names "DuckDuckGo" where it means the browser
# ("DuckDuckGo blocks tracking attempts as you browse", "Thanks for choosing DuckDuckGo!",
# "DuckDuckGo warns you when a website has an invalid certificate"). This rewrites those
# strings in the app's copy of the bundle, after Xcode copies it and before signing:
#
#   * every language's locales/<lang>/<page>.json, for the keys listed below
#   * the English fallback compiled into each page's dist/index.js ("<key>: { title: "...")
#
# It also removes DuckDuckGo's logo, an inline image in the corner of the page shown when a site
# can't be loaded or a tab crashes (pages/errorpage/index.html).
#
# And it renames the browser in the button the injected scripts put on Chrome Web Store pages ("Add to
# DuckDuckGo"), whose strings are compiled into contentScopeIsolated.js, and replaces DuckDuckGo's logo
# there and on the button that skips sponsored content on YouTube.
#
# "DuckDuckGo" becomes "Big Louie" in exactly those strings; DuckDuckGo's services (search,
# subscription, Duck.ai) are left alone. The vendored package itself is never touched.
#
# Run from scripts/embed_llama_framework.sh (an existing build phase, so the Xcode project is
# unchanged). Safe to run more than once. If a listed key is missing, or still says DuckDuckGo
# after patching, the build fails: a content-scope-scripts update changed the page, and
# FORK.md's post-rebase checklist says to update this list.

import json
import os
import re
import sys

NAME = "Big Louie"

PAGES = {
    "new-tab": [
        "stats_noActivity",
        "stats_noActivityAdsAndTrackers",
        "stats_feedCountBlockedSingular",
        "nextStepsList_bringStuff_title",
        "nextStepsList_addAppToDockMac_summary",
        "nextStepsList_defaultApp_title",
        "nextStepsList_defaultApp_summary",
        "nextStepsList_defaultApp_actionText",
        "nextSteps_addAppDockMac_summary",
    ],
    "release-notes": [
        "browserUpToDate",
        "updateBrowser",
        "thankyou",
    ],
    "special-error": [
        "malwareWarningText",
        "phishingWarningText",
        "scamWarningText",
        "sslAdvancedInfoHeading",
    ],
}


def fail(message):
    print(f"error: scweg_patch_web_pages: {message}", file=sys.stderr)
    sys.exit(1)


def patch_locale_file(path, keys):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    changed = False
    for key in keys:
        entry = data.get(key)
        if entry is None:
            # Some languages lag behind English; English itself is checked separately.
            continue
        title = entry.get("title") if isinstance(entry, dict) else entry
        if not isinstance(title, str) or "DuckDuckGo" not in title:
            continue
        new_title = title.replace("DuckDuckGo", NAME)
        if isinstance(entry, dict):
            entry["title"] = new_title
        else:
            data[key] = new_title
        changed = True
    if changed:
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
            f.write("\n")


def check_english(path, keys):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    for key in keys:
        entry = data.get(key)
        if entry is None:
            fail(f"{path}: key '{key}' is gone; update PAGES in this script")
        title = entry.get("title") if isinstance(entry, dict) else entry
        if "DuckDuckGo" in title or NAME not in title:
            fail(f"{path}: key '{key}' wasn't renamed: {title!r}")


def patch_inline_english(path, keys):
    with open(path, encoding="utf-8") as f:
        source = f.read()
    original = source
    for key in keys:
        pattern = re.compile(r'(\b' + re.escape(key) + r': \{\s*title: ")((?:[^"\\]|\\.)*)(")')
        matches = list(pattern.finditer(source))
        if not matches:
            fail(f"{path}: inline English for '{key}' not found; update PAGES in this script")
        for match in reversed(matches):
            title = match.group(2)
            if "DuckDuckGo" in title:
                start, end = match.span(2)
                source = source[:start] + title.replace("DuckDuckGo", NAME) + source[end:]
    if source != original:
        with open(path, "w", encoding="utf-8") as f:
            f.write(source)


# The DuckDuckGo logo on the error page: <img alt="DuckDuckGo" class="watermark" src="data:...">.
WATERMARK = re.compile(r'[ \t]*<img\b[^>]*\bclass="watermark"[^>]*>[ \t]*\n?')
WATERMARK_CONTAINER = 'class="watermark-container"'


def remove_error_page_logo(path):
    if not os.path.isfile(path):
        fail(f"{path} is missing; update remove_error_page_logo in this script")
    with open(path, encoding="utf-8") as f:
        original = f.read()
    source, removed = WATERMARK.subn("", original)
    # The empty container stays, so a second run (nothing left to remove) can tell the page it
    # already patched from one that upstream changed.
    if (not removed and WATERMARK_CONTAINER not in source) or "<img" in source or "<svg" in source:
        fail(f"{path}: the logo markup changed; update remove_error_page_logo in this script")
    if removed:
        with open(path, "w", encoding="utf-8") as f:
            f.write(source)


# The strings of the Chrome Web Store button, one object for each language.
STORE_STRINGS = re.compile(r'"chrome-store-strings\.json":\{[^{}]*\}')
STORE_SCRIPT = "contentScopeIsolated.js"
# DuckDuckGo's logo on what the injected scripts draw, by the variable that holds it, and the plain icon
# that replaces it: a plus sign on the web store button, a play sign on YouTube's "Skip" button.
SCRIPT_LOGOS = {
    "DuckDuckGo_Color_24_default":
        '<svg fill="none" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
        '<path stroke="#FFFFFF" stroke-width="2.5" stroke-linecap="round" d="M12 5v14M5 12h14"/></svg>',
    "DuckDuckGo_Color_16_default":
        '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" xmlns="http://www.w3.org/2000/svg">'
        '<circle cx="8" cy="8" r="8" fill="#454443"/><path fill="#FFFFFF" d="M6.2 4.6v6.8L11.6 8z"/></svg>',
}


def patch_injected_script(path):
    if not os.path.isfile(path):
        fail(f"{path} is missing; update patch_injected_script in this script")
    with open(path, encoding="utf-8") as f:
        original = f.read()
    source = STORE_STRINGS.sub(lambda m: m.group(0).replace("DuckDuckGo", NAME), original)
    for variable, icon in SCRIPT_LOGOS.items():
        logo = re.compile(r"(\bvar " + variable + r" = )'(?:[^'\\]|\\.)*'")
        source, replaced = logo.subn(lambda m: f"{m.group(1)}'{icon}'", source)
        if replaced != 1:
            fail(f"{path}: the logo {variable} changed; update SCRIPT_LOGOS in this script")
    if f'"install":"Add to {NAME}"' not in source:
        fail(f"{path}: the Chrome Web Store button's strings changed; update patch_injected_script in this script")
    if source != original:
        with open(path, "w", encoding="utf-8") as f:
            f.write(source)


def main():
    if len(sys.argv) != 2:
        fail("usage: scweg_patch_web_pages.py <app Resources folder>")
    resources = sys.argv[1]
    pages_root = os.path.join(resources, "ContentScopeScripts_ContentScopeScripts.bundle",
                              "Contents", "Resources", "pages")
    if not os.path.isdir(pages_root):
        # A target without the bundle (helper apps, tests) has nothing to patch.
        return
    for page, keys in PAGES.items():
        page_dir = os.path.join(pages_root, page)
        locales = os.path.join(page_dir, "locales")
        if not os.path.isdir(locales):
            fail(f"{locales} is missing; update PAGES in this script")
        for lang in sorted(os.listdir(locales)):
            locale_file = os.path.join(locales, lang, f"{page}.json")
            if os.path.isfile(locale_file):
                patch_locale_file(locale_file, keys)
        check_english(os.path.join(locales, "en", f"{page}.json"), keys)
        patch_inline_english(os.path.join(page_dir, "dist", "index.js"), keys)
    remove_error_page_logo(os.path.join(pages_root, "errorpage", "index.html"))
    patch_injected_script(os.path.join(os.path.dirname(pages_root), STORE_SCRIPT))
    print("scweg_patch_web_pages: New Tab, Release Notes, error pages and the web store button name Big Louie")


if __name__ == "__main__":
    main()
