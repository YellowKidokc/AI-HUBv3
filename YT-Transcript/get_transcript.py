#!/usr/bin/env python3
r"""YouTube transcript grabber - POF 2828 AI HUB.

Usage: python get_transcript.py <youtube_url> [--out-dir PATH] [--no-clipboard]
Saves markdown to \\192.168.2.50\Export\YouTube Transcripts by default.
No API key needed. Requires youtube-transcript-api, installed on demand.
Exit codes: 0 ok, 1 bad url, 2 no transcript/save error.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import subprocess
import sys
import urllib.parse
import urllib.request
from collections.abc import Iterable
from pathlib import Path

OUT_DIR = Path(r"\\192.168.2.50\Export\YouTube Transcripts")
LANGUAGES = ("en", "en-US", "en-GB")


def video_id(url: str) -> str | None:
    for pattern in (
        r"[?&]v=([A-Za-z0-9_-]{11})",
        r"youtu\.be/([A-Za-z0-9_-]{11})",
        r"/shorts/([A-Za-z0-9_-]{11})",
        r"/live/([A-Za-z0-9_-]{11})",
        r"/embed/([A-Za-z0-9_-]{11})",
    ):
        match = re.search(pattern, url)
        if match:
            return match.group(1)
    return None


def oembed_meta(video: str) -> tuple[str, str]:
    try:
        url = "https://www.youtube.com/oembed?url="
        url += urllib.parse.quote(f"https://www.youtube.com/watch?v={video}", safe="")
        url += "&format=json"
        with urllib.request.urlopen(url, timeout=10) as response:
            data = json.loads(response.read().decode("utf-8"))
        return data.get("title", video), data.get("author_name", "Unknown")
    except Exception:
        return video, "Unknown"


def ensure_api():
    try:
        from youtube_transcript_api import YouTubeTranscriptApi
    except ImportError:
        subprocess.run(
            [sys.executable, "-m", "pip", "install", "-q", "youtube-transcript-api"],
            check=True,
        )
        from youtube_transcript_api import YouTubeTranscriptApi
    return YouTubeTranscriptApi


def segment_text(segment) -> str:
    if hasattr(segment, "text"):
        return str(segment.text)
    return str(segment.get("text", ""))


def segment_start(segment) -> float:
    if hasattr(segment, "start"):
        return float(segment.start)
    return float(segment.get("start", 0.0))


def first_usable_transcript(transcripts):
    for transcript in transcripts:
        if getattr(transcript, "language_code", "") in LANGUAGES:
            return transcript
    for transcript in transcripts:
        if getattr(transcript, "is_translatable", False):
            try:
                return transcript.translate("en")
            except Exception:
                return transcript
    return next(iter(transcripts))


def fetch_transcript(video: str) -> list[dict[str, float | str]]:
    api_class = ensure_api()
    try:
        api = api_class()
        try:
            fetched = api.fetch(video, languages=LANGUAGES)
        except Exception:
            fetched = first_usable_transcript(api.list(video)).fetch()
    except AttributeError:
        try:
            fetched = api_class.get_transcript(video, languages=list(LANGUAGES))
        except Exception:
            fetched = first_usable_transcript(api_class.list_transcripts(video)).fetch()
    return [
        {"text": segment_text(segment), "start": segment_start(segment)}
        for segment in fetched
    ]


def to_paragraphs(segments: Iterable[dict[str, float | str]], gap: float = 3.0) -> list[str]:
    paragraphs: list[str] = []
    current: list[str] = []
    last_start = 0.0
    for segment in segments:
        text = str(segment["text"]).replace("\n", " ").strip()
        start = float(segment["start"])
        if not text or text.startswith("["):
            continue
        if current and (start - last_start) > gap:
            paragraphs.append(" ".join(current))
            current = []
        current.append(text)
        last_start = start
    if current:
        paragraphs.append(" ".join(current))
    return paragraphs


def copy_to_clipboard(text: str) -> None:
    try:
        subprocess.run(
            ["clip.exe"],
            input=text,
            text=True,
            encoding="utf-16le",
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except Exception as exc:
        print(f"WARN: saved, but clipboard copy failed: {exc}")


def safe_filename(text: str) -> str:
    return re.sub(r'[<>:"/\\|?*]', "", text).strip()[:120] or "untitled"


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("url")
    parser.add_argument("--out-dir", default=str(OUT_DIR))
    parser.add_argument("--no-clipboard", action="store_true")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    video = video_id(args.url.strip())
    if not video:
        print(f"ERROR: not a YouTube video url: {args.url}")
        return 1

    try:
        title, channel = oembed_meta(video)
        segments = fetch_transcript(video)
        paragraphs = to_paragraphs(segments)
        if not paragraphs:
            print("ERROR: transcript was empty")
            return 2

        today = dt.date.today().isoformat()
        now = dt.datetime.now().isoformat(timespec="seconds")
        body = "\n\n".join(paragraphs)
        clean_title = title.replace('"', "'")
        markdown = (
            "---\n"
            f'title: "{clean_title}"\n'
            f'channel: "{channel}"\n'
            f"video_id: {video}\n"
            f"url: https://www.youtube.com/watch?v={video}\n"
            f"date_captured: {today}\n"
            f"captured: {now}\n"
            "source_app: youtube\n"
            "source: youtube-transcript\n"
            "type: transcript\n"
            "tags: [youtube, transcript]\n"
            "---\n\n"
            f"# {clean_title}\n\n"
            f"**Channel:** {channel}\n\n"
            f"{body}\n"
        )
        out_dir = Path(args.out_dir)
        out_dir.mkdir(parents=True, exist_ok=True)
        output = out_dir / f"{today} - {safe_filename(title)} [{video}].md"
        output.write_text(markdown, encoding="utf-8")
        if not args.no_clipboard:
            copy_to_clipboard(markdown)
    except Exception as exc:
        print(f"ERROR: no transcript available or save failed ({type(exc).__name__}: {exc})")
        return 2

    print(f"SAVED: {output}")
    if not args.no_clipboard:
        print("COPIED: transcript markdown to clipboard")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
