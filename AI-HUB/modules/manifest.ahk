; ============================================================
;  AI-HUB v3 - modules/manifest.ahk
;  Module loader. Add a module here and it is live on restart.
;
;  Module contract:
;   - expose <Name>_Init(), called once from Modules_InitAll()
;     BEFORE the GUI is built, so RegisterTab() still applies
;   - core tabs use order 10-40, modules use 70+
;   - definitions only: no top-level statements in module files
; ============================================================

Modules_InitAll() {
    if !IsSet(HUB_CORE_LOADED)
        return
    inits := [YT_Init, ConvExport_Init, WinTools_Init, HighlightChooser_Init,
              AutoClicker_Init, HotkeyMenu_Init, PinButton_Init,
              CaptureRouter_Init, GestureLauncher_Init]
    for init in inits {
        try init.Call()
        catch as e
            Hub_Log("Module init failed: " e.Message)
    }
}

#Include %A_ScriptDir%\modules\yt_transcript.ahk
#Include %A_ScriptDir%\modules\conversation_export.ahk
#Include %A_ScriptDir%\modules\window_tools.ahk
#Include %A_ScriptDir%\modules\highlight_chooser.ahk
#Include %A_ScriptDir%\modules\autoclicker.ahk
#Include %A_ScriptDir%\modules\hotkey_menu.ahk
#Include %A_ScriptDir%\modules\pin_button.ahk
#Include %A_ScriptDir%\modules\window_capture_router.ahk
#Include %A_ScriptDir%\modules\gesture_launcher.ahk
