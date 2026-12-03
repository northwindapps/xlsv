//
//  service.swift
//  xmlProject
//
//  Created by yujin on 2020/10/21.
//  Copyright © 2020 yujin. All rights reserved.
//

import Foundation
import Zip
import SWXMLHash
import SwiftyXMLParser

class Service {
    var sheetNumber:Int
    var stringContents:[String]
    
    var locations:[String]
    
    var sheetIdx:[Int]
    
    var customFileName:String
    
    var formulaContens:[String]
    
    var siElementCount: Int = 0
    // Set by a successful flushPendingEditsToXlsx: the new `s=` (xf index) each
    // restyled cell was written with, per sheet -- only sheets whose XML was
    // actually written. Callers copy these into their in-memory cellStyleId.
    var lastStyleOverrides: [Int: [String: Int]] = [:]

    init(imp_sheetNumber:Int,imp_stringContents:[String],imp_locations:[String],imp_idx:[Int],imp_fileName:String,imp_formula:[String]) {
        
        sheetNumber = imp_sheetNumber
        stringContents = imp_stringContents
        locations = imp_locations
        sheetIdx = imp_idx
        customFileName = imp_fileName
        formulaContens = imp_formula
        
        //MinmumSheet number check
        if sheetNumber < 3{
            sheetNumber = 3
        }
        
    }
    
    func export(){
        FileManager.default.deleteWorksheets()
              let semaphore = DispatchSemaphore(value: 1)
              DispatchQueue.global().async {
                  
                let adp = Adapter(imp_content: self.stringContents, imp_location: self.locations, imp_sheetIdx: self.sheetIdx, imp_sheetSize:self.sheetNumber,imp_formula:self.formulaContens)
              
                  var temp_ary = [String]()
                  var temp_string = ""
                  (temp_ary,temp_string) = adp.createContentArys()
                  
                  Styles().export()
              
                  Theme().export()
              
                  Rels().export()
              
                  App().export()
              
                  Core().export()
                  
                  XlRels().export(sheetSize: self.sheetNumber)
              
                  ContentType().export(sheetSize: self.sheetNumber)
              
                  Workbook().export(sheetSize: self.sheetNumber)
              
                  Sharedstring(imp_sharedString: temp_string).export(sheetSize: self.sheetNumber)
                  
                  Sheet(imp_sheetContents: temp_ary).export(sheetSize: self.sheetNumber)
                  
                  semaphore.wait()
                  sleep(5)
                  semaphore.signal()
                  print("Finished")
                  
              }
              

         //zip folder here
         DispatchQueue.global().async {
          semaphore.wait()
            sleep(5)
            self.writeXlsxSandBox(path: (FileManager.default.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Documents"))!,fileName: self.customFileName)
         }
         semaphore.signal()
        
        
    }
    
    //making now style
    func testExtractStyle(url:URL? = nil)->String?{
        if let url2 = url{
            var modifiedPartNum = 0
            do{
            let xmlData = try Data(contentsOf: url2)
            
                let parser = XMLParser(data: xmlData)
                // Set XMLParserDelegate
                let delegate = CustomXMLParserDelegate()
                parser.delegate = delegate
                
                var patternFound = false
                // Start parsing
                if parser.parse() {
                    // Retrieve the extracted part
                    let extractedPart = delegate.extractedPart
                    //print(extractedPart)
                }
                
                //regular expression
                var xmlString = (try? String(contentsOf: url2)).map(Service.unprefixedSpreadsheetML)
                if (xmlString != nil){
                    let generalNumFmt = "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/>"
                    
                    if !xmlString!.contains(generalNumFmt) {
                        xmlString! = xmlString!.replacingOccurrences(of: "</cellXfs>", with: generalNumFmt + "</cellXfs>")
                        modifiedPartNum += 1
                    }
                    
                    
                    //edit it first. append numFmtId 14 Date
                    let dateNumFmt = "<xf numFmtId=\"14\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/>"
                    
                    if !xmlString!.contains(dateNumFmt) {
                        xmlString! = xmlString!.replacingOccurrences(of: "</cellXfs>", with: dateNumFmt + "</cellXfs>")
                        modifiedPartNum += 1
                    }
                    
                    let timeNumFmt = "<xf numFmtId=\"20\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/>"
                    
                    if !xmlString!.contains(timeNumFmt) {
                        xmlString! = xmlString!.replacingOccurrences(of: "</cellXfs>", with: timeNumFmt + "</cellXfs>")
                        modifiedPartNum += 1
                    }
                    
                    
                    
                    let xml = XMLHash.parse(xmlString!)
                    let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                    // Not well-formed / empty styles.xml: nothing to index (and every
                    // xml.children.first! below would crash).
                    guard xml.children.first != nil else { return xmlString }

                    var numFmts = [String]()
                    var formatCodes = [String]()
                    // Assuming `xml` is your XML object
                    // <numFmts> is optional and not necessarily the first child --
                    // children[0] crashed on an empty <styleSheet/> and silently read
                    // <fonts> instead when numFmts was absent.
                    for child in xml.children.first!.children.first(where: { $0.element?.name == "numFmts" })?.children ?? [] {
                        if child.element?.name == "numFmt" {
                            // Get the attributes
                            let attributes = child.element?.allAttributes
                            // Extract numFmtId
                            if let numFmtId = attributes!["numFmtId"]?.text {
                                print("numFmtId:", numFmtId)
                                numFmts.append(numFmtId)
                            }
                            // Extract formatCode
                            if let formatCode = attributes!["formatCode"]?.text {
                                print("formatCode:", formatCode)
                                formatCodes.append(formatCode)
                            }
                        }
                    }
                    
                    var numFmtIds = [Int]()
                    // Assuming `xml` is your XML object
                    for child in xml.children.first!.children.first(where: { $0.element?.name == "cellXfs" })?.children ?? [] {
                        if let id = child.element?.allAttributes["numFmtId"]?.text {
                            numFmtIds.append(Int(id) ?? -1)
                        }
                    }
                    
                    
                    var cellXfs = [Int]()
                    // Assuming `xml` is your XML object
                    for child in xml.children.first!.children.first(where: { $0.element?.name == "cellXfs" })?.children ?? [] {
                        if let borderId = child.element?.allAttributes["borderId"]?.text {
                            cellXfs.append(Int(borderId) ?? -1)
                        }
                    }
                    
                    var cellStyleXfs = [Int]()
                    // Assuming `xml` is your XML object
                    for child in xml.children.first!.children.first(where: { $0.element?.name == "cellStyleXfs" })?.children ?? [] {
                        if let borderId = child.element?.allAttributes["borderId"]?.text {
                            cellStyleXfs.append(Int(borderId) ?? -1)
                        }
                    }
                    
                    
                    var border_lefts = [Int]()
                    var border_rights = [Int]()
                    var border_bottoms = [Int]()
                    var border_tops = [Int]()
                    // Actual per-side border style (e.g. "thin", "medium", "dashed") and
                    // color, indexed by borderId in lockstep with border_lefts/rights/
                    // tops/bottoms above (same append pattern, so they stay aligned with
                    // that pre-existing borderId indexing already used by cellForItemAt).
                    var borderLeftStyles = [String]()
                    var borderLeftColors = [String]()
                    var borderRightStyles = [String]()
                    var borderRightColors = [String]()
                    var borderTopStyles = [String]()
                    var borderTopColors = [String]()
                    var borderBottomStyles = [String]()
                    var borderBottomColors = [String]()
                    var debugBorderColorLogCount = 0
                    // A <color> may carry both theme= and rgb= (e.g. <color theme="1" rgb="FFFFFF"/>,
                    // tdf113271). Excel and LibreOffice use the theme slot then; rgb is only the
                    // fallback. Reading rgb first drew a whole sheet's text white on white.
                    func themeFirstColor(_ el: XMLIndexer) -> String? {
                        let attrs = el.element?.allAttributes
                        if let themeStr = attrs?["theme"]?.text, let themeIdx = Int(themeStr),
                           themeIdx >= 0, themeIdx < appd.themeColors.count, !appd.themeColors[themeIdx].isEmpty {
                            let tint = Double(attrs?["tint"]?.text ?? "0") ?? 0
                            return applyThemeTint(hex: appd.themeColors[themeIdx], tint: tint)
                        }
                        if let rgb = attrs?["rgb"]?.text { return hexColorString(fromARGB: rgb) }
                        return nil
                    }
                    func borderSideColor(_ sideElement: XMLIndexer) -> String {
                        guard let colorEl = sideElement.children.first(where: { $0.element?.name == "color" }) else {
                            if debugBorderColorLogCount < 15 {
                                print("DEBUG-BORDERCOLOR no <color> child at all -- allAttributes=\(sideElement.element?.allAttributes.mapValues { $0.text } ?? [:])")
                                debugBorderColorLogCount += 1
                            }
                            return ""
                        }
                        var result = ""
                        if let resolved = themeFirstColor(colorEl) {
                            result = resolved
                        } else if debugBorderColorLogCount < 15 {
                            print("DEBUG-BORDERCOLOR <color> present but neither rgb nor usable theme -- attrs=\(colorEl.element?.allAttributes.mapValues { $0.text } ?? [:])")
                            debugBorderColorLogCount += 1
                        }
                        return result
                    }
                    // Assuming `xml` is your XML object
                    for child in xml.children.first!.children.first(where: { $0.element?.name == "borders" })?.children ?? [] {
                        if child.children.count > 0{
                            border_lefts.append(0)
                            border_rights.append(0)
                            border_bottoms.append(0)
                            border_tops.append(0)
                            borderLeftStyles.append("")
                            borderLeftColors.append("")
                            borderRightStyles.append("")
                            borderRightColors.append("")
                            borderTopStyles.append("")
                            borderTopColors.append("")
                            borderBottomStyles.append("")
                            borderBottomColors.append("")
                            for gChild in child.children{
                                if gChild.element?.name == "left"{
                                    let leftCount = gChild.children.count
                                    border_lefts[border_lefts.count - 1] = leftCount
                                    borderLeftStyles[borderLeftStyles.count - 1] = gChild.element?.allAttributes["style"]?.text ?? ""
                                    borderLeftColors[borderLeftColors.count - 1] = borderSideColor(gChild)
                                }

                                if gChild.element?.name == "right"{
                                    let rightCount = gChild.children.count
                                    border_rights[border_rights.count - 1] = rightCount
                                    borderRightStyles[borderRightStyles.count - 1] = gChild.element?.allAttributes["style"]?.text ?? ""
                                    borderRightColors[borderRightColors.count - 1] = borderSideColor(gChild)
                                }

                                if gChild.element?.name == "top"{
                                    let topCount = gChild.children.count
                                    border_tops[border_tops.count - 1] = topCount
                                    borderTopStyles[borderTopStyles.count - 1] = gChild.element?.allAttributes["style"]?.text ?? ""
                                    borderTopColors[borderTopColors.count - 1] = borderSideColor(gChild)
                                }

                                if gChild.element?.name == "bottom"{
                                    let bottomCount = gChild.children.count
                                    border_bottoms[border_bottoms.count - 1] = bottomCount
                                    borderBottomStyles[borderBottomStyles.count - 1] = gChild.element?.allAttributes["style"]?.text ?? ""
                                    borderBottomColors[borderBottomColors.count - 1] = borderSideColor(gChild)
                                }

                            }
                        }
                    }
                    
                    // fontId/fillId/alignment per style index, parallel to cellXfs/numFmtIds
                    // above. <alignment> is inline on the <xf> itself (not a separate
                    // table like fonts/fills/borders), so it's read in the same pass.
                    var xfFontIds = [Int]()
                    var xfFillIds = [Int]()
                    var xfHorizontalAligns = [String]()
                    var xfVerticalAligns = [String]()
                    var xfWrapTexts = [Bool]()
                    for child in xml.children.first!.children.first(where: { $0.element?.name == "cellXfs" })?.children ?? [] {
                        xfFontIds.append(Int(child.element?.allAttributes["fontId"]?.text ?? "") ?? -1)
                        xfFillIds.append(Int(child.element?.allAttributes["fillId"]?.text ?? "") ?? -1)
                        if let alignmentEl = child.children.first(where: { $0.element?.name == "alignment" }) {
                            xfHorizontalAligns.append(alignmentEl.element?.allAttributes["horizontal"]?.text ?? "")
                            xfVerticalAligns.append(alignmentEl.element?.allAttributes["vertical"]?.text ?? "")
                            xfWrapTexts.append((alignmentEl.element?.allAttributes["wrapText"]?.text ?? "0") != "0")
                        } else {
                            xfHorizontalAligns.append("")
                            xfVerticalAligns.append("")
                            xfWrapTexts.append(false)
                        }
                    }

                    // Font table (size/color/bold/italic/underline/strike), indexed by fontId.
                    var fontSizes = [String]()
                    var fontColors = [String]()
                    var fontBolds = [Bool]()
                    var fontItalics = [Bool]()
                    var fontUnderlines = [Bool]()
                    var fontStrikes = [Bool]()
                    var fontNames = [String]()
                    if let fontsSection = xml.children.first!.children.first(where: { $0.element?.name == "fonts" }) {
                        for fontChild in fontsSection.children {
                            var size = ""
                            var color = ""
                            var bold = false
                            var italic = false
                            var underline = false
                            var strike = false
                            var name = ""
                            for prop in fontChild.children {
                                switch prop.element?.name {
                                case "sz":
                                    size = prop.element?.allAttributes["val"]?.text ?? ""
                                case "color":
                                    color = themeFirstColor(prop) ?? ""
                                case "b":
                                    bold = (prop.element?.allAttributes["val"]?.text ?? "1") != "0"
                                case "i":
                                    italic = (prop.element?.allAttributes["val"]?.text ?? "1") != "0"
                                case "u":
                                    underline = (prop.element?.allAttributes["val"]?.text ?? "single") != "none"
                                case "strike":
                                    strike = (prop.element?.allAttributes["val"]?.text ?? "1") != "0"
                                case "name":
                                    name = prop.element?.allAttributes["val"]?.text ?? ""
                                default:
                                    break
                                }
                            }
                            fontSizes.append(size)
                            fontColors.append(color)
                            fontBolds.append(bold)
                            fontItalics.append(italic)
                            fontUnderlines.append(underline)
                            fontStrikes.append(strike)
                            fontNames.append(name)
                        }
                    }

                    // Fill table (background color), indexed by fillId. Only solid-pattern
                    // fills have a meaningful cell background -- fgColor is the visible
                    // color for patternType="solid" (bgColor is used for other pattern
                    // types like stripes, which we don't render).
                    var fillColors = [String]()
                    if let fillsSection = xml.children.first!.children.first(where: { $0.element?.name == "fills" }) {
                        for fillChild in fillsSection.children {
                            var color = ""
                            if let patternFill = fillChild.children.first(where: { $0.element?.name == "patternFill" }) {
                                let patternType = patternFill.element?.allAttributes["patternType"]?.text ?? ""
                                if patternType == "solid",
                                   let fgColor = patternFill.children.first(where: { $0.element?.name == "fgColor" }) {
                                    color = themeFirstColor(fgColor) ?? ""
                                }
                            }
                            fillColors.append(color)
                        }
                    }

                    appd.cellXfs = cellXfs
                    appd.cellStyleXfs = cellStyleXfs
                    appd.border_lefts = border_lefts
                    appd.border_rights  = border_rights
                    appd.border_bottoms = border_bottoms
                    appd.border_tops = border_tops
                    appd.borderLeftStyles = borderLeftStyles
                    appd.borderLeftColors = borderLeftColors
                    appd.borderRightStyles = borderRightStyles
                    appd.borderRightColors = borderRightColors
                    appd.borderTopStyles = borderTopStyles
                    appd.borderTopColors = borderTopColors
                    appd.borderBottomStyles = borderBottomStyles
                    appd.borderBottomColors = borderBottomColors
                    appd.formatCodes = formatCodes
                    appd.numFmts = numFmts
                    appd.numFmtIds = numFmtIds
                    appd.xfFontIds = xfFontIds
                    appd.xfFillIds = xfFillIds
                    appd.xfHorizontalAligns = xfHorizontalAligns
                    appd.xfVerticalAligns = xfVerticalAligns
                    appd.xfWrapTexts = xfWrapTexts
                    appd.fontSizes = fontSizes
                    appd.fontColors = fontColors
                    appd.fontBolds = fontBolds
                    appd.fontItalics = fontItalics
                    appd.fontUnderlines = fontUnderlines
                    appd.fontStrikes = fontStrikes
                    appd.fontNames = fontNames
                    appd.fillColors = fillColors

                    return xmlString
                }
            }catch{
                print("no style file")
                return nil
            }
        }
        return nil
    }

    // xlsx <color rgb="..."/> is an 8-digit ARGB hex string (e.g. "FFFF0000"), or
    // occasionally 6-digit RGB. Returns a "#RRGGBB" string the renderer can use, or
    // nil if the value isn't a well-formed hex color.
    func hexColorString(fromARGB rgb: String) -> String? {
        let hex = rgb.count == 8 ? String(rgb.suffix(6)) : rgb
        guard hex.count == 6, UInt32(hex, radix: 16) != nil else { return nil }
        return "#" + hex.uppercased()
    }

    // Resolves xl/theme/theme1.xml's <a:clrScheme> into appd.themeColors, a 12-slot
    // "#RRGGBB" table indexed the way <color theme="N"/> actually refers to slots.
    // Note this is NOT the literal <a:clrScheme> child order (dk1, lt1, dk2, lt2, ...) --
    // Excel swaps the first two pairs when resolving a theme index, so index 0 is lt1
    // (Background 1), 1 is dk1 (Text 1), 2 is lt2, 3 is dk2; this is a well-documented
    // OOXML quirk, not a bug here.
    func testExtractTheme(url: URL? = nil) {
        guard let url2 = url, let xmlString = try? String(contentsOf: url2) else { return }
        let xml = XMLHash.parse(xmlString)
        guard let root = xml.children.first,
              let clrScheme = findElement(root, named: "clrScheme") else { return }

        let slotNames: Set<String> = ["dk1", "lt1", "dk2", "lt2", "accent1", "accent2",
                                       "accent3", "accent4", "accent5", "accent6",
                                       "hlink", "folHlink"]
        var schemeColors = [String: String]()
        for child in clrScheme.children {
            let slot = localName(child.element?.name)
            guard slotNames.contains(slot), let colorChild = child.children.first else { continue }
            let colorName = localName(colorChild.element?.name)
            var hex = ""
            if colorName == "srgbClr" {
                hex = colorChild.element?.allAttributes["val"]?.text ?? ""
            } else if colorName == "sysClr" {
                hex = colorChild.element?.allAttributes["lastClr"]?.text ?? ""
            }
            if let resolved = hexColorString(fromARGB: hex) {
                schemeColors[slot] = resolved
            }
        }

        let indexOrder = ["lt1", "dk1", "lt2", "dk2", "accent1", "accent2", "accent3",
                           "accent4", "accent5", "accent6", "hlink", "folHlink"]
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        appd.themeColors = indexOrder.map { schemeColors[$0] ?? "" }
        print("DEBUG-THEME schemeColors=\(schemeColors) resolvedThemeColors(index0..11)=\(appd.themeColors)")
    }

    // Strips a namespace prefix ("a:dk1" -> "dk1") since XMLHash's element name may or
    // may not retain it depending on how the parser handles theme1.xml's "a:" prefix.
    private func localName(_ name: String?) -> String {
        guard let name = name else { return "" }
        if let colonIdx = name.firstIndex(of: ":") {
            return String(name[name.index(after: colonIdx)...])
        }
        return name
    }

    // theme1.xml nests clrScheme a couple of levels down (theme > themeElements >
    // clrScheme); search rather than hardcode the depth so minor structural
    // differences between Excel versions don't break this.
    private func findElement(_ indexer: XMLIndexer, named target: String) -> XMLIndexer? {
        for child in indexer.children {
            if localName(child.element?.name) == target {
                return child
            }
            if let found = findElement(child, named: target) {
                return found
            }
        }
        return nil
    }

    // Excel's <color theme="N" tint="..."/> tint/shade is a luminance (HSL) adjustment --
    // not the HSB adjustment UIKit's own hue/brightness APIs use -- so this is done by
    // hand to match what Excel actually renders. tint is in [-1, 1]; negative darkens,
    // positive lightens, both by scaling toward black/white in HSL lightness space.
    func applyThemeTint(hex: String, tint: Double) -> String {
        guard tint != 0, hex.hasPrefix("#"), hex.count == 7,
              let rgbValue = UInt32(hex.dropFirst(), radix: 16) else { return hex }

        let r = Double((rgbValue >> 16) & 0xFF) / 255.0
        let g = Double((rgbValue >> 8) & 0xFF) / 255.0
        let b = Double(rgbValue & 0xFF) / 255.0

        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        var h = 0.0
        var s = 0.0
        let l = (maxC + minC) / 2.0
        if maxC != minC {
            let d = maxC - minC
            s = l > 0.5 ? d / (2.0 - maxC - minC) : d / (maxC + minC)
            if maxC == r {
                h = (g - b) / d + (g < b ? 6.0 : 0.0)
            } else if maxC == g {
                h = (b - r) / d + 2.0
            } else {
                h = (r - g) / d + 4.0
            }
            h /= 6.0
        }

        let newL = tint < 0 ? l * (1.0 + tint) : l * (1.0 - tint) + tint
        let clampedL = min(max(newL, 0.0), 1.0)

        func hue2rgb(_ p: Double, _ q: Double, _ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6.0 { return p + (q - p) * 6.0 * t }
            if t < 1.0 / 2.0 { return q }
            if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6.0 }
            return p
        }

        let outR: Double
        let outG: Double
        let outB: Double
        if s == 0 {
            outR = clampedL
            outG = clampedL
            outB = clampedL
        } else {
            let q = clampedL < 0.5 ? clampedL * (1.0 + s) : clampedL + s - clampedL * s
            let p = 2.0 * clampedL - q
            outR = hue2rgb(p, q, h + 1.0 / 3.0)
            outG = hue2rgb(p, q, h)
            outB = hue2rgb(p, q, h - 1.0 / 3.0)
        }

        let ri = Int((outR * 255.0).rounded())
        let gi = Int((outG * 255.0).rounded())
        let bi = Int((outB * 255.0).rounded())
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    //making now
    func testDeleteString(url:URL? = nil, index:String?) -> String?{
        if let url2 = url{
            let xmlData = try? Data(contentsOf: url2)
            let parser = XMLParser(data: xmlData!)
            // Set XMLParserDelegate
            let delegate = CustomXMLParserDelegate()
            parser.delegate = delegate
            
            
            var patternFound = false
            // Start parsing
            if parser.parse() {
                // Retrieve the extracted part
                let extractedPart = delegate.extractedPart
                //print(extractedPart)
            }
            
            //regular expression
            var xmlString = try? String(contentsOf: url2)
            let xml = XMLHash.parse(xmlString!)
            
            // Define the regular expression pattern D3
            let pattern = "<c[^>]*r=\"\(String(index!))\"[^>]*>(.*?)</c>" //#"<c\s+r="B1".*?</c>"#
            
            // Create the regular expression object
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
                fatalError("Failed to create regular expression")
            }
            
            // Find matches in the XML string
            let range = NSRange(xmlString!.startIndex..<xmlString!.endIndex, in: xmlString!)
            let matches = regex.matches(in: xmlString!, range: range)
            // Extract matching substrings
            if let match = matches.first{
                if let matchRange = Range(match.range, in: xmlString!) {
                    let matchingSubstring = xmlString![matchRange].description
                    return xmlString?.replacingOccurrences(of: matchingSubstring, with: "")
                }
            }
            
            // Define the regular expression pattern D3
            let pattern2 = "<c[^>]*r=\"\(String(index!))\"[^>]*>.*?</c>"
            //#"<c\s+r="B1".*?</c>"#
            
            // Create the regular expression object
            guard let regex = try? NSRegularExpression(pattern: pattern2, options: []) else {
                fatalError("Failed to create regular expression")
            }
            
            // Find matches in the XML string
            let range2 = NSRange(xmlString!.startIndex..<xmlString!.endIndex, in: xmlString!)
            let matches2 = regex.matches(in: xmlString!, range: range2)
            // Extract matching substrings
            if let match = matches2.first{
                if let matchRange = Range(match.range, in: xmlString!) {
                    let matchingSubstring = xmlString![matchRange].description
                    //<c>...</c> check if the ms has this structure.
                    return xmlString?.replacingOccurrences(of: matchingSubstring, with: "")
                }
            }
        }
        return nil
    }
    
    func testDeleteStringBulk(url: URL? = nil, index: [String]? = nil) -> String? {
        guard let url2 = url, let indices = index else { return nil }
        
        do {
            // Read the XML data
            let xmlData = try Data(contentsOf: url2)
            var xmlString = String(data: xmlData, encoding: .utf8)
            
            for singleIndex in indices {
                // Define the regular expression pattern for the current index
                //let pattern = "<c[^>]*r=\"\(singleIndex)\"[^>]*>(.*?)</c>"
                let pattern = "<c[^>]*r=\"\(singleIndex)(?!\\d)\"[^>]*>(.*?)</c>"
                guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
                    fatalError("Failed to create regular expression")
                }
                
                // Find matches in the XML string
                let range = NSRange(xmlString!.startIndex..<xmlString!.endIndex, in: xmlString!)
                if let match = regex.firstMatch(in: xmlString!, range: range) {
                    if let matchRange = Range(match.range, in: xmlString!) {
                        let matchingSubstring = xmlString![matchRange].description
                        
                        //matchingSubstring="<c s=\"1\" r=\"B10\"/><c r=\"C10\" t=\"s\"><v>9</v></c>"
                        xmlString = xmlString?.replacingOccurrences(of: matchingSubstring, with: "")
                        continue
                    }
                }
                
                // Define the second pattern
                let pattern2 = "<c[^>]*r=\"\(singleIndex)(?!\\d)\"[^>]*>.*?</c>"
                guard let regex2 = try? NSRegularExpression(pattern: pattern2, options: []) else {
                    fatalError("Failed to create regular expression")
                }
                
                // Find matches in the XML string for the second pattern
                let range2 = NSRange(xmlString!.startIndex..<xmlString!.endIndex, in: xmlString!)
                if let match2 = regex2.firstMatch(in: xmlString!, range: range2) {
                    if let matchRange2 = Range(match2.range, in: xmlString!) {
                        let matchingSubstring = xmlString![matchRange2].description
                        xmlString = xmlString?.replacingOccurrences(of: matchingSubstring, with: "")
                        continue
                    }
                }
            }
            
            return xmlString
        } catch {
            print("Error reading or processing file: \(error.localizedDescription)")
            return nil
        }
    }

    
    // Escapes the XML predefined entities for use inside text content (<v>...</v>,
    // <t>...</t>, <f>...</f>). User-entered cell text/formulas can contain "&", "<", ">"
    // (e.g. "Tom & Jerry", "=IF(A1<5,...)") which are illegal unescaped in XML text nodes --
    // every call site below that splices raw user/formula text into text content must
    // route through this first. "&" is replaced first so it doesn't double-escape the
    // entities just introduced by the "<"/">" replacements.
    private func xmlEscapeText(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // Builds the <c r="..."> fragment for one cell, given its raw content and (if any)
    // preserved style index. All insertion/replacement paths in testUpdateString below
    // funnel through this so the formula/numeric/shared-string branching lives in one
    // place instead of being duplicated at every call site (as the old version did).
    // content is stored WITH its leading "=" for formula cells (e.g. "=A1+B2") -- xlsx's
    // own <f> element never includes that marker, so it's dropped here via dropFirst().
    private func buildCellElement(ref: String, styleIdx: Int, content: String, calculated: [String], calculatedLocation: [String], sharedStringIndex: Int?) -> String {
        let styleAttr = styleIdx > 0 ? " s=\"\(styleIdx)\"" : ""
        let trimmed = content.replacingOccurrences(of: " ", with: "")

        // An erased cell keeps only its style. Falling through to the t="s" branch
        // below wrote <v></v> -- an empty shared-string index, which readExcel2
        // mis-aligned so the next string in the column showed up in this cell.
        if trimmed.isEmpty {
            return "<c r=\"\(ref)\"\(styleAttr)/>"
        }
        if trimmed.hasPrefix("=") {
            let formula = xmlEscapeText(String(trimmed.dropFirst()))
            if let fIdx = calculatedLocation.firstIndex(of: ref), fIdx < calculated.count {
                let cachedValue = calculated[fIdx]
                let typeAttr = Double(cachedValue) == nil ? " t=\"str\"" : ""
                return "<c r=\"\(ref)\"\(styleAttr)\(typeAttr)><f>\(formula)</f><v>\(xmlEscapeText(cachedValue))</v></c>"
            }
            return "<c r=\"\(ref)\"\(styleAttr)><f>\(formula)</f></c>"
        } else if Double(trimmed) != nil {
            return "<c r=\"\(ref)\"\(styleAttr)><v>\(trimmed)</v></c>"
        } else if let ssIdx = sharedStringIndex {
            return "<c r=\"\(ref)\"\(styleAttr) t=\"s\"><v>\(ssIdx)</v></c>"
        } else {
            return "<c r=\"\(ref)\"\(styleAttr) t=\"s\"><v>\(xmlEscapeText(CellText.toFile(content)))</v></c>"
        }
    }

    // Read-only SWXMLHash lookups for testUpdateString below -- these only ever answer
    // "does this row/cell already exist", never build replacement text. XMLElement's own
    // .description re-serializes attributes from an unordered Dictionary and always
    // normalizes self-closing tags away (see SWXMLHash's XMLElement.swift), so it isn't
    // guaranteed to reproduce the original bytes an exact-match splice into xmlString needs
    // -- that's what originalElementRange below is for.
    // sheetDataRows()/rowExists() used to parse the entire sheet via
    // XMLHash.parse() just to answer "does this row exist" -- at 100k rows /
    // 1.4M cells that was the actual crash cause on every single-cell edit to
    // a not-yet-populated cell. Replaced by originalElementRange's targeted
    // string search (Case 2) and rowInsertionPoint's regex tag-scan (Case 3),
    // neither of which builds a DOM tree of the whole sheet. Removed as dead
    // code once nothing called them anymore.

    // Carves the exact original text of a <tag ... r="attributeValue" ...> element
    // (self-closing or with a separate close tag) out of xmlString. Anchored on the
    // *quoted* attribute value ("r=\"B1\"") instead of a regex -- the closing quote makes
    // the match exact, so "B1" can never accidentally match inside "B10"/"B11" the way a
    // bare substring search would, without needing a regex lookahead to guard it. The
    // forward/backward scans below assume the well-formed, non-nested OOXML sheetData
    // shape this app writes (a <row> only ever contains <c> children, a <c> never
    // contains another <c> or <row>), which is what makes a plain scan for the first
    // ">"/matching close tag exact without a general-purpose XML parser.
    private func originalElementRange(tag: String, attributeName: String = "r", attributeValue: String, in xmlString: String) -> Range<String.Index>? {
        guard let quoteRange = xmlString.range(of: "\(attributeName)=\"\(attributeValue)\"") else { return nil }
        guard let tagOpenRange = xmlString.range(of: "<\(tag) ", options: .backwards, range: xmlString.startIndex..<quoteRange.upperBound) else {
            return nil
        }
        guard let firstCloseAngle = xmlString.range(of: ">", range: quoteRange.upperBound..<xmlString.endIndex) else {
            return nil
        }

        if xmlString[xmlString.index(before: firstCloseAngle.lowerBound)] == "/" {
            // Self-closing: <tag .../>
            return tagOpenRange.lowerBound..<firstCloseAngle.upperBound
        }

        guard let closeTagRange = xmlString.range(of: "</\(tag)>", range: firstCloseAngle.upperBound..<xmlString.endIndex) else {
            return nil
        }
        return tagOpenRange.lowerBound..<closeTagRange.upperBound
    }

    // Splices one cell's XML into an in-memory sheet-XML string -- the shared
    // core previously inlined directly in testUpdateString. Extracted (no disk
    // I/O, no validation -- both are the caller's job) so both the single-cell
    // path (testUpdateString: read once, splice once, validate once) and the
    // Form-Fill deferred-write batch flush (flushPendingEditsToXlsx: read once,
    // splice N times against the same in-memory string, validate once) share
    // one splice implementation instead of the batch path re-deriving it.
    // Returns false if the splice couldn't be applied (caller falls back to
    // its own backup string, same as this used to do inline per-case).
    // `styleIdxOverride` -- when non-nil, the cell is written with this style index
    // (the `s=` attribute) instead of the one it already carries. Used by the
    // in-app format panel's save path (see flushPendingEditsToXlsx / StyleTableEditor):
    // the new xf has just been appended to styles.xml, and this is the cell it
    // applies to.
    // `styleOnly` -- the caller only wants to change `s=`, not the cell's value.
    // When the cell already exists its `<v>`/`<f>` are left completely untouched and
    // only the opening-tag `s=` attribute is patched; when it doesn't exist yet a
    // bare `<c r="X" s="N"/>` placeholder is inserted.
    private func applyCellSplice(to xmlString: inout String, index: String, content: String, sharedStringIndex: Int? = nil, calculated: [String] = [], calculatedLocation: [String] = [], styleIdxOverride: Int? = nil, styleOnly: Bool = false) -> Bool {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate

        // Preserve the cell's original style index across the rewrite -- same
        // parallel-array lookup already used live by testDeleteRows/testAddRows/testDeleteCols.
        var styleIdx = -1
        if let slocatinIdx = appd.excelStyleLocationAlphabet.firstIndex(of: index) {
            styleIdx = appd.excelStyleIdx[slocatinIdx]
        }
        if let styleIdxOverride = styleIdxOverride {
            styleIdx = styleIdxOverride
        }

        // Style-only: patch just the `s=` on the existing cell's opening tag,
        // leaving its value/formula bytes alone. Falls through to the insert path
        // below (Case 2/3) with a bare placeholder if the cell doesn't exist yet.
        if styleOnly, let cellRange = originalElementRange(tag: "c", attributeValue: index, in: xmlString) {
            let original = String(xmlString[cellRange])
            guard let gt = original.firstIndex(of: ">") else { return false }
            var opening = String(original[original.startIndex...gt])
            let rest = String(original[original.index(after: gt)...])
            let styleValue = max(styleIdx, 0)
            if let sRange = opening.range(of: "\\s+s=\"[0-9]+\"", options: .regularExpression) {
                opening.replaceSubrange(sRange, with: styleValue > 0 ? " s=\"\(styleValue)\"" : "")
            } else if styleValue > 0, let rRange = opening.range(of: "r=\"\(index)\"") {
                opening.replaceSubrange(rRange, with: "r=\"\(index)\" s=\"\(styleValue)\"")
            }
            xmlString.replaceSubrange(cellRange, with: opening + rest)
            return true
        }

        let newElement: String
        if styleOnly {
            let styleValue = max(styleIdx, 0)
            newElement = styleValue > 0 ? "<c r=\"\(index)\" s=\"\(styleValue)\"/>" : "<c r=\"\(index)\"/>"
        } else {
            newElement = buildCellElement(ref: index, styleIdx: styleIdx, content: content, calculated: calculated, calculatedLocation: calculatedLocation, sharedStringIndex: sharedStringIndex)
        }
        let rowNumber = index.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()

        // Case 1: the cell already exists (self-closing <c r="X"/> or open <c r="X">...</c>)
        // -- splice in just that one element. Checked via originalElementRange alone
        // (a targeted string search, not a parse) so editing an existing cell -- the
        // overwhelmingly common case on an already-populated sheet -- never needs
        // sheetDataRows()'s full XMLHash.parse() of the whole sheet at all. That parse
        // builds a DOM node for every row and every cell; at 100k rows / 1.4M cells it
        // was taking long enough to get the app killed by the watchdog on every single
        // keystroke -- confirmed via PERF logs showing every stage up through
        // sharedStringsLookup completing in well under a second, then nothing, on a
        // real device. Same architectural mistake this project already found and fixed
        // once before for the initial-load path (see readExcel2/FastWorksheetParser).
        if let cellRange = originalElementRange(tag: "c", attributeValue: index, in: xmlString) {
            xmlString.replaceSubrange(cellRange, with: newElement)
            return true
        }

        // Case 2/3: the cell doesn't exist yet -- find its row via the same targeted
        // string search as Case 1 (no full-sheet parse needed just to answer "does
        // this row exist").
        let rowRangeIfExists = originalElementRange(tag: "row", attributeValue: rowNumber, in: xmlString)
        if let rowRange = rowRangeIfExists {
            // Row exists but this cell doesn't -- append it, then re-sort just this
            // row's cells by column so the insertion lands in the right place.
            let targetRowTag = String(xmlString[rowRange])
            var rowPart = targetRowTag
            if rowPart.hasSuffix("/>") {
                rowPart = String(rowPart.dropLast(2)) + ">"
            }
            if !rowPart.hasSuffix(">") {
                rowPart += ">"
            }
            let opened = rowPart.replacingOccurrences(of: "</row>", with: "") + newElement + "</row>"

            // Parse and sort only this one row's own XML fragment (a single <row>
            // with, at most, a few hundred <c> cells) instead of the whole sheet --
            // this is the same mistake as sheetDataRows() above, just for a single
            // row instead of every row: at 100k rows / 1.4M cells, XMLHash.parse()
            // over the full modified sheet just to sort ~15 cells within one row
            // was the actual crash (confirmed via PERF logs showing every stage up
            // to here completing in well under a second on a real device, then
            // nothing).
            var rebuiltRowPart = ""
            let rowXml = XMLHash.parse(opened)
            if let rowNode = rowXml.children.first {
                let sortedCells = rowNode.children.sorted { c1, c2 -> Bool in
                    guard let n1 = c1.element?.attribute(by: "r")?.text, let i1 = extractIndices(from: n1),
                          let n2 = c2.element?.attribute(by: "r")?.text, let i2 = extractIndices(from: n2) else { return false }
                    return i1.column < i2.column
                }
                for cell in sortedCells {
                    rebuiltRowPart += cell.description
                }
            }

            guard !rebuiltRowPart.isEmpty else { return false }
            xmlString = xmlString.replacingOccurrences(of: targetRowTag, with: "<row r=\"\(rowNumber)\">" + rebuiltRowPart + "</row>")
            return true
        }

        // Row doesn't exist at all -- rows are already written in ascending
        // numeric order (Excel writes them that way, and this function preserves
        // it), so find the correct insertion point with a direct scan for
        // existing <row r="N"> tags instead of naively inserting at the front and
        // then re-parsing + re-sorting all 100k+ rows via XMLHash to fix the
        // ordering afterward -- same crash-causing mistake as Case 2 above, just
        // worse (it re-serialized every single row's XMLHash .description, not
        // just one row's).
        guard let newRowNum = Int(rowNumber) else { return false }
        let newRowElement = "<row r=\"\(rowNumber)\">\(newElement)</row>"

        if xmlString.contains("<sheetData/>") {
            xmlString = xmlString.replacingOccurrences(of: "<sheetData/>", with: "<sheetData></sheetData>")
        }

        if let insertionPoint = rowInsertionPoint(before: newRowNum, in: xmlString) {
            xmlString.insert(contentsOf: newRowElement, at: insertionPoint)
        } else if let closeRange = xmlString.range(of: "</sheetData>") {
            // No existing row numbered higher than this one -- append as the last row.
            xmlString.insert(contentsOf: newRowElement, at: closeRange.lowerBound)
        } else {
            return false
        }
        return true
    }

    // Patches a single cell into sheetN.xml's <sheetData>, leaving every other byte
    // (row ht=/spans=/customFormat=/thickBot=, sibling cells' s= style, shared-formula
    // compression, style-only placeholder cells) untouched -- as opposed to
    // testUpdateStringBox's old behavior of rebuilding the whole <sheetData> from the
    // whole-sheet content/locationInExcel arrays on every single edit. Thin wrapper
    // around applyCellSplice: read once, splice once, validate once -- unchanged
    // external behavior, still used by ViewController's own eager per-edit path.
    func testUpdateString(url: URL? = nil, content: String, index: String?, sharedStringIndex: Int? = nil, calculated: [String] = [], calculatedLocation: [String] = []) -> String? {
        guard let url2 = url, let index = index else { return nil }

        let __readStart = CFAbsoluteTimeGetCurrent()
        guard var xmlString = try? String(contentsOf: url2) else { return nil }
        let backUpXmlString = xmlString
        perfLog(String(format: "PERF testUpdateString.readSheetXML: %.3fs", CFAbsoluteTimeGetCurrent() - __readStart))

        let __spliceStart = CFAbsoluteTimeGetCurrent()
        let applied = applyCellSplice(to: &xmlString, index: index, content: content, sharedStringIndex: sharedStringIndex, calculated: calculated, calculatedLocation: calculatedLocation)
        perfLog(String(format: "PERF testUpdateString.applyCellSplice: %.3fs", CFAbsoluteTimeGetCurrent() - __spliceStart))
        guard applied else { return backUpXmlString }

        let validator = XMLValidator()
        return validator.validateXML(xmlString: xmlString) ? xmlString : backUpXmlString
    }

    // Scans for the first <row r="N"> tag with N > targetRowNum, returning the
    // index right before it -- since existing rows are already in ascending
    // order, that's exactly where a new row numbered targetRowNum belongs.
    // Pure regex tag-matching over the raw string, no DOM tree construction, so
    // this stays cheap even across 100k+ rows (unlike XMLHash.parse(), which
    // allocates a node per row *and* per cell). Returns nil if every existing
    // row number is smaller (caller appends at the end of <sheetData>).
    private func rowInsertionPoint(before targetRowNum: Int, in xmlString: String) -> String.Index? {
        guard let regex = try? NSRegularExpression(pattern: "<row r=\"(\\d+)\"") else { return nil }
        let nsRange = NSRange(xmlString.startIndex..<xmlString.endIndex, in: xmlString)
        var result: String.Index?
        regex.enumerateMatches(in: xmlString, range: nsRange) { match, _, stop in
            guard let match = match,
                  let numRange = Range(match.range(at: 1), in: xmlString),
                  let rowNum = Int(xmlString[numRange]) else { return }
            if rowNum > targetRowNum {
                if let fullRange = Range(match.range, in: xmlString) {
                    result = fullRange.lowerBound
                }
                stop.pointee = true
            }
        }
        return result
    }

    // Excel's <col width=> is in "character width" units (roughly how many
    // digits of the sheet's default font fit), not points -- this app's own
    // customSizedWidth is a plain on-screen point width from the resize
    // slider. Converts using the standard Calibri-11 approximation most
    // xlsx writers use (~7pt average digit width, ~5pt cell padding).
    // Not pixel-exact -- there's no way to be, since Excel's unit is
    // font-metric-based -- but keeps the saved column roughly proportional
    // instead of wildly wrong (writing raw points as character-units would
    // render ~7x too wide in real Excel).
    private func excelColumnWidthUnits(fromPoints points: Double) -> Double {
        return max((points - 5) / 7, 1)
    }

    // Sets name="value" on a tag's attribute list -- replacing an existing
    // occurrence in place, or inserting one just before the tag's closing
    // ">"/"/>" if absent. `tag` must be just the opening tag (including its
    // closing bracket), never a full element with children, and the search
    // requires a leading space before `name` so e.g. looking for "ht" can
    // never match inside "customHeight" (which contains "ht" as a bare
    // substring, just never preceded by a space).
    private func replaceOrInsertAttribute(_ tag: String, name: String, value: String) -> String {
        if let existingRange = tag.range(of: " \(name)=\"[^\"]*\"", options: .regularExpression) {
            var result = tag
            result.replaceSubrange(existingRange, with: " \(name)=\"\(value)\"")
            return result
        }
        var result = tag
        let insertionPoint = result.hasSuffix("/>") ? result.index(result.endIndex, offsetBy: -2) : result.index(before: result.endIndex)
        result.insert(contentsOf: " \(name)=\"\(value)\"", at: insertionPoint)
        return result
    }

    // Patches per-column widths into <cols> so they survive as real xlsx
    // geometry (Excel/Sheets read <col width= customWidth=1>), not just this
    // app's own UserDefaults+JSON-sidecar state. `columns` holds 1-based
    // Excel column numbers (indexPath.item's own convention -- see
    // getExcelColumnName's callers) paired with this app's on-screen point
    // width. Creates <cols> if the sheet doesn't have one yet -- per OOXML's
    // element order it belongs right before <sheetData>, after
    // <sheetFormatPr>.
    private func patchColumnWidths(in xmlString: inout String, columns: [(col: Int, width: Double)]) {
        guard !columns.isEmpty else { return }

        if let selfClosing = xmlString.range(of: "<cols/>") {
            xmlString.replaceSubrange(selfClosing, with: "<cols></cols>")
        } else if !xmlString.contains("<cols>") {
            guard let sheetDataRange = xmlString.range(of: "<sheetData") else { return }
            xmlString.insert(contentsOf: "<cols></cols>", at: sheetDataRange.lowerBound)
        }

        for (col, width) in columns {
            let widthStr = String(format: "%.4f", excelColumnWidthUnits(fromPoints: width))
            if let colRange = originalElementRange(tag: "col", attributeName: "min", attributeValue: String(col), in: xmlString) {
                // Existing <col min="N" .../> for exactly this column --
                // patch width=/customWidth= in place, leave every other
                // attribute (style=, max=, etc.) untouched.
                var colTag = String(xmlString[colRange])
                colTag = replaceOrInsertAttribute(colTag, name: "width", value: widthStr)
                colTag = replaceOrInsertAttribute(colTag, name: "customWidth", value: "1")
                xmlString.replaceSubrange(colRange, with: colTag)
            } else {
                // No existing <col> for this exact column -- insert a new
                // single-column entry. <col> ranges can overlap in xlsx (a
                // narrower, more specific range wins for the columns it
                // covers), so this doesn't need to split any wider default
                // range that might already cover this column.
                let newCol = "<col min=\"\(col)\" max=\"\(col)\" width=\"\(widthStr)\" customWidth=\"1\"/>"
                guard let colsOpenRange = xmlString.range(of: "<cols>") else { continue }
                xmlString.insert(contentsOf: newCol, at: colsOpenRange.upperBound)
            }
        }
    }

    // Patches per-row heights onto <row r="N" ht=... customHeight="1">,
    // leaving that row's cells and every other attribute (spans=, etc.)
    // untouched. Creates a bare, cell-less <row> if the row doesn't exist
    // yet, reusing the same ascending-order insertion point applyCellSplice
    // uses for a brand-new row. `rows` holds real (1-based) Excel row
    // numbers (realRow(forDisplaySection:)'s convention) paired with this
    // app's own point height -- xlsx's ht= is already in points, so unlike
    // column width this needs no unit conversion.
    private func patchRowHeights(in xmlString: inout String, rows: [(row: Int, height: Double)]) {
        guard !rows.isEmpty else { return }

        for (row, height) in rows {
            let heightStr = String(format: "%.4f", height)
            if let rowRange = originalElementRange(tag: "row", attributeValue: String(row), in: xmlString) {
                let element = String(xmlString[rowRange])
                let isSelfClosing = element.hasSuffix("/>")
                guard let openTagEnd = element.range(of: isSelfClosing ? "/>" : ">") else { continue }
                var openTag = String(element[element.startIndex..<openTagEnd.upperBound])
                openTag = replaceOrInsertAttribute(openTag, name: "ht", value: heightStr)
                openTag = replaceOrInsertAttribute(openTag, name: "customHeight", value: "1")
                let rest = String(element[openTagEnd.upperBound...])
                xmlString.replaceSubrange(rowRange, with: openTag + rest)
            } else {
                let newRowElement = "<row r=\"\(row)\" ht=\"\(heightStr)\" customHeight=\"1\"/>"
                if xmlString.contains("<sheetData/>") {
                    xmlString = xmlString.replacingOccurrences(of: "<sheetData/>", with: "<sheetData></sheetData>")
                }
                if let insertionPoint = rowInsertionPoint(before: row, in: xmlString) {
                    xmlString.insert(contentsOf: newRowElement, at: insertionPoint)
                } else if let closeRange = xmlString.range(of: "</sheetData>") {
                    xmlString.insert(contentsOf: newRowElement, at: closeRange.lowerBound)
                }
            }
        }
    }

    //making row
    func testUpdateRow(url:URL? = nil, index:String?, overWrittenIndice:[String],overWritingIndice:[String]) -> String?{
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if let url2 = url{
            let xmlData = try? Data(contentsOf: url2)
            let parser = XMLParser(data: xmlData!)
            // Set XMLParserDelegate
            let delegate = CustomXMLParserDelegate()
            parser.delegate = delegate
            
          
            //regular expression
            var xmlString = try? String(contentsOf: url2)
            let backUpXmlString = xmlString
            
            for (i,each) in overWritingIndice.enumerated(){
                xmlString = xmlString?.replacingOccurrences(of: overWrittenIndice[i], with: each)
            }
            
            xmlString = xmlString?.replacingOccurrences(of: "!____!", with: "")
                    
            var xml = XMLHash.parse(xmlString!)
            //TODO Row Delete?
            let validator = XMLValidator()
            if validator.validateXML(xmlString: xmlString!) {
                print("XML is valid.")
                return xmlString
            } else {
                print("XML is not valid.")
                //print(xmlString)
                return backUpXmlString
            }
        
        }
            
        return nil
    }
    
 
    
    func alphabetOnlyString(text: String) -> String {
       let okayChars = Set("ABCDEFGHIJKLKMNOPQRSTUVWXYZ")
       return text.filter {okayChars.contains($0) }
    }

    func numberOnlyString(text: String) -> String {
       let okayChars = Set("1234567890")
       return text.filter {okayChars.contains($0) }
    }
    
    func testDeleteRows(url:URL? = nil, vIndex:String?, index:String?, numFmtId:Int?, fString:String? = nil, calculated:String = "", rowRange:[Int] = [], locationInExcel:[String] = []) -> String?{
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if rowRange.count == 0{
            return nil
        }
        //get style id
        var styleIdx = -1
        let slocatinIdx = appd.excelStyleLocationAlphabet.firstIndex(of: String(index!))
        var sValueId = appd.numFmtIds.lastIndex(of: numFmtId ?? 0)
        if (slocatinIdx != nil){
            styleIdx = appd.excelStyleIdx[slocatinIdx!]
        }
        if let url2 = url{
            let xmlData = try? Data(contentsOf: url2)
            if xmlData == nil{
                return nil
            }
            let parser = XMLParser(data: xmlData!)
            // Set XMLParserDelegate
            let delegate = CustomXMLParserDelegate()
            parser.delegate = delegate
            
            
            var patternFound = false
            // Start parsing
            if parser.parse() {
                // Retrieve the extracted part
                let extractedPart = delegate.extractedPart
                //print(extractedPart)
            }
            
            //regular expression
            let rowNumber = appd.DEFAULT_ROW_NUMBER
            var xmlString = try? String(contentsOf: url2)
            let backUpXmlString = xmlString
            var xml = XMLHash.parse(xmlString!)
                    
            //TODO DELETE ROW
            for(i,each) in rowRange.enumerated(){
                // Retrieve all row tags
                let patternRow = "<row r=\"\(each)\".*?>(.*?)</row>"
                guard let regexRow = try? NSRegularExpression(pattern: patternRow, options: []) else{
                    fatalError("Failed to create regular expression")
                }
                
                // Find all matches in the XML snippet
                let matchesRow = regexRow.matches(in: xmlString!, options: [], range: NSRange(location: 0, length: xmlString!.utf16.count))
                
                var targetRowTag = ""
                for match in matchesRow {
                    // Extract the row number from the match
                    let nsRange = match.range(at: 1) // Use the capture group index
                    if let range = Range(nsRange, in: xmlString!) {
                        if let matchRange = Range(match.range, in: xmlString!) {
                            targetRowTag = String(xmlString![matchRange]).description
                            //assume this case targetRowTag    String    "<row r=\"9\"><c s=\"1\" r=\"B9\"><v>2</v></c></row>"
                            let bkString = xmlString
                            xmlString = xmlString?.replacingOccurrences(of: targetRowTag, with: "")
                            let validator = XMLValidator()
                            if validator.validateXML(xmlString: xmlString!) {
                                print("XML is valid.")
                            } else {
                                print("XML is not valid.")
                                xmlString = bkString
                            }
                        }
                    }
                }
            }
            print("locationInExcel",locationInExcel)
            //TODO decrease other rowNums
            for i in 0..<rowNumber {
                if i-rowRange.count > 0 && i >= rowRange.min()!{
                    //
                    var rowNumAry = [Int]()
                    var lettersAry = [String]()
                    var fullAddressAry = [String]()
                    for j in 0..<locationInExcel.count {
                        if numberOnlyString(text: locationInExcel[j]) == String(i){
                            rowNumAry.append(Int(numberOnlyString(text: locationInExcel[j]))!)
                            lettersAry.append(alphabetOnlyString(text: locationInExcel[j]))
                            fullAddressAry.append(locationInExcel[j])
                        }
                    }
                    if rowNumAry.count > 0{
                        // Retrieve all row tags
                        let patternRow = "<row r=\"\(i)\".*?>(.*?)</row>"
                        guard let regexRow = try? NSRegularExpression(pattern: patternRow, options: []) else{
                            fatalError("Failed to create regular expression")
                        }
                        
                        // Find all matches in the XML snippet
                        let matchesRow = regexRow.matches(in: xmlString!, options: [], range: NSRange(location: 0, length: xmlString!.utf16.count))
                        
                        var targetRowTag = ""
                        for match in matchesRow {
                            // Extract the row number from the match
                            let nsRange = match.range(at: 1) // Use the capture group index
                            if let range = Range(nsRange, in: xmlString!) {
                                if let matchRange = Range(match.range, in: xmlString!) {
                                    targetRowTag = String(xmlString![matchRange]).description
                                    //assume this case targetRowTag    String    "<row r=\"9\"><c s=\"1\" r=\"B9\"><v>2</v></c></row>"
                                    let bkString = xmlString
                                    var newTargetRowTag = targetRowTag
                                    let presentRow = "r=\"\(i)\""
                                    let newRow = "r=\"____\(i-rowRange.count)\""
                                    newTargetRowTag = newTargetRowTag.replacingOccurrences(of: presentRow, with: newRow)
                                    
                                    for k in 0..<fullAddressAry.count{
                                        let presentRow = "r=\"\(fullAddressAry[k])\""
                                        let newRow = "r=\"____\(lettersAry[k])\(rowNumAry[k]-rowRange.count)\""
                                        newTargetRowTag = newTargetRowTag.replacingOccurrences(of: presentRow, with: newRow)
                                    }
                                    xmlString = xmlString?.replacingOccurrences(of: targetRowTag, with: newTargetRowTag)
                                    let validator = XMLValidator()
                                    if validator.validateXML(xmlString: xmlString!) {
                                        print("XML is valid.")
                                    } else {
                                        print("XML is not valid.")
                                        xmlString = bkString
                                    }
                                }
                            }
                        }
                    }
                }
            }
            xmlString = xmlString?.replacingOccurrences(of: "____", with: "")
            print("deleted\(xmlString)")
            return xmlString
        }
        return nil
    }
    
    func testAddRows(url:URL? = nil, vIndex:String?, index:String?, numFmtId:Int?, fString:String? = nil, calculated:String = "", rowRange:[Int] = [], locationInExcel:[String] = []) -> String?{
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        //get style id
        var styleIdx = -1
        let slocatinIdx = appd.excelStyleLocationAlphabet.firstIndex(of: String(index!))
        var sValueId = appd.numFmtIds.lastIndex(of: numFmtId ?? 0)
        
        if (slocatinIdx != nil){
            styleIdx = appd.excelStyleIdx[slocatinIdx!]
        }
        
        if let url2 = url{
            let xmlData = try? Data(contentsOf: url2)
            let parser = XMLParser(data: xmlData!)
            // Set XMLParserDelegate
            let delegate = CustomXMLParserDelegate()
            parser.delegate = delegate
            
            
            var patternFound = false
            // Start parsing
            if parser.parse() {
                // Retrieve the extracted part
                let extractedPart = delegate.extractedPart
                //print(extractedPart)
            }
            
            //regular expression
            let rowNumber = appd.DEFAULT_ROW_NUMBER
            var xmlString = try? String(contentsOf: url2)
            let backUpXmlString = xmlString
            var xml = XMLHash.parse(xmlString!)
            
            //TODO increase rowNums
            for i in 0..<rowNumber {
                if i >= rowRange.min() ?? -1 {
                    //
                    var rowNumAry = [Int]()
                    var lettersAry = [String]()
                    var fullAddressAry = [String]()
                    for j in 0..<locationInExcel.count {
                        if numberOnlyString(text: locationInExcel[j]) == String(i){
                            print("test row\(i)")
                            rowNumAry.append(Int(numberOnlyString(text: locationInExcel[j]))!)
                            lettersAry.append(alphabetOnlyString(text: locationInExcel[j]))
                            fullAddressAry.append(locationInExcel[j])
                        }
                    }
                    if rowNumAry.count > 0{
                        // Retrieve all row tags
                        let patternRow = "<row r=\"\(i)\".*?>(.*?)</row>"
                        guard let regexRow = try? NSRegularExpression(pattern: patternRow, options: []) else{
                            fatalError("Failed to create regular expression")
                        }
                        
                        // Find all matches in the XML snippet
                        let matchesRow = regexRow.matches(in: xmlString!, options: [], range: NSRange(location: 0, length: xmlString!.utf16.count))
                        
                        var targetRowTag = ""
                        for match in matchesRow {
                            // Extract the row number from the match
                            let nsRange = match.range(at: 1) // Use the capture group index
                            if let range = Range(nsRange, in: xmlString!) {
                                if let matchRange = Range(match.range, in: xmlString!) {
                                    targetRowTag = String(xmlString![matchRange]).description
                                    //assume this case targetRowTag    String    "<row r=\"9\"><c s=\"1\" r=\"B9\"><v>2</v></c></row>"
                                    let bkString = xmlString
                                    let presentRow = "r=\"\(i)\""
                                    let newRow = "r=\"____\(i+rowRange.count)\""
                                    xmlString = xmlString?.replacingOccurrences(of: presentRow, with: newRow)
                                    for k in 0..<fullAddressAry.count{
                                        let presentRow = "r=\"\(fullAddressAry[k])\""
                                        let newRow = "r=\"____\(lettersAry[k])\(rowNumAry[k]+rowRange.count)\""
                                        xmlString = xmlString?.replacingOccurrences(of: presentRow, with: newRow)
                                    }
                                    let validator = XMLValidator()
                                    if validator.validateXML(xmlString: xmlString!) {
                                        print("XML is valid.")
                                    } else {
                                        print("XML is not valid.")
                                        xmlString = bkString
                                    }
                                }
                            }
                        }
                    }
                }
            }
            xmlString = xmlString?.replacingOccurrences(of: "____", with: "")
            print("added\(xmlString)")
            return xmlString
        }
        return nil
    }
    
    func testAddCols(url:URL? = nil, vIndex:String?, index:String?, numFmtId:Int?, fString:String? = nil, calculated:String = "", colRange:[Int] = [], locationInExcel:[String] = []) -> String?{
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        //appd.numberofColumn you need this
        let newColSize = appd.numberofColumn+colRange.count//DEFAULT_COLUMN_NUMBER numberofColumn
        var newExcelColList = [String]()
        for i in 0..<newColSize{
            newExcelColList.append(GetExcelColumnName(columnNumber: i))
        }
        print(newExcelColList)
        
        if colRange.count == 0{
            return nil
        }
        //
        var rowIntAry = [Int]()
        var lettersAry = [String]()
        var fullAddressAry = [String]()
        for i in 0..<locationInExcel.count {
            for j in 0..<newExcelColList.count {
                if alphabetOnlyString(text: locationInExcel[i]) == newExcelColList[j]{
                    print("test col\(i)")
                        lettersAry.append(alphabetOnlyString(text: locationInExcel[i]))
                        rowIntAry.append(Int(numberOnlyString(text:locationInExcel[i]))!)
                        fullAddressAry.append(locationInExcel[i])
                }
            }
        }
        
        if let url2 = url{
            let xmlData = try? Data(contentsOf: url2)
            let parser = XMLParser(data: xmlData!)
            // Set XMLParserDelegate
            let delegate = CustomXMLParserDelegate()
            parser.delegate = delegate
            
            var xmlString = try? String(contentsOf: url2)
            let backUpXmlString = xmlString
            var xml = XMLHash.parse(xmlString!)
            var isOutIndex = false
            let startCol = colRange.min()!
            for (i, each) in fullAddressAry.enumerated().reversed() {
                let presentCol = "r=\"\(each)\""
                let rowInt = rowIntAry[i]
                let colIdx = newExcelColList.firstIndex(of: lettersAry[i])!
                if colIdx >= appd.DEFAULT_COLUMN_NUMBER{
                    isOutIndex = true
                }
                let newAddress = newExcelColList[colIdx+colRange.count] + String(rowInt)
                let newCol = "r=\"____\(newAddress)\""
                if colIdx >= startCol{
                    xmlString = xmlString?.replacingOccurrences(of: presentCol, with: newCol)
                }
            }
            
            xmlString = xmlString?.replacingOccurrences(of: "____", with: "")
            let validator = XMLValidator()
            if validator.validateXML(xmlString: xmlString!) {
                print("XML is valid.")
            } else {
                print("XML is not valid.")
                xmlString = backUpXmlString
            }
            if isOutIndex{
                xmlString = backUpXmlString
            }
            
            print("added\(xmlString)")
            return xmlString
        }
        return nil
    }
    
    func testDeleteCols(url:URL? = nil, vIndex:String?, index:String?, numFmtId:Int?, fString:String? = nil, calculated:String = "", colRange:[Int] = [], locationInExcel:[String] = []) -> String?{
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        //get style id
        var styleIdx = -1
        let slocatinIdx = appd.excelStyleLocationAlphabet.firstIndex(of: String(index!))
        var sValueId = appd.numFmtIds.lastIndex(of: numFmtId ?? 0)
        if (slocatinIdx != nil){
            styleIdx = appd.excelStyleIdx[slocatinIdx!]
        }
        if let url2 = url{
            let xmlData = try? Data(contentsOf: url2)
            let parser = XMLParser(data: xmlData!)
            // Set XMLParserDelegate
            let delegate = CustomXMLParserDelegate()
            parser.delegate = delegate
            
            //
            let newColSize = appd.numberofColumn
            var newExcelColList = [String]()
            for i in 0..<newColSize{
                newExcelColList.append(GetExcelColumnName(columnNumber: i))
            }
            print(newExcelColList)
            var rowIntAry = [Int]()
            var lettersAry = [String]()
            var fullAddressAry = [String]()
            for i in 0..<locationInExcel.count {
                for j in 1..<newExcelColList.count {
                    if alphabetOnlyString(text: locationInExcel[i]) == newExcelColList[j]{
                        print("test col\(i)")
                            lettersAry.append(alphabetOnlyString(text: locationInExcel[i]))
                            rowIntAry.append(Int(numberOnlyString(text:locationInExcel[i]))!)
                            fullAddressAry.append(locationInExcel[i])
                    }
                }
            }
            
            
            var patternFound = false
            // Start parsing
            if parser.parse() {
                // Retrieve the extracted part
                let extractedPart = delegate.extractedPart
                //print(extractedPart)
            }
            
            //regular expression
            let rowNumber = appd.DEFAULT_ROW_NUMBER
            var xmlString = try? String(contentsOf: url2)
            let backUpXmlString = xmlString
            var xml = XMLHash.parse(xmlString!)
            //TODO DELETE ROW
            for(i,each) in fullAddressAry.enumerated(){
                // Retrieve all row tags
                //<c s=\"1\" r=\"B9\"><v>2</v></c>
//                let patternRow = "<c r=\"\(each)\".*?>(.*?)</c>"
//                let patternRow = #"<c\s+([^>]*)>.*?</c>"#
                let patternRow = #"<c[^>]*>.*?</c>"#
                guard let regexRow = try? NSRegularExpression(pattern: patternRow, options: []) else{
                    fatalError("Failed to create regular expression")
                }
                
                var targetRowTag = ""
                if let regex = try? NSRegularExpression(pattern: patternRow, options: []) {
                    let range = NSRange(xmlString!.startIndex..., in: xmlString!)
                    let matches = regex.matches(in: xmlString!, options: [], range: range)
                    
                    for match in matches {
                        targetRowTag = (xmlString! as NSString).substring(with: match.range)
                        //assume this case targetRowTag    String    "<c s=\"1\" r=\"B9\"><v>2</v></c>"
                        var deleteCols = [String]()
                        let bkString = xmlString
       
                        for m in 0..<colRange.count {
                                let selectedColLetter = GetExcelColumnName(columnNumber: colRange[m])
                                // r="BE1" や r="BE100" などにマッチする正規表現
                                let pattern = "<c[^>]*r=\"\(selectedColLetter)\\d+\"[^>]*>.*?</c>|<c[^>]*r=\"\(selectedColLetter)\\d+\"[^>]*/>"
                                
                                if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                                    let range = NSRange(xmlString!.startIndex..., in: xmlString!)
                                    // マッチした部分（タグ全体）を空文字に置換
                                    xmlString = regex.stringByReplacingMatches(in: xmlString!, options: [], range: range, withTemplate: "")
                                }
                            }
                    }
                }
            }
            print("locationInExcel",locationInExcel)
            //TODO decrease other rowNums
            for i in 0..<rowNumber {
                //
                var rowNumAry = [Int]()
                var lettersAry = [String]()
                var fullAddressAry = [String]()
                for j in 0..<locationInExcel.count {
                    if numberOnlyString(text: locationInExcel[j]) == String(i){
                        rowNumAry.append(Int(numberOnlyString(text: locationInExcel[j]))!)
                        lettersAry.append(alphabetOnlyString(text: locationInExcel[j]))
                        fullAddressAry.append(locationInExcel[j])
                    }
                }
                //take care other cells
                for (k,each) in fullAddressAry.enumerated(){
                    // Retrieve all row tags
//                    let patternRow = "<c r=\"\(each)\".*?>(.*?)</c>"
//                    let patternRow = #"<c\s+([^>]*)>.*?</c>"#
                    let patternRow = #"<c[^>]*>.*?</c>"#
                    guard let regexRow = try? NSRegularExpression(pattern: patternRow, options: []) else{
                        fatalError("Failed to create regular expression")
                    }
                    var targetRowTag = ""
                    if let regex = try? NSRegularExpression(pattern: patternRow, options: []) {
                        let range = NSRange(xmlString!.startIndex..., in: xmlString!)
                        let matches = regex.matches(in: xmlString!, options: [], range: range)
                        for match in matches {
                            targetRowTag = (xmlString! as NSString).substring(with: match.range)
                            if !targetRowTag.hasSuffix("</c>") || !targetRowTag.hasPrefix("<c") || !targetRowTag.contains(each){
                                continue
                            }
                            //assume this case targetRowTag    String    "<c s=\"1\" r=\"B9\"><v>2</v></c>"
                            let bkString = xmlString
                            var newTargetRowTag = targetRowTag
                            let presentRow = "r=\"\(each)\""
                            let letterKIdx = newExcelColList.firstIndex(of: lettersAry[k]) ?? -1
                            let newAddress = GetExcelColumnName(columnNumber:letterKIdx-colRange.count) + String(rowNumAry[k])
                            let newRow = "r=\"____\(newAddress)\""
                            if letterKIdx > 0 && GetExcelColumnName(columnNumber:letterKIdx-colRange.count) != ""{
                                newTargetRowTag = newTargetRowTag.replacingOccurrences(of: presentRow, with: newRow)
                                xmlString = xmlString?.replacingOccurrences(of: targetRowTag, with: newTargetRowTag)
                            }
                            
                           
                        }
                    }
                }
            }
            xmlString = xmlString?.replacingOccurrences(of: "____", with: "")
            let validator = XMLValidator()
            if validator.validateXML(xmlString: xmlString!) {
                print("XML is valid.")
            } else {
                print("XML is not valid.")
                xmlString = backUpXmlString
            }
            print("deleted\(xmlString)")
            return xmlString
        }
        return nil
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
    
    func testStringOldUniqueCount(url:URL? = nil){
        if let url2 = url{
            var xmlString = try? String(contentsOf: url2)
            if (xmlString != nil){
                let pattern = "uniqueCount=\"([^\"]+)\"" //"count=\"([^\"]+)\""
                
                // Create a regular expression object
                guard let regex = try? NSRegularExpression(pattern: pattern) else {
                    fatalError("Invalid regular expression pattern")
                }
                
                // Search for matches in the XML string
                if let match = regex.firstMatch(in: xmlString!, range: NSRange(xmlString!.startIndex..., in: xmlString!)) {
                    // Extract the matched substring
                    let countPartRange = Range(match.range(at: 1), in: xmlString!)!
                    let countPart = String(xmlString![countPartRange])
                    
                    print("Extracted count part:", countPart)
                } else {
                    print("No match found")
                }
            }
        }
    }

    func checkSharedStringsIndex(url: URL? = nil, SSlist: [String] = [], word: String) -> (Int?, String?) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
            
        // Ignore formulas
        if trimmed.hasPrefix("=") {
            return (nil, nil)
        }
        
        // Ignore empty
        if trimmed.isEmpty {
            return (nil, nil)
        }
        
        // Ignore numbers (more robust)
        if Double(trimmed) != nil {
            return (nil, nil)
        }
        
        // Ensure URL exists
        guard let url2 = url else {
            return (nil, nil)
        }

        guard var xmlString = try? String(contentsOf: url2, encoding: .utf8) else {
            return (nil, nil)
        }

        if let idx = SSlist.firstIndex(of: word) {
            print("String exists at", idx)
            return (idx, xmlString)
        }

        print("String not exists. Inserting: \(word)")
        let escapedWord = xmlEscapeText(word)

        var updatedXmlString: String
        if let range = xmlString.range(of: "</sst>") {
            let newSIElement = "<si><t>\(escapedWord)</t></si>"
            xmlString.replaceSubrange(range, with: "\(newSIElement)</sst>")
            updatedXmlString = xmlString
        } else if let range = xmlString.range(of: "/>", options: .backwards) {
            let newSIElement = "><si><t>\(escapedWord)</t></si></sst>"
            xmlString.replaceSubrange(range, with: newSIElement)
            updatedXmlString = xmlString
        } else {
            print("Failed to find any sst tag end.")
            return (nil, nil)
        }

        // Guard against corrupting sharedStrings.xml on disk -- unlike sheetN.xml writes,
        // testUpdateStringBox writes this string straight to disk with no validation of
        // its own, so a malformed splice here (e.g. an escaping edge case) must be caught
        // before it ever reaches the file.
        guard XMLValidator().validateXML(xmlString: updatedXmlString) else {
            print("Failed: sharedStrings splice produced invalid XML, discarding.")
            return (nil, nil)
        }
        return (SSlist.count, updatedXmlString)
    }

    
    
    func testSandBox(fp: String = "", url: URL? = nil) -> URL? {
        do {
                // Get the sandbox directory for documents
                if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
                let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
                //
                if FileManager.default.fileExists(atPath: fp) {
                    // The specified path exists, continue with your code
                    print("File or directory exists at path: \(fp)")
                    let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                    let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                            
                    // Check if the subdirectory already exists
                    if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                        // Create the subdirectory
                        try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                        print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                    } else {
                        // Subdirectory already exists
                        print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                        var files = try FileManager.default.contentsOfDirectory(at:
                                                                                    subdirectoryURL, includingPropertiesForKeys: nil)
                        for fileURL in files {
                           do {
                               try FileManager.default.removeItem(at: fileURL)
                               
                               print(" testSandBox Deleted file:", fileURL)
                           } catch {
                               print("Error deleting file:", error)
                           }
                        }
                        
                        files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                        print("Subdirectory is now empty",files)
                    }
                    
                    // Construct the URL for the destination file
                    let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                   
                    // Check if the file already exists at the destination
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        print("File already exists at the destination.")
                        // Remove destination file if it already exists
                        if FileManager.default.fileExists(atPath: destinationURL.path) {
                            try FileManager.default.removeItem(at: destinationURL)
                        }
                    } else {
                        // Move the file to the subdirectory
                        try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                        print("File moved successfully to: \(destinationURL.path)")
                    }
                    
                    do {
                        //unzip
                        let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                        print("File unzipped successfully.")
                    } catch {
                        print("Error unzipping file: \(error)")
                    }
                    
                    
                    
                    do {
                        //delete imported2.zip or imported2.xlsx
                        try FileManager.default.removeItem(at: destinationURL)
                        print("Deleted zip file:", destinationURL)
                    } catch {
                        print("Error deleting file:", error)
                    }
                    
                    //shardString update test
                    let shardStringXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("sharedStrings.xml")
                    
                    //value and string update test
                    let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent("sheet1.xml")
                    
                    //extract sytles read only
                    let themeXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("theme").appendingPathComponent("theme1.xml")
                    testExtractTheme(url: themeXMLURL)
                    let styleXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("styles.xml")
                    let modifiedStylesStr = testExtractStyle(url:styleXMLURL)
                    //update to it contains date numFmt and other format
                    if (modifiedStylesStr != nil){
                        try? modifiedStylesStr!.write(to: styleXMLURL, atomically: true, encoding: .utf8)
                        
                        var xmlString = try? String(contentsOf: styleXMLURL)
                        //print(xmlString)
                    }
                    
                    
                    let oldAry = testStringUniqueAry(url: shardStringXMLURL)
                    
                    let newAry = testStringUniqueAry(url: shardStringXMLURL)
                    
                    let oldUniqueCount = testStringOldUniqueCount(url: shardStringXMLURL)
                    
                    let sheetDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets")
                    var sheetFiles = try FileManager.default.contentsOfDirectory(at: sheetDirectoryURL, includingPropertiesForKeys: nil)
                    let sheetXMLFiles = sheetFiles.filter { $0.pathExtension == "xml" }
                        for file in sheetFiles {
                            print("Found .xml file:", file.lastPathComponent)
                        }
                    print("sheetFiles: ", sheetXMLFiles)
                    
                    
                    //ready to zip
                    var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    let fpURL = URL(fileURLWithPath: fp)
                    let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
                    //appendingPathComponent("imported2.xlsx")
                    let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                    let rlt = try FileManager.default.copyItem(at: zipFilePath, to: productURL)
                    
                    files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    print("Done: ", files)
                    
                    return productURL

                    
                } else {
                    // Handle the case where the specified path doesn't exist
                    print("File or directory does not exist at path: \(fp)")
                }
                
            } else {
                print("Document directory not found.")
            }
            
            
        } catch {
            print("Error: \(error)")
        }
        
        return nil
    }
    
    func testReadXMLSandBox(fp: String = "", url: URL? = nil) -> URL? {
        do {
                // Get the sandbox directory for documents
                if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
                let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
                //
                if FileManager.default.fileExists(atPath: fp) {
                            // The specified path exists, continue with your code
                            print("File or directory exists at path: \(fp)")
                    let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                    let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                            
                    // Check if the subdirectory already exists
                    if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                        // Create the subdirectory
                        try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                        print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                    } else {
                        // Subdirectory already exists
                        print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                        var files = try FileManager.default.contentsOfDirectory(at:
                                                                                    subdirectoryURL, includingPropertiesForKeys: nil)
                        for fileURL in files {
                           do {
                               try FileManager.default.removeItem(at: fileURL)
                               print("Deleted file:", fileURL.lastPathComponent)
                           } catch {
                               print("Error deleting file:", error)
                           }
                        }
                        
                        files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                        print("Subdirectory is now empty",files)
                    }
                    
                    // Construct the URL for the destination file
                    let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                    //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
                   
                    // Check if the file already exists at the destination
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        print("File already exists at the destination.")
                        // Remove destination file if it already exists
                        if FileManager.default.fileExists(atPath: destinationURL.path) {
                            try FileManager.default.removeItem(at: destinationURL)
                        }
                    } else {
                        // Move the file to the subdirectory
                        try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                        print("File moved successfully to: \(destinationURL.path)")
                    }
                    
                    do {
                        //unzip
                        let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                        print("File unzipped successfully.")
                    } catch {
                        print("Error unzipping file: \(error)")
                    }
                    
                    
                    
                    do {
                        //delete imported2.zip or imported2.xlsx
                        try FileManager.default.removeItem(at: destinationURL)
                        print("Deleted zip file:", destinationURL)
                    } catch {
                        print("Error deleting file:", error)
                    }
                   
                    
                    //shardString update test
                    let shardStringXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("sharedStrings.xml")
                    
                    //value and string update test
                    let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent("sheet1.xml")
                    
                    //extract sytles
                    let themeXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("theme").appendingPathComponent("theme1.xml")
                    testExtractTheme(url: themeXMLURL)
                    let styleXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("styles.xml")
                    let modifiedStylesStr = testExtractStyle(url:styleXMLURL)
                    //update to it contains date numFmt and other format
                    
                    let sheetDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets")
                    var sheetFiles = try FileManager.default.contentsOfDirectory(at: sheetDirectoryURL, includingPropertiesForKeys: nil)
                    let sheetXMLFiles = sheetFiles.filter { $0.pathExtension == "xml" }
                        for file in sheetFiles {
                            print("Found .xml file:", file.lastPathComponent)
                        }
                    print("sheetFiles: ", sheetXMLFiles)
                    
                    return nil

                    
                } else {
                    // Handle the case where the specified path doesn't exist
                    print("File or directory does not exist at path: \(fp)")
                }
                
            } else {
                print("Document directory not found.")
            }
            
            
        } catch {
            print("Error: \(error)")
        }
        
        return nil
    }
    
    func testGetSheetDataBox(fp: String = "", url: URL? = nil) -> String? {
        var isError = false
        do {
            // Get the sandbox directory for documents
            if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {

            //
            if FileManager.default.fileExists(atPath: fp) {
                        // The specified path exists, continue with your code
                        print("File or directory exists at path: \(fp)")
                let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                        
                // Check if the subdirectory already exists
                if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                    // Create the subdirectory
                    try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                    print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                } else {
                    // Subdirectory already exists
                    print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                    var files = try FileManager.default.contentsOfDirectory(at:
                                                                                subdirectoryURL, includingPropertiesForKeys: nil)
                    for fileURL in files {
                       do {
                           try FileManager.default.removeItem(at: fileURL)
                           print("Deleted file:", fileURL.lastPathComponent)
                       } catch {
                           print("Error deleting file:", error)
                           return nil
                       }
                    }
                    
                    files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    print("Subdirectory is now empty",files)
                }
                
                // Construct the URL for the destination file
                let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
               
                // Check if the file already exists at the destination
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    print("File already exists at the destination.")
                    // Remove destination file if it already exists
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                } else {
                    // Move the file to the subdirectory
                    try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                    print("File moved successfully to: \(destinationURL.path)")
                }
                
                do {
                    //unzip
                    let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                    print("File unzipped successfully.")
                } catch {
                    print("Error unzipping file: \(error)")
                    return nil
                }
                
                do {
                    //delete imported2.zip or imported2.xlsx
                    try FileManager.default.removeItem(at: destinationURL)
                    print("Deleted zip file:", destinationURL)
                } catch {
                    print("Error deleting file:", error)
                    return nil
                }
                
                    
                //shardString update test
                let shardStringXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("sharedStrings.xml")
                
                
                
                
                //value and string update test
                let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                
                let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent("sheet" + String(appd.wsSheetIndex) + ".xml")
                
                
                let oldAry = testStringUniqueAry(url: shardStringXMLURL)
           
                
                var oldSheetDataPart:String
                let sheetData = try? Data(contentsOf: worksheetXMLURL)
                if sheetData == nil{
                    return nil
                }
                
                let xmlString = String(data: sheetData!, encoding: .utf8) ?? ""
                // Literal slice (the old regex failed across line breaks) that
                // also takes a prefixed <x:sheetData>; newWorksheetXML
                // declares the prefix in the copy.
                guard let found = Service.sheetDataElement(in: xmlString) else {
                    return nil
                }
                oldSheetDataPart = String(xmlString[found.range])
             
                    
                let newAry = testStringUniqueAry(url: shardStringXMLURL)
                let oldUniqueCount = testStringOldUniqueCount(url: shardStringXMLURL)

                
                let sheetDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets")
                var sheetFiles = try FileManager.default.contentsOfDirectory(at: sheetDirectoryURL, includingPropertiesForKeys: nil)
                let sheetXMLFiles = sheetFiles.filter { $0.pathExtension == "xml" }
                    for file in sheetFiles {
                        print("Found .xml file:", file.lastPathComponent)
                    }
                print("sheetFiles: ", sheetXMLFiles)
                
                
                //ready to zip
                var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                let fpURL = URL(fileURLWithPath: fp)
                let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
                //appendingPathComponent("imported2.xlsx")
                let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                // Check if the destination file exists
                if FileManager.default.fileExists(atPath: fpURL.path) {
                    // If it exists, remove it
                    try FileManager.default.removeItem(at: fpURL)
                }
                //overwrite or update xlsx
                let rlt = try FileManager.default.copyItem(at: zipFilePath, to: fpURL)//productURL
                
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                       return nil
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Done: ", files)
                
                return oldSheetDataPart

                
            } else {
                // Handle the case where the specified path doesn't exist
                print("File or directory does not exist at path: \(fp)")
                return nil
            }
            
        } else {
            print("Document directory not found.")
            return nil
        }
            
            
        } catch {
            print("Error: \(error)")
            return nil
        }
    }
    
    // "A" -> 1, "Z" -> 26, "AA" -> 27, etc. -- the inverse of GetExcelColumnName.
    private func excelColumnNumber(from letters: String) -> Int {
        var result = 0
        for scalar in letters.unicodeScalars {
            result = result * 26 + Int(scalar.value) - Int(Unicode.Scalar("A").value) + 1
        }
        return result
    }

    // Adjusts every <mergeCell ref="A1:B2"/> in xmlString for a contiguous
    // row or column deletion, the same shift columnDeleteOperation/
    // rowDeleteOperation already apply to content/locationInExcel:
    //   - a merge entirely before the deleted range is untouched
    //   - a merge entirely after it shifts left/up by `count`
    //   - a merge the deletion fully consumes is dropped
    //   - a merge the deletion partially overlaps shrinks to its surviving
    //     columns/rows
    // Previously <mergeCells> was never touched by any range operation at
    // all, so a merge spanning the deleted column/row kept referencing the
    // pre-delete cell positions -- exactly the failure mode row/col
    // operations were originally shelved over.
    private func patchMergeCellsForDelete(in xmlString: inout String, isColumn: Bool, min: Int, count: Int) {
        guard let mergeCellsOpenRange = xmlString.range(of: "<mergeCells"),
              let mergeCellsCloseRange = xmlString.range(of: "</mergeCells>", range: mergeCellsOpenRange.upperBound..<xmlString.endIndex)
        else { return }

        let fullMergeCellsRange = mergeCellsOpenRange.lowerBound..<mergeCellsCloseRange.upperBound
        let mergeCellsBlock = String(xmlString[fullMergeCellsRange])

        // Maps an original 1-based row/col number to its post-delete number,
        // or nil if that row/col was itself deleted.
        func shifted(_ n: Int) -> Int? {
            if n >= min && n < min + count { return nil }
            if n >= min + count { return n - count }
            return n
        }

        var newEntries: [String] = []
        if let regex = try? NSRegularExpression(pattern: "<mergeCell ref=\"([A-Z]+)(\\d+):([A-Z]+)(\\d+)\"\\s*/>") {
            let nsRange = NSRange(mergeCellsBlock.startIndex..<mergeCellsBlock.endIndex, in: mergeCellsBlock)
            regex.enumerateMatches(in: mergeCellsBlock, range: nsRange) { match, _, _ in
                guard let match = match,
                      let colARange = Range(match.range(at: 1), in: mergeCellsBlock),
                      let rowARange = Range(match.range(at: 2), in: mergeCellsBlock),
                      let colBRange = Range(match.range(at: 3), in: mergeCellsBlock),
                      let rowBRange = Range(match.range(at: 4), in: mergeCellsBlock),
                      let rowA = Int(mergeCellsBlock[rowARange]),
                      let rowB = Int(mergeCellsBlock[rowBRange])
                else { return }

                let colA = excelColumnNumber(from: String(mergeCellsBlock[colARange]))
                let colB = excelColumnNumber(from: String(mergeCellsBlock[colBRange]))
                let minC = Swift.min(colA, colB), maxC = Swift.max(colA, colB)
                let minR = Swift.min(rowA, rowB), maxR = Swift.max(rowA, rowB)

                var newMinC = minC, newMaxC = maxC, newMinR = minR, newMaxR = maxR
                if isColumn {
                    let survivingCols = (minC...maxC).compactMap(shifted)
                    guard let sMin = survivingCols.min(), let sMax = survivingCols.max() else { return } // fully consumed
                    newMinC = sMin
                    newMaxC = sMax
                } else {
                    let survivingRows = (minR...maxR).compactMap(shifted)
                    guard let sMin = survivingRows.min(), let sMax = survivingRows.max() else { return }
                    newMinR = sMin
                    newMaxR = sMax
                }

                // A merge that shrank to a single cell is no longer a merge --
                // Excel itself never writes a mergeCell ref where both corners
                // are the same cell, and some readers reject one.
                guard newMinC != newMaxC || newMinR != newMaxR else { return }

                let newRef = "\(GetExcelColumnName(columnNumber: newMinC))\(newMinR):\(GetExcelColumnName(columnNumber: newMaxC))\(newMaxR)"
                newEntries.append("<mergeCell ref=\"\(newRef)\"/>")
            }
        }

        let newBlock = newEntries.isEmpty ? "" : "<mergeCells count=\"\(newEntries.count)\">" + newEntries.joined() + "</mergeCells>"
        xmlString.replaceSubrange(fullMergeCellsRange, with: newBlock)
    }

    // Symmetric counterpart to patchMergeCellsForDelete, for a contiguous row/
    // column insertion -- same >= boundary convention columnInsertOperation/
    // rowInsertOperation already use for content/locationInExcel (a cell at or
    // after `min` shifts by `count`, one before it doesn't). Applying that
    // independently to a merge's two corners is enough to get all three cases
    // right with no special-casing: a merge entirely before the insertion
    // point is untouched, one entirely at/after it shifts as a whole (its
    // width unchanged), and one the insertion point falls inside widens by
    // `count` (its low corner stays put, only its high corner shifts) --
    // matching Excel's own behavior when a column/row is inserted into the
    // middle of a merged region. Unlike delete, no merge is ever dropped or
    // shrunk to a single cell by an insert.
    private func patchMergeCellsForInsert(in xmlString: inout String, isColumn: Bool, min: Int, count: Int) {
        guard let mergeCellsOpenRange = xmlString.range(of: "<mergeCells"),
              let mergeCellsCloseRange = xmlString.range(of: "</mergeCells>", range: mergeCellsOpenRange.upperBound..<xmlString.endIndex)
        else { return }

        let fullMergeCellsRange = mergeCellsOpenRange.lowerBound..<mergeCellsCloseRange.upperBound
        let mergeCellsBlock = String(xmlString[fullMergeCellsRange])

        func shifted(_ n: Int) -> Int {
            return n >= min ? n + count : n
        }

        var newEntries: [String] = []
        if let regex = try? NSRegularExpression(pattern: "<mergeCell ref=\"([A-Z]+)(\\d+):([A-Z]+)(\\d+)\"\\s*/>") {
            let nsRange = NSRange(mergeCellsBlock.startIndex..<mergeCellsBlock.endIndex, in: mergeCellsBlock)
            regex.enumerateMatches(in: mergeCellsBlock, range: nsRange) { match, _, _ in
                guard let match = match,
                      let colARange = Range(match.range(at: 1), in: mergeCellsBlock),
                      let rowARange = Range(match.range(at: 2), in: mergeCellsBlock),
                      let colBRange = Range(match.range(at: 3), in: mergeCellsBlock),
                      let rowBRange = Range(match.range(at: 4), in: mergeCellsBlock),
                      let rowA = Int(mergeCellsBlock[rowARange]),
                      let rowB = Int(mergeCellsBlock[rowBRange])
                else { return }

                let colA = excelColumnNumber(from: String(mergeCellsBlock[colARange]))
                let colB = excelColumnNumber(from: String(mergeCellsBlock[colBRange]))
                let minC = Swift.min(colA, colB), maxC = Swift.max(colA, colB)
                let minR = Swift.min(rowA, rowB), maxR = Swift.max(rowA, rowB)

                let newMinC = isColumn ? shifted(minC) : minC
                let newMaxC = isColumn ? shifted(maxC) : maxC
                let newMinR = isColumn ? minR : shifted(minR)
                let newMaxR = isColumn ? maxR : shifted(maxR)

                let newRef = "\(GetExcelColumnName(columnNumber: newMinC))\(newMinR):\(GetExcelColumnName(columnNumber: newMaxC))\(newMaxR)"
                newEntries.append("<mergeCell ref=\"\(newRef)\"/>")
            }
        }

        let newBlock = newEntries.isEmpty ? "" : "<mergeCells count=\"\(newEntries.count)\">" + newEntries.joined() + "</mergeCells>"
        xmlString.replaceSubrange(fullMergeCellsRange, with: newBlock)
    }

    // A row/column insert can push sheetData rows or mergeCells past the
    // sheet's declared <dimension ref="A1:XXNN"/> (e.g. inserting a row into
    // a 44-row sheet leaves row 45 in use but dimension still says NN=44) --
    // xlsx_corruption_check.py flags "merged range extends past declared
    // dimension" for exactly this, which is a real repair-dialog trigger in
    // Excel. Extend-only (never shrink dimension below its current bounds):
    // a declared range larger than actual content has never been observed
    // to trigger repair, so this only needs to grow to cover new content,
    // not track deletes precisely.
    private func patchDimension(in xmlString: inout String) {
        guard let dimRange = xmlString.range(of: "<dimension ref=\"([A-Z]+)(\\d+):([A-Z]+)(\\d+)\"\\s*/>", options: .regularExpression) else { return }
        let dimTag = String(xmlString[dimRange])
        guard let regex = try? NSRegularExpression(pattern: "<dimension ref=\"([A-Z]+)(\\d+):([A-Z]+)(\\d+)\"\\s*/>"),
              let m = regex.firstMatch(in: dimTag, range: NSRange(dimTag.startIndex..<dimTag.endIndex, in: dimTag)),
              let startColRange = Range(m.range(at: 1), in: dimTag),
              let startRowRange = Range(m.range(at: 2), in: dimTag),
              let endColRange = Range(m.range(at: 3), in: dimTag),
              let endRowRange = Range(m.range(at: 4), in: dimTag),
              let declaredEndRow = Int(dimTag[endRowRange])
        else { return }
        let startCol = String(dimTag[startColRange])
        let startRow = String(dimTag[startRowRange])
        let declaredEndCol = excelColumnNumber(from: String(dimTag[endColRange]))

        var maxRow = declaredEndRow
        var maxCol = declaredEndCol

        if let rowRegex = try? NSRegularExpression(pattern: "<row r=\"(\\d+)\"") {
            let nsRange = NSRange(xmlString.startIndex..<xmlString.endIndex, in: xmlString)
            rowRegex.enumerateMatches(in: xmlString, range: nsRange) { match, _, _ in
                guard let match = match, let r = Range(match.range(at: 1), in: xmlString), let n = Int(xmlString[r]) else { return }
                maxRow = Swift.max(maxRow, n)
            }
        }
        if let cellRegex = try? NSRegularExpression(pattern: "<c r=\"([A-Z]+)(\\d+)\"") {
            let nsRange = NSRange(xmlString.startIndex..<xmlString.endIndex, in: xmlString)
            cellRegex.enumerateMatches(in: xmlString, range: nsRange) { match, _, _ in
                guard let match = match,
                      let colR = Range(match.range(at: 1), in: xmlString),
                      let rowR = Range(match.range(at: 2), in: xmlString),
                      let n = Int(xmlString[rowR])
                else { return }
                maxRow = Swift.max(maxRow, n)
                maxCol = Swift.max(maxCol, excelColumnNumber(from: String(xmlString[colR])))
            }
        }
        if let mergeRegex = try? NSRegularExpression(pattern: "<mergeCell ref=\"[A-Z]+\\d+:([A-Z]+)(\\d+)\"\\s*/>") {
            let nsRange = NSRange(xmlString.startIndex..<xmlString.endIndex, in: xmlString)
            mergeRegex.enumerateMatches(in: xmlString, range: nsRange) { match, _, _ in
                guard let match = match,
                      let colR = Range(match.range(at: 1), in: xmlString),
                      let rowR = Range(match.range(at: 2), in: xmlString),
                      let n = Int(xmlString[rowR])
                else { return }
                maxRow = Swift.max(maxRow, n)
                maxCol = Swift.max(maxCol, excelColumnNumber(from: String(xmlString[colR])))
            }
        }

        guard maxRow != declaredEndRow || maxCol != declaredEndCol else { return }
        let newDim = "<dimension ref=\"\(startCol)\(startRow):\(GetExcelColumnName(columnNumber: maxCol))\(maxRow)\"/>"
        xmlString.replaceSubrange(dimRange, with: newDim)
    }

    // styleIds, when non-empty, must be index-aligned with content/locationInExcel
    // (same convention as content[i]/locationInExcel[i] referring to the same
    // logical cell) -- callers get this for free by filtering cellStyleId
    // through the same kept-indices they already use for content/locationInExcel.
    // Left empty by any caller that doesn't have per-cell style tracked (falls
    // back to the previous behavior: no s= attribute, i.e. default styling).
    //
    // deletedColumnRange/deletedRowRange (min, count), set by exactly one of
    // columnDeleteOperation/rowDeleteOperation, and insertedColumnRange/
    // insertedRowRange, set by exactly one of columnInsertOperation/
    // rowInsertOperation (all four left nil by every other caller -- clear
    // values, copy/paste -- since none of those change which columns/rows
    // exist), adjust <mergeCells> to match the same shift this function
    // already applies to content/locationInExcel. Previously <mergeCells> was
    // left completely untouched by any range operation, so a merge spanning
    // the deleted/inserted column or row kept referencing stale cell
    // positions afterward -- exactly the failure mode row/col operations were
    // originally shelved over.
    // formulaXmls, when non-empty, must be index-aligned with content/
    // locationInExcel the same way styleIds is. A non-empty entry is a raw
    // <f>...</f> (or self-closing <f .../>) fragment captured verbatim at
    // import time (see ExcelHelper.parseCellFormulaFragments) -- written
    // straight back out for that cell instead of deriving a formula/value
    // from content, so Excel's shared-formula compression (a "follower"
    // cell's bare <f t="shared" si="N"/>, resolved against a "master" cell's
    // real formula purely from XML structure) survives a range operation
    // instead of being permanently flattened into whatever value happened
    // to be cached at that moment.
    func testRangeOperationsBox(fp: String = "", url: URL? = nil, calculated:String = "",content:[String] = [],locationInExcel:[String] = [], styleIds: [String] = [], formulaXmls: [String] = [], deletedColumnRange: (min: Int, count: Int)? = nil, deletedRowRange: (min: Int, count: Int)? = nil, insertedColumnRange: (min: Int, count: Int)? = nil, insertedRowRange: (min: Int, count: Int)? = nil) -> Bool? {
        var isError = false
        do {
            // Get the sandbox directory for documents
            if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {

            //
            if FileManager.default.fileExists(atPath: fp) {
                        // The specified path exists, continue with your code
                        print("File or directory exists at path: \(fp)")
                let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                        
                // Check if the subdirectory already exists
                if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                    // Create the subdirectory
                    try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                    print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                } else {
                    // Subdirectory already exists
                    print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                    var files = try FileManager.default.contentsOfDirectory(at:
                                                                                subdirectoryURL, includingPropertiesForKeys: nil)
                    for fileURL in files {
                       do {
                           try FileManager.default.removeItem(at: fileURL)
                           print("Deleted file:", fileURL.lastPathComponent)
                       } catch {
                           print("Error deleting file:", error)
                           return false
                       }
                    }
                    
                    files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    print("Subdirectory is now empty",files)
                }
                
                // Construct the URL for the destination file
                let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
               
                // Check if the file already exists at the destination
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    print("File already exists at the destination.")
                    // Remove destination file if it already exists
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                } else {
                    // Move the file to the subdirectory
                    try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                    print("File moved successfully to: \(destinationURL.path)")
                }
                
                do {
                    //unzip
                    let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                    print("File unzipped successfully.")
                } catch {
                    print("Error unzipping file: \(error)")
                    return false
                }
                
                do {
                    //delete imported2.zip or imported2.xlsx
                    try FileManager.default.removeItem(at: destinationURL)
                    print("Deleted zip file:", destinationURL)
                } catch {
                    print("Error deleting file:", error)
                    return false
                }
                
                //TODO update sytle.xml here
                let themeXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("theme").appendingPathComponent("theme1.xml")
                testExtractTheme(url: themeXMLURL)
                let styleXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("styles.xml")
                let modifiedStylesStr = testExtractStyle(url:styleXMLURL)
                //update to it contains date numFmt and other format
                if (modifiedStylesStr != nil){
                    do {
                        try modifiedStylesStr?.write(to: styleXMLURL, atomically: true, encoding: .utf8)
                    } catch {
                        print("Styles.xml write error: \(error)")
                        return false
                    }
                    do {
                        var xmlString = try String(contentsOf: styleXMLURL)
                        //                    print("xmlString: \(xmlString)")
                    }catch{
                        print("failed at writing to styleXMLURL")
                        return false
                    }
                }
                
                    
                //shardString update test
                let shardStringXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("sharedStrings.xml")
                
                //check missing files and create the missing ones
                if !FileManager.default.fileExists(atPath: shardStringXMLURL.path) {
                    let content = """
                        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
                        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="0" uniqueCount="0">
                        </sst>
                        """
                    
                    try? content.write(to: shardStringXMLURL, atomically: true, encoding: .utf8)
                }
                
                
                //value and string update test
                let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent("sheet" + String(appd.wsSheetIndex) + ".xml")
                
                
//                let oldAry = testStringUniqueAry(url: shardStringXMLURL)
               
                    
                    var oldSheetDataPart = ""
                    let sheetData = try? Data(contentsOf: worksheetXMLURL)
                    if sheetData == nil{
                        return false
                    }
                    
                    let xmlString = String(data: sheetData!, encoding: .utf8) ?? ""
                    // Literal-anchor slice, not a regex: the old
                    // "<sheetData.*?>.*?</sheetData>" never matched when the
                    // sheet XML had line breaks inside <sheetData> ("." stops
                    // at newlines), so the whole rewrite failed, and on big
                    // sheets the lazy scan was slow. See sheetDataRange(in:).
                    guard let sheetDataRange = Service.sheetDataRange(in: xmlString) else {
                        return false
                    }
                    oldSheetDataPart = String(xmlString[sheetDataRange])
                    
                    var cells: [ExcelCell] = []
                    for i in 0..<locationInExcel.count {
                        let styleId = i < styleIds.count ? styleIds[i] : ""
                        let formulaXml = i < formulaXmls.count ? formulaXmls[i] : ""
                        cells.append(ExcelCell(excelRef: locationInExcel[i], content: content[i], styleId: styleId, formulaXml: formulaXml))
                    }
                    
                  
                    cells.sort {
                        if $0.rowNumber != $1.rowNumber {
                            return $0.rowNumber < $1.rowNumber //ASC
                        }
                        return $0.columnName < $1.columnName // ASC(A, B, C...)
                    }

                    // (No print(cells) here: it dumped every cell of the
                    // sheet, which on a 1M+ cell sheet took longer than the
                    // rewrite itself.)
                    let service = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
                    
                    let currentAry = testStringUniqueAry(url: shardStringXMLURL)
                    // text -> first sharedStrings index. Was currentAry
                    // .firstIndex(of:) per text cell: cells x uniqueStrings
                    // comparisons, which hung paste/row-col ops on big sheets.
                    var sharedStringIndex: [String: Int] = [:]
                    if let ary = currentAry {
                        sharedStringIndex.reserveCapacity(ary.count)
                        for (i, str) in ary.enumerated() where sharedStringIndex[str] == nil {
                            sharedStringIndex[str] = i
                        }
                    }
                    
                    var sheetXmlString = "<sheetData>"
                    var lastRowNumber = -1
                
                    for cell in cells {
                        
                        if cell.rowNumber != lastRowNumber {
                            if lastRowNumber != -1 {
                                sheetXmlString += "</row>"
                            }
                            sheetXmlString += "<row r=\"\(cell.rowNumber)\">"
                            lastRowNumber = cell.rowNumber
                        }
                        
                        // Carries the cell's own original style index (number
                        // format, font, fill, border) through the rebuild --
                        // previously dropped unconditionally here, which is why
                        // e.g. a time/date-formatted cell came back as a bare
                        // decimal fraction after any row/col insert-delete or
                        // clear/copy-paste range operation.
                        let styleAttr = cell.styleId.isEmpty ? "" : " s=\"\(cell.styleId)\""

                        if !cell.formulaXml.isEmpty {
                            // Preserved verbatim from import (see
                            // ExcelHelper.parseCellFormulaFragments) -- covers
                            // both a shared-formula "master" (its full
                            // <f t="shared" ref="..." si="N">text</f>) and a
                            // "follower" (bare <f t="shared" si="N"/>, which
                            // resolves against the master purely from XML
                            // structure with no per-cell position data to
                            // keep in sync). content still holds this cell's
                            // last-known cached value, written alongside so a
                            // viewer that doesn't recalculate still shows the
                            // right number.
                            let cachedValue = Double(cell.content.replacingOccurrences(of: " ", with: ""))
                            let valuePart = cachedValue != nil ? "<v>\(cell.content.replacingOccurrences(of: " ", with: ""))</v>" : ""
                            sheetXmlString += "<c r=\"\(cell.excelRef)\"\(styleAttr)>\(cell.formulaXml)\(valuePart)</c>"
                        } else if cell.content.hasPrefix("=") {
                            //Formula
                            // .replacingOccurrences(of: "=", with: "") strips every "=" in the
                            // string, not just the leading marker -- corrupts any formula with
                            // an internal comparison (e.g. IF(MONTH(B13)=MONTH(B13+1), ...)).
                            // Only the first character is the marker.
                            let formula = String(cell.content.dropFirst())
                            sheetXmlString += "<c r=\"\(cell.excelRef)\"\(styleAttr)><f>\(formula)</f></c>"
                        } else if cell.content.isEmpty {
                            // Style-only cell (merge-region padding, an individually
                            // bordered blank cell) with no value/formula to preserve --
                            // still needs its own <c> so its "s" survives the rebuild.
                            // Falling into the Value/Txt branch below would either
                            // false-match an empty shared-string entry (currentAry
                            // .firstIndex(of: "")) or hit neither case and silently
                            // drop the cell entirely (Double("") is nil) -- confirmed:
                            // that's why merge padding and blank bordered cells kept
                            // vanishing even once earlier fixes tracked them all the
                            // way through to this loop. A cell with no style either has
                            // nothing left to preserve, so it's correctly omitted.
                            if !styleAttr.isEmpty {
                                sheetXmlString += "<c r=\"\(cell.excelRef)\"\(styleAttr)/>"
                            }
                        } else {
                            //Value
                            //Txt
                            // '=abc / 'text: the apostrophe is in-app only (see CellText)
                            let fileText = CellText.toFile(cell.content)
                            let index = sharedStringIndex[fileText]
                            if ((index != nil)){
                            sheetXmlString += "<c r=\"\(cell.excelRef)\"\(styleAttr) t=\"s\"><v>\(index!)</v></c>"
                            }else{
                                if(Double(cell.content.replacingOccurrences(of: " ", with: "")) != nil){
                                    sheetXmlString += "<c r=\"\(cell.excelRef)\"\(styleAttr)><v>\(cell.content.replacingOccurrences(of: " ", with: ""))</v></c>"
                                }
                                else{
                                    // Text with no sharedStrings entry (e.g. an inline string
                                    // from openpyxl/pandas) -- write it inline rather than drop it.
                                    sheetXmlString += "<c r=\"\(cell.excelRef)\"\(styleAttr) t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xmlEscapeText(fileText))</t></is></c>"
                                }
                            }
                            
                            
                        }
                    }
                    
                    if lastRowNumber != -1 {
                        sheetXmlString += "</row>"
                    }
                    sheetXmlString += "</sheetData>"
                
               
                if oldSheetDataPart != "" {
                    var updatedString = xmlString
                    updatedString.replaceSubrange(sheetDataRange, with: sheetXmlString)
                    if let colRange = deletedColumnRange {
                        patchMergeCellsForDelete(in: &updatedString, isColumn: true, min: colRange.min, count: colRange.count)
                    }
                    if let rowRange = deletedRowRange {
                        patchMergeCellsForDelete(in: &updatedString, isColumn: false, min: rowRange.min, count: rowRange.count)
                    }
                    if let colRange = insertedColumnRange {
                        patchMergeCellsForInsert(in: &updatedString, isColumn: true, min: colRange.min, count: colRange.count)
                    }
                    if let rowRange = insertedRowRange {
                        patchMergeCellsForInsert(in: &updatedString, isColumn: false, min: rowRange.min, count: rowRange.count)
                    }
                    patchDimension(in: &updatedString)
                    do {
                        try updatedString.write(to: worksheetXMLURL, atomically: true, encoding: .utf8)
                        
                        // --- 成功時のログ ---
                        print("✅ Sheet update successful!")
                        print("📍 Path: \(worksheetXMLURL.path)")
                        print("📊 Data length: \(oldSheetDataPart.count) -> \(sheetXmlString.count) characters")
                        
                        // 念のため、書き込み後のファイルが存在するか確認
                        if let attributes = try? FileManager.default.attributesOfItem(atPath: worksheetXMLURL.path) {
                            let fileSize = attributes[.size] as? Int64 ?? 0
                            print("💾 Final file size: \(fileSize) bytes")
                        }
                        
                    } catch {
                        // --- 失敗時のログ（詳細なエラー内容を出す） ---
                        print("❌ Failed to update sheetData: \(error.localizedDescription)")
                        print("⚠️ Error details: \(error)")
                        return false
                    }
                } else {
                    print("⚠️ Warning: oldSheetDataPart was empty, no replacement performed.")
                }

                
//                    
//                let newAry = testStringUniqueAry(url: shardStringXMLURL)
//                let oldUniqueCount = testStringOldUniqueCount(url: shardStringXMLURL)

                
                let sheetDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets")
                var sheetFiles = try FileManager.default.contentsOfDirectory(at: sheetDirectoryURL, includingPropertiesForKeys: nil)
                let sheetXMLFiles = sheetFiles.filter { $0.pathExtension == "xml" }
                    for file in sheetFiles {
                        print("Found .xml file:", file.lastPathComponent)
                    }
                print("sheetFiles: ", sheetXMLFiles)
                
                
                //ready to zip
                var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                let fpURL = URL(fileURLWithPath: fp)
                let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
                //appendingPathComponent("imported2.xlsx")
                let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                // Check if the destination file exists
                if FileManager.default.fileExists(atPath: fpURL.path) {
                    // If it exists, remove it
                    try FileManager.default.removeItem(at: fpURL)
                }
                //overwrite or update xlsx
                let rlt = try FileManager.default.copyItem(at: zipFilePath, to: fpURL)//productURL
                
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                       return false
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Done: ", files)
                
                return true

                
            } else {
                // Handle the case where the specified path doesn't exist
                print("File or directory does not exist at path: \(fp)")
                return false
            }
            
        } else {
            print("Document directory not found.")
            return false
        }
            
            
        } catch {
            print("Error: \(error)")
            return false
        }
    }
    
    func testUpdateStringBox(fp: String = "", url: URL? = nil, input:String = "", cellIdxString:String = "", numFmt:Int?, fString:String? = nil, bulkAry:[String] = [], calculated:[String] = [],calculated_location:[String] = [],content:[String] = [],locationInExcel:[String] = []) -> Bool? {
        var isError = false
        let __tusbStart = CFAbsoluteTimeGetCurrent()
        defer {
            perfLog(String(format: "PERF testUpdateStringBox.total: %.3fs", CFAbsoluteTimeGetCurrent() - __tusbStart))
        }
        do {
            // Get the sandbox directory for documents
            if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {

            //
            if FileManager.default.fileExists(atPath: fp) {
                        // The specified path exists, continue with your code
                        print("File or directory exists at path: \(fp)")
                let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                        
                // Check if the subdirectory already exists
                if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                    // Create the subdirectory
                    try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                    print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                } else {
                    // Subdirectory already exists
                    print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                    var files = try FileManager.default.contentsOfDirectory(at:
                                                                                subdirectoryURL, includingPropertiesForKeys: nil)
                    for fileURL in files {
                       do {
                           try FileManager.default.removeItem(at: fileURL)
                           print("Deleted file:", fileURL.lastPathComponent)
                       } catch {
                           print("Error deleting file:", error)
                           return false
                       }
                    }
                    
                    files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    print("Subdirectory is now empty",files)
                }
                
                // Construct the URL for the destination file
                let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
               
                // Check if the file already exists at the destination
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    print("File already exists at the destination.")
                    // Remove destination file if it already exists
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                } else {
                    // Move the file to the subdirectory
                    let __copyStart = CFAbsoluteTimeGetCurrent()
                    try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                    print("File moved successfully to: \(destinationURL.path)")
                    perfLog(String(format: "PERF testUpdateStringBox.copyToSandbox: %.3fs", CFAbsoluteTimeGetCurrent() - __copyStart))
                }
                
                let __unzipStart = CFAbsoluteTimeGetCurrent()
                do {
                    //unzip
                    let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                    print("File unzipped successfully.")
                } catch {
                    print("Error unzipping file: \(error)")
                    return false
                }
                perfLog(String(format: "PERF testUpdateStringBox.unzip: %.3fs", CFAbsoluteTimeGetCurrent() - __unzipStart))
                
                do {
                    //delete imported2.zip or imported2.xlsx
                    try FileManager.default.removeItem(at: destinationURL)
                    print("Deleted zip file:", destinationURL)
                } catch {
                    print("Error deleting file:", error)
                    return false
                }
                
                //TODO update sytle.xml here
                let themeXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("theme").appendingPathComponent("theme1.xml")
                let __styleStart = CFAbsoluteTimeGetCurrent()
                testExtractTheme(url: themeXMLURL)
                let styleXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("styles.xml")
                let modifiedStylesStr = testExtractStyle(url:styleXMLURL)
                //update to it contains date numFmt and other format
                if (modifiedStylesStr != nil){
                    do {
                        try modifiedStylesStr?.write(to: styleXMLURL, atomically: true, encoding: .utf8)
                    } catch {
                        print("Styles.xml write error: \(error)")
                        return false
                    }
                    do {
                        var xmlString = try String(contentsOf: styleXMLURL)
                        //                    print("xmlString: \(xmlString)")
                    }catch{
                        print("failed at writing to styleXMLURL")
                        return false
                    }
                }
                perfLog(String(format: "PERF testUpdateStringBox.themeAndStyle: %.3fs", CFAbsoluteTimeGetCurrent() - __styleStart))
                
                    
                //shardString update test
                let shardStringXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("sharedStrings.xml")
                
                //check missing files and create the missing ones
                if !FileManager.default.fileExists(atPath: shardStringXMLURL.path) {
                    let content = """
                        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
                        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="0" uniqueCount="0">
                        </sst>
                        """
                    
                    try? content.write(to: shardStringXMLURL, atomically: true, encoding: .utf8)
                }
                
                
                //value and string update test
                let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent("sheet" + String(appd.wsSheetIndex) + ".xml")
                
                
                let oldAry = testStringUniqueAry(url: shardStringXMLURL)
                if input.count > 0{
                    var check = false
                    //sharedString update, if no index, it just add new element
                    let __sharedStart = CFAbsoluteTimeGetCurrent()
                    let sharedStringIdAndString = checkSharedStringsIndex(url: shardStringXMLURL,SSlist:oldAry!,word: input)
                    perfLog(String(format: "PERF testUpdateStringBox.sharedStringsLookup: %.3fs", CFAbsoluteTimeGetCurrent() - __sharedStart))
                    
                    //writing updated sharedString
                    if(sharedStringIdAndString.0 != nil && sharedStringIdAndString.1 != nil){
                        do {
                            try sharedStringIdAndString.1!.write(to: shardStringXMLURL, atomically: true, encoding: .utf8)
                            print("Success: sharedString update")
                        }catch{
                           print("failed at sharedString update")
                            return false
                       }
                    }
                    
                    // Patches just the one edited cell (cellIdxString) into sheetN.xml in
                    // place -- preserves every other byte (row ht=/spans=/thickBot=,
                    // sibling cells' s= style, shared-formula compression, style-only
                    // placeholder cells) instead of rebuilding the whole <sheetData> from
                    // the whole-sheet content/locationInExcel arrays on every edit.
                    let __patchStart = CFAbsoluteTimeGetCurrent()
                    guard let patchedXML = testUpdateString(url: worksheetXMLURL, content: input, index: cellIdxString, sharedStringIndex: sharedStringIdAndString.0, calculated: calculated, calculatedLocation: calculated_location) else {
                        return false
                    }
                    perfLog(String(format: "PERF testUpdateStringBox.patchCell: %.3fs", CFAbsoluteTimeGetCurrent() - __patchStart))
                    do {
                        try patchedXML.write(to: worksheetXMLURL, atomically: true, encoding: .utf8)
                    } catch {
                        print("failed to update sheetdata")
                        return false
                    }
                    // patchedXML is the *entire* sheet's XML (testUpdateString reads the
                    // whole sheetN.xml into a string to splice in one cell and returns it
                    // whole) -- was ~47MB on the heavy test file. print()'ing that on every
                    // single keystroke commit was almost certainly the actual crash cause
                    // reported after today's calculation-path fix: the calculation got fast
                    // enough to reach this line, which was always this expensive, just never
                    // reached in time to matter before.
                    print("shared string",sharedStringIdAndString)
                    check = true
                }else{
                    //delete values scenario
                    var replacedWithNewString = ""
                    if bulkAry.count == 0{
                        //delete
                        replacedWithNewString = testDeleteString(url:worksheetXMLURL, index: cellIdxString) ?? ""//A3
                    }
                    
                    if bulkAry.count > 0{
                        replacedWithNewString = testDeleteStringBulk(url:worksheetXMLURL, index: bulkAry) ?? ""//A3
                    }
                    
                    // Write the modified XML data back to the file
                    if(replacedWithNewString != nil && replacedWithNewString != ""){
                        do {
                            try replacedWithNewString.write(to: worksheetXMLURL, atomically: true, encoding: .utf8)
                            print("File written successfully to \(worksheetXMLURL.path)")
                        } catch {
                            print("Failed to write file: \(error.localizedDescription)")
                            return false
                        }
                    }
                }
                    
                let newAry = testStringUniqueAry(url: shardStringXMLURL)
                let oldUniqueCount = testStringOldUniqueCount(url: shardStringXMLURL)

                
                let sheetDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets")
                var sheetFiles = try FileManager.default.contentsOfDirectory(at: sheetDirectoryURL, includingPropertiesForKeys: nil)
                let sheetXMLFiles = sheetFiles.filter { $0.pathExtension == "xml" }
                    for file in sheetFiles {
                        print("Found .xml file:", file.lastPathComponent)
                    }
                print("sheetFiles: ", sheetXMLFiles)
                
                
                //ready to zip
                var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                let fpURL = URL(fileURLWithPath: fp)
                let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
                //appendingPathComponent("imported2.xlsx")
                let __rezipStart = CFAbsoluteTimeGetCurrent()
                let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                // Check if the destination file exists
                if FileManager.default.fileExists(atPath: fpURL.path) {
                    // If it exists, remove it
                    try FileManager.default.removeItem(at: fpURL)
                }
                //overwrite or update xlsx
                let rlt = try FileManager.default.copyItem(at: zipFilePath, to: fpURL)//productURL
                perfLog(String(format: "PERF testUpdateStringBox.rezipAndCopyBack: %.3fs", CFAbsoluteTimeGetCurrent() - __rezipStart))
                
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                       return false
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Done: ", files)
                
                return true

                
            } else {
                // Handle the case where the specified path doesn't exist
                print("File or directory does not exist at path: \(fp)")
                return false
            }
            
        } else {
            print("Document directory not found.")
            return false
        }
            
            
        } catch {
            print("Error: \(error)")
            return false
        }
    }

    // Updates the <sst count=".." uniqueCount="..> attributes on the opening
    // tag to match the actual number of <si> elements now present.
    // checkSharedStringsIndex never did this (see flushPendingEditsToXlsx's
    // comment), leaving those attributes stale after any splice. "count"
    // (total string references across the workbook, can include duplicates)
    // isn't tracked anywhere in this codebase, so this sets both attributes
    // to the unique count -- self-consistent with the actual <si> element
    // count, which matters more for a reader validating structure than an
    // exactly accurate reference tally.
    private func updateSstCounts(in xmlString: String, uniqueCount: Int) -> String {
        guard let sstTagStart = xmlString.range(of: "<sst"),
              let sstTagEnd = xmlString.range(of: ">", range: sstTagStart.upperBound..<xmlString.endIndex) else {
            return xmlString
        }
        var openTag = String(xmlString[sstTagStart.lowerBound..<sstTagEnd.upperBound])
        guard let countRegex = try? NSRegularExpression(pattern: "count=\"\\d+\""),
              let uniqueCountRegex = try? NSRegularExpression(pattern: "uniqueCount=\"\\d+\"") else {
            return xmlString
        }
        openTag = uniqueCountRegex.stringByReplacingMatches(in: openTag, range: NSRange(openTag.startIndex..<openTag.endIndex, in: openTag), withTemplate: "uniqueCount=\"\(uniqueCount)\"")
        openTag = countRegex.stringByReplacingMatches(in: openTag, range: NSRange(openTag.startIndex..<openTag.endIndex, in: openTag), withTemplate: "count=\"\(uniqueCount)\"")
        return xmlString[xmlString.startIndex..<sstTagStart.lowerBound] + openTag + xmlString[sstTagEnd.upperBound...]
    }

    // Batch counterpart to testUpdateStringBox/testUpdateString, for
    // FileFillViewController's deferred-write design (see
    // PendingXlsxChangeSet.swift): unzips the archive ONCE, applies every
    // pending cell edit (possibly across multiple sheets) against in-memory
    // XML strings via the same applyCellSplice core the single-cell path
    // uses, validates ONCE per touched sheet, rezips ONCE. Looping
    // testUpdateStringBox itself per cell would redundantly unzip, rewrite
    // styles.xml/sharedStrings.xml, and rezip on every single call -- this
    // exists specifically to avoid paying that N times for a batch of N
    // pending edits (confirmed during design as the dominant cost of the old
    // per-edit write on a large file; see xlsx_heavy_edit_crash_notes.txt
    // item 4 and csv_edit_perf_and_recalc_toggle_notes.txt).
    // columnWidths/rowHeights/sizeSheetIndex patch appd.cswLocation/
    // customSizedWidth/cshLocation/customSizedHeight into <cols>/<row ht=>
    // for one sheet (the currently active one -- these arrays aren't
    // sheet-indexed the way `edits` is, they only ever hold the active
    // sheet's values, reloaded from its JSON sidecar on every sheet
    // switch), reusing this same unzip/patch/rezip pass rather than paying
    // for a second one. All three default empty/nil so every other caller
    // (and the Form-Fill batch flush, which never passes them) is unaffected.
    func flushPendingEditsToXlsx(fp: String, edits: [PendingXlsxEditKey: PendingXlsxEdit], columnWidths: [(col: Int, width: Double)] = [], rowHeights: [(row: Int, height: Double)] = [], sizeSheetIndex: Int? = nil, styleChanges: [PendingStyleEditKey: PendingStyleEdit] = [:]) -> Bool {
        guard !edits.isEmpty || !columnWidths.isEmpty || !rowHeights.isEmpty || !styleChanges.isEmpty else { return true }
        let __flushStart = CFAbsoluteTimeGetCurrent()
        defer {
            perfLog(String(format: "PERF flushPendingEditsToXlsx.total: %.3fs cells=%d", CFAbsoluteTimeGetCurrent() - __flushStart, edits.count))
        }

        guard FileManager.default.fileExists(atPath: fp) else { return false }

        do {
            let directoryURL = URL(fileURLWithPath: fp).deletingLastPathComponent()
            let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")

            if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
            } else {
                let existingFiles = try FileManager.default.contentsOfDirectory(at: subdirectoryURL, includingPropertiesForKeys: nil)
                for fileURL in existingFiles {
                    try FileManager.default.removeItem(at: fileURL)
                }
            }

            let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
            try FileManager.default.copyItem(at: URL(fileURLWithPath: fp), to: destinationURL)
            _ = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
            try FileManager.default.removeItem(at: destinationURL)

            // Theme/style rewrite -- once for the whole batch, same work
            // testUpdateStringBox used to redundantly repeat on every call.
            let themeXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("theme").appendingPathComponent("theme1.xml")
            testExtractTheme(url: themeXMLURL)
            let styleXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("styles.xml")
            if let modifiedStylesStr = testExtractStyle(url: styleXMLURL) {
                try modifiedStylesStr.write(to: styleXMLURL, atomically: true, encoding: .utf8)
            }

            // In-app format-panel edits: resolve each cell's desired text color /
            // fill color / font size into an xf index, appending <font>/<fill>/<xf>
            // entries to styles.xml as needed (see StyleTableEditor). Runs after
            // testExtractStyle's own write so it works on the same bytes that get
            // re-read on the next load. Produces styleOverridesBySheet -- the new
            // `s=` each affected cell should carry, applied in the per-sheet loop.
            var styleOverridesBySheet: [Int: [String: Int]] = [:]
            var writtenStyleOverrides: [Int: [String: Int]] = [:]
            if !styleChanges.isEmpty,
               let stylesStr = try? String(contentsOf: styleXMLURL),
               let editor = StyleTableEditor(stylesXML: stylesStr) {
                let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
                for (key, delta) in styleChanges {
                    var baseXf = 0
                    if let locIdx = appd.excelStyleLocationAlphabet.firstIndex(of: key.cellId) {
                        baseXf = appd.excelStyleIdx[locIdx]
                    }
                    let newXf = editor.styleIndex(baseXf: baseXf,
                                                  textColorHex: delta.textColorHex,
                                                  bgColorHex: delta.fillColorHex,
                                                  fontSize: delta.fontSize,
                                                  bold: delta.bold,
                                                  italic: delta.italic,
                                                  underline: delta.underline,
                                                  strike: delta.strike,
                                                  fontName: delta.fontName)
                    styleOverridesBySheet[key.sheetIndex, default: [:]][key.cellId] = newXf
                }
                if editor.didChange {
                    let rewritten = editor.serializedXML()
                    if XMLValidator().validateXML(xmlString: rewritten) {
                        try rewritten.write(to: styleXMLURL, atomically: true, encoding: .utf8)
                        // testExtractStyle above loaded appd's style tables before
                        // these new <font>/<fill>/<xf> entries existed -- reload so
                        // the new indices resolve in the grid right away. Its own
                        // fix-ups are already in the file, so this pass changes nothing.
                        _ = testExtractStyle(url: styleXMLURL)
                    } else {
                        print("flushPendingEditsToXlsx: StyleTableEditor output failed validation, dropping style changes")
                        styleOverridesBySheet.removeAll()
                    }
                }
            }

            let sharedStringsXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("sharedStrings.xml")
            if !FileManager.default.fileExists(atPath: sharedStringsXMLURL.path) {
                let emptySst = """
                    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
                    <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="0" uniqueCount="0">
                    </sst>
                    """
                try? emptySst.write(to: sharedStringsXMLURL, atomically: true, encoding: .utf8)
            }
            // Read once, mutate purely in memory across the whole batch, write once
            // at the end -- this used to call checkSharedStringsIndex (which reads
            // AND writes sharedStringsXMLURL from/to disk) once per newly-seen
            // unique string in the batch. Beyond being slow, checkSharedStringsIndex
            // only ever splices a new <si> element in before </sst> and never
            // updates the <sst count=".." uniqueCount="..> attributes on the
            // opening tag -- so after N splices those attributes stayed stuck at
            // their original (often "0") value while N new <si> elements piled up
            // underneath. That mismatch between declared and actual shared-string
            // count is the likely cause of saved/exported files failing to reopen.
            var sharedStringsList = testStringUniqueAry(url: sharedStringsXMLURL) ?? []
            guard var sharedStringsXml = try? String(contentsOf: sharedStringsXMLURL) else { return false }
            var newSharedStringElements = ""

            // Group by sheet -- each sheet's XML is read once, spliced N times in
            // memory, validated once, written once.
            let editsBySheet = Dictionary(grouping: edits, by: { $0.key.sheetIndex })

            // sizeSheetIndex may not otherwise appear in editsBySheet at all
            // (the user only resized a column/row, no cell content edits) --
            // union it in so that sheet still gets read/patched/written below.
            var sheetIndices = Set(editsBySheet.keys)
            let hasSizeChanges = !columnWidths.isEmpty || !rowHeights.isEmpty
            if hasSizeChanges, let sizeSheetIndex = sizeSheetIndex {
                sheetIndices.insert(sizeSheetIndex)
            }
            sheetIndices.formUnion(styleOverridesBySheet.keys)

            for sheetIndex in sheetIndices {
                let sheetEdits = editsBySheet[sheetIndex] ?? []
                let sheetStyleOverrides = styleOverridesBySheet[sheetIndex] ?? [:]
                let contentEditedCellIds = Set(sheetEdits.map { $0.key.cellId })
                let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent("sheet\(sheetIndex).xml")
                guard var xmlString = try? String(contentsOf: worksheetXMLURL) else { continue }

                for (key, edit) in sheetEdits {
                    var sharedStringIndex: Int? = nil
                    let trimmed = edit.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    let needsSharedString = !trimmed.isEmpty && !trimmed.hasPrefix("=") && Double(trimmed) == nil
                    if needsSharedString {
                        let text = CellText.toFile(edit.content)   // '=abc -> =abc (see CellText)
                        if let existingIdx = sharedStringsList.firstIndex(of: text) {
                            sharedStringIndex = existingIdx
                        } else {
                            sharedStringIndex = sharedStringsList.count
                            sharedStringsList.append(text)
                            newSharedStringElements += "<si><t>\(xmlEscapeText(text))</t></si>"
                        }
                    }

                    _ = applyCellSplice(to: &xmlString, index: key.cellId, content: edit.content, sharedStringIndex: sharedStringIndex, calculated: [edit.calculatedValue], calculatedLocation: [key.cellId], styleIdxOverride: sheetStyleOverrides[key.cellId])
                }

                // Cells whose only change is style (no content edit) -- patch just
                // the `s=` attribute, leaving any existing value/formula alone.
                for (cellId, xf) in sheetStyleOverrides where !contentEditedCellIds.contains(cellId) {
                    _ = applyCellSplice(to: &xmlString, index: cellId, content: "", styleIdxOverride: xf, styleOnly: true)
                }

                if hasSizeChanges && sheetIndex == sizeSheetIndex {
                    patchColumnWidths(in: &xmlString, columns: columnWidths)
                    patchRowHeights(in: &xmlString, rows: rowHeights)
                }

                guard XMLValidator().validateXML(xmlString: xmlString) else {
                    print("flushPendingEditsToXlsx: sheet \(sheetIndex) failed validation, skipping write for this sheet")
                    continue
                }
                try xmlString.write(to: worksheetXMLURL, atomically: true, encoding: .utf8)
                if !sheetStyleOverrides.isEmpty {
                    writtenStyleOverrides[sheetIndex] = sheetStyleOverrides
                }
            }

            // One write for sharedStrings.xml regardless of how many new strings
            // were added across however many sheets/cells in this batch -- splice
            // every new <si> in together and bring count/uniqueCount in sync with
            // the actual element count this time.
            if !newSharedStringElements.isEmpty {
                if let range = sharedStringsXml.range(of: "</sst>") {
                    sharedStringsXml.replaceSubrange(range, with: newSharedStringElements + "</sst>")
                } else if let range = sharedStringsXml.range(of: "/>", options: .backwards) {
                    sharedStringsXml.replaceSubrange(range, with: ">" + newSharedStringElements + "</sst>")
                }
                sharedStringsXml = updateSstCounts(in: sharedStringsXml, uniqueCount: sharedStringsList.count)
                if XMLValidator().validateXML(xmlString: sharedStringsXml) {
                    try? sharedStringsXml.write(to: sharedStringsXMLURL, atomically: true, encoding: .utf8)
                } else {
                    print("flushPendingEditsToXlsx: sharedStrings.xml failed validation after batch update, leaving on-disk version untouched")
                }
            }

            // Rezip once and overwrite fp once.
            let files = try FileManager.default.contentsOfDirectory(at: subdirectoryURL, includingPropertiesForKeys: nil)
            let fpURL = URL(fileURLWithPath: fp)
            let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
            if FileManager.default.fileExists(atPath: fpURL.path) {
                try FileManager.default.removeItem(at: fpURL)
            }
            try FileManager.default.copyItem(at: zipFilePath, to: fpURL)

            for fileURL in files {
                try? FileManager.default.removeItem(at: fileURL)
            }

            lastStyleOverrides = writtenStyleOverrides
            return true
        } catch {
            print("flushPendingEditsToXlsx failed: \(error)")
            return false
        }
    }

    func testRowsDeleteBox(fp: String = "", url: URL? = nil, input:String = "", cellIdxString:String = "", numFmt:Int? = 0, fString:String? = nil, bulkAry:[String] = [], calculated:String = "", rowRange:[Int] = [], locationInExcel:[String] = []) -> URL? {
        do {
            // Get the sandbox directory for documents
            if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
            let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
            //
            if FileManager.default.fileExists(atPath: fp) {
                        // The specified path exists, continue with your code
                        print("File or directory exists at path: \(fp)")
                let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                        
                // Check if the subdirectory already exists
                if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                    // Create the subdirectory
                    try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                    print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                } else {
                    // Subdirectory already exists
                    print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                    var files = try FileManager.default.contentsOfDirectory(at:
                                                                                subdirectoryURL, includingPropertiesForKeys: nil)
                    for fileURL in files {
                       do {
                           try FileManager.default.removeItem(at: fileURL)
                           print("Deleted file:", fileURL.lastPathComponent)
                       } catch {
                           print("Error deleting file:", error)
                       }
                    }
                    
                    files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    print("Subdirectory is now empty",files)
                }
                
                // Construct the URL for the destination file
                let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
               
                // Check if the file already exists at the destination
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    print("File already exists at the destination.")
                    // Remove destination file if it already exists
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                } else {
                    // Move the file to the subdirectory
                    try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                    print("File moved successfully to: \(destinationURL.path)")
                }
                
                do {
                    //unzip
                    let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                    print("File unzipped successfully.")
                } catch {
                    print("Error unzipping file: \(error)")
                }
                
                do {
                    //delete imported2.zip or imported2.xlsx
                    try FileManager.default.removeItem(at: destinationURL)
                    print("Deleted zip file:", destinationURL)
                } catch {
                    print("Error deleting file:", error)
                }
                
                //value and string update test
                let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent("sheet" + String(appd.wsSheetIndex) + ".xml")
                
                let replacedWithNewString = testDeleteRows(url:worksheetXMLURL, vIndex: String(input), index: cellIdxString,numFmtId:numFmt,fString: fString, calculated: calculated,rowRange: rowRange, locationInExcel:locationInExcel) ?? ""//A3
                // Write the modified XML data back to the file
                if(replacedWithNewString != ""){
                    try? replacedWithNewString.write(to: worksheetXMLURL, atomically: true, encoding: .utf8)
                }
                    
                let sheetDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets")
                var sheetFiles = try FileManager.default.contentsOfDirectory(at: sheetDirectoryURL, includingPropertiesForKeys: nil)
                let sheetXMLFiles = sheetFiles.filter { $0.pathExtension == "xml" }
                    for file in sheetFiles {
                        print("Found .xml file:", file.lastPathComponent)
                    }
                print("sheetFiles: ", sheetXMLFiles)
                
                
                //ready to zip
                var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                let fpURL = URL(fileURLWithPath: fp)
                let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
                //appendingPathComponent("imported2.xlsx")
                let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                // Check if the destination file exists
                if FileManager.default.fileExists(atPath: fpURL.path) {
                    // If it exists, remove it
                    try FileManager.default.removeItem(at: fpURL)
                }
                //overwrite or update xlsx
                let rlt = try FileManager.default.copyItem(at: zipFilePath, to: fpURL)//productURL
                
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Done: ", files)
                
                return nil

                
            } else {
                // Handle the case where the specified path doesn't exist
                print("File or directory does not exist at path: \(fp)")
            }
            
        } else {
            print("Document directory not found.")
        }
            
            
        } catch {
            print("Error: \(error)")
        }
        
        return nil
    }
    
    func testRowsAddBox(fp: String = "", url: URL? = nil, input:String = "", cellIdxString:String = "", numFmt:Int? = 0, fString:String? = nil, bulkAry:[String] = [], calculated:String = "", rowRange:[Int] = [], locationInExcel:[String] = []) -> URL? {
        do {
            // Get the sandbox directory for documents
            if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
            let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
            //
            if FileManager.default.fileExists(atPath: fp) {
                        // The specified path exists, continue with your code
                        print("File or directory exists at path: \(fp)")
                let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                        
                // Check if the subdirectory already exists
                if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                    // Create the subdirectory
                    try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                    print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                } else {
                    // Subdirectory already exists
                    print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                    var files = try FileManager.default.contentsOfDirectory(at:
                                                                                subdirectoryURL, includingPropertiesForKeys: nil)
                    for fileURL in files {
                       do {
                           try FileManager.default.removeItem(at: fileURL)
                           print("Deleted file:", fileURL.lastPathComponent)
                       } catch {
                           print("Error deleting file:", error)
                       }
                    }
                    
                    files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    print("Subdirectory is now empty",files)
                }
                
                // Construct the URL for the destination file
                let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
               
                // Check if the file already exists at the destination
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    print("File already exists at the destination.")
                    // Remove destination file if it already exists
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                } else {
                    // Move the file to the subdirectory
                    try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                    print("File moved successfully to: \(destinationURL.path)")
                }
                
                do {
                    //unzip
                    let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                    print("File unzipped successfully.")
                } catch {
                    print("Error unzipping file: \(error)")
                }
                
                do {
                    //delete imported2.zip or imported2.xlsx
                    try FileManager.default.removeItem(at: destinationURL)
                    print("Deleted zip file:", destinationURL)
                } catch {
                    print("Error deleting file:", error)
                }
                
                //value and string update test
                let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent("sheet" + String(appd.wsSheetIndex) + ".xml")
                
                let replacedWithNewString = testAddRows(url:worksheetXMLURL, vIndex: String(input), index: cellIdxString,numFmtId:numFmt,fString: fString, calculated: calculated,rowRange: rowRange, locationInExcel:locationInExcel) ?? ""//A3
                // Write the modified XML data back to the file
                if(replacedWithNewString != ""){
                    try? replacedWithNewString.write(to: worksheetXMLURL, atomically: true, encoding: .utf8)
                }
                    
                let sheetDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets")
                var sheetFiles = try FileManager.default.contentsOfDirectory(at: sheetDirectoryURL, includingPropertiesForKeys: nil)
                let sheetXMLFiles = sheetFiles.filter { $0.pathExtension == "xml" }
                    for file in sheetFiles {
                        print("Found .xml file:", file.lastPathComponent)
                    }
                print("sheetFiles: ", sheetXMLFiles)
                
                
                //ready to zip
                var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                let fpURL = URL(fileURLWithPath: fp)
                let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
                //appendingPathComponent("imported2.xlsx")
                let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                // Check if the destination file exists
                if FileManager.default.fileExists(atPath: fpURL.path) {
                    // If it exists, remove it
                    try FileManager.default.removeItem(at: fpURL)
                }
                //overwrite or update xlsx
                let rlt = try FileManager.default.copyItem(at: zipFilePath, to: fpURL)//productURL
                
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Done: ", files)
                
                return nil

                
            } else {
                // Handle the case where the specified path doesn't exist
                print("File or directory does not exist at path: \(fp)")
            }
            
        } else {
            print("Document directory not found.")
        }
            
            
        } catch {
            print("Error: \(error)")
        }
        
        return nil
    }
    
    func testColsAddBox(fp: String = "", url: URL? = nil, input:String = "", cellIdxString:String = "", numFmt:Int? = 0, fString:String? = nil, bulkAry:[String] = [], calculated:String = "", colRange:[Int] = [], locationInExcel:[String] = []) -> URL? {
        do {
            // Get the sandbox directory for documents
            if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
            let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
            //
            if FileManager.default.fileExists(atPath: fp) {
                        // The specified path exists, continue with your code
                        print("File or directory exists at path: \(fp)")
                let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                        
                // Check if the subdirectory already exists
                if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                    // Create the subdirectory
                    try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                    print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                } else {
                    // Subdirectory already exists
                    print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                    var files = try FileManager.default.contentsOfDirectory(at:
                                                                                subdirectoryURL, includingPropertiesForKeys: nil)
                    for fileURL in files {
                       do {
                           try FileManager.default.removeItem(at: fileURL)
                           print("Deleted file:", fileURL.lastPathComponent)
                       } catch {
                           print("Error deleting file:", error)
                       }
                    }
                    
                    files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    print("Subdirectory is now empty",files)
                }
                
                // Construct the URL for the destination file
                let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
               
                // Check if the file already exists at the destination
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    print("File already exists at the destination.")
                    // Remove destination file if it already exists
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                } else {
                    // Move the file to the subdirectory
                    try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                    print("File moved successfully to: \(destinationURL.path)")
                }
                
                do {
                    //unzip
                    let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                    print("File unzipped successfully.")
                } catch {
                    print("Error unzipping file: \(error)")
                }
                
                do {
                    //delete imported2.zip or imported2.xlsx
                    try FileManager.default.removeItem(at: destinationURL)
                    print("Deleted zip file:", destinationURL)
                } catch {
                    print("Error deleting file:", error)
                }
                
                //value and string update test
                let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent("sheet" + String(appd.wsSheetIndex) + ".xml")
                
                let replacedWithNewString = testAddCols(url:worksheetXMLURL, vIndex: String(input), index: cellIdxString,numFmtId:numFmt,fString: fString, calculated: calculated,colRange: colRange, locationInExcel:locationInExcel) ?? ""//A3
                // Write the modified XML data back to the file
                if(replacedWithNewString != ""){
                    try? replacedWithNewString.write(to: worksheetXMLURL, atomically: true, encoding: .utf8)
                }
                    
                let sheetDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets")
                var sheetFiles = try FileManager.default.contentsOfDirectory(at: sheetDirectoryURL, includingPropertiesForKeys: nil)
                let sheetXMLFiles = sheetFiles.filter { $0.pathExtension == "xml" }
                    for file in sheetFiles {
                        print("Found .xml file:", file.lastPathComponent)
                    }
                print("sheetFiles: ", sheetXMLFiles)
                
                
                //ready to zip
                var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                let fpURL = URL(fileURLWithPath: fp)
                let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
                //appendingPathComponent("imported2.xlsx")
                let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                // Check if the destination file exists
                if FileManager.default.fileExists(atPath: fpURL.path) {
                    // If it exists, remove it
                    try FileManager.default.removeItem(at: fpURL)
                }
                //overwrite or update xlsx
                let rlt = try FileManager.default.copyItem(at: zipFilePath, to: fpURL)//productURL
                
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Done: ", files)
                
                return nil

                
            } else {
                // Handle the case where the specified path doesn't exist
                print("File or directory does not exist at path: \(fp)")
            }
            
        } else {
            print("Document directory not found.")
        }
            
            
        } catch {
            print("Error: \(error)")
        }
        
        return nil
    }
    
    func testColsDeleteBox(fp: String = "", url: URL? = nil, input:String = "", cellIdxString:String = "", numFmt:Int? = 0, fString:String? = nil, bulkAry:[String] = [], calculated:String = "", colRange:[Int] = [], locationInExcel:[String] = []) -> URL? {
        do {
            // Get the sandbox directory for documents
            if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
            let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
            //
            if FileManager.default.fileExists(atPath: fp) {
                        // The specified path exists, continue with your code
                        print("File or directory exists at path: \(fp)")
                let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                        
                // Check if the subdirectory already exists
                if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                    // Create the subdirectory
                    try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                    print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                } else {
                    // Subdirectory already exists
                    print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                    var files = try FileManager.default.contentsOfDirectory(at:
                                                                                subdirectoryURL, includingPropertiesForKeys: nil)
                    for fileURL in files {
                       do {
                           try FileManager.default.removeItem(at: fileURL)
                           print("Deleted file:", fileURL.lastPathComponent)
                       } catch {
                           print("Error deleting file:", error)
                       }
                    }
                    
                    files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    print("Subdirectory is now empty",files)
                }
                
                // Construct the URL for the destination file
                let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
               
                // Check if the file already exists at the destination
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    print("File already exists at the destination.")
                    // Remove destination file if it already exists
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                } else {
                    // Move the file to the subdirectory
                    try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                    print("File moved successfully to: \(destinationURL.path)")
                }
                
                do {
                    //unzip
                    let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                    print("File unzipped successfully.")
                } catch {
                    print("Error unzipping file: \(error)")
                }
                
                do {
                    //delete imported2.zip or imported2.xlsx
                    try FileManager.default.removeItem(at: destinationURL)
                    print("Deleted zip file:", destinationURL)
                } catch {
                    print("Error deleting file:", error)
                }
                
                //value and string update test
                let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent("sheet" + String(appd.wsSheetIndex) + ".xml")
                
                let replacedWithNewString = testDeleteCols(url:worksheetXMLURL, vIndex: String(input), index: cellIdxString,numFmtId:numFmt,fString: fString, calculated: calculated,colRange: colRange, locationInExcel:locationInExcel) ?? ""//A3
                // Write the modified XML data back to the file
                if(replacedWithNewString != ""){
                    try? replacedWithNewString.write(to: worksheetXMLURL, atomically: true, encoding: .utf8)
                }
                    
                let sheetDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets")
                var sheetFiles = try FileManager.default.contentsOfDirectory(at: sheetDirectoryURL, includingPropertiesForKeys: nil)
                let sheetXMLFiles = sheetFiles.filter { $0.pathExtension == "xml" }
                    for file in sheetFiles {
                        print("Found .xml file:", file.lastPathComponent)
                    }
                print("sheetFiles: ", sheetXMLFiles)
                
                
                //ready to zip
                var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                let fpURL = URL(fileURLWithPath: fp)
                let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
                //appendingPathComponent("imported2.xlsx")
                let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                // Check if the destination file exists
                if FileManager.default.fileExists(atPath: fpURL.path) {
                    // If it exists, remove it
                    try FileManager.default.removeItem(at: fpURL)
                }
                //overwrite or update xlsx
                let rlt = try FileManager.default.copyItem(at: zipFilePath, to: fpURL)//productURL
                
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Done: ", files)
                
                return nil

                
            } else {
                // Handle the case where the specified path doesn't exist
                print("File or directory does not exist at path: \(fp)")
            }
            
        } else {
            print("Document directory not found.")
        }
            
            
        } catch {
            print("Error: \(error)")
        }
        
        return nil
    }
    
    /// duplicateSourcePath: archive path of a worksheet to copy whole
    /// (SheetDuplicator); falls back to copying only its cell data when it
    /// can't be copied whole. copySheetData: an explicit <sheetData> to put
    /// in the new sheet (Playground's older duplicate path).
    func testAddSheetBox(fp: String = "", url: URL? = nil, input:String = "", cellIdxString:String = "", numFmt:Int? = 0, fString:String? = nil, filename: String = "",copySheetData :String = "", duplicateSourcePath: String? = nil) -> URL? {
        do {
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            // Get the sandbox directory for documents
            if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
            let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
            //
            if FileManager.default.fileExists(atPath: fp) {
                        // The specified path exists, continue with your code
                        print("File or directory exists at path: \(fp)")
                let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                        
                // Check if the subdirectory already exists
                if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                    // Create the subdirectory
                    try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                    print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                } else {
                    // Subdirectory already exists
                    print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                    var files = try FileManager.default.contentsOfDirectory(at:
                                                                                subdirectoryURL, includingPropertiesForKeys: nil)
                    for fileURL in files {
                       do {
                           try FileManager.default.removeItem(at: fileURL)
                           print("Deleted file:", fileURL.lastPathComponent)
                       } catch {
                           print("Error deleting file:", error)
                       }
                    }
                    
                    files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    print("Subdirectory is now empty",files)
                }
                
                // Construct the URL for the destination file
                let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
               
                // Check if the file already exists at the destination
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    print("File already exists at the destination.")
                    // Remove destination file if it already exists
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                } else {
                    // Move the file to the subdirectory
                    try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                    print("File moved successfully to: \(destinationURL.path)")
                }
                
                do {
                    //unzip
                    let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                    print("File unzipped successfully.")
                } catch {
                    print("Error unzipping file: \(error)")
                }
                
                do {
                    //delete imported2.zip or imported2.xlsx
                    try FileManager.default.removeItem(at: destinationURL)
                    print("Deleted zip file:", destinationURL)
                } catch {
                    print("Error deleting file:", error)
                }
                
                //create new sheet
                var sheetContent = Service.newWorksheetXML(copySheetData: copySheetData)
                let sheetDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets")
                var sheetFiles = try FileManager.default.contentsOfDirectory(at: sheetDirectoryURL, includingPropertiesForKeys: nil)
                let sheetXMLFiles = sheetFiles.filter { $0.pathExtension == "xml" }
                
                print("sheetFiles: ", sheetXMLFiles.count)
                
                let sortedFiles = sheetXMLFiles.sorted {
                    let num1 = Int(numberOnlyString(text: $0.lastPathComponent)) ?? 0
                    let num2 = Int(numberOnlyString(text: $1.lastPathComponent)) ?? 0
                    return num1 < num2
                }
                
                guard let lastFile = sortedFiles.last,
                      let lastNum = Int(numberOnlyString(text: lastFile.lastPathComponent)) else {
                    return nil
                }

                // Every edit is computed before anything is written, so a
                // file this can't handle is left exactly as it was.
                let _relsDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("_rels").appendingPathComponent("workbook.xml.rels")
                let wkbookDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("workbook.xml")
                let contentTypesURL = subdirectoryURL.appendingPathComponent("[Content_Types].xml")
                guard let relsXML = try? String(contentsOf: _relsDirectoryURL),
                      let workbookXML = try? String(contentsOf: wkbookDirectoryURL),
                      let contentTypesXML = try? String(contentsOf: contentTypesURL),
                      relsXML.contains("</Relationships>") else {
                    print("testAddSheetBox: missing workbook parts")
                    return nil
                }
                let newSheetFile = "sheet" + String(lastNum+1) + ".xml"
                var duplication: SheetDuplicator.Plan?
                if let source = duplicateSourcePath {
                    let root = subdirectoryURL
                    let existing = (FileManager.default.enumerator(atPath: root.path)?.allObjects as? [String]) ?? []
                    let read: (String) -> Data? = { try? Data(contentsOf: root.appendingPathComponent($0)) }
                    if let plan = SheetDuplicator.plan(sourceSheetPath: source, existingPaths: existing, readPart: read) {
                        duplication = plan
                        sheetContent = plan.sheetXML
                    } else if let xml = read(source).flatMap({ String(data: $0, encoding: .utf8) }),
                              let found = Service.sheetDataElement(in: xml) {
                        print("testAddSheetBox: whole-sheet copy not possible, copying cell data only")
                        sheetContent = Service.newWorksheetXML(copySheetData: String(xml[found.range]))
                    } else {
                        print("testAddSheetBox: duplicate source \(source) unreadable")
                        return nil
                    }
                }
                let relId = Service.nextRelationshipId(relsXML: relsXML)
                guard let newWorkbookXML = Service.workbookAddingSheet(workbookXML, name: filename, sheetId: lastNum+1, relId: relId) else {
                    print("testAddSheetBox: no <sheets> in workbook.xml")
                    return nil
                }
                let relContent = "<Relationship Id=\"" + relId + "\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/" + newSheetFile + "\"/></Relationships>"
                let newRelsXML = relsXML.replacingOccurrences(of: "</Relationships>", with: relContent)
                var newContentTypesXML = Service.contentTypesAddingWorksheet(contentTypesXML, partName: "/xl/worksheets/" + newSheetFile)
                for o in duplication?.overrides ?? [] {
                    newContentTypesXML = Service.contentTypesAdding(newContentTypesXML, partName: o.partName, contentType: o.contentType)
                }

                let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent(newSheetFile)
                try sheetContent.write(to: worksheetXMLURL, atomically: true, encoding: .utf8)
                if let plan = duplication {
                    for (path, data) in plan.newParts {
                        let url = subdirectoryURL.appendingPathComponent(path)
                        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try data.write(to: url, options: .atomic)
                    }
                    if let rels = plan.relsXML {
                        let relsURL = subdirectoryURL.appendingPathComponent(SheetDuplicator.relsPath(for: "xl/worksheets/" + newSheetFile))
                        try FileManager.default.createDirectory(at: relsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try rels.write(to: relsURL, atomically: true, encoding: .utf8)
                    }
                }
                try newRelsXML.write(to: _relsDirectoryURL, atomically: true, encoding: .utf8)
                try newContentTypesXML.write(to: contentTypesURL, atomically: true, encoding: .utf8)
                // Sorted by name (unprefixed workbooks only -- a no-op otherwise).
                let sortedXML = helperReorderSheetsByName(xmlString: newWorkbookXML)
                try sortedXML.write(to: wkbookDirectoryURL, atomically: true, encoding: .utf8)

                //ready to zip
                var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                let fpURL = URL(fileURLWithPath: fp)
                let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
                //appendingPathComponent("imported2.xlsx")
                let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                // Check if the destination file exists
                if FileManager.default.fileExists(atPath: fpURL.path) {
                    // If it exists, remove it
                    try FileManager.default.removeItem(at: fpURL)
                }
                //overwrite or update xlsx
                let rlt = try FileManager.default.copyItem(at: zipFilePath, to: fpURL)//productURL
                
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Done: ", files)
                
                return nil

                
            } else {
                // Handle the case where the specified path doesn't exist
                print("File or directory does not exist at path: \(fp)")
            }
            
        } else {
            print("Document directory not found.")
        }
            
            
        } catch {
            print("Error: \(error)")
        }
        
        return nil
    }
    

    func helperReorderSheetsByName(xmlString: String) -> String {
        let sheetPattern = #"<sheet\s+[^>]*name="([^"]+)"[^>]*/>"#
        let regex = try! NSRegularExpression(pattern: sheetPattern, options: [])
        let nsString = xmlString as NSString
        let matches = regex.matches(in: xmlString, options: [], range: NSRange(location: 0, length: nsString.length))
        
        var sheets = matches.map { match -> (name: String, fullTag: String) in
            let fullTag = nsString.substring(with: match.range)
            let name = nsString.substring(with: match.range(at: 1))
            return (name: name, fullTag: fullTag)
        }
        
        sheets.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        
        let sortedSheetsString = sheets.map { $0.fullTag }.joined()
        
        let containerPattern = #"(<sheets>)(.*?)(</sheets>)"#
        let containerRegex = try! NSRegularExpression(pattern: containerPattern, options: [.dotMatchesLineSeparators])
        
        let result = containerRegex.stringByReplacingMatches(
            in: xmlString,
            options: [],
            range: NSRange(location: 0, length: nsString.length),
            withTemplate: "$1\(sortedSheetsString)$3"
        )
        
        return result
    }

    func testDeleteSheetBox(fp: String = "", url: URL? = nil, input:String = "", cellIdxString:String = "", numFmt:Int? = 0, fString:String? = nil, sheetname: String = "") -> URL? {
        do {
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            // Get the sandbox directory for documents
            if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
            let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
            //
            if FileManager.default.fileExists(atPath: fp) {
                        // The specified path exists, continue with your code
                        print("File or directory exists at path: \(fp)")
                let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                        
                // Check if the subdirectory already exists
                if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                    // Create the subdirectory
                    try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                    print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                } else {
                    // Subdirectory already exists
                    print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                    var files = try FileManager.default.contentsOfDirectory(at:
                                                                                subdirectoryURL, includingPropertiesForKeys: nil)
                    for fileURL in files {
                       do {
                           try FileManager.default.removeItem(at: fileURL)
                           print("Deleted file:", fileURL.lastPathComponent)
                       } catch {
                           print("Error deleting file:", error)
                       }
                    }
                    
                    files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    print("Subdirectory is now empty",files)
                }
                
                // Construct the URL for the destination file
                let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
               
                // Check if the file already exists at the destination
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    print("File already exists at the destination.")
                    // Remove destination file if it already exists
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                } else {
                    // Move the file to the subdirectory
                    try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                    print("File moved successfully to: \(destinationURL.path)")
                }
                
                do {
                    //unzip
                    let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                    print("File unzipped successfully.")
                } catch {
                    print("Error unzipping file: \(error)")
                }
                
                do {
                    //delete imported2.zip or imported2.xlsx
                    try FileManager.default.removeItem(at: destinationURL)
                    print("Deleted zip file:", destinationURL)
                } catch {
                    print("Error deleting file:", error)
                }
                
                //starts here
                //workbook
                let wkbookDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("workbook.xml")
                var xmlString3 = try? String(contentsOf: wkbookDirectoryURL)
                var rIdValue = ""
                var sheetIdValue = ""
                var snippet = ""
                //xl/workbook
                // Define regex pattern to match the sheet snippet
                let pattern = #"<sheet [^>]*name="\#(sheetname)"[^>]*>"#
                if let range = xmlString3?.range(of: pattern, options: .regularExpression) {
                    snippet = String(xmlString3![range])
                    print("snippet",snippet) // Output: <sheet name="Sheet1" sheetId="1" r:id="rId1"/>
                    let pattern2 = #"r:id="([^"]+)""#
                    if let regex2 = try? NSRegularExpression(pattern: pattern2),
                       let match2 = regex2.firstMatch(in: snippet, range: NSRange(snippet.startIndex..., in: snippet)) {
                        if let range2 = Range(match2.range(at: 1), in: snippet) {
                            rIdValue = String(snippet[range2])
                            print(rIdValue) // Output: rId1
                        }
                    } else {
                        print("r:id not found")
                    }
                    let pattern3 = #"sheetId="([^"]+)""#
                    if let regex3 = try? NSRegularExpression(pattern: pattern3),
                       let match3 = regex3.firstMatch(in: snippet, range: NSRange(snippet.startIndex..., in: snippet)) {
                        if let range3 = Range(match3.range(at: 1), in: snippet) {
                            sheetIdValue = String(snippet[range3])
                            print(sheetIdValue) // Output: rId1
                        }
                    } else {
                        print("sheetId not found")
                    }
                } else {
                    print("Sheet not found")
                }
                
                
                
                if rIdValue != "" && snippet != "" && sheetIdValue != ""{
                    xmlString3 = xmlString3?.replacingOccurrences(of: snippet, with: "")
                    try? xmlString3?.write(to: wkbookDirectoryURL, atomically: true, encoding: .utf8)
                    
                    
                    let sheetDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets")
                    
                    
                    let rIdValueNumber = numberOnlyString(text: rIdValue)
                    let sheetIdValueNumber = numberOnlyString(text: sheetIdValue)
                    //print("sheetFiles: ", sheetXMLFiles.count)
                    //TODO delete the xml file
                    let worksheetXMLURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("worksheets").appendingPathComponent("sheet" + String(sheetIdValueNumber)  + ".xml")
                    try FileManager.default.removeItem(at: worksheetXMLURL)
       
                    //xl/_res/workbook
                    let _relsDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("_rels").appendingPathComponent("workbook.xml.rels")
                    
                    var xmlString = try? String(contentsOf: _relsDirectoryURL)
                    let pattern_xlres = "<Relationship Id=\"\(rIdValue)\"[^>]+/>"
                    if let range_xlres = xmlString?.range(of: pattern_xlres, options: .regularExpression) {
                        let snippet_xlres = String(xmlString![range_xlres])
                        print("snippet_xlres",snippet_xlres )
                        xmlString = xmlString?.replacingOccurrences(of: snippet_xlres, with: "")
                        try? xmlString?.write(to: _relsDirectoryURL, atomically: true, encoding: .utf8)
                    } else {
                        print("Relationship not found")
                    }
                }
                
                
                //ready to zip
                var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                let fpURL = URL(fileURLWithPath: fp)
                let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
                //appendingPathComponent("imported2.xlsx")
                let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                // Check if the destination file exists
                if FileManager.default.fileExists(atPath: fpURL.path) {
                    // If it exists, remove it
                    try FileManager.default.removeItem(at: fpURL)
                }
                //overwrite or update xlsx
                let rlt = try FileManager.default.copyItem(at: zipFilePath, to: fpURL)//productURL
                
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Done: ", files)
                
                return nil

                
            } else {
                // Handle the case where the specified path doesn't exist
                print("File or directory does not exist at path: \(fp)")
            }
            
        } else {
            print("Document directory not found.")
        }
            
            
        } catch {
            print("Error: \(error)")
        }
        
        return nil
    }
    
    func testChangeSheetNameBox(fp: String = "", url: URL? = nil, input:String = "", cellIdxString:String = "", numFmt:Int? = 0, fString:String? = nil, sheetname: String = "", newsheetname: String = "") -> URL? {
        do {
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            // Get the sandbox directory for documents
            if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
            let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
            //
            if FileManager.default.fileExists(atPath: fp) {
                        // The specified path exists, continue with your code
                        print("File or directory exists at path: \(fp)")
                let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
                let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                        
                // Check if the subdirectory already exists
                if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                    // Create the subdirectory
                    try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                    print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
                } else {
                    // Subdirectory already exists
                    print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                    var files = try FileManager.default.contentsOfDirectory(at:
                                                                                subdirectoryURL, includingPropertiesForKeys: nil)
                    for fileURL in files {
                       do {
                           try FileManager.default.removeItem(at: fileURL)
                           print("Deleted file:", fileURL.lastPathComponent)
                       } catch {
                           print("Error deleting file:", error)
                       }
                    }
                    
                    files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                    print("Subdirectory is now empty",files)
                }
                
                // Construct the URL for the destination file
                let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
                //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
               
                // Check if the file already exists at the destination
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    print("File already exists at the destination.")
                    // Remove destination file if it already exists
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                } else {
                    // Move the file to the subdirectory
                    try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                    print("File moved successfully to: \(destinationURL.path)")
                }
                
                do {
                    //unzip
                    let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                    print("File unzipped successfully.")
                } catch {
                    print("Error unzipping file: \(error)")
                }
                
                do {
                    //delete imported2.zip or imported2.xlsx
                    try FileManager.default.removeItem(at: destinationURL)
                    print("Deleted zip file:", destinationURL)
                } catch {
                    print("Error deleting file:", error)
                }
                
                //starts here
                //workbook
                let wkbookDirectoryURL = subdirectoryURL.appendingPathComponent("xl").appendingPathComponent("workbook.xml")
                var xmlString3 = try? String(contentsOf: wkbookDirectoryURL)
                var rIdValue = ""
                var sheetIdValue = ""
                var snippet = ""
                //xl/workbook
                // Define regex pattern to match the sheet snippet
                let pattern = #"<sheet [^>]*name="\#(sheetname)"[^>]*>"#
                if let range = xmlString3?.range(of: pattern, options: .regularExpression) {
                    snippet = String(xmlString3![range])
                    print("snippet",snippet) // Output: <sheet name="Sheet1" sheetId="1" r:id="rId1"/>
                    let pattern2 = #"r:id="([^"]+)""#
                    if let regex2 = try? NSRegularExpression(pattern: pattern2),
                       let match2 = regex2.firstMatch(in: snippet, range: NSRange(snippet.startIndex..., in: snippet)) {
                        if let range2 = Range(match2.range(at: 1), in: snippet) {
                            rIdValue = String(snippet[range2])
                            print(rIdValue) // Output: rId1
                        }
                    } else {
                        print("r:id not found")
                    }
                    let pattern3 = #"sheetId="([^"]+)""#
                    if let regex3 = try? NSRegularExpression(pattern: pattern3),
                       let match3 = regex3.firstMatch(in: snippet, range: NSRange(snippet.startIndex..., in: snippet)) {
                        if let range3 = Range(match3.range(at: 1), in: snippet) {
                            sheetIdValue = String(snippet[range3])
                            print(sheetIdValue) // Output: rId1
                        }
                    } else {
                        print("sheetId not found")
                    }
                } else {
                    print("Sheet not found")
                }
                
                
                
                if rIdValue != "" && snippet != "" && sheetIdValue != ""{
                    let newone = snippet.replacingOccurrences(of: sheetname, with: newsheetname)
                    xmlString3 = xmlString3?.replacingOccurrences(of: snippet, with: newone)
                    
                    //sort
                    let sortedXML = helperReorderSheetsByName(xmlString: xmlString3!)
                    print(sortedXML)
                    do{
                        try sortedXML.write(to: wkbookDirectoryURL, atomically: true, encoding: .utf8)
                    }catch{
                        print("Error occured in process xmlString3?.write")
                    }
                }
                
                
                //ready to zip
                var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                let fpURL = URL(fileURLWithPath: fp)
                let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
                //appendingPathComponent("imported2.xlsx")
                let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                // Check if the destination file exists
                if FileManager.default.fileExists(atPath: fpURL.path) {
                    // If it exists, remove it
                    try FileManager.default.removeItem(at: fpURL)
                }
                //overwrite or update xlsx
                let rlt = try FileManager.default.copyItem(at: zipFilePath, to: fpURL)//productURL
                
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Done: ", files)
                
                return nil

                
            } else {
                // Handle the case where the specified path doesn't exist
                print("File or directory does not exist at path: \(fp)")
            }
            
        } else {
            print("Document directory not found.")
        }
            
            
        } catch {
            print("Error: \(error)")
        }
        
        return nil
    }
    
    
    func writeXlsxEmail(fp: String = "", url: URL? = nil) -> URL? {
        do {
        // Get the sandbox directory for documents
        if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
        let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
        //
        if FileManager.default.fileExists(atPath: fp) {
                    // The specified path exists, continue with your code
                    print("File or directory exists at path: \(fp)")
            let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
            let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                    
            // Check if the subdirectory already exists
            if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                // Create the subdirectory
                try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
            } else {
                // Subdirectory already exists
                print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                var files = try FileManager.default.contentsOfDirectory(at:
                                                                            subdirectoryURL, includingPropertiesForKeys: nil)
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Subdirectory is now empty",files)
            }
            
            // Construct the URL for the destination file
            let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
            //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
           
            // Check if the file already exists at the destination
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                print("File already exists at the destination.")
                // Remove destination file if it already exists
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    try FileManager.default.removeItem(at: destinationURL)
                }
            } else {
                // Move the file to the subdirectory
                try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                print("File moved successfully to: \(destinationURL.path)")
            }
            
            do {
                //unzip
                let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                print("File unzipped successfully.")
            } catch {
                print("Error unzipping file: \(error)")
            }
            
            
            
            do {
                //delete imported2.zip or imported2.xlsx
                try FileManager.default.removeItem(at: destinationURL)
                print("Deleted zip file:", destinationURL)
            } catch {
                print("Error deleting file:", error)
            }
            
          
            
            //ready to zip
            var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
            //"importedExcel"
            let fpURL = URL(fileURLWithPath: fp)
            let productURL = subdirectoryURL.appendingPathComponent(fpURL.lastPathComponent)
            //appendingPathComponent("imported2.xlsx")
            let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
            let rlt = try FileManager.default.copyItem(at: zipFilePath, to: productURL)
            
            files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
            print("Done: ", files)
            
            return productURL

            
        } else {
            // Handle the case where the specified path doesn't exist
            print("File or directory does not exist at path: \(fp)")
        }
        
        } else {
            print("Document directory not found.")
        }
        
        
        } catch {
            print("Error: \(error)")
        }

            return nil
    }
    
    func removeXlsxBackup(forFileFill: Bool = false) -> Bool? {
        do {
            let backupDirURL = ExcelHelper().getBackupDirectory(forFileFill: forFileFill)
            if (backupDirURL == nil){
                print("Invalid backupDir, return nil")
                return nil
            }
       
            let fileURLs = try FileManager.default.contentsOfDirectory(at: backupDirURL!, includingPropertiesForKeys: nil)

            for fileURL in fileURLs {
                if fileURL.lastPathComponent.hasPrefix("before_") {
                    try FileManager.default.removeItem(at: fileURL)
                    print("🗑️ Deleted old prefix file: \(fileURL.lastPathComponent)")
                }
            }
            return true

            
        } catch {
            print("Error: \(error)")
        }

        return false
    }
    
    func writeXlsxBackup(fp: String = "", url: URL? = nil,isAutoSave:Bool = false,msg:String = "",filename:String="",filenameSuffix:String="") -> URL? {
        do {
        // Get the sandbox directory for documents
        if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
        let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
        //
        if FileManager.default.fileExists(atPath: fp) {
                    // The specified path exists, continue with your code
                    print("File or directory exists at path: \(fp)")
            let directoryURL =  URL.init(fileURLWithPath: fp).deletingLastPathComponent()
            let subdirectoryURL = directoryURL.appendingPathComponent("importedExcel")
                    
            // Check if the subdirectory already exists
            if !FileManager.default.fileExists(atPath: subdirectoryURL.path) {
                // Create the subdirectory
                try FileManager.default.createDirectory(at: subdirectoryURL, withIntermediateDirectories: true, attributes: nil)
                print("Subdirectory created successfully at path: \(subdirectoryURL.path)")
            } else {
                // Subdirectory already exists
                print("Subdirectory already exists at path: \(subdirectoryURL.path)")
                var files = try FileManager.default.contentsOfDirectory(at:
                                                                            subdirectoryURL, includingPropertiesForKeys: nil)
                for fileURL in files {
                   do {
                       try FileManager.default.removeItem(at: fileURL)
                       print("Deleted file:", fileURL.lastPathComponent)
                   } catch {
                       print("Error deleting file:", error)
                   }
                }
                
                files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
                print("Subdirectory is now empty",files)
            }
            
            // Construct the URL for the destination file
            let destinationURL = subdirectoryURL.appendingPathComponent("imported2.zip")
            //let destinationURL = subdirectoryURL.appendingPathComponent(URL.init(fileURLWithPath: fp).lastPathComponent)
           
            // Check if the file already exists at the destination
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                print("File already exists at the destination.")
                // Remove destination file if it already exists
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    try FileManager.default.removeItem(at: destinationURL)
                }
            } else {
                // Move the file to the subdirectory
                try FileManager.default.copyItem(at: URL.init(fileURLWithPath: fp), to: destinationURL)
                print("File moved successfully to: \(destinationURL.path)")
            }
            
            do {
                //unzip
                let rlt = try Zip.unzipFile(destinationURL, destination: subdirectoryURL, overwrite: true, password: nil)
                print("File unzipped successfully.")
            } catch {
                print("Error unzipping file: \(error)")
            }
            
            
            
            do {
                //delete imported2.zip or imported2.xlsx
                try FileManager.default.removeItem(at: destinationURL)
                print("Deleted zip file:", destinationURL)
            } catch {
                print("Error deleting file:", error)
            }
            
          
            
            //ready to zip
            var files = try FileManager.default.contentsOfDirectory(at:subdirectoryURL, includingPropertiesForKeys: nil)
            //"importedExcel"
            let fpURL = URL(fileURLWithPath: fp)
            // "_ff" is FileFillViewController's own marker (see its writeXlsxBackup call
            // sites) -- reused here to route its backups into their own directory instead
            // of introducing a second, parallel flag for the same distinction.
            let backupDirURL = ExcelHelper().getBackupDirectory(forFileFill: filenameSuffix == "_ff")
            if (backupDirURL == nil){
                print("Invalid backupDir, return nil")
                return nil
            }
       
            //creating backup file name
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd_HHmm"
            let timestamp = formatter.string(from: Date())

            var fileName = fpURL.lastPathComponent // initial.xlsx
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            if appd.excelfilename != ""{
                fileName = appd.excelfilename.components(separatedBy: ".").first ?? "excelfile"
            }
            
               
            var nameWithoutExtension = fpURL.deletingPathExtension().lastPathComponent // coook

            if isAutoSave == true{
                nameWithoutExtension = msg + "auto_save"
            }

            let fileExtension = fpURL.pathExtension // xlsx

            // filenameSuffix (e.g. "_ff" for FileFillViewController) tags backups by
            // which mode wrote them, without needing a separate backup directory --
            // getBackupFiles() filters on this same suffix to keep them out of
            // ViewController's backup list. Always placed immediately before the
            // extension (not before the timestamp) so both the auto-save and the
            // explicit-named-save filenames reliably end with it.
            var newFileName = "\(nameWithoutExtension)_\(timestamp)\(filenameSuffix).\(fileExtension)"

            if filename.replacingOccurrences(of: " ", with: "") != ""{
                newFileName = "\(filename)\(filenameSuffix).\(fileExtension)"
            }
            
            let backupURL = backupDirURL!.appendingPathComponent(newFileName)

            let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
            
      
            if FileManager.default.fileExists(atPath: backupURL.path) {
                try FileManager.default.removeItem(at: backupURL)
            }

            try FileManager.default.copyItem(at: zipFilePath, to: backupURL)
            
            files = try FileManager.default.contentsOfDirectory(at:backupDirURL!, includingPropertiesForKeys: nil)
            print("Bakup is made: ", files)
            
            try FileManager.default.removeItem(at: zipFilePath)
            
            return backupURL

            
        } else {
            // Handle the case where the specified path doesn't exist
            print("File or directory does not exist at path: \(fp)")
        }
        
        } else {
            print("Document directory not found.")
        }
        
        
        } catch {
            print("Error: \(error)")
        }

            return nil
    }
    
    func writeXlsxSandBox(path: URL, fileName: String) {
        do {
            // Get the sandbox directory for documents
            if let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
                let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents")
                
                // Check if the directory exists
                if FileManager.default.fileExists(atPath: driveURL.path) {
                    // Get a list of files in the directory
                    let files = try FileManager.default.contentsOfDirectory(at: driveURL, includingPropertiesForKeys: nil)
                    
                    // Zip the files (assuming you have a Zip library)
                    let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer")
                    
                    //try Zip.quickUnzipFile(zipFilePath)
                        
                    
                    if FileManager.default.fileExists(atPath: zipFilePath.path) {
                        // Copy the zip file to the specified path
                        try FileManager.default.copyItem(at: zipFilePath, to: path.appendingPathComponent(fileName))
                        print("Done: ", path.appendingPathComponent(fileName).path)
                    }
                } else {
                    print("Directory does not exist.")
                }
            } else {
                print("Document directory not found.")
            }
        } catch {
            print("Error: \(error)")
        }
    }

    
    func writeXlsx(path:URL,fileName:String){
        do{
            let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path.path), includingPropertiesForKeys: nil)
            let zipFilePath = try Zip.quickZipFiles(files, fileName: "outputInAppContainer") // Zip
            
            if FileManager.default.fileExists(atPath: zipFilePath.path) {
                //It's odd. It created file on the root directory.
                print("Done: ", zipFilePath.path)
                
                FileManager.default.secureCopyItem(at: URL(fileURLWithPath:zipFilePath.path), to:URL(fileURLWithPath: (path.appendingPathComponent(fileName).path)))
            }
        }
        catch
        {
            print("Something went wrong")
        }
    }
    
    // Function to extract row and column indices from the "r" attribute value
    func extractIndices(from attribute: String) -> (row: Int, column: String)? {
        guard let match = attribute.rangeOfCharacter(from: .decimalDigits) else {
            return nil
        }
        
        let rowString = attribute[match.lowerBound...]
        let columnString = attribute.prefix(upTo: match.lowerBound)
        
        if let row = Int(rowString), !columnString.isEmpty {
            return (row, String(columnString))
        } else {
            return nil
        }
    }

    func extractSheetDataSubstring(from input: String) -> String? {
        let pattern = "<sheetData>(.*?)</sheetData>"
        if let range = input.range(of: pattern, options: .regularExpression) {
            return String(input[range])
        }
        return nil
    }
    
    func extractFunctionSubstring(from input: String) -> String? {
        let pattern1 = "<f.*?/>"
        if let range = input.range(of: pattern1, options: .regularExpression) {
            return String(input[range])
        }
        
        let pattern2 = "<f>(.*?)</f>"
        if let range = input.range(of: pattern2, options: .regularExpression) {
            return String(input[range])
        }
        return ""
    }
    
    //TODO
    //b: Boolean (0 or 1)
    //d: Date (in ISO 8601 format)
    //e: Error (error message text)
    //inlineStr: Inline string (actual string value stored directly in the cell element)
    //n: Number
    //s: Shared string (an index to the shared string table)
    func extractFunctionTtagSubstring(from input: String) -> String? {
        if input.contains("t=\"str\""){
            return "t=\"str\""
        }
        if input.contains("t=\"str\""){
            return "t=\"str\""
        }
        return ""
    }
    
    /// Range of the worksheet's whole <sheetData ...>...</sheetData> (or
    /// self-closing <sheetData/>) element, found by literal anchors so it
    /// works across line breaks and stays linear on multi-MB sheets.
    /// Only unprefixed -- callers that rebuild <sheetData> write unprefixed
    /// <row>/<c> tags, which would be invalid inside an "x:"-prefixed sheet.
    static func sheetDataRange(in xml: String) -> Range<String.Index>? {
        guard let found = sheetDataElement(in: xml), found.prefix.isEmpty else { return nil }
        return found.range
    }

    /// Like sheetDataRange, but also accepts a namespace-prefixed element
    /// (<x:sheetData>, as written by the .NET Open XML SDK) and reports the
    /// prefix ("x:" or "").
    static func sheetDataElement(in xml: String) -> (range: Range<String.Index>, prefix: String)? {
        var searchFrom = xml.startIndex
        while let hit = xml.range(of: "sheetData", range: searchFrom..<xml.endIndex) {
            searchFrom = hit.upperBound
            // Walk back over an optional "prefix:" to the "<".
            var p = hit.lowerBound
            var prefix = ""
            if p > xml.startIndex, xml[xml.index(before: p)] == ":" {
                let colon = xml.index(before: p)
                var q = colon
                while q > xml.startIndex {
                    let c = xml[xml.index(before: q)]
                    guard c.isLetter || c.isNumber || c == "_" || c == "-" || c == "." else { break }
                    q = xml.index(before: q)
                }
                guard q < colon else { continue }
                prefix = String(xml[q...colon])
                p = q
            }
            guard p > xml.startIndex, xml[xml.index(before: p)] == "<" else { continue }
            let open = xml.index(before: p)
            // Skip a longer tag name that merely starts with "sheetData".
            guard hit.upperBound < xml.endIndex else { return nil }
            let next = xml[hit.upperBound]
            guard next == ">" || next == "/" || next == " " || next == "\t" || next == "\n" || next == "\r" else { continue }
            guard let tagEnd = xml.range(of: ">", range: hit.upperBound..<xml.endIndex) else { return nil }
            if xml[xml.index(before: tagEnd.lowerBound)] == "/" {
                return (open..<tagEnd.upperBound, prefix)
            }
            guard let close = xml.range(of: "</" + prefix + "sheetData>", range: tagEnd.upperBound..<xml.endIndex) else { return nil }
            return (open..<close.upperBound, prefix)
        }
        return nil
    }

    // MARK: - Add / duplicate sheet helpers (pure, unit-tested)

    static let spreadsheetMainNS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    static let officeRelNS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

    static func xmlAttributeEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// A relationship Id not yet used in workbook.xml.rels. Excel numbers
    /// them rId1, rId2...; other writers (e.g. the .NET Open XML SDK) use
    /// random ids like "R30efda98d0b449c4", which the old max(rIdN)+1 code
    /// force-unwrapped into a crash.
    static func nextRelationshipId(relsXML: String) -> String {
        var maxNum = 0
        var searchFrom = relsXML.startIndex
        while let r = relsXML.range(of: "Id=\"rId", range: searchFrom..<relsXML.endIndex) {
            let digits = relsXML[r.upperBound...].prefix(while: { $0.isNumber })
            if let n = Int(digits) { maxNum = max(maxNum, n) }
            searchFrom = r.upperBound
        }
        var n = maxNum + 1
        while relsXML.contains("Id=\"rId\(n)\"") { n += 1 }
        return "rId\(n)"
    }

    /// workbook.xml with a <sheet> entry appended to <sheets>, using the
    /// document's own prefix for the spreadsheetml namespace ("x:" or none).
    /// nil if there is no <sheets> element.
    static func workbookAddingSheet(_ xml: String, name: String, sheetId: Int, relId: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "</([A-Za-z_][A-Za-z0-9_.-]*:)?sheets>"),
              let m = regex.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)),
              let closeRange = Range(m.range, in: xml) else { return nil }
        let prefix = Range(m.range(at: 1), in: xml).map { String(xml[$0]) } ?? ""
        let entry = "<\(prefix)sheet name=\"\(xmlAttributeEscape(name))\" sheetId=\"\(sheetId)\" r:id=\"\(relId)\" xmlns:r=\"\(officeRelNS)\"/>"
        var out = xml
        out.replaceSubrange(closeRange.lowerBound..<closeRange.lowerBound, with: entry)
        return out
    }

    /// [Content_Types].xml with an Override for a new worksheet part. Without
    /// it the part falls back to the "xml" Default -- application/xml in
    /// Excel's own files, the *workbook* type in Open XML SDK ones.
    static func contentTypesAddingWorksheet(_ xml: String, partName: String) -> String {
        contentTypesAdding(xml, partName: partName,
                           contentType: "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml")
    }

    static func contentTypesAdding(_ xml: String, partName: String, contentType: String) -> String {
        guard !xml.contains("PartName=\"\(partName)\""), let close = xml.range(of: "</Types>") else { return xml }
        var out = xml
        out.replaceSubrange(close.lowerBound..<close.lowerBound,
                            with: "<Override PartName=\"\(partName)\" ContentType=\"\(contentType)\"/>")
        return out
    }

    /// A new worksheet document, optionally holding a copied <sheetData>.
    /// A prefixed copy (<x:sheetData>) gets its prefix declared on the root.
    static func newWorksheetXML(copySheetData: String) -> String {
        var prefixDecl = ""
        var body = "<sheetData/>"
        if !copySheetData.isEmpty {
            body = copySheetData
            if let found = sheetDataElement(in: copySheetData), !found.prefix.isEmpty {
                prefixDecl = " xmlns:\(found.prefix.dropLast())=\"\(spreadsheetMainNS)\""
            }
        }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><worksheet xmlns=\"\(spreadsheetMainNS)\" xmlns:r=\"\(officeRelNS)\"\(prefixDecl)>\(body)</worksheet>"
    }

    func testStringUniqueAry(url:URL? = nil)->[String]?{
        if let url2 = url{
            let xmlData = try? Data(contentsOf: url2)
            if (xmlData != nil){
                let parser = XMLParser(data: xmlData!)
                // Set XMLParserDelegate
                let delegate = SharedStringsParserDelegate()
                parser.delegate = delegate

                if parser.parse() {
                    return delegate.sis
                }
            }
        }
        return []
    }


}
extension FileManager {
    open func writeXml(folder:String,filename:String,content:String) -> Bool{
        let driveURL = FileManager.default.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Documents").appendingPathComponent(folder)
                
        print(driveURL?.absoluteString as Any)
                
        //        https://stackoverflow.com/questions/26931355/how-to-create-directory-using-swift-code-nsfilemanager/26931481
                
        do {
                if !FileManager.default.fileExists(atPath: driveURL!.absoluteString) {
                        try FileManager.default.createDirectory(at: driveURL!, withIntermediateDirectories: true, attributes: nil)
                }
            
            if (NSData(contentsOf: driveURL!.appendingPathComponent(filename)) != nil) {
                               
                try FileManager.default.removeItem(at: driveURL!.appendingPathComponent(filename))
                    print("overwritten",driveURL!)
                }

         
                try content.write(to: driveURL!.appendingPathComponent(filename), atomically: true, encoding: .utf8)
              
                
            return true
        
        } catch {
            print(error.localizedDescription);
            
            return false
                          
        }
    }
    
    open func writeXmlsandBox(folder:String,filename:String,content:String) -> Bool{
          let sandBox = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first!
        
        let driveURL = URL(fileURLWithPath: sandBox).appendingPathComponent("Documents").appendingPathComponent(folder)
                
        print(driveURL.absoluteString as Any)
                
        //        https://stackoverflow.com/questions/26931355/how-to-create-directory-using-swift-code-nsfilemanager/26931481
                
        do {
            if !FileManager.default.fileExists(atPath: driveURL.absoluteString) {
                try FileManager.default.createDirectory(at: driveURL, withIntermediateDirectories: true, attributes: nil)
                }
            
            if (NSData(contentsOf: driveURL.appendingPathComponent(filename)) != nil) {
                               
                try FileManager.default.removeItem(at: driveURL.appendingPathComponent(filename))
                print("overwritten",driveURL)
                }

         
            try content.write(to: driveURL.appendingPathComponent(filename), atomically: true, encoding: .utf8)
              
                
            return true
        
        } catch {
            print(error.localizedDescription);
            
            return false
                          
        }
    }
    
    open func getFileURLsInFolder(folder: String) -> [URL]? {
        let documentsDirectoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let folderURL = documentsDirectoryURL.appendingPathComponent(folder)
        
        do {
            let fileURLs = try FileManager.default.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil)
            return fileURLs
        } catch {
            print("Error accessing files in folder: \(error.localizedDescription)")
            return nil
        }
    }

    
    open func deleteWorksheets() -> Bool{
        let driveURL = FileManager.default.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Documents").appendingPathComponent("xl/worksheets/")
                
        print(driveURL?.absoluteString as Any)
                
        //        https://stackoverflow.com/questions/26931355/how-to-create-directory-using-swift-code-nsfilemanager/26931481
                
            do {
                let items = try FileManager.default.contentsOfDirectory(atPath: driveURL!.path)

                for item in items {
                    try FileManager.default.removeItem(at: driveURL!.appendingPathComponent(item))
                     print(item)
                }

                   
            } catch {
                                   
                return false
                                                 
            }
    

            return true
        
       
    }
    
    func uploadFileToICloud(url: URL) {
            // Implement file upload logic to iCloud Drive using FileManager or CloudKit APIs
            // For example:
            do {
                let fileManager = FileManager.default
                let iCloudURL = FileManager.default.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Documents").appendingPathComponent(url.lastPathComponent)
                try fileManager.copyItem(at: url, to: iCloudURL!)
                print("File uploaded to iCloud Drive successfully")
            } catch {
                print("Error uploading file to iCloud Drive: \(error.localizedDescription)")
            }
        }
    
    
    
}


extension StringProtocol {
    subscript(offset: Int) -> Character {
        self[index(startIndex, offsetBy: offset)]
    }
}
class XMLValidator: NSObject, XMLParserDelegate {
    
    var validationError: Error?
    
    func validateXML(xmlString: String) -> Bool {
        let parser = XMLParser(data: xmlString.data(using: .utf8)!)
        parser.delegate = self
        
        return parser.parse()
    }
    
    // MARK: - XMLParserDelegate
    
    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        validationError = parseError
    }
}
    
    
    
    //legacy
    //todo creating
//    func testUpdateValue(url:URL? = nil, vIndex:String?, index:String?, numFmtId:Int?, fString:String? = nil) -> String?{
//        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
//        //get style id
//        var styleIdx = -1
//        let slocatinIdx = appd.excelStyleLocationAlphabet.firstIndex(of: String(index!))
//        var sValueId = appd.numFmtIds.lastIndex(of: numFmtId ?? 0)
//
//        if (slocatinIdx != nil){
//            styleIdx = appd.excelStyleIdx[slocatinIdx!]
//        }
//        if let url2 = url{
//            let xmlData = try? Data(contentsOf: url2)
//            if xmlData == nil{
//                return nil
//            }
//            let parser = XMLParser(data: xmlData!)
//            // Set XMLParserDelegate
//            let delegate = CustomXMLParserDelegate()
//            parser.delegate = delegate
//
//
//            var patternFound = false
//            // Start parsing
//            if parser.parse() {
//                // Retrieve the extracted part
//                let extractedPart = delegate.extractedPart
//                //print(extractedPart)
//            }
//
//            //regular expression
//            var xmlString = try? String(contentsOf: url2)
//            let backUpXmlString = xmlString
//            var xml = XMLHash.parse(xmlString!)
//
//            // Define the regular expression pattern D3
//            let pattern4 = "<c[^>]*r=\"\(String(index!))\"[^>]*/>"//"<c r=\"\(String(index!))\".*?/>"
//            //#"<c\s+r="B1".*?</c>"#
//
//            // Create the regular expression object
//            guard let regex4 = try? NSRegularExpression(pattern: pattern4, options: []) else {
//                fatalError("Failed to create regular expression")
//            }
//
//            // Find matches in the XML string
//            let range4 = NSRange(xmlString!.startIndex..<xmlString!.endIndex, in: xmlString!)
//            let matches4 = regex4.matches(in: xmlString!, range: range4)
//
//            // Extract matching substrings
//            //TODO switch sharedString or value here or not?
//            if let match = matches4.first{
//                if let matchRange = Range(match.range, in: xmlString!) {
//                    var matchingSubstring = xmlString![matchRange].description
//                    var functionstr = ""
//                    functionstr = extractFunctionSubstring(from: matchingSubstring) ?? ""
//                    if (fString != nil){
//                        functionstr = "<f>\(fString!)</f>"
//                    }
//                    var newElement = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//
//                    if styleIdx > 0{
//                        newElement = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//                    }
//
//                    //"<c r=\"D14\" s=\"54\"><v>0.375</v></c><c r=\"E14\" s=\"55\"><v>0.75</v></c><c r=\"F14\" s=\"56\"><v>0.5</v></c><c r=\"G14\" s=\"57\"><v>0.54166666666666663</v></c><c r=\"H14\" s=\"56\"/>"
//                    let cCnt = matchingSubstring.components(separatedBy: "r=").count
//                    if cCnt == 2{
//                        xmlString = xmlString?.replacingOccurrences(of: matchingSubstring, with: newElement)
//                    }
//
//                    let validator = XMLValidator()
//                    if validator.validateXML(xmlString: xmlString!) {
//                        print("XML is valid.")
//                        return xmlString
//                    } else {
//                        print("XML is not valid.")
//                        //print(xmlString)
//                        return backUpXmlString
//                    }
//                }
//            }
//
//            // Define the regular expression pattern D3
//            let pattern3 = "<c[^>]*r=\"\(String(index!))\"[^>]*>(.*?)</c>"//"<c r=\"\(String(index!))\".*?/>"
//            //#"<c\s+r="B1".*?</c>"#
//
//            // Create the regular expression object
//            guard let regex3 = try? NSRegularExpression(pattern: pattern3, options: []) else {
//                fatalError("Failed to create regular expression")
//            }
//
//            // Find matches in the XML string
//            let range3 = NSRange(xmlString!.startIndex..<xmlString!.endIndex, in: xmlString!)
//            let matches3 = regex3.matches(in: xmlString!, range: range3)
//
//            // Extract matching substrings
//            //TODO switch sharedString or value here or not?
//            if let match = matches3.first{
//                if let matchRange = Range(match.range, in: xmlString!) {
//                    var matchingSubstring = xmlString![matchRange].description
//                    var functionstr = ""
//                    functionstr = extractFunctionSubstring(from: matchingSubstring) ?? ""
//                    if (fString != nil){
//                        functionstr = "<f>\(fString!)</f>"
//                    }
//                    var newElement = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//
//                    if styleIdx > 0{
//                        newElement = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//                    }
//
//                    //"<c r=\"D14\" s=\"54\"><v>0.375</v></c><c r=\"E14\" s=\"55\"><v>0.75</v></c><c r=\"F14\" s=\"56\"><v>0.5</v></c><c r=\"G14\" s=\"57\"><v>0.54166666666666663</v></c><c r=\"H14\" s=\"56\"/>"
//
//                    let cCnt = matchingSubstring.components(separatedBy: "r=").count
//                    if cCnt == 2{
//                        xmlString = xmlString?.replacingOccurrences(of: matchingSubstring, with: newElement)
//                    }
//
//                    let validator = XMLValidator()
//                    if validator.validateXML(xmlString: xmlString!) {
//                        print("XML is valid.")
//                        return xmlString
//                    } else {
//                        print("XML is not valid.")
//                        //print(xmlString)
//                        return backUpXmlString
//                    }
//                }
//            }
//
//
//            // Define the regular expression pattern D3
//            let pattern = "<c.*?r=\"\(String(index!))\".*?>(.*?)</c>" //#"<c\s+r="B1".*?</c>"#
//
//            // Create the regular expression object
//            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
//                fatalError("Failed to create regular expression")
//            }
//
//            // Find matches in the XML string
//            let range = NSRange(xmlString!.startIndex..<xmlString!.endIndex, in: xmlString!)
//            let matches = regex.matches(in: xmlString!, range: range)
//
//            // Extract matching substrings
//            //TODO switch sharedString or value here or not?
//            if let match = matches.first{
//                if let matchRange = Range(match.range, in: xmlString!) {
//                    var matchingSubstring = xmlString![matchRange].description
//                    //let modified = matchingSubstring.replacingOccurrences(of: "<c", with: "!<c")
//                    //var items = modified.components(separatedBy: "!")
//                    //first is always ""
//                    if matchingSubstring.contains("<row r"){
//                        matchingSubstring = matchingSubstring.components(separatedBy: "<row r").first!
//                    }
//
//                    if matchingSubstring.hasSuffix("</row>"){
//                        matchingSubstring = matchingSubstring.replacingOccurrences(of: "</row>", with: "")
//                    }
//
//                    var functionstr = ""
//                    functionstr = extractFunctionSubstring(from: matchingSubstring) ?? ""
//                    if (fString != nil){
//                        functionstr = "<f>\(fString!)</f>"
//                    }
//                    var newElement = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//
//                    if styleIdx > 0{
//                        newElement = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//                    }
//
//                    let cCnt = matchingSubstring.components(separatedBy: "r=").count
//                    if cCnt == 2{
//                        xmlString = xmlString?.replacingOccurrences(of: matchingSubstring, with: newElement)
//                    }
//
//                    let validator = XMLValidator()
//                    if validator.validateXML(xmlString: xmlString!) {
//                        print("XML is valid.")
//                        return xmlString
//                    } else {
//                        print("XML is not valid.")
//                        //print(xmlString)
//                        return backUpXmlString
//                    }
//                }
//            }
//
//            let pattern2 = "<c[^>]*r=\"\(String(index!))\"[^>]*>(.*?)</c>"
//
//            // Create the regular expression object
//            guard let regex2 = try? NSRegularExpression(pattern: pattern2, options: []) else {
//                fatalError("Failed to create regular expression")
//            }
//
//            // Find matches in the XML string
//            let range2 = NSRange(xmlString!.startIndex..<xmlString!.endIndex, in: xmlString!)
//            let matches2 = regex2.matches(in: xmlString!, range: range2)
//
//            // Extract matching substrings
//            //TODO switch sharedString or value here or not?
//            for match in matches2 {
//                if let matchRange = Range(match.range, in: xmlString!) {
//                    var matchingSubstring = xmlString![matchRange].description
//
//                    if matchingSubstring.contains("<row r"){
//                        matchingSubstring = matchingSubstring.components(separatedBy: "<row r").first!
//                    }
//
//                    if matchingSubstring.hasSuffix("</row>"){
//                        matchingSubstring = matchingSubstring.replacingOccurrences(of: "</row>", with: "")
//                    }
//
//                    var functionstr = ""
//                    functionstr = extractFunctionSubstring(from: matchingSubstring) ?? ""
//                    if (fString != nil){
//                        functionstr = "<f>\(fString!)</f>"
//                    }
//
//                    var newElement = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//
//                    if styleIdx > 0{
//                        newElement = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//                    }
//
//                    let cCnt = matchingSubstring.components(separatedBy: "r=").count
//                    if cCnt == 2{
//                        xmlString = xmlString?.replacingOccurrences(of: matchingSubstring, with: newElement)
//                    }
//
//                    let validator = XMLValidator()
//                    if validator.validateXML(xmlString: xmlString!) {
//                        print("XML is valid.")
//                        return xmlString
//                    } else {
//                        print("XML is not valid.")
//                        //print(xmlString)
//                        return backUpXmlString
//                    }
//                }
//            }
//
//            //
//
//
//            //get the list of locations
//            do {
//                var functionstr = ""
//                if (fString != nil){
//                    functionstr = "<f>\(fString!)</f>"
//                }
//
//                let row = String(index!).components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
//
//                // Retrieve all row tags
//                let patternRow = "<row r=\"\(row)\".*?>(.*?)</row>"
//                let regexRow = try NSRegularExpression(pattern: patternRow, options: [])
//
//                // Find all matches in the XML snippet
//                let matchesRow = regexRow.matches(in: xmlString!, options: [], range: NSRange(location: 0, length: xmlString!.utf16.count))
//
//                var targetRowTag = ""
//                for match in matchesRow {
//                    // Extract the row number from the match
//                    let nsRange = match.range(at: 1) // Use the capture group index
//                    if let range = Range(nsRange, in: xmlString!) {
//                        if let matchRange = Range(match.range, in: xmlString!) {
//                            targetRowTag = String(xmlString![matchRange]).description
//                            if targetRowTag.contains("/><row"){
//                                let items = targetRowTag.components(separatedBy: "/><row")
//                                if (items.first != nil){
//                                    targetRowTag = items.first! + "/>"
//                                    print(targetRowTag)
//                                }
//                            }
//                        }
//                    }
//                }
//
//                // Create a regular expression pattern to match the r attribute C4,C44
//                let pattern = #"r=\"([A-Z]+\d+)\""#
//
//                // Create a regular expression object
//                let regex = try NSRegularExpression(pattern: pattern, options: [])
//
//                // Find all matches in the XML snippet
//                let matches = regex.matches(in: targetRowTag, options: [], range: NSRange(location: 0, length: targetRowTag.utf16.count))
//
//                // Extract the r values from the matches
//                var rValues = matches.map { match -> String in
//                    guard let range = Range(match.range(at: 1), in: xmlString!) else {
//                        return ""
//                    }
//                    return String(targetRowTag[range])
//                }
//
//                // Output the list of r values D1, G1
//                //rValues.append(String(index!))
//
//                let rValues2 = rValues.sorted { (r1, r2) -> Bool in
//                    // Extract the alphabetic part of the cell reference
//                    let alphabeticPart1 = r1.prefix(while: { $0.isLetter })
//                    let alphabeticPart2 = r2.prefix(while: { $0.isLetter })
//
//                    // If the alphabetic parts are different, compare them
//                    if alphabeticPart1 != alphabeticPart2 {
//                        return alphabeticPart1 < alphabeticPart2
//                    }
//
//                    // If the alphabetic parts are the same, compare the numeric parts
//                    let numericPart1 = Int(r1.drop(while: { !$0.isNumber })) ?? 0
//                    let numericPart2 = Int(r2.drop(while: { !$0.isNumber })) ?? 0
//
//                    return numericPart1 < numericPart2
//                }
//
//                //is it first
//                if let idx = rValues2.firstIndex(of: String(index!)) {
//                    print("rowindex",idx)
//                    if idx == rValues2.count-1{
//                        var newElement = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//
//                        if styleIdx > 0{
//                            newElement = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//                        }
//
//                        var replacing = targetRowTag.replacingOccurrences(of: "</row>", with: "")
//                        replacing = replacing + newElement + "</row>"
//                        let replaced = xmlString?.replacingOccurrences(of: targetRowTag, with: replacing)
//                        print(replaced)
//                        let validator = XMLValidator()
//                        if validator.validateXML(xmlString: replaced!) {
//                            print("XML is valid.")
//                            return replaced
//                        } else {
//                            print("XML is not valid.")
//                            print(replaced)
//                            return backUpXmlString
//                        }
//                    }else{
//                        // Define the regular expression pattern D3
//                        //                    let pattern1 = "<c r=\"\(rValues2[idx+1])\".*?>(.*?)/>"
//                        //                    let pattern2 = "<c r=\"\(rValues2[idx+1])\".*?>(.*?)</c>" //#"<c\s+r="B1".*?</c>"#
//                        let pattern1 = "<c[^>]*r=\"\(rValues2[idx+1])\"[^>]*>(.*?)</c>"
//                        let pattern2 = "<c[^>]*r=\"\(rValues2[idx+1])\"[^>]*/>"
//
//                        let combinedPattern = "\(pattern1)|\(pattern2)"
//
//                        // Create the regular expression object
//                        guard let regex2 = try? NSRegularExpression(pattern: combinedPattern, options: []) else {
//                            fatalError("Failed to create regular expression")
//                        }
//
//                        // Find matches in the XML string
//                        let range = NSRange(targetRowTag.startIndex..<targetRowTag.endIndex, in: targetRowTag)
//                        let matches = regex2.matches(in: targetRowTag, range: range)
//
//                        // Extract matching substrings
//                        if let match = matches.first{
//                            if let matchRange = Range(match.range, in: targetRowTag) {
//                                var matchingSubstring = targetRowTag[matchRange].description
//
//                                if matchingSubstring.contains("<row r"){
//                                    matchingSubstring = matchingSubstring.components(separatedBy: "<row r").first!
//                                }
//
//                                if matchingSubstring.hasSuffix("</row>"){
//                                    matchingSubstring = matchingSubstring.replacingOccurrences(of: "</row>", with: "")
//                                }
//
//                                let modified = matchingSubstring.replacingOccurrences(of: "<c", with: "!<c")
//                                var items = modified.components(separatedBy: "!")
//                                //first is always ""
//                                let item = items[1] ?? ""
//                                print("item", item)
//                                var newElement = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//
//                                if styleIdx > 0{
//                                    newElement = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//                                }
//
//                                // Find the correct position to insert the new element
//                                if let range = xmlString?.range(of: item) {
//                                    // Insert the new element after the element with r="J2"
//                                    xmlString?.insert(contentsOf: newElement, at: range.lowerBound)
//                                    let validator = XMLValidator()
//                                    if validator.validateXML(xmlString: xmlString!) {
//                                        print("XML is valid.")
//                                    } else {
//                                        print("XML is not valid.")
//                                        //print(xmlString)
//                                        return backUpXmlString
//                                    }
//                                }
//                            }
//                        }
//                    }
//
//                }else{
//                    //row not exists
//                    //first c tag with sharedstring idx == nil
//                    var sortedRowcnt = [String]()
//                    var sortedRowstr = ""
//                    var sortedRowInt = [Int]()
//                    if targetRowTag == ""{
//                        //"<sheetData><row r=\"4\"><c r=\"A4\" s=\"1\"><v>10</v></c></row>"
//                        //var sValueId = appd.numFmtIds.lastIndex(of: numFmtId ?? 0)
//                        var newElement = "<sheetData><row r=\"\(row)\">" + "<c r=\"\(String(index!))\" >\(functionstr)<v>\(String(vIndex!))</v></c></row>"
//                        if (sValueId != nil && sValueId! != 0){
//                            newElement = "<sheetData><row r=\"\(row)\">" + "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(String(vIndex!))</v></c></row>"
//                        }
//
//                        if styleIdx > 0{
//                            newElement = "<sheetData><row r=\"\(row)\">" + "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(String(vIndex!))</v></c></row>"
//                        }
//
//                        var replaced = xmlString?.replacingOccurrences(of: "<sheetData>", with: newElement)
//
//                        if ((replaced?.contains("<sheetData/>")) != nil){
//                            replaced = replaced?.replacingOccurrences(of: "<sheetData/>", with: newElement + "</sheetData>")
//                        }
//
//                        xml = XMLHash.parse(replaced!)
//
//                        if let sortedRows = xml.children.first?.children.first(where: { $0.element?.name == "sheetData" })?.children{
//                            // Sort the rows based on some criteria (e.g., the value of the "r" attribute of cells)
//                            let sortedCells = sortedRows.sorted { (row1, row2) -> Bool in
//                                guard
//                                    let text1 = row1.element?.attribute(by: "r")?.text,
//                                    let text2 = row2.element?.attribute(by: "r")?.text
//
//                                else {
//                                    return false
//                                }
//
//                                return text1 < text2
//                            }
//
//                            // Use the sorted cells
//                            // For example, print them
//                            for cell in sortedCells {
//                                let idx = cell.element?.attribute(by: "r")?.text.description
//                                sortedRowcnt.append(cell.description)
//                                sortedRowInt.append(Int(idx!)!)
//                                sortedRowstr += cell.description
//                            }
//                        }
//
//                        if let sheetDataSubstring = extractSheetDataSubstring(from: replaced!) {
//
//                            let zippedArray = zip(sortedRowcnt, sortedRowInt)
//
//                            // Sort the zipped array based on the second element (sortedRowInt)
//                            let sortedZippedArray = zippedArray.sorted { $0.1 < $1.1 }
//
//                            // Extract the sorted strings from the sorted zipped array
//                            let sortedStrings = sortedZippedArray.map { $0.0 }
//
//                            let rowSortedStr = replaced!.replacingOccurrences(of: sheetDataSubstring, with:"<sheetData>" + sortedStrings.joined(separator: "") + "</sheetData>")
//                            xml = XMLHash.parse(rowSortedStr)
//                        }
//
//                        let validator = XMLValidator()
//                        if validator.validateXML(xmlString: xml.description) {
//                            print("XML is valid.")
//                            return xml.description
//                        } else {
//                            print("XML is not valid.")
//                            print(xml.description)
//                            return backUpXmlString
//                        }
//                    }else{
//                        //row exists c element exists
//                        //targetRowTag   "<row r=\"1\"><c r=\"B1\" t=\"s\"><v>78</v></c></row>"
//                        var rowPart = targetRowTag
//                        if rowPart.hasSuffix("/>"){
//                            rowPart = rowPart.replacingOccurrences(of: "/>", with: ">")
//                        }
//                        if !rowPart.hasSuffix(">"){
//                            rowPart = rowPart + ">"
//                        }
//                        let rowNumber = String(index!).components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
//                        //var sValueId = appd.numFmtIds.lastIndex(of: numFmtId ?? 0)
//                        var newElement2 = "<c r=\"\(String(index!))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//                        if (sValueId != nil && sValueId! != 0){
//                            newElement2 = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//                        }
//
//                        if (styleIdx > 0){
//                            newElement2 = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(String(vIndex!))</v></c>"
//                        }
//
//
//
//                        var replacing = rowPart.replacingOccurrences(of: "</row>", with: "")
//                        replacing = replacing + newElement2 + "</row>"
//                        let replaced = xmlString?.replacingOccurrences(of: targetRowTag, with: replacing)
//                        let validator0 = XMLValidator()
//                        if validator0.validateXML(xmlString: replaced!) {
//                            print("XML is valid.")
//                        } else {
//                            print("XML is not valid.")
//                            //print(xmlString)
//                            return backUpXmlString
//                        }
//                        let old = xmlString
//                        rowPart = ""
//                        xml = XMLHash.parse(replaced!)
//                        if let rows = xml.children.first?.children.first(where: { $0.element?.name == "sheetData" })?.children {
//                            // Iterate through the rows
//                            for row in rows {
//                                // Sort the child elements (cells) within each row based on some criteria
//                                let sortedCells = row.children.sorted { (cell1: XMLIndexer, cell2: XMLIndexer) -> Bool in
//                                    // Compare cells based on some criteria (e.g., column index)
//                                    if let name1 = cell1.element?.attribute(by: "r")?.text, let name2 = cell2.element?.attribute(by: "r")?.text {
//                                        let indices1 = extractIndices(from: name1)
//                                        let indices2 = extractIndices(from: name2)
//                                        if indices1?.row.description == rowNumber{
//
//                                            // Rows are equal, compare columns
//                                            if indices1!.column < indices2!.column{
//                                                return name1 < name2
//                                            }
//                                        }
//                                    }
//
//                                    return false // Modify as per your sorting criteria
//                                }
//
//                                // Convert sortedCells back to an array of XMLIndexer objects
//                                let sortedCellsArray: [XMLIndexer] = sortedCells.map { $0 }
//
//
//
//                                // Update the children of the current row with the sorted cells
//                                // Note: You may need to find an alternative way to update the children of the row element
//                                // row.children = sortedCellsArray // This will not work due to read-only property
//
//                                // Print the sorted cells (optional)
//                                for cell in sortedCellsArray {
//                                    let name1 = (cell.element?.attribute(by: "r")?.text)!
//                                    let indices1 = extractIndices(from: name1)
//                                    if indices1?.row.description == rowNumber{
//                                        print(cell)
//                                        rowPart += cell.description
//                                    }
//                                }
//                            }
//                        } else {
//                            print("No rows found or there are no children under the specified path")
//                        }
//
//                        rowPart = rowPart.replacingOccurrences(of: "</row>", with: "")
//                        rowPart = "<row r=\"\(row)\">" + rowPart + "</row>"
//                        let final = old!.replacingOccurrences(of: targetRowTag, with: rowPart)
//                        let validator = XMLValidator()
//                        if validator.validateXML(xmlString: final) {
//                            print("XML is valid.")
//                            return final
//                        } else {
//                            print("XML is not valid.")
//                            print("xmlDESC",final)
//                            return backUpXmlString
//                        }
//                    }
//                }
//
//            } catch {
//                print("Error: \(error)")
//            }
//
//
//        }
//        return nil
//    }
//

    
//    func testUpdateFormula(url:URL? = nil, vIndex:String?, index:String?, numFmtId:Int?, fString:String? = nil, calculated:String = "") -> String?{
//        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
//        //get style id
//        var styleIdx = -1
//        let slocatinIdx = appd.excelStyleLocationAlphabet.firstIndex(of: String(index!))
//        var sValueId = appd.numFmtIds.lastIndex(of: numFmtId ?? 0)
//
//        if (slocatinIdx != nil){
//            styleIdx = appd.excelStyleIdx[slocatinIdx!]
//        }
//        if let url2 = url{
//            let xmlData = try? Data(contentsOf: url2)
//            let parser = XMLParser(data: xmlData!)
//            // Set XMLParserDelegate
//            let delegate = CustomXMLParserDelegate()
//            parser.delegate = delegate
//
//
//            var patternFound = false
//            // Start parsing
//            if parser.parse() {
//                // Retrieve the extracted part
//                let extractedPart = delegate.extractedPart
//                //print(extractedPart)
//            }
//
//            //regular expression
//            var xmlString = try? String(contentsOf: url2)
//            let backUpXmlString = xmlString
//            var xml = XMLHash.parse(xmlString!)
//
//            // Define the regular expression pattern D3
//            let pattern4 = "<c[^>]*r=\"\(String(index!))\"[^>]*/>"//"<c r=\"\(String(index!))\".*?/>"
//            //#"<c\s+r="B1".*?</c>"#
//
//            // Create the regular expression object
//            guard let regex4 = try? NSRegularExpression(pattern: pattern4, options: []) else {
//                fatalError("Failed to create regular expression")
//            }
//
//            // Find matches in the XML string
//            let range4 = NSRange(xmlString!.startIndex..<xmlString!.endIndex, in: xmlString!)
//            let matches4 = regex4.matches(in: xmlString!, range: range4)
//
//            // Extract matching substrings
//            //TODO switch sharedString or value here or not?
//            if let match = matches4.first{
//                if let matchRange = Range(match.range, in: xmlString!) {
//                    var matchingSubstring = xmlString![matchRange].description
//                    var functionstr = ""
//                    functionstr = extractFunctionSubstring(from: matchingSubstring) ?? ""
//                    if (fString != nil){
//                        functionstr = "<f>\(fString!)</f>"
//                    }
//                    if (fString == nil){
//                        functionstr = "<f>\(String(vIndex!).replacingOccurrences(of: "=", with: ""))</f>"
//                    }
//
//                    var newElement = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(calculated)</v></c>"
//
//                    if styleIdx > 0{
//                        newElement = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(calculated)</v></c>"
//                    }
//
//                    //"<c r=\"D14\" s=\"54\"><v>0.375</v></c><c r=\"E14\" s=\"55\"><v>0.75</v></c><c r=\"F14\" s=\"56\"><v>0.5</v></c><c r=\"G14\" s=\"57\"><v>0.54166666666666663</v></c><c r=\"H14\" s=\"56\"/>"
//                    xmlString = xmlString?.replacingOccurrences(of: matchingSubstring, with: newElement)
//
//                    let validator = XMLValidator()
//                    if validator.validateXML(xmlString: xmlString!) {
//                        print("XML is valid.")
//                        return xmlString
//                    } else {
//                        print("XML is not valid.")
//                        //print(xmlString)
//                        return backUpXmlString
//                    }
//                }
//            }
//
//            // Define the regular expression pattern D3
//            let pattern3 = "<c[^>]*r=\"\(String(index!))\"[^>]*>(.*?)</c>"//"<c r=\"\(String(index!))\".*?/>"
//            //#"<c\s+r="B1".*?</c>"#
//
//            // Create the regular expression object
//            guard let regex3 = try? NSRegularExpression(pattern: pattern3, options: []) else {
//                fatalError("Failed to create regular expression")
//            }
//
//            // Find matches in the XML string
//            let range3 = NSRange(xmlString!.startIndex..<xmlString!.endIndex, in: xmlString!)
//            let matches3 = regex3.matches(in: xmlString!, range: range3)
//
//            // Extract matching substrings
//            //TODO switch sharedString or value here or not?
//            if let match = matches3.first{
//                if let matchRange = Range(match.range, in: xmlString!) {
//                    var matchingSubstring = xmlString![matchRange].description
//                    var functionstr = ""
//                    functionstr = extractFunctionSubstring(from: matchingSubstring) ?? ""
//                    if (fString != nil){
//                        functionstr = "<f>\(fString!)</f>"
//                    }
//                    if (fString == nil){
//                        functionstr = "<f>\(String(vIndex!).replacingOccurrences(of: "=", with: ""))</f>"
//                    }
//                    //<c r="B4"><f>SUM(A1:A7)</f><v>8</v></c>
//                    var newElement = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(calculated)</v></c>"
//
//                    if styleIdx > 0{
//                        newElement = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(calculated)</v></c>"
//                    }
//
//                    //"<c r=\"D14\" s=\"54\"><v>0.375</v></c><c r=\"E14\" s=\"55\"><v>0.75</v></c><c r=\"F14\" s=\"56\"><v>0.5</v></c><c r=\"G14\" s=\"57\"><v>0.54166666666666663</v></c><c r=\"H14\" s=\"56\"/>"
//
//                    xmlString = xmlString?.replacingOccurrences(of: matchingSubstring, with: newElement)
//
//                    let validator = XMLValidator()
//                    if validator.validateXML(xmlString: xmlString!) {
//                        print("XML is valid.")
//                        return xmlString
//                    } else {
//                        print("XML is not valid.")
//                        //print(xmlString)
//                        return backUpXmlString
//                    }
//                }
//            }
//
//
//            //get the list of locations
//            do {
//                var functionstr = ""
//                if (fString != nil){
//                    functionstr = "<f>\(fString!)</f>"
//                }
//                if (fString == nil){
//                    functionstr = "<f>\(String(vIndex!).replacingOccurrences(of: "=", with: ""))</f>"
//                }
//                let row = String(index!).components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
//
//                // Retrieve all row tags
//                let patternRow = "<row r=\"\(row)\".*?>(.*?)</row>"
//                let regexRow = try NSRegularExpression(pattern: patternRow, options: [])
//
//                // Find all matches in the XML snippet
//                let matchesRow = regexRow.matches(in: xmlString!, options: [], range: NSRange(location: 0, length: xmlString!.utf16.count))
//
//                var targetRowTag = ""
//                for match in matchesRow {
//                    // Extract the row number from the match
//                    let nsRange = match.range(at: 1) // Use the capture group index
//                    if let range = Range(nsRange, in: xmlString!) {
//                        if let matchRange = Range(match.range, in: xmlString!) {
//                            targetRowTag = String(xmlString![matchRange]).description
//                            if targetRowTag.contains("/><row"){
//                                let items = targetRowTag.components(separatedBy: "/><row")
//                                if (items.first != nil){
//                                    targetRowTag = items.first! + "/>"
//                                    print(targetRowTag)
//                                }
//                            }
//                        }
//                    }
//                }
//
//                // Create a regular expression pattern to match the r attribute C4,C44
//                let pattern = #"r=\"([A-Z]+\d+)\""#
//
//                // Create a regular expression object
//                let regex = try NSRegularExpression(pattern: pattern, options: [])
//
//                // Find all matches in the XML snippet
//                let matches = regex.matches(in: targetRowTag, options: [], range: NSRange(location: 0, length: targetRowTag.utf16.count))
//
//                // Extract the r values from the matches
//                var rValues = matches.map { match -> String in
//                    guard let range = Range(match.range(at: 1), in: xmlString!) else {
//                        return ""
//                    }
//                    return String(targetRowTag[range])
//                }
//
//                // Output the list of r values D1, G1
//                //rValues.append(String(index!))
//
//                let rValues2 = rValues.sorted { (r1, r2) -> Bool in
//                    // Extract the alphabetic part of the cell reference
//                    let alphabeticPart1 = r1.prefix(while: { $0.isLetter })
//                    let alphabeticPart2 = r2.prefix(while: { $0.isLetter })
//
//                    // If the alphabetic parts are different, compare them
//                    if alphabeticPart1 != alphabeticPart2 {
//                        return alphabeticPart1 < alphabeticPart2
//                    }
//
//                    // If the alphabetic parts are the same, compare the numeric parts
//                    let numericPart1 = Int(r1.drop(while: { !$0.isNumber })) ?? 0
//                    let numericPart2 = Int(r2.drop(while: { !$0.isNumber })) ?? 0
//
//                    return numericPart1 < numericPart2
//                }
//
//                //is it first
//                if let idx = rValues2.firstIndex(of: String(index!)) {
//                    print("rowindex",idx)
//                    if idx == rValues2.count-1{
//                        var newElement = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(calculated)</v></c>"
//
//                        if styleIdx > 0{
//                            newElement = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(calculated)</v></c>"
//                        }
//
//                        var replacing = targetRowTag.replacingOccurrences(of: "</row>", with: "")
//                        replacing = replacing + newElement + "</row>"
//                        let replaced = xmlString?.replacingOccurrences(of: targetRowTag, with: replacing)
//                        print(replaced)
//                        let validator = XMLValidator()
//                        if validator.validateXML(xmlString: replaced!) {
//                            print("XML is valid.")
//                            return replaced
//                        } else {
//                            print("XML is not valid.")
//                            print(replaced)
//                            return backUpXmlString
//                        }
//                    }else{
//                        // Define the regular expression pattern D3
//                        //                    let pattern1 = "<c r=\"\(rValues2[idx+1])\".*?>(.*?)/>"
//                        //                    let pattern2 = "<c r=\"\(rValues2[idx+1])\".*?>(.*?)</c>" //#"<c\s+r="B1".*?</c>"#
//                        let pattern1 = "<c[^>]*r=\"\(rValues2[idx+1])\"[^>]*>(.*?)</c>"
//                        let pattern2 = "<c[^>]*r=\"\(rValues2[idx+1])\"[^>]*/>"
//
//                        let combinedPattern = "\(pattern1)|\(pattern2)"
//
//                        // Create the regular expression object
//                        guard let regex2 = try? NSRegularExpression(pattern: combinedPattern, options: []) else {
//                            fatalError("Failed to create regular expression")
//                        }
//
//                        // Find matches in the XML string
//                        let range = NSRange(targetRowTag.startIndex..<targetRowTag.endIndex, in: targetRowTag)
//                        let matches = regex2.matches(in: targetRowTag, range: range)
//
//                        // Extract matching substrings
//                        if let match = matches.first{
//                            if let matchRange = Range(match.range, in: targetRowTag) {
//                                var matchingSubstring = targetRowTag[matchRange].description
//
//                                if matchingSubstring.contains("<row r"){
//                                    matchingSubstring = matchingSubstring.components(separatedBy: "<row r").first!
//                                }
//
//                                if matchingSubstring.hasSuffix("</row>"){
//                                    matchingSubstring = matchingSubstring.replacingOccurrences(of: "</row>", with: "")
//                                }
//
//                                let modified = matchingSubstring.replacingOccurrences(of: "<c", with: "!<c")
//                                var items = modified.components(separatedBy: "!")
//                                //first is always ""
//                                let item = items[1] ?? ""
//                                print("item", item)
//                                var newElement = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(calculated)</v></c>"
//
//                                if styleIdx > 0{
//                                    newElement = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(calculated)</v></c>"
//                                }
//
//                                // Find the correct position to insert the new element
//                                if let range = xmlString?.range(of: item) {
//                                    // Insert the new element after the element with r="J2"
//                                    xmlString?.insert(contentsOf: newElement, at: range.lowerBound)
//                                    let validator = XMLValidator()
//                                    if validator.validateXML(xmlString: xmlString!) {
//                                        print("XML is valid.")
//                                    } else {
//                                        print("XML is not valid.")
//                                        //print(xmlString)
//                                        return backUpXmlString
//                                    }
//                                }
//                            }
//                        }
//                    }
//
//                }else{
//                    //row not exists
//                    //first c tag with sharedstring idx == nil
//                    var sortedRowcnt = [String]()
//                    var sortedRowstr = ""
//                    var sortedRowInt = [Int]()
//                    if targetRowTag == ""{
//                        //"<sheetData><row r=\"4\"><c r=\"A4\" s=\"1\"><v>10</v></c></row>"
//                        //var sValueId = appd.numFmtIds.lastIndex(of: numFmtId ?? 0)
//                        var newElement = "<sheetData><row r=\"\(row)\">" + "<c r=\"\(String(index!))\" >\(functionstr)<v>\(calculated)</v></c></row>"
//                        if (sValueId != nil && sValueId! != 0){
//                            newElement = "<sheetData><row r=\"\(row)\">" + "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(calculated)</v></c></row>"
//                        }
//
//                        if styleIdx > 0{
//                            newElement = "<sheetData><row r=\"\(row)\">" + "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(calculated)</v></c></row>"
//                        }
//
//                        var replaced = xmlString?.replacingOccurrences(of: "<sheetData>", with: newElement)
//
//                        if ((replaced?.contains("<sheetData/>")) != nil){
//                            replaced = replaced?.replacingOccurrences(of: "<sheetData/>", with: newElement + "</sheetData>")
//                        }
//
//                        xml = XMLHash.parse(replaced!)
//
//                        if let sortedRows = xml.children.first?.children.first(where: { $0.element?.name == "sheetData" })?.children{
//                            // Sort the rows based on some criteria (e.g., the value of the "r" attribute of cells)
//                            let sortedCells = sortedRows.sorted { (row1, row2) -> Bool in
//                                guard
//                                    let text1 = row1.element?.attribute(by: "r")?.text,
//                                    let text2 = row2.element?.attribute(by: "r")?.text
//
//                                else {
//                                    return false
//                                }
//
//                                return text1 < text2
//                            }
//
//                            // Use the sorted cells
//                            // For example, print them
//                            for cell in sortedCells {
//                                let idx = cell.element?.attribute(by: "r")?.text.description
//                                sortedRowcnt.append(cell.description)
//                                sortedRowInt.append(Int(idx!)!)
//                                sortedRowstr += cell.description
//                            }
//                        }
//
//                        if let sheetDataSubstring = extractSheetDataSubstring(from: replaced!) {
//
//                            let zippedArray = zip(sortedRowcnt, sortedRowInt)
//
//                            // Sort the zipped array based on the second element (sortedRowInt)
//                            let sortedZippedArray = zippedArray.sorted { $0.1 < $1.1 }
//
//                            // Extract the sorted strings from the sorted zipped array
//                            let sortedStrings = sortedZippedArray.map { $0.0 }
//
//                            let rowSortedStr = replaced!.replacingOccurrences(of: sheetDataSubstring, with:"<sheetData>" + sortedStrings.joined(separator: "") + "</sheetData>")
//                            xml = XMLHash.parse(rowSortedStr)
//                        }
//
//                        let validator = XMLValidator()
//                        if validator.validateXML(xmlString: xml.description) {
//                            print("XML is valid.")
//                            return xml.description
//                        } else {
//                            print("XML is not valid.")
//                            print(xml.description)
//                            return backUpXmlString
//                        }
//                    }else{
//                        //row exists c element exists
//                        //targetRowTag   "<row r=\"1\"><c r=\"B1\" t=\"s\"><v>78</v></c></row>"
//                        var rowPart = targetRowTag
//                        if rowPart.hasSuffix("/>"){
//                            rowPart = rowPart.replacingOccurrences(of: "/>", with: ">")
//                        }
//                        if !rowPart.hasSuffix(">"){
//                            rowPart = rowPart + ">"
//                        }
//                        let rowNumber = String(index!).components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
//                        //var sValueId = appd.numFmtIds.lastIndex(of: numFmtId ?? 0)
//                        var newElement2 = "<c r=\"\(String(index!))\">\(functionstr)<v>\(calculated)</v></c>"
//                        if (sValueId != nil && sValueId! != 0){
//                            newElement2 = "<c r=\"\(String(index!))\" s=\"\(String(sValueId!))\">\(functionstr)<v>\(calculated)</v></c>"
//                        }
//
//                        if (styleIdx > 0){
//                            newElement2 = "<c r=\"\(String(index!))\" s=\"\(String(styleIdx))\">\(functionstr)<v>\(calculated)</v></c>"
//                        }
//
//
//
//                        var replacing = rowPart.replacingOccurrences(of: "</row>", with: "")
//                        replacing = replacing + newElement2 + "</row>"
//                        let replaced = xmlString?.replacingOccurrences(of: targetRowTag, with: replacing)
//                        let validator0 = XMLValidator()
//                        if validator0.validateXML(xmlString: replaced!) {
//                            print("XML is valid.")
//                        } else {
//                            print("XML is not valid.")
//                            //print(xmlString)
//                            return backUpXmlString
//                        }
//                        let old = xmlString
//                        rowPart = ""
//                        xml = XMLHash.parse(replaced!)
//                        if let rows = xml.children.first?.children.first(where: { $0.element?.name == "sheetData" })?.children {
//                            // Iterate through the rows
//                            for row in rows {
//                                // Sort the child elements (cells) within each row based on some criteria
//                                let sortedCells = row.children.sorted { (cell1: XMLIndexer, cell2: XMLIndexer) -> Bool in
//                                    // Compare cells based on some criteria (e.g., column index)
//                                    if let name1 = cell1.element?.attribute(by: "r")?.text, let name2 = cell2.element?.attribute(by: "r")?.text {
//                                        let indices1 = extractIndices(from: name1)
//                                        let indices2 = extractIndices(from: name2)
//                                        if indices1?.row.description == rowNumber{
//
//                                            // Rows are equal, compare columns
//                                            if indices1!.column < indices2!.column{
//                                                return name1 < name2
//                                            }
//                                        }
//                                    }
//
//                                    return false // Modify as per your sorting criteria
//                                }
//
//                                // Convert sortedCells back to an array of XMLIndexer objects
//                                let sortedCellsArray: [XMLIndexer] = sortedCells.map { $0 }
//
//
//
//                                // Update the children of the current row with the sorted cells
//                                // Note: You may need to find an alternative way to update the children of the row element
//                                // row.children = sortedCellsArray // This will not work due to read-only property
//
//                                // Print the sorted cells (optional)
//                                for cell in sortedCellsArray {
//                                    let name1 = (cell.element?.attribute(by: "r")?.text)!
//                                    let indices1 = extractIndices(from: name1)
//                                    if indices1?.row.description == rowNumber{
//                                        print(cell)
//                                        rowPart += cell.description
//                                    }
//                                }
//                            }
//                        } else {
//                            print("No rows found or there are no children under the specified path")
//                        }
//
//                        rowPart = rowPart.replacingOccurrences(of: "</row>", with: "")
//                        rowPart = "<row r=\"\(row)\">" + rowPart + "</row>"
//                        let final = old!.replacingOccurrences(of: targetRowTag, with: rowPart)
//                        let validator = XMLValidator()
//                        if validator.validateXML(xmlString: final) {
//                            print("XML is valid.")
//                            return final
//                        } else {
//                            print("XML is not valid.")
//                            print("xmlDESC",final)
//                            return backUpXmlString
//                        }
//                    }
//                }
//
//            } catch {
//                print("Error: \(error)")
//            }
//
//
//        }
//        return nil
//    }


extension Service {
    // Some producers write a part entirely with a namespace prefix bound to
    // spreadsheetml (<x:styleSheet xmlns:x="...spreadsheetml/2006/main"><x:cellXfs>...),
    // which is legal OOXML but defeats every bare-name lookup (`name == "cellXfs"`)
    // and string splice (`"</cellXfs>"`) in testExtractStyle -- LibreOffice corpus
    // tdf122336.xlsx crashed Form Fill on open with a force-unwrap there. Rewrites
    // such a part into the equivalent default-namespace form; anything else
    // (already unprefixed, or a prefixed root that also declares a default
    // namespace, where dropping the prefix could collide) is returned unchanged.
    static func unprefixedSpreadsheetML(_ xml: String) -> String {
        guard let root = xml.range(of: #"<([A-Za-z_][\w.-]*):(styleSheet|worksheet|sst|workbook)\b[^>]*>"#,
                                   options: .regularExpression) else { return xml }
        let rootTag = String(xml[root])
        guard let colon = rootTag.firstIndex(of: ":") else { return xml }
        let prefix = String(rootTag[rootTag.index(after: rootTag.startIndex)..<colon])
        guard rootTag.contains("xmlns:\(prefix)=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"")
                || rootTag.contains("xmlns:\(prefix)=\"http://purl.oclc.org/ooxml/spreadsheetml/main\""),
              !rootTag.contains(" xmlns=") else { return xml }
        return xml
            .replacingOccurrences(of: "<\(prefix):", with: "<")
            .replacingOccurrences(of: "</\(prefix):", with: "</")
            .replacingOccurrences(of: "xmlns:\(prefix)=", with: "xmlns=")
    }
}
