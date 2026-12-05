//
//  XlsxIntegrityChecker.swift
//  XLSV
//
//  Pre-commit corruption guard for every save that overwrites the user's xlsx.
//
//  The write paths in service.swift unzip the workbook, splice XML by hand, and
//  re-zip. XMLValidator only proves a part is well-formed; it can't see the
//  structural mistakes that make Excel show "We found a problem with some
//  content... Do you want us to try to recover?" -- rows out of order, a cell
//  style index past cellXfs, overlapping merges, a relationship pointing at a
//  part that isn't in the zip, a part with no content type, etc.
//
//  verifySave() runs between "zip built" and "original deleted". It checks the
//  package directory the zip was built from (no decompression cost) plus the
//  zip's central directory. If it finds problems it re-checks the ORIGINAL file
//  the same way and only rejects the save when the new file has problems the
//  original did not -- so a file that was already slightly off (Excel tolerated
//  it, or another app wrote it that way) never becomes unsaveable.
//
//  On rejection: the original stays untouched, the rejected zip + an issue list
//  are kept in Caches/xlsx_rejected/ for diagnosis, and the user gets an alert.
//

import Foundation
import UIKit
import ZIPFoundation

struct XlsxIntegrityError: Error, CustomStringConvertible {
    let issues: [XlsxIntegrityChecker.Issue]
    var description: String {
        "xlsx integrity check failed:\n" + issues.map { "  \($0.key) -- \($0.detail)" }.joined(separator: "\n")
    }
}

enum XlsxIntegrityChecker {

    /// `key` is stable (kind + part) so issues can be compared between the
    /// original and the new file; `detail` is for logs only.
    struct Issue: Hashable {
        let key: String
        let detail: String
        static func == (a: Issue, b: Issue) -> Bool { a.key == b.key }
        func hash(into h: inout Hasher) { h.combine(key) }
    }

    /// A read-only view of an OPC package: its part paths and a loader.
    struct Package {
        let paths: Set<String>
        let read: (String) -> Data?
    }

    // MARK: - Entry point used by the save paths

    /// Throws (and alerts the user) when `zip` is worse than `original`.
    /// Call it after zipping and BEFORE removing/replacing the original.
    static func verifySave(packageDirectory: URL, zip: URL, original: URL) throws {
        let start = CFAbsoluteTimeGetCurrent()
        defer { perfLog(String(format: "PERF XlsxIntegrityChecker.verifySave: %.3fs", CFAbsoluteTimeGetCurrent() - start)) }

        let dirPkg = package(directory: packageDirectory)
        var found = Set(issues(in: dirPkg))
        found.formUnion(zipIssues(zip: zip, expected: dirPkg.paths))
        if found.isEmpty { return }

        // Something looks wrong -- was it already like that before this edit?
        let baseline: Set<Issue>
        if let origPkg = package(zip: original) {
            baseline = Set(issues(in: origPkg))
        } else {
            // Can't open the original to compare against; don't block on a guess.
            print("XlsxIntegrityChecker: original unreadable, allowing save. Issues:", found.map(\.key))
            return
        }
        let regressions = found.subtracting(baseline).sorted { $0.key < $1.key }
        if regressions.isEmpty {
            print("XlsxIntegrityChecker: \(found.count) pre-existing issue(s), none new; allowing save.")
            return
        }

        let error = XlsxIntegrityError(issues: regressions)
        print(error)
        keepRejected(zip: zip, original: original, error: error)
        presentAlert()
        throw error
    }

    // MARK: - Package loaders

    static func package(directory: URL) -> Package {
        var paths = Set<String>()
        let fm = FileManager.default
        if let en = fm.enumerator(atPath: directory.path) {
            while let rel = en.nextObject() as? String {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: directory.appendingPathComponent(rel).path, isDirectory: &isDir), !isDir.boolValue {
                    paths.insert(rel)
                }
            }
        }
        return Package(paths: paths) { rel in
            try? Data(contentsOf: directory.appendingPathComponent(rel), options: .alwaysMapped)
        }
    }

    static func package(zip: URL) -> Package? {
        guard let archive = try? Archive(url: zip, accessMode: .read, pathEncoding: nil) else { return nil }
        var paths = Set<String>()
        for entry in archive where entry.type == .file { paths.insert(entry.path) }
        return Package(paths: paths) { rel in
            guard let entry = archive[rel] else { return nil }
            var data = Data()
            guard (try? archive.extract(entry, skipCRC32: false) { data.append($0) }) != nil else { return nil }
            return data
        }
    }

    private static func zipIssues(zip: URL, expected: Set<String>) -> [Issue] {
        guard let archive = try? Archive(url: zip, accessMode: .read, pathEncoding: nil) else {
            return [Issue(key: "zipUnreadable", detail: zip.lastPathComponent)]
        }
        var entries = Set<String>()
        for entry in archive where entry.type == .file { entries.insert(entry.path) }
        var out = [Issue]()
        for missing in expected.subtracting(entries) {
            out.append(Issue(key: "zipMissingEntry|\(missing)", detail: "file on disk not in zip"))
        }
        for extra in entries.subtracting(expected) {
            out.append(Issue(key: "zipExtraEntry|\(extra)", detail: "zip entry not on disk"))
        }
        return out
    }

    // MARK: - Checks

    static func issues(in pkg: Package) -> [Issue] {
        var out = [Issue]()
        func add(_ key: String, _ detail: String) { out.append(Issue(key: key, detail: detail)) }

        // --- [Content_Types].xml: every part needs a content type.
        let ctPath = "[Content_Types].xml"
        guard pkg.paths.contains(ctPath), let ctData = pkg.read(ctPath) else {
            add("missingPart|\(ctPath)", "")
            return out
        }
        guard let ct = SmallXML.parse(ctData) else {
            add("malformedXml|\(ctPath)", "")
            return out
        }
        var defaultTypes = [String: String](), overrideTypes = [String: String]()
        for el in ct {
            if el.name == "Default", let ext = el.attrs["Extension"] { defaultTypes[ext.lowercased()] = el.attrs["ContentType"] ?? "" }
            if el.name == "Override", let pn = el.attrs["PartName"] {
                overrideTypes[normalize(pn.removingPercentEncoding ?? pn)] = el.attrs["ContentType"] ?? ""
            }
        }
        let defaults = Set(defaultTypes.keys), overrides = Set(overrideTypes.keys)
        func contentType(of part: String) -> String? {
            if let t = overrideTypes[part] { return t }
            let file = part.split(separator: "/").last.map(String.init) ?? part
            let pieces = file.split(separator: ".", omittingEmptySubsequences: false)
            return pieces.count > 1 ? defaultTypes[String(pieces.last!).lowercased()] : nil
        }
        for p in pkg.paths where p != ctPath {
            // Not NSString.pathExtension: that treats ".rels" as an extension-less hidden file.
            let file = p.split(separator: "/").last.map(String.init) ?? p
            let ext = file.split(separator: ".", omittingEmptySubsequences: false).count > 1
                ? String(file.split(separator: ".", omittingEmptySubsequences: false).last!).lowercased() : ""
            if !overrides.contains(p) && !defaults.contains(ext) {
                add("noContentType|\(p)", "")
            }
        }
        for o in overrides where !pkg.paths.contains(o) {
            add("overrideMissingPart|\(o)", "")
        }

        // --- Relationships: every internal target must exist, ids unique.
        var relsBySource = [String: [SmallXML.Element]]()
        for p in pkg.paths where p.hasSuffix(".rels") {
            guard let d = pkg.read(p) else { continue }
            guard let rels = SmallXML.parse(d) else { add("malformedXml|\(p)", ""); continue }
            let rs = rels.filter { $0.name == "Relationship" }
            let base = relsBaseDir(p)
            var ids = Set<String>()
            for r in rs {
                if let id = r.attrs["Id"], !ids.insert(id).inserted { add("dupRelId|\(p)|\(id)", "") }
                if r.attrs["TargetMode"] == "External" { continue }
                guard let t = r.attrs["Target"], !t.hasPrefix("#") else { continue } // "#Sheet2!A1" = in-document link
                let target = resolve(t, base: base)
                if !pkg.paths.contains(target) { add("danglingRel|\(p)|\(target)", "") }
            }
            relsBySource[relsSource(p)] = rs
        }
        guard pkg.paths.contains("_rels/.rels") else { add("missingPart|_rels/.rels", ""); return out }
        guard let officeRel = relsBySource[""]?.first(where: { ($0.attrs["Type"] ?? "").hasSuffix("/officeDocument") }),
              let wbTarget = officeRel.attrs["Target"] else {
            add("noOfficeDocumentRel", ""); return out
        }
        let wbPath = resolve(wbTarget, base: "")
        guard let wbData = pkg.read(wbPath) else { add("missingPart|\(wbPath)", ""); return out }
        guard let wb = SmallXML.parse(wbData) else { add("malformedXml|\(wbPath)", ""); return out }
        let wbRels = relsBySource[wbPath] ?? []
        let wbBase = (wbPath as NSString).deletingLastPathComponent
        func relTarget(id: String) -> String? {
            wbRels.first(where: { $0.attrs["Id"] == id })?.attrs["Target"].map { resolve($0, base: wbBase) }
        }
        func relTargets(typeSuffix: String) -> [String] {
            wbRels.filter { ($0.attrs["Type"] ?? "").hasSuffix(typeSuffix) && $0.attrs["TargetMode"] != "External" }
                .compactMap { $0.attrs["Target"].map { resolve($0, base: wbBase) } }
        }

        // Spreadsheet parts need their own content type; a catch-all
        // <Default Extension="xml" ContentType="application/xml"/> is not enough
        // (old Add Sheet builds left worksheets typed that way).
        if let t = contentType(of: wbPath), !((t.contains("spreadsheetml") || t.contains("ms-excel")) && t.hasSuffix(".main+xml")) {
            add("wrongContentType|\(wbPath)", t)
        }
        for r in wbRels where r.attrs["TargetMode"] != "External" {
            guard let type = r.attrs["Type"], let t = r.attrs["Target"],
                  let expected = XlsxPackageRepair.expectedContentType(relType: type) else { continue }
            let part = resolve(t, base: wbBase)
            guard pkg.paths.contains(part) else { continue }  // reported as danglingRel
            let actual = contentType(of: part) ?? ""
            if actual != expected { add("wrongContentType|\(part)", actual) }
        }

        // --- workbook.xml sheets.
        let sheets = wb.filter { $0.name == "sheet" && $0.path.count == 3 }
        if sheets.isEmpty { add("noSheets|\(wbPath)", "") }
        var names = Set<String>(), sheetIds = Set<String>()
        var worksheetParts = [String]()
        for s in sheets {
            let name = s.attrs["name"] ?? ""
            if name.isEmpty || name.count > 31 || name.rangeOfCharacter(from: CharacterSet(charactersIn: ":\\/?*[]")) != nil
                || name.hasPrefix("'") || name.hasSuffix("'") {
                add("badSheetName|\(wbPath)|\(name)", "")
            }
            if !names.insert(name.lowercased()).inserted { add("dupSheetName|\(wbPath)|\(name)", "") }
            if let sid = s.attrs["sheetId"], !sheetIds.insert(sid).inserted { add("dupSheetId|\(wbPath)|\(sid)", "") }
            guard let rid = s.attrs.first(where: { $0.key == "id" || $0.key.hasSuffix(":id") })?.value,
                  let target = relTarget(id: rid) else {
                add("sheetRelMissing|\(wbPath)|\(name)", ""); continue
            }
            // Chartsheets/dialogsheets also live in <sheets>; only worksheets have sheetData.
            let type = wbRels.first(where: { $0.attrs["Id"] == rid })?.attrs["Type"] ?? ""
            if type.hasSuffix("/worksheet") { worksheetParts.append(target) }
        }

        // Sheet-index references must stay inside <sheets>.
        for dn in wb where dn.name == "definedName" {
            if let v = dn.attrs["localSheetId"], (Int(v) ?? -1) < 0 || (Int(v) ?? 0) >= sheets.count {
                add("badLocalSheetId|\(wbPath)", "\(dn.attrs["name"] ?? "") localSheetId=\(v) of \(sheets.count)")
            }
        }
        for view in wb where view.name == "workbookView" {
            for a in ["activeTab", "firstSheet"] {
                if let v = view.attrs[a], (Int(v) ?? -1) < 0 || (Int(v) ?? 0) >= max(sheets.count, 1) {
                    add("badSheetIndex|\(wbPath)|\(a)", "\(a)=\(v) of \(sheets.count)")
                }
            }
        }

        // --- styles.xml: xf indices.
        var cellXfsCount: Int? = nil
        if let stylesPath = relTargets(typeSuffix: "/styles").first, let sd = pkg.read(stylesPath) {
            if let st = SmallXML.parse(sd) {
                func count(_ parent: String, _ child: String) -> Int {
                    st.filter { $0.path.count == 3 && $0.path[1] == parent && $0.name == child }.count
                }
                let fonts = count("fonts", "font"), fills = count("fills", "fill"), borders = count("borders", "border")
                let styleXfs = count("cellStyleXfs", "xf")
                let xfs = st.filter { $0.path.count == 3 && $0.path[1] == "cellXfs" && $0.name == "xf" }
                cellXfsCount = xfs.count
                for (i, xf) in xfs.enumerated() {
                    func bad(_ a: String, _ limit: Int) -> Bool {
                        // An absent/empty collection is tolerated by Excel (it falls back to defaults).
                        guard limit > 0, let v = xf.attrs[a] else { return false }
                        guard let n = Int(v) else { return true }
                        return n < 0 || n >= limit
                    }
                    if bad("fontId", fonts) || bad("fillId", fills) || bad("borderId", borders)
                        || (styleXfs > 0 && bad("xfId", styleXfs)) {
                        add("badXfRef|\(stylesPath)", "cellXfs[\(i)] fonts=\(fonts) fills=\(fills) borders=\(borders) styleXfs=\(styleXfs)")
                    }
                }
            } else {
                add("malformedXml|\(stylesPath)", "")
            }
        }

        // --- sharedStrings count.
        var sstCount: Int? = nil
        if let sstPath = relTargets(typeSuffix: "/sharedStrings").first, let sd = pkg.read(sstPath) {
            switch FastTagScanner.countSharedStrings(sd) {
            case .some(let n): sstCount = n
            case .none: add("malformedXml|\(sstPath)", "")
            }
        }

        // --- Worksheets.
        for wsPath in worksheetParts where pkg.paths.contains(wsPath) {
            guard let d = pkg.read(wsPath) else { continue }
            for (k, detail) in FastTagScanner.checkWorksheet(d, cellXfsCount: cellXfsCount, sstCount: sstCount) {
                add("\(k)|\(wsPath)", detail)
            }
        }

        // --- Everything else that's small XML must at least be well-formed.
        let scanned = Set(worksheetParts + [ctPath, wbPath])
        for p in pkg.paths where !scanned.contains(p) && !p.hasSuffix(".rels")
            && (p.hasSuffix(".xml") || p.hasSuffix(".vml")) && !p.hasSuffix("sharedStrings.xml") && !p.hasSuffix("styles.xml") {
            guard let d = pkg.read(p), d.count < 8_000_000 else { continue }
            if p.hasSuffix(".vml") { continue } // VML is legacy, not always well-formed XML even from Excel
            if SmallXML.parse(d) == nil { add("malformedXml|\(p)", "") }
        }

        return out
    }

    // MARK: - Path helpers

    private static func normalize(_ p: String) -> String {
        let s = p.hasPrefix("/") ? String(p.dropFirst()) : p
        var parts = [String]()
        for seg in s.split(separator: "/", omittingEmptySubsequences: true) {
            if seg == "." { continue }
            if seg == ".." { _ = parts.popLast(); continue }
            parts.append(String(seg))
        }
        return parts.joined(separator: "/")
    }

    /// "xl/_rels/workbook.xml.rels" -> "xl/workbook.xml"; "_rels/.rels" -> "".
    private static func relsSource(_ relsPath: String) -> String {
        let dir = (relsPath as NSString).deletingLastPathComponent       // xl/_rels
        let parent = (dir as NSString).deletingLastPathComponent         // xl
        let file = String((relsPath as NSString).lastPathComponent.dropLast(5)) // workbook.xml
        if file.isEmpty { return "" }
        return parent.isEmpty ? file : parent + "/" + file
    }

    private static func relsBaseDir(_ relsPath: String) -> String {
        ((relsPath as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
    }

    private static func resolve(_ target: String, base: String) -> String {
        let t = target.removingPercentEncoding ?? target
        if t.hasPrefix("/") { return normalize(t) }
        return normalize(base.isEmpty ? t : base + "/" + t)
    }

    // MARK: - Rejection handling

    private static func keepRejected(zip: URL, original: URL, error: XlsxIntegrityError) {
        let fm = FileManager.default
        guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let dir = caches.appendingPathComponent("xlsx_rejected", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        // Keep only the most recent few.
        if let old = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey]),
           old.count > 10 {
            let sorted = old.sorted {
                ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate ?? .distantPast) ?? .distantPast)
                    < ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate ?? .distantPast) ?? .distantPast)
            }
            for u in sorted.prefix(old.count - 10) { try? fm.removeItem(at: u) }
        }
        let stamp = Int(Date().timeIntervalSince1970)
        let base = "\(stamp)-\(original.deletingPathExtension().lastPathComponent)"
        try? fm.copyItem(at: zip, to: dir.appendingPathComponent(base + ".xlsx"))
        try? error.description.write(to: dir.appendingPathComponent(base + ".txt"), atomically: true, encoding: .utf8)
    }

    private static var alertShowing = false

    private static func presentAlert() {
        DispatchQueue.main.async {
            guard !alertShowing, var top = UIApplication.shared.getKeyWindow()?.rootViewController else { return }
            while let p = top.presentedViewController { top = p }
            if top is UIAlertController { return }
            alertShowing = true
            let alert = UIAlertController(title: PanelStrings.saveBlockedTitle,
                                          message: PanelStrings.saveBlockedMessage,
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in alertShowing = false })
            top.present(alert, animated: true)
        }
    }
}

// MARK: - Small XML (XMLParser, flat element list with paths)

enum SmallXML {
    struct Element {
        let name: String            // local name (prefix stripped)
        let path: [String]          // local names from root to this element, inclusive
        let attrs: [String: String] // raw attribute names
    }

    static func parse(_ data: Data) -> [Element]? {
        let d = Delegate()
        let p = XMLParser(data: data)
        p.shouldProcessNamespaces = false
        p.delegate = d
        return p.parse() ? d.elements : nil
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var elements = [Element]()
        var stack = [String]()
        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
            stack.append(local)
            elements.append(Element(name: local, path: stack, attrs: attributeDict))
        }
        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            _ = stack.popLast()
        }
    }
}

// MARK: - Fast byte-level tag scanner for large parts (worksheets, sharedStrings)

enum FastTagScanner {

    private static let lt = UInt8(ascii: "<"), gt = UInt8(ascii: ">"), slash = UInt8(ascii: "/")
    private static let colon = UInt8(ascii: ":"), eq = UInt8(ascii: "="), q1 = UInt8(ascii: "\""), q2 = UInt8(ascii: "'")
    private static let bang = UInt8(ascii: "!"), qmark = UInt8(ascii: "?")

    @inline(__always) private static func isSpace(_ c: UInt8) -> Bool { c == 32 || c == 9 || c == 10 || c == 13 }

    struct Tag {
        var nameStart = 0, nameEnd = 0   // full qualified name
        var localStart = 0               // after ':' if prefixed
        var attrStart = 0, attrEnd = 0   // bytes between name and '>' / '/>'
        var isClose = false, selfClosing = false
        var end = 0                      // index just after '>'
    }

    /// Walks every tag, keeping an open-element stack and checking close tags
    /// match. `visit(tag, depthOfThisElement)`. Returns false if the markup is
    /// structurally broken (unterminated tag, mismatched close, unclosed root).
    private static func walk(_ b: UnsafeBufferPointer<UInt8>, _ visit: (inout Tag, Int) -> Void) -> Bool {
        let n = b.count
        var i = 0
        var stack = [(Int, Int)]()   // name ranges
        stack.reserveCapacity(16)
        var sawRoot = false
        while i < n {
            guard b[i] == lt else { i += 1; continue }
            guard i + 1 < n else { return false }
            let c1 = b[i + 1]
            if c1 == qmark {                     // <? ... ?>
                var j = i + 2
                while j + 1 < n && !(b[j] == qmark && b[j + 1] == gt) { j += 1 }
                if j + 1 >= n { return false }
                i = j + 2; continue
            }
            if c1 == bang {                      // <!-- --> or <![CDATA[ ]]> or <!DOCTYPE>
                if i + 3 < n && b[i + 2] == UInt8(ascii: "-") && b[i + 3] == UInt8(ascii: "-") {
                    var j = i + 4
                    while j + 2 < n && !(b[j] == UInt8(ascii: "-") && b[j + 1] == UInt8(ascii: "-") && b[j + 2] == gt) { j += 1 }
                    if j + 2 >= n { return false }
                    i = j + 3; continue
                }
                if i + 8 < n && b[i + 2] == UInt8(ascii: "[") {
                    var j = i + 9
                    while j + 2 < n && !(b[j] == UInt8(ascii: "]") && b[j + 1] == UInt8(ascii: "]") && b[j + 2] == gt) { j += 1 }
                    if j + 2 >= n { return false }
                    i = j + 3; continue
                }
                var j = i + 2
                while j < n && b[j] != gt { j += 1 }
                i = j + 1; continue
            }
            var t = Tag()
            var j = i + 1
            if c1 == slash { t.isClose = true; j += 1 }
            t.nameStart = j
            t.localStart = j
            while j < n && !isSpace(b[j]) && b[j] != gt && b[j] != slash {
                if b[j] == colon { t.localStart = j + 1 }
                j += 1
            }
            t.nameEnd = j
            if t.nameEnd == t.nameStart { return false }
            t.attrStart = j
            // find tag end, respecting quoted attribute values
            var quote: UInt8 = 0
            while j < n {
                let c = b[j]
                if quote != 0 { if c == quote { quote = 0 } }
                else if c == q1 || c == q2 { quote = c }
                else if c == gt { break }
                j += 1
            }
            if j >= n { return false }
            t.selfClosing = !t.isClose && j > t.attrStart && b[j - 1] == slash
            t.attrEnd = t.selfClosing ? j - 1 : j
            t.end = j + 1

            if t.isClose {
                guard let top = stack.popLast(), sameBytes(b, top, (t.nameStart, t.nameEnd)) else { return false }
            } else {
                if stack.isEmpty {
                    if sawRoot { return false }  // second root element
                    sawRoot = true
                }
                visit(&t, stack.count)
                if !t.selfClosing { stack.append((t.nameStart, t.nameEnd)) }
            }
            i = t.end
        }
        return stack.isEmpty && sawRoot
    }

    @inline(__always) private static func sameBytes(_ b: UnsafeBufferPointer<UInt8>, _ x: (Int, Int), _ y: (Int, Int)) -> Bool {
        let len = x.1 - x.0
        guard len == y.1 - y.0 else { return false }
        var k = 0
        while k < len { if b[x.0 + k] != b[y.0 + k] { return false }; k += 1 }
        return true
    }

    @inline(__always) private static func localIs(_ b: UnsafeBufferPointer<UInt8>, _ t: Tag, _ s: StaticString) -> Bool {
        let len = t.nameEnd - t.localStart
        guard len == s.utf8CodeUnitCount else { return false }
        let p = s.utf8Start
        var k = 0
        while k < len { if b[t.localStart + k] != p[k] { return false }; k += 1 }
        return true
    }

    private static func localName(_ b: UnsafeBufferPointer<UInt8>, _ t: Tag) -> String {
        String(decoding: UnsafeBufferPointer(rebasing: b[t.localStart..<t.nameEnd]), as: UTF8.self)
    }

    /// Byte range of the namespace prefix (empty range when unprefixed).
    @inline(__always) private static func prefixRange(_ t: Tag) -> (Int, Int) {
        t.localStart == t.nameStart ? (t.nameStart, t.nameStart) : (t.nameStart, t.localStart - 1)
    }

    /// Value range of attribute `name` (exact, unprefixed) in the tag.
    private static func attr(_ b: UnsafeBufferPointer<UInt8>, _ t: Tag, _ name: StaticString) -> (Int, Int)? {
        var j = t.attrStart
        let end = t.attrEnd
        let p = name.utf8Start, plen = name.utf8CodeUnitCount
        while j < end {
            while j < end && isSpace(b[j]) { j += 1 }
            let ns = j
            while j < end && b[j] != eq && !isSpace(b[j]) { j += 1 }
            let ne = j
            while j < end && b[j] != eq { j += 1 }
            j += 1
            while j < end && isSpace(b[j]) { j += 1 }
            guard j < end, b[j] == q1 || b[j] == q2 else { return nil }
            let q = b[j]; j += 1
            let vs = j
            while j < end && b[j] != q { j += 1 }
            let ve = j
            j += 1
            if ne - ns == plen {
                var k = 0, ok = true
                while k < plen { if b[ns + k] != p[k] { ok = false; break }; k += 1 }
                if ok { return (vs, ve) }
            }
        }
        return nil
    }

    private static func int(_ b: UnsafeBufferPointer<UInt8>, _ r: (Int, Int)) -> Int? {
        var s = r.0, e = r.1
        while s < e && isSpace(b[s]) { s += 1 }
        while e > s && isSpace(b[e - 1]) { e -= 1 }
        guard s < e else { return nil }
        var v = 0
        for k in s..<e {
            let c = b[k]
            guard c >= 48 && c <= 57 else { return nil }
            v = v &* 10 &+ Int(c - 48)
            if v > 1 << 40 { return nil }
        }
        return v
    }

    /// "AB12" -> (col 28, row 12). Accepts optional '$'.
    private static func cellRef(_ b: UnsafeBufferPointer<UInt8>, _ s: Int, _ e: Int) -> (col: Int, row: Int)? {
        var k = s, col = 0, row = 0
        if k < e && b[k] == UInt8(ascii: "$") { k += 1 }
        let cs = k
        while k < e {
            var c = b[k]
            if c >= 97 && c <= 122 { c -= 32 }
            guard c >= 65 && c <= 90 else { break }
            col = col * 26 + Int(c - 64)
            if col > 100_000 { return nil }
            k += 1
        }
        guard k > cs else { return nil }
        if k < e && b[k] == UInt8(ascii: "$") { k += 1 }
        let rs = k
        while k < e {
            let c = b[k]
            guard c >= 48 && c <= 57 else { return nil }
            row = row * 10 + Int(c - 48)
            if row > 100_000_000 { return nil }
            k += 1
        }
        guard k > rs else { return nil }
        return (col, row)
    }

    /// nil when malformed.
    static func countSharedStrings(_ data: Data) -> Int? {
        data.withUnsafeBytes { raw -> Int? in
            let b = raw.bindMemory(to: UInt8.self)
            var count = 0
            let ok = walk(b) { t, depth in
                if depth == 1 && localIs(b, t, "si") { count += 1 }
            }
            return ok ? count : nil
        }
    }

    // CT_Worksheet child order (ECMA-376 Part 1, 18.3.1.99).
    private static let worksheetOrder: [String: Int] = {
        let names = ["sheetPr", "dimension", "sheetViews", "sheetFormatPr", "cols", "sheetData", "sheetCalcPr",
                     "sheetProtection", "protectedRanges", "scenarios", "autoFilter", "sortState", "dataConsolidate",
                     "customSheetViews", "mergeCells", "phoneticPr", "conditionalFormatting", "dataValidations",
                     "hyperlinks", "printOptions", "pageMargins", "pageSetup", "headerFooter", "rowBreaks", "colBreaks",
                     "customProperties", "cellWatches", "ignoredErrors", "smartTags", "drawing", "legacyDrawing",
                     "legacyDrawingHF", "drawingHF", "picture", "oleObjects", "controls", "webPublishItems",
                     "tableParts", "extLst"]
        var m = [String: Int]()
        for (i, n) in names.enumerated() { m[n] = i }
        return m
    }()

    /// Returns (issueKind, detail) pairs; at most one of each kind (first occurrence).
    static func checkWorksheet(_ data: Data, cellXfsCount: Int?, sstCount: Int?) -> [(String, String)] {
        data.withUnsafeBytes { raw -> [(String, String)] in
            let b = raw.bindMemory(to: UInt8.self)
            var found = [String: String]()
            func flag(_ k: String, _ d: String) { if found[k] == nil { found[k] = d } }

            var mainPrefix: (Int, Int)? = nil
            var lastTopOrder = -1
            var seenSheetData = false
            var parentTop = ""             // local name of current depth-1 element
            var lastRow = 0, curRow = 0, lastCol = 0
            var pendingSharedIdx = false   // inside <c t="s">, waiting for <v>
            var inCell = false
            var sharedMasters = Set<Int>()
            var merges = [(r0: Int, c0: Int, r1: Int, c1: Int)]()
            var lastColMax = 0

            let ok = walk(b) { t, depth in
                if depth == 0 {
                    mainPrefix = prefixRange(t)
                    return
                }
                // Only consider elements in the main namespace prefix.
                guard let mp = mainPrefix, sameBytes(b, prefixRange(t), mp) else { return }

                if depth == 1 {
                    let name = localName(b, t)
                    parentTop = name
                    if let ord = worksheetOrder[name] {
                        if ord < lastTopOrder || (ord == lastTopOrder && name != "conditionalFormatting") {
                            flag("elementOrder", "<\(name)> out of place")
                        }
                        lastTopOrder = max(lastTopOrder, ord)
                    }
                    if name == "sheetData" { seenSheetData = true }
                    return
                }

                if parentTop == "sheetData" {
                    if depth == 2 && localIs(b, t, "row") {
                        inCell = false
                        if let r = attr(b, t, "r") {
                            guard let rn = int(b, r) else { flag("badRowNumber", ""); return }
                            if rn <= lastRow { flag("rowOrder", "row \(rn) after \(lastRow)") }
                            if rn < 1 || rn > 1_048_576 { flag("rowOutOfRange", "row \(rn)") }
                            curRow = rn
                        } else {
                            curRow = lastRow + 1
                        }
                        lastRow = max(lastRow, curRow)
                        lastCol = 0
                        return
                    }
                    if depth == 3 && localIs(b, t, "c") {
                        inCell = !t.selfClosing
                        pendingSharedIdx = false
                        var col = lastCol + 1
                        if let r = attr(b, t, "r") {
                            guard let ref = cellRef(b, r.0, r.1) else { flag("badCellRef", "row \(curRow)"); return }
                            if ref.row != curRow { flag("cellRowMismatch", "cell row \(ref.row) inside row \(curRow)") }
                            col = ref.col
                        }
                        if col <= lastCol { flag("cellOrder", "row \(curRow) col \(col) after \(lastCol)") }
                        if col > 16_384 { flag("colOutOfRange", "col \(col)") }
                        lastCol = max(lastCol, col)
                        if let s = attr(b, t, "s"), let xfs = cellXfsCount {
                            if let sv = int(b, s) { if sv >= xfs { flag("badStyleIndex", "s=\(sv) but cellXfs has \(xfs)") } }
                            else { flag("badStyleIndex", "non-numeric s") }
                        }
                        if let ty = attr(b, t, "t"), ty.1 - ty.0 == 1, b[ty.0] == UInt8(ascii: "s") {
                            pendingSharedIdx = sstCount != nil
                        }
                        return
                    }
                    if depth == 4 && inCell {
                        if pendingSharedIdx && localIs(b, t, "v") && !t.selfClosing {
                            pendingSharedIdx = false
                            var e = t.end
                            while e < b.count && b[e] != lt { e += 1 }
                            if let idx = int(b, (t.end, e)) {
                                if let n = sstCount, idx >= n { flag("badSharedStringIndex", "\(idx) >= \(n)") }
                            } else {
                                flag("badSharedStringIndex", "non-numeric")
                            }
                            return
                        }
                        if localIs(b, t, "f"), let ty = attr(b, t, "t"),
                           ty.1 - ty.0 == 6, b[ty.0] == UInt8(ascii: "s"), b[ty.0 + 1] == UInt8(ascii: "h"),
                           let siR = attr(b, t, "si"), let si = int(b, siR) {
                            if attr(b, t, "ref") != nil { sharedMasters.insert(si) }
                            else if !sharedMasters.contains(si) { flag("orphanSharedFormula", "si=\(si)") }
                        }
                    }
                    return
                }

                if parentTop == "mergeCells" && depth == 2 && localIs(b, t, "mergeCell") {
                    guard let r = attr(b, t, "ref") else { flag("badMergeRef", "missing ref"); return }
                    var colonAt = -1
                    for k in r.0..<r.1 where b[k] == colon { colonAt = k; break }
                    guard colonAt > 0, let a = cellRef(b, r.0, colonAt), let z = cellRef(b, colonAt + 1, r.1) else {
                        flag("badMergeRef", "unparseable"); return
                    }
                    if a.row > z.row || a.col > z.col || a.row < 1 || a.col < 1 || z.row > 1_048_576 || z.col > 16_384 {
                        flag("badMergeRef", "inverted/out of range")
                    }
                    merges.append((min(a.row, z.row), min(a.col, z.col), max(a.row, z.row), max(a.col, z.col)))
                    return
                }

                if parentTop == "cols" && depth == 2 && localIs(b, t, "col") {
                    guard let mn = attr(b, t, "min").flatMap({ int(b, $0) }),
                          let mx = attr(b, t, "max").flatMap({ int(b, $0) }) else {
                        flag("badCols", "missing min/max"); return
                    }
                    if mn < 1 || mx < mn || mx > 16_384 { flag("badCols", "min=\(mn) max=\(mx)") }
                    if mn <= lastColMax { flag("colsOverlap", "min=\(mn) after max=\(lastColMax)") }
                    lastColMax = max(lastColMax, mx)
                }
            }

            guard ok else { return [("malformedXml", "tag structure broken")] }
            if !seenSheetData { flag("missingSheetData", "") }

            // Overlapping merges (Excel always repairs these).
            if merges.count > 1 {
                let sorted = merges.sorted { $0.r0 < $1.r0 }
                outer: for i in 0..<sorted.count {
                    var j = i + 1
                    while j < sorted.count && sorted[j].r0 <= sorted[i].r1 {
                        if sorted[j].c0 <= sorted[i].c1 && sorted[i].c0 <= sorted[j].c1 {
                            flag("overlappingMerge", "\(sorted[i]) vs \(sorted[j])")
                            break outer
                        }
                        j += 1
                    }
                }
            }
            return found.map { ($0.key, $0.value) }
        }
    }
}

// MARK: - Atomic file replacement

extension FileManager {
    /// Replaces `dst` with a copy of `src` without ever leaving `dst` missing.
    /// The copy is staged as a hidden sibling of `dst` (same directory, so the
    /// same volume), then swapped in with replaceItemAt, which is atomic. If
    /// the app dies mid-copy only the hidden staging file is left behind; the
    /// user's file is untouched. `src` itself is left in place.
    func replaceFileSafely(at dst: URL, withCopyOf src: URL) throws {
        let staging = dst.deletingLastPathComponent()
            .appendingPathComponent(".\(dst.lastPathComponent).saving-\(UUID().uuidString)")
        try copyItem(at: src, to: staging)
        do {
            if fileExists(atPath: dst.path) {
                _ = try replaceItemAt(dst, withItemAt: staging)
            } else {
                try moveItem(at: staging, to: dst)
            }
        } catch {
            try? removeItem(at: staging)
            throw error
        }
    }
}


// MARK: - Self-repair before saving

enum XlsxPackageRepair {
    private static let byRelType: [String: String] = [
        "/worksheet": "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml",
        "/chartsheet": "application/vnd.openxmlformats-officedocument.spreadsheetml.chartsheet+xml",
        "/styles": "application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml",
        "/sharedStrings": "application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml",
        "/theme": "application/vnd.openxmlformats-officedocument.theme+xml",
    ]

    /// Content type a workbook relationship's target must have, for the types we know.
    static func expectedContentType(relType: String) -> String? {
        guard let slash = relType.lastIndex(of: "/") else { return nil }
        return byRelType[String(relType[slash...])]
    }

    /// Adds a missing <Override> for every worksheet/styles/sharedStrings/theme
    /// part the workbook links to. Heals files written by older builds (Add
    /// Sheet used to skip the Override) the next time they are saved. Never
    /// changes an Override that is already there. Returns the parts it fixed.
    @discardableResult
    static func addMissingContentTypes(packageDir: URL) -> [String] {
        let ctURL = packageDir.appendingPathComponent("[Content_Types].xml")
        let relsURL = packageDir.appendingPathComponent("xl/_rels/workbook.xml.rels")
        guard var ct = try? String(contentsOf: ctURL, encoding: .utf8),
              let rels = try? String(contentsOf: relsURL, encoding: .utf8),
              ct.contains("</Types>") else { return [] }
        var fixed = [String]()
        for rel in SheetDuplicator.parseRelationships(rels) where rel.targetMode != "External" {
            guard let type = expectedContentType(relType: rel.type) else { continue }
            let t = rel.target.removingPercentEncoding ?? rel.target
            var segs = [Substring]()
            for seg in (t.hasPrefix("/") ? String(t.dropFirst()) : "xl/" + t).split(separator: "/") {
                if seg == "." { continue }
                if seg == ".." { _ = segs.popLast(); continue }
                segs.append(seg)
            }
            let part = segs.joined(separator: "/")
            guard FileManager.default.fileExists(atPath: packageDir.appendingPathComponent(part).path),
                  ct.range(of: #"PartName\s*=\s*"/"# + NSRegularExpression.escapedPattern(for: part) + "\"",
                           options: .regularExpression) == nil else { continue }
            ct = Service.contentTypesAdding(ct, partName: "/" + part, contentType: type)
            fixed.append(part)
        }
        if !fixed.isEmpty {
            do {
                try ct.write(to: ctURL, atomically: true, encoding: .utf8)
                print("XlsxPackageRepair: added content types for", fixed)
            } catch {
                print("XlsxPackageRepair: could not write [Content_Types].xml:", error)
                return []
            }
        }
        return fixed
    }
}
