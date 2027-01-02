#!/usr/bin/env python3
"""Puts the apps' half of each module in Languages/ into the core, as Core/src/Languages/LanguageTable.cpp.

Run it after changing a module.json or a .scm file. The core can't read them when it runs, since on an
iPad there's nowhere it could count on finding them.

Usage:
  Scripts/embed-languages.py           writes the file
  Scripts/embed-languages.py --check   only checks that it's up to date
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LANGUAGES = ROOT / "Languages"
TABLE = ROOT / "Core/src/Languages/LanguageTable.cpp"
QUERIES = ["highlights", "injections", "folds"]

FIELDS = {
    "name", "extensions", "fileNames", "interpreters", "aliases", "grammar", "parts", "lineComment", "blockComment",
    "brackets", "quotes", "indentAfter", "indentWords", "outdentWords", "hasTags", "indentationMatters", "statementEnd",
    "blockStarts", "blockEnds",
}


def query(path):
    """A query, with each `; include <path>` line replaced by the file it names."""
    lines = []
    for line in path.read_text(encoding="utf-8").splitlines():
        included = re.fullmatch(r"; include (\S+)", line)
        if included:
            lines += query(path.parent / included.group(1))
        elif line.strip() and not line.lstrip().startswith(";"):
            lines.append(line.rstrip())
    return lines


def raw(lines):
    text = "\n".join(lines)
    if ')scm"' in text:
        raise SystemExit("error: a query holds the end of a C++ raw string")
    # Compilers have to take strings this long, and no longer.
    pieces = [text[start : start + 60000] for start in range(0, len(text), 60000)] or [""]
    return "\n".join(f'R"scm({piece})scm"' for piece in pieces)


def quoted(text):
    return json.dumps(text, ensure_ascii=True)


def grammar(identifier, symbol, folder):
    queries = [folder / f"{name}.scm" for name in QUERIES]
    texts = [raw(query(path)) if path.is_file() else '""' for path in queries]
    return "    {" + ",\n     ".join([quoted(identifier), f"tree_sitter_{symbol}", *texts]) + "},"


def pair(values):
    return "{" + ", ".join(quoted(value) for value in values) + "}"


def main():
    grammars, lists, languages = [], [], []

    def listed(values, kind="std::string_view"):
        if not values:
            return "{}"
        lists.append(f"constexpr {kind} kList{len(lists)}[] = {{{', '.join(values)}}};")
        return f"kList{len(lists) - 1}"

    for manifest in sorted(LANGUAGES.glob("*/module.json")):
        folder = manifest.parent
        module = json.loads(manifest.read_text(encoding="utf-8"))
        unknown = module.keys() - FIELDS
        if unknown or "grammar" not in module:
            raise SystemExit(f"error: {manifest} has unknown fields, or no grammar: {sorted(unknown)}")
        names = [listed([quoted(value) for value in module.get(field, [])])
                 for field in ["extensions", "fileNames", "interpreters", "aliases"]]
        pairs = listed([pair(value) for value in module.get("brackets", [])], "Pair")
        words = [listed([quoted(value) for value in module.get(field, [])])
                 for field in ["quotes", "indentAfter", "indentWords", "outdentWords", "blockStarts", "blockEnds"]]
        flags = ["true" if module.get(field) else "false" for field in ["hasTags", "indentationMatters"]]
        languages.append("    {" + ", ".join([
            quoted(folder.name), quoted(module["name"]), *names,
            quoted(module.get("lineComment", "")), quoted(module.get("statementEnd", "")), pair(module.get("blockComment", ["", ""])), pairs, *words, str(len(grammars)), *flags,
        ]) + "},")
        grammars.append(grammar(folder.name, module["grammar"], folder))
        for part, symbol in module.get("parts", {}).items():
            grammars.append(grammar(f"{folder.name}-{part}", symbol, folder / part))

    table = "\n".join([
        "// Made from Languages/ by Scripts/embed-languages.py.",
        "// clang-format off",
        "// NOLINTBEGIN(modernize-raw-string-literal): an escape in a short string is as easy to read.",
        '#include "LanguageTable.h"',
        "",
        "#include <TransomGrammars.h>",
        "",
        "namespace transom {",
        "",
        "namespace {",
        "",
        *lists,
        "",
        "constexpr GrammarSource kGrammars[] = {",
        *grammars,
        "};",
        "",
        "constexpr LanguageInfo kLanguages[] = {",
        *languages,
        "};",
        "",
        "} // namespace",
        "",
        "std::span<const GrammarSource> grammarSources() {",
        "    return kGrammars;",
        "}",
        "",
        "std::span<const LanguageInfo> languageTable() {",
        "    return kLanguages;",
        "}",
        "",
        "} // namespace transom",
        "// NOLINTEND(modernize-raw-string-literal)",
        "",
    ])
    if sys.argv[1:] == ["--check"]:
        if not TABLE.is_file() or TABLE.read_text(encoding="utf-8") != table:
            print("error: Languages/ changed. Run Scripts/embed-languages.py.", file=sys.stderr)
            return 1
        return 0
    TABLE.write_text(table, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
