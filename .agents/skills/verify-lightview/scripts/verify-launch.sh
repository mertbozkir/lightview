#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/../../../.." && pwd)
out="$repo/build/verification"
probe="$out/probe"
app="$probe/build/Lightview.app"

case "${1:-}" in
    build)
        mkdir -p "$probe"
        rsync -a "$repo/Sources" "$repo/Resources" "$repo/Tests" "$repo/Package.swift" "$repo/Makefile" "$probe/"
        cp "$repo/.agents/skills/verify-lightview/scripts/RenderProbe.swift" "$probe/Sources/Lightview/"
        sed -i '' '/^app.run()/i\
let renderProbe = RenderProbe(expected: UserDefaults.standard.string(forKey: "LightviewVerifyExpected") ?? "", filename: UserDefaults.standard.string(forKey: "LightviewVerifyFilename") ?? "")\
renderProbe.begin()\
' "$probe/Sources/Lightview/main.swift"
        make -C "$probe" build ARCHS="--arch $(uname -m)"
        /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier com.mert.lightview.verification' "$app/Contents/Info.plist"
        codesign --force --sign - --options runtime --entitlements "$probe/Resources/Lightview.entitlements" "$app"
        codesign --verify --strict "$app"
        ;;
    open)
        if [[ $# != 3 || ! -f "$2" || -z "$3" ]]; then
            printf 'Usage: %s open <file> <visible text>\n' "$0" >&2
            exit 2
        fi
        file="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
        label="$(basename "$file")"
        log=$(mktemp "$out/$label.log.XXXXXX")
        before=$(shasum -a 256 "$file")
        printf 'Opening %s, looking for "%s"\n' "$label" "$3"
        /usr/bin/open -g -n -F -W -a "$app" --stderr "$log" "$file" --args \
            -LightviewVerifyExpected "$3" -LightviewVerifyFilename "$label" \
            -LightviewVerifyGallery "${LIGHTVIEW_VERIFY_GALLERY:-NO}" \
            -LightviewVerifyPDFPage "${LIGHTVIEW_VERIFY_PDF_PAGE:-0}" \
            -LightviewVerifySheet "${LIGHTVIEW_VERIFY_SHEET:-0}" \
            -LightviewVerifyContentSize "${LIGHTVIEW_VERIFY_CONTENT_SIZE:-}" \
            ${LIGHTVIEW_VERIFY_LOCALE:+-AppleLocale "$LIGHTVIEW_VERIFY_LOCALE"}
        cat "$log"
        screenshot=$(sed -n 's/^screenshot=//p' "$log")
        if [[ -n "$screenshot" && -f "$screenshot" ]]; then
            mv "$screenshot" "$log.png"
        fi
        grep -q '^closing_last_window$' "$log"
        if grep -q '^FAIL:' "$log"; then exit 1; fi
        pid=$(sed -n 's/^pid=//p' "$log")
        if kill -0 "$pid" 2>/dev/null; then
            printf 'FAIL: Lightview PID %s is still running\n' "$pid" >&2
            exit 1
        fi
        [[ -s "$log.png" ]]
        [[ "$before" == "$(shasum -a 256 "$file")" ]]
        printf 'Closed PID %s. File hash unchanged. Evidence: %s\n' "$pid" "$log.png"
        ;;
    panel)
        # Launch with no file, so the app shows its Open panel, then choose the file there.
        if [[ $# != 3 || ! -f "$2" || -z "$3" ]]; then
            printf 'Usage: %s panel <file> <visible text>\n' "$0" >&2
            exit 2
        fi
        label="$(basename "$2")"
        # The sandbox only lets the probe read files the user chose; its own container stands in.
        container="$HOME/Library/Containers/com.mert.lightview.verification/Data/tmp"
        mkdir -p "$container"
        cp "$2" "$container/$label"
        log=$(mktemp "$out/panel-$label.log.XXXXXX")
        printf 'Launching with no file, choosing %s in the Open panel, looking for "%s"\n' "$label" "$3"
        /usr/bin/open -g -n -F -W -a "$app" --stderr "$log" --args \
            -LightviewVerifyExpected "$3" -LightviewVerifyFilename "$label" \
            -LightviewVerifyPanelFile "$container/$label"
        cat "$log"
        screenshot=$(sed -n 's/^screenshot=//p' "$log")
        if [[ -n "$screenshot" && -f "$screenshot" ]]; then
            mv "$screenshot" "$log.png"
        fi
        grep -q '^panel_shown$' "$log"
        grep -q '^closing_last_window$' "$log"
        if grep -q '^FAIL:' "$log"; then exit 1; fi
        [[ -s "$log.png" ]]
        rm -f "$container/$label"
        printf 'Opened from the Open panel. Evidence: %s\n' "$log.png"
        ;;
    *)
        printf 'Usage: %s build | open <file> <visible text> | panel <file> <visible text>\n' "$0" >&2
        exit 2
        ;;
esac
