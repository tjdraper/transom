#!/usr/bin/env python3
"""Copies RE2 into RE2/, exactly as released, from what RE2/source.json names.

To update it, change its `url`, empty its `archive`, and run this. It refuses a download whose
checksum differs, fills in an empty `archive`, and lists every file it copied in RE2/checksums.txt.

Usage:
  Scripts/update-re2.py           downloads and copies
  Scripts/update-re2.py --check   only checks that the files are the ones listed
"""

import hashlib
import io
import json
import re
import shutil
import sys
import tarfile
import urllib.request
from pathlib import Path

FOLDER = Path(__file__).resolve().parent.parent / "RE2"
CHECKSUMS = FOLDER / "checksums.txt"
COPIED = ["re2", "util", "LICENSE"]
# What finds many patterns at once, and what only its own tests use.
LEFT_OUT = re.compile(r"re2/(filtered_re2|prefilter|prefilter_tree|set)\.|util/(benchmark|fuzz|malloc_counter|pcre|test)\.")
WANTED = re.compile(r"(re2|util)/[^/]+\.(cc|h)|LICENSE")


def sha256(contents):
    return hashlib.sha256(contents).hexdigest()


def listing():
    paths = sorted(path for name in COPIED for path in [FOLDER / name, *(FOLDER / name).rglob("*")] if path.is_file())
    return "".join(f"{sha256(path.read_bytes())}  {path.relative_to(FOLDER)}\n" for path in paths)


def update():
    source = json.loads((FOLDER / "source.json").read_text(encoding="utf-8"))
    with urllib.request.urlopen(source["url"], timeout=100) as response:
        archive = response.read()
    checksum = sha256(archive)
    if source["archive"] not in ("", checksum):
        raise SystemExit(f"error: RE2 has the checksum {checksum}, not {source['archive']}")
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        files = {member.name.split("/", 1)[1]: tar.extractfile(member).read() for member in tar if member.isfile()}
    for name in ["re2", "util"]:
        shutil.rmtree(FOLDER / name, ignore_errors=True)
        (FOLDER / name).mkdir()
    for path, contents in files.items():
        if WANTED.fullmatch(path) and not LEFT_OUT.match(path):
            (FOLDER / path).write_bytes(contents)
    source["archive"] = checksum
    (FOLDER / "source.json").write_text(json.dumps(source, indent=2) + "\n", encoding="utf-8")
    CHECKSUMS.write_text(listing(), encoding="utf-8")


def check():
    is_same = listing() == CHECKSUMS.read_text(encoding="utf-8")
    if not is_same:
        print("error: RE2/ isn't what Scripts/update-re2.py made. Run it again.", file=sys.stderr)
    return 0 if is_same else 1


if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        sys.exit(check())
    if sys.argv[1:]:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    update()
