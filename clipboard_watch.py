from __future__ import annotations

import configparser
import ctypes
import ctypes.wintypes
import json
import logging
import time
import urllib.error
import urllib.request
from pathlib import Path


BASE = Path(r"D:\DONT TOUCH BOOT UP\AHK")
CONFIG_DIR = BASE / "config"
LOG_DIR = BASE / "logs"
LOG_DIR.mkdir(parents=True, exist_ok=True)

SERVICES_INI = CONFIG_DIR / "services.ini"
BRIDGE_INI = CONFIG_DIR / "bridge.ini"
LOG_FILE = LOG_DIR / "clipboard_watch.log"

CF_UNICODETEXT = 13
GMEM_MOVEABLE = 0x0002

user32 = ctypes.windll.user32
kernel32 = ctypes.windll.kernel32

user32.OpenClipboard.argtypes = [ctypes.wintypes.HWND]
user32.OpenClipboard.restype = ctypes.wintypes.BOOL
user32.CloseClipboard.argtypes = []
user32.CloseClipboard.restype = ctypes.wintypes.BOOL
user32.GetClipboardData.argtypes = [ctypes.wintypes.UINT]
user32.GetClipboardData.restype = ctypes.c_void_p
user32.GetClipboardSequenceNumber.argtypes = []
user32.GetClipboardSequenceNumber.restype = ctypes.wintypes.DWORD
kernel32.GlobalLock.argtypes = [ctypes.c_void_p]
kernel32.GlobalLock.restype = ctypes.c_void_p
kernel32.GlobalUnlock.argtypes = [ctypes.c_void_p]
kernel32.GlobalUnlock.restype = ctypes.wintypes.BOOL


def setup_logging() -> None:
    logging.basicConfig(
        filename=str(LOG_FILE),
        level=logging.INFO,
        format="%(asctime)s | %(levelname)s | %(message)s",
    )


def load_config() -> tuple[str, float]:
    services = configparser.ConfigParser()
    services.read(SERVICES_INI, encoding="utf-8")
    active = services.get("CLIPBOARD", "active", fallback="local")
    base_url = services.get("CLIPBOARD", active, fallback="http://127.0.0.1:3456").rstrip("/")

    bridge = configparser.ConfigParser()
    bridge.read(BRIDGE_INI, encoding="utf-8")
    poll_ms = bridge.getint("clipboard", "poll_ms", fallback=800)

    return base_url, max(poll_ms / 1000.0, 0.25)


def get_clipboard_sequence() -> int:
    return int(user32.GetClipboardSequenceNumber())


def read_clipboard_text() -> str:
    text = ""
    if not user32.OpenClipboard(None):
        return text
    try:
        handle = user32.GetClipboardData(CF_UNICODETEXT)
        if not handle:
            return text
        locked = kernel32.GlobalLock(handle)
        if not locked:
            return text
        try:
            text = ctypes.wstring_at(locked) or ""
        finally:
            kernel32.GlobalUnlock(handle)
    finally:
        user32.CloseClipboard()
    return text


def clip_title(content: str) -> str:
    for line in content.splitlines():
        line = line.strip()
        if line:
            return line[:80]
    return "Clipboard"


def post_clip(base_url: str, content: str) -> None:
    payload = json.dumps(
        {
            "content": content,
            "title": clip_title(content),
            "category": "clipboard",
            "tags": ["history"],
            "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        }
    ).encode("utf-8")
    req = urllib.request.Request(
        base_url + "/api/clips",
        data=payload,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=3) as resp:
        if resp.status not in (200, 201):
            raise RuntimeError(f"unexpected status {resp.status}")


def run_forever() -> None:
    setup_logging()
    base_url, poll_s = load_config()
    last_seq = get_clipboard_sequence()
    last_text = read_clipboard_text()
    logging.info("watcher start | base_url=%s | poll_s=%.2f", base_url, poll_s)

    while True:
        try:
            seq = get_clipboard_sequence()
            if seq != last_seq:
                last_seq = seq
                text = read_clipboard_text()
                if text and text != last_text:
                    post_clip(base_url, text)
                    last_text = text
                    logging.info("post ok | title=%s", clip_title(text))
            time.sleep(poll_s)
        except urllib.error.URLError as exc:
            logging.warning("post fail | %s", exc)
            time.sleep(max(poll_s, 1.0))
        except Exception as exc:
            logging.exception("watcher error | %s", exc)
            time.sleep(max(poll_s, 1.0))


def main() -> None:
    run_forever()


if __name__ == "__main__":
    main()
