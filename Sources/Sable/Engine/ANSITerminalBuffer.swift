import AppKit
import Foundation

public struct TerminalStyle: Equatable, Sendable {
    public var foregroundHex: UInt32? = nil
    public var backgroundHex: UInt32? = nil
    public var isBold: Bool = false
    public var isDim: Bool = false

    public static let `default` = TerminalStyle()
}

public struct TerminalCell: Equatable, Sendable {
    public var character: Character
    public var style: TerminalStyle
}

/// Pure VT100/xterm-256color ANSI stream processor backing Sable's integrated terminal.
/// Handles colors, bold/dim, carriage returns, backspaces, line erase, clear screen,
/// inline cursor movement (for zsh editing/history), and OSC stripping.
public final class ANSITerminalBuffer {
    public private(set) var lines: [[TerminalCell]] = [[]]
    public private(set) var cursorRow: Int = 0
    public private(set) var cursorCol: Int = 0
    public private(set) var currentStyle: TerminalStyle = .default
    public private(set) var reportedDirectory: String? = nil

    private let maxScrollbackLines: Int
    private var pendingUTF8 = Data()

    private enum ParseState {
        case normal
        case escape
        case csi(String)
        case osc(String)
        case oscEscape(String)
        case charsetDesignate
    }
    private var state: ParseState = .normal

    public init(maxScrollbackLines: Int = 4000) {
        self.maxScrollbackLines = maxScrollbackLines
    }

    public func clear() {
        lines = [[]]
        cursorRow = 0
        cursorCol = 0
    }

    public func feed(_ data: Data) {
        pendingUTF8.append(data)
        // Decode valid UTF-8 prefix; keep any trailing incomplete multi-byte sequence
        let decoded = decodeUTF8Prefix(&pendingUTF8)
        for scalar in decoded.unicodeScalars {
            processScalar(scalar)
        }
    }

    public func feed(_ text: String) {
        for scalar in text.unicodeScalars {
            processScalar(scalar)
        }
    }

    public var plainText: String {
        lines.map { row in String(row.map(\.character)) }.joined(separator: "\n")
    }

    public func renderAttributedString(theme: EditorTheme, font: NSFont) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let baseColor = NSColor(hex: theme.syntax.text)
        let boldFont = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.18

        let newlineAttr: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: baseColor,
            .paragraphStyle: paragraph
        ]

        for (lineIdx, row) in lines.enumerated() {
            if !row.isEmpty {
                // Coalesce adjacent cells sharing the same style for fast attributed string building
                var runStart = 0
                while runStart < row.count {
                    let style = row[runStart].style
                    var runEnd = runStart + 1
                    while runEnd < row.count && row[runEnd].style == style {
                        runEnd += 1
                    }
                    let slice = String(row[runStart..<runEnd].map(\.character))
                    var fg = style.foregroundHex.map { NSColor(hex: $0) } ?? baseColor
                    if style.isDim {
                        fg = fg.withAlphaComponent(0.6)
                    }
                    var attrs: [NSAttributedString.Key: Any] = [
                        .font: style.isBold ? boldFont : font,
                        .foregroundColor: fg,
                        .paragraphStyle: paragraph
                    ]
                    if let bgHex = style.backgroundHex {
                        attrs[.backgroundColor] = NSColor(hex: bgHex)
                    }
                    result.append(NSAttributedString(string: slice, attributes: attrs))
                    runStart = runEnd
                }
            }
            if lineIdx < lines.count - 1 {
                result.append(NSAttributedString(string: "\n", attributes: newlineAttr))
            }
        }
        return result
    }

    // MARK: - VT100 / ANSI State Machine

    private func processScalar(_ scalar: UnicodeScalar) {
        let v = scalar.value

        switch state {
        case .normal:
            switch v {
            case 0x1B: // ESC
                state = .escape
            case 0x0A: // LF
                cursorRow += 1
                ensureRow(cursorRow)
                trimScrollbackIfNeeded()
            case 0x0D: // CR
                cursorCol = 0
            case 0x08: // BS
                if cursorCol > 0 { cursorCol -= 1 }
            case 0x09: // TAB
                let spaces = 8 - (cursorCol % 8)
                for _ in 0..<spaces { putChar(" ") }
            case 0x07: // BEL (ignore)
                break
            case 0x00...0x1F:
                break
            default:
                putChar(Character(scalar))
            }

        case .escape:
            switch scalar {
            case "[":
                state = .csi("")
            case "]":
                state = .osc("")
            case "(", ")", "*", "+":
                state = .charsetDesignate
            case "M": // Reverse index
                if cursorRow > 0 { cursorRow -= 1 }
                state = .normal
            default:
                state = .normal
            }

        case .charsetDesignate:
            state = .normal

        case .csi(var buf):
            if v >= 0x40 && v <= 0x7E {
                handleCSI(params: buf, command: scalar)
                state = .normal
            } else {
                buf.unicodeScalars.append(scalar)
                state = .csi(buf)
            }

        case .osc(var buf):
            if v == 0x07 { // BEL terminates OSC
                handleOSC(buf)
                state = .normal
            } else if v == 0x1B {
                state = .oscEscape(buf)
            } else {
                buf.unicodeScalars.append(scalar)
                state = .osc(buf)
            }

        case .oscEscape(let buf):
            if scalar == "\\" {
                handleOSC(buf)
            }
            state = .normal
        }
    }

    private func putChar(_ ch: Character) {
        ensureRow(cursorRow)
        while lines[cursorRow].count < cursorCol {
            lines[cursorRow].append(TerminalCell(character: " ", style: .default))
        }
        let cell = TerminalCell(character: ch, style: currentStyle)
        if cursorCol < lines[cursorRow].count {
            lines[cursorRow][cursorCol] = cell
        } else {
            lines[cursorRow].append(cell)
        }
        cursorCol += 1
    }

    private func ensureRow(_ row: Int) {
        while lines.count <= row {
            lines.append([])
        }
    }

    private func trimScrollbackIfNeeded() {
        if lines.count > maxScrollbackLines {
            let overflow = lines.count - maxScrollbackLines
            lines.removeFirst(overflow)
            cursorRow = max(0, cursorRow - overflow)
        }
    }

    private func handleOSC(_ content: String) {
        // OSC 7: `7;file://host/path/to/dir`
        if content.hasPrefix("7;file://") {
            let rest = String(content.dropFirst(2))
            if let url = URL(string: rest) {
                reportedDirectory = url.path
            }
        }
    }

    private func handleCSI(params rawParams: String, command: UnicodeScalar) {
        let cleaned = rawParams.trimmingCharacters(in: CharacterSet(charactersIn: "?>=!"))
        let nums: [Int] = cleaned.isEmpty
            ? []
            : cleaned.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }

        switch command {
        case "m": // SGR color & style
            applySGR(nums.isEmpty ? [0] : nums)

        case "K": // Erase in line
            ensureRow(cursorRow)
            let mode = nums.first ?? 0
            switch mode {
            case 0: // cursor to end of line
                if cursorCol < lines[cursorRow].count {
                    lines[cursorRow].removeSubrange(cursorCol..<lines[cursorRow].count)
                }
            case 1: // start of line to cursor
                let limit = min(cursorCol + 1, lines[cursorRow].count)
                for i in 0..<limit {
                    lines[cursorRow][i] = TerminalCell(character: " ", style: .default)
                }
            case 2: // entire line
                lines[cursorRow].removeAll()
            default:
                break
            }

        case "J": // Erase in display
            let mode = nums.first ?? 0
            if mode == 2 || mode == 3 {
                clear()
            } else if mode == 0 {
                ensureRow(cursorRow)
                if cursorCol < lines[cursorRow].count {
                    lines[cursorRow].removeSubrange(cursorCol..<lines[cursorRow].count)
                }
                if cursorRow + 1 < lines.count {
                    lines.removeSubrange((cursorRow + 1)..<lines.count)
                }
            }

        case "H", "f": // Cursor position (commonly used with clear screen)
            let r = max(1, nums.first ?? 1)
            let c = max(1, nums.count > 1 ? nums[1] : 1)
            if r == 1 && c == 1 && lines.count <= 1 {
                cursorRow = 0
                cursorCol = 0
            } else {
                cursorCol = max(0, c - 1)
            }

        case "C": // Cursor forward
            let n = max(1, nums.first ?? 1)
            cursorCol += n

        case "D": // Cursor backward
            let n = max(1, nums.first ?? 1)
            cursorCol = max(0, cursorCol - n)

        case "G": // Cursor horizontal absolute
            let col = max(1, nums.first ?? 1)
            cursorCol = col - 1

        case "P": // Delete characters
            ensureRow(cursorRow)
            let n = max(1, nums.first ?? 1)
            if cursorCol < lines[cursorRow].count {
                let end = min(lines[cursorRow].count, cursorCol + n)
                lines[cursorRow].removeSubrange(cursorCol..<end)
            }

        case "@": // Insert blank characters
            ensureRow(cursorRow)
            let n = max(1, nums.first ?? 1)
            let blanks = Array(repeating: TerminalCell(character: " ", style: .default), count: n)
            let idx = min(cursorCol, lines[cursorRow].count)
            lines[cursorRow].insert(contentsOf: blanks, at: idx)

        default:
            break
        }
    }

    private func applySGR(_ codes: [Int]) {
        var i = 0
        while i < codes.count {
            let code = codes[i]
            switch code {
            case 0:
                currentStyle = .default
            case 1:
                currentStyle.isBold = true
            case 2:
                currentStyle.isDim = true
            case 22:
                currentStyle.isBold = false
                currentStyle.isDim = false
            case 30...37:
                currentStyle.foregroundHex = Self.ansi16Palette[code - 30]
            case 39:
                currentStyle.foregroundHex = nil
            case 40...47:
                currentStyle.backgroundHex = Self.ansi16Palette[code - 40]
            case 49:
                currentStyle.backgroundHex = nil
            case 90...97:
                currentStyle.foregroundHex = Self.ansi16Palette[8 + (code - 90)]
            case 100...107:
                currentStyle.backgroundHex = Self.ansi16Palette[8 + (code - 100)]
            case 38, 48:
                let isFg = (code == 38)
                if i + 2 < codes.count && codes[i + 1] == 5 {
                    let color = Self.xterm256Hex(codes[i + 2])
                    if isFg { currentStyle.foregroundHex = color } else { currentStyle.backgroundHex = color }
                    i += 2
                } else if i + 4 < codes.count && codes[i + 1] == 2 {
                    let r = UInt32(max(0, min(255, codes[i + 2])))
                    let g = UInt32(max(0, min(255, codes[i + 3])))
                    let b = UInt32(max(0, min(255, codes[i + 4])))
                    let hex = (r << 16) | (g << 8) | b
                    if isFg { currentStyle.foregroundHex = hex } else { currentStyle.backgroundHex = hex }
                    i += 4
                }
            default:
                break
            }
            i += 1
        }
    }

    private static let ansi16Palette: [UInt32] = [
        0x4A4A4F, // Black
        0xFF5F56, // Red
        0x5AF78E, // Green
        0xF3F99D, // Yellow
        0x57C7FF, // Blue
        0xFF6AC1, // Magenta
        0x66D9EF, // Cyan
        0xE5E5EA, // White
        0x7F8C98, // Bright Black
        0xFF6E67, // Bright Red
        0x69FF94, // Bright Green
        0xFFFFA5, // Bright Yellow
        0x78C8FF, // Bright Blue
        0xFF92DF, // Bright Magenta
        0x9AEDFE, // Bright Cyan
        0xFFFFFF  // Bright White
    ]

    private static func xterm256Hex(_ n: Int) -> UInt32 {
        let clamped = max(0, min(255, n))
        if clamped < 16 { return ansi16Palette[clamped] }
        if clamped >= 232 {
            let level = UInt32(8 + (clamped - 232) * 10)
            return (level << 16) | (level << 8) | level
        }
        let idx = clamped - 16
        let r = idx / 36
        let g = (idx % 36) / 6
        let b = idx % 6
        let steps: [UInt32] = [0, 95, 135, 175, 215, 255]
        return (steps[r] << 16) | (steps[g] << 8) | steps[b]
    }

    private func decodeUTF8Prefix(_ data: inout Data) -> String {
        guard !data.isEmpty else { return "" }
        if let str = String(data: data, encoding: .utf8) {
            data.removeAll(keepingCapacity: true)
            return str
        }
        // Trim up to 3 trailing incomplete UTF-8 continuation bytes
        for trim in 1...min(3, data.count) {
            let prefix = data.prefix(data.count - trim)
            if let str = String(data: prefix, encoding: .utf8) {
                data = Data(data.suffix(trim))
                return str
            }
        }
        // Fallback lossless decode
        let fallback = String(decoding: data, as: UTF8.self)
        data.removeAll(keepingCapacity: true)
        return fallback
    }
}
