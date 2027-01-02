#!/usr/bin/env python3
"""Writes the licenses of the software Transom ships, which those licenses ask to go with every copy:

  runner   the Go modules in the transom binary, in the runner's tarball
  apple    those, and Sparkle, the parsers, and RE2, in the Mac app's About panel

Run it after changing a dependency. Scripts/build-and-test.sh checks both. `apple` reads the copy of
Sparkle that script last built with.

Usage:
  Scripts/write-third-party-notices.py [<part>]...          writes those, or both
  Scripts/write-third-party-notices.py --check [<part>]...  fails if one is out of date
"""

import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FILES = {
    "runner": ROOT / "Runner/ThirdPartyNotices.txt",
    "apple": ROOT / "Apple/Transom/About/ThirdPartyNotices.txt",
}
PINS = ROOT / "Apple/Transom.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
PACKAGES = ROOT / "build/build-and-test/DerivedData/SourcePackages"
LICENSE_NAME = re.compile(r"^(licen[sc]e|copying|notice|patents)", re.IGNORECASE)
RUNNER_TARGETS = [("darwin", "arm64", "1"), ("darwin", "amd64", "1"), ("linux", "amd64", "0"), ("linux", "arm64", "0")]
LISTED = "{{with .Module}}{{if not .Main}}{{.Path}}\t{{.Version}}\t{{.Dir}}{{end}}{{end}}"


def fail(message):
    sys.exit("error: " + message)


def license_in(folder, name):
    files = sorted(file for file in Path(folder).iterdir() if file.is_file() and LICENSE_NAME.match(file.name))
    if not files:
        fail(f"{name} has no license file")
    return "\n\n".join(file.read_text(encoding="utf-8", errors="replace").strip() for file in files)


def notices(intro, entries):
    """Each entry is a name, an address, and a license. Those with the same license share one copy."""
    names = {}
    for name, address, text in sorted(entries, key=lambda entry: entry[0].lower()):
        text = "\n".join(line.rstrip() for line in text.strip().splitlines())
        names.setdefault(text, []).append(f"{name}\n{address}")
    return "\n\n--\n\n".join([intro] + ["\n".join(using) + "\n\n" + text for text, using in names.items()]) + "\n"


def go_modules():
    modules = {}
    for system, processor, cgo in RUNNER_TARGETS:
        listed = subprocess.run(
            ["go", "list", "-deps", "-f", LISTED, "./cmd/transom"], cwd=ROOT / "Runner", check=True,
            env={**os.environ, "GOOS": system, "GOARCH": processor, "CGO_ENABLED": cgo}, stdout=subprocess.PIPE, text=True,
        ).stdout
        for line in filter(None, listed.splitlines()):
            path, version, folder = line.split("\t")
            modules[path] = (f"{path} {version}", "https://pkg.go.dev/" + path, license_in(folder, path))
    # An installed Go doesn't always come with its license, which is the same as its own modules have.
    go = ("Go’s standard library and runtime", "https://go.dev", modules["golang.org/x/sys"][2])
    return [go, *modules.values()]


def parsers():
    entries = []
    for source in json.loads((ROOT / "Grammars/grammars.json").read_text(encoding="utf-8")):
        found = re.match(r"https://(?:codeload\.)?(git\w+\.com)/([^/]+/[^/]+)/", source["url"])
        if not found:
            fail(f"can't tell where {source['name']}'s parser comes from")
        name = "Tree-sitter" if source["name"] == "tree-sitter" else f"Tree-sitter’s parser for {source['name']}"
        text = (ROOT / "Grammars/Licenses" / (source["name"] + ".txt")).read_text(encoding="utf-8")
        entries.append((name, f"https://{found.group(1)}/{found.group(2)}", text))
    return entries


def sparkle():
    pin = next((pin for pin in json.loads(PINS.read_text())["pins"] if pin["identity"] == "sparkle"), None)
    state = PACKAGES / "workspace-state.json"
    if not pin or not state.is_file() or pin["state"]["revision"] not in state.read_text():
        fail("the last build didn't use the project's version of Sparkle. Run Scripts/build-and-test.sh first")
    return ("Sparkle " + pin["state"]["version"], pin["location"], license_in(PACKAGES / "checkouts/Sparkle", "Sparkle"))


def runner():
    return notices("The transom command includes this software by others.", go_modules())


def apple():
    re2 = ("RE2", "https://github.com/google/re2", (ROOT / "RE2/LICENSE").read_text(encoding="utf-8"))
    return notices("Transom includes this software by others.", [*go_modules(), *parsers(), re2, sparkle()])


PARTS = {"runner": runner, "apple": apple}


def main():
    arguments = sys.argv[1:]
    check = arguments[:1] == ["--check"]
    parts = (arguments[1:] if check else arguments) or list(PARTS)
    if any(part not in PARTS for part in parts):
        sys.exit(__doc__[__doc__.index("Usage:"):].rstrip())
    for part in parts:
        path, written = FILES[part], PARTS[part]()
        if not check:
            path.write_text(written, encoding="utf-8")
            print("Wrote", path.relative_to(ROOT))
        elif not path.is_file() or path.read_text(encoding="utf-8") != written:
            fail(f"{path.relative_to(ROOT)} is out of date. Run Scripts/write-third-party-notices.py {part}")


if __name__ == "__main__":
    main()
