; ============================================================
;  AI-HUB v3 - main.ahk  (entry point)
;
;  IMPORTANT STRUCTURAL RULE
;  The auto-execute section ends at the first hotkey definition,
;  so every #Include sits at the BOTTOM of this file and the
;  included files contain definitions only - no top-level code.
;  All start-up work happens in Hub_Boot() below.
; ============================================================

#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, Off
#Warn LocalSameAsGlobal, Off
#UseHook

SetWorkingDir(A_ScriptDir)
SendMode("Input")
SetTitleMatchMode(2)
CoordMode("Mouse", "Screen")
CoordMode("ToolTip", "Screen")

; ── theme ──────────────────────────────────────────────────
global DARK_BG     := "0f0f0f"
global DARK_CTRL   := "181818"
global DARK_BORDER := "2a2a2a"
global DARK_TEXT   := "DDDDDD"
global DARK_ACCENT := "3d5afe"
global INPUT_BG    := "1a1a1a"
global INPUT_TEXT  := "E0E0E0"

; ── paths ──────────────────────────────────────────────────
global CFG_DIR        := A_ScriptDir "\config"
global DATA_DIR       := A_ScriptDir "\data"
global LOG_DIR        := A_ScriptDir "\logs"
global PANEL_DIR      := A_ScriptDir "\panels"
global MODULE_DIR     := A_ScriptDir "\modules"
global SLOT_DIR       := DATA_DIR "\slot_cache"
global CONFIG_FILE    := CFG_DIR "\settings.ini"
global HOTKEY_FILE    := CFG_DIR "\hotkeys.ini"
global HOTSTR_FILE    := CFG_DIR "\hotstrings.sav"
global PROMPTS_FILE   := CFG_DIR "\prompts.json"
global SYSPROMPT_FILE := CFG_DIR "\sysprompts.json"
global GESTURE_FILE   := CFG_DIR "\gestures.json"
global WINSTATE_FILE  := DATA_DIR "\window_state.json"
global LOG_FILE       := LOG_DIR "\hub.log"
global SERVER_URL     := "http://127.0.0.1:3456"

; ── state ──────────────────────────────────────────────────
global HUB_CORE_LOADED := true
global gShell := {}                  ; GUI controls (plain object, not Map)
global gTabRegistry := []            ; {name, buildFn, order}
global gTabIndex := Map()
global gItems := []                  ; hotkeys + hotstrings
global gHKMap := Map()
global gHSMap := Map()
global gPrompts := []
global gSystemPrompts := []
global gChatHistory := []
global gClips := []                  ; last synced clip list (Maps)
global gClipRows := []               ; clips currently shown in the history LV
global gSelectedText := ""
global gEditingIndex := 0
global gEditingPromptIndex := 0
global gAlwaysOnTop := false
global gRememberPos := false
global gClipBridgeEnabled := true
global gClipPendingText := ""
global gLastClipText := ""
global gSavedX := "", gSavedY := "", gSavedW := "", gSavedH := ""

Hub_Boot()
return                               ; end of the auto-execute section

; ============================================================
;  BOOT
; ============================================================

Hub_Boot() {
    global gAlwaysOnTop, gRememberPos, gClipBridgeEnabled
    global gSavedX, gSavedY, gSavedW, gSavedH

    EnsureLayout()
    EnsureConfig()

    gAlwaysOnTop      := CfgBool("Utilities", "alwaysOnTop", "0")
    gRememberPos      := CfgBool("Utilities", "rememberPos", "1")
    gClipBridgeEnabled := CfgBool("Utilities", "clipboardBridge", "1")
    gSavedX := Cfg("Utilities", "savedX", "")
    gSavedY := Cfg("Utilities", "savedY", "")
    gSavedW := Cfg("Utilities", "savedW", "")
    gSavedH := Cfg("Utilities", "savedH", "")

    StartServer()

    LoadPrompts()
    LoadSysPrompts()
    Hotkeys_Init()
    ClipBridge_Init()

    RegisterBuiltInTabs()
    Modules_InitAll()

    SetupTray()
    SetTimer(Hub_FirstPaint, -1500)   ; give the server a moment to bind :3456
}

Hub_FirstPaint() {
    Hub_CreateGUI()
    LoadSettings()
    Chat_RefreshSysDDL()
    Clipboard_Init()
    Hub_Show()
    SetTimer(LaunchStartupPanels, -2000)
}

EnsureLayout() {
    global CFG_DIR, DATA_DIR, LOG_DIR, SLOT_DIR
    for _, dir in [CFG_DIR, DATA_DIR, LOG_DIR, SLOT_DIR] {
        if !DirExist(dir)
            try DirCreate(dir)
    }
}

; First run: write sane defaults so nothing is missing.
EnsureConfig() {
    global CONFIG_FILE, HOTKEY_FILE, HOTSTR_FILE, PROMPTS_FILE, GESTURE_FILE
    if !FileExist(CONFIG_FILE) {
        FileAppend("
        (
[Settings]
provider=OpenAI
openaiKey=
openaiModel=gpt-4o-mini
openaiEndpoint=https://api.openai.com/v1/chat/completions
claudeKey=
claudeModel=claude-sonnet-4-20250514
claudeEndpoint=https://api.anthropic.com/v1/messages

[StartupPanels]
clipboard=1
prompts=1
links=0
calendar=1

[Utilities]
alwaysOnTop=0
rememberPos=1
clipboardBridge=1
savedX=
savedY=
savedW=
savedH=

[External]
popupHub=
startupLauncher=
stratum=

[GestureLauncher]
enabled=1
trigger=MButton
threshold=40
        )", CONFIG_FILE, "UTF-8")
    }
    if !FileExist(HOTKEY_FILE)
        FileAppend("; COMBO|DESCRIPTION|ACTION(send|run)|PAYLOAD`n", HOTKEY_FILE, "UTF-8")
    if !FileExist(HOTSTR_FILE)
        FileAppend("; TRIGGER|REPLACEMENT`n", HOTSTR_FILE, "UTF-8")
    if !FileExist(PROMPTS_FILE)
        FileAppend(JSON_Stringify([
            Map("id", "pr_summarize", "name", "summarize", "category", "general",
                "template", "Summarize the following clearly and concisely:`n`n{text}",
                "replace", false, "popup", true),
            Map("id", "pr_fix", "name", "fix", "category", "writing",
                "template", "Fix grammar, spelling and coherence. Return only the corrected text.`n`n{text}",
                "replace", true, "popup", false)
        ], "  "), PROMPTS_FILE, "UTF-8")
    if !FileExist(GESTURE_FILE)
        FileAppend(GestureDefaultsJson(), GESTURE_FILE, "UTF-8")
}

StartServer() {
    script := A_ScriptDir "\start_server.ps1"
    if !FileExist(script) {
        Hub_Log("start_server.ps1 missing - server not started")
        return
    }
    ps := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
    try Run('"' ps '" -ExecutionPolicy Bypass -WindowStyle Hidden -File "' script '"', A_ScriptDir, "Hide")
    catch as e
        Hub_Log("Server launch failed: " e.Message)
}

LaunchStartupPanels() {
    panels := Map("clipboard", "1", "prompts", "1", "links", "0", "calendar", "1")
    for key, fallback in panels {
        if CfgBool("StartupPanels", key, fallback)
            LaunchHtmlPanel(PanelUrl(key), PanelTitle(key))
    }
}

Hub_Log(message) {
    global LOG_FILE, LOG_DIR
    try {
        if !DirExist(LOG_DIR)
            DirCreate(LOG_DIR)
        FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  " message "`n", LOG_FILE, "UTF-8")
    }
}

; ============================================================
;  INCLUDES  (definitions only - must stay at the bottom)
; ============================================================
#Include %A_ScriptDir%\json.ahk
#Include %A_ScriptDir%\hotkeys.ahk
#Include %A_ScriptDir%\gui.ahk
#Include %A_ScriptDir%\modules\manifest.ahk
