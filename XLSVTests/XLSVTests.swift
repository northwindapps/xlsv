//
//  XLSVTests.swift
//  XLSVTests
//
//  Created by yujin on 2024/03/09.
//  Copyright © 2024 Credera. All rights reserved.
//

import XCTest
@testable import XLSV
import CoreXLSX
import ZIPFoundation
final class XLSVTests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    func testExample() throws {
        // This is an example of a functional test case.
        // Use XCTAssert and related functions to verify your tests produce the correct results.
        // Any test you write for XCTest can be annotated as throws and async.
        // Mark your test throws to produce an unexpected failure when your test encounters an uncaught error.
        // Mark your test async to allow awaiting for asynchronous code to complete. Check the results with assertions afterwards.
    }

    // MARK: - StyleTableEditor (in-app cell styling)

    private let sampleStylesXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><color theme="1"/><name val="Calibri"/><family val="2"/><scheme val="minor"/></font><font><b/><sz val="11"/><color theme="1"/><name val="Calibri"/><family val="2"/><scheme val="minor"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles><dxfs count="0"/></styleSheet>
    """

    func testStyleEditorAppendsFontAndXfForTextColor() throws {
        let editor = try XCTUnwrap(StyleTableEditor(stylesXML: sampleStylesXML))
        let idx = editor.styleIndex(baseXf: 0, textColorHex: "#FF0000", bgColorHex: nil, fontSize: nil)

        XCTAssertTrue(editor.didChange)
        XCTAssertEqual(idx, 2, "new xf should be appended at the end")

        let out = editor.serializedXML()
        XCTAssertTrue(out.contains("<color rgb=\"FFFF0000\"/>"), "explicit rgb font colour written")
        XCTAssertTrue(out.contains("<fonts count=\"3\">"), "font count bumped")
        XCTAssertTrue(out.contains("<cellXfs count=\"3\">"), "xf count bumped")
        XCTAssertTrue(out.contains("fontId=\"2\""))
        XCTAssertTrue(XMLValidator().validateXML(xmlString: out), "output is well-formed")
    }

    func testStyleEditorReusesExistingEntriesOnSecondPass() throws {
        let firstPass = try XCTUnwrap(StyleTableEditor(stylesXML: sampleStylesXML))
        _ = firstPass.styleIndex(baseXf: 0, textColorHex: "#00FF00", bgColorHex: "#FFFF00", fontSize: nil)
        let rewritten = firstPass.serializedXML()

        let secondPass = try XCTUnwrap(StyleTableEditor(stylesXML: rewritten))
        let idx = secondPass.styleIndex(baseXf: 0, textColorHex: "#00FF00", bgColorHex: "#FFFF00", fontSize: nil)
        XCTAssertFalse(secondPass.didChange, "an identical request must reuse the existing font/fill/xf")
        XCTAssertEqual(secondPass.serializedXML(), rewritten)
        XCTAssertGreaterThan(idx, 0)
    }

    func testStyleEditorBoldReusesExistingBoldFont() throws {
        // sampleStylesXML already has a bold font at fontId 1 (used by xf 1).
        let editor = try XCTUnwrap(StyleTableEditor(stylesXML: sampleStylesXML))
        let idx = editor.styleIndex(baseXf: 0, textColorHex: nil, bgColorHex: nil, fontSize: nil,
                                    bold: true, italic: nil)
        XCTAssertFalse(editor.didChange, "bold-ing the default font should reuse the existing bold font (id 1)")
        // xf 1 is (numFmtId 0, fontId 1, fillId 0, borderId 0) -> matches
        XCTAssertEqual(idx, 1)
    }

    func testStyleEditorItalicAppendsFont() throws {
        let editor = try XCTUnwrap(StyleTableEditor(stylesXML: sampleStylesXML))
        let idx = editor.styleIndex(baseXf: 0, textColorHex: nil, bgColorHex: nil, fontSize: nil,
                                    bold: nil, italic: true)
        XCTAssertTrue(editor.didChange)
        XCTAssertEqual(idx, 2)
        let out = editor.serializedXML()
        XCTAssertTrue(out.contains("<i/>"))
        XCTAssertTrue(out.contains("<fonts count=\"3\">"))
        XCTAssertTrue(XMLValidator().validateXML(xmlString: out))
    }

    func testStyleEditorFontNameDropsSchemeAndFamily() throws {
        let editor = try XCTUnwrap(StyleTableEditor(stylesXML: sampleStylesXML))
        let idx = editor.styleIndex(baseXf: 0, textColorHex: nil, bgColorHex: nil, fontSize: nil,
                                    fontName: "Arial")
        XCTAssertTrue(editor.didChange)
        XCTAssertEqual(idx, 2)
        let out = editor.serializedXML()
        // <scheme val="minor"/> would make Excel ignore <name> and render the theme font.
        XCTAssertTrue(out.contains("<font><sz val=\"11\"/><color theme=\"1\"/><name val=\"Arial\"/></font>"))
        XCTAssertTrue(out.contains("<fonts count=\"3\">"))
        XCTAssertTrue(XMLValidator().validateXML(xmlString: out))
    }

    func testStyleEditorSameFontNameIsNoOp() throws {
        let editor = try XCTUnwrap(StyleTableEditor(stylesXML: sampleStylesXML))
        let idx = editor.styleIndex(baseXf: 0, textColorHex: nil, bgColorHex: nil, fontSize: nil,
                                    fontName: "Calibri")
        XCTAssertFalse(editor.didChange, "re-picking the cell's current font must keep its scheme font")
        XCTAssertEqual(idx, 0)
    }

    func testUndoStackGroupsOneRunLoopTurnIntoOneStep() {
        let stack = CellEditUndoStack()
        func rec(_ loc: String, _ old: String, _ new: String) -> CellEditRecord {
            CellEditRecord(location: loc, oldValue: old, newValue: new, timestamp: Date())
        }
        // A fill writes several cells synchronously -> one step.
        stack.record(rec("1,1", "", "1"))
        stack.record(rec("1,2", "", "3"))
        stack.record(rec("1,3", "x", "5"))
        XCTAssertEqual(stack.undoSteps.count, 1)
        XCTAssertEqual(stack.undoSteps.first?.count, 3)

        let nextTurn = expectation(description: "next run-loop turn")
        DispatchQueue.main.async {
            stack.record(rec("2,1", "", "a"))   // a later Enter -> its own step
            XCTAssertEqual(stack.undoSteps.count, 2)

            XCTAssertEqual(stack.popUndo()?.first?.location, "2,1")
            XCTAssertTrue(stack.canRedo)
            stack.isReplaying = true
            stack.record(rec("2,1", "a", ""))  // the replay itself isn't recorded
            stack.isReplaying = false
            XCTAssertEqual(stack.undoSteps.count, 1)

            stack.record(rec("3,1", "", "b"))   // a new edit clears redo
            XCTAssertFalse(stack.canRedo)
            nextTurn.fulfill()
        }
        wait(for: [nextTurn], timeout: 2)
    }

    func testPendingStyleKeyGridKey() {
        XCTAssertEqual(PendingStyleEditKey(sheetIndex: 0, cellId: "A1").gridKey, "1,1")
        XCTAssertEqual(PendingStyleEditKey(sheetIndex: 0, cellId: "B3").gridKey, "2,3")
        XCTAssertEqual(PendingStyleEditKey(sheetIndex: 0, cellId: "Z10").gridKey, "26,10")
        XCTAssertEqual(PendingStyleEditKey(sheetIndex: 0, cellId: "AA2").gridKey, "27,2")
        XCTAssertNil(PendingStyleEditKey(sheetIndex: 0, cellId: "3B").gridKey)
        XCTAssertNil(PendingStyleEditKey(sheetIndex: 0, cellId: "B").gridKey)
    }

    func testA1CellIdRoundTrip() {
        XCTAssertEqual(a1CellId(col: 1, row: 1), "A1")
        XCTAssertEqual(a1CellId(col: 26, row: 10), "Z10")
        XCTAssertEqual(a1CellId(col: 27, row: 2), "AA2")
        XCTAssertEqual(a1CellId(col: 703, row: 5), "AAA5")
        for col in [1, 26, 27, 52, 53, 702, 703] {
            XCTAssertEqual(parseA1CellId(a1CellId(col: col, row: 7))?.col, col)
        }
    }

    func testPendingEditsRemapOnRowDelete() {
        let set = PendingXlsxChangeSet()
        set.record(sheetIndex: 1, cellId: "B2", content: "above", calculatedValue: "")
        set.record(sheetIndex: 1, cellId: "B3", content: "deleted", calculatedValue: "")
        set.record(sheetIndex: 1, cellId: "B5", content: "below", calculatedValue: "")
        set.record(sheetIndex: 2, cellId: "B5", content: "other sheet", calculatedValue: "")
        // delete row 3 (minRow 3, count 1) -- same transform rowDeleteOperation passes
        set.remap(sheetIndex: 1) { c, r in r == 3 ? nil : (c, r > 3 ? r - 1 : r) }
        XCTAssertEqual(set.edits[PendingXlsxEditKey(sheetIndex: 1, cellId: "B2")]?.content, "above")
        XCTAssertEqual(set.edits[PendingXlsxEditKey(sheetIndex: 1, cellId: "B4")]?.content, "below")
        XCTAssertNil(set.edits[PendingXlsxEditKey(sheetIndex: 1, cellId: "B5")])
        XCTAssertEqual(set.edits[PendingXlsxEditKey(sheetIndex: 2, cellId: "B5")]?.content, "other sheet")
        XCTAssertEqual(set.edits.count, 3)

        let styles = PendingStyleChangeSet()
        styles.record(sheetIndex: 1, cellId: "C4", italic: true)
        // insert 2 columns at B
        styles.remap(sheetIndex: 1) { c, r in (c >= 2 ? c + 2 : c, r) }
        XCTAssertEqual(styles.edits[PendingStyleEditKey(sheetIndex: 1, cellId: "E4")]?.italic, true)
        XCTAssertEqual(styles.edits.count, 1)
    }

    func testStyleEditorNoOpWhenNothingChanges() throws {
        let editor = try XCTUnwrap(StyleTableEditor(stylesXML: sampleStylesXML))
        let idx = editor.styleIndex(baseXf: 1, textColorHex: nil, bgColorHex: nil, fontSize: nil)
        XCTAssertFalse(editor.didChange)
        XCTAssertEqual(idx, 1)
        XCTAssertEqual(editor.serializedXML(), sampleStylesXML)
    }

    func testPerformanceExample() throws {
        // This is an example of a performance test case.
        measure {
            // Put the code you want to measure the time of here.
        }
    }
    
    func testControllerMethod() throws {
            // Given
            let controller = iCloudViewController() // Instantiate your controller
            
            // When
            let result = controller.test // Call the method to test
            
            // Then
            // Assert the result or side effects of the method
            XCTAssertEqual(result, true) // Example assertion
            
            // You can add more assertions based on the behavior of your method
        }

    // MARK: - Basic calculation (ASTCalculationService)

    func testBasicArithmetic() throws {
        let calc = ASTCalculationService()
        XCTAssertEqual(try calc.evaluate("1+2"), 3)
        XCTAssertEqual(try calc.evaluate("10/4"), 2.5)
        XCTAssertEqual(try calc.evaluate("2^3"), 8)
        XCTAssertEqual(try calc.evaluate("-5+2"), -3)
    }

    func testOperatorPrecedence() throws {
        let calc = ASTCalculationService()
        XCTAssertEqual(try calc.evaluate("2+3*4"), 14)
        XCTAssertEqual(try calc.evaluate("(2+3)*4"), 20)
    }

    func testDecimalResult() throws {
        let calc = ASTCalculationService()
        // Use accuracy for decimals -- 0.1+0.2 is 0.30000000000000004 in Double.
        XCTAssertEqual(try calc.evaluate("0.1+0.2"), 0.3, accuracy: 1e-9)
    }

    func testInvalidInputThrows() {
        let calc = ASTCalculationService()
        XCTAssertThrowsError(try calc.evaluate("1/0"))
        XCTAssertThrowsError(try calc.evaluate("2+"))
        XCTAssertThrowsError(try calc.evaluate("abc"))
    }

    // MARK: - Math functions (ASTCalculationService)

    func testRootAbsAndRounding() throws {
        let calc = ASTCalculationService()
        XCTAssertEqual(try calc.evaluate("sqrt(16)"), 4)
        XCTAssertEqual(try calc.evaluate("abs(-3.5)"), 3.5)
        XCTAssertEqual(try calc.evaluate("floor(2.7)"), 2)
        XCTAssertEqual(try calc.evaluate("ceil(2.1)"), 3)
        XCTAssertEqual(try calc.evaluate("floor(-2.5)"), -3)
        XCTAssertEqual(try calc.evaluate("7%3"), 1)
    }

    func testTrigonometryAndConstants() throws {
        let calc = ASTCalculationService()
        // Angles are radians.
        XCTAssertEqual(try calc.evaluate("sin(pi/2)"), 1, accuracy: 1e-12)
        XCTAssertEqual(try calc.evaluate("cos(0)"), 1, accuracy: 1e-12)
        XCTAssertEqual(try calc.evaluate("tan(pi/4)"), 1, accuracy: 1e-12)
        XCTAssertEqual(try calc.evaluate("sin(pi/4)^2+cos(pi/4)^2"), 1, accuracy: 1e-12)
        XCTAssertEqual(try calc.evaluate("asin(1)"), Double.pi / 2, accuracy: 1e-12)
        XCTAssertEqual(try calc.evaluate("acos(1)"), 0, accuracy: 1e-12)
        XCTAssertEqual(try calc.evaluate("atan(1)*4"), Double.pi, accuracy: 1e-12)
        XCTAssertEqual(try calc.evaluate("PI"), Double.pi)   // constants are case-insensitive
    }

    func testLogAndExp() throws {
        let calc = ASTCalculationService()
        // log is the natural log here -- Excel's LOG() is base 10.
        XCTAssertEqual(try calc.evaluate("log(e)"), 1, accuracy: 1e-12)
        XCTAssertEqual(try calc.evaluate("log10(1000)"), 3, accuracy: 1e-12)
        XCTAssertEqual(try calc.evaluate("log2(8)"), 3, accuracy: 1e-12)
        XCTAssertEqual(try calc.evaluate("exp(0)"), 1)
        XCTAssertEqual(try calc.evaluate("exp(log(5))"), 5, accuracy: 1e-12)
    }

    func testMinMaxFunctions() throws {
        let calc = ASTCalculationService()
        XCTAssertEqual(try calc.evaluate("max(3,9,4)"), 9)
        XCTAssertEqual(try calc.evaluate("min(3,9,4)"), 3)
        XCTAssertEqual(try calc.evaluate("max(2,sqrt(9))*2"), 6)
    }

    func testFunctionsCombined() throws {
        let calc = ASTCalculationService()
        XCTAssertEqual(try calc.evaluate("sqrt(3^2+4^2)"), 5)
        XCTAssertEqual(try calc.evaluate("(pi/2)*180/pi"), 90, accuracy: 1e-12)
    }

    func testMathFunctionErrors() {
        let calc = ASTCalculationService()
        XCTAssertThrowsError(try calc.evaluate("sqrt(-1)"))
        XCTAssertThrowsError(try calc.evaluate("log(0)"))
        XCTAssertThrowsError(try calc.evaluate("asin(2)"))
        XCTAssertThrowsError(try calc.evaluate("5%0"))
        XCTAssertThrowsError(try calc.evaluate("sqrt(4,9)"))     // wrong argument count
        XCTAssertThrowsError(try calc.evaluate("foo(1)"))        // unknown function
        XCTAssertThrowsError(try calc.evaluate("(-8)^0.5"))      // NaN result
    }

    // MARK: - SUM / AVERAGE / MIN / MAX (ExcelHelper)

    // Calls one of ExcelHelper's range functions the way calculatormode_update_main
    // does, with only literal cells. `cells` maps an A1 ref to its value; the
    // formula sits in E1 (well outside the B column) unless `cursor` says otherwise.
    private func rangeResult(_ formula: String, _ cells: [String: String], cursor: String = "5,1") -> String {
        let helper = ExcelHelper()
        var ll: [String] = [], lle: [String] = [], lr: [String] = []
        for (ref, value) in cells.sorted(by: { $0.key < $1.key }) {
            let letters = helper.alphabetOnlyString(text: ref)
            let col = helper.columnToInt(letters)!
            ll.append("\(col),\(helper.numberOnlyString(text: ref))")
            lle.append(ref)
            lr.append(value)
        }
        let call: (String, String, [String], [String], [String], [String], [String], [String], [String], [String]) -> String
        switch true {
        case formula.hasPrefix("=SUM("): call = helper.excel_sum
        case formula.hasPrefix("=AVERAGE("): call = helper.excel_average
        case formula.hasPrefix("=MIN("): call = helper.excel_min
        default: call = helper.excel_max
        }
        return call(formula, cursor, [], [], [], [], lr, ll, lle, lr)
    }

    private let columnB = ["B1": "4", "B2": "1", "B3": "7", "B4": "2.5"]

    func testExcelSum() {
        XCTAssertEqual(rangeResult("=SUM(B1:B4)", columnB), "14.5")
        XCTAssertEqual(rangeResult("=SUM(B2:B3)", columnB), "8")
    }

    func testExcelAverage() {
        XCTAssertEqual(rangeResult("=AVERAGE(B1:B4)", columnB), "3.625")
    }

    func testExcelMinMax() {
        XCTAssertEqual(rangeResult("=MIN(B1:B4)", columnB), "1.0")
        XCTAssertEqual(rangeResult("=MAX(B1:B4)", columnB), "7.0")
    }

    func testExcelRangeIgnoresCellsOutsideRange() {
        var cells = columnB
        cells["C1"] = "100"   // next column
        cells["B9"] = "100"   // below the range
        XCTAssertEqual(rangeResult("=SUM(B1:B4)", cells), "14.5")
    }

    func testExcelRangeErrors() {
        // Formula cell inside its own range (circular).
        XCTAssertEqual(rangeResult("=SUM(B1:B4)", columnB, cursor: "2,2"), "error")
        // Range written backwards.
        XCTAssertEqual(rangeResult("=SUM(B4:B1)", columnB), "error")
        // Current behaviour, unlike Excel: a text cell or an empty range is an
        // error rather than being skipped / giving 0.
        XCTAssertEqual(rangeResult("=SUM(B1:B4)", ["B1": "4", "B2": "apple"]), "error")
        XCTAssertEqual(rangeResult("=SUM(B1:B4)", [:]), "error")
    }

}

// MARK: - Import robustness (bugs found by the LibreOffice corpus harness)

final class ImportRobustnessTests: XCTestCase {

    private func parseSheet(_ xml: String) throws -> [String: String] {
        let ws = try XCTUnwrap(FastWorksheetParser().parse(data: Data(xml.utf8)))
        var out = [String: String]()
        for c in ws.cells { out[c.reference.description] = c.value ?? c.inlineText ?? "" }
        return out
    }

    func testFastParserAssignsImplicitPositionsToCellsWithoutR() throws {
        let cells = try parseSheet("""
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>\
        <row r="1"><c r="A1"><v>1</v></c><c><v>2</v></c><c><v>3</v></c></row>\
        <row><c><v>4</v></c><c r="D2"><v>5</v></c><c><v>6</v></c></row>\
        </sheetData></worksheet>
        """)
        XCTAssertEqual(cells, ["A1": "1", "B1": "2", "C1": "3", "A2": "4", "D2": "5", "E2": "6"])
    }

    func testFastParserReadsNamespacePrefixedSheet() throws {
        let cells = try parseSheet("""
        <x:worksheet xmlns:x="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><x:sheetData>\
        <x:row r="1"><x:c r="A1" t="inlineStr"><x:is><x:t>hi</x:t></x:is></x:c><x:c r="B1"><x:v>7</x:v></x:c></x:row>\
        </x:sheetData></x:worksheet>
        """)
        XCTAssertEqual(cells, ["A1": "hi", "B1": "7"])
    }

    func testUnprefixedSpreadsheetMLRewritesPrefixedStyles() {
        let src = #"<?xml version="1.0"?><x:styleSheet xmlns:x="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><x:cellXfs><x:xf numFmtId="14"/></x:cellXfs></x:styleSheet>"#
        XCTAssertEqual(Service.unprefixedSpreadsheetML(src),
                       #"<?xml version="1.0"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><cellXfs><xf numFmtId="14"/></cellXfs></styleSheet>"#)
        let plain = #"<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><cellXfs/></styleSheet>"#
        XCTAssertEqual(Service.unprefixedSpreadsheetML(plain), plain)
    }

    func testResolveRelationshipTargets() {
        XCTAssertEqual(XlsxWorkbookIndex.resolve("worksheets/sheet1.xml", baseDir: "xl"), "xl/worksheets/sheet1.xml")
        XCTAssertEqual(XlsxWorkbookIndex.resolve("/xl/worksheets/sheet1.xml", baseDir: "xl"), "xl/worksheets/sheet1.xml")
        XCTAssertEqual(XlsxWorkbookIndex.resolve("../xl/./a%20b.xml", baseDir: "xl"), "xl/a b.xml")
        XCTAssertEqual(XlsxWorkbookIndex.resolve("/xl/workbook.xml", baseDir: ""), "xl/workbook.xml")
    }

    // Absolute workbook target + unknown relationship types (sheetMetadata, vbaProject)
    // + a chartsheet: CoreXLSX threw on this; the index must list exactly the worksheets
    // in tab order with real archive paths.
    func testWorkbookIndexToleratesUnknownRelTypesAndAbsoluteTargets() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xlsx")
        defer { try? FileManager.default.removeItem(at: url) }
        let archive = try XCTUnwrap(Archive(url: url, accessMode: .create))
        let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"
        let parts: [String: String] = [
            "_rels/.rels": """
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
            <Relationship Id="rId1" Type="\(rel)officeDocument" Target="/xl/workbook.xml"/>\
            <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officedocument/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>\
            </Relationships>
            """,
            "xl/_rels/workbook.xml.rels": """
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
            <Relationship Id="rId9" Type="\(rel)sheetMetadata" Target="metadata.xml"/>\
            <Relationship Id="rId8" Type="http://schemas.microsoft.com/office/2006/relationships/vbaProject" Target="vbaProject.bin"/>\
            <Relationship Id="rId2" Type="\(rel)worksheet" Target="worksheets/sheet2.xml"/>\
            <Relationship Id="rId1" Type="\(rel)worksheet" Target="/xl/worksheets/sheet1.xml"/>\
            <Relationship Id="rId3" Type="\(rel)chartsheet" Target="chartsheets/sheet1.xml"/>\
            </Relationships>
            """,
            "xl/workbook.xml": """
            <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" \
            xmlns:r="\(rel.dropLast())"><sheets>\
            <sheet name="First" sheetId="1" r:id="rId1"/><sheet name="Second" sheetId="5" r:id="rId2"/>\
            <sheet name="Chart" sheetId="6" r:id="rId3"/></sheets></workbook>
            """,
            "xl/worksheets/sheet1.xml": "<worksheet/>",
            "xl/worksheets/sheet2.xml": "<worksheet/>",
            "xl/chartsheets/sheet1.xml": "<chartsheet/>",
        ]
        for (path, text) in parts {
            let data = Data(text.utf8)
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { pos, size in
                data.subdata(in: Int(pos)..<Int(pos) + size)
            }
        }

        let index = try XlsxWorkbookIndex(xlsxPath: url.path)
        XCTAssertEqual(index.workbookPath, "xl/workbook.xml")
        XCTAssertEqual(index.worksheets.map { $0.name }, ["First", "Second"])
        XCTAssertEqual(index.worksheets.map { $0.path }, ["xl/worksheets/sheet1.xml", "xl/worksheets/sheet2.xml"])
        XCTAssertEqual(index.sheets.map { $0.sheetId }, ["1", "5", "6"])
        XCTAssertEqual(ExcelHelper().xlsxSheetList(path: url.path).map { $0.name }, ["First", "Second"])
    }
}

// MARK: - LibreOffice corpus import harness
//
// Runs ExcelHelper.readExcel2 over every sheet listed in a manifest built by
// tools/libreoffice_corpus/make_expected.py and dumps what XLSV produced, one
// JSON per sheet, for tools/libreoffice_corpus/compare.py to diff. Driven by
// tools/libreoffice_corpus/run.py (which restarts after crashes/hangs);
// skipped unless XLSV_CORPUS_MANIFEST / XLSV_CORPUS_OUT are set, so normal
// test runs are unaffected. Note: readExcel2 overwrites the simulator app's
// own Documents/sub/sheetN.xml working JSON.
final class LibreOfficeCorpusTests: XCTestCase {

    func testImportCorpus() throws {
        let env = ProcessInfo.processInfo.environment
        guard let manifestPath = env["XLSV_CORPUS_MANIFEST"], let outDir = env["XLSV_CORPUS_OUT"] else {
            throw XCTSkip("XLSV_CORPUS_MANIFEST / XLSV_CORPUS_OUT not set")
        }
        let fm = FileManager.default
        let outURL = URL(fileURLWithPath: outDir)
        try fm.createDirectory(at: outURL, withIntermediateDirectories: true)
        let inProgressURL = outURL.appendingPathComponent("inprogress.txt")
        let skipURL = outURL.appendingPathComponent("skip.txt")
        let skip = Set(((try? String(contentsOf: skipURL, encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init))

        let manifest = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: manifestPath))) as? [[String: Any]])
        let jsonDir = ReadWriteJSON().getDocumentsDirectory()

        for entry in manifest {
            guard let file = entry["file"] as? String, let sheets = entry["sheets"] as? [[String: Any]] else { continue }
            for sheet in sheets {
                guard sheet["skip"] == nil, let n = sheet["n"] as? Int else { continue }
                let id = (file as NSString).lastPathComponent + "#" + String(n)
                let resultURL = outURL.appendingPathComponent(id.replacingOccurrences(of: "/", with: "_") + ".json")
                if skip.contains(id) || fm.fileExists(atPath: resultURL.path) { continue }

                try id.write(to: inProgressURL, atomically: true, encoding: .utf8)
                let jsonURL = jsonDir.appendingPathComponent("sheet\(n).xml")
                try? fm.removeItem(at: jsonURL)

                // Same non-UI steps, same order, as opening a file in the app:
                // AppDelegate's Open-in handler / import runs testSandBox, then
                // FileFillViewController.loadExcelSheet runs readExcel2 ->
                // SheetImageReader -> testReadXMLSandBox (ViewController's is the
                // same minus the image map). A crash anywhere here kills the
                // process and run.py records this sheet as "crash".
                let service = { Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "", imp_formula: [String]()) }
                let t0 = CFAbsoluteTimeGetCurrent()
                _ = service().testSandBox(fp: file)
                ExcelHelper().readExcel2(path: file, wsIndex: n)
                let seconds = CFAbsoluteTimeGetCurrent() - t0

                let appd = UIApplication.shared.delegate as! AppDelegate
                _ = SheetImageReader.imageMap(xlsxPath: file, sheetArchivePath: appd.loadedSheetArchivePath)
                _ = service().testReadXMLSandBox(fp: file)
                let tableStyles = SheetTableStyles.load(xlsxPath: file, sheetArchivePath: appd.loadedSheetArchivePath,
                                                        themeColors: appd.themeColors)
                let condFormats = SheetConditionalFormats.load(xlsxPath: file, sheetXML: appd.loadedSheetXML,
                                                               themeColors: appd.themeColors)
                var result: [String: Any] = ["id": id, "file": file, "n": n, "seconds": seconds,
                                             "loadedSheetArchivePath": appd.loadedSheetArchivePath,
                                             "wentWrong": appd.wentWrong,
                                             "sheetNames": appd.sheetNames,
                                             "sheetNameIds": appd.sheetNameIds]
                if let data = try? Data(contentsOf: jsonURL),
                   let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                    result["content"] = dict["content"] ?? []
                    result["location"] = dict["location"] ?? []
                    // Table-style looks for the loaded cells, so the report can show which
                    // sheets got "Format as Table" colours (cells, filled, bold).
                    // Conditional formatting: rules parsed / cells matched (formula cells are
                    // evaluated on their "=..." text here, not their results).
                    if !condFormats.isEmpty, let locs = dict["location"] as? [String],
                       let vals = dict["content"] as? [String], locs.count == vals.count {
                        let byKey = Dictionary(zip(locs, vals.map(CellText.toFile)), uniquingKeysWith: { a, _ in a })
                        let looks = condFormats.evaluate(keys: locs) { byKey[$0] ?? "" }
                        result["conditionalFormat"] = [condFormats.ruleCount, looks.count]
                    }
                    if !tableStyles.isEmpty, let locs = dict["location"] as? [String] {
                        let looks = locs.compactMap { tableStyles.look(forKey: $0) }
                        result["tableStyle"] = [looks.count, looks.filter { $0.fill != nil }.count,
                                                looks.filter { $0.bold }.count]
                    }
                } else {
                    result["noOutput"] = true
                    result["error"] = Self.diagnoseReadExcel2Failure(path: file)
                }
                try JSONSerialization.data(withJSONObject: result).write(to: resultURL)
                try? fm.removeItem(at: inProgressURL)
            }
        }
    }

    // readExcel2 swallows its error (catch { print(error) }), and app stdout
    // isn't captured from a cloned test simulator -- replay its CoreXLSX calls
    // in the same order to name the step that threw.
    private static func diagnoseReadExcel2Failure(path: String) -> String {
        let index: XlsxWorkbookIndex
        do { index = try XlsxWorkbookIndex(xlsxPath: path) } catch { return "XlsxWorkbookIndex: \(error)" }
        guard let file = XLSXFile(filepath: path) else { return "XLSXFile(filepath:) returned nil" }
        do { _ = try file.parseSharedStrings() } catch { return "parseSharedStrings: \(error)" }
        for sheet in index.worksheets {
            do { _ = try file.parseWorksheet(at: sheet.path) } catch { return "parseWorksheet(\(sheet.path)) fallback: \(error)" }
        }
        return "index/sharedStrings/worksheets all parse -- failure is elsewhere in readExcel2"
    }
}


// Excel "Format as Table" colours (SheetTableStyles): built-in styles come from the
// generated BuiltinTableStyles, custom ones from styles.xml <tableStyles>/<dxfs>.
final class TableStyleTests: XCTestCase {

    // Office 2013+ default theme, in appd.themeColors order (lt1, dk1, lt2, dk2, accent1..6, hlink, folHlink).
    private let theme = ["#FFFFFF", "#000000", "#E7E6E6", "#44546A", "#4472C4", "#ED7D31",
                         "#A5A5A5", "#FFC000", "#5B9BD5", "#70AD47", "#0563C1", "#954F72"]

    private func makeXlsx(table: String, styles: String? = nil) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xlsx")
        let archive = try XCTUnwrap(Archive(url: url, accessMode: .create))
        let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"
        var parts: [String: String] = [
            "xl/worksheets/sheet1.xml": "<worksheet/>",
            "xl/worksheets/_rels/sheet1.xml.rels": """
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
            <Relationship Id="rId1" Type="\(rel)table" Target="../tables/table1.xml"/>\
            </Relationships>
            """,
            "xl/tables/table1.xml": table,
        ]
        if let styles = styles { parts["xl/styles.xml"] = styles }
        for (path, text) in parts {
            let data = Data(text.utf8)
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { pos, size in
                data.subdata(in: Int(pos)..<Int(pos) + size)
            }
        }
        return url
    }

    private func tint(_ hex: String, _ t: Double) -> String {
        Service(imp_sheetNumber: 0, imp_stringContents: [], imp_locations: [], imp_idx: [], imp_fileName: "", imp_formula: [])
            .applyThemeTint(hex: hex, tint: t)
    }

    func testBuiltinMedium2HeaderStripesAndTotalRow() throws {
        let url = try makeXlsx(table: """
        <table xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" id="1" name="T" \
        displayName="T" ref="A1:C5" totalsRowCount="1"><tableStyleInfo name="TableStyleMedium2" \
        showFirstColumn="0" showLastColumn="0" showRowStripes="1" showColumnStripes="0"/></table>
        """)
        defer { try? FileManager.default.removeItem(at: url) }
        let styles = SheetTableStyles.load(xlsxPath: url.path, sheetArchivePath: "xl/worksheets/sheet1.xml", themeColors: theme)
        XCTAssertFalse(styles.isEmpty)

        let header = try XCTUnwrap(styles.look(forKey: "1,1"))
        XCTAssertEqual(header.fill, "#4472C4")
        XCTAssertEqual(header.fontColor, "#FFFFFF")
        XCTAssertTrue(header.bold)
        XCTAssertEqual(header.top?.style, "thin")       // table's outer top edge

        let band = try XCTUnwrap(styles.look(col: 2, row: 2)) // first body row -> firstRowStripe
        XCTAssertEqual(band.fill, tint("#4472C4", 0.799982))
        XCTAssertFalse(band.bold)
        XCTAssertNil(band.top)                          // inner edge: drawn by the cell above
        XCTAssertEqual(band.bottom?.style, "thin")      // wholeTable horizontal

        XCTAssertNil(try XCTUnwrap(styles.look(col: 2, row: 3)).fill) // second stripe: no fill in Medium2

        // Row 4's bottom is shared with the total row, whose double top line outranks the body's thin one.
        XCTAssertEqual(styles.look(col: 1, row: 4)?.bottom?.style, "double")
        XCTAssertTrue(try XCTUnwrap(styles.look(col: 1, row: 5)).bold)

        XCTAssertNil(styles.look(col: 4, row: 1))       // outside the table
        XCTAssertNil(styles.look(col: 1, row: 6))
    }

    func testCustomStyleFromStylesXmlBeatsBuiltinLookup() throws {
        let url = try makeXlsx(table: """
        <x:table xmlns:x="http://schemas.openxmlformats.org/spreadsheetml/2006/main" ref="B2:C3">\
        <x:tableStyleInfo name="Mine" showRowStripes="1"/></x:table>
        """, styles: """
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">\
        <dxfs count="2"><dxf><font><b/><color rgb="FFFF0000"/></font>\
        <fill><patternFill><bgColor rgb="FF00FF00"/></patternFill></fill></dxf>\
        <dxf><fill><patternFill><bgColor theme="4" tint="0.5"/></patternFill></fill>\
        <border><bottom style="medium"><color rgb="FF0000FF"/></bottom></border></dxf></dxfs>\
        <tableStyles count="1"><tableStyle name="Mine" pivot="0" count="2">\
        <tableStyleElement type="headerRow" dxfId="0"/><tableStyleElement type="firstRowStripe" dxfId="1"/>\
        </tableStyle></tableStyles></styleSheet>
        """)
        defer { try? FileManager.default.removeItem(at: url) }
        let styles = SheetTableStyles.load(xlsxPath: url.path, sheetArchivePath: "xl/worksheets/sheet1.xml", themeColors: theme)

        let header = try XCTUnwrap(styles.look(forKey: "2,2"))
        XCTAssertEqual(header.fill, "#00FF00")
        XCTAssertEqual(header.fontColor, "#FF0000")
        XCTAssertTrue(header.bold)

        let body = try XCTUnwrap(styles.look(forKey: "3,3"))
        XCTAssertEqual(body.fill, tint("#4472C4", 0.5))
        XCTAssertEqual(body.bottom, TableBorderEdge(style: "medium", color: "#0000FF"))
        XCTAssertNil(styles.look(forKey: "1,1"))
    }

    func testUnknownStyleNameAndNoTablesAreEmpty() throws {
        let url = try makeXlsx(table: """
        <table xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" ref="A1:B2">\
        <tableStyleInfo name="NoSuchStyle"/></table>
        """)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertTrue(SheetTableStyles.load(xlsxPath: url.path, sheetArchivePath: "xl/worksheets/sheet1.xml", themeColors: theme).isEmpty)
        XCTAssertTrue(SheetTableStyles.load(xlsxPath: url.path, sheetArchivePath: "xl/worksheets/sheet9.xml", themeColors: theme).isEmpty)
    }
}

// Text that starts with "=" must not become a formula (CellText).
final class CellTextTests: XCTestCase {
    func testRoundTrip() {
        for text in ["=myData[#Headers]", "'quoted", "''", "plain", "123", "", "a=b"] {
            XCTAssertEqual(CellText.toFile(CellText.fromFile(text)), text, text)
        }
    }

    func testEscapedTextIsNotAFormula() {
        XCTAssertEqual(CellText.fromFile("=SUM(A1)"), "'=SUM(A1)")
        XCTAssertFalse(CellText.fromFile("=SUM(A1)").hasPrefix("="))
        XCTAssertEqual(CellText.fromFile("plain"), "plain")
        XCTAssertEqual(CellText.fromFile("'x"), "''x")
    }

    func testTypedApostropheEntersText() {
        // Excel: typing '=abc or '123 enters the text "=abc" / "123".
        XCTAssertEqual(CellText.toFile("'=abc"), "=abc")
        XCTAssertEqual(CellText.toFile("'123"), "123")
        XCTAssertEqual(CellText.toFile("=A1+1"), "=A1+1")
    }
}

// Conditional formatting (SheetConditionalFormats): rules from sheet XML, styles from <dxfs>.
final class ConditionalFormatTests: XCTestCase {

    private let theme = ["#FFFFFF", "#000000", "#E7E6E6", "#44546A", "#4472C4", "#ED7D31",
                         "#A5A5A5", "#FFC000", "#5B9BD5", "#70AD47", "#0563C1", "#954F72"]

    private func dxfs(_ xml: String) -> [StylesTableParser.Dxf] {
        let p = StylesTableParser()
        p.parse(Data("<styleSheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><dxfs>\(xml)</dxfs></styleSheet>".utf8))
        return p.dxfs
    }

    private func sheet(_ cf: String) -> String {
        "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData/>\(cf)</worksheet>"
    }

    private let red = "<dxf><font><b/><color rgb=\"FFFF0000\"/></font><fill><patternFill><bgColor rgb=\"FFFFC7CE\"/></patternFill></fill></dxf>"
    private let green = "<dxf><fill><patternFill><bgColor theme=\"9\"/></patternFill></fill></dxf>"

    func testCellIsGreaterThanAndBetweenWithPriorityAndStop() {
        let cf = SheetConditionalFormats.parse(sheetXML: sheet("""
        <conditionalFormatting sqref="B1:B5">\
        <cfRule type="cellIs" dxfId="1" priority="2" operator="between"><formula>10</formula><formula>20</formula></cfRule>\
        <cfRule type="cellIs" dxfId="0" priority="1" operator="greaterThan" stopIfTrue="1"><formula>15</formula></cfRule>\
        </conditionalFormatting>
        """), dxfs: dxfs(red + green), themeColors: theme)
        let values = ["2,1": "5", "2,2": "12", "2,3": "18", "2,4": "30", "2,5": "abc"]
        let looks = cf.evaluate(keys: Array(values.keys)) { values[$0] ?? "" }
        XCTAssertNil(looks["2,1"])                                        // 5: neither
        XCTAssertEqual(looks["2,2"]?.fill, "#70AD47")                     // 12: between only
        XCTAssertEqual(looks["2,3"]?.fill, "#FFC7CE")                     // 18: >15 wins (priority 1), stops
        XCTAssertEqual(looks["2,3"]?.fontColor, "#FF0000")
        XCTAssertEqual(looks["2,3"]?.bold, true)
        XCTAssertEqual(looks["2,4"]?.fill, "#FFC7CE")                     // 30
        XCTAssertEqual(looks["2,5"]?.fill, "#FFC7CE")                     // text > any number, like Excel
    }

    func testCellIsTextAndRelativeReference() {
        let cf = SheetConditionalFormats.parse(sheetXML: sheet("""
        <conditionalFormatting sqref="A1:A3"><cfRule type="cellIs" dxfId="0" priority="1" operator="equal">\
        <formula>"north"</formula></cfRule></conditionalFormatting>\
        <conditionalFormatting sqref="C1:C3"><cfRule type="cellIs" dxfId="0" priority="2" operator="greaterThan">\
        <formula>D1</formula></cfRule></conditionalFormatting>
        """), dxfs: dxfs(red), themeColors: theme)
        let values = ["1,1": "North", "1,2": "South", "3,1": "5", "4,1": "3", "3,2": "1", "4,2": "9", "3,3": "7"]
        let looks = cf.evaluate(keys: ["1,1", "1,2", "3,1", "3,2", "3,3"]) { values[$0] ?? "" }
        XCTAssertNotNil(looks["1,1"])           // case-insensitive text match
        XCTAssertNil(looks["1,2"])
        XCTAssertNotNil(looks["3,1"])           // 5 > D1 (3)
        XCTAssertNil(looks["3,2"])              // 1 > D2 (9)? no
        XCTAssertNotNil(looks["3,3"])           // 7 > D3 (blank = 0)
    }

    func testTextTopAverageDuplicates() {
        let cf = SheetConditionalFormats.parse(sheetXML: sheet("""
        <conditionalFormatting sqref="A1:A6"><cfRule type="containsText" dxfId="0" priority="1" operator="containsText" text="err"/></conditionalFormatting>\
        <conditionalFormatting sqref="B1:B6"><cfRule type="top10" dxfId="0" priority="2" rank="2"/></conditionalFormatting>\
        <conditionalFormatting sqref="C1:C6"><cfRule type="aboveAverage" dxfId="0" priority="3" aboveAverage="0"/></conditionalFormatting>\
        <conditionalFormatting sqref="D1:D6"><cfRule type="duplicateValues" dxfId="0" priority="4"/></conditionalFormatting>
        """), dxfs: dxfs(red), themeColors: theme)
        var values = [String: String]()
        for (r, v) in ["Terror", "fine", "ERRor"].enumerated() { values["1,\(r + 1)"] = v }
        for (r, v) in ["1", "9", "4", "7"].enumerated() { values["2,\(r + 1)"] = v }
        for (r, v) in ["1", "2", "3", "10"].enumerated() { values["3,\(r + 1)"] = v }   // avg 4
        for (r, v) in ["a", "A", "b", "2", "2.0"].enumerated() { values["4,\(r + 1)"] = v }
        let looks = cf.evaluate(keys: Array(values.keys)) { values[$0] ?? "" }
        XCTAssertNotNil(looks["1,1"]); XCTAssertNil(looks["1,2"]); XCTAssertNotNil(looks["1,3"])
        XCTAssertNil(looks["2,1"]); XCTAssertNotNil(looks["2,2"]); XCTAssertNil(looks["2,3"]); XCTAssertNotNil(looks["2,4"])
        XCTAssertNotNil(looks["3,1"]); XCTAssertNotNil(looks["3,3"]); XCTAssertNil(looks["3,4"])
        XCTAssertNotNil(looks["4,1"]); XCTAssertNotNil(looks["4,2"]); XCTAssertNil(looks["4,3"])
        XCTAssertNotNil(looks["4,4"]); XCTAssertNotNil(looks["4,5"])   // 2 == 2.0
    }

    func testColorScaleInterpolatesAndIgnoresText() {
        let cf = SheetConditionalFormats.parse(sheetXML: sheet("""
        <conditionalFormatting sqref="A1:A4"><cfRule type="colorScale" priority="1"><colorScale>\
        <cfvo type="min"/><cfvo type="max"/><color rgb="FF000000"/><color rgb="FFFFFFFF"/>\
        </colorScale></cfRule></conditionalFormatting>
        """), dxfs: [], themeColors: theme)
        let values = ["1,1": "0", "1,2": "50", "1,3": "100", "1,4": "n/a"]
        let looks = cf.evaluate(keys: Array(values.keys)) { values[$0] ?? "" }
        XCTAssertEqual(looks["1,1"]?.fill, "#000000")
        XCTAssertEqual(looks["1,2"]?.fill, "#808080")
        XCTAssertEqual(looks["1,3"]?.fill, "#FFFFFF")
        XCTAssertNil(looks["1,4"])
    }

    func testExtLstRulesAreIgnored() {
        let cf = SheetConditionalFormats.parse(sheetXML: sheet("""
        <conditionalFormatting sqref="A1"><cfRule type="dataBar" priority="1"/></conditionalFormatting>\
        <extLst><ext><x14:conditionalFormattings xmlns:x14="http://schemas.microsoft.com/office/spreadsheetml/2009/9/main">\
        <x14:conditionalFormatting><x14:cfRule type="cellIs" priority="2" operator="greaterThan"/></x14:conditionalFormatting>\
        </x14:conditionalFormattings></ext></extLst>
        """), dxfs: dxfs(red), themeColors: theme)
        XCTAssertEqual(cf.ruleCount, 1)
        XCTAssertTrue(cf.evaluate(keys: ["1,1"]) { _ in "5" }.isEmpty)
    }
}


// ExcelFormula: Excel value model, references, functions; and CF expression rules.
final class ExcelFormulaTests: XCTestCase {

    private func eval(_ f: String, _ cells: [String: String] = [:], col: Int = 1, row: Int = 1,
                      dc: Int = 0, dr: Int = 0) -> ExcelValue {
        var ctx = ExcelFormulaContext(cell: { c, r in ExcelValue.fromCell(cells["\(c),\(r)"] ?? "") })
        ctx.col = col; ctx.row = row; ctx.dc = dc; ctx.dr = dr
        ctx.today = ExcelDate.serial(year: 2026, month: 12, day: 1)
        return ExcelFormula.evaluate(f, ctx)
    }

    func testOperatorsAndPrecedence() {
        XCTAssertEqual(eval("1+2*3^2"), .number(19))
        XCTAssertEqual(eval("-2^2"), .number(4))            // Excel: unary minus binds tighter
        XCTAssertEqual(eval("50%*2"), .number(1))
        XCTAssertEqual(eval("\"a\"&1+1"), .text("a2"))
        XCTAssertEqual(eval("1/0"), .error("#DIV/0!"))
        XCTAssertEqual(eval("\"x\"+1"), .error("#VALUE!"))
    }

    func testComparisonsFollowExcel() {
        XCTAssertEqual(eval("\"abc\"=\"ABC\""), .bool(true))
        XCTAssertEqual(eval("1<\"a\""), .bool(true))           // numbers < text
        XCTAssertEqual(eval("\"z\"<TRUE"), .bool(true))        // text < booleans
        XCTAssertEqual(eval("A1=0", [:]), .bool(true))           // blank = 0
        XCTAssertEqual(eval("A1=\"\"", [:]), .bool(true))      // blank = ""
        XCTAssertEqual(eval("A1=\"1\"", ["1,1": "1"]), .bool(false))
    }

    func testReferencesShiftUnlessAbsolute() {
        let cells = ["1,1": "10", "1,3": "30", "2,1": "5", "2,3": "7"]
        XCTAssertEqual(eval("A1", cells, dr: 2), .number(30))
        XCTAssertEqual(eval("A$1", cells, dr: 2), .number(10))
        XCTAssertEqual(eval("$A1", cells, dc: 1, dr: 2), .number(30))
        XCTAssertEqual(eval("B1", cells, dc: -1), .number(10))
        XCTAssertEqual(eval("SUM(A1:B3)", cells), .number(52))
        XCTAssertEqual(eval("ROW()", col: 4, row: 9), .number(9))
        XCTAssertEqual(eval("COLUMN(C5)"), .number(3))
    }

    func testLogicInformationAndText() {
        XCTAssertEqual(eval("IF(AND(1,TRUE()),\"y\",\"n\")"), .text("y"))
        XCTAssertEqual(eval("OR(FALSE,0)"), .bool(false))
        XCTAssertEqual(eval("NOT(ISBLANK(A1))", ["1,1": "x"]), .bool(true))
        XCTAssertEqual(eval("ISNUMBER(A1)", ["1,1": "x"]), .bool(false))
        XCTAssertEqual(eval("ISEVEN(3+ROW())", row: 1), .bool(true))
        XCTAssertEqual(eval("IFERROR(1/0,\"-\")"), .text("-"))
        XCTAssertEqual(eval("NOT(ISERROR(SEARCH(\"abc\",A1)))", ["1,1": "xxABCxx"]), .bool(true))
        XCTAssertEqual(eval("LEFT(\"  Fee\",3)=\"  F\""), .bool(true))
        XCTAssertEqual(eval("MID(\"abcdef\",2,3)&LEN(\"xy\")"), .text("bcd2"))
        XCTAssertEqual(eval("_xlfn.CONCAT(\"a\",1,TRUE)"), .text("a1TRUE"))
        XCTAssertEqual(eval("#REF!=TRUE"), .error("#REF!"))
        XCTAssertEqual(eval("NOSUCHFUNC(1)"), .error("#NAME?"))
    }

    func testCountIfAndRounding() {
        let cells = ["1,1": "5", "1,2": "12", "1,3": "apple", "1,4": "Apricot", "1,5": "12"]
        XCTAssertEqual(eval("COUNTIF(A1:A5,\">10\")", cells), .number(2))
        XCTAssertEqual(eval("COUNTIF(A1:A5,\"ap*\")", cells), .number(2))
        XCTAssertEqual(eval("COUNTIF(A1:A5,12)", cells), .number(2))
        XCTAssertEqual(eval("ROUND(2.345,2)"), .number(2.35))
        XCTAssertEqual(eval("ROUND(-2.5,0)"), .number(-3))
        XCTAssertEqual(eval("MOD(-3,2)"), .number(1))
    }

    func testDates() {
        XCTAssertEqual(eval("DATE(2026,12,1)"), .number(46357))
        XCTAssertEqual(eval("TODAY()"), .number(46357))
        XCTAssertEqual(eval("MONTH(DATE(2026,12,1))"), .number(12))
        XCTAssertEqual(eval("DAY(EDATE(DATE(2026,1,31),1))"), .number(28))   // clamped to Feb
        XCTAssertEqual(eval("MONTH(EDATE(DATE(2026,12,15),1))"), .number(1))
        XCTAssertEqual(eval("WEEKDAY(DATE(2026,12,1))"), .number(3))           // Tuesday
    }

    func testConditionalFormatExpressionRule() {
        let xml = """
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData/>\
        <conditionalFormatting sqref="A2:B4"><cfRule type="expression" dxfId="0" priority="1">\
        <formula>$B2="North"</formula></cfRule></conditionalFormatting>\
        <conditionalFormatting sqref="D1:D4"><cfRule type="expression" dxfId="0" priority="2">\
        <formula>ISEVEN(ROW())</formula></cfRule></conditionalFormatting></worksheet>
        """
        let p = StylesTableParser()
        p.parse(Data("<styleSheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><dxfs><dxf><fill><patternFill><bgColor rgb=\"FFFFFF00\"/></patternFill></fill></dxf></dxfs></styleSheet>".utf8))
        let cf = SheetConditionalFormats.parse(sheetXML: xml, dxfs: p.dxfs, themeColors: [])
        let cells = ["1,2": "a", "2,2": "North", "1,3": "b", "2,3": "south", "1,4": "c", "2,4": "NORTH",
                     "4,1": "1", "4,2": "2", "4,3": "3", "4,4": "4"]
        let looks = cf.evaluate(keys: Array(cells.keys)) { cells[$0] ?? "" }
        XCTAssertEqual(looks["1,2"]?.fill, "#FFFF00")   // whole row highlighted via $B
        XCTAssertEqual(looks["2,2"]?.fill, "#FFFF00")
        XCTAssertNil(looks["1,3"])
        XCTAssertNotNil(looks["1,4"])                   // case-insensitive "NORTH"
        XCTAssertNil(looks["4,1"])
        XCTAssertNotNil(looks["4,2"])                   // even rows
        XCTAssertNil(looks["4,3"])
        XCTAssertNotNil(looks["4,4"])
    }
}
