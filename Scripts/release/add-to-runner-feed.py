#!/usr/bin/env python3
"""Adds a release to the runner's feed, newest first, or makes the feed. It's in Sparkle's format, so that
Sparkle's tool can sign it, which has to be done after this.

Usage: Scripts/release/add-to-runner-feed.py <feed> <version> <address of the downloads> <processor>=<tarball>=<signature>...
"""

import re
import sys
from email.utils import formatdate
from pathlib import Path
from xml.sax.saxutils import quoteattr

TITLE = "<title>Transom’s runner for Linux</title>\n"
EMPTY = f"""<?xml version="1.0" encoding="UTF-8"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
    <channel>
        {TITLE}    </channel>
</rss>
"""


def main():
    path, version, downloads, *tarballs = sys.argv[1:]
    feed = Path(path).read_text(encoding="utf-8") if Path(path).exists() else EMPTY
    feed = re.sub(r"<!-- sparkle-signatures:\n.*?-->\n?", "", feed, flags=re.DOTALL)
    if feed.count(TITLE) != 1:
        sys.exit(f"error: {path} isn't the runner's feed")
    # A rehearsal can build the same version again.
    for item in re.findall(r" *<item>.*?</item>\n", feed, flags=re.DOTALL):
        if f"<sparkle:version>{version}</sparkle:version>" in item:
            feed = feed.replace(item, "")
    enclosures = ""
    for tarball in tarballs:
        processor, file, signature = tarball.split("=", 2)
        enclosures += (
            f'            <enclosure sparkle:os="linux-{processor}" url={quoteattr(downloads + "/" + Path(file).name)}'
            f' length="{Path(file).stat().st_size}" type="application/octet-stream" sparkle:edSignature={quoteattr(signature)}/>\n'
        )
    item = (
        f"        <item>\n            <title>{version}</title>\n            <pubDate>{formatdate(usegmt=True)}</pubDate>\n"
        f"            <sparkle:version>{version}</sparkle:version>\n{enclosures}        </item>\n"
    )
    Path(path).write_text(feed.replace(TITLE, TITLE + item), encoding="utf-8")


if __name__ == "__main__":
    main()
