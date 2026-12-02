//
//  ReadWriteJSON.swift
//  MultiDirectionCollectionView
//
//  Created by yujin on 2020/05/09.
//  Copyright © 2020 Credera. All rights reserved.
//

import Foundation
import UIKit

class ReadWriteJSON {


    var content = [String]()
    var location = [String]()
    var fontsize = [String]()
    var fontcolor = [String]()
    var bgcolor = [String]()
    // Raw per-cell style index (Cell.styleIndex / the "s" attribute -- position into
    // xl/styles.xml's cellXfs table), "" when a cell has no explicit style. Actual
    // font/fill/border/alignment resolution from this index happens app-side using
    // Service.testExtractStyle's tables, not at import time -- see ExcelHelper.readExcel2.
    var styleId = [String]()
    // Raw <f>...</f> fragment per cell (see ExcelHelper.parseCellFormulaFragments),
    // "" for a cell with no formula. Passed straight back out on save instead
    // of being reconstructed, so Excel's shared-formula compression survives
    // a range operation intact.
    var formulaXml = [String]()
    var rowsize = Int()
    var columnsize = Int()
    var customcellWidth = [Double]()
    var customcellHeight = [Double]()
    var ccwLocation = [Int]()
    var cchLocation = [Int]()
    var formulaResult = [String]()
    
    // xlsx sheets no longer get a JSON file on disk. The .xlsx is the working
    // copy and is re-parsed on every open, and the sheetN.xml JSON written on
    // open (~2.3s for a 1.4M-cell sheet on an iPad 7) and rewritten on every
    // edit was overwritten by the next open before anything read it. readExcel2
    // now hands its parsed dictionary straight to the readJsonFile(title:) that
    // loadExcelSheet's isExcelSheetData does next, without writing it. Used at
    // most once. CSV ("csv_sheet1") still uses the file: there it IS the
    // working copy.
    private struct ImmediateReadHandOff {
        let path: String
        let dict: [String: Any]
    }
    private static var immediateReadHandOff: ImmediateReadHandOff?
    private static let handOffLock = NSLock()

    private func jsonFilePath(title: String) -> URL {
        var filePath = getDocumentsDirectory().appendingPathComponent("/" + title)
        if filePath.pathExtension != "xml" {
            filePath.appendPathExtension("xml")
        }
        return filePath
    }

    // Hands `source` to the next readJsonFile(title:) without writing a file.
    // A leftover file from an older version is deleted, so nothing can read a
    // stale copy of the sheet.
    func handOffWithoutSaving(source: Dictionary<String, Any>, title: String) {
        let filePath = jsonFilePath(title: title)
        if FileManager.default.fileExists(atPath: filePath.path) {
            deleteJsonFile(title: title)
        }
        ReadWriteJSON.handOffLock.lock()
        ReadWriteJSON.immediateReadHandOff = ImmediateReadHandOff(path: filePath.path, dict: source)
        ReadWriteJSON.handOffLock.unlock()
    }

    private func takeHandOff(path: String) -> [String: Any]? {
        ReadWriteJSON.handOffLock.lock()
        defer { ReadWriteJSON.handOffLock.unlock() }
        guard let handOff = ReadWriteJSON.immediateReadHandOff, handOff.path == path else { return nil }
        ReadWriteJSON.immediateReadHandOff = nil
        return handOff.dict
    }

    //https://stackoverflow.com/questions/28768015/how-to-save-an-array-as-a-json-file-in-swift
    func saveJsonFile(source:Dictionary<String, Any>, title :String){
        let __saveJsonFileStart = CFAbsoluteTimeGetCurrent()
        let pathDirectory = getDocumentsDirectory()
        
        //checking /sub root folder existance
        if FileManager.default.fileExists(atPath: pathDirectory.path){
           
        }else{
            do{
                try? FileManager().createDirectory(at: pathDirectory, withIntermediateDirectories: true)
                print("/json/sub folder created")
            }
        }
        
        
        
        var filePath = pathDirectory.appendingPathComponent("/" + title)
        if filePath.pathExtension != "xml" {
            filePath.appendPathExtension("xml")
        }
        var datedata = Date()
        
        //let jsonString = NSString(data: jsonData, encoding: String.Encoding.utf8.rawValue)
        
        let __overwriteCheckStart = CFAbsoluteTimeGetCurrent()
        do {
                //let fileURLs = try FileManager.default.contentsOfDirectory(at: pathDirectory, includingPropertiesForKeys: nil)
                if FileManager.default.fileExists(atPath: filePath.path){
                    let attr = try FileManager.default.attributesOfItem(atPath: filePath.path)
                    datedata = attr[FileAttributeKey.modificationDate] as! Date //modificationDate

                    deleteJsonFile(title: title)
                    print("json overwritten ")
                }

        } catch {
            print("Failed to write JSON data: \(error.localizedDescription)")
        }
        perfLog(String(format: "PERF saveJsonFile.overwriteCheck: %.3fs", CFAbsoluteTimeGetCurrent() - __overwriteCheckStart))

        let __serializeWriteStart = CFAbsoluteTimeGetCurrent()
        do{
             try! JSONSerialization.data(withJSONObject: source).write(to: filePath)
            print("savedJson",filePath)

        }
        perfLog(String(format: "PERF saveJsonFile.serializeAndWrite: %.3fs", CFAbsoluteTimeGetCurrent() - __serializeWriteStart))

        let __setAttributesStart = CFAbsoluteTimeGetCurrent()
        do {
            //https://stackoverflow.com/questions/33846694/setting-file-attributes-in-swift
            //https://stackoverflow.com/questions/13497500/retrieve-file-creation-or-modification-date/13516795

            let attributes = [
                FileAttributeKey.modificationDate : datedata
            ]
            try FileManager.default.setAttributes(attributes, ofItemAtPath: filePath.path)
//            print("setdate",datedata)

            //
            let attr = try FileManager.default.attributesOfItem(atPath: filePath.path)
            let check = attr[FileAttributeKey.creationDate] as! Date //modificationDate
//            print("setdate-check",check)
        } catch {
            print(error)
        }
        perfLog(String(format: "PERF saveJsonFile.setAttributes: %.3fs", CFAbsoluteTimeGetCurrent() - __setAttributesStart))

        // A real write supersedes any pending hand-off for the same file.
        _ = takeHandOff(path: filePath.path)
        perfLog(String(format: "PERF saveJsonFile.total: %.3fs title=%@", CFAbsoluteTimeGetCurrent() - __saveJsonFileStart, title))
    }
    
    // https://stackoverflow.com/questions/28768015/how-to-save-an-array-as-a-json-file-in-swift
    // https://stackoverflow.com/questions/26386093/array-from-dictionary-keys-in-swift
    //func readJsonFIle()-> ([String],[String]) {
    func readJsonFile(title:String)->Bool {
        let pathDirectory = getDocumentsDirectory()
        var filePath = pathDirectory.appendingPathComponent("/" + title)//title:shee1,sheet2,sheet3...
        if filePath.pathExtension != "xml" {
            filePath.appendPathExtension("xml")
        }
        let fileManager = FileManager.default
        print("readFile",filePath)
        let handedOff = takeHandOff(path: filePath.path)
        if handedOff != nil || fileManager.fileExists(atPath: filePath.path){
            
            do {
                let dict: Dictionary<String, Any>?
                if let handedOff = handedOff {
                    perfLog("PERF readJsonFile: used in-memory sheet data (no JSON file)")
                    dict = handedOff
                } else {
                    let data = try Data(contentsOf: filePath, options: [])
                    dict = try JSONSerialization.jsonObject(with: data, options: []) as? Dictionary<String, Any>
                }

                for (key, value) in dict! {
                    // access all key / value pairs in dictionary
                    switch key {
                    case "content":
                        content = value as! [String]
                        break
                    case "location":
                        location = value as! [String]
                        break
                    case "fontsize":
                        fontsize = value as! [String]
                        break
                    case "fontcolor":
                        fontcolor = value as! [String]
                        break
                    case "bgcolor":
                        bgcolor = value as! [String]
                        break
                    case "styleId":
                        styleId = value as! [String]
                        break
                    case "formulaXml":
                        formulaXml = value as! [String]
                        break
                    case "rowsize":
                        rowsize = value as! Int
                        break
                    case "columnsize":
                        columnsize = value as! Int
                        break
                    case "customcellWidth":
                        customcellWidth = value as! [Double]
                        break
                    case "customcellHeight":
                        customcellHeight = value as! [Double]
                        break
                    case "ccwLocation":
                        ccwLocation = value as! [Int]
                        break
                    case "cchLocation":
                        cchLocation = value as! [Int]
                        break

                    default:
                        break
                    }
                }
                // saveuserAll() used to re-dump the just-read location/content/etc
                // (up to 1.4M entries for a large sheet) straight into UserDefaults on
                // every single sheet load -- nothing in the three active view
                // controllers ever reads those keys back (only orphaned legacy
                // screens do: CalcViewController, SearchController, StyleReadFile,
                // SharedReadFile, inDevViewController -- none reachable from the
                // current app flow), so this was pure dead weight, and for a large
                // sheet it's the actual source of the ">= 4MB in NSUserDefaults" OS
                // warning plus a multi-second, multi-hundred-MB hit on every load.
                return true

            } catch {
                print(error)
            }
        }
        return false
        
    }
    
    func readJsonForSheet(title:String)->([String],[String],[String],[String]) {
            var file_content = [String]()
            var file_content_location = [String]()
            var file_formula_result = [String]()
            var input_order = [String]()
           
           let pathDirectory = getDocumentsDirectory()
        var filePath = pathDirectory.appendingPathComponent("/" + title)
            if filePath.pathExtension != "xml" {
                filePath.appendPathExtension("xml")
            }
           let fileManager = FileManager.default
           if fileManager.fileExists(atPath: filePath.path){
               
               do {
                   let data = try Data(contentsOf: filePath, options: [])
                   let dict = try JSONSerialization.jsonObject(with: data, options: []) as? Dictionary<String, Any>

                   for (key, value) in dict! {
                       // access all key / value pairs in dictionary
                       switch key {
                       case "content":
                           file_content = value as! [String]
                           break
                       case "location":
                           file_content_location = value as! [String]
                           break
                       case "formulaResult":
                            file_formula_result = value as! [String]
                            break
                        case "inputOrder":
                            input_order = value as! [String]
                            break
                  
                       default:
                           break
                       }
                   }
                   
               } catch {
                   print(error)
               }
           }
           return (file_content,file_content_location,file_formula_result,input_order)
       }
    
    func old_readJsonForSheet(title:String)->([String],[String],[String],[String]) {
            var file_content = [String]()
            var file_content_location = [String]()
            var file_formula_result = [String]()
            var input_order = [String]()
           
           let pathDirectory = getDocumentsDirectory()
           let filePath = pathDirectory.appendingPathComponent("/" + title)
           let fileManager = FileManager.default
           if fileManager.fileExists(atPath: filePath.path){
               
               do {
                   let data = try Data(contentsOf: filePath, options: [])
                   let dict = try JSONSerialization.jsonObject(with: data, options: []) as? Dictionary<String, Any>

                   for (key, value) in dict! {
                       // access all key / value pairs in dictionary
                       switch key {
                       case "content":
                           file_content = value as! [String]
                           break
                       case "location":
                           file_content_location = value as! [String]
                           break
                       case "formulaResult":
                            file_formula_result = value as! [String]
                            break
                        case "inputOrder":
                            input_order = value as! [String]
                            break
                  
                       default:
                           break
                       }
                   }
                   
               } catch {
                   print(error)
               }
           }
           return (file_content,file_content_location,file_formula_result,input_order)
       }
    
    func fileModificationDate(url: URL) -> Date? {
        do {
            let attr = try FileManager.default.attributesOfItem(atPath: url.path)
            return attr[FileAttributeKey.modificationDate] as? Date
        } catch {
            return nil
        }
    }
    
    func deleteJsonFile(title :String){
        print("Delete")
        let pathDirectory = getDocumentsDirectory()
       
        var filePath = pathDirectory.appendingPathComponent("/" + title)
        if filePath.pathExtension != "xml" {
            filePath.appendPathExtension("xml")
        }
        //let jsonString = NSString(data: jsonData, encoding: String.Encoding.utf8.rawValue)
        
        do {
            //let fileURLs = try FileManager.default.contentsOfDirectory(at: pathDirectory, includingPropertiesForKeys: nil)
            if FileManager.default.fileExists(atPath: filePath.path){
                try FileManager.default.removeItem(at: filePath)
            }
        } catch {
            print("Failed to delete JSON data: \(error.localizedDescription)")
        }
    }
    
    
    func getDocumentsDirectory() -> URL {
        let paths = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        
        
        do
        {
            if FileManager.default.fileExists(atPath: paths[0].appendingPathComponent("sub/").path){
              
            }else{
                print("json/ recreate")
                try FileManager.default.createDirectory(at: paths[0].appendingPathComponent("sub/"), withIntermediateDirectories: true, attributes: nil)
            }
        }
        catch let error as NSError
        {
            print("Unable to create directory \(error.debugDescription)")
        }
       
//        print("JSONFOLDER",paths[0].appendingPathComponent("sub/"))
        return paths[0].appendingPathComponent("sub/")
    }
    
    func saveuserAll() {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        
        let defaults = UserDefaults.standard
        defaults.set(location, forKey: "NEWTMLOCATION")
        defaults.set(content, forKey: "NEWTMCONTENT")
        defaults.set(columnsize, forKey: "NEWCsize")
        defaults.set(rowsize, forKey: "NEWRsize")
        defaults.set(bgcolor, forKey: "NEWTMBGCOLOR")
        defaults.set(fontcolor, forKey: "NEWTMTCOLOR")
        defaults.set(fontsize, forKey: "NEWTMSIZE")

        appd.customSizedWidth = customcellWidth
        defaults.set(appd.customSizedWidth, forKey: "NEW_CELL_WIDTH")

        appd.cswLocation = ccwLocation
        defaults.set(appd.cswLocation, forKey: "NEW_CELL_WIDTH_LOCATION")

        appd.customSizedHeight = customcellHeight
        defaults.set(appd.customSizedHeight, forKey: "NEW_CELL_HEIGHT")

        appd.cshLocation = cchLocation
        defaults.set(appd.cshLocation, forKey: "NEW_CELL_HEIGHT_LOCATION")

        print("saved on userdefault")
    }
    
    
    
    func titleJsonFile()->[String]{
        let pathDirectory = getDocumentsDirectory()
        try? FileManager().createDirectory(at: pathDirectory, withIntermediateDirectories: true)

            //You are my hero bro https://stackoverflow.com/questions/33032293/swift-2-ios-get-file-list-sorted-by-creation-date-more-concise-solution
            var directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
//            directory.appendPathComponent("sub/")
            if let urlArray = try? FileManager.default.contentsOfDirectory(at: pathDirectory,
                                                                           includingPropertiesForKeys: [.contentModificationDateKey],
                                                                           options:.skipsHiddenFiles) {
           
                
                return urlArray.map { url in
                    (url.lastPathComponent, (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date.distantPast)
                    }
                    .sorted(by: { $0.1 > $1.1 }) // sort descending modification dates
                    .map { $0.0 } // extract file names
                
            } else {
                return []
            }

    }
    
    func readJsonFIle(title:String) {
        let pathDirectory = getDocumentsDirectory()
        let filePath = pathDirectory.appendingPathComponent("/" + title)
        let fileManager = FileManager.default
        print("readFile",filePath)
        if fileManager.fileExists(atPath: filePath.path){
            
            do {
                let data = try Data(contentsOf: filePath, options: [])
                let dict = try JSONSerialization.jsonObject(with: data, options: []) as? Dictionary<String, Any>

                for (key, value) in dict! {
                    // access all key / value pairs in dictionary
                    switch key {
                    case "content":
                        content = value as! [String]
                        break
                    case "location":
                        location = value as! [String]
                        break
                    case "fontsize":
                        fontsize = value as! [String]
                        break
                    case "fontcolor":
                        fontcolor = value as! [String]
                        break
                    case "bgcolor":
                        bgcolor = value as! [String]
                        break
                    case "styleId":
                        styleId = value as! [String]
                        break
                    case "formulaXml":
                        formulaXml = value as! [String]
                        break
                    case "rowsize":
                        rowsize = value as! Int
                        break
                    case "columnsize":
                        columnsize = value as! Int
                        break
                    case "customcellWidth":
                        customcellWidth = value as! [Double]
                        break
                    case "customcellHeight":
                        customcellHeight = value as! [Double]
                        break
                    case "ccwLocation":
                        ccwLocation = value as! [Int]
                        break
                    case "cchLocation":
                        cchLocation = value as! [Int]
                        break
                    
                    default:
                        break
                    }
                }
                // saveuserAll() removed here too -- see readJsonFile()'s comment above.

            } catch {
                print(error)
            }
        }

    }
}
