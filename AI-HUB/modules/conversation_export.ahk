; ============================================================
;  AI-HUB v3 - modules/conversation_export.ahk
;  Exports the conversation in the active browser tab to a
;  Markdown file with YAML frontmatter.
;  Tab "Export" (order 76)
;  Hotkeys: Ctrl+Alt+Shift+E  export the active browser page
;           Ctrl+Shift+C      in Claude / ChatGPT desktop, ask
;                             the app's own exporter instead
; ============================================================

ConvExport_Init() {
    RegisterTab("Export", BuildExportTab, 76)
}

ConvExport_Dir() {
    dir := Cfg("Export", "conversationDir", "")
    if (dir = "")
        dir := A_ScriptDir "\data\exports"
    if !DirExist(dir)
        try DirCreate(dir)
    return dir
}

ConvExport_IsDesktopApp() {
    exe := ""
    try exe := WinGetProcessName("ahk_id " WinExist("A"))
    return RegExMatch(exe, "i)^(claude|chatgpt)\.exe$") ? true : false
}

; Claude / ChatGPT desktop have their own copy hooks (userscript or built in),
; so we trigger those instead of scraping the window.
ConvExport_Active(*) {
    if ConvExport_IsDesktopApp() {
        Send("^+e")
        Toast("Asked the desktop app to export", 2000)
        return
    }
    title := ""
    try title := WinGetTitle("ahk_id " WinExist("A"))
    text := GetSelectedText(true)
    if (Trim(text) = "") {
        Toast("Nothing captured from this window", 2500)
        return
    }
    url := ConvExport_ReadAddressBar()
    ConvExport_Write(text, title, url)
}

ConvExport_ReadAddressBar() {
    exe := ""
    try exe := WinGetProcessName("ahk_id " WinExist("A"))
    if !RegExMatch(exe, "i)^(msedge|chrome|firefox|brave|opera)\.exe$")
        return ""
    old := ClipboardAll()
    A_Clipboard := ""
    Send("^l")
    Sleep(120)
    Send("^c")
    got := ClipWait(1)
    url := got ? Trim(A_Clipboard) : ""
    Send("{Escape}")
    A_Clipboard := old
    return url
}

ConvExport_Write(text, title, url := "") {
    global gShell
    clean := RegExReplace(Trim(title), "\s*(-|—)\s*(Microsoft.|Google Chrome|Mozilla Firefox).*$", "")
    if (clean = "")
        clean := "conversation"
    safe := MakeSafeFilename(clean)
    path := ConvExport_Dir() "\" FormatTime(, "yyyyMMdd_HHmmss") "_" safe ".md"
    body := "---`ntitle: " StrReplace(clean, '"', "'") "`n"
          . "url: " url "`n"
          . "exported: " FormatTime(, "yyyy-MM-dd HH:mm:ss") "`n"
          . "source: AI-HUB conversation export`n---`n`n" text
    try {
        FileAppend(body, path, "UTF-8")
        Toast("Exported " path, 2500)
        Hub_Log("Conversation exported: " path)
        try {
            gShell.expTitle.Value := clean
            gShell.expUrl.Value := url
            gShell.expPreview.Value := SubStr(text, 1, 4000)
        }
    } catch as e {
        Toast("Export failed: " e.Message, 3000)
    }
}

ConvExport_FromClipboard(*) {
    global gShell
    text := ""
    try text := A_Clipboard
    if (Trim(text) = "") {
        Toast("Clipboard is empty")
        return
    }
    title := ""
    url := ""
    try {
        title := Trim(gShell.expTitle.Value)
        url := Trim(gShell.expUrl.Value)
    }
    ConvExport_Write(text, title != "" ? title : "clipboard conversation", url)
}

BuildExportTab() {
    global gShell, DARK_TEXT, INPUT_BG
    g := gShell.gui

    g.Add("Button", "x24 y52 w180 h32", "Export active browser").OnEvent("Click", (*) => ConvExport_Active())
    g.Add("Button", "x+8 yp w180 h32", "Export clipboard").OnEvent("Click", (*) => ConvExport_FromClipboard())
    g.Add("Button", "x+8 yp w180 h32", "Open export folder").OnEvent("Click", (*) => Run(ConvExport_Dir()))

    g.Add("Text", "x24 y100 c" DARK_TEXT, "Title")
    gShell.expTitle := g.Add("Edit", "x24 y120 w1060 Background" INPUT_BG)
    g.Add("Text", "x24 y152 c" DARK_TEXT, "URL")
    gShell.expUrl := g.Add("Edit", "x24 y172 w1060 Background" INPUT_BG)

    g.Add("Text", "x24 y204 c" DARK_TEXT, "Preview of the last export")
    gShell.expPreview := g.Add("Edit", "x24 y224 w1060 h440 ReadOnly +Multi +VScroll Background" INPUT_BG)

    g.Add("Text", "x24 y676 w1060 c" DARK_TEXT,
          "Ctrl+Alt+Shift+E exports the active browser conversation. In the Claude or ChatGPT desktop app "
          "it forwards Ctrl+Shift+E to the app instead. Destination: config\settings.ini [Export] conversationDir.")
}

^!+e::ConvExport_Active()

#HotIf WinActive("ahk_exe Claude.exe") || WinActive("ahk_exe ChatGPT.exe")
^+c::ConvExport_Active()
#HotIf
