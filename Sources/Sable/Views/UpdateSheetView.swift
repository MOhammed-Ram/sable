import AppKit
import SwiftUI

public struct UpdateSheetView: View {
    @Bindable public var updater: UpdateChecker
    public let theme: EditorTheme

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Software Update")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                    Text("Installed: Sable \(updater.currentVersion) (Build \(updater.currentBuildNumber))")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
            }

            Divider().overlay(theme.border)

            switch updater.status {
            case .idle, .checking:
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking GitHub Releases for updates…")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryText)
                }
                .padding(.vertical, 16)

            case .upToDate(let current):
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Color.green)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Sable \(current) is up to date.")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                        Text("You're running the latest GitHub release.")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                .padding(.vertical, 12)

            case .available(let info):
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("\(info.title) is available")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                        Spacer()
                        Text(info.tagName)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(theme.accent.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }

                    if !info.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        MarkdownPreviewView(markdown: info.notes, theme: theme, zoomScale: 0.9)
                            .frame(height: 220)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.border, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }

            case .downloading(let progress, let message):
                VStack(alignment: .leading, spacing: 8) {
                    Text(message)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.primaryText)
                    ProgressView(value: progress)
                        .tint(theme.accent)
                }
                .padding(.vertical, 12)

            case .readyToRelaunch:
                Text("Relaunching Sable…")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryText)
                    .padding(.vertical, 12)

            case .failed(let message):
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.orange)
                    Text(message)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.primaryText)
                }
                .padding(.vertical, 8)
            }

            HStack {
                if case .available(let info) = updater.status {
                    Button("View on GitHub") {
                        NSWorkspace.shared.open(info.releasePageURL)
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()

                if case .failed = updater.status {
                    Button("Retry") {
                        Task { await updater.checkForUpdates(userInitiated: true) }
                    }
                    .buttonStyle(.bordered)
                }

                Button("Close") {
                    updater.showUpdateSheet = false
                }
                .keyboardShortcut(.escape, modifiers: [])

                if case .available(let info) = updater.status {
                    Button("Download & Install") {
                        Task { await updater.downloadAndInstall(info) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accent)
                }
            }
        }
        .padding(22)
        .frame(width: 500)
        .background(theme.windowBackground)
        .preferredColorScheme(theme.isDark ? .dark : .light)
    }
}
