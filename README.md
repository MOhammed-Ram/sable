# Sable

A fast, native macOS code and text editor built with Swift, AppKit, and SwiftUI.

## Download

Grab the ready-to-use macOS Apple Silicon (`arm64`) `.dmg` or `.zip` from the [Latest Release](https://github.com/MOhammed-Ram/sable/releases/latest):

- Open `Sable-v1.0.0-macOS-arm64.dmg` and drag **Sable.app** into **Applications** (or unzip `Sable-v1.0.0-macOS-arm64.zip`).
- *Note for first launch on another Mac (not Apple-notarized):* run `xattr -cr /Applications/Sable.app` once, or build locally from source below.

## Features

- **Native macOS Performance**: Custom AppKit `NSTextView` engine with CoreGraphics line-number gutter, syntax-colored interactive minimap, indent guides, invisible whitespace rendering, and a Large File fast path (`≥ 1.5 MB`).
- **Multi-Cursor Editing**: Quick Add Next (`⌘D`), Select All Occurrences (`⌃⌘G`), `⌥`-click / `⌘`-click cursors, vertical cursors (`⌃⇧↑` / `⌃⇧↓`), split selection into lines (`⇧⌘L`), multi-line paste, duplicate line (`⇧⌘D`), toggle comment (`⌘/`), move lines (`⌃⌘↑` / `⌃⌘↓`), and join lines (`⌘J`).
- **Goto Anything (`⌘P`) & Command Palette (`⇧⌘P`)**: Fuzzy file jump, `:line` jump (`⌃G`), `@symbol` jump (`⌘R`), and searchable commands, themes, layouts, Git actions, and syntax modes.
- **Integrated Terminal (`⌃\``) & Script Runner (`⌘B`)**: Real interactive POSIX PTY shell drawer (`zsh`) with ANSI color support, multi-tabs, and one-key script execution (`⌘B`) for Python, Node/JS/TS, Swift, Shell, Go, Rust, Ruby, and C/C++.
- **Find, Replace & Workspace Search**: In-file Find (`⌘F`) / Replace (`⌥⌘F`) and Project Search (`⇧⌘F`) with regex, case-sensitive, whole-word, and path filters.
- **Git Awareness**: Branch switcher and creator in the status bar & Command Palette, `fetch`/`pull`, sidebar status badges (`M`/`A`/`U`), and added/modified/deleted gutter diff bars.
- **Daily-Driver Tools**: Hot Exit session restore (preserves unsaved scratchpads across quits), live external file watching & auto-reload, Follow Tail (`tail -f`), side-by-side Diff Viewer, live Markdown preview (`⇧⌘V`), non-destructive code folding (`⌥⌘[` / `⌥⌘]`), gutter bookmarks (`⌘F2` / `F2`), autocomplete + custom `snippets.json`, Zen mode (`⌃⇧⌘F`), multi-window support (`⇧⌘N`), and text/data transforms (JSON format/minify, sort/dedupe, case transforms, Base64, URL encode/decode, UUID, ISO timestamp, `LF`/`CRLF`).
- **Themes**: Native macOS Dark (translucent vibrancy sidebar, default), Native macOS Light, Mariana, and Monokai.

## Build & Install

Requires macOS 14+ and Xcode / Swift 6+.

```bash
# Run unit tests
swift test

# Build release Sable.app bundle (auto-signs if an Apple signing cert is in Keychain)
./scripts/build-app.sh release

# Install the `sable` CLI launcher
./scripts/install-cli.sh

# Launch
open build/Sable.app
```

## CLI Usage

```bash
sable .                 # Open current folder
sable notes.txt:42      # Open file at line 42
pbpaste | sable         # Pipe clipboard/stdin into a new scratchpad tab
```
