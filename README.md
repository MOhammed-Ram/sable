<div align="center">
  <img src="docs/assets/icon.png" alt="Sable macOS code editor icon" width="92" height="92" />
  <h1>Sable</h1>
  <p><strong>A fast, native macOS code and text editor built with Swift, AppKit, and SwiftUI.</strong></p>
  <p>Sublime-grade multi-cursor editing, Goto Anything, built-in PTY terminal, and Hot Exit scratchpads — in a <strong>1.4 MB</strong> native Apple Silicon binary with zero Electron overhead.</p>

  <p>
    <a href="https://github.com/MOhammed-Ram/sable/releases/latest">
      <img src="https://img.shields.io/github/v/release/MOhammed-Ram/sable?style=flat-square&color=0A84FF&label=Download" alt="Latest Release" />
    </a>
    <img src="https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-1D1D1F?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+ Apple Silicon" />
    <img src="https://img.shields.io/badge/Swift-6%20%C2%B7%20AppKit%20%2B%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6 AppKit SwiftUI" />
    <img src="https://img.shields.io/badge/Size-1.4%20MB%20zip-30D158?style=flat-square" alt="1.4 MB compressed" />
    <a href="LICENSE">
      <img src="https://img.shields.io/github/license/MOhammed-Ram/sable?style=flat-square&color=6E6E73" alt="MIT License" />
    </a>
  </p>

  <p>
    <a href="https://github.com/MOhammed-Ram/sable/releases/latest"><strong>Download v1.3.0 (.dmg)</strong></a>
    &nbsp;&middot;&nbsp;
    <a href="https://mohammed-ram.github.io/sable/"><strong>Website</strong></a>
    &nbsp;&middot;&nbsp;
    <a href="#features"><strong>Features</strong></a>
    &nbsp;&middot;&nbsp;
    <a href="#keyboard-shortcuts"><strong>Shortcuts</strong></a>
    &nbsp;&middot;&nbsp;
    <a href="#build-from-source"><strong>Build from Source</strong></a>
  </p>
</div>

<br />

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/hero-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/light.png" />
    <img src="docs/assets/hero-dark.png" alt="Sable native macOS code editor showing multi-cursor editing, syntax highlighting, minimap, and Git branch switcher" width="100%" />
  </picture>
</p>

---

## Why Sable?

Most modern editors ship an entire web browser just to edit text. **Sable** is written directly in **Swift, AppKit, and CoreGraphics** so it launches instantly, stays featherweight on memory, and feels at home on macOS — combining the editing ergonomics of **Sublime Text** with the effortless scratchpad workflow of **Notepad++** and a real built-in terminal.

| | Highlights |
| --- | --- |
| **Truly Native** | Custom `NSTextView` + CoreGraphics gutter and minimap. No Electron, no Chromium, **1.4 MB** zipped. |
| **Multi-Cursor First** | `⌘D` next occurrence, `⌃⌘G` select all, `⌥`-click cursors, `⌃⇧↑/↓`, `⇧⌘L` split lines, and multi-line paste. |
| **Instant Script Runner** | Built-in interactive POSIX PTY terminal (`⌃\``) plus a contextual **Run** button (`⌘B`) for Python, Node, Swift, Shell, Go, Rust, Ruby, and C/C++. |
| **Hot Exit Scratchpads** | Quit with `⌘Q` anytime — open folders, split panes, cursor positions, and unsaved notes are restored on next launch. |
| **Git Built In** | Switch or create branches from the status bar or Command Palette, view sidebar `M`/`A`/`U` badges, and see live gutter diff bars. |

---

## Visual Tour

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/terminal.png" alt="Sable integrated macOS terminal running a Python script with ANSI colors" />
      <p align="center"><strong>Integrated PTY Terminal &amp; One-Click Run (<code>⌘B</code>)</strong><br />Real interactive <code>zsh</code> shell with 256/truecolor ANSI support and contextual tab-bar Run button.</p>
    </td>
    <td width="50%">
      <img src="docs/assets/goto-anything.png" alt="Sable Goto Anything fuzzy file jump palette" />
      <p align="center"><strong>Goto Anything (<code>⌘P</code>) &amp; Command Palette (<code>⇧⌘P</code>)</strong><br />Subsequence fuzzy matching for workspace files, <code>:line</code> jumps, <code>@symbol</code> navigation, and commands.</p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/assets/markdown-mariana.png" alt="Sable Mariana theme with live side-by-side Markdown preview" />
      <p align="center"><strong>Live Markdown Preview (<code>⇧⌘V</code>) &amp; Themes</strong><br />Switch live between Native macOS Dark, Native macOS Light, Mariana, and Monokai.</p>
    </td>
    <td width="50%">
      <img src="docs/assets/light.png" alt="Sable Native macOS Light theme with SF Mono and code folding" />
      <p align="center"><strong>Native macOS Light Mode &amp; Clean Chrome</strong><br />Translucent sidebar, crisp SF Mono typography, indent guides, fold chevrons, and minimap.</p>
    </td>
  </tr>
</table>

---

## Features

- **Core Editing Engine**: Syntax highlighting for 15 languages (Swift, JavaScript, TypeScript, Python, Rust, Go, C/C++, JSON, HTML/XML, CSS, Markdown, Shell, YAML, SQL, Plain Text), matching brackets, auto-indent, auto-closing pairs, indent guides, invisible whitespace toggle, and **Large File Fast Path** (`≥ 1.5 MB`).
- **Multi-Cursor & Selection**: `⌘D` quick add next, `⌃⌘G` select all occurrences, `⌥`-click / `⌘`-click cursors, `⌃⇧↑` / `⌃⇧↓` vertical cursors, `⇧⌘L` split selection into lines, `⇧⌘D` duplicate, `⌘/` toggle comment, `⌃⌘↑` / `⌃⌘↓` move lines, and `⌘J` join lines.
- **Navigation, Folding & Bookmarks**: Goto Anything (`⌘P`), Goto Symbol (`⌘R`), Goto Line (`⌃G`), non-destructive AppKit code folding (`⌥⌘[` / `⌥⌘]`), gutter bookmarks (`⌘F2` / `F2`), and drag-to-reorder tabs across Single / 2-Column / 2-Row splits and multiple windows (`⇧⌘N`).
- **Search, Diff & Watching**: In-file Find (`⌘F`) & Replace (`⌥⌘F`), Project Search (`⇧⌘F`) with regex/case/whole-word/path filters, side-by-side **Diff Viewer**, live `DispatchSource` external file watching, and **Follow Tail** (`tail -f`).
- **Autocomplete & Text Tools**: Lightweight identifier/keyword/snippet completion popup (`⌃Space`) backed by editable `snippets.json`, plus Format/Minify JSON, Sort Lines, Deduplicate, Case Transforms, Base64, URL encode/decode, UUID, ISO timestamp, RTF-to-plain-text, and `LF` ↔ `CRLF` conversion.
- **Office & Document Previews**: Open and edit **Word** (`.docx`/`.doc` vector preview + rich-text editor), **Excel** (`.xlsx`/`.xls` spreadsheet grid with sticky headers, resizable columns, formulas, `xl/styles.xml` colors, keyboard navigation, TSV copy/paste, column stats, and undo), **PDF** (native `PDFKit` viewer with highlight & note annotations), plus live View Mode for **Markdown, HTML, SVG, CSV/TSV, JSON, XML, and RTF**.
- **Git & Terminal**: Status-bar branch switcher, create branch, fetch/pull, gutter diff markers, interactive multi-tab PTY terminal (`⌃\``), Zen / Distraction-Free Mode (`⌃⇧⌘F`), and custom right-click context menus across editor, tabs, sidebar, and terminal.

---

## Download & Install

### Ready-to-Use macOS App (Apple Silicon `arm64`, macOS 14+)

1. Download **`Sable-v1.3.0-macOS-arm64.dmg`** (or `.zip`) from the [**Latest Release**](https://github.com/MOhammed-Ram/sable/releases/latest).
2. Drag **`Sable.app`** into **`/Applications`**.
3. On first launch on a new Mac *(since this personal release is not Apple-notarized)*, clear quarantine once:
   ```bash
   xattr -cr /Applications/Sable.app
   ```

### Optional `sable` Terminal CLI

```bash
./scripts/install-cli.sh

sable .                 # Open current folder
sable notes.txt:42      # Open file right at line 42
pbpaste | sable         # Pipe clipboard or stdin into a scratchpad tab
```

---

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘P` / `⇧⌘P` | Goto Anything / Command Palette |
| `⌘R` / `⌃G` | Goto Symbol (`@`) / Goto Line (`:`) |
| `⌘D` / `⌃⌘G` | Quick Add Next / Select All Occurrences |
| `⌥`-Click / `⌃⇧↑↓` | Add Cursor at Click / Line Above & Below |
| `⇧⌘L` / `⇧⌘D` | Split Selection into Lines / Duplicate Line |
| `⌘/` / `⌘J` | Toggle Line Comment / Join Lines |
| `⌥⌘[` / `⌥⌘]` | Fold / Unfold Code Block |
| `⌘F2` / `F2` | Toggle Bookmark / Next Bookmark |
| `⌘F` / `⌥⌘F` / `⇧⌘F` | Find / Find & Replace / Find in Files |
| `⌃\`` / `⌘B` | Toggle Terminal / Run Active Script |
| `⇧⌘V` / `⌃⇧⌘F` | Toggle Markdown Preview / Zen Mode |
| `⌘\` / `⇧⌘N` / `⌘,` | Toggle Sidebar / New Window / Settings |

---

## Build from Source

Requires **macOS 14+** and **Xcode / Swift 6+**. Zero third-party package dependencies.

```bash
git clone https://github.com/MOhammed-Ram/sable.git
cd sable

# Run the unit test suite
swift test

# Build release Sable.app (auto-signs if an Apple signing cert is in Keychain)
./scripts/build-app.sh release
open build/Sable.app
```

---

## License

Released under the [MIT License](LICENSE).
