import AppKit
import Foundation

// MARK: - Word Document Model

public struct ParsedWordDocument {
    public let attributedString: NSAttributedString
    public let plainText: String
    public let wordCount: Int
    public let isLegacyDoc: Bool
    public let errorMessage: String?

    public init(
        attributedString: NSAttributedString,
        plainText: String,
        wordCount: Int,
        isLegacyDoc: Bool,
        errorMessage: String? = nil
    ) {
        self.attributedString = attributedString
        self.plainText = plainText
        self.wordCount = wordCount
        self.isLegacyDoc = isLegacyDoc
        self.errorMessage = errorMessage
    }
}

// MARK: - Excel Workbook Model

public struct ExcelCellStyleInfo: Sendable, Equatable {
    public var isBold: Bool
    public var fillHex: String?
    public var textColorHex: String?

    public init(isBold: Bool = false, fillHex: String? = nil, textColorHex: String? = nil) {
        self.isBold = isBold
        self.fillHex = fillHex
        self.textColorHex = textColorHex
    }

    public var isEmpty: Bool {
        !isBold && fillHex == nil && textColorHex == nil
    }
}

public struct ExcelColumnStats: Sendable, Equatable {
    public let nonEmptyCount: Int
    public let numericCount: Int
    public let sum: Double
    public let average: Double
    public let min: Double
    public let max: Double

    public init(
        nonEmptyCount: Int,
        numericCount: Int,
        sum: Double,
        average: Double,
        min: Double,
        max: Double
    ) {
        self.nonEmptyCount = nonEmptyCount
        self.numericCount = numericCount
        self.sum = sum
        self.average = average
        self.min = min
        self.max = max
    }
}

public struct ParsedExcelSheet: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let relativePath: String
    public var rows: [[String]]
    public var columnCount: Int
    /// Keyed `"rowIdx:colIdx"` (0-based into `rows`). Stores formula body without leading `"="`.
    public var formulas: [String: String]
    /// Formula keys edited in Sable so save omits stale cached `<v>` and Excel recalculates cleanly.
    public var editedFormulaKeys: Set<String>
    /// Keyed `"rowIdx:colIdx"` (0-based into `rows`). Stores bold/fill/text color from `xl/styles.xml`.
    public var cellStyles: [String: ExcelCellStyleInfo]
    /// Keyed `"rowIdx:colIdx"`. Preserves raw OOXML `s="..."` style index across row/col shifts on save.
    public var xmlStyleIndices: [String: String]
    /// Workbook XF style indices that represent dates (so ISO `YYYY-MM-DD` saves back as Excel serials).
    public var dateStyleIndices: Set<Int>
    /// Auto-computed suggested column widths (72...320 pt) based on content and `<cols>` hints.
    public var suggestedWidths: [CGFloat]

    public init(
        id: String,
        name: String,
        relativePath: String = "",
        rows: [[String]],
        columnCount: Int,
        formulas: [String: String] = [:],
        editedFormulaKeys: Set<String> = [],
        cellStyles: [String: ExcelCellStyleInfo] = [:],
        xmlStyleIndices: [String: String] = [:],
        dateStyleIndices: Set<Int> = [],
        suggestedWidths: [CGFloat] = []
    ) {
        self.id = id
        self.name = name
        self.relativePath = relativePath
        self.rows = rows
        self.columnCount = columnCount
        self.formulas = formulas
        self.editedFormulaKeys = editedFormulaKeys
        self.cellStyles = cellStyles
        self.xmlStyleIndices = xmlStyleIndices
        self.dateStyleIndices = dateStyleIndices
        self.suggestedWidths = suggestedWidths
    }

    public static func cellKey(row: Int, col: Int) -> String {
        "\(row):\(col)"
    }
}

public struct ParsedExcelWorkbook: Sendable, Equatable {
    public let sheets: [ParsedExcelSheet]
    public let isLegacyXLS: Bool
    public let errorMessage: String?

    public init(sheets: [ParsedExcelSheet], isLegacyXLS: Bool, errorMessage: String? = nil) {
        self.sheets = sheets
        self.isLegacyXLS = isLegacyXLS
        self.errorMessage = errorMessage
    }
}

// MARK: - Office Document Engine

public enum OfficeDocumentEngine {

    // MARK: Word (.docx / .doc)

    public static func loadWordDocument(from url: URL) -> ParsedWordDocument {
        let ext = url.pathExtension.lowercased()
        let isLegacy = (ext == "doc")
        let docType: NSAttributedString.DocumentType = isLegacy ? .docFormat : .officeOpenXML

        do {
            let data = try Data(contentsOf: url)
            let attr = try NSAttributedString(
                data: data,
                options: [.documentType: docType],
                documentAttributes: nil
            )
            let plain = attr.string
            let words = TextTransformEngine.wordCount(in: plain)
            return ParsedWordDocument(
                attributedString: attr,
                plainText: plain,
                wordCount: words,
                isLegacyDoc: isLegacy,
                errorMessage: nil
            )
        } catch {
            return ParsedWordDocument(
                attributedString: NSAttributedString(string: ""),
                plainText: "",
                wordCount: 0,
                isLegacyDoc: isLegacy,
                errorMessage: error.localizedDescription
            )
        }
    }

    /// Adapts default dark/black text runs in a Word NSAttributedString so they remain
    /// crisp and legible on dark Sable themes while preserving intentional accent/colored text.
    public static func themeAdaptedAttributedString(
        _ source: NSAttributedString,
        theme: EditorTheme
    ) -> NSAttributedString {
        guard source.length > 0 else { return source }
        let mutable = NSMutableAttributedString(attributedString: source)
        let fullRange = NSRange(location: 0, length: mutable.length)

        if theme.isDark {
            let lightText = NSColor(hex: theme.primaryTextHex)
            mutable.enumerateAttribute(.foregroundColor, in: fullRange, options: []) { value, range, _ in
                if let color = value as? NSColor {
                    if let rgb = color.usingColorSpace(.sRGB) {
                        let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
                        let saturation = max(rgb.redComponent, rgb.greenComponent, rgb.blueComponent) - min(rgb.redComponent, rgb.greenComponent, rgb.blueComponent)
                        // Remap neutral dark/black text to theme primary text; preserve colored spans
                        if luminance < 0.25 && saturation < 0.15 {
                            mutable.addAttribute(.foregroundColor, value: lightText, range: range)
                        }
                    }
                } else {
                    mutable.addAttribute(.foregroundColor, value: lightText, range: range)
                }
            }
            // Clear opaque white paragraph background highlights on dark mode
            mutable.enumerateAttribute(.backgroundColor, in: fullRange, options: []) { value, range, _ in
                if let bg = value as? NSColor, let rgb = bg.usingColorSpace(.sRGB) {
                    let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
                    let saturation = max(rgb.redComponent, rgb.greenComponent, rgb.blueComponent) - min(rgb.redComponent, rgb.greenComponent, rgb.blueComponent)
                    if luminance > 0.92 && saturation < 0.08 {
                        mutable.removeAttribute(.backgroundColor, range: range)
                    }
                }
            }
        }

        return mutable
    }

    // MARK: Excel (.xlsx / .xls)

    public static func loadExcelWorkbook(from url: URL) -> ParsedExcelWorkbook {
        let ext = url.pathExtension.lowercased()
        if ext == "xls" {
            return ParsedExcelWorkbook(sheets: [], isLegacyXLS: true, errorMessage: nil)
        }

        let fm = FileManager.default
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sable-xlsx-\(UUID().uuidString)", isDirectory: true)

        do {
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        } catch {
            return ParsedExcelWorkbook(sheets: [], isLegacyXLS: false, errorMessage: "Could not create temp workspace: \(error.localizedDescription)")
        }
        defer { try? fm.removeItem(at: tempDir) }

        // Extract OOXML archive using built-in macOS /usr/bin/unzip
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-qq", "-o", url.path, "-d", tempDir.path]
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()

        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return ParsedExcelWorkbook(sheets: [], isLegacyXLS: false, errorMessage: "Failed to unpack .xlsx archive: \(error.localizedDescription)")
        }

        guard proc.terminationStatus == 0 || proc.terminationStatus == 1 else {
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "Invalid .xlsx archive"
            return ParsedExcelWorkbook(sheets: [], isLegacyXLS: false, errorMessage: errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let sharedStrings = parseSharedStrings(in: tempDir)
        let styleTable = parseWorkbookStyles(in: tempDir)
        let sheetDescriptors = parseWorkbookSheets(in: tempDir)

        guard !sheetDescriptors.isEmpty else {
            return ParsedExcelWorkbook(sheets: [], isLegacyXLS: false, errorMessage: "No worksheets found in workbook.")
        }

        var sheets: [ParsedExcelSheet] = []
        for (idx, desc) in sheetDescriptors.enumerated() {
            let sheetURL = tempDir.appendingPathComponent(desc.relativePath)
            guard fm.fileExists(atPath: sheetURL.path) else { continue }
            let parsed = parseWorksheet(
                at: sheetURL,
                sharedStrings: sharedStrings,
                styleTable: styleTable
            )
            sheets.append(ParsedExcelSheet(
                id: "\(idx)-\(desc.name)",
                name: desc.name,
                relativePath: desc.relativePath,
                rows: parsed.rows,
                columnCount: parsed.columnCount,
                formulas: parsed.formulas,
                editedFormulaKeys: [],
                cellStyles: parsed.cellStyles,
                xmlStyleIndices: parsed.xmlStyleIndices,
                dateStyleIndices: styleTable.dateXFIndices,
                suggestedWidths: parsed.suggestedWidths
            ))
        }

        return ParsedExcelWorkbook(sheets: sheets, isLegacyXLS: false, errorMessage: nil)
    }

    /// Serializes a sheet's rows into RFC-4180 CSV for 1-click export into a new editable tab.
    public static func serializeCSV(rows: [[String]]) -> String {
        rows.map { row in
            row.map { field in
                if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
                    let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
                    return "\"\(escaped)\""
                }
                return field
            }.joined(separator: ",")
        }.joined(separator: "\n")
    }

    /// Serializes rows into TSV (tab-separated) for clean clipboard paste into Excel, Numbers, or Google Sheets.
    public static func serializeTSV(rows: [[String]]) -> String {
        rows.map { row in
            row.map { field in
                field.replacingOccurrences(of: "\t", with: " ")
                    .replacingOccurrences(of: "\r\n", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
            }.joined(separator: "\t")
        }.joined(separator: "\n")
    }

    /// Converts a zero-based column index back into an Excel column letter (0 -> "A", 2 -> "C", 26 -> "AA").
    public static func columnLetter(fromIndex index: Int) -> String {
        var n = index + 1
        var letters = ""
        while n > 0 {
            let rem = (n - 1) % 26
            if let scalar = UnicodeScalar(65 + rem) {
                letters = String(scalar) + letters
            }
            n = (n - 1) / 26
        }
        return letters
    }

    /// Saves modified sheets back into an existing `.xlsx` archive by patching only the edited worksheet XMLs
    /// in place, preserving untouched sheets, styles, themes, column widths, and charts.
    public static func saveExcelWorkbook(
        sheets: [ParsedExcelSheet],
        modifiedSheetIDs: Set<String>,
        to url: URL
    ) throws {
        let fm = FileManager.default
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sable-xlsx-save-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        // 1. Unpack original .xlsx archive
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-qq", "-o", url.path, "-d", tempDir.path]
        unzip.standardOutput = Pipe()
        unzip.standardError = Pipe()
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 || unzip.terminationStatus == 1 else {
            throw NSError(domain: "SableOffice", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to unpack original .xlsx archive."])
        }

        // 2. Patch only modified worksheet XML files in place
        for sheet in sheets where modifiedSheetIDs.contains(sheet.id) && !sheet.relativePath.isEmpty {
            let sheetURL = tempDir.appendingPathComponent(sheet.relativePath)
            guard fm.fileExists(atPath: sheetURL.path) else { continue }
            try patchWorksheetXML(at: sheetURL, withSheet: sheet)
        }

        // 2b. Remove stale xl/calcChain.xml so Microsoft Excel rebuilds formula dependencies cleanly with no repair alert
        removeCalcChainIfPresent(in: tempDir)

        // 3. Re-zip into a temporary .xlsx and atomically replace target
        let tempZip = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sable-xlsx-out-\(UUID().uuidString).xlsx")
        defer { try? fm.removeItem(at: tempZip) }

        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = tempDir
        zip.arguments = ["-qr", tempZip.path, "."]
        zip.standardOutput = Pipe()
        zip.standardError = Pipe()
        try zip.run()
        zip.waitUntilExit()
        guard zip.terminationStatus == 0 else {
            throw NSError(domain: "SableOffice", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to re-package .xlsx archive."])
        }

        let newData = try Data(contentsOf: tempZip)
        try newData.write(to: url, options: .atomic)
    }

    private static func patchWorksheetXML(at url: URL, withSheet sheet: ParsedExcelSheet) throws {
        let rows = sheet.rows
        let doc = try XMLDocument(contentsOf: url, options: [.nodePreserveWhitespace])
        guard let rootEl = doc.rootElement(),
              let sheetData = descendants(of: rootEl, matchingLocalName: "sheetData").first else {
            throw NSError(domain: "SableOffice", code: 3, userInfo: [NSLocalizedDescriptionKey: "Worksheet is missing <sheetData>."])
        }

        // Preserve existing style indices (`s="..."`) by cell ref as fallback when `xmlStyleIndices` is empty
        var existingCellStyles: [String: String] = [:]
        if sheet.xmlStyleIndices.isEmpty {
            for rowEl in (sheetData.children ?? []).compactMap({ $0 as? XMLElement }) where localName(of: rowEl) == "row" {
                for cellEl in (rowEl.children ?? []).compactMap({ $0 as? XMLElement }) where localName(of: cellEl) == "c" {
                    if let ref = attributeValue(cellEl, localName: "r"),
                       let style = attributeValue(cellEl, localName: "s") {
                        existingCellStyles[ref] = style
                    }
                }
            }
        }

        // Rebuild <sheetData> cleanly while preserving shifted styles, date serials, and <f> formulas
        sheetData.setChildren(nil)
        for (rowIdx, row) in rows.enumerated() {
            let rowNumber = rowIdx + 1
            let rowEl = XMLElement(name: "row")
            rowEl.addAttribute(XMLNode.attribute(withName: "r", stringValue: "\(rowNumber)") as! XMLNode)
            var rowHasCells = false

            for (colIdx, rawVal) in row.enumerated() {
                let ref = "\(columnLetter(fromIndex: colIdx))\(rowNumber)"
                let key = ParsedExcelSheet.cellKey(row: rowIdx, col: colIdx)
                let styleStr = sheet.xmlStyleIndices.isEmpty ? existingCellStyles[ref] : sheet.xmlStyleIndices[key]

                let explicitFormula: String? = {
                    if let f = sheet.formulas[key], !f.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return f
                    }
                    if rawVal.hasPrefix("="), rawVal.count > 1 {
                        return String(rawVal.dropFirst())
                    }
                    return nil
                }()

                if rawVal.isEmpty && explicitFormula == nil && styleStr == nil {
                    continue
                }

                let cellEl = XMLElement(name: "c")
                cellEl.addAttribute(XMLNode.attribute(withName: "r", stringValue: ref) as! XMLNode)
                if let styleStr {
                    cellEl.addAttribute(XMLNode.attribute(withName: "s", stringValue: styleStr) as! XMLNode)
                }

                if let formulaBody = explicitFormula {
                    let fEl = XMLElement(name: "f", stringValue: formulaBody)
                    cellEl.addChild(fEl)
                    // Preserve cached value for untouched formulas; omit for newly edited formulas so Excel recalculates
                    let isEditedFormula = sheet.editedFormulaKeys.contains(key) || rawVal.hasPrefix("=")
                    if !isEditedFormula && !rawVal.isEmpty {
                        if let styleIdx = styleStr.flatMap(Int.init),
                           sheet.dateStyleIndices.contains(styleIdx),
                           let serial = excelSerialDate(fromISO: rawVal) {
                            cellEl.addChild(XMLElement(name: "v", stringValue: "\(serial)"))
                        } else if rawVal == "TRUE" || rawVal == "FALSE" {
                            cellEl.addAttribute(XMLNode.attribute(withName: "t", stringValue: "b") as! XMLNode)
                            cellEl.addChild(XMLElement(name: "v", stringValue: rawVal == "TRUE" ? "1" : "0"))
                        } else if isPlainExcelNumber(rawVal) {
                            cellEl.addChild(XMLElement(name: "v", stringValue: rawVal))
                        } else {
                            cellEl.addAttribute(XMLNode.attribute(withName: "t", stringValue: "str") as! XMLNode)
                            cellEl.addChild(XMLElement(name: "v", stringValue: rawVal))
                        }
                    }
                } else if rawVal.isEmpty {
                    // Keep styled empty cell
                } else if let styleIdx = styleStr.flatMap(Int.init),
                          sheet.dateStyleIndices.contains(styleIdx),
                          let serial = excelSerialDate(fromISO: rawVal) {
                    // Preserve real Excel numeric serial dates on date-styled cells
                    cellEl.addChild(XMLElement(name: "v", stringValue: "\(serial)"))
                } else if rawVal == "TRUE" || rawVal == "FALSE" {
                    cellEl.addAttribute(XMLNode.attribute(withName: "t", stringValue: "b") as! XMLNode)
                    let v = XMLElement(name: "v", stringValue: rawVal == "TRUE" ? "1" : "0")
                    cellEl.addChild(v)
                } else if isPlainExcelNumber(rawVal) {
                    let v = XMLElement(name: "v", stringValue: rawVal)
                    cellEl.addChild(v)
                } else {
                    cellEl.addAttribute(XMLNode.attribute(withName: "t", stringValue: "inlineStr") as! XMLNode)
                    let isEl = XMLElement(name: "is")
                    let tEl = XMLElement(name: "t", stringValue: rawVal)
                    if rawVal.hasPrefix(" ") || rawVal.hasSuffix(" ") {
                        tEl.addAttribute(XMLNode.attribute(withName: "xml:space", stringValue: "preserve") as! XMLNode)
                    }
                    isEl.addChild(tEl)
                    cellEl.addChild(isEl)
                }

                rowEl.addChild(cellEl)
                rowHasCells = true
            }
            if rowHasCells {
                sheetData.addChild(rowEl)
            }
        }

        // Update <dimension ref="A1:..."/> if present
        if let dimEl = descendants(of: rootEl, matchingLocalName: "dimension").first,
           !rows.isEmpty {
            let maxCols = max(1, rows.map(\.count).max() ?? 1)
            let endRef = "\(columnLetter(fromIndex: maxCols - 1))\(rows.count)"
            dimEl.removeAttribute(forName: "ref")
            dimEl.addAttribute(XMLNode.attribute(withName: "ref", stringValue: "A1:\(endRef)") as! XMLNode)
        }

        let xmlData = doc.xmlData(options: [.nodeCompactEmptyElement])
        try xmlData.write(to: url, options: .atomic)
    }

    private static func removeCalcChainIfPresent(in root: URL) {
        let fm = FileManager.default
        let calcChainURL = root.appendingPathComponent("xl/calcChain.xml")
        guard fm.fileExists(atPath: calcChainURL.path) else { return }
        try? fm.removeItem(at: calcChainURL)

        let contentTypesURL = root.appendingPathComponent("[Content_Types].xml")
        if let ctDoc = try? XMLDocument(contentsOf: contentTypesURL, options: [.nodePreserveWhitespace]),
           let ctRoot = ctDoc.rootElement() {
            var changed = false
            for child in (ctRoot.children ?? []).reversed() {
                if let el = child as? XMLElement,
                   localName(of: el) == "Override",
                   let partName = attributeValue(el, localName: "PartName")?.lowercased(),
                   partName.contains("calcchain.xml") {
                    el.detach()
                    changed = true
                }
            }
            if changed {
                try? ctDoc.xmlData(options: [.nodeCompactEmptyElement]).write(to: contentTypesURL, options: .atomic)
            }
        }

        let relsURL = root.appendingPathComponent("xl/_rels/workbook.xml.rels")
        if let relDoc = try? XMLDocument(contentsOf: relsURL, options: [.nodePreserveWhitespace]),
           let relRoot = relDoc.rootElement() {
            var changed = false
            for child in (relRoot.children ?? []).reversed() {
                if let el = child as? XMLElement,
                   localName(of: el) == "Relationship",
                   let target = attributeValue(el, localName: "Target")?.lowercased(),
                   target.contains("calcchain.xml") {
                    el.detach()
                    changed = true
                }
            }
            if changed {
                try? relDoc.xmlData(options: [.nodeCompactEmptyElement]).write(to: relsURL, options: .atomic)
            }
        }
    }

    // MARK: - Excel Grid Helpers (Auto-Width, Stats, Paste)

    /// Computes comfortable column widths (72...320 pt) from header + sampled data rows.
    public static func autoColumnWidths(
        for rows: [[String]],
        columnCount: Int,
        xmlWidthHints: [Int: CGFloat] = [:]
    ) -> [CGFloat] {
        guard columnCount > 0 else { return [] }
        return (0..<columnCount).map { col in
            autoColumnWidth(for: rows, column: col, xmlWidthHint: xmlWidthHints[col])
        }
    }

    /// Computes a single column's auto-fit width (72...320 pt) from up to the first 150 rows.
    public static func autoColumnWidth(
        for rows: [[String]],
        column colIdx: Int,
        xmlWidthHint: CGFloat? = nil
    ) -> CGFloat {
        let sampleLimit = min(rows.count, 150)
        var maxChars: CGFloat = 0
        for r in 0..<sampleLimit {
            guard colIdx < rows[r].count else { continue }
            let val = rows[r][colIdx]
            if val.isEmpty { continue }
            let longestLine = val.split(separator: "\n", omittingEmptySubsequences: false).map(\.count).max() ?? val.count
            let weight: CGFloat = (r == 0) ? 7.8 : 7.2
            let est = CGFloat(longestLine) * weight + 28
            if est > maxChars {
                maxChars = est
            }
        }
        if maxChars == 0 {
            if let hint = xmlWidthHint {
                return max(72, min(320, hint))
            }
            return 110
        }
        return max(72, min(320, ceil(maxChars)))
    }

    /// Returns true if a cell's display value looks numeric (numbers, currency, percentages) for right-alignment.
    public static func isNumericDisplayValue(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if numericValueForStats(trimmed) != nil { return true }
        if trimmed.hasSuffix("%") {
            let withoutPct = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces)
            return numericValueForStats(withoutPct) != nil
        }
        return false
    }

    /// Parses a cell string as a Double for quick column statistics (handles commas and leading currency symbols).
    public static func numericValueForStats(_ raw: String) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        // Reject ISO dates (YYYY-MM-DD) or leading-zero IDs like "00123"
        if s.contains("/") || (s.filter({ $0 == "-" }).count >= 2) { return nil }

        var negative = false
        if s.hasPrefix("(") && s.hasSuffix(")") && s.count >= 3 {
            negative = true
            s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        if s.hasPrefix("-") {
            negative = !negative
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces)
        } else if s.hasPrefix("+") {
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces)
        }

        // Strip common currency prefixes
        for symbol in ["$", "€", "£", "¥", "₺"] {
            if s.hasPrefix(symbol) {
                s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces)
                break
            }
        }
        if s.hasPrefix("-") {
            negative = !negative
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces)
        }

        guard !s.isEmpty else { return nil }
        if s.count > 1 && s.hasPrefix("0") && !s.hasPrefix("0.") {
            return nil
        }
        // Only allow digits, commas, single dot, or scientific e/E with optional sign
        let cleaned = s.replacingOccurrences(of: ",", with: "")
        guard let value = Double(cleaned), value.isFinite else { return nil }
        return negative ? -value : value
    }

    /// Computes live Count / Sum / Avg / Min / Max for a column.
    public static func columnStats(in rows: [[String]], column: Int, skipHeader: Bool) -> ExcelColumnStats {
        let start = skipHeader ? 1 : 0
        guard column >= 0, start < rows.count else {
            return ExcelColumnStats(nonEmptyCount: 0, numericCount: 0, sum: 0, average: 0, min: 0, max: 0)
        }
        var nonEmpty = 0
        var numericCount = 0
        var sum = 0.0
        var minVal = Double.greatestFiniteMagnitude
        var maxVal = -Double.greatestFiniteMagnitude

        for r in start..<rows.count {
            guard column < rows[r].count else { continue }
            let val = rows[r][column].trimmingCharacters(in: .whitespacesAndNewlines)
            if val.isEmpty { continue }
            nonEmpty += 1
            if let num = numericValueForStats(val) {
                numericCount += 1
                sum += num
                if num < minVal { minVal = num }
                if num > maxVal { maxVal = num }
            }
        }

        return ExcelColumnStats(
            nonEmptyCount: nonEmpty,
            numericCount: numericCount,
            sum: sum,
            average: numericCount > 0 ? (sum / Double(numericCount)) : 0,
            min: numericCount > 0 ? minVal : 0,
            max: numericCount > 0 ? maxVal : 0
        )
    }

    /// Parses clipboard text (single cell or multi-cell TSV from Excel/Sheets/Numbers) into a 2D grid.
    public static func parseTSVForPaste(_ text: String) -> [[String]] {
        var normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if normalized.hasSuffix("\n") {
            normalized.removeLast()
        }
        guard !normalized.isEmpty else { return [] }
        return normalized.components(separatedBy: "\n").map { line in
            line.components(separatedBy: "\t")
        }
    }

    private static func isPlainExcelNumber(_ value: String) -> Bool {
        guard !value.isEmpty, !value.hasPrefix(" "), !value.hasSuffix(" ") else { return false }
        // Avoid treating leading-zero IDs (e.g. "00123") or phone numbers as numbers
        if value.count > 1 && value.hasPrefix("0") && !value.hasPrefix("0.") {
            return false
        }
        return Double(value)?.isFinite == true
    }

    /// Saves an NSAttributedString to `.docx` using native macOS AppKit `.officeOpenXML`.
    public static func saveWordDocument(_ attributedString: NSAttributedString, to url: URL) throws {
        let data = try attributedString.data(
            from: NSRange(location: 0, length: attributedString.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]
        )
        try data.write(to: url, options: .atomic)
    }

    // MARK: - Direct OOXML .docx → Styled HTML Renderer

    private struct DocxStyleDef {
        var basedOn: String?
        var name: String?
        var headingLevel: Int?
        var fontFamily: String?
        var fontSizePt: Double?
        var colorHex: String?
        var isBold: Bool?
        var isItalic: Bool?
        var alignment: String?
        var fillHex: String?
        var spaceBeforePt: Double?
        var spaceAfterPt: Double?
    }

    /// Parses a `.docx` OOXML archive directly (`word/document.xml`, `styles.xml`, `numbering.xml`,
    /// `_rels/document.xml.rels`, and `word/media/*`) into a self-contained HTML bundle for `WKWebView`.
    public static func renderDocxToHTMLBundle(
        from docxURL: URL,
        into outputDir: URL,
        deskBackgroundHex: UInt32
    ) throws -> URL {
        let fm = FileManager.default
        if fm.fileExists(atPath: outputDir.path) {
            try fm.removeItem(at: outputDir)
        }
        try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let unpackDir = outputDir.appendingPathComponent("_src", isDirectory: true)
        try fm.createDirectory(at: unpackDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: unpackDir) }

        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-qq", "-o", docxURL.path, "-d", unpackDir.path]
        unzip.standardOutput = Pipe()
        unzip.standardError = Pipe()
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 || unzip.terminationStatus == 1 else {
            throw NSError(domain: "SableOffice", code: 10, userInfo: [NSLocalizedDescriptionKey: "Could not unpack .docx archive."])
        }

        // Copy embedded media assets so <img src="media/..."> loads cleanly
        let srcMediaDir = unpackDir.appendingPathComponent("word/media", isDirectory: true)
        let dstMediaDir = outputDir.appendingPathComponent("media", isDirectory: true)
        if fm.fileExists(atPath: srcMediaDir.path) {
            try? fm.copyItem(at: srcMediaDir, to: dstMediaDir)
        }

        let relationships = parseDocxRelationships(in: unpackDir)
        let styles = parseDocxStyles(in: unpackDir)
        let numbering = parseDocxNumbering(in: unpackDir)

        let docXMLURL = unpackDir.appendingPathComponent("word/document.xml")
        let xmlDoc = try XMLDocument(contentsOf: docXMLURL, options: [.nodePreserveWhitespace])
        guard let rootEl = xmlDoc.rootElement(),
              let bodyEl = descendants(of: rootEl, matchingLocalName: "body").first else {
            throw NSError(domain: "SableOffice", code: 11, userInfo: [NSLocalizedDescriptionKey: "Missing <w:body> in document.xml."])
        }

        let bodyHTML = renderDocxContainerChildren(
            bodyEl,
            styles: styles,
            numbering: numbering,
            relationships: relationships
        )

        let _ = deskBackgroundHex
        let fullHTML = """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
          * { box-sizing: border-box; }
          html, body {
            margin: 0;
            padding: 0;
            width: 816px;
            background: #ffffff;
            color: #1c1f24;
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "Helvetica Neue", Arial, sans-serif;
            font-size: 14.5px;
            line-height: 1.58;
            overflow-wrap: break-word;
            -webkit-font-smoothing: antialiased;
          }
          #sable-page {
            width: 816px;
            min-height: 1056px;
            padding: 52px 60px;
            background: #ffffff;
          }
          h1, h2, h3, h4, h5, h6 {
            color: #111418;
            font-weight: 650;
            line-height: 1.28;
            margin-top: 1.2em;
            margin-bottom: 0.45em;
          }
          h1 { font-size: 24px; border-bottom: 1px solid #e6e8ec; padding-bottom: 6px; }
          h2 { font-size: 19px; }
          h3 { font-size: 16px; }
          h4 { font-size: 14.5px; }
          p { margin: 0 0 0.65em 0; }
          p.docx-empty { min-height: 0.7em; margin: 0 0 0.35em 0; }
          p.docx-title { font-size: 28px; font-weight: 700; line-height: 1.2; margin: 0 0 0.35em 0; color: #0f1216; }
          p.docx-subtitle { font-size: 16px; color: #57606a; margin: 0 0 1.0em 0; }
          ul, ol { margin: 0.25em 0 0.75em 0; padding-left: 1.65em; }
          li { margin: 0.2em 0; }
          table.docx-table {
            width: 100%;
            border-collapse: collapse;
            margin: 14px 0 18px 0;
            font-size: 13.5px;
            line-height: 1.45;
            table-layout: auto;
          }
          table.docx-table th,
          table.docx-table td {
            border: 1px solid #d0d7de;
            padding: 8px 11px;
            vertical-align: top;
            text-align: left;
            overflow-wrap: break-word;
          }
          table.docx-table th {
            background: #f3f5f8;
            font-weight: 600;
            color: #111418;
          }
          table.docx-table tbody tr:nth-child(even) td:not([data-shd]) {
            background: #fafbfc;
          }
          table.docx-table p { margin: 0 0 0.35em 0; }
          table.docx-table p:last-child { margin-bottom: 0; }
          img { max-width: 100%; height: auto; display: inline-block; margin: 6px 0; }
          a { color: #0969da; text-decoration: none; }
          hr.docx-page-break {
            border: none;
            border-top: 1px dashed #cfd5dd;
            margin: 28px 0;
          }
          hr.docx-rule {
            border: none;
            border-top: 1px solid #d0d7de;
            margin: 14px 0;
          }
        </style>
        </head>
        <body>
        <div id="sable-page">
          \(bodyHTML)
        </div>
        </body>
        </html>
        """

        let indexURL = outputDir.appendingPathComponent("index.html")
        try fullHTML.write(to: indexURL, atomically: true, encoding: .utf8)
        return indexURL
    }

    private static func parseDocxRelationships(in root: URL) -> [String: String] {
        let relsURL = root.appendingPathComponent("word/_rels/document.xml.rels")
        var map: [String: String] = [:]
        guard let doc = try? XMLDocument(contentsOf: relsURL, options: []),
              let rootEl = doc.rootElement() else { return map }

        for child in (rootEl.children ?? []).compactMap({ $0 as? XMLElement }) where localName(of: child) == "Relationship" {
            if let id = attributeValue(child, localName: "Id"),
               let target = attributeValue(child, localName: "Target") {
                map[id] = target
            }
        }
        return map
    }

    private static func parseDocxStyles(in root: URL) -> [String: DocxStyleDef] {
        let stylesURL = root.appendingPathComponent("word/styles.xml")
        var rawStyles: [String: DocxStyleDef] = [:]
        guard let doc = try? XMLDocument(contentsOf: stylesURL, options: []),
              let rootEl = doc.rootElement() else { return rawStyles }

        for styleEl in (rootEl.children ?? []).compactMap({ $0 as? XMLElement }) where localName(of: styleEl) == "style" {
            guard let id = attributeValue(styleEl, localName: "styleId") else { continue }
            var def = DocxStyleDef()
            if let nameEl = firstChild(of: styleEl, localName: "name") {
                def.name = attributeValue(nameEl, localName: "val")
            }
            if let basedEl = firstChild(of: styleEl, localName: "basedOn") {
                def.basedOn = attributeValue(basedEl, localName: "val")
            }
            if let pPr = firstChild(of: styleEl, localName: "pPr") {
                if let outlineEl = firstChild(of: pPr, localName: "outlineLvl"),
                   let lvlStr = attributeValue(outlineEl, localName: "val"),
                   let lvl = Int(lvlStr), lvl >= 0 && lvl <= 5 {
                    def.headingLevel = lvl + 1
                }
                if let jcEl = firstChild(of: pPr, localName: "jc") {
                    def.alignment = mapDocxAlignment(attributeValue(jcEl, localName: "val"))
                }
                if let shdEl = firstChild(of: pPr, localName: "shd"),
                   let fill = validHexColor(attributeValue(shdEl, localName: "fill")) {
                    def.fillHex = fill
                }
                if let spEl = firstChild(of: pPr, localName: "spacing") {
                    if let b = attributeValue(spEl, localName: "before").flatMap(Double.init) {
                        def.spaceBeforePt = b / 20.0
                    }
                    if let a = attributeValue(spEl, localName: "after").flatMap(Double.init) {
                        def.spaceAfterPt = a / 20.0
                    }
                }
            }
            if let rPr = firstChild(of: styleEl, localName: "rPr") {
                if let bEl = firstChild(of: rPr, localName: "b") {
                    def.isBold = isDocxToggleOn(bEl)
                }
                if let iEl = firstChild(of: rPr, localName: "i") {
                    def.isItalic = isDocxToggleOn(iEl)
                }
                if let szEl = firstChild(of: rPr, localName: "sz"),
                   let halfPts = attributeValue(szEl, localName: "val").flatMap(Double.init) {
                    def.fontSizePt = halfPts / 2.0
                }
                if let colorEl = firstChild(of: rPr, localName: "color"),
                   let hex = validHexColor(attributeValue(colorEl, localName: "val")) {
                    def.colorHex = hex
                }
                if let fontEl = firstChild(of: rPr, localName: "rFonts"),
                   let ascii = attributeValue(fontEl, localName: "ascii") ?? attributeValue(fontEl, localName: "hAnsi") {
                    def.fontFamily = ascii
                }
            }
            if def.headingLevel == nil {
                def.headingLevel = inferHeadingLevel(styleID: id, styleName: def.name)
            }
            rawStyles[id] = def
        }

        // Resolve single-pass `basedOn` inheritance
        var resolved: [String: DocxStyleDef] = [:]
        for (id, _) in rawStyles {
            var merged = DocxStyleDef()
            var chain: [DocxStyleDef] = []
            var cursor: String? = id
            var seen = Set<String>()
            while let cur = cursor, seen.insert(cur).inserted, let d = rawStyles[cur] {
                chain.append(d)
                cursor = d.basedOn
            }
            for item in chain.reversed() {
                if let v = item.name { merged.name = v }
                if let v = item.headingLevel { merged.headingLevel = v }
                if let v = item.fontFamily { merged.fontFamily = v }
                if let v = item.fontSizePt { merged.fontSizePt = v }
                if let v = item.colorHex { merged.colorHex = v }
                if let v = item.isBold { merged.isBold = v }
                if let v = item.isItalic { merged.isItalic = v }
                if let v = item.alignment { merged.alignment = v }
                if let v = item.fillHex { merged.fillHex = v }
                if let v = item.spaceBeforePt { merged.spaceBeforePt = v }
                if let v = item.spaceAfterPt { merged.spaceAfterPt = v }
            }
            resolved[id] = merged
        }
        return resolved
    }

    /// Maps `numId` -> (`ilvl` -> isOrdered) from `word/numbering.xml`.
    private static func parseDocxNumbering(in root: URL) -> [String: [Int: Bool]] {
        let url = root.appendingPathComponent("word/numbering.xml")
        guard let doc = try? XMLDocument(contentsOf: url, options: []),
              let rootEl = doc.rootElement() else { return [:] }

        var abstractMap: [String: [Int: Bool]] = [:]
        var numMap: [String: [Int: Bool]] = [:]

        for child in (rootEl.children ?? []).compactMap({ $0 as? XMLElement }) {
            let lname = localName(of: child)
            if lname == "abstractNum", let absId = attributeValue(child, localName: "abstractNumId") {
                var levels: [Int: Bool] = [:]
                for lvlEl in (child.children ?? []).compactMap({ $0 as? XMLElement }) where localName(of: lvlEl) == "lvl" {
                    let ilvl = attributeValue(lvlEl, localName: "ilvl").flatMap(Int.init) ?? 0
                    let fmt = firstChild(of: lvlEl, localName: "numFmt").flatMap { attributeValue($0, localName: "val") }?.lowercased() ?? "bullet"
                    levels[ilvl] = (fmt != "bullet" && fmt != "none")
                }
                abstractMap[absId] = levels
            } else if lname == "num", let numId = attributeValue(child, localName: "numId") {
                if let ref = firstChild(of: child, localName: "abstractNumId").flatMap({ attributeValue($0, localName: "val") }),
                   let levels = abstractMap[ref] {
                    numMap[numId] = levels
                }
            }
        }
        return numMap
    }

    private static func renderDocxContainerChildren(
        _ container: XMLElement,
        styles: [String: DocxStyleDef],
        numbering: [String: [Int: Bool]],
        relationships: [String: String]
    ) -> String {
        var html = ""
        let children = (container.children ?? []).compactMap { $0 as? XMLElement }
        var openListTag: String? = nil

        func closeOpenList() {
            if let tag = openListTag {
                html += "</\(tag)>\n"
                openListTag = nil
            }
        }

        for child in children {
            let lname = localName(of: child)
            if lname == "p" {
                let pPr = firstChild(of: child, localName: "pPr")
                if let numPr = pPr.flatMap({ firstChild(of: $0, localName: "numPr") }) {
                    let numId = firstChild(of: numPr, localName: "numId").flatMap { attributeValue($0, localName: "val") } ?? ""
                    let ilvl = firstChild(of: numPr, localName: "ilvl").flatMap { attributeValue($0, localName: "val") }.flatMap(Int.init) ?? 0
                    let isOrdered = numbering[numId]?[ilvl] ?? false
                    let listTag = isOrdered ? "ol" : "ul"
                    if openListTag != listTag {
                        closeOpenList()
                        html += "<\(listTag)>\n"
                        openListTag = listTag
                    }
                    let inner = renderDocxParagraphInner(child, styles: styles, relationships: relationships)
                    let indentAttr = ilvl > 0 ? " style=\"margin-left:\(ilvl * 20)px\"" : ""
                    html += "<li\(indentAttr)>\(inner)</li>\n"
                } else {
                    closeOpenList()
                    html += renderDocxParagraph(child, styles: styles, relationships: relationships)
                }
            } else if lname == "tbl" {
                closeOpenList()
                html += renderDocxTable(child, styles: styles, numbering: numbering, relationships: relationships)
            } else if lname == "sdt" {
                if let sdtContent = firstChild(of: child, localName: "sdtContent") {
                    closeOpenList()
                    html += renderDocxContainerChildren(sdtContent, styles: styles, numbering: numbering, relationships: relationships)
                }
            }
        }
        closeOpenList()
        return html
    }

    private static func renderDocxParagraph(
        _ pEl: XMLElement,
        styles: [String: DocxStyleDef],
        relationships: [String: String]
    ) -> String {
        let pPr = firstChild(of: pEl, localName: "pPr")
        let styleID = pPr.flatMap { firstChild(of: $0, localName: "pStyle") }.flatMap { attributeValue($0, localName: "val") }
        let styleDef = styleID.flatMap { styles[$0] }

        let inner = renderDocxParagraphInner(pEl, styles: styles, relationships: relationships)

        // Check for bottom border acting as a horizontal divider on empty paragraph
        if inner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let pBdr = pPr.flatMap({ firstChild(of: $0, localName: "pBdr") }),
               firstChild(of: pBdr, localName: "bottom") != nil {
                return "<hr class=\"docx-rule\">\n"
            }
            return "<p class=\"docx-empty\"></p>\n"
        }

        // Check for heading / title / subtitle
        let headingLvl = styleDef?.headingLevel ?? styleID.flatMap { inferHeadingLevel(styleID: $0, styleName: nil) }

        var cssParts: [String] = []
        if let jc = pPr.flatMap({ firstChild(of: $0, localName: "jc") }).flatMap({ mapDocxAlignment(attributeValue($0, localName: "val")) })
            ?? styleDef?.alignment {
            cssParts.append("text-align:\(jc)")
        }
        if let fill = pPr.flatMap({ firstChild(of: $0, localName: "shd") }).flatMap({ validHexColor(attributeValue($0, localName: "fill")) })
            ?? styleDef?.fillHex {
            cssParts.append("background:#\(fill);padding:6px 10px;border-radius:4px")
        }
        if let indEl = pPr.flatMap({ firstChild(of: $0, localName: "ind") }),
           let leftTwips = attributeValue(indEl, localName: "left").flatMap(Double.init),
           leftTwips > 100 {
            let px = min(180, Int(leftTwips / 15.0))
            cssParts.append("margin-left:\(px)px")
        }
        if let color = styleDef?.colorHex, headingLvl == nil {
            cssParts.append("color:#\(color)")
        }

        let styleAttr = cssParts.isEmpty ? "" : " style=\"\(cssParts.joined(separator: ";"))\""

        if let lvl = headingLvl, lvl >= 1 && lvl <= 6 {
            return "<h\(lvl)\(styleAttr)>\(inner)</h\(lvl)>\n"
        }
        if let sid = styleID?.lowercased(), sid == "title" || styleDef?.name?.lowercased() == "title" {
            return "<p class=\"docx-title\"\(styleAttr)>\(inner)</p>\n"
        }
        if let sid = styleID?.lowercased(), sid == "subtitle" || styleDef?.name?.lowercased() == "subtitle" {
            return "<p class=\"docx-subtitle\"\(styleAttr)>\(inner)</p>\n"
        }

        return "<p dir=\"auto\"\(styleAttr)>\(inner)</p>\n"
    }

    private static func renderDocxParagraphInner(
        _ pEl: XMLElement,
        styles: [String: DocxStyleDef],
        relationships: [String: String]
    ) -> String {
        var out = ""
        for child in (pEl.children ?? []).compactMap({ $0 as? XMLElement }) {
            let lname = localName(of: child)
            if lname == "r" {
                out += renderDocxRun(child, styles: styles, relationships: relationships)
            } else if lname == "hyperlink" {
                let rId = attributeValue(child, localName: "id")
                let href = rId.flatMap { relationships[$0] } ?? ""
                var linkInner = ""
                for sub in (child.children ?? []).compactMap({ $0 as? XMLElement }) where localName(of: sub) == "r" {
                    linkInner += renderDocxRun(sub, styles: styles, relationships: relationships)
                }
                if !href.isEmpty {
                    out += "<a href=\"\(escapeHTML(href))\">\(linkInner)</a>"
                } else {
                    out += linkInner
                }
            } else if lname == "ins" {
                for sub in (child.children ?? []).compactMap({ $0 as? XMLElement }) where localName(of: sub) == "r" {
                    out += renderDocxRun(sub, styles: styles, relationships: relationships)
                }
            }
        }
        return out
    }

    private static func renderDocxRun(
        _ rEl: XMLElement,
        styles: [String: DocxStyleDef],
        relationships: [String: String]
    ) -> String {
        let rPr = firstChild(of: rEl, localName: "rPr")
        let charStyleID = rPr.flatMap { firstChild(of: $0, localName: "rStyle") }.flatMap { attributeValue($0, localName: "val") }
        let charStyle = charStyleID.flatMap { styles[$0] }

        var content = ""
        for child in (rEl.children ?? []).compactMap({ $0 as? XMLElement }) {
            let lname = localName(of: child)
            switch lname {
            case "t":
                content += escapeHTML(child.stringValue ?? "")
            case "tab":
                content += "&emsp;"
            case "br", "cr":
                if attributeValue(child, localName: "type")?.lowercased() == "page" {
                    content += "<hr class=\"docx-page-break\">"
                } else {
                    content += "<br>"
                }
            case "drawing", "pict":
                // Locate embedded image via <a:blip r:embed="..."> or <v:imagedata r:id="...">
                let blips = descendants(of: child, matchingLocalName: "blip")
                let imgDatas = descendants(of: child, matchingLocalName: "imagedata")
                if let rId = blips.first.flatMap({ attributeValue($0, localName: "embed") })
                    ?? imgDatas.first.flatMap({ attributeValue($0, localName: "id") }),
                   let target = relationships[rId] {
                    let normalized = target.hasPrefix("media/") ? target : "media/\((target as NSString).lastPathComponent)"
                    content += "<img src=\"\(escapeHTML(normalized))\">"
                }
            default:
                break
            }
        }

        guard !content.isEmpty else { return "" }

        let isBold = rPr.flatMap({ firstChild(of: $0, localName: "b") }).map(isDocxToggleOn) ?? charStyle?.isBold ?? false
        let isItalic = rPr.flatMap({ firstChild(of: $0, localName: "i") }).map(isDocxToggleOn) ?? charStyle?.isItalic ?? false
        let isUnderline: Bool = {
            guard let u = rPr.flatMap({ firstChild(of: $0, localName: "u") }) else { return false }
            let v = attributeValue(u, localName: "val")?.lowercased()
            return v != "none"
        }()
        let isStrike = rPr.flatMap({ firstChild(of: $0, localName: "strike") }).map(isDocxToggleOn) ?? false
        let vertAlign = rPr.flatMap({ firstChild(of: $0, localName: "vertAlign") }).flatMap({ attributeValue($0, localName: "val") })?.lowercased()

        var css: [String] = []
        if let color = rPr.flatMap({ firstChild(of: $0, localName: "color") }).flatMap({ validHexColor(attributeValue($0, localName: "val")) })
            ?? charStyle?.colorHex {
            css.append("color:#\(color)")
        }
        if let sz = rPr.flatMap({ firstChild(of: $0, localName: "sz") }).flatMap({ attributeValue($0, localName: "val") }).flatMap(Double.init) {
            let pt = sz / 2.0
            if pt >= 7 && pt <= 72 {
                css.append(String(format: "font-size:%.1fpt", pt))
            }
        }
        if let hl = rPr.flatMap({ firstChild(of: $0, localName: "highlight") }).flatMap({ attributeValue($0, localName: "val") })?.lowercased(),
           let hlColor = mapDocxHighlightColor(hl) {
            css.append("background:\(hlColor);padding:0 2px;border-radius:2px")
        }
        if let shd = rPr.flatMap({ firstChild(of: $0, localName: "shd") }).flatMap({ validHexColor(attributeValue($0, localName: "fill")) }) {
            css.append("background:#\(shd);padding:0 2px;border-radius:2px")
        }
        if let font = rPr.flatMap({ firstChild(of: $0, localName: "rFonts") }).flatMap({ attributeValue($0, localName: "ascii") ?? attributeValue($0, localName: "hAnsi") })
            ?? charStyle?.fontFamily {
            let lower = font.lowercased()
            if lower.contains("mono") || lower.contains("courier") || lower.contains("consolas") || lower.contains("menlo") {
                css.append("font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:0.92em")
            }
        }

        var wrapped = content
        if isBold { wrapped = "<strong>\(wrapped)</strong>" }
        if isItalic { wrapped = "<em>\(wrapped)</em>" }
        if isUnderline { wrapped = "<u>\(wrapped)</u>" }
        if isStrike { wrapped = "<s>\(wrapped)</s>" }
        if vertAlign == "superscript" { wrapped = "<sup>\(wrapped)</sup>" }
        if vertAlign == "subscript" { wrapped = "<sub>\(wrapped)</sub>" }
        if !css.isEmpty {
            wrapped = "<span style=\"\(css.joined(separator: ";"))\">\(wrapped)</span>"
        }
        return wrapped
    }

    private static func renderDocxTable(
        _ tblEl: XMLElement,
        styles: [String: DocxStyleDef],
        numbering: [String: [Int: Bool]],
        relationships: [String: String]
    ) -> String {
        let rows = (tblEl.children ?? []).compactMap { $0 as? XMLElement }.filter { localName(of: $0) == "tr" }
        guard !rows.isEmpty else { return "" }

        var html = "<table class=\"docx-table\">\n"
        var inTbody = false

        for (rowIdx, trEl) in rows.enumerated() {
            let trPr = firstChild(of: trEl, localName: "trPr")
            let isExplicitHeader = trPr.flatMap { firstChild(of: $0, localName: "tblHeader") } != nil
            let isHeaderRow = isExplicitHeader || (rowIdx == 0 && rows.count > 1 && firstRowLooksLikeHeader(trEl))

            if isHeaderRow && rowIdx == 0 {
                html += "<thead>\n"
            } else if !inTbody {
                if rowIdx > 0 && html.contains("<thead>") && !html.contains("</thead>") {
                    html += "</thead>\n"
                }
                html += "<tbody>\n"
                inTbody = true
            }

            html += "<tr>"
            let cells = (trEl.children ?? []).compactMap { $0 as? XMLElement }.filter { localName(of: $0) == "tc" }
            for tcEl in cells {
                let tcPr = firstChild(of: tcEl, localName: "tcPr")
                let colspan = tcPr.flatMap { firstChild(of: $0, localName: "gridSpan") }.flatMap { attributeValue($0, localName: "val") }.flatMap(Int.init)
                let fillHex = tcPr.flatMap { firstChild(of: $0, localName: "shd") }.flatMap { validHexColor(attributeValue($0, localName: "fill")) }

                let tag = (isHeaderRow && !inTbody) ? "th" : "td"
                var attrs = ""
                if let span = colspan, span > 1 {
                    attrs += " colspan=\"\(span)\""
                }
                if let fill = fillHex {
                    attrs += " data-shd=\"1\" style=\"background:#\(fill)\""
                }
                let cellInner = renderDocxContainerChildren(tcEl, styles: styles, numbering: numbering, relationships: relationships)
                html += "<\(tag)\(attrs)>\(cellInner)</\(tag)>"
            }
            html += "</tr>\n"
        }

        if inTbody {
            html += "</tbody>\n"
        } else if html.contains("<thead>") && !html.contains("</thead>") {
            html += "</thead>\n"
        }
        html += "</table>\n"
        return html
    }

    private static func firstRowLooksLikeHeader(_ trEl: XMLElement) -> Bool {
        let cells = (trEl.children ?? []).compactMap { $0 as? XMLElement }.filter { localName(of: $0) == "tc" }
        guard !cells.isEmpty else { return false }
        // Header row if any cell has background shading or bold runs
        for tc in cells {
            if let tcPr = firstChild(of: tc, localName: "tcPr"),
               let shd = firstChild(of: tcPr, localName: "shd"),
               validHexColor(attributeValue(shd, localName: "fill")) != nil {
                return true
            }
        }
        return false
    }

    private static func firstChild(of element: XMLElement, localName target: String) -> XMLElement? {
        for node in element.children ?? [] {
            if let el = node as? XMLElement, localName(of: el) == target {
                return el
            }
        }
        return nil
    }

    private static func isDocxToggleOn(_ element: XMLElement) -> Bool {
        guard let val = attributeValue(element, localName: "val")?.lowercased() else { return true }
        return val != "0" && val != "false" && val != "off"
    }

    private static func validHexColor(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count == 6, cleaned.lowercased() != "auto",
              cleaned.allSatisfy({ $0.isHexDigit }) else { return nil }
        return cleaned
    }

    private static func mapDocxAlignment(_ val: String?) -> String? {
        switch val?.lowercased() {
        case "center": return "center"
        case "right", "end": return "right"
        case "both", "distribute": return "justify"
        case "left", "start": return "left"
        default: return nil
        }
    }

    private static func mapDocxHighlightColor(_ val: String) -> String? {
        switch val {
        case "yellow": return "#fff3a3"
        case "green": return "#c6f6d5"
        case "cyan": return "#c4f1f9"
        case "magenta": return "#fed7e2"
        case "red": return "#fed7d7"
        case "blue": return "#bee3f8"
        case "lightGray", "lightgray": return "#e2e8f0"
        default: return nil
        }
    }

    private static func inferHeadingLevel(styleID: String, styleName: String?) -> Int? {
        for candidate in [styleID, styleName].compactMap({ $0?.lowercased() }) {
            let compact = candidate.replacingOccurrences(of: " ", with: "")
            if compact.hasPrefix("heading"), let n = Int(compact.dropFirst("heading".count)), (1...6).contains(n) {
                return n
            }
        }
        return nil
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Converts an Excel serial date number (1900 date system) into `YYYY-MM-DD`.
    public static func formatExcelSerialDate(_ serial: Double) -> String? {
        guard serial.isFinite && serial >= 1 && serial < 2958466 else { return nil }
        // Excel's 1900 epoch has the famous Lotus 1-2-3 leap-year bug (1900-02-29);
        // serial >= 60 is offset from 1899-12-30 UTC.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let wholeDays = Int(floor(serial))
        let adjustedDays = wholeDays >= 60 ? wholeDays : (wholeDays + 1)
        let epochComponents = DateComponents(year: 1899, month: 12, day: 30)
        guard let epoch = calendar.date(from: epochComponents),
              let date = calendar.date(byAdding: .day, value: adjustedDays, to: epoch) else {
            return nil
        }
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        guard let y = comps.year, let m = comps.month, let d = comps.day else { return nil }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// Converts an ISO `YYYY-MM-DD` date string back into an Excel 1900 serial date integer.
    public static func excelSerialDate(fromISO iso: String) -> Int? {
        let trimmed = iso.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1900...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let epochComponents = DateComponents(year: 1899, month: 12, day: 30)
        let targetComponents = DateComponents(year: year, month: month, day: day)
        guard let epoch = calendar.date(from: epochComponents),
              let target = calendar.date(from: targetComponents) else {
            return nil
        }
        // Validate calendar didn't roll over invalid day like Feb 31
        let check = calendar.dateComponents([.year, .month, .day], from: target)
        guard check.year == year && check.month == month && check.day == day else { return nil }
        guard let days = calendar.dateComponents([.day], from: epoch, to: target).day else { return nil }
        let serial = days >= 60 ? days : (days - 1)
        return serial >= 1 ? serial : nil
    }

    /// Converts an Excel cell column reference (e.g. "A1" -> 0, "C12" -> 2, "AA5" -> 26).
    public static func columnIndex(fromCellRef ref: String) -> Int? {
        var col = 0
        var foundLetter = false
        for scalar in ref.unicodeScalars {
            let v = scalar.value
            if v >= 65 && v <= 90 { // A-Z
                foundLetter = true
                col = col * 26 + Int(v - 64)
            } else if v >= 97 && v <= 122 { // a-z
                foundLetter = true
                col = col * 26 + Int(v - 96)
            } else {
                break
            }
        }
        return foundLetter ? (col - 1) : nil
    }

    // MARK: - Private OOXML Parsers

    private struct SheetDescriptor {
        let name: String
        let relativePath: String
    }

    private static func parseWorkbookSheets(in root: URL) -> [SheetDescriptor] {
        let workbookURL = root.appendingPathComponent("xl/workbook.xml")
        let relsURL = root.appendingPathComponent("xl/_rels/workbook.xml.rels")

        // Map rId -> target path
        var relTargets: [String: String] = [:]
        if let relDoc = try? XMLDocument(contentsOf: relsURL, options: []),
           let rootEl = relDoc.rootElement() {
            for child in (rootEl.children ?? []).compactMap({ $0 as? XMLElement }) {
                guard localName(of: child) == "Relationship",
                      let id = attributeValue(child, localName: "Id"),
                      let target = attributeValue(child, localName: "Target") else { continue }
                let normalized: String
                if target.hasPrefix("/xl/") {
                    normalized = String(target.dropFirst())
                } else if target.hasPrefix("/") {
                    normalized = String(target.dropFirst())
                } else if target.hasPrefix("xl/") {
                    normalized = target
                } else {
                    normalized = "xl/\(target)"
                }
                relTargets[id] = normalized
            }
        }

        var descriptors: [SheetDescriptor] = []
        if let wbDoc = try? XMLDocument(contentsOf: workbookURL, options: []),
           let wbRoot = wbDoc.rootElement() {
            let sheetElements = descendants(of: wbRoot, matchingLocalName: "sheet")
            for (index, el) in sheetElements.enumerated() {
                let name = attributeValue(el, localName: "name") ?? "Sheet \(index + 1)"
                let relId = attributeValue(el, localName: "id")
                let targetPath = relId.flatMap { relTargets[$0] } ?? "xl/worksheets/sheet\(index + 1).xml"
                descriptors.append(SheetDescriptor(name: name, relativePath: targetPath))
            }
        }

        if descriptors.isEmpty {
            // Fallback: discover any xl/worksheets/sheet*.xml files
            let wsDir = root.appendingPathComponent("xl/worksheets")
            if let files = try? FileManager.default.contentsOfDirectory(atPath: wsDir.path) {
                let xmls = files.filter { $0.lowercased().hasSuffix(".xml") }.sorted()
                for (i, file) in xmls.enumerated() {
                    descriptors.append(SheetDescriptor(name: "Sheet \(i + 1)", relativePath: "xl/worksheets/\(file)"))
                }
            }
        }

        return descriptors
    }

    private static func parseSharedStrings(in root: URL) -> [String] {
        let url = root.appendingPathComponent("xl/sharedStrings.xml")
        guard let doc = try? XMLDocument(contentsOf: url, options: [.nodePreserveWhitespace]),
              let rootEl = doc.rootElement() else {
            return []
        }

        var strings: [String] = []
        for child in (rootEl.children ?? []).compactMap({ $0 as? XMLElement }) {
            guard localName(of: child) == "si" else { continue }
            let textNodes = descendants(of: child, matchingLocalName: "t")
            let combined = textNodes.compactMap(\.stringValue).joined()
            strings.append(combined)
        }
        return strings
    }

    private struct WorkbookStyleTable {
        let dateXFIndices: Set<Int>
        let cellStylesByXF: [Int: ExcelCellStyleInfo]
    }

    private struct ParsedWorksheetResult {
        let rows: [[String]]
        let columnCount: Int
        let formulas: [String: String]
        let cellStyles: [String: ExcelCellStyleInfo]
        let xmlStyleIndices: [String: String]
        let suggestedWidths: [CGFloat]
    }

    private static func parseOOXMLRGBHex(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if cleaned.count == 8 {
            // AARRGGBB — skip fully transparent
            if cleaned.hasPrefix("00") { return nil }
            let rgb = String(cleaned.dropFirst(2))
            return rgb.allSatisfy(\.isHexDigit) ? rgb : nil
        } else if cleaned.count == 6 {
            return cleaned.allSatisfy(\.isHexDigit) ? cleaned : nil
        }
        return nil
    }

    private static func parseWorkbookStyles(in root: URL) -> WorkbookStyleTable {
        let url = root.appendingPathComponent("xl/styles.xml")
        guard let doc = try? XMLDocument(contentsOf: url, options: []),
              let rootEl = doc.rootElement() else {
            return WorkbookStyleTable(dateXFIndices: [], cellStylesByXF: [:])
        }

        // 1. Standard built-in + custom Excel date numFmtIds
        var dateFormatIDs: Set<Int> = [14, 15, 16, 17, 18, 19, 20, 21, 22, 45, 46, 47]
        for numFmt in descendants(of: rootEl, matchingLocalName: "numFmt") {
            guard let idStr = attributeValue(numFmt, localName: "numFmtId"),
                  let id = Int(idStr),
                  let code = attributeValue(numFmt, localName: "formatCode")?.lowercased() else { continue }
            let stripped = code.replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
            if (stripped.contains("yy") || stripped.contains("dd")) && stripped.contains("m") {
                dateFormatIDs.insert(id)
            }
        }

        // 2. Parse <fonts> (bold + RGB text color)
        var fonts: [(isBold: Bool, colorHex: String?)] = []
        if let fontsEl = descendants(of: rootEl, matchingLocalName: "fonts").first {
            let fontNodes = (fontsEl.children ?? []).compactMap { $0 as? XMLElement }.filter { localName(of: $0) == "font" }
            for fontEl in fontNodes {
                let isBold: Bool = {
                    guard let bEl = firstChild(of: fontEl, localName: "b") else { return false }
                    return isDocxToggleOn(bEl)
                }()
                let colorHex: String? = {
                    guard let colorEl = firstChild(of: fontEl, localName: "color"),
                          let hex = parseOOXMLRGBHex(attributeValue(colorEl, localName: "rgb")) else { return nil }
                    return hex
                }()
                fonts.append((isBold, colorHex))
            }
        }

        // 3. Parse <fills> (solid RGB fgColor, ignoring transparent & pure white reset fills)
        var fills: [String?] = []
        if let fillsEl = descendants(of: rootEl, matchingLocalName: "fills").first {
            let fillNodes = (fillsEl.children ?? []).compactMap { $0 as? XMLElement }.filter { localName(of: $0) == "fill" }
            for fillEl in fillNodes {
                var fillHex: String? = nil
                if let patternEl = firstChild(of: fillEl, localName: "patternFill"),
                   attributeValue(patternEl, localName: "patternType")?.lowercased() == "solid",
                   let fgEl = firstChild(of: patternEl, localName: "fgColor"),
                   let hex = parseOOXMLRGBHex(attributeValue(fgEl, localName: "rgb")),
                   hex != "FFFFFF" {
                    fillHex = hex
                }
                fills.append(fillHex)
            }
        }

        // 4. Combine into <cellXfs>
        var dateXFIndices = Set<Int>()
        var cellStylesByXF: [Int: ExcelCellStyleInfo] = [:]
        if let cellXfs = descendants(of: rootEl, matchingLocalName: "cellXfs").first {
            let xfs = (cellXfs.children ?? []).compactMap { $0 as? XMLElement }.filter { localName(of: $0) == "xf" }
            for (idx, xf) in xfs.enumerated() {
                if let fmtStr = attributeValue(xf, localName: "numFmtId"),
                   let fmtId = Int(fmtStr),
                   dateFormatIDs.contains(fmtId) {
                    dateXFIndices.insert(idx)
                }

                var style = ExcelCellStyleInfo()
                let applyFont = attributeValue(xf, localName: "applyFont") != "0"
                if applyFont,
                   let fontIdStr = attributeValue(xf, localName: "fontId"),
                   let fontId = Int(fontIdStr),
                   fontId >= 0 && fontId < fonts.count {
                    style.isBold = fonts[fontId].isBold
                    style.textColorHex = fonts[fontId].colorHex
                }

                let applyFill = attributeValue(xf, localName: "applyFill") != "0"
                if applyFill,
                   let fillIdStr = attributeValue(xf, localName: "fillId"),
                   let fillId = Int(fillIdStr),
                   fillId >= 2 && fillId < fills.count {
                    style.fillHex = fills[fillId]
                }

                if !style.isEmpty {
                    cellStylesByXF[idx] = style
                }
            }
        }

        return WorkbookStyleTable(dateXFIndices: dateXFIndices, cellStylesByXF: cellStylesByXF)
    }

    private static func parseWorksheet(
        at url: URL,
        sharedStrings: [String],
        styleTable: WorkbookStyleTable
    ) -> ParsedWorksheetResult {
        guard let doc = try? XMLDocument(contentsOf: url, options: [.nodePreserveWhitespace]),
              let rootEl = doc.rootElement(),
              let sheetData = descendants(of: rootEl, matchingLocalName: "sheetData").first else {
            return ParsedWorksheetResult(rows: [], columnCount: 0, formulas: [:], cellStyles: [:], xmlStyleIndices: [:], suggestedWidths: [])
        }

        // Parse optional <cols><col min="..." max="..." width="..."/></cols> width hints
        var xmlColWidths: [Int: CGFloat] = [:]
        if let colsEl = descendants(of: rootEl, matchingLocalName: "cols").first {
            for colEl in (colsEl.children ?? []).compactMap({ $0 as? XMLElement }) where localName(of: colEl) == "col" {
                guard let minStr = attributeValue(colEl, localName: "min"),
                      let maxStr = attributeValue(colEl, localName: "max"),
                      let widthStr = attributeValue(colEl, localName: "width"),
                      let minCol = Int(minStr),
                      let maxCol = Int(maxStr),
                      let widthChars = Double(widthStr),
                      widthChars > 0 else { continue }
                let pts = max(72, min(320, CGFloat(widthChars) * 7.5 + 16))
                let clampedMax = min(maxCol, minCol + 256)
                for oneBased in minCol...clampedMax where oneBased >= 1 {
                    xmlColWidths[oneBased - 1] = pts
                }
            }
        }

        var rawRows: [[String]] = []
        var sheetFormulas: [String: String] = [:]
        var sheetStyles: [String: ExcelCellStyleInfo] = [:]
        var sheetXMLStyles: [String: String] = [:]
        var maxCols = 0
        var nextImplicitRow = 0

        let rowElements = (sheetData.children ?? []).compactMap { $0 as? XMLElement }.filter { localName(of: $0) == "row" }
        for rowEl in rowElements {
            let targetRowIdx: Int
            if let rAttr = attributeValue(rowEl, localName: "r"),
               let oneBased = Int(rAttr), oneBased >= 1 {
                targetRowIdx = oneBased - 1
            } else {
                targetRowIdx = nextImplicitRow
            }
            nextImplicitRow = targetRowIdx + 1

            var cells: [Int: String] = [:]
            var rowFormulas: [Int: String] = [:]
            var rowStyles: [Int: ExcelCellStyleInfo] = [:]
            var rowXMLStyles: [Int: String] = [:]
            var nextImplicitCol = 0

            let cellElements = (rowEl.children ?? []).compactMap { $0 as? XMLElement }.filter { localName(of: $0) == "c" }
            for cellEl in cellElements {
                let colIdx: Int
                if let ref = attributeValue(cellEl, localName: "r"),
                   let parsedCol = columnIndex(fromCellRef: ref) {
                    colIdx = parsedCol
                } else {
                    colIdx = nextImplicitCol
                }
                nextImplicitCol = colIdx + 1

                let typeAttr = attributeValue(cellEl, localName: "t") ?? ""
                let rawStyleAttr = attributeValue(cellEl, localName: "s")
                let styleAttr = rawStyleAttr.flatMap(Int.init)
                let children = (cellEl.children ?? []).compactMap { $0 as? XMLElement }
                let valEl = children.first { localName(of: $0) == "v" }
                let formulaEl = children.first { localName(of: $0) == "f" }
                let rawV = valEl?.stringValue ?? ""
                let rawF = formulaEl?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                var formatted: String
                switch typeAttr {
                case "s":
                    if let ssIdx = Int(rawV), ssIdx >= 0, ssIdx < sharedStrings.count {
                        formatted = sharedStrings[ssIdx]
                    } else {
                        formatted = rawV
                    }
                case "inlineStr":
                    let tNodes = descendants(of: cellEl, matchingLocalName: "t")
                    formatted = tNodes.compactMap(\.stringValue).joined()
                case "b":
                    formatted = (rawV == "1" || rawV.lowercased() == "true") ? "TRUE" : "FALSE"
                case "str", "e":
                    formatted = rawV
                default:
                    if !rawV.isEmpty,
                       let styleIdx = styleAttr,
                       styleTable.dateXFIndices.contains(styleIdx),
                       let serial = Double(rawV),
                       let dateStr = formatExcelSerialDate(serial) {
                        formatted = dateStr
                    } else {
                        formatted = formatNumericString(rawV)
                    }
                }

                if !rawF.isEmpty {
                    rowFormulas[colIdx] = rawF
                    if formatted.isEmpty {
                        formatted = "=\(rawF)"
                    }
                }

                if let rawStyleAttr {
                    rowXMLStyles[colIdx] = rawStyleAttr
                }
                if let styleIdx = styleAttr, let cellStyle = styleTable.cellStylesByXF[styleIdx] {
                    rowStyles[colIdx] = cellStyle
                }

                if !formatted.isEmpty {
                    cells[colIdx] = formatted
                    if colIdx + 1 > maxCols {
                        maxCols = colIdx + 1
                    }
                }
            }

            if !cells.isEmpty || !rowFormulas.isEmpty {
                // Preserve intermediate blank rows so row indices stay 1:1 with Excel row numbers & formulas
                let actualRowIdx: Int
                if targetRowIdx >= rawRows.count && (targetRowIdx - rawRows.count) <= 2000 {
                    while rawRows.count < targetRowIdx {
                        rawRows.append([])
                    }
                    actualRowIdx = rawRows.count
                    let rowMax = (cells.keys.max() ?? 0) + 1
                    var dense = Array(repeating: "", count: rowMax)
                    for (c, v) in cells { dense[c] = v }
                    rawRows.append(dense)
                } else if targetRowIdx < rawRows.count {
                    actualRowIdx = targetRowIdx
                    let rowMax = max(rawRows[targetRowIdx].count, (cells.keys.max() ?? 0) + 1)
                    if rawRows[targetRowIdx].count < rowMax {
                        rawRows[targetRowIdx].append(contentsOf: Array(repeating: "", count: rowMax - rawRows[targetRowIdx].count))
                    }
                    for (c, v) in cells { rawRows[targetRowIdx][c] = v }
                } else {
                    actualRowIdx = rawRows.count
                    let rowMax = (cells.keys.max() ?? 0) + 1
                    var dense = Array(repeating: "", count: rowMax)
                    for (c, v) in cells { dense[c] = v }
                    rawRows.append(dense)
                }

                for (c, f) in rowFormulas {
                    sheetFormulas[ParsedExcelSheet.cellKey(row: actualRowIdx, col: c)] = f
                }
                for (c, st) in rowStyles {
                    sheetStyles[ParsedExcelSheet.cellKey(row: actualRowIdx, col: c)] = st
                }
                for (c, rawS) in rowXMLStyles {
                    sheetXMLStyles[ParsedExcelSheet.cellKey(row: actualRowIdx, col: c)] = rawS
                }
            }
        }

        // Trim trailing empty rows
        while let last = rawRows.last, last.allSatisfy({ $0.isEmpty }) {
            rawRows.removeLast()
        }

        guard maxCols > 0 else {
            return ParsedWorksheetResult(rows: [], columnCount: 0, formulas: [:], cellStyles: [:], xmlStyleIndices: [:], suggestedWidths: [])
        }
        let normalized = rawRows.map { row -> [String] in
            if row.count == maxCols { return row }
            if row.count > maxCols { return Array(row.prefix(maxCols)) }
            return row + Array(repeating: "", count: maxCols - row.count)
        }
        let widths = autoColumnWidths(for: normalized, columnCount: maxCols, xmlWidthHints: xmlColWidths)
        return ParsedWorksheetResult(
            rows: normalized,
            columnCount: maxCols,
            formulas: sheetFormulas,
            cellStyles: sheetStyles,
            xmlStyleIndices: sheetXMLStyles,
            suggestedWidths: widths
        )
    }

    private static func formatNumericString(_ raw: String) -> String {
        guard !raw.isEmpty, let num = Double(raw), num.isFinite else { return raw }
        if num == floor(num) && abs(num) < 1e15 {
            return String(format: "%.0f", num)
        }
        // Clean floating point artifacts like 19.990000000000002
        if raw.contains(".") && raw.count > 12 {
            let rounded = (num * 1_000_000).rounded() / 1_000_000
            return String(rounded)
        }
        return raw
    }

    private static func localName(of element: XMLElement) -> String {
        if let local = element.localName, !local.isEmpty {
            return local
        }
        let full = element.name ?? ""
        if let colon = full.lastIndex(of: ":") {
            return String(full[full.index(after: colon)...])
        }
        return full
    }

    private static func attributeValue(_ element: XMLElement, localName target: String) -> String? {
        for attr in element.attributes ?? [] {
            let attrLocal: String
            if let l = attr.localName, !l.isEmpty {
                attrLocal = l
            } else {
                let n = attr.name ?? ""
                if let c = n.lastIndex(of: ":") {
                    attrLocal = String(n[n.index(after: c)...])
                } else {
                    attrLocal = n
                }
            }
            if attrLocal == target {
                return attr.stringValue
            }
        }
        return nil
    }

    private static func descendants(of root: XMLElement, matchingLocalName name: String) -> [XMLElement] {
        var result: [XMLElement] = []
        var stack: [XMLElement] = []
        if let children = root.children {
            for node in children.reversed() {
                if let el = node as? XMLElement {
                    stack.append(el)
                }
            }
        }
        while let current = stack.popLast() {
            if localName(of: current) == name {
                result.append(current)
            }
            if let children = current.children {
                for node in children.reversed() {
                    if let el = node as? XMLElement {
                        stack.append(el)
                    }
                }
            }
        }
        return result
    }
}
