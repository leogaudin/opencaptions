#!/usr/bin/env python3
"""Tells search engines which pages of a site a deploy changes, through IndexNow.

    python3 scripts/indexnow.py changed apps/web/dist-demo https://opencaptions.app > changed.txt   # before deploying
    python3 scripts/indexnow.py submit changed.txt                                                   # after

IndexNow is how Bing (whose index ChatGPT's search and Copilot read), Yandex, Seznam and Naver learn
of a page the day it changes instead of whenever their crawler comes by. `changed` reads the pages
the built site's sitemaps list and prints those whose HTML differs from what the site serves now (a
new page too); run it before the deploy replaces them. `submit` sends that list. The key is not a
secret: IndexNow checks that a site is ours by fetching it from the site's root (`<key>.txt`, in
apps/web/demo-public and apps/docs/public). Only the standard library, so CI runs it as it is.
"""

from __future__ import annotations

import json
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import urlsplit

KEY = "a14dc7a57c6995ae07372369a5cd03ab"
ENDPOINT = "https://api.indexnow.org/indexnow"
AGENT = "OpenCaptions-IndexNow/1 (+https://github.com/leogaudin/opencaptions)"


def pages(dist: Path, site: str) -> list[str]:
    """Every page the built site's sitemaps list (the sitemaps themselves left out)."""
    found: list[str] = []
    for sitemap in sorted(dist.rglob("sitemap*.xml")):
        for url in re.findall(r"<loc>\s*([^<\s]+)\s*</loc>", sitemap.read_text()):
            if url.startswith(site) and not url.endswith(".xml") and url not in found:
                found.append(url)
    return found


def built(dist: Path, url: str) -> Path:
    """The file the site serves at a page's address: `/` and `/fr/` are folders' index.html."""
    path = urlsplit(url).path.lstrip("/")
    return dist / path / "index.html" if path == "" or path.endswith("/") else dist / path


def live(url: str) -> bytes | None:
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": AGENT}), timeout=20) as r:
            return r.read()
    except (urllib.error.URLError, TimeoutError):
        return None


def changed(dist: Path, site: str) -> list[str]:
    out = []
    for url in pages(dist, site.rstrip("/")):
        file = built(dist, url)
        if file.is_file() and file.read_bytes() != live(url):
            out.append(url)
    return out


def submit(urls: list[str]) -> int:
    if not urls:
        print("indexnow: nothing changed")
        return 0
    host = urlsplit(urls[0]).netloc
    if any(urlsplit(u).netloc != host for u in urls):
        raise SystemExit("indexnow: one site per submission")
    body = {"host": host, "key": KEY, "keyLocation": f"https://{host}/{KEY}.txt", "urlList": urls}
    request = urllib.request.Request(
        ENDPOINT, data=json.dumps(body).encode(), method="POST",
        headers={"Content-Type": "application/json; charset=utf-8", "User-Agent": AGENT},
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as r:
            print(f"indexnow: {len(urls)} page(s) of {host} sent, answer {r.status}")
    except urllib.error.HTTPError as e:
        # A refusal is reported and not fatal: the deploy already happened, and crawlers still come.
        print(f"indexnow: {host} refused ({e.code}): {e.read()[:200]!r}")
    return 0


def main() -> int:
    if len(sys.argv) == 4 and sys.argv[1] == "changed":
        print("\n".join(changed(Path(sys.argv[2]), sys.argv[3])))
        return 0
    if len(sys.argv) == 3 and sys.argv[1] == "submit":
        return submit([u for u in Path(sys.argv[2]).read_text().split() if u])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
