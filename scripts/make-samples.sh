#!/usr/bin/env bash
# Generates one small sample per supported format into samples/.
# Needs: textutil, cupsfilter (built in), uv (xlsx/pptx), LibreOffice (legacy .doc/.xls/.ppt, optional).
set -euo pipefail
cd "$(dirname "$0")/../samples"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > sample.md <<'MD'
# Lightview sample

A paragraph with *italic*, **bold**, `inline code`, ~~strikethrough~~ and a [link](https://example.com).
A hard break follows  
on the same paragraph.

## Lists

- First item
- Second item
  - Nested item
- Third item

1. One
2. Two

> A block quote with **bold** text.

```swift
let greeting = "Merhaba, dünya"
print(greeting)
```

| Format | Viewer | Notes |
|--------|--------|-------|
| PDF | PDFKit | search, thumbnails |
| DOCX | Quick Look | system renderer |

---

Türkçe karakterler: ğüşıöç ĞÜŞİÖÇ
MD

printf 'Plain text sample.\nTürkçe: ğüşıöç\n\tTabbed line.\n' > sample.txt
printf '{"name": "Lightview", "formats": ["pdf", "docx", "md"], "nested": {"ok": true, "n": 3}}\n' > sample.json
printf 'import AppKit\n\n/// Sample source file.\nstruct Greeter {\n    func greet() -> String { "Merhaba" }\n}\n' > sample.swift
printf 'name,city,score\nAyşe,İstanbul,92\nMehmet,Ankara,85\nZeynep,İzmir,78\n' > sample.csv

cat > "$TMP"/lightview-sample.html <<'HTML'
<html><head><meta charset="utf-8"></head><body><h1>Lightview sample document</h1>
<p>This is a <b>bold</b> and <i>italic</i> paragraph. Türkçe: ğüşıöç.</p>
<ul><li>Item one</li><li>Item two</li></ul>
<table border="1"><tr><th>Name</th><th>Score</th></tr><tr><td>Ayşe</td><td>92</td></tr></table>
</body></html>
HTML
textutil -convert rtf  "$TMP"/lightview-sample.html -output sample.rtf
textutil -convert docx "$TMP"/lightview-sample.html -output sample.docx
textutil -convert doc  "$TMP"/lightview-sample.html -output sample.doc

# Multi-page PDF so thumbnails, page subtitle and search have something to do.
python3 - <<'PY' > "$TMP"/lightview-sample-pdf.txt
for page in range(1, 6):
    print(f"Lightview PDF sample - page {page}\n")
    for line in range(1, 50):
        word = "needle" if line == 25 else "line"
        print(f"Page {page}, {word} {line}: the quick brown fox jumps over the lazy dog.")
    print("\f", end="")
PY
cupsfilter -i text/plain "$TMP"/lightview-sample-pdf.txt > sample.pdf 2>/dev/null

uv run --quiet --with openpyxl --with python-pptx python - <<'PY'
from openpyxl import Workbook
from pptx import Presentation
from pptx.util import Inches, Pt

wb = Workbook()
ws = wb.active
ws.title = "Scores"
ws.append(["Name", "City", "Score"])
for row in [("Ayşe", "İstanbul", 92), ("Mehmet", "Ankara", 85), ("Zeynep", "İzmir", 78)]:
    ws.append(row)
ws["D1"] = "Average"
ws["D2"] = "=AVERAGE(C2:C4)"
wb.create_sheet("Second sheet")["A1"] = "Hello from sheet 2"
wb.save("sample.xlsx")

prs = Presentation()
s = prs.slides.add_slide(prs.slide_layouts[0])
s.shapes.title.text = "Lightview sample deck"
s.placeholders[1].text = "Slide 1 of 2"
s = prs.slides.add_slide(prs.slide_layouts[1])
s.shapes.title.text = "Second slide"
body = s.placeholders[1].text_frame
body.text = "Rendered by Quick Look"
body.add_paragraph().text = "Türkçe: ğüşıöç"
prs.save("sample.pptx")
PY

SOFFICE=/Applications/LibreOffice.app/Contents/MacOS/soffice
if [ -x "$SOFFICE" ]; then
  "$SOFFICE" --headless --convert-to xls sample.xlsx >/dev/null 2>&1
  "$SOFFICE" --headless --convert-to ppt sample.pptx >/dev/null 2>&1
else
  echo "LibreOffice not found: skipping sample.xls and sample.ppt" >&2
fi

ls -la
