"""
AI-HUB v3 - FastAPI backend (port 3456).

Pure data API + static panel server. Clipboard capture is handled by AHK
(hotkeys.ahk OnClipboardChange), so there is no watcher thread here.
"""
from __future__ import annotations

import configparser
import json
import shutil
import sqlite3
import subprocess
import threading
import urllib.error
import urllib.request
import uuid
from contextlib import asynccontextmanager
from datetime import datetime
from pathlib import Path
from typing import Any, Optional

import uvicorn
from fastapi import FastAPI, HTTPException, Response
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse

PORT = 3456
BASE = Path(__file__).parent
DATA_DIR = BASE / "data"
CONFIG_DIR = BASE / "config"
PANELS_DIR = BASE / "panels"
LOGS_DIR = BASE / "logs"
SLOT_CACHE_DIR = DATA_DIR / "slot_cache"

DB_PATH = DATA_DIR / "clipboard.db"
PROMPTS_FILE = CONFIG_DIR / "prompts.json"
SETTINGS_FILE = CONFIG_DIR / "settings.ini"
WINDOW_STATE_FILE = DATA_DIR / "window_state.json"

for d in (DATA_DIR, CONFIG_DIR, LOGS_DIR, SLOT_CACHE_DIR):
    d.mkdir(parents=True, exist_ok=True)

LOCK = threading.Lock()

SCHEMA = """
CREATE TABLE IF NOT EXISTS clips (
    id TEXT PRIMARY KEY,
    content TEXT NOT NULL DEFAULT '',
    title TEXT DEFAULT '',
    category TEXT DEFAULT 'clipboard',
    pinned INTEGER DEFAULT 0,
    starred INTEGER DEFAULT 0,
    deleted INTEGER DEFAULT 0,
    slot INTEGER,
    tags TEXT DEFAULT '[]',
    created_at TEXT DEFAULT (datetime('now')),
    updated_at TEXT DEFAULT (datetime('now'))
);
CREATE TABLE IF NOT EXISTS bookmarks (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    url TEXT NOT NULL,
    description TEXT DEFAULT '',
    category TEXT DEFAULT 'other',
    created_at TEXT DEFAULT (datetime('now'))
);
CREATE TABLE IF NOT EXISTS tags (
    id TEXT PRIMARY KEY,
    name TEXT UNIQUE NOT NULL,
    color TEXT DEFAULT '#888'
);
CREATE TABLE IF NOT EXISTS tasks (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    due_date TEXT,
    completed INTEGER DEFAULT 0,
    created_at TEXT DEFAULT (datetime('now'))
);
CREATE INDEX IF NOT EXISTS idx_clips_created ON clips(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_clips_slot ON clips(slot);
"""


def quarantine_if_corrupt() -> None:
    """Move a corrupt database aside so the server always starts clean."""
    if not DB_PATH.exists():
        return
    try:
        probe = sqlite3.connect(str(DB_PATH))
        row = probe.execute("PRAGMA integrity_check").fetchone()
        probe.close()
        if row and str(row[0]).lower() == "ok":
            return
    except sqlite3.DatabaseError:
        pass
    dest = DATA_DIR / f"corrupt_{datetime.now().strftime('%Y%m%d_%H%M%S')}"
    dest.mkdir(parents=True, exist_ok=True)
    for suffix in ("", "-wal", "-shm"):
        src = Path(str(DB_PATH) + suffix)
        if src.exists():
            shutil.move(str(src), str(dest / src.name))
    print(f"[db] corrupt database quarantined -> {dest}")


quarantine_if_corrupt()
DB = sqlite3.connect(str(DB_PATH), check_same_thread=False)
DB.row_factory = sqlite3.Row
DB.execute("PRAGMA journal_mode=WAL")


def init_db() -> None:
    with LOCK:
        DB.executescript(SCHEMA)
        DB.commit()


@asynccontextmanager
async def lifespan(app: FastAPI):
    init_db()
    write_slot_cache()
    yield
    DB.close()


app = FastAPI(title="AI-HUB v3", version="3.0", lifespan=lifespan)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


# ── helpers ────────────────────────────────────────────────────────────────
def new_id(prefix: str = "id") -> str:
    return f"{prefix}_{int(datetime.now().timestamp() * 1000)}_{uuid.uuid4().hex[:6]}"


def row_to_dict(row: Optional[sqlite3.Row]) -> Optional[dict]:
    if row is None:
        return None
    d = dict(row)
    if isinstance(d.get("tags"), str):
        try:
            d["tags"] = json.loads(d["tags"])
        except (TypeError, ValueError):
            d["tags"] = []
    for k in ("pinned", "starred", "deleted", "completed"):
        if k in d:
            d[k] = bool(d[k])
    return d


def load_json_file(path: Path, default: Any) -> Any:
    try:
        if path.exists():
            return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        pass
    return default


def save_json_file(path: Path, data: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2), encoding="utf-8")


def read_settings() -> configparser.ConfigParser:
    cfg = configparser.ConfigParser()
    cfg.optionxform = str  # preserve key case (AHK writes camelCase keys)
    try:
        cfg.read(SETTINGS_FILE, encoding="utf-8")
    except (OSError, configparser.Error):
        pass
    return cfg


def setting(cfg: configparser.ConfigParser, section: str, key: str, default: str = "") -> str:
    try:
        return cfg.get(section, key, fallback=default) or default
    except configparser.Error:
        return default


def write_slot_cache() -> int:
    """One plain .txt per assigned slot, so AHK pastes with zero parsing."""
    SLOT_CACHE_DIR.mkdir(parents=True, exist_ok=True)
    with LOCK:
        rows = DB.execute(
            "SELECT slot, content FROM clips WHERE slot IS NOT NULL AND deleted=0"
        ).fetchall()
    keep = set()
    written = 0
    for r in rows:
        try:
            slot = int(r["slot"])
        except (TypeError, ValueError):
            continue
        target = SLOT_CACHE_DIR / f"slot_{slot}.txt"
        try:
            target.write_text(r["content"] or "", encoding="utf-8")
            keep.add(target.name)
            written += 1
        except OSError:
            pass
    for stale in SLOT_CACHE_DIR.glob("slot_*.txt"):
        if stale.name not in keep:
            try:
                stale.unlink()
            except OSError:
                pass
    return written


def panel(name: str) -> FileResponse:
    path = PANELS_DIR / name
    if not path.exists():
        raise HTTPException(404, f"panel not found: {name}")
    return FileResponse(path, media_type="text/html")


# ── status / health ────────────────────────────────────────────────────────
@app.get("/")
def root() -> dict:
    return {"ok": True, "server": "AI-HUB v3", "port": PORT}


@app.get("/health")
def health() -> dict:
    return {"ok": True}


def ahk_running() -> bool:
    try:
        out = subprocess.run(
            ["tasklist", "/FI", "IMAGENAME eq AutoHotkey*"],
            capture_output=True, text=True, timeout=5,
        ).stdout.lower()
        return "autohotkey" in out
    except (OSError, subprocess.SubprocessError):
        return False


@app.get("/api/status")
def api_status() -> dict:
    db_ok, clip_count = True, 0
    try:
        with LOCK:
            clip_count = DB.execute("SELECT COUNT(*) c FROM clips WHERE deleted=0").fetchone()["c"]
    except sqlite3.Error:
        db_ok = False
    return {
        "ok": db_ok,
        "db": "ok" if db_ok else "error",
        "db_path": str(DB_PATH),
        "clips": clip_count,
        "slots_filled": len(list(SLOT_CACHE_DIR.glob("slot_*.txt"))),
        "ahk_running": ahk_running(),
        "server_time": datetime.now().isoformat(timespec="seconds"),
    }


# ── clips ──────────────────────────────────────────────────────────────────
@app.get("/api/clips")
def api_get_clips(limit: int = 500) -> list[dict]:
    with LOCK:
        rows = DB.execute(
            "SELECT * FROM clips WHERE deleted=0 ORDER BY pinned DESC, created_at DESC LIMIT ?",
            (max(1, min(limit, 5000)),),
        ).fetchall()
    return [row_to_dict(r) for r in rows]


@app.get("/api/clips/{clip_id}")
def api_get_clip(clip_id: str) -> dict:
    with LOCK:
        row = DB.execute("SELECT * FROM clips WHERE id=?", (clip_id,)).fetchone()
    if row is None:
        raise HTTPException(404, "clip not found")
    return row_to_dict(row)


@app.post("/api/clips")
def api_create_clip(payload: dict[str, Any]) -> JSONResponse:
    payload = payload or {}
    content = str(payload.get("content") or "")
    if not content.strip():
        raise HTTPException(400, "content is required")
    with LOCK:
        recent = DB.execute(
            "SELECT id, content FROM clips WHERE deleted=0 ORDER BY created_at DESC LIMIT 1"
        ).fetchone()
        if recent is not None and recent["content"] == content:
            return JSONResponse({"id": recent["id"], "duplicate": True}, status_code=200)
        clip_id = str(payload.get("id") or new_id("clip"))
        DB.execute(
            "INSERT OR REPLACE INTO clips (id, content, title, category, pinned, slot, tags)"
            " VALUES (?,?,?,?,?,?,?)",
            (
                clip_id,
                content,
                str(payload.get("title") or "")[:200],
                str(payload.get("category") or "clipboard"),
                1 if payload.get("pinned") else 0,
                payload.get("slot"),
                json.dumps(payload.get("tags") or []),
            ),
        )
        DB.commit()
        row = DB.execute("SELECT * FROM clips WHERE id=?", (clip_id,)).fetchone()
    if payload.get("slot"):
        write_slot_cache()
    return JSONResponse(row_to_dict(row), status_code=201)


CLIP_FIELDS = ("content", "title", "category", "pinned", "starred", "deleted", "slot", "tags")


@app.put("/api/clips/{clip_id}")
@app.patch("/api/clips/{clip_id}")
def api_update_clip(clip_id: str, payload: dict[str, Any]) -> dict:
    payload = payload or {}
    sets, values = [], []
    for field in CLIP_FIELDS:
        if field not in payload:
            continue
        value = payload[field]
        if field in ("pinned", "starred", "deleted"):
            value = 1 if value else 0
        elif field == "tags":
            value = json.dumps(value if isinstance(value, list) else [])
        elif field == "slot":
            value = None if value in ("", None, 0) else int(value)
        sets.append(f"{field}=?")
        values.append(value)
    if not sets:
        raise HTTPException(400, "no updatable fields supplied")
    sets.append("updated_at=datetime('now')")
    values.append(clip_id)
    with LOCK:
        cur = DB.execute(f"UPDATE clips SET {', '.join(sets)} WHERE id=?", values)
        DB.commit()
        if cur.rowcount == 0:
            raise HTTPException(404, "clip not found")
        row = DB.execute("SELECT * FROM clips WHERE id=?", (clip_id,)).fetchone()
    if "slot" in payload or "deleted" in payload or "content" in payload:
        write_slot_cache()
    return row_to_dict(row)


@app.delete("/api/clips/{clip_id}")
def api_delete_clip(clip_id: str) -> Response:
    with LOCK:
        DB.execute("DELETE FROM clips WHERE id=?", (clip_id,))
        DB.commit()
    write_slot_cache()
    return Response(status_code=204)


@app.get("/api/slots/refresh")
def api_slots_refresh() -> dict:
    return {"written": write_slot_cache(), "dir": str(SLOT_CACHE_DIR)}


# ── prompts (JSON file) ────────────────────────────────────────────────────
@app.get("/api/prompts")
def api_get_prompts() -> list[dict]:
    data = load_json_file(PROMPTS_FILE, [])
    return data if isinstance(data, list) else []


@app.post("/api/prompts")
def api_save_prompt(payload: dict[str, Any]) -> dict:
    payload = payload or {}
    name = str(payload.get("name") or "").strip()
    if not name:
        raise HTTPException(400, "name is required")
    prompts = api_get_prompts()
    prompt = {
        "id": str(payload.get("id") or new_id("pr")),
        "name": name,
        "template": str(payload.get("template") or ""),
        "category": str(payload.get("category") or "general"),
        "replace": bool(payload.get("replace", True)),
        "popup": bool(payload.get("popup", False)),
    }
    for i, existing in enumerate(prompts):
        if existing.get("id") == prompt["id"] or existing.get("name") == name:
            prompts[i] = prompt
            break
    else:
        prompts.append(prompt)
    save_json_file(PROMPTS_FILE, prompts)
    return prompt


@app.delete("/api/prompts/{prompt_id}")
def api_delete_prompt(prompt_id: str) -> Response:
    prompts = [p for p in api_get_prompts() if p.get("id") != prompt_id and p.get("name") != prompt_id]
    save_json_file(PROMPTS_FILE, prompts)
    return Response(status_code=204)


# ── bookmarks ──────────────────────────────────────────────────────────────
@app.get("/api/bookmarks")
def api_get_bookmarks() -> list[dict]:
    with LOCK:
        rows = DB.execute("SELECT * FROM bookmarks ORDER BY category, title").fetchall()
    return [row_to_dict(r) for r in rows]


@app.post("/api/bookmarks")
def api_create_bookmark(payload: dict[str, Any]) -> JSONResponse:
    payload = payload or {}
    title, url = str(payload.get("title") or "").strip(), str(payload.get("url") or "").strip()
    if not title or not url:
        raise HTTPException(400, "title and url are required")
    bookmark_id = str(payload.get("id") or new_id("bm"))
    with LOCK:
        DB.execute(
            "INSERT OR REPLACE INTO bookmarks (id, title, url, description, category) VALUES (?,?,?,?,?)",
            (bookmark_id, title, url, str(payload.get("description") or ""),
             str(payload.get("category") or "other")),
        )
        DB.commit()
        row = DB.execute("SELECT * FROM bookmarks WHERE id=?", (bookmark_id,)).fetchone()
    return JSONResponse(row_to_dict(row), status_code=201)


@app.delete("/api/bookmarks/{bookmark_id}")
def api_delete_bookmark(bookmark_id: str) -> Response:
    with LOCK:
        DB.execute("DELETE FROM bookmarks WHERE id=?", (bookmark_id,))
        DB.commit()
    return Response(status_code=204)


# ── tags ───────────────────────────────────────────────────────────────────
@app.get("/api/tags")
def api_get_tags() -> list[dict]:
    with LOCK:
        rows = DB.execute("SELECT * FROM tags ORDER BY name").fetchall()
    return [row_to_dict(r) for r in rows]


@app.post("/api/tags")
def api_create_tag(payload: dict[str, Any]) -> JSONResponse:
    payload = payload or {}
    name = str(payload.get("name") or "").strip()
    if not name:
        raise HTTPException(400, "name is required")
    with LOCK:
        existing = DB.execute("SELECT * FROM tags WHERE name=?", (name,)).fetchone()
        tag_id = existing["id"] if existing else new_id("tag")
        DB.execute(
            "INSERT OR REPLACE INTO tags (id, name, color) VALUES (?,?,?)",
            (tag_id, name, str(payload.get("color") or "#888")),
        )
        DB.commit()
        row = DB.execute("SELECT * FROM tags WHERE id=?", (tag_id,)).fetchone()
    return JSONResponse(row_to_dict(row), status_code=201)


@app.delete("/api/tags/{tag_id}")
def api_delete_tag(tag_id: str) -> Response:
    with LOCK:
        DB.execute("DELETE FROM tags WHERE id=? OR name=?", (tag_id, tag_id))
        DB.commit()
    return Response(status_code=204)


# ── tasks (calendar) ───────────────────────────────────────────────────────
@app.get("/api/tasks")
def api_get_tasks() -> list[dict]:
    with LOCK:
        rows = DB.execute(
            "SELECT * FROM tasks ORDER BY completed, COALESCE(due_date,'9999'), created_at"
        ).fetchall()
    return [row_to_dict(r) for r in rows]


@app.post("/api/tasks")
def api_create_task(payload: dict[str, Any]) -> JSONResponse:
    payload = payload or {}
    title = str(payload.get("title") or "").strip()
    if not title:
        raise HTTPException(400, "title is required")
    task_id = str(payload.get("id") or new_id("task"))
    with LOCK:
        DB.execute(
            "INSERT OR REPLACE INTO tasks (id, title, description, due_date, completed) VALUES (?,?,?,?,?)",
            (task_id, title, str(payload.get("description") or ""),
             payload.get("due_date") or None, 1 if payload.get("completed") else 0),
        )
        DB.commit()
        row = DB.execute("SELECT * FROM tasks WHERE id=?", (task_id,)).fetchone()
    return JSONResponse(row_to_dict(row), status_code=201)


@app.put("/api/tasks/{task_id}")
@app.patch("/api/tasks/{task_id}")
def api_update_task(task_id: str, payload: dict[str, Any]) -> dict:
    payload = payload or {}
    sets, values = [], []
    for field in ("title", "description", "due_date", "completed"):
        if field not in payload:
            continue
        value = payload[field]
        if field == "completed":
            value = 1 if value else 0
        elif field == "due_date":
            value = value or None
        sets.append(f"{field}=?")
        values.append(value)
    if not sets:
        raise HTTPException(400, "no updatable fields supplied")
    values.append(task_id)
    with LOCK:
        cur = DB.execute(f"UPDATE tasks SET {', '.join(sets)} WHERE id=?", values)
        DB.commit()
        if cur.rowcount == 0:
            raise HTTPException(404, "task not found")
        row = DB.execute("SELECT * FROM tasks WHERE id=?", (task_id,)).fetchone()
    return row_to_dict(row)


@app.delete("/api/tasks/{task_id}")
def api_delete_task(task_id: str) -> Response:
    with LOCK:
        DB.execute("DELETE FROM tasks WHERE id=?", (task_id,))
        DB.commit()
    return Response(status_code=204)


# ── window state ───────────────────────────────────────────────────────────
@app.get("/api/window-state")
def api_window_state() -> dict:
    state = load_json_file(WINDOW_STATE_FILE, {})
    return state if isinstance(state, dict) else {}


@app.post("/window/position")
def api_window_position(payload: dict[str, Any]) -> dict:
    payload = payload or {}
    title = str(payload.get("title") or "").strip()
    if not title:
        raise HTTPException(400, "title is required")
    state = api_window_state()
    entry = state.get(title, {}) if isinstance(state.get(title), dict) else {}
    for key in ("x", "y", "w", "h"):
        if payload.get(key) is not None:
            entry[key] = int(payload[key])
    state[title] = entry
    save_json_file(WINDOW_STATE_FILE, state)
    return {"ok": True, "title": title, "state": entry}


@app.post("/window/pin")
def api_window_pin(payload: dict[str, Any]) -> dict:
    payload = payload or {}
    title = str(payload.get("title") or "").strip()
    if not title:
        raise HTTPException(400, "title is required")
    state = api_window_state()
    entry = state.get(title, {}) if isinstance(state.get(title), dict) else {}
    entry["pinned"] = bool(payload.get("pinned"))
    state[title] = entry
    save_json_file(WINDOW_STATE_FILE, state)
    return {"ok": True, "title": title, "state": entry}


# ── AI proxy (keeps API keys out of the browser) ───────────────────────────
def http_json(url: str, body: dict, headers: dict, timeout: int = 90) -> dict:
    req = urllib.request.Request(
        url, data=json.dumps(body).encode("utf-8"), headers=headers, method="POST"
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


@app.post("/api/ai/chat")
def api_ai_chat(payload: dict[str, Any]) -> dict:
    payload = payload or {}
    cfg = read_settings()
    provider = str(payload.get("provider") or setting(cfg, "Settings", "provider", "OpenAI")).lower()
    messages = [m for m in (payload.get("messages") or []) if isinstance(m, dict)]
    if not messages:
        raise HTTPException(400, "messages are required")

    system = str(payload.get("system") or "")
    chat = []
    for m in messages:
        role = str(m.get("role") or "user")
        content = str(m.get("content") or "")
        if role == "system":
            system = f"{system}\n{content}".strip() if system else content
        else:
            chat.append({"role": "assistant" if role == "assistant" else "user", "content": content})
    if not chat:
        raise HTTPException(400, "at least one user message is required")

    try:
        if provider.startswith("claude") or provider.startswith("anthropic"):
            key = setting(cfg, "Settings", "claudeKey")
            if not key:
                raise HTTPException(400, "claudeKey missing from config/settings.ini")
            model = str(payload.get("model") or setting(cfg, "Settings", "claudeModel", "claude-sonnet-4-20250514"))
            url = setting(cfg, "Settings", "claudeEndpoint", "https://api.anthropic.com/v1/messages")
            body = {"model": model, "max_tokens": int(payload.get("max_tokens") or 4096), "messages": chat}
            if system:
                body["system"] = system
            data = http_json(url, body, {
                "content-type": "application/json",
                "x-api-key": key,
                "anthropic-version": "2023-06-01",
            })
            text = "".join(b.get("text", "") for b in data.get("content", []) if b.get("type") == "text")
        else:
            key = setting(cfg, "Settings", "openaiKey") or setting(cfg, "Settings", "apiKey")
            if not key:
                raise HTTPException(400, "openaiKey missing from config/settings.ini")
            model = str(payload.get("model") or setting(cfg, "Settings", "openaiModel", "gpt-4o-mini"))
            url = setting(cfg, "Settings", "openaiEndpoint", "https://api.openai.com/v1/chat/completions")
            msgs = ([{"role": "system", "content": system}] if system else []) + chat
            data = http_json(url, {"model": model, "messages": msgs},
                             {"content-type": "application/json", "authorization": f"Bearer {key}"})
            text = (data.get("choices") or [{}])[0].get("message", {}).get("content", "")
    except HTTPException:
        raise
    except urllib.error.HTTPError as exc:
        raise HTTPException(502, f"{provider} API error {exc.code}: {exc.read().decode('utf-8', 'replace')[:400]}")
    except (urllib.error.URLError, OSError, ValueError, KeyError) as exc:
        raise HTTPException(502, f"{provider} request failed: {exc}")

    return {"ok": True, "provider": provider, "model": model, "text": text.strip()}


# ── panels ─────────────────────────────────────────────────────────────────
@app.get("/clipboard")
def clipboard_page() -> FileResponse:
    return panel("clipboard.html")


@app.get("/prompts")
def prompts_page() -> FileResponse:
    return panel("prompts.html")


@app.get("/links")
def links_page() -> FileResponse:
    return panel("links.html")


@app.get("/calendar")
def calendar_page() -> FileResponse:
    return panel("calendar.html")


if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=PORT, log_level="info")
