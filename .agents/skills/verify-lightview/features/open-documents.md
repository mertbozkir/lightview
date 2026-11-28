# Open and close documents

Check that a real file opens with readable content and the app quits when its last document closes.

## Sub-features

- Open a local document. Preview its first page, sheet, or slide.
- Close the last document without changing the original file.

## How to get to it (user POV)

Open a file in Finder with Lightview, select File > Open, or reopen a file in File > Open Recent.

## Driving it with verify-launch.sh

Preconditions: Build the signed probe and use the checked-in samples.

```sh
.agents/skills/verify-lightview/scripts/verify-launch.sh open samples/sample.docx 'Lightview sample document'
.agents/skills/verify-lightview/scripts/verify-launch.sh open samples/sample.pptx 'Lightview sample deck'
.agents/skills/verify-lightview/scripts/verify-launch.sh open samples/sample.xlsx 'Zeynep'
.agents/skills/verify-lightview/scripts/verify-launch.sh open samples/sample.csv 'Zeynep'
```

## Gotchas

XLSX, XLSM, CSV and TSV open in Lightview's own grid, everything else from Office in Quick Look. The grid streams rows; the status at the top right reads "Loading…" until the sheet is complete. Text recognition can miss small status text, so pick a phrase from a cell. Wait for content before calling the preview ready. The commands above send the same open event as Finder. Use the actual menu to check Open and Open Recent.
