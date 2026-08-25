; ============================================================
;  AI-HUB v3 - modules/gesture_launcher.ahk
;  Hold the trigger button (default MButton), drag in a
;  direction, release: a dark strip of shortcut boxes appears.
;  Drags shorter than the threshold pass through as a normal
;  middle click, so the button keeps its usual behaviour.
;  Config: config\gestures.json  +  settings.ini [GestureLauncher]
; ============================================================

GestureLauncher_Init() {
    global gGestures, gGestureGui, gGestureTrigger, gGestureThreshold, gGestureEnabled
    gGestureGui := 0
    gGestureEnabled := CfgBool("GestureLauncher", "enabled", "1")
    gGestureTrigger := Cfg("GestureLauncher", "trigger", "MButton")
    gGestureThreshold := Integer(Cfg("GestureLauncher", "threshold", "40"))
    Gesture_Load()
    if !gGestureEnabled
        return
    try Hotkey("*" gGestureTrigger, Gesture_Down, "On")
    catch as e
        Hub_Log("Gesture trigger '" gGestureTrigger "' invalid: " e.Message)
}

Gesture_Load() {
    global gGestures, gGestureTrigger, gGestureThreshold, GESTURE_FILE
    gGestures := Map()
    if !FileExist(GESTURE_FILE)
        return
    try {
        data := JSON_Parse(FileRead(GESTURE_FILE, "UTF-8"))
        if !(data is Map)
            return
        if (JSON_Str(data, "trigger") != "")
            gGestureTrigger := JSON_Str(data, "trigger")
        if (JSON_Num(data, "threshold", 0) > 0)
            gGestureThreshold := JSON_Num(data, "threshold", 40)
        directions := JSON_Get(data, "directions", Map())
        if (directions is Map) {
            for name, list in directions {
                boxes := []
                if (list is Array) {
                    for entry in list
                        boxes.Push({label: JSON_Str(entry, "label", "?"), target: JSON_Str(entry, "target")})
                }
                gGestures[name] := boxes
            }
        }
    } catch as e {
        Hub_Log("gestures.json parse failed: " e.Message)
    }
}

Gesture_Down(*) {
    global gGestureDownX, gGestureDownY, gGestureTrigger, gGestureThreshold
    MouseGetPos(&x, &y)
    gGestureDownX := x, gGestureDownY := y
    KeyWait(gGestureTrigger)
    MouseGetPos(&upX, &upY)
    dx := upX - gGestureDownX, dy := upY - gGestureDownY
    if (Abs(dx) < gGestureThreshold && Abs(dy) < gGestureThreshold) {
        ; Too short to be a gesture: replay it as an ordinary click.
        ; Synthetic input does not re-trigger this hotkey.
        Click(gGestureTrigger = "MButton" ? "Middle" : "Left")
        return
    }
    direction := Abs(dx) > Abs(dy)
        ? (dx > 0 ? "right" : "left")
        : (dy > 0 ? "down" : "up")
    Gesture_ShowStrip(direction, upX, upY)
}

Gesture_ShowStrip(direction, x, y) {
    global gGestures, gGestureGui, DARK_BG, DARK_TEXT, DARK_CTRL
    Gesture_Dismiss()
    if (!gGestures.Has(direction) || gGestures[direction].Length = 0) {
        Toast("No shortcuts for " direction " - edit config\gestures.json", 2000)
        return
    }
    boxes := gGestures[direction]
    vertical := (direction = "up" || direction = "down")

    gGestureGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000")
    gGestureGui.BackColor := DARK_BG
    gGestureGui.MarginX := 6, gGestureGui.MarginY := 6
    gGestureGui.SetFont("s9 c" DARK_TEXT, "Segoe UI")

    for i, box in boxes {
        options := (i = 1) ? "xm ym w60 h60" : (vertical ? "xm y+4 w60 h60" : "x+4 yp w60 h60")
        btn := gGestureGui.Add("Button", options " Background" DARK_CTRL, box.label)
        btn.OnEvent("Click", Gesture_Handler(box.target))
        ApplyDarkTheme(btn)
    }

    gGestureGui.OnEvent("Escape", (*) => Gesture_Dismiss())
    ApplyDarkTitleBar(gGestureGui.Hwnd)
    gGestureGui.Show("x" (x - 30) " y" (y - 30) " AutoSize NoActivate")
    SetTimer(Gesture_Dismiss, -5000)
}

Gesture_Handler(target) {
    return (*) => Gesture_Fire(target)
}

; "fn:Name" calls a hub function, everything else goes to Run().
Gesture_Fire(target) {
    Gesture_Dismiss()
    if (target = "")
        return
    if (SubStr(target, 1, 3) = "fn:") {
        name := SubStr(target, 4)
        try {
            fn := %name%
            fn.Call()
        } catch as e {
            Toast("No such action: " name, 2500)
            Hub_Log("Gesture fn failed (" name "): " e.Message)
        }
        return
    }
    try Run(target)
    catch as e
        Toast("Could not run " target, 2500)
}

Gesture_Dismiss(*) {
    global gGestureGui
    if IsObject(gGestureGui) {
        try gGestureGui.Destroy()
        gGestureGui := 0
    }
}

; Written to config\gestures.json on first run (see main.ahk EnsureConfig).
; Built through JSON_Stringify so the file is always valid JSON.
GestureDefaultsJson() {
    box(label, target) => Map("label", label, "target", target)
    directions := Map(
        "right", [box("Explorer", "explorer.exe"), box("Terminal", "wt.exe"),
                  box("Edge", "msedge.exe"), box("Notepad", "notepad.exe")],
        "left",  [box("Clipboard", "fn:LaunchClipboardPanel"), box("Prompts", "fn:LaunchPromptsPanel"),
                  box("Links", "fn:LaunchLinksPanel"), box("Calendar", "fn:LaunchCalendarPanel")],
        "up",    [box("Downloads", "fn:OpenDownloads"), box("Desktop", "fn:OpenDesktop"),
                  box("AI-HUB", "fn:OpenHubFolder")],
        "down",  [box("Hub", "fn:ToggleHub"), box("Pin", "fn:PinActiveWindow"),
                  box("SmartFix", "fn:SmartFix"), box("Prompts", "fn:ShowPromptMenu")]
    )
    return JSON_Stringify(Map("trigger", "MButton", "threshold", 40, "directions", directions), "  ")
}

OpenDownloads(*) => Run(DownloadsDir())
OpenDesktop(*) => Run(A_Desktop)
OpenHubFolder(*) => Run(A_ScriptDir)
