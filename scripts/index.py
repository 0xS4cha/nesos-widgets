#!/usr/bin/env python3
"""index.py: checks every widget. With --write, also writes index.json, the list Nesos reads."""
import hashlib
import json
import pathlib
import re
import sys
import unicodedata

ROOT = pathlib.Path(__file__).resolve().parent.parent
COLORS = {"white", "red", "orange", "yellow", "green", "mint", "teal", "cyan", "blue", "indigo", "purple", "pink"}
CATEGORIES = {"Everyday", "Developer", "System", "Home", "Media", "Other"}
LANGUAGES = {"es", "fr"}
LIMITS = {"name": 40, "author": 39, "description": 160}
KEYS = {"name", "author", "description", "icon", "color", "category", "requires", "translations"}


def read(folder):
    problems = []
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,40}", folder.name):
        problems.append("the folder's name must be lowercase letters, digits and dashes")
    scripts = [f for f in folder.iterdir() if f.name not in ("widget.json", "screenshot.png", ".DS_Store")]
    if len(scripts) != 1 or scripts[0].is_symlink() or not scripts[0].is_file() or scripts[0].stem != folder.name:
        return None, problems + [f"expected one script named {folder.name}.<extension>"]
    script = scripts[0]
    if not re.fullmatch(r"\.[a-z]{1,5}", script.suffix):
        problems.append("the script needs a short lowercase extension")
    data = script.read_bytes()
    if len(data) > 64 * 1024:
        problems.append("the script is over 64 KB")
    if not data.startswith(b"#!"):
        problems.append("the script must start with #!")
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        return None, problems + ["the script is not UTF-8 text"]
    for number, line in enumerate(text.split("\n"), 1):
        if any(unicodedata.category(c) in ("Cc", "Cf", "Co", "Cn", "Zl", "Zp") and c != "\t" for c in line):
            problems.append(f"hidden character on line {number}")
        if len(line) > 300:
            problems.append(f"line {number} is too long to review")
    try:
        card = json.loads((folder / "widget.json").read_text("utf-8"))
    except (OSError, ValueError) as error:
        return None, problems + [f"widget.json: {error}"]
    if not isinstance(card, dict):
        return None, problems + ["widget.json must be an object"]
    problems += [f"unknown key: {key}" for key in card.keys() - KEYS]
    for key, limit in LIMITS.items():
        if not isinstance(card.get(key), str) or not 0 < len(card[key]) <= limit:
            problems.append(f"{key} must be a text of 1 to {limit} characters")
    if card.get("category") not in CATEGORIES:
        problems.append("category must be one of " + ", ".join(sorted(CATEGORIES)))
    if card.get("color") not in COLORS:
        problems.append("color must be one of " + ", ".join(sorted(COLORS)))
    if not isinstance(card.get("icon"), str):
        problems.append("icon must be the name of an SF Symbol")
    tools = card.get("requires")
    if not isinstance(tools, list) or not all(isinstance(t, str) and re.fullmatch(r"[A-Za-z0-9._-]+", t) for t in tools):
        problems.append("requires must be a list of command names")
    translations = card.get("translations", {})
    if not isinstance(translations, dict) or not translations.keys() <= LANGUAGES:
        return None, problems + ["translations must have keys among " + ", ".join(sorted(LANGUAGES))]
    for language, words in translations.items():
        if not isinstance(words, dict) or words.keys() != {"name", "description"}:
            problems.append(f"translations.{language} must have a name and a description")
            continue
        for key, text in words.items():
            if not isinstance(text, str) or not 0 < len(text) <= LIMITS[key]:
                problems.append(f"translations.{language}.{key} must be a text of 1 to {LIMITS[key]} characters")
    return {"id": folder.name, **card, "file": script.name, "sha256": hashlib.sha256(data).hexdigest()}, problems


def main():
    widgets, failed = [], False
    for folder in sorted(p for p in (ROOT / "widgets").iterdir() if p.is_dir()):
        widget, problems = read(folder)
        for problem in problems:
            print(f"{folder.name}: {problem}")
        failed = failed or bool(problems)
        widgets.append(widget)
    if failed:
        sys.exit(1)
    print(f"{len(widgets)} widgets checked")
    if "--write" in sys.argv[1:]:
        text = json.dumps({"version": 1, "widgets": widgets}, ensure_ascii=False, indent=2) + "\n"
        (ROOT / "index.json").write_text(text, "utf-8")


main()
