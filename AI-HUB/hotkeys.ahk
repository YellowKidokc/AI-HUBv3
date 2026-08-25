; ============================================================
;  AI-HUB v3 - hotkeys.ahk
;  Global hotkeys, hotstring engine, user hotkey engine,
;  clipboard bridge, HTTP/AI helpers, panel launcher.
;  Definitions only - no top-level statements (see main.ahk).
; ============================================================

; ============================================================
;  BOOT HOOKS (called from main.ahk)
; ============================================================

Hotkeys_Init() {
    LoadItems()
    Register_All()
    Slots_Refresh()
    SetTimer(Slots_Refresh, 30000)
}

ClipBridge_Init() {
    global gClipBridgeEnabled, gLastClipText
    gLastClipText := ""
    if gClipBridgeEnabled
        OnClipboardChange(Clip_OnChange, 1)
}

; ============================================================
;  CONFIG / HTTP HELPERS
; ============================================================

Cfg(section, key, default := "") {
    global CONFIG_FILE
    try
        return IniRead(CONFIG_FILE, section, key, default)
    catch
        return default
}

CfgSet(section, key, value) {
    global CONFIG_FILE
    try IniWrite(value, CONFIG_FILE, section, key)
}

CfgBool(section, key, default := "1") {
    return Cfg(section, key, default) = "1"
}

ServerUrl(path) {
    global SERVER_URL
    return SERVER_URL path
}

; Blocking GET. Returns response text, or "" when the server is unreachable.
Http_Get(path, timeoutSec := 10) {
    try {
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        req.SetTimeouts(2000, 2000, timeoutSec * 1000, timeoutSec * 1000)
        req.Open("GET", ServerUrl(path), false)
        req.Send()
        return req.ResponseText
    } catch as e {
        Hub_Log("HTTP GET " path " failed: " e.Message)
        return ""
    }
}

; Blocking JSON POST/PUT/DELETE. Returns response text ("" on failure).
Http_Send(method, path, jsonBody := "", timeoutSec := 120) {
    try {
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        req.SetTimeouts(2000, 2000, timeoutSec * 1000, timeoutSec * 1000)
        req.Open(method, ServerUrl(path), false)
        req.SetRequestHeader("Content-Type", "application/json")
        req.Send(jsonBody)
        return req.ResponseText
    } catch as e {
        Hub_Log("HTTP " method " " path " failed: " e.Message)
        return ""
    }
}

; Fire-and-forget POST - never blocks the caller (used by the clipboard bridge).
Http_PostAsync(path, jsonBody) {
    try {
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        req.Open("POST", ServerUrl(path), true)     ; async
        req.SetRequestHeader("Content-Type", "application/json")
        req.Send(jsonBody)
    } catch as e {
        Hub_Log("HTTP async POST " path " failed: " e.Message)
    }
}

; ============================================================
;  AI (routed through the server so keys stay out of AHK)
; ============================================================

; history: array of Maps {role, content}. Returns Map {ok, text, error}.
AI_Chat(userText, history := "", systemPrompt := "", provider := "", model := "") {
    messages := []
    if IsObject(history) {
        for msg in history
            messages.Push(msg)
    }
    messages.Push(Map("role", "user", "content", userText))

    body := Map("messages", messages)
    body["provider"] := provider != "" ? provider : Cfg("Settings", "provider", "OpenAI")
    if (model != "")
        body["model"] := model
    if (systemPrompt != "")
        body["system"] := systemPrompt

    raw := Http_Send("POST", "/api/ai/chat", JSON_Stringify(body))
    if (raw = "")
        return Map("ok", false, "text", "", "error", "Server unreachable on " ServerUrl(""))
    try {
        data := JSON_Parse(raw)
    } catch as e {
        return Map("ok", false, "text", "", "error", "Bad response: " e.Message)
    }
    if JSON_Get(data, "ok", false)
        return Map("ok", true, "text", JSON_Str(data, "text"), "error", "")
    return Map("ok", false, "text", "", "error", JSON_Str(data, "detail", "AI request failed"))
}

; ============================================================
;  CLIPBOARD HELPERS
; ============================================================

SafePaste(text) {
    old := ClipboardAll()
    A_Clipboard := text
    if ClipWait(1)
        Send("^v")
    Sleep(80)
    A_Clipboard := old
}

; Backspace the trigger, then paste - fixes the browser first-letter bug.
HotstringPaste(text, backspaceCount) {
    Send("{Backspace " backspaceCount "}")
    Sleep(30)
    SafePaste(text)
}

; Copy the current selection without destroying the user's clipboard.
GetSelectedText(selectAll := false) {
    old := ClipboardAll()
    A_Clipboard := ""
    if selectAll
        Send("^a")
    Sleep(60)
    Send("^c")
    got := ClipWait(1)
    text := got ? A_Clipboard : ""
    A_Clipboard := old
    return text
}

Toast(msg, ms := 1200) {
    ToolTip(msg)
    SetTimer(() => ToolTip(), -ms)
}

; ============================================================
;  CLIPBOARD BRIDGE  (AHK captures, server stores)
; ============================================================

Clip_OnChange(dataType) {
    global gClipPendingText
    if (dataType != 1)                       ; 1 = plain text
        return
    text := ""
    try text := A_Clipboard
    if (StrLen(Trim(text)) < 3)
        return
    gClipPendingText := text
    SetTimer(Clip_Flush, -300)               ; debounce: last write wins
}

Clip_Flush() {
    global gClipPendingText, gLastClipText
    text := gClipPendingText
    if (text = "" || text = gLastClipText)
        return
    gLastClipText := text
    Http_PostAsync("/api/clips", JSON_Stringify(Map("content", text, "category", "clipboard")))
}

; Push whatever is on the OS clipboard to the server right now.
Clip_SaveCurrent(title := "") {
    global gLastClipText
    text := ""
    try text := A_Clipboard
    if (Trim(text) = "") {
        Toast("Clipboard is empty")
        return false
    }
    gLastClipText := text
    body := Map("content", text, "category", "clipboard")
    if (title != "")
        body["title"] := title
    Http_Send("POST", "/api/clips", JSON_Stringify(body))
    Toast("Saved to clipboard history")
    return true
}

; ============================================================
;  SLOTS  (Ctrl+Alt+1..0 read plain .txt files - works offline)
; ============================================================

PasteSlot(n) {
    global SLOT_DIR
    file := SLOT_DIR "\slot_" n ".txt"
    if !FileExist(file) {
        Toast("Slot " n " is empty")
        return
    }
    text := ""
    try text := FileRead(file, "UTF-8")
    if (text = "") {
        Toast("Slot " n " is empty")
        return
    }
    A_Clipboard := text
    if ClipWait(0.6)
        Send("^v")
}

SlotRead(n) {
    global SLOT_DIR
    file := SLOT_DIR "\slot_" n ".txt"
    if !FileExist(file)
        return ""
    try
        return FileRead(file, "UTF-8")
    catch
        return ""
}

Slots_Refresh() {
    Http_Get("/api/slots/refresh", 5)
}

; Assign a clip id to a slot, then rewrite the .txt cache.
Slot_AssignClip(clipId, slot) {
    Http_Send("PUT", "/api/clips/" clipId, JSON_Stringify(Map("slot", slot)))
    Slots_Refresh()
}

; Assign arbitrary text (e.g. the OS clipboard) to a slot.
Slot_AssignText(text, slot) {
    raw := Http_Send("POST", "/api/clips", JSON_Stringify(Map("content", text, "category", "clipboard")))
    if (raw = "")
        return false
    try {
        clip := JSON_Parse(raw)
        id := JSON_Str(clip, "id")
    } catch {
        return false
    }
    if (id = "")
        return false
    Slot_AssignClip(id, slot)
    return true
}

Slot_Clear(slot) {
    global SLOT_DIR
    raw := Http_Get("/api/clips?limit=1000")
    if (raw != "") {
        try {
            for clip in JSON_Parse(raw) {
                if (JSON_Num(clip, "slot", 0) = slot)
                    Http_Send("PUT", "/api/clips/" JSON_Str(clip, "id"), JSON_Stringify(Map("slot", "")))
            }
        }
    }
    try FileDelete(SLOT_DIR "\slot_" slot ".txt")
    Slots_Refresh()
}

; ============================================================
;  HTML PANELS (Edge --app)
; ============================================================

PanelUrl(key) {
    return ServerUrl("/" key)
}

PanelTitle(key) {
    return "AI-HUB " StrTitle(key)
}

FindEdge() {
    for _, path in ["C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
                    "C:\Program Files\Microsoft\Edge\Application\msedge.exe"] {
        if FileExist(path)
            return path
    }
    return "msedge.exe"
}

LaunchHtmlPanel(url, title) {
    winTitle := title " ahk_exe msedge.exe"
    if WinExist(winTitle) {
        hwnd := WinGetID(winTitle)
        HideFromTaskbar(hwnd)
        ApplyPanelState(hwnd, title)
        WinActivate(winTitle)
        return
    }
    edge := FindEdge()
    args := ' --app="' url '"'
        . ' --window-name="' title '"'
        . ' --no-first-run --no-default-browser-check'
        . ' --disable-extensions --disable-background-networking --disable-sync'
    try Run('"' edge '"' args)
    SetTimer(PanelSettle.Bind(title, A_TickCount), 500)
}

; Poll for the freshly opened panel, then hide it from the taskbar and
; restore its saved geometry. Gives up after 15 s.
PanelSettle(title, startTick) {
    if (A_TickCount - startTick > 15000) {
        SetTimer(, 0)
        return
    }
    winTitle := title " ahk_exe msedge.exe"
    if WinExist(winTitle) {
        hwnd := WinGetID(winTitle)
        HideFromTaskbar(hwnd)
        ApplyPanelState(hwnd, title)
        SetTimer(, 0)
    }
}

ApplyPanelState(hwnd, title) {
    global WINSTATE_FILE
    if !FileExist(WINSTATE_FILE)
        return
    try {
        state := JSON_Parse(FileRead(WINSTATE_FILE, "UTF-8"))
        if !(state is Map) || !state.Has(title)
            return
        entry := state[title]
        WinGetPos(&curX, &curY, &curW, &curH, "ahk_id " hwnd)
        x := JSON_Num(entry, "x", curX)
        y := JSON_Num(entry, "y", curY)
        w := JSON_Num(entry, "w", curW)
        h := JSON_Num(entry, "h", curH)
        if (w > 100 && h > 100)
            WinMove(x, y, w, h, "ahk_id " hwnd)
        if JSON_Get(entry, "pinned", false)
            WinSetAlwaysOnTop(1, "ahk_id " hwnd)
    } catch as e {
        Hub_Log("Panel state restore failed for " title ": " e.Message)
    }
}

HideFromTaskbar(hwnd) {
    GWL_EXSTYLE := -20
    WS_EX_APPWINDOW := 0x40000
    WS_EX_TOOLWINDOW := 0x80
    try {
        exStyle := DllCall("GetWindowLongPtr", "Ptr", hwnd, "Int", GWL_EXSTYLE, "Ptr")
        exStyle := (exStyle | WS_EX_TOOLWINDOW) & ~WS_EX_APPWINDOW
        DllCall("SetWindowLongPtr", "Ptr", hwnd, "Int", GWL_EXSTYLE, "Ptr", exStyle)
        DllCall("ShowWindow", "Ptr", hwnd, "Int", 0)
        DllCall("ShowWindow", "Ptr", hwnd, "Int", 5)
    }
}

LaunchClipboardPanel(*) => LaunchHtmlPanel(PanelUrl("clipboard"), PanelTitle("clipboard"))
LaunchPromptsPanel(*)   => LaunchHtmlPanel(PanelUrl("prompts"),   PanelTitle("prompts"))
LaunchLinksPanel(*)     => LaunchHtmlPanel(PanelUrl("links"),     PanelTitle("links"))
LaunchCalendarPanel(*)  => LaunchHtmlPanel(PanelUrl("calendar"),  PanelTitle("calendar"))

; ============================================================
;  SMART FIX  (Ctrl+Space)
; ============================================================

SmartFix(*) {
    text := GetSelectedText(true)
    if (Trim(text) = "") {
        Toast("Nothing to fix")
        return
    }
    Toast("SmartFix: thinking...", 4000)
    sys := "Fix grammar, spelling, and coherence. Return only the corrected text, no explanations."
    result := AI_Chat(text, "", sys)
    if !result["ok"] {
        Toast("SmartFix failed: " result["error"], 3000)
        return
    }
    fixed := SmartFixClean(result["text"])
    if (Trim(fixed) = "") {
        Toast("SmartFix returned nothing", 2000)
        return
    }
    ToolTip()
    SafePaste(fixed)
}

; Strip the code fences / "here is" preambles some models add.
SmartFixClean(text) {
    fence := Chr(96) Chr(96) Chr(96)          ; ``` without escaping headaches
    text := Trim(text, " `t`r`n")
    if RegExMatch(text, "s)^" fence "[a-zA-Z]*\R(.*)\R" fence "$", &m)
        text := m[1]
    text := RegExReplace(text, "i)^(here('| i)s (the )?(corrected|fixed)[^:]*:\s*)", "")
    return Trim(text, " `t`r`n")
}

; ============================================================
;  MARKDOWN CAPTURE  (Ctrl+Shift+Q / Ctrl+Shift+W)
; ============================================================

MakeSafeFilename(text) {
    name := RegExReplace(SubStr(Trim(text), 1, 60), "[\\/:*?""<>|`r`n`t]", " ")
    name := Trim(RegExReplace(name, "\s+", " "))
    return name = "" ? "capture" : name
}

BuildMarkdown(text, title) {
    return "---`ntitle: " title "`nsaved: " FormatTime(, "yyyy-MM-dd HH:mm:ss") "`nsource: AI-HUB`n---`n`n" text
}

DownloadsDir() {
    dir := EnvGet("USERPROFILE") "\Downloads"
    if !DirExist(dir)
        dir := A_Desktop
    return dir
}

SaveMarkdownAuto(*) {
    text := GetSelectedText(true)
    if (Trim(text) = "") {
        Toast("Nothing to save")
        return
    }
    title := MakeSafeFilename(StrSplit(text, "`n")[1])
    path := DownloadsDir() "\" FormatTime(, "yyyyMMdd_HHmmss") "_" title ".md"
    try {
        FileAppend(BuildMarkdown(text, title), path, "UTF-8")
        Toast("Saved " title ".md", 1800)
    } catch as e {
        Toast("Save failed: " e.Message, 2500)
    }
}

SaveMarkdownAs(*) {
    text := GetSelectedText(true)
    if (Trim(text) = "") {
        Toast("Nothing to save")
        return
    }
    title := MakeSafeFilename(StrSplit(text, "`n")[1])
    path := FileSelect("S8", DownloadsDir() "\" title ".md", "Save page as Markdown", "Markdown (*.md)")
    if (path = "")
        return
    if !RegExMatch(path, "i)\.md$")
        path .= ".md"
    try {
        if FileExist(path)
            FileDelete(path)
        FileAppend(BuildMarkdown(text, title), path, "UTF-8")
        Toast("Saved " path, 1800)
    } catch as e {
        Toast("Save failed: " e.Message, 2500)
    }
}

; ============================================================
;  WINDOW HELPERS
; ============================================================

PinActiveWindow(*) {
    hwnd := WinExist("A")
    if !hwnd
        return
    isTop := WinGetExStyle("ahk_id " hwnd) & 0x8      ; WS_EX_TOPMOST
    WinSetAlwaysOnTop(isTop ? 0 : 1, "ahk_id " hwnd)
    Toast(isTop ? "Unpinned" : "Pinned on top")
}

; Drag any window from anywhere while XButton2 is held.
WinCardinalMover(*) {
    CoordMode("Mouse", "Screen")
    MouseGetPos(&startX, &startY, &hwnd)
    if !hwnd
        return
    root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr")   ; GA_ROOT
    if !root
        return
    try {
        if (WinGetMinMax("ahk_id " root) = 1)
            WinRestore("ahk_id " root)
        WinGetPos(&winX, &winY, , , "ahk_id " root)
    } catch
        return
    while GetKeyState("XButton2", "P") {
        MouseGetPos(&curX, &curY)
        try WinMove(winX + (curX - startX), winY + (curY - startY), , , "ahk_id " root)
        Sleep(10)
    }
}

; ============================================================
;  EXTERNAL LAUNCHERS
; ============================================================

RunExternal(settingKey, label) {
    path := Cfg("External", settingKey, "")
    if (path = "" || !FileExist(path)) {
        Toast(label " path not set - add [External] " settingKey " to config\settings.ini", 3000)
        return
    }
    try Run('"' path '"')
}

RunPopupHub(*)        => RunExternal("popupHub", "PopupHub")
RunStartupLauncher(*) => RunExternal("startupLauncher", "Startup launcher")

; ============================================================
;  QUICK ACTIONS  (Ctrl+Shift+Space)
; ============================================================

QuickActionPopup(*) {
    global gSelectedText, gPrompts
    gSelectedText := GetSelectedText()
    if (Trim(gSelectedText) = "") {
        Toast("Select some text first")
        return
    }
    menu := Menu()
    menu.Add("Fix grammar (SmartFix)", (*) => RunQuickAction("Fix grammar, spelling, and coherence. Return only the corrected text.`n`n{text}"))
    menu.Add("Summarize", (*) => RunQuickAction("Summarize the following clearly and concisely:`n`n{text}"))
    menu.Add("Explain simply", (*) => RunQuickAction("Explain the following in plain language:`n`n{text}"))
    menu.Add("Rewrite professionally", (*) => RunQuickAction("Rewrite the following in a clear professional tone. Return only the rewrite.`n`n{text}"))
    menu.Add()
    menu.Add("Send to AI Chat tab", (*) => QuickAIChat())
    menu.Add("Save to clipboard history", (*) => Clip_SaveCurrent())
    if (gPrompts.Length > 0) {
        menu.Add()
        for i, prompt in gPrompts {
            if (i > 15)
                break
            menu.Add("/" prompt.name, RunPromptOnSelection.Bind(i))
        }
    }
    menu.Show()
}

RunQuickAction(template) {
    global gSelectedText
    prompt := StrReplace(template, "{text}", gSelectedText)
    Toast("Working...", 4000)
    result := AI_Chat(prompt)
    ToolTip()
    if !result["ok"] {
        Toast("AI failed: " result["error"], 3000)
        return
    }
    SafePaste(result["text"])
}

RunPromptOnSelection(index, *) {
    global gPrompts, gSelectedText
    if (index < 1 || index > gPrompts.Length)
        return
    prompt := gPrompts[index]
    filled := InStr(prompt.template, "{text}")
        ? StrReplace(prompt.template, "{text}", gSelectedText)
        : prompt.template "`n`n" gSelectedText
    Toast("Running /" prompt.name "...", 4000)
    result := AI_Chat(filled)
    ToolTip()
    if !result["ok"] {
        Toast("AI failed: " result["error"], 3000)
        return
    }
    if prompt.popup
        ShowResultPopup("/" prompt.name, result["text"])
    else if prompt.replace
        SafePaste(result["text"])
    else
        A_Clipboard := result["text"]
}

ShowResultPopup(title, text) {
    global DARK_BG, DARK_TEXT, INPUT_BG
    popup := Gui("+AlwaysOnTop +Resize", "AI-HUB - " title)
    popup.BackColor := DARK_BG
    popup.SetFont("s10 c" DARK_TEXT, "Segoe UI")
    edit := popup.Add("Edit", "xm ym w620 h360 ReadOnly -Wrap +VScroll Background" INPUT_BG, text)
    ApplyDarkTheme(edit)
    popup.Add("Button", "xm y+8 w120", "Copy").OnEvent("Click", (*) => (A_Clipboard := text, Toast("Copied")))
    popup.Add("Button", "x+8 w120", "Paste").OnEvent("Click", (*) => (popup.Hide(), SafePaste(text)))
    popup.Add("Button", "x+8 w120", "Close").OnEvent("Click", (*) => popup.Destroy())
    ApplyDarkTitleBar(popup.Hwnd)
    popup.Show()
}

QuickAIChat(*) {
    global gShell, gSelectedText
    text := GetSelectedText()
    if (Trim(text) != "")
        gSelectedText := text
    Hub_Show()
    SetActiveTabByName("AI Chat")
    try {
        gShell.chatInput.Value := gSelectedText
        gShell.chatInput.Focus()
    }
}

; ============================================================
;  HOTSTRING + USER HOTKEY ENGINE
; ============================================================

; gItems entries: {Kind, Trigger, Desc, Action, Output, Opts}
LoadItems() {
    global gItems, HOTKEY_FILE, HOTSTR_FILE
    gItems := []

    text := ""
    try text := FileRead(HOTKEY_FILE, "UTF-8")
    for _, line in StrSplit(text, "`n", "`r") {
        line := Trim(line)
        if (line = "" || SubStr(line, 1, 1) = ";")
            continue
        parts := StrSplit(line, "|")
        if (parts.Length < 4)
            continue
        gItems.Push({Kind: "Hotkey", Trigger: parts[1], Desc: parts[2],
                     Action: (parts[3] = "run" ? "run" : "send"), Output: parts[4], Opts: ""})
    }

    text := ""
    try text := FileRead(HOTSTR_FILE, "UTF-8")
    for _, line in StrSplit(text, "`n", "`r") {
        line := Trim(line)
        if (line = "" || SubStr(line, 1, 1) = ";")
            continue
        if RegExMatch(line, "U)^:(?<opts>.*?):(?<abbr>.*?)::(?<repl>.*)$", &m) {
            ; legacy AHK-native form
            gItems.Push({Kind: "Hotstring", Trigger: m["abbr"], Desc: "",
                         Action: "send", Output: m["repl"], Opts: m["opts"]})
            continue
        }
        parts := StrSplit(line, "|")
        if (parts.Length < 2)
            continue
        gItems.Push({Kind: "Hotstring", Trigger: SubStr(parts[1], 1, 32), Desc: "",
                     Action: "send", Output: parts[2], Opts: "*C"})
    }
}

SaveItems() {
    global gItems, HOTKEY_FILE, HOTSTR_FILE
    hk := "; COMBO|DESCRIPTION|ACTION(send|run)|PAYLOAD`n"
    hs := "; TRIGGER|REPLACEMENT`n"
    for item in gItems {
        if (item.Kind = "Hotkey")
            hk .= item.Trigger "|" item.Desc "|" item.Action "|" item.Output "`n"
        else
            hs .= item.Trigger "|" item.Output "`n"
    }
    try FileDelete(HOTKEY_FILE)
    try FileDelete(HOTSTR_FILE)
    FileAppend(hk, HOTKEY_FILE, "UTF-8")
    FileAppend(hs, HOTSTR_FILE, "UTF-8")
}

Register_All() {
    global gItems, gHKMap, gHSMap
    for item in gItems {
        if (item.Kind = "Hotkey") {
            try {
                Hotkey(item.Trigger, UserHotkey_Handler, "On")
                gHKMap[item.Trigger] := item
            } catch as e {
                Hub_Log("Bad hotkey '" item.Trigger "': " e.Message)
            }
        } else {
            opts := item.Opts != "" ? item.Opts : "*C"
            sig := ":" opts ":" item.Trigger
            try {
                Hotstring(sig, HotstringHandler(item.Output, StrLen(item.Trigger)), true)
                gHSMap[sig] := item.Output
            } catch as e {
                Hub_Log("Bad hotstring '" item.Trigger "': " e.Message)
            }
        }
    }
}

; Closure factory - keeps each hotstring bound to its own text.
HotstringHandler(text, triggerLen) {
    return (*) => HotstringPaste(text, triggerLen)
}

Unregister_All() {
    global gHKMap, gHSMap
    for trigger, _ in gHKMap
        try Hotkey(trigger, UserHotkey_Handler, "Off")
    gHKMap.Clear()
    for sig, _ in gHSMap
        try Hotstring(sig, , false)
    gHSMap.Clear()
}

ReRegister() {
    Unregister_All()
    Register_All()
}

UserHotkey_Handler(*) {
    global gHKMap
    if !gHKMap.Has(A_ThisHotkey)
        return
    item := gHKMap[A_ThisHotkey]
    if (item.Action = "run")
        try Run(item.Output)
    else
        SafePaste(item.Output)
}

; ============================================================
;  GLOBAL HOTKEYS
;  (module-owned hotkeys live in their own module files)
; ============================================================

^!g::ToggleHub()                       ; show / hide the hub
^Space::SmartFix()                     ; select-all -> AI grammar fix -> paste
^!z::ShowPromptMenu()                  ; prompt menu at the cursor (hotkey_menu)
^!a::QuickAIChat()                     ; selection -> AI Chat tab
^!w::ToggleAlwaysOnTop()               ; hub always-on-top
^!y::ToggleRememberPos()               ; hub remember-position
^!t::PinActiveWindow()                 ; pin ANY window on top
^!c::LaunchClipboardPanel()
^!p::LaunchPromptsPanel()
^!k::LaunchLinksPanel()
^!m::LaunchCalendarPanel()
^+q::SaveMarkdownAuto()
^+w::SaveMarkdownAs()
^+p::RunPopupHub()
^+Space::QuickActionPopup()
^+!p::RunStartupLauncher()
!h::Send("#h")                         ; Windows dictation
XButton2::WinCardinalMover()

^!1::PasteSlot(1)
^!2::PasteSlot(2)
^!3::PasteSlot(3)
^!4::PasteSlot(4)
^!5::PasteSlot(5)
^!6::PasteSlot(6)
^!7::PasteSlot(7)
^!8::PasteSlot(8)
^!9::PasteSlot(9)
^!0::PasteSlot(10)
