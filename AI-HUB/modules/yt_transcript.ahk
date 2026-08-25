; ============================================================
;  AI-HUB v3 - modules/yt_transcript.ahk
;  Watches for a YouTube video in the foreground browser and
;  offers to download its transcript. Fetching is done by an
;  external Python script (config: [YTTranscript] fetcher/python/exportDir).
;  Tab "YT" (order 75)
;  Hotkey: Ctrl+Alt+Shift+Y  fetch the active video now
; ============================================================

YT_Init() {
    global gYTEnabled, gYTSeen, gYTDwell, gYTLastTitle, gYTPromptOpen
    gYTSeen := Map()
    gYTDwell := 0
    gYTLastTitle := ""
    gYTPromptOpen := false
    gYTEnabled := CfgBool("YTTranscript", "watch", "1")

    RegisterTab("YT", BuildYTTab, 75)
    if gYTEnabled
        SetTimer(YT_Tick, 2000)
}

YT_Cfg(key, default) {
    return Cfg("YTTranscript", key, default)
}

YT_ExportDir() {
    dir := YT_Cfg("exportDir", "")
    if (dir = "")
        dir := A_ScriptDir "\data\transcripts"
    if !DirExist(dir)
        try DirCreate(dir)
    return dir
}

YT_Python() {
    return YT_Cfg("python", "python")
}

YT_Fetcher() {
    return YT_Cfg("fetcher", A_ScriptDir "\tools\yt_transcript_fetch.py")
}

; A YouTube video is on screen when the browser title ends with " - YouTube"
; and is not the home / feed page.
YT_ActiveVideoTitle() {
    hwnd := WinExist("A")
    if !hwnd
        return ""
    exe := ""
    try exe := WinGetProcessName("ahk_id " hwnd)
    if !RegExMatch(exe, "i)^(msedge|chrome|firefox|brave|opera)\.exe$")
        return ""
    title := ""
    try title := WinGetTitle("ahk_id " hwnd)
    if !RegExMatch(title, "i) - YouTube")
        return ""
    clean := RegExReplace(title, "i)\s*(-|—)\s*(Personal|Work)?\s*Microsoft.*$", "")
    clean := RegExReplace(clean, "i)\s*-\s*YouTube.*$", "")
    clean := RegExReplace(clean, "^\(\d+\)\s*", "")       ; strip the (3) unread badge
    if (Trim(clean) = "" || RegExMatch(clean, "i)^(YouTube|Home|Subscriptions|Trending)$"))
        return ""
    return Trim(clean)
}

YT_Tick() {
    global gYTDwell, gYTLastTitle, gYTSeen, gYTPromptOpen
    if gYTPromptOpen
        return
    title := YT_ActiveVideoTitle()
    if (title = "") {
        gYTDwell := 0, gYTLastTitle := ""
        return
    }
    if (title != gYTLastTitle) {
        gYTLastTitle := title, gYTDwell := 1
        return
    }
    gYTDwell += 1
    if (gYTDwell = 2 && !gYTSeen.Has(title))              ; ~4 s of dwell
        YT_AskDownload(title)
}

YT_AskDownload(title) {
    global gYTPromptOpen, gYTSeen, DARK_BG, DARK_TEXT
    gYTPromptOpen := true
    gYTSeen[title] := true

    ask := Gui("+AlwaysOnTop -MaximizeBox -MinimizeBox +ToolWindow", "AI-HUB - YouTube transcript")
    ask.BackColor := DARK_BG
    ask.SetFont("s10 c" DARK_TEXT, "Segoe UI")
    ask.Add("Text", "xm ym w360", "Download transcript?")
    ask.SetFont("s9 c" DARK_TEXT)
    ask.Add("Text", "xm y+6 w360", StrLen(title) > 90 ? SubStr(title, 1, 90) "..." : title)
    yes := ask.Add("Button", "xm y+12 w110 h30 Default", "Yes")
    no := ask.Add("Button", "x+8 yp w110 h30", "No")
    yes.OnEvent("Click", (*) => (ask.Destroy(), YT_Close(), YT_FetchActive()))
    no.OnEvent("Click", (*) => (ask.Destroy(), YT_Close()))
    ask.OnEvent("Close", (*) => YT_Close())
    ask.OnEvent("Escape", (*) => (ask.Destroy(), YT_Close()))
    ApplyDarkTitleBar(ask.Hwnd)
    ask.Show("AutoSize NoActivate")
}

YT_Close() {
    global gYTPromptOpen
    gYTPromptOpen := false
}

; Read the URL out of the browser address bar, then hand it to the fetcher.
YT_FetchActive(*) {
    url := YT_ReadAddressBar()
    if (url = "") {
        Toast("Could not read the address bar", 2500)
        return
    }
    YT_Fetch(url)
}

YT_ReadAddressBar() {
    old := ClipboardAll()
    A_Clipboard := ""
    Send("^l")
    Sleep(120)
    Send("^c")
    got := ClipWait(1)
    url := got ? Trim(A_Clipboard) : ""
    Send("{Escape}")
    A_Clipboard := old
    return RegExMatch(url, "i)youtu\.?be") ? url : ""
}

YT_Fetch(url) {
    fetcher := YT_Fetcher()
    if !FileExist(fetcher) {
        Toast("Fetcher not found: " fetcher, 3500)
        Hub_Log("YT fetcher missing: " fetcher)
        return
    }
    cmd := '"' YT_Python() '" "' fetcher '" "' url '" --out "' YT_ExportDir() '"'
    try {
        Run(cmd, A_ScriptDir, "Hide")
        Toast("Fetching transcript...", 2000)
        Hub_Log("YT fetch: " url)
    } catch as e {
        Toast("Fetch failed: " e.Message, 3000)
    }
}

BuildYTTab() {
    global gShell, gYTEnabled, DARK_TEXT, INPUT_BG
    g := gShell.gui

    gShell.ytWatch := g.Add("CheckBox", "x24 y52 " (gYTEnabled ? "Checked" : ""), "Watch for YouTube videos and offer the transcript")
    gShell.ytWatch.OnEvent("Click", (*) => YT_ToggleWatch())

    g.Add("Text", "x24 y88 c" DARK_TEXT, "Fetch a URL directly")
    gShell.ytUrl := g.Add("Edit", "x24 y108 w620 Background" INPUT_BG)
    g.Add("Button", "x+8 yp-2 w120 h28", "Fetch URL").OnEvent("Click", (*) => YT_FetchFromField())

    g.Add("Button", "x24 y152 w160 h32", "Fetch active video").OnEvent("Click", (*) => YT_FetchActive())
    g.Add("Button", "x+8 yp w160 h32", "Open export folder").OnEvent("Click", (*) => Run(YT_ExportDir()))
    g.Add("Button", "x+8 yp w160 h32", "Open hub log").OnEvent("Click", (*) => YT_OpenLog())
    g.Add("Button", "x+8 yp w160 h32", "Clear seen list").OnEvent("Click", (*) => YT_ClearSeen())

    g.Add("Text", "x24 y204 w1000 c" DARK_TEXT,
          "Paths come from config\settings.ini section [YTTranscript]: fetcher, python, exportDir. "
          "Ctrl+Alt+Shift+Y fetches the video in the foreground browser straight away.")
    gShell.ytStatus := g.Add("Edit", "x24 y248 w1060 h200 ReadOnly +Multi +VScroll Background" INPUT_BG,
                             "Fetcher: " YT_Fetcher() "`r`nExport: " YT_ExportDir())
}

YT_ToggleWatch() {
    global gShell, gYTEnabled
    gYTEnabled := gShell.ytWatch.Value ? true : false
    CfgSet("YTTranscript", "watch", gYTEnabled ? "1" : "0")
    SetTimer(YT_Tick, gYTEnabled ? 2000 : 0)
    Toast("YouTube watcher " (gYTEnabled ? "ON" : "OFF"))
}

YT_FetchFromField() {
    global gShell
    url := Trim(gShell.ytUrl.Value)
    if (url = "") {
        Toast("Paste a YouTube URL first")
        return
    }
    YT_Fetch(url)
}

YT_ClearSeen() {
    global gYTSeen
    gYTSeen := Map()
    Toast("Seen list cleared")
}

YT_OpenLog() {
    global LOG_FILE
    if FileExist(LOG_FILE)
        Run('notepad.exe "' LOG_FILE '"')
    else
        Toast("No log yet")
}

^!+y::YT_FetchActive()
