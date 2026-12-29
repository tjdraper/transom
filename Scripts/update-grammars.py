#!/usr/bin/env python3
"""Copies the Tree-sitter parsers in Grammars/grammars.json into Grammars/, exactly as released.

To update one, change its `url`, empty its `archive`, and run this. It downloads each,
refuses one whose checksum differs, fills in an empty `archive`, and lists every file it copied in
Grammars/checksums.txt. Scripts/check-public.py goes by that list.

Usage:
  Scripts/update-grammars.py           downloads and copies
  Scripts/update-grammars.py --check   only checks that the files are the ones listed
"""

import concurrent.futures
import hashlib
import io
import json
import re
import shutil
import subprocess
import sys
import tarfile
import urllib.request
from pathlib import Path, PurePosixPath

FOLDER = Path(__file__).resolve().parent.parent / "Grammars"
CHECKSUMS = FOLDER / "checksums.txt"
HEADER = FOLDER / "Parsers/include/TransomGrammars.h"
COPIED = ["TreeSitter", "Parsers", "Licenses"]


def sha256(contents):
    return hashlib.sha256(contents).hexdigest()


def download(grammar):
    with urllib.request.urlopen(grammar["url"], timeout=100) as response:
        archive = response.read()
    checksum = sha256(archive)
    if grammar["archive"] not in ("", checksum):
        raise SystemExit(f"error: {grammar['name']} has the checksum {checksum}, not {grammar['archive']}")
    return checksum, files_in(archive)


def files_in(archive):
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        contents = {member.name.removeprefix("./"): tar.extractfile(member).read() for member in tar if member.isfile()}
    # Archives of a commit hold one folder, and those of a release don't.
    if not any("/" not in name for name in contents):
        contents = {name.split("/", 1)[1]: data for name, data in contents.items()}
    return contents


def resolved(path):
    parts = []
    for part in PurePosixPath(path).parts:
        if part == "..":
            parts.pop()
        elif part != ".":
            parts.append(part)
    return "/".join(parts)


def needed(grammar, files):
    """The sources, and everything of the grammar's own that they include."""
    found, waiting = set(), [*grammar["sources"], *grammar.get("headers", [])]
    while waiting:
        path = waiting.pop()
        if path in found:
            continue
        found.add(path)
        for opening, name in re.findall(rb'^\s*#\s*include\s*(["<])([^">]+)', files[path], re.MULTILINE):
            folders = [str(PurePosixPath(path).parent), *grammar.get("search", [])]
            candidates = [resolved(f"{folder}/{name.decode()}") for folder in folders]
            present = [candidate for candidate in candidates if candidate in files]
            if not present and opening == b'"':
                raise SystemExit(f"error: {grammar['name']} includes {name.decode()}, which it doesn't have")
            waiting += present[:1]
    return found


def copy(grammar, files):
    is_runtime = "symbols" not in grammar
    folder = FOLDER / ("TreeSitter" if is_runtime else f"Parsers/{grammar['name']}")
    for path in needed(grammar, files):
        target = folder / (path.removeprefix("lib/") if is_runtime else path)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(files[path])
    license_name = next(name for name in sorted(files) if re.fullmatch(r"(?i)(licen[sc]e|copying)(\.\w+)?", name))
    (FOLDER / "Licenses" / f"{grammar['name']}.txt").write_bytes(files[license_name])


def header(grammars):
    symbols = sorted(symbol for grammar in grammars for symbol in grammar.get("symbols", []))
    declarations = "\n".join(f"const TSLanguage* tree_sitter_{symbol}(void);" for symbol in symbols)
    return f"""// Made by Scripts/update-grammars.py.
#pragma once

#ifdef __cplusplus
extern "C" {{
#endif

typedef struct TSLanguage TSLanguage;

{declarations}

#ifdef __cplusplus
}}
#endif
"""


def listing():
    paths = sorted(path for name in COPIED for path in (FOLDER / name).rglob("*") if path.is_file() and path != HEADER)
    return "".join(f"{sha256(path.read_bytes())}  {path.relative_to(FOLDER)}\n" for path in paths)


def update():
    grammars = json.loads((FOLDER / "grammars.json").read_text(encoding="utf-8"))
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        downloads = list(pool.map(download, grammars))
    # Only once every download has arrived and matched.
    for name in COPIED:
        shutil.rmtree(FOLDER / name, ignore_errors=True)
    (FOLDER / "Licenses").mkdir()
    for grammar, (checksum, files) in zip(grammars, downloads):
        grammar["archive"] = checksum
        copy(grammar, files)
    HEADER.parent.mkdir()
    HEADER.write_text(header(grammars), encoding="utf-8")
    (FOLDER / "grammars.json").write_text(json.dumps(grammars, indent=2) + "\n", encoding="utf-8")
    subprocess.run([Path(__file__).with_name("check-public.py"), "everything"], cwd=FOLDER, check=True)
    CHECKSUMS.write_text(listing(), encoding="utf-8")


def check():
    grammars = json.loads((FOLDER / "grammars.json").read_text(encoding="utf-8"))
    is_same = listing() == CHECKSUMS.read_text(encoding="utf-8") and HEADER.read_text(encoding="utf-8") == header(grammars)
    if not is_same:
        print("error: Grammars/ isn't what Scripts/update-grammars.py made. Run it again.", file=sys.stderr)
    return 0 if is_same else 1


if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        sys.exit(check())
    if sys.argv[1:]:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    update()
