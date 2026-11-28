# Manual test notes

Open each sample with `open -a ~/Applications/Lightview.app samples/<file>` (or double-click after
making Lightview the default). Status is from 28 Nov 2026.

Legend: auto = covered by `make test` or `scripts/measure.swift`; manual = needs a person.

| File | Check | Status |
|---|---|---|
| sample.pdf | 5 pages, thumbnails sidebar, "Page n of 5" subtitle | auto (render test, window opens); thumbnails/subtitle manual |
| sample.pdf | Cmd-F, type `needle`, Return: jumps to page 1, Cmd-G to page 2, Shift-Cmd-G back | auto (PDFSearchTests); keyboard path manual |
| sample.pdf | Zoom in/out (toolbar, Cmd +/-), Cmd-0 actual size, Cmd-9 fit | manual |
| sample.md | Headings, lists with nesting, table with borders, code block, quote, link, Turkish text | auto (snapshot `build/snapshots/sample.md.png`) |
| sample.md | Link click opens browser | manual |
| sample.txt / .json / .swift | Monospaced, Turkish text correct, Cmd-F find bar | auto (snapshot); find manual |
| sample.txt | Type, Cmd-S, reopen: edit is on disk; Cmd-Z undoes; closing unsaved asks to save | auto (EditingTests, unsandboxed); sandboxed save in the installed app manual |
| sample.md | Edit Source (Shift-Cmd-E / toolbar), edit, Show Preview shows the change, Cmd-S saves the source | auto (EditingTests); toolbar click manual |
| cp1254 / UTF-16 text | Unchanged text saves back byte-identical; new emoji falls back to UTF-8 | auto (TextEncodingRoundTripTests) |
| sample.rtf | Formatting, table, readable in Dark Mode | auto (snapshot) |
| sample.docx / .doc | Heading, list, table | auto (Quick Look thumbnail + window opens); in-app view manual |
| sample.xlsx / .xls | Two sheets, sheet tabs, Turkish text | auto (Quick Look thumbnail); sheet switching manual |
| sample.csv | Grid view | auto (Quick Look thumbnail) |
| sample.pptx / .ppt | 2 slides, navigation | auto (Quick Look thumbnail); slide navigation manual |
| Keynote / Pages / Numbers | Opens | not tested (no sample file) |
| Tabs | Opening 3 files gives one window with 3 tabs | auto (3 windows, 1 on screen) |
| Quit | Closing the last tab quits the app | manual |
| Launch with no file | Open panel appears; Cancel quits | manual |
| Open Recent | Lists opened files and reopens them inside the sandbox | manual |
| Print | Cmd-P on PDF, text, Markdown; disabled for Quick Look files | manual |
| Default app | Finder "Open with" lists Lightview for every format above | manual |
