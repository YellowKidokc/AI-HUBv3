# AI-HUB tab order

The files in `active/` are lightweight tab markers. AI-HUB discovers them at
startup, reads the leading number, and displays the corresponding registered
tabs in that order.

For example:

```text
01_shortcuts.tab
02_tts.tab
03_clipboard.tab
```

- **Reorder a tab:** rename its numeric prefix, then restart AI-HUB.
- **Hide a tab:** move its marker from `active/` to `inactive/`.
- **Restore a tab:** move its marker back to `active/`. The retained prefix puts
  it back in its previous position.

Marker names after the prefix are matched case-insensitively to the name passed
to `RegisterTab()`. Spaces and punctuation normalize to underscores, so
`05_research_links.tab` matches `Research Links`.

The AHK implementation for a tab can remain in `modules/` (or in the core for
built-in tabs). Loading the implementation makes the tab *available*; the
marker controls whether it is *active* and where it appears.
