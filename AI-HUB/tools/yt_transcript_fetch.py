"""
Fetch a YouTube transcript and save it as Markdown.

Used by modules/yt_transcript.ahk:
    python tools/yt_transcript_fetch.py <url> --out <dir>

Requires: pip install youtube-transcript-api
"""
from __future__ import annotations

import argparse
import re
import sys
from datetime import datetime
from pathlib import Path
from urllib.parse import parse_qs, urlparse


def video_id(url: str) -> str:
    parsed = urlparse(url)
    if parsed.hostname in ("youtu.be", "www.youtu.be"):
        return parsed.path.lstrip("/").split("/")[0]
    if "youtube" in (parsed.hostname or ""):
        if parsed.path.startswith(("/shorts/", "/embed/", "/live/")):
            return parsed.path.split("/")[2]
        found = parse_qs(parsed.query).get("v")
        if found:
            return found[0]
    match = re.search(r"[?&/]([A-Za-z0-9_-]{11})(?:[?&/]|$)", url)
    if match:
        return match.group(1)
    raise SystemExit(f"could not find a video id in: {url}")


def safe_name(text: str) -> str:
    cleaned = re.sub(r'[\\/:*?"<>|\r\n\t]', " ", text).strip()
    cleaned = re.sub(r"\s+", " ", cleaned)
    return cleaned[:70] or "transcript"


def timestamp(seconds: float) -> str:
    total = int(seconds)
    return f"{total // 3600:02d}:{total % 3600 // 60:02d}:{total % 60:02d}"


def fetch(vid: str, languages: list[str]):
    try:
        from youtube_transcript_api import YouTubeTranscriptApi
    except ImportError:
        raise SystemExit("missing dependency: pip install youtube-transcript-api")

    # The library renamed its entry point in 1.x; support both.
    if hasattr(YouTubeTranscriptApi, "get_transcript"):
        return YouTubeTranscriptApi.get_transcript(vid, languages=languages)
    fetched = YouTubeTranscriptApi().fetch(vid, languages=languages)
    return [{"start": s.start, "duration": s.duration, "text": s.text} for s in fetched]


def main() -> int:
    parser = argparse.ArgumentParser(description="Save a YouTube transcript as Markdown")
    parser.add_argument("url")
    parser.add_argument("--out", default=".", help="output directory")
    parser.add_argument("--lang", default="en", help="comma separated language preference")
    parser.add_argument("--plain", action="store_true", help="omit timestamps")
    args = parser.parse_args()

    vid = video_id(args.url)
    entries = fetch(vid, [l.strip() for l in args.lang.split(",") if l.strip()])

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    path = out_dir / f"{datetime.now():%Y%m%d_%H%M%S}_{safe_name(vid)}.md"

    lines = [
        "---",
        f"video_id: {vid}",
        f"url: {args.url}",
        f"fetched: {datetime.now():%Y-%m-%d %H:%M:%S}",
        "source: AI-HUB yt_transcript",
        "---",
        "",
    ]
    for entry in entries:
        text = (entry.get("text") or "").replace("\n", " ").strip()
        if not text:
            continue
        lines.append(text if args.plain else f"[{timestamp(entry.get('start', 0))}] {text}")

    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
