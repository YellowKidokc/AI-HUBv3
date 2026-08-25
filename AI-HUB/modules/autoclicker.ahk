; ============================================================
;  AI-HUB v3 - modules/autoclicker.ahk
;  Multi-slot coordinate auto-clicker.
;  Each slot holds a screen coordinate; run one slot on a timer
;  or run every enabled slot in sequence.
;  Tab "Clicker" (order 79)
;  Hotkey: Ctrl+Alt+Shift+X  emergency stop
; ============================================================

AutoClicker_Init() {
    global gACSlots, gACRunning, gACIndex, gACFile
    gACFile := A_ScriptDir "\config\autoclicker.json"
    gACRunning := false
    gACIndex := 0
    gACSlots := []
    AutoClicker_Load()
    RegisterTab("Clicker", BuildAutoClickerTab, 79)
}

AutoClicker_Load() {
    global gACSlots, gACFile
    gACSlots := []
    if FileExist(gACFile) {
        try {
            data := JSON_Parse(FileRead(gACFile, "UTF-8"))
            if (data is Array) {
                for entry in data {
                    gACSlots.Push({label: JSON_Str(entry, "label", "slot"),
                                   x: JSON_Num(entry, "x", 0),
                                   y: JSON_Num(entry, "y", 0),
                                   interval: JSON_Num(entry, "interval", 1000),
                                   enabled: JSON_Get(entry, "enabled", true) ? true : false})
                }
            }
        } catch as e {
            Hub_Log("autoclicker.json parse failed: " e.Message)
        }
    }
    if (gACSlots.Length = 0) {
        loop 4
            gACSlots.Push({label: "Slot " A_Index, x: 0, y: 0, interval: 1000, enabled: false})
    }
}

AutoClicker_Save() {
    global gACSlots, gACFile
    out := []
    for slot in gACSlots
        out.Push(Map("label", slot.label, "x", slot.x, "y", slot.y,
                     "interval", slot.interval, "enabled", slot.enabled))
    try {
        if FileExist(gACFile)
            FileDelete(gACFile)
        FileAppend(JSON_Stringify(out, "  "), gACFile, "UTF-8")
    } catch as e {
        Hub_Log("autoclicker.json write failed: " e.Message)
    }
}

BuildAutoClickerTab() {
    global gShell, DARK_TEXT, INPUT_BG
    g := gShell.gui

    gShell.acLV := g.Add("ListView", "x24 y52 w620 h300 -Multi +Report",
                         ["#", "Label", "X", "Y", "Interval ms", "On"])
    gShell.acLV.OnEvent("Click", AutoClicker_LVClick)

    g.Add("Text", "x664 y52 c" DARK_TEXT, "Label")
    gShell.acLabel := g.Add("Edit", "x664 y72 w300 Background" INPUT_BG)
    g.Add("Text", "x664 y104 c" DARK_TEXT, "X")
    gShell.acX := g.Add("Edit", "x664 y124 w140 Number Background" INPUT_BG)
    g.Add("Text", "x824 y104 c" DARK_TEXT, "Y")
    gShell.acY := g.Add("Edit", "x824 y124 w140 Number Background" INPUT_BG)
    g.Add("Text", "x664 y156 c" DARK_TEXT, "Interval (ms)")
    gShell.acInterval := g.Add("Edit", "x664 y176 w140 Number Background" INPUT_BG, "1000")
    gShell.acEnabled := g.Add("CheckBox", "x824 y178", "Enabled")

    g.Add("Button", "x664 y212 w140 h30", "Pick point (3s)").OnEvent("Click", (*) => AutoClicker_PickPoint())
    g.Add("Button", "x+8 yp w140 h30", "Save slot").OnEvent("Click", (*) => AutoClicker_SaveSlot())
    g.Add("Button", "x664 y+8 w140 h30", "Add slot").OnEvent("Click", (*) => AutoClicker_AddSlot())
    g.Add("Button", "x+8 yp w140 h30", "Delete slot").OnEvent("Click", (*) => AutoClicker_DeleteSlot())

    g.Add("Text", "x24 y372 c" DARK_TEXT, "Run")
    g.Add("Button", "x24 y396 w160 h32", "Start selected slot").OnEvent("Click", (*) => AutoClicker_Start(false))
    g.Add("Button", "x+8 yp w160 h32", "Start sequence").OnEvent("Click", (*) => AutoClicker_Start(true))
    g.Add("Button", "x+8 yp w160 h32", "Stop (Ctrl+Alt+Shift+X)").OnEvent("Click", (*) => AutoClicker_Stop())

    gShell.acStatus := g.Add("Text", "x24 y444 w1060 c" DARK_TEXT, "Stopped")
    g.Add("Text", "x24 y476 w1060 c" DARK_TEXT,
          "Coordinates are screen coordinates. Sequence mode walks every enabled slot in order, "
          "waiting each slot's own interval between clicks. Ctrl+Alt+Shift+X stops everything.")
    AutoClicker_Refresh()
}

AutoClicker_Refresh() {
    global gShell, gACSlots
    lv := gShell.acLV
    if !IsObject(lv)
        return
    lv.Delete()
    for i, slot in gACSlots
        lv.Add(, i, slot.label, slot.x, slot.y, slot.interval, slot.enabled ? "yes" : "no")
    lv.ModifyCol(1, 40), lv.ModifyCol(2, 200), lv.ModifyCol(3, 70)
    lv.ModifyCol(4, 70), lv.ModifyCol(5, 100), lv.ModifyCol(6, 60)
}

AutoClicker_LVClick(lv, row) {
    global gACSlots, gShell, gACSelected
    if (row < 1 || row > gACSlots.Length)
        return
    gACSelected := row
    slot := gACSlots[row]
    gShell.acLabel.Value := slot.label
    gShell.acX.Value := slot.x
    gShell.acY.Value := slot.y
    gShell.acInterval.Value := slot.interval
    gShell.acEnabled.Value := slot.enabled ? 1 : 0
}

AutoClicker_Selected() {
    global gACSelected, gACSlots
    if !IsSet(gACSelected)
        return 0
    return (gACSelected >= 1 && gACSelected <= gACSlots.Length) ? gACSelected : 0
}

AutoClicker_PickPoint() {
    global gShell
    loop 3 {
        Toast("Move the mouse into place... " (4 - A_Index), 900)
        Sleep(1000)
    }
    MouseGetPos(&x, &y)
    gShell.acX.Value := x
    gShell.acY.Value := y
    Toast("Captured " x ", " y)
}

AutoClicker_SaveSlot() {
    global gShell, gACSlots
    row := AutoClicker_Selected()
    if (row = 0) {
        Toast("Select a slot first")
        return
    }
    slot := gACSlots[row]
    slot.label := Trim(gShell.acLabel.Value) != "" ? Trim(gShell.acLabel.Value) : "Slot " row
    slot.x := Integer(gShell.acX.Value != "" ? gShell.acX.Value : 0)
    slot.y := Integer(gShell.acY.Value != "" ? gShell.acY.Value : 0)
    slot.interval := Max(50, Integer(gShell.acInterval.Value != "" ? gShell.acInterval.Value : 1000))
    slot.enabled := gShell.acEnabled.Value ? true : false
    AutoClicker_Save()
    AutoClicker_Refresh()
    Toast("Slot " row " saved")
}

AutoClicker_AddSlot() {
    global gACSlots
    gACSlots.Push({label: "Slot " (gACSlots.Length + 1), x: 0, y: 0, interval: 1000, enabled: false})
    AutoClicker_Save()
    AutoClicker_Refresh()
}

AutoClicker_DeleteSlot() {
    global gACSlots, gACSelected
    row := AutoClicker_Selected()
    if (row = 0)
        return
    gACSlots.RemoveAt(row)
    gACSelected := 0
    AutoClicker_Save()
    AutoClicker_Refresh()
}

AutoClicker_Start(sequence) {
    global gACRunning, gACSequence, gACIndex, gACSlots
    row := AutoClicker_Selected()
    if (!sequence && row = 0) {
        Toast("Select a slot first")
        return
    }
    if (sequence) {
        hasEnabled := false
        for slot in gACSlots
            hasEnabled := hasEnabled || slot.enabled
        if !hasEnabled {
            Toast("No slots are enabled")
            return
        }
    }
    gACSequence := sequence
    gACIndex := sequence ? 0 : row
    gACRunning := true
    AutoClicker_Status(sequence ? "Running sequence" : "Running slot " row)
    SetTimer(AutoClicker_Tick, -10)
}

AutoClicker_Tick() {
    global gACRunning, gACSequence, gACIndex, gACSlots
    if !gACRunning
        return
    if gACSequence {
        found := 0
        loop gACSlots.Length {
            gACIndex := Mod(gACIndex, gACSlots.Length) + 1
            if gACSlots[gACIndex].enabled {
                found := gACIndex
                break
            }
        }
        if !found {
            AutoClicker_Stop()
            return
        }
    }
    if (gACIndex < 1 || gACIndex > gACSlots.Length) {
        AutoClicker_Stop()
        return
    }
    slot := gACSlots[gACIndex]
    Click(slot.x, slot.y)
    SetTimer(AutoClicker_Tick, -slot.interval)
}

AutoClicker_Stop(*) {
    global gACRunning
    gACRunning := false
    SetTimer(AutoClicker_Tick, 0)
    AutoClicker_Status("Stopped")
}

AutoClicker_Status(msg) {
    global gShell
    try gShell.acStatus.Value := msg
}

^!+x::AutoClicker_Stop()
