@echo off
title Text Cleanup — Server + Hotkey
echo ============================================
echo  Text Cleanup (Ctrl+Space)
echo  Starting server + AHK hotkey...
echo ============================================
echo.

cd /d "%~dp0"

:: SET YOUR DEEPSEEK API KEY HERE
if "%DEEPSEEK_API_KEY%"=="" (`r`n    echo DEEPSEEK_API_KEY is not set. Set it in your user environment, then rerun this launcher.`r`n    exit /b 1`r`n)

:: Start AHK hotkey script
start "" "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe" "%~dp0TextCleanup.ahk"

:: Start server (stays in foreground so you see errors)
echo Starting cleanup server on port 10790...
python text_cleanup_server.py
