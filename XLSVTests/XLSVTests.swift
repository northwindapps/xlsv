//
//  XLSVTests.swift
//  XLSVTests
//
//  Created by yujin on 2024/03/09.
//  Copyright © 2024 Credera. All rights reserved.
//

import XCTest
@testable import XLSV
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
