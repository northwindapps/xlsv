//
//  PendingXlsxChangeSet.swift
//  XLSV
//
//  In-memory tracking of xlsx cell edits that haven't been written to disk yet.
//  Used by both FileFillViewController and ViewController, each owning its own
//  instance keyed against its own open file (imported_xlsx_file_path /
//  local_xlsx_file_path respectively) -- see the deferred-write redesign notes.
//

import Foundation

struct PendingXlsxEditKey: Hashable {
    let sheetIndex: Int
    let cellId: String   // A1-style, e.g. "O2" -- same format excelEntry already uses
}

struct PendingXlsxEdit {
    var content: String          // literal value or "=formula" (excelEntry's `element`)
    var calculatedValue: String  // resolved value if content is a formula, else "" (excelEntry's `calculated`)
}

// Deliberately narrow: just location (the dictionary key), content, and the
// already-resolved calculated value -- no style/border fields. Style is
// looked up fresh at flush time from appd.excelStyleLocationAlphabet/
// excelStyleIdx, exactly as testUpdateString already does internally, so
// there's nothing else this object needs to carry.
final class PendingXlsxChangeSet {
    private(set) var edits: [PendingXlsxEditKey: PendingXlsxEdit] = [:]

    var isDirty: Bool { !edits.isEmpty }

    func record(sheetIndex: Int, cellId: String, content: String, calculatedValue: String) {
        edits[PendingXlsxEditKey(sheetIndex: sheetIndex, cellId: cellId)] =
            PendingXlsxEdit(content: content, calculatedValue: calculatedValue)
    }

    func edits(forSheet sheetIndex: Int) -> [PendingXlsxEditKey: PendingXlsxEdit] {
        edits.filter { $0.key.sheetIndex == sheetIndex }
    }

    func clear() {
        edits.removeAll()
    }

    // Row/col insert-delete shift every cell's address, but these edits are
    // keyed by the old one -- re-key them with the same shift the operation
    // applied (nil = the cell was deleted). Left alone, the reload's
    // reapplyPendingXlsxChanges put the old value back at the old address.
    func remap(sheetIndex: Int, _ transform: (_ col: Int, _ row: Int) -> (col: Int, row: Int)?) {
        var remapped = edits.filter { $0.key.sheetIndex != sheetIndex }
        for (key, edit) in edits where key.sheetIndex == sheetIndex {
            guard let p = parseA1CellId(key.cellId), let t = transform(p.col, p.row) else { continue }
            remapped[PendingXlsxEditKey(sheetIndex: sheetIndex, cellId: a1CellId(col: t.col, row: t.row))] = edit
        }
        edits = remapped
    }
}

/// "B3" -> (col: 2, row: 3), column A = 1. nil for anything that isn't letters-then-digits.
func parseA1CellId(_ cellId: String) -> (col: Int, row: Int)? {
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
    return (col, row)
}

/// (col: 2, row: 3) -> "B3", column A = 1.
func a1CellId(col: Int, row: Int) -> String {
    var n = col
    var letters = ""
    while n > 0 {
        letters = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + letters
        n = (n - 1) / 26
    }
    return letters + String(row)
}
