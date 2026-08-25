; ============================================================
;  AI-HUB v3 - modules/pin_button.ahk
;  A 26x26 dark pin button that rides the top-right of the
;  ACTIVE window, just left of the caption buttons. Clicking it
;  toggles always-on-top for the window it is tracking.
;  Red (#8a1f1f) = pinned, dark grey (#1c1c1c) = not pinned.
;  No tab - this is a background visual tool.
; ============================================================

PinButton_Init() {
    global gPinGui, gPinTarget, gPinSize, gPinEnabled
    gPinEnabled := CfgBool("PinButton", "enabled", "1")
    if !gPinEnabled
        return

    gPinSize := 26
    gPinTarget := 0

    ; E0x08000000 = WS_EX_NOACTIVATE (never steals focus)
    ; E0x00000080 = WS_EX_TOOLWINDOW (no taskbar entry)
    gPinGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +E0x00000080")
    gPinGui.BackColor := "1c1c1c"
    gPinGui.MarginX := 0, gPinGui.MarginY := 0
    gPinGui.SetFont("s13", "Segoe UI Emoji")
    face := gPinGui.Add("Text", "x0 y0 w" gPinSize " h" gPinSize " Center 0x200 BackgroundTrans", Chr(0x1F4CC))
    face.OnEvent("Click", (*) => PinButton_Toggle())
    ApplyDarkTitleBar(gPinGui.Hwnd)
    gPinGui.Show("w" gPinSize " h" gPinSize " x-400 y-400 NoActivate")

    SetTimer(PinButton_Follow, 200)
}

; Skip the desktop, the shell, our own windows and cloaked windows.
PinButton_IsTrackable(hwnd) {
    global gPinGui
    if (!hwnd || hwnd = gPinGui.Hwnd)
        return false
    cls := ""
    try cls := WinGetClass("ahk_id " hwnd)
    if (cls = "Progman" || cls = "WorkerW" || cls = "Shell_TrayWnd" || cls = "Windows.UI.Core.CoreWindow" || cls = "")
        return false
    if !DllCall("IsWindowVisible", "Ptr", hwnd)
        return false
    cloaked := 0
    try DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "Int", 14, "Int*", &cloaked, "Int", 4)
    if cloaked
        return false
    try {
        if (WinGetMinMax("ahk_id " hwnd) = -1)      ; minimised
            return false
    }
    return true
}

PinButton_Follow() {
    global gPinGui, gPinTarget, gPinSize
    hwnd := DllCall("GetForegroundWindow", "Ptr")
    if !PinButton_IsTrackable(hwnd) {
        PinButton_Park()
        return
    }
    gPinTarget := hwnd
    try WinGetPos(&x, &y, &w, , "ahk_id " hwnd)
    catch {
        PinButton_Park()
        return
    }
    px := x + w - 168                                ; clear of min / max / close
    py := y + 8
    ; SWP_NOACTIVATE (0x10), HWND_TOPMOST (-1)
    DllCall("SetWindowPos", "Ptr", gPinGui.Hwnd, "Ptr", -1,
            "Int", px, "Int", py, "Int", gPinSize, "Int", gPinSize, "UInt", 0x10)
    PinButton_Paint(PinButton_IsPinned(hwnd))
}

PinButton_Park() {
    global gPinGui, gPinSize
    DllCall("SetWindowPos", "Ptr", gPinGui.Hwnd, "Ptr", -1,
            "Int", -400, "Int", -400, "Int", gPinSize, "Int", gPinSize, "UInt", 0x10)
}

PinButton_IsPinned(hwnd) {
    try
        return (WinGetExStyle("ahk_id " hwnd) & 0x8) ? true : false   ; WS_EX_TOPMOST
    catch
        return false
}

PinButton_Paint(pinned) {
    global gPinGui, gPinPainted
    color := pinned ? "8a1f1f" : "1c1c1c"
    if (IsSet(gPinPainted) && gPinPainted = color)
        return
    gPinPainted := color
    try {
        gPinGui.BackColor := color
        WinRedraw("ahk_id " gPinGui.Hwnd)
    }
}

PinButton_Toggle() {
    global gPinTarget
    if !gPinTarget
        return
    pinned := PinButton_IsPinned(gPinTarget)
    try WinSetAlwaysOnTop(pinned ? 0 : 1, "ahk_id " gPinTarget)
    PinButton_Paint(!pinned)
    Toast(pinned ? "Unpinned" : "Pinned on top")
}
