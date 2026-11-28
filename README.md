# Lightview

A native macOS document viewer. Double-click a PDF, Word, Excel, PowerPoint, Keynote, Markdown, RTF
or plain text file and it opens in one window, on your Mac, instead of a browser or a large office
suite.

Everything is view-only except Markdown and plain text, which open in an editor and save back in the
encoding they were read in. Swift and AppKit, no Electron and no third-party dependencies.

![NASA's Artemis II mission map open in Lightview: a landscape PDF page with the flight path around the Moon, and page thumbnails on the left](docs/screenshots/artemis-map-pdf.png)

*NASA's two page Artemis II mission map. The window opens in the page's shape, so the page fills it
without blank bands.*

## What it looks like

The window takes the document's shape: slides at their aspect ratio, a page at its width, and a
small sheet at the size of its rows and columns.

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/screenshots/state-of-ai-pptx.png" alt="State of AI Report 2025 cover slide, opened from a PowerPoint file in a window with the slide's proportions" width="400">
      <br><sub>PowerPoint: the 313 slide State of AI deck, on its cover slide</sub>
    </td>
    <td width="50%" valign="top">
      <img src="docs/screenshots/solar-system-xlsx.png" alt="Excel workbook in Lightview's grid: the eight planets with diameter, mass, distance from the Sun, year length, gravity and mean temperature, and two sheet tabs" width="400">
      <br><sub>Excel: a planets workbook in Lightview's own grid, with sheet tabs</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/screenshots/artemis-brief-docx.png" alt="Word document: an Artemis II mission brief with a crew table, flight plan and list of tests" width="400">
      <br><sub>Word: a mission brief, rendered by Quick Look</sub>
    </td>
    <td width="50%" valign="top">
      <img src="docs/screenshots/field-notes-md.png" alt="Markdown observing notes rendered with headings, a list, a table and a code block, in Dark Mode" width="400">
      <br><sub>Markdown: observing notes, rendered, with Edit Source in the toolbar</sub>
    </td>
  </tr>
</table>

Two of the documents come from other projects. Their licenses cover the documents, not Lightview,
which is MIT.

- State of AI Report 2025 by Nathan Benaich and Air Street Capital, <https://www.stateof.ai/2025>,
  CC BY 4.0. The PowerPoint screenshot.
- NASA Artemis II Mission Map, NASA,
  <https://www.nasa.gov/wp-content/uploads/2025/09/artemis-ii-map-508.pdf>.

The planets workbook, the mission brief and the observing notes were written for this README. The
planet figures come from NASA's planetary fact sheet,
<https://nssdc.gsfc.nasa.gov/planetary/factsheet/>.

## Formats

| Format | Renderer | What you get |
|---|---|---|
| PDF | PDFKit | Page thumbnails, search (Cmd-F, Cmd-G), zoom, page count, print, password prompt |
| XLSX, XLSM, CSV, TSV | Lightview's grid | Row numbers, column letters, sheet tabs, number and date formats, bold, text that spills into empty cells, copy rows, zoom. Formulas show their saved values. |
| DOCX, DOC, XLS, PPTX, PPT, Keynote, Pages, Numbers, ODF | Quick Look, on the Mac itself | Scrolling, sheet tabs and slide navigation as Quick Look provides |
| Markdown | Foundation's CommonMark/GFM parser into native text | Headings, lists, tables, code, quotes, links, find, Edit Source to change and save |
| RTF, RTFD | AppKit | Find, print, Dark Mode color mapping |
| TXT, JSON, YAML, XML, logs, source code | NSTextView (TextKit 2) | Edit, undo, save, find, zoom, print |

Google Docs exports (`.docx`) open through Quick Look and Sheets exports (`.xlsx`) in the grid. The `.gdoc` and `.gsheet`
files in a Drive folder are only links, and the Google Drive app already opens them in the browser,
so Lightview leaves them alone.

## Install

Needs macOS 14 or later and Xcode, or the Swift 6 toolchain. The build is universal, for Apple
silicon and Intel.

```sh
make install    # builds build/Lightview.app and copies it to ~/Applications
make test       # unit tests and offscreen render smoke tests
```

The app is ad-hoc signed. If macOS refuses a build made on another Mac, right-click it in Finder and
choose Open once.

## Use

- Open files with Cmd-O or from Finder. Every document is a tab of one window, and the app quits
  when the last tab closes.
- Cmd-F finds text and Cmd-G goes to the next match. Cmd-P prints, Cmd-+, Cmd-= and Cmd-- zoom,
  Cmd-0 is actual size and Cmd-9 fits the page. Zoom works on PDF, spreadsheets, Office previews,
  Markdown and text. Print is available for PDF, RTF, Markdown and text, not spreadsheets or Quick
  Look files.
- Spreadsheets show their first rows while the rest of the sheet loads. Cmd-C copies the selected
  rows as tab-separated text. A workbook Lightview can't read opens in Quick Look instead.
- A PDF of 200 pages or more opens with the thumbnail sidebar closed. View > Show Sidebar (Ctrl-Cmd-S)
  opens it, and thumbnails render as you scroll.
- Markdown opens rendered. Shift-Cmd-E or the toolbar switches to the source, and Cmd-S saves it.
- Plain text is editable directly. Cmd-S saves, Cmd-Z undoes, and closing an edited tab asks first.
- Text and Markdown keep the encoding they were read in (UTF-8, UTF-16, Turkish cp1254 and the
  others macOS detects). A new character the encoding cannot hold is saved as UTF-8.

## Make it the default viewer

For one file: Finder, Get Info, Open with, pick Lightview, Change All.

For every format at once, with [duti](https://github.com/moretension/duti)
(`brew install duti`):

```sh
for uti in com.adobe.pdf \
  org.openxmlformats.wordprocessingml.document com.microsoft.word.doc \
  org.openxmlformats.spreadsheetml.sheet com.microsoft.excel.xls public.comma-separated-values-text \
  org.openxmlformats.presentationml.presentation com.microsoft.powerpoint.ppt com.apple.iwork.keynote.key \
  net.daringfireball.markdown public.rtf public.plain-text public.json
do
  duti -s com.mert.lightview "$uti" all
done
```

Point the same loop at another bundle ID, such as `com.apple.Preview`, to undo it.

## Sandbox and network

Lightview runs in the App Sandbox and can read and write only the files you open. Office documents
are rendered by Quick Look on the Mac, not by an online service.

The app declares the outbound network client entitlement because the WebKit processes behind Quick
Look would not start without it and DOCX files hung. PPTX opened without it in the baseline build.
Lightview makes no network calls and has no web views of its own.

## Measurements

`scripts/measure.swift` opens one file the way Finder does, without activating the app, and reports:

- Window time, from the open request to the first on-screen document window owned by the new
  process.
- Memory, the `phys_footprint` after 3 seconds, the number Activity Monitor shows as Memory.
- Idle CPU, averaged over 5 seconds starting 10 seconds after the window appears.

Window time is the median of 5 launches. Memory and CPU come from the last launch once it settles. A
cold launch means the app was not running. Keep the file in the disk cache for comparable numbers.
Lightview has to be installed first, at `~/Applications` unless you set `INSTALL_DIR`.

```sh
make install
make measure FILE=samples/sample.pdf
```

`make measure` stops at the window, before Quick Look has drawn the content, so its times do not
compare with the ones below. These were taken from process start to visible content, with a signed
verification copy on an M4 Mac running macOS 15.7.3.

| File | Result |
|---|---|
| 21 MiB DOCX | 601 ms to visible content, median of 3 |
| 21 MiB PPTX | 537 ms to visible content, median of 3 |
| XLSX, 50,000 rows × 10 columns (41 MiB of sheet XML) | first rows in 48 ms, whole sheet in 1.8 s (reader only, release build) |
| CSV, 200,000 rows | whole file in 0.3 s (reader only, release build) |
| XLSX with 100,000 rows, before the grid (Quick Look) | 4.35 s to visible content, one run |
| PPTX with 313 slides, 133 MiB | 3.64 s on one launch, 10.77 s on the next |
| 600 page PDF | 74 MB memory in the main app process |
| 41 MiB text log | 105 MB memory in the main app process |

Quick Look renders Office files in system helper processes shared with Finder, so their memory and
CPU are not in Lightview's numbers.

## Known limits

- Office fidelity is whatever Quick Look gives: no formula view, no slide notes, no search inside
  Office files.
- The spreadsheet grid shows values, not formulas, and leaves out fills, borders, merged cells,
  charts and images. XLS, ODS and Numbers files still open in Quick Look.
- The Word thumbnail strip on the left and the PowerPoint strip at the bottom are designed, not
  built. Office files show the layout Quick Look gives them.
- Markdown images show as alt text only.
- Drag and drop is not implemented. Files open with Cmd-O or from Finder.
- Open files are not reloaded when they change on disk.
- Saving is explicit. There is no autosave and no version history.
- Keynote, Pages and Numbers are declared but untested. On a Mac without Keynote, macOS may not map
  `.key` to the Keynote type, and Lightview does not appear in Open with for it.
- Large files open, but the numbers above are a few runs on one Mac, not a guarantee for every
  file.

## Layout

```text
Sources/LightviewCore/   format detection, text decoding, Markdown, ZIP, XLSX and CSV readers (unit tested)
Sources/Lightview/       AppKit app: menu, document, window, PDF, text, sheet and Quick Look viewers
Tests/                   unit tests and offscreen render smoke tests (PNG output in build/snapshots)
scripts/                 sample generator, icon generator, launch and memory benchmark
samples/                 one small file per format
docs/screenshots/        the screenshots above
```

`make samples` regenerates the sample files.

## License

MIT. See [LICENSE](LICENSE).
