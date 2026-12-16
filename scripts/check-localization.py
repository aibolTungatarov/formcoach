#!/usr/bin/env python3
"""Checks that every string in the code has an English translation in the String Catalogs.

Build the app first with SWIFT_EMIT_LOC_STRINGS=YES, then run:
    scripts/check-localization.py <derived data folder>
"""
import glob
import json
import re
import sys

root = sys.argv[1] if len(sys.argv) > 1 else "DerivedData"
used = {}
for path in glob.glob(f"{root}/**/*.stringsdata", recursive=True):
    with open(path) as file:
        for table, entries in json.load(file).get("tables", {}).items():
            for entry in entries:
                used.setdefault(table, set()).add(entry["key"])
if not used:
    sys.exit(f"No extracted strings in {root}: build with SWIFT_EMIT_LOC_STRINGS=YES first")


def specifiers(text):
    """Format arguments without their order, e.g. ['@', 'lld']."""
    return sorted(re.findall(r"%(?:\d+\$)?(@|lld|\$\{\w+\})", text))


def values(localization):
    if "stringUnit" in localization:
        return [localization["stringUnit"]["value"]]
    if "stringSet" in localization:
        return localization["stringSet"]["values"]
    return [form["stringUnit"]["value"] for form in localization["variations"]["plural"].values()]


problems = []
for table in ("Localizable", "AppShortcuts"):
    with open(f"Localization/{table}.xcstrings") as file:
        strings = json.load(file)["strings"]
    problems += [f"{table}: not in the catalog: {key}" for key in sorted(used.get(table, set()) - strings.keys())]
    for key, entry in strings.items():
        if entry.get("shouldTranslate") is False:
            continue
        english = entry.get("localizations", {}).get("en")
        if english is None:
            problems.append(f"{table}: no English: {key}")
        elif any(not value or specifiers(value) != specifiers(key) for value in values(english)):
            problems.append(f"{table}: arguments differ: {key}")

print("\n".join(problems) or f"All {sum(map(len, used.values()))} strings are translated")
sys.exit(1 if problems else 0)
