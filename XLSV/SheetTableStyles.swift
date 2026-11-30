//
//  SheetTableStyles.swift
//  XLSV
//
//  Read-only "Format as Table" colours for one worksheet.
//
//  An Excel table's banding/header colours are not stored per cell. The sheet's
//  rels point at xl/tables/tableN.xml, which only names a style
//  (<tableStyleInfo name="TableStyleMedium2" showRowStripes="1" .../>). That name
//  is either a custom style defined in styles.xml (<tableStyles> + <dxfs>) or one
//  of Excel's 60 built-in styles, which no file contains -- those come from
//  BuiltinTableStyles (generated from ECMA-376 presetTableStyles.xml).
//
//  The result is a sparse per-table description, resolved on demand per cell by
//  look(col:row:), so a 100k-row table doesn't turn into a 100k-entry map.
//  Direct cell formatting wins over this; callers only use it to fill gaps
//  (see resolveCellStyles in both view controllers).
//

import Foundation
import ZIPFoundation

struct TableBorderEdge: Equatable {
    let style: String   // xlsx border style name: thin, medium, double, ...
    let color: String   // "#RRGGBB", or "" for automatic
}

struct TableCellLook: Equatable {
    var fill: String?
    var fontColor: String?
    var bold = false
    var top: TableBorderEdge?
    var bottom: TableBorderEdge?
    var left: TableBorderEdge?
    var right: TableBorderEdge?
}

struct SheetTableStyles {

    static let empty = SheetTableStyles(tables: [])

    fileprivate let tables: [ResolvedTable]

    var isEmpty: Bool { tables.isEmpty }

    /// key is the grid key "col,row", both 1-based (A1 -> "1,1").
    func look(forKey key: String) -> TableCellLook? {
        guard !tables.isEmpty else { return nil }
        let parts = key.split(separator: ",")
        guard parts.count == 2, let col = Int(parts[0]), let row = Int(parts[1]) else { return nil }
        return look(col: col, row: row)
    }

    func look(col: Int, row: Int) -> TableCellLook? {
        for table in tables where table.contains(col: col, row: row) {
            return table.look(col: col, row: row)
        }
        return nil
    }

    // MARK: - loading

    /// themeColors is appd.themeColors (12 "#RRGGBB" slots in <color theme="N"> order),
    /// so testReadXMLSandBox / testExtractTheme must have run first.
    static func load(xlsxPath: String, sheetArchivePath: String, themeColors: [String]) -> SheetTableStyles {
        guard !xlsxPath.isEmpty, !sheetArchivePath.isEmpty,
              let archive = Archive(url: URL(fileURLWithPath: xlsxPath), accessMode: .read) else {
            return .empty
        }
        return load(archive: archive, sheetArchivePath: sheetArchivePath, themeColors: themeColors)
    }

    static func load(archive: Archive, sheetArchivePath: String, themeColors: [String]) -> SheetTableStyles {
        let sheetPath = sheetArchivePath.hasPrefix("/") ? String(sheetArchivePath.dropFirst()) : sheetArchivePath
        let entries = EntryLookup(archive: archive)
        let colors = ColorResolver(themeColors: themeColors)

        var tableInfos = [TableInfo]()
        for rel in readRels(entries: entries, partPath: sheetPath) where rel.type.lowercased().hasSuffix("/table") {
            let tablePath = XlsxWorkbookIndex.resolve(rel.target, baseDir: (sheetPath as NSString).deletingLastPathComponent)
            guard let data = entries.data(tablePath) else { continue }
            let parser = TablePartParser()
            parser.parse(data)
            if let info = parser.info { tableInfos.append(info) }
        }
        guard !tableInfos.isEmpty else { return .empty }

        // Custom styles take precedence over built-ins of the same name, like Excel.
        var custom = [String: StyleDefinition]()
        if let stylesData = entries.data("xl/styles.xml") {
            let parser = StylesTableParser()
            parser.parse(stylesData)
            for (name, elements) in parser.tableStyles {
                var def = StyleDefinition()
                for el in elements {
                    guard el.dxfId >= 0, el.dxfId < parser.dxfs.count else { continue }
                    def.elements[el.type] = parser.dxfs[el.dxfId].resolved(colors)
                    if el.size > 1 { def.stripeSizes[el.type] = el.size }
                }
                custom[name] = def
            }
        }

        var tables = [ResolvedTable]()
        for info in tableInfos {
            guard let name = info.styleName, !name.isEmpty,
                  let def = custom[name] ?? builtin(named: name, colors: colors) else { continue }
            tables.append(ResolvedTable(info: info, style: def))
        }
        return SheetTableStyles(tables: tables)
    }

    // MARK: - built-in styles

    private static let builtinJSON: [String: Any] = {
        guard let data = BuiltinTableStyles.json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return obj
    }()

    private static func builtin(named name: String, colors: ColorResolver) -> StyleDefinition? {
        guard let style = builtinJSON[name] as? [String: Any] else { return nil }
        var def = StyleDefinition()
        for (type, value) in style {
            guard let el = value as? [String: Any] else { continue }
            var resolved = ElementStyle()
            resolved.fill = colors.theme(el["fill"])
            resolved.fontColor = colors.theme(el["font"])
            resolved.bold = (el["b"] as? Bool) == true ? true : nil
            if let border = el["border"] as? [String: Any] {
                for (side, spec) in border {
                    guard let arr = spec as? [Any], arr.count == 3, let style = arr[0] as? String else { continue }
                    resolved.borders[side] = TableBorderEdge(style: style,
                                                             color: colors.theme(Array(arr[1...])) ?? "")
                }
            }
            def.elements[type] = resolved
        }
        return def
    }
}

// MARK: - model

/// One resolved <dxf> (differential format): what a table-style element or a
/// conditional-formatting rule changes. Shared with SheetConditionalFormats.
struct ElementStyle {
    var fill: String?
    var fontColor: String?
    var bold: Bool?
    var italic: Bool?
    var borders = [String: TableBorderEdge]()   // top/bottom/left/right/horizontal/vertical
}

private struct StyleDefinition {
    var elements = [String: ElementStyle]()      // keyed by tableStyleElement type
    var stripeSizes = [String: Int]()            // firstRowStripe etc. -> band size (default 1)
}

private struct TableInfo {
    var firstCol = 0, firstRow = 0, lastCol = 0, lastRow = 0
    var headerRows = 1
    var totalsRows = 0
    var styleName: String?
    var showFirstColumn = false
    var showLastColumn = false
    var showRowStripes = false
    var showColumnStripes = false
}

private struct Rect {
    let c0: Int, r0: Int, c1: Int, r1: Int
}

fileprivate struct ResolvedTable {
    let info: TableInfo
    let style: StyleDefinition

    func contains(col: Int, row: Int) -> Bool {
        col >= info.firstCol && col <= info.lastCol && row >= info.firstRow && row <= info.lastRow
    }

    private var bodyFirstRow: Int { info.firstRow + info.headerRows }
    private var bodyLastRow: Int { info.lastRow - info.totalsRows }

    // Elements that apply to (col,row), lowest priority first, each with the rectangle
    // it covers (for deciding whether a cell edge is that region's outer edge or an
    // inner horizontal/vertical line). Order follows ECMA-376 18.8.40 / LibreOffice.
    private func layers(col: Int, row: Int) -> [(ElementStyle, Rect)] {
        let i = info
        var out = [(ElementStyle, Rect)]()
        func add(_ type: String, _ rect: Rect) {
            if let el = style.elements[type] { out.append((el, rect)) }
        }
        let whole = Rect(c0: i.firstCol, r0: i.firstRow, c1: i.lastCol, r1: i.lastRow)
        add("wholeTable", whole)

        let inBody = row >= bodyFirstRow && row <= bodyLastRow
        if inBody && i.showColumnStripes {
            let first = max(style.stripeSizes["firstColumnStripe"] ?? 1, 1)
            let second = max(style.stripeSizes["secondColumnStripe"] ?? 1, 1)
            let rel = col - i.firstCol
            let pos = rel % (first + second)
            let isFirst = pos < first
            let bandStart = col - (isFirst ? pos : pos - first)
            let bandEnd = min(bandStart + (isFirst ? first : second) - 1, i.lastCol)
            add(isFirst ? "firstColumnStripe" : "secondColumnStripe",
                Rect(c0: bandStart, r0: bodyFirstRow, c1: bandEnd, r1: bodyLastRow))
        }
        if inBody && i.showRowStripes {
            let first = max(style.stripeSizes["firstRowStripe"] ?? 1, 1)
            let second = max(style.stripeSizes["secondRowStripe"] ?? 1, 1)
            let rel = row - bodyFirstRow
            let pos = rel % (first + second)
            let isFirst = pos < first
            let bandStart = row - (isFirst ? pos : pos - first)
            let bandEnd = min(bandStart + (isFirst ? first : second) - 1, bodyLastRow)
            add(isFirst ? "firstRowStripe" : "secondRowStripe",
                Rect(c0: i.firstCol, r0: bandStart, c1: i.lastCol, r1: bandEnd))
        }
        if i.showLastColumn && col == i.lastCol {
            add("lastColumn", Rect(c0: col, r0: i.firstRow, c1: col, r1: i.lastRow))
        }
        if i.showFirstColumn && col == i.firstCol {
            add("firstColumn", Rect(c0: col, r0: i.firstRow, c1: col, r1: i.lastRow))
        }
        if i.headerRows > 0 && row < bodyFirstRow {
            add("headerRow", Rect(c0: i.firstCol, r0: i.firstRow, c1: i.lastCol, r1: bodyFirstRow - 1))
            if col == i.firstCol { add("firstHeaderCell", Rect(c0: col, r0: row, c1: col, r1: row)) }
            if col == i.lastCol { add("lastHeaderCell", Rect(c0: col, r0: row, c1: col, r1: row)) }
        }
        if i.totalsRows > 0 && row > bodyLastRow {
            add("totalRow", Rect(c0: i.firstCol, r0: bodyLastRow + 1, c1: i.lastCol, r1: i.lastRow))
            if col == i.firstCol { add("firstTotalCell", Rect(c0: col, r0: row, c1: col, r1: row)) }
            if col == i.lastCol { add("lastTotalCell", Rect(c0: col, r0: row, c1: col, r1: row)) }
        }
        return out
    }

    // Each side's edge plus the priority (layer index) that set it.
    private func rawSides(col: Int, row: Int) -> [String: (TableBorderEdge, Int)] {
        var sides = [String: (TableBorderEdge, Int)]()
        for (rank, (el, rect)) in layers(col: col, row: row).enumerated() where !el.borders.isEmpty {
            func pick(_ side: String, outer: Bool, inner: String) {
                if let edge = el.borders[outer ? side : inner] { sides[side] = (edge, rank) }
            }
            pick("top", outer: row == rect.r0, inner: "horizontal")
            pick("bottom", outer: row == rect.r1, inner: "horizontal")
            pick("left", outer: col == rect.c0, inner: "vertical")
            pick("right", outer: col == rect.c1, inner: "vertical")
        }
        return sides
    }

    func look(col: Int, row: Int) -> TableCellLook {
        var look = TableCellLook()
        for (el, _) in layers(col: col, row: row) {
            if let f = el.fill { look.fill = f }
            if let c = el.fontColor { look.fontColor = c }
            if let b = el.bold { look.bold = b }
        }

        // A shared edge is drawn once, by the upper/left cell, using whichever of the
        // two neighbouring definitions has the higher priority -- otherwise every inner
        // line would render twice as thick, and e.g. the total row's double top line
        // would lose to the body's thin horizontal line.
        let mine = rawSides(col: col, row: row)
        func stronger(_ a: (TableBorderEdge, Int)?, _ b: (TableBorderEdge, Int)?) -> TableBorderEdge? {
            switch (a, b) {
            case let (x?, y?): return y.1 > x.1 ? y.0 : x.0
            case let (x?, nil): return x.0
            case let (nil, y?): return y.0
            default: return nil
            }
        }
        if row == info.firstRow { look.top = mine["top"]?.0 }
        if col == info.firstCol { look.left = mine["left"]?.0 }
        look.bottom = row == info.lastRow
            ? mine["bottom"]?.0
            : stronger(mine["bottom"], rawSides(col: col, row: row + 1)["top"])
        look.right = col == info.lastCol
            ? mine["right"]?.0
            : stronger(mine["right"], rawSides(col: col + 1, row: row)["left"])
        return look
    }
}

// MARK: - colours

struct ColorResolver {
    let themeColors: [String]
    private let tinter = Service(imp_sheetNumber: 0, imp_stringContents: [], imp_locations: [], imp_idx: [], imp_fileName: "", imp_formula: [])

    init(themeColors: [String]) { self.themeColors = themeColors }

    /// [themeIndex, tint] from BuiltinTableStyles.
    func theme(_ value: Any?) -> String? {
        guard let arr = value as? [Any], arr.count == 2,
              let idx = (arr[0] as? NSNumber)?.intValue,
              let tint = (arr[1] as? NSNumber)?.doubleValue else { return nil }
        return theme(index: idx, tint: tint)
    }

    func theme(index: Int, tint: Double) -> String? {
        guard index >= 0, index < themeColors.count, !themeColors[index].isEmpty else { return nil }
        return tinter.applyThemeTint(hex: themeColors[index], tint: tint)
    }

    /// A <color> element's attributes from a dxf.
    /// Theme slot first, rgb as fallback -- see Service.testExtractStyle's themeFirstColor.
    func color(_ attrs: [String: String]) -> String? {
        if let t = attrs["theme"], let idx = Int(t),
           let c = theme(index: idx, tint: Double(attrs["tint"] ?? "0") ?? 0) {
            return c
        }
        if let rgb = attrs["rgb"] { return tinter.hexColorString(fromARGB: rgb) }
        return nil
    }
}

// MARK: - zip helpers

struct EntryLookup {
    let archive: Archive
    private var byLowerPath = [String: String]()

    init(archive: Archive) {
        self.archive = archive
        for entry in archive { byLowerPath[entry.path.lowercased()] = entry.path }
    }

    func data(_ path: String) -> Data? {
        guard let real = byLowerPath[path.lowercased()], let entry = archive[real] else { return nil }
        var data = Data()
        guard (try? archive.extract(entry, skipCRC32: true) { data += $0 }) != nil else { return nil }
        return data
    }
}

private struct Rel {
    let type: String
    let target: String
}

private func readRels(entries: EntryLookup, partPath: String) -> [Rel] {
    let dir = (partPath as NSString).deletingLastPathComponent
    let name = (partPath as NSString).lastPathComponent
    let relsPath = dir.isEmpty ? "_rels/\(name).rels" : "\(dir)/_rels/\(name).rels"
    guard let data = entries.data(relsPath) else { return [] }
    let parser = SimpleElementParser(names: ["Relationship"])
    parser.parse(data)
    return parser.found.compactMap { el in
        guard el.attrs["TargetMode"] != "External", let target = el.attrs["Target"] else { return nil }
        return Rel(type: el.attrs["Type"] ?? "", target: target)
    }
}

// "B3" -> (col 2, row 3)
private func cellRef(_ s: Substring) -> (col: Int, row: Int)? {
    var col = 0
    var digits = ""
    for ch in s.replacingOccurrences(of: "$", with: "").uppercased() {
        if let a = ch.asciiValue, a >= 65, a <= 90, digits.isEmpty {
            col = col * 26 + Int(a - 64)
        } else if ch.isNumber {
            digits.append(ch)
        } else {
            return nil
        }
    }
    guard col > 0, let row = Int(digits), row > 0 else { return nil }
    return (col, row)
}

// MARK: - XML parsers (namespace-processed, so producers' prefixes don't matter)

class NamespacedParser: NSObject, XMLParserDelegate {
    func parse(_ data: Data) {
        let p = XMLParser(data: data)
        p.shouldProcessNamespaces = true
        p.delegate = self
        p.parse()
    }
}

private final class SimpleElementParser: NamespacedParser {
    let names: Set<String>
    var found = [(name: String, attrs: [String: String])]()
    init(names: Set<String>) { self.names = names }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if names.contains(elementName) { found.append((elementName, attributeDict)) }
    }
}

private final class TablePartParser: NamespacedParser {
    var info: TableInfo?

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        func flag(_ key: String) -> Bool { let v = a[key] ?? "0"; return v == "1" || v == "true" }
        switch elementName {
        case "table":
            let parts = (a["ref"] ?? "").split(separator: ":")
            guard let start = parts.first.flatMap(cellRef) else { return }
            let end = parts.count > 1 ? (cellRef(parts[1]) ?? start) : start
            var t = TableInfo()
            t.firstCol = min(start.col, end.col); t.lastCol = max(start.col, end.col)
            t.firstRow = min(start.row, end.row); t.lastRow = max(start.row, end.row)
            t.headerRows = Int(a["headerRowCount"] ?? "1") ?? 1
            t.totalsRows = Int(a["totalsRowCount"] ?? "0") ?? 0
            info = t
        case "tableStyleInfo":
            guard info != nil else { return }
            info!.styleName = a["name"]
            info!.showFirstColumn = flag("showFirstColumn")
            info!.showLastColumn = flag("showLastColumn")
            info!.showRowStripes = flag("showRowStripes")
            info!.showColumnStripes = flag("showColumnStripes")
        default:
            break
        }
    }
}

/// <dxfs> and <tableStyles> out of styles.xml.
final class StylesTableParser: NamespacedParser {

    struct Dxf {
        var fillAttrs: [String: String]?     // patternFill's bgColor (dxf convention) or fgColor
        var fontColorAttrs: [String: String]?
        var bold: Bool?
        var italic: Bool?
        var borders = [String: (style: String, color: [String: String])]()

        func resolved(_ colors: ColorResolver) -> ElementStyle {
            var el = ElementStyle()
            el.fill = fillAttrs.flatMap(colors.color)
            el.fontColor = fontColorAttrs.flatMap(colors.color)
            el.bold = bold
            el.italic = italic
            for (side, b) in borders where !b.style.isEmpty && b.style != "none" {
                el.borders[side] = TableBorderEdge(style: b.style, color: colors.color(b.color) ?? "")
            }
            return el
        }
    }

    struct Element { let type: String; let dxfId: Int; let size: Int }

    var dxfs = [Dxf]()
    var tableStyles = [String: [Element]]()

    private var stack = [String]()
    private var current: Dxf?
    private var currentStyle: String?
    private var borderSide: String?
    private var sawBgColor = false

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        let parent = stack.last
        stack.append(name)
        switch name {
        case "dxf" where parent == "dxfs":
            current = Dxf()
            sawBgColor = false
        case "b" where parent == "font" && current != nil:
            let v = a["val"] ?? "1"
            current!.bold = v != "0" && v != "false"
        case "i" where parent == "font" && current != nil:
            let v = a["val"] ?? "1"
            current!.italic = v != "0" && v != "false"
        case "color" where parent == "font" && current != nil:
            current!.fontColorAttrs = a
        case "bgColor" where parent == "patternFill" && current != nil:
            current!.fillAttrs = a
            sawBgColor = true
        case "fgColor" where parent == "patternFill" && current != nil:
            if !sawBgColor { current!.fillAttrs = a }
        case "top", "bottom", "left", "right", "horizontal", "vertical", "start", "end":
            guard parent == "border", current != nil else { break }
            let side = name == "start" ? "left" : name == "end" ? "right" : name
            borderSide = side
            current!.borders[side] = (a["style"] ?? "", [:])
        case "color" where borderSide != nil && current != nil:
            if let side = borderSide, let existing = current!.borders[side] {
                current!.borders[side] = (existing.style, a)
            }
        case "tableStyle":
            currentStyle = a["name"]
            if let n = currentStyle { tableStyles[n] = [] }
        case "tableStyleElement":
            if let n = currentStyle, let type = a["type"] {
                tableStyles[n]?.append(Element(type: type, dxfId: Int(a["dxfId"] ?? "") ?? -1,
                                               size: Int(a["size"] ?? "1") ?? 1))
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        if !stack.isEmpty { stack.removeLast() }
        switch name {
        case "dxf":
            if let d = current { dxfs.append(d) }
            current = nil
        case "top", "bottom", "left", "right", "horizontal", "vertical", "start", "end":
            borderSide = nil
        case "tableStyle":
            currentStyle = nil
        default:
            break
        }
    }
}
