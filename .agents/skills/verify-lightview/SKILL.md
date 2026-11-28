---
name: verify-lightview
description: Verify visible documents and last-window quit in the signed Lightview macOS app.
---

## Launch

From the repository root, run:

```sh
.agents/skills/verify-lightview/scripts/verify-launch.sh build
```

The script builds a copy of the app with a screenshot probe under `build/verification/probe`. The copy keeps the release entitlements and has its own bundle ID. It opens in the background and does not use the installed app.

## Doctor

```sh
codesign --verify --strict build/verification/probe/build/Lightview.app
```

If the build is stale, rebuild before opening files. Run one check at a time in a logged-in macOS desktop session.

## Drive

Read the [feature index](features/README.md) and run the command for the feature. For Word, start with:

```sh
.agents/skills/verify-lightview/scripts/verify-launch.sh open samples/sample.docx 'Lightview sample document'
```

To open the file through the launch Open panel instead, the way a user picks it after starting the app:

```sh
.agents/skills/verify-lightview/scripts/verify-launch.sh panel samples/sample.xlsx 'City'
```

Use a phrase from the visible first page or sheet. The probe reads the window pixels and waits up to 25 seconds for the phrase.

## Evidence

Each check saves its trace and a screenshot under `build/verification/`. A successful run finds the phrase, closes the last document, waits for the process to exit, and checks the file's SHA-256 again. Inspect the screenshot if text recognition disagrees with the screen.

Window and content times start inside the process. Use `make measure` for process memory and Finder-style launch timing. Development build, launch, and content timing are separate measurements.

## Cleanup

The script closes its own document after it finds content. A timed-out probe exits and saves its last screenshot. Keep `build/verification/` if someone needs to inspect the run. The next probe starts without restoring the previous probe's windows.
