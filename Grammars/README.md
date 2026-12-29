# Grammars

[Tree-sitter](https://tree-sitter.github.io) and a parser for each language Transom highlights, copied exactly as their authors released them, for the core and nothing else. What Transom does with them, such as which word gets which color, is in [`Languages/`](../Languages/README.md).

- `grammars.json` says where each comes from, with its commit or version and the checksum of its download.
- `checksums.txt` lists every file copied, and `Scripts/build-and-test.sh` checks that they're unchanged.
- `Licenses/` has each one's license. All are MIT, apart from INI's, which is Apache 2.0, fish's, which is in the public domain, and Twig's, which is under the Mozilla Public License 2.0. That one lets Transom use it under any license, but its own files stay under the MPL, so a change to them has to be shared under it.

They're kept here, and not downloaded by a build, so that a clone builds without a network, and a parser can't change or vanish under the queries written for it.

**To update one,** change its `url` in `grammars.json`, empty its `archive`, and run `Scripts/update-grammars.py`. Then run the core's tests, which compare the highlighting of each language's sample file with what's expected.
