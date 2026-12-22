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
KEYS = {"name", "author", "description", "icon", "color", "category", "requires", "contacts", "options", "translations"}
EXAMPLES = {"en": "example.json", "es": "example.es.json", "fr": "example.fr.json"}
OPTION_TYPES = {"text", "choice", "list", "dates", "zones", "secret"}
HOST = r"[a-z0-9-]+(?:\.[a-z0-9-]+)+"


def is_text(value, limit):
    """A text, or one for each language, English included."""
    if isinstance(value, dict) and not ("en" in value and value.keys() <= LANGUAGES | {"en"}):
        return False
    texts = value.values() if isinstance(value, dict) else [value]
    return all(isinstance(t, str) and 0 < len(t) <= limit for t in texts)


def check_options(options, script):
    if not isinstance(options, list) or len(options) > 6:
        return ["options must be a list of 6 at most"]
    problems, seen = [], set()
    for option in options:
        name = option.get("id") if isinstance(option, dict) else None
        if not isinstance(name, str) or not re.fullmatch(r"[A-Z][A-Z0-9_]{0,30}", name) or name in seen:
            problems.append("each option needs its own id, in capital letters")
            continue
        seen.add(name)
        problems += [f"option {name}: unknown key: {key}" for key in option.keys() - {"id", "type", "title", "help", "default", "choices"}]
        if option.get("type") not in OPTION_TYPES:
            problems.append(f"option {name}: type must be one of " + ", ".join(sorted(OPTION_TYPES)))
        if not is_text(option.get("title"), 40) or not is_text(option.get("help", "-"), 160):
            problems.append(f"option {name}: title and help must be texts of 1 to 40 and 160 characters")
        if not isinstance(option.get("default"), str) or len(option["default"]) > 1000:
            problems.append(f"option {name}: default must be a text")
        if option.get("type") == "secret" and option.get("default") != "":
            problems.append(f"option {name}: a secret has no default")
        choices = option.get("choices", [])
        if not isinstance(choices, list) or len(choices) > 40 or not all(
            isinstance(c, dict) and c.keys() <= {"value", "title"} and isinstance(c.get("value"), str)
            and is_text(c["value"], 80) and is_text(c.get("title", "-"), 40) for c in choices
        ):
            problems.append(f"option {name}: choices must have a value, and a title if you like")
        elif option.get("type") == "choice" and option.get("default") not in [c["value"] for c in choices]:
            problems.append(f"option {name}: default must be one of the choices")
        if not re.search(rf"NESOS_OPTION_{name}\b", script):
            problems.append(f"option {name}: the script never reads NESOS_OPTION_{name}")
    return problems


def check_contacts(contacts, script):
    if not isinstance(contacts, list) or not all(isinstance(c, str) and re.fullmatch(HOST, c) for c in contacts):
        return ["contacts must be the list of sites the script calls, such as api.example.com"]
    code = "\n".join(line for line in script.split("\n") if not line.lstrip().startswith("#"))
    # A link to click is not a call. The person who reviews checks the rest.
    code = re.sub(r'url: *"https?://[^"]*"', "", code)
    used = set(re.findall(r"https?://(" + HOST + ")", code))
    return [f"the script calls {host}: add it to contacts" for host in sorted(used - set(contacts))]


def read_examples(folder, problems):
    examples = {}
    for language, name in EXAMPLES.items():
        try:
            text = (folder / name).read_text("utf-8")
            if len(text) > 8 * 1024:
                raise ValueError("over 8 KB")
            examples[language] = json.loads(text)
            if not isinstance(examples[language], dict):
                raise ValueError("not an object")
        except FileNotFoundError:
            if language == "en":
                problems.append("add example.json, what the script prints with invented data")
        except (OSError, ValueError) as error:
            problems.append(f"{name}: {error}")
    return examples


def read(folder):
    problems = []
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,40}", folder.name):
        problems.append("the folder's name must be lowercase letters, digits and dashes")
    scripts = [f for f in folder.iterdir() if f.name not in ("widget.json", ".DS_Store", *EXAMPLES.values())]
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
    problems += check_contacts(card.get("contacts"), text)
    problems += check_options(card.get("options", []), text)
    examples = read_examples(folder, problems)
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
    return {"id": folder.name, **card, "examples": examples, "file": script.name, "sha256": hashlib.sha256(data).hexdigest()}, problems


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
