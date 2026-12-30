# RE2

[RE2](https://github.com/google/re2), Google's regular expressions, copied exactly as released, for the core and nothing else. It finds text in a file (`Core/src/Finding/`).

- **Why this one:** its patterns are the ones the runner's search takes, since Go's come from the same author, so finding in a file and in a project agree. No pattern can make it take forever.
- **Why this version:** it's the last release that needs no other library.
- `source.json` says where it comes from, with the checksum of its download.
- `checksums.txt` lists every file copied, and `Scripts/build-and-test.sh` checks that they're unchanged.
- `LICENSE` is its own, a BSD one.

It's kept here, and not downloaded by a build, so that a clone builds without a network.

**To update it,** change its `url` in `source.json`, empty its `archive`, and run `Scripts/update-re2.py`.
