//
//  SheetConditionalFormats.swift
//  XLSV
//
//  Read-only Excel conditional formatting for one worksheet.
//
//  Rules live in the sheet XML itself:
//    <conditionalFormatting sqref="C5:C14">
//      <cfRule type="cellIs" operator="greaterThan" dxfId="0" priority="1"><formula>30</formula></cfRule>
//    </conditionalFormatting>
//  and point at differential formats in styles.xml <dxfs> (parsed by the same
//  StylesTableParser the table styles use). No macros are involved.
//
//  Supported: cellIs (constant / quoted text / single-cell reference operands),
//  containsText, notContainsText, beginsWith, endsWith, containsBlanks,
//  notContainsBlanks, containsErrors, notContainsErrors, top10, aboveAverage,
//  duplicateValues, uniqueValues, colorScale, expression.
//  expression rules are evaluated per cell with ExcelFormula.
//  Not yet: dataBar, iconSet, timePeriod, and Excel 2010 rules stored in <extLst>.
//
//  Only populated cells (the controller's location list) are evaluated, so a rule
//  on A:A doesn't walk a million empty rows. Display-only: nothing is written back.
//

import Foundation
import ZIPFoundation

/// What conditional formatting changes on one cell. nil = leave as is.
struct CFLook: Equatable {
    var fill: String?
    var fontColor: String?
    var bold: Bool?
    var italic: Bool?
}

struct SheetConditionalFormats {

    static let empty = SheetConditionalFormats(rules: [])

    fileprivate let rules: [CFRule]

    var isEmpty: Bool { rules.isEmpty }
    var ruleCount: Int { rules.count }

    // MARK: - loading

    static func load(xlsxPath: String, sheetXML: String, themeColors: [String]) -> SheetConditionalFormats {
        guard !sheetXML.isEmpty, sheetXML.contains("conditionalFormatting") else { return .empty }
        var dxfs = [StylesTableParser.Dxf]()
        if !xlsxPath.isEmpty, let archive = Archive(url: URL(fileURLWithPath: xlsxPath), accessMode: .read),
           let stylesData = EntryLookup(archive: archive).data("xl/styles.xml") {
            let parser = StylesTableParser()
            parser.parse(stylesData)
            dxfs = parser.dxfs
        }
        return parse(sheetXML: sheetXML, dxfs: dxfs, themeColors: themeColors)
    }

    static func parse(sheetXML: String, dxfs: [StylesTableParser.Dxf], themeColors: [String]) -> SheetConditionalFormats {
        let colors = ColorResolver(themeColors: themeColors)
        let parser = CFParser(colors: colors)
        parser.parse(Data(sheetXML.utf8))
        var rules = [CFRule]()
        for var rule in parser.rules {
            if let id = rule.dxfId, id >= 0, id < dxfs.count {
                rule.style = dxfs[id].resolved(colors)
            }
            if rule.type == "expression", let f = rule.formulas.first {
                rule.expression = try? ExcelFormulaParser.parse(f)
            }
            rules.append(rule)
        }
        // Lower priority number = applied first and wins; stable for equal priorities.
        rules = rules.enumerated().sorted { a, b in
            a.element.priority != b.element.priority ? a.element.priority < b.element.priority : a.offset < b.offset
        }.map { $0.element }
        return SheetConditionalFormats(rules: rules)
    }

    // MARK: - evaluation

    /// keys: populated grid keys "col,row" (1-based). value: the cell's displayed value
    /// ("" for blank), i.e. the formula result for formula cells, text without the
    /// in-app apostrophe escape. Returns the looks of cells at least one rule matched.
    func evaluate(keys: [String], value: (String) -> String) -> [String: CFLook] {
        guard !rules.isEmpty else { return [:] }
        var cells = [(key: String, col: Int, row: Int)]()
        cells.reserveCapacity(keys.count)
        for key in keys {
            let parts = key.split(separator: ",")
            guard parts.count == 2, let c = Int(parts[0]), let r = Int(parts[1]) else { continue }
            cells.append((key, c, r))
        }
        var valueCache = [String: String]()
        func val(_ key: String) -> String {
            if let v = valueCache[key] { return v }
            let v = value(key)
            valueCache[key] = v
            return v
        }

        var looks = [String: CFLook]()
        var stopped = Set<String>()   // cells a stopIfTrue rule already matched
        for rule in rules {
            let members = cells.filter { cell in rule.ranges.contains { $0.contains(col: cell.col, row: cell.row) } }
            guard !members.isEmpty else { continue }
            let stats = RangeStats(values: members.map { val($0.key) })
            for cell in members where !stopped.contains(cell.key) {
                guard let look = rule.look(col: cell.col, row: cell.row, value: val(cell.key), stats: stats, valueAt: val) else { continue }
                var merged = looks[cell.key] ?? CFLook()
                // Earlier (higher-priority) rules keep what they set.
                if merged.fill == nil { merged.fill = look.fill }
                if merged.fontColor == nil { merged.fontColor = look.fontColor }
                if merged.bold == nil { merged.bold = look.bold }
                if merged.italic == nil { merged.italic = look.italic }
                looks[cell.key] = merged
                if rule.stopIfTrue { stopped.insert(cell.key) }
            }
        }
        return looks.filter { $0.value != CFLook() }
    }
}

// MARK: - rule

fileprivate struct CFRect {
    let c0: Int, r0: Int, c1: Int, r1: Int
    func contains(col: Int, row: Int) -> Bool { col >= c0 && col <= c1 && row >= r0 && row <= r1 }
}

fileprivate struct ColorStop {
    let type: String     // min, max, num, percent, percentile, formula
    let val: String
    var color: String?
}

fileprivate struct CFRule {
    var type = ""
    var op = ""
    var dxfId: Int?
    var priority = Int.max
    var stopIfTrue = false
    var ranges = [CFRect]()
    var formulas = [String]()
    var text = ""
    var rank = 10
    var percent = false
    var bottom = false
    var aboveAverage = true
    var equalAverage = false
    var stdDev = 0
    var stops = [ColorStop]()
    var style: ElementStyle?
    var expression: ExcelNode?     // parsed once for type="expression"

    private var anchor: (col: Int, row: Int) { (ranges.first?.c0 ?? 1, ranges.first?.r0 ?? 1) }

    func look(col: Int, row: Int, value: String, stats: RangeStats, valueAt: (String) -> String) -> CFLook? {
        if type == "colorScale" {
            guard let n = Double(value.trimmingCharacters(in: .whitespaces)),
                  let fill = colorScale(n, stats: stats) else { return nil }
            return CFLook(fill: fill)
        }
        guard matches(col: col, row: row, value: value, stats: stats, valueAt: valueAt), let s = style else { return nil }
        return CFLook(fill: s.fill, fontColor: s.fontColor, bold: s.bold, italic: s.italic)
    }

    private func matches(col: Int, row: Int, value: String, stats: RangeStats, valueAt: (String) -> String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let number = Double(trimmed)
        switch type {
        case "cellIs":
            let operands = formulas.map { operand($0, col: col, row: row, valueAt: valueAt) }
            guard !operands.isEmpty, operands.allSatisfy({ $0 != nil }) else { return false }
            let a = operands[0]!
            switch op {
            case "equal": return compare(value, a) == 0
            case "notEqual": return compare(value, a) != 0
            case "greaterThan": return compare(value, a) > 0
            case "lessThan": return compare(value, a) < 0
            case "greaterThanOrEqual": return compare(value, a) >= 0
            case "lessThanOrEqual": return compare(value, a) <= 0
            case "between", "notBetween":
                guard operands.count >= 2 else { return false }
                let b = operands[1]!
                let lo = compare(a, b) <= 0 ? a : b
                let hi = compare(a, b) <= 0 ? b : a
                let inside = compare(value, lo) >= 0 && compare(value, hi) <= 0
                return op == "between" ? inside : !inside
            default: return false
            }
        case "containsText": return !text.isEmpty && trimmed.lowercased().contains(text.lowercased())
        case "notContainsText": return !trimmed.lowercased().contains(text.lowercased())
        case "beginsWith": return trimmed.lowercased().hasPrefix(text.lowercased())
        case "endsWith": return trimmed.lowercased().hasSuffix(text.lowercased())
        case "containsBlanks": return trimmed.isEmpty
        case "notContainsBlanks": return !trimmed.isEmpty
        case "containsErrors": return RangeStats.isError(trimmed)
        case "notContainsErrors": return !RangeStats.isError(trimmed)
        case "top10":
            guard let n = number, let threshold = stats.rankThreshold(rank: rank, percent: percent, bottom: bottom) else { return false }
            return bottom ? n <= threshold : n >= threshold
        case "aboveAverage":
            guard let n = number, let avg = stats.average else { return false }
            let band = Double(stdDev) * stats.stdDev
            if aboveAverage {
                let limit = avg + band
                return equalAverage ? n >= limit : n > limit
            } else {
                let limit = avg - band
                return equalAverage ? n <= limit : n < limit
            }
        case "duplicateValues":
            return !trimmed.isEmpty && (stats.counts[RangeStats.normalized(trimmed)] ?? 0) > 1
        case "uniqueValues":
            return !trimmed.isEmpty && (stats.counts[RangeStats.normalized(trimmed)] ?? 0) == 1
        case "expression":
            // Written for the top-left cell of the first range; relative refs shift per cell.
            guard let node = expression else { return false }
            return withoutActuallyEscaping(valueAt) { valueAt in
                var ctx = ExcelFormulaContext(cell: { c, r in ExcelValue.fromCell(valueAt("\(c),\(r)")) })
                ctx.dc = col - anchor.col
                ctx.dr = row - anchor.row
                ctx.col = col
                ctx.row = row
                return ExcelFormula.evaluate(node, ctx).truthy ?? false
            }
        default:
            return false   // dataBar, iconSet, timePeriod...
        }
    }

    /// A cellIs operand: number, "quoted text", or a single (relative/absolute) cell
    /// reference. Anything else (functions, ranges, other sheets) -> nil, rule skipped.
    private func operand(_ formula: String, col: Int, row: Int, valueAt: (String) -> String) -> String? {
        let f = formula.trimmingCharacters(in: .whitespaces)
        if Double(f) != nil { return f }
        if f.count >= 2, f.hasPrefix("\""), f.hasSuffix("\"") {
            return String(f.dropFirst().dropLast()).replacingOccurrences(of: "\"\"", with: "\"")
        }
        if let ref = CFReference(f) {
            let c = ref.colAbsolute ? ref.col : ref.col + (col - anchor.col)
            let r = ref.rowAbsolute ? ref.row : ref.row + (row - anchor.row)
            guard c >= 1, r >= 1 else { return nil }
            return valueAt("\(c),\(r)")
        }
        return nil
    }

    /// Excel ordering: numbers compare numerically, text case-insensitively, any
    /// number < any text; a blank cell counts as 0 against a number, "" against text.
    private func compare(_ lhs: String, _ rhs: String) -> Int {
        let l = lhs.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = rhs.trimmingCharacters(in: .whitespacesAndNewlines)
        let ln = Double(l) ?? (l.isEmpty && Double(r) != nil ? 0 : nil)
        let rn = Double(r) ?? (r.isEmpty && Double(l) != nil ? 0 : nil)
        switch (ln, rn) {
        case let (a?, b?): return a < b ? -1 : (a > b ? 1 : 0)
        case (_?, nil): return -1
        case (nil, _?): return 1
        default:
            switch l.compare(r, options: .caseInsensitive) {
            case .orderedAscending: return -1
            case .orderedDescending: return 1
            case .orderedSame: return 0
            }
        }
    }

    private func colorScale(_ n: Double, stats: RangeStats) -> String? {
        guard stops.count >= 2, stops.allSatisfy({ $0.color != nil }) else { return nil }
        var points = [(Double, String)]()
        for stop in stops {
            guard let v = stats.cfvoValue(type: stop.type, val: stop.val) else { return nil }
            points.append((v, stop.color!))
        }
        if n <= points[0].0 { return points[0].1 }
        for i in 1..<points.count where n <= points[i].0 {
            let (v0, c0) = points[i - 1]
            let (v1, c1) = points[i]
            let t = v1 > v0 ? (n - v0) / (v1 - v0) : 1
            return SheetConditionalFormatsColor.mix(c0, c1, t)
        }
        return points[points.count - 1].1
    }
}

fileprivate struct CFReference {
    let col: Int, row: Int
    let colAbsolute: Bool, rowAbsolute: Bool

    init?(_ s: String) {
        var chars = Substring(s.uppercased())
        colAbsolute = chars.first == "$"
        if colAbsolute { chars = chars.dropFirst() }
        var c = 0
        while let ch = chars.first, let a = ch.asciiValue, a >= 65, a <= 90 {
            c = c * 26 + Int(a - 64)
            chars = chars.dropFirst()
        }
        rowAbsolute = chars.first == "$"
        if rowAbsolute { chars = chars.dropFirst() }
        guard c > 0, !chars.isEmpty, let r = Int(chars), r > 0 else { return nil }
        col = c
        row = r
    }
}

// MARK: - range statistics (top10, average, duplicates, color scales)

fileprivate struct RangeStats {
    let numbers: [Double]          // sorted ascending
    let counts: [String: Int]      // non-blank normalized values
    let average: Double?
    let stdDev: Double

    init(values: [String]) {
        var nums = [Double]()
        var counts = [String: Int]()
        for v in values {
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            if let n = Double(t) { nums.append(n) }
            counts[RangeStats.normalized(t), default: 0] += 1
        }
        nums.sort()
        numbers = nums
        self.counts = counts
        if nums.isEmpty {
            average = nil
            stdDev = 0
        } else {
            let avg = nums.reduce(0, +) / Double(nums.count)
            average = avg
            stdDev = (nums.map { ($0 - avg) * ($0 - avg) }.reduce(0, +) / Double(nums.count)).squareRoot()
        }
    }

    static func normalized(_ t: String) -> String {
        if let n = Double(t) { return "n:\(n)" }
        return "s:" + t.lowercased()
    }

    static func isError(_ t: String) -> Bool {
        ["#DIV/0!", "#N/A", "#NAME?", "#NULL!", "#NUM!", "#REF!", "#VALUE!", "#SPILL!", "#CALC!", "error", "Error"].contains(t)
    }

    func rankThreshold(rank: Int, percent: Bool, bottom: Bool) -> Double? {
        guard !numbers.isEmpty, rank > 0 else { return nil }
        let n = percent ? max(1, numbers.count * rank / 100) : rank
        let k = min(n, numbers.count)
        return bottom ? numbers[k - 1] : numbers[numbers.count - k]
    }

    func cfvoValue(type: String, val: String) -> Double? {
        guard let lo = numbers.first, let hi = numbers.last else { return nil }
        switch type {
        case "min": return lo
        case "max": return hi
        case "num", "formula": return Double(val)
        case "percent":
            guard let p = Double(val) else { return nil }
            return lo + (hi - lo) * p / 100
        case "percentile":
            guard let p = Double(val) else { return nil }
            let pos = Double(numbers.count - 1) * min(max(p, 0), 100) / 100
            let i = Int(pos.rounded(.down))
            let frac = pos - Double(i)
            return i + 1 < numbers.count ? numbers[i] + (numbers[i + 1] - numbers[i]) * frac : numbers[i]
        default: return nil
        }
    }
}

enum SheetConditionalFormatsColor {
    /// Linear RGB mix of two "#RRGGBB" colours, t in [0,1].
    static func mix(_ a: String, _ b: String, _ t: Double) -> String? {
        func rgb(_ h: String) -> (Double, Double, Double)? {
            guard h.hasPrefix("#"), h.count == 7, let v = UInt32(h.dropFirst(), radix: 16) else { return nil }
            return (Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF))
        }
        guard let x = rgb(a), let y = rgb(b) else { return nil }
        let k = min(max(t, 0), 1)
        func ch(_ p: Double, _ q: Double) -> Int { Int((p + (q - p) * k).rounded()) }
        return String(format: "#%02X%02X%02X", ch(x.0, y.0), ch(x.1, y.1), ch(x.2, y.2))
    }
}

// MARK: - XML

private final class CFParser: NamespacedParser {
    let colors: ColorResolver
    var rules = [CFRule]()

    private var ranges = [CFRect]()
    private var current: CFRule?
    private var inFormula = false
    private var formulaText = ""
    private var extDepth = 0          // Excel 2010 rules in <extLst> are skipped for now
    private var inColorScale = false
    private var colorIndex = 0

    init(colors: ColorResolver) { self.colors = colors }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        if name == "extLst" { extDepth += 1 }
        guard extDepth == 0 else { return }
        switch name {
        case "conditionalFormatting":
            ranges = CFParser.parseSqref(a["sqref"] ?? "")
        case "cfRule":
            var r = CFRule()
            r.type = a["type"] ?? ""
            r.op = a["operator"] ?? ""
            r.dxfId = a["dxfId"].flatMap { Int($0) }
            r.priority = Int(a["priority"] ?? "") ?? Int.max
            r.stopIfTrue = CFParser.flag(a["stopIfTrue"], default: false)
            r.ranges = ranges
            r.text = a["text"] ?? ""
            r.rank = Int(a["rank"] ?? "") ?? 10
            r.percent = CFParser.flag(a["percent"], default: false)
            r.bottom = CFParser.flag(a["bottom"], default: false)
            r.aboveAverage = CFParser.flag(a["aboveAverage"], default: true)
            r.equalAverage = CFParser.flag(a["equalAverage"], default: false)
            r.stdDev = Int(a["stdDev"] ?? "") ?? 0
            current = r
        case "formula" where current != nil:
            inFormula = true
            formulaText = ""
        case "colorScale" where current != nil:
            inColorScale = true
            colorIndex = 0
        case "cfvo" where inColorScale:
            current!.stops.append(ColorStop(type: a["type"] ?? "", val: a["val"] ?? ""))
        case "color" where inColorScale:
            if colorIndex < current!.stops.count {
                current!.stops[colorIndex].color = colors.color(a)
            }
            colorIndex += 1
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inFormula { formulaText += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        if name == "extLst" { extDepth -= 1; return }
        guard extDepth == 0 else { return }
        switch name {
        case "formula" where inFormula:
            current?.formulas.append(formulaText)
            inFormula = false
        case "colorScale":
            inColorScale = false
        case "cfRule":
            if let r = current, !r.ranges.isEmpty { rules.append(r) }
            current = nil
        case "conditionalFormatting":
            ranges = []
        default:
            break
        }
    }

    static func flag(_ v: String?, default d: Bool) -> Bool {
        guard let v = v else { return d }
        return v == "1" || v == "true"
    }

    /// "A1:B5 D3 C:C 4:4" -> rectangles (whole columns/rows clamped to Excel's limits).
    static func parseSqref(_ s: String) -> [CFRect] {
        s.split(separator: " ").compactMap { part in
            let ends = part.split(separator: ":").map(String.init)
            guard let a = ends.first else { return nil }
            let b = ends.count > 1 ? ends[1] : a
            func bound(_ t: String) -> (col: Int?, row: Int?) {
                var col = 0
                var digits = ""
                for ch in t.replacingOccurrences(of: "$", with: "").uppercased() {
                    if let v = ch.asciiValue, v >= 65, v <= 90, digits.isEmpty { col = col * 26 + Int(v - 64) }
                    else if ch.isNumber { digits.append(ch) }
                }
                return (col > 0 ? col : nil, Int(digits))
            }
            let p = bound(a), q = bound(b)
            let c0 = p.col ?? 1, c1 = q.col ?? 16384
            let r0 = p.row ?? 1, r1 = q.row ?? 1_048_576
            guard (p.col != nil || p.row != nil) else { return nil }
            return CFRect(c0: min(c0, c1), r0: min(r0, r1), c1: max(c0, c1), r1: max(r0, r1))
        }
    }
}
