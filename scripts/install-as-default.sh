#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_SRC="$ROOT_DIR/build/Sable.app"
APP_DST="/Applications/Sable.app"

if [[ ! -d "$APP_SRC" ]]; then
    "$ROOT_DIR/scripts/build-app.sh" release
fi

echo "Installing Sable.app to $APP_DST..."
rm -rf "$APP_DST"
cp -R "$APP_SRC" "$APP_DST"

# Register with macOS LaunchServices
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -f "$APP_DST"
fi

# Only register plain text (.txt) by default; pass extra extensions as arguments if desired (e.g. ./install-as-default.sh txt md log)
EXTENSIONS=("$@")
if [[ ${#EXTENSIONS[@]} -eq 0 ]]; then
    EXTENSIONS=("txt")
fi

SET_DEFAULT_SWIFT="$ROOT_DIR/build/set_default.swift"
cat > "$SET_DEFAULT_SWIFT" <<'SWIFT'
import AppKit
import Foundation
import UniformTypeIdentifiers

let appURL = URL(fileURLWithPath: "/Applications/Sable.app")
let exts = Array(CommandLine.arguments.dropFirst())
var types: [UTType] = []
var seen = Set<String>()

for ext in exts {
    let cleaned = ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
    if cleaned == "txt" {
        for t in [UTType.plainText, UTType.utf8PlainText] where seen.insert(t.identifier).inserted {
            types.append(t)
        }
    } else if let t = UTType(filenameExtension: cleaned), !t.identifier.hasPrefix("dyn."), seen.insert(t.identifier).inserted {
        types.append(t)
    }
}

let sem = DispatchSemaphore(value: 0)
for t in types {
    NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: t) { error in
        if let error {
            fputs("  skipped \(t.identifier): \(error.localizedDescription)\n", stderr)
        } else {
            print("  set default for \(t.identifier) -> Sable.app")
        }
        sem.signal()
    }
    sem.wait()
}
SWIFT

swift "$SET_DEFAULT_SWIFT" "${EXTENSIONS[@]}"
rm -f "$SET_DEFAULT_SWIFT"
echo "Done! Sable is installed at $APP_DST."
