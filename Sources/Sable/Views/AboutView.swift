import AppKit
import SwiftUI

public struct AboutView: View {
    public let theme: EditorTheme

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    public var body: some View {
        VStack(spacing: 18) {
            // Crisp Sable app emblem
            SableLogoIcon()
                .frame(width: 76, height: 76)
                .padding(.top, 6)

            VStack(spacing: 6) {
                Text("Sable")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(theme.primaryText)

                Text(appVersion)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(theme.panelBackground)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                Text("A fast, native macOS code and text editor built with Swift, AppKit, and SwiftUI.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                    .padding(.top, 4)
            }

            // Concise technical metadata
            HStack(spacing: 16) {
                factItem(label: "Engine", value: "AppKit + SwiftUI")
                Divider().frame(height: 26).overlay(theme.border)
                factItem(label: "Platform", value: "macOS 14+")
                Divider().frame(height: 26).overlay(theme.border)
                factItem(label: "License", value: "MIT")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(theme.panelBackground)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // Links & Update Check
            HStack(spacing: 10) {
                linkButton("Website", icon: "globe", url: "https://mohammed-ram.github.io/sable/")
                linkButton("GitHub", icon: "chevron.left.forwardslash.chevron.right", url: "https://github.com/MOhammed-Ram/sable")
                Button {
                    Task { await UpdateChecker.shared.checkForUpdates(userInitiated: true) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 11))
                        Text("Check Updates")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(theme.accent.opacity(theme.isDark ? 0.24 : 0.14))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(theme.accent.opacity(0.45), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }

            Divider().overlay(theme.border)

            Text("© 2026 Mohamed Ramadan. Open-source software under the MIT License.")
                .font(.system(size: 11))
                .foregroundStyle(theme.secondaryText)
                .padding(.bottom, 4)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .frame(width: 420)
        .background(theme.windowBackground)
        .preferredColorScheme(theme.isDark ? .dark : .light)
    }

    private func factItem(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(theme.secondaryText)
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.primaryText)
        }
    }

    private func linkButton(_ title: String, icon: String, url: String) -> some View {
        Button {
            if let destination = URL(string: url) {
                NSWorkspace.shared.open(destination)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(theme.primaryText)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(theme.panelBackground)
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(theme.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
    }
}

private struct SableLogoIcon: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height)
            let inset = s * 0.04
            let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
            let rounded = Path(roundedRect: rect, cornerRadius: s * 0.22)

            ctx.fill(
                rounded,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.16, green: 0.20, blue: 0.25),
                        Color(red: 0.10, green: 0.13, blue: 0.17)
                    ]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: s)
                )
            )
            ctx.stroke(rounded, with: .color(Color(red: 0.37, green: 0.71, blue: 0.71, opacity: 0.45)), lineWidth: 1.5)

            func drawRibbon(yFrac: CGFloat, tilt: CGFloat, color: Color) {
                let bx = s * 0.25
                let bw = s * 0.50
                let bh = s * 0.125
                let by = s * yFrac
                var p = Path()
                p.move(to: CGPoint(x: bx, y: by))
                p.addLine(to: CGPoint(x: bx + bw, y: by - s * tilt))
                p.addLine(to: CGPoint(x: bx + bw, y: by + bh - s * tilt))
                p.addLine(to: CGPoint(x: bx, y: by + bh))
                p.closeSubpath()
                ctx.fill(p, with: .color(color))
            }

            drawRibbon(yFrac: 0.25, tilt: 0.08, color: Color(red: 0.98, green: 0.68, blue: 0.35))
            drawRibbon(yFrac: 0.44, tilt: -0.08, color: Color(red: 0.37, green: 0.71, blue: 0.71))
            drawRibbon(yFrac: 0.63, tilt: 0.08, color: Color(red: 0.60, green: 0.78, blue: 0.58))
        }
    }
}
