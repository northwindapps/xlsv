//
//  SheetDeleter.swift
//  XLSV
//
//  Removes one worksheet from an unzipped xlsx package, keeping every part
//  that refers to sheets consistent. Replaces the old testDeleteSheetBox
//  splice, which (found by XlsxIntegrityChecker, 2026-12-05):
//    - left the sheet's <Override> in [Content_Types].xml,
//    - deleted "sheet<sheetId>.xml" instead of the relationship's target --
//      in files where sheetId and file number differ that destroys ANOTHER
//      sheet's data,
//    - never shifted definedName localSheetId / workbookView activeTab,
//    - left calcChain.xml pointing at the deleted sheet,
//    - put the raw sheet name into a regex (names with ( + . & broke it).
//  Every edit is computed before anything is written.
//

import Foundation

enum SheetDeleter {

    enum Failure: Error {
        case missingParts
        case sheetNotFound(String)
        case lastVisibleSheet
        case relationshipNotFound(String)
    }

    static func deleteSheet(named sheetName: String, packageDir: URL) throws {
        let fm = FileManager.default
        let wbURL = packageDir.appendingPathComponent("xl/workbook.xml")
        let relsURL = packageDir.appendingPathComponent("xl/_rels/workbook.xml.rels")
        let ctURL = packageDir.appendingPathComponent("[Content_Types].xml")
        guard let wb = try? String(contentsOf: wbURL, encoding: .utf8),
              var rels = try? String(contentsOf: relsURL, encoding: .utf8),
              var ct = try? String(contentsOf: ctURL, encoding: .utf8) else {
            throw Failure.missingParts
        }

        // --- Find the <sheet> and its position among all sheets.
        let wbNS = wb as NSString
        let sheetTags = matches(#"<(?:[A-Za-z_][\w.-]*:)?sheet\b[^>]*>"#, in: wb)
        let tags = sheetTags.map { wbNS.substring(with: $0) }
        guard let idx = tags.firstIndex(where: { unescape(SheetDuplicator.attribute("name", in: $0) ?? "") == sheetName }) else {
            throw Failure.sheetNotFound(sheetName)
        }
        let remainingVisible = tags.enumerated().filter { i, t in
            i != idx && !["hidden", "veryHidden"].contains(SheetDuplicator.attribute("state", in: t) ?? "")
        }
        guard !remainingVisible.isEmpty else { throw Failure.lastVisibleSheet }
        let newCount = tags.count - 1

        guard let rid = firstMatchGroup(#"\s[A-Za-z_][\w.-]*:id\s*=\s*"([^"]*)""#, in: tags[idx]),
              let rel = SheetDuplicator.parseRelationships(rels).first(where: { $0.id == rid }) else {
            throw Failure.relationshipNotFound(sheetName)
        }
        let sheetPart = resolve(rel.target, base: "xl")

        // --- workbook.xml: drop the tag, fix sheet-index references.
        var newWB = wbNS.replacingCharacters(in: sheetTags[idx], with: "")

        // definedName localSheetId is a 0-based index into <sheets>.
        let dnRanges = matches(#"<((?:[A-Za-z_][\w.-]*:)?)definedName\b[^>]*?(?:/>|>[\s\S]*?</\1definedName>)"#, in: newWB)
        for r in dnRanges.reversed() {
            let ns = newWB as NSString
            let el = ns.substring(with: r)
            let open = String(el[..<(el.firstIndex(of: ">") ?? el.endIndex)])
            guard let v = SheetDuplicator.attribute("localSheetId", in: open).flatMap(Int.init) else { continue }
            if v == idx {
                newWB = ns.replacingCharacters(in: r, with: "")
            } else if v > idx {
                newWB = ns.replacingCharacters(in: r, with: setIntAttr("localSheetId", v - 1, in: el, onlyFirstTag: true))
            }
        }
        // An empty <definedNames></definedNames> is not schema-valid.
        newWB = newWB.replacingOccurrences(of: #"<((?:[A-Za-z_][\w.-]*:)?)definedNames\b[^>]*>\s*</\1definedNames>"#,
                                           with: "", options: .regularExpression)
        newWB = newWB.replacingOccurrences(of: #"<(?:[A-Za-z_][\w.-]*:)?definedNames\b[^>]*/>"#,
                                           with: "", options: .regularExpression)

        // workbookView activeTab / firstSheet: keep pointing at the same sheet, stay in range.
        for r in matches(#"<(?:[A-Za-z_][\w.-]*:)?workbookView\b[^>]*>"#, in: newWB).reversed() {
            let ns = newWB as NSString
            var tag = ns.substring(with: r)
            for a in ["activeTab", "firstSheet"] {
                guard let v = SheetDuplicator.attribute(a, in: tag).flatMap(Int.init) else { continue }
                let shifted = min(v > idx ? v - 1 : v, newCount - 1)
                if shifted != v { tag = setIntAttr(a, shifted, in: tag, onlyFirstTag: false) }
            }
            newWB = ns.replacingCharacters(in: r, with: tag)
        }

        // --- workbook.xml.rels: drop the sheet rel; drop calcChain (Excel rebuilds it,
        // a stale one referencing the deleted sheet triggers the repair dialog).
        rels = rels.replacingOccurrences(of: rel.raw, with: "")
        let calcRel = SheetDuplicator.parseRelationships(rels).first { $0.type.hasSuffix("/calcChain") }
        var calcPart: String? = nil
        if let c = calcRel {
            rels = rels.replacingOccurrences(of: c.raw, with: "")
            calcPart = resolve(c.target, base: "xl")
        }

        // --- [Content_Types].xml
        for part in [sheetPart] + (calcPart.map { [$0] } ?? []) {
            let pattern = #"<Override\b[^>]*PartName\s*=\s*"/?"# + NSRegularExpression.escapedPattern(for: part) + #""[^>]*/>"#
            ct = ct.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }

        // --- Write, then remove the parts.
        try newWB.write(to: wbURL, atomically: true, encoding: .utf8)
        try rels.write(to: relsURL, atomically: true, encoding: .utf8)
        try ct.write(to: ctURL, atomically: true, encoding: .utf8)
        for part in [sheetPart, SheetDuplicator.relsPath(for: sheetPart)] + (calcPart.map { [$0] } ?? []) {
            let u = packageDir.appendingPathComponent(part)
            if fm.fileExists(atPath: u.path) { try fm.removeItem(at: u) }
        }
        // Parts only the deleted sheet used (drawings, comments, tables) are left
        // orphaned: unreferenced parts with a content type are ignored by Excel.
    }

    // MARK: - Helpers

    private static func matches(_ pattern: String, in s: String) -> [NSRange] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).map(\.range)
    }

    private static func firstMatchGroup(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)),
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    private static func setIntAttr(_ name: String, _ value: Int, in s: String, onlyFirstTag: Bool) -> String {
        let pattern = #"(?<![A-Za-z0-9_:.-])"# + name + #"\s*=\s*"[^"]*""#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return s }
        let limit = onlyFirstTag ? ((s as NSString).range(of: ">").location) : (s as NSString).length
        let searchLen = limit == NSNotFound ? (s as NSString).length : limit
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: searchLen)) else { return s }
        return (s as NSString).replacingCharacters(in: m.range, with: "\(name)=\"\(value)\"")
    }

    private static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func resolve(_ target: String, base: String) -> String {
        let t = target.removingPercentEncoding ?? target
        let full = t.hasPrefix("/") ? String(t.dropFirst()) : base + "/" + t
        var parts = [Substring]()
        for seg in full.split(separator: "/") {
            if seg == "." { continue }
            if seg == ".." { _ = parts.popLast(); continue }
            parts.append(seg)
        }
        return parts.joined(separator: "/")
    }
}
