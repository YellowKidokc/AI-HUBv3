; ============================================================
;  AI-HUB v3 - modules/window_tools.ahk
;  Monitor-aware centring, size presets, halves and quadrants.
;  Tab "Windows" (order 78)
;  Hotkeys: Ctrl+Alt+Shift+C  centre active window
;           Ctrl+Alt+Shift+R  cycle size presets
; ============================================================

WinTools_Init() {
    RegisterTab("Windows", BuildWindowToolsTab, 78)
}

; Work area of the monitor the window is mostly on.
WinTools_WorkArea(hwnd, &left, &top, &right, &bottom) {
    left := 0, top := 0, right := A_ScreenWidth, bottom := A_ScreenHeight
    hMon := DllCall("MonitorFromWindow", "Ptr", hwnd, "UInt", 2, "Ptr")   ; NEAREST
    if !hMon
        return false
    info := Buffer(40, 0)
    NumPut("UInt", 40, info, 0)
    if !DllCall("GetMonitorInfo", "Ptr", hMon, "Ptr", info)
        return false
    left := NumGet(info, 20, "Int")        ; rcWork.left
    top := NumGet(info, 24, "Int")
    right := NumGet(info, 28, "Int")
    bottom := NumGet(info, 32, "Int")
    return true
}

WinTools_Target() {
    hwnd := WinExist("A")
    if !hwnd
        return 0
    try {
        if (WinGetMinMax("ahk_id " hwnd) != 0)
            WinRestore("ahk_id " hwnd)
    }
    return hwnd
}

; Place a window using fractions of the monitor work area.
WinTools_Place(hwnd, xFrac, yFrac, wFrac, hFrac) {
    if !hwnd
        return
    WinTools_WorkArea(hwnd, &left, &top, &right, &bottom)
    areaW := right - left, areaH := bottom - top
    w := Round(areaW * wFrac), h := Round(areaH * hFrac)
    x := left + Round(areaW * xFrac), y := top + Round(areaH * yFrac)
    try WinMove(x, y, w, h, "ahk_id " hwnd)
}

WinTools_CenterSize(hwnd, percent) {
    if !hwnd
        return
    frac := percent / 100
    offset := (1 - frac) / 2
    WinTools_Place(hwnd, offset, offset, frac, frac)
}

WinTools_Center(*) {
    hwnd := WinTools_Target()
    if !hwnd
        return
    WinTools_WorkArea(hwnd, &left, &top, &right, &bottom)
    try {
        WinGetPos(, , &w, &h, "ahk_id " hwnd)
        WinMove(left + ((right - left) - w) // 2, top + ((bottom - top) - h) // 2, , , "ahk_id " hwnd)
    }
}

WinTools_CenterHub(*) {
    global gShell
    try WinTools_Center_Hwnd(gShell.gui.Hwnd)
}

WinTools_Center_Hwnd(hwnd) {
    WinTools_WorkArea(hwnd, &left, &top, &right, &bottom)
    try {
        WinGetPos(, , &w, &h, "ahk_id " hwnd)
        WinMove(left + ((right - left) - w) // 2, top + ((bottom - top) - h) // 2, , , "ahk_id " hwnd)
    }
}

; Focus 70% -> Large 85% -> Tall 60% -> Wide 92% -> back to Focus
WinTools_CyclePreset(*) {
    static index := 0
    hwnd := WinTools_Target()
    if !hwnd
        return
    index := Mod(index, 4) + 1
    if (index = 1) {
        WinTools_CenterSize(hwnd, 70), Toast("Focus 70%")
    } else if (index = 2) {
        WinTools_CenterSize(hwnd, 85), Toast("Large 85%")
    } else if (index = 3) {
        WinTools_Place(hwnd, 0.20, 0.02, 0.60, 0.96), Toast("Tall 60%")
    } else {
        WinTools_Place(hwnd, 0.04, 0.10, 0.92, 0.80), Toast("Wide 92%")
    }
}

WinTools_Preset(percent) {
    WinTools_CenterSize(WinTools_Target(), percent)
}

WinTools_Half(which) {
    hwnd := WinTools_Target()
    if (which = "left")
        WinTools_Place(hwnd, 0, 0, 0.5, 1)
    else if (which = "right")
        WinTools_Place(hwnd, 0.5, 0, 0.5, 1)
    else if (which = "top")
        WinTools_Place(hwnd, 0, 0, 1, 0.5)
    else
        WinTools_Place(hwnd, 0, 0.5, 1, 0.5)
}

WinTools_Quadrant(which) {
    hwnd := WinTools_Target()
    if (which = "NW")
        WinTools_Place(hwnd, 0, 0, 0.5, 0.5)
    else if (which = "NE")
        WinTools_Place(hwnd, 0.5, 0, 0.5, 0.5)
    else if (which = "SW")
        WinTools_Place(hwnd, 0, 0.5, 0.5, 0.5)
    else
        WinTools_Place(hwnd, 0.5, 0.5, 0.5, 0.5)
}

BuildWindowToolsTab() {
    global gShell, DARK_TEXT
    g := gShell.gui

    g.Add("Text", "x24 y52 c" DARK_TEXT, "Active window")
    g.Add("Button", "x24 y76 w160 h32", "Center").OnEvent("Click", (*) => WinTools_Center())
    g.Add("Button", "x+8 yp w160 h32", "Cycle size (Ctrl+Alt+Shift+R)").OnEvent("Click", (*) => WinTools_CyclePreset())
    g.Add("Button", "x+8 yp w160 h32", "Center the hub").OnEvent("Click", (*) => WinTools_CenterHub())

    g.Add("Text", "x24 y128 c" DARK_TEXT, "Size presets (percent of the work area)")
    g.Add("Button", "x24 y152 w120 h32", "Focus 70%").OnEvent("Click", (*) => WinTools_Preset(70))
    g.Add("Button", "x+8 yp w120 h32", "Large 85%").OnEvent("Click", (*) => WinTools_Preset(85))
    g.Add("Button", "x+8 yp w120 h32", "Tall 60%").OnEvent("Click", (*) => WinTools_Place(WinTools_Target(), 0.20, 0.02, 0.60, 0.96))
    g.Add("Button", "x+8 yp w120 h32", "Wide 92%").OnEvent("Click", (*) => WinTools_Place(WinTools_Target(), 0.04, 0.10, 0.92, 0.80))

    g.Add("Text", "x24 y204 c" DARK_TEXT, "Halves")
    g.Add("Button", "x24 y228 w120 h32", "Left").OnEvent("Click", (*) => WinTools_Half("left"))
    g.Add("Button", "x+8 yp w120 h32", "Right").OnEvent("Click", (*) => WinTools_Half("right"))
    g.Add("Button", "x+8 yp w120 h32", "Top").OnEvent("Click", (*) => WinTools_Half("top"))
    g.Add("Button", "x+8 yp w120 h32", "Bottom").OnEvent("Click", (*) => WinTools_Half("bottom"))

    g.Add("Text", "x24 y280 c" DARK_TEXT, "Quadrants")
    g.Add("Button", "x24 y304 w120 h32", "NW").OnEvent("Click", (*) => WinTools_Quadrant("NW"))
    g.Add("Button", "x+8 yp w120 h32", "NE").OnEvent("Click", (*) => WinTools_Quadrant("NE"))
    g.Add("Button", "x+8 yp w120 h32", "SW").OnEvent("Click", (*) => WinTools_Quadrant("SW"))
    g.Add("Button", "x+8 yp w120 h32", "SE").OnEvent("Click", (*) => WinTools_Quadrant("SE"))

    g.Add("Text", "x24 y368 w900 c" DARK_TEXT,
          "Ctrl+Alt+Shift+C centres the active window. Ctrl+Alt+Shift+R cycles the size presets. "
          "Ctrl+Alt+T pins any window on top. XButton2 drags a window from anywhere.")
}

^!+c::WinTools_Center()
^!+r::WinTools_CyclePreset()
