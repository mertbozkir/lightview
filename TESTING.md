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
| sample.docx / .doc | Heading, list, table | DOCX content verified in the installed app via Cmd-O. DOC has a window smoke test. |
| sample.xlsx / .csv | Grid, two sheet tabs, Turkish text, sheet switch | auto (SheetViewTests, XLSXReaderTests, CSVReaderTests) and signed probe |
| Broken .xlsx | Falls back to Quick Look | auto (SheetViewTests) |
| Large XLSX (50,000 rows) | First rows before the sheet finishes; status shows the final row count | signed probe |
| sample.xls | Opens in Quick Look | window smoke test |
| sample.pptx / .ppt | 2 slides, navigation | PPTX opened via Cmd-O and scrolled to slide 2 in the installed app. PPT has a window smoke test. |
| Keynote / Pages / Numbers | Opens | not tested (no sample file) |
| Tabs | Opening 3 files gives one window with 3 tabs | auto (3 windows, 1 on screen) |
| Quit | Closing the last tab quits the app | verified by signed probe |
| Launch with no file | Open panel appears; choosing a file opens it; Cancel quits | choosing: verify-lightview `panel` mode (docx, xlsx, pdf, md); Cancel: manual |
| Open Recent | Lists opened files and reopens them inside the sandbox | manual |
| Print | Cmd-P on PDF, text, Markdown; disabled for spreadsheets and Quick Look files | auto for spreadsheets (SheetViewTests); others manual |
| Default app | Finder "Open with" lists Lightview for every format above | manual |

## Signed app checks

The [verification skill](.agents/skills/verify-lightview/SKILL.md) opens files through Launch Services
and checks text on screen. It saves screenshots and confirms the input hash and process exit after
closing. A Quick Look window can appear before any content. Use the render probe for content timing.

The installed app showed both sample Office files through Cmd-O. The 313-slide State of AI PPTX
kept its second slide when Lightview was hidden and reopened. Zoom in and out kept the
document visible on the Word and PowerPoint previews.

The 200-page PDF test checks that the sidebar binds thumbnails only when opened.
