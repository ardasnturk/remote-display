#!/usr/bin/env python3
"""Builds the string catalogs from the Swift sources and scripts/l10n/<lang>.json.

    python3 scripts/l10n.py          write the catalogs
    python3 scripts/l10n.py --check  fail if a string has no translation, or a translation is unused
    python3 scripts/l10n.py --list   print every key

One translation table per language serves all catalogs:
  Sources/RemoteDisplayClient   L("…") calls        → its Resources/Localizable.xcstrings (bundle .module)
  RemoteDisplayiOS, RemoteDisplayMac (SwiftUI)      → each with RemoteDisplayShared, <app>/Resources/Localizable.xcstrings
  Info.plist usage descriptions                     → <app>/Resources/InfoPlist.xcstrings
"""
import glob
import json
import os
import plistlib
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANGUAGES = ["de", "es", "fr", "it", "ja", "ko", "pt-BR", "tr", "zh-Hans"]
APP_CONTEXT = re.compile(
    r'(?:\b(?:Text|Button|Label|Toggle|Section|Picker|LabeledContent|ProgressView|ContentUnavailableView|DisclosureGroup|Menu|Link|Window|MenuBarExtra|GroupBox)\(\s*'
    r'|String\(localized:\s*|title:\s*|help:\s*|description: Text\(|\b(?:row|column)\(|detail: |\.help\(|\.navigationTitle\(|\? "|: ")$'
)
CLIENT_CONTEXT = re.compile(r'\bL\(\s*$|\? L\("$')
SKIP = {"Remote Display", "60 fps", "30 fps", "Mac", "⌘%@"}
PLIST_KEYS = ["NSCameraUsageDescription", "NSFaceIDUsageDescription", "NSLocalNetworkUsageDescription"]

CATALOGS = [
    (["Sources/RemoteDisplayClient"], CLIENT_CONTEXT, "Sources/RemoteDisplayClient/Resources/Localizable.xcstrings"),
    (["RemoteDisplayiOS", "RemoteDisplayShared"], APP_CONTEXT, "RemoteDisplayiOS/Resources/Localizable.xcstrings"),
    (["RemoteDisplayMac", "RemoteDisplayShared"], APP_CONTEXT, "RemoteDisplayMac/Resources/Localizable.xcstrings"),
]
PLISTS = [
    ("RemoteDisplayiOS/Resources/Info.plist", "RemoteDisplayiOS/Resources/InfoPlist.xcstrings"),
    ("RemoteDisplayMac/Resources/Info.plist", "RemoteDisplayMac/Resources/InfoPlist.xcstrings"),
]


def literals(source):
    """Yields (text before the literal, literal). Interpolations become %@."""
    i = 0
    while i < len(source):
        if source[i] != '"':
            if source.startswith("//", i):
                i = source.find("\n", i)
                if i < 0:
                    return
            i += 1
            continue
        if source.startswith('"""', i):
            i = source.find('"""', i + 3) + 3
            continue
        start, i, out = i, i + 1, ""
        while i < len(source):
            c = source[i]
            if c == "\\" and source[i + 1] == "(":
                depth, i = 1, i + 2
                while depth:
                    depth += {"(": 1, ")": -1}.get(source[i], 0)
                    i += 1
                out += "%@"
                continue
            if c == "\\":
                out += {"n": "\n", "t": "\t"}.get(source[i + 1], source[i + 1])
                i += 2
                continue
            if c == '"' or c == "\n":
                break
            out += c
            i += 1
        yield source[max(0, start - 60):start], out
        i += 1


def keys(folder, context):
    found = set()
    for path in glob.glob(os.path.join(ROOT, folder, "**", "*.swift"), recursive=True):
        source = open(path, encoding="utf-8").read()
        for before, text in literals(source):
            if not text.strip() or text in SKIP or "verbatim:" in before[-12:]:
                continue
            if any(marker in before[-14:] for marker in ("systemName:", "systemImage:", ".value(", "forKey:", "named:")):
                continue
            if re.fullmatch(r"[A-Za-z0-9.\-_/]+(\.[A-Za-z0-9.\-_/]+)+", text) or text.startswith(("com.", "--", "http")):
                continue
            if context.search(before):
                found.add(text)
    return found


def plist_keys(path):
    info = plistlib.load(open(os.path.join(ROOT, path), "rb"))
    return {info[k]: k for k in PLIST_KEYS if k in info}


def catalog(entries, tables):
    strings = {}
    for key, english in entries:
        localizations = {l: {"stringUnit": {"state": "translated", "value": tables[l][english]}} for l in LANGUAGES if english in tables[l]}
        if key != english:
            localizations["en"] = {"stringUnit": {"state": "translated", "value": english}}
        strings[key] = {"extractionState": "manual", "localizations": localizations}
    return {"sourceLanguage": "en", "strings": strings, "version": "1.0"}


def main():
    wanted = {}
    for folders, context, output in CATALOGS:
        wanted[output] = [(k, k) for k in sorted(set().union(*(keys(folder, context) for folder in folders)))]
    for plist, output in PLISTS:
        wanted[output] = sorted((key, text) for text, key in plist_keys(plist).items())
    english = sorted({text for entries in wanted.values() for _, text in entries})
    if "--list" in sys.argv:
        print(json.dumps(english, ensure_ascii=False, indent=0))
        return
    tables = {}
    for language in LANGUAGES:
        path = os.path.join(ROOT, "scripts", "l10n", f"{language}.json")
        tables[language] = json.load(open(path, encoding="utf-8")) if os.path.exists(path) else {}
    missing = [(l, k) for l in LANGUAGES for k in english if k not in tables[l]]
    unused = [(l, k) for l in LANGUAGES for k in tables[l] if k not in english]
    if "--check" in sys.argv:
        for language, key in (missing + unused)[:30]:
            print(f"{'missing' if (language, key) in missing else 'unused'} {language}: {key}")
        print(f"{len(english)} keys, {len(missing)} missing, {len(unused)} unused")
        sys.exit(1 if missing or unused else 0)
    for output, entries in wanted.items():
        with open(os.path.join(ROOT, output), "w", encoding="utf-8") as f:
            json.dump(catalog(entries, tables), f, ensure_ascii=False, indent=2, sort_keys=True)
            f.write("\n")
    print(f"{len(english)} keys, {len(missing)} missing")


main()
