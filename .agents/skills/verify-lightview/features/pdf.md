# PDF search and sidebar

Read, search and navigate a PDF. The sidebar opens on request for a document with 200 pages or more.

## Sub-features

- Show page content and the page count.
- Open the sidebar and go to a page.
- Search and jump between matches.

## How to get to it (user POV)

Open a PDF. Choose View > Show Sidebar, or press Cmd-F and enter a search term.

## Driving it with verify-launch.sh

Preconditions: Build the signed probe.

```sh
.agents/skills/verify-lightview/scripts/verify-launch.sh open samples/sample.pdf 'Lightview PDF sample'
swift test --filter PDFSearchTests
```

For the menu check, open a PDF of at least 200 pages in the installed app. Confirm the sidebar starts closed. Open the sidebar and select a later page. Capture the page content and count.

## Gotchas

The PDF search test drives the controller. To check the shortcuts and thumbnail clicks, use the installed app.
