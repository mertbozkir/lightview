# Document navigation and read-only sheets

Status: Reviewed draft. The installed build uses Quick Look for Office documents.

## User experience

- PDF and Word show page thumbnails on the left. PowerPoint shows a slide strip below the deck.
  Keep the current PDF default. Show the sidebar for 2 to 199 pages and load it on request for larger files.
- Show the current page or slide and let a thumbnail click jump to it. Hide either strip from View.
- Sheets show row and column headers, the workbook's sheet tabs, and a grid that follows macOS colors. Users can select and copy. The source has no edit or save action.
- Markdown keeps the Preview and Source toggle. Plain text keeps the native text editor and existing shortcuts.

## Renderer boundaries

PDFKit owns PDF paging, zoom and navigation. Reuse its existing view and on-demand thumbnail binding. All viewers use the existing zoom commands.

Quick Look embeds a preview and exposes an opaque display state. It does not expose a Word page list, a PowerPoint slide list, or an API to jump to an arbitrary page. Numbering generated from an archive cannot guarantee that it maps to the visible preview. Build the Word and PowerPoint navigation against a renderer that provides the page count, thumbnails and selection for the same rendered document. Keep the working Quick Look view until a local renderer passes fidelity and performance checks.

Start a feasibility spike with one 120-page DOCX and the State of AI Report PPTX. Compare page count, Turkish glyphs, tables and images with the reference view. Measure time to first page, download and bundle cost, largest working file, cancellation and cleanup. A renderer that requires a separate Office suite is a product decision. Leave that decision open until the spike has numbers.

## Sheets

Start with XLSX, including Google Sheets exports. Preserve Quick Look for XLS, ODS and Numbers files. XLSX remains view-only.

Open with a URL. Read workbook metadata and parse only the selected sheet on a background task.
Reuse AppKit cell views and begin with a sparse model. Measure first paint and random jumps on the
same files as Quick Look. Add progressive parsing or a temporary row index if those tests miss the
targets. Use one file snapshot per import and discard stale results when the user switches sheets.
Cancel work on close and clean up temporary data. Set limits for unpacked ZIP data, shared strings,
cell storage and copied ranges. Unknown cells display a loading state until parsed.

Keep visible sheet names, cell coordinates, strings, booleans and common date and number formats.
Use the workbook's date system and display a formula's saved result when available. Label missing
results. Keep hidden sheets, rows and columns out of the grid and clipboard. Show unsupported
formats and corrupt files clearly, with Quick Look available as a fallback. Skip recalculation,
macros, chart editing and external links.

## Implementation and proof

1. Keep format routing in LightviewCore. Keep workbook I/O out of the synchronous
   `ViewerDocument.read` path. Test a read-only model before connecting the grid.
2. Add the grid to ViewerWindowController. Check first paint, scroll, tab switching, copy, zoom, close and unchanged file hashes on the installed app.
3. Run the Office spike in a signed sandbox. Use the same render for page count, selection and
   thumbnails. Check first, middle and last pages and slides with body text that identifies each
   one. Bound thumbnail jobs and cancel them on hide or close.
4. Run repeated cold opens on the M4. A single Quick Look run on a 100,000-row workbook with two
   inline-string sheets showed cells at 4.35 s. Keep the fixture and add sparse and high-cardinality
   shared-string cases. Aim for the first rows within 2 s in the native viewer. Check rapid sheet
   switching, distant rows, copy, close during import and immediate reopen. Record memory,
   screenshots, original file hashes and cleanup.
