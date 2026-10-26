//
//  PendingStyleChangeSet.swift
//  XLSV
//
//  In-memory tracking of per-cell style edits (text color / fill color / font
//  size) made from the in-app format panel that haven't been written to the
//  .xlsx yet. Sibling of PendingXlsxChangeSet -- kept separate because style
//  edits are resolved through StyleTableEditor at flush time (one styles.xml
//  rewrite for the whole batch), not spliced per-edit.
//
//  Each entry is a *delta*: only the attributes the user actually changed are
//  non-nil. Repeated edits to the same cell merge (last write wins per attribute),
//  so toggling text color then font size on one cell leaves a single entry
//  carrying both.
//

import Foundation

struct PendingStyleEditKey: Hashable {
    let sheetIndex: Int
    let cellId: String   // A1-style, same as PendingXlsxEditKey

    /// The grid's "col,row" location key for cellId ("B3" -> "2,3", column A = 1).
    var gridKey: String? {
        var col = 0
        var digits = ""
        for ch in cellId.uppercased() {
            if let v = ch.asciiValue, v >= 65, v <= 90, digits.isEmpty {
                col = col * 26 + Int(v - 64)
            } else if ch.isNumber {
                digits.append(ch)
            } else {
                return nil
            }
        }
        guard col > 0, let row = Int(digits) else { return nil }
        return "\(col),\(row)"
    }
}

struct PendingStyleEdit {
    var textColorHex: String?   // "#RRGGBB", nil = leave text color as-is
    var fillColorHex: String?   // "#RRGGBB", nil = leave fill as-is
    var fontSize: Double?       // points, nil = leave size as-is
    var bold: Bool?             // nil = leave as-is
    var italic: Bool?           // nil = leave as-is
    var fontName: String?       // xlsx <font><name val>, nil = leave as-is

    var isEmpty: Bool {
        textColorHex == nil && fillColorHex == nil && fontSize == nil && bold == nil && italic == nil && fontName == nil
    }
}

final class PendingStyleChangeSet {
    private(set) var edits: [PendingStyleEditKey: PendingStyleEdit] = [:]

    var isDirty: Bool { !edits.isEmpty }

    func record(sheetIndex: Int, cellId: String,
                textColorHex: String? = nil, fillColorHex: String? = nil, fontSize: Double? = nil,
                bold: Bool? = nil, italic: Bool? = nil, fontName: String? = nil) {
        let key = PendingStyleEditKey(sheetIndex: sheetIndex, cellId: cellId)
        var edit = edits[key] ?? PendingStyleEdit()
        if let textColorHex = textColorHex { edit.textColorHex = textColorHex }
        if let fillColorHex = fillColorHex { edit.fillColorHex = fillColorHex }
        if let fontSize = fontSize { edit.fontSize = fontSize }
        if let bold = bold { edit.bold = bold }
        if let italic = italic { edit.italic = italic }
        if let fontName = fontName { edit.fontName = fontName }
        guard !edit.isEmpty else { return }
        edits[key] = edit
    }

    func edits(forSheet sheetIndex: Int) -> [PendingStyleEditKey: PendingStyleEdit] {
        edits.filter { $0.key.sheetIndex == sheetIndex }
    }

    func clear() {
        edits.removeAll()
    }
}
