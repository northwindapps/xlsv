//
//  ExcelHelper.swift
//  MultiDirectionCollectionView
//
//  Created by yujin on 2024/03/27.
//  Copyright © 2024 Credera. All rights reserved.
//

import UIKit
import CoreXLSX
import Foundation
import ZIPFoundation

// print() goes through stdio's buffered stdout -- under the memory/CPU pressure a slow
// large-file parse causes, buffered output can lag far behind or get lost entirely before
// a hang/crash, making console logs during exactly the failures we need to diagnose
// unreliable. Force an immediate flush after every diagnostic line so what's printed is
// what actually ran, not a stale buffer snapshot.
func perfLog(_ message: String) {
    print(message)
    fflush(stdout)
}

class ExcelHelper{


    var location = [String]()
    var contents = [String]()
    
    
    //excel file
    var columnName = [String]()
    var stringLocation = [String]()
    var stringContent = [String]()
    var valueLocation = [String]()
    var valueContent = [String]()
    var valueCached = [String]()   // parallel to valueContent: a formula cell's saved <v>, else ""
    
    var excelName = ""
    var dict = [[String:AnyObject]]()// = [-1:["location":["a2","b2"],"content":["apple","orange"],"column":20,"row":30] as AnyObject]
    var dictMergedCellList = [String]()
    var mergedCellsLocation = [[String:AnyObject]]()
    
    // デバイスによってサイズを切り替える定数
    let DEFAULT_FONTSIZE: String = {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return "10.0" // iPad用の大きいサイズ
        } else {
            return "12.0" // iPhone用の標準サイズ
        }
    }()


    func readExcel2(path:String, wsIndex:Int){
        var reIdx = wsIndex
        let excelFunctionsNotSupportedInXLSV = [
//            "SUM",
//            "AVERAGE",
//            "MIN",
//            "MAX",
            "COUNT",
            "COUNTA",
            "PRODUCT",
            "SUMIF",
            "ROUND",
            "INT",
            "CONCATENATE",
            "LEFT",
            "RIGHT",
            "MID",
            "LEN",
            "FIND",
            "SUBSTITUTE",
            "UPPER",
            "LOWER",
            "TRIM",
            "TODAY",
            "NOW",
            "DATE",
            "TIME",
            "DAY",
            "MONTH",
            "YEAR",
            "HOUR",
            "MINUTE",
            "SECOND",
            "VLOOKUP",
            "HLOOKUP",
            "INDEX",
            "MATCH",
            "OFFSET",
            "CHOOSE",
            "IF",
            "AND",
            "OR",
            "NOT",
            "IFERROR",
            "PMT",
            "FV",
            "PV",
            "RATE",
            "NPV",
            "MEDIAN",
            "MODE",
            "STDEV",
            "VAR",
            "CORREL",
            "FORECAST",
            "ISNUMBER",
            "ISERROR",
            "ISBLANK",
            "ISTEXT",
            // Information Functions
            "CELL",
            "ERROR.TYPE",
            "INFO",
            "N",
            // Lookup and Reference Functions
            "ADDRESS",
            "COLUMN",
            "ROW",
            "TRANSPOSE",
            "INDIRECT",
            // Text Functions
            "REPLACE",
            "REPT",
            "TEXT",
            "CLEAN",
            "CODE",
            // Statistical Functions
            "PERCENTILE",
            "PERCENTRANK",
            "QUARTILE",
            "RANK",
            // Mathematical Functions
            "CEILING",
            "FLOOR",
            "MOD",
            "POWER",
            "GCD",
            // Financial Functions
            "DURATION",
            "MDURATION",
            "YIELD",
            // Date and Time Functions
            "DATEDIF",
            "NETWORKDAYS",
            "WORKDAY",
            "IMPRODUCT",
            "IMSUM",
            "IMSUB",
            "IMCONJUGATE",
            "IMDIV",
            "IMARGUMENT",
            "IMABS",
            "IMRECTANGULAR",
            "COMPLEX",
//            "pi",
//            "e",
//            "asin",
//            "acos",
//            "atan",
//            "sin",
//            "cos",
//            "tan",
//            "exp",
//            "logb",
//            "logd",
//            "log",
//            "abs",
//            "sqrt",
//            "PI()",
//            "EXP(1)",
//            "ASIN",
//            "ACOS",
//            "ATAN",
//            "SIN",
//            "COS",
//            "TAN",
//            "EXP",
//            "LOG",
//            "LOG10",
//            "LN",
//            "ABS",
//            "SQRT"
        ]
       //TODO NOT WORKING SHOULD I REPLACE WHOLE JSON FILES?
       do {
           let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
           // Sub-stage timers to isolate where PERF loadExcelSheet.readExcel2's total
           // comes from -- CoreXLSX's XMLCoder-based decode vs. the Swift-side loops
           // below, which prior fixes already bounded to O(actual cell count).
           let __t0 = CFAbsoluteTimeGetCurrent()
           let file = XLSXFile(filepath: path)
           appd.sheetNameIds = [String]()
           appd.sheetNames = [String]()
           appd.diff_start_index.removeAll()
           appd.diff_end_index.removeAll()
           appd.excelStyleIdx.removeAll()
           appd.excelStyleLocation.removeAll()
           appd.excelStyleLocationAlphabet.removeAll()
           appd.cellXfs.removeAll()
           appd.cellStyleXfs.removeAll()
           appd.border_lefts.removeAll()
           appd.border_rights.removeAll()
           appd.border_bottoms.removeAll()
           appd.border_tops.removeAll()
           appd.formatCodes.removeAll()
           appd.numFmts.removeAll()
           appd.numFmtIds.removeAll()
           appd.loadedSheetXML = ""
           appd.editHistory.removeAll()
           
           
           //get all worksheets
           // XlsxWorkbookIndex instead of CoreXLSX's parseWorkbooks/parseWorksheetPaths*:
           // those throw on any relationship type CoreXLSX doesn't know (see its doc comment).
           let workbookIndex = try XlsxWorkbookIndex(xlsxPath: path)
           do {
               let worksheetPaths = workbookIndex.worksheets

               var tempSheets: [(name: String, id: Int, idString: String)] = []

               for (name, path) in worksheetPaths {
                   let idString = path.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
                   if let id = Int(idString) {
                       tempSheets.append((name: name, id: id, idString: idString))
                   }
               }

               tempSheets.sort {
                   $0.name.localizedStandardCompare($1.name) == .orderedAscending
               }

               appd.sheetNames = tempSheets.map { $0.name }
               appd.sheetNameIds = tempSheets.map { $0.idString }
           }
           print(String(format: "PERF readExcel2.fileInit+workbooks: %.3fs", CFAbsoluteTimeGetCurrent() - __t0))

           
          
           
           //appd.ws_total_pages = sheetsNumber
           //only show first page.
           //for path in try file!.parseWorksheetPaths() {
           let paths = workbookIndex.worksheets.map { $0.path }
           // Exact file-name match: hasSuffix("sheet1.xml") also matched "sheet11.xml".
           // (The old `if sheet1Files == nil` fallback here could never run -- an
           // array is never nil -- and was removed.)
           let sheet1Files = paths.filter { ($0 as NSString).lastPathComponent == "sheet" + String(wsIndex) + ".xml" }

           // `path` (the func parameter) gets shadowed by the worksheet entry path below --
           // capture the on-disk xlsx filepath under its own name first, so the raw XML read
           // further down can still open the same archive.
           let xlsxFilePath = path

           appd.loadedSheetArchivePath = ""
           appd.formulaCachedValues = [:]
           if let path = try sheet1Files.first {
               perfLog("path \(path)")
               appd.loadedSheetArchivePath = path.hasPrefix("/") ? String(path.dropFirst()) : path

               // CoreXLSX's parseWorksheet(at:) below only exposes a decoded Worksheet
               // struct -- it never keeps the original XML text around. Read the same zip
               // entry independently via ZIPFoundation (already a transitive dependency of
               // CoreXLSX, and importable directly) to keep the exact original markup for
               // sheetN.xml, which a future "write xlsx back out" pass needs as its base
               // instead of reconstructing every attribute CoreXLSX doesn't round-trip.
               let __tExtractStart = CFAbsoluteTimeGetCurrent()
               var rawSheetXMLData = Data()
               // Zip archive entries are conventionally stored without a leading "/", but
               // CoreXLSX's parseWorksheetPaths() returns paths verbatim from the workbook
               // relationships -- some producers (confirmed: openpyxl) emit those with a
               // leading "/". archive[path] does an exact-string match, so an un-normalized
               // leading slash makes the lookup silently fail (nil), leaving rawSheetXMLData
               // empty and skipping straight past FastWorksheetParser into the slow CoreXLSX
               // fallback with no error -- exactly what was happening here.
               let archivePath = path.hasPrefix("/") ? String(path.dropFirst()) : path
               if let archive = Archive(url: URL(fileURLWithPath: xlsxFilePath), accessMode: .read),
                  let entry = archive[archivePath] {
                   // uncompressedSize comes from the zip central directory -- print it before
                   // trusting it for reserveCapacity, since a misread size (e.g. from a
                   // streaming/data-descriptor-written zip) reserving a garbage-huge amount
                   // would itself look exactly like a hang with memory climbing forever.
                   perfLog("PERF readExcel2.entrySize uncompressedSize=\(entry.uncompressedSize) compressedSize=\(entry.compressedSize)")
                   if entry.uncompressedSize < 500_000_000 {
                       rawSheetXMLData.reserveCapacity(Int(entry.uncompressedSize))
                   }
                   // skipCRC32: true -- the returned checksum is never used. Computing it in
                   // pure Swift over the full decompressed sheet XML is where a large file
                   // (100k+ rows) was confirmed (via debugger) to sit indefinitely: this print
                   // never fired for loadtest_large.xlsx even after minutes.
                   _ = try? archive.extract(entry, skipCRC32: true) { rawSheetXMLData += $0 }
                   perfLog(String(format: "PERF readExcel2.zipExtract: %.3fs bytes=%d", CFAbsoluteTimeGetCurrent() - __tExtractStart, rawSheetXMLData.count))
                   let __tStringConvertStart = CFAbsoluteTimeGetCurrent()
                   appd.loadedSheetXML = String(data: rawSheetXMLData, encoding: .utf8) ?? ""
                   perfLog(String(format: "PERF readExcel2.loadedSheetXMLStringConvert: %.3fs", CFAbsoluteTimeGetCurrent() - __tStringConvertStart))
               }

               //Cleaning instances on table data
               columnName = []
               stringLocation = []
               stringContent = []
               valueLocation = []
               valueContent = []
               valueCached = []
               
               // parseWorksheet(at:) re-extracts the zip entry and re-runs the XML decoder
               // from scratch on every call (no caching inside CoreXLSX) -- it was being
               // called 3 separate times below for the same path. For a large sheet, decoding
               // that XML three times instead of once was a big chunk of the remaining import
               // cost. Parse it once and reuse the result.
               let __tParseStart = CFAbsoluteTimeGetCurrent()
               let fastWs = FastWorksheetParser().parse(data: rawSheetXMLData)
               let ws: FastWorksheet
               if let fastWs = fastWs {
                   ws = fastWs
               } else {
                   // Fall back to CoreXLSX's own decoder if the SAX parse failed for
                   // any reason (unexpected markup, empty raw read, etc.) so a fast-path
                   // bug never breaks a load that used to work.
                   perfLog("PERF readExcel2.enteringSlowFallback bytes=\(rawSheetXMLData.count)")
                   let coreWs = try file!.parseWorksheet(at: path)
                   perfLog("PERF readExcel2.slowFallbackParseWorksheetDone")
                   ws = FastWorksheet(
                       cells: (coreWs.data?.rows.flatMap { $0.cells } ?? []).map {
                           FastCell(reference: $0.reference, type: $0.type?.rawValue, styleIndex: $0.styleIndex, value: $0.value, formulaValue: $0.formula?.value, inlineText: $0.inlineString?.text)
                       },
                       rowCount: coreWs.data?.rows.count ?? 0,
                       mergeCells: coreWs.mergeCells.map { FastMergeCells(items: $0.items.map { FastMergeCell(reference: $0.reference) }) },
                       formatProperties: coreWs.formatProperties.map { FastFormatProperties(defaultRowHeight: $0.defaultRowHeight) }
                   )
               }
               perfLog(String(format: "PERF readExcel2.parseWorksheet: %.3fs (fast=%@)", CFAbsoluteTimeGetCurrent() - __tParseStart, fastWs != nil ? "true" : "false"))

               let container = ws.cells
               print("PERF readExcel2.containerCount", container.count, "rows", ws.rowCount)
               columnName = uniquing(src:container.map { $0.reference.column.value })//AA AS AW E

               // Cells bucketed by column, built once from the already-flattened `container`.
               // ws.cells(atColumns:) rescans every row/cell in the sheet on every call, and
               // it was being called twice per column below -- O(columns * totalCells). For a
               // sheet with ~180 columns and thousands of cells that's millions of scans and
               // was the dominant cost of importing a file (~19s on a real sheet).
               let cellsByColumn = Dictionary(grouping: container) { $0.reference.column.value }

               // Per-cell style index (Cell.styleIndex, i.e. the "s" attribute -- position
               // into xl/styles.xml's cellXfs table). CoreXLSX's own parseStyles() throws
               // on files with a <dxfs> section (conditional-formatting deltas whose
               // numFmtId/fontId are legitimately absent -- CoreXLSX requires them anyway),
               // so we don't resolve the actual font/fill color here. Instead we just keep
               // the raw style index per cell; ViewController resolves it into real
               // colors/sizes later using the app's own tolerant styles.xml parser
               // (Service.testExtractStyle, extended to also read fonts/fills).
               var styleIndexByLocation = [String: Int]()
               styleIndexByLocation.reserveCapacity(container.count)
               for cell in container {
                   if let styleIndex = cell.styleIndex {
                       styleIndexByLocation[cell.reference.description] = styleIndex
                   }
               }

               //mergedcells initialization
               let mergedCells = ws.mergeCells
               if mergedCells?.items.first != nil {
                   let mergedCellFirstReferences = mergedCells!.items.map { $0.reference }
                   var tmpDictionary = [String: String]()
                   for (key,mergedCell) in mergedCellFirstReferences.enumerated(){
                       tmpDictionary[String(key)] = mergedCell.description
                       let references = mergedCell.description.components(separatedBy: ":")
                       let start_index = references[0]//AB
                       let end_index = references[1]
                       appd.diff_start_index.append(start_index)
                       appd.diff_end_index.append(end_index)
                   }
               }

               // Caching this across sheet loads (keyed by path+modDate+fileSize) was
               // tried and reverted -- FF mode reuses the same canonical file path on
               // every import, and the cache ended up serving a stale, wrong shared-
               // string table for a newly-imported file (content landing at wrong
               // coordinates everywhere, not just at a few out-of-range indices).
               // Simple and correct beats fast and wrong here; revisit caching only
               // with a cache key that's actually guaranteed unique per file content
               // (e.g. a content hash) rather than path/metadata heuristics.
               let __tSharedStringsStart = CFAbsoluteTimeGetCurrent()
               let sharedStrings = try file!.parseSharedStrings()
               print(String(format: "PERF readExcel2.parseSharedStrings: %.3fs count=%d", CFAbsoluteTimeGetCurrent() - __tSharedStringsStart, sharedStrings?.items.count ?? -1))
               appd.CELL_HEIGHT_EXCEL_GSHEET = Double(ws.formatProperties?.defaultRowHeight ?? "-1")!
               appd.CELL_WIDTH_EXCEL_GSHEET = Double(ws.formatProperties?.defaultRowHeight ?? "-1")!

               let __tStringsLoopStart = CFAbsoluteTimeGetCurrent()
               //Getting strings
               for i in 0..<columnName.count {
                   //you need to update sharedstring count and use count or it throws out of index error
                   let k = String(columnName[i])
                   if k.count != 0 {
                       let columnCells = cellsByColumn[k] ?? []
                       let columnCStrings = columnCells
                       // in format internals "s" stands for "shared"
                           .filter { $0.type == "s" }
                           // must be a usable index, not just present: temp/temp2 below
                           // compactMap Int(value) away, so an empty <v></v> (written by
                           // older builds for an erased cell) shifted every later string
                           // in the column one cell up against stringLocation.
                           .filter { $0.value.flatMap { Int($0) } != nil }
                       
                       // Rich Text
                       //
                       // sharedStrings?.items[$0] used to be a raw, unchecked subscript --
                       // an out-of-range shared-string index (e.g. from a stale cached
                       // table after switching files, or a malformed source file) crashed
                       // with "index out of range" instead of failing gracefully. Below,
                       // out-of-range indices default to "no rich text"/"empty string"
                       // rather than being dropped -- dropping would shift every
                       // subsequent cell in this column out of position, since the
                       // reconciliation logic below relies on temp/temp2's lengths lining
                       // up exactly with columnCStrings by position.
                       let temp: [[RichText]] = columnCStrings.compactMap { $0.value }.compactMap { Int($0) }.compactMap { idx -> [RichText]? in
                           guard let items = sharedStrings?.items, idx >= 0, idx < items.count else { return [] }
                           return items[idx].richText
                       }

                       // Normal Text
                       var temp2 = [String]()
                       if let items = sharedStrings?.items {
                           temp2 = columnCStrings.compactMap { $0.value }.compactMap { Int($0) }.compactMap { idx -> String? in
                               guard idx >= 0, idx < items.count else { return "" }
                               return items[idx].text
                           }
                       }
                       
                       
                       
                       // RitchTextArray
                       var keyValues = [Int: String]()
                       for i in 0..<temp.count{
                           var strapi = ""
                           for j in 0..<temp[i].count{
                               if String(describing: temp[i][j].text).count > 0{
                                   
                                   strapi.append("\(String(temp[i][j].text ?? ""))")
                                   // seems working now..
                               }
                           }
                           if strapi != "" {
                               keyValues[i] = strapi
                           }
                       }
                       
                       //get style
                       let allCells = columnCells
                       for l in 0..<allCells.count {
                           //get styleindex
                           let styleIdx = allCells[l].styleIndex ?? -1
                           let locationIdx =   String(allCells[l].reference.row) + "," + String(columnToInt(allCells[l].reference.column.value)!)
                           //let locationIdx = String(columnToInt(columnCStrings[l].reference.column.value)!) + "," + String(columnCStrings[l].reference.row)
                           
                           appd.excelStyleIdx.append(styleIdx)
                           appd.excelStyleLocation.append(locationIdx)
                           appd.excelStyleLocationAlphabet.append(allCells[l].reference.description)
                       }
                       
                       var aPlusbArray = [String](repeating: "", count:temp2.count + keyValues.count)
                       for (k,value) in keyValues {
                           aPlusbArray[k] = String(value)
                       }
                       
                       // temp2.remove(at: 0) used to pop the front of the array here --
                       // an O(n) shift of every remaining element, called once per
                       // plain-text string cell in the column, making this whole loop
                       // O(n^2) for a column with many string cells (confirmed: 17s on
                       // a 100k-row real-world text-heavy sheet vs. 0.015s on a small
                       // one). A cursor consumes temp2 in the same order at O(1) per
                       // step instead.
                       var temp2Cursor = 0
                       for l in 0..<aPlusbArray.count{
                           if aPlusbArray[l] == "" {
                               aPlusbArray[l] = temp2[temp2Cursor]
                               temp2Cursor += 1
                           }
                       }
                       stringContent.append(contentsOf: aPlusbArray.map(CellText.fromFile))
                       
                       
                       stringLocation.append(contentsOf: columnCStrings.compactMap { $0.reference.description })//A2
                   }
               }
           
               print(String(format: "PERF readExcel2.gettingStringsLoop: %.3fs", CFAbsoluteTimeGetCurrent() - __tStringsLoopStart))
               let __tValuesLoopStart = CFAbsoluteTimeGetCurrent()
               //Getting values
               //if let formula = cell.formula?.value { returnString = formula } }
               for i in 0..<columnName.count {
                   let k = String(columnName[i])
                   if k.count != 0 {
                       let columnCStrings = (cellsByColumn[k] ?? [])
                           .filter { $0.type != "s"  }
                           // inline strings (openpyxl/pandas) keep their text in <is><t>, not <v>
                           .filter { $0.value != nil || $0.formulaValue != nil || $0.inlineText != nil }

                       var formulaCheck = [String]()
                       var cachedCheck = [String]()   // parallel to formulaCheck: <v> of formula cells
                       for i in 0..<columnCStrings.count {
                           let formulaContent = columnCStrings[i].formulaValue
                           let valueContentTemp = columnCStrings[i].value ?? columnCStrings[i].inlineText
                           
                           cachedCheck.append(formulaContent == nil ? "" : (valueContentTemp ?? ""))
                           if formulaContent == nil {
                               // numbers never start with "=" or "'"; inline / t="str" text may
                               formulaCheck.append(CellText.fromFile(valueContentTemp!))
                           }else{
                               let containsItem = excelFunctionsNotSupportedInXLSV.contains { formulaContent! == $0 }
                               if !containsItem{
                                   formulaCheck.append("=" + formulaContent!)
                               }
                               
                               if containsItem{
                                   //TODO
                                   formulaCheck.append(valueContentTemp!)
                               }
                           }
                           
                       }
                       valueContent.append(contentsOf: formulaCheck)//$0.value
                       valueCached.append(contentsOf: cachedCheck)
                       valueLocation.append(contentsOf: columnCStrings.compactMap { $0.reference.description })

                   }
               }

               print(String(format: "PERF readExcel2.gettingValuesLoop: %.3fs", CFAbsoluteTimeGetCurrent() - __tValuesLoopStart))
               let __tMergedAnchorStart = CFAbsoluteTimeGetCurrent()
               // Any cell that carries a style but no value/formula text -- merge-region
               // anchors and padding, individually bordered blank cells, or a shared-formula
               // follower whose cached <v> is empty (<f t="shared" si="N"/><v/>) -- is
               // excluded from valueLocation/stringLocation by the value/formulaValue filter
               // above. That's harmless for the in-place single-cell edit path
               // (applyCellSplice never touches a cell it isn't editing), but
               // testRangeOperationsBox rebuilds <sheetData> purely from these tracked
               // arrays, so any untracked cell is silently deleted from the file by any
               // row/col operation -- confirmed: a 3-row merge's padding rows and a
               // shared-formula follower row vanished entirely after a column delete.
               // `container` already holds every <c> in the sheet regardless of value
               // (see FastWorksheetParser.didEndElement "c"), so rescue whichever of them
               // aren't already tracked, as blank-content entries.
               let existingContentRefs = Set(valueLocation + stringLocation)
               for cell in container {
                   let ref = cell.reference.description
                   if existingContentRefs.contains(ref) { continue }
                   guard styleIndexByLocation[ref] != nil else { continue }
                   valueLocation.append(ref)
                   valueContent.append("")
                   valueCached.append("")
               }

               print(String(format: "PERF readExcel2.mergedAnchorLoop: %.3fs", CFAbsoluteTimeGetCurrent() - __tMergedAnchorStart))
               let __tFinalLoopsStart = CFAbsoluteTimeGetCurrent()
               //heavy
               //print("content",valueContent+stringContent)

               var finalL_value = [String]()
               var finalL_string = [String]()
               // Needed for LocationData (3,2) (3,4) (1,3)
               let columnvalue = SortColumnName(srcAry: columnName) //AA,AB,AC
               var columnsize = GetLastColumnInt(srcAry: columnvalue)
               if columnsize < appd.DEFAULT_COLUMN_NUMBER {
                   columnsize = appd.DEFAULT_COLUMN_NUMBER
               }
               var columnsInAlphabet = [String]()
               for index in 0..<columnsize {
                   columnsInAlphabet.append(GetExcelColumnName(columnNumber: index))
               }

               // columnsInAlphabet.firstIndex(of:) was an O(columnsize) scan called once per
               // row below (valueLocation.count + stringLocation.count times) -- O(rows *
               // columnsize). Build an index once and look up in O(1) instead.
               var columnIndexInAlphabet = [String: Int]()
               columnIndexInAlphabet.reserveCapacity(columnsInAlphabet.count)
               for (idx, name) in columnsInAlphabet.enumerated() {
                   columnIndexInAlphabet[name] = idx
               }

               for i in 0..<valueLocation.count {
                   let columnL_value = valueLocation[i].components(separatedBy: CharacterSet.decimalDigits).joined()

                   let columnL = columnIndexInAlphabet[columnL_value]!
                   let rowL = valueLocation[i].filter("0123456789.".contains)
                   //https://stackoverflow.com/questions/36594179/remove-all-non-numeric-characters-from-a-string-in-swift
                   //colum index 0 is empty. empty, A,B,C ...
                   finalL_value.append(String(columnL) + "," + rowL)
               }

               if valueCached.count == valueContent.count {
                   for i in 0..<valueContent.count where !valueCached[i].isEmpty && valueContent[i].hasPrefix("=") {
                       appd.formulaCachedValues[finalL_value[i]] = (valueContent[i], valueCached[i])
                   }
               }

               for i in 0..<stringLocation.count {
                   let columnL_value = stringLocation[i].components(separatedBy: CharacterSet.decimalDigits).joined()

                   let columnL = columnIndexInAlphabet[columnL_value]!
                   let rowL = stringLocation[i].filter("0123456789.".contains)
                   //https://stackoverflow.com/questions/36594179/remove-all-non-numeric-characters-from-a-string-in-swift
                   //colum index 0 is empty. empty, A,B,C ...
                   finalL_string.append(String(columnL) + "," + rowL)
               }
               
               
               if finalL_string.count != stringContent.count{
                   let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                   appd.wentWrong = true
                   
                   
                   
               }else if finalL_string.count == stringContent.count {
                   let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                   appd.wentWrong = false
               }
               // print("location", finalL_value + finalL_string) -- dumped the full
               // per-cell location array (1.4M+ entries for a large sheet) as one
               // unbounded string on every load; same class of cost as the other
               // full-array prints already removed elsewhere in this file.

               var rowsize = GetRowSize(srcAry: valueLocation+stringLocation,fromMergedcells: appd.diff_end_index)
 
               let today: Date = Date()
               let dateFormatter: DateFormatter = DateFormatter()
               dateFormatter.dateFormat = "MM-dd-yyyy HH:mm"
               let date = dateFormatter.string(from: today)
               
               
               // Font size/color, background color, bold/italic/etc. and border/alignment
               // are NOT resolved here -- only the raw per-cell style index is stored.
               // Resolving fontId/fillId/borderId into actual colors/sizes happens later,
               // app-side, in ViewController once Service.testExtractStyle (a tolerant,
               // non-Codable styles.xml parser -- see that function for why) has populated
               // the font/fill tables. Until that resolution pass runs, these default.
               var fontSize = [String]()
               var fontColor = [String]()
               var bgColor = [String]()
               var styleId = [String]()
               // Raw <f>...</f> fragment for whichever cells have one (both
               // a shared-formula "master" and its bare-reference followers),
               // captured verbatim so a later range operation can write it
               // straight back out instead of rebuilding the cell from just
               // its cached value -- see parseCellFormulaFragments.
               let formulaFragmentsByLocation = parseCellFormulaFragments(from: appd.loadedSheetXML)
               var formulaXml = [String]()
               for locationKey in valueLocation + stringLocation {
                   fontSize.append(DEFAULT_FONTSIZE)
                   fontColor.append("black")
                   bgColor.append("white")
                   styleId.append(styleIndexByLocation[locationKey].map { String($0) } ?? "")
                   formulaXml.append(formulaFragmentsByLocation[locationKey] ?? "")
               }


               // Recover any per-column width / per-row height that survived a
               // previous save (see service.swift's patchColumnWidths/
               // patchRowHeights, which write these into <cols>/<row ht=>) --
               // this file's <cols>/<row> markup was never parsed before, so a
               // column resized via the size-patch panel, saved, and reopened
               // silently reverted to the sheet's default width/height.
               let customSizes = parseCustomCellSizes(from: appd.loadedSheetXML)
               let cswLocationParsed = Array(customSizes.columns.keys)
               let customSizedWidthParsed = cswLocationParsed.map { customSizes.columns[$0]! }
               let cshLocationParsed = Array(customSizes.rows.keys)
               let customSizedHeightParsed = cshLocationParsed.map { customSizes.rows[$0]! }

               let dict : [String:Any] = ["filename": "sheet" + String(wsIndex) + ".xml",
                                          "date": date,
                                          "content": valueContent+stringContent,
                                          "location": finalL_value + finalL_string,
                                          "fontsize": fontSize,
                                          "fontcolor": fontColor,
                                          "bgcolor": bgColor,
                                          "styleId": styleId,
                                          "formulaXml": formulaXml,
                                          "rowsize": rowsize,
                                          "columnsize": columnsize+1,
                                          "customcellWidth": customSizedWidthParsed,
                                          "customcellHeight": customSizedHeightParsed,
                                          "ccwLocation": cswLocationParsed,
                                          "cchLocation": cshLocationParsed,
                                          "formulaResult":[String](),
                                          "inputOrder":[String]()]



               print(String(format: "PERF readExcel2.finalLoopsAndDictBuild: %.3fs", CFAbsoluteTimeGetCurrent() - __tFinalLoopsStart))
               let __tSaveJsonStart = CFAbsoluteTimeGetCurrent()
               let test = ReadWriteJSON()
               print("savingImportJSON")
               test.saveJsonFile(source: dict, title: "sheet" + String(wsIndex) + ".xml")
               print(String(format: "PERF readExcel2.saveJsonFile: %.3fs", CFAbsoluteTimeGetCurrent() - __tSaveJsonStart))
               //this library is too slow, abound it in the next version


               appd.customSizedHeight = customSizedHeightParsed
               appd.customSizedWidth = customSizedWidthParsed
               appd.cshLocation = cshLocationParsed
               appd.cswLocation = cswLocationParsed
               appd.numberofRow = rowsize
               appd.numberofColumn = columnsize
           }
               
       } catch {
           print(error)
       }
    }

    // Captures each cell's raw <f>...</f> (or self-closing <f .../>) fragment
    // verbatim, keyed by cell ref -- this app never understands or expands a
    // formula's actual meaning (in particular Excel's shared-formula
    // compression, where a "follower" cell is just a bare
    // <f t="shared" si="N"/> that resolves against a "master" cell's real
    // formula text purely from XML structure, with no per-follower position
    // data to keep in sync elsewhere). The fix for a range operation
    // silently discarding a formula isn't to reconstruct it -- it's to never
    // be the one that throws the original fragment away: pass it through
    // unchanged on every write, the same way style is already preserved.
    // Anchored on "<f" directly (not a full <c>...</c> match) so this stays
    // cheap on a large, mostly-formula-free sheet -- it never backtracks
    // across a cell's full <v> content, only the short <f> fragment itself.
    private func parseCellFormulaFragments(from xmlString: String) -> [String: String] {
        var fragments: [String: String] = [:]
        guard let regex = try? NSRegularExpression(pattern: "<c\\b[^>]*\\br=\"([A-Z]+\\d+)\"[^>]*>(<f\\b(?:[^>]*/>|[^>]*>.*?</f>))") else {
            return fragments
        }
        let nsRange = NSRange(xmlString.startIndex..<xmlString.endIndex, in: xmlString)
        regex.enumerateMatches(in: xmlString, range: nsRange) { match, _, _ in
            guard let match = match,
                  let refRange = Range(match.range(at: 1), in: xmlString),
                  let fRange = Range(match.range(at: 2), in: xmlString)
            else { return }
            fragments[String(xmlString[refRange])] = String(xmlString[fRange])
        }
        return fragments
    }

    // Recovers per-column width / per-row height from a sheet's raw XML on
    // import -- the counterpart to service.swift's patchColumnWidths/
    // patchRowHeights, which write this into <cols>/<row ht=> on save. Runs
    // once at import time (not per-edit), so a plain regex scan over the
    // whole already-in-memory sheet string is cheap enough -- same
    // technique service.swift's rowInsertionPoint already uses -- without
    // needing to touch the perf-tuned FastWorksheetParser SAX pass below.
    //
    // Only a single-column <col min="N" max="N"> entry is treated as a
    // per-column override, not a wider range: a broad range (e.g. this
    // app's own min="1" max="16384" default-width catch-all) isn't a
    // customization of any specific column, and expanding it would flood
    // cswLocation with thousands of entries the sparse-override model was
    // never meant to hold.
    private func parseCustomCellSizes(from xmlString: String) -> (columns: [Int: Double], rows: [Int: Double]) {
        var columns: [Int: Double] = [:]
        if let colsRange = xmlString.range(of: "<cols>"),
           let colsEndRange = xmlString.range(of: "</cols>", range: colsRange.upperBound..<xmlString.endIndex),
           let colRegex = try? NSRegularExpression(pattern: "<col\\b[^>]*/>") {
            let colsBlock = String(xmlString[colsRange.upperBound..<colsEndRange.lowerBound])
            let nsRange = NSRange(colsBlock.startIndex..<colsBlock.endIndex, in: colsBlock)
            colRegex.enumerateMatches(in: colsBlock, range: nsRange) { match, _, _ in
                guard let match = match, let range = Range(match.range, in: colsBlock) else { return }
                let colTag = String(colsBlock[range])
                guard let min = attributeValue(colTag, name: "min").flatMap(Int.init),
                      let max = attributeValue(colTag, name: "max").flatMap(Int.init),
                      min == max,
                      let width = attributeValue(colTag, name: "width").flatMap(Double.init)
                else { return }
                // Inverse of service.swift's excelColumnWidthUnits (points =
                // (width-5)/7 there) -- converts Excel's character-width
                // unit back into this app's own on-screen point width.
                columns[min] = width * 7 + 5
            }
        }

        var rows: [Int: Double] = [:]
        // Narrowed to rows that actually carry customHeight="1" -- the
        // overwhelming majority of rows in any real sheet have neither, so
        // this keeps the scan effectively free instead of extracting and
        // discarding a full tag for every single row.
        if let rowRegex = try? NSRegularExpression(pattern: "<row\\b[^>]*\\bcustomHeight=\"1\"[^>]*>") {
            let nsRange = NSRange(xmlString.startIndex..<xmlString.endIndex, in: xmlString)
            rowRegex.enumerateMatches(in: xmlString, range: nsRange) { match, _, _ in
                guard let match = match, let range = Range(match.range, in: xmlString) else { return }
                let rowTag = String(xmlString[range])
                guard let rowNum = attributeValue(rowTag, name: "r").flatMap(Int.init),
                      let ht = attributeValue(rowTag, name: "ht").flatMap(Double.init)
                else { return }
                rows[rowNum] = ht
            }
        }

        return (columns, rows)
    }

    // Order-independent attribute lookup -- anchored on a leading space so
    // e.g. searching for "ht" can never match inside "customHeight" (which
    // contains "ht" as a bare substring, just never preceded by a space).
    private func attributeValue(_ tag: String, name: String) -> String? {
        guard let range = tag.range(of: " \(name)=\"[^\"]*\"", options: .regularExpression) else { return nil }
        let attr = String(tag[range])
        guard let valueRange = attr.range(of: "\"[^\"]*\"", options: .regularExpression) else { return nil }
        return String(attr[valueRange].dropFirst().dropLast())
    }

    //Making the array with unique values
    func uniquing(src:[String]) -> [String]{
       var unique = [String]()
       unique.reserveCapacity(src.count)
       var seen = Set<String>()

       for item in src {
           if seen.insert(item).inserted {
               unique.append(item)
           }
       }
       return unique
    }


    // target /var/mobile/Containers/Data/Application/393DA76E-F782-4CED-BF5C-19B289A2DA92/Documents
    // Found importedCSV
    // Found initialXLSX.xlsx
    // Found sub
    // Found outputInAppContainer.zip
    // Found importedExcel
    func getRootDocumentsDirectory() -> URL {
       let paths = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
       return paths[0]
    }

    // FileFillViewController's backups live in their own "Backups/FileFill"
    // subdirectory, kept separate from ViewController's "Backups" so the two modes'
    // backups never mix in either one's list (see getBackupFiles/writeXlsxBackup).
    func getBackupDirectory(forFileFill: Bool = false) -> URL? {
        let fileManager = FileManager.default

        guard let documentPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first else {
            return nil
        }

        let documentURL = URL(fileURLWithPath: documentPath)
        var backupDirectory = documentURL.appendingPathComponent("Backups", isDirectory: true)
        if forFileFill {
            backupDirectory = backupDirectory.appendingPathComponent("FileFill", isDirectory: true)
        }

        if !fileManager.fileExists(atPath: backupDirectory.path) {
            do {
                try fileManager.createDirectory(at: backupDirectory, withIntermediateDirectories: true, attributes: nil)
            } catch {
                print("Backups folder creation failed: \(error)")
                return nil
            }
        }

        return backupDirectory
    }

    // formFillOnly picks which directory to list -- false (the default,
    // ViewController's call site) returns ViewController's "Backups", true
    // (BackupTableViewController.isFileFillMode) returns FileFillViewController's
    // own "Backups/FileFill".
    func getBackupFiles(formFillOnly: Bool = false) -> [URL] {
        guard let backupDirectory = getBackupDirectory(forFileFill: formFillOnly) else { return [] }

        let fileManager = FileManager.default
        do {
            let fileURLs = try fileManager.contentsOfDirectory(at: backupDirectory,
                                                            includingPropertiesForKeys: nil)

            let backupFiles = fileURLs.filter {
                let ext = $0.pathExtension.lowercased()
                return ext == "xlsx" || ext == "csv"
            }

            return backupFiles.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        } catch {
            print("failed to retrieve: \(error)")
            return []
        }
    }

    // Reads and parses a .csv file into this app's plain content/location shape
    // -- "col,row" per non-empty cell. 1-indexed, NOT 0-indexed: index 0 in both
    // axes is reserved for the header row/column throughout this app (see
    // columnsInAlphabet below, where index 0 is explicitly left "" / empty and
    // real xlsx columns start at 1) -- a 0-indexed first row/column would land
    // real CSV data directly on top of the header cells instead of past them.
    // "No styling" means every cell gets the same plain default
    // (DEFAULT_FONTSIZE/black/white, matching readExcel2's own default for
    // unstyled xlsx cells) -- fontsize/fontcolor/bgcolor still have to be sized to
    // match content, or filterEmptyContent() (called from initSheetData(), before
    // its own length-mismatch fixup runs) indexes into an empty array and crashes.
    // Shared by both the document-picker CSV import (iCloudViewController) and
    // the backup-restore CSV path (BackupTableViewController) rather than
    // duplicated in each.
    func parseCSVFile(at url: URL) -> (content: [String], location: [String], fontSize: [String], fontColor: [String], bgColor: [String], rowSize: Int, columnSize: Int) {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return ([], [], [], [], [], appd.DEFAULT_ROW_NUMBER, appd.DEFAULT_COLUMN_NUMBER)
        }

        let rows = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var content = [String]()
        var location = [String]()
        var maxCol = 0
        let defaultFontSize = DEFAULT_FONTSIZE

        for (rowIndex, row) in rows.enumerated() {
            if row.isEmpty { continue } // trailing blank line from a final newline
            let fields = parseCSVRow(row)
            for (colIndex, field) in fields.enumerated() {
                if field.isEmpty { continue }
                content.append(field)
                location.append("\(colIndex + 1),\(rowIndex + 1)")
                maxCol = max(maxCol, colIndex + 1)
            }
        }

        let fontSize = [String](repeating: defaultFontSize, count: content.count)
        let fontColor = [String](repeating: "black", count: content.count)
        let bgColor = [String](repeating: "white", count: content.count)

        // Floor to the same defaults xlsx import uses, with a little headroom
        // above the actual content extent (matching GetRowSize's own +10 pad).
        let rowSize = max(appd.DEFAULT_ROW_NUMBER, rows.count + 10)
        let columnSize = max(appd.DEFAULT_COLUMN_NUMBER, maxCol + 1)

        return (content, location, fontSize, fontColor, bgColor, rowSize, columnSize)
    }

    // Minimal RFC4180-ish field splitter: handles quoted fields containing commas
    // and escaped quotes ("" inside a quoted field), which a plain
    // components(separatedBy: ",") split on the whole row would break on.
    private func parseCSVRow(_ row: String) -> [String] {
        var fields = [String]()
        var current = ""
        var insideQuotes = false
        let chars = Array(row)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if insideQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        current.append("\"")
                        i += 1
                    } else {
                        insideQuotes = false
                    }
                } else {
                    current.append(c)
                }
            } else {
                if c == "\"" {
                    insideQuotes = true
                } else if c == "," {
                    fields.append(current)
                    current = ""
                } else {
                    current.append(c)
                }
            }
            i += 1
        }
        fields.append(current)
        return fields
    }


    func SortColumnName(srcAry:[String])->[String]{
       var alphabetOnly = [String]()
       for i in 0..<srcAry.count {
           alphabetOnly.append((srcAry[i].components(separatedBy: CharacterSet.decimalDigits)).joined(separator: ""))
       }
       return uniquing(src: alphabetOnly)
    }

    func GetLastColumnInt(srcAry:[String])->Int{
       var last = 0
       for i in 0..<srcAry.count {
           if last < columnToNumber(srcAry[i])!{
               last = columnToNumber(srcAry[i])!
           }
       }
       return last + 1 //consider cell 0,0
    }



    func GetRowSize(srcAry:[String],fromMergedcells:[String])->Int{
        var numberOnly = [Int]()
    
        for i in 0..<srcAry.count {
            numberOnly.append(Int(srcAry[i].filter("0123456789.".contains))!)
        }
        
        for i in 0..<fromMergedcells.count {
            numberOnly.append(Int(fromMergedcells[i].filter("0123456789.".contains))!)
        }
        
        var maxrow = numberOnly.max()
        
        if maxrow == nil {
            maxrow = 0
        }
        
        UserDefaults.standard.set(maxrow!+10, forKey: "NEWRsize")

        return maxrow!+10

    }



    func GetExcelColumnName(columnNumber: Int) -> String
    {
        var dividend = columnNumber
        var columnName = ""
        var modulo = 0
        
        while (dividend > 0)
        {
            modulo = (dividend - 1) % 26;
            columnName = String(65 + modulo) + "," + columnName
            dividend = Int((dividend - modulo) / 26)
        }
        
        var alphabetsAry = [String]()
        alphabetsAry = columnName.components(separatedBy: ",")
        
        var fstring = ""
        for i in 0..<alphabetsAry.count {
            let a:Int! = Int(alphabetsAry[i])
            if a != nil{
                let b:UInt8 = UInt8(a)
                fstring.append(String(UnicodeScalar(b)))
            }
            
            
        }
        
        return fstring
    }

    //https://stackoverflow.com/questions/32851720/how-to-remove-special-characters-from-string-in-swift-2
    func removeSpecialCharsFromString(text: String) -> String {
       let okayChars = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLKMNOPQRSTUVWXYZ1234567890+-=.!_:")
       return text.filter {okayChars.contains($0) }
    }

    func alphabetOnlyString(text: String) -> String {
       let okayChars = Set("ABCDEFGHIJKLKMNOPQRSTUVWXYZ")
       return text.filter {okayChars.contains($0) }
    }

    func numberOnlyString(text: String) -> String {
       let okayChars = Set("1234567890")
       return text.filter {okayChars.contains($0) }
    }

    func columnToNumber(_ column: String) -> Int? {
       let uppercaseColumn = column.uppercased()
       var result = 0
       for char in uppercaseColumn {
           guard let asciiValue = char.asciiValue else {
               return nil // Return nil if the character is not valid
           }
           let intValue = Int(asciiValue) - 64 // Subtracting ASCII value of 'A' (65) gives 1 for A
           if intValue < 1 || intValue > 26 {
               return nil // Return nil if the character is not in the range A-Z
           }
           result = result * 26 + intValue
       }
       return result
    }
    
    func columnToInt(_ column: String) -> Int? {
        let uppercasedColumn = column.uppercased()
        var result = 0
        
        for scalar in uppercasedColumn.unicodeScalars {
            let asciiValue = scalar.value
            
            if asciiValue >= 65 && asciiValue <= 90 {
                result = result * 26 + Int(asciiValue - 64)
            } else {
                break
            }
        }
        
        return result > 0 ? result : nil
    }

    
    func excel_sum(src:String,cursor:String,fc:[String],fl:[String],fle:[String],fr:[String],lc:[String],ll:[String],lle:[String],lr:[String])->String{
        //merge2array
        let jc = fc + lc
        let jl = fl + ll
        let jle = fle + lle
        let jr = fr + lr
        
        //SUM(A12:D50)
        let rangeString = src.replacingOccurrences(of: "SUM(", with: "").replacingOccurrences(of: ")", with: "").replacingOccurrences(of: "=", with: "")
        
        let rangeComponents = rangeString.split(separator: ":")
        guard rangeComponents.count == 2 else {
            return "error"
        }
        
        let startCell = String(rangeComponents[0])
        let endCell = String(rangeComponents[1])
        
        //check if cursor inside the range first
        if isCellInsideRange(cell: cursor, startCell: startCell, endCell: endCell) {
            //print("\(cursor) is inside the range col,row")
            return "error"
        }
        
        if isRangeSyntaxError(cell: cursor, startCell: startCell, endCell: endCell) {
            return "error"
        }
        
        var sum: Decimal = 0
        var cnt = 0
        for (i, cell) in jl.enumerated() {
            let colnumber = cell.components(separatedBy: ",")[0]
            let rownumber = cell.components(separatedBy: ",")[1]
            let colintnumber = Int(colnumber)
            let letters = GetExcelColumnName(columnNumber: colintnumber!)
            if isCellInsideRange(cell: cell, startCell: startCell, endCell: endCell) {
                let index = "\(letters)" + rownumber
                //print("\(index) is inside the range col,row")
                if jr[i] == "error"{
                    return "error"
                }
                if Double(jr[i]) != nil{
                    if let decimalValue = Decimal(string: jr[i]) {
                        sum += decimalValue
                        cnt += 1
                    }
                }else{
                    return "error"
                }
            } else {
                //print("\(cell) is outside the range col,row")
            }
        }
        
        if cnt == 0{
            return "error"
        }
        
            return "\(sum)"
        
    }
    
    func excel_average(src:String,cursor:String,fc:[String],fl:[String],fle:[String],fr:[String],lc:[String],ll:[String],lle:[String],lr:[String])->String{
        //merge2array
        let jc = fc + lc
        let jl = fl + ll
        let jle = fle + lle
        let jr = fr + lr
        
        //SUM(A12:D50)
        let rangeString = src.replacingOccurrences(of: "AVERAGE(", with: "").replacingOccurrences(of: ")", with: "").replacingOccurrences(of: "=", with: "")
        
        let rangeComponents = rangeString.split(separator: ":")
        guard rangeComponents.count == 2 else {
            return "error"
        }
        
        let startCell = String(rangeComponents[0])
        let endCell = String(rangeComponents[1])
        
        //check if cursor inside the range first
        if isCellInsideRange(cell: cursor, startCell: startCell, endCell: endCell) {
            //print("\(cursor) is inside the range col,row")
            return "error"
        }
        
        if isRangeSyntaxError(cell: cursor, startCell: startCell, endCell: endCell) {
            return "error"
        }
        
        var sum: Decimal = 0
        var cnt: Decimal = 0
        var avg: Decimal = 0
        for (i, cell) in jl.enumerated() {
            let colnumber = cell.components(separatedBy: ",")[0]
            let rownumber = cell.components(separatedBy: ",")[1]
            let colintnumber = Int(colnumber)
            let letters = GetExcelColumnName(columnNumber: colintnumber!)
            if isCellInsideRange(cell: cell, startCell: startCell, endCell: endCell) {
                let index = "\(letters)" + rownumber
                //print("\(index) is inside the range col,row")
                if jr[i] == "error"{
                    return "error"
                }
                if Double(jr[i]) != nil{
                    if let decimalValue = Decimal(string: jr[i]) {
                        sum += decimalValue
                        cnt += 1
                        avg = sum/cnt                    }
                }else{
                    return "error"
                }
            } else {
                //print("\(cell) is outside the range col,row")
            }
        }
        
        if cnt == 0{
            return "error"
        }
        
        return "\(avg)"
        
    }
    
    func excel_min(src:String,cursor:String,fc:[String],fl:[String],fle:[String],fr:[String],lc:[String],ll:[String],lle:[String],lr:[String])->String{
        //merge2array
        let jc = fc + lc
        let jl = fl + ll
        let jle = fle + lle
        let jr = fr + lr
        
        //SUM(A12:D50)
        let rangeString = src.replacingOccurrences(of: "MIN(", with: "").replacingOccurrences(of: ")", with: "").replacingOccurrences(of: "=", with: "")
        
        let rangeComponents = rangeString.split(separator: ":")
        guard rangeComponents.count == 2 else {
            return "error"
        }
        
        let startCell = String(rangeComponents[0])
        let endCell = String(rangeComponents[1])
        
        //check if cursor inside the range first
        if isCellInsideRange(cell: cursor, startCell: startCell, endCell: endCell) {
            //print("\(cursor) is inside the range col,row")
            return "error"
        }
        
        if isRangeSyntaxError(cell: cursor, startCell: startCell, endCell: endCell) {
            return "error"
        }
        
        var items = [Double]()
        for (i, cell) in jl.enumerated() {
            let colnumber = cell.components(separatedBy: ",")[0]
            let rownumber = cell.components(separatedBy: ",")[1]
            let colintnumber = Int(colnumber)
            let letters = GetExcelColumnName(columnNumber: colintnumber!)
            if isCellInsideRange(cell: cell, startCell: startCell, endCell: endCell) {
                let index = "\(letters)" + rownumber
                //print("\(index) is inside the range col,row")
                if jr[i] == "error"{
                    return "error"
                }
                if Double(jr[i]) != nil{
                    items.append(Double(jr[i])!)
                    items.sort()//0.0,1.41,12.7
                }else{
                    return "error"
                }
            } else {
                //print("\(cell) is outside the range col,row")
            }
        }
        
        
        if let firstItem = items.first {
            return String(firstItem) // Correctly converts the Double to a String
        }
        
        return "error"
    }
    
    func excel_max(src:String,cursor:String,fc:[String],fl:[String],fle:[String],fr:[String],lc:[String],ll:[String],lle:[String],lr:[String])->String{
        //merge2array
        let jc = fc + lc
        let jl = fl + ll
        let jle = fle + lle
        let jr = fr + lr
        
        //SUM(A12:D50)
        let rangeString = src.replacingOccurrences(of: "MAX(", with: "").replacingOccurrences(of: ")", with: "").replacingOccurrences(of: "=", with: "")
        
        let rangeComponents = rangeString.split(separator: ":")
        guard rangeComponents.count == 2 else {
            return "error"
        }
        
        let startCell = String(rangeComponents[0])
        let endCell = String(rangeComponents[1])
        
        //check if cursor inside the range first
        if isCellInsideRange(cell: cursor, startCell: startCell, endCell: endCell) {
            //print("\(cursor) is inside the range col,row")
            return "error"
        }
        
        if isRangeSyntaxError(cell: cursor, startCell: startCell, endCell: endCell) {
            return "error"
        }
        
        var items = [Double]()
        for (i, cell) in jl.enumerated() {
            let colnumber = cell.components(separatedBy: ",")[0]
            let rownumber = cell.components(separatedBy: ",")[1]
            let colintnumber = Int(colnumber)
            let letters = GetExcelColumnName(columnNumber: colintnumber!)
            if isCellInsideRange(cell: cell, startCell: startCell, endCell: endCell) {
                let index = "\(letters)" + rownumber
                //print("\(index) is inside the range col,row")
                if jr[i] == "error"{
                    return "error"
                }
                if Double(jr[i]) != nil{
                    items.append(Double(jr[i])!)
                    items.sort()//0.0,1.41,12.7
                }else{
                    return "error"
                }
            } else {
                //print("\(cell) is outside the range col,row")
            }
        }
        
        
        if let lastItem = items.last {
            return String(lastItem) // Correctly converts the Double to a String
        }
        
        return "error"
    }
        
    // Function to check if a cell is inside a range
    func isCellInsideRange(cell: String, startCell: String, endCell: String) -> Bool {
        // Parse the input cell (e.g., "1,2" -> row = 1, column = 2)
        let cellComponents = cell.split(separator: ",")
        guard cellComponents.count == 2,
              let cellRow = Int(cellComponents[1]),
              let cellColumn = Int(cellComponents[0]) else {
            return false
        }
            
        // Parse the start and end cells
        let startColumnInt = ExcelHelper().columnToInt(ExcelHelper().alphabetOnlyString(text: startCell)) ?? 0
        let startRowInt = Int(ExcelHelper().numberOnlyString(text: startCell)) ?? 0
        let endColumnInt = ExcelHelper().columnToInt(ExcelHelper().alphabetOnlyString(text: endCell)) ?? 0
        let endRowInt = Int(ExcelHelper().numberOnlyString(text: endCell)) ?? 0

//        print("startColumnInt,startRowInt")
//        print(startColumnInt,startRowInt)
//        print("endColumnInt,endRowInt")
//        print(endColumnInt,endRowInt)
//        print("cellCol,cellRow")
//        print(cellColumn,cellRow)
        // Check if the cell is within the range
        return (cellColumn >= (startColumnInt) && cellColumn <= (endColumnInt)) && (cellRow >= (startRowInt) && cellRow <= (endRowInt))
        
    }
    
    // Function to check if a cell is inside a range
    func isRangeSyntaxError(cell: String, startCell: String, endCell: String) -> Bool {
        // Parse the start and end cells
        let startColumnInt = ExcelHelper().columnToInt(ExcelHelper().alphabetOnlyString(text: startCell)) ?? 0
        let startRowInt = Int(ExcelHelper().numberOnlyString(text: startCell)) ?? 0
        let endColumnInt = ExcelHelper().columnToInt(ExcelHelper().alphabetOnlyString(text: endCell)) ?? 0
        let endRowInt = Int(ExcelHelper().numberOnlyString(text: endCell)) ?? 0

        // Check if the cell is within the range
        if (startColumnInt > endColumnInt || startRowInt > endRowInt){
            return true
        }
        if (startColumnInt == 0 || startRowInt == 0){
            return true
        }
        
        
        return false
    }

}

// MARK: - Fast worksheet parsing (bypasses CoreXLSX's XMLCoder decode)
//
// CoreXLSX's `parseWorksheet(at:)` decodes the whole sheetN.xml through XMLCoder, a
// Codable-based DOM decoder that boxes every element into a node tree before Codable
// ever sees it. That's a high constant-factor cost per XML element, independent of
// how many of those elements the app actually needs. Excel routinely writes
// style-only, empty <c> elements across a sheet's whole formatted range -- a 173KB
// real-world file measured 72,930 <c> elements for only 449 cells with actual
// content/style worth resolving (see DEBUG-RESOLVE cells=449 vs.
// PERF readExcel2.containerCount), and parseWorksheet(at:) took 6.039s of a 6.458s
// total readExcel2 call decoding that.
//
// FastWorksheetParser below is a SAX-based replacement (Foundation's event-driven
// XMLParser) that extracts only the row/cell attributes and text nodes readExcel2
// actually uses, without building a DOM. It mirrors just enough of CoreXLSX's
// Cell/Worksheet/MergeCells shape (reusing CoreXLSX's own CellReference/
// ColumnReference directly -- their initializers are public) that readExcel2 needed
// only trivial changes to switch over, with a fallback to CoreXLSX's own decoder if
// the fast parse fails for any reason.

/// Text cells vs formulas. In-app `content` marks a formula only by its leading "=",
/// so text that itself starts with "=" (Excel: typed as '=abc, stored as plain text)
/// would be evaluated as a formula. Such text is kept with Excel's own escape, a
/// leading apostrophe: "=abc" in the file <-> "'=abc" in content. Text starting with
/// an apostrophe gets one more, so the round trip is exact. The apostrophe is never
/// shown in the grid and never written to the xlsx; the input bar shows it, as Excel's
/// formula bar does, and typing '=abc / '123 enters text the same way as in Excel.
enum CellText {
    /// file text -> content
    static func fromFile(_ text: String) -> String {
        (text.hasPrefix("=") || text.hasPrefix("'")) ? "'" + text : text
    }

    /// content -> text for the grid and for the xlsx (drops one leading apostrophe)
    static func toFile(_ content: String) -> String {
        content.hasPrefix("'") ? String(content.dropFirst()) : content
    }
}

struct FastCell {
    let reference: CellReference
    // Raw "t" attribute -- "s" (shared string), "str", "b", "n", "d", "e",
    // "inlineStr", or nil for a plain number. CoreXLSX's CellType enum isn't reused
    // here since readExcel2 only ever compares this against the literal "s".
    let type: String?
    let styleIndex: Int?
    var value: String?
    var formulaValue: String?
    // Text of an inline string (t="inlineStr", <is><t>...</t></is>) -- what openpyxl /
    // pandas write instead of shared strings. Without it readExcel2 showed these cells
    // as empty and row/col ops (which rebuild <sheetData> from tracked cells) deleted them.
    var inlineText: String? = nil
}

struct FastMergeCell {
    let reference: String // e.g. "A1:F1", matches CoreXLSX.MergeCell.reference
}

struct FastMergeCells {
    let items: [FastMergeCell]
}

struct FastFormatProperties {
    let defaultRowHeight: String?
}

struct FastWorksheet {
    let cells: [FastCell]
    let rowCount: Int
    let mergeCells: FastMergeCells?
    let formatProperties: FastFormatProperties?
}

final class FastWorksheetParser: NSObject, XMLParserDelegate {
    private var cells: [FastCell] = []
    private var rowCount = 0
    private var mergeCellRefs: [String] = []
    private var defaultRowHeight: String?

    private var inSheetData = false
    // Implicit-position tracking for <row>/<c> elements without an r attribute.
    private var currentRowNumber: UInt = 0
    private var lastColumnNumber = 0
    private var currentCell: FastCell?
    private var currentElement = ""
    private var textBuffer = ""
    private var inInlineString = false
    private var inPhoneticRun = false
    private var inlineBuffer = ""

    // Liveness signal for large sheets -- didEndElement's "c" case prints a
    // progress line every progressInterval cells so a slow-but-progressing
    // parse is visibly distinguishable from a genuinely stuck one in the
    // console, which the elapsed-time-only PERF prints around this call
    // can't show on their own (they only print once, when/if parse() returns).
    private var parseStartTime: CFAbsoluteTime = 0
    private let progressInterval = 250_000

    // Returns nil (rather than throwing) on any parse failure so callers can fall
    // back to CoreXLSX's own decoder instead of failing the whole sheet load.
    func parse(data: Data) -> FastWorksheet? {
        guard !data.isEmpty else { return nil }
        perfLog("PERF FastWorksheetParser.start bytes=\(data.count)")
        parseStartTime = CFAbsoluteTimeGetCurrent()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.delegate = self
        guard parser.parse() else {
            perfLog("PERF FastWorksheetParser.parseFailed: \(parser.parserError?.localizedDescription ?? "unknown") line=\(parser.lineNumber) col=\(parser.columnNumber) cellsSoFar=\(cells.count) rowCount=\(rowCount)")
            return nil
        }

        // A well-formed XML doc with rows but zero cells almost certainly means the
        // producer used element names/namespacing this parser doesn't recognize
        // (e.g. prefixed tags) rather than a genuinely cell-less sheet -- don't trust
        // a silently-empty result, let the caller fall back to CoreXLSX's decoder.
        if rowCount > 0 && cells.isEmpty {
            perfLog("PERF FastWorksheetParser.emptyCellsGuard: rowCount=\(rowCount) cells=0")
            return nil
        }

        return FastWorksheet(
            cells: cells,
            rowCount: rowCount,
            mergeCells: mergeCellRefs.isEmpty
                ? nil
                : FastMergeCells(items: mergeCellRefs.map { FastMergeCell(reference: $0) }),
            formatProperties: FastFormatProperties(defaultRowHeight: defaultRowHeight)
        )
    }

    // Mirrors CellReference's own Decodable init (column letters + row number split
    // at the last letter), just without going through a Decoder. Also returns the
    // 1-based column number (ColumnReference.intValue is internal to CoreXLSX), which
    // the implicit-position tracking below needs.
    private func parseCellReference(_ ref: String) -> (CellReference, Int)? {
        guard let lastLetterIndex = ref.lastIndex(where: { $0.isLetter }) else { return nil }
        let separatorIndex = ref.index(after: lastLetterIndex)
        let letters = ref[..<separatorIndex]
        guard let column = ColumnReference(letters) else { return nil }
        guard let row = UInt(ref[separatorIndex...]) else { return nil }
        var columnNumber = 0
        for scalar in letters.unicodeScalars {
            let v = Int(scalar.value)
            columnNumber = columnNumber * 26 + ((v >= 97 ? v - 32 : v) - 64)
        }
        return (CellReference(column, row), columnNumber)
    }

    private static func columnLetters(_ number: Int) -> String {
        var n = number
        var scalars: [Character] = []
        while n > 0 {
            let r = (n - 1) % 26
            scalars.insert(Character(UnicodeScalar(UInt8(65 + r))), at: 0)
            n = (n - 1) / 26
        }
        return String(scalars)
    }

    // Element names are matched without any namespace prefix: some producers write
    // the whole sheet as <x:worksheet><x:sheetData><x:row><x:c>... (legal OOXML --
    // the prefix is just bound to the spreadsheetml namespace), which with
    // shouldProcessNamespaces=false would otherwise match none of the cases below
    // and load as an empty sheet (LibreOffice corpus tdf122336.xlsx). Unprefixed
    // names -- the overwhelmingly common case -- return without allocating.
    @inline(__always) private static func localName(_ qualified: String) -> String {
        guard let colon = qualified.lastIndex(of: ":") else { return qualified }
        return String(qualified[qualified.index(after: colon)...])
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let elementName = Self.localName(elementName)
        currentElement = elementName
        switch elementName {
        case "sheetData":
            inSheetData = true
        case "row":
            if inSheetData {
                rowCount += 1
                // <row r> is optional in the spec: absent means "previous row + 1".
                currentRowNumber = attributeDict["r"].flatMap { UInt($0) } ?? currentRowNumber + 1
                lastColumnNumber = 0
            }
        case "c":
            guard inSheetData else {
                currentCell = nil
                return
            }
            // <c r> is optional too: absent means "the column after the previous
            // cell in this row". Previously such cells were silently dropped
            // (LibreOffice corpus row-index-1-based.xlsx lost 2 of 4 values).
            let ref: CellReference
            if let refString = attributeDict["r"], let parsed = parseCellReference(refString) {
                ref = parsed.0
                lastColumnNumber = parsed.1
                currentRowNumber = parsed.0.row
            } else if currentRowNumber > 0,
                      let column = ColumnReference(Self.columnLetters(lastColumnNumber + 1)) {
                lastColumnNumber += 1
                ref = CellReference(column, currentRowNumber)
            } else {
                currentCell = nil
                return
            }
            let styleIndex = attributeDict["s"].flatMap { Int($0) }
            currentCell = FastCell(reference: ref, type: attributeDict["t"], styleIndex: styleIndex, value: nil, formulaValue: nil)
        case "v", "f":
            textBuffer = ""
        case "is":
            inInlineString = true
            inlineBuffer = ""
        case "rPh":
            // phonetic (furigana) runs carry their own <t>, which isn't cell text
            inPhoneticRun = true
        case "t":
            textBuffer = ""
        case "mergeCell":
            if let ref = attributeDict["ref"] {
                mergeCellRefs.append(ref)
            }
        case "sheetFormatPr":
            defaultRowHeight = attributeDict["defaultRowHeight"]
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard currentElement == "v" || currentElement == "f" || (currentElement == "t" && inInlineString) else { return }
        textBuffer += string
    }

    // XMLParser routes <![CDATA[...]]> content here instead of foundCharacters --
    // some non-Excel producers wrap <v>/<f> text in CDATA (e.g. formula text with
    // "<" or "&"), so without this a CDATA-wrapped value would silently parse as
    // empty instead of erroring.
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard currentElement == "v" || currentElement == "f" || (currentElement == "t" && inInlineString) else { return }
        textBuffer += String(data: CDATABlock, encoding: .utf8) ?? ""
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch Self.localName(elementName) {
        case "v":
            currentCell?.value = textBuffer
        case "f":
            // Self-closing shared-formula follow-on cells (<f t="shared" si="3"/>)
            // have no text -- keep formulaValue nil so callers fall back to the
            // cell's computed <v> value, matching CoreXLSX's prior behavior.
            currentCell?.formulaValue = textBuffer.isEmpty ? nil : textBuffer
        case "t":
            if inInlineString && !inPhoneticRun {
                inlineBuffer += textBuffer
            }
        case "rPh":
            inPhoneticRun = false
        case "is":
            currentCell?.inlineText = inlineBuffer
            inInlineString = false
        case "c":
            if let cell = currentCell {
                cells.append(cell)
                if cells.count % progressInterval == 0 {
                    perfLog(String(format: "PERF FastWorksheetParser.progress: cells=%d elapsed=%.3fs", cells.count, CFAbsoluteTimeGetCurrent() - parseStartTime))
                }
            }
            currentCell = nil
        case "sheetData":
            inSheetData = false
        default:
            break
        }
    }
}

// Tolerant replacement for CoreXLSX's parseWorkbooks / parseWorksheetPathsAndNames /
// parseWorksheetPaths, which decode every .rels entry through a closed
// Relationship.SchemaType enum: a single relationship type CoreXLSX doesn't list
// (sheetMetadata from Excel 365 dynamic arrays, rdRichValue* from in-cell pictures,
// vbaProject, xmlMaps, Strict-OOXML purl.oclc.org types, ...) throws for the whole
// file, and readExcel2 then silently loads nothing -- 27 of 304 LibreOffice corpus
// files. CoreXLSX also didn't resolve a worksheet target against the workbook's
// folder when _rels/.rels pointed at "/xl/workbook.xml" (absolute, which OPC
// allows), returning "worksheets/sheet1.xml" -- not an archive entry (tdf139934).
// Here relationship types are matched by suffix and unknown ones are ignored, and
// every target is resolved to a real archive entry path (no leading "/").
// Shared strings / styles / worksheet decoding still go through CoreXLSX -- those
// read fixed part paths and never touch relationships.
struct XlsxWorkbookIndex {
    enum IndexError: Error {
        case notAnArchive
        case missingWorkbook
    }

    struct Sheet {
        let name: String
        let sheetId: String?
        // Archive entry path of the worksheet part; nil for chartsheets/dialog
        // sheets or a relationship whose target isn't in the archive.
        let worksheetPath: String?
    }

    let workbookPath: String
    // Every <sheet> in workbook.xml, in tab order.
    let sheets: [Sheet]

    // Worksheets only, in tab order -- what callers of
    // parseWorksheetPathsAndNames actually needed.
    var worksheets: [(name: String, path: String)] {
        sheets.compactMap { s in s.worksheetPath.map { (name: s.name, path: $0) } }
    }

    init(xlsxPath: String) throws {
        guard let archive = Archive(url: URL(fileURLWithPath: xlsxPath), accessMode: .read) else {
            throw IndexError.notAnArchive
        }
        try self.init(archive: archive)
    }

    init(archive: Archive) throws {
        // OPC part names are case-insensitive; map lowercased -> actual entry path
        // so a rels target that differs only in case still resolves.
        var entries = [String: String]()
        for entry in archive {
            entries[entry.path.lowercased()] = entry.path
        }
        func existing(_ path: String) -> String? { entries[path.lowercased()] }
        func read(_ path: String) -> Data? {
            guard let actual = existing(path), let entry = archive[actual] else { return nil }
            var data = Data()
            _ = try? archive.extract(entry, skipCRC32: true) { data += $0 }
            return data
        }

        let rootRels = read("_rels/.rels").map { Self.relationships(in: $0, baseDir: "") } ?? []
        guard let workbookPath = rootRels.first(where: { Self.type($0.type, is: "officeDocument") }).flatMap({ existing($0.target) })
                ?? existing("xl/workbook.xml"),
              let workbookData = read(workbookPath) else {
            throw IndexError.missingWorkbook
        }
        self.workbookPath = workbookPath

        let workbookDir = (workbookPath as NSString).deletingLastPathComponent
        let relsPath = (workbookDir.isEmpty ? "" : workbookDir + "/") + "_rels/" + (workbookPath as NSString).lastPathComponent + ".rels"
        var worksheetTargetById = [String: String]()
        for rel in read(relsPath).map({ Self.relationships(in: $0, baseDir: workbookDir) }) ?? []
        where Self.type(rel.type, is: "worksheet") {
            if let actual = existing(rel.target) { worksheetTargetById[rel.id] = actual }
        }

        let collector = ElementCollector(wanted: ["sheet"])
        collector.parse(workbookData)
        sheets = collector.found.compactMap { attrs in
            guard let name = attrs["name"] else { return nil }
            // r:id -- the prefix is whatever the file bound the relationships
            // namespace to, so match any "<prefix>:id".
            let relId = attrs.first { $0.key.hasSuffix(":id") }?.value
            return Sheet(name: name, sheetId: attrs["sheetId"],
                         worksheetPath: relId.flatMap { worksheetTargetById[$0] })
        }
    }

    // "http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet",
    // Strict "http://purl.oclc.org/ooxml/officeDocument/relationships/worksheet", and
    // lowercase "officedocument" variants all end in "/relationships/<kind>".
    private static func type(_ type: String, is kind: String) -> Bool {
        type.lowercased().hasSuffix("/relationships/" + kind.lowercased())
    }

    private static func relationships(in data: Data, baseDir: String) -> [(id: String, type: String, target: String)] {
        let collector = ElementCollector(wanted: ["Relationship"])
        collector.parse(data)
        return collector.found.compactMap { attrs in
            guard let id = attrs["Id"], let type = attrs["Type"], let target = attrs["Target"],
                  attrs["TargetMode"] != "External" else { return nil }
            return (id, type, resolve(target, baseDir: baseDir))
        }
    }

    // Resolves a relationship target to an archive entry path: absolute targets
    // ("/xl/worksheets/sheet1.xml") from the package root, relative ones from the
    // source part's folder; "." / ".." segments and %-escapes normalised.
    static func resolve(_ target: String, baseDir: String) -> String {
        let decoded = target.removingPercentEncoding ?? target
        var parts: [Substring] = decoded.hasPrefix("/") ? [] : baseDir.split(separator: "/")
        for segment in decoded.split(separator: "/") {
            if segment == "." { continue }
            if segment == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
            parts.append(segment)
        }
        return parts.joined(separator: "/")
    }

    // Collects the attributes of every element with a wanted (prefix-stripped) name.
    private final class ElementCollector: NSObject, XMLParserDelegate {
        let wanted: Set<String>
        var found: [[String: String]] = []
        init(wanted: Set<String>) { self.wanted = wanted }

        func parse(_ data: Data) {
            let parser = XMLParser(data: data)
            parser.shouldProcessNamespaces = false
            parser.delegate = self
            parser.parse()
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
            if wanted.contains(local) { found.append(attributeDict) }
        }
    }
}





// Values-only xlsx read for Playground's "Open File": each cell's text as displayed
// (formula cells use the result Excel cached in the file, since Playground's evaluator
// doesn't support most Excel functions), no styles / merges / sizes. Unlike readExcel2
// it touches no AppDelegate state and writes no sheetN.xml cache files, so importing
// can't disturb the workbook Spreadsheet / Form Fill mode has loaded.
extension ExcelHelper {
    // Sheets in workbook (tab) order.
    /// readExcel2 picks a sheet by file name ("sheet\(wsIndex).xml"), so a remembered
    /// index from a previously open workbook (lastWsSheetIndex_vc/_ff) can point at a
    /// part this file doesn't have -- which loaded an empty grid. Returns wsIndex when
    /// it exists, else the first tab's sheetN number, else 1.
    func validSheetIndex(_ wsIndex: Int, path: String) -> Int {
        guard !path.isEmpty, path.lowercased().hasSuffix(".xlsx") else { return wsIndex }
        let numbers: [Int] = xlsxSheetList(path: path).compactMap { sheet in
            let name = (sheet.path as NSString).lastPathComponent
            guard name.hasPrefix("sheet"), name.hasSuffix(".xml") else { return nil }
            return Int(name.dropFirst(5).dropLast(4))
        }
        if numbers.isEmpty || numbers.contains(wsIndex) { return wsIndex }
        return numbers.first ?? 1
    }

    func xlsxSheetList(path: String) -> [(name: String, path: String)] {
        // XlsxWorkbookIndex, not CoreXLSX's parseWorkbooks: see its doc comment. It
        // also returns real tab order (CoreXLSX listed sheets in .rels order).
        (try? XlsxWorkbookIndex(xlsxPath: path))?.worksheets ?? []
    }

    // `location` uses the grid's "col,row" format (A1 = "1,1"). Pure; safe off the main thread.
    func readXlsxValues(path: String, sheetPath: String) -> (content: [String], location: [String], maxRow: Int, maxColumn: Int)? {
        guard let file = XLSXFile(filepath: path),
              let archive = Archive(url: URL(fileURLWithPath: path), accessMode: .read) else { return nil }
        // same leading-"/" normalisation as readExcel2 (openpyxl writes "/xl/worksheets/...")
        let archivePath = sheetPath.hasPrefix("/") ? String(sheetPath.dropFirst()) : sheetPath
        guard let entry = archive[archivePath] else { return nil }
        var xml = Data()
        _ = try? archive.extract(entry, skipCRC32: true) { xml += $0 }
        guard let sheet = FastWorksheetParser().parse(data: xml) else { return nil }
        let sharedStrings = (try? file.parseSharedStrings()) ?? nil

        var content: [String] = []
        var location: [String] = []
        var maxRow = 0
        var maxColumn = 0
        for cell in sheet.cells {
            // inline strings keep their text in <is><t>, not <v>
            guard let raw = cell.type == "inlineStr" ? cell.inlineText : cell.value else { continue }
            let text: String
            switch cell.type {
            case "s"?:
                guard let i = Int(raw), let items = sharedStrings?.items, i >= 0, i < items.count else { continue }
                text = items[i].text ?? items[i].richText.compactMap { $0.text }.joined()
            case "b"?:
                text = raw == "1" ? "TRUE" : "FALSE"
            case "e"?:
                continue
            default:
                text = raw
            }
            guard !text.isEmpty, let column = columnToInt(cell.reference.column.value) else { continue }
            let row = Int(cell.reference.row)
            content.append(text)
            location.append("\(column),\(row)")
            maxRow = max(maxRow, row)
            maxColumn = max(maxColumn, column)
        }
        return (content, location, maxRow, maxColumn)
    }
}
