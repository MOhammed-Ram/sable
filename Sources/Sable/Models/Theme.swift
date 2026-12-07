import AppKit
import SwiftUI

public enum EditorThemeID: String, CaseIterable, Identifiable, Codable, Sendable {
    case nativeDark = "nativeDark"
    case nativeLight = "nativeLight"
    case mariana = "mariana"
    case monokai = "monokai"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .nativeDark: return "Native macOS Dark"
        case .nativeLight: return "Native macOS Light"
        case .mariana: return "Mariana"
        case .monokai: return "Monokai"
        }
    }

    public var shortName: String {
        switch self {
        case .nativeDark: return "macOS Dark"
        case .nativeLight: return "macOS Light"
        case .mariana: return "Mariana"
        case .monokai: return "Monokai"
        }
    }

    public var theme: EditorTheme {
        switch self {
        case .nativeDark: return .nativeDark
        case .nativeLight: return .nativeLight
        case .mariana: return .mariana
        case .monokai: return .monokai
        }
    }
}

public struct SyntaxPalette: Sendable {
    public let text: UInt32
    public let comment: UInt32
    public let keyword: UInt32
    public let string: UInt32
    public let number: UInt32
    public let type: UInt32
    public let function: UInt32
    public let attribute: UInt32
    public let property: UInt32
    public let operatorColor: UInt32
    public let heading: UInt32
}

public struct EditorTheme: Sendable {
    public let id: EditorThemeID
    public let isDark: Bool
    public let usesNativeVibrancy: Bool

    // Chrome colors
    public let windowBackgroundHex: UInt32
    public let sidebarBackgroundHex: UInt32
    public let tabBarBackgroundHex: UInt32
    public let tabActiveBackgroundHex: UInt32
    public let tabInactiveBackgroundHex: UInt32
    public let statusBarBackgroundHex: UInt32
    public let panelBackgroundHex: UInt32
    public let borderHex: UInt32
    public let accentHex: UInt32
    public let primaryTextHex: UInt32
    public let secondaryTextHex: UInt32

    // Editor colors
    public let editorBackgroundHex: UInt32
    public let gutterBackgroundHex: UInt32
    public let gutterTextHex: UInt32
    public let gutterActiveTextHex: UInt32
    public let currentLineHex: UInt32
    public let selectionHex: UInt32
    public let inactiveSelectionHex: UInt32
    public let findMatchHex: UInt32
    public let activeFindMatchHex: UInt32
    public let bracketMatchHex: UInt32
    public let caretHex: UInt32
    public let minimapViewportHex: UInt32

    // Syntax colors
    public let syntax: SyntaxPalette

    public var nsAppearance: NSAppearance? {
        NSAppearance(named: isDark ? .darkAqua : .aqua)
    }

    // Convenience SwiftUI Colors
    public var windowBackground: Color { Color(hex: windowBackgroundHex) }
    public var sidebarBackground: Color { Color(hex: sidebarBackgroundHex) }
    public var tabBarBackground: Color { Color(hex: tabBarBackgroundHex) }
    public var tabActiveBackground: Color { Color(hex: tabActiveBackgroundHex) }
    public var tabInactiveBackground: Color { Color(hex: tabInactiveBackgroundHex) }
    public var statusBarBackground: Color { Color(hex: statusBarBackgroundHex) }
    public var panelBackground: Color { Color(hex: panelBackgroundHex) }
    public var border: Color { Color(hex: borderHex) }
    public var accent: Color { Color(hex: accentHex) }
    public var primaryText: Color { Color(hex: primaryTextHex) }
    public var secondaryText: Color { Color(hex: secondaryTextHex) }
    public var editorBackground: Color { Color(hex: editorBackgroundHex) }

    // Convenience NSColors
    public var editorBackgroundNS: NSColor { NSColor(hex: editorBackgroundHex) }
    public var gutterBackgroundNS: NSColor { NSColor(hex: gutterBackgroundHex) }
    public var gutterTextNS: NSColor { NSColor(hex: gutterTextHex) }
    public var gutterActiveTextNS: NSColor { NSColor(hex: gutterActiveTextHex) }
    public var currentLineNS: NSColor { NSColor(hex: currentLineHex) }
    public var selectionNS: NSColor { NSColor(hex: selectionHex) }
    public var inactiveSelectionNS: NSColor { NSColor(hex: inactiveSelectionHex) }
    public var findMatchNS: NSColor { NSColor(hex: findMatchHex, alpha: 0.32) }
    public var activeFindMatchNS: NSColor { NSColor(hex: activeFindMatchHex, alpha: 0.55) }
    public var bracketMatchNS: NSColor { NSColor(hex: bracketMatchHex, alpha: 0.35) }
    public var caretNS: NSColor { NSColor(hex: caretHex) }
    public var borderNS: NSColor { NSColor(hex: borderHex) }
    public var minimapViewportNS: NSColor { NSColor(hex: minimapViewportHex, alpha: isDark ? 0.16 : 0.12) }

    // MARK: - Curated Themes

    public static let mariana = EditorTheme(
        id: .mariana,
        isDark: true,
        usesNativeVibrancy: false,
        windowBackgroundHex: 0x242B33,
        sidebarBackgroundHex: 0x283038,
        tabBarBackgroundHex: 0x222931,
        tabActiveBackgroundHex: 0x303841,
        tabInactiveBackgroundHex: 0x262E36,
        statusBarBackgroundHex: 0x242B33,
        panelBackgroundHex: 0x262E36,
        borderHex: 0x1B2127,
        accentHex: 0x5FB4B4,
        primaryTextHex: 0xD8DEE9,
        secondaryTextHex: 0x8F9BA8,
        editorBackgroundHex: 0x303841,
        gutterBackgroundHex: 0x303841,
        gutterTextHex: 0x6B7785,
        gutterActiveTextHex: 0xD8DEE9,
        currentLineHex: 0x38424D,
        selectionHex: 0x4E5A65,
        inactiveSelectionHex: 0x404B56,
        findMatchHex: 0xF9AE58,
        activeFindMatchHex: 0xEC5F67,
        bracketMatchHex: 0x5FB4B4,
        caretHex: 0xF9AE58,
        minimapViewportHex: 0xD8DEE9,
        syntax: SyntaxPalette(
            text: 0xD8DEE9,
            comment: 0x7E8C9A,
            keyword: 0xC695C6,
            string: 0x99C794,
            number: 0xF9AE58,
            type: 0x5FB4B4,
            function: 0x6699CC,
            attribute: 0xEC5F67,
            property: 0xF97B58,
            operatorColor: 0xF97B58,
            heading: 0x6699CC
        )
    )

    public static let monokai = EditorTheme(
        id: .monokai,
        isDark: true,
        usesNativeVibrancy: false,
        windowBackgroundHex: 0x1E1F1C,
        sidebarBackgroundHex: 0x21221E,
        tabBarBackgroundHex: 0x1A1B18,
        tabActiveBackgroundHex: 0x272822,
        tabInactiveBackgroundHex: 0x1F201B,
        statusBarBackgroundHex: 0x1E1F1C,
        panelBackgroundHex: 0x21221E,
        borderHex: 0x151613,
        accentHex: 0xA6E22E,
        primaryTextHex: 0xF8F8F2,
        secondaryTextHex: 0x90908A,
        editorBackgroundHex: 0x272822,
        gutterBackgroundHex: 0x272822,
        gutterTextHex: 0x6D6E66,
        gutterActiveTextHex: 0xF8F8F2,
        currentLineHex: 0x34352E,
        selectionHex: 0x49483E,
        inactiveSelectionHex: 0x3E3D35,
        findMatchHex: 0xE6DB74,
        activeFindMatchHex: 0xFD971F,
        bracketMatchHex: 0x66D9EF,
        caretHex: 0xF8F8F0,
        minimapViewportHex: 0xF8F8F2,
        syntax: SyntaxPalette(
            text: 0xF8F8F2,
            comment: 0x75715E,
            keyword: 0xF92672,
            string: 0xE6DB74,
            number: 0xAE81FF,
            type: 0x66D9EF,
            function: 0xA6E22E,
            attribute: 0xFD971F,
            property: 0x66D9EF,
            operatorColor: 0xF92672,
            heading: 0xA6E22E
        )
    )

    public static let nativeDark = EditorTheme(
        id: .nativeDark,
        isDark: true,
        usesNativeVibrancy: true,
        windowBackgroundHex: 0x1C1C1E,
        sidebarBackgroundHex: 0x222225,
        tabBarBackgroundHex: 0x232326,
        tabActiveBackgroundHex: 0x1C1C1E,
        tabInactiveBackgroundHex: 0x26262A,
        statusBarBackgroundHex: 0x222225,
        panelBackgroundHex: 0x242428,
        borderHex: 0x34343A,
        accentHex: 0x0A84FF,
        primaryTextHex: 0xF2F2F7,
        secondaryTextHex: 0x98989F,
        editorBackgroundHex: 0x1C1C1E,
        gutterBackgroundHex: 0x1C1C1E,
        gutterTextHex: 0x636366,
        gutterActiveTextHex: 0xE5E5EA,
        currentLineHex: 0x262629,
        selectionHex: 0x2C4F7C,
        inactiveSelectionHex: 0x2C2C32,
        findMatchHex: 0xFFD60A,
        activeFindMatchHex: 0xFF9F0A,
        bracketMatchHex: 0x0A84FF,
        caretHex: 0x0A84FF,
        minimapViewportHex: 0xE5E5EA,
        syntax: SyntaxPalette(
            text: 0xEBEBF0,
            comment: 0x7F8C98,
            keyword: 0xFF7AB2,
            string: 0xFF8170,
            number: 0xD9C97C,
            type: 0x6BDFFF,
            function: 0x78C2B3,
            attribute: 0xB281EB,
            property: 0xACF2E4,
            operatorColor: 0xC7C7CC,
            heading: 0x6BDFFF
        )
    )

    public static let nativeLight = EditorTheme(
        id: .nativeLight,
        isDark: false,
        usesNativeVibrancy: true,
        windowBackgroundHex: 0xF5F5F7,
        sidebarBackgroundHex: 0xECECEF,
        tabBarBackgroundHex: 0xEAEAEF,
        tabActiveBackgroundHex: 0xFFFFFF,
        tabInactiveBackgroundHex: 0xE6E6EB,
        statusBarBackgroundHex: 0xF2F2F5,
        panelBackgroundHex: 0xF6F6F9,
        borderHex: 0xD5D5DC,
        accentHex: 0x007AFF,
        primaryTextHex: 0x1D1D1F,
        secondaryTextHex: 0x6E6E73,
        editorBackgroundHex: 0xFFFFFF,
        gutterBackgroundHex: 0xFFFFFF,
        gutterTextHex: 0x9E9EA7,
        gutterActiveTextHex: 0x1D1D1F,
        currentLineHex: 0xF4F6FA,
        selectionHex: 0xB4D8FD,
        inactiveSelectionHex: 0xE0E0E5,
        findMatchHex: 0xFFCC00,
        activeFindMatchHex: 0xFF9500,
        bracketMatchHex: 0x007AFF,
        caretHex: 0x007AFF,
        minimapViewportHex: 0x1D1D1F,
        syntax: SyntaxPalette(
            text: 0x1D1D1F,
            comment: 0x6C7986,
            keyword: 0xAD3DA4,
            string: 0xC41A16,
            number: 0x1C00CF,
            type: 0x0B4F79,
            function: 0x3E8087,
            attribute: 0x643820,
            property: 0x2E0D6E,
            operatorColor: 0x48484A,
            heading: 0x0B4F79
        )
    )
}

public extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

public extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}
