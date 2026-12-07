import Foundation

public struct CursorSelection: Equatable, Hashable, Sendable {
    public var anchor: Int
    public var head: Int

    public init(anchor: Int, head: Int) {
        self.anchor = anchor
        self.head = head
    }

    public init(caret: Int) {
        self.anchor = caret
        self.head = caret
    }

    public init(range: NSRange) {
        self.anchor = range.location
        self.head = range.location + range.length
    }

    public var lower: Int { min(anchor, head) }
    public var upper: Int { max(anchor, head) }
    public var length: Int { upper - lower }
    public var isEmpty: Bool { anchor == head }
    public var nsRange: NSRange { NSRange(location: lower, length: length) }
}

public struct MultiCursorEditResult: Equatable, Sendable {
    public let text: String
    public let cursors: [CursorSelection]
}

public enum CursorMoveDirection: Sendable {
    case left
    case right
    case up
    case down
    case lineStart
    case lineEnd
    case wordLeft
    case wordRight
}

public enum MultiCursorEngine {

    // MARK: - Normalization & Helpers

    public static func normalize(_ cursors: [CursorSelection], textLength: Int) -> [CursorSelection] {
        guard !cursors.isEmpty else { return [CursorSelection(caret: 0)] }
        let clamped = cursors.map {
            CursorSelection(
                anchor: max(0, min($0.anchor, textLength)),
                head: max(0, min($0.head, textLength))
            )
        }.sorted { lhs, rhs in
            if lhs.lower != rhs.lower { return lhs.lower < rhs.lower }
            return lhs.upper < rhs.upper
        }

        var merged: [CursorSelection] = []
        for cur in clamped {
            if let last = merged.last {
                let overlaps = cur.lower < last.upper || (cur.lower == last.upper && (cur.isEmpty || last.isEmpty))
                if overlaps {
                    let newLower = min(last.lower, cur.lower)
                    let newUpper = max(last.upper, cur.upper)
                    let forward = cur.head >= cur.anchor
                    merged[merged.count - 1] = forward
                        ? CursorSelection(anchor: newLower, head: newUpper)
                        : CursorSelection(anchor: newUpper, head: newLower)
                } else {
                    merged.append(cur)
                }
            } else {
                merged.append(cur)
            }
        }
        return merged
    }

    public static func lineAndColumn(at utf16Offset: Int, in text: String) -> (line: Int, column: Int) {
        let ns = text as NSString
        let safeOffset = max(0, min(utf16Offset, ns.length))
        var line = 1
        var lineStart = 0
        var idx = 0
        while idx < safeOffset {
            if ns.character(at: idx) == 10 { // '\n'
                line += 1
                lineStart = idx + 1
            }
            idx += 1
        }
        return (line, (safeOffset - lineStart) + 1)
    }

    public static func offset(forLine targetLine: Int, column targetColumn: Int = 1, in text: String) -> Int {
        let ns = text as NSString
        let clampedLine = max(1, targetLine)
        var currentLine = 1
        var idx = 0
        while idx < ns.length && currentLine < clampedLine {
            if ns.character(at: idx) == 10 {
                currentLine += 1
            }
            idx += 1
        }
        let lineRange = ns.lineRange(for: NSRange(location: min(idx, ns.length), length: 0))
        var lineLength = lineRange.length
        if lineLength > 0 && ns.character(at: lineRange.location + lineLength - 1) == 10 {
            lineLength -= 1
        }
        let colOffset = max(0, min(targetColumn - 1, lineLength))
        return lineRange.location + colOffset
    }

    public static func wordRange(at utf16Offset: Int, in text: String) -> NSRange {
        let ns = text as NSString
        guard ns.length > 0 else { return NSRange(location: 0, length: 0) }
        let safe = max(0, min(utf16Offset, ns.length))

        func isWordChar(_ ch: unichar) -> Bool {
            if ch == 95 { return true } // '_'
            guard let scalar = UnicodeScalar(ch) else { return false }
            return CharacterSet.alphanumerics.contains(scalar)
        }

        var pos = safe
        if pos == ns.length || !isWordChar(ns.character(at: pos)) {
            if pos > 0 && isWordChar(ns.character(at: pos - 1)) {
                pos -= 1
            } else {
                return NSRange(location: safe, length: 0)
            }
        }

        var start = pos
        while start > 0 && isWordChar(ns.character(at: start - 1)) {
            start -= 1
        }
        var end = pos + 1
        while end < ns.length && isWordChar(ns.character(at: end)) {
            end += 1
        }
        return NSRange(location: start, length: end - start)
    }

    // MARK: - Sublime Multi-Cursor Commands

    /// Sublime `⌘D`: if cursor has empty selection, select word under cursor;
    /// otherwise find next occurrence of the selected text and append it as a new cursor.
    public static func selectNextOccurrence(in text: String, cursors: [CursorSelection]) -> [CursorSelection] {
        let ns = text as NSString
        var current = normalize(cursors, textLength: ns.length)
        guard let last = current.last else { return current }

        // If all cursors are empty, expand each to its surrounding word
        if current.allSatisfy({ $0.isEmpty }) {
            let expanded = current.map { cur -> CursorSelection in
                let wr = wordRange(at: cur.head, in: text)
                return wr.length > 0 ? CursorSelection(range: wr) : cur
            }
            return normalize(expanded, textLength: ns.length)
        }

        let needle = ns.substring(with: last.nsRange)
        guard !needle.isEmpty else { return current }

        let existingRanges = Set(current.map { $0.nsRange })

        // Search forward from end of last selection, wrapping around to start
        let searchAfterStart = last.upper
        let afterRange = NSRange(location: searchAfterStart, length: ns.length - searchAfterStart)
        if let found = findNextUnselected(needle: needle, in: ns, searchRange: afterRange, excluding: existingRanges) {
            current.append(CursorSelection(range: found))
            return normalize(current, textLength: ns.length)
        }

        let beforeRange = NSRange(location: 0, length: last.lower)
        if let found = findNextUnselected(needle: needle, in: ns, searchRange: beforeRange, excluding: existingRanges) {
            current.append(CursorSelection(range: found))
            return normalize(current, textLength: ns.length)
        }

        return current
    }

    private static func findNextUnselected(
        needle: String,
        in ns: NSString,
        searchRange: NSRange,
        excluding: Set<NSRange>
    ) -> NSRange? {
        var cursor = searchRange.location
        let end = searchRange.location + searchRange.length
        while cursor < end {
            let range = ns.range(of: needle, options: [], range: NSRange(location: cursor, length: end - cursor))
            if range.location == NSNotFound { return nil }
            if !excluding.contains(range) {
                return range
            }
            cursor = range.location + max(1, range.length)
        }
        return nil
    }

    /// Sublime `⌃⌘G`: Select all occurrences of current selection (or word under cursor).
    public static func selectAllOccurrences(in text: String, cursors: [CursorSelection]) -> [CursorSelection] {
        let ns = text as NSString
        let normalized = normalize(cursors, textLength: ns.length)
        guard let primary = normalized.first else { return normalized }

        let targetRange = primary.isEmpty ? wordRange(at: primary.head, in: text) : primary.nsRange
        guard targetRange.length > 0 else { return normalized }

        let needle = ns.substring(with: targetRange)
        var found: [CursorSelection] = []
        var loc = 0
        while loc < ns.length {
            let r = ns.range(of: needle, options: [], range: NSRange(location: loc, length: ns.length - loc))
            if r.location == NSNotFound { break }
            found.append(CursorSelection(range: r))
            loc = r.location + max(1, r.length)
        }
        return found.isEmpty ? normalized : found
    }

    /// Sublime `⇧⌘L`: Split a multi-line selection into one cursor at the end of each line.
    public static func splitSelectionIntoLines(in text: String, cursors: [CursorSelection]) -> [CursorSelection] {
        let ns = text as NSString
        let normalized = normalize(cursors, textLength: ns.length)
        var result: [CursorSelection] = []

        for cur in normalized {
            if cur.isEmpty {
                result.append(cur)
                continue
            }
            var pos = cur.lower
            let end = cur.upper
            while pos <= end {
                let lineRange = ns.lineRange(for: NSRange(location: min(pos, ns.length), length: 0))
                var lineContentEnd = lineRange.location + lineRange.length
                if lineContentEnd > lineRange.location && ns.character(at: lineContentEnd - 1) == 10 {
                    lineContentEnd -= 1
                }
                let caret = min(lineContentEnd, end)
                result.append(CursorSelection(caret: caret))
                let nextStart = lineRange.location + lineRange.length
                if nextStart <= pos || nextStart >= end { break }
                pos = nextStart
            }
        }
        return normalize(result, textLength: ns.length)
    }

    /// Sublime `⌃⇧↑` / `⌃⇧↓`: Add a cursor on the adjacent line at the same column.
    public static func addCursorVertically(in text: String, cursors: [CursorSelection], deltaLines: Int) -> [CursorSelection] {
        let ns = text as NSString
        var normalized = normalize(cursors, textLength: ns.length)
        guard let anchorCursor = (deltaLines < 0 ? normalized.first : normalized.last) else {
            return normalized
        }
        let lc = lineAndColumn(at: anchorCursor.head, in: text)
        let targetLine = lc.line + deltaLines
        guard targetLine >= 1 else { return normalized }
        let newOffset = offset(forLine: targetLine, column: lc.column, in: text)
        let newCursor = CursorSelection(caret: newOffset)
        if !normalized.contains(newCursor) {
            normalized.append(newCursor)
        }
        return normalize(normalized, textLength: ns.length)
    }

    /// Toggle a cursor at a clicked UTF-16 offset (`⌘`-click or `⌥`-click).
    public static func toggleCursor(at utf16Offset: Int, in text: String, cursors: [CursorSelection]) -> [CursorSelection] {
        let ns = text as NSString
        var normalized = normalize(cursors, textLength: ns.length)
        let clamped = max(0, min(utf16Offset, ns.length))

        if normalized.count > 1, let idx = normalized.firstIndex(where: { $0.lower <= clamped && clamped <= $0.upper }) {
            normalized.remove(at: idx)
            return normalized
        }
        normalized.append(CursorSelection(caret: clamped))
        return normalize(normalized, textLength: ns.length)
    }

    // MARK: - Simultaneous Multi-Cursor Edits

    /// Insert text at every cursor. If inserted text has newline count matching cursor count,
    /// distribute one line per cursor (Sublime multi-cursor paste!).
    public static func insertText(_ insertion: String, in text: String, cursors: [CursorSelection]) -> MultiCursorEditResult {
        let mutable = NSMutableString(string: text)
        let ordered = normalize(cursors, textLength: mutable.length)

        let perCursorStrings: [String]
        if ordered.count > 1 && insertion.contains("\n") {
            let lines = insertion.components(separatedBy: "\n")
            if lines.count == ordered.count {
                perCursorStrings = lines
            } else {
                perCursorStrings = Array(repeating: insertion, count: ordered.count)
            }
        } else {
            perCursorStrings = Array(repeating: insertion, count: ordered.count)
        }

        var updated: [CursorSelection] = Array(repeating: CursorSelection(caret: 0), count: ordered.count)
        var cumulativeDelta = 0

        // Compute new cursor positions forward, apply edits in reverse
        for i in 0..<ordered.count {
            let cur = ordered[i]
            let piece = perCursorStrings[i]
            let pieceLen = (piece as NSString).length
            let newPos = cur.lower + cumulativeDelta + pieceLen
            updated[i] = CursorSelection(caret: newPos)
            cumulativeDelta += (pieceLen - cur.length)
        }

        for i in stride(from: ordered.count - 1, through: 0, by: -1) {
            mutable.replaceCharacters(in: ordered[i].nsRange, with: perCursorStrings[i])
        }

        return MultiCursorEditResult(
            text: mutable as String,
            cursors: normalize(updated, textLength: mutable.length)
        )
    }

    public static func deleteBackward(in text: String, cursors: [CursorSelection]) -> MultiCursorEditResult {
        let mutable = NSMutableString(string: text)
        let ordered = normalize(cursors, textLength: mutable.length)

        var deleteRanges: [NSRange] = []
        deleteRanges.reserveCapacity(ordered.count)
        for cur in ordered {
            if !cur.isEmpty {
                deleteRanges.append(cur.nsRange)
            } else if cur.lower > 0 {
                let prevRange = mutable.rangeOfComposedCharacterSequence(at: cur.lower - 1)
                deleteRanges.append(prevRange)
            } else {
                deleteRanges.append(NSRange(location: 0, length: 0))
            }
        }

        var updated: [CursorSelection] = []
        var cumulativeDelta = 0
        for r in deleteRanges {
            updated.append(CursorSelection(caret: r.location + cumulativeDelta))
            cumulativeDelta -= r.length
        }

        for r in deleteRanges.reversed() where r.length > 0 {
            mutable.deleteCharacters(in: r)
        }

        return MultiCursorEditResult(
            text: mutable as String,
            cursors: normalize(updated, textLength: mutable.length)
        )
    }

    public static func deleteForward(in text: String, cursors: [CursorSelection]) -> MultiCursorEditResult {
        let mutable = NSMutableString(string: text)
        let ordered = normalize(cursors, textLength: mutable.length)

        var deleteRanges: [NSRange] = []
        for cur in ordered {
            if !cur.isEmpty {
                deleteRanges.append(cur.nsRange)
            } else if cur.lower < mutable.length {
                let nextRange = mutable.rangeOfComposedCharacterSequence(at: cur.lower)
                deleteRanges.append(nextRange)
            } else {
                deleteRanges.append(NSRange(location: cur.lower, length: 0))
            }
        }

        var updated: [CursorSelection] = []
        var cumulativeDelta = 0
        for r in deleteRanges {
            updated.append(CursorSelection(caret: r.location + cumulativeDelta))
            cumulativeDelta -= r.length
        }

        for r in deleteRanges.reversed() where r.length > 0 {
            mutable.deleteCharacters(in: r)
        }

        return MultiCursorEditResult(
            text: mutable as String,
            cursors: normalize(updated, textLength: mutable.length)
        )
    }

    public static func moveCursors(
        _ direction: CursorMoveDirection,
        extendingSelection: Bool,
        in text: String,
        cursors: [CursorSelection]
    ) -> [CursorSelection] {
        let ns = text as NSString
        let ordered = normalize(cursors, textLength: ns.length)

        let moved = ordered.map { cur -> CursorSelection in
            let newHead: Int
            switch direction {
            case .left:
                if !extendingSelection && !cur.isEmpty {
                    newHead = cur.lower
                } else if cur.head > 0 {
                    newHead = ns.rangeOfComposedCharacterSequence(at: cur.head - 1).location
                } else {
                    newHead = 0
                }
            case .right:
                if !extendingSelection && !cur.isEmpty {
                    newHead = cur.upper
                } else if cur.head < ns.length {
                    let r = ns.rangeOfComposedCharacterSequence(at: cur.head)
                    newHead = r.location + r.length
                } else {
                    newHead = ns.length
                }
            case .up:
                let lc = lineAndColumn(at: cur.head, in: text)
                newHead = lc.line > 1 ? offset(forLine: lc.line - 1, column: lc.column, in: text) : 0
            case .down:
                let lc = lineAndColumn(at: cur.head, in: text)
                newHead = offset(forLine: lc.line + 1, column: lc.column, in: text)
            case .lineStart:
                let lineRange = ns.lineRange(for: NSRange(location: cur.head, length: 0))
                newHead = lineRange.location
            case .lineEnd:
                let lineRange = ns.lineRange(for: NSRange(location: cur.head, length: 0))
                var end = lineRange.location + lineRange.length
                if end > lineRange.location && ns.character(at: end - 1) == 10 {
                    end -= 1
                }
                newHead = end
            case .wordLeft:
                newHead = moveWordLeft(from: cur.head, in: ns)
            case .wordRight:
                newHead = moveWordRight(from: cur.head, in: ns)
            }

            if extendingSelection {
                return CursorSelection(anchor: cur.anchor, head: newHead)
            } else {
                return CursorSelection(caret: newHead)
            }
        }

        return normalize(moved, textLength: ns.length)
    }

    private static func isWordCharacter(_ ch: unichar) -> Bool {
        if ch == 95 { return true }
        guard let scalar = UnicodeScalar(ch) else { return false }
        return CharacterSet.alphanumerics.contains(scalar)
    }

    private static func moveWordLeft(from index: Int, in ns: NSString) -> Int {
        var i = max(0, min(index, ns.length))
        while i > 0 && !isWordCharacter(ns.character(at: i - 1)) { i -= 1 }
        while i > 0 && isWordCharacter(ns.character(at: i - 1)) { i -= 1 }
        return i
    }

    private static func moveWordRight(from index: Int, in ns: NSString) -> Int {
        var i = max(0, min(index, ns.length))
        while i < ns.length && !isWordCharacter(ns.character(at: i)) { i += 1 }
        while i < ns.length && isWordCharacter(ns.character(at: i)) { i += 1 }
        return i
    }

    // MARK: - Sublime Line Operations

    /// Sublime `⇧⌘D`: Duplicate active line(s) or selection(s).
    public static func duplicateLines(in text: String, cursors: [CursorSelection]) -> MultiCursorEditResult {
        let mutable = NSMutableString(string: text)
        let ordered = normalize(cursors, textLength: mutable.length)
        var updated: [CursorSelection] = []
        var delta = 0

        for cur in ordered {
            if !cur.isEmpty {
                let adjRange = NSRange(location: cur.lower + delta, length: cur.length)
                let slice = mutable.substring(with: adjRange)
                mutable.insert(slice, at: adjRange.location + adjRange.length)
                let newStart = adjRange.location + adjRange.length
                updated.append(CursorSelection(anchor: newStart, head: newStart + (slice as NSString).length))
                delta += (slice as NSString).length
            } else {
                let adjLoc = cur.head + delta
                let lineRange = mutable.lineRange(for: NSRange(location: adjLoc, length: 0))
                let lineStr = mutable.substring(with: lineRange)
                let insertion: String
                if lineStr.hasSuffix("\n") {
                    insertion = lineStr
                    mutable.insert(insertion, at: lineRange.location + lineRange.length)
                    updated.append(CursorSelection(caret: adjLoc + (insertion as NSString).length))
                    delta += (insertion as NSString).length
                } else {
                    insertion = "\n" + lineStr
                    mutable.insert(insertion, at: lineRange.location + lineRange.length)
                    updated.append(CursorSelection(caret: adjLoc + (insertion as NSString).length))
                    delta += (insertion as NSString).length
                }
            }
        }

        return MultiCursorEditResult(text: mutable as String, cursors: normalize(updated, textLength: mutable.length))
    }

    /// Sublime `⌘/`: Toggle line comments on every line touched by cursors.
    public static func toggleComment(in text: String, cursors: [CursorSelection], prefix: String) -> MultiCursorEditResult {
        let ns = text as NSString
        let ordered = normalize(cursors, textLength: ns.length)

        // Gather unique line start indices touched by cursors
        var lineRanges: [NSRange] = []
        var seenStarts = Set<Int>()
        for cur in ordered {
            var pos = cur.lower
            let end = max(cur.lower, cur.upper - (cur.length > 0 ? 1 : 0))
            while pos <= end && pos <= ns.length {
                let lr = ns.lineRange(for: NSRange(location: min(pos, ns.length), length: 0))
                if !seenStarts.contains(lr.location) {
                    seenStarts.insert(lr.location)
                    lineRanges.append(lr)
                }
                let next = lr.location + lr.length
                if next <= pos || next > end { break }
                pos = next
            }
        }
        lineRanges.sort { $0.location < $1.location }
        guard !lineRanges.isEmpty else { return MultiCursorEditResult(text: text, cursors: ordered) }

        // Determine whether all non-empty lines already start with the comment prefix
        let allCommented = lineRanges.allSatisfy { lr in
            let line = ns.substring(with: lr).trimmingCharacters(in: .whitespaces)
            return line.isEmpty || line.hasPrefix(prefix)
        }

        let mutable = NSMutableString(string: text)
        var lineDeltas: [(location: Int, delta: Int)] = []

        for lr in lineRanges.reversed() {
            let line = mutable.substring(with: lr)
            let trimmedLeading = line.prefix(while: { $0 == " " || $0 == "\t" })
            let indentLen = (String(trimmedLeading) as NSString).length
            let rest = String(line.dropFirst(trimmedLeading.count))

            if allCommented {
                if rest.hasPrefix(prefix + " ") {
                    let removeLen = (prefix as NSString).length + 1
                    mutable.deleteCharacters(in: NSRange(location: lr.location + indentLen, length: removeLen))
                    lineDeltas.append((lr.location + indentLen, -removeLen))
                } else if rest.hasPrefix(prefix) {
                    let removeLen = (prefix as NSString).length
                    mutable.deleteCharacters(in: NSRange(location: lr.location + indentLen, length: removeLen))
                    lineDeltas.append((lr.location + indentLen, -removeLen))
                }
            } else {
                let insertStr = prefix + " "
                mutable.insert(insertStr, at: lr.location + indentLen)
                lineDeltas.append((lr.location + indentLen, (insertStr as NSString).length))
            }
        }

        // Shift cursors according to applied line deltas
        let updatedCursors = ordered.map { cur -> CursorSelection in
            var newAnchor = cur.anchor
            var newHead = cur.head
            for d in lineDeltas {
                if d.location <= cur.anchor { newAnchor += d.delta }
                if d.location <= cur.head { newHead += d.delta }
            }
            return CursorSelection(anchor: newAnchor, head: newHead)
        }

        return MultiCursorEditResult(
            text: mutable as String,
            cursors: normalize(updatedCursors, textLength: mutable.length)
        )
    }

    /// Sublime `⌃⌘↑` / `⌃⌘↓`: Move the active line up or down by one line.
    public static func moveLines(in text: String, cursors: [CursorSelection], up: Bool) -> MultiCursorEditResult {
        var lines = text.components(separatedBy: "\n")
        guard lines.count > 1, let first = cursors.first else {
            return MultiCursorEditResult(text: text, cursors: cursors)
        }
        let lc = lineAndColumn(at: first.head, in: text)
        let idx = lc.line - 1
        let targetIdx = up ? idx - 1 : idx + 1
        guard idx >= 0 && idx < lines.count && targetIdx >= 0 && targetIdx < lines.count else {
            return MultiCursorEditResult(text: text, cursors: cursors)
        }
        lines.swapAt(idx, targetIdx)
        let newText = lines.joined(separator: "\n")
        let newOffset = offset(forLine: targetIdx + 1, column: lc.column, in: newText)
        return MultiCursorEditResult(text: newText, cursors: [CursorSelection(caret: newOffset)])
    }
}
