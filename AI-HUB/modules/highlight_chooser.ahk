; ============================================================
;  AI-HUB v3 - modules/highlight_chooser.ahk
;  When enabled, dragging a text selection pops a small dark
;  strip near the cursor: [LLM] [Stratum] [Copy] + slots 1-9.
;  OFF by default - Ctrl+Alt+H toggles it.
;  The strip fades itself after 2 s; Escape dismisses it.
; ============================================================

HighlightChooser_Init() {
    global gHCEnabled, gHCDownX, gHCDownY, gHCGui, gHCText
    gHCEnabled := CfgBool("HighlightChooser", "enabled", "0")
    gHCDownX := 0, gHCDownY := 0
    gHCGui := 0, gHCText := ""
    if gHCEnabled
        HighlightChooser_Hook(true)
}

HighlightChooser_Hook(on) {
    try {
        Hotkey("~LButton", HC_Down, on ? "On" : "Off")
        Hotkey("~LButton Up", HC_Up, on ? "On" : "Off")
    } catch as e {
        Hub_Log("HighlightChooser hook failed: " e.Message)
    }
}

HighlightChooser_Toggle(*) {
    global gHCEnabled
    gHCEnabled := !gHCEnabled
    CfgSet("HighlightChooser", "enabled", gHCEnabled ? "1" : "0")
    HighlightChooser_Hook(gHCEnabled)
    if !gHCEnabled
        HC_Dismiss()
    Toast("Highlight chooser " (gHCEnabled ? "ON" : "OFF"))
}

HC_Down(*) {
    global gHCDownX, gHCDownY
    MouseGetPos(&x, &y)
    gHCDownX := x, gHCDownY := y
}

HC_Up(*) {
    global gHCDownX, gHCDownY, gHCText
    MouseGetPos(&x, &y)
    if (Abs(x - gHCDownX) < 12 && Abs(y - gHCDownY) < 12)     ; a click, not a drag
        return
    text := GetSelectedText()
    if (Trim(text) = "")
        return
    gHCText := text
    HC_Show(x, y)
}

HC_Show(x, y) {
    global gHCGui, DARK_BG, DARK_TEXT, DARK_BORDER
    HC_Dismiss()

    gHCGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000")
    gHCGui.BackColor := DARK_BG
    gHCGui.MarginX := 6, gHCGui.MarginY := 6
    gHCGui.SetFont("s9 c" DARK_TEXT, "Segoe UI")

    HC_Button(gHCGui, "LLM", "xm ym w52 h26", (*) => (HC_Dismiss(), ShowPromptMenu()))
    HC_Button(gHCGui, "Stratum", "x+4 yp w62 h26", (*) => (HC_Dismiss(), RunExternal("stratum", "Stratum")))
    HC_Button(gHCGui, "Copy", "x+4 yp w52 h26", (*) => HC_Copy())
    loop 9
        HC_Button(gHCGui, A_Index, "x+4 yp w26 h26", HC_SlotHandler(A_Index))

    gHCGui.OnEvent("Escape", (*) => HC_Dismiss())
    gHCGui.Show("x" (x + 12) " y" (y + 12) " AutoSize NoActivate")
    ApplyDarkTitleBar(gHCGui.Hwnd)
    SetTimer(HC_Dismiss, -2000)                     ; auto-fade if unused
}

HC_Button(guiObj, label, options, handler) {
    global DARK_CTRL
    btn := guiObj.Add("Button", options " Background" DARK_CTRL, label)
    btn.OnEvent("Click", handler)
    ApplyDarkTheme(btn)
    return btn
}

HC_SlotHandler(slot) {
    return (*) => HC_ToSlot(slot)
}

HC_Copy() {
    global gHCText
    A_Clipboard := gHCText
    HC_Dismiss()
    Toast("Copied")
}

HC_ToSlot(slot) {
    global gHCText
    HC_Dismiss()
    if Slot_AssignText(gHCText, slot)
        Toast("Saved to slot " slot)
    else
        Toast("Server offline - slot not saved", 2500)
}

HC_Dismiss(*) {
    global gHCGui
    if IsObject(gHCGui) {
        try gHCGui.Destroy()
        gHCGui := 0
    }
}

^!h::HighlightChooser_Toggle()
