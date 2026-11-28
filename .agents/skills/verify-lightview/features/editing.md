# Text and Markdown editing

Edit plain text or Markdown and save it to the original file.

## Sub-features

- Read plain text and Markdown.
- Switch Markdown to source, edit and save.

## How to get to it (user POV)

Open a text file or a Markdown file. For Markdown, press Shift-Cmd-E to show the source.

## Driving it with verify-launch.sh

Preconditions: Build the signed probe and use a scratch copy of any file that will be edited.

```sh
.agents/skills/verify-lightview/scripts/verify-launch.sh open samples/sample.md 'Lightview sample'
swift test --filter EditingTests
```

In the installed app, add a line to a scratch copy, press Cmd-S, and reopen it. Compare the saved bytes with the original.

## Gotchas

The probe checks that opening and closing leave the file unchanged. The editing tests check saves in the test host. Use the installed app to verify sandboxed saving.
