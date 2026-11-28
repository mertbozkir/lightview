# Lightview

A small, native document viewer for macOS. One app for PDF, Word, Excel, PowerPoint, Keynote,
Markdown, RTF and plain text, so double-clicking a file stops launching a browser or a large office
suite. Plain text and Markdown can also be edited.

- Swift + AppKit. No Electron, no web runtime, no third-party dependencies.
- Sandboxed; it can only touch files you open. Office, PDF and RTF files are view-only. Text and
  Markdown save back in the encoding they were read in (UTF-8, UTF-16, Windows Turkish cp1254…).
- Every document opens as a tab of one window. The app quits when the last tab closes.
- 430 KB universal (Apple silicon + Intel) app bundle.

## Formats

| Format | Renderer | Features |
|---|---|---|
| PDF | PDFKit | Page thumbnails, search (Cmd-F, Cmd-G), zoom, page counter, print, password prompt |
| DOCX, DOC, XLSX, XLS, CSV, TSV, PPTX, PPT, Keynote, Pages, Numbers, ODF | Quick Look (the system renderer Finder uses) | Scrolling, sheet tabs and slide navigation as Quick Look provides |
| Markdown | Foundation's CommonMark/GFM parser into native text | Headings, lists, tables, code, quotes, links, find; Edit Source (Shift-Cmd-E or the toolbar) to edit and save the Markdown |
| RTF, RTFD | AppKit | Find, print, Dark Mode color mapping |
| TXT, JSON, YAML, XML, logs, source code | NSTextView (TextKit 2, lazy layout) | Edit, undo, save (Cmd-S), find, zoom, print; UTF-8/UTF-16 and Turkish cp1254 fallback |

Google Docs and Sheets exports (`.docx`, `.xlsx`) open through the same Quick Look path. The
`.gdoc` / `.gsheet` files in a Google Drive folder are only links; the Google Drive app already
opens them in the browser, so Lightview leaves them alone.

## Install

Requires macOS 14 or later and Xcode (or the Swift 6 toolchain).

```sh
make install          # builds build/Lightview.app and copies it to ~/Applications
make test             # unit tests + offscreen render smoke tests
```

The app is ad-hoc signed. If macOS refuses to open it after you download a build made on another
Mac, right-click it in Finder and choose Open once.

## Make Lightview the default viewer

One file: Finder, Get Info, "Open with", pick Lightview, "Change All…".

All formats at once, with [duti](https://github.com/moretension/duti) (`brew install duti`):

```sh
for uti in com.adobe.pdf \
  org.openxmlformats.wordprocessingml.document com.microsoft.word.doc \
  org.openxmlformats.spreadsheetml.sheet com.microsoft.excel.xls public.comma-separated-values-text \
  org.openxmlformats.presentationml.presentation com.microsoft.powerpoint.ppt com.apple.iwork.keynote.key \
  net.daringfireball.markdown public.rtf public.plain-text public.json; do
  duti -s com.mert.lightview "$uti" all
done
```

To undo, run the same loop with `com.apple.Preview` (PDF) or the app you want back.

## Measurements

`scripts/measure.swift` opens a file in an app the way Finder does, without activating it, and
records the time until the document window is on screen, the memory footprint after 3 s
(`footprint`, the number Activity Monitor shows as Memory) and the average CPU over 5 s once the
app has been open for 10 s. Each row is the median of 3-5 cold launches (app not running; file in
the disk cache). Measured on 28 Nov 2026, MacBook (Apple silicon), macOS 15.7.3.

```sh
make measure FILE=samples/sample.pdf
```

| File | App | Open (median) | Memory footprint | Idle CPU |
|---|---|---|---|---|
| sample.pdf (5 pages) | Lightview | 340 ms | 72 MB | 0.1 % |
| sample.pdf (5 pages) | Preview | 461 ms | 93 MB | 0.1 % |
| big.pdf (600 pages) | Lightview | 332-363 ms | 75 MB | 0.3 % |
| big.pdf (600 pages) | Preview | 544-575 ms | 103-104 MB | 0.7 % |
| sample.md | Lightview | 296-313 ms | 44-46 MB | 0.4 % |
| sample.txt / .json | Lightview | 262-270 ms | 19 MB | 0.4-0.6 % |
| huge.log (41 MB) | Lightview | 345 ms | 105 MB | 0.4 % |
| sample.rtf | Lightview | 297 ms | 27 MB | 0.4 % |
| sample.docx / .doc | Lightview | 245-260 ms | 20-21 MB | 0.4-0.5 % |
| sample.xlsx / .xls / .csv | Lightview | 236-257 ms | 20-21 MB | 0.4-0.5 % |
| sample.pptx / .ppt | Lightview | 281-312 ms | 73-74 MB | 0.5 % |

Notes:

- `ps` RSS is higher than footprint because it counts shared system frameworks; footprint is the
  memory the app itself costs.
- Idle CPU around 0.4 % is the noise floor of 1-second `top` samples (Preview reads the same).
  On a 600-page PDF, CPU stays busy for about 5 s after opening while PDFKit draws thumbnails.
- Quick Look renders Office files in system processes shared with Finder, so their cost is not in
  Lightview's number. For Quick Look formats the window appears before the content finishes
  rendering.
- Preview does not open Office files, so there is no Preview row for them.

## Known limits (v1)

- Saving is explicit (Cmd-S); there is no autosave or version history. Closing an edited tab asks
  whether to save.
- Office fidelity is whatever the system Quick Look renderer gives: no formulas view, no slide
  notes, no search inside Office files.
- Markdown images are not shown (alt text only); thematic breaks render as a short rule.
- Files are not reloaded when they change on disk.
- Keynote, Pages and Numbers support is declared but not tested. On a Mac without Keynote, macOS
  does not map `.key` to the Keynote type, so Lightview does not appear in "Open with" for it.
- No app icon yet.

## Layout

```
Sources/LightviewCore/   format detection, text decoding, Markdown rendering, loading (unit tested)
Sources/Lightview/       AppKit app: menu, document, window, PDF/text/Quick Look viewers
Tests/                   unit tests and offscreen render smoke tests (PNG output in build/snapshots)
scripts/                 sample generator and launch/memory benchmark
samples/                 one small file per format
```

## License

MIT. See [LICENSE](LICENSE).
