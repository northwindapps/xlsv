//
//  SheetDuplicator.swift
//  XLSV
//
//  Full-sheet duplication, Excel style: the whole worksheet part (column
//  widths, views, page setup, ...) plus copies of its tables and printer
//  settings. Pure: reads parts through a closure and returns a plan that
//  Service.testAddSheetBox writes into the unzipped workbook.
//
//  Kept out of the copy (their references are removed so the file stays
//  valid): drawings/images, comments, charts, pivot tables, controls -- any
//  internal relationship that isn't a table or printer settings. External
//  relationships (hyperlink URLs) are kept as they are.
//

import Foundation

enum SheetDuplicator {
    struct Plan {
        /// The new worksheet XML.
        var sheetXML: String
        /// The new worksheet's .rels, nil when it has no relationships.
        var relsXML: String?
        /// New parts to write: archive path -> bytes (tables, printer settings).
        var newParts: [String: Data]
        /// [Content_Types].xml overrides for the new parts.
        var overrides: [(partName: String, contentType: String)]
    }

    static let tableRelType = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/table"
    static let printerRelType = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/printerSettings"
    static let tableContentType = "application/vnd.openxmlformats-officedocument.spreadsheetml.table+xml"
    static let printerContentType = "application/vnd.openxmlformats-officedocument.spreadsheetml.printerSettings"

    /// nil when the sheet can't be copied whole (missing part, or a dropped
    /// reference sits somewhere it can't be cleanly removed); the caller then
    /// falls back to copying only the cell data.
    static func plan(sourceSheetPath: String,
                     existingPaths: [String],
                     readPart: (String) -> Data?) -> Plan? {
        guard let sourceData = readPart(sourceSheetPath),
              var sheetXML = String(data: sourceData, encoding: .utf8) else { return nil }

        let sheetDir = (sourceSheetPath as NSString).deletingLastPathComponent
        let sourceRelsPath = relsPath(for: sourceSheetPath)
        let relationships = readPart(sourceRelsPath)
            .flatMap { String(data: $0, encoding: .utf8) }
            .map(parseRelationships) ?? []

        var takenPaths = Set(existingPaths)
        var tableNames = Set<String>()
        var maxTableId = 0
        for path in existingPaths where path.hasPrefix("xl/tables/") && path.hasSuffix(".xml") {
            guard let xml = readPart(path).flatMap({ String(data: $0, encoding: .utf8) }),
                  let root = tableRoot(in: xml) else { continue }
            if let id = Int(attribute("id", in: root.attributes) ?? "") { maxTableId = max(maxTableId, id) }
            for key in ["name", "displayName"] {
                if let v = attribute(key, in: root.attributes) { tableNames.insert(v.lowercased()) }
            }
        }

        var keptRels: [String] = []
        var droppedIds: [String] = []
        var newParts: [String: Data] = [:]
        var overrides: [(partName: String, contentType: String)] = []

        for rel in relationships {
            if rel.targetMode?.lowercased() == "external" {
                keptRels.append(rel.raw)
                continue
            }
            let target = XlsxWorkbookIndex.resolve(rel.target, baseDir: sheetDir)
            switch rel.type {
            case tableRelType:
                guard let xml = readPart(target).flatMap({ String(data: $0, encoding: .utf8) }),
                      let root = tableRoot(in: xml) else { return nil }
                maxTableId += 1
                let base = attribute("displayName", in: root.attributes) ?? attribute("name", in: root.attributes) ?? "Table"
                let newName = uniqueName(base: base, taken: &tableNames)
                var attrs = root.attributes
                attrs = settingAttribute("id", to: String(maxTableId), in: attrs)
                attrs = settingAttribute("name", to: newName, in: attrs)
                attrs = settingAttribute("displayName", to: newName, in: attrs)
                var newXML = xml
                newXML.replaceSubrange(root.attributesRange, with: attrs)
                let newPath = uniquePath(dir: "xl/tables", stem: "table", ext: "xml", taken: &takenPaths)
                newParts[newPath] = Data(newXML.utf8)
                overrides.append(("/" + newPath, tableContentType))
                keptRels.append(relationshipXML(id: rel.id, type: rel.type, target: "../tables/" + (newPath as NSString).lastPathComponent))
            case printerRelType:
                guard let bytes = readPart(target) else { return nil }
                let newPath = uniquePath(dir: "xl/printerSettings", stem: "printerSettings", ext: "bin", taken: &takenPaths)
                newParts[newPath] = bytes
                overrides.append(("/" + newPath, printerContentType))
                keptRels.append(relationshipXML(id: rel.id, type: rel.type, target: "../printerSettings/" + (newPath as NSString).lastPathComponent))
            default:
                droppedIds.append(rel.id)
            }
        }

        // Remove the (self-closing) elements that point at dropped parts:
        // <drawing r:id>, <legacyDrawing r:id>, <picture r:id>, ...
        for id in droppedIds {
            let escaped = NSRegularExpression.escapedPattern(for: id)
            let pattern = "<[A-Za-z_][A-Za-z0-9_.:-]*\\b[^<>]*\\b[A-Za-z_][A-Za-z0-9_.-]*:id=\"\(escaped)\"[^<>]*/>"
            sheetXML = sheetXML.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
            // Still referenced (nested inside <controls>/<oleObjects>, ...):
            // not safe to copy whole.
            if sheetXML.range(of: ":id=\"\(id)\"") != nil { return nil }
        }

        // Only one tab may be selected; the original keeps it.
        sheetXML = sheetXML.replacingOccurrences(of: "\\s+tabSelected=\"(1|true)\"", with: "", options: .regularExpression)

        let relsXML: String? = keptRels.isEmpty ? nil :
            "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
            + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + keptRels.joined() + "</Relationships>"
        return Plan(sheetXML: sheetXML, relsXML: relsXML, newParts: newParts, overrides: overrides)
    }

    static func relsPath(for partPath: String) -> String {
        let dir = (partPath as NSString).deletingLastPathComponent
        let name = (partPath as NSString).lastPathComponent
        return dir + "/_rels/" + name + ".rels"
    }

    // MARK: - Relationships

    struct Relationship {
        var id: String
        var type: String
        var target: String
        var targetMode: String?
        var raw: String
    }

    static func parseRelationships(_ xml: String) -> [Relationship] {
        guard let regex = try? NSRegularExpression(pattern: "<Relationship\\b[^>]*>") else { return [] }
        let ns = xml as NSString
        return regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let raw = ns.substring(with: m.range)
            guard let id = attribute("Id", in: raw), let type = attribute("Type", in: raw),
                  let target = attribute("Target", in: raw) else { return nil }
            return Relationship(id: id, type: type, target: target,
                                targetMode: attribute("TargetMode", in: raw), raw: raw)
        }
    }

    static func relationshipXML(id: String, type: String, target: String) -> String {
        "<Relationship Id=\"\(id)\" Type=\"\(type)\" Target=\"\(target)\"/>"
    }

    // MARK: - Attributes

    static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "(?<![A-Za-z0-9_:.-])" + NSRegularExpression.escapedPattern(for: name) + "\\s*=\\s*\"([^\"]*)\""
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let r = Range(m.range(at: 1), in: tag) else { return nil }
        return String(tag[r])
    }

    static func settingAttribute(_ name: String, to value: String, in attrs: String) -> String {
        let pattern = "(?<![A-Za-z0-9_:.-])" + NSRegularExpression.escapedPattern(for: name) + "\\s*=\\s*\"[^\"]*\""
        let escaped = value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
        if attrs.range(of: pattern, options: .regularExpression) != nil {
            return attrs.replacingOccurrences(of: pattern, with: "\(name)=\"\(NSRegularExpression.escapedTemplate(for: escaped))\"", options: .regularExpression)
        }
        return " \(name)=\"\(escaped)\"" + attrs
    }

    /// The table part's root element: its attribute text and where it sits.
    static func tableRoot(in xml: String) -> (attributes: String, attributesRange: Range<String.Index>)? {
        guard let regex = try? NSRegularExpression(pattern: "<(?:[A-Za-z_][A-Za-z0-9_.-]*:)?table\\b([^>]*)>"),
              let m = regex.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)),
              let r = Range(m.range(at: 1), in: xml) else { return nil }
        return (String(xml[r]), r)
    }

    // MARK: - Unique names / paths

    /// Excel names a copied table "Table1_2", then "_3", ... Names are
    /// case-insensitively unique across the workbook.
    static func uniqueName(base: String, taken: inout Set<String>) -> String {
        var n = 2
        var candidate = "\(base)_\(n)"
        while taken.contains(candidate.lowercased()) {
            n += 1
            candidate = "\(base)_\(n)"
        }
        taken.insert(candidate.lowercased())
        return candidate
    }

    static func uniquePath(dir: String, stem: String, ext: String, taken: inout Set<String>) -> String {
        var n = 1
        while taken.contains("\(dir)/\(stem)\(n).\(ext)") { n += 1 }
        let path = "\(dir)/\(stem)\(n).\(ext)"
        taken.insert(path)
        return path
    }
}
