; ============================================================
;  AI-HUB v3 - modules/window_capture_router.ahk
;  Hotkey shim for the external Python window-capture-router.
;  The Python tool owns UIA element picking, OCR and routing;
;  this module only finds its executable and fires subcommands.
;
;  Hotkeys: Ctrl+Alt+Space  copy selection -> routing GUI
;           Ctrl+Alt+E      element picker
;           Ctrl+Alt+I      inspect active window
;           Ctrl+Alt+O      OCR a dragged region
;           Shift+F5        learn a named source pane
;           Shift+F6        capture the saved "Claude artifacts" pane
;           Shift+F7        tips tooltip
;
;  NOTE: the spec's Ctrl+Shift+Q for tips is already taken by
;  SaveMarkdownAuto in hotkeys.ahk, so tips moved to Shift+F7.
;  Path: config\settings.ini [CaptureRouter] exe / root
; ============================================================

CaptureRouter_Init() {
    ; Hotkeys are static; nothing to register at boot.
}

CaptureRouter_Exe() {
    exe := Cfg("CaptureRouter", "exe", "")
    if (exe != "" && FileExist(exe))
        return exe
    root := Cfg("CaptureRouter", "root", "D:\GitHub\window-capture-router")
    venv := root "\.venv\Scripts\window-router.exe"
    if FileExist(venv)
        return venv
    return "window-router"                      ; fall back to PATH
}

CaptureRouter_Run(subcommand, extra := "") {
    exe := CaptureRouter_Exe()
    cmd := '"' exe '" ' . subcommand . (extra != "" ? " " extra : "")
    try {
        Run(cmd, , "Hide")
        Hub_Log("capture-router: " subcommand)
    } catch as e {
        Toast("window-router not available (" exe ")", 3000)
        Hub_Log("capture-router failed: " e.Message)
    }
}

CaptureRouter_Route(*) {
    text := GetSelectedText()
    if (Trim(text) != "")
        A_Clipboard := text
    CaptureRouter_Run("route", "--from-clipboard")
}

CaptureRouter_Tips(*) {
    Toast("Ctrl+Alt+Space route | Ctrl+Alt+E pick | Ctrl+Alt+I inspect | "
        . "Ctrl+Alt+O OCR | Shift+F5 learn pane | Shift+F6 Claude artifacts", 4000)
}

^!Space::CaptureRouter_Route()
^!e::CaptureRouter_Run("pick")
^!i::CaptureRouter_Run("inspect")
^!o::CaptureRouter_Run("ocr")
+F5::CaptureRouter_Run("learn")
+F6::CaptureRouter_Run("capture", '--name "Claude artifacts"')
+F7::CaptureRouter_Tips()
