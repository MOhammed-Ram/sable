import AppKit
import SwiftUI

public struct SettingsView: View {
    @Bindable public var workspace: WorkspaceState

    private let candidateFonts = [
        "SF Mono",
        "Menlo",
        "Monaco",
        "JetBrains Mono",
        "Fira Code",
        "Hack",
        "IBM Plex Mono",
        "Source Code Pro",
        "Courier New"
    ]

    private var availableFonts: [String] {
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        return candidateFonts.filter { $0 == "SF Mono" || installed.contains($0) }
    }

    public var body: some View {
        TabView {
            appearanceTab
                .tabItem {
                    Label("Appearance", systemImage: "paintpalette")
                }

            editorTab
                .tabItem {
                    Label("Editor", systemImage: "slider.horizontal.3")
                }
        }
        .padding(18)
        .frame(width: 500, height: 390)
    }

    private var appearanceTab: some View {
        Form {
            Picker("Theme", selection: $workspace.themeID) {
                ForEach(EditorThemeID.allCases) { id in
                    Text(id.displayName).tag(id)
                }
            }

            Picker("Font Family", selection: $workspace.fontName) {
                ForEach(availableFonts, id: \.self) { family in
                    Text(family).tag(family)
                }
            }

            HStack {
                Text("Font Size")
                Spacer()
                Slider(value: $workspace.fontSize, in: 10...24, step: 0.5)
                    .frame(width: 170)
                Text(String(format: "%.1f pt", workspace.fontSize))
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 52, alignment: .trailing)
            }

            HStack {
                Text("Line Height")
                Spacer()
                Slider(value: $workspace.lineHeightMultiple, in: 1.1...1.6, step: 0.05)
                    .frame(width: 170)
                Text(String(format: "%.2fx", workspace.lineHeightMultiple))
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 52, alignment: .trailing)
            }

            Picker("Zoom Behavior", selection: $workspace.zoomMode) {
                ForEach(EditorZoomMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }

            Text(workspace.zoomMode == .canvas
                 ? "Scales the editor canvas smoothly (like a web page) via pinch, ⌘+/⌘−/⌘0, or ⌘+Scroll without changing your font size."
                 : "Zoom shortcuts (⌘+/⌘−/⌘0 and ⌘+Scroll) increase or decrease your editor font size directly.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Toggle("Show Minimap", isOn: $workspace.showMinimap)
            Toggle("Show Indent Guides", isOn: $workspace.showIndentGuides)
            Toggle("Show Invisible Whitespace", isOn: $workspace.showInvisibles)
        }
        .formStyle(.grouped)
    }

    private var editorTab: some View {
        @Bindable var updater = UpdateChecker.shared
        return Form {
            Picker("Default Tab Width", selection: $workspace.defaultTabWidth) {
                Text("2 spaces").tag(2)
                Text("4 spaces").tag(4)
                Text("8 spaces").tag(8)
            }

            Toggle("Insert Spaces Instead of Tabs", isOn: $workspace.defaultUseSpaces)
            Toggle("Word Wrap Long Lines", isOn: $workspace.wordWrap)
            Toggle("Autocomplete & Snippets Popup", isOn: $workspace.enableAutocomplete)
            Toggle("Auto-Save Files When Switching Apps", isOn: $workspace.autoSaveOnFocusLoss)
            Toggle("Ask Before Closing Unsaved Files", isOn: $workspace.confirmBeforeClosingDirtyTab)
            Toggle("Automatically Check for Updates", isOn: $updater.autoCheckEnabled)

            HStack {
                Text("Software Updates")
                Spacer()
                Button("Check for Updates…") {
                    Task { await updater.checkForUpdates(userInitiated: true) }
                }
            }

            HStack {
                Text("Custom Snippets")
                Spacer()
                Button("Open snippets.json") {
                    workspace.openSnippetsFile()
                }
            }
        }
        .formStyle(.grouped)
    }
}
