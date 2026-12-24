#!/usr/bin/env python3
"""Check that every text in the app has every language.

Looks for missing languages, empty texts and placeholders (%@, %lld, %%) that
do not match the English text. A wrong placeholder can crash the app.

Usage: check-languages.py [catalog.xcstrings ...]
"""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
FILES = [os.path.join(HERE, "../Crisp/Resources", f) for f in ("Localizable.xcstrings", "InfoPlist.xcstrings")]
FORMAT = re.compile(r"%(?:(\d+)\$)?(%|@|l*[diu]|(?:\.\d+)?l*f)")


def placeholders(text: str) -> list:
    found, count = [], 0
    for match in FORMAT.finditer(text):
        if match.group(2) == "%":
            found.append("%%")
            continue
        count += 1
        found.append(f"{match.group(1) or count}{match.group(2)}")
    return sorted(found)


def check(path: str) -> list:
    strings = json.load(open(path, encoding="utf-8"))["strings"]
    entries = {k: v for k, v in strings.items() if k and v.get("shouldTranslate") is not False}
    languages = {lang for v in entries.values() for lang in v.get("localizations", {})} - {"en"}
    problems = []
    for key, info in entries.items():
        texts = {lang: unit.get("stringUnit", {}).get("value", "") for lang, unit in info.get("localizations", {}).items()}
        english = texts.get("en", key)
        # Texts without a placeholder are shown as they are, so a lone % is fine there.
        formatted = any(p != "%%" for p in placeholders(english)) or "%%" in english
        for lang in sorted(languages):
            text = texts.get(lang, "")
            if not text.strip():
                problems.append(f"{lang}: missing: {key!r}")
            elif formatted and placeholders(text) != placeholders(english):
                problems.append(f"{lang}: placeholders differ: {key!r} -> {text!r}")
            elif text.count("\n") != english.count("\n"):
                problems.append(f"{lang}: line breaks differ: {key!r}")
    print(f"{os.path.basename(path)}: {len(entries)} texts, {len(languages)} languages, {len(problems)} problems")
    return problems


if __name__ == "__main__":
    found = [p for path in (sys.argv[1:] or FILES) for p in check(path)]
    print("\n".join(found[:50]))
    sys.exit(1 if found else 0)
