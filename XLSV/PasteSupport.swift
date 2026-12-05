//
//  PasteSupport.swift
//  XLSV
//
//  Shared by ViewController and FileFillViewController's range-panel
//  Copy / Paste: what a copied cell carries, the three paste modes, and
//  relative-reference shifting for pasted formulas.
//

import Foundation

/// The three choices offered by the Paste confirmation.
enum PasteMode {
    /// Values, formulas (references shifted to the new position) and formatting -- Excel's Ctrl+V.
    case all
    /// What each cell shows (formula results, not formulas); destination formatting kept.
    case values
    /// Formatting only; destination contents kept (format painter).
    case formatting
}

/// One copied cell, positioned relative to the copied range's top-left.
struct CopiedCell {
    let colOffset: Int
    let rowOffset: Int
    /// Raw cell text: "=B4*2" for a formula, otherwise the value.
    let content: String
    /// What the cell shows: the formula's result for a formula, else `content`.
    let value: String
    /// xf index from the workbook's styles.xml ("" = default style).
    let styleId: String
}

enum FormulaShift {

    private static let maxCol = 16_384, maxRow = 1_048_576

    // A1-style reference: optional $ before column and row. Not preceded by a
    // letter/digit/_/. (so LOG10 / Sheet2 / 1E5 don't match from the middle),
    // not followed by a letter/digit/_/( or ! (so LOG10( and Sheet2! don't
    // match as references).
    private static let refRegex = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9_.])(\$?)([A-Za-z]{1,3})(\$?)([0-9]{1,7})(?![A-Za-z0-9_(!])"#)

    /// Shifts relative references in `formula` (without the leading "=") by
    /// (dCol, dRow), the way Excel adjusts a pasted formula. `$`-anchored parts
    /// stay put, text in "double quotes" and 'quoted sheet names' is left alone,
    /// and a reference pushed off the sheet becomes #REF!.
    static func shift(_ formula: String, dCol: Int, dRow: Int) -> String {
        guard dCol != 0 || dRow != 0 else { return formula }
        let ns = formula as NSString
        let skip = quotedRanges(in: formula)
        var out = formula as NSString
        let matches = refRegex.matches(in: formula, range: NSRange(location: 0, length: ns.length))
        for m in matches.reversed() {
            if skip.contains(where: { NSLocationInRange(m.range.location, $0) }) { continue }
            let colAbs = m.range(at: 1).length > 0
            let rowAbs = m.range(at: 3).length > 0
            let letters = ns.substring(with: m.range(at: 2)).uppercased()
            guard let row = Int(ns.substring(with: m.range(at: 4))) else { continue }
            var col = 0
            for u in letters.unicodeScalars { col = col * 26 + Int(u.value) - 64 }
            guard col <= maxCol, row >= 1, row <= maxRow else { continue }  // not a cell reference

            let newCol = colAbs ? col : col + dCol
            let newRow = rowAbs ? row : row + dRow
            let replacement: String
            if newCol < 1 || newCol > maxCol || newRow < 1 || newRow > maxRow {
                replacement = "#REF!"
            } else {
                replacement = (colAbs ? "$" : "") + columnName(newCol) + (rowAbs ? "$" : "") + String(newRow)
            }
            out = out.replacingCharacters(in: m.range, with: replacement) as NSString
        }
        return out as String
    }

    static func columnName(_ n: Int) -> String {
        var n = n, s = ""
        while n > 0 {
            let r = (n - 1) % 26
            s = String(UnicodeScalar(UInt8(65 + r))) + s
            n = (n - 1) / 26
        }
        return s
    }

    /// Ranges of "string literals" and 'quoted sheet names' (both escape their
    /// quote by doubling it).
    private static func quotedRanges(in s: String) -> [NSRange] {
        let u = Array(s.utf16)
        var ranges = [NSRange](), i = 0
        while i < u.count {
            let c = u[i]
            guard c == 0x22 || c == 0x27 else { i += 1; continue }   // " or '
            let start = i
            i += 1
            while i < u.count {
                if u[i] == c {
                    if i + 1 < u.count && u[i + 1] == c { i += 2; continue }  // doubled = escaped
                    break
                }
                i += 1
            }
            ranges.append(NSRange(location: start, length: min(i, u.count - 1) - start + 1))
            i += 1
        }
        return ranges
    }
}

/// The app's own "couldn't calculate" result. Shown in the grid only: it is
/// never written into the xlsx (as a cached formula result or pasted value),
/// where Excel would read it as real text.
enum FormulaResult {
    static func isAppError(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t == "error" || t == "Error"
    }
}
