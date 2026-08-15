# YouTube Transcript / Research GUI

Start with:

```bat
START-YT-Transcript-GUI.bat
```

Use the batch file instead of double-clicking `YT-Transcript.ahk`. The batch file launches the script with the installed AutoHotkey v1 Unicode 64-bit executable and avoids wrong-engine `#Warn` problems.

## How It Works

1. Run `START-YT-Transcript-GUI.bat`.
2. Open a YouTube video in Chrome, Edge, Brave, Firefox, Vivaldi, or Opera.
3. The GUI should ask what to do:
   - `Transcript`
   - `Light Research`
   - `Claims / Deep`
   - `Not This One`
4. Output goes to:

```text
C:\Users\David\yt_transcripts
```

Hotkeys:

- `Shift+F4`: detect the current browser tab now.
- `Shift+F5`: reopen the control panel.

The backend is:

```text
D:\GitHub\youtube-research-tool\youtube-research-tool.bat
```
