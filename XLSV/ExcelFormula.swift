//
//  ExcelFormula.swift
//  XLSV
//
//  An evaluator for Excel formulas with Excel's own value model: numbers, text,
//  TRUE/FALSE, errors and blank cells, comparison operators, "&", relative and
//  absolute references, ranges and a table of common functions.
//
//  This is separate from ASTCalculationService (CalculationService.swift), which
//  stays the numeric engine the grid uses for its own "=..." cells, with its own
//  deliberate conventions. Currently used by conditional-formatting "expression"
//  rules; meant to become the place where Excel functions are added.
//
//  Cells are read through a callback, so the evaluator knows nothing about the
//  view controllers' arrays. Relative references can be shifted by an offset
//  (a conditional-format formula is written for the top-left cell of its range
//  and applied to every cell in it).
//

import Foundation

// MARK: - values

enum ExcelValue: Equatable {
    case number(Double)
    case text(String)
    case bool(Bool)
    case error(String)      // "#DIV/0!", "#VALUE!", ...
    case blank

    /// A cell's displayed string -> value (what the grid shows / the file stored).
    static func fromCell(_ s: String) -> ExcelValue {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return .blank }
        if let n = Double(t) { return .number(n) }
        if ExcelValue.errorCodes.contains(t) { return .error(t) }
        if t == "error" || t == "Error" { return .error("#VALUE!") }   // XLSV's own failed formulas
        return .text(s)
    }

    static let errorCodes: Set<String> = ["#DIV/0!", "#N/A", "#NAME?", "#NULL!", "#NUM!", "#REF!", "#VALUE!", "#SPILL!", "#CALC!"]

    var isError: Bool { if case .error = self { return true }; return false }

    /// Truthiness for IF/AND/conditional formatting: TRUE, or a non-zero number.
    var truthy: Bool? {
        switch self {
        case .bool(let b): return b
        case .number(let n): return n != 0
        case .blank: return false
        case .text(let s):
            if s.caseInsensitiveCompare("TRUE") == .orderedSame { return true }
            if s.caseInsensitiveCompare("FALSE") == .orderedSame { return false }
            return nil
        case .error: return nil
        }
    }

    /// Number for arithmetic: blank -> 0, TRUE -> 1, numeric text -> its number.
    var asNumber: Double? {
        switch self {
        case .number(let n): return n
        case .blank: return 0
        case .bool(let b): return b ? 1 : 0
        case .text(let s): return Double(s.trimmingCharacters(in: .whitespaces))
        case .error: return nil
        }
    }

    var asText: String {
        switch self {
        case .number(let n): return ExcelValue.format(n)
        case .text(let s): return s
        case .bool(let b): return b ? "TRUE" : "FALSE"
        case .error(let e): return e
        case .blank: return ""
        }
    }

    static func format(_ n: Double) -> String {
        if n == n.rounded(), abs(n) < 1e15 { return String(Int64(n)) }
        return String(n)
    }
}

// MARK: - AST

indirect enum ExcelNode {
    case value(ExcelValue)
    case ref(CellRef)
    case range(CellRef, CellRef)
    case unary(String, ExcelNode)
    case binary(String, ExcelNode, ExcelNode)
    case percent(ExcelNode)
    case call(String, [ExcelNode])
}

struct CellRef: Equatable {
    var col: Int
    var row: Int
    var colAbsolute: Bool
    var rowAbsolute: Bool

    /// "$B$3", "B3", "B$3" ...
    init?(_ s: String) {
        var chars = Substring(s.uppercased())
        colAbsolute = chars.first == "$"
        if colAbsolute { chars = chars.dropFirst() }
        var c = 0
        var letters = 0
        while let ch = chars.first, let a = ch.asciiValue, a >= 65, a <= 90 {
            c = c * 26 + Int(a - 64)
            letters += 1
            chars = chars.dropFirst()
        }
        rowAbsolute = chars.first == "$"
        if rowAbsolute { chars = chars.dropFirst() }
        guard letters >= 1, letters <= 3, !chars.isEmpty, chars.allSatisfy({ $0.isNumber }),
              let r = Int(chars), r > 0 else { return nil }
        col = c
        row = r
    }

    func shifted(dc: Int, dr: Int) -> (col: Int, row: Int) {
        (colAbsolute ? col : col + dc, rowAbsolute ? row : row + dr)
    }
}

enum ExcelFormulaError: Error {
    case syntax(String)
}

// MARK: - parsing

struct ExcelFormulaParser {
    private enum Token: Equatable {
        case number(Double), string(String), name(String), error(String)
        case op(String), lparen, rparen, comma, colon
    }

    private var tokens = [Token]()
    private var pos = 0

    static func parse(_ formula: String) throws -> ExcelNode {
        var p = ExcelFormulaParser()
        var f = formula.trimmingCharacters(in: .whitespacesAndNewlines)
        if f.hasPrefix("=") { f.removeFirst() }
        p.tokens = try tokenize(f)
        let node = try p.parseComparison()
        guard p.pos == p.tokens.count else { throw ExcelFormulaError.syntax("unexpected token") }
        return node
    }

    private static func tokenize(_ s: String) throws -> [Token] {
        var out = [Token]()
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch.isWhitespace { i += 1; continue }
            if ch == "\"" {
                var text = ""
                i += 1
                while i < chars.count {
                    if chars[i] == "\"" {
                        if i + 1 < chars.count, chars[i + 1] == "\"" { text.append("\""); i += 2; continue }
                        break
                    }
                    text.append(chars[i]); i += 1
                }
                guard i < chars.count else { throw ExcelFormulaError.syntax("unterminated string") }
                i += 1
                out.append(.string(text))
                continue
            }
            if ch.isNumber || (ch == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                var j = i
                while j < chars.count, chars[j].isNumber || chars[j] == "." { j += 1 }
                if j < chars.count, chars[j] == "E" || chars[j] == "e",
                   j + 1 < chars.count, chars[j + 1].isNumber || ((chars[j + 1] == "+" || chars[j + 1] == "-") && j + 2 < chars.count && chars[j + 2].isNumber) {
                    j += 2
                    while j < chars.count, chars[j].isNumber { j += 1 }
                }
                // A row-only token like "3" in "3:3" is still a number here; ranges use refs.
                guard let n = Double(String(chars[i..<j])) else { throw ExcelFormulaError.syntax("bad number") }
                out.append(.number(n))
                i = j
                continue
            }
            if ch == "#" {
                let rest = String(chars[i...]).uppercased()
                guard let code = ExcelValue.errorCodes.sorted(by: { $0.count > $1.count })
                        .first(where: { rest.hasPrefix($0) }) else {
                    throw ExcelFormulaError.syntax("unknown error literal")
                }
                out.append(.error(code))
                i += code.count
                continue
            }
            if ch.isLetter || ch == "$" || ch == "_" {
                var j = i
                while j < chars.count, chars[j].isLetter || chars[j].isNumber || "$_.".contains(chars[j]) { j += 1 }
                out.append(.name(String(chars[i..<j])))
                i = j
                continue
            }
            switch ch {
            case "(": out.append(.lparen)
            case ")": out.append(.rparen)
            case ",", ";": out.append(.comma)
            case ":": out.append(.colon)
            case "<":
                if i + 1 < chars.count, chars[i + 1] == "=" || chars[i + 1] == ">" {
                    out.append(.op("<" + String(chars[i + 1]))); i += 2; continue
                }
                out.append(.op("<"))
            case ">":
                if i + 1 < chars.count, chars[i + 1] == "=" { out.append(.op(">=")); i += 2; continue }
                out.append(.op(">"))
            case "=", "+", "-", "*", "/", "^", "&", "%":
                out.append(.op(String(ch)))
            default:
                throw ExcelFormulaError.syntax("unexpected character \(ch)")
            }
            i += 1
        }
        return out
    }

    private var peek: Token? { pos < tokens.count ? tokens[pos] : nil }

    private mutating func next() -> Token? {
        defer { pos += 1 }
        return peek
    }

    private mutating func eat(_ t: Token) -> Bool {
        if peek == t { pos += 1; return true }
        return false
    }

    // Precedence, lowest first: comparison, &, + -, * /, ^, unary -, %.
    private mutating func parseComparison() throws -> ExcelNode {
        var lhs = try parseConcat()
        while case .op(let o)? = peek, ["=", "<>", "<", ">", "<=", ">="].contains(o) {
            pos += 1
            lhs = .binary(o, lhs, try parseConcat())
        }
        return lhs
    }

    private mutating func parseConcat() throws -> ExcelNode {
        var lhs = try parseAdditive()
        while eat(.op("&")) { lhs = .binary("&", lhs, try parseAdditive()) }
        return lhs
    }

    private mutating func parseAdditive() throws -> ExcelNode {
        var lhs = try parseMultiplicative()
        while case .op(let o)? = peek, o == "+" || o == "-" {
            pos += 1
            lhs = .binary(o, lhs, try parseMultiplicative())
        }
        return lhs
    }

    private mutating func parseMultiplicative() throws -> ExcelNode {
        var lhs = try parsePower()
        while case .op(let o)? = peek, o == "*" || o == "/" {
            pos += 1
            lhs = .binary(o, lhs, try parsePower())
        }
        return lhs
    }

    private mutating func parsePower() throws -> ExcelNode {
        var lhs = try parseUnary()
        while eat(.op("^")) { lhs = .binary("^", lhs, try parseUnary()) }
        return lhs
    }

    private mutating func parseUnary() throws -> ExcelNode {
        if eat(.op("-")) { return .unary("-", try parseUnary()) }
        if eat(.op("+")) { return try parseUnary() }
        var node = try parsePrimary()
        while eat(.op("%")) { node = .percent(node) }
        return node
    }

    private mutating func parsePrimary() throws -> ExcelNode {
        guard let t = next() else { throw ExcelFormulaError.syntax("unexpected end") }
        switch t {
        case .number(let n): return .value(.number(n))
        case .string(let s): return .value(.text(s))
        case .error(let e): return .value(.error(e))
        case .lparen:
            let inner = try parseComparison()
            guard eat(.rparen) else { throw ExcelFormulaError.syntax("missing )") }
            return inner
        case .name(let raw):
            var name = raw.uppercased()
            for prefix in ["_XLFN._XLWS.", "_XLFN.", "_XLWS."] where name.hasPrefix(prefix) {
                name.removeFirst(prefix.count)
            }
            if eat(.lparen) {
                var args = [ExcelNode]()
                if !eat(.rparen) {
                    repeat {
                        if peek == .comma || peek == .rparen { args.append(.value(.blank)); continue }
                        args.append(try parseComparison())
                    } while eat(.comma)
                    guard eat(.rparen) else { throw ExcelFormulaError.syntax("missing ) after \(name)") }
                }
                return .call(name, args)
            }
            if let ref = CellRef(raw) {
                if eat(.colon) {
                    guard case .name(let raw2)? = next(), let ref2 = CellRef(raw2) else {
                        throw ExcelFormulaError.syntax("bad range")
                    }
                    return .range(ref, ref2)
                }
                return .ref(ref)
            }
            if name == "TRUE" { return .value(.bool(true)) }
            if name == "FALSE" { return .value(.bool(false)) }
            throw ExcelFormulaError.syntax("unknown name \(raw)")   // defined names, other sheets: not yet
        default:
            throw ExcelFormulaError.syntax("unexpected token")
        }
    }
}

// MARK: - evaluation

struct ExcelFormulaContext {
    /// Value of the cell at (col,row), 1-based.
    var cell: (Int, Int) -> ExcelValue
    /// Offset applied to relative references (conditional formatting: target - anchor).
    var dc = 0
    var dr = 0
    /// The cell the formula is evaluated for (ROW(), COLUMN()).
    var col = 1
    var row = 1
    /// Today's date as an Excel serial; injectable for tests.
    var today: Double = ExcelDate.serial(from: Date())
}

enum ExcelFormula {

    static func evaluate(_ formula: String, _ ctx: ExcelFormulaContext) -> ExcelValue {
        guard let node = try? ExcelFormulaParser.parse(formula) else { return .error("#NAME?") }
        return evaluate(node, ctx)
    }

    static func evaluate(_ node: ExcelNode, _ ctx: ExcelFormulaContext) -> ExcelValue {
        switch node {
        case .value(let v):
            return v
        case .ref(let r):
            let (c, rw) = r.shifted(dc: ctx.dc, dr: ctx.dr)
            guard c >= 1, rw >= 1 else { return .error("#REF!") }
            return ctx.cell(c, rw)
        case .range(let a, _):
            // A range used where one value is expected: Excel's implicit intersection
            // is out of scope; use the first cell.
            let (c, rw) = a.shifted(dc: ctx.dc, dr: ctx.dr)
            return c >= 1 && rw >= 1 ? ctx.cell(c, rw) : .error("#REF!")
        case .percent(let n):
            let v = evaluate(n, ctx)
            if v.isError { return v }
            guard let x = v.asNumber else { return .error("#VALUE!") }
            return .number(x / 100)
        case .unary(_, let n):
            let v = evaluate(n, ctx)
            if v.isError { return v }
            guard let x = v.asNumber else { return .error("#VALUE!") }
            return .number(-x)
        case .binary(let op, let l, let r):
            return binary(op, evaluate(l, ctx), evaluate(r, ctx))
        case .call(let name, let args):
            return ExcelFunctions.call(name, args, ctx)
        }
    }

    /// Values of an argument, expanding ranges (for SUM, AND, COUNT...).
    static func values(_ node: ExcelNode, _ ctx: ExcelFormulaContext) -> [ExcelValue] {
        if case .range(let a, let b) = node {
            let (c0, r0) = a.shifted(dc: ctx.dc, dr: ctx.dr)
            let (c1, r1) = b.shifted(dc: ctx.dc, dr: ctx.dr)
            guard min(c0, c1) >= 1, min(r0, r1) >= 1 else { return [.error("#REF!")] }
            // Guard against whole-column style ranges blowing up.
            guard (abs(c1 - c0) + 1) * (abs(r1 - r0) + 1) <= 200_000 else { return [.error("#NUM!")] }
            var out = [ExcelValue]()
            for rw in min(r0, r1)...max(r0, r1) {
                for c in min(c0, c1)...max(c0, c1) { out.append(ctx.cell(c, rw)) }
            }
            return out
        }
        return [evaluate(node, ctx)]
    }

    static func binary(_ op: String, _ a: ExcelValue, _ b: ExcelValue) -> ExcelValue {
        if case .error = a { return a }
        if case .error = b { return b }
        switch op {
        case "&":
            return .text(a.asText + b.asText)
        case "=", "<>", "<", ">", "<=", ">=":
            let c = compare(a, b)
            switch op {
            case "=": return .bool(c == 0)
            case "<>": return .bool(c != 0)
            case "<": return .bool(c < 0)
            case ">": return .bool(c > 0)
            case "<=": return .bool(c <= 0)
            default: return .bool(c >= 0)
            }
        default:
            guard let x = a.asNumber, let y = b.asNumber else { return .error("#VALUE!") }
            switch op {
            case "+": return .number(x + y)
            case "-": return .number(x - y)
            case "*": return .number(x * y)
            case "/": return y == 0 ? .error("#DIV/0!") : .number(x / y)
            case "^": return .number(pow(x, y))
            default: return .error("#VALUE!")
            }
        }
    }

    /// Excel ordering: numbers < text < booleans; text compares case-insensitively;
    /// a blank cell equals 0, "" or FALSE depending on what it's compared with.
    static func compare(_ a: ExcelValue, _ b: ExcelValue) -> Int {
        func rank(_ v: ExcelValue) -> Int {
            switch v { case .number: return 0; case .text: return 1; case .bool: return 2; default: return 0 }
        }
        var a = a, b = b
        if a == .blank { a = blankLike(b) }
        if b == .blank { b = blankLike(a) }
        switch (a, b) {
        case let (.number(x), .number(y)): return x < y ? -1 : (x > y ? 1 : 0)
        case let (.text(x), .text(y)):
            switch x.compare(y, options: .caseInsensitive) {
            case .orderedAscending: return -1
            case .orderedDescending: return 1
            case .orderedSame: return 0
            }
        case let (.bool(x), .bool(y)): return x == y ? 0 : (x ? 1 : -1)
        default: return rank(a) < rank(b) ? -1 : (rank(a) > rank(b) ? 1 : 0)
        }
    }

    private static func blankLike(_ other: ExcelValue) -> ExcelValue {
        switch other {
        case .text: return .text("")
        case .bool: return .bool(false)
        default: return .number(0)
        }
    }
}

// MARK: - dates (1900 date system, as Excel stores them)

enum ExcelDate {
    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private static let epoch = DateComponents(year: 1899, month: 12, day: 30)

    /// Serial for a local calendar date (time of day dropped).
    static func serial(from date: Date) -> Double {
        let d = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return serial(year: d.year!, month: d.month!, day: d.day!)
    }

    static func serial(year: Int, month: Int, day: Int) -> Double {
        // DateComponents normalizes overflowing months/days, as Excel's DATE() does.
        let start = utc.date(from: epoch)!
        let target = utc.date(from: DateComponents(year: year, month: month, day: day))!
        return (target.timeIntervalSince(start) / 86400).rounded()
    }

    static func components(_ serial: Double) -> (year: Int, month: Int, day: Int)? {
        guard serial >= 0 else { return nil }
        let start = utc.date(from: epoch)!
        let date = start.addingTimeInterval(serial.rounded(.down) * 86400)
        let d = utc.dateComponents([.year, .month, .day], from: date)
        return (d.year!, d.month!, d.day!)
    }
}

// MARK: - functions

enum ExcelFunctions {

    static func call(_ name: String, _ args: [ExcelNode], _ ctx: ExcelFormulaContext) -> ExcelValue {
        func arg(_ i: Int) -> ExcelValue { i < args.count ? ExcelFormula.evaluate(args[i], ctx) : .blank }
        func num(_ i: Int) -> Double? { arg(i).asNumber }
        func all() -> [ExcelValue] { args.flatMap { ExcelFormula.values($0, ctx) } }
        func firstError(_ vs: [ExcelValue]) -> ExcelValue? { vs.first { $0.isError } }
        // Numbers for SUM-like functions: from ranges only real numbers count (text and
        // blanks are skipped); direct arguments are coerced.
        func numbers() -> Result<[Double], ExcelValueError> {
            var out = [Double]()
            for a in args {
                if case .range = a {
                    for v in ExcelFormula.values(a, ctx) {
                        if case .error(let e) = v { return .failure(ExcelValueError(e)) }
                        if case .number(let n) = v { out.append(n) }
                    }
                } else {
                    let v = ExcelFormula.evaluate(a, ctx)
                    if case .error(let e) = v { return .failure(ExcelValueError(e)) }
                    guard let n = v.asNumber else { return .failure(ExcelValueError("#VALUE!")) }
                    out.append(n)
                }
            }
            return .success(out)
        }
        func text(_ i: Int) -> String { arg(i).asText }

        switch name {
        // logic
        case "TRUE": return .bool(true)
        case "FALSE": return .bool(false)
        case "NOT":
            let v = arg(0)
            if v.isError { return v }
            guard let t = v.truthy else { return .error("#VALUE!") }
            return .bool(!t)
        case "AND", "OR":
            let vs = all()
            if let e = firstError(vs) { return e }
            let flags = vs.compactMap { v -> Bool? in
                if case .text = v { return nil }   // text in ranges is ignored
                if case .blank = v { return nil }
                return v.truthy
            }
            guard !flags.isEmpty else { return .error("#VALUE!") }
            return .bool(name == "AND" ? flags.allSatisfy { $0 } : flags.contains(true))
        case "IF":
            let c = arg(0)
            if c.isError { return c }
            guard let t = c.truthy else { return .error("#VALUE!") }
            if t { return args.count > 1 ? arg(1) : .bool(true) }
            return args.count > 2 ? arg(2) : .bool(false)
        case "IFERROR":
            let v = arg(0)
            return v.isError ? arg(1) : v

        // information
        case "ISNUMBER": if case .number = arg(0) { return .bool(true) }; return .bool(false)
        case "ISTEXT": if case .text = arg(0) { return .bool(true) }; return .bool(false)
        case "ISBLANK": return .bool(arg(0) == .blank)
        case "ISERROR": return .bool(arg(0).isError)
        case "ISNA": return .bool(arg(0) == .error("#N/A"))
        case "ISEVEN", "ISODD":
            let v = arg(0)
            if v.isError { return v }
            guard let n = v.asNumber else { return .error("#VALUE!") }
            let even = Int(n.rounded(.towardZero)) % 2 == 0
            return .bool(name == "ISEVEN" ? even : !even)
        case "ROW": return .number(Double(rowOrCol(args.first, ctx, row: true)))
        case "COLUMN": return .number(Double(rowOrCol(args.first, ctx, row: false)))

        // math
        case "SUM":
            switch numbers() { case .success(let ns): return .number(ns.reduce(0, +)); case .failure(let e): return .error(e.code) }
        case "AVERAGE":
            switch numbers() {
            case .success(let ns): return ns.isEmpty ? .error("#DIV/0!") : .number(ns.reduce(0, +) / Double(ns.count))
            case .failure(let e): return .error(e.code)
            }
        case "MIN", "MAX":
            switch numbers() {
            case .success(let ns): return .number(ns.isEmpty ? 0 : (name == "MIN" ? ns.min()! : ns.max()!))
            case .failure(let e): return .error(e.code)
            }
        case "COUNT":
            return .number(Double(all().filter { if case .number = $0 { return true }; return false }.count))
        case "COUNTA":
            return .number(Double(all().filter { $0 != .blank }.count))
        case "COUNTBLANK":
            return .number(Double(all().filter { $0 == .blank || $0 == .text("") }.count))
        case "COUNTIF":
            guard args.count == 2 else { return .error("#VALUE!") }
            let matcher = Criteria(arg(1))
            return .number(Double(ExcelFormula.values(args[0], ctx).filter(matcher.matches).count))
        case "ABS": return unaryMath(arg(0)) { abs($0) }
        case "INT": return unaryMath(arg(0)) { $0.rounded(.down) }
        case "ROUND", "ROUNDUP", "ROUNDDOWN":
            guard let x = num(0), let d = num(1) else { return firstError([arg(0), arg(1)]) ?? .error("#VALUE!") }
            let f = pow(10, d.rounded(.towardZero))
            let rule: FloatingPointRoundingRule = name == "ROUND" ? .toNearestOrAwayFromZero : (name == "ROUNDUP" ? .awayFromZero : .towardZero)
            return .number((x * f).rounded(rule) / f)
        case "MOD":
            guard let x = num(0), let y = num(1) else { return firstError([arg(0), arg(1)]) ?? .error("#VALUE!") }
            guard y != 0 else { return .error("#DIV/0!") }
            return .number(x - y * (x / y).rounded(.down))

        // text
        case "LEN": return arg(0).isError ? arg(0) : .number(Double(text(0).count))
        case "LEFT", "RIGHT":
            let v = arg(0)
            if v.isError { return v }
            let n = args.count > 1 ? Int(num(1) ?? -1) : 1
            guard n >= 0 else { return .error("#VALUE!") }
            let s = v.asText
            return .text(String(name == "LEFT" ? s.prefix(n) : s.suffix(n)))
        case "MID":
            let v = arg(0)
            if v.isError { return v }
            guard let start = num(1), let len = num(2), start >= 1, len >= 0 else { return .error("#VALUE!") }
            let chars = Array(v.asText)
            let from = min(Int(start) - 1, chars.count)
            return .text(String(chars[from..<min(from + Int(len), chars.count)]))
        case "UPPER": return arg(0).isError ? arg(0) : .text(text(0).uppercased())
        case "LOWER": return arg(0).isError ? arg(0) : .text(text(0).lowercased())
        case "TRIM":
            if arg(0).isError { return arg(0) }
            return .text(text(0).split(separator: " ", omittingEmptySubsequences: true).joined(separator: " "))
        case "EXACT": return .bool(text(0) == text(1))
        case "CONCATENATE", "CONCAT":
            let vs = all()
            if let e = firstError(vs) { return e }
            return .text(vs.map { $0.asText }.joined())
        case "SEARCH", "FIND":
            let needle = text(0), hay = text(1)
            let start = args.count > 2 ? Int(num(2) ?? 1) : 1
            guard start >= 1, start <= hay.count + 1 else { return .error("#VALUE!") }
            let from = hay.index(hay.startIndex, offsetBy: start - 1)
            let opts: String.CompareOptions = name == "SEARCH" ? [.caseInsensitive] : []
            guard let r = hay.range(of: needle, options: opts, range: from..<hay.endIndex) else { return .error("#VALUE!") }
            return .number(Double(hay.distance(from: hay.startIndex, to: r.lowerBound) + 1))
        case "VALUE":
            let v = arg(0)
            if v.isError { return v }
            guard let n = v.asNumber else { return .error("#VALUE!") }
            return .number(n)

        // dates
        case "TODAY": return .number(ctx.today)
        case "DATE":
            guard let y = num(0), let m = num(1), let d = num(2) else { return .error("#VALUE!") }
            return .number(ExcelDate.serial(year: Int(y), month: Int(m), day: Int(d)))
        case "YEAR", "MONTH", "DAY":
            let v = arg(0)
            if v.isError { return v }
            guard let s = v.asNumber, let c = ExcelDate.components(s) else { return .error("#VALUE!") }
            return .number(Double(name == "YEAR" ? c.year : (name == "MONTH" ? c.month : c.day)))
        case "EDATE":
            guard let s = num(0), let m = num(1), let c = ExcelDate.components(s) else { return .error("#VALUE!") }
            // Clamp the day to the target month's length, as Excel does.
            let target = ExcelDate.serial(year: c.year, month: c.month + Int(m), day: 1)
            guard let t = ExcelDate.components(target) else { return .error("#NUM!") }
            let nextMonth = ExcelDate.serial(year: t.year, month: t.month + 1, day: 1)
            let lastDay = Int(nextMonth - target)
            return .number(target + Double(min(c.day, lastDay) - 1))
        case "WEEKDAY":
            guard let s = num(0) else { return .error("#VALUE!") }
            let type = args.count > 1 ? Int(num(1) ?? 1) : 1
            let sundayBased = (Int(s.rounded(.down)) + 6) % 7 + 1   // 1 = Sunday
            switch type {
            case 1: return .number(Double(sundayBased))
            case 2: return .number(Double((sundayBased + 5) % 7 + 1))
            case 3: return .number(Double((sundayBased + 5) % 7))
            default: return .error("#NUM!")
            }

        default:
            return .error("#NAME?")
        }
    }

    private static func unaryMath(_ v: ExcelValue, _ f: (Double) -> Double) -> ExcelValue {
        if v.isError { return v }
        guard let x = v.asNumber else { return .error("#VALUE!") }
        return .number(f(x))
    }

    private static func rowOrCol(_ node: ExcelNode?, _ ctx: ExcelFormulaContext, row: Bool) -> Int {
        switch node {
        case .ref(let r)?, .range(let r, _)?:
            let (c, rw) = r.shifted(dc: ctx.dc, dr: ctx.dr)
            return row ? rw : c
        default:
            return row ? ctx.row : ctx.col
        }
    }
}

struct ExcelValueError: Error {
    let code: String
    init(_ code: String) { self.code = code }
}

/// COUNTIF-style criteria: 5, ">5", "<>x", "=abc", "ab*" (wildcards * and ?).
struct Criteria {
    private let op: String
    private let operand: ExcelValue
    private let pattern: NSRegularExpression?

    init(_ v: ExcelValue) {
        var op = "="
        var rest = v.asText
        if case .text(let s) = v {
            for candidate in ["<>", "<=", ">=", "<", ">", "="] where s.hasPrefix(candidate) {
                op = candidate
                rest = String(s.dropFirst(candidate.count))
                break
            }
        }
        self.op = op
        if case .number = v { operand = v }
        else if let n = Double(rest) { operand = .number(n) }
        else { operand = rest.isEmpty ? .blank : .text(rest) }
        if case .text(let t) = operand, op == "=" || op == "<>", t.contains("*") || t.contains("?") {
            let escaped = NSRegularExpression.escapedPattern(for: t)
                .replacingOccurrences(of: "\\*", with: ".*").replacingOccurrences(of: "\\?", with: ".")
            pattern = try? NSRegularExpression(pattern: "^" + escaped + "$", options: [.caseInsensitive])
        } else {
            pattern = nil
        }
    }

    func matches(_ v: ExcelValue) -> Bool {
        if let p = pattern {
            let s = v.asText
            let hit = p.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
            return op == "=" ? hit : !hit
        }
        if operand == .blank {
            let empty = v == .blank || v == .text("")
            return op == "<>" ? !empty : (op == "=" ? empty : false)
        }
        // Numbers only match numbers (and numeric text), text only text, as COUNTIF does.
        var value = v
        switch (operand, v) {
        case (.number, .number), (.text, .text), (.bool, .bool): break
        case (.number, .text(let s)) where Double(s.trimmingCharacters(in: .whitespaces)) != nil:
            value = .number(Double(s.trimmingCharacters(in: .whitespaces))!)
        default: return op == "<>"
        }
        let c = ExcelFormula.compare(value, operand)
        switch op {
        case "=": return c == 0
        case "<>": return c != 0
        case "<": return c < 0
        case ">": return c > 0
        case "<=": return c <= 0
        default: return c >= 0
        }
    }
}
