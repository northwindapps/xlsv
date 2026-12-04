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
        guard let p = parseA1CellId(cellId) else { return nil }
        return "\(p.col),\(p.row)"
    }
}

struct PendingStyleEdit {
    var textColorHex: String?   // "#RRGGBB", nil = leave text color as-is
    var fillColorHex: String?   // "#RRGGBB" or "none" (remove fill), nil = leave fill as-is
    var fontSize: Double?       // points, nil = leave size as-is
    var bold: Bool?             // nil = leave as-is
    var italic: Bool?           // nil = leave as-is
    var underline: Bool?        // nil = leave as-is
    var strike: Bool?           // strikethrough, nil = leave as-is
    var fontName: String?       // xlsx <font><name val>, nil = leave as-is

    var isEmpty: Bool {
        textColorHex == nil && fillColorHex == nil && fontSize == nil && bold == nil && italic == nil
            && underline == nil && strike == nil && fontName == nil
    }
}

final class PendingStyleChangeSet {
    private(set) var edits: [PendingStyleEditKey: PendingStyleEdit] = [:]

    var isDirty: Bool { !edits.isEmpty }

    func record(sheetIndex: Int, cellId: String,
                textColorHex: String? = nil, fillColorHex: String? = nil, fontSize: Double? = nil,
                bold: Bool? = nil, italic: Bool? = nil, underline: Bool? = nil, strike: Bool? = nil,
                fontName: String? = nil) {
        let key = PendingStyleEditKey(sheetIndex: sheetIndex, cellId: cellId)
        var edit = edits[key] ?? PendingStyleEdit()
        if let textColorHex = textColorHex { edit.textColorHex = textColorHex }
        if let fillColorHex = fillColorHex { edit.fillColorHex = fillColorHex }
        if let fontSize = fontSize { edit.fontSize = fontSize }
        if let bold = bold { edit.bold = bold }
        if let italic = italic { edit.italic = italic }
        if let underline = underline { edit.underline = underline }
        if let strike = strike { edit.strike = strike }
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

    // Same re-keying as PendingXlsxChangeSet.remap, for row/col insert-delete.
    func remap(sheetIndex: Int, _ transform: (_ col: Int, _ row: Int) -> (col: Int, row: Int)?) {
        var remapped = edits.filter { $0.key.sheetIndex != sheetIndex }
        for (key, edit) in edits where key.sheetIndex == sheetIndex {
            guard let p = parseA1CellId(key.cellId), let t = transform(p.col, p.row) else { continue }
            remapped[PendingStyleEditKey(sheetIndex: sheetIndex, cellId: a1CellId(col: t.col, row: t.row))] = edit
        }
        edits = remapped
    }
}
