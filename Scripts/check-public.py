#!/usr/bin/env python3
"""Refuses what a public repository can't hold: secrets, Apple team IDs, this computer's signing
settings, and the names listed under "Names to keep out" in Plans/Local.md.

Usage:
  Scripts/check-public.py staged            what the next commit adds
  Scripts/check-public.py message <file>    a commit message
  Scripts/check-public.py files             every file Git tracks or would add
  Scripts/check-public.py everything        the same, with the parsers that `files` leaves out

The parsers in Grammars/ would take minutes to read each time. Scripts/update-grammars.py checks them
as it adds them, and the others pass over each one that's still what it listed in checksums.txt.

It says where a problem is and what kind, and never prints a secret. A value that only
looks like a password can have `not a secret` on its line. Nothing excuses a known kind of key.
"""

import concurrent.futures
import hashlib
import math
import os
import re
import subprocess
import sys
from pathlib import Path

KNOWN_SECRETS = [
    ("a private key", r"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY(?: BLOCK)?-----"),
    ("an AWS key", r"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b"),
    ("a GitHub token", r"\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{40,})"),
    ("a GitLab token", r"\bglpat-[A-Za-z0-9_-]{20,}"),
    ("a Slack token", r"\bxox[abeprs]-[A-Za-z0-9-]{10,}"),
    ("an Anthropic or OpenAI key", r"\bsk-(?:ant-|proj-)?[A-Za-z0-9_-]{32,}"),
    ("a Stripe key", r"\b[rs]k_live_[A-Za-z0-9]{16,}"),
    ("a Google key", r"\bAIza[A-Za-z0-9_-]{35}"),
    ("an npm token", r"\bnpm_[A-Za-z0-9]{36}"),
    ("a signed web token", r"\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"),
    ("a password in a URL", r"\b[a-z][a-z0-9+.-]*://[^\s/:@$<{]+:[^\s/:@$<{]{6,}@"),
]

SECRET_NAME = r"(?:password|passwd|passphrase|secret|token|api[_-]?key|private[_-]?key|signing[_-]?key|credentials?)"
SECRET_VALUE = r"([A-Za-z0-9+/_=.~!@#%^&*-]{12,})"
ASSIGNED_SECRETS = [
    re.compile(rf"(?i){SECRET_NAME}\w*[\"']?\s*(?::=|=>|[:=])\s*[\"'`]{SECRET_VALUE}[\"'`]"),
    # As in an .env or .xcconfig file, where values have no quotes.
    re.compile(rf"^\s*(?:export\s+)?[A-Z0-9_]*(?i:{SECRET_NAME})[A-Z0-9_]*\s*=\s*{SECRET_VALUE}\s*$"),
]

TEAM_IDS = [
    re.compile(
        r"(?:DEVELOPMENT_TEAM|DevelopmentTeam|TeamIdentifier|teamID|TEAM_ID)"
        r"(?:\[[^\]]*\])?(?:</key>\s*<string>|[\"'\s:=]+)([A-Z0-9]{10})\b"
    ),
    re.compile(r"(?:Developer ID \w+|Apple Development|Apple Distribution)[^()\n]*\(([A-Z0-9]{10})\)"),
]

SECRET_FILES = re.compile(
    r"(?i)(?:^|/)(?:\.env(?:\.(?!example$|template$)[^/]+)?|id_(?:rsa|ecdsa|ed25519)|[^/]+\.(?:p8|p12|pfx|pem|key|keychain-db|"
    r"mobileprovision|provisionprofile|local\.xcconfig|local\.env))$|(?:^|/)Plans/Local\.md$"
)

CHECKSUMS = "Grammars/checksums.txt"

# Below this, a name is likely to turn up inside other words, such as "art" in "start".
SHORTEST_NAME_FOUND_ANYWHERE = 6


def git(*arguments):
    return subprocess.run(["git", *arguments], check=True, stdout=subprocess.PIPE).stdout


def git_text(*arguments):
    return git(*arguments).decode("utf-8", "replace")


def looks_random(value):
    if not (re.search(r"\d", value) and re.search(r"[A-Za-z]", value)):
        return False
    counts = [value.count(character) for character in set(value)]
    return -sum(count / len(value) * math.log2(count / len(value)) for count in counts) >= 3.2


class PrivateNotes:
    """What only this computer knows to look for, from files Git ignores."""

    def __init__(self, root):
        # A worktree has no copy of the ignored files, so look in the main checkout too.
        common = Path(root, git_text("rev-parse", "--git-common-dir").strip()).resolve()
        self.folders = [Path(root), common.parent]
        notes = self.read("Plans/Local.md")
        self.has_names = notes is not None
        self.names = self.names_in(notes or "")
        self.settings = self.settings_in(self.read("Apple/Configuration/Signing.local.xcconfig") or "")

    def read(self, path):
        for folder in self.folders:
            if (folder / path).is_file():
                return (folder / path).read_text(encoding="utf-8")
        return None

    @staticmethod
    def names_in(notes):
        section = re.search(r"^## Names to keep out\s*\n(.*?)(?=^## |\Z)", notes, re.MULTILINE | re.DOTALL)
        if not section:
            return []
        names = re.split(r"[,\n]", section.group(1))
        return [name.strip().strip("`*- ") for name in names if name.strip().strip("`*- ")]

    @staticmethod
    def settings_in(config):
        settings = re.findall(r"^\s*(DEVELOPMENT_TEAM|BUNDLE_ID_PREFIX)\s*=\s*([^\s/;]+)", config, re.MULTILINE)
        kinds = {"DEVELOPMENT_TEAM": "your team ID", "BUNDLE_ID_PREFIX": "your bundle ID prefix"}
        return [(kinds[setting], value) for setting, value in settings]


def has_name(text, name):
    pattern = re.sub("['’]", "['’]", re.escape(name))
    if len(name) >= SHORTEST_NAME_FOUND_ANYWHERE:
        return re.search(pattern, text, re.IGNORECASE) is not None
    for match in re.finditer(pattern, text, re.IGNORECASE):
        before = text[match.start() - 1 : match.start()]
        after = text[match.end() : match.end() + 1]
        found = match.group()
        # A new word also starts at a capital, as in "myName" and "NameKit".
        starts = not before.isalpha() or (before.islower() and found[0].isupper())
        ends = not after.isalpha() or (after.isupper() and found[-1].islower())
        if starts and ends:
            return True
    return False


def problems_in(text, notes, is_binary=False):
    problems = [kind for kind, pattern in KNOWN_SECRETS if re.search(pattern, text)]
    if "not a secret" not in text:
        for pattern in ASSIGNED_SECRETS:
            if any(looks_random(match.group(1)) for match in pattern.finditer(text)):
                problems.append("what looks like a secret")
                break
    if any(re.search(r"\d", match.group(1)) for pattern in TEAM_IDS for match in pattern.finditer(text)):
        problems.append("a team ID")
    problems += [kind for kind, value in notes.settings if value in text]
    for name in notes.names:
        # A short name turns up by chance in an image's bytes.
        if is_binary and len(name) < SHORTEST_NAME_FOUND_ANYWHERE:
            continue
        if has_name(text, name):
            problems.append(f"the name “{name}”, which Plans/Local.md keeps out")
    return problems


def check_lines(where, lines, notes, is_binary=False):
    return [
        f"{where}:{number}: {problem}"
        for number, line in lines
        for problem in problems_in(line, notes, is_binary)
    ]


def check_path(path, notes):
    found = [f"{path}: a file that holds secrets or private settings"] if SECRET_FILES.search(path) else []
    return found + [f"{path}: its name has {problem}" for problem in problems_in(path, notes)]


def checked_before(checksums):
    listed = (line.split("  ", 1) for line in checksums.splitlines())
    return {f"Grammars/{path}": checksum for checksum, path in listed}


def staged(notes):
    found = []
    changed = git_text("diff", "--cached", "--name-only", "--no-renames", "--diff-filter=ACMT", "-z")
    has_checksums = git("ls-files", "--", f":(top,literal){CHECKSUMS}")
    parsers = checked_before(git_text("show", f":{CHECKSUMS}")) if has_checksums else {}
    for path in filter(None, changed.split("\0")):
        found += check_path(path, notes)
        if path in parsers and hashlib.sha256(git("show", f":{path}")).hexdigest() == parsers[path]:
            continue
        diff = git_text(
            "diff", "--cached", "--unified=0", "--text", "--no-color", "--no-ext-diff", "--no-textconv",
            "--no-renames", "--", f":(top,literal){path}",
        )
        found += check_lines(path, added_lines(diff), notes, is_binary="\0" in diff)
    return found


def added_lines(diff):
    number = None
    for line in diff.split("\n"):
        hunk = re.match(r"@@ -\S+ \+(\d+)", line)
        if hunk:
            number = int(hunk.group(1))
        elif number is not None and line.startswith("+"):
            yield number, line[1:]
            number += 1


def message(path, notes):
    lines = Path(path).read_text(encoding="utf-8", errors="replace").split("\n")
    kept = []
    for number, line in enumerate(lines, 1):
        # `git commit --verbose` puts the diff below this line, and leaves it out of the message.
        if re.match(r"^. -+ >8 -+$", line):
            break
        if not line.startswith("#"):
            kept.append((number, line))
    return check_lines("commit message", kept, notes)


def files(root, notes, is_everything=False):
    listed = git_text("-C", root, "ls-files", "--cached", "--others", "--exclude-standard", "-z")
    paths = sorted(set(filter(None, listed.split("\0"))))
    checksums = Path(root, CHECKSUMS)
    parsers = checked_before(checksums.read_text(encoding="utf-8")) if checksums.is_file() and not is_everything else {}
    if not is_everything:
        return [problem for path in paths for problem in check_file(root, path, notes, parsers)]
    with concurrent.futures.ProcessPoolExecutor() as pool:
        checks = [pool.submit(check_file, root, path, notes, parsers) for path in paths]
        return [problem for check in checks for problem in check.result()]


def check_file(root, path, notes, parsers):
    file = Path(root, path)
    found = check_path(path, notes)
    if file.is_symlink():
        return found + check_lines(path, [(1, os.readlink(file))], notes)
    if not file.is_file():
        return found
    contents = file.read_bytes()
    if path in parsers and hashlib.sha256(contents).hexdigest() == parsers[path]:
        return found
    text = contents.decode("utf-8", "replace")
    return found + check_lines(path, enumerate(text.split("\n"), 1), notes, is_binary="\0" in text)


def main(arguments):
    root = git_text("rev-parse", "--show-toplevel").rstrip("\n")
    notes = PrivateNotes(root)
    if arguments == ["staged"]:
        found = staged(notes)
    elif len(arguments) == 2 and arguments[0] == "message":
        found = message(arguments[1], notes)
    elif arguments in (["files"], ["everything"]):
        found = files(root, notes, is_everything=arguments == ["everything"])
    else:
        print(__doc__, file=sys.stderr)
        return 2
    if not notes.has_names:
        print("note: Plans/Local.md is missing, so no private names were looked for", file=sys.stderr)
    if found:
        for problem in found:
            print(f"error: {problem}", file=sys.stderr)
        print("This can't go in a public repository.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
