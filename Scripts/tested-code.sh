#!/bin/bash
#
# Which code has passed Scripts/build-and-test.sh on this computer. Sourced by that script, which
# keeps the records, and by Scripts/hooks/pre-commit, which reads them.
#
# Each part's code is named by one hash over the files its tests read. It's the same whether they're
# in the working tree, staged, or in a commit, so a record made before a commit holds after it. The
# records are in .git/transom-tested, a file for each part, with a line for each hash that passed.
#
# Runs in the repository's root, and in macOS's Bash 3.2.

all_parts="scripts runner core apple linux"

# The parts this computer can test.
tested_parts() {
    case "$(uname -s)" in
        Darwin) echo "scripts runner core apple" ;;
        Linux) echo "scripts runner linux" ;;
    esac
}

part_title() {
    case "$1" in
        scripts) echo "the scripts and hooks" ;;
        runner) echo "the runner" ;;
        core) echo "the core" ;;
        apple) echo "the Mac, iPad, and iPhone app" ;;
        linux) echo "the Linux app, with the core" ;;
    esac
}

# Sets `part_paths` to the files the part's tests read.
set_part_paths() {
    case "$1" in
        scripts) part_paths=(Scripts) ;;
        runner) part_paths=(Runner Protocol Languages Scripts/package-runner.sh Scripts/write-third-party-notices.py) ;;
        core) part_paths=(Core Grammars Languages RE2) ;;
        apple) part_paths=(Apple Core Grammars Languages RE2 Protocol Commands Themes Icons/Transom.icon Scripts/bundle-runner.sh Scripts/write-third-party-notices.py Runner/go.mod) ;;
        linux) part_paths=(Linux Core Grammars Languages RE2 Protocol .clang-format .clang-tidy) ;;
        *) echo "error: no part named $1" >&2; return 1 ;;
    esac
    # A release writes its version there, and is then committed without testing everything again.
    part_paths+=(Scripts/build-and-test.sh ':(exclude)*.md' ':(exclude)Apple/Configuration/Version.xcconfig')
}

# Prints the hash of a part's code, given the part and where to read it: `worktree` (tracked or not,
# but never what .gitignore leaves out), `staged`, or a commit.
code_hash() (
    set -euo pipefail
    part="$1" from="$2"
    scratch="$(mktemp -d)"
    trap 'rm -rf "$scratch"' EXIT
    set_part_paths "$part"

    # Git works the hashes out in an index and an object folder of its own, so nothing in .git changes.
    case "$from" in
        staged) ;;
        worktree)
            index="$(git rev-parse --git-path index)"
            [[ ! -f $index ]] || cp -p "$index" "$scratch/index"
            GIT_ALTERNATE_OBJECT_DIRECTORIES="$(cd "$(git rev-parse --git-path objects)" && pwd)"
            mkdir "$scratch/objects"
            export GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_OBJECT_DIRECTORY="$scratch/objects" GIT_INDEX_FILE="$scratch/index"
            # Uncompressed, since the parsers in Grammars/ are large and these copies are thrown away.
            git -c core.looseCompression=0 add --all
            ;;
        *)
            export GIT_INDEX_FILE="$scratch/index"
            git read-tree "$from"
            ;;
    esac
    git ls-files --stage -- "${part_paths[@]}" | git hash-object --stdin
)

records_folder() {
    echo "$(git rev-parse --git-common-dir)/transom-tested"
}

# Whether the part $1 has passed on this computer with the code whose hash is $2.
has_record() {
    grep -q "^$2 " "$(records_folder)/$1" 2>/dev/null
}

add_record() {
    mkdir -p "$(records_folder)"
    has_record "$1" "$2" || echo "$2 $(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$(records_folder)/$1"
}
