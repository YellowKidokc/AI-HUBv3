; ============================================================
;  AI-HUB v3 - modules/hotkey_menu.ahk
;  Ctrl+Alt+Z quick-action prompt menu.
;  Select text first, fire the hotkey, pick a prompt: the AI
;  processes the selection and the result is pasted back,
;  shown in a popup, or copied - per the prompt's own flags.
;  (The ^!z hotkey itself lives in hotkeys.ahk.)
; ============================================================

HotkeyMenu_Init() {
    ; Nothing to wire up: ShowPromptMenu() is called by ^!z.
}

ShowPromptMenu(*) {
    global gSelectedText, gPrompts

    gSelectedText := GetSelectedText()
    menu := Menu()

    if (gPrompts.Length = 0) {
        menu.Add("No prompts yet - open the Prompts tab", (*) => (Hub_Show(), SetActiveTabByName("Prompts")))
    } else {
        for i, prompt in gPrompts {
            label := "/" prompt.name
            if prompt.popup
                label .= "  (popup)"
            else if !prompt.replace
                label .= "  (copy)"
            menu.Add(label, RunPromptOnSelection.Bind(i))
        }
    }

    menu.Add()
    if (Trim(gSelectedText) != "")
        menu.Add("Selection: " PromptMenu_Snippet(gSelectedText), (*) => Toast("Selection kept"))
    menu.Add("Edit prompts...", (*) => (Hub_Show(), SetActiveTabByName("Prompts")))
    menu.Add("Open prompts panel", (*) => LaunchPromptsPanel())
    menu.Show()
}

PromptMenu_Snippet(text) {
    text := StrReplace(StrReplace(Trim(text), "`r", " "), "`n", " ")
    return StrLen(text) > 40 ? SubStr(text, 1, 40) "..." : text
}
