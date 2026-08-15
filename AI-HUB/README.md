# AI-HUB v3

Clean rebuild of the AI-HUB desktop productivity system. Same features as v2, no
legacy: one flat tree, one server, one entry point, no dead clipboard versions and
no bridge code.

Install target: `D:\AI-HUB\` — copy the contents of this folder there (or clone the
repo and point the shortcut at `main.ahk` where it lives).

## Layout

```
D:\AI-HUB\
├── main.ahk            entry point: globals, boot order, includes
├── json.ahk            JSON parser/serializer for AHK
├── hotkeys.ahk         global hotkeys, hotstring + user-hotkey engines,
│                       clipboard bridge, HTTP/AI helpers, panel launcher
├── gui.ahk             hub window (5 tabs), tray menu, tab registry
├── server.py           FastAPI backend on 127.0.0.1:3456
├── start_server.ps1    hidden launcher for the server
├── requirements.txt
├── modules/            manifest.ahk + 9 modules
├── panels/             clipboard / prompts / links / calendar (self-contained HTML)
├── config/             settings.ini, hotkeys.ini, hotstrings.sav, prompts.json, gestures.json
├── data/               clipboard.db, window_state.json, slot_cache/   (created at runtime)
├── logs/               server.log, hub.log                            (created at runtime)
└── tools/              yt_transcript_fetch.py
```

## Install

1. AutoHotkey v2.0+ and Python 3.10+ must be on PATH.
2. `pip install -r requirements.txt`
3. Run `main.ahk`. On first run it writes `config\settings.ini`, `config\hotkeys.ini`,
   `config\hotstrings.sav`, `config\prompts.json` and `config\gestures.json`, starts the
   server, shows the hub and opens the configured startup panels.
4. Put your API keys in the Settings tab (they are stored in `config\settings.ini` and
   only ever leave the machine through `POST /api/ai/chat` on the server).

## Hotkeys

| Shortcut | Action |
|---|---|
| `Ctrl+Alt+G` | show / hide the hub |
| `Ctrl+Space` | SmartFix — select all, AI grammar fix, paste back |
| `Ctrl+Alt+Z` | prompt menu at the cursor |
| `Ctrl+Alt+A` | selection → AI Chat tab |
| `Ctrl+Alt+W` | hub always-on-top |
| `Ctrl+Alt+Y` | hub remember-position |
| `Ctrl+Alt+T` | pin ANY window on top |
| `Ctrl+Alt+C` / `P` / `K` / `M` | clipboard / prompts / links / calendar panel |
| `Ctrl+Shift+Q` | save page text as .md to Downloads |
| `Ctrl+Shift+W` | save page text as .md with a Save As dialog |
| `Ctrl+Shift+P` | launch PopupHub (path from `[External] popupHub`) |
| `Ctrl+Shift+Space` | quick action popup on the selection |
| `Ctrl+Shift+Alt+P` | launch the startup launcher (`[External] startupLauncher`) |
| `Alt+H` | Windows dictation |
| `XButton2` | drag any window from anywhere |
| `Ctrl+Alt+1` … `Ctrl+Alt+0` | paste slots 1–10 |

Module hotkeys (defined in their own module file):

| Shortcut | Module |
|---|---|
| `Ctrl+Alt+Shift+Y` | fetch the active YouTube transcript |
| `Ctrl+Alt+Shift+E` | export the active browser conversation |
| `Ctrl+Shift+C` (Claude/ChatGPT desktop) | conversation export |
| `Ctrl+Alt+Shift+C` / `Ctrl+Alt+Shift+R` | centre window / cycle size presets |
| `Ctrl+Alt+H` | highlight chooser on/off (off by default) |
| `Ctrl+Alt+Shift+X` | auto-clicker emergency stop |
| `Ctrl+Alt+Space` / `Ctrl+Alt+E` / `Ctrl+Alt+I` / `Ctrl+Alt+O` | window-capture-router route / pick / inspect / OCR |
| `Shift+F5` / `Shift+F6` / `Shift+F7` | capture-router learn pane / Claude artifacts / tips |
| hold `MButton` + drag | gesture launcher strip |

## Data flow

```
copy text
  → AHK OnClipboardChange (hotkeys.ahk) → 300 ms debounce → POST /api/clips → SQLite
  → Clipboard tab refreshes every 20 s, clipboard.html polls every 2 s

assign a clip to slot 5 (hub tab or HTML panel)
  → PUT /api/clips/{id} {slot:5} → server writes data\slot_cache\slot_5.txt
  → Ctrl+Alt+5 reads that .txt and pastes — works even with the server down

Ctrl+Space
  → AHK copies the selection → POST /api/ai/chat → server calls Claude/OpenAI
  → AHK pastes the corrected text back
```

## API

`GET /health`, `GET /api/status`
`GET|POST /api/clips`, `GET|PUT|PATCH|DELETE /api/clips/{id}`, `GET /api/slots/refresh`
`GET|POST /api/prompts`, `DELETE /api/prompts/{id}`
`GET|POST /api/bookmarks`, `DELETE /api/bookmarks/{id}`
`GET|POST /api/tags`, `DELETE /api/tags/{id}`
`GET|POST /api/tasks`, `PUT|PATCH|DELETE /api/tasks/{id}`
`GET /api/window-state`, `POST /window/position`, `POST /window/pin`
`POST /api/ai/chat`
`GET /clipboard`, `/prompts`, `/links`, `/calendar`

## Structural rules (keep these or the script breaks)

* **`main.ahk` owns every global and the whole boot sequence.** Its `#Include`
  lines sit at the *bottom* of the file, after `return`, because AHK ends the
  auto-execute section at the first hotkey definition — anything included above
  the boot code would stop it from ever running.
* **Included files contain definitions only.** No top-level statements: their
  set-up work happens in an init function called from `Hub_Boot()`.
* A module exposes `<Name>_Init()`, is listed in `modules/manifest.ahk`, and calls
  `RegisterTab(name, buildFn, order)` with order 70+ (core tabs use 10–40).
* AHK v2 syntax only. Dark mode everywhere. No CDN in the panels.

## Deviations from the build spec (deliberate)

* **`clipboard_watch.py` is not built.** The spec's later section replaces the
  Python watcher with the AHK clipboard bridge; the server is a pure data API.
* **`json.ahk` is a fifth core file.** Regex-scraped JSON was one of v2's weak
  points, so parsing lives in one tested place instead of being spread around.
* **`Ctrl+Shift+Q` stays SaveMarkdownAuto.** The spec assigns it twice (core
  hotkey table and the capture-router tips); the router's tips moved to `Shift+F7`.
* **`start_server.ps1` logs stdout and stderr to two files.** PowerShell's
  `Start-Process` refuses to redirect both streams to the same file. It also
  skips launching when something is already listening on 3456.
* **`apps\ExtraClipboard\` is not bundled.** The tray entry launches
  `apps\ExtraClipboard\ExtraClipboard.ahk` and reports politely when it is absent —
  copy the standalone app there. Same for Stratum via `[External] stratum`.
* **Panels persist their own geometry** through `sendBeacon` on unload, so no AHK
  window-state writer duplicates that job.
* **Two files exceed the spec's size caps:** `gui.ahk` is ~1270 lines (cap 800) and
  `server.py` ~660 (cap 500). Everything in them is live code — five tab builders
  with their own logic in one, the full REST surface in the other. Splitting either
  one would have meant inventing files the spec's tree does not have, so the tree
  won. `gui.ahk` splits cleanly along the Clipboard-tab boundary (~230 lines) if you
  would rather have the smaller files.

## What is verified, and what is not

Verified on Linux in CI-style testing while building:

* every server endpoint above, via HTTP: clip create/update/delete, slot cache
  writing *and* stale-slot cleanup, prompts/bookmarks/tags/tasks CRUD, window
  state, status, and the AI proxy's missing-key error path;
* corrupt-database quarantine on a cold start, then a clean rebuild of the schema;
* all four HTML panels driven in a real headless Chromium against the live server —
  rendering, search/filters, slot assignment, dialogs, task completion, drag
  reorder, and aggregate mode (three rapid captures folded into one clip, extras
  deleted). Zero console/page errors.

**Not verified by running:** the AutoHotkey side. There is no AHK runtime on Linux,
so `main.ahk`, `hotkeys.ahk`, `gui.ahk`, `json.ahk` and the nine modules were written
to v2 semantics and checked with a static pass (brace/paren balance, every called
function resolvable at load time, no v1-isms, no ambiguous `name (expr)`
concatenation) — but they have not been executed. Expect to smoke-test on Windows:
launch `main.ahk`, confirm the five core tabs plus the four module tabs build, then
walk the hotkey table.

**Live AI calls are untested** — no API key was used. The request/response shapes
follow the Anthropic Messages API and the OpenAI chat completions API.
