; ============================================================
;  AI-HUB v3 - gui.ahk
;  Dark-mode tabbed hub window, tray menu, tab registry.
;  Tabs: Shortcuts (10), Prompts (20), Clipboard (25),
;        AI Chat (30), Settings (40). Modules use 70+.
;  Definitions only - no top-level statements (see main.ahk).
; ============================================================

; ============================================================
;  TAB REGISTRY
; ============================================================

RegisterTab(name, buildFn, order := 100) {
    global gTabRegistry
    for tab in gTabRegistry {
        if (tab.name = name)
            return
    }
    gTabRegistry.Push({name: name, buildFn: buildFn, order: order})
}

TabIndex(name) {
    global gTabIndex
    return gTabIndex.Has(name) ? gTabIndex[name] : 0
}

SetActiveTabByName(name) {
    global gShell
    idx := TabIndex(name)
    if (idx > 0) {
        try gShell.tabs.Choose(idx)
    }
}

SortTabRegistry() {
    global gTabRegistry
    n := gTabRegistry.Length
    if (n <= 1)
        return
    loop n - 1 {                              ; bubble sort: v2 arrays have no .Sort
        swapped := false
        loop n - A_Index {
            j := A_Index
            a := gTabRegistry[j], b := gTabRegistry[j + 1]
            if (a.order > b.order) || (a.order = b.order && StrCompare(a.name, b.name) > 0) {
                gTabRegistry[j] := b
                gTabRegistry[j + 1] := a
                swapped := true
            }
        }
        if !swapped
            break
    }
}

RegisterBuiltInTabs() {
    RegisterTab("Shortcuts", BuildShortcutsTab, 10)
    RegisterTab("Prompts", BuildPromptsTab, 20)
    RegisterTab("Clipboard", BuildClipboardTab, 25)
    RegisterTab("AI Chat", BuildAIChatTab, 30)
    RegisterTab("Settings", BuildSettingsTab, 40)
}

; ============================================================
;  THEME
; ============================================================

ApplyDarkTitleBar(hwnd) {
    if (VerCompare(A_OSVersion, "10.0.17763") < 0)
        return
    attr := VerCompare(A_OSVersion, "10.0.18985") >= 0 ? 20 : 19
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", attr, "Int*", true, "Int", 4)
}

ApplyDarkTheme(ctrl) {
    try DllCall("uxtheme\SetWindowTheme", "Ptr", ctrl.hWnd, "Str", "DarkMode_Explorer", "Ptr", 0)
}

ApplyDarkListView(lv) {
    ApplyDarkTheme(lv)
    SendMessage(0x1024, 0, 0x00DDDDDD, lv.hWnd)   ; LVM_SETTEXTCOLOR
    SendMessage(0x1026, 0, 0x00151515, lv.hWnd)   ; LVM_SETTEXTBKCOLOR
    SendMessage(0x1001, 0, 0x00151515, lv.hWnd)   ; LVM_SETBKCOLOR
}

ApplyDarkToAllControls(guiObj) {
    global DARK_CTRL, INPUT_BG, DARK_TEXT
    for hwnd, ctrl in guiObj {
        try {
            type := ctrl.Type
            if (type = "Edit" || type = "ComboBox" || type = "DDL" || type = "ListBox") {
                ctrl.Opt("Background" INPUT_BG)
                ctrl.SetFont("c" DARK_TEXT)
            } else if (type = "Button" || type = "CheckBox" || type = "Radio") {
                ctrl.Opt("Background" DARK_CTRL)
                ApplyDarkTheme(ctrl)
            } else if (type = "ListView") {
                ApplyDarkListView(ctrl)
            }
        }
    }
}

; ============================================================
;  MAIN WINDOW
; ============================================================

Hub_CreateGUI() {
    global gShell, gTabRegistry, gTabIndex, DARK_BG, DARK_TEXT

    gShell.gui := Gui("+Resize", "AI-HUB v3")
    gShell.gui.BackColor := DARK_BG
    gShell.gui.SetFont("s10 c" DARK_TEXT, "Segoe UI")
    ApplyDarkTitleBar(gShell.gui.Hwnd)

    SortTabRegistry()
    names := []
    gTabIndex := Map()
    for i, tab in gTabRegistry {
        names.Push(tab.name)
        gTabIndex[tab.name] := i
    }

    gShell.tabs := gShell.gui.Add("Tab3", "xm ym w1108 h772", names)
    ApplyDarkTheme(gShell.tabs)

    for i, tab in gTabRegistry {
        gShell.tabs.UseTab(i)
        try tab.buildFn.Call()
        catch as e
            Hub_Log("Tab '" tab.name "' failed to build: " e.Message)
    }
    gShell.tabs.UseTab(0)

    ApplyDarkToAllControls(gShell.gui)
    gShell.gui.OnEvent("Close", (*) => Hub_Hide())
    gShell.gui.OnEvent("Size", Hub_OnResize)
}

Hub_OnResize(guiObj, minMax, width, height) {
    global gShell
    if (minMax = -1)
        return
    try gShell.tabs.Move(, , width - 32, height - 68)
}

Hub_Show(*) {
    global gShell, gRememberPos, gSavedX, gSavedY, gSavedW, gSavedH, gAlwaysOnTop
    opts := "w1140 h840"
    if (gRememberPos && gSavedW != "" && gSavedH != "")
        opts := "x" gSavedX " y" gSavedY " w" gSavedW " h" gSavedH
    try {
        gShell.gui.Show(opts)
        WinSetAlwaysOnTop(gAlwaysOnTop ? 1 : 0, "ahk_id " gShell.gui.Hwnd)
    }
}

Hub_Hide(*) {
    global gShell
    Hub_SavePosition()
    try gShell.gui.Hide()
}

ToggleHub(*) {
    global gShell
    if !gShell.HasOwnProp("gui") {
        Toast("Hub is still starting up")
        return
    }
    if DllCall("IsWindowVisible", "Ptr", gShell.gui.Hwnd)
        Hub_Hide()
    else
        Hub_Show()
}

Hub_SavePosition() {
    global gShell, gRememberPos, gSavedX, gSavedY, gSavedW, gSavedH
    if !gRememberPos
        return
    try {
        WinGetPos(&x, &y, &w, &h, "ahk_id " gShell.gui.Hwnd)
        gSavedX := x, gSavedY := y, gSavedW := w, gSavedH := h
        CfgSet("Utilities", "savedX", x)
        CfgSet("Utilities", "savedY", y)
        CfgSet("Utilities", "savedW", w)
        CfgSet("Utilities", "savedH", h)
    }
}

ToggleAlwaysOnTop(*) {
    global gShell, gAlwaysOnTop
    gAlwaysOnTop := !gAlwaysOnTop
    CfgSet("Utilities", "alwaysOnTop", gAlwaysOnTop ? "1" : "0")
    try WinSetAlwaysOnTop(gAlwaysOnTop ? 1 : 0, "ahk_id " gShell.gui.Hwnd)
    try gShell.chkAOT.Value := gAlwaysOnTop
    Toast("Hub always-on-top " (gAlwaysOnTop ? "ON" : "OFF"))
}

ToggleRememberPos(*) {
    global gRememberPos, gShell
    gRememberPos := !gRememberPos
    CfgSet("Utilities", "rememberPos", gRememberPos ? "1" : "0")
    try gShell.chkRemember.Value := gRememberPos
    if gRememberPos
        Hub_SavePosition()
    Toast("Remember position " (gRememberPos ? "ON" : "OFF"))
}

; ============================================================
;  TRAY
; ============================================================

SetupTray() {
    try TraySetIcon("shell32.dll", 44)
    A_IconTip := "AI-HUB v3"
    A_TrayMenu.Delete()
    A_TrayMenu.Add("Show Hub", (*) => Hub_Show())
    A_TrayMenu.Add("Hide Hub", (*) => Hub_Hide())
    A_TrayMenu.Add()
    A_TrayMenu.Add("Clipboard panel", (*) => LaunchClipboardPanel())
    A_TrayMenu.Add("Prompts panel", (*) => LaunchPromptsPanel())
    A_TrayMenu.Add("Links panel", (*) => LaunchLinksPanel())
    A_TrayMenu.Add("Calendar panel", (*) => LaunchCalendarPanel())
    A_TrayMenu.Add()
    A_TrayMenu.Add("Apps", BuildAppsMenu())
    A_TrayMenu.Add()
    A_TrayMenu.Add("Always On Top", (*) => ToggleAlwaysOnTop())
    A_TrayMenu.Add("Restart server", (*) => (StartServer(), Toast("Server start requested")))
    A_TrayMenu.Add()
    A_TrayMenu.Add("Exit", (*) => Hub_Exit())
    A_TrayMenu.Default := "Show Hub"
}

BuildAppsMenu() {
    apps := Menu()
    apps.Add("ExtraClipboard", (*) => LaunchApp("apps\ExtraClipboard\ExtraClipboard.ahk", "ExtraClipboard"))
    apps.Add("Stratum", (*) => RunExternal("stratum", "Stratum"))
    apps.Add()
    apps.Add("Open AI-HUB folder", (*) => Run(A_ScriptDir))
    apps.Add("Open server log", (*) => OpenLog())
    return apps
}

LaunchApp(relativePath, label) {
    path := A_ScriptDir "\" relativePath
    if !FileExist(path) {
        Toast(label " not installed at " path, 3000)
        return
    }
    try Run('"' path '"', A_ScriptDir)
}

OpenLog() {
    global LOG_DIR
    path := LOG_DIR "\server.log"
    if FileExist(path)
        Run('notepad.exe "' path '"')
    else
        Toast("No server log yet")
}

Hub_Exit(*) {
    Hub_SavePosition()
    SaveItems()
    ExitApp()
}

; ============================================================
;  TAB 1 - SHORTCUTS
; ============================================================

BuildShortcutsTab() {
    global gShell, DARK_TEXT, INPUT_BG
    g := gShell.gui

    g.Add("Text", "x24 y52 w300 c" DARK_TEXT, "Type")
    gShell.hkType := g.Add("DropDownList", "x24 y72 w200 Choose1", ["Hotkey", "Hotstring"])
    gShell.hkType.OnEvent("Change", (*) => Shortcuts_SwitchType())

    g.Add("Text", "x24 y104 c" DARK_TEXT, "Modifiers")
    gShell.hkCtrl := g.Add("CheckBox", "x24 y124", "Ctrl")
    gShell.hkAlt := g.Add("CheckBox", "x+12 yp", "Alt")
    gShell.hkShift := g.Add("CheckBox", "x+12 yp", "Shift")
    gShell.hkWin := g.Add("CheckBox", "x+12 yp", "Win")

    g.Add("Text", "x24 y152 c" DARK_TEXT, "Key / trigger word")
    gShell.hkKey := g.Add("Edit", "x24 y172 w200 Background" INPUT_BG)

    g.Add("Text", "x24 y204 c" DARK_TEXT, "Description")
    gShell.hkDesc := g.Add("Edit", "x24 y224 w420 Background" INPUT_BG)

    g.Add("Text", "x24 y256 c" DARK_TEXT, "Output / payload")
    gShell.hkOut := g.Add("Edit", "x24 y276 w420 h260 +Multi +WantTab Background" INPUT_BG)

    g.Add("Text", "x24 y544 c" DARK_TEXT, "Action (hotkeys only)")
    gShell.hkAction := g.Add("DropDownList", "x24 y564 w200 Choose1", ["send", "run"])

    gShell.hkAdd := g.Add("Button", "x24 y600 w100 h32", "Add")
    gShell.hkSave := g.Add("Button", "x+8 yp w100 h32", "Save")
    gShell.hkDelete := g.Add("Button", "x+8 yp w100 h32", "Delete")
    gShell.hkTest := g.Add("Button", "x24 y+8 w100 h32", "Test")
    gShell.hkNew := g.Add("Button", "x+8 yp w100 h32", "New")
    gShell.hkExport := g.Add("Button", "x+8 yp w100 h32", "Export")

    gShell.hkAdd.OnEvent("Click", (*) => Shortcuts_AddOrSave(true))
    gShell.hkSave.OnEvent("Click", (*) => Shortcuts_AddOrSave(false))
    gShell.hkDelete.OnEvent("Click", (*) => Shortcuts_Delete())
    gShell.hkTest.OnEvent("Click", (*) => Shortcuts_Test())
    gShell.hkNew.OnEvent("Click", (*) => Shortcuts_ClearEditor())
    gShell.hkExport.OnEvent("Click", (*) => Shortcuts_Export())

    gShell.hkStatus := g.Add("Text", "x24 y684 w420 c" DARK_TEXT, "Ready")

    gShell.hkLV := g.Add("ListView", "x464 y52 w620 h680 -Multi +Report",
                         ["Type", "Trigger", "Description", "Preview"])
    gShell.hkLV.OnEvent("Click", Shortcuts_LVClick)
    gShell.hkLV.OnEvent("DoubleClick", Shortcuts_LVDoubleClick)
    Shortcuts_Refresh()
}

Shortcuts_SwitchType() {
    global gShell
    isHotkey := gShell.hkType.Value = 1
    for _, ctrl in [gShell.hkCtrl, gShell.hkAlt, gShell.hkShift, gShell.hkWin, gShell.hkAction]
        try ctrl.Enabled := isHotkey
}

Shortcuts_BuildTrigger() {
    global gShell
    key := Trim(gShell.hkKey.Value)
    if (key = "")
        return ""
    if (gShell.hkType.Value = 2)
        return SubStr(StrUpper(key), 1, 32)
    prefix := ""
    prefix .= gShell.hkCtrl.Value ? "^" : ""
    prefix .= gShell.hkAlt.Value ? "!" : ""
    prefix .= gShell.hkShift.Value ? "+" : ""
    prefix .= gShell.hkWin.Value ? "#" : ""
    return prefix key
}

Shortcuts_Refresh() {
    global gShell, gItems
    lv := gShell.hkLV
    lv.Delete()
    for item in gItems {
        preview := StrReplace(StrReplace(SubStr(item.Output, 1, 70), "`r", " "), "`n", " ")
        lv.Add(, item.Kind, item.Trigger, item.Desc, preview)
    }
    lv.ModifyCol(1, 80), lv.ModifyCol(2, 120), lv.ModifyCol(3, 180), lv.ModifyCol(4, 220)
}

Shortcuts_LVClick(lv, row) {
    global gItems, gEditingIndex, gShell
    if (row < 1 || row > gItems.Length)
        return
    gEditingIndex := row
    item := gItems[row]
    gShell.hkType.Value := (item.Kind = "Hotkey") ? 1 : 2
    gShell.hkDesc.Value := item.Desc
    gShell.hkOut.Value := item.Output
    gShell.hkAction.Value := (item.Action = "run") ? 2 : 1
    trigger := item.Trigger
    if (item.Kind = "Hotkey") {
        gShell.hkCtrl.Value := InStr(trigger, "^") ? 1 : 0
        gShell.hkAlt.Value := InStr(trigger, "!") ? 1 : 0
        gShell.hkShift.Value := InStr(trigger, "+") ? 1 : 0
        gShell.hkWin.Value := InStr(trigger, "#") ? 1 : 0
        gShell.hkKey.Value := RegExReplace(trigger, "^[\^!+#]+", "")
    } else {
        gShell.hkKey.Value := trigger
    }
    Shortcuts_SwitchType()
    Shortcuts_Status("Editing row " row)
}

Shortcuts_LVDoubleClick(lv, row) {
    global gItems
    if (row < 1 || row > gItems.Length)
        return
    item := gItems[row]
    A_Clipboard := GetKeyState("Shift", "P") ? item.Trigger : item.Output
    Toast("Copied " (GetKeyState("Shift", "P") ? "trigger" : "output"))
}

Shortcuts_AddOrSave(isNew) {
    global gItems, gShell, gEditingIndex
    trigger := Shortcuts_BuildTrigger()
    output := gShell.hkOut.Value
    if (trigger = "") {
        Shortcuts_Status("A key or trigger word is required")
        return
    }
    if (output = "") {
        Shortcuts_Status("Output is required")
        return
    }
    item := {Kind: (gShell.hkType.Value = 1 ? "Hotkey" : "Hotstring"),
             Trigger: trigger,
             Desc: gShell.hkDesc.Value,
             Action: (gShell.hkAction.Value = 2 ? "run" : "send"),
             Output: output,
             Opts: (gShell.hkType.Value = 1 ? "" : "*C")}
    if (!isNew && gEditingIndex >= 1 && gEditingIndex <= gItems.Length)
        gItems[gEditingIndex] := item
    else
        gItems.Push(item)
    SaveItems()
    ReRegister()
    Shortcuts_Refresh()
    Shortcuts_Status((isNew ? "Added " : "Saved ") trigger)
}

Shortcuts_Delete() {
    global gItems, gEditingIndex
    if (gEditingIndex < 1 || gEditingIndex > gItems.Length) {
        Shortcuts_Status("Select a row first")
        return
    }
    gItems.RemoveAt(gEditingIndex)
    gEditingIndex := 0
    SaveItems()
    ReRegister()
    Shortcuts_Refresh()
    Shortcuts_ClearEditor()
    Shortcuts_Status("Deleted")
}

Shortcuts_Test() {
    global gShell
    output := gShell.hkOut.Value
    if (output = "")
        return
    A_Clipboard := output
    Shortcuts_Status("Output copied to clipboard")
}

Shortcuts_Export() {
    global gItems
    path := DownloadsDir() "\ai-hub-shortcuts-" FormatTime(, "yyyyMMdd_HHmmss") ".txt"
    text := ""
    for item in gItems
        text .= item.Kind "`t" item.Trigger "`t" item.Desc "`t" StrReplace(item.Output, "`n", "\n") "`n"
    try {
        FileAppend(text, path, "UTF-8")
        Shortcuts_Status("Exported to " path)
    } catch as e {
        Shortcuts_Status("Export failed: " e.Message)
    }
}

Shortcuts_ClearEditor() {
    global gShell, gEditingIndex
    gEditingIndex := 0
    gShell.hkKey.Value := "", gShell.hkDesc.Value := "", gShell.hkOut.Value := ""
    gShell.hkCtrl.Value := 0, gShell.hkAlt.Value := 0, gShell.hkShift.Value := 0, gShell.hkWin.Value := 0
    Shortcuts_Status("New entry")
}

Shortcuts_Status(msg) {
    global gShell
    try gShell.hkStatus.Value := msg
}

; ============================================================
;  TAB 2 - PROMPTS
; ============================================================

BuildPromptsTab() {
    global gShell, DARK_TEXT, INPUT_BG
    g := gShell.gui

    g.Add("Text", "x24 y52 c" DARK_TEXT, "Command name (used as /name)")
    gShell.prName := g.Add("Edit", "x24 y72 w420 Background" INPUT_BG)

    g.Add("Text", "x24 y104 c" DARK_TEXT, "Template - {text} is replaced with the selection")
    gShell.prTemplate := g.Add("Edit", "x24 y124 w420 h420 +Multi +WantTab Background" INPUT_BG)

    gShell.prReplace := g.Add("CheckBox", "x24 y556 Checked", "Replace selected text with result")
    gShell.prPopup := g.Add("CheckBox", "x24 y580", "Show result in popup")

    gShell.prAdd := g.Add("Button", "x24 y612 w100 h32", "Add")
    gShell.prSave := g.Add("Button", "x+8 yp w100 h32", "Save")
    gShell.prDelete := g.Add("Button", "x+8 yp w100 h32", "Delete")
    gShell.prNew := g.Add("Button", "x24 y+8 w100 h32", "New")
    gShell.prUp := g.Add("Button", "x+8 yp w48 h32", "Up")
    gShell.prDown := g.Add("Button", "x+8 yp w48 h32", "Down")
    gShell.prChat := g.Add("Button", "x+8 yp w140 h32", "Send to Chat")

    gShell.prAdd.OnEvent("Click", (*) => Prompts_Save(true))
    gShell.prSave.OnEvent("Click", (*) => Prompts_Save(false))
    gShell.prDelete.OnEvent("Click", (*) => Prompts_Delete())
    gShell.prNew.OnEvent("Click", (*) => Prompts_ClearEditor())
    gShell.prUp.OnEvent("Click", (*) => Prompts_Move(-1))
    gShell.prDown.OnEvent("Click", (*) => Prompts_Move(1))
    gShell.prChat.OnEvent("Click", (*) => Prompts_SendToChat())

    gShell.prStatus := g.Add("Text", "x24 y700 w420 c" DARK_TEXT, "Ready")

    gShell.prLV := g.Add("ListView", "x464 y52 w620 h680 -Multi +Report", ["Command", "Preview"])
    gShell.prLV.OnEvent("Click", Prompts_LVClick)
    gShell.prLV.OnEvent("DoubleClick", Prompts_LVDoubleClick)
    Prompts_Refresh()
}

LoadPrompts() {
    global gPrompts, PROMPTS_FILE
    gPrompts := []
    if !FileExist(PROMPTS_FILE)
        return
    try {
        data := JSON_Parse(FileRead(PROMPTS_FILE, "UTF-8"))
        if !(data is Array)
            return
        for entry in data {
            name := JSON_Str(entry, "name")
            if (name = "")
                continue
            gPrompts.Push({id: JSON_Str(entry, "id"),
                           name: name,
                           template: JSON_Str(entry, "template"),
                           category: JSON_Str(entry, "category", "general"),
                           replace: JSON_Get(entry, "replace", true) ? true : false,
                           popup: JSON_Get(entry, "popup", false) ? true : false})
        }
    } catch as e {
        Hub_Log("prompts.json parse failed: " e.Message)
    }
}

SavePrompts() {
    global gPrompts, PROMPTS_FILE
    out := []
    for prompt in gPrompts {
        out.Push(Map("id", prompt.id != "" ? prompt.id : "pr_" A_TickCount "_" A_Index,
                     "name", prompt.name,
                     "template", prompt.template,
                     "category", prompt.category,
                     "replace", prompt.replace,
                     "popup", prompt.popup))
    }
    try {
        if FileExist(PROMPTS_FILE)
            FileDelete(PROMPTS_FILE)
        FileAppend(JSON_Stringify(out, "  "), PROMPTS_FILE, "UTF-8")
    } catch as e {
        Hub_Log("prompts.json write failed: " e.Message)
    }
}

Prompts_Refresh() {
    global gShell, gPrompts
    lv := gShell.prLV
    lv.Delete()
    for prompt in gPrompts {
        preview := StrReplace(StrReplace(SubStr(prompt.template, 1, 90), "`r", " "), "`n", " ")
        lv.Add(, "/" prompt.name, preview)
    }
    lv.ModifyCol(1, 160), lv.ModifyCol(2, 440)
}

Prompts_LVClick(lv, row) {
    global gPrompts, gEditingPromptIndex, gShell
    if (row < 1 || row > gPrompts.Length)
        return
    gEditingPromptIndex := row
    prompt := gPrompts[row]
    gShell.prName.Value := prompt.name
    gShell.prTemplate.Value := prompt.template
    gShell.prReplace.Value := prompt.replace ? 1 : 0
    gShell.prPopup.Value := prompt.popup ? 1 : 0
    Prompts_Status("Editing /" prompt.name)
}

Prompts_LVDoubleClick(lv, row) {
    global gPrompts
    if (row < 1 || row > gPrompts.Length)
        return
    A_Clipboard := gPrompts[row].template
    Toast("Template copied")
}

Prompts_Save(isNew) {
    global gPrompts, gShell, gEditingPromptIndex
    name := Trim(StrReplace(gShell.prName.Value, "/", ""))
    if (name = "") {
        Prompts_Status("Command name is required")
        return
    }
    prompt := {id: "", name: name, template: gShell.prTemplate.Value, category: "general",
               replace: gShell.prReplace.Value ? true : false,
               popup: gShell.prPopup.Value ? true : false}
    if (!isNew && gEditingPromptIndex >= 1 && gEditingPromptIndex <= gPrompts.Length) {
        prompt.id := gPrompts[gEditingPromptIndex].id
        gPrompts[gEditingPromptIndex] := prompt
    } else {
        gPrompts.Push(prompt)
    }
    SavePrompts()
    Prompts_Refresh()
    Prompts_Status((isNew ? "Added /" : "Saved /") name)
}

Prompts_Delete() {
    global gPrompts, gEditingPromptIndex
    if (gEditingPromptIndex < 1 || gEditingPromptIndex > gPrompts.Length) {
        Prompts_Status("Select a prompt first")
        return
    }
    gPrompts.RemoveAt(gEditingPromptIndex)
    gEditingPromptIndex := 0
    SavePrompts()
    Prompts_Refresh()
    Prompts_ClearEditor()
    Prompts_Status("Deleted")
}

Prompts_Move(direction) {
    global gPrompts, gEditingPromptIndex
    target := gEditingPromptIndex + direction
    if (gEditingPromptIndex < 1 || target < 1 || target > gPrompts.Length)
        return
    swap := gPrompts[target]
    gPrompts[target] := gPrompts[gEditingPromptIndex]
    gPrompts[gEditingPromptIndex] := swap
    gEditingPromptIndex := target
    SavePrompts()
    Prompts_Refresh()
}

Prompts_ClearEditor() {
    global gShell, gEditingPromptIndex
    gEditingPromptIndex := 0
    gShell.prName.Value := "", gShell.prTemplate.Value := ""
    gShell.prReplace.Value := 1, gShell.prPopup.Value := 0
    Prompts_Status("New prompt")
}

Prompts_SendToChat() {
    global gShell
    template := gShell.prTemplate.Value
    if (template = "")
        return
    SetActiveTabByName("AI Chat")
    try {
        gShell.chatInput.Value := StrReplace(template, "{text}", A_Clipboard)
        gShell.chatInput.Focus()
    }
}

Prompts_Status(msg) {
    global gShell
    try gShell.prStatus.Value := msg
}

; ============================================================
;  TAB 3 - CLIPBOARD
; ============================================================

BuildClipboardTab() {
    global gShell, DARK_TEXT, INPUT_BG
    g := gShell.gui

    g.Add("Button", "x24 y52 w110 h30", "Sync Now").OnEvent("Click", (*) => Clipboard_SyncAll())
    g.Add("Button", "x+8 yp w150 h30", "Save OS Clipboard").OnEvent("Click", (*) => (Clip_SaveCurrent(), Clipboard_SyncAll()))
    g.Add("Button", "x+8 yp w170 h30", "Save Selected Prompt").OnEvent("Click", (*) => Clipboard_SavePrompt())
    g.Add("Button", "x+8 yp w150 h30", "Open HTML Panel").OnEvent("Click", (*) => LaunchClipboardPanel())

    g.Add("Text", "x24 y96 c" DARK_TEXT, "Hot slots 1-10")
    gShell.slotLV := g.Add("ListView", "x24 y116 w420 h320 -Multi +Report", ["Slot", "Preview"])
    gShell.slotLV.OnEvent("DoubleClick", Clipboard_SlotDoubleClick)

    g.Add("Button", "x24 y444 w120 h30", "Copy Slot").OnEvent("Click", (*) => Clipboard_CopySlot())
    g.Add("Button", "x+8 yp w170 h30", "Clipboard -> Slot").OnEvent("Click", (*) => Clipboard_AssignOsClipboard())
    g.Add("Button", "x+8 yp w110 h30", "Clear Slot").OnEvent("Click", (*) => Clipboard_ClearSlot())

    g.Add("Text", "x464 y96 c" DARK_TEXT, "Search history")
    gShell.clipSearch := g.Add("Edit", "x464 y116 w400 Background" INPUT_BG)
    gShell.clipSearch.OnEvent("Change", (*) => Clipboard_RefreshHistory())
    g.Add("Button", "x+8 yp-2 w100 h26", "Refresh").OnEvent("Click", (*) => Clipboard_SyncAll())

    gShell.histLV := g.Add("ListView", "x464 y148 w620 h288 -Multi +Report", ["When", "Slot", "Title"])
    gShell.histLV.OnEvent("DoubleClick", Clipboard_HistoryDoubleClick)
    gShell.histLV.OnEvent("Click", Clipboard_HistoryClick)

    g.Add("Button", "x464 y444 w110 h30", "Copy").OnEvent("Click", (*) => Clipboard_CopyHistory())
    g.Add("Button", "x+8 yp w150 h30", "History -> Slot").OnEvent("Click", (*) => Clipboard_HistoryToSlot())
    g.Add("Button", "x+8 yp w110 h30", "Delete").OnEvent("Click", (*) => Clipboard_DeleteHistory())

    g.Add("Text", "x24 y484 c" DARK_TEXT, "Preview")
    gShell.clipPreview := g.Add("Edit", "x24 y504 w1060 h228 ReadOnly +Multi +VScroll Background" INPUT_BG)
    gShell.clipStatus := g.Add("Text", "x24 y740 w1060 c" DARK_TEXT, "Not synced yet")
}

Clipboard_Init() {
    Clipboard_SyncAll()
    SetTimer(Clipboard_SyncAll, 20000)
}

Clipboard_SyncAll(*) {
    Clipboard_RefreshSlots()
    Clipboard_FetchHistory()
    Clipboard_RefreshHistory()
}

Clipboard_RefreshSlots() {
    global gShell
    lv := gShell.slotLV
    if !IsObject(lv)
        return
    lv.Delete()
    loop 10 {
        text := SlotRead(A_Index)
        preview := StrReplace(StrReplace(SubStr(text, 1, 80), "`r", " "), "`n", " ")
        lv.Add(, A_Index, preview = "" ? "(empty)" : preview)
    }
    lv.ModifyCol(1, 50), lv.ModifyCol(2, 340)
}

Clipboard_FetchHistory() {
    global gClips, gShell
    raw := Http_Get("/api/clips?limit=300", 8)
    if (raw = "") {
        try gShell.clipStatus.Value := "Server offline - slots still work from cache"
        return
    }
    try {
        data := JSON_Parse(raw)
        gClips := (data is Array) ? data : []
        try gShell.clipStatus.Value := gClips.Length " clips synced at " FormatTime(, "HH:mm:ss")
    } catch as e {
        Hub_Log("clip history parse failed: " e.Message)
    }
}

Clipboard_RefreshHistory(*) {
    global gShell, gClips, gClipRows
    lv := gShell.histLV
    if !IsObject(lv)
        return
    filter := ""
    try filter := Trim(gShell.clipSearch.Value)
    gClipRows := []
    lv.Delete()
    for clip in gClips {
        content := JSON_Str(clip, "content")
        title := JSON_Str(clip, "title")
        if (filter != "" && !InStr(content, filter, false) && !InStr(title, filter, false))
            continue
        label := title != "" ? title : StrReplace(StrReplace(SubStr(content, 1, 70), "`r", " "), "`n", " ")
        slot := JSON_Get(clip, "slot", "")
        when := SubStr(JSON_Str(clip, "created_at"), 6, 11)
        gClipRows.Push(clip)
        lv.Add(, when, slot = "" ? "" : slot, label)
    }
    lv.ModifyCol(1, 100), lv.ModifyCol(2, 50), lv.ModifyCol(3, 440)
}

; Returns the selected clip Map, or 0 when nothing is selected.
Clipboard_SelectedClip() {
    global gShell, gClipRows
    row := 0
    try row := gShell.histLV.GetNext()
    if (row < 1 || row > gClipRows.Length)
        return 0
    return gClipRows[row]
}

Clipboard_HistoryClick(lv, row) {
    global gShell, gClipRows
    if (row < 1 || row > gClipRows.Length)
        return
    try gShell.clipPreview.Value := JSON_Str(gClipRows[row], "content")
}

Clipboard_HistoryDoubleClick(lv, row) {
    global gClipRows
    if (row < 1 || row > gClipRows.Length)
        return
    A_Clipboard := JSON_Str(gClipRows[row], "content")
    Toast("Copied to clipboard")
}

Clipboard_CopyHistory() {
    clip := Clipboard_SelectedClip()
    if !IsObject(clip) {
        Toast("Select a clip first")
        return
    }
    A_Clipboard := JSON_Str(clip, "content")
    Toast("Copied to clipboard")
}

Clipboard_DeleteHistory() {
    clip := Clipboard_SelectedClip()
    if !IsObject(clip) {
        Toast("Select a clip first")
        return
    }
    Http_Send("DELETE", "/api/clips/" JSON_Str(clip, "id"))
    Clipboard_SyncAll()
}

Clipboard_HistoryToSlot() {
    clip := Clipboard_SelectedClip()
    if !IsObject(clip) {
        Toast("Select a clip first")
        return
    }
    slot := Clipboard_AskSlot()
    if (slot = 0)
        return
    Slot_AssignClip(JSON_Str(clip, "id"), slot)
    Clipboard_SyncAll()
    Toast("Clip assigned to slot " slot)
}

Clipboard_AskSlot() {
    result := InputBox("Which slot? (1-10)", "AI-HUB - Assign slot", "w280 h130", "1")
    if (result.Result != "OK")
        return 0
    value := Trim(result.Value)
    if !IsInteger(value)
        return 0
    slot := Integer(value)
    return (slot >= 1 && slot <= 10) ? slot : 0
}

Clipboard_SelectedSlot() {
    global gShell
    row := 0
    try row := gShell.slotLV.GetNext()
    return row
}

Clipboard_SlotDoubleClick(lv, row) {
    if (row < 1)
        return
    text := SlotRead(row)
    if (text = "") {
        Toast("Slot " row " is empty")
        return
    }
    A_Clipboard := text
    Toast("Slot " row " copied")
}

Clipboard_CopySlot() {
    global gShell
    row := Clipboard_SelectedSlot()
    if (row < 1) {
        Toast("Select a slot first")
        return
    }
    text := SlotRead(row)
    if (text = "") {
        Toast("Slot " row " is empty")
        return
    }
    A_Clipboard := text
    try gShell.clipPreview.Value := text
    Toast("Slot " row " copied")
}

Clipboard_AssignOsClipboard() {
    row := Clipboard_SelectedSlot()
    if (row < 1)
        row := Clipboard_AskSlot()
    if (row < 1)
        return
    text := ""
    try text := A_Clipboard
    if (Trim(text) = "") {
        Toast("Clipboard is empty")
        return
    }
    if Slot_AssignText(text, row)
        Toast("Clipboard saved to slot " row)
    else
        Toast("Server offline - could not assign slot", 2500)
    Clipboard_SyncAll()
}

Clipboard_ClearSlot() {
    row := Clipboard_SelectedSlot()
    if (row < 1) {
        Toast("Select a slot first")
        return
    }
    Slot_Clear(row)
    Clipboard_SyncAll()
    Toast("Slot " row " cleared")
}

Clipboard_SavePrompt() {
    global gShell, gEditingPromptIndex, gPrompts
    if (gEditingPromptIndex < 1 || gEditingPromptIndex > gPrompts.Length) {
        Toast("Select a prompt on the Prompts tab first")
        return
    }
    prompt := gPrompts[gEditingPromptIndex]
    Http_Send("POST", "/api/clips", JSON_Stringify(Map(
        "content", prompt.template, "title", "/" prompt.name, "category", "prompt")))
    Clipboard_SyncAll()
    Toast("Prompt saved to clipboard history")
}

; ============================================================
;  TAB 4 - AI CHAT
; ============================================================

BuildAIChatTab() {
    global gShell, DARK_TEXT, INPUT_BG
    g := gShell.gui

    g.Add("Text", "x24 y52 c" DARK_TEXT, "Provider")
    gShell.chatProvider := g.Add("DropDownList", "x24 y72 w160 Choose1", ["OpenAI", "Claude"])
    gShell.chatProvider.OnEvent("Change", (*) => Chat_ProviderChanged())

    g.Add("Text", "x+16 y52 c" DARK_TEXT, "Model")
    gShell.chatModel := g.Add("Edit", "x200 y72 w300 ReadOnly Background" INPUT_BG)

    g.Add("Text", "x516 y52 c" DARK_TEXT, "System prompt")
    gShell.sysDDL := g.Add("DropDownList", "x516 y72 w260", ["(none)"])
    gShell.sysDDL.OnEvent("Change", (*) => Chat_SysPromptChanged())
    g.Add("Button", "x+8 yp w80 h24", "Save").OnEvent("Click", (*) => Chat_SaveSysPrompt())
    g.Add("Button", "x+8 yp w80 h24", "Delete").OnEvent("Click", (*) => Chat_DeleteSysPrompt())

    gShell.sysEdit := g.Add("Edit", "x24 y108 w1060 h72 +Multi Background" INPUT_BG)

    gShell.chatView := g.Add("Edit", "x24 y192 w1060 h420 ReadOnly +Multi +VScroll Background" INPUT_BG)

    gShell.chatInput := g.Add("Edit", "x24 y624 w1060 h96 +Multi +WantTab Background" INPUT_BG)

    g.Add("Button", "x24 y728 w120 h30", "Send").OnEvent("Click", (*) => Chat_Send())
    g.Add("Button", "x+8 yp w120 h30", "Clear").OnEvent("Click", (*) => Chat_Clear())
    g.Add("Button", "x+8 yp w150 h30", "Export Markdown").OnEvent("Click", (*) => Chat_Export())
    g.Add("Button", "x+8 yp w190 h30", "Save last as prompt").OnEvent("Click", (*) => Chat_SaveLastAsPrompt())
    gShell.chatStatus := g.Add("Text", "x+16 yp+6 w280 c" DARK_TEXT, "Ready")
}

Chat_ProviderChanged() {
    global gShell
    provider := gShell.chatProvider.Text
    model := (provider = "Claude")
        ? Cfg("Settings", "claudeModel", "claude-sonnet-4-20250514")
        : Cfg("Settings", "openaiModel", "gpt-4o-mini")
    try gShell.chatModel.Value := model
    CfgSet("Settings", "provider", provider)
}

Chat_Send(*) {
    global gShell, gChatHistory
    message := Trim(gShell.chatInput.Value)
    if (message = "")
        return
    Chat_Append("You", message)
    gShell.chatInput.Value := ""
    try gShell.chatStatus.Value := "Thinking..."
    result := AI_Chat(message, gChatHistory, gShell.sysEdit.Value, gShell.chatProvider.Text)
    if !result["ok"] {
        Chat_Append("Error", result["error"])
        try gShell.chatStatus.Value := "Failed"
        return
    }
    gChatHistory.Push(Map("role", "user", "content", message))
    gChatHistory.Push(Map("role", "assistant", "content", result["text"]))
    Chat_Append("AI", result["text"])
    try gShell.chatStatus.Value := "Ready"
}

Chat_Append(who, text) {
    global gShell
    try {
        current := gShell.chatView.Value
        gShell.chatView.Value := current . (current = "" ? "" : "`r`n`r`n") . "[" who "] " text
        SendMessage(0x0115, 7, 0, gShell.chatView.Hwnd)      ; WM_VSCROLL / SB_BOTTOM
    }
}

Chat_Clear(*) {
    global gShell, gChatHistory
    gChatHistory := []
    try gShell.chatView.Value := ""
    try gShell.chatStatus.Value := "Cleared"
}

Chat_Export(*) {
    global gChatHistory
    if (gChatHistory.Length = 0) {
        Toast("Nothing to export")
        return
    }
    path := DownloadsDir() "\ai-hub-chat-" FormatTime(, "yyyyMMdd_HHmmss") ".md"
    text := "# AI-HUB chat`n`n_" FormatTime(, "yyyy-MM-dd HH:mm") "_`n`n"
    for msg in gChatHistory
        text .= "## " (msg["role"] = "user" ? "You" : "AI") "`n`n" msg["content"] "`n`n"
    try {
        FileAppend(text, path, "UTF-8")
        Toast("Exported " path, 2500)
    } catch as e {
        Toast("Export failed: " e.Message, 2500)
    }
}

Chat_SaveLastAsPrompt(*) {
    global gChatHistory, gShell
    if (gChatHistory.Length = 0) {
        Toast("No messages yet")
        return
    }
    last := gChatHistory[gChatHistory.Length]
    SetActiveTabByName("Prompts")
    try {
        gShell.prTemplate.Value := last["content"]
        gShell.prName.Value := "from-chat"
        gShell.prName.Focus()
    }
}

LoadSysPrompts() {
    global gSystemPrompts, SYSPROMPT_FILE
    gSystemPrompts := []
    if !FileExist(SYSPROMPT_FILE)
        return
    try {
        data := JSON_Parse(FileRead(SYSPROMPT_FILE, "UTF-8"))
        if (data is Array) {
            for entry in data {
                if (JSON_Str(entry, "name") != "")
                    gSystemPrompts.Push({name: JSON_Str(entry, "name"), content: JSON_Str(entry, "content")})
            }
        }
    } catch as e {
        Hub_Log("sysprompts.json parse failed: " e.Message)
    }
}

SaveSysPrompts() {
    global gSystemPrompts, SYSPROMPT_FILE
    out := []
    for sp in gSystemPrompts
        out.Push(Map("name", sp.name, "content", sp.content))
    try {
        if FileExist(SYSPROMPT_FILE)
            FileDelete(SYSPROMPT_FILE)
        FileAppend(JSON_Stringify(out, "  "), SYSPROMPT_FILE, "UTF-8")
    }
}

Chat_RefreshSysDDL() {
    global gShell, gSystemPrompts
    names := ["(none)"]
    for sp in gSystemPrompts
        names.Push(sp.name)
    try {
        gShell.sysDDL.Delete()
        gShell.sysDDL.Add(names)
        gShell.sysDDL.Choose(1)
    }
}

Chat_SysPromptChanged() {
    global gShell, gSystemPrompts
    idx := gShell.sysDDL.Value - 1
    if (idx >= 1 && idx <= gSystemPrompts.Length)
        gShell.sysEdit.Value := gSystemPrompts[idx].content
    else
        gShell.sysEdit.Value := ""
}

Chat_SaveSysPrompt(*) {
    global gShell, gSystemPrompts
    content := gShell.sysEdit.Value
    if (Trim(content) = "") {
        Toast("System prompt is empty")
        return
    }
    result := InputBox("Name this system prompt", "AI-HUB", "w280 h130",
                       gShell.sysDDL.Value > 1 ? gShell.sysDDL.Text : "")
    if (result.Result != "OK" || Trim(result.Value) = "")
        return
    name := Trim(result.Value)
    for sp in gSystemPrompts {
        if (sp.name = name) {
            sp.content := content
            SaveSysPrompts()
            Chat_RefreshSysDDL()
            Toast("Updated " name)
            return
        }
    }
    gSystemPrompts.Push({name: name, content: content})
    SaveSysPrompts()
    Chat_RefreshSysDDL()
    Toast("Saved " name)
}

Chat_DeleteSysPrompt(*) {
    global gShell, gSystemPrompts
    idx := gShell.sysDDL.Value - 1
    if (idx < 1 || idx > gSystemPrompts.Length)
        return
    gSystemPrompts.RemoveAt(idx)
    SaveSysPrompts()
    Chat_RefreshSysDDL()
    try gShell.sysEdit.Value := ""
}

; ============================================================
;  TAB 5 - SETTINGS
; ============================================================

BuildSettingsTab() {
    global gShell, DARK_TEXT, INPUT_BG
    g := gShell.gui

    g.Add("Text", "x24 y52 c" DARK_TEXT, "Claude API key")
    gShell.setClaudeKey := g.Add("Edit", "x24 y72 w520 Password Background" INPUT_BG)
    g.Add("Text", "x24 y104 c" DARK_TEXT, "Claude model")
    gShell.setClaudeModel := g.Add("Edit", "x24 y124 w520 Background" INPUT_BG)
    g.Add("Text", "x24 y156 c" DARK_TEXT, "Claude endpoint")
    gShell.setClaudeUrl := g.Add("Edit", "x24 y176 w520 Background" INPUT_BG)

    g.Add("Text", "x24 y216 c" DARK_TEXT, "OpenAI API key")
    gShell.setOpenaiKey := g.Add("Edit", "x24 y236 w520 Password Background" INPUT_BG)
    g.Add("Text", "x24 y268 c" DARK_TEXT, "OpenAI model")
    gShell.setOpenaiModel := g.Add("Edit", "x24 y288 w520 Background" INPUT_BG)
    g.Add("Text", "x24 y320 c" DARK_TEXT, "OpenAI endpoint")
    gShell.setOpenaiUrl := g.Add("Edit", "x24 y340 w520 Background" INPUT_BG)

    g.Add("Text", "x24 y380 c" DARK_TEXT, "Default provider")
    gShell.setProvider := g.Add("DropDownList", "x24 y400 w200 Choose1", ["OpenAI", "Claude"])

    g.Add("Text", "x600 y52 c" DARK_TEXT, "Launch these panels at startup")
    gShell.startClipboard := g.Add("CheckBox", "x600 y76", "Clipboard")
    gShell.startPrompts := g.Add("CheckBox", "x600 y100", "Prompts")
    gShell.startLinks := g.Add("CheckBox", "x600 y124", "Links")
    gShell.startCalendar := g.Add("CheckBox", "x600 y148", "Calendar")

    g.Add("Text", "x600 y188 c" DARK_TEXT, "Utilities")
    gShell.chkAOT := g.Add("CheckBox", "x600 y212", "Hub always on top (Ctrl+Alt+W)")
    gShell.chkRemember := g.Add("CheckBox", "x600 y236", "Remember hub position (Ctrl+Alt+Y)")
    gShell.chkClipBridge := g.Add("CheckBox", "x600 y260", "Capture clipboard to history")

    g.Add("Text", "x600 y300 c" DARK_TEXT, "External apps (full paths)")
    g.Add("Text", "x600 y324 c" DARK_TEXT, "PopupHub (Ctrl+Shift+P)")
    gShell.setPopupHub := g.Add("Edit", "x600 y344 w480 Background" INPUT_BG)
    g.Add("Text", "x600 y376 c" DARK_TEXT, "Startup launcher (Ctrl+Shift+Alt+P)")
    gShell.setStartup := g.Add("Edit", "x600 y396 w480 Background" INPUT_BG)

    g.Add("Button", "x24 y450 w140 h32", "Save settings").OnEvent("Click", (*) => SaveSettings())
    g.Add("Button", "x+8 yp w160 h32", "Test AI connection").OnEvent("Click", (*) => TestAIConnection())
    g.Add("Button", "x+8 yp w140 h32", "Reload config").OnEvent("Click", (*) => ReloadConfig())
    g.Add("Button", "x+8 yp w140 h32", "Server status").OnEvent("Click", (*) => Settings_Status(ServerStatusText()))
    g.Add("Button", "x+8 yp w150 h32", "Open config folder").OnEvent("Click", (*) => Run(A_ScriptDir "\config"))

    gShell.setStatus := g.Add("Edit", "x24 y500 w1060 h230 ReadOnly +Multi +VScroll Background" INPUT_BG,
                              "AI-HUB v3`r`nScript: " A_ScriptDir)
}

LoadSettings() {
    global gShell, gAlwaysOnTop, gRememberPos, gSavedX, gSavedY, gSavedW, gSavedH, gClipBridgeEnabled
    try {
        gShell.setClaudeKey.Value := Cfg("Settings", "claudeKey", "")
        gShell.setClaudeModel.Value := Cfg("Settings", "claudeModel", "claude-sonnet-4-20250514")
        gShell.setClaudeUrl.Value := Cfg("Settings", "claudeEndpoint", "https://api.anthropic.com/v1/messages")
        gShell.setOpenaiKey.Value := Cfg("Settings", "openaiKey", "")
        gShell.setOpenaiModel.Value := Cfg("Settings", "openaiModel", "gpt-4o-mini")
        gShell.setOpenaiUrl.Value := Cfg("Settings", "openaiEndpoint", "https://api.openai.com/v1/chat/completions")
        gShell.setProvider.Value := (Cfg("Settings", "provider", "OpenAI") = "Claude") ? 2 : 1
        gShell.setPopupHub.Value := Cfg("External", "popupHub", "")
        gShell.setStartup.Value := Cfg("External", "startupLauncher", "")

        gShell.startClipboard.Value := CfgBool("StartupPanels", "clipboard") ? 1 : 0
        gShell.startPrompts.Value := CfgBool("StartupPanels", "prompts") ? 1 : 0
        gShell.startLinks.Value := CfgBool("StartupPanels", "links", "0") ? 1 : 0
        gShell.startCalendar.Value := CfgBool("StartupPanels", "calendar") ? 1 : 0

        gShell.chkAOT.Value := gAlwaysOnTop ? 1 : 0
        gShell.chkRemember.Value := gRememberPos ? 1 : 0
        gShell.chkClipBridge.Value := gClipBridgeEnabled ? 1 : 0

        gShell.chatProvider.Value := gShell.setProvider.Value
        Chat_ProviderChanged()
    } catch as e {
        Hub_Log("LoadSettings: " e.Message)
    }
}

SaveSettings(*) {
    global gShell, gAlwaysOnTop, gRememberPos, gClipBridgeEnabled
    try {
        CfgSet("Settings", "claudeKey", gShell.setClaudeKey.Value)
        CfgSet("Settings", "claudeModel", gShell.setClaudeModel.Value)
        CfgSet("Settings", "claudeEndpoint", gShell.setClaudeUrl.Value)
        CfgSet("Settings", "openaiKey", gShell.setOpenaiKey.Value)
        CfgSet("Settings", "openaiModel", gShell.setOpenaiModel.Value)
        CfgSet("Settings", "openaiEndpoint", gShell.setOpenaiUrl.Value)
        CfgSet("Settings", "provider", gShell.setProvider.Text)

        CfgSet("External", "popupHub", gShell.setPopupHub.Value)
        CfgSet("External", "startupLauncher", gShell.setStartup.Value)

        CfgSet("StartupPanels", "clipboard", gShell.startClipboard.Value ? "1" : "0")
        CfgSet("StartupPanels", "prompts", gShell.startPrompts.Value ? "1" : "0")
        CfgSet("StartupPanels", "links", gShell.startLinks.Value ? "1" : "0")
        CfgSet("StartupPanels", "calendar", gShell.startCalendar.Value ? "1" : "0")

        gAlwaysOnTop := gShell.chkAOT.Value ? true : false
        gRememberPos := gShell.chkRemember.Value ? true : false
        newBridge := gShell.chkClipBridge.Value ? true : false
        CfgSet("Utilities", "alwaysOnTop", gAlwaysOnTop ? "1" : "0")
        CfgSet("Utilities", "rememberPos", gRememberPos ? "1" : "0")
        CfgSet("Utilities", "clipboardBridge", newBridge ? "1" : "0")

        if (newBridge != gClipBridgeEnabled) {
            gClipBridgeEnabled := newBridge
            OnClipboardChange(Clip_OnChange, newBridge ? 1 : 0)
        }
        try WinSetAlwaysOnTop(gAlwaysOnTop ? 1 : 0, "ahk_id " gShell.gui.Hwnd)
        Chat_ProviderChanged()
        Settings_Status("Settings saved " FormatTime(, "HH:mm:ss"))
    } catch as e {
        Settings_Status("Save failed: " e.Message)
    }
}

ReloadConfig(*) {
    LoadItems()
    ReRegister()
    LoadPrompts()
    LoadSysPrompts()
    LoadSettings()
    Shortcuts_Refresh()
    Prompts_Refresh()
    Chat_RefreshSysDDL()
    Settings_Status("Config reloaded")
}

TestAIConnection(*) {
    global gShell
    Settings_Status("Testing " gShell.setProvider.Text " ...")
    result := AI_Chat("Reply with exactly: connection ok", "", "", gShell.setProvider.Text)
    Settings_Status(result["ok"] ? "AI OK -> " result["text"] : "AI FAILED -> " result["error"])
}

Settings_Status(msg) {
    global gShell
    try {
        gShell.setStatus.Value := FormatTime(, "HH:mm:ss") "  " msg "`r`n" gShell.setStatus.Value
    }
}

; ============================================================
;  STATUS HELPERS
; ============================================================

ServerStatusText() {
    raw := Http_Get("/api/status", 4)
    if (raw = "")
        return "Server: offline"
    try {
        data := JSON_Parse(raw)
        return "Server: ok | clips " JSON_Num(data, "clips", 0)
             . " | slots " JSON_Num(data, "slots_filled", 0)
             . " | " JSON_Str(data, "server_time")
    } catch {
        return "Server: unreadable response"
    }
}
