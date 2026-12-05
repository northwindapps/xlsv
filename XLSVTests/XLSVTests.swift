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
import Zip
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

    func testStyleEditorUnderlineAndStrikeAppendFont() throws {
        let editor = try XCTUnwrap(StyleTableEditor(stylesXML: sampleStylesXML))
        let idx = editor.styleIndex(baseXf: 0, textColorHex: nil, bgColorHex: nil, fontSize: nil,
                                    underline: true, strike: true)
        XCTAssertTrue(editor.didChange)
        XCTAssertEqual(idx, 2)
        let out = editor.serializedXML()
        XCTAssertTrue(out.contains("<font><strike/><u/><sz val=\"11\"/>"), "Excel child order: strike before u")
        XCTAssertTrue(XMLValidator().validateXML(xmlString: out))

        // Turning both off again lands back on the plain default font/xf.
        let again = try XCTUnwrap(StyleTableEditor(stylesXML: out))
        XCTAssertEqual(again.styleIndex(baseXf: idx, textColorHex: nil, bgColorHex: nil, fontSize: nil,
                                        underline: false, strike: false), 0)
    }

    func testStyleEditorKeepsDoubleUnderlineOnUnrelatedEdit() throws {
        let doubleU = sampleStylesXML.replacingOccurrences(
            of: "<font><b/><sz val=\"11\"/>", with: "<font><b/><u val=\"double\"/><sz val=\"11\"/>")
        let editor = try XCTUnwrap(StyleTableEditor(stylesXML: doubleU))
        _ = editor.styleIndex(baseXf: 1, textColorHex: "#FF0000", bgColorHex: nil, fontSize: nil)
        XCTAssertTrue(editor.serializedXML().contains("<font><b/><u val=\"double\"/><sz val=\"11\"/><color rgb=\"FFFF0000\"/>"),
                      "a colour change must not turn a double underline into a single one")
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

            if case .value(let r)? = stack.popUndo()?.first { XCTAssertEqual(r.location, "2,1") } else { XCTFail("expected a value entry") }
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

    func testUndoStackCoalescesSliderDragIntoOneStyleStep() {
        let stack = CellEditUndoStack()
        func size(_ old: String, _ new: String) -> CellStyleRecord {
            CellStyleRecord(key: "1,1", ref: "A1", attr: .size, oldValue: old, newValue: new)
        }
        let done = expectation(description: "drag")
        stack.recordStyle([size("11", "12")], coalesceKey: "size#1")
        DispatchQueue.main.async {
            stack.recordStyle([size("12", "13")], coalesceKey: "size#1")   // same drag, later turn
            DispatchQueue.main.async {
                stack.recordStyle([size("13", "14")], coalesceKey: "size#1")
                XCTAssertEqual(stack.undoSteps.count, 1, "one drag = one undo step")
                guard case .style(let r)? = stack.undoSteps.first?.first else { return XCTFail() }
                XCTAssertEqual(r.oldValue, "11", "keeps the value from before the drag")
                XCTAssertEqual(r.newValue, "14")
                DispatchQueue.main.async {
                    stack.recordStyle([size("14", "20")], coalesceKey: "size#2")   // next drag
                    XCTAssertEqual(stack.undoSteps.count, 2)
                    done.fulfill()
                }
            }
        }
        wait(for: [done], timeout: 2)
    }

    func testUndoStackKeepsOnlyNewestSnapshotsAndDeletesTheirFiles() throws {
        let stack = CellEditUndoStack()
        let fm = FileManager.default
        func makeSnapshot() -> (XlsxUndoSnapshot, [URL]) {
            let b = XlsxUndoSnapshot.directory.appendingPathComponent(UUID().uuidString + ".xlsx")
            let a = XlsxUndoSnapshot.directory.appendingPathComponent(UUID().uuidString + ".xlsx")
            fm.createFile(atPath: b.path, contents: Data("b".utf8))
            fm.createFile(atPath: a.path, contents: Data("a".utf8))
            return (XlsxUndoSnapshot(before: b, after: a), [b, a])
        }
        var firstFiles: [URL] = []
        for n in 0..<(CellEditUndoStack.maxSnapshots + 1) {
            let (snap, files) = makeSnapshot()
            if n == 0 { firstFiles = files }
            stack.recordSnapshot(snap)
        }
        XCTAssertEqual(stack.undoSteps.count, CellEditUndoStack.maxSnapshots)
        XCTAssertTrue(stack.undoSteps.allSatisfy { $0.count == 1 && $0[0].isSnapshot }, "each snapshot is its own step")
        XCTAssertFalse(fm.fileExists(atPath: firstFiles[0].path), "dropped snapshot's files are deleted")
        XCTAssertFalse(fm.fileExists(atPath: firstFiles[1].path))

        // Undo then a new edit: the redo step (and its files) goes away.
        guard case .snapshot(let undone)? = stack.popUndo()?.first else { return XCTFail() }
        let undoneFiles = [undone.before, undone.after]
        stack.record(CellEditRecord(location: "1,1", oldValue: "", newValue: "x", timestamp: Date()))
        XCTAssertFalse(stack.canRedo)
        _ = undone   // last strong ref is this local
        XCTAssertTrue(fm.fileExists(atPath: undoneFiles[0].path), "still referenced here")
    }

    func testStyleEditorNoneFillRemovesFill() throws {
        let editor = try XCTUnwrap(StyleTableEditor(stylesXML: sampleStylesXML))
        let red = editor.styleIndex(baseXf: 0, textColorHex: nil, bgColorHex: "#FF0000", fontSize: nil)
        XCTAssertEqual(red, 2)
        // Undo of that first fill: back to the original unfilled xf.
        XCTAssertEqual(editor.styleIndex(baseXf: red, textColorHex: nil, bgColorHex: "none", fontSize: nil), 0)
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

    func testExpressionAndExtLstRulesAreIgnored() {
        let cf = SheetConditionalFormats.parse(sheetXML: sheet("""
        <conditionalFormatting sqref="A1"><cfRule type="expression" dxfId="0" priority="1"><formula>$A1&gt;0</formula></cfRule></conditionalFormatting>\
        <extLst><ext><x14:conditionalFormattings xmlns:x14="http://schemas.microsoft.com/office/spreadsheetml/2009/9/main">\
        <x14:conditionalFormatting><x14:cfRule type="cellIs" priority="2" operator="greaterThan"/></x14:conditionalFormatting>\
        </x14:conditionalFormattings></ext></extLst>
        """), dxfs: dxfs(red), themeColors: theme)
        XCTAssertEqual(cf.ruleCount, 1)
        XCTAssertTrue(cf.evaluate(keys: ["1,1"]) { _ in "5" }.isEmpty)
    }
}

final class LayoutScrollTests: XCTestCase {

    // MARK: - CustomCollectionViewLayout scroll cost

    // Drives the real layout the way UIKit does while scrolling (bounds change
    // -> prepare() -> layoutAttributesForElements(in: visible rect)) on an
    // iPad-sized viewport over the default 1001x201 grid, and reports the
    // per-frame cost. Prints rather than asserts a time so it never flakes.
    private func makeScrollLayout() -> (CustomCollectionViewLayout, UICollectionView) {
        let layout = CustomCollectionViewLayout()
        let cv = UICollectionView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768), collectionViewLayout: layout)
        let appd = UIApplication.shared.delegate as! AppDelegate
        appd.collectionViewCellSizeChanged = 1
        layout.prepare()
        _ = cv
        return (layout, cv)
    }

    func testLayoutScrollFrameCost() {
        let (layout, cv) = makeScrollLayout()
        let frames = 240
        var returned = 0
        let start = CFAbsoluteTimeGetCurrent()
        for f in 0..<frames {
            cv.contentOffset = CGPoint(x: CGFloat(f) * 7, y: CGFloat(f) * 40)
            layout.prepare()
            returned = layout.layoutAttributesForElements(in: cv.bounds)?.count ?? 0
        }
        let perFrameMs = (CFAbsoluteTimeGetCurrent() - start) * 1000 / Double(frames)
        print(String(format: "PERF layout scroll frame: %.3f ms/frame, %d attrs/frame", perFrameMs, returned))
        XCTAssertGreaterThan(returned, 0)
    }

    func testLayoutKeepsTallMergeWhoseAnchorScrolledOff() {
        let appd = UIApplication.shared.delegate as! AppDelegate
        let savedStart = appd.diff_start_index, savedEnd = appd.diff_end_index
        defer { appd.diff_start_index = savedStart; appd.diff_end_index = savedEnd }
        // B2:B300 -- far taller than the viewport + the 5-row pad.
        appd.diff_start_index = ["B2"]
        appd.diff_end_index = ["B300"]
        let (layout, cv) = makeScrollLayout()
        cv.contentOffset = CGPoint(x: 0, y: 3000)
        layout.prepare()
        let attrs = layout.layoutAttributesForElements(in: cv.bounds) ?? []
        let anchor = attrs.first { $0.indexPath == IndexPath(item: 2, section: 2) }
        XCTAssertNotNil(anchor, "merge anchor must be returned while its body is on screen")
        XCTAssertEqual(anchor?.zIndex, 2)
        XCTAssertEqual(attrs.filter { $0.indexPath == IndexPath(item: 2, section: 2) }.count, 1)
    }

    func testLayoutHeadersKeepZIndexAfterReset() {
        let (layout, cv) = makeScrollLayout()
        layout.resetCellAttrsDictionaryItemZindex()
        cv.contentOffset = CGPoint(x: 0, y: 400)
        layout.prepare()
        let attrs = layout.layoutAttributesForElements(in: cv.bounds) ?? []
        let interior = attrs.filter { $0.indexPath.section > 0 && $0.indexPath.item > 0 }
        let headers = attrs.filter { $0.indexPath.section == 0 || $0.indexPath.item == 0 }
        XCTAssertFalse(interior.isEmpty)
        XCTAssertFalse(headers.isEmpty)
        XCTAssertGreaterThan(headers.map(\.zIndex).min()!, interior.map(\.zIndex).max()!)
    }
}

// Opens xlsx files through the real ViewController path (viewDidLoad ->
// loadExcelSheet) and reports wall time for the load and the first rendered
// layout pass. loadExcelSheet's own PERF stage lines print alongside.
// Files come from the TEST_RUNNER_XLSV_LOAD_BENCH_DIR environment variable
// (xcodebuild strips the TEST_RUNNER_ prefix); skipped when it's unset.
final class LoadPipelineBenchTests: XCTestCase {

    // Byte scanner vs XMLParser on the same sheet XML (both paths of
    // FastWorksheetParser). Run in a Release build for meaningful numbers.
    func testWorksheetParserSpeed() throws {
        guard let dir = ProcessInfo.processInfo.environment["XLSV_LOAD_BENCH_DIR"] else {
            throw XCTSkip("XLSV_LOAD_BENCH_DIR not set")
        }
        for name in try FileManager.default.contentsOfDirectory(atPath: dir).filter({ $0.hasSuffix(".xlsx") }).sorted() {
            guard let archive = Archive(url: URL(fileURLWithPath: dir).appendingPathComponent(name), accessMode: .read),
                  let entry = archive.first(where: { $0.path.hasPrefix("xl/worksheets/") && $0.path.hasSuffix(".xml") }) else { continue }
            var data = Data()
            _ = try archive.extract(entry, skipCRC32: true) { data.append($0) }
            let t0 = CFAbsoluteTimeGetCurrent()
            let scanned = FastWorksheetParser().parse(data: data)
            let t1 = CFAbsoluteTimeGetCurrent()
            let reference = FastWorksheetParser()
            reference.useByteScanner = false
            let parsed = reference.parse(data: data)
            let t2 = CFAbsoluteTimeGetCurrent()
            print(String(format: "PERF PARSER %@: byteScanner=%.3fs XMLParser=%.3fs cells=%d/%d",
                         name, t1 - t0, t2 - t1, scanned?.cells.count ?? -1, parsed?.cells.count ?? -1))
            XCTAssertEqual(scanned?.cells.count, parsed?.cells.count)
        }
    }

    func testLoadPipelineStageTimes() throws {
        guard let dir = ProcessInfo.processInfo.environment["XLSV_LOAD_BENCH_DIR"] else {
            throw XCTSkip("XLSV_LOAD_BENCH_DIR not set")
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: dir).filter { $0.hasSuffix(".xlsx") }.sorted()
        XCTAssertFalse(files.isEmpty)
        let appd = UIApplication.shared.delegate as! AppDelegate
        let storyboard = UIStoryboard(name: "Main", bundle: Bundle(for: ViewController.self))
        for name in files {
            let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
            try? FileManager.default.removeItem(at: tmp)
            try FileManager.default.copyItem(at: URL(fileURLWithPath: dir).appendingPathComponent(name), to: tmp)

            print("PERF BENCH ---- \(name)")
            appd.wsSheetIndex = 1
            appd.imported_xlsx_file_path_ss = tmp.path
            let vc = storyboard.instantiateViewController(withIdentifier: "StartLine") as! ViewController
            let t0 = CFAbsoluteTimeGetCurrent()
            vc.loadViewIfNeeded()
            let t1 = CFAbsoluteTimeGetCurrent()
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
            window.rootViewController = vc
            window.makeKeyAndVisible()
            vc.view.layoutIfNeeded()
            vc.myCollectionView.layoutIfNeeded()
            let t2 = CFAbsoluteTimeGetCurrent()
            print(String(format: "PERF BENCH %@: load(viewDidLoad)=%.3fs firstLayout=%.3fs total=%.3fs cells=%d visibleCells=%d",
                         name, t1 - t0, t2 - t1, t2 - t0, vc.content.count, vc.myCollectionView.visibleCells.count))
            window.isHidden = true
            window.rootViewController = nil
        }
    }
}

// Locks calculatormode_update_main's results while its ref lookups are
// optimized: neighbouring refs (A1 vs A11), formula-on-formula chains, a SUM
// range and a text operand must come out exactly as before.
final class RecalcResultTests: XCTestCase {

    private func recalc(_ cells: [(String, String)], in vc: ViewController) -> [String: String] {
        vc.content = cells.map { $0.1 }
        vc.locationInExcel = cells.map { $0.0 }
        vc.location = cells.map { ref in
            let letters = ref.0.filter { $0.isLetter }, digits = ref.0.filter { $0.isNumber }
            let col = letters.unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 }
            return "\(col),\(digits)"
        }
        vc.calculatormode_update_main()
        return Dictionary(uniqueKeysWithValues: zip(vc.f_location_alphabet, vc.f_calculated))
    }

    func testRecalcResultsSpreadsheetMode() {
        let storyboard = UIStoryboard(name: "Main", bundle: Bundle(for: ViewController.self))
        let vc = storyboard.instantiateViewController(withIdentifier: "StartLine") as! ViewController
        let r = recalc([
            ("A1", "2"), ("A11", "5"), ("A111", "7"), ("B1", "Tokyo"),
            ("C1", "=A1+A11*A111"),
            ("C2", "=C1*2"),
            ("C3", "=C2-A1"),
            ("C4", "=SUM(A1:A11)"),
            ("C5", "=A11/A1"),
            ("C6", "=B1+1"),
        ], in: vc)
        print("RECALC RESULTS", r.sorted { $0.key < $1.key })
        XCTAssertEqual(r["C1"], "37.0")
        XCTAssertEqual(r["C2"], "74.0")
        XCTAssertEqual(r["C3"], "72.0")
        XCTAssertEqual(r["C5"], "2.5")
        XCTAssertEqual(r["C4"], "7")
        XCTAssertEqual(r["C6"], "error")
    }
}

// readExcel2's fast paths must give the same answers as the code they bypass.
final class ReadExcelFastPathTests: XCTestCase {

    func testLocationKeyMatchesOldSplit() {
        let columnCount = 703 // indices 0...702, i.e. through ZZ
        for ref in ["A1", "B12", "Z9", "AA100", "ZZ65536", "C007"] {
            let letters = ref.components(separatedBy: CharacterSet.decimalDigits).joined()
            let col = ExcelHelper().columnToNumber(letters)!
            let old = String(col) + "," + ref.filter("0123456789.".contains)
            XCTAssertEqual(ExcelHelper.locationKey(fromCellRef: ref, columnCount: columnCount), old, ref)
            XCTAssertEqual(ExcelHelper.rowNumber(fromCellRef: ref), Int(ref.filter("0123456789.".contains)), ref)
        }
        for odd in ["", "12", "a1", "$A$1", "A", "A1B", "AAA1"] { // AAA = 703, out of range
            XCTAssertNil(ExcelHelper.locationKey(fromCellRef: odd, columnCount: columnCount), odd)
        }
        XCTAssertNil(ExcelHelper.rowNumber(fromCellRef: "A1.5"))
    }

    private func fullScan(_ xml: String, pattern: String, groups: [Int]) -> [[String]] {
        let regex = try! NSRegularExpression(pattern: pattern)
        let ns = xml as NSString
        return regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)).map { m in
            groups.map { ns.substring(with: m.range(at: $0)) }
        }
    }

    private func windowedScan(_ xml: String, pattern: String, groups: [Int], anchor: String, end: String) -> [[String]] {
        ExcelHelper.candidateWindows(in: xml, anchor: anchor, windowEnd: end)!.flatMap { fullScan($0, pattern: pattern, groups: groups) }
    }

    func testCandidateWindowsFindSameMatchesAsFullScan() {
        let xml = """
        <worksheet><sheetData>\
        <row r="1" spans="1:3"><c r="A1"><v>1</v></c><c r="B1" s="2"><f>A1*2</f><v>2</v></c>\
        <c r="C1" t="str"><f t="shared" ref="C1:C3" si="0">A1&amp;"x"</f><v>1x</v></c></row>\
        <row r="2" ht="30" customHeight="1"><c r="A2"><v>5</v></c><c r="C2"><f t="shared" si="0"/><v>5x</v></c></row>\
        <row r="3"><c r="A3" t="s"><v>0</v></c><c r="C3"><f t="shared" si="0"/></c></row>\
        <row r="12" customHeight="1" ht="12.75"><c r="F12"><f>SUM(A1:A3)</f><v>6</v></c></row>\
        </sheetData></worksheet>
        """
        let fPattern = "<c\\b[^>]*\\br=\"([A-Z]+\\d+)\"[^>]*>(<f\\b(?:[^>]*/>|[^>]*>.*?</f>))"
        let full = fullScan(xml, pattern: fPattern, groups: [1, 2])
        XCTAssertEqual(full.count, 5)
        XCTAssertEqual(windowedScan(xml, pattern: fPattern, groups: [1, 2], anchor: "><f", end: "</c>"), full)

        let rowPattern = "<row\\b[^>]*\\bcustomHeight=\"1\"[^>]*>"
        let fullRows = fullScan(xml, pattern: rowPattern, groups: [0])
        XCTAssertEqual(fullRows.count, 2)
        XCTAssertEqual(windowedScan(xml, pattern: rowPattern, groups: [0], anchor: "customHeight=\"1\"", end: ">"), fullRows)

        XCTAssertEqual(ExcelHelper.candidateWindows(in: "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>", anchor: "><f", windowEnd: "</c>")!, [])
    }
}

// FastWorksheetByteScanner must produce exactly what the XMLParser path does.
final class WorksheetByteScannerTests: XCTestCase {

    private func describe(_ ws: FastWorksheet?) -> String {
        guard let ws = ws else { return "nil" }
        var lines = ["rows=\(ws.rowCount) height=\(ws.formatProperties?.defaultRowHeight ?? "nil")",
                     "merges=\(ws.mergeCells?.items.map { $0.reference } ?? [])"]
        for c in ws.cells {
            lines.append("\(c.reference.column.value)\(c.reference.row)|\(c.type ?? "-")|\(c.styleIndex.map(String.init) ?? "-")|\(c.value ?? "<nil>")|\(c.formulaValue ?? "<nil>")|\(c.inlineText ?? "<nil>")")
        }
        return lines.joined(separator: "\n")
    }

    private func bothPaths(_ data: Data) -> (scanner: String, xmlParser: String, scannerBailed: Bool) {
        let scanned = FastWorksheetByteScanner.scan(data, progressInterval: Int.max, startTime: 0)
        let viaScanner = FastWorksheetParser().parse(data: data)
        let reference = FastWorksheetParser()
        reference.useByteScanner = false
        return (describe(viaScanner), describe(reference.parse(data: data)), scanned == nil)
    }

    func testEdgeCasesMatchXMLParser() {
        let cases: [String] = [
            // entities, shared formulas, inline strings with phonetic runs, merges
            """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetFormatPr defaultRowHeight="15"/>
            <sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" s="3"><f>A1&amp;"&lt;x&gt;"</f><v>1 &#x41;&#66;</v></c>
            <c r="C1" t="inlineStr"><is><t>漢字</t><rPh sb="0" eb="1"><t>かんじ</t></rPh><t xml:space="preserve"> tail </t></is></c></row>
            <row r="3" spans="1:2"><c r="A3"><f t="shared" ref="A3:A4" si="0">B1*2</f><v>2</v></c><c r="B3"/></row>
            <row r="4"><c r="A4"><f t="shared" si="0"/><v>4</v></c><c r="B4"><v/></c><c r="C4"><f/></c></row></sheetData>
            <mergeCells count="1"><mergeCell ref="A1:B1"/></mergeCells></worksheet>
            """,
            // prefixed tags, implicit refs, missing row r, single quotes, odd spacing, comments, CRLF
            "<?xml version='1.0'?>\r\n<x:worksheet xmlns:x='urn:x'>\r\n<!-- comment <c> -->\r\n<x:sheetData>\r\n<x:row><x:c><x:v>1</x:v></x:c><x:c t = 'str' ><x:v>a\r\nb</x:v></x:c></x:row>\r\n<x:row r='5'><x:c r='a5'><x:v>  7 </x:v></x:c><x:c><x:v>8</x:v></x:c></x:row>\r\n</x:sheetData></x:worksheet>",
            // CDATA, empty inline string, cell outside sheetData-like spots, tab/newline in attribute
            "<worksheet><sheetData><row r=\"2\"><c r=\"D2\" t=\"inlineStr\"><is/></c><c r=\"E2\" t=\"str\"><v><![CDATA[<raw & text>]]></v></c><c r=\"F2\" s=\"x\"><v>9</v></c></row></sheetData><mergeCells><mergeCell ref=\"D2:\tE2\"/></mergeCells></worksheet>",
            // rows but no cells (emptyCellsGuard)
            "<worksheet><sheetData><row r=\"1\"/><row r=\"2\"></row></sheetData></worksheet>",
            // DOCTYPE -> scanner must bail
            "<?xml version=\"1.0\"?><!DOCTYPE worksheet [<!ENTITY e \"x\">]><worksheet><sheetData><row r=\"1\"><c r=\"A1\" t=\"str\"><v>&e;</v></c></row></sheetData></worksheet>",
            // malformed -> both nil
            "<worksheet><sheetData><row r=\"1\"><c r=\"A1\"><v>1</c></row></sheetData></worksheet>",
        ]
        for (i, xml) in cases.enumerated() {
            let r = bothPaths(Data(xml.utf8))
            XCTAssertEqual(r.scanner, r.xmlParser, "case \(i)")
        }
        XCTAssertTrue(bothPaths(Data(cases[4].utf8)).scannerBailed, "DOCTYPE must fall back")
        XCTAssertFalse(bothPaths(Data(cases[0].utf8)).scannerBailed)
        XCTAssertFalse(bothPaths(Data(cases[1].utf8)).scannerBailed)
    }

    // Every worksheet of every xlsx under TEST_RUNNER_XLSV_PARSER_CORPUS_DIR.
    func testCorpusMatchesXMLParser() throws {
        guard let dir = ProcessInfo.processInfo.environment["XLSV_PARSER_CORPUS_DIR"] else {
            throw XCTSkip("XLSV_PARSER_CORPUS_DIR not set")
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: dir).filter { $0.lowercased().hasSuffix(".xlsx") }.sorted()
        var sheets = 0, bailed = 0, mismatches: [String] = []
        for name in files {
            guard let archive = Archive(url: URL(fileURLWithPath: dir).appendingPathComponent(name), accessMode: .read) else { continue }
            for entry in archive where entry.path.hasPrefix("xl/worksheets/") && entry.path.hasSuffix(".xml") {
                var data = Data()
                guard (try? archive.extract(entry, skipCRC32: true) { data.append($0) }) != nil, !data.isEmpty else { continue }
                sheets += 1
                let r = bothPaths(data)
                if r.scannerBailed { bailed += 1 }
                if r.scanner != r.xmlParser { mismatches.append("\(name):\(entry.path)") }
            }
        }
        print("SCANNER CORPUS files=\(files.count) sheets=\(sheets) bailed=\(bailed) mismatches=\(mismatches.count) \(mismatches.prefix(20))")
        XCTAssertGreaterThan(sheets, 0)
        XCTAssertEqual(mismatches, [])
    }
}

// readJsonFile's in-memory hand-off must be indistinguishable from reading
// the file, and must step aside when the file changed in between.
final class JsonHandOffTests: XCTestCase {
    private let title = "handoff_test_sheet.xml"

    override func tearDown() {
        ReadWriteJSON().deleteJsonFile(title: title)
    }

    private func sampleDict(_ marker: String) -> [String: Any] {
        ["filename": title, "date": "12-02-2026 00:00",
         "content": ["1", "Tokyo", "=A1+1", marker, "日本語", "a\"b\\c\n"],
         "location": ["1,1", "2,1", "3,1", "1,2", "2,2", "3,2"],
         "fontsize": ["11", "11", "11", "11", "11", "11"],
         "fontcolor": ["black", "black", "black", "black", "black", "black"],
         "bgcolor": ["white", "white", "white", "white", "white", "white"],
         "styleId": ["", "3", "", "", "1", ""],
         "formulaXml": ["", "", "<f>A1+1</f>", "", "", ""],
         "rowsize": 12, "columnsize": 202,
         "customcellWidth": [75.5], "customcellHeight": [30.0, 45.25],
         "ccwLocation": [3], "cchLocation": [2, 7],
         "formulaResult": [String](), "inputOrder": [String]()]
    }

    private var jsonPath: String {
        ReadWriteJSON().getDocumentsDirectory().appendingPathComponent(title).path
    }

    func testHandOffDeliversDataWithoutWritingAFile() {
        ReadWriteJSON().handOffWithoutSaving(source: sampleDict("x"), title: title)
        XCTAssertFalse(FileManager.default.fileExists(atPath: jsonPath), "xlsx sheets get no JSON file")
        let r = ReadWriteJSON()
        XCTAssertTrue(r.readJsonFile(title: title))
        XCTAssertEqual(r.content, ["1", "Tokyo", "=A1+1", "x", "日本語", "a\"b\\c\n"])
        XCTAssertEqual(r.styleId, ["", "3", "", "", "1", ""])
        XCTAssertEqual(r.rowsize, 12)
        XCTAssertEqual(r.cchLocation, [2, 7])
        XCTAssertFalse(ReadWriteJSON().readJsonFile(title: title), "used once, and there is no file behind it")
    }

    func testHandOffRemovesStaleFileFromOlderVersion() {
        ReadWriteJSON().saveJsonFile(source: sampleDict("stale"), title: title)
        XCTAssertTrue(FileManager.default.fileExists(atPath: jsonPath))
        ReadWriteJSON().handOffWithoutSaving(source: sampleDict("fresh"), title: title)
        XCTAssertFalse(FileManager.default.fileExists(atPath: jsonPath))
        let r = ReadWriteJSON()
        XCTAssertTrue(r.readJsonFile(title: title))
        XCTAssertEqual(r.content[3], "fresh")
    }

    func testRealSaveSupersedesHandOff() {
        ReadWriteJSON().handOffWithoutSaving(source: sampleDict("handed"), title: title)
        ReadWriteJSON().saveJsonFile(source: sampleDict("saved"), title: title)
        let r = ReadWriteJSON()
        XCTAssertTrue(r.readJsonFile(title: title))
        XCTAssertEqual(r.content[3], "saved")
    }
}

// Imports no longer call Service.testSandBox; the only unzip on that path is
// loadExcelSheet's testReadXMLSandBox on the mode's working file (inside
// importedExcel/). It clears "<folder of fp>/importedExcel", so it must leave
// the other mode's working file alone and unzip into the nested folder.
final class ImportSandBoxTests: XCTestCase {
    func testLoadUnzipOnWorkingFileKeepsOtherModesFile() throws {
        guard let src = ProcessInfo.processInfo.environment["XLSV_LOAD_BENCH_DIR"].flatMap({ dir in
            (try? FileManager.default.contentsOfDirectory(atPath: dir))?.first { $0.hasSuffix(".xlsx") }.map { dir + "/" + $0 }
        }) else { throw XCTSkip("XLSV_LOAD_BENCH_DIR not set") }

        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("sandbox-\(UUID().uuidString)")
        let working = root.appendingPathComponent("importedExcel")
        try FileManager.default.createDirectory(at: working, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let spreadsheetFile = working.appendingPathComponent("initialXLSX.xlsx")
        let formFillFile = working.appendingPathComponent("initialXLSX_ff.xlsx")
        try FileManager.default.copyItem(atPath: src, toPath: spreadsheetFile.path)
        try FileManager.default.copyItem(atPath: src, toPath: formFillFile.path)

        _ = Service(imp_sheetNumber: 0, imp_stringContents: [], imp_locations: [], imp_idx: [], imp_fileName: "", imp_formula: []).testReadXMLSandBox(fp: formFillFile.path)

        XCTAssertTrue(FileManager.default.fileExists(atPath: spreadsheetFile.path), "other mode's working file must survive")
        XCTAssertTrue(FileManager.default.fileExists(atPath: formFillFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: working.appendingPathComponent("importedExcel/xl/styles.xml").path),
                      "unzips into the nested folder the loader reads")
    }
}

final class ConditionalFormatScanTests: XCTestCase {
    func testByteSearchMatchesContains() {
        let samples = [
            "", "<worksheet/>", "<conditionalFormatting sqref=\"A1\"/>",
            "<x:conditionalFormatting>", "conditionalformatting", "日本語<conditionalFormatting>",
            String(repeating: "<c r=\"A1\"><v>1</v></c>", count: 10_000) + "<conditionalFormatting/>",
        ]
        for s in samples {
            XCTAssertEqual(SheetConditionalFormats.mentionsConditionalFormatting(s), s.contains("conditionalFormatting"), s.prefix(40).description)
        }
    }
}

// MARK: - Find (SheetFind)

final class SheetFindTests: XCTestCase {
    func testMatchesDisplayedTextRowMajorAndSkipsHeaders() {
        let location = ["2,3", "1,1", "0,5", "3,0", "1,3", "2,1"]
        let content  = ["Tanaka", "tanaka-san", "Tanaka", "Tanaka", "=A1", "x"]
        let found = SheetFind.matches(query: "TANAKA", content: content, location: location,
                                      fLocation: ["1,3"], fCalculated: ["Mr Tanaka"], visibleRows: nil)
        // header row/col skipped; formula matched by its calculated value; row-major order
        XCTAssertEqual(found, [.init(col: 1, row: 1), .init(col: 1, row: 3), .init(col: 2, row: 3)])
    }

    func testFormulaTextItselfIsNotMatched() {
        let found = SheetFind.matches(query: "A1", content: ["=A1+1"], location: ["1,1"],
                                      fLocation: ["1,1"], fCalculated: ["5"], visibleRows: nil)
        XCTAssertTrue(found.isEmpty)
    }

    func testWidthInsensitiveAndHiddenRowsAndEmptyQuery() {
        let location = ["1,1", "1,2"]
        let content = ["ＡＢＣ１２３", "abc123"]
        XCTAssertEqual(SheetFind.matches(query: "abc1", content: content, location: location,
                                         fLocation: [], fCalculated: [], visibleRows: nil).count, 2)
        XCTAssertEqual(SheetFind.matches(query: "abc1", content: content, location: location,
                                         fLocation: [], fCalculated: [], visibleRows: [2]),
                       [.init(col: 1, row: 2)])
        XCTAssertTrue(SheetFind.matches(query: "", content: content, location: location,
                                        fLocation: [], fCalculated: [], visibleRows: nil).isEmpty)
    }

    func testDuplicateLocationUsesFirstEntry() {
        let found = SheetFind.matches(query: "new", content: ["old", "new"], location: ["1,1", "1,1"],
                                      fLocation: [], fCalculated: [], visibleRows: nil)
        XCTAssertTrue(found.isEmpty)
    }
}

// MARK: - Sheet rewrite: <sheetData> slice

final class SheetDataRangeTests: XCTestCase {
    private func slice(_ xml: String) -> String? {
        Service.sheetDataRange(in: xml).map { String(xml[$0]) }
    }

    func testSingleLine() {
        XCTAssertEqual(slice("<worksheet><sheetData><row r=\"1\"/></sheetData><mergeCells/></worksheet>"),
                       "<sheetData><row r=\"1\"/></sheetData>")
    }

    func testLineBreaksInsideSheetData() {
        // The old regex ("." stops at newlines) failed here, so paste was lost.
        let xml = "<worksheet>\n<sheetData>\n  <row r=\"1\">\n    <c r=\"A1\"><v>1</v></c>\n  </row>\n</sheetData>\n</worksheet>"
        XCTAssertEqual(slice(xml), "<sheetData>\n  <row r=\"1\">\n    <c r=\"A1\"><v>1</v></c>\n  </row>\n</sheetData>")
    }

    func testSelfClosingAndAttributes() {
        XCTAssertEqual(slice("<worksheet><sheetData/></worksheet>"), "<sheetData/>")
        XCTAssertEqual(slice("<worksheet><sheetData x=\"1\"></sheetData></worksheet>"), "<sheetData x=\"1\"></sheetData>")
    }

    func testMissingOrLookalike() {
        XCTAssertNil(slice("<worksheet></worksheet>"))
        XCTAssertNil(slice("<worksheet><sheetDataExt/></worksheet>"))
        XCTAssertNil(slice("<worksheet><sheetData>unterminated"))
    }
}

// MARK: - Add / duplicate sheet on non-Excel workbooks

final class AddSheetTests: XCTestCase {
    private let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

    func testNextRelationshipId() {
        // .NET Open XML SDK style ids: the old max(rIdN)! crashed here.
        XCTAssertEqual(Service.nextRelationshipId(relsXML: #"<Relationships><Relationship Id="R30efda98d0b449c4"/></Relationships>"#), "rId1")
        XCTAssertEqual(Service.nextRelationshipId(relsXML: #"<Relationships><Relationship Id="rId1"/><Relationship Id="rId3"/></Relationships>"#), "rId4")
    }

    func testWorkbookAddingSheetKeepsPrefixAndEscapes() throws {
        let prefixed = #"<x:workbook xmlns:x="\#(main)"><x:sheets><x:sheet name="Sheet 1" sheetId="1" r:id="R1" xmlns:r="\#(rel)" /></x:sheets></x:workbook>"#
        let out = try XCTUnwrap(Service.workbookAddingSheet(prefixed, name: "A&B \"c\"", sheetId: 2, relId: "rId1"))
        XCTAssertTrue(out.contains(#"<x:sheet name="A&amp;B &quot;c&quot;" sheetId="2" r:id="rId1" xmlns:r="\#(rel)"/></x:sheets>"#))
        let plain = #"<workbook xmlns="\#(main)" xmlns:r="\#(rel)"><sheets><sheet name="S" sheetId="1" r:id="rId1"/></sheets></workbook>"#
        XCTAssertTrue(try XCTUnwrap(Service.workbookAddingSheet(plain, name: "T", sheetId: 2, relId: "rId2")).contains(#"<sheet name="T" sheetId="2" r:id="rId2""#))
        XCTAssertNil(Service.workbookAddingSheet("<workbook/>", name: "T", sheetId: 2, relId: "rId2"))
    }

    func testContentTypesOverrideAddedOnce() {
        let ct = #"<Types><Default Extension="xml" ContentType="x"/></Types>"#
        let once = Service.contentTypesAddingWorksheet(ct, partName: "/xl/worksheets/sheet2.xml")
        XCTAssertTrue(once.contains(#"<Override PartName="/xl/worksheets/sheet2.xml""#))
        XCTAssertEqual(Service.contentTypesAddingWorksheet(once, partName: "/xl/worksheets/sheet2.xml"), once)
    }

    func testPrefixedSheetData() {
        let xml = #"<x:worksheet xmlns:x="\#(main)"><x:cols/><x:sheetData><x:row r="1"/></x:sheetData></x:worksheet>"#
        let found = Service.sheetDataElement(in: xml)
        XCTAssertEqual(found?.prefix, "x:")
        XCTAssertEqual(found.map { String(xml[$0.range]) }, #"<x:sheetData><x:row r="1"/></x:sheetData>"#)
        // Rewriters emit unprefixed tags, so they must not take a prefixed sheet.
        XCTAssertNil(Service.sheetDataRange(in: xml))
    }

    func testNewWorksheetDeclaresCopiedPrefix() throws {
        let doc = Service.newWorksheetXML(copySheetData: #"<x:sheetData><x:row r="1"><x:c r="A1"><x:v>1</x:v></x:c></x:row></x:sheetData>"#)
        try assertWellFormedWithNamespaces(doc)
        try assertWellFormedWithNamespaces(Service.newWorksheetXML(copySheetData: ""))
    }

    // Same shape as an Open XML SDK file: random relationship ids, "x:" prefix,
    // absolute targets, workbook-typed "xml" Default. Adding a sheet crashed.
    func testAddSheetToOpenXmlSdkStyleWorkbook() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("book.xlsx")
        let parts: [String: String] = [
            "[Content_Types].xml": #"<?xml version="1.0" encoding="utf-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml" /><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml" /><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml" /></Types>"#,
            "_rels/.rels": #"<?xml version="1.0" encoding="utf-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Type="\#(rel)/officeDocument" Target="/xl/workbook.xml" Id="R980a82ed70114612" /></Relationships>"#,
            "xl/_rels/workbook.xml.rels": #"<?xml version="1.0" encoding="utf-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Type="\#(rel)/worksheet" Target="/xl/worksheets/sheet1.xml" Id="R30efda98d0b449c4" /></Relationships>"#,
            "xl/workbook.xml": #"<?xml version="1.0" encoding="utf-8"?><x:workbook xmlns:x="\#(main)"><x:sheets><x:sheet name="Sheet 1" sheetId="1" r:id="R30efda98d0b449c4" xmlns:r="\#(rel)" /></x:sheets></x:workbook>"#,
            "xl/worksheets/sheet1.xml": #"<?xml version="1.0" encoding="utf-8"?><x:worksheet xmlns:x="\#(main)"><x:sheetData><x:row r="1"><x:c r="A1" t="inlineStr"><x:is><x:t>hi</x:t></x:is></x:c></x:row></x:sheetData></x:worksheet>"#,
        ]
        let archive = try XCTUnwrap(Archive(url: url, accessMode: .create))
        for (path, text) in parts {
            let data = Data(text.utf8)
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { pos, size in
                data.subdata(in: Int(pos)..<Int(pos) + size)
            }
        }

        let appd = UIApplication.shared.delegate as! AppDelegate
        let savedIndex = appd.wsSheetIndex
        defer { appd.wsSheetIndex = savedIndex }
        appd.wsSheetIndex = 1
        let service = Service(imp_sheetNumber: 0, imp_stringContents: [], imp_locations: [], imp_idx: [], imp_fileName: "", imp_formula: [])
        let copied = try XCTUnwrap(service.testGetSheetDataBox(fp: url.path))
        XCTAssertTrue(copied.hasPrefix("<x:sheetData>"))
        _ = service.testAddSheetBox(fp: url.path, filename: "Copy", copySheetData: copied)

        let out = try XCTUnwrap(Archive(url: url, accessMode: .read))
        func read(_ path: String) throws -> String {
            let entry = try XCTUnwrap(out[path], "missing \(path)")
            var data = Data()
            _ = try out.extract(entry) { data.append($0) }
            return String(decoding: data, as: UTF8.self)
        }
        let workbook = try read("xl/workbook.xml")
        let rels = try read("xl/_rels/workbook.xml.rels")
        let types = try read("[Content_Types].xml")
        let sheet2 = try read("xl/worksheets/sheet2.xml")
        XCTAssertTrue(workbook.contains(#"<x:sheet name="Copy" sheetId="2" r:id="rId1""#))
        XCTAssertTrue(rels.contains(#"Id="rId1""#) && rels.contains("worksheets/sheet2.xml"))
        XCTAssertTrue(types.contains(#"PartName="/xl/worksheets/sheet2.xml""#))
        XCTAssertTrue(sheet2.contains("<x:t>hi</x:t>"))
        for doc in [workbook, rels, types, sheet2] { try assertWellFormedWithNamespaces(doc) }
    }

    private func assertWellFormedWithNamespaces(_ xml: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let parser = XMLParser(data: Data(xml.utf8))
        parser.shouldProcessNamespaces = true
        XCTAssertTrue(parser.parse(), "not well-formed: \(parser.parserError.map { "\($0)" } ?? "")\n\(xml.prefix(300))", file: file, line: line)
    }
}

// MARK: - Whole-sheet duplication (SheetDuplicator)

final class SheetDuplicatorTests: XCTestCase {
    private let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private let relNS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

    private func sheetWithParts(extraRels: String = "", extraSheetXML: String = "") -> [String: String] {
        [
            "xl/worksheets/sheet1.xml": #"<worksheet xmlns="\#(main)" xmlns:r="\#(relNS)"><sheetViews><sheetView tabSelected="1" workbookViewId="0"/></sheetViews><cols><col min="1" max="1" width="30" customWidth="1"/></cols><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>Name</t></is></c></row></sheetData><pageSetup orientation="portrait" r:id="rId2"/>\#(extraSheetXML)<tableParts count="1"><tablePart r:id="rId1"/></tableParts></worksheet>"#,
            "xl/worksheets/_rels/sheet1.xml.rels": #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="\#(relNS)/table" Target="../tables/table1.xml"/><Relationship Id="rId2" Type="\#(relNS)/printerSettings" Target="../printerSettings/printerSettings1.bin"/>\#(extraRels)</Relationships>"#,
            "xl/tables/table1.xml": #"<table xmlns="\#(main)" id="1" name="Table1" displayName="Table1" ref="A1:A2" totalsRowShown="0"><autoFilter ref="A1:A2"/><tableColumns count="1"><tableColumn id="1" name="Name"/></tableColumns><tableStyleInfo name="TableStyleMedium2" showRowStripes="1"/></table>"#,
            "xl/printerSettings/printerSettings1.bin": "BIN",
        ]
    }

    private func plan(_ parts: [String: String]) -> SheetDuplicator.Plan? {
        SheetDuplicator.plan(sourceSheetPath: "xl/worksheets/sheet1.xml", existingPaths: Array(parts.keys)) { parts[$0].map { Data($0.utf8) } }
    }

    func testCopiesWholeSheetTableAndPrinterSettings() throws {
        let p = try XCTUnwrap(plan(sheetWithParts()))
        XCTAssertTrue(p.sheetXML.contains(#"<col min="1" max="1" width="30""#), "column widths copied")
        XCTAssertFalse(p.sheetXML.contains("tabSelected"), "only the original tab stays selected")
        XCTAssertTrue(p.sheetXML.contains(#"<tablePart r:id="rId1"/>"#))
        let table = try XCTUnwrap(p.newParts["xl/tables/table2.xml"].map { String(decoding: $0, as: UTF8.self) })
        XCTAssertTrue(table.contains(#"id="2""#) && table.contains(#"name="Table1_2""#) && table.contains(#"displayName="Table1_2""#))
        XCTAssertTrue(table.contains(#"<tableStyleInfo name="TableStyleMedium2""#), "table style kept")
        XCTAssertEqual(p.newParts["xl/printerSettings/printerSettings2.bin"], Data("BIN".utf8))
        let rels = try XCTUnwrap(p.relsXML)
        XCTAssertTrue(rels.contains(#"Target="../tables/table2.xml""#) && rels.contains(#"Target="../printerSettings/printerSettings2.bin""#))
        XCTAssertEqual(Set(p.overrides.map(\.partName)), ["/xl/tables/table2.xml", "/xl/printerSettings/printerSettings2.bin"])
    }

    func testDropsDrawingKeepsExternalHyperlink() throws {
        let parts = sheetWithParts(
            extraRels: #"<Relationship Id="rId3" Type="\#(relNS)/drawing" Target="../drawings/drawing1.xml"/><Relationship Id="rId4" Type="\#(relNS)/hyperlink" Target="https://example.com" TargetMode="External"/>"#,
            extraSheetXML: #"<drawing r:id="rId3"/>"#)
        let p = try XCTUnwrap(plan(parts))
        XCTAssertFalse(p.sheetXML.contains("rId3"))
        XCTAssertFalse(p.relsXML?.contains("drawing") ?? true)
        XCTAssertTrue(p.relsXML?.contains("https://example.com") ?? false)
    }

    func testNestedDroppedReferenceFallsBack() {
        let parts = sheetWithParts(
            extraRels: #"<Relationship Id="rId5" Type="\#(relNS)/control" Target="../activeX/activeX1.xml"/>"#,
            extraSheetXML: #"<controls><control shapeId="1" r:id="rId5" name="C"><controlPr/></control></controls>"#)
        XCTAssertNil(plan(parts), "a reference that can't be cleanly removed means data-only copy")
    }

    func testSecondCopyGetsNextNames() throws {
        var parts = sheetWithParts()
        parts["xl/tables/table2.xml"] = #"<table xmlns="\#(main)" id="2" name="Table1_2" displayName="Table1_2" ref="A1:A2"/>"#
        let p = try XCTUnwrap(plan(parts))
        let table = try XCTUnwrap(p.newParts["xl/tables/table3.xml"].map { String(decoding: $0, as: UTF8.self) })
        XCTAssertTrue(table.contains(#"id="3""#) && table.contains(#"name="Table1_3""#))
    }

    // tdf162093-shaped workbook: duplicate through Service.testAddSheetBox and
    // check every part is in place and well-formed.
    func testDuplicateWorkbookWithTable() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("book.xlsx")
        var parts = sheetWithParts()
        parts["[Content_Types].xml"] = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="bin" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.printerSettings"/><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/tables/table1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.table+xml"/></Types>"#
        parts["_rels/.rels"] = #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="\#(relNS)/officeDocument" Target="xl/workbook.xml"/></Relationships>"#
        parts["xl/_rels/workbook.xml.rels"] = #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="\#(relNS)/worksheet" Target="worksheets/sheet1.xml"/></Relationships>"#
        parts["xl/workbook.xml"] = #"<workbook xmlns="\#(main)" xmlns:r="\#(relNS)"><sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>"#
        let archive = try XCTUnwrap(Archive(url: url, accessMode: .create))
        for (path, text) in parts {
            let data = Data(text.utf8)
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { pos, size in
                data.subdata(in: Int(pos)..<Int(pos) + size)
            }
        }

        let service = Service(imp_sheetNumber: 0, imp_stringContents: [], imp_locations: [], imp_idx: [], imp_fileName: "", imp_formula: [])
        _ = service.testAddSheetBox(fp: url.path, filename: "Sheet2", duplicateSourcePath: "xl/worksheets/sheet1.xml")

        let out = try XCTUnwrap(Archive(url: url, accessMode: .read))
        func read(_ path: String) throws -> String {
            let entry = try XCTUnwrap(out[path], "missing \(path)")
            var data = Data()
            _ = try out.extract(entry) { data.append($0) }
            return String(decoding: data, as: UTF8.self)
        }
        let sheet2 = try read("xl/worksheets/sheet2.xml")
        let sheet2Rels = try read("xl/worksheets/_rels/sheet2.xml.rels")
        let table2 = try read("xl/tables/table2.xml")
        let types = try read("[Content_Types].xml")
        let workbook = try read("xl/workbook.xml")
        XCTAssertTrue(sheet2.contains("<cols>") && sheet2.contains("<tablePart"))
        XCTAssertTrue(sheet2Rels.contains("../tables/table2.xml"))
        XCTAssertTrue(table2.contains(#"name="Table1_2""#))
        XCTAssertTrue(types.contains(#"PartName="/xl/tables/table2.xml""#) && types.contains(#"PartName="/xl/worksheets/sheet2.xml""#))
        XCTAssertTrue(workbook.contains(#"name="Sheet2""#))
        XCTAssertEqual(try read("xl/tables/table1.xml"), parts["xl/tables/table1.xml"], "original table untouched")
        for doc in [sheet2, sheet2Rels, table2, types, workbook] {
            let parser = XMLParser(data: Data(doc.utf8))
            parser.shouldProcessNamespaces = true
            XCTAssertTrue(parser.parse(), "not well-formed: \(doc.prefix(200))")
        }
    }
}

// MARK: - XlsxIntegrityChecker

final class XlsxIntegrityCheckerTests: XCTestCase {

    private var work: URL!

    override func setUpWithError() throws {
        work = FileManager.default.temporaryDirectory.appendingPathComponent("integrity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: work)
    }

    /// Unzips `xlsx` into a fresh package dir (same Zip library the app uses).
    private func unpack(_ xlsx: URL) throws -> URL {
        let dir = work.appendingPathComponent("pkg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Zip refuses non-.zip extensions; service.swift copies to imported2.zip the same way.
        let asZip = work.appendingPathComponent("src-\(UUID().uuidString).zip")
        try FileManager.default.copyItem(at: xlsx, to: asZip)
        defer { try? FileManager.default.removeItem(at: asZip) }
        try Zip.unzipFile(asZip, destination: dir, overwrite: true, password: nil)
        return dir
    }

    /// Rezips exactly the way service.swift does.
    private func rezip(_ dir: URL) throws -> URL {
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        let z = try Zip.quickZipFiles(files, fileName: "integrity-\(UUID().uuidString)")
        let dst = work.appendingPathComponent(z.lastPathComponent)
        try FileManager.default.moveItem(at: z, to: dst)
        return dst
    }

    private var template: URL {
        get throws { try XCTUnwrap(Bundle.main.url(forResource: "initialXLSX", withExtension: "xlsx")) }
    }

    private func edit(_ dir: URL, _ rel: String, _ f: (String) -> String) throws {
        let u = dir.appendingPathComponent(rel)
        let s = try String(contentsOf: u, encoding: .utf8)
        let t = f(s)
        XCTAssertNotEqual(s, t, "edit to \(rel) did not change anything")
        try t.write(to: u, atomically: true, encoding: .utf8)
    }

    private func assertRejected(_ name: String, expectKind: String, _ mutate: (URL) throws -> Void,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        let original = try template
        let dir = try unpack(original)
        try mutate(dir)
        let zip = try rezip(dir)
        do {
            try XlsxIntegrityChecker.verifySave(packageDirectory: dir, zip: zip, original: original)
            XCTFail("\(name): expected rejection", file: file, line: line)
        } catch let e as XlsxIntegrityError {
            XCTAssertTrue(e.issues.contains { $0.key.hasPrefix(expectKind) },
                          "\(name): expected \(expectKind), got \(e.issues.map(\.key))", file: file, line: line)
        }
    }

    func testUnchangedRoundTripPasses() throws {
        let original = try template
        let dir = try unpack(original)
        XCTAssertEqual(XlsxIntegrityChecker.issues(in: XlsxIntegrityChecker.package(directory: dir)).map(\.key), [])
        let zip = try rezip(dir)
        XCTAssertNoThrow(try XlsxIntegrityChecker.verifySave(packageDirectory: dir, zip: zip, original: original))
    }

    func testValidEditPasses() throws {
        let original = try template
        let dir = try unpack(original)
        try edit(dir, "xl/worksheets/sheet1.xml") {
            $0.replacingOccurrences(of: "</row></sheetData>",
                                    with: "</row><row r=\"3\"><c r=\"B3\"><v>42</v></c><c r=\"D3\" s=\"0\"><f>B3*2</f><v>84</v></c></row></sheetData>")
        }
        let zip = try rezip(dir)
        XCTAssertNoThrow(try XlsxIntegrityChecker.verifySave(packageDirectory: dir, zip: zip, original: original))
    }

    func testRejectsBrokenPackages() throws {
        let sheet = "xl/worksheets/sheet1.xml"
        try assertRejected("row order", expectKind: "rowOrder") { d in
            try edit(d, sheet) { $0.replacingOccurrences(of: "</row></sheetData>", with: "</row><row r=\"1\"/></sheetData>") }
        }
        try assertRejected("cell order", expectKind: "cellOrder") { d in
            try edit(d, sheet) { $0.replacingOccurrences(of: "<v>0</v></c></row>", with: "<v>0</v></c><c r=\"A1\"><v>1</v></c></row>") }
        }
        try assertRejected("style index", expectKind: "badStyleIndex") { d in
            try edit(d, sheet) { $0.replacingOccurrences(of: "<c r=\"A1\" t=\"s\">", with: "<c r=\"A1\" s=\"7\" t=\"s\">") }
        }
        try assertRejected("shared string index", expectKind: "badSharedStringIndex") { d in
            try edit(d, sheet) { $0.replacingOccurrences(of: "<v>0</v>", with: "<v>999</v>") }
        }
        try assertRejected("overlapping merges", expectKind: "overlappingMerge") { d in
            try edit(d, sheet) { $0.replacingOccurrences(of: "</sheetData>", with: "</sheetData><mergeCells count=\"2\"><mergeCell ref=\"A1:C3\"/><mergeCell ref=\"B2:D4\"/></mergeCells>") }
        }
        try assertRejected("cols after sheetData", expectKind: "elementOrder") { d in
            try edit(d, sheet) { $0.replacingOccurrences(of: "</sheetData>", with: "</sheetData><cols><col min=\"1\" max=\"1\" width=\"20\" customWidth=\"1\"/></cols>") }
        }
        try assertRejected("unbalanced tags", expectKind: "malformedXml") { d in
            try edit(d, sheet) { $0.replacingOccurrences(of: "</row></sheetData>", with: "</sheetData>") }
        }
        try assertRejected("missing worksheet part", expectKind: "danglingRel") { d in
            try FileManager.default.removeItem(at: d.appendingPathComponent("xl/worksheets/sheet3.xml"))
        }
        try assertRejected("stray file", expectKind: "noContentType") { d in
            try Data("x".utf8).write(to: d.appendingPathComponent("xl/.DS_Store"))
        }
        try assertRejected("activeTab past last sheet", expectKind: "badSheetIndex") { d in
            try edit(d, "xl/workbook.xml") { $0.replacingOccurrences(of: "activeTab=\"2\"", with: "activeTab=\"3\"") }
        }
        try assertRejected("print area on missing sheet", expectKind: "badLocalSheetId") { d in
            try edit(d, "xl/workbook.xml") { $0.replacingOccurrences(of: "</sheets>", with: "</sheets><definedNames><definedName name=\"_xlnm.Print_Area\" localSheetId=\"3\">Sheet3!$A$1</definedName></definedNames>") }
        }
        try assertRejected("duplicate sheet name", expectKind: "dupSheetName") { d in
            try edit(d, "xl/workbook.xml") { s in
                s.replacingOccurrences(of: "name=\"Sheet2\"", with: "name=\"sheet1\"")
            }
        }
    }

    /// Pre-existing problems in the original must not block a save.
    func testPreExistingIssueIsTolerated() throws {
        let src = try unpack(try template)
        try edit(src, "xl/worksheets/sheet1.xml") { $0.replacingOccurrences(of: "<c r=\"A1\" t=\"s\">", with: "<c r=\"A1\" s=\"7\" t=\"s\">") }
        let brokenOriginal = try rezip(src)
        let dir = try unpack(brokenOriginal)
        try edit(dir, "xl/worksheets/sheet2.xml") { $0.replacingOccurrences(of: "<v>0</v></c></row>", with: "<v>0</v></c><c r=\"B1\"><v>5</v></c></row>") }
        let zip = try rezip(dir)
        XCTAssertNoThrow(try XlsxIntegrityChecker.verifySave(packageDirectory: dir, zip: zip, original: brokenOriginal))
    }

    /// Reports the checker's verdict on a directory of real-world files, and
    /// verifies unpack -> rezip of each never gets rejected (no false positives
    /// from the dir-vs-zip comparison). Set XLSV_INTEGRITY_DIR to run.
    func testCorpusFalsePositives() throws {
        guard let root = ProcessInfo.processInfo.environment["XLSV_INTEGRITY_DIR"] else {
            throw XCTSkip("XLSV_INTEGRITY_DIR not set")
        }
        let fm = FileManager.default
        let files = (fm.enumerator(atPath: root)?.allObjects as? [String] ?? [])
            .filter { $0.lowercased().hasSuffix(".xlsx") }.sorted()
        var kinds = [String: Int](), clean = 0, unreadable = 0, rejectedRoundTrips = [String]()
        var unzipFailed = [String](), roundTripped = 0
        var lines = [String]()
        for rel in files {
            let url = URL(fileURLWithPath: root).appendingPathComponent(rel)
            guard let pkg = XlsxIntegrityChecker.package(zip: url) else { unreadable += 1; continue }
            let t0 = CFAbsoluteTimeGetCurrent()
            let found = XlsxIntegrityChecker.issues(in: pkg)
            let dt = CFAbsoluteTimeGetCurrent() - t0
            if found.isEmpty { clean += 1 }
            for i in found { kinds[String(i.key.split(separator: "|").first ?? ""), default: 0] += 1 }
            lines.append(String(format: "%@\t%.3fs\t%@", rel, dt, found.map { "\($0.key) (\($0.detail))" }.joined(separator: "; ")))

            guard let dir = try? unpack(url), let zip = try? rezip(dir) else { unzipFailed.append(rel); continue }
            do {
                try XlsxIntegrityChecker.verifySave(packageDirectory: dir, zip: zip, original: url)
                roundTripped += 1
            } catch { rejectedRoundTrips.append("\(rel): \(error)") }
            try? fm.removeItem(at: dir); try? fm.removeItem(at: zip)
        }
        let report = lines.joined(separator: "\n")
            + "\n\nfiles=\(files.count) clean=\(clean) unreadable=\(unreadable)\nkinds=\(kinds.sorted { $0.value > $1.value })\n"
            + "roundTripped=\(roundTripped) unzipFailed=\(unzipFailed)\n"
            + "rejectedRoundTrips=\(rejectedRoundTrips.count)\n" + rejectedRoundTrips.joined(separator: "\n")
        if let out = ProcessInfo.processInfo.environment["XLSV_INTEGRITY_OUT"] {
            try report.write(toFile: out, atomically: true, encoding: .utf8)
        }
        print(report)
        XCTAssertEqual(rejectedRoundTrips, [])
        XCTAssertGreaterThan(roundTripped, files.count / 2, "most files should round-trip")
    }
}

final class ReplaceFileSafelyTests: XCTestCase {
    func testReplacesExistingAndCreatesMissing() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("replace-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let src = dir.appendingPathComponent("new.zip"), dst = dir.appendingPathComponent("book.xlsx")
        try Data("new".utf8).write(to: src)

        try Data("old".utf8).write(to: dst)
        try fm.replaceFileSafely(at: dst, withCopyOf: src)
        XCTAssertEqual(try Data(contentsOf: dst), Data("new".utf8))
        XCTAssertTrue(fm.fileExists(atPath: src.path), "source is copied, not consumed")

        try fm.removeItem(at: dst)
        try fm.replaceFileSafely(at: dst, withCopyOf: src)
        XCTAssertEqual(try Data(contentsOf: dst), Data("new".utf8))

        let leftovers = try fm.contentsOfDirectory(atPath: dir.path).filter { $0.contains(".saving-") }
        XCTAssertEqual(leftovers, [], "no staging files left behind")
    }
}

// MARK: - SheetDeleter

extension XlsxIntegrityCheckerTests {

    private func read(_ dir: URL, _ rel: String) throws -> String {
        try String(contentsOf: dir.appendingPathComponent(rel), encoding: .utf8)
    }

    private func assertClean(_ dir: URL, file: StaticString = #filePath, line: UInt = #line) throws {
        let issues = XlsxIntegrityChecker.issues(in: XlsxIntegrityChecker.package(directory: dir))
        XCTAssertEqual(issues.map(\.key), [], file: file, line: line)
        let zip = try rezip(dir)
        XCTAssertNoThrow(try XlsxIntegrityChecker.verifySave(packageDirectory: dir, zip: zip, original: try template),
                         file: file, line: line)
    }

    func testDeleteSheetLeavesValidPackage() throws {
        let dir = try unpack(try template)
        try SheetDeleter.deleteSheet(named: "Sheet1", packageDir: dir)
        let fm = FileManager.default
        XCTAssertFalse(fm.fileExists(atPath: dir.appendingPathComponent("xl/worksheets/sheet1.xml").path))
        XCTAssertTrue(fm.fileExists(atPath: dir.appendingPathComponent("xl/worksheets/sheet2.xml").path))
        XCTAssertFalse(try read(dir, "[Content_Types].xml").contains("sheet1.xml"))
        XCTAssertFalse(try read(dir, "xl/workbook.xml").contains("\"Sheet1\""))
        XCTAssertTrue(try read(dir, "xl/workbook.xml").contains("activeTab=\"1\""), "activeTab 2 -> 1")
        try assertClean(dir)
    }

    /// Old code deleted "sheet<sheetId>.xml" -- the wrong file when ids and file numbers differ.
    func testDeleteSheetUsesRelationshipTargetNotSheetId() throws {
        let dir = try unpack(try template)
        try edit(dir, "xl/workbook.xml") {
            $0.replacingOccurrences(of: "name=\"Sheet1\" sheetId=\"1\"", with: "name=\"Sheet1\" sheetId=\"9\"")
              .replacingOccurrences(of: "name=\"Sheet2\" sheetId=\"2\"", with: "name=\"Sheet2\" sheetId=\"1\"")
        }
        try SheetDeleter.deleteSheet(named: "Sheet1", packageDir: dir)  // rId1 -> worksheets/sheet1.xml
        let fm = FileManager.default
        XCTAssertFalse(fm.fileExists(atPath: dir.appendingPathComponent("xl/worksheets/sheet1.xml").path))
        XCTAssertTrue(fm.fileExists(atPath: dir.appendingPathComponent("xl/worksheets/sheet2.xml").path), "Sheet2's data must survive")
        try assertClean(dir)
    }

    func testDeleteSheetShiftsDefinedNamesAndHandlesSpecialNames() throws {
        let dir = try unpack(try template)
        try edit(dir, "xl/workbook.xml") {
            $0.replacingOccurrences(of: "name=\"Sheet2\"", with: "name=\"A(1)&amp;B+\"")
              .replacingOccurrences(of: "</sheets>", with: "</sheets><definedNames>"
                + "<definedName name=\"_xlnm.Print_Area\" localSheetId=\"2\">Sheet3!$A$1:$B$2</definedName>"
                + "<definedName name=\"_xlnm.Print_Area\" localSheetId=\"1\">'A(1)&amp;B+'!$A$1</definedName>"
                + "<definedName name=\"total\">Sheet3!$A$1</definedName></definedNames>")
        }
        try SheetDeleter.deleteSheet(named: "A(1)&B+", packageDir: dir)
        let wb = try read(dir, "xl/workbook.xml")
        XCTAssertFalse(wb.contains("A(1)"), "sheet tag and its local name both gone")
        XCTAssertTrue(wb.contains("localSheetId=\"1\">Sheet3!"), "Sheet3's print area shifted 2 -> 1")
        XCTAssertTrue(wb.contains("name=\"total\""))
        try assertClean(dir)
    }

    func testDeleteSheetRefusesLastVisibleSheet() throws {
        let dir = try unpack(try template)
        try SheetDeleter.deleteSheet(named: "Sheet1", packageDir: dir)
        try SheetDeleter.deleteSheet(named: "Sheet2", packageDir: dir)
        XCTAssertThrowsError(try SheetDeleter.deleteSheet(named: "Sheet3", packageDir: dir))
        XCTAssertThrowsError(try SheetDeleter.deleteSheet(named: "Nope", packageDir: dir))
        try assertClean(dir)
    }
}

final class BackupNameTests: XCTestCase {
    func testTypedNameCleanup() {
        XCTAssertEqual(ExcelHelper.backupBaseName(fromTyped: "backup.xlsx"), "backup")
        XCTAssertEqual(ExcelHelper.backupBaseName(fromTyped: "  Budget.XLSX "), "Budget")
        XCTAssertEqual(ExcelHelper.backupBaseName(fromTyped: "data.csv"), "data")
        XCTAssertEqual(ExcelHelper.backupBaseName(fromTyped: "a/b:c"), "a-b-c")
        XCTAssertEqual(ExcelHelper.backupBaseName(fromTyped: "   "), "")
        XCTAssertEqual(ExcelHelper.backupBaseName(fromTyped: "見積書"), "見積書")
    }
}

// MARK: - Content types (worksheet typed only by the "xml" Default)

extension XlsxIntegrityCheckerTests {

    private func dropSheet2Override(_ d: URL) throws {
        try edit(d, "[Content_Types].xml") {
            $0.replacingOccurrences(of: #"<Override PartName="/xl/worksheets/sheet2.xml"[^>]*/>"#, with: "", options: .regularExpression)
        }
    }

    func testWorksheetWithoutOverrideIsFlagged() throws {
        try assertRejected("worksheet typed application/xml", expectKind: "wrongContentType") { try dropSheet2Override($0) }
    }

    func testRepairAddsMissingWorksheetOverride() throws {
        let dir = try unpack(try template)
        try dropSheet2Override(dir)
        XCTAssertEqual(XlsxPackageRepair.addMissingContentTypes(packageDir: dir), ["xl/worksheets/sheet2.xml"])
        XCTAssertEqual(XlsxPackageRepair.addMissingContentTypes(packageDir: dir), [], "second run changes nothing")
        XCTAssertEqual(XlsxIntegrityChecker.issues(in: XlsxIntegrityChecker.package(directory: dir)).map(\.key), [])
    }
}

final class FormulaShiftTests: XCTestCase {
    private func s(_ f: String, _ c: Int, _ r: Int) -> String { FormulaShift.shift(f, dCol: c, dRow: r) }

    func testRelativeAndAbsolute() {
        XCTAssertEqual(s("B4*2", 1, 2), "C6*2")
        XCTAssertEqual(s("SUM(A1:B2)", 0, 3), "SUM(A4:B5)")
        XCTAssertEqual(s("$A$1+A1", 2, 2), "$A$1+C3")
        XCTAssertEqual(s("$A1+A$1", 1, 1), "$A2+B$1")
        XCTAssertEqual(s("b4*2", 1, 0), "C4*2", "lowercase refs shift and come out uppercase")
        XCTAssertEqual(s("Z1", 1, 0), "AA1")
    }

    func testLeavesNonReferencesAlone() {
        XCTAssertEqual(s("LOG10(A1)", 1, 1), "LOG10(B2)")
        XCTAssertEqual(s("ATAN2(A1,B1)", 0, 1), "ATAN2(A2,B2)")
        XCTAssertEqual(s("Sheet2!A1+1E5", 1, 1), "Sheet2!B2+1E5")
        XCTAssertEqual(s("'Q1 2024'!A1", 0, 1), "'Q1 2024'!A2")
        XCTAssertEqual(s("IF(A1=\"B2\",C3,\"x\")", 1, 0), "IF(B1=\"B2\",D3,\"x\")")
        XCTAssertEqual(s("TAXES2023*A1", 0, 1), "TAXES2023*A2", "defined names untouched")
    }

    func testOffSheetBecomesRefError() {
        XCTAssertEqual(s("A1+B2", 0, -1), "#REF!+B1")
        XCTAssertEqual(s("A1", -1, 0), "#REF!")
        XCTAssertEqual(s("A1", 0, 0), "A1")
    }
}

final class FormulaResultTests: XCTestCase {
    func testAppErrorMarker() {
        XCTAssertTrue(FormulaResult.isAppError("error"))
        XCTAssertTrue(FormulaResult.isAppError("Error"))
        XCTAssertFalse(FormulaResult.isAppError("0"))
        XCTAssertFalse(FormulaResult.isAppError("errors found"))
    }
}
