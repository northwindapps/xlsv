//
//  ViewController.swift
//  MultiDirectionCollectionView
//
//  Created by 矢野悠人 on 2016/11/22.
//  Copyright © 2016年 Credera. All rights reserved.
//

import UIKit
import MessageUI
import QuartzCore
import CoreData
import Zip
import SSZipArchive
import CoreFoundation
import GoogleMobileAds

let reuseIdentifier = "customCell"
var SCREENSIZE_w = ScreenSize.SCREEN_WIDTH
var SCREENSIZE = ScreenSize.SCREEN_HEIGHT

var fontcolorClass = colorclass()

var pasteboard = UIPasteboard.general

extension UIColor {
    // Parses "#RRGGBB" strings, used for cell colors imported from an xlsx file's
    // actual font/fill color (as opposed to the app's fixed named color palette).
    convenience init?(hexString: String) {
        var hex = hexString
        if hex.hasPrefix("#") {
            hex.removeFirst()
        }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }

        let r = CGFloat((value & 0xFF0000) >> 16) / 255
        let g = CGFloat((value & 0x00FF00) >> 8) / 255
        let b = CGFloat(value & 0x0000FF) / 255
        self.init(red: r, green: g, blue: b, alpha: 1)
    }
}

class ViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate,UITextFieldDelegate,UITextViewDelegate,MFMailComposeViewControllerDelegate,UICollectionViewDelegateFlowLayout,UIDocumentPickerDelegate,UIGestureRecognizerDelegate, BannerViewDelegate{

    // Temporary instrumentation for the window.rootViewController-swap leak
    // investigation (see [[project_rootviewcontroller_swap_leak]] memory note) --
    // confirms whether dismiss()-before-swap actually lets this instance deallocate.
    // Safe to remove once the fix is confirmed on-device.
    deinit {
        print("DEINIT ViewController \(ObjectIdentifier(self))")
    }

    @IBOutlet weak var unsavedDataReminder: UIButton!
    @IBOutlet weak var bannerview: BannerView!
    @IBOutlet weak var menuButton: UIButton!
    @IBOutlet weak var fileTitle: UILabel!
    
    @IBOutlet weak var FileCollectionView: UICollectionView!
    @IBOutlet weak var cellSizeSlicer: UISlider!

    // saveAsLocalJson's actual disk write (JSONSerialization + file write) used to
    // run synchronously on the main thread on every single cell-edit commit --
    // for CSV mode specifically, this fires on every keystroke-commit, and for a
    // 100k-row file that's a multi-MB JSON rebuild+write blocking the UI thread on
    // every edit. Serial (not concurrent) so saves from rapid consecutive edits
    // still land in the order they were issued -- a concurrent queue could let an
    // older edit's save finish after a newer one and silently clobber it back to
    // stale content.
    private let localJsonSaveQueue = DispatchQueue(label: "com.xlsv.viewcontroller.localJsonSave")

    var KEYBOARDLOCATION:CGFloat = 0.0
    // Input bar placement -- see Datainputview.placementFrame.
    private var lastKeyboardFrame: CGRect? // screen coordinates, from UIKeyboardWillChangeFrame
    private var inputBarMovedByUser = false // iPad: dragged by hand, leave it there
    private var isRotating = false
    @objc var List: Array<AnyObject> = []
    
    var location = [String]()
    var locationInExcel = [String]() //reset before storeinput
    var content = [String]()
    var old_localFileNames = [String]()
    //
    var search_text = ""
    var replace_text = ""
    var csview = false
    
    @IBOutlet weak var hiddenTextField: UITextField!
    
    //mergedcells
    var nousecells = [[Int]]()
    var columnNames = [String]()
    var localFileNames = [String]()
    var sum_str = ""
    
    //Font location
//    var cursor = String()
    var changeaffected = [String]()
    
    var tcolor = [String]()
    var textsize = [String]()
    var bgcolor = [String]()

    // Raw per-cell style index from the original xlsx (Cell.styleIndex / the "s"
    // attribute), loaded straight from the saved sheet JSON. "" when a cell has no
    // explicit style.
    var cellStyleId = [String]()

    // Raw <f>...</f> fragment per cell (see ExcelHelper.parseCellFormulaFragments),
    // "" for a cell with no formula. Index-aligned with content/location the
    // same way cellStyleId is -- passed straight back out on a range
    // operation instead of being reconstructed, so a shared formula (or any
    // formula) survives a row/col insert-delete/clear/copy-paste intact.
    var cellFormulaXml = [String]()

    // Excel "Format as Table" banding/header colours for the loaded sheet, set in
    // loadExcelSheet once the theme is known. Applied underneath direct cell
    // formatting -- see applyTableStyleLooks() and cellForItemAt's empty-cell path.
    var sheetTableStyles = SheetTableStyles.empty

    // Excel conditional formatting for the loaded sheet (rules parsed once per load)
    // and its current per-cell result, re-evaluated whenever values or formula
    // results change -- see refreshConditionalFormats(). Drawn over everything else
    // in cellForItemAt, never stored into bgcolor/tcolor, so it can't be saved or
    // copied as an explicit cell format.
    var sheetConditionalFormats = SheetConditionalFormats.empty
    var cfLooks = [String: CFLook]()

    // Resolved from cellStyleId + appd's style tables (populated by
    // Service.testExtractStyle) once per sheet load -- see resolveCellStyles().
    // Kept for a later xlsx export to re-emit close to the original formatting, and
    // not currently rendered anywhere else.
    var cellBold = [String]()
    var cellItalic = [String]()
    var cellFontName = [String]()   // xlsx <font><name val>, "" = system font
    var cellUnderline = [String]()
    var cellStrike = [String]()
    var cellBorderLeftStyle = [String]()
    var cellBorderLeftColor = [String]()
    var cellBorderRightStyle = [String]()
    var cellBorderRightColor = [String]()
    var cellBorderTopStyle = [String]()
    var cellBorderTopColor = [String]()
    var cellBorderBottomStyle = [String]()
    var cellBorderBottomColor = [String]()
    var cellHorizontalAlign = [String]()
    var cellVerticalAlign = [String]()
    var cellWrapText = [String]()


    var columninNumber = [String]()
    var rowinNumber = [String]()
    
    var COLUMNSIZE = 0
    var ROWSIZE = 0
    var FONTEDIT :String = ""
    var orientaion = ""
    var cell_scalevalue = 1.0
    var settingCellSelected = false
    
    var tag_int :Int!
    
    var current_range : NSRange!
    
    //
    var customview3 :Customview3!
    var rsview: RangeSelectionOpsView!
    
    var stringboxText = ""
    var pastemode : Bool = false
    var getvaluemode :Bool = false
    var getRefmode : Bool = false
    var clipboard = ""
    
    //http://stackoverflow.com/questions/28360919/my-table-view-reuse-the-selected-cells-when-scroll-in-swift
    
    //http://stackoverflow.com/questions/31706404/ios-8-and-swift-call-a-function-in-another-class-from-view-controller
    //var global = ns()
    var global2 = NilController()
    
    var boolean :Bool! //coulmnsize_check
    
    //var numberview = numberkey()
    
    var calcmemory = "0"
    
    var labelsizedouble = 0.0
    var labelsizedouble2 = 0.0
    
    
    var DATABASE_STR = ""
    
    var imageData: NSData? = nil
    
    var up_bool = false
    var down_bool = false
    var right_bool = false
    var left_bool = false

    // Double-tap on a data cell opens a small panel to patch that cell's
    // column width / row height (see handleDoubleTapToOpenCellSizePatch).
    // Range selection now starts from the diamond drag handle on the
    // cursor cell instead (see CustomCollectionViewCell.selectionHandleView).
    var cellSizePatchSlider: CellSizePatchSlider?

    // Post-edit refresh strategy for a single-cell commit. true: patch the
    // JSON sidecar cache from the in-memory state storeInput()/excelEntry()
    // already set, skipping the xlsx unzip/reparse in loadExcelSheet ->
    // readExcel2 (see patchJsonCacheAndRefresh). false: fall back to the
    // original full loadExcelSheet() reload. Kept as a switch rather than
    // replacing loadExcelSheet's call sites outright so the known-correct
    // path stays reachable; can be exposed in a settings view later.
    var useFastCellEditReload = true

    // Row filter (see Datafilter.swift/.xib -- dialog opened by tapping a
    // column header). columnFilters is keyed by column index (indexPath.item);
    // a column's comparisons are ANDed together (e.g. ">=10,<=20" makes a
    // range), and columns are ANDed with each other. filteredOutRows is
    // computed once by applyRowFilters() -- "before rendering cells", per the
    // request -- rather than re-evaluated per cell during scroll.
    struct ColumnFilterCondition {
        enum Operator: String {
            case equal = "=="
            case greaterOrEqual = ">="
            case lessOrEqual = "<="
            case greater = ">"
            case less = "<"
        }
        struct Comparison {
            var op: Operator
            var operand: String
        }
        var comparisons: [Comparison]

        // Parses a comma-separated chain of comparisons (e.g. ">=10,<=20"
        // for a range, "==apple", or a bare "apple" as shorthand for
        // "==apple"). Longer operators (==, >=, <=) are checked before their
        // single-char prefixes (>, <) so ">=10" isn't misread as ">"+"=10".
        static func parse(_ input: String) -> ColumnFilterCondition? {
            let parts = input.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !parts.isEmpty else { return nil }
            let comparisons: [Comparison] = parts.map { part in
                for op: Operator in [.equal, .greaterOrEqual, .lessOrEqual, .greater, .less] {
                    if part.hasPrefix(op.rawValue) {
                        let operand = String(part.dropFirst(op.rawValue.count)).trimmingCharacters(in: .whitespaces)
                        return Comparison(op: op, operand: operand)
                    }
                }
                return Comparison(op: .equal, operand: part)
            }
            return ColumnFilterCondition(comparisons: comparisons)
        }

        // Reconstructs the parseable text this condition came from, so
        // reopening the dialog on an already-filtered column shows what was
        // typed rather than starting blank.
        func displayString() -> String {
            comparisons.map { $0.op.rawValue + $0.operand }.joined(separator: ",")
        }

        func matches(_ rawValue: String) -> Bool {
            // Double.init(String) does not trim whitespace/newlines -- a cell
            // value like "50\n" or "50 " (trailing content stored alongside
            // the number, e.g. from a pasted/imported value) would otherwise
            // fail to parse and silently drop out of every numeric
            // comparison, even == against the exact same number.
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            for c in comparisons {
                switch c.op {
                case .equal:
                    if let opNum = Double(c.operand), let valNum = Double(value) {
                        if valNum != opNum { return false }
                    } else if value != c.operand {
                        return false
                    }
                case .greaterOrEqual, .lessOrEqual, .greater, .less:
                    guard let opNum = Double(c.operand), let valNum = Double(value) else { return false }
                    switch c.op {
                    case .greaterOrEqual: if !(valNum >= opNum) { return false }
                    case .lessOrEqual: if !(valNum <= opNum) { return false }
                    case .greater: if !(valNum > opNum) { return false }
                    case .less: if !(valNum < opNum) { return false }
                    case .equal: break
                    }
                }
            }
            return true
        }
    }
    // Second, ANDed-in date-range condition on the same column (see
    // Datafilter.xib's datefromfield/datetofield). Deliberately a plain
    // From/To pair rather than ColumnFilterCondition's ==,>=,<=,<,> syntax --
    // filtering dates is almost always "between X and Y", and either side
    // left blank is an open-ended bound. Parsing is lenient about the
    // separator: "yyyy/mm/dd" and "yyyy-mm-dd" both work (dashes are
    // normalized to slashes before parsing against a single formatter).
    struct DateFilterCondition {
        var from: Date?
        var to: Date?

        static let dateFormatter: DateFormatter = {
            let f = DateFormatter()
            f.dateFormat = "yyyy/MM/dd"
            f.locale = Locale(identifier: "en_US_POSIX")
            return f
        }()

        private static func parseDate(_ text: String) -> Date? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return dateFormatter.date(from: trimmed.replacingOccurrences(of: "-", with: "/"))
        }

        static func parse(from fromText: String, to toText: String) -> DateFilterCondition? {
            let from = parseDate(fromText)
            let to = parseDate(toText)
            guard from != nil || to != nil else { return nil }
            return DateFilterCondition(from: from, to: to)
        }

        func fromDisplayString() -> String {
            from.map { DateFilterCondition.dateFormatter.string(from: $0) } ?? ""
        }

        func toDisplayString() -> String {
            to.map { DateFilterCondition.dateFormatter.string(from: $0) } ?? ""
        }

        func matches(_ rawValue: String) -> Bool {
            guard let value = DateFilterCondition.parseDate(rawValue) else { return false }
            if let from = from, value < from { return false }
            if let to = to, value > to { return false }
            return true
        }
    }
    var datafilter: Datafilter!
    var columnFilters: [Int: ColumnFilterCondition] = [:]
    var columnDateFilters: [Int: DateFilterCondition] = [:]
    var filteredOutRows: Set<Int> = []
    private var currentFilterColumn: Int = -1

    @IBOutlet weak var label: UILabel!
    
    @IBOutlet weak var myCollectionView: UICollectionView!
    
    
    var customview2 :Customview2!
    var Fview :formatview!
    // Programmatically-added button that opens the format panel (Fview). Sits just
    // to the right of cellSizeSlicer -- there was no entry point for the panel in
    // the storyboard. See installFormatPanelButton() / openFormatView().
    var formatPanelButton: UIButton?
    // The storyboard's inline cellSizeSlicer got squeezed to nothing once 🎨 and
    // Unsaved joined its row, so it's hidden and opened from this 🔍 button as a
    // popup instead. cellSizeSlicer stays the value store -- see
    // installCellSizePopupButton() / toggleCellSizePopup().
    var cellSizePopupButton: UIButton?
    var cellSizePopup: UIView?
    // Find panel (FindPanel.swift) and its toolbar button -- see installFindButton().
    var findButton: UIButton?
    var findPanel: FindPanel?
    var datainputview :Datainputview!
    // Dedicated panel for voice dictation -- created once on first use,
    // then just shown/hidden together with datainputview afterward (see
    // openSpeechView/closeSpeechView) rather than recreated each time.
    var speechview: speechView!
    // Single source of truth for "are we in speech mode right now" -- set
    // true only in openSpeechView(), false only in closeSpeechView(). Voice
    // commands (next/改行/delete) re-assert datainputview/speechview
    // visibility against this flag after every commit (see
    // enforceSpeechViewVisibilityIfActive()) specifically so speech mode
    // stays up until the user taps back, even if some other refresh path
    // (e.g. didSelectItemAt, run as part of every commit's collection view
    // reload) touches datainputview's visibility along the way.
    var isSpeechInputModeActive: Bool = false
    let speechInputHelper = SpeechInputHelper()
    // Every cell committed via voice since the mic was last tapped (or
    // since the last "改行"/linebreak) -- speechLineBreakCommandRange uses
    // this to find the leftmost column filled so far, so it can return
    // there one row down, the same way Excel's Tab-then-Enter does.
    var speechRowFillHistory: [(indexPath: IndexPath, value: String)] = []
    // Live speech transcript, kept separate from datainputview.stringbox.text
    // on purpose -- evaluateStringboxVoiceCommands() reads this, never the
    // visible textbox, so manual typing (which only ever touches stringbox)
    // can't be misread as a voice command. stringbox is still mirrored to
    // this value for live-dictation visual feedback, just not read back for
    // command detection.
    var speechLiveTranscript: String = ""
    // Everything already finalized with a pause-triggered ":" -- the
    // recognizer's own transcript resets to blank each time
    // appendColonAfterSpeechPause() calls startNewSegment(), so
    // speechLiveTranscript is always this prefix plus whatever the
    // recognizer has produced since, never the raw callback text alone.
    var speechCommittedPrefix: String = ""
    // Pending "append ':' after a pause" callback -- re-armed on every
    // speech update with no command in it, cancelled by a command firing
    // or by stopping the mic. See scheduleSpeechColonAppend().
    var speechColonPauseWorkItem: DispatchWorkItem?
    // How long a pause in speech has to be before it's marked with a ":".
    // Plain var (not a static let) since this is meant to become a
    // user-configurable setting later -- for now it just defaults to 1.2s.
    var speechPauseColonDelay: TimeInterval = 1.2
    var Hintview:Hint!
    
    //forexport
    var data: Data? = nil
    var byproduct: NSMutableString? = nil
    var currentindex : IndexPath!
    var cursor = ""//String! (1,1)
    var selectedSheet = 0 //initial
    
    //calculation
    var f_content = [String]()
    var f_calculated = [String]()
    var f_location_alphabet = [String]()
    var f_location = [String]()
    var input_order = [String]()
    
    // Set only while a multi-cell fill (1...10↓2, a:b:c→, ...) writes its
    // cells: the start cell's look, copied onto every other cell the fill
    // writes, Excel fill-handle style (user decision 2026-10-26). Applied in
    // excelEntry. Spreadsheet mode only.
    var fillFormatSource: (originRef: String, style: PendingStyleEdit)?
    
    //isExcelFile?
    var isExcel = false
    var isCSV = false

    // ViewController's own copy of "which file am I editing" -- unlike
    // appd.imported_xlsx_file_path (shared across every controller: FileFillViewController,
    // PlaygroundViewController, BackupTableViewController, iCloudViewController), this is
    // scoped to this instance only. ViewController no longer routes through
    // iCloudViewController and only takes files via local Backups restore, so viewDidLoad
    // claims whatever path was handed over on appd.imported_xlsx_file_path (if any) into
    // this property and clears the shared one immediately, then every read/write below
    // uses this instead.
    var local_xlsx_file_path = ""
//    var sheetIdx = 0
    
    //RangeSelection reset at the start
    var tempRangeSelected = [IndexPath]()
    
    //
    var localFileName = [String]()
    var currentFileNameCollectionViewIdx = IndexPath(item: 0, section: 0)
    // Guards the sheet-tab tap cycle below (currentFileNameCollectionViewIdx ->
    // loadExcelSheet -> action alert). Without this, tapping another tab before
    // the alert from a prior tap is dismissed overwrites currentFileNameCollectionViewIdx,
    // so the alert's Add/Duplicate/Delete/Rename actions -- which all read that shared
    // property rather than their own tap's index -- end up acting on the wrong sheet.
    private var sheetTabActionInProgress = false
    
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        myCollectionView.collectionViewLayout.invalidateLayout()
    }
    
    
    // MARK: UICollectionViewDataSource
    
    func numberOfSections(in collectionView: UICollectionView) -> Int {
        
        if collectionView === myCollectionView{
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            
            //#warning Incomplete method implementation -- Return the number of sections
            var rowsize = appd.DEFAULT_ROW_NUMBER//100

            if (UserDefaults.standard.object(forKey: "NEWRsize") != nil) {
                let v = UserDefaults.standard.object(forKey: "NEWRsize") as! Int
                if v > rowsize{
                    rowsize = v
                }
            }

            // NEWRsize in UserDefaults is stale/global, not this file's real
            // size (see isExcelSheetData's csvBranch comment) -- appd.numberofRow
            // may already hold the correct, larger value for the currently
            // loaded file, and this function must not stomp it back down to the
            // 1001 default just because myCollectionView (the header strip)
            // happened to reload.
            if appd.numberofRow > rowsize {
                rowsize = appd.numberofRow
            }

            if rowsize < 1{
                rowsize = 1
            }



            ROWSIZE = rowsize


            appd.numberofRow = rowsize

            // rowsize/ROWSIZE/appd.numberofRow above stay the *real* total
            // (row-insert/delete and other code depend on that) -- only the
            // section count actually handed to the collection view is
            // compacted, via appd.visibleRows built by applyRowFilters().
            if appd.rowFilterActive {
                return 1 + appd.visibleRows.count
            }
            return rowsize

        }else{
            return 1
        }

    }


    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        
        if collectionView === myCollectionView{
            //#warning Incomplete method implementation -- Return the number of items in the section
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            var columnsize = appd.DEFAULT_COLUMN_NUMBER //27
            if (UserDefaults.standard.object(forKey: "NEWCsize") != nil) {
                let v = UserDefaults.standard.object(forKey: "NEWCsize") as! Int
                if v > columnsize{
                    columnsize = v
                }
            }

            // See matching comment on numberOfSections's rowsize -- don't stomp
            // a correct, larger appd.numberofColumn back down to the default.
            if appd.numberofColumn > columnsize {
                columnsize = appd.numberofColumn
            }

            if columnsize < 1{
                columnsize = 1
            }

            COLUMNSIZE = columnsize// + 1

            appd.numberofColumn = columnsize

            return columnsize
            
        }else{
            
            return localFileNames.count
        }
    }
    
    //render part
    static let namedCellColors: [String: UIColor] = [
        "green": UIColor(red: 0/255, green: 102/255, blue: 0/255, alpha: 1),
        "water": UIColor(red: 0/255, green: 255/255, blue: 255/255, alpha: 1),
        "yellow": UIColor(red: 255/255, green: 255/255, blue: 0/255, alpha: 1),
        "orange": UIColor(red: 255/255, green: 102/255, blue: 0/255, alpha: 1),
        "lightGray": UIColor.lightGray,
        "magenta": UIColor(red: 255/255, green: 0/255, blue: 255/255, alpha: 1),
        "blue": UIColor(red: 51/255, green: 153/255, blue: 255/255, alpha: 1),
        "red": UIColor(red: 255/255, green: 0/255, blue: 0/255, alpha: 1),
        "brown": UIColor(red: 102/255, green: 61/255, blue: 0/255, alpha: 1),
        "purple": UIColor(red: 40/255, green: 0/255, blue: 100/255, alpha: 1),
        "gray": UIColor.gray,
        "white": UIColor.white
    ]

    func namedCellColor(_ name: String, default defaultColor: UIColor) -> UIColor {
        if name.hasPrefix("#"), let color = UIColor(hexString: name) {
            return color
        }
        return ViewController.namedCellColors[name] ?? defaultColor
    }

    // "#RRGGBB" for each name the format panel can produce -- what gets recorded
    // into pendingStyleChanges / handed to StyleTableEditor when styling an xlsx
    // cell (styles.xml only speaks explicit rgb). Kept in step with
    // namedCellColors above.
    static let namedCellColorHex: [String: String] = [
        "green": "#006600", "water": "#00FFFF", "yellow": "#FFFF00", "orange": "#FF6600",
        "lightGray": "#AAAAAA", "magenta": "#FF00FF", "blue": "#3399FF", "red": "#FF0000",
        "brown": "#663D00", "purple": "#280064", "gray": "#808080", "white": "#FFFFFF",
        "black": "#000000"
    ]

    func cellColorHex(_ name: String) -> String? {
        if name.hasPrefix("#") { return name }
        return ViewController.namedCellColorHex[name]
    }

    // Maps an xlsx <left/right/top/bottom style="..."> name to a screen border
    // width. Scaled down further from Excel's own relative weights (hair < thin
    // < medium < thick) since this app runs on phone/tablet screens, where
    // Excel-scale border weights read as disproportionately thick against a much
    // smaller, denser grid -- dash/dot patterns (dashed, dotted, dashDot, ...)
    // aren't rendered as dashes yet, just as a solid line at their base weight.
    func borderWidth(forStyle style: String) -> CGFloat {
        switch style {
        case "hair":
            return 0.3
        case "thin", "dashed", "dotted", "dashDot", "dashDotDot", "slantDashDot":
            return 0.75
        case "medium", "mediumDashed", "mediumDashDot", "mediumDashDotDot":
            return 1.5
        case "thick":
            return 2.0
        case "double":
            return 2.5
        default:
            return style.isEmpty ? 0 : 0.3
        }
    }

    // UIFont.systemFont(ofSize:).fontDescriptor.withSymbolicTraits(...) is unreliable
    // for the *dynamic* system font descriptor on iOS -- it can silently return nil
    // for bold/italic combinations, which made bold/italic quietly fall back to plain
    // regular. Apple's own boldSystemFont constructor doesn't have that problem, so
    // it's used directly for bold.
    //
    // Italic is handled separately via a synthetic shear on the font's own matrix,
    // not via the .traitItalic symbolic trait (what italicSystemFont/withSymbolicTraits
    // use under the hood). The trait only slants glyphs when the resolved font family
    // actually ships an italic face -- for non-Latin text (Japanese/Chinese/Korean),
    // iOS falls back to a CJK font (Hiragino Sans/PingFang) that has no italic design
    // at all, so the trait request silently renders upright. A shear matrix works at
    // the glyph-rendering level regardless of script or which font ends up handling
    // the actual glyphs, so it slants Latin and CJK text alike.
    private static let syntheticItalicMatrix = CGAffineTransform(a: 1, b: 0, c: CGFloat(tan(14.0 * Double.pi / 180)), d: 1, tx: 0, ty: 0)

    //
    // A named family (xlsx <font><name>) goes through UIFontDescriptor's .family so
    // the regular face is picked; .traitBold on a real (non-dynamic) family is
    // reliable, and stays regular if the family has no bold face.
    func cellFont(size: CGFloat, bold: Bool, italic: Bool, name: String = "") -> UIFont {
        let base: UIFont
        if let family = CellFontCatalog.iosFamily(forXlsxName: name) {
            var descriptor = UIFontDescriptor(fontAttributes: [.family: family])
            if bold, let boldDescriptor = descriptor.withSymbolicTraits(.traitBold) {
                descriptor = boldDescriptor
            }
            base = UIFont(descriptor: descriptor, size: size)
        } else {
            base = bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size)
        }
        guard italic else { return base }
        let slantedDescriptor = base.fontDescriptor.withMatrix(ViewController.syntheticItalicMatrix)
        return UIFont(descriptor: slantedDescriptor, size: size)
    }

    // Resolves cellStyleId (the raw per-cell style index saved at import time) into
    // actual font size/color, background color, and bold/italic/underline/strike,
    // using the style tables Service.testExtractStyle populates on appd. Must run
    // after both isExcelSheetData (location/cellStyleId) and testReadXMLSandBox
    // (appd's font/fill tables) -- see loadExcelSheet, where testReadXMLSandBox
    // already runs before isExcelSheetData, so the tables are ready in time.
    func resolveCellStyles() {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        print("DEBUG-RESOLVE table sizes: xfFontIds=\(appd.xfFontIds.count) xfFillIds=\(appd.xfFillIds.count)",
              "fontSizes=\(appd.fontSizes.count) fontColors=\(appd.fontColors.count) fillColors=\(appd.fillColors.count)")
        guard cellStyleId.count == location.count else {
            print("DEBUG-RESOLVE bailing: cellStyleId.count=\(cellStyleId.count) location.count=\(location.count)")
            return
        }

        cellBold = [String](repeating: "0", count: location.count)
        cellItalic = [String](repeating: "0", count: location.count)
        cellFontName = [String](repeating: "", count: location.count)
        cellUnderline = [String](repeating: "0", count: location.count)
        cellStrike = [String](repeating: "0", count: location.count)
        cellBorderLeftStyle = [String](repeating: "", count: location.count)
        cellBorderLeftColor = [String](repeating: "", count: location.count)
        cellBorderRightStyle = [String](repeating: "", count: location.count)
        cellBorderRightColor = [String](repeating: "", count: location.count)
        cellBorderTopStyle = [String](repeating: "", count: location.count)
        cellBorderTopColor = [String](repeating: "", count: location.count)
        cellBorderBottomStyle = [String](repeating: "", count: location.count)
        cellBorderBottomColor = [String](repeating: "", count: location.count)
        cellHorizontalAlign = [String](repeating: "", count: location.count)
        cellVerticalAlign = [String](repeating: "", count: location.count)
        cellWrapText = [String](repeating: "0", count: location.count)

        var debugInBoundsHits = 0
        var debugNonDefaultColor = 0
        var debugWithBorder = 0
        var debugWithAlign = 0
        var debugWithBold = 0
        var debugWithItalic = 0
        for i in 0..<cellStyleId.count {
            guard let styleIdx = Int(cellStyleId[i]),
                  styleIdx >= 0,
                  styleIdx < appd.xfFontIds.count,
                  styleIdx < appd.xfFillIds.count else {
                continue
            }
            debugInBoundsHits += 1

            let fontId = appd.xfFontIds[styleIdx]
            if fontId >= 0 && fontId < appd.fontSizes.count {
                if !appd.fontSizes[fontId].isEmpty {
                    textsize[i] = appd.fontSizes[fontId]
                }
                if !appd.fontColors[fontId].isEmpty {
                    tcolor[i] = appd.fontColors[fontId]
                }
                cellBold[i] = appd.fontBolds[fontId] ? "1" : "0"
                cellItalic[i] = appd.fontItalics[fontId] ? "1" : "0"
                if fontId < appd.fontNames.count { cellFontName[i] = appd.fontNames[fontId] }
                cellUnderline[i] = appd.fontUnderlines[fontId] ? "1" : "0"
                cellStrike[i] = appd.fontStrikes[fontId] ? "1" : "0"
                if cellBold[i] == "1" { debugWithBold += 1 }
                if cellItalic[i] == "1" { debugWithItalic += 1 }
            }

            let fillId = appd.xfFillIds[styleIdx]
            if fillId >= 0 && fillId < appd.fillColors.count && !appd.fillColors[fillId].isEmpty {
                bgcolor[i] = appd.fillColors[fillId]
            }

            // appd.cellXfs[styleIdx] holds the borderId for this style (the position
            // into <borders>) -- same lookup cellForItemAt's older excelStyleLocation
            // path already uses for border-presence detection.
            if styleIdx < appd.cellXfs.count {
                let borderId = appd.cellXfs[styleIdx]
                if borderId >= 0 && borderId < appd.borderLeftStyles.count {
                    cellBorderLeftStyle[i] = appd.borderLeftStyles[borderId]
                    cellBorderLeftColor[i] = appd.borderLeftColors[borderId]
                    cellBorderRightStyle[i] = appd.borderRightStyles[borderId]
                    cellBorderRightColor[i] = appd.borderRightColors[borderId]
                    cellBorderTopStyle[i] = appd.borderTopStyles[borderId]
                    cellBorderTopColor[i] = appd.borderTopColors[borderId]
                    cellBorderBottomStyle[i] = appd.borderBottomStyles[borderId]
                    cellBorderBottomColor[i] = appd.borderBottomColors[borderId]
                    if !cellBorderLeftStyle[i].isEmpty || !cellBorderRightStyle[i].isEmpty ||
                        !cellBorderTopStyle[i].isEmpty || !cellBorderBottomStyle[i].isEmpty {
                        debugWithBorder += 1
                        if debugWithBorder <= 10 {
                            print("DEBUG-BORDERFINAL i=\(i) borderId=\(borderId)",
                                  "left=(\(cellBorderLeftStyle[i]),\(cellBorderLeftColor[i]))",
                                  "right=(\(cellBorderRightStyle[i]),\(cellBorderRightColor[i]))",
                                  "top=(\(cellBorderTopStyle[i]),\(cellBorderTopColor[i]))",
                                  "bottom=(\(cellBorderBottomStyle[i]),\(cellBorderBottomColor[i]))")
                        }
                    }
                }
            }

            // Alignment is inline on the <xf> itself, so it's indexed directly by
            // styleIdx -- no separate id table to look up like font/fill/border.
            if styleIdx < appd.xfHorizontalAligns.count {
                cellHorizontalAlign[i] = appd.xfHorizontalAligns[styleIdx]
                cellVerticalAlign[i] = appd.xfVerticalAligns[styleIdx]
                cellWrapText[i] = appd.xfWrapTexts[styleIdx] ? "1" : "0"
                if !cellHorizontalAlign[i].isEmpty || !cellVerticalAlign[i].isEmpty { debugWithAlign += 1 }
            }

            if tcolor[i] != "black" || bgcolor[i] != "white" { debugNonDefaultColor += 1 }
        }
        applyTableStyleLooks()
        applyPendingStyleOverlay()
        refreshConditionalFormats()
        print("DEBUG-RESOLVE cells=\(cellStyleId.count) inBoundsStyleIndex=\(debugInBoundsHits) withNonDefaultColor=\(debugNonDefaultColor) withBorder=\(debugWithBorder) withAlign=\(debugWithAlign) withBold=\(debugWithBold) withItalic=\(debugWithItalic)")
    }

    // resolveCellStyles() rebuilds every style array from cellStyleId +
    // styles.xml, which only learns about in-app style edits at flush time
    // (Save/Export). It runs after every cell-edit commit
    // (patchJsonCacheAndRefresh), so without this, unsaved font/colour/size/
    // bold edits silently reverted in the grid until the next save. Re-applies
    // this sheet's pending edits on top so the preview matches what will be written.
    // Table-style colours fill only what the cell doesn't set itself: background
    // and border sides when its xf has none, font colour when its font uses the
    // workbook default colour (fontId 0's), bold added on top.
    private func applyTableStyleLooks() {
        guard !sheetTableStyles.isEmpty else { return }
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let defaultFontColor = appd.fontColors.first ?? ""
        for i in 0..<location.count {
            guard let look = sheetTableStyles.look(forKey: location[i]) else { continue }
            var ownFill = false
            var ownFontColor = false
            if i < cellStyleId.count, let styleIdx = Int(cellStyleId[i]), styleIdx >= 0 {
                if styleIdx < appd.xfFillIds.count {
                    let f = appd.xfFillIds[styleIdx]
                    ownFill = f >= 0 && f < appd.fillColors.count && !appd.fillColors[f].isEmpty
                }
                if styleIdx < appd.xfFontIds.count {
                    let f = appd.xfFontIds[styleIdx]
                    ownFontColor = f >= 0 && f < appd.fontColors.count
                        && !appd.fontColors[f].isEmpty && appd.fontColors[f] != defaultFontColor
                }
            }
            if !ownFill, let fill = look.fill, i < bgcolor.count { bgcolor[i] = fill }
            if !ownFontColor, let color = look.fontColor, i < tcolor.count { tcolor[i] = color }
            if look.bold, i < cellBold.count { cellBold[i] = "1" }
            func fillSide(_ styles: inout [String], _ colors: inout [String], _ edge: TableBorderEdge?) {
                guard let edge = edge, i < styles.count, i < colors.count, styles[i].isEmpty else { return }
                styles[i] = edge.style
                colors[i] = edge.color
            }
            fillSide(&cellBorderTopStyle, &cellBorderTopColor, look.top)
            fillSide(&cellBorderBottomStyle, &cellBorderBottomColor, look.bottom)
            fillSide(&cellBorderLeftStyle, &cellBorderLeftColor, look.left)
            fillSide(&cellBorderRightStyle, &cellBorderRightColor, look.right)
        }
    }

    private func applyPendingStyleOverlay() {
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        for (key, edit) in pendingStyleChanges.edits(forSheet: appd.wsSheetIndex) {
            guard let gridKey = key.gridKey, let i = locationIndex(for: gridKey) else { continue }
            applyStyleEditToSlot(edit, at: i)
        }
    }

    private func applyStyleEditToSlot(_ edit: PendingStyleEdit, at i: Int) {
        if let hex = edit.textColorHex, i < tcolor.count { tcolor[i] = hex }
        if let hex = edit.fillColorHex, i < bgcolor.count { bgcolor[i] = hex == "none" ? "white" : hex }
        if let size = edit.fontSize, i < textsize.count {
            textsize[i] = size == size.rounded() ? String(Int(size)) : String(size)
        }
        if let bold = edit.bold {
            while cellBold.count <= i { cellBold.append("0") }
            cellBold[i] = bold ? "1" : "0"
        }
        if let italic = edit.italic {
            while cellItalic.count <= i { cellItalic.append("0") }
            cellItalic[i] = italic ? "1" : "0"
        }
        if let underline = edit.underline {
            while cellUnderline.count <= i { cellUnderline.append("0") }
            cellUnderline[i] = underline ? "1" : "0"
        }
        if let strike = edit.strike {
            while cellStrike.count <= i { cellStrike.append("0") }
            cellStrike[i] = strike ? "1" : "0"
        }
        if let name = edit.fontName {
            while cellFontName.count <= i { cellFontName.append("") }
            cellFontName[i] = name
        }
    }

    // The start cell's effective look (file style + unsaved edits, as currently
    // shown) as a full PendingStyleEdit, for fillFormatSource. nil when the cell
    // has no visible formatting, so a plain fill doesn't stamp explicit
    // black/size-11 fonts onto every target cell.
    func fillFormatSnapshot(originKey: String, originRef: String) -> (originRef: String, style: PendingStyleEdit)? {
        guard isExcel, let o = locationIndex(for: originKey) else { return nil }
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let text = o < tcolor.count ? tcolor[o] : "black"
        let fill = o < bgcolor.count ? bgcolor[o] : "white"
        let size = o < textsize.count ? Double(textsize[o]) : nil
        let bold = o < cellBold.count && cellBold[o] == "1"
        let italic = o < cellItalic.count && cellItalic[o] == "1"
        let underline = o < cellUnderline.count && cellUnderline[o] == "1"
        let strike = o < cellStrike.count && cellStrike[o] == "1"
        let fontName = o < cellFontName.count ? cellFontName[o] : ""
        let defaultSize = Double(appd.fontSizes.first ?? "")

        let plainText = text == "black" || text.uppercased() == "#000000"
        let plainFill = fill == "white" || fill.uppercased() == "#FFFFFF"
        let defaultFont = fontName.isEmpty || fontName == appd.fontNames.first
        let hasPending = pendingStyleChanges.edits[PendingStyleEditKey(sheetIndex: appd.wsSheetIndex, cellId: originRef)] != nil
        guard hasPending || !plainText || !plainFill || bold || italic || underline || strike || !defaultFont
                || (size != nil && defaultSize != nil && size != defaultSize) else { return nil }

        var style = PendingStyleEdit()
        style.textColorHex = cellColorHex(text)
        if !plainFill { style.fillColorHex = cellColorHex(fill) }
        if let size = size, size > 0 { style.fontSize = size }
        style.bold = bold
        style.italic = italic
        style.underline = underline
        style.strike = strike
        if !fontName.isEmpty { style.fontName = fontName }
        return (originRef, style)
    }

    // location/f_location/excelStyleLocation are scanned per-cell during rendering (up to
    // hundreds of visible cells per reload). Linear .contains/.index(of:) scans over these
    // arrays made rendering O(visibleCells * n). These caches make repeat lookups O(1);
    // call invalidateLocationIndexCache()/invalidateFLocationIndexCache() after any in-place
    // write to location[i]/f_location[i] (appends/removeAll are already detected via count).
    private var locationIndexCache: [String: Int] = [:]
    private var locationIndexCacheCount = -1
    private var fLocationIndexCache: [String: Int] = [:]
    private var fLocationIndexCacheCount = -1
    private var excelStyleLocationIndexCache: [String: Int] = [:]
    private var excelStyleLocationIndexCacheCount = -1
    // Reverse of locationIndexCache -- keys on locationInExcel's A1-style labels
    // ("O2") instead of location's "col,row" strings, so a formula's cell
    // references can be resolved to a content/location index in O(1) instead of
    // locationInExcel.firstIndex(of:)'s O(n) scan. Used by
    // recalculateSingleCell's incremental formula path and the cell-tap
    // gesture handler.
    private var excelLocationIndexCache: [String: Int] = [:]
    private var excelLocationIndexCacheCount = -1

    // Deferred-write tracking (see PendingXlsxChangeSet.swift) -- excelEntry/
    // excelEntryBulk record edits here instead of writing to the real .xlsx on
    // every keystroke; the real write only happens on Export/Save/sheet-management
    // ops/the daily-backup dialog/backgrounding (see flushPendingXlsxChangesIfNeeded
    // and AppDelegate.applicationDidEnterBackground). A fresh instance per
    // ViewController session means this starts empty automatically -- no explicit
    // "new file" reset needed, it's only cleared in resetSheet's full-wipe flow,
    // reloadAfterRestore, and after a successful flush.
    let pendingXlsxChanges = PendingXlsxChangeSet()

    // Deferred-write tracking for in-app cell styling (text color / fill color /
    // font size -- see PendingStyleChangeSet.swift + StyleTableEditor.swift).
    // Kept separate from pendingXlsxChanges because these are resolved through
    // StyleTableEditor (one styles.xml rewrite for the whole batch) at flush time,
    // not spliced per-edit. Cleared alongside pendingXlsxChanges everywhere.
    let pendingStyleChanges = PendingStyleChangeSet()
    let undoStack = CellEditUndoStack()

    private func invalidateLocationIndexCache() {
        locationIndexCacheCount = -1
    }

    private func invalidateFLocationIndexCache() {
        fLocationIndexCacheCount = -1
    }

    // location/f_location/excelStyleLocation get fully reassigned (not appended to)
    // whenever a different sheet's data loads (see isExcelSheetData). The count-based
    // checks above can't detect that -- a same-size sheet swap leaves the old sheet's
    // key->index mappings in place -- so any full reassignment must invalidate all four.
    // Called by the import screen right before it replaces this screen with a
    // new one for the imported file. The new screen loads its sheet while this
    // one is still alive (it is only freed once the window's root has been
    // swapped, after that load), so for a large sheet both copies sat in
    // memory at once -- ~25 per-cell arrays of 1.4M entries each -- and iOS
    // killed the app partway through reading the imported file on an iPad 7.
    // This screen is fully covered by the import screen at that point and is
    // never shown again, so drop its per-cell data now. The grid is hidden so
    // nothing asks it for cells built from the emptied arrays.
    func releaseSheetDataBeforeReplacement() {
        myCollectionView?.isHidden = true
        let perCell: [ReferenceWritableKeyPath<ViewController, [String]>] = [
            \.content, \.location, \.locationInExcel, \.tcolor, \.textsize, \.bgcolor,
            \.cellStyleId, \.cellFormulaXml, \.cellBold, \.cellItalic, \.cellFontName,
            \.cellUnderline, \.cellStrike, \.cellBorderLeftStyle, \.cellBorderLeftColor,
            \.cellBorderRightStyle, \.cellBorderRightColor, \.cellBorderTopStyle,
            \.cellBorderTopColor, \.cellBorderBottomStyle, \.cellBorderBottomColor,
            \.cellHorizontalAlign, \.cellVerticalAlign, \.cellWrapText,
            \.f_content, \.f_calculated, \.f_location_alphabet, \.f_location, \.changeaffected,
        ]
        for keyPath in perCell {
            self[keyPath: keyPath] = []
        }
        cfLooks = [:]
        undoStack.clear()
        invalidateAllRenderIndexCaches()
    }

    private func invalidateAllRenderIndexCaches() {
        locationIndexCacheCount = -1
        fLocationIndexCacheCount = -1
        excelStyleLocationIndexCacheCount = -1
        excelLocationIndexCacheCount = -1
    }

    private func locationIndex(for key: String) -> Int? {
        if locationIndexCacheCount != location.count {
            locationIndexCache.removeAll(keepingCapacity: true)
            locationIndexCache.reserveCapacity(location.count)
            for (idx, loc) in location.enumerated() where locationIndexCache[loc] == nil {
                locationIndexCache[loc] = idx
            }
            locationIndexCacheCount = location.count
        }
        return locationIndexCache[key]
    }

    private func fLocationIndex(for key: String) -> Int? {
        if fLocationIndexCacheCount != f_location.count {
            fLocationIndexCache.removeAll(keepingCapacity: true)
            fLocationIndexCache.reserveCapacity(f_location.count)
            for (idx, loc) in f_location.enumerated() where fLocationIndexCache[loc] == nil {
                fLocationIndexCache[loc] = idx
            }
            fLocationIndexCacheCount = f_location.count
        }
        return fLocationIndexCache[key]
    }

    private func excelLocationIndex(for key: String) -> Int? {
        if excelLocationIndexCacheCount != locationInExcel.count {
            excelLocationIndexCache.removeAll(keepingCapacity: true)
            excelLocationIndexCache.reserveCapacity(locationInExcel.count)
            for (idx, loc) in locationInExcel.enumerated() where excelLocationIndexCache[loc] == nil {
                excelLocationIndexCache[loc] = idx
            }
            excelLocationIndexCacheCount = locationInExcel.count
        }
        return excelLocationIndexCache[key]
    }

    private func excelStyleLocationIndex(_ locations: [String], key: String) -> Int? {
        if excelStyleLocationIndexCacheCount != locations.count {
            excelStyleLocationIndexCache.removeAll(keepingCapacity: true)
            excelStyleLocationIndexCache.reserveCapacity(locations.count)
            for (idx, loc) in locations.enumerated() where excelStyleLocationIndexCache[loc] == nil {
                excelStyleLocationIndexCache[loc] = idx
            }
            excelStyleLocationIndexCacheCount = locations.count
        }
        return excelStyleLocationIndexCache[key]
    }

    // content/f_calculated only ever hold the raw stored value -- for a cell
    // styled as a date (numFmt 14/31, or a >49 custom code containing
    // "yyyy"+"mm"), that raw value is an Excel day-serial number (e.g.
    // "45671"), never "yyyy/MM/dd" text. That text only ever exists
    // transiently in a rendered UILabel (see cellForItemAt's numId branches
    // below) -- this mirrors that exact serial->Date conversion so the
    // date-range filter (applyRowFilters) compares against the same date a
    // user actually sees on screen, not the underlying serial number.
    // excelStyleLocation is keyed "row,col" (see ExcelHelper.swift's
    // locationIdx), unlike content/location's "col,row" -- easy to get
    // backwards, so this is centralized here rather than inlined at the call
    // site.
    private func excelDateIfFormatted(row: Int, col: Int, rawValue: String) -> Date? {
        guard let serial = Float(rawValue) else { return nil }
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let ipstr = String(row) + "," + String(col)
        guard let styleId = excelStyleLocationIndex(appd.excelStyleLocation, key: ipstr),
              appd.excelStyleIdx[styleId] != -1,
              appd.cellXfs.count > appd.excelStyleIdx[styleId],
              appd.numFmtIds.count > appd.excelStyleIdx[styleId] else { return nil }

        let numId = appd.numFmtIds[appd.excelStyleIdx[styleId]]
        var idx = appd.numFmts.firstIndex(of: String(numId))
        if idx == nil { idx = appd.numFmtIds.firstIndex(of: numId) }

        let isDateFormat: Bool
        if numId == 14 || numId == 31 {
            isDateFormat = true
        } else if numId > 49, let idx = idx, appd.formatCodes.count > idx {
            let code = appd.formatCodes[idx]
            isDateFormat = code.contains("yyyy") && (code.contains("mm") || code.contains("m"))
        } else {
            isDateFormat = false
        }
        guard isDateFormat else { return nil }

        let timestamp = TimeInterval((serial - 25569) * 86400)
        return Date(timeIntervalSince1970: timestamp)
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        //something went wrong maybe fix it in future..maybe
        if location.count != textsize.count{
            textsize.removeAll()
            bgcolor.removeAll()
            tcolor.removeAll()
            for _ in 0..<location.count{
                textsize.append("10")
                bgcolor.append("white")
                tcolor.append("black")
            }
        }
        
        //Render
        if collectionView === myCollectionView{
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: reuseIdentifier, for: indexPath) as! CustomCollectionViewCell
            
            
            cell.label2?.lineBreakMode = .byWordWrapping // or NSLineBreakMode.ByWordWrapping
            cell.label2?.numberOfLines = 0
            // Apply to every cell, not just row/column headers -- UILabel only
            // honors adjustsFontSizeToFitWidth when numberOfLines == 1, so this
            // is a no-op on multi-line wrapped content cells (numberOfLines stays
            // 0 above) and only actually shrinks single-line cell content that
            // would otherwise clip/overflow its column width.
            cell.label2?.adjustsFontSizeToFitWidth = true
            cell.label2?.minimumScaleFactor = 0.4

            #if targetEnvironment(macCatalyst)
            removePanGestureRecognizerFromCell(cell)
            #endif
            cell.setFilterBadge(visible: false)

            // realRow translates the (possibly filter-compacted) display
            // section back to the real, absolute row that content/location
            // are actually keyed by -- see realRow(forDisplaySection:).
            let key = String(indexPath.item)+","+String(realRow(forDisplaySection: indexPath.section))

            //content
            if let i = locationIndex(for: key) {

                let notFunc = content[i]
                let cf = cfLooks[key]
                let isBold = cf?.bold ?? (i < cellBold.count && cellBold[i] == "1")
                let isItalic = cf?.italic ?? (i < cellItalic.count && cellItalic[i] == "1")
                let fontName = i < cellFontName.count ? cellFontName[i] : ""
                if let idx = fLocationIndex(for: key) {
                    if f_calculated.count-1 < idx{
                        cell.label2?.text = "error"
                    }else{
                        cell.label2?.text = f_calculated[idx]
                    }
                    let fl: CGFloat = CGFloat((textsize[i] as NSString).doubleValue)
                    // Formula cells are always italicized regardless of xlsx style,
                    // to visually flag them as computed -- xlsx bold still applies.
                    cell.label2?.font = cellFont(size: fl, bold: isBold, italic: true, name: fontName)
                    cell.label2?.textAlignment = .right

                }else if Double(notFunc) != nil {
                    cell.label2?.text = notFunc
                    let fl: CGFloat = CGFloat((textsize[i] as NSString).doubleValue)
                    cell.label2?.font = cellFont(size: fl, bold: isBold, italic: isItalic, name: fontName)
                    cell.label2?.textAlignment = .right
                }else{
                    cell.label2?.text = CellText.toFile(notFunc)
                    let fl: CGFloat = CGFloat((textsize[i] as NSString).doubleValue)
                    cell.label2?.font = cellFont(size: fl, bold: isBold, italic: isItalic, name: fontName)
                    cell.label2?.textAlignment = .left
                }

                //if (isBold || isItalic) && i < 30 {
                //    print("DEBUG-FONT key=\(key) i=\(i) isBold=\(isBold) isItalic=\(isItalic)",
                //          "resultFont=\(cell.label2?.font.fontName ?? "nil")",
                //          "traits=\(cell.label2?.font.fontDescriptor.symbolicTraits.rawValue ?? 0)")
                //}
            }else{
                //empty
                let fl: CGFloat = CGFloat(("11" as NSString).doubleValue)
                cell.label2?.font = UIFont.systemFont(ofSize: fl)
                cell.label2?.text = ""
                cell.label2?.textAlignment = .center
            }

            // Cells with real embedded newlines still need to wrap across those
            // lines -- but single-line text that's simply too wide for the column
            // (e.g. "how are you?" in a narrow column) should shrink to fit
            // instead of wrapping, since wrapping there just grows the row
            // unpredictably. adjustsFontSizeToFitWidth (set at the top of this
            // function) only takes effect when numberOfLines == 1.
            if let text = cell.label2?.text, !text.contains("\n") {
                cell.label2?.numberOfLines = 1
            }

            //xlsx alignment, resolved onto cellHorizontalAlign/cellVerticalAlign/
            // cellWrapText by resolveCellStyles(). Only overrides the content-type
            // default (numbers right, text left) when the xlsx explicitly sets a
            // horizontal alignment other than "general" -- matching how Excel itself
            // treats "General" as "use the type-based default", not an explicit value.
            if let i = locationIndex(for: key) {
                if i < cellHorizontalAlign.count {
                    switch cellHorizontalAlign[i] {
                    case "left", "fill":
                        cell.label2?.textAlignment = .left
                    case "center", "centerContinuous", "distributed":
                        cell.label2?.textAlignment = .center
                    case "right":
                        cell.label2?.textAlignment = .right
                    case "justify":
                        cell.label2?.textAlignment = .justified
                    default:
                        break // "general" or unset -- keep the type-based default above
                    }
                }

                if i < cellVerticalAlign.count {
                    switch cellVerticalAlign[i] {
                    case "top":
                        cell.label2?.verticalAlignment = .top
                    case "center", "distributed":
                        cell.label2?.verticalAlignment = .center
                    default:
                        cell.label2?.verticalAlignment = .bottom // xlsx's own default
                    }
                }

                // Always wrap (numberOfLines/lineBreakMode set at the top of this
                // function already do this) rather than switching to single-line
                // clipping when wrapText isn't explicitly "1" -- most real sheets
                // don't set wrapText on every cell, so a strict xlsx-faithful
                // single-line default made previously-readable wrapped cells clip.
            } else {
                cell.label2?.verticalAlignment = .bottom
            }

            #if targetEnvironment(macCatalyst)
            let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePanGesture(_:)))
            cell.addGestureRecognizer(panGesture)
            #endif
     
                
           
            
            
            
            
           //Border
           cell.clearAllEdgeBorders()
           cell.label2?.layer.borderWidth = 0.0
           cell.label2?.layer.borderColor = nil
         
            
            if cursor == key {
                cell.label2?.layer.borderColor = UIColor(red: 255/255, green: 0/255, blue: 51/255, alpha: 1).cgColor
                cell.label2?.layer.borderWidth = 2.0

                // Excel/Sheets-style handle at the corner of the single
                // selected cell -- dragging from it starts a range
                // selection directly (reusing handlePanGesture, which
                // resolves everything from touch location rather than
                // gesture.view, so it works unmodified here). require(toFail:)
                // makes the collection view's own scroll-pan wait to see
                // whether this tiny handle claims the touch first, so
                // starting a drag exactly on the handle doesn't also scroll.
                cell.setSelectionHandle(visible: true)
                cell.onSelectionHandlePan = { [weak self] gesture in
                    self?.handlePanGesture(gesture)
                }
                myCollectionView.panGestureRecognizer.require(toFail: cell.selectionHandlePanGesture)
            }else if(changeaffected.contains(key)){

                cell.label2?.layer.borderColor = UIColor(red: 255/255, green: 0/255, blue: 51/255, alpha: 1).cgColor
                cell.label2?.layer.borderWidth = 2.0
                cell.setSelectionHandle(visible: false)
                cell.onSelectionHandlePan = nil
            }else{
                cell.setSelectionHandle(visible: false)
                cell.onSelectionHandlePan = nil
            }


            //BG
            if let i = locationIndex(for: key) {

                // Reused cells keep whatever backgroundColor/textColor a previous
                // index path last set (UICollectionViewCell pooling) -- cells with
                // no explicit xlsx fill/font color must still be reset to the plain
                // defaults here, not just left alone, or fast scrolling flickers
                // between stale colors from a handful of recycled cell instances.
                cell.label2?.backgroundColor = bgcolor[i].count > 0
                    ? namedCellColor(bgcolor[i], default: UIColor.white)
                    : UIColor.white
                cell.label2?.textColor = tcolor[i].count > 0
                    ? namedCellColor(tcolor[i], default: UIColor.black)
                    : UIColor.black
                if let cf = cfLooks[key] {
                    if let fill = cf.fill { cell.label2?.backgroundColor = namedCellColor(fill, default: UIColor.white) }
                    if let color = cf.fontColor { cell.label2?.textColor = namedCellColor(color, default: UIColor.black) }
                }

            }else{
                cell.label2?.backgroundColor = UIColor.white
                cell.label2?.textColor = UIColor.black
                
                if indexPath.item == 0{

                    if indexPath.section > 0{
                        // Show the real row number (may have gaps once a
                        // filter is active), not the compacted display
                        // position -- see realRow(forDisplaySection:).
                        let realSectionRow = realRow(forDisplaySection: indexPath.section)
                        cell.label2?.text = String(realSectionRow)
                        rowinNumber.append("r" + String(realSectionRow))
                    }

                    cell.label2?.backgroundColor = UIColor(red: 195/255, green: 255/255, blue: 255/255, alpha: 1)
                    cell.label2?.verticalAlignment = .center
                    //UIColor(red: 144/255, green: 238/255, blue: 144/255, alpha: 1.0)
                    cell.label2?.layer.borderColor = UIColor.white.cgColor
                    cell.label2?.layer.borderWidth = 0.7
                    //cell.setBorder(width: 0.8, color: UIColor.lightGray, sides: .bottom)
                    cell.label2?.layer.borderWidth = 0.7
                    cell.label2?.textColor = UIColor.black
                    cell.label2?.textAlignment = .center
                    // The row-number/column-letter columns share INDEX_WIDTH/
                    // INDEX_HEIGHT (see cellSizeSlicer), which can shrink well
                    // below what a fixed font size needs for 2-3 digit row
                    // numbers -- shrink the text to fit instead of clipping it.
                    cell.label2?.adjustsFontSizeToFitWidth = true
                    cell.label2?.minimumScaleFactor = 0.4
                    cell.label2?.numberOfLines = 1
                }else if indexPath.section == 0{



                    if indexPath.item > 0{//0,0 == greyzone
                        cell.label2?.text = getExcelColumnName(columnNumber: indexPath.item)//ABCDE...
                        columninNumber.append(getExcelColumnName(columnNumber: indexPath.item))
                        // Small dot marking a column with an active Datafilter condition.
                        cell.setFilterBadge(visible: columnFilters[indexPath.item] != nil || columnDateFilters[indexPath.item] != nil)
                    }

                    cell.label2?.layer.borderColor = UIColor.white.cgColor
                    cell.label2?.layer.borderWidth = 0.7
                    cell.label2?.backgroundColor = UIColor(red: 195/255, green: 255/255, blue: 255/255, alpha: 1)
                    cell.label2?.verticalAlignment = .center
                    //UIColor(red: 144/255, green: 238/255, blue: 144/255, alpha: 1.0)
                    cell.label2?.textColor = UIColor.black
                    cell.label2?.textAlignment = .center
                    cell.label2?.adjustsFontSizeToFitWidth = true
                    cell.label2?.minimumScaleFactor = 0.4
                    cell.label2?.numberOfLines = 1
                }else {
                    //normal cells -- an empty cell inside an Excel table still shows its band colour
                    let fill = sheetTableStyles.look(forKey: key)?.fill
                    cell.label2?.backgroundColor = fill.map { namedCellColor($0, default: UIColor.white) } ?? UIColor.white
                    cell.label2?.textColor = UIColor.black
                }
            }

            // UILabel has no bool for underline/strikethrough -- unlike bold/italic
            // those aren't font traits, they're paragraph-level text attributes, so
            // they need an NSAttributedString built from the label's already-final
            // text/font/color. Setting .text does NOT clear a previous attributed
            // underline/strike (UILabel keeps the old attributes), so
            // CustomCollectionViewCell.prepareForReuse resets attributedText.
            if let i = locationIndex(for: key),
               i < cellUnderline.count, i < cellStrike.count,
               (cellUnderline[i] == "1" || cellStrike[i] == "1"),
               let text = cell.label2?.text, let font = cell.label2?.font,
               let color = cell.label2?.textColor {
                var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                // Raw value 1 == NSUnderlineStyle.single (a single line) -- written as
                // a literal instead of referencing the enum case by name because this
                // project's toolchain is flagging that name as needing a rename in both
                // directions depending on the day; the raw Int is unambiguous either way.
                if cellUnderline[i] == "1" { attrs[.underlineStyle] = 1 }
                if cellStrike[i] == "1" { attrs[.strikethroughStyle] = 1 }
                cell.label2?.attributedText = NSAttributedString(string: text, attributes: attrs)
            }

//            //xlsx per-side borders, resolved onto cellBorder*Style/Color by
//            // resolveCellStyles(). Must reset every side on every cell (dequeued
//            // cells keep whatever a previous index path last set).
            if let i = locationIndex(for: key) {
                func edgeSpec(style: [String], color: [String]) -> (width: CGFloat, color: UIColor)? {
                    guard i < style.count, !style[i].isEmpty else { return nil }
                    let width = borderWidth(forStyle: style[i])
                    guard width > 0 else { return nil }
                    // xlsx's own default for a border with no explicit color is
                    // <color auto="1"/> ("automatic"), which Excel itself renders as
                    // black -- but a flat black line reads as heavier/harsher than
                    // this app wants on a phone/tablet screen, so unspecified-color
                    // borders render as a soft gray instead of true black.
                    let edgeColor = (i < color.count && !color[i].isEmpty)
                        ? namedCellColor(color[i], default: UIColor(white: 0.55, alpha: 1.0))
                        : UIColor(white: 0.55, alpha: 1.0)
                    return (width, edgeColor)
                }
                cell.setEdgeBorders(
                    left: edgeSpec(style: cellBorderLeftStyle, color: cellBorderLeftColor),
                    right: edgeSpec(style: cellBorderRightStyle, color: cellBorderRightColor),
                    top: edgeSpec(style: cellBorderTopStyle, color: cellBorderTopColor),
                    bottom: edgeSpec(style: cellBorderBottomStyle, color: cellBorderBottomColor)
                )
            } else if let look = sheetTableStyles.look(forKey: key) {
                func tableEdge(_ edge: TableBorderEdge?) -> (width: CGFloat, color: UIColor)? {
                    guard let edge = edge else { return nil }
                    let width = borderWidth(forStyle: edge.style)
                    guard width > 0 else { return nil }
                    return (width, edge.color.isEmpty ? UIColor(white: 0.55, alpha: 1.0)
                                                      : namedCellColor(edge.color, default: UIColor(white: 0.55, alpha: 1.0)))
                }
                cell.setEdgeBorders(left: tableEdge(look.left), right: tableEdge(look.right),
                                    top: tableEdge(look.top), bottom: tableEdge(look.bottom))
            } else {
                cell.setEdgeBorders(left: nil, right: nil, top: nil, bottom: nil)
            }

            //http://stackoverflow.com/questions/29381994/swift-check-string-for-nil-empty
            //http://qiita.com/satomyumi/items/b0d071cc906574086ac4
            
            //print("width size",cell.frame.width)
            let predifinedIds = [31]
            let ipstr = String(realRow(forDisplaySection: indexPath.section)) + "," + String(indexPath.row)
            let styleId = excelStyleLocationIndex(appd.excelStyleLocation, key: ipstr)
            if (styleId != nil && (appd.excelStyleIdx[styleId!] != -1) && appd.cellXfs.count != 0 && appd.numFmtIds.count != 0 && appd.excelStyleIdx.count != 0){
                var c = 0
                if appd.cellXfs.count <= appd.excelStyleIdx[styleId!] || appd.numFmtIds.count <= appd.excelStyleIdx[styleId!] {
                    return cell
                }
                let borderId = appd.cellXfs[appd.excelStyleIdx[styleId!]]
                let numId = appd.numFmtIds[appd.excelStyleIdx[styleId!]]
                var idx = appd.numFmts.firstIndex(of: String(numId))
                if idx == nil{
                    idx = appd.numFmtIds.firstIndex(of: numId)
                }
                //https://c-rex.net/samples/ooxml/e1/Part4/OOXML_P4_DOCX_numFmt_topic_ID0EHDH6.html
                if idx == nil && predifinedIds.contains(numId){
                    idx = 0
                }
                
                if (idx != nil) {
                    var a = false
                    
                    //id first
                    if numId == 14 {
                        if let labelText = cell.label2.text, let inputValue = Float(labelText) {
                            let timestamp = TimeInterval((inputValue - 25569) * 86400)  // Your timestamp
                             
                            // Convert timestamp to Date
                            let date = Date(timeIntervalSince1970: timestamp)
                            
                            // Create a date formatter
                            let dateFormatter = DateFormatter()
                            // The serial-day timestamp is UTC midnight; format it in UTC too, or west-of-UTC devices show the previous day.
                            dateFormatter.timeZone = TimeZone(identifier: "UTC")
                            dateFormatter.dateFormat = "MM/dd/yyyy"
                            
                            // Convert Date to String
                            let dateString = dateFormatter.string(from: date)
                            cell.label2.text = dateString
                            a = true
                        }
                    }
                    
                    if numId == 31 && !a{
                        if let labelText = cell.label2.text, let inputValue = Float(labelText) {
                            let timestamp = TimeInterval((inputValue - 25569) * 86400)  // Your timestamp
                             
                            // Convert timestamp to Date
                            let date = Date(timeIntervalSince1970: timestamp)
                            
                            // Create a date formatter
                            let dateFormatter = DateFormatter()
                            // The serial-day timestamp is UTC midnight; format it in UTC too, or west-of-UTC devices show the previous day.
                            dateFormatter.timeZone = TimeZone(identifier: "UTC")
                            dateFormatter.dateFormat = "yyyy/MM/dd"
                            
                            // Convert Date to String
                            let dateString = dateFormatter.string(from: date)
                            cell.label2.text = dateString
                            a = true
                        }
                    }
                    
                    if numId == 20 || (appd.formatCodes.count > idx! &&  appd.formatCodes[idx!] == "[h]:mm") || (appd.formatCodes.count > idx! && appd.formatCodes[idx!] == "hh:mm"){
                        if let labelText = cell.label2.text, let inputValue = Decimal(string:labelText) {
                            let totalHours = inputValue * Decimal(24)
                            let input24 = inputValue * Decimal(24)
                            let strHours = String(floor(input24.doubleValue))
                            let fractionHours = totalHours - Decimal(floor(input24.doubleValue))
                            let decimalMinutes = fractionHours * Decimal(60)
                           
                           
                            let roundingBehavior = NSDecimalNumberHandler(roundingMode: .plain, scale: 4, raiseOnExactness: false, raiseOnOverflow: false, raiseOnUnderflow: false, raiseOnDivideByZero: false)
                            let resultAsNSDecimalNumber = NSDecimalNumber(decimal: decimalMinutes)
                            let roundedResult = resultAsNSDecimalNumber.rounding(accordingToBehavior: roundingBehavior)

                            var strMinutes = String(roundedResult.description)
                            if fractionHours * 60 < 10.0{
                                strMinutes = "0" + strMinutes
                            }
                            cell.label2.text = strHours.components(separatedBy: ".").first! + ":" + strMinutes.components(separatedBy: ".").first!
                            a = true
                        }
                    }
                    
                    //numId> 49 not predefined number by xlsx?
                    if numId > 49 && (appd.formatCodes.count > idx! && appd.formatCodes[idx!].contains("yyyy") && appd.formatCodes[idx!].contains("mm") && appd.formatCodes[idx!].contains("dd")) && !a{
                        if let labelText = cell.label2.text, let inputValue = Float(labelText) {
                            let timestamp = TimeInterval((inputValue - 25569) * 86400)  // Your timestamp
                             
                            // Convert timestamp to Date
                            let date = Date(timeIntervalSince1970: timestamp)
                            
                            // Create a date formatter
                            let dateFormatter = DateFormatter()
                            // The serial-day timestamp is UTC midnight; format it in UTC too, or west-of-UTC devices show the previous day.
                            dateFormatter.timeZone = TimeZone(identifier: "UTC")
                            dateFormatter.dateFormat = "yyyy/MM/dd"
                            
                            // Convert Date to String
                            let dateString = dateFormatter.string(from: date)
                            cell.label2.text = dateString
                            a = true
                        }
                    }
                    
                    if numId > 49 && ((appd.formatCodes.count > idx! && appd.formatCodes[idx!].contains("yyyy") && appd.formatCodes[idx!].contains("mm") ) || (appd.formatCodes.count > idx! && appd.formatCodes[idx!].contains("yyyy") && appd.formatCodes[idx!].contains("m"))) &&  !a{
                        if let labelText = cell.label2.text, let inputValue = Float(labelText) {
                            let timestamp = TimeInterval((inputValue - 25569) * 86400) // Your timestamp
                            
                            // Convert timestamp to Date
                            let date = Date(timeIntervalSince1970: timestamp)
                            
                            // Create a date formatter
                            let dateFormatter = DateFormatter()
                            // The serial-day timestamp is UTC midnight; format it in UTC too, or west-of-UTC devices show the previous day.
                            dateFormatter.timeZone = TimeZone(identifier: "UTC")
                            dateFormatter.dateFormat = "yyyy/MM"
                            
                            // Convert Date to String
                            let dateString = dateFormatter.string(from: date)
                            cell.label2.text = dateString
                            a = true
                        }
                    }
                    
                if  numId > 49 && (appd.formatCodes.count > idx! && appd.formatCodes[idx!].contains("mm") && appd.formatCodes[idx!].contains("dd")) && !a{
                        if let labelText = cell.label2.text, let inputValue = Float(labelText) {
                            let timestamp = TimeInterval((inputValue - 25569) * 86400)  // Your timestamp
                            
                            // Convert timestamp to Date
                            let date = Date(timeIntervalSince1970: timestamp)
                            
                            // Create a date formatter
                            let dateFormatter = DateFormatter()
                            // The serial-day timestamp is UTC midnight; format it in UTC too, or west-of-UTC devices show the previous day.
                            dateFormatter.timeZone = TimeZone(identifier: "UTC")
                            dateFormatter.dateFormat = "MM/dd"
                            
                            // Convert Date to String
                            let dateString = dateFormatter.string(from: date)
                            cell.label2.text = dateString
                            a = true
                        }
                    }
                
                    
                    if numId > 49 && (appd.formatCodes.count > idx! && appd.formatCodes[idx!] == "d") && !a{
                        if let labelText = cell.label2.text, let inputValue = Float(labelText) {
                            let timestamp = TimeInterval((inputValue - 25569) * 86400)  // Your timestamp
                            
                            // Convert timestamp to Date
                            let date = Date(timeIntervalSince1970: timestamp)
                            
                            // Create a date formatter
                            let dateFormatter = DateFormatter()
                            // The serial-day timestamp is UTC midnight; format it in UTC too, or west-of-UTC devices show the previous day.
                            dateFormatter.timeZone = TimeZone(identifier: "UTC")
                            dateFormatter.dateFormat = "d"
                            
                            // Convert Date to String
                            let dateString = dateFormatter.string(from: date)
                            cell.label2.text = dateString
                        }
                    }
                    
                }
                // This block used to call cell.setBorder(...), which sets the
                // whole-cell layer.borderWidth/borderColor directly -- a second,
                // cruder border system running after setEdgeBorders(...) above
                // already drew the accurate per-edge xlsx borders via sublayers.
                // Since setEdgeBorders leaves layer.borderWidth at 0 (via
                // hasExcelBorder/defaultGridBorderWidth), this always painted an
                // extra 0.5-0.8pt lightGray border on every cell on top of/around
                // the real accent borders -- blending into the "gold/brown"
                // border color that was chased earlier in this file. Removed;
                // border rendering is now solely setEdgeBorders' responsibility.
                _ = borderId
            }
            
            return cell

                } else {
            // sheet cell tab menu
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cell", for: indexPath) as! FileCollectionViewCell
            let title = localFileNames[indexPath.item]
            cell.FileLabel.text = title
            
           
            let isSelected: Bool
            if isExcel {
                isSelected = (currentFileNameCollectionViewIdx != IndexPath() && indexPath.item == currentFileNameCollectionViewIdx.item)
            } else {
                isSelected = (indexPath.item == selectedSheet)
            }
            
            if isSelected {
                // 選択されているタブのスタイル
                cell.FileLabel.backgroundColor = UIColor.lightGray
                cell.FileLabel.textColor = UIColor.white
            } else {
                // 選択されていないタブのスタイル（ここで確実に白背景にリセット！）
                cell.FileLabel.backgroundColor = UIColor.white 
                cell.FileLabel.textColor = UIColor(red: 0/255, green: 122/255, blue: 255/255, alpha: 1)
            }
            
            return cell
        }

    }
    
    // Method to remove the pan gesture recognizer from a cell
    func removePanGestureRecognizerFromCell(_ cell: UICollectionViewCell) {
        if let gestureRecognizers = cell.gestureRecognizers {
            for recognizer in gestureRecognizers {
                if recognizer is UIPanGestureRecognizer {
                    cell.removeGestureRecognizer(recognizer)
                }
            }
        }
    }
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumLineSpacingForSectionAt section: Int) -> CGFloat {
        
        return 0
        
    }
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumInteritemSpacingForSectionAt section: Int) -> CGFloat {
        
        return 0
    }
    
    func datainputFromOtherComtroller(sourceText:String,isBarcode:Bool=false){
        changeaffected.removeAll()
        
        //data input
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        appd.collectionViewCellSizeChanged = 0
        let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
        appd.wsSheetIndex = sheetIdx!
        print("wsSheetIndex",appd.wsSheetIndex)
        
        //let pasteboard = UIPasteboard.general
        //pasteboard.string = ""

        // fontcolorClass.storeValues() aliases appd.RC/RL to this same
        // content/location buffer as part of a 9-deep undo ring buffer
        // (colorclass.outValues(), consumed only by restore() -- which has no
        // call site anywhere in the app, not in code, not in any storyboard, so
        // this whole mechanism is dead). Swift arrays are copy-on-write, so
        // that alias is cheap by itself, but it means the very next mutation of
        // content/location (storeInput, moments later) is no longer touching a
        // uniquely-referenced buffer, forcing a silent full-array deep copy --
        // a real, severe cost at 1.4M cells. Skipped for CSV; xlsx mode's
        // behavior is unchanged.
        if !isCSV {
            fontcolorClass.storeValues(rl:location,rc:content,rsize:ROWSIZE,csize:COLUMNSIZE)
        }

        var element: String = sourceText

        if element.hasPrefix("=") {
            let targets = ["sum", "average", "min", "max"]
            for target in targets {
                // （options: .caseInsensitive）
                element = element.replacingOccurrences(
                    of: target,
                    with: target.uppercased(),
                    options: .caseInsensitive
                )
            }
        }
        
        //add more complicated functionality
        if autoComplete(src: element).count > 1 {
            element = autoComplete(src: element)
        }
        
        
        let IP :String = cursor   //String(currentindex!.item) + String(currentindex!.section)
        let t_item = IP.components(separatedBy: ",")[0]
        let t_section = IP.components(separatedBy: ",")[1]
        
        let IP_i = Int(t_item)!
        let IP_s = Int(t_section)!
        
        if isBarcode{
            let padAry = element.components(separatedBy: ";")
            for idx in 0..<padAry.count{
                let IPl = String(IP_i+idx) + "," + String(IP_s)
                if IP_i+idx <= 0 {
                    //it's
                }else{
                    var each = padAry[idx]
                    if each == "-"{
                        if location.contains(IPl){
                            let i = location.index(of: IPl)
                            each = content[i!]
                        }
                    }
                    storeInput(IPd: IPl, elementd: each)
                    let alphabet = getExcelColumnName(columnNumber: IP_i+idx)
                    excelEntry(srcString: each, cellId: alphabet + String(IP_s))
                }
            }
        }else{
            storeInput(IPd: IP, elementd: element)
            let alphabet = getExcelColumnName(columnNumber: IP_i)
            excelEntry(srcString: element, cellId: alphabet + String(IP_s))
        }
        XLSV.pasteboard.string = clipboard
        //It makes better UX by shiftting the selected cell
        changeaffected.removeAll()
        
        //update cursor
        if isBarcode{
            currentindex = IndexPath(item:currentindex.item, section: currentindex.section+1)
        }else{
            if right_bool{
                currentindex = IndexPath(item:currentindex.item+1, section: currentindex.section)
            }
            
            if down_bool{
                currentindex = IndexPath(item:currentindex.item, section: currentindex.section+1)
            }
        }
        cursor = String(currentindex.item) + "," + String(realRow(forDisplaySection: currentindex.section))
            
        saveuserF()
        saveuserD()
        
        if !isExcel{
            print("saved")
            saveAsLocalJson(filename: "csv_sheet1")
        }
   
        DispatchQueue.main.async {
            let appd = UIApplication.shared.delegate as! AppDelegate

            self.applyCellEditAndRefresh(idx: appd.wsSheetIndex) {

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    if self.myCollectionView.collectionViewLayout is CustomCollectionViewLayout {
                        self.myCollectionView.collectionViewLayout.invalidateLayout()
                        self.myCollectionView.reloadData()
                    }
                }
            }
        }
    }

    //Hiding Keyboard
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if(text == "\n") {
            let __shouldChangeTextInStart = CFAbsoluteTimeGetCurrent()
            changeaffected.removeAll()

            //data input
            input()

            saveuserF()
            saveuserD()

//            if selectedSheet >= 0{
            //if selectedSheet >= localFileNames.startIndex && selectedSheet < localFileNames.endIndex{
            if !isExcel{
                print("saved")
                saveAsLocalJson(filename: "csv_sheet1")
            }
            //}


            let locationIdx = locationIndex(for: cursor)
            if locationIdx != nil && content[locationIdx!] != ""{
                datainputview.stringbox.text = content[locationIdx!]
            }

            perfLog(String(format: "PERF shouldChangeTextIn.syncPortion: %.3fs isCSV=%@ content=%d", CFAbsoluteTimeGetCurrent() - __shouldChangeTextInStart, isCSV ? "true" : "false", content.count))

            DispatchQueue.main.async {
                let appd = UIApplication.shared.delegate as! AppDelegate

                self.applyCellEditAndRefresh(idx: appd.wsSheetIndex) {

                    perfLog(String(format: "PERF shouldChangeTextIn.total (through applyCellEditAndRefresh): %.3fs", CFAbsoluteTimeGetCurrent() - __shouldChangeTextInStart))

                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        if self.myCollectionView.collectionViewLayout is CustomCollectionViewLayout {
                            // reloadData/invalidateLayout already happened inside
                            // applyCellEditAndRefresh -> patchJsonCacheAndRefresh; doing it
                            // again here was pure duplicate work. animated:false avoids
                            // driving prepare() on every frame of the re-center scroll,
                            // which dominates edit latency on large (lazyInteriorCells) grids.
                            self.myCollectionView.selectItem(at: self.currentindex,
                                                             animated: false,
                                                             scrollPosition: [.centeredVertically, .centeredHorizontally])
                            self.collectionView(self.myCollectionView, didSelectItemAt: self.currentindex)

                        }
                    }
                }
            }

            



            return false
        }
        return true
    }
    
    
    //touch cell touch
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        //Close all subviews
        if Hintview != nil{
            Hintview.removeFromSuperview()
        }
        if customview2 != nil{
            customview2.removeFromSuperview()
        }
        // Selecting a different cell invalidates whatever column/row the
        // size-patch panel was targeting (panel.targetColumn/targetRow are
        // set once when it opens and never updated live), so leaving it
        // open here let its sliders silently keep patching the *previous*
        // cell's column/row after tapping away. Dismiss it the same way
        // Hintview/customview2 already are above; a fresh double-tap
        // reopens it for whichever cell the user meant.
        if cellSizePatchSlider != nil {
            cellSizePatchSlider?.removeFromSuperview()
            cellSizePatchSlider = nil
        }
        if collectionView === myCollectionView{
            //reset change history
            currentindex = indexPath
            // cursor is compared against cellForItemAt's key, which is keyed
            // by real row -- translate the (possibly display-compacted)
            // currentindex.section accordingly.
            cursor = String(currentindex!.item)+","+String(realRow(forDisplaySection: currentindex!.section))


            getIndexlabel()

                let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                appd.collectionViewCellSizeChanged = 0

                changeaffected.removeAll()
                //sizing column width and height
                if indexPath.item == 0{
                    //do nothing
                    //settingCellSelected = true
                    //numberviewopen()


                }else if indexPath.section == 0{
                    openDatafilter(forColumn: indexPath.item)
                }else{
                    //version 1.3.6 csv mode only not in excel file viewer mode
                    //if !isExcel && !settingCellSelected{
                    if !settingCellSelected{
                        if datainputview == nil{
                            //if there's not
                            opendatainputview()
                        
                        }
                        let locationIdx = locationIndex(for: cursor)
                        if (locationIdx != nil) && datainputview != nil {
                            datainputview.stringbox.text = content[locationIdx!]
                        }
                        if (locationIdx == nil && datainputview != nil){
                            datainputview.stringbox.text = ""
                        }
                        
                        self.myCollectionView.reloadData()
                    }
                }
            
        }else{
            //FileNameCollectionview Change Page
            //sheet cell get touched
            // Matches are addresses in the current sheet only.
            closeFindPanel()
            if sheetTabActionInProgress {
                // A prior tap's load+alert cycle hasn't been resolved yet -- ignore
                // this tap instead of letting it overwrite currentFileNameCollectionViewIdx
                // out from under the still-pending alert (see property doc above).
                return
            }
            sheetTabActionInProgress = true

            let locationstr = NSLocale.preferredLanguages.first ?? "en"
            var msgChoose = "Choose an action"
            var msgAdd = "Add Sheet"
            var msgDup = "Duplicate"
            var msgDel = "Delete Sheet"
            var msgRen = "Rename Sheet"
            var msgCancel = "Cancel"
            
            if locationstr.hasPrefix("ja") {
                msgChoose = "操作を選択してください"
                msgAdd = "シートを追加"
                msgDup = "複製"
                msgDel = "シートを削除"
                msgRen = "名前を変更"
                msgCancel = "キャンセル"
            } else if locationstr.hasPrefix("zh") {
                msgChoose = "选择操作"
                msgAdd = "新建工作表"
                msgDup = "副本"
                msgDel = "删除工作表"
                msgRen = "重命名"
                msgCancel = "取消"
            } else if locationstr.hasPrefix("fr") {
                msgChoose = "Choisir une action"
                msgAdd = "Ajouter feuille"
                msgDup = "Dupliquer"
                msgDel = "Supprimer feuille"
                msgRen = "Renommer"
                msgCancel = "Annuler"
            } else if locationstr.hasPrefix("de") {
                msgChoose = "Aktion wählen"
                msgAdd = "Blatt hinzufügen"
                msgDup = "Duplizieren"
                msgDel = "Blatt löschen"
                msgRen = "Umbenennen"
                msgCancel = "Abbrechen"
            } else if locationstr.hasPrefix("es") {
                msgChoose = "Elige una acción"
                msgAdd = "Añadir hoja"
                msgDup = "Duplicar"
                msgDel = "Eliminar hoja"
                msgRen = "Renombrar"
                msgCancel = "Cancelar"
            }

            let appd = UIApplication.shared.delegate as! AppDelegate
            let alert = UIAlertController(
                title: appd.sheetNames[indexPath.item],
                message: msgChoose,
                preferredStyle: .alert
            )

            alert.addAction(UIAlertAction(title: msgAdd, style: .default) { _ in
                self.sheetTabActionInProgress = false
                self.createxlsxSheet()
            })

            alert.addAction(UIAlertAction(title: msgDup, style: .default) { _ in
                self.sheetTabActionInProgress = false
                self.excelCopySheet()
            })

            alert.addAction(UIAlertAction(title: msgDel, style: .destructive) { _ in
                self.sheetTabActionInProgress = false
                self.deletexlsxSheet()
            })

            alert.addAction(UIAlertAction(title: msgRen, style: .default) { _ in
                self.sheetTabActionInProgress = false
                self.excelChangeSheetName()
            })

            alert.addAction(UIAlertAction(title: msgCancel, style: .cancel) { _ in
                self.sheetTabActionInProgress = false
            })
            
            
            appd.collectionViewCellSizeChanged = 1
            appd.cswLocation.removeAll()
            appd.customSizedWidth.removeAll()
            appd.cshLocation.removeAll()
            appd.customSizedHeight.removeAll()


            self.f_calculated.removeAll()
            self.f_content.removeAll()
            self.content.removeAll()
            self.location.removeAll()
            self.f_location_alphabet.removeAll()

            //print("sheet changed",indexPath.item)
            self.stringboxText = ""

            print("go to file view")
            print("selectedSheet",Int(appd.sheetNameIds[indexPath.item]))
            let sheetIdx = Int(appd.sheetNameIds[indexPath.item])

            // Row filter (columnFilters/filteredOutRows) is per-sheet data --
            // reset it on an actual sheet switch rather than carrying it over.
            // appd.wsSheetIndex still holds the *previous* sheet here (it's
            // only reassigned in the completion closure below), so this only
            // fires on a genuine switch, not a same-sheet reload (row/col
            // ops, rename, etc.).
            if sheetIdx != appd.wsSheetIndex {
                self.columnFilters.removeAll()
                self.filteredOutRows.removeAll()
                self.columnDateFilters.removeAll()
                appd.rowFilterActive = false
                appd.visibleRows = []
            }

            // loadExcelSheet below is a synchronous, potentially multi-second
            // disk read/parse (same rationale as HomeController's overlay) --
            // showLoading() before the hop below lets the spinner actually
            // paint while it runs.
            self.showLoading()
            DispatchQueue.main.async {
                self.loadExcelSheet(idx:Int(appd.sheetNameIds[indexPath.item])! ){
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        // Flip the tab highlight only once the sheet has actually
                        // finished loading -- setting this before the async load
                        // above left the tab bar pointing at the new sheet while the
                        // grid still showed the old one whenever the app got
                        // backgrounded mid-load (nothing re-syncs the two later).
                        self.currentFileNameCollectionViewIdx = indexPath
                        // A plain tab tap used to leave appd.wsSheetIndex untouched --
                        // every other sheet-changing action (rename/delete/add/data
                        // input from another controller) does set it, so it went stale
                        // relative to currentFileNameCollectionViewIdx after a tap.
                        // appDidBecomeActive() below trusts wsSheetIndex as the source
                        // of truth on resume, so a stale value there was forcing the
                        // tab bar back to whatever sheet was last touched by one of
                        // those other actions instead of the one just tapped.
                        appd.wsSheetIndex = sheetIdx!
                        self.FileCollectionView.reloadData()
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                        self.hideLoading()
                        self.present(alert, animated: true)
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                        self.hideLoading()
                        self.sheetTabActionInProgress = false
                    }
                }

            }
      
        }
    }
    
    func loadExcelSheet(idx: Int, clearUndo: Bool = true, completion: (() -> Void)? = nil) {
        // Any full reload except the one right after a cell edit may move
        // cells around (sheet switch, row/col ops, file open) -- see CellEditUndoStack.
        if clearUndo { undoStack.clear() }
        // Persisted here (rather than only on background/terminate) so an eviction
        // kill at any point still has the last successfully-requested sheet on
        // disk -- appd.wsSheetIndex itself is in-memory only and resets to 1 on a
        // fresh process, which is what caused the tab bar to snap back to sheet 1
        // after iOS silently killed a backgrounded instance of this app.
        // A remembered tab from another workbook may not exist in this one.
        let idx = ExcelHelper().validSheetIndex(idx, path: local_xlsx_file_path)
        (UIApplication.shared.delegate as! AppDelegate).wsSheetIndex = idx
        UserDefaults.standard.set(idx, forKey: "lastWsSheetIndex_vc")
        do {
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            if local_xlsx_file_path == "" {
                self.isExcel = false
            }
            
            sheetTableStyles = .empty
            sheetConditionalFormats = .empty
            cfLooks = [:]
            if local_xlsx_file_path != "" {
                print("yourExcelfile",local_xlsx_file_path)
                let ehp = ExcelHelper()
                let __readExcel2Start = CFAbsoluteTimeGetCurrent()
                ehp.readExcel2(path: local_xlsx_file_path, wsIndex: idx)
                print(String(format: "PERF loadExcelSheet.readExcel2: %.3fs", CFAbsoluteTimeGetCurrent() - __readExcel2Start))
                // Do any additional setup after loading the view.
                let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
                let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                //let url = serviceInstance.testSandBox(fp: local_xlsx_file_path.isEmpty ? "" : local_xlsx_file_path)
                let __testReadXMLStart = CFAbsoluteTimeGetCurrent()
                let notUsed = serviceInstance.testReadXMLSandBox(fp: local_xlsx_file_path.isEmpty ? "" : local_xlsx_file_path)
                print(String(format: "PERF loadExcelSheet.testReadXMLSandBox: %.3fs", CFAbsoluteTimeGetCurrent() - __testReadXMLStart))
                // After testReadXMLSandBox: table colours are theme references.
                sheetTableStyles = SheetTableStyles.load(xlsxPath: local_xlsx_file_path,
                                                         sheetArchivePath: appd.loadedSheetArchivePath,
                                                         themeColors: appd.themeColors)
                sheetConditionalFormats = SheetConditionalFormats.load(xlsxPath: local_xlsx_file_path,
                                                                       sheetXML: appd.loadedSheetXML,
                                                                       themeColors: appd.themeColors)

                self.isExcel = true
            }

            //checkSheet
            let __isExcelSheetDataStart = CFAbsoluteTimeGetCurrent()
            isExcelSheetData(sheetIdx: idx)
            print(String(format: "PERF loadExcelSheet.isExcelSheetData: %.3fs", CFAbsoluteTimeGetCurrent() - __isExcelSheetDataStart))

            let __initSheetDataStart = CFAbsoluteTimeGetCurrent()
            initSheetData()
            print(String(format: "PERF loadExcelSheet.initSheetData: %.3fs", CFAbsoluteTimeGetCurrent() - __initSheetDataStart))

            let __storeValuesStart = CFAbsoluteTimeGetCurrent()
            // See the matching comment on datainputFromOtherComtroller's call --
            // dead undo mechanism, skipped for CSV to avoid the COW-copy trap.
            if !isCSV {
                fontcolorClass.storeValues(rl:location,rc:content,rsize:ROWSIZE,csize:COLUMNSIZE)
            }
            print(String(format: "PERF loadExcelSheet.storeValues: %.3fs", CFAbsoluteTimeGetCurrent() - __storeValuesStart))

            // Same reasoning as patchJsonCacheAndRefresh's guard: locationInExcel
            // is only consumed by formula processing and xlsx-XML-writing, both
            // no-ops for CSV -- confirmed via instrumentation to cost ~4.8s at
            // 1.4M cells on the initial CSV load.
            if !isCSV {
                let __initExcelLocationStart = CFAbsoluteTimeGetCurrent()
                initExcelLocation()
                print(String(format: "PERF loadExcelSheet.initExcelLocation: %.3fs", CFAbsoluteTimeGetCurrent() - __initExcelLocationStart))
            }

            // CSV cells have no cellStyleId (no styles.xml to resolve against) --
            // resolveCellStyles() is skipped outright for clarity/cost. But
            // skipping it means nothing ever resets cellBold/cellItalic/
            // cellBorder*/cellHorizontalAlign/cellVerticalAlign/cellWrapText --
            // resolveCellStyles()'s own guard (cellStyleId.count == location.count)
            // wouldn't help either, since it just returns without clearing
            // anything. cellForItemAt only bounds-checks "i < cellBold.count"
            // etc., which a leftover xlsx-sized array (from whatever file was
            // open before) always passes -- so a CSV opened right after an xlsx
            // silently rendered that xlsx's bold/italic/border/alignment
            // decoration at matching positions. CSV has no concept of any of
            // this, so always clear it outright.
            let __resolveCellStylesStart = CFAbsoluteTimeGetCurrent()
            if !isCSV {
                // Start every sheet load from the plain default look.
                // resolveCellStyles() only overwrites cells whose own xf sets
                // a size/colour/fill, so whatever these arrays held before --
                // the previous sheet's colours (when its cell count happened
                // to match) or a 🎨 pick refilled into every slot -- showed on
                // this sheet's unformatted cells until the next load.
                // In-app edits come back via the pending-style overlay.
                textsize = [String](repeating: "10", count: location.count)
                bgcolor = [String](repeating: "white", count: location.count)
                tcolor = [String](repeating: "black", count: location.count)
                resolveCellStyles()
            } else {
                cellBold.removeAll()
                cellItalic.removeAll()
                cellFontName.removeAll()
                cellUnderline.removeAll()
                cellStrike.removeAll()
                cellBorderLeftStyle.removeAll()
                cellBorderLeftColor.removeAll()
                cellBorderRightStyle.removeAll()
                cellBorderRightColor.removeAll()
                cellBorderTopStyle.removeAll()
                cellBorderTopColor.removeAll()
                cellBorderBottomStyle.removeAll()
                cellBorderBottomColor.removeAll()
                cellHorizontalAlign.removeAll()
                cellVerticalAlign.removeAll()
                cellWrapText.removeAll()
            }
            print(String(format: "PERF loadExcelSheet.resolveCellStyles: %.3fs", CFAbsoluteTimeGetCurrent() - __resolveCellStylesStart))


            localFileNames = appd.sheetNames //sheet1,sheet2
            FileCollectionView.reloadData()
            FileCollectionView.isHidden = isCSV




            for idx in 0..<COLUMNSIZE {
                let letters = getExcelColumnName(columnNumber: idx)
                columnNames.append(letters)
            }

            //Finally calculate -- CSV data has no formulas (=SUM(...) etc.), so
            // there's nothing for the formula-dependency-graph pass to find; skip
            // it rather than pay its cost scanning plain literal content for
            // formula prefixes that will never be there.
            let __calcMainStart = CFAbsoluteTimeGetCurrent()
            if !isCSV {
                calculatormode_update_main()
            }
            print(String(format: "PERF loadExcelSheet.calculatormode_update_main: %.3fs", CFAbsoluteTimeGetCurrent() - __calcMainStart))

            // Must run after calculatormode_update_main above, not before --
            // otherwise its whole-sheet recompute (driven by what readExcel2 just
            // read off disk) would immediately overwrite the reapplied values.
            reapplyPendingXlsxChanges(forSheet: idx)

            // An active filter's conditions (columnFilters) carry over across
            // a sheet switch, but filteredOutRows/appd.visibleRows were
            // computed against the *previous* sheet's content -- recompute
            // them against what was just loaded so the new sheet renders
            // correctly filtered rather than using stale results.
            if !columnFilters.isEmpty {
                applyRowFilters()
            }

            completion?()

        }catch {
            print(error)
        }
    }

    // Re-establishes any not-yet-flushed edits (see PendingXlsxChangeSet.swift)
    // on top of a fresh disk reload. loadExcelSheet's readExcel2 call above
    // repopulates content/location/f_calculated purely from what's on disk --
    // without this, switching sheet tabs and back would silently revert an
    // unflushed edit's visible effect, since loadExcelSheet runs on every tab
    // tap, not just when a genuinely new file is opened. Deliberately
    // reapplies in memory rather than flushing to disk here: flushing on an
    // ordinary tab switch would write to disk on an incidental UI action,
    // defeating the point of deferring the write to Export/Save.
    private func reapplyPendingXlsxChanges(forSheet sheetIndex: Int) {
        guard isExcel else { return }
        let ehp = ExcelHelper()
        for (key, edit) in pendingXlsxChanges.edits(forSheet: sheetIndex) {
            let posKey: String
            if let i = excelLocationIndex(for: key.cellId), i < content.count {
                content[i] = edit.content
                // This edit's new content supersedes whatever formula was
                // here before the reload -- a preserved raw <f> fragment
                // left in place would be stale (still describing the old
                // formula, now paired with an unrelated cached value) and
                // testRangeOperationsBox prefers it over content when
                // deciding what to write for this cell.
                if i < cellFormulaXml.count {
                    cellFormulaXml[i] = ""
                }
                posKey = location[i]
            } else {
                // Cell had no prior entry at all (e.g. a blank template cell
                // never previously written to) -- readExcel2's reload has
                // nothing to overwrite, so append a fresh slot the same way
                // storeInput's "first entry" branch does, with the same plain
                // default style.
                let letters = String(key.cellId.prefix(while: { $0.isLetter }))
                let digits = String(key.cellId.drop(while: { $0.isLetter }))
                guard let col = ehp.columnToNumber(letters), let row = Int(digits) else { continue }
                posKey = "\(col),\(row)"
                content.append(edit.content)
                location.append(posKey)
                locationInExcel.append(key.cellId)
                cellStyleId.append("")
                cellFormulaXml.append("")
                textsize.append(String(10))
                bgcolor.append("white")
                tcolor.append("black")
            }
            if edit.content.hasPrefix("=") {
                if let k = fLocationIndex(for: posKey) {
                    f_calculated[k] = edit.calculatedValue
                } else {
                    f_location.append(posKey)
                    f_location_alphabet.append(key.cellId)
                    f_calculated.append(edit.calculatedValue)
                    invalidateFLocationIndexCache()
                }
            } else {
                removeFormulaEntry(posKey: posKey)
            }
        }
    }

    // Writes every not-yet-flushed edit (see PendingXlsxChangeSet.swift) into
    // the real .xlsx via service.swift's flushPendingEditsToXlsx, then clears
    // pendingXlsxChanges on success. Also patches any pending column-width/
    // row-height changes from the cell-size patch panel (see
    // cellSizePatchWidthChanged/HeightChanged) into that same sheet's <cols>/
    // <row ht=> in the same pass. No-op (returns true immediately) when
    // there's nothing pending. Call this before anything that reads
    // local_xlsx_file_path off disk -- export/save/email/iCloud upload and the
    // sheet-management operations (copy/add/delete/rename) -- since none of
    // those re-serialize from memory themselves.
    @discardableResult
    func flushPendingXlsxChangesIfNeeded() -> Bool {
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        guard pendingXlsxChanges.isDirty || appd.pendingCellSizeChanges || pendingStyleChanges.isDirty else { return true }

        // cswLocation/customSizedWidth (and the row equivalents) are plain
        // parallel arrays, not sheet-indexed -- they only ever hold whatever
        // sheet is currently active (reloaded from its JSON sidecar on every
        // sheet switch), so appd.wsSheetIndex is that same active sheet.
        let columnWidths = zip(appd.cswLocation, appd.customSizedWidth).map { (col: $0, width: $1) }
        let rowHeights = zip(appd.cshLocation, appd.customSizedHeight).map { (row: $0, height: $1) }

        let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "", imp_formula: [String]())
        let ok = serviceInstance.flushPendingEditsToXlsx(fp: local_xlsx_file_path, edits: pendingXlsxChanges.edits, columnWidths: columnWidths, rowHeights: rowHeights, sizeSheetIndex: appd.wsSheetIndex, styleChanges: pendingStyleChanges.edits)
        if ok {
            pendingXlsxChanges.clear()
            pendingStyleChanges.clear()
            applyFlushedStyleIds(serviceInstance.lastStyleOverrides)
            appd.pendingCellSizeChanges = false
            updateUnsavedDataReminderVisibility()
        }
        return ok
    }

    // A flush writes every restyled cell into the file with a new xf index and
    // then clears pendingStyleChanges. Point the in-memory cellStyleId -- and
    // the base-xf lookup the next flush starts from -- at those same indices,
    // or the next resolveCellStyles() rebuilds the cells from their old xf and
    // the new formatting looks like it reverted.
    private func applyFlushedStyleIds(_ overrides: [Int: [String: Int]]) {
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        guard let cells = overrides[appd.wsSheetIndex], !cells.isEmpty else { return }
        var baseIndex: [String: Int] = [:]
        for (k, ref) in appd.excelStyleLocationAlphabet.enumerated() where baseIndex[ref] == nil {
            baseIndex[ref] = k
        }
        for (cellId, xf) in cells {
            if let k = baseIndex[cellId], k < appd.excelStyleIdx.count {
                appd.excelStyleIdx[k] = xf
            } else {
                appd.excelStyleLocationAlphabet.append(cellId)
                appd.excelStyleIdx.append(xf)
            }
            if let gridKey = PendingStyleEditKey(sheetIndex: appd.wsSheetIndex, cellId: cellId).gridKey,
               let i = locationIndex(for: gridKey), i < cellStyleId.count {
                cellStyleId[i] = String(xf)
            }
        }
        resolveCellStyles()
    }

    // Single entry point for the post-cell-edit refresh. Both call sites
    // used to call loadExcelSheet() directly; this just routes to the fast
    // path or the original path based on useFastCellEditReload, so flipping
    // the flag is the only thing needed to compare/revert.
    func applyCellEditAndRefresh(idx: Int, completion: (() -> Void)? = nil) {
        if useFastCellEditReload {
            patchJsonCacheAndRefresh(idx: idx, completion: completion)
        } else {
            loadExcelSheet(idx: idx, clearUndo: false, completion: completion)
        }
    }

    // Fast path for a single-cell edit commit. storeInput() already applied
    // the edit to content/location (and excelEntry() already persisted it
    // into the xlsx file itself, which stays the durable source of truth),
    // so there's no need to unzip and re-parse the whole xlsx again just to
    // reconstruct state that's already sitting correctly in memory --
    // that's what loadExcelSheet's readExcel2 + testReadXMLSandBox +
    // isExcelSheetData round trip does, and it's the "too slow" path flagged
    // in ExcelHelper.readExcel2's saveJsonFile comment.
    //
    // This only re-serializes the JSON sidecar cache (the "middleman json")
    // from the current in-memory arrays -- so a future full load, e.g. after
    // relaunch or switching sheets and back, still sees the edit -- and
    // reruns the remaining steps loadExcelSheet does after isExcelSheetData,
    // all of which are already in-memory-only (style resolution reads
    // appd.xfFontIds/xfFillIds/etc., populated once when the file was first
    // opened and unaffected by a plain value edit; formula recalc reads
    // content/location directly).
    func patchJsonCacheAndRefresh(idx: Int, completion: (() -> Void)? = nil) {
        let __patchJsonCacheAndRefreshStart = CFAbsoluteTimeGetCurrent()
        defer {
            perfLog(String(format: "PERF patchJsonCacheAndRefresh.total: %.3fs isCSV=%@ content=%d", CFAbsoluteTimeGetCurrent() - __patchJsonCacheAndRefreshStart, isCSV ? "true" : "false", content.count))
        }
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate

        // xlsx sheets no longer keep a JSON copy (see ReadWriteJSON's
        // handOffWithoutSaving): this used to re-serialize the whole sheet
        // here on every committed edit, only for the next open to overwrite it.

        let __initSheetDataStart = CFAbsoluteTimeGetCurrent()
        initSheetData()
        perfLog(String(format: "PERF patchJsonCacheAndRefresh.initSheetData: %.3fs content=%d", CFAbsoluteTimeGetCurrent() - __initSheetDataStart, content.count))
        // fontcolorClass.storeValues() is a dead undo mechanism (see the
        // matching comment on datainputFromOtherComtroller's call) -- skipped
        // for CSV.
        if !isCSV {
            fontcolorClass.storeValues(rl: location, rc: content, rsize: ROWSIZE, csize: COLUMNSIZE)
            resolveCellStyles()
        }
        // initExcelLocation()/calculatormode_update_main() removed from here --
        // this function's callers already call storeInput() first, which now
        // keeps locationInExcel in sync and recalculates the edited cell itself
        // (full or scoped, see recalculateAfterEdit). Re-running the full
        // whole-sheet versions here too was pure redundant multi-second waste
        // on a large sheet, AND could silently disagree with storeInput's
        // already-correct result for edge cases like a self-referential formula
        // (see the matching comment in FileFillViewController.patchJsonCacheAndRefresh).
        // FileCollectionView was also never reloaded after an edit in this
        // function (unlike loadExcelSheet), so the edited cell never got a
        // fresh cellForItemAt call regardless of which calculation ran.
        let __reloadStart = CFAbsoluteTimeGetCurrent()
        FileCollectionView.reloadData()
        perfLog(String(format: "PERF patchJsonCacheAndRefresh.reloadData: %.3fs", CFAbsoluteTimeGetCurrent() - __reloadStart))
        completion?()
    }

//    xlsx numFmtId
//    numFmtId    Format Code    Description
//    0    General    General format
//    1    0    Decimal
//    2    0.00    Decimal with two places
//    3    #,##0    Thousands separator
//    4    #,##0.00    Thousands separator with two places
//    9    0%    Percentage
//    10    0.00%    Percentage with two places
//    11    0.00E+00    Scientific notation
//    12    # ?/?    Fraction (1/4)
//    13    # ??/??    Fraction (1/16)
//    14    mm-dd-yy    Date
//    15    d-mmm-yy    Date
//    16    d-mmm    Date
//    17    mmm-yy    Date
//    18    h:mm AM/PM    Time
//    19    h:mm:ss AM/PM    Time
//    20    h:mm    Time
//    21    h:mm:ss    Time
//    22    m/d/yy h:mm    Date and time
//    37    #,##0_);(#,##0)    Accounting
//    38    #,##0_);[Red](#,##0)    Accounting (with red negative numbers)
//    39    #,##0.00_);(#,##0.00)    Accounting with two decimal places
//    40    #,##0.00_);[Red](#,##0.00)    Accounting with red negative numbers
//    45    mm:ss    Elapsed time
//    46    [h]:mm:ss    Elapsed time with hours
//    47    mmss.0    Elapsed time with decimal seconds
//    48    ##0.0E+0    Scientific with one place
//    49    @    Text
//
    
    
    //http://stackoverflow.com/questions/27674317/changing-cell-background-color-in-uicollectionview-in-swift
    //data input
    func opendatainputview(){
        //don't forget first call
        if datainputview != nil{
            datainputview.removeFromSuperview()
        }
        
            switch UIDevice.current.userInterfaceIdiom {
            case .phone:
                // It's an iPhone
                if Double(SCREENSIZE) != nil && Double(KEYBOARDLOCATION) != nil &&  SCREENSIZE > 0 &&  KEYBOARDLOCATION > 0 && Int(SCREENSIZE - KEYBOARDLOCATION - 60.0) > 0 {
                    // The result is an integer and greater than 0
                    datainputview = Datainputview(frame: CGRect(x:0,y:Int(SCREENSIZE - KEYBOARDLOCATION - 60.0), width: 360,height: 60))

                } else {
                    datainputview = Datainputview(frame: CGRect(x:0,y:200, width: 360,height: 60))
                }



                datainputview.downArrow.addTarget(self, action: #selector(imoveDown), for: UIControl.Event.touchUpInside)
                datainputview.rightArrow.addTarget(self, action: #selector(imoveRight), for: UIControl.Event.touchUpInside)
                datainputview.handWritingInputButton.addTarget(self, action: #selector(hwAction), for: UIControl.Event.touchUpInside)
                datainputview.speechButton.addTarget(self, action: #selector(openSpeechView), for: UIControl.Event.touchUpInside)
                
                break
            case .pad:
                
                // It's an iPad
                datainputview = Datainputview(frame: CGRect(x:Int(60),y:Int(SCREENSIZE - KEYBOARDLOCATION - 160.0), width: 642,height: 160))
                datainputview.downArrow.addTarget(self, action: #selector(moveDown), for: UIControl.Event.touchUpInside)
                datainputview.rightArrow.addTarget(self, action: #selector(moveRight), for: UIControl.Event.touchUpInside)
                
                
                
                //formula buttons
                datainputview.sinButton.addTarget(self, action: #selector(sinAction), for: UIControl.Event.touchUpInside)
                datainputview.asinButton.addTarget(self, action: #selector(asinAction), for: UIControl.Event.touchUpInside)
                datainputview.cosButton.addTarget(self, action: #selector(cosAction), for: UIControl.Event.touchUpInside)
                datainputview.acosButton.addTarget(self, action: #selector(acosAction), for: UIControl.Event.touchUpInside)
                datainputview.tanButton.addTarget(self, action: #selector(tanAction), for: UIControl.Event.touchUpInside)
                datainputview.atanButton.addTarget(self, action: #selector(atanAction), for: UIControl.Event.touchUpInside)
                datainputview.logdButton.addTarget(self, action: #selector(logdAction), for: UIControl.Event.touchUpInside)
                datainputview.lnButton.addTarget(self, action: #selector(lnAction), for: UIControl.Event.touchUpInside)
                datainputview.expButton.addTarget(self, action: #selector(expAction), for: UIControl.Event.touchUpInside)
                datainputview.powButton.addTarget(self, action: #selector(powAction), for: UIControl.Event.touchUpInside)
                //datainputview.dragbutton.addTarget(self, action: #selector(handlePan), for: UIControl.Event.touchUpInside)
                

                datainputview.piButton.addTarget(self, action: #selector(piAction), for: UIControl.Event.touchUpInside)

                datainputview.plusButton.addTarget(self, action: #selector(plusmarkAction), for: UIControl.Event.touchUpInside)
                datainputview.crossButton.addTarget(self, action: #selector(crossAction), for: UIControl.Event.touchUpInside)
                datainputview.openBraceButton.addTarget(self, action: #selector(openBraceAction), for: UIControl.Event.touchUpInside)
                datainputview.closeBraceButton.addTarget(self, action: #selector(closeBraceAction), for: UIControl.Event.touchUpInside)
                datainputview.commaButton.addTarget(self, action: #selector(commaAction), for: UIControl.Event.touchUpInside)
                datainputview.colonButton.addTarget(self, action: #selector(colonAction), for: UIControl.Event.touchUpInside)
                
                datainputview.handWritingInputButton.addTarget(self, action: #selector(hwAction), for: UIControl.Event.touchUpInside)
                datainputview.speechButton.addTarget(self, action: #selector(openSpeechView), for: UIControl.Event.touchUpInside)
                
                let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
                datainputview.addGestureRecognizer(panGesture)
                datainputview.isUserInteractionEnabled = true
               
                
                break
            case .unspecified:
                // Uh, oh! What could it be?
                if Double(SCREENSIZE) != nil && Double(KEYBOARDLOCATION) != nil &&  SCREENSIZE > 0 &&  KEYBOARDLOCATION > 0 && Int(SCREENSIZE - KEYBOARDLOCATION - 60.0) > 0 {
                    // The result is an integer and greater than 0
                    datainputview = Datainputview(frame: CGRect(x:0,y:Int(SCREENSIZE - KEYBOARDLOCATION - 60.0), width: 360,height: 60))

                } else {
                    datainputview = Datainputview(frame: CGRect(x:0,y:200, width: 360,height: 60))
                }

                break
            default:
                break
            }
        
        
        up_bool = false
        down_bool = false
        right_bool = false
        left_bool = false
        
        
        datainputview.stringbox.delegate = self
        datainputview.stringbox.layer.borderWidth = 1
        datainputview.stringbox.layer.borderColor = UIColor.gray.cgColor
        
        datainputview.okbutton.addTarget(self, action: #selector(ViewController.terminate), for: UIControl.Event.touchUpInside)
        
//        datainputview.returnbutton.addTarget(self, action: #selector(ViewController.restore), for: UIControl.Event.touchUpInside)
//
        datainputview.returnbutton.addTarget(self, action: #selector(barcodeAction), for: UIControl.Event.touchUpInside)

        
        //give user a hint
        datainputview.getValuesButton.addTarget(self, action: #selector(showHint), for: UIControl.Event.touchUpInside)
        

        
        datainputview.stringbox.becomeFirstResponder()
        
        let locationstr = (NSLocale.preferredLanguages[0] as String?)!

        
        
        if sum_str.count > 0 {
            datainputview.stringbox.text = sum_str
            sum_str = ""
        }
        
        datainputview.undoButton.addTarget(self, action: #selector(undoCellEdit), for: .touchUpInside)
        datainputview.redoButton.addTarget(self, action: #selector(redoCellEdit), for: .touchUpInside)
        undoStack.onChange = { [weak self] in self?.updateUndoRedoButtons() }
        updateUndoRedoButtons()
        self.view.addSubview(datainputview)
        inputBarMovedByUser = false
        positionInputBar()

        
        
        //http://studyswift.blogspot.jp/2015/01/showhide-keyboard-while-using.html
        //https://stackoverflow.com/questions/46375700/programmatically-create-touchupinside-event-for-uitextfield
        
        
        
    }
    
    @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let targetView = gesture.view else { return }
        let translation = gesture.translation(in: view)
        
        if gesture.state == .began {
            targetView.translatesAutoresizingMaskIntoConstraints = true
            inputBarMovedByUser = true
        }
        
        if gesture.state == .changed {
            targetView.center = CGPoint(
                x: targetView.center.x + translation.x,
                y: targetView.center.y + translation.y
            )
            gesture.setTranslation(.zero, in: view)
        }
    }
    
    //https://stackoverflow.com/questions/30937342/check-if-a-subview-is-in-a-view-using-swift
    @objc func showHint(){
        if Hintview != nil{
            if self.view.subviews.contains(Hintview){
                Hintview.removeFromSuperview()
            }else{
                Hintview = Hint(frame: CGRect(x:Int(15),y:Int(50), width: 300,height: 413))
                Hintview.hintCloseButton.addTarget(self, action: #selector(ViewController.closeHview), for: UIControl.Event.touchUpInside)
                
                self.view.addSubview(Hintview)
            }
        }else{
            Hintview = Hint(frame: CGRect(x:Int(15),y:Int(50), width: 300,height: 413))
            Hintview.hintCloseButton.addTarget(self, action: #selector(ViewController.closeHview), for: UIControl.Event.touchUpInside)
            
            self.view.addSubview(Hintview)
        }
    }
    
    @objc func getRef(){
        if getRefmode == false{
                getRefmode = true
                datainputview.getRefButton.setTitleColor(UIColor.yellow, for: .normal)
            }else if getRefmode == true{
                getRefmode = false
                datainputview.getRefButton.setTitleColor(UIColor.white, for: .normal)
            }
    }
    
    
    @objc func csvexport(result:[String])
    {
        
        if customview2 != nil{
            self.customview2.removeFromSuperview()
        }
        //http://stackoverflow.com/questions/32593516/how-do-i-exactly-export-a-csv-file-from-ios-written-in-swift
        let mailString = NSMutableString()

        var locationIndex: [String: Int] = [:]
        locationIndex.reserveCapacity(location.count)
        for (idx, loc) in location.enumerated() {
            if locationIndex[loc] == nil {
                locationIndex[loc] = idx
            }
        }

        for i in (1..<ROWSIZE)
        {
            for j in (1..<COLUMNSIZE)
            {
                let PATH :String =  String(j) + "," + String(i)//String(i) + "," + String(j)

                if let k = locationIndex[PATH] {
                    if result[k].contains(","){
                        mailString.append(result[k].replacingOccurrences(of: ",", with: "#comma#"))
                    }else if result[k].contains("\n"){

                    }else{

                        mailString.append(result[k])

                    }

                }
                else{

                    mailString.append("")

                }
                
                if j == COLUMNSIZE-1 {
                    //last element
                }else{
                    mailString.append(",")
                }
            }
            
            mailString.append("\n")
            
            
            
        }
        
        byproduct = mailString
        data = mailString.data(using: String.Encoding.utf8.rawValue, allowLossyConversion: false)
        
        //save on a temo folder
        saveAsCSV(mailString: byproduct! as String, fileName: "tempCSV")
        
    }
    
    func saveAsCSV(mailString: String, fileName: String) {
        // Convert the string to data
        guard let data = mailString.data(using: .utf8) else {
            print("Failed to convert string to data.")
            return
        }
        
        let fileManager = FileManager.default
            
        // Get the path to save the file
        let pathDirectory = getRootDocumentsDirectory()
        let folderPath = pathDirectory.appendingPathComponent("importedCSV")
        let filePath = pathDirectory.appendingPathComponent("importedCSV").appendingPathComponent("\(fileName).csv")
        
        //is the folder created already?
        if !fileManager.fileExists(atPath: folderPath.path) {
            do {
                try fileManager.createDirectory(at: folderPath, withIntermediateDirectories: true, attributes: nil)
                print("Folder created successfully at \(folderPath.path)")
            } catch {
                print("An error occurred while creating the folder: \(error.localizedDescription)")
                return
            }
        }
        
        
        
        
        do {
            if fileManager.fileExists(atPath:filePath.path) {
                try fileManager.removeItem(at: filePath)
            }
            
            // Write the data to the file
            try data.write(to: filePath, options: .atomic)
            print("CSV file saved successfully at \(filePath.path)")
        } catch {
            print("An error occurred while saving the CSV file: \(error.localizedDescription)")
        }
    }
    
    
    @objc func back2(_ sender:UIButton)
    {
        myCollectionView.reloadData()
        self.customview2.removeFromSuperview()
    }

    @objc func backRS(_ sender:UIButton)
    {
        myCollectionView.reloadData()
        self.rsview.removeFromSuperview()
    }

    // reload: false lets a caller that's already scheduled its own async
    // reload+relayout (columnDeleteOperation, pasteCopiedCellContent --
    // both write to disk, then re-read via loadExcelSheet on the next run
    // loop turn) skip this reloadData(). Calling it here too raced that
    // deferred reload: this one ran first, synchronously, against
    // content/location that had already been cleared (about to be
    // repopulated by the pending loadExcelSheet), rendering an empty grid --
    // and the grid stayed visually stuck that way until something else (a
    // sheet-tab tap) forced a further reload, even though the pending one
    // had already landed correct data in memory by then.
    @objc func backRS2(reload: Bool = true)
    {
        if reload {
            myCollectionView.reloadData()
        }
        if self.rsview != nil{
            self.rsview.removeFromSuperview()
        }
    }
    
    
    @objc func loadCreditview(_ sender:UIButton)
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        //       postAction()
        let targetViewController = self.storyboard!.instantiateViewController( withIdentifier: "creditView" ) as! CreditController
        if isExcel{
            targetViewController.idx = Int(appd.sheetNameIds[selectedSheet])
        }
        targetViewController.modalPresentationStyle = .fullScreen
        self.present( targetViewController, animated: true, completion: nil)
        
        self.customview2.removeFromSuperview()
    }
    
    
    
    
    @objc func icloudview(_ sender:UIButton){
        
        var message = "Current data will be lost. Is that ok?"
        var yes = "OK"
        var no = "No"
        let locationstr = (NSLocale.preferredLanguages[0] as String?)!
        
        if locationstr.contains( "ja")
        {
            message = "現在のデータは失われます。それは大丈夫ですか？"
            yes = "はい"
            no = "いいえ"
        }else if locationstr.contains( "fr")
        {
            message = "Les données actuelles seront perdues. Est-ce que ça va?"
            yes = "oui"
            no = "non"
        }else if locationstr.contains( "zh"){
            
            message = "当前数据将丢失。这可以吗？"
            yes = "是"
            no = "否"
        }else if locationstr.contains( "de")
        {
            
            message = "Aktuelle Daten gehen verloren. Ist das in Ordnung?"
            yes = "ja"
            no = "nein"
        }else if locationstr.contains( "it")
        {
            
            message = "I dati attuali andranno persi. È ok?"
            yes = "si"
            no = "no"
        }else if locationstr.contains( "ru")
        {
            
            message = "Текущие данные будут потеряны. Это нормально?"
            yes = "да"
            no = "нет"
        }else if locationstr.contains("sv")
        {
            message = "Nuvarande data kommer att gå förlorade. Är det okej?"
            yes = "ja"
            no = "nej"
        }else if locationstr.contains("da")
        {
            message = "Aktuelle data vil gå tabt. Er det i orden?"
            yes = "ja"
            no = "nej"
        }else if locationstr.contains("ar")
        {
            message = "ستفقد البيانات الحالية. هل هذا جيد؟"
            yes = "نعم"
            no = "لا"
            
        }else if locationstr.contains("es")
        {
            message = "Los datos actuales se perderán. ¿Eso esta bien?"
            yes = "si"
            no = "no"
        }else{
            
        }
        
        
        let alert = UIAlertController(title: PanelStrings.alert, message: message, preferredStyle: .alert)
        
        
        alert.addAction(UIAlertAction(title: yes, style: .default, handler: { action in
            //reset all
            self.location.removeAll()
            self.content.removeAll()
            self.bgcolor.removeAll()
            self.cursor = String()
            self.tcolor.removeAll()
            self.textsize.removeAll()
            self.pendingXlsxChanges.clear()
            self.pendingStyleChanges.clear()
            self.updateUnsavedDataReminderVisibility()
            self.columnFilters.removeAll()
            self.filteredOutRows.removeAll()
            self.columnDateFilters.removeAll()

            let domain = Bundle.main.bundleIdentifier!
            UserDefaults.standard.removePersistentDomain(forName: domain)
            UserDefaults.standard.synchronize()

            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            appd.rowFilterActive = false
            appd.visibleRows = []

            //Delete all xml files
            let fileList = appd.sheetNameIds.map { "sheet\($0)" }
            
            for i in 0..<fileList.count{
                let name = fileList[i]
                
                self.deleteLocalJson(filename:name)
                
                self.localFileNames.removeAll()
                
                self.FileCollectionView.reloadData()
                
                self.customview2.removeFromSuperview()
                
                self.fileTitle.text = ""
                
            }
            
            //delete local excel
            let pathDirectory = self.getRootDocumentsDirectory()
            let filePath = pathDirectory.appendingPathComponent("importedExcel").appendingPathComponent("initialXLSX.xlsx")
            let fileManager = FileManager.default
            do {
                if fileManager.fileExists(atPath: filePath.path) {
                    try fileManager.removeItem(at: filePath)
                    print("File deleted successfully.")
                } else {
                    print("File does not exist.")
                }
            } catch {
                print("An error occurred while deleting the file: \(error.localizedDescription)")
            }
            
            let targetViewController = self.storyboard!.instantiateViewController( withIdentifier: "iCloud" )//Landscape
            targetViewController.modalPresentationStyle = .fullScreen
            self.present( targetViewController, animated: true, completion: nil)
        }))
        alert.addAction(UIAlertAction(title: no, style: .default, handler: nil))
        
        self.present(alert, animated: true)
        
        
        
        self.customview2.removeFromSuperview()
        
    }
    
    
    @objc func resetSheet(_ sender:UIButton){
        
        var message = "Any unsaved data will be lost. Be sure to export is before resetting."
        var yes = "OK"
        var no = "No"
        let locationstr = (NSLocale.preferredLanguages[0] as String?)!
        
        if locationstr.contains( "ja")
        {
            message = "現在のデータは失われます。それは大丈夫ですか？"
            yes = "はい"
            no = "いいえ"
        }else if locationstr.contains( "fr")
        {
            message = "Les données actuelles seront perdues. Est-ce que ça va?"
            yes = "oui"
            no = "non"
        }else if locationstr.contains( "zh"){
            
            message = "当前数据将丢失。这可以吗？"
            yes = "是"
            no = "否"
        }else if locationstr.contains( "de")
        {
            
            message = "Aktuelle Daten gehen verloren. Ist das in Ordnung?"
            yes = "ja"
            no = "nein"
        }else if locationstr.contains( "it")
        {
            
            message = "I dati attuali andranno persi. È ok?"
            yes = "si"
            no = "no"
        }else if locationstr.contains( "ru")
        {
            
            message = "Текущие данные будут потеряны. Это нормально?"
            yes = "да"
            no = "нет"
        }else if locationstr.contains("sv")
        {
            message = "Nuvarande data kommer att gå förlorade. Är det okej?"
            yes = "ja"
            no = "nej"
        }else if locationstr.contains("da")
        {
            message = "Aktuelle data vil gå tabt. Er det i orden?"
            yes = "ja"
            no = "nej"
        }else if locationstr.contains("ar")
        {
            message = "ستفقد البيانات الحالية. هل هذا جيد؟"
            yes = "نعم"
            no = "لا"
            
        }else if locationstr.contains("es")
        {
            message = "Los datos actuales se perderán. ¿Eso esta bien?"
            yes = "si"
            no = "no"
        }else{
            
        }
        
        
        let alert = UIAlertController(title: PanelStrings.alert, message: message, preferredStyle: .alert)
        
        
        alert.addAction(UIAlertAction(title: yes, style: .default, handler: { action in
            //reset all
            self.location.removeAll()
            self.content.removeAll()
            self.bgcolor.removeAll()
            self.cursor = String()
            self.tcolor.removeAll()
            self.textsize.removeAll()
            self.pendingXlsxChanges.clear()
            self.pendingStyleChanges.clear()
            self.updateUnsavedDataReminderVisibility()
            self.columnFilters.removeAll()
            self.filteredOutRows.removeAll()
            self.columnDateFilters.removeAll()

            let domain = Bundle.main.bundleIdentifier!
            UserDefaults.standard.removePersistentDomain(forName: domain)
            UserDefaults.standard.synchronize()

            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            appd.rowFilterActive = false
            appd.visibleRows = []
            appd.cswLocation.removeAll()
            appd.cshLocation.removeAll()
            appd.customSizedWidth.removeAll()
            appd.customSizedHeight.removeAll()
            appd.cswLocation_temp.removeAll()
            appd.cshLocation_temp.removeAll()
            appd.customSizedWidth_temp.removeAll()
            appd.customSizedHeight_temp.removeAll()
            appd.diff_end_index.removeAll()
            appd.diff_start_index.removeAll()
            appd.CELL_HEIGHT_EXCEL_GSHEET = -1.0
            appd.CELL_WIDTH_EXCEL_GSHEET = -1.0
            appd.sheetNames = [String]()
            appd.sheetNameIds = [String]()
            self.local_xlsx_file_path = ""
            self.local_xlsx_file_path = ""
            appd.isAppStarted = false
        
            let sheet1Json = ReadWriteJSON()
            sheet1Json.deleteJsonFile(title: "csv_sheet1")
            
            //delete local excel
            let pathDirectory = self.getRootDocumentsDirectory()
            let filePath = pathDirectory.appendingPathComponent("importedExcel").appendingPathComponent("initialXLSX.xlsx")
            let fileManager = FileManager.default
            do {
                if fileManager.fileExists(atPath: filePath.path) {
                    try fileManager.removeItem(at: filePath)
                    print("File deleted successfully.")
                } else {
                    print("File does not exist.")
                }
            } catch {
                print("An error occurred while deleting the file: \(error.localizedDescription)")
            }
            
            self.customview2.removeFromSuperview()
            
            let targetViewController = self.storyboard!.instantiateViewController( withIdentifier: "LoadingViewController" )//Landscape
            targetViewController.modalPresentationStyle = .fullScreen
            self.present( targetViewController, animated: true, completion: nil)
            
        }))
        alert.addAction(UIAlertAction(title: no, style: .default, handler: nil))
        
        self.present(alert, animated: true)
        self.customview2.removeFromSuperview()
        
    }
    
    @objc func goSettings(){
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let targetViewController = self.storyboard!.instantiateViewController( withIdentifier: "Settings" ) as! SettingsViewController
        if isExcel{
            targetViewController.idx = Int(appd.sheetNameIds[selectedSheet])
        }
        targetViewController.modalPresentationStyle = .fullScreen
        print("go to setting view")
      
        // CSV-only: csv_sheet1 is CSV's working copy. Unguarded, this also ran for xlsx sheets (~4s on a 1.4M-cell sheet: empty-cell filter + full JSON write) and overwrote the CSV copy with xlsx data.
        if !isExcel { self.saveAsLocalJson(filename: "csv_sheet1") }
        // Present the target view controller after LoadingFileController's view has appeared
        DispatchQueue.main.async {
            self.present(targetViewController, animated: true, completion: nil)
        }
        
    }
    
    
    // Gives the user feedback during a synchronous, potentially multi-second
    // operation (row filtering over a large sheet, email export, save
    // backup) -- doesn't make the work itself any faster, same pattern/
    // rationale as HomeController's mode-button loading overlay.
    private let loadingOverlay: UIView = {
        let view = UIView()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isHidden = true
        return view
    }()

    private let loadingSpinner: UIActivityIndicatorView = {
        let spinner = UIActivityIndicatorView(activityIndicatorStyle: .whiteLarge)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        return spinner
    }()

    private func showLoading() {
        view.bringSubview(toFront: loadingOverlay)
        loadingOverlay.isHidden = false
        loadingSpinner.startAnimating()
        view.isUserInteractionEnabled = false
    }

    private func hideLoading() {
        loadingSpinner.stopAnimating()
        loadingOverlay.isHidden = true
        view.isUserInteractionEnabled = true
    }

    override func viewDidLoad() {
        hiddenTextField.becomeFirstResponder()
        myCollectionView.layer.borderWidth = 1.0
        myCollectionView.layer.borderColor = UIColor.gray.cgColor

        view.addSubview(loadingOverlay)
        loadingOverlay.addSubview(loadingSpinner)
        NSLayoutConstraint.activate([
            loadingOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            loadingOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            loadingOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            loadingOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            loadingSpinner.centerXAnchor.constraint(equalTo: loadingOverlay.centerXAnchor),
            loadingSpinner.centerYAnchor.constraint(equalTo: loadingOverlay.centerYAnchor),
        ])

        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate

        // FileFillViewController's row filter (Datafilter dialog) compacts
        // the shared CustomCollectionViewLayout's row coordinate space via
        // appd.rowFilterActive/visibleRows -- ViewController never sets
        // these but shares the same layout class, so a fresh instance must
        // not inherit stale compaction state left over from Form-Fill mode.
        appd.rowFilterActive = false
        appd.visibleRows = []

        // Claim whatever file path BackupTableViewController's local restore handed over on
        // its ViewController-dedicated appd field, then clear it immediately so it can't leak
        // into whichever controller loads next -- see local_xlsx_file_path above.
        // imported_xlsx_file_path_ss (not the plain imported_xlsx_file_path) because that
        // field belongs to FileFillViewController/PlaygroundViewController.
        local_xlsx_file_path = appd.imported_xlsx_file_path_ss
        appd.imported_xlsx_file_path_ss = ""

        // Restore the sheet tab this controller was last showing -- appd.wsSheetIndex
        // is in-memory only, so on a fresh process (including an eviction-triggered
        // relaunch that looks to the user like a normal background resume) it would
        // otherwise sit at its default of 1 regardless of what was actually open.
        if let savedSheetIndex = UserDefaults.standard.object(forKey: "lastWsSheetIndex_vc") as? Int {
            appd.wsSheetIndex = savedSheetIndex
        }

        fileTitle.text = ""
        super.viewDidLoad()

        columninNumber.removeAll()
        columninNumber.append("null")
        rowinNumber.removeAll()
        rowinNumber.append("null")
        
        //http://qiita.com/xa_un/items/814a5cd4472674640f58
        tag_int = appd.tag_int
        myCollectionView.delegate = self
        orientaion = "P"
        
       
        
        // Tracks whether loadExcelSheet() already ran below, so the "checkSheet"
        // fallback further down knows whether it still needs to load anything.
        var didLoadSheetInViewDidLoad = false

        // A "_ff" suffix means local_xlsx_file_path is left pointing at a
        // FileFillViewController backup (see Service.writeXlsxBackup's
        // filenameSuffix) -- e.g. navigating back to ViewController without the
        // path having been reset. ViewController isn't meant to open those, so
        // treat it the same as "no file selected" and fall through to the default
        // file load below instead.
        if !local_xlsx_file_path.isEmpty,
           URL(fileURLWithPath: local_xlsx_file_path).deletingPathExtension().lastPathComponent.hasSuffix("_ff") {
            local_xlsx_file_path = ""
            // appd.wsSheetIndex is shared too, and FileFillViewController leaves it
            // pointing at whatever tab it was last on. loadExcelSheet(idx:) below reads
            // and writes a sheet-data cache keyed only by this numeric index (see
            // ExcelHelper.readExcel2 / isExcelSheetData) -- if the default file has no
            // worksheet at that index, readExcel2 silently fails to refresh the cache,
            // and isExcelSheetData falls back to whatever stale content is still on disk
            // from FF's last write to that same index, i.e. FF's content. Reset to the
            // default sheet index so a freshly-loaded file starts from a clean cache key.
            appd.wsSheetIndex = 1
        }

        if local_xlsx_file_path == "" && isCSV == false {
            let pathDirectory = getRootDocumentsDirectory()
            let filePath = pathDirectory.appendingPathComponent("importedExcel").appendingPathComponent("initialXLSX.xlsx")
            let fileExists = FileManager.default.fileExists(atPath: filePath.path)
            isExcel = true
            if fileExists{
                local_xlsx_file_path=filePath.path
                // iCloudViewController.readExcel is a separate, older duplicate
                // parse+JSON-save that never learned about styleId -- loadExcelSheet
                // already does its own fresh ExcelHelper.readExcel2 parse (the one
                // with styleId) every time it's called, so routing through the
                // duplicate here was just wasted work parsing the file twice on
                // every cold launch.
                self.loadExcelSheet(idx: appd.wsSheetIndex)
                didLoadSheetInViewDidLoad = true
            }
            
            if !fileExists {
                print("File doesn't exist at path: \(filePath.path)")
                //loadinitialXLSX so it's reading from actual file
                if let filePath2 = Bundle.main.path(forResource: "initialXLSX", ofType: "xlsx"){
                    do {
                        let icc = iCloudViewController()
                        icc.loadInitialXLSX(url: URL(fileURLWithPath: filePath2))
                        // loadInitialXLSX only copies the bundled file into place and sets
                        // appd.imported_xlsx_file_path (it has no knowledge of ViewController's
                        // own local_xlsx_file_path) -- pull the result in here, same as the
                        // claim step at the top of viewDidLoad. It no longer parses the file
                        // itself, so loadExcelSheet does the (styleId-aware) parse.
                        local_xlsx_file_path = appd.imported_xlsx_file_path
                        self.loadExcelSheet(idx: appd.wsSheetIndex)
                        didLoadSheetInViewDidLoad = true
                        //                    local_xlsx_file_path=filePath.path
                        //                    icc.readExcel(path: filePath.path)
                    } catch {
                        print("Error reading file: \(error)")
                    }
                }
            }
        }
        
        

        //checkSheet -- loadExcelSheet() above already runs isExcelSheetData/
        // initSheetData/storeValues/initExcelLocation *and* resolveCellStyles.
        // Calling those four again unconditionally (the old code) re-read the same
        // JSON and reset textsize/tcolor/bgcolor/cellBold back to plain defaults
        // with no resolveCellStyles() afterward to fix them back up -- so styling
        // never actually showed up on the first frame after a cold launch. Only
        // fall back to loading here when imported_xlsx_file_path was already set
        // *before* this viewDidLoad ran (e.g. presented straight from the
        // document-picker import flow, which sets the path itself beforehand).
        if !didLoadSheetInViewDidLoad {
            // appd.wsSheetIndex is the actual "currently selected sheet" state --
            // every other loadExcelSheet call site in this codebase uses it.
            // sheetNameIds.first (the old code here) is always the *first* sheet
            // in the workbook, so returning from LoadingFileController (settings
            // changes, the cell-size slider, etc.) was resetting back to sheet 1
            // instead of staying on whatever sheet was actually open.
            self.loadExcelSheet(idx: appd.wsSheetIndex)
        }

        // currentFileNameCollectionViewIdx (drives which FileCollectionView tab
        // gets the selection highlight) defaults to item 0 for a fresh
        // ViewController instance -- without this, the tab bar highlighted the
        // first sheet even though loadExcelSheet (whichever branch above ran it)
        // just correctly loaded the real (previously selected) sheet's content.
        // This has to run regardless of which branch loaded the sheet -- it used
        // to be nested inside the block above and only ran on the fallback path,
        // so the default-file cold-launch branch further up left the tab bar on
        // item 0 even when the restored wsSheetIndex pointed at a different tab.
        if let matchIndex = appd.sheetNameIds.firstIndex(of: String(appd.wsSheetIndex)) {
            self.currentFileNameCollectionViewIdx = IndexPath(item: matchIndex, section: 0)
            self.FileCollectionView.reloadData()
        }

        //https://stackoverflow.com/questions/31774006/how-to-get-height-of-keyboard
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillShow),
            name: NSNotification.Name.UIKeyboardWillShow,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillHide),
            name: NSNotification.Name.UIKeyboardWillHide,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillChangeFrame(_:)),
            name: NSNotification.Name.UIKeyboardWillChangeFrame,
            object: nil
        )

        // appd.wsSheetIndex is shared with FileFillViewController, and neither
        // controller re-syncs currentFileNameCollectionViewIdx against it when
        // the app comes back from the background (this VC stays alive the whole
        // time, so viewWillAppear/viewDidLoad never re-run) -- without this, a
        // sheet switch that changed wsSheetIndex while this VC wasn't the one
        // driving it left the tab bar highlighting a sheet other than the one
        // actually on screen after resume.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive),
            name: NSNotification.Name.UIApplicationDidBecomeActive,
            object: nil
        )


        bannerview.isHidden = true
        bannerview.delegate = self
        // adSize is a plain assign property with no default until set (the
        // storyboard instantiates this view via init(coder:), never
        // init(adSize:)) -- standard 320x50 banner, fits within the
        // storyboard's constraint-driven ~61pt container.
        bannerview.adSize = AdSizeBanner
        // Debug (Xcode) runs use Google's official test banner unit, so the
        // banner is visible while testing without serving real ads (which
        // AdMob policy forbids). Release/TestFlight/App Store use the real unit.
        #if DEBUG
        bannerview.adUnitID = "ca-app-pub-3940256099942544/2934735176"
        #else
        bannerview.adUnitID = "ca-app-pub-5284441033171047/5452654189"
        #endif
        bannerview.rootViewController = self
        // Launching with -noAds (e.g. for App Store screenshots) skips the
        // request, so the banner stays hidden.
        if !ProcessInfo.processInfo.arguments.contains("-noAds") {
            bannerview.load(Request())
        }

        Thread.sleep(forTimeInterval: 0.5)
        let pointA = CGPoint.init(x: 600, y: 600)
        myCollectionView.setContentOffset(pointA, animated: true)
        myCollectionView.scrollToNextItem()
        
        localFileNames = appd.sheetNames //sheet1,sheet2
        FileCollectionView.reloadData()
        // A CSV file has no concept of multiple sheets (isExcelSheetData's
        // isExcel==false branch always reads the single "csv_sheet1" sidecar) --
        // the tab bar showing "sheet1" for it is misleading, so hide it entirely.
        FileCollectionView.isHidden = isCSV



        
        
        // columnNames and the formula recalc below are already done inside
        // loadExcelSheet() (called unconditionally, exactly once, earlier in this
        // same viewDidLoad) -- redoing them here just duplicated columnNames'
        // entries and reran the full formula recalc pass a second time on
        // unchanged data.

        DispatchQueue.main.async() {
            appd.collectionViewCellSizeChanged = 1
            self.myCollectionView.collectionViewLayout.invalidateLayout()
            self.myCollectionView.reloadData()
        }
        
        checkAndUpdateLaunchDateAlsoTakeDailyBackup()
        
        #if !targetEnvironment(macCatalyst)
        // Scrolling is a plain single-finger drag at all times. Range
        // selection instead starts from the diamond handle on the cursor
        // cell (see CustomCollectionViewCell.selectionHandleView), so this
        // double-tap is free to open the column-width/row-height patch
        // panel for whichever cell was tapped.
        let doubleTapGesture = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTapToOpenCellSizePatch(_:)))
        doubleTapGesture.numberOfTapsRequired = 2
        // By default the window holds every touch-up back from the collection
        // view until this recognizer gives up on a second tap (~0.35s), which
        // made every single-tap cell selection lag by that much. The first tap
        // selects immediately instead; a completed double-tap still cancels the
        // second tap's touches (cancelsTouchesInView), so it doesn't re-select.
        doubleTapGesture.delaysTouchesEnded = false
        myCollectionView.addGestureRecognizer(doubleTapGesture)
        #endif

        cellSizeSlicer.addTarget(self, action: #selector(cellSizeSliderTouchDown(_:)), for: .touchDown)
        cellSizeSlicer.addTarget(self, action: #selector(cellSizeSliderChanged(_:)), for: .valueChanged)
        cellSizeSlicer.addTarget(self, action: #selector(cellSizeSliderReleased(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        configureCellSizeSlider()
        installCellSizePopupButton()
        installFormatPanelButton()
        installFindButton()

        let isJapanese = (NSLocale.preferredLanguages.first ?? "en").hasPrefix("ja")
        unsavedDataReminder.setTitle(isJapanese ? "未保存" : "Unsaved", for: .normal)
        unsavedDataReminder.addTarget(self, action: #selector(unsavedDataReminderTapped), for: .touchUpInside)
        unsavedDataReminder.isUserInteractionEnabled = true
        // This button was an unused placeholder already sitting in the
        // storyboard (no prior connections) before being wired up here --
        // bring it to the front of its own parent in case some sibling view
        // in that same header area (added later in z-order, e.g. by an
        // Auto Layout pass resolving differently than in Interface Builder's
        // canvas) is sitting on top of it and swallowing its touches.
        unsavedDataReminder.superview?.bringSubview(toFront: unsavedDataReminder)
        updateUnsavedDataReminderVisibility()

    }

    // Shows/hides unsavedDataReminder to match whether there are pending xlsx
    // edits not yet flushed to disk (see PendingXlsxChangeSet.swift). Call
    // this at every point pendingXlsxChanges is mutated (record or clear).
    // Re-keys unsaved cell/style edits after a row/col insert-delete, using the
    // same shift the operation applied to location (see PendingXlsxChangeSet.remap).
    private func remapPendingEdits(_ transform: (_ col: Int, _ row: Int) -> (col: Int, row: Int)?) {
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        pendingXlsxChanges.remap(sheetIndex: appd.wsSheetIndex, transform)
        pendingStyleChanges.remap(sheetIndex: appd.wsSheetIndex, transform)
        updateUnsavedDataReminderVisibility()
    }

    func updateUnsavedDataReminderVisibility() {
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        unsavedDataReminder.isHidden = !pendingXlsxChanges.isDirty && !appd.pendingCellSizeChanges && !pendingStyleChanges.isDirty
    }

    @objc func unsavedDataReminderTapped() {
        // Same "Save Backup" filename-prompt modal as the toolbar's save
        // button (filesave()) -- it already flushes pendingXlsxChanges
        // internally before writing, so the button hides itself via
        // updateUnsavedDataReminderVisibility() inside that flush once it
        // succeeds.
        filesave()
    }

    func checkAndUpdateLaunchDateAlsoTakeDailyBackup() {
        let calendar = Calendar.current
        let today = Date()
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate

        guard !calendar.isDate(appd.lastLaunchDate, inSameDayAs: today) else { return }

        appd.lastLaunchDate = today
        UserDefaults.standard.set(today, forKey: "lastLaunchDateKey")

        func proceedWithDailyBackup() {
            self.takeDailyBackup(msg: "daily_")
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            let rlt = serviceInstance.removeXlsxBackup()
            if rlt == false{
                print("auto backup removal failed")
            }
        }

        guard pendingXlsxChanges.isDirty || pendingStyleChanges.isDirty else {
            proceedWithDailyBackup()
            return
        }

        // Unflushed edits exist (see PendingXlsxChangeSet.swift) and this is
        // the once-daily backup trigger -- backing up now would otherwise
        // silently snapshot a stale on-disk file. Let the user choose.
        let saveNow = PanelStrings.saveNow
        let notNow = PanelStrings.notNow
        let alert = UIAlertController(title: PanelStrings.unsavedChanges, message: PanelStrings.saveBeforeBackup, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: saveNow, style: .default) { [weak self] _ in
            self?.flushPendingXlsxChangesIfNeeded()
            proceedWithDailyBackup()
        })
        alert.addAction(UIAlertAction(title: notNow, style: .cancel) { _ in
            proceedWithDailyBackup()
        })
        // Deferred a turn -- this is called from viewDidLoad, before this
        // controller is necessarily in the window hierarchy yet.
        DispatchQueue.main.async {
            self.present(alert, animated: true)
        }
    }
    
    
    
    func extractExcelCellReferences(from expression: String) -> [String] {
        // Define a regular expression for Excel cell references
        let regexPattern = "[A-Za-z]+\\d+"
        
        // Compile the regex pattern
        let regex = try! NSRegularExpression(pattern: regexPattern, options: [])
        
        // Extract matches from the input expression
        let matches = regex.matches(in: expression, options: [], range: NSRange(location: 0, length: expression.utf16.count))
        
        // Convert matches into strings
        return matches.compactMap { match in
            if let range = Range(match.range, in: expression) {
                return String(expression[range])
            }
            return nil
        }
    }
    
    // Double-tap on a data cell opens a small panel to patch just that
    // cell's column width / row height. Header cells (row-number column,
    // column-letter row) are skipped -- customSizedWidth/customSizedHeight
    // are keyed by real column/row index, and column 0 / row 0 are the
    // fixed INDEX_WIDTH/INDEX_HEIGHT headers, not resizable data.
    @objc func handleDoubleTapToOpenCellSizePatch(_ gesture: UITapGestureRecognizer) {
        let locationCG = gesture.location(in: myCollectionView)
        guard let indexPath = myCollectionView.indexPathForItem(at: locationCG),
              indexPath.section != 0, indexPath.item != 0
        else { return }

        cellSizePatchSlider?.removeFromSuperview()
        let column = indexPath.item
        let row = realRow(forDisplaySection: indexPath.section)

        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let layout = myCollectionView.collectionViewLayout as? CustomCollectionViewLayout
        let defaultWidth = Double(layout?.CELL_WIDTH ?? 70.0)
        let defaultHeight = Double(layout?.CELL_HEIGHT ?? 30.0)
        let currentWidth = appd.cswLocation.firstIndex(of: column).map { Double(appd.customSizedWidth[$0]) } ?? defaultWidth
        let currentHeight = appd.cshLocation.firstIndex(of: row).map { Double(appd.customSizedHeight[$0]) } ?? defaultHeight

        let panelSize = CGSize(width: 260, height: 180)
        let panel = CellSizePatchSlider(frame: CGRect(x: (view.bounds.width - panelSize.width) / 2,
                                                        y: (view.bounds.height - panelSize.height) / 2,
                                                        width: panelSize.width, height: panelSize.height))
        panel.targetColumn = column
        panel.targetRow = row

        // The xib's label frames (32x15 / 36x15) were sized for the static
        // placeholder captions "width"/"height" -- widened here to fit the
        // longer "Width: 123" value text this panel actually shows, since
        // UILabel doesn't clip to bounds by default and the overflow was
        // reading as an oversized label rather than a clipped one. Font
        // dropped a point too so it sits comfortably inside a panel this
        // small on a big iPad screen.
        let labelFont = UIFont.systemFont(ofSize: 11)
        panel.widthLabel.font = labelFont
        panel.widthLabel.frame.size.width = 90
        panel.heightLabel.font = labelFont
        panel.heightLabel.frame.size.width = 90

        panel.widthSlider.minimumValue = 20
        panel.widthSlider.maximumValue = 300
        panel.widthSlider.value = Float(currentWidth)
        panel.widthLabel.text = "\(PanelStrings.width): \(Int(currentWidth))"

        panel.heightSlider.minimumValue = 15
        panel.heightSlider.maximumValue = 150
        panel.heightSlider.value = Float(currentHeight)
        panel.heightLabel.text = "\(PanelStrings.height): \(Int(currentHeight))"

        panel.widthSlider.addTarget(self, action: #selector(cellSizePatchWidthChanged(_:)), for: .valueChanged)
        panel.heightSlider.addTarget(self, action: #selector(cellSizePatchHeightChanged(_:)), for: .valueChanged)
        panel.closebutton.addTarget(self, action: #selector(cellSizePatchClose(_:)), for: .touchUpInside)

        view.addSubview(panel)
        view.bringSubview(toFront: panel)
        cellSizePatchSlider = panel
    }

    // Writes to the same sparse cswLocation/customSizedWidth pair that
    // CustomCollectionViewLayout.swift already reads at layout time --
    // append a new (column, width) pair the first time a column is
    // patched, update customSizedWidth in place on every slider move after.
    @objc func cellSizePatchWidthChanged(_ sender: UISlider) {
        guard let column = cellSizePatchSlider?.targetColumn else { return }
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let newWidth = Double(sender.value)
        if let idx = appd.cswLocation.firstIndex(of: column) {
            appd.customSizedWidth[idx] = newWidth
        } else {
            appd.cswLocation.append(column)
            appd.customSizedWidth.append(newWidth)
        }
        cellSizePatchSlider?.widthLabel.text = "\(PanelStrings.width): \(Int(newWidth))"

        appd.pendingCellSizeChanges = true
        updateUnsavedDataReminderVisibility()

        appd.collectionViewCellSizeChanged = 1
        myCollectionView.collectionViewLayout.invalidateLayout()
        myCollectionView.reloadData()
    }

    @objc func cellSizePatchHeightChanged(_ sender: UISlider) {
        guard let row = cellSizePatchSlider?.targetRow else { return }
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let newHeight = Double(sender.value)
        if let idx = appd.cshLocation.firstIndex(of: row) {
            appd.customSizedHeight[idx] = newHeight
        } else {
            appd.cshLocation.append(row)
            appd.customSizedHeight.append(newHeight)
        }
        cellSizePatchSlider?.heightLabel.text = "\(PanelStrings.height): \(Int(newHeight))"

        appd.pendingCellSizeChanges = true
        updateUnsavedDataReminderVisibility()

        appd.collectionViewCellSizeChanged = 1
        myCollectionView.collectionViewLayout.invalidateLayout()
        myCollectionView.reloadData()
    }

    // Persists into this sheet's own JSON sidecar -- the same per-sheet
    // source of truth every other cell/format edit already uses (see
    // patchJsonCacheAndRefresh's isExcel branch, which this mirrors) --
    // rather than the old global UserDefaults keys (NEW_CELL_WIDTH etc.).
    // Those keys weren't scoped per sheet, so resizing a column on one
    // file bled into every other sheet/file opened afterward the moment
    // sheet-load's UserDefaults check found them set; that read is removed
    // (see loadExcelSheet/initSheetData) and this is the replacement write.
    @objc func cellSizePatchClose(_ sender: UIButton) {
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate

        // xlsx sheets no longer keep a JSON copy (see ReadWriteJSON's
        // handOffWithoutSaving) -- the next open re-reads sizes from the .xlsx.
        // CSV's JSON is its working copy, so it is still saved.
        if !isExcel {
            saveAsLocalJson(filename: "csv_sheet1")
        }

        cellSizePatchSlider?.removeFromSuperview()
        cellSizePatchSlider = nil
    }

    @objc func handlePanGesture(_ gesture: UIPanGestureRecognizer) {
        // Triggered by the diamond drag handle on the cursor cell (see
        // CustomCollectionViewCell.selectionHandleView/onSelectionHandlePan),
        // which is a different view from myCollectionView -- resolving the
        // touched cell from the gesture's location rather than gesture.view
        // is what lets this same handler work regardless of which view the
        // recognizer is actually attached to.
        let idxInLocation = locationIndex(for: cursor) ?? -1
        let lIndex = excelLocationIndex(for: label.text ?? "") ?? -1

        switch gesture.state {
        case .began:
            print("start")
            // Rectangular (m x n) selection like other spreadsheets: the cursor
            // cell is the fixed anchor and the finger's cell is the opposite
            // corner. Seeded from currentindex rather than the touch-down point
            // because the diamond handle sits on the cursor cell's corner and can
            // geometrically resolve to a neighbour.
            rangeOriginalColors.removeAll()
            rangeEnd = nil
            tempRangeSelected = []
            rangeAnchor = currentindex ?? myCollectionView.indexPathForItem(at: gesture.location(in: myCollectionView))
            if let anchor = rangeAnchor {
                updateRangeSelection(to: anchor)
            }
            break
            
        case .changed:
            // indexPathForItem(at:) is pure geometry, so a corner cell that isn't
            // rendered yet (drag outran the scroll) still counts.
            if let newIndexPath = myCollectionView.indexPathForItem(at: gesture.location(in: myCollectionView)) {
                updateRangeSelection(to: newIndexPath)
            }
            break
            
        case .ended, .cancelled:
            if let newIndexPath = myCollectionView.indexPathForItem(at: gesture.location(in: myCollectionView)) {
                updateRangeSelection(to: newIndexPath)
            }
            print("selected(row,col)",tempRangeSelected)
            // Restore the original background color
            print("ended")
            
            // 重複を排除してソート（選択順ではなく座標順にするため）
            let sortedSelection = Array(Set(tempRangeSelected)).sorted {
                $0.section == $1.section ? $0.item < $1.item : $0.section < $1.section
            }
            
            // 全てのIndexPathが同じ行（section）にあるか
            let isSingleRow = tempRangeSelected.allSatisfy { $0.section == tempRangeSelected.first?.section }

            // 全てのIndexPathが同じ列（item）にあるか
            let isSingleCol = tempRangeSelected.allSatisfy { $0.item == tempRangeSelected.first?.item }

            if isSingleRow && isSingleCol {
                panGestureShow2()
                print("single cell selection")
                
            } else if isSingleRow || isSingleCol {
                print("one row direction selection")
                if idxInLocation != -1{
                    print("content",content[idxInLocation])
                    var titleLabel = "AutoFill"
                    var msgDate = "Fill the selected range with dates?"
                    var msgMore = "Advanced..."
                    var msgFunction = "    Fill range with functions?"
                    let locationstr = (NSLocale.preferredLanguages[0] as String?)!
                    if locationstr.contains("ja"){
                        msgDate = "選択範囲を日付順に埋めますか？"
                        msgMore = "その他"
                        msgFunction = "選択範囲に関数を入力しますか？"
                    }else if locationstr.contains("fr"){
                        msgDate = "Remplir la sélection avec des dates ?"
                        msgMore = "Plus..."
                        msgFunction = "Remplir avec les fonctions ?"
                    }else if locationstr.contains("zh"){
                        msgDate = "是否按日期顺序填充选定区域？"
                        msgMore = "更多选项"
                        msgFunction = "是否按顺序填充函数？"
                    }else if locationstr.contains("de"){
                        msgDate = "Bereich mit Datumswerten füllen?"
                        msgMore = "Optionen"
                        msgFunction = "Bereich mit Funktionen füllen?"
                    }else if locationstr.contains("es"){
                        msgDate = "¿Rellenar el rango con fechas?"
                        msgMore = "Opciones"
                        msgFunction = "¿Rellenar rango con funciones?"
                    }
                    
                    let inputText = content[idxInLocation]
                            //If the content was a date
                            if isValidDate(text: inputText) {
                                let alert = UIAlertController(
                                    title: titleLabel,
                                    message: msgDate,
                                    preferredStyle: .alert
                                )
                                
                                alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
                                    // takeDailyBackup(msg: "before_seqDate_") halted -- writeXlsxBackup
                                    // does a synchronous full unzip/copy of the xlsx on the main
                                    // thread, and with backups accumulating in Documents/Backups
                                    // over time this was stalling the UI right as the fill ran.
                                    if isSingleCol{
                                        self.fillDateInSelectedCellContent(direction: 0)
                                    }else{
                                        self.fillDateInSelectedCellContent(direction: 1)
                                    }
                                })
                                alert.addAction(UIAlertAction(title: msgMore, style: .default){ _ in
                                    self.panGestureShow2()
                                })
                                alert.addAction(UIAlertAction(title: PanelStrings.cancel, style: .cancel){ _ in
                                    self.myCollectionView.reloadData()
                                })
                                self.present(alert, animated: true)
                            }else if(inputText.replacingOccurrences(of: " ", with: "").hasPrefix("=")){
                                let alert = UIAlertController(title: titleLabel,
                                                              message: msgFunction,
                                                            preferredStyle: .alert)
                                
                                alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
                                    // takeDailyBackup(msg: "before_seqFunc_") halted -- see the
                                    // matching note in the date-fill branch above.
                                    if isSingleCol{
                                        self.fillFunctionInSelectedCellContent(direction: 0)
                                    }else{
                                        self.fillFunctionInSelectedCellContent(direction: 1)
                                    }
                                })
                                alert.addAction(UIAlertAction(title: PanelStrings.cancel, style: .cancel){ _ in
                                    self.myCollectionView.reloadData()
                                })
                                alert.addAction(UIAlertAction(title: msgMore, style: .default){ _ in
                                    self.panGestureShow2()
                                })
                                self.present(alert, animated: true)
                            }
                            else{
                                //TODO improve UX
                                panGestureShow2()
                            }
                }else{
                    //TODO improve UX
                    panGestureShow2()
                }
               
            } else {
                //TODO improve UX
                panGestureShow2()
            }

           
            
            //myCollectionView.reloadData()
            break
        default:
            break
        }
    }
    
    // Rectangular range selection state for handlePanGesture.
    private var rangeAnchor: IndexPath?
    private var rangeEnd: IndexPath?
    private var rangeBounds: (cols: ClosedRange<Int>, rows: ClosedRange<Int>)?
    // Each highlighted cell's own background, restored when the rectangle shrinks
    // past it (cellForItemAt repaints everything on the next reload anyway).
    private var rangeOriginalColors: [IndexPath: UIColor] = [:]

    // Selection = every cell between rangeAnchor and `end`, anchor first (the
    // date fill reads its start value from tempRangeSelected.first), then row by
    // row. Row/column 0 are the headers and never part of a range.
    private func updateRangeSelection(to end: IndexPath) {
        guard let anchor = rangeAnchor else { return }
        if end != rangeEnd {
            rangeEnd = end
            let colLo = max(1, min(anchor.item, end.item))
            let rowLo = max(1, min(anchor.section, end.section))
            let cols = colLo...max(colLo, anchor.item, end.item)
            let rows = rowLo...max(rowLo, anchor.section, end.section)
            rangeBounds = (cols, rows)
            var cells = [anchor]
            cells.reserveCapacity(cols.count * rows.count)
            for row in rows {
                for col in cols where !(col == anchor.item && row == anchor.section) {
                    cells.append(IndexPath(item: col, section: row))
                }
            }
            tempRangeSelected = cells
        }
        paintRangeSelection()
    }

    // Only on-screen cells need painting; checks the rectangle's bounds
    // directly so a large selection doesn't cost a Set build per finger move.
    private func paintRangeSelection() {
        guard let bounds = rangeBounds else { return }
        for ip in myCollectionView.indexPathsForVisibleItems {
            guard let cell = myCollectionView.cellForItem(at: ip) as? CustomCollectionViewCell,
                  let label = cell.label2 else { continue }
            let selected = ip == rangeAnchor || (bounds.cols.contains(ip.item) && bounds.rows.contains(ip.section))
            if selected {
                if rangeOriginalColors[ip] == nil {
                    rangeOriginalColors[ip] = label.backgroundColor ?? .clear
                }
                label.backgroundColor = UIColor.systemBlue
            } else if let original = rangeOriginalColors.removeValue(forKey: ip) {
                label.backgroundColor = original
            }
        }
    }

    func isValidDate(text: String) -> Bool {
        let pattern = "^\\d{4}/\\d{2}/\\d{2}$"
        return text.range(of: pattern, options: .regularExpression) != nil
    }
    
    func panGestureShow2() {
        //TODO Bug fix
        if rsview != nil{
            
            rsview.removeFromSuperview()
        }
        
        switch tag_int {
        case 0:
            rsview = RangeSelectionOpsView(frame: CGRect(x:5,y:50, width: 220,height: 180))
            break
        case 1:
            rsview = RangeSelectionOpsView(frame: CGRect(x:5,y:50, width: 220,height: 180))
            break
        case 2:
            rsview = RangeSelectionOpsView(frame: CGRect(x:5,y:50, width: 220,height: 180))
            break
        case 3:
            rsview = RangeSelectionOpsView(frame: CGRect(x:5,y:10, width: 220,height: 180))
            break
        case 4:
            rsview = RangeSelectionOpsView(frame: CGRect(x:5,y:200, width: 220,height: 180))
            break
        case 5:
            rsview = RangeSelectionOpsView(frame: CGRect(x:5,y:190, width: 220,height: 180))
            break
            
            
            
            
            
        default:
            rsview = RangeSelectionOpsView(frame: CGRect(x:5,y:50, width: 220,height: 180))
            break
            
        }
        
        
        
        
        rsview.layer.borderWidth = 1
        
        rsview.layer.cornerRadius = 8;
        
        
        rsview.layer.borderColor = UIColor.black.cgColor
        
        rsview.deletevalues.addTarget(self, action: #selector(clearSelectedCellContent), for: UIControl.Event.touchUpInside)
                
        rsview.deleterow.addTarget(self, action: #selector(rowDeleteOperation), for: UIControl.Event.touchUpInside)
        
        rsview.insertrow.addTarget(self, action: #selector(rowInsertOperation), for: UIControl.Event.touchUpInside)
        
        rsview.insertcol.addTarget(self, action: #selector(columnInsertOperation), for: UIControl.Event.touchUpInside)
        
        rsview.deletecol.addTarget(self, action: #selector(columnDeleteOperation), for: UIControl.Event.touchUpInside)
        
        rsview.copyandpaste.addTarget(self, action: #selector(copySelectedCellContent), for: UIControl.Event.touchUpInside)
        rsview.paste.addTarget(self, action: #selector(pasteCopiedCellContent), for: UIControl.Event.touchUpInside)
        rsview.paste.isEnabled = !rangeCopyBuffer.isEmpty

        rsview.return.addTarget(self, action: #selector(ViewController.backRS(_:)), for: UIControl.Event.touchUpInside)
        
        
        self.view.addSubview(rsview)
    }
    
    @objc func rowInsertOperation() {
        if isExcel {
            let undoBefore = beginSnapshotStep()
            takeDailyBackup(msg: "before_rowInsert_")
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            
            let rowsToInsert = Set(tempRangeSelected.map { $0.section })
            let minRow = rowsToInsert.min() ?? 0
            let numberOfRowsToInsert = rowsToInsert.count
            
            //dealing with index inconsistancy by reversed
            for i in (0..<location.count).reversed() {
                let locComponents = location[i].split(separator: ",")
                guard locComponents.count == 2,
                      let col = Int(locComponents[0]),
                      let row = Int(locComponents[1]) else { continue }
                
                if row >= minRow {
                    let newRow = row + numberOfRowsToInsert

                    location[i] = "\(col),\(newRow)"
                    invalidateLocationIndexCache()

                    //"A7" -> "A8"
                    let excelCol = ExcelHelper().GetExcelColumnName(columnNumber: col)
                    locationInExcel[i] = "\(excelCol)\(newRow)"
                }
                
                if !isExcel{
                    print("saved")
                    saveAsLocalJson(filename: "csv_sheet1")
                }
                
                //excel
                changeaffected.removeAll()
            }
            
            // content/locationInExcel must stay index-aligned --
            // testRangeOperationsBox zips them by index (for i in
            // 0..<locationInExcel.count { content[i] }). Filter as pairs off a
            // single shared index list so content, locationInExcel, and
            // cellStyleId/cellFormulaXml (which testRangeOperationsBox needs to
            // carry each cell's original style/formula through the rebuild)
            // always drop exactly the same indices instead of silently
            // desyncing (see the matching fix in service.swift's
            // testRangeOperationsBox/ExcelCell).
            //
            // Key off locationInExcel alone, not content -- only cells actually
            // being removed by this operation get their location cleared to ""
            // above; content=="" is also true for a cell this operation never
            // touched but that legitimately has no value (merge-region padding,
            // an individually bordered blank cell, a shared-formula follower
            // whose cached <v> is empty). Requiring content != "" here silently
            // dropped every such cell in the whole sheet on every range
            // operation -- confirmed: a 3-row merge's padding rows and a
            // shared-formula row vanished entirely after a column delete that
            // never touched them.
            let keptIndices = content.indices.filter { locationInExcel[$0] != "" }
            content = keptIndices.map { content[$0] }
            locationInExcel = keptIndices.map { locationInExcel[$0] }
            cellStyleId = keptIndices.map { $0 < cellStyleId.count ? cellStyleId[$0] : "" }
            cellFormulaXml = keptIndices.map { $0 < cellFormulaXml.count ? cellFormulaXml[$0] : "" }
            print("newcontent(col,row)",content)
            print("newExcellocation(col,row)",locationInExcel)
            
            
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            let rlt = serviceInstance.testRangeOperationsBox(fp: local_xlsx_file_path,content: content, locationInExcel:locationInExcel, styleIds: cellStyleId, formulaXmls: cellFormulaXml, insertedRowRange: (min: minRow, count: numberOfRowsToInsert) )
            finishSnapshotStep(before: undoBefore, succeeded: rlt == true)
            
            if rlt == nil{
                print("Something went wrong")
                return
            }
            remapPendingEdits { c, r in (c, r >= minRow ? r + numberOfRowsToInsert : r) }
            
            f_calculated.removeAll()
            f_content.removeAll()
            content.removeAll()
            location.removeAll()
            f_location_alphabet.removeAll()

            //print("sheet changed",indexPath.item)
            stringboxText = ""

            print("go to file view")
            tempRangeSelected = []


            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
                // collectionViewCellSizeChanged=1 + clearing cswLocation/customSizedWidth
                // used to happen synchronously above, before this async hop -- that left
                // a window where the *ordinary* end-of-runloop UIKit layout pass (not
                // anything this code calls explicitly -- confirmed via
                // Thread.callStackSymbols: UICollectionView.layoutSubviews ->
                // CustomCollectionViewLayout.prepare()) could run first, while
                // cswLocation/diff_start_index were already cleared but not yet
                // repopulated. That pass saw collectionViewCellSizeChanged==1, did the
                // full rebuild with empty width/merge data, and consumed the flag --
                // so loadExcelSheet's own completion below (which runs after the
                // correct data is back) found the flag already spent and took the
                // cheap headers-only path, permanently locking in wrong cell widths
                // until something else (e.g. a sheet-tab tap) set the flag again.
                // Setting it here instead, immediately before loadExcelSheet, leaves no
                // such window.
                appd.collectionViewCellSizeChanged = 1
                appd.cswLocation.removeAll()
                appd.customSizedWidth.removeAll()
                appd.cshLocation.removeAll()
                appd.customSizedHeight.removeAll()

                //                self.present(targetViewController, animated: true, completion: nil)
                self.loadExcelSheet(idx: appd.wsSheetIndex, clearUndo: false){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                }
                
            }
        }
    }
    
    
    @objc func rowDeleteOperation() {
        if isExcel {
            let undoBefore = beginSnapshotStep()
            takeDailyBackup(msg: "before_rowDelete_")
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            
            let rowsToDelete = Set(tempRangeSelected.map { $0.section })
            let minRow = rowsToDelete.min() ?? 0
            let numberOfRowsToDelete = rowsToDelete.count
            
            //dealing with index inconsistancy by reversed
            for i in (0..<location.count).reversed() {
                let locComponents = location[i].split(separator: ",")
                guard locComponents.count == 2,
                      let col = Int(locComponents[0]),
                      let row = Int(locComponents[1]) else { continue }
                
                if rowsToDelete.contains(row) {
                    location[i] = ""
                    invalidateLocationIndexCache()
                    locationInExcel[i] = ""
                    content[i] = ""
                    tcolor[i] = ""
                    textsize[i] = ""
                    bgcolor[i] = ""
                } else if row > minRow {
                    //shift + 1
                    let newRow = row - numberOfRowsToDelete
                    location[i] = "\(col),\(newRow)"
                    invalidateLocationIndexCache()

                    //"A10" -> "A9")
                    let excelCol = ExcelHelper().GetExcelColumnName(columnNumber: col)
                    locationInExcel[i] = "\(excelCol)\(newRow)"
                }
                
                if !isExcel{
                    print("saved")
                    saveAsLocalJson(filename: "csv_sheet1")
                }
                
                //excel
                changeaffected.removeAll()
            }
            
            // content/locationInExcel must stay index-aligned --
            // testRangeOperationsBox zips them by index (for i in
            // 0..<locationInExcel.count { content[i] }). Filter as pairs off a
            // single shared index list so content, locationInExcel, and
            // cellStyleId/cellFormulaXml (which testRangeOperationsBox needs to
            // carry each cell's original style/formula through the rebuild)
            // always drop exactly the same indices instead of silently
            // desyncing (see the matching fix in service.swift's
            // testRangeOperationsBox/ExcelCell).
            //
            // Key off locationInExcel alone, not content -- only cells actually
            // being removed by this operation get their location cleared to ""
            // above; content=="" is also true for a cell this operation never
            // touched but that legitimately has no value (merge-region padding,
            // an individually bordered blank cell, a shared-formula follower
            // whose cached <v> is empty). Requiring content != "" here silently
            // dropped every such cell in the whole sheet on every range
            // operation -- confirmed: a 3-row merge's padding rows and a
            // shared-formula row vanished entirely after a column delete that
            // never touched them.
            let keptIndices = content.indices.filter { locationInExcel[$0] != "" }
            content = keptIndices.map { content[$0] }
            locationInExcel = keptIndices.map { locationInExcel[$0] }
            cellStyleId = keptIndices.map { $0 < cellStyleId.count ? cellStyleId[$0] : "" }
            cellFormulaXml = keptIndices.map { $0 < cellFormulaXml.count ? cellFormulaXml[$0] : "" }
            print("newcontent(col,row)",content)
            print("newExcellocation(col,row)",locationInExcel)
            
            
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            let rlt = serviceInstance.testRangeOperationsBox(fp: local_xlsx_file_path,content: content, locationInExcel:locationInExcel, styleIds: cellStyleId, formulaXmls: cellFormulaXml, deletedRowRange: (min: minRow, count: numberOfRowsToDelete) )
            finishSnapshotStep(before: undoBefore, succeeded: rlt == true)
            
            if rlt == nil{
                print("Something went wrong")
                return
            }
            remapPendingEdits { c, r in rowsToDelete.contains(r) ? nil : (c, r > minRow ? r - numberOfRowsToDelete : r) }
            
            f_calculated.removeAll()
            f_content.removeAll()
            content.removeAll()
            location.removeAll()
            f_location_alphabet.removeAll()

            //print("sheet changed",indexPath.item)
            stringboxText = ""

            print("go to file view")
            tempRangeSelected = []


            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
                // collectionViewCellSizeChanged=1 + clearing cswLocation/customSizedWidth
                // used to happen synchronously above, before this async hop -- that left
                // a window where the *ordinary* end-of-runloop UIKit layout pass (not
                // anything this code calls explicitly -- confirmed via
                // Thread.callStackSymbols: UICollectionView.layoutSubviews ->
                // CustomCollectionViewLayout.prepare()) could run first, while
                // cswLocation/diff_start_index were already cleared but not yet
                // repopulated. That pass saw collectionViewCellSizeChanged==1, did the
                // full rebuild with empty width/merge data, and consumed the flag --
                // so loadExcelSheet's own completion below (which runs after the
                // correct data is back) found the flag already spent and took the
                // cheap headers-only path, permanently locking in wrong cell widths
                // until something else (e.g. a sheet-tab tap) set the flag again.
                // Setting it here instead, immediately before loadExcelSheet, leaves no
                // such window.
                appd.collectionViewCellSizeChanged = 1
                appd.cswLocation.removeAll()
                appd.customSizedWidth.removeAll()
                appd.cshLocation.removeAll()
                appd.customSizedHeight.removeAll()

                //                self.present(targetViewController, animated: true, completion: nil)
                self.loadExcelSheet(idx: appd.wsSheetIndex, clearUndo: false){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                }
                
            }
        }
    }

    
    @objc func columnInsertOperation(){
        if isExcel {
            let undoBefore = beginSnapshotStep()
            takeDailyBackup(msg: "before_colInsert_")
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            let columnsToInsert = Set(tempRangeSelected.map { $0.item })
            let minCol = columnsToInsert.min() ?? 0
            let numberOfColsToInsert = columnsToInsert.count
            
            //use reversed to prevent causing index corruption
            for i in (0..<location.count).reversed() {
                let locComponents = location[i].split(separator: ",")
                guard locComponents.count == 2,
                      let col = Int(locComponents[0]),
                      let row = Int(locComponents[1]) else { continue }
                
                if col >= minCol {
                    let newCol = col + numberOfColsToInsert
                    location[i] = "\(newCol),\(row)"
                    invalidateLocationIndexCache()
                    let excelCol = ExcelHelper().GetExcelColumnName(columnNumber: newCol)
                    locationInExcel[i] = "\(excelCol)\(row)"
                }
                
                if !isExcel{
                    print("saved")
                    saveAsLocalJson(filename: "csv_sheet1")
                }
                
                //excel
                changeaffected.removeAll()
            }
            
            // content/locationInExcel must stay index-aligned --
            // testRangeOperationsBox zips them by index (for i in
            // 0..<locationInExcel.count { content[i] }). Filter as pairs off a
            // single shared index list so content, locationInExcel, and
            // cellStyleId/cellFormulaXml (which testRangeOperationsBox needs to
            // carry each cell's original style/formula through the rebuild)
            // always drop exactly the same indices instead of silently
            // desyncing (see the matching fix in service.swift's
            // testRangeOperationsBox/ExcelCell).
            //
            // Key off locationInExcel alone, not content -- only cells actually
            // being removed by this operation get their location cleared to ""
            // above; content=="" is also true for a cell this operation never
            // touched but that legitimately has no value (merge-region padding,
            // an individually bordered blank cell, a shared-formula follower
            // whose cached <v> is empty). Requiring content != "" here silently
            // dropped every such cell in the whole sheet on every range
            // operation -- confirmed: a 3-row merge's padding rows and a
            // shared-formula row vanished entirely after a column delete that
            // never touched them.
            let keptIndices = content.indices.filter { locationInExcel[$0] != "" }
            content = keptIndices.map { content[$0] }
            locationInExcel = keptIndices.map { locationInExcel[$0] }
            cellStyleId = keptIndices.map { $0 < cellStyleId.count ? cellStyleId[$0] : "" }
            cellFormulaXml = keptIndices.map { $0 < cellFormulaXml.count ? cellFormulaXml[$0] : "" }
            print("newcontent(col,row)",content)
            print("newExcellocation(col,row)",locationInExcel)
            
            
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            let rlt = serviceInstance.testRangeOperationsBox(fp: local_xlsx_file_path,content: content, locationInExcel:locationInExcel, styleIds: cellStyleId, formulaXmls: cellFormulaXml, insertedColumnRange: (min: minCol, count: numberOfColsToInsert) )
            finishSnapshotStep(before: undoBefore, succeeded: rlt == true)
            
            if rlt == nil{
                print("Something went wrong")
                return
            }
            remapPendingEdits { c, r in (c >= minCol ? c + numberOfColsToInsert : c, r) }
            
            f_calculated.removeAll()
            f_content.removeAll()
            content.removeAll()
            location.removeAll()
            f_location_alphabet.removeAll()

            //print("sheet changed",indexPath.item)
            stringboxText = ""

            print("go to file view")
            tempRangeSelected = []


            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
                // collectionViewCellSizeChanged=1 + clearing cswLocation/customSizedWidth
                // used to happen synchronously above, before this async hop -- that left
                // a window where the *ordinary* end-of-runloop UIKit layout pass (not
                // anything this code calls explicitly -- confirmed via
                // Thread.callStackSymbols: UICollectionView.layoutSubviews ->
                // CustomCollectionViewLayout.prepare()) could run first, while
                // cswLocation/diff_start_index were already cleared but not yet
                // repopulated. That pass saw collectionViewCellSizeChanged==1, did the
                // full rebuild with empty width/merge data, and consumed the flag --
                // so loadExcelSheet's own completion below (which runs after the
                // correct data is back) found the flag already spent and took the
                // cheap headers-only path, permanently locking in wrong cell widths
                // until something else (e.g. a sheet-tab tap) set the flag again.
                // Setting it here instead, immediately before loadExcelSheet, leaves no
                // such window.
                appd.collectionViewCellSizeChanged = 1
                appd.cswLocation.removeAll()
                appd.customSizedWidth.removeAll()
                appd.cshLocation.removeAll()
                appd.customSizedHeight.removeAll()

                //                self.present(targetViewController, animated: true, completion: nil)
                self.loadExcelSheet(idx: appd.wsSheetIndex, clearUndo: false){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                }
                
            }
        }
    }
    
    @objc func columnDeleteOperation() {
        if isExcel {
            let undoBefore = beginSnapshotStep()
            takeDailyBackup(msg: "before_colDel_")
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            let columnsToDelete = Set(tempRangeSelected.map { $0.item })
            let minCol = columnsToDelete.min() ?? 0
            let numberOfColsToDelete = columnsToDelete.count
            
            //use reversed to prevent causing index corruption
            for i in (0..<location.count).reversed() {
                let locComponents = location[i].split(separator: ",")
                guard locComponents.count == 2,
                      let col = Int(locComponents[0]),
                      let row = Int(locComponents[1]) else { continue }
                
                if columnsToDelete.contains(col) {
                    location[i] = ""
                    invalidateLocationIndexCache()
                    locationInExcel[i] = ""
                    content[i] = ""
                    tcolor[i] = ""
                    textsize[i] = ""
                    bgcolor[i] = ""
                } else if col > minCol {
                    let newCol = col - numberOfColsToDelete
                    location[i] = "\(newCol),\(row)"
                    invalidateLocationIndexCache()
                    let excelCol = ExcelHelper().GetExcelColumnName(columnNumber: newCol)
                    locationInExcel[i] = "\(excelCol)\(row)"//AB1,G12
                }
                
                if !isExcel{
                    print("saved")
                    saveAsLocalJson(filename: "csv_sheet1")
                }
                
                //excel
                changeaffected.removeAll()
            }
            
            // content/locationInExcel must stay index-aligned --
            // testRangeOperationsBox zips them by index (for i in
            // 0..<locationInExcel.count { content[i] }). Filter as pairs off a
            // single shared index list so content, locationInExcel, and
            // cellStyleId/cellFormulaXml (which testRangeOperationsBox needs to
            // carry each cell's original style/formula through the rebuild)
            // always drop exactly the same indices instead of silently
            // desyncing (see the matching fix in service.swift's
            // testRangeOperationsBox/ExcelCell).
            //
            // Key off locationInExcel alone, not content -- only cells actually
            // being removed by this operation get their location cleared to ""
            // above; content=="" is also true for a cell this operation never
            // touched but that legitimately has no value (merge-region padding,
            // an individually bordered blank cell, a shared-formula follower
            // whose cached <v> is empty). Requiring content != "" here silently
            // dropped every such cell in the whole sheet on every range
            // operation -- confirmed: a 3-row merge's padding rows and a
            // shared-formula row vanished entirely after a column delete that
            // never touched them.
            let keptIndices = content.indices.filter { locationInExcel[$0] != "" }
            content = keptIndices.map { content[$0] }
            locationInExcel = keptIndices.map { locationInExcel[$0] }
            cellStyleId = keptIndices.map { $0 < cellStyleId.count ? cellStyleId[$0] : "" }
            cellFormulaXml = keptIndices.map { $0 < cellFormulaXml.count ? cellFormulaXml[$0] : "" }
            print("newcontent(col,row)",content)
            print("newExcellocation(col,row)",locationInExcel)
            
            
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            let rlt = serviceInstance.testRangeOperationsBox(fp: local_xlsx_file_path,content: content, locationInExcel:locationInExcel, styleIds: cellStyleId, formulaXmls: cellFormulaXml, deletedColumnRange: (min: minCol, count: numberOfColsToDelete) )
            finishSnapshotStep(before: undoBefore, succeeded: rlt == true)
            
            if rlt == nil{
                print("Something went wrong")
                return
            }
            remapPendingEdits { c, r in columnsToDelete.contains(c) ? nil : (c > minCol ? c - numberOfColsToDelete : c, r) }
            
            f_calculated.removeAll()
            f_content.removeAll()
            content.removeAll()
            location.removeAll()
            f_location_alphabet.removeAll()

            //print("sheet changed",indexPath.item)
            stringboxText = ""

            print("go to file view")
            tempRangeSelected = []


            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
                // collectionViewCellSizeChanged=1 + clearing cswLocation/customSizedWidth
                // used to happen synchronously above, before this async hop -- that left
                // a window where the *ordinary* end-of-runloop UIKit layout pass (not
                // anything this code calls explicitly -- confirmed via
                // Thread.callStackSymbols: UICollectionView.layoutSubviews ->
                // CustomCollectionViewLayout.prepare()) could run first, while
                // cswLocation/diff_start_index were already cleared but not yet
                // repopulated. That pass saw collectionViewCellSizeChanged==1, did the
                // full rebuild with empty width/merge data, and consumed the flag --
                // so loadExcelSheet's own completion below (which runs after the
                // correct data is back) found the flag already spent and took the
                // cheap headers-only path, permanently locking in wrong cell widths
                // until something else (e.g. a sheet-tab tap) set the flag again.
                // Setting it here instead, immediately before loadExcelSheet, leaves no
                // such window.
                appd.collectionViewCellSizeChanged = 1
                appd.cswLocation.removeAll()
                appd.customSizedWidth.removeAll()
                appd.cshLocation.removeAll()
                appd.customSizedHeight.removeAll()

                //                self.present(targetViewController, animated: true, completion: nil)
                self.loadExcelSheet(idx: appd.wsSheetIndex, clearUndo: false){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                }
                
            }
        }
        backRS2(reload: false)
    }
    
    @objc func clearSelectedCellContent(){
        if isExcel {
            let undoBefore = beginSnapshotStep()
            takeDailyBackup(msg: "before_cellDel_")
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            
            for (i,each) in tempRangeSelected.enumerated() {
                let column = each.item
                let row = each.section
                //(column,row) location
                let locIndex = location.firstIndex(of: String(column)+","+String(row))
                if locIndex == nil{
                    continue
                }
                if !isExcel{
                    print("saved")
                    saveAsLocalJson(filename: "csv_sheet1")
                }
                
                //excel
                changeaffected.removeAll()
                
                
                if location.count > locIndex!{
                    location[locIndex!] = ""
                    invalidateLocationIndexCache()
                    locationInExcel[locIndex!] = ""
                    content[locIndex!] = ""
                    tcolor[locIndex!] = ""
                    textsize[locIndex!] = ""
                    bgcolor[locIndex!] = ""

                }

                let k = f_location.firstIndex(of: String(column)+","+String(row))
                if k != nil && f_calculated.count > k!{
                    f_calculated[k!] = ""
                    f_location_alphabet[k!] = ""
                    f_location[k!] = ""
                    invalidateFLocationIndexCache()
                }

                // Deferred write (see PendingXlsxChangeSet.swift), same as
                // excelEntry -- record the clear so it actually reaches the
                // xlsx at the next flush instead of only living in the
                // in-memory content/location arrays above.
                let excelCol = ExcelHelper().GetExcelColumnName(columnNumber: column)
                pendingXlsxChanges.record(sheetIndex: appd.wsSheetIndex, cellId: excelCol + String(row), content: "", calculatedValue: "")
            }
            updateUnsavedDataReminderVisibility()

            // content/locationInExcel must stay index-aligned --
            // testRangeOperationsBox zips them by index (for i in
            // 0..<locationInExcel.count { content[i] }). Filter as pairs off a
            // single shared index list so content, locationInExcel, and
            // cellStyleId/cellFormulaXml (which testRangeOperationsBox needs to
            // carry each cell's original style/formula through the rebuild)
            // always drop exactly the same indices instead of silently
            // desyncing (see the matching fix in service.swift's
            // testRangeOperationsBox/ExcelCell).
            //
            // Key off locationInExcel alone, not content -- only cells actually
            // being removed by this operation get their location cleared to ""
            // above; content=="" is also true for a cell this operation never
            // touched but that legitimately has no value (merge-region padding,
            // an individually bordered blank cell, a shared-formula follower
            // whose cached <v> is empty). Requiring content != "" here silently
            // dropped every such cell in the whole sheet on every range
            // operation -- confirmed: a 3-row merge's padding rows and a
            // shared-formula row vanished entirely after a column delete that
            // never touched them.
            let keptIndices = content.indices.filter { locationInExcel[$0] != "" }
            content = keptIndices.map { content[$0] }
            locationInExcel = keptIndices.map { locationInExcel[$0] }
            cellStyleId = keptIndices.map { $0 < cellStyleId.count ? cellStyleId[$0] : "" }
            cellFormulaXml = keptIndices.map { $0 < cellFormulaXml.count ? cellFormulaXml[$0] : "" }

            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            let rlt = serviceInstance.testRangeOperationsBox(fp: local_xlsx_file_path,content: content, locationInExcel:locationInExcel, styleIds: cellStyleId, formulaXmls: cellFormulaXml )
            finishSnapshotStep(before: undoBefore, succeeded: rlt == true)
            
            if rlt == nil{
                print("Something went wrong")
                return
            }
            
            f_calculated.removeAll()
            f_content.removeAll()
            content.removeAll()
            location.removeAll()
            f_location_alphabet.removeAll()

            //print("sheet changed",indexPath.item)
            stringboxText = ""

            print("go to file view")
            tempRangeSelected = []


            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
                // collectionViewCellSizeChanged=1 + clearing cswLocation/customSizedWidth
                // used to happen synchronously above, before this async hop -- that left
                // a window where the *ordinary* end-of-runloop UIKit layout pass (not
                // anything this code calls explicitly -- confirmed via
                // Thread.callStackSymbols: UICollectionView.layoutSubviews ->
                // CustomCollectionViewLayout.prepare()) could run first, while
                // cswLocation/diff_start_index were already cleared but not yet
                // repopulated. That pass saw collectionViewCellSizeChanged==1, did the
                // full rebuild with empty width/merge data, and consumed the flag --
                // so loadExcelSheet's own completion below (which runs after the
                // correct data is back) found the flag already spent and took the
                // cheap headers-only path, permanently locking in wrong cell widths
                // until something else (e.g. a sheet-tab tap) set the flag again.
                // Setting it here instead, immediately before loadExcelSheet, leaves no
                // such window.
                appd.collectionViewCellSizeChanged = 1
                appd.cswLocation.removeAll()
                appd.customSizedWidth.removeAll()
                appd.cshLocation.removeAll()
                appd.customSizedHeight.removeAll()

                //                self.present(targetViewController, animated: true, completion: nil)
                self.loadExcelSheet(idx: appd.wsSheetIndex, clearUndo: false){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                }
                
            }
        }
    }

    // Values copied by the range panel's Copy button, as offsets from the copied
    // range's top-left; Paste writes them at the selected cell. Kept for the
    // session so the same block can be pasted more than once.
    var rangeCopyBuffer: [CopiedCell] = []
    // Where the copied block came from: formulas shift by (destination - origin),
    // and style indices are only meaningful inside the same workbook.
    var rangeCopyOrigin = (col: 0, row: 0)
    var rangeCopySourcePath = ""

    @objc func copySelectedCellContent() {
        guard isExcel, !tempRangeSelected.isEmpty else { return }
        // tempRangeSelected holds display sections (possibly filter-
        // compacted) -- translate to real rows before touching
        // content/location, which are keyed by real row.
        let realRangeSelected = tempRangeSelected.map {
            IndexPath(item: $0.item, section: realRow(forDisplaySection: $0.section))
        }

        //find copy origin point(left top)
        let minCol = realRangeSelected.map { $0.item }.min() ?? 0
        let minRow = realRangeSelected.map { $0.section }.min() ?? 0

        // 🎨 edits only reach cellStyleId when flushed -- copy the formatting the cells show.
        if pendingStyleChanges.isDirty { _ = flushPendingXlsxChangesIfNeeded() }

        var buffer: [CopiedCell] = []
        for each in realRangeSelected {
            if let idx = locationIndex(for: "\(each.item),\(each.section)") {
                let raw = content[idx]
                var shown = raw
                if raw.hasPrefix("="), let k = fLocationIndex(for: location[idx]), k < f_calculated.count {
                    shown = f_calculated[k]
                }
                buffer.append(CopiedCell(colOffset: each.item - minCol, rowOffset: each.section - minRow,
                                         content: raw, value: shown,
                                         styleId: idx < cellStyleId.count ? cellStyleId[idx] : ""))
            }
        }
        guard !buffer.isEmpty else { return }
        rangeCopyBuffer = buffer
        rangeCopyOrigin = (col: minCol, row: minRow)
        rangeCopySourcePath = local_xlsx_file_path
        // Panel stays open: tap the destination cell, then Paste.
        rsview?.copyandpaste.setTitle(PanelStrings.copied(buffer.count), for: .normal)
        rsview?.paste.isEnabled = true
    }

    @objc func pasteCopiedCellContent() {
        if isExcel && currentindex != nil && !rangeCopyBuffer.isEmpty {
            let ecol = ExcelHelper().GetExcelColumnName(columnNumber: currentindex.item)
            let alert = UIAlertController(
                title: PanelStrings.paste,
                message: PanelStrings.pasteConfirm(count: rangeCopyBuffer.count, cell: ecol + String(realRow(forDisplaySection: currentindex.section))),
                preferredStyle: .alert
            )
            
            // Formatting can only travel within the workbook it was copied from
            // (style indices point into that file's styles.xml).
            let sameFile = self.rangeCopySourcePath == self.local_xlsx_file_path
            alert.addAction(UIAlertAction(title: PanelStrings.paste, style: .default) { _ in self.performPaste(mode: .all) })
            alert.addAction(UIAlertAction(title: PanelStrings.pasteValuesOnly, style: .default) { _ in self.performPaste(mode: .values) })
            if sameFile {
                alert.addAction(UIAlertAction(title: PanelStrings.pasteFormattingOnly, style: .default) { _ in self.performPaste(mode: .formatting) })
            }
            alert.addAction(UIAlertAction(title: PanelStrings.cancel, style: .cancel))
            self.present(alert, animated: true)
        }
        backRS2(reload: false)
    }

    private func performPaste(mode: PasteMode) {
        // Paste rewrites the sheet from disk: unsaved edits must be in the file
        // first, or they'd be re-applied over the pasted cells later.
        guard self.flushPendingXlsxChangesIfNeeded() else {
            let failed = UIAlertController(title: nil, message: PanelStrings.pasteFailed, preferredStyle: .alert)
            failed.addAction(UIAlertAction(title: "OK", style: .default))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.present(failed, animated: true) }
            return
        }
        let undoBefore = self.beginSnapshotStep()
        self.takeDailyBackup(msg: "before_copyPaste_")
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
        appd.wsSheetIndex = sheetIdx!
        print("wsSheetIndex",appd.wsSheetIndex)


        //find paste origin point
        let destBaseCol = self.currentindex.item
        let destBaseRow = self.realRow(forDisplaySection: self.currentindex.section)

        var locationIndex: [String: Int] = [:]
        locationIndex.reserveCapacity(self.location.count)
        for (idx, loc) in self.location.enumerated() {
            if locationIndex[loc] == nil {
                locationIndex[loc] = idx
            }
        }

        let copyBuffer = self.rangeCopyBuffer

        //start copying
        let sameFile = self.rangeCopySourcePath == self.local_xlsx_file_path
        let dCol = destBaseCol - self.rangeCopyOrigin.col
        let dRow = destBaseRow - self.rangeCopyOrigin.row
        for item in copyBuffer {
            let destCol = destBaseCol + item.colOffset
            let destRow = destBaseRow + item.rowOffset
            let destLocStr = "\(destCol),\(destRow)"

            // nil = leave the destination's contents / formatting as they are.
            let newContent: String?
            switch mode {
            case .all:
                newContent = item.content.hasPrefix("=")
                    ? "=" + FormulaShift.shift(String(item.content.dropFirst()), dCol: dCol, dRow: dRow)
                    : item.content
            case .values:
                // "error" is the app's own display marker, not a value: leave the
                // destination alone rather than write the word into the file.
                newContent = (item.content.hasPrefix("=") && FormulaResult.isAppError(item.value)) ? nil : item.value
            case .formatting:
                newContent = nil
            }
            let newStyle: String? = (mode != .values && sameFile) ? item.styleId : nil

            if let existingIdx = locationIndex[destLocStr] {
                if let c = newContent {
                    self.content[existingIdx] = c
                    // The pasted value supersedes whatever formula was
                    // here before -- see the matching fix in
                    // reapplyPendingXlsxChanges for why a stale
                    // preserved fragment can't be left in place.
                    if existingIdx < self.cellFormulaXml.count {
                        self.cellFormulaXml[existingIdx] = ""
                    }
                }
                if let st = newStyle, existingIdx < self.cellStyleId.count {
                    self.cellStyleId[existingIdx] = st
                }
            } else {
                // Nothing to write into an empty cell for a format-less formatting paste.
                if newContent == nil && (newStyle ?? "").isEmpty { continue }
                locationIndex[destLocStr] = self.location.count
                self.location.append(destLocStr)
                self.content.append(newContent ?? "")
                self.textsize.append("10")
                self.tcolor.append("black")
                self.bgcolor.append("white")
                let excelCol = ExcelHelper().GetExcelColumnName(columnNumber: destCol)
                self.locationInExcel.append("\(excelCol)\(destRow)")
                self.cellStyleId.append(newStyle ?? "")
                self.cellFormulaXml.append("")
            }
        }

        let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
        let rlt = serviceInstance.testRangeOperationsBox(fp: self.local_xlsx_file_path,content: self.content, locationInExcel:self.locationInExcel, styleIds: self.cellStyleId, formulaXmls: self.cellFormulaXml )
        self.finishSnapshotStep(before: undoBefore, succeeded: rlt == true)
        
        // nil = exception, false = the sheet rewrite failed. Either
        // way the file on disk is unchanged, so fall through to the
        // reload below: it puts the grid back in step with the file
        // (content was already mutated above) instead of leaving
        // values on screen that were never saved.
        if rlt != true {
            let failed = UIAlertController(title: nil, message: PanelStrings.pasteFailed, preferredStyle: .alert)
            failed.addAction(UIAlertAction(title: "OK", style: .default))
            // This handler runs while the confirm alert is still
            // dismissing; presenting immediately would be dropped.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.present(failed, animated: true)
            }
        }
        
        self.f_calculated.removeAll()
        self.f_content.removeAll()
        self.content.removeAll()
        self.location.removeAll()
        self.f_location_alphabet.removeAll()

        //print("sheet changed",indexPath.item)
        self.stringboxText = ""

        print("go to file view")
        self.tempRangeSelected = []


        // Present the target view controller after LoadingFileController's view has appeared
        DispatchQueue.main.async {
            // See matching comment on the row/col insert-delete operations --
            // setting collectionViewCellSizeChanged=1 and clearing
            // cswLocation/customSizedWidth here, right before loadExcelSheet,
            // rather than synchronously above, avoids the ordinary UIKit
            // layout pass consuming the flag early with not-yet-repopulated
            // width/merge data.
            appd.collectionViewCellSizeChanged = 1
            appd.cswLocation.removeAll()
            appd.customSizedWidth.removeAll()
            appd.cshLocation.removeAll()
            appd.customSizedHeight.removeAll()

            //                self.present(targetViewController, animated: true, completion: nil)
            self.loadExcelSheet(idx: appd.wsSheetIndex, clearUndo: false){
                // Assuming `collectionView` is your UICollectionView instance
                if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                    customLayout.resetCellAttrsDictionaryItemZindex()
                    customLayout.prepare()
                    customLayout.invalidateLayout() // Call the method on the instance
                    self.myCollectionView.reloadData()
                } else {
                    print("CustomCollectionViewLayout is not set as the current layout")
                }
            }
            
        }
        
    }
    
    @objc func fillDateInSelectedCellContent(direction:Int ) {
        var filledStyleIds = [String: String]()  // posKey -> cellStyleId before the fill
        guard let firstIndexPath = tempRangeSelected.first,
              let firstIdx = location.firstIndex(of: "\(firstIndexPath.item),\(firstIndexPath.section)") else { return }
        
        let baseDateString = content[firstIdx] // "2026/03/01"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd"
        
        guard let startDate = formatter.date(from: baseDateString) else { return }
        let calendar = Calendar.current

        // Sort selected range from top left
        let sortedSelection = tempRangeSelected.sorted {
            $0.section == $1.section ? $0.item < $1.item : $0.section < $1.section
        }

        var excelIndice = [String]()
        var generatedDates = [String]()

        // No longer skipping the last item here -- that was compensating
        // for handlePanGesture's .ended case duplicating the final cell,
        // which is now fixed at the source (see its duplicate guard). With
        // that fixed, sortedSelection has no phantom extra entry and every
        // real cell in the drag, including the last one, should get filled.
        for (i, each) in sortedSelection.enumerated() {
            let column = each.item
            let row = each.section
            let posKey = "\(column),\(row)"
            
            if let nextDate = calendar.date(byAdding: .day, value: i, to: startDate) {
                let nextDateString = formatter.string(from: nextDate)
                generatedDates.append(nextDateString)
            }

            if let j = location.firstIndex(of: posKey) {
                if j < cellStyleId.count { filledStyleIds[posKey] = cellStyleId[j] }
                // locationInExcel is never populated for CSV (initExcelLocation()
                // is skipped there), so indexing/removing from it here crashed
                // ("Index out of range") the moment location's real index
                // exceeded locationInExcel's stale/empty size -- e.g. dragging a
                // "=..." fill on a large CSV. excelIndice's values are never read
                // below either way (only its count), so track presence with
                // posKey instead for CSV.
                if !isCSV {
                    excelIndice.append(locationInExcel[j])
                    locationInExcel.remove(at: j)
                } else {
                    excelIndice.append(posKey)
                }

                location.remove(at: j)
                content.remove(at: j)
                tcolor.remove(at: j)
                textsize.remove(at: j)
                bgcolor.remove(at: j)
                // Index-aligned with location; leaving these behind shifted every
                // later cell's style (fonts/bold/colours showed up on random cells)
                // once virtual_input re-appended the filled cells at the end.
                if j < cellStyleId.count { cellStyleId.remove(at: j) }
                if j < cellFormulaXml.count { cellFormulaXml.remove(at: j) }
            }

            if let k = f_location.firstIndex(of: posKey) {
                f_calculated.remove(at: k)
                f_location_alphabet.remove(at: k)
                f_location.remove(at: k)
            }
        }

        if excelIndice.count > 0 {
            var sourceStr = generatedDates.joined(separator: ":")
            if sourceStr != "" {
                if direction == 0{
                    down_bool = true
                    sourceStr += "↓"
                    
                }else{
                    right_bool = true
                    sourceStr += "→"
                }
                virtual_input(source:sourceStr, cellId: getIndexlabel())//the red text on the left top
            }
            
        }

        if !isExcel {
            saveAsLocalJson(filename: "csv_sheet1")
        }

        if !isCSV {
            calculatormode_update_main()
        }
        // The fill removed cells and virtual_input re-appended them at the end,
        // so the position-indexed cellBold/cellItalic/cellFontName/... arrays are
        // stale (the next cell showed its neighbour's italic). Give each filled
        // cell back its file style, then rebuild them all.
        for (posKey, styleId) in filledStyleIds {
            if let i = locationIndex(for: posKey), i < cellStyleId.count, cellStyleId[i].isEmpty {
                cellStyleId[i] = styleId
            }
        }
        resolveCellStyles()
        myCollectionView.reloadData()
        backRS2()
    }

    @objc func fillFunctionInSelectedCellContent(direction: Int) {
        var filledStyleIds = [String: String]()  // posKey -> cellStyleId before the fill
        guard let firstIndexPath = tempRangeSelected.sorted(by: { $0.section == $1.section ? $0.item < $1.item : $0.section < $1.section }).first,
              let firstIdx = location.firstIndex(of: "\(firstIndexPath.item),\(firstIndexPath.section)") else { return }
        
        let baseFormula = content[firstIdx] //"=A3+1"
        let sortedSelection = tempRangeSelected.sorted { (a, b) -> Bool in
            if direction == 0 {
                return a.item == b.item ? a.section < b.section : a.item < b.item
            } else {
                return a.section == b.section ? a.item < b.item : a.section < b.section
            }
        }

        var generatedFormulas = [String]()

        // No longer skipping the last item here -- see the matching note
        // in fillDateInSelectedCellContent above.
        for each in sortedSelection {
            let posKey = "\(each.item),\(each.section)"

            let colOffset = each.item - firstIndexPath.item
            let rowOffset = each.section - firstIndexPath.section
            let newFormula = shiftFormula(baseFormula, colOffset: colOffset, rowOffset: rowOffset)
            generatedFormulas.append(newFormula)

            if let j = location.firstIndex(of: posKey) {
                if j < cellStyleId.count { filledStyleIds[posKey] = cellStyleId[j] }
                // locationInExcel is never populated for CSV (initExcelLocation()
                // is skipped there) -- removing from it here crashed ("Index out
                // of range") the moment location's real index exceeded
                // locationInExcel's stale/empty size, e.g. dragging a "=..."
                // formula fill on a large CSV. The values collected here were
                // never read anywhere below (dead code, confirmed via grep), so
                // just drop this array entirely rather than guard a no-op.
                if !isCSV {
                    locationInExcel.remove(at: j)
                }

                location.remove(at: j)
                content.remove(at: j)
                tcolor.remove(at: j)
                textsize.remove(at: j)
                bgcolor.remove(at: j)
                // Index-aligned with location; leaving these behind shifted every
                // later cell's style (fonts/bold/colours showed up on random cells)
                // once virtual_input re-appended the filled cells at the end.
                if j < cellStyleId.count { cellStyleId.remove(at: j) }
                if j < cellFormulaXml.count { cellFormulaXml.remove(at: j) }
            }
            
            if let k = f_location.firstIndex(of: posKey) {
                f_calculated.remove(at: k)
                f_location_alphabet.remove(at: k)
                f_location.remove(at: k)
            }
        }


        for (i, eachFormula) in generatedFormulas.enumerated() {
            let targetIndexPath = sortedSelection[i]
        
            cursor = "\(targetIndexPath.item),\(targetIndexPath.section)"
            
            down_bool = false
            right_bool = false
            
            let colName = ExcelHelper().GetExcelColumnName(columnNumber: targetIndexPath.item)
            virtual_input(source: eachFormula, cellId: colName + String(targetIndexPath.section))
        }
            
            
        

        if !isExcel { saveAsLocalJson(filename: "csv_sheet1") }
        if !isCSV {
            calculatormode_update_main()
        }
        // The fill removed cells and virtual_input re-appended them at the end,
        // so the position-indexed cellBold/cellItalic/cellFontName/... arrays are
        // stale (the next cell showed its neighbour's italic). Give each filled
        // cell back its file style, then rebuild them all.
        for (posKey, styleId) in filledStyleIds {
            if let i = locationIndex(for: posKey), i < cellStyleId.count, cellStyleId[i].isEmpty {
                cellStyleId[i] = styleId
            }
        }
        resolveCellStyles()
        myCollectionView.reloadData()
        backRS2()
    }

    func shiftFormula(_ formula: String, colOffset: Int, rowOffset: Int) -> String {
        // セル番地（例: A1, B10, AA100）にマッチする正規表現
        // caseInsensitive -- a formula typed/stored with lowercase letters
        // (e.g. "=c4*5", no autocapitalization forces uppercase) would
        // otherwise silently fail to match at all here and never shift.
        // excelColumnToIndex() already uppercases internally and
        // indexToExcelColumn() always outputs uppercase, so matching
        // case-insensitively is enough -- no other normalization needed.
        let pattern = "([A-Z]+)([0-9]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return formula }
        
        let nsString = formula as NSString
        var offsetFormula = formula
        
        //reverse to prevent index corruption
        let matches = regex.matches(in: formula, options: [], range: NSRange(location: 0, length: nsString.length)).reversed()
        
        for match in matches {
            let colRange = match.range(at: 1)
            let rowRange = match.range(at: 2)
            
            let colStr = nsString.substring(with: colRange)
            let rowStr = nsString.substring(with: rowRange)
            
            if let rowInt = Int(rowStr) {
                let newRow = rowInt + rowOffset
                let colInt = excelColumnToIndex(colStr)
                let newColStr = indexToExcelColumn(colInt + colOffset)
                
                let newReference = "\(newColStr)\(newRow)"
                offsetFormula = (offsetFormula as NSString).replacingCharacters(in: match.range, with: newReference)
            }
        }
        return offsetFormula
    }

    func excelColumnToIndex(_ col: String) -> Int {
        var result = 0
        for char in col.uppercased().unicodeScalars {
            result = result * 26 + Int(char.value - 64)
        }
        return result
    }

    func indexToExcelColumn(_ index: Int) -> String {
        var n = index
        var result = ""
        while n > 0 {
            let remainder = (n - 1) % 26
            result = String(UnicodeScalar(65 + remainder)!) + result
            n = (n - 1) / 26
        }
        return result
    }

    
    // Function to increment the row of an Excel-style cell reference by a given volume
    func incrementRow(for cell: String, incrementVolume: Int) -> String {
        let parsedCol = ExcelHelper().alphabetOnlyString(text:cell)
        let rowNumber = ExcelHelper().numberOnlyString(text: cell)
        return parsedCol + String((Int(rowNumber) ?? 0)+incrementVolume)
    }

    // Function to increment the column of an Excel-style cell reference by a given volume
    func incrementColumn(for cell: String, incrementVolume: Int) -> String {
        let parsedCol = ExcelHelper().alphabetOnlyString(text:cell)
        let rowNumber = ExcelHelper().numberOnlyString(text: cell)
        // Convert the column letters to an integer, increment, and convert back to letters
        let incrementedColumn = incrementColumnLetters(parsedCol, incrementVolume: incrementVolume)
        return incrementedColumn + rowNumber
    }

    // Function to handle column incrementation by a given volume (e.g., "A" -> "B", "Z" -> "AA", etc.)
    func incrementColumnLetters(_ column: String, incrementVolume: Int) -> String {
        let parsedIntCol = ExcelHelper().columnToInt(ExcelHelper().alphabetOnlyString(text:column)) ?? 0
        let letters = GetExcelColumnName(columnNumber: parsedIntCol+incrementVolume)
        let number = ExcelHelper().numberOnlyString(text: column)
        return letters+number
    }

    // Function to increment an array of cell references by a given volume, either in rows or columns
    func incrementCells(in cells: [String], isIncrementRow: Bool, incrementVolume: Int) -> [String] {
        return cells.map { cell in
            if isIncrementRow {
                return incrementRow(for: cell, incrementVolume: incrementVolume)
            } else {
                return incrementColumn(for: cell, incrementVolume: incrementVolume)
            }
        }
    }


    
    //the end of viewdidload
    // viewDidLoad sets bannerview.isHidden = true before load(_:) even starts
    // (so a slow/failed request never flashes an empty frame) -- these are
    // the only two places that ever flip it back, so without them the banner
    // stays hidden forever even on a successful load. Re-enabled 2026-08-16;
    // updated from the stale GADBannerView parameter type (pre-rename SDK
    // naming) to BannerView, matching bannerview's own declared type and the
    // Google-Mobile-Ads-SDK 13.6.0 header's NS_SWIFT_NAME(BannerViewDelegate).
    func bannerViewDidReceiveAd(_ bannerView: BannerView) {
        bannerview.isHidden = false
        print("bannerViewDidReceiveAd")
    }

    func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
        bannerview.isHidden = true
        print("bannerView:didFailToReceiveAdWithError: \(error.localizedDescription)")
    }
    
    func getRootDocumentsDirectory() -> URL {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }
    
    func initExcelLocation(){
        //updating locationInExcel(is content already loaded at here?)
        locationInExcel.removeAll()
        locationInExcel.reserveCapacity(location.count)
        // One split reused for both column/row instead of two separate
        // components(separatedBy:) calls per cell (each re-splits the whole
        // string) -- halves the splitting cost across 1.4M+ cells on a large sheet.
        for i in 0..<location.count{
            let parts = location[i].components(separatedBy: ",")
            if let colStr = parts.first, let colInt = Int(colStr), let rowStr = parts.last {
                let column = getExcelColumnName(columnNumber: colInt)
                locationInExcel.append(column + rowStr)
            }
        }
    }
    
    
    func initString() {
        
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        COLUMNSIZE = appd.DEFAULT_COLUMN_NUMBER
        ROWSIZE = appd.DEFAULT_ROW_NUMBER
        
        
        let appheight = UserDefaults.standard
        appheight.set(COLUMNSIZE, forKey: "NEWCsize")
        appheight.synchronize()
        
        let appheight2 = UserDefaults.standard
        appheight2.set(ROWSIZE, forKey: "NEWRsize")
        appheight2.synchronize()
        
    }
    
    
    
    @objc func restore()
    {
        //It's now restoreing.
        (content,location,COLUMNSIZE,ROWSIZE) = fontcolorClass.outValues()
        myCollectionView.reloadData()
        
    }
    
    
    
    
    
    
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {   //delegate method
        print("return")
        textField.resignFirstResponder()
        return true
    }
    
    
    //http://stackoverflow.com/questions/35782218/swift-how-to-make-mfmailcomposeviewcontroller-disappear
    func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
        controller.dismiss(animated: true)
    }
    
    
    //http://stackoverflow.com/questions/32851720/how-to-remove-special-characters-from-string-in-swift-2
    func removeSpecialCharsFromString(_ text: String) -> String {
        let okayChars : Set<Character> =
            Set("1234567890-.")
        return String(text.filter {okayChars.contains($0) })
    }
    
    func removeSpecialCharsFromStringOprators(_ text: String) -> String {
        let okayChars : Set<Character> =
            Set("MaximnSuAvg%^×÷")
        return String(text.filter {okayChars.contains($0) })
    }
    
    
    
    //http://code-examples-ja.hateblo.jp/entry/2016/09/21/Swift3
    func CGRectMake(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        return CGRect(x: x, y: y, width: width, height: height)
    }
    
    
    
    
    @IBAction func show2(_ sender: AnyObject) {
        
        if customview2 != nil{
            
            customview2.removeFromSuperview()
        }
        
        switch tag_int {
        case 0:
            customview2 = Customview2(frame: CGRect(x:5,y:50, width: 285,height: 275))
            break
        case 1:
            customview2 = Customview2(frame: CGRect(x:5,y:50, width: 285,height: 275))
            break
        case 2:
            customview2 = Customview2(frame: CGRect(x:5,y:50, width: 285,height: 275))
            break
        case 3:
            customview2 = Customview2(frame: CGRect(x:5,y:10, width: 285,height: 275))
            break
        case 4:
            customview2 = Customview2(frame: CGRect(x:5,y:200, width: 285,height: 275))
            break
        case 5:
            customview2 = Customview2(frame: CGRect(x:5,y:190, width: 285,height: 275))
            break
            
            
            
            
            
        default:
            customview2 = Customview2(frame: CGRect(x:5,y:150, width: 285,height: 275))
            break
            
        }
        
        
        
        
        customview2.layer.borderWidth = 1
        
        customview2.layer.cornerRadius = 8;
        
        
        customview2.layer.borderColor = UIColor.black.cgColor
        
        customview2.back.addTarget(self, action: #selector(ViewController.back2(_:)), for: UIControl.Event.touchUpInside)

        // Import, same as Form Fill's menu (hidden here from d4578b8 until
        // 2026-12-04). icloudview -> iCloudViewController with
        // isFileFillMode false imports into Spreadsheet's own
        // initialXLSX.xlsx and lands back in this mode.
        customview2.localLoad.addTarget(self, action: #selector(ViewController.icloudview(_:)), for: UIControl.Event.touchUpInside)
        
        customview2.filefillmode.addTarget(self, action: #selector(ViewController.moveToHome), for: UIControl.Event.touchUpInside)
        
        
        customview2.reset.addTarget(self, action: #selector(ViewController.resetSheet(_:)), for: UIControl.Event.touchUpInside)
        
        customview2.emailButton.addTarget(self, action: #selector(ViewController.excelEmail), for: UIControl.Event.touchUpInside)
        
        customview2.savefile.addTarget(self, action: #selector(ViewController.filesave), for: UIControl.Event.touchUpInside)
        
        customview2.localSave.addTarget(self, action: #selector(ViewController.loadCreditview), for: UIControl.Event.touchUpInside)
        
        customview2.backups.addTarget(self, action: #selector(ViewController.moveToBackupsView), for: UIControl.Event.touchUpInside)
        
        self.view.addSubview(customview2)
    }
    
    @objc func moveToHome(){
        let storyboard = UIStoryboard(name: "Main", bundle: nil)
        let targetViewController = storyboard.instantiateViewController(withIdentifier: "Home") as! HomeController

        // This screen was reached via HomeController.present(...), a real modal
        // presentation -- presenter and presented view controller hold each other
        // strongly. Swapping window.rootViewController directly (without dismissing
        // first) only drops the window's reference; the old HomeController and this
        // VC keep each other alive forever, leaking both plus everything retained
        // (e.g. CustomCollectionViewLayout's full cellAttrsDictionary). dismiss()
        // as fire-and-forget cleanup to break that pair -- deliberately NOT nesting
        // the root swap inside its completion, since when this VC was instead
        // reached via another moveToX root swap (no presentation involved) there is
        // nothing to dismiss and the completion handler firing in that case isn't
        // something to depend on; the swap below always runs regardless.
        self.dismiss(animated: false, completion: nil)
        if let window = UIApplication.shared.windows.first(where: { $0.isKeyWindow }) {
            window.rootViewController = targetViewController
            UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve, animations: nil, completion: nil)
        }

    }

    @objc func moveToFilefill(){

        self.customview2.removeFromSuperview()

        // No copy step -- FileFillViewController manages its own "_ff" working file
        // independently (see its viewDidLoad, which seeds initialXLSX_ff.xlsx from the
        // bundled template when it doesn't exist yet, and moveToNormal() deletes it on
        // the way out). Clear both the shared handoff field (which FileFillViewController
        // actually reads) and this instance's own copy, so FF mode never inherits and
        // live-edits whatever file ViewController currently has open.
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        appd.imported_xlsx_file_path = ""
        local_xlsx_file_path = ""

        let storyboard = UIStoryboard(name: "Main", bundle: nil)
        let targetViewController = storyboard.instantiateViewController(withIdentifier: "Filefill") as! FileFillViewController

        // See moveToHome() above for why dismiss() runs as fire-and-forget cleanup
        // rather than gating the root swap on its completion firing.
        self.dismiss(animated: false, completion: nil)
        if let window = UIApplication.shared.windows.first(where: { $0.isKeyWindow }) {
            window.rootViewController = targetViewController
            UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve, animations: nil, completion: nil)
        }

    }

    @objc func moveToPlayground(){

        self.customview2.removeFromSuperview()

        // Playground has no dedicated working file of its own and reads the shared appd
        // field directly, so it needs ViewController's current file handed to it explicitly
        // here -- ViewController no longer keeps that field in sync as a side effect of its
        // own read/writes (see local_xlsx_file_path above).
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        appd.imported_xlsx_file_path = local_xlsx_file_path

        let storyboard = UIStoryboard(name: "Main", bundle: nil)
        let targetViewController = storyboard.instantiateViewController(withIdentifier: "StartLine2") as! PlaygroundViewController

        // See moveToHome() above for why dismiss() runs as fire-and-forget cleanup
        // rather than gating the root swap on its completion firing.
        self.dismiss(animated: false, completion: nil)
        if let window = UIApplication.shared.windows.first(where: { $0.isKeyWindow }) {
            window.rootViewController = targetViewController
            UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve, animations: nil, completion: nil)
        }

    }
    
    //create excel todo
    @objc func createxlsxSheet(){
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        excelAddSheet()
        if customview2 != nil{
            customview2.removeFromSuperview()
        }
    }
    
    @objc func deletexlsxSheet(){
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        excelDeleteSheet()
        if customview2 != nil{
            customview2.removeFromSuperview()
        }
    }
    
    @objc func moveToBackupsView(){
        let targetViewController = self.storyboard!.instantiateViewController( withIdentifier: "Backups" ) as! BackupTableViewController
        targetViewController.modalPresentationStyle = .fullScreen
        targetViewController.onRestoreComplete = { [weak self] in
            self?.reloadAfterRestore()
        }
        present(targetViewController, animated: true, completion: nil)
        if customview2 != nil{
            customview2.removeFromSuperview()
        }
    }

    // Called via BackupTableViewController's onRestoreComplete after a Restore
    // action updates appd.imported_xlsx_file_path_ss (xlsx) or clears it +
    // writes the csv_sheet1 JSON sidecar (csv) and dismisses back to this
    // same, already-presented instance -- reloads the newly-restored file in
    // place instead of BackupTableViewController constructing an entirely new
    // ViewController and swapping window.rootViewController, which needed
    // both the old (already fully loaded) and new instances resident in
    // memory at once and was confirmed to cause an OOM crash on the 100k-row
    // test file. Mirrors the reset-then-loadExcelSheet pattern already used
    // for an ordinary sheet-tab switch (see the tab-tap handler above), just
    // for a different file's worth of data instead of a different sheet
    // within the same file. Claims imported_xlsx_file_path_ss into
    // local_xlsx_file_path the same way viewDidLoad does, since loadExcelSheet
    // here reads local_xlsx_file_path, not the appd field directly.
    func reloadAfterRestore() {
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate

        local_xlsx_file_path = appd.imported_xlsx_file_path_ss
        appd.imported_xlsx_file_path_ss = ""

        isExcel = !local_xlsx_file_path.isEmpty
        isCSV = !isExcel
        pendingXlsxChanges.clear()
        pendingStyleChanges.clear()
        updateUnsavedDataReminderVisibility()
        columnFilters.removeAll()
        filteredOutRows.removeAll()
        columnDateFilters.removeAll()
        appd.rowFilterActive = false
        appd.visibleRows = []

        appd.collectionViewCellSizeChanged = 1
        appd.cswLocation.removeAll()
        appd.customSizedWidth.removeAll()
        appd.cshLocation.removeAll()
        appd.customSizedHeight.removeAll()

        f_calculated.removeAll()
        f_content.removeAll()
        content.removeAll()
        location.removeAll()
        f_location_alphabet.removeAll()
        stringboxText = ""

        // isExcelSheetData assigns these straight from a freshly-decoded
        // sheet1Json (e.g. "textsize = sheet1Json.fontsize") -- the decode
        // itself builds the whole new array (up to ~1.4M entries) before that
        // assignment runs. On a brand-new VC instance these start out empty,
        // so the old restore path (which always built a fresh VC) never paid
        // for both copies at once. Now that this same instance is reused,
        // failing to clear these first meant the OLD file's full-size arrays
        // stayed resident right through the NEW file's decode -- doubling
        // peak memory for every one of these arrays simultaneously, which is
        // exactly the kind of spike that would surge/crash on a 100k-row file.
        cellStyleId.removeAll()
        textsize.removeAll()
        bgcolor.removeAll()
        tcolor.removeAll()
        f_location.removeAll()
        // Appended to unconditionally on every loadExcelSheet call (never
        // cleared anywhere), so it grows by COLUMNSIZE entries on every
        // restore/tab-switch. Small per-call, but there's no reason to keep
        // the previous file's column-letter cache around either.
        columnNames.removeAll()

        // Restoring a different file entirely -- always start at sheet 1
        // rather than whatever sheet the previous file happened to have
        // selected, which might not even exist in the new workbook.
        appd.wsSheetIndex = 1

        loadExcelSheet(idx: appd.wsSheetIndex) { [weak self] in
            guard let self = self else { return }
            if let matchIndex = appd.sheetNameIds.firstIndex(of: String(appd.wsSheetIndex)) {
                self.currentFileNameCollectionViewIdx = IndexPath(item: matchIndex, section: 0)
            }
            self.FileCollectionView.reloadData()
            self.myCollectionView.reloadData()
        }
    }
    
    @objc func filterEmptyContent(){
        var filterContent = [String]()
        var filterLocation = [String]()
        var filterFontSize = [String]()
        var filterFontColor = [String]()
        var filterBgColor = [String]()
        // cellStyleId is loaded from the saved sheet JSON in the same order/length as
        // location/content (see ExcelHelper.readExcel2), but only when a fresh import
        // populated it -- guard against a shorter/absent array from an older save.
        let hasStyleId = cellStyleId.count == content.count
        var filterStyleId = [String]()
        // Same reasoning as cellStyleId above -- guard a shorter/absent array.
        let hasFormulaXml = cellFormulaXml.count == content.count
        var filterFormulaXml = [String]()
        for i in 0..<content.count {
            let check = content[i].replacingOccurrences(of: " ", with: "")
            // A blank-content cell still needs to survive here if it carries a
            // style (merge-region padding, an individually bordered blank cell)
            // or a preserved formula fragment (a shared-formula follower whose
            // cached <v> is empty) -- content alone isn't "this cell is really
            // empty". Keying only on content dropped every such cell out of
            // content/location/cellStyleId on every single load (initSheetData
            // calls this right after readExcel2/isExcelSheetData populate them),
            // undoing ExcelHelper.readExcel2's rescue before a row/col operation
            // ever got a chance to run -- confirmed via diagnostic trace: B9
            // (style-only) and B43 (shared-formula follower, empty cached value)
            // were correctly loaded, then gone by the very next step.
            let hasStyle = hasStyleId && !cellStyleId[i].isEmpty
            let hasFormula = hasFormulaXml && !cellFormulaXml[i].isEmpty
            if check.count != 0 || hasStyle || hasFormula {
                filterContent.append(content[i])
                filterLocation.append(location[i])

                filterFontSize.append(textsize[i])



                filterFontColor.append(tcolor[i])
                filterBgColor.append(bgcolor[i])
                if hasStyleId {
                    filterStyleId.append(cellStyleId[i])
                }
                if hasFormulaXml {
                    filterFormulaXml.append(cellFormulaXml[i])
                }
            }

        }

        content = filterContent
        location = filterLocation
        textsize = filterFontSize
        tcolor = filterFontColor
        bgcolor = filterBgColor
        if hasStyleId {
            cellStyleId = filterStyleId
        }
        if hasFormulaXml {
            cellFormulaXml = filterFormulaXml
        }
    }
    @objc func saveAsLocalJson(filename:String) {
        // See the matching comment in initSheetData() -- content/location are
        // already guaranteed clean for CSV mode by construction, so this full
        // re-scan is redundant there.
        if !isCSV {
            filterEmptyContent()
        }

        let appDelegate:AppDelegate = UIApplication.shared.delegate as! AppDelegate
        
        let today: Date = Date()
        let dateFormatter: DateFormatter = DateFormatter()
        dateFormatter.dateFormat = "MM-dd-yyyy HH-mm-ss"
        let date = dateFormatter.string(from: today)
        
        
        // Values captured into the dict here (Swift arrays are copy-on-write) --
        // safe to hand off to a background queue even if content/location mutate
        // again on the main thread before the write below actually runs.
        let dict : [String:Any] = ["filename": filename,
                                   "date": date,
                                   "content": content,
                                   "location": location,
                                   "fontsize": textsize,
                                   "fontcolor": tcolor,
                                   "bgcolor": bgcolor,
                                   "rowsize": ROWSIZE,
                                   "columnsize": COLUMNSIZE,
                                   "customcellWidth":appDelegate.customSizedWidth,
                                   "customcellHeight": appDelegate.customSizedHeight,
                                   "ccwLocation": appDelegate.cswLocation,
                                   "cchLocation": appDelegate.cshLocation,
                                   "formulaResult":f_calculated,
                                   "inputOrder":input_order]

        localJsonSaveQueue.async {
            ReadWriteJSON().saveJsonFile(source: dict, title: filename)
        }
    }
    
    @objc func deleteLocalJson(filename:String) {
        
        let test = ReadWriteJSON()
        test.deleteJsonFile(title: filename)
    }
    
    // A whole drag of the size slider is one undo step: touchDown starts a
    // new coalescing token.
    var sizeDragToken = 0
    @objc func sliderTouchDown(_ sender: Any) { sizeDragToken += 1 }

    @objc func sliderValueChanged(_ sender:Any){
        guard let panel = Fview else { return }
        let rounded = Int(floor(panel.sizeslider.value))
        panel.sizelabel.text = String(rounded)
        applyCellStyleToTargets(.size, String(rounded), coalesceKey: "size#\(sizeDragToken)")
        saveuserF()
        saveuserD()
    }
    
    private func configureCellSizeSlider() {
        cellSizeSlicer.minimumValue = 15
        cellSizeSlicer.maximumValue = 220
        cellSizeSlicer.isEnabled = true

        if UserDefaults.standard.object(forKey: "GLOBAL_CELL_WIDTH") != nil {
            cellSizeSlicer.value = UserDefaults.standard.float(forKey: "GLOBAL_CELL_WIDTH")
        } else if let layout = myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
            cellSizeSlicer.value = Float(layout.CELL_WIDTH)
        } else {
            cellSizeSlicer.value = 70
        }
    }

    private func applyGlobalCellSizeSliderValue(_ value: Float) {
        let width = max(Double(cellSizeSlicer.minimumValue), Double(value))
        let height = max(10.0, width / 4.0)
        let indexSize = max(10.0, height)
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate

        UserDefaults.standard.set(width, forKey: "GLOBAL_CELL_WIDTH")
        UserDefaults.standard.set(height, forKey: "GLOBAL_CELL_HEIGHT")
        UserDefaults.standard.set(indexSize, forKey: "GLOBAL_INDEX_SIZE")

        // Only the default cell size changed, so only the layout needs
        // rebuilding. This used to clear the per-column/row custom sizes and
        // then reload the whole sheet from disk (loadExcelSheet: parse, JSON
        // write, unzip, recalc -- ~12s for a 1.4M-cell sheet) -- which read
        // those same custom sizes straight back from the file, so they came
        // back anyway. The reload ran while the current sheet was still in
        // memory, roughly doubling peak memory: on an iPad 7 with a 1.4M-cell
        // sheet it ended in an allocation failure or a jetsam kill. Keeping
        // the custom sizes and rebuilding the layout gives the same result.
        appd.collectionViewCellSizeChanged = 1

        DispatchQueue.main.async {
            if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                customLayout.resetCellAttrsDictionaryItemZindex()
                customLayout.prepare()
                customLayout.invalidateLayout() // Call the method on the instance
                self.myCollectionView.reloadData()
            } else {
                print("CustomCollectionViewLayout is not set as the current layout")
            }
        }
    }

    @objc func cellSizeSliderTouchDown(_ slider: UISlider) {
        hiddenTextField.resignFirstResponder()
        myCollectionView.isUserInteractionEnabled = false
    }

    // .valueChanged fires many times per drag (every point of finger movement).
    // applyGlobalCellSizeSliderValue does a full collectionViewCellSizeChanged=1 +
    // invalidateLayout() + reloadData() -- a full rebuild of the whole (possibly
    // 200k+ cell) grid. Calling that on every tick was firing overlapping reloads
    // faster than UICollectionView could finish the previous one, which is what
    // was producing the corrupted-looking grid. Intentionally a no-op here now --
    // the grid only actually resizes once, in cellSizeSliderReleased below.
    @objc func cellSizeSliderChanged(_ slider: UISlider) {
    }

    @objc func cellSizeSliderReleased(_ slider: UISlider) {
        myCollectionView.isUserInteractionEnabled = true
        cellSizeSlicer.value = slider.value
        applyGlobalCellSizeSliderValue(slider.value)
        // CSV-only: csv_sheet1 is CSV's working copy. Unguarded, this also ran for xlsx sheets (~4s on a 1.4M-cell sheet: empty-cell filter + full JSON write) and overwrote the CSV copy with xlsx data.
        if !isExcel { saveAsLocalJson(filename: "csv_sheet1") }
    }

    private func installCellSizePopupButton() {
        guard cellSizePopupButton == nil, let bar = cellSizeSlicer.superview else { return }
        // Hidden, not removed: its storyboard constraints still anchor the
        // rest of the row (and the 🎨 button) to this spot.
        cellSizeSlicer.isHidden = true
        let button = UIButton(type: .system)
        button.setTitle("🔍", for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 17)
        button.accessibilityLabel = PanelStrings.cellSize
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(toggleCellSizePopup), for: .touchUpInside)
        bar.addSubview(button)
        NSLayoutConstraint.activate([
            button.trailingAnchor.constraint(equalTo: cellSizeSlicer.trailingAnchor),
            button.centerYAnchor.constraint(equalTo: cellSizeSlicer.centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: 34),
            button.heightAnchor.constraint(equalToConstant: 30)
        ])
        bar.bringSubview(toFront: button)
        cellSizePopupButton = button
    }

    @objc func toggleCellSizePopup() {
        if let open = cellSizePopup {
            open.removeFromSuperview()
            cellSizePopup = nil
            return
        }
        let width = min(320, view.bounds.width - 16)
        let panel = UIView(frame: CGRect(x: (view.bounds.width - width) / 2,
                                         y: max(8, min(90, view.bounds.height - 120)),
                                         width: width, height: 96))
        panel.backgroundColor = .white
        panel.layer.borderWidth = 1
        panel.layer.borderColor = UIColor(white: 0.8, alpha: 1).cgColor
        panel.layer.cornerRadius = 8

        let title = UILabel(frame: CGRect(x: 12, y: 8, width: width - 64, height: 24))
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.textColor = .black
        let titleText = PanelStrings.cellSize
        title.text = "\(titleText): \(Int(cellSizeSlicer.value))"
        panel.addSubview(title)

        let close = UIButton(type: .system)
        close.frame = CGRect(x: width - 48, y: 4, width: 44, height: 32)
        close.setTitle("✕", for: .normal)
        close.addTarget(self, action: #selector(toggleCellSizePopup), for: .touchUpInside)
        panel.addSubview(close)

        let slider = UISlider(frame: CGRect(x: 12, y: 44, width: width - 24, height: 40))
        slider.minimumValue = cellSizeSlicer.minimumValue
        slider.maximumValue = cellSizeSlicer.maximumValue
        slider.value = cellSizeSlicer.value
        slider.addTarget(self, action: #selector(cellSizeSliderTouchDown(_:)), for: .touchDown)
        slider.addTarget(self, action: #selector(cellSizeSliderReleased(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        // Live readout only -- the grid still resizes once, on release.
        slider.addAction(UIAction { [weak title, weak slider] _ in
            guard let slider = slider else { return }
            title?.text = "\(titleText): \(Int(slider.value))"
        }, for: .valueChanged)
        panel.addSubview(slider)

        view.addSubview(panel)
        cellSizePopup = panel
    }

//    func numberviewopen() {
//
//        if numberview != nil {
//            numberview.removeFromSuperview()
//        }
//        
//        
//        //if UIDevice.current.orientation.isLandscape{
//        var width = "width"
//        var height = "height"
//        let locationstr = (NSLocale.preferredLanguages[0] as String?)!
//        
//        if locationstr.contains( "ja")
//        {
//            width = "横幅"
//            height = "縦幅"
//        }else if locationstr.contains( "fr")
//        {
//            width = "largeur"
//            height = "la taille"
//        }else if locationstr.contains( "zh"){
//            width = "宽度"
//            height = "高度"
//        }else if locationstr.contains( "de")
//        {
//            width = "Breite"
//            height = "Höhe"
//        }else if locationstr.contains( "it")
//        {
//            
//            width = "altezza"
//            height = "larghezza"
//        }else if locationstr.contains( "ru")
//        {
//            width = "ширина"
//            height = "высота"
//        }
//        
//        numberview = numberkey(frame: CGRect(x:40,y:100, width: 210,height: 145))
//        
//        numberview.layer.borderWidth = 1
//        
//        numberview.layer.cornerRadius = 8;
//        
//        numberview.layer.borderColor = UIColor.black.cgColor
//        
//        numberview.inputfield.delegate = self
//        
//        //
//        numberview.back.addTarget(self, action: #selector(ViewController.backactionnum(_:)), for: UIControl.Event.touchUpInside)
//        
//        numberview.plusOne.addTarget(self, action: #selector(ViewController.plusAction(_:)), for: UIControl.Event.touchUpInside)
//        
//        
//        numberview.minusOne.addTarget(self, action: #selector(ViewController.minusAction(_:)), for: UIControl.Event.touchUpInside)
//        
//        numberview.width_height_selector.setTitle(width, forSegmentAt: 0)
//        numberview.width_height_selector.setTitle(height, forSegmentAt: 1)
//        
//        
//        self.view.addSubview(numberview)
//    }
    
    
    
    
    //*********************//
    
    
    @objc func formatbackaction(_ sender:UIButton)
    {
        // CSV sheets persist styling into their JSON sidecar; xlsx sheets record
        // into pendingStyleChanges and flush on Save/Export (see
        // flushPendingXlsxChangesIfNeeded / StyleTableEditor).
        if isCSV {
            saveAsLocalJson(filename: "csv_sheet1")
        }
        updateUnsavedDataReminderVisibility()
        Fview?.removeFromSuperview()
    }

    // Adds the format-panel entry-point button next to the cell-size slider.
    // The storyboard never had one, so Fview (formatview) was unreachable.
    // MARK: - Find (read-only; see FindPanel.swift)

    // Sits right of 🎨. (Left of 🔍, inside the hidden slider's space, was
    // too narrow on iPhone and landed on top of MENU.) The Unsaved reminder
    // was pinned right after 🎨 / the slider, so it is moved after this.
    private func installFindButton() {
        guard findButton == nil, let formatButton = formatPanelButton, let bar = formatButton.superview else { return }
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "text.magnifyingglass"), for: .normal)
        button.accessibilityLabel = PanelStrings.find
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(toggleFindPanel), for: .touchUpInside)
        bar.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: formatButton.trailingAnchor, constant: 4),
            button.centerYAnchor.constraint(equalTo: formatButton.centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: 34),
            button.heightAnchor.constraint(equalToConstant: 30)
        ])
        bar.bringSubview(toFront: button)
        findButton = button

        if let reminder = unsavedDataReminder {
            var owner: UIView? = reminder.superview
            while let v = owner {
                for c in v.constraints where c.isActive && c.firstItem === reminder && c.firstAttribute == .leading {
                    c.isActive = false
                }
                owner = v.superview
            }
            reminder.leadingAnchor.constraint(equalTo: button.trailingAnchor, constant: 8).isActive = true
            // The storyboard gives the reminder a fixed width (103pt in
            // Spreadsheet), and the cell-address label to its right starts at
            // its trailing edge. Size it to its 11pt "Unsaved"/"未保存" text
            // instead, which frees more room than this button takes, so the
            // address label isn't squeezed on narrow iPhones.
            for c in reminder.constraints where c.isActive && c.firstItem === reminder
                && c.firstAttribute == .width && c.secondItem == nil {
                c.isActive = false
            }
            reminder.setContentHuggingPriority(.required, for: .horizontal)
            reminder.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
    }

    @objc func toggleFindPanel() {
        if let open = findPanel {
            open.close()
            return
        }
        let width = min(380, view.bounds.width - 16)
        let panel = FindPanel(frame: CGRect(x: (view.bounds.width - width) / 2,
                                            y: max(8, min(90, view.bounds.height - 120)),
                                            width: width, height: 44))
        panel.search = { [weak self] query, done in
            self?.runFind(query, done)
        }
        panel.select = { [weak self] match, query in
            self?.jumpToFindMatch(match, query: query) ?? false
        }
        panel.onClose = { [weak self] in
            self?.findPanel = nil
        }
        view.addSubview(panel)
        findPanel = panel
        panel.focus()
    }

    private func closeFindPanel() {
        findPanel?.close()
    }

    // Arrays are copy-on-write, so the snapshots are free here and the scan
    // (up to ~1.4M cells) runs off the main thread without racing edits.
    private func runFind(_ query: String, _ done: @escaping ([SheetFind.Match]) -> Void) {
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let content = self.content, location = self.location
        let fLocation = self.f_location, fCalculated = self.f_calculated
        let visible: Set<Int>? = appd.rowFilterActive ? Set(appd.visibleRows) : nil
        DispatchQueue.global(qos: .userInitiated).async {
            let found = SheetFind.matches(query: query, content: content, location: location,
                                          fLocation: fLocation, fCalculated: fCalculated,
                                          visibleRows: visible)
            DispatchQueue.main.async { done(found) }
        }
    }

    // Selects the match through didSelectItemAt -- the same path as a tap,
    // so the cursor, the input bar and the address label all follow.
    // Returns false if the cell no longer shows the query (stale match).
    private func jumpToFindMatch(_ match: SheetFind.Match, query: String) -> Bool {
        let key = "\(match.col),\(match.row)"
        guard let i = locationIndex(for: key) else { return false }
        let shown: String
        if let f = fLocationIndex(for: key), f < f_calculated.count {
            shown = f_calculated[f]
        } else {
            shown = content[i]
        }
        guard SheetFind.contains(shown, query) else { return false }

        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        var section = match.row
        if appd.rowFilterActive {
            guard let idx = appd.visibleRows.firstIndex(of: match.row) else { return false }
            section = idx + 1
        }
        guard section < myCollectionView.numberOfSections,
              match.col < myCollectionView.numberOfItems(inSection: section) else { return false }
        let indexPath = IndexPath(item: match.col, section: section)

        // Not animated: animated scrolls on huge sheets were the slow path
        // before (see the CSV edit-scroll fix). The cell goes ~30% down from
        // the top so it stays clear of the keyboard and the frozen headers.
        if let attrs = myCollectionView.collectionViewLayout.layoutAttributesForItem(at: indexPath) {
            let bounds = myCollectionView.bounds.size
            let inset = myCollectionView.adjustedContentInset
            let size = myCollectionView.contentSize
            var x = attrs.frame.midX - bounds.width / 2
            var y = attrs.frame.minY - bounds.height * 0.3
            x = max(-inset.left, min(x, size.width - bounds.width + inset.right))
            y = max(-inset.top, min(y, size.height - bounds.height + inset.bottom))
            myCollectionView.setContentOffset(CGPoint(x: x, y: y), animated: false)
        }
        collectionView(myCollectionView, didSelectItemAt: indexPath)
        return true
    }

    private func installFormatPanelButton() {
        guard formatPanelButton == nil, let bar = cellSizeSlicer.superview else { return }
        let button = UIButton(type: .system)
        button.setTitle("🎨", for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 17)
        button.accessibilityLabel = PanelStrings.cellFormat
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(openFormatView), for: .touchUpInside)
        bar.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: cellSizeSlicer.trailingAnchor, constant: 8),
            button.centerYAnchor.constraint(equalTo: cellSizeSlicer.centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: 34),
            button.heightAnchor.constraint(equalToConstant: 30)
        ])
        bar.bringSubview(toFront: button)
        formatPanelButton = button

        // The storyboard pins unsavedDataReminder 8pt after the slider -- the
        // exact spot this button takes -- so re-anchor it after the button.
        // The label to its right is pinned to the trailing edge, so the row
        // absorbs the shift instead of overflowing.
        if let reminder = unsavedDataReminder {
            var owner: UIView? = reminder.superview
            while let v = owner {
                for c in v.constraints where c.isActive && c.firstItem === reminder && c.firstAttribute == .leading
                    && c.secondItem === cellSizeSlicer && c.secondAttribute == .trailing {
                    c.isActive = false
                }
                owner = v.superview
            }
            reminder.leadingAnchor.constraint(equalTo: button.trailingAnchor, constant: 8).isActive = true
        }
    }

    @objc func openFormatView() {
        // A cell must be selected -- everything the panel does targets the cursor cell.
        guard !cursor.isEmpty else {
            let a = UIAlertController(title: nil,
                                      message: PanelStrings.selectCellFirst,
                                      preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default))
            present(a, animated: true)
            return
        }

        Fview?.removeFromSuperview()

        // Matches formatviewboard.xib's design size -- setup() forces the nib
        // content to this frame, so a smaller value squashes the picker/segments.
        let panelWidth: CGFloat = 300
        let panelHeight: CGFloat = 365
        let origin = CGPoint(x: max(8, (view.bounds.width - panelWidth) / 2),
                             y: max(8, min(90, view.bounds.height - panelHeight - 8)))
        let panel = formatview(frame: CGRect(origin: origin, size: CGSize(width: panelWidth, height: panelHeight)))
        panel.layer.borderWidth = 1
        panel.layer.borderColor = UIColor(white: 0.8, alpha: 1).cgColor
        panel.layer.cornerRadius = 8
        panel.clipsToBounds = true

        panel.formatBackButton.addTarget(self, action: #selector(formatbackaction(_:)), for: .touchUpInside)
        panel.sizeslider.addTarget(self, action: #selector(sliderValueChanged(_:)), for: .valueChanged)
        panel.sizeslider.addTarget(self, action: #selector(sliderTouchDown(_:)), for: .touchDown)
        panel.boldButton.addTarget(self, action: #selector(boldToggled(_:)), for: .touchUpInside)
        panel.italicButton.addTarget(self, action: #selector(italicToggled(_:)), for: .touchUpInside)
        panel.underlineButton.addTarget(self, action: #selector(underlineToggled(_:)), for: .touchUpInside)
        panel.strikeButton.addTarget(self, action: #selector(strikeToggled(_:)), for: .touchUpInside)
        if let picker = panel.fonttypeselector {
            picker.isHidden = false
            picker.dataSource = panel.fontPickerSource
            picker.delegate = panel.fontPickerSource
            panel.fontPickerSource.onSelect = { [weak self] entry in self?.fontFamilyChanged(entry: entry) }
        }

        let colorButtons: [(UIButton?, Selector)] = [
            (panel.color1, #selector(c1(_:))), (panel.color2, #selector(c2(_:))),
            (panel.color5, #selector(c5(_:))), (panel.color6, #selector(c6(_:))),
            (panel.color7, #selector(c7(_:))), (panel.color8, #selector(c8(_:))),
            (panel.color9, #selector(c9(_:))), (panel.color10, #selector(c10(_:))),
            (panel.color11, #selector(c11(_:))), (panel.color12, #selector(c12(_:))),
            (panel.color13, #selector(c13(_:))), (panel.color14, #selector(c14(_:))),
            (panel.color15, #selector(c15(_:)))
        ]
        for (btn, sel) in colorButtons {
            btn?.addTarget(self, action: sel, for: .touchUpInside)
        }

        // Seed the size slider + bold/italic control from the cursor cell's
        // current state, if known.
        if let i = location.index(of: cursor) {
            if i < textsize.count, let current = Double(textsize[i]), current > 0 {
                panel.sizeslider.value = Float(min(max(current, Double(panel.sizeslider.minimumValue)),
                                                   Double(panel.sizeslider.maximumValue)))
                panel.sizelabel.text = formatview.sizeText(current)
            }
            panel.setFontToggles(bold: i < cellBold.count && cellBold[i] == "1",
                                 italic: i < cellItalic.count && cellItalic[i] == "1",
                                 underline: i < cellUnderline.count && cellUnderline[i] == "1",
                                 strike: i < cellStrike.count && cellStrike[i] == "1")
        }
        // The picker shows the cursor cell's own font.
        if let i = location.index(of: cursor) {
            let name = i < cellFontName.count ? cellFontName[i] : ""
            let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
            if let picker = panel.fonttypeselector {
                panel.fontPickerSource.show(fontName: name, workbookDefault: appd.fontNames.first ?? "", in: picker)
            }
        }

        Fview = panel
        view.addSubview(panel)
    }

    // Bold / Italic / Underline / Strikethrough toggles on the format panel.
    // Each flips only its own style, from the state the button shows (the
    // cursor cell's), and applies it to every target cell; the other styles
    // stay as each cell has them. All are <font>-level in xlsx, resolved by
    // StyleTableEditor.
    @objc func boldToggled(_ sender: UIButton) { applyFontToggle(bold: !sender.isSelected) }
    @objc func italicToggled(_ sender: UIButton) { applyFontToggle(italic: !sender.isSelected) }
    @objc func underlineToggled(_ sender: UIButton) { applyFontToggle(underline: !sender.isSelected) }
    @objc func strikeToggled(_ sender: UIButton) { applyFontToggle(strike: !sender.isSelected) }

    private func applyFontToggle(bold: Bool? = nil, italic: Bool? = nil,
                                 underline: Bool? = nil, strike: Bool? = nil) {
        guard let panel = Fview else { return }
        let pairs: [(CellStyleAttr, Bool?)] = [(.bold, bold), (.italic, italic), (.underline, underline), (.strike, strike)]
        for (attr, on) in pairs {
            if let on = on { applyCellStyleToTargets(attr, on ? "1" : "0") }
        }
        panel.setFontToggles(bold: bold ?? panel.boldButton.isSelected,
                             italic: italic ?? panel.italicButton.isSelected,
                             underline: underline ?? panel.underlineButton.isSelected,
                             strike: strike ?? panel.strikeButton.isSelected)
    }

    // Font-family picker on the format panel. "Default" resolves to the
    // workbook's own default font (fonts[0], usually Calibri/Aptos/MS PGothic) so
    // choosing it really reverts the cell rather than writing some fixed name.
    // CSV has no font concept on disk -- preview only, like bold/italic.
    func fontFamilyChanged(entry: CellFontCatalog.Entry) {
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let defaultName = appd.fontNames.first.flatMap { $0.isEmpty ? nil : $0 } ?? "Calibri"
        applyCellStyleToTargets(.fontName, entry.xlsxName ?? (isExcel ? defaultName : ""))
    }

    // MARK: - Cell formatting (🎨 panel + undo/redo)

    /// The single path every formatting change takes: sets the per-cell
    /// arrays, records the xlsx change (PendingStyleChangeSet), and records an
    /// undo step unless replaying. Undo replays explicit old values through
    /// here too, so it also works after the change was already saved.
    func applyCellStyle(_ attr: CellStyleAttr, _ changes: [(key: String, ref: String, value: String)],
                        recordUndo: Bool = true, coalesceKey: String? = nil) {
        guard !changes.isEmpty else { return }
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let slots = ensureRenderSlots(changes.map { (key: $0.key, ref: $0.ref) })
        let maxSlot = slots.max() ?? 0
        let defaultFontName = appd.fontNames.first.flatMap { $0.isEmpty ? nil : $0 } ?? "Calibri"
        var undo: [CellStyleRecord] = []

        func set(_ array: inout [String], _ i: Int, _ value: String, pad: String) -> String {
            while array.count <= maxSlot { array.append(pad) }
            let old = array[i]
            array[i] = value
            return old
        }

        for (c, i) in zip(changes, slots) {
            let old: String
            var edit = PendingStyleEdit()
            switch attr {
            case .textColor:
                old = set(&tcolor, i, c.value, pad: "black")
                edit.textColorHex = cellColorHex(c.value) ?? "#000000"
            case .fill:
                old = set(&bgcolor, i, c.value, pad: "white")
                // "white" is the unfilled default (and the white swatch): no fill.
                edit.fillColorHex = (c.value == "white" || c.value.isEmpty) ? "none" : cellColorHex(c.value)
            case .size:
                old = set(&textsize, i, c.value, pad: "10")
                edit.fontSize = Double(c.value)
            case .bold:
                old = set(&cellBold, i, c.value, pad: "0")
                edit.bold = c.value == "1"
            case .italic:
                old = set(&cellItalic, i, c.value, pad: "0")
                edit.italic = c.value == "1"
            case .underline:
                old = set(&cellUnderline, i, c.value, pad: "0")
                edit.underline = c.value == "1"
            case .strike:
                old = set(&cellStrike, i, c.value, pad: "0")
                edit.strike = c.value == "1"
            case .fontName:
                old = set(&cellFontName, i, c.value, pad: "")
                edit.fontName = c.value.isEmpty ? defaultFontName : c.value
            }
            if isExcel {
                pendingStyleChanges.record(sheetIndex: appd.wsSheetIndex, cellId: c.ref,
                                           textColorHex: edit.textColorHex, fillColorHex: edit.fillColorHex,
                                           fontSize: edit.fontSize, bold: edit.bold, italic: edit.italic,
                                           underline: edit.underline, strike: edit.strike, fontName: edit.fontName)
            }
            if old != c.value {
                undo.append(CellStyleRecord(key: c.key, ref: c.ref, attr: attr, oldValue: old, newValue: c.value))
            }
        }
        if recordUndo { undoStack.recordStyle(undo, coalesceKey: coalesceKey) }
        if isExcel { updateUnsavedDataReminderVisibility() }
        myCollectionView.reloadData()
    }

    /// Same value for every 🎨 target (the drag-selected range, else the cursor cell).
    func applyCellStyleToTargets(_ attr: CellStyleAttr, _ value: String, coalesceKey: String? = nil) {
        applyCellStyle(attr, formatTargets().map { (key: $0.key, ref: $0.ref, value: value) },
                       coalesceKey: coalesceKey)
    }

    /// Re-reads the cursor cell into an open 🎨 panel (after undo/redo).
    func refreshFormatPanelFromCursor() {
        guard let panel = Fview, panel.superview != nil, let i = location.index(of: cursor) else { return }
        if i < textsize.count, let current = Double(textsize[i]), current > 0 {
            panel.sizeslider.value = Float(min(max(current, Double(panel.sizeslider.minimumValue)),
                                               Double(panel.sizeslider.maximumValue)))
            panel.sizelabel.text = formatview.sizeText(current)
        }
        panel.setFontToggles(bold: i < cellBold.count && cellBold[i] == "1",
                             italic: i < cellItalic.count && cellItalic[i] == "1",
                             underline: i < cellUnderline.count && cellUnderline[i] == "1",
                             strike: i < cellStrike.count && cellStrike[i] == "1")
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if let picker = panel.fonttypeselector {
            panel.fontPickerSource.show(fontName: i < cellFontName.count ? cellFontName[i] : "",
                                        workbookDefault: appd.fontNames.first ?? "", in: picker)
        }
    }

    // MARK: - Snapshot undo for whole-sheet rewrites (see XlsxUndoSnapshot)

    /// Call before paste / row-col insert-delete / delete values rewrite the
    /// file. Flushes unsaved edits first so the copy matches the screen.
    /// nil (CSV, flush or copy failure) = the operation won't be undoable.
    func beginSnapshotStep() -> URL? {
        guard isExcel, flushPendingXlsxChangesIfNeeded() else { return nil }
        return XlsxUndoSnapshot.copy(of: local_xlsx_file_path)
    }

    /// Call right after the rewrite. Records the step, or -- when it can't be
    /// undone -- clears the history like before (keys may have moved).
    func finishSnapshotStep(before: URL?, succeeded: Bool) {
        if succeeded, let before = before, let after = XlsxUndoSnapshot.copy(of: local_xlsx_file_path) {
            undoStack.recordSnapshot(XlsxUndoSnapshot(before: before, after: after))
            return
        }
        if let before = before { try? FileManager.default.removeItem(at: before) }
        undoStack.clear()
    }

    /// Puts a snapshot back as the workbook and reloads the sheet. Unsaved
    /// edits are dropped: every edit made after the operation has already been
    /// undone (steps undo in order), so they are no longer wanted.
    private func restoreUndoSnapshot(_ url: URL) {
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let target = URL(fileURLWithPath: local_xlsx_file_path)
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.copyItem(at: url, to: target)
        } catch {
            print("undo snapshot restore failed: \(error)")
            undoStack.clear()
            return
        }
        pendingXlsxChanges.clear()
        pendingStyleChanges.clear()
        updateUnsavedDataReminderVisibility()

        f_calculated.removeAll()
        f_content.removeAll()
        content.removeAll()
        location.removeAll()
        f_location_alphabet.removeAll()
        stringboxText = ""
        tempRangeSelected = []
        DispatchQueue.main.async {
            // Same reload sequence as the operations themselves (see rowInsertOperation).
            appd.collectionViewCellSizeChanged = 1
            appd.cswLocation.removeAll()
            appd.customSizedWidth.removeAll()
            appd.cshLocation.removeAll()
            appd.customSizedHeight.removeAll()
            self.loadExcelSheet(idx: appd.wsSheetIndex, clearUndo: false) {
                if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                    customLayout.resetCellAttrsDictionaryItemZindex()
                    customLayout.prepare()
                    customLayout.invalidateLayout()
                    self.myCollectionView.reloadData()
                }
            }
        }
    }

    // MARK: - Undo / redo (values, formatting, whole-sheet ops) -- see CellEditUndoStack

    @objc func undoCellEdit() {
        guard let step = undoStack.popUndo() else { return }
        replayStep(step.reversed(), useOldValues: true)
    }

    @objc func redoCellEdit() {
        guard let step = undoStack.popRedo() else { return }
        replayStep(step, useOldValues: false)
    }

    private func replayStep(_ entries: [UndoEntry], useOldValues: Bool) {
        var values: [CellEditRecord] = []
        var styles: [CellStyleRecord] = []
        for entry in entries {
            switch entry {
            case .value(let r): values.append(r)
            case .style(let r): styles.append(r)
            case .snapshot(let snap):
                // Always a step of its own (recordSnapshot).
                restoreUndoSnapshot(useOldValues ? snap.before : snap.after)
                return
            }
        }
        if !styles.isEmpty {
            var attrs: [CellStyleAttr] = []
            for r in styles where !attrs.contains(r.attr) { attrs.append(r.attr) }
            for attr in attrs {
                let changes = styles.filter { $0.attr == attr }
                    .map { (key: $0.key, ref: $0.ref, value: useOldValues ? $0.oldValue : $0.newValue) }
                applyCellStyle(attr, changes, recordUndo: false)
            }
            refreshFormatPanelFromCursor()
            saveuserF()
            saveuserD()
            if !isExcel { saveAsLocalJson(filename: "csv_sheet1") }
        }
        replayCellEdits(values, useOldValues: useOldValues)
    }

    // Writes the values back through the normal commit path (storeInput +
    // excelEntry), so pending xlsx changes, formula recalc and the refresh
    // behave exactly as for a typed edit. isReplaying keeps the replay out of
    // the undo history.
    private func replayCellEdits(_ records: [CellEditRecord], useOldValues: Bool) {
        guard !records.isEmpty else { return }
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        undoStack.isReplaying = true
        for record in records {
            let value = useOldValues ? record.oldValue : record.newValue
            storeInput(IPd: record.location, elementd: value)
            let parts = record.location.components(separatedBy: ",")
            if parts.count == 2, let col = Int(parts[0]) {
                // excelEntry treats " " as "clear this cell" (see input()).
                _ = excelEntry(srcString: value.isEmpty ? " " : value,
                               cellId: getExcelColumnName(columnNumber: col) + parts[1])
            }
        }
        undoStack.isReplaying = false

        if datainputview != nil {
            datainputview.stringbox.text = locationIndex(for: cursor).map { content[$0] } ?? ""
        }
        saveuserF()
        saveuserD()
        if !isExcel {
            saveAsLocalJson(filename: "csv_sheet1")
        }
        applyCellEditAndRefresh(idx: appd.wsSheetIndex) {
            self.myCollectionView.collectionViewLayout.invalidateLayout()
            self.myCollectionView.reloadData()
        }
    }

    private func updateUndoRedoButtons() {
        guard datainputview != nil else { return }
        datainputview.undoButton.isEnabled = undoStack.canUndo
        datainputview.redoButton.isEnabled = undoStack.canRedo
    }

    @objc func c1(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=water"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=water"
        }
        
        fonteditmode()
        
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c2(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=brown"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=brown"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c5(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=white"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=white"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c6(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=blue"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=blue"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c7(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=magenta"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=magenta"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c8(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=red"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=red"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c9(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=orange"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=orange"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c10(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=black"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=black"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c11(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=green"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=green"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c12(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=gray"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=gray"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c13(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=purple"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=purple"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c14(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=yellow"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=yellow"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c15(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=lightGray"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=lightGray"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    
    
    //**********************BUTTONS*************************************************//
    
//    @objc func backactionnum(_ sender:UIButton)
//    {
//        let indexItem = Int(currentindex.item)
//        let indexSection = Int(currentindex.section)
//        let temp_value = numberview.inputfield.text!
//        let value = temp_value.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
//        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
//        appd.collectionViewCellSizeChanged = 1
//        
//        if Double(value) != nil{
//            
//            
//            if numberview.width_height_selector.selectedSegmentIndex == 0{
//                
//                if Double(value)! < 20.0{
//                    
//                }else{
//                    if appd.cswLocation_temp.contains(indexItem){
//                        let idx = appd.cswLocation_temp.firstIndex(of: indexItem)
//                        appd.customSizedWidth_temp[idx!] = Double(value)!
//                    }
//                    appd.customSizedWidth_temp.append(Double(value)!)
//                    appd.cswLocation_temp.append(indexItem)
//                    
//                }
//                
//            }else if numberview.width_height_selector.selectedSegmentIndex == 1{
//                
//                
//                if Double(value)! < 20.0{
//                    
//                }else {
//                    if appd.cshLocation_temp.contains(indexSection){
//                        let idx = appd.cshLocation_temp.firstIndex(of: indexSection)
//                        appd.customSizedHeight_temp[idx!] = Double(value)!
//                    }
//                    appd.customSizedHeight_temp.append(Double(value)!)
//                    appd.cshLocation_temp.append(indexSection)
//                                    
//                    
//                }
//                
//                
//                
//                
//            }
//            
//        }
//        
//        
//        
//        numberview.removeFromSuperview()
//        
//        
//        print("go to file view")
//        //print("selectedSheet",Int(appd.sheetNameIds[selectedSheet]))
//        let targetViewController = self.storyboard!.instantiateViewController( withIdentifier: "LoadingFileController" ) as! LoadingFileController //Landscape
//        if isExcel{
//            targetViewController.idx = Int(appd.sheetNameIds[selectedSheet])
//        }
//        targetViewController.modalPresentationStyle = .fullScreen
//        // Present the target view controller after LoadingFileController's view has appeared
//        DispatchQueue.main.async {
//            self.present(targetViewController, animated: true, completion: nil)
//        }
//        
//    }
//    
//    
    
    @objc func plusAction(_ sender:UIButton)
    {
        let indexItem = Int(currentindex.item)
        let indexSection = Int(currentindex.section)
        var plus = 0
        let horrible = UserDefaults.standard
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        
        if indexSection == 0{
            
            (location,content) = fontcolorClass.horribleMethod4Col(tempArray: location,tempArrayContent: content, colInt: indexItem)
            
            
            plus = COLUMNSIZE+1
            
            horrible.set(plus, forKey: "NEWCsize")
            horrible.synchronize()
            
            
            
        }else if indexItem == 0{
            
            (location,content) = fontcolorClass.horribleMethod4Row(tempArray: location,tempArrayContent: content, rowInt: indexSection)
            
            
            plus = ROWSIZE+1
            
            
            horrible.set(plus, forKey: "NEWRsize")
            horrible.synchronize()
            
            
        }
        
        
        
        
        
        horrible.set(location, forKey: "NEWTMLOCATION")
        horrible.synchronize()
        
        
        horrible.set(content, forKey: "NEWTMCONTENT")
        horrible.synchronize()
        
//        if selectedSheet >= 0{
        //if selectedSheet >= localFileNames.startIndex && selectedSheet < localFileNames.endIndex{
            // CSV-only: csv_sheet1 is CSV's working copy. Unguarded, this also ran for xlsx sheets (~4s on a 1.4M-cell sheet: empty-cell filter + full JSON write) and overwrote the CSV copy with xlsx data.
            if !isExcel { saveAsLocalJson(filename: "csv_sheet1") }
        //}
        
        
        DispatchQueue.main.async() {
            appd.collectionViewCellSizeChanged = 1
            self.myCollectionView.collectionViewLayout.invalidateLayout()
            self.myCollectionView.reloadData()
        }
        
        
        
    }
    
    @objc func minusAction(_ sender:UIButton)
    {
        let indexItem = Int(currentindex.item)
        let indexSection = Int(currentindex.section)
        var minus = 0
        let horrible = UserDefaults.standard
        
        if indexSection == 0{
            
            (location,content) = fontcolorClass.horribleMethod4ColMinus(tempArray: location,tempArrayContent:content , colInt: indexItem)
            
            
            minus = COLUMNSIZE-1
            horrible.set(minus, forKey: "NEWCsize")
            horrible.synchronize()
            
            let appd:AppDelegate = UIApplication.shared.delegate as! AppDelegate
            if appd.cswLocation.contains(indexItem){
                let idx = appd.cswLocation.index(of: indexItem)
                appd.cswLocation.remove(at: idx!)
                appd.customSizedWidth.remove(at: idx!)
            }
            
            //
            
            let r2 = UserDefaults.standard
            r2.set(appd.customSizedWidth, forKey: "NEW_CELL_WIDTH")
            r2.synchronize()
            
            let r3 = UserDefaults.standard
            r3.set(appd.cswLocation, forKey: "NEW_CELL_WIDTH_LOCATION")
            r3.synchronize()
            
            
            
            
        }else if indexItem == 0{
            
            (location,content) = fontcolorClass.horribleMethod4RowMinus(tempArray: location,tempArrayContent: content, rowInt: indexSection)
            
            
            minus = ROWSIZE-1
            
            horrible.set(minus, forKey: "NEWRsize")
            horrible.synchronize()
            
            
            
            let appd:AppDelegate = UIApplication.shared.delegate as! AppDelegate
            if appd.cshLocation.contains(indexSection){
                let idx = appd.cshLocation.index(of: indexSection)
                appd.cshLocation.remove(at: idx!)
                appd.customSizedHeight.remove(at: idx!)
            }
            
            //
            let r2 = UserDefaults.standard
            r2.set(appd.customSizedHeight, forKey: "NEW_CELL_HEIGHT")
            r2.synchronize()
            
            let r3 = UserDefaults.standard
            r3.set(appd.cshLocation, forKey: "NEW_CELL_HEIGHT_LOCATION")
            r3.synchronize()
            
            
            
        }
        
        
        
        horrible.set(location, forKey: "NEWTMLOCATION")
        horrible.synchronize()
        
        
        horrible.set(content, forKey: "NEWTMCONTENT")
        horrible.synchronize()
        
        
//        if selectedSheet >= 0{
        //if selectedSheet >= localFileNames.startIndex && selectedSheet < localFileNames.endIndex{
            // CSV-only: csv_sheet1 is CSV's working copy. Unguarded, this also ran for xlsx sheets (~4s on a 1.4M-cell sheet: empty-cell filter + full JSON write) and overwrote the CSV copy with xlsx data.
            if !isExcel { saveAsLocalJson(filename: "csv_sheet1") }
        //}
        
        
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        DispatchQueue.main.async() {
            appd.collectionViewCellSizeChanged = 1
            self.myCollectionView.collectionViewLayout.invalidateLayout()
            self.myCollectionView.reloadData()
        }
        
        
    }
    
    @objc func autoComplete(src:String)->String{
        var dotdot = src.replacingOccurrences(of: "↓", with: "…").replacingOccurrences(of: "→", with: "…").replacingOccurrences(of: "...", with: "…")
        
        
        let ary = dotdot.components(separatedBy: "…")
        if ary.count > 1{
            if ary.count == 3{
                //1.0...10↓-0.5 case
                if Double(ary[0]) != nil && Int(ary[1]) != nil && Double(ary[2]) != nil{
                    if (Double(ary[0]) != nil) && Int(ary[1])! > 0{
                        var product = ""
                        var cnt = Double(ary[0])!
                        for i in 0 ..< Int(ary[1])!{
                            product = product + String(cnt) + ":"
                            cnt += Double(ary[2])!
                        }
                        
                        if down_bool == true {
                            product = product + "↓"
                        }else if right_bool == true {
                            product = product + "→"
                        }else{
                            product = product + "↓"
                        }
                        return product
                    }else{
                        return ""
                    }
                }
                //1000...10↓ case
                if Int(ary[0]) != nil && Int(ary[1]) != nil{
                    if (Int(ary[0]) != nil) && Int(ary[1])! > 0{
                        var product = ""
                        var cnt = Int(ary[0])!
                        for i in 0 ..< Int(ary[1])!{
                            product = product + String(cnt) + ":"
                            cnt += 1
                        }
                        
                        if down_bool == true {
                            product = product + "↓"
                        }else if right_bool == true {
                            product = product + "→"
                        }else{
                            product = product + "↓"
                        }
                        return product
                    }else{
                        return ""
                    }
                }
                
                //just string
                if Double(ary[0]) == nil && Int(ary[1]) != nil{
                    if (Double(ary[0]) == nil) && Int(ary[1])! > 0{
                        //what about =C4...10↓? this falls in here too
                        var product = ""

                        // yyyy/mm/dd or yyyy-mm-dd start -- increments by one
                        // day per cell (Excel/Sheets date drag-fill), same
                        // "always advance regardless of ↓/→" behavior as the
                        // 1000...10↓ numeric case above -- direction only
                        // decides which axis the colon-joined values spread
                        // across. Whichever separator was typed ("/" or "-")
                        // is kept in the output. Reuses DateFilterCondition's
                        // formatter (Datafilter's date-range fields) instead
                        // of a second one.
                        let dateSeparator: Character = ary[0].contains("-") ? "-" : "/"
                        let normalizedDateStr = ary[0].replacingOccurrences(of: "-", with: "/")
                        let startDate = DateFilterCondition.dateFormatter.date(from: normalizedDateStr)

                        // If ary[0] contains a cell reference (e.g. "=C4*5"),
                        // shift the reference per cell (down: row+i, right:
                        // col+i) via the same shiftFormula() the drag-select
                        // "Fill range with functions?" path already uses,
                        // instead of repeating the identical formula text.
                        let goingDown = down_bool ? true : (right_bool ? false : true)
                        // extractCellIndices() is uppercase-only -- uppercase
                        // just for this detection check (shiftFormula() below
                        // is already case-insensitive, so ary[0] itself is
                        // passed through unchanged).
                        let hasCellRef = !extractCellIndices(from: ary[0].uppercased()).isEmpty
                        for i in 0 ..< Int(ary[1])!{
                            if let start = startDate {
                                let shifted = Calendar.current.date(byAdding: .day, value: i, to: start) ?? start
                                let formatted = DateFilterCondition.dateFormatter.string(from: shifted).replacingOccurrences(of: "/", with: String(dateSeparator))
                                product = product + formatted + ":"
                            } else if hasCellRef {
                                product = product + shiftFormula(ary[0], colOffset: goingDown ? 0 : i, rowOffset: goingDown ? i : 0) + ":"
                            } else {
                                product = product + ary[0] + ":"
                            }
                        }

                        if down_bool == true {
                            product = product + "↓"
                        }else if right_bool == true {
                            product = product + "→"
                        }else{
                            product = product + "↓"
                        }
                        return product
                    }else{
                        return ""
                    }
                }


                return ""

            }
        }else{
            return ""
        }
        return ""
    }
    
    //copy
    @objc func terminate(){
        if pastemode == false && getRefmode == false {
            datainputview.stringbox.resignFirstResponder()
            for subview in self.view.subviews.filter({ $0 is Datainputview }){
                subview.removeFromSuperview()
            }
            datainputview = nil
        }
    }
    
    @objc func closeHview(){
        if Hintview != nil{
            Hintview.removeFromSuperview()
        }
    }
    
    
    
    func noInternet(sheetIdx:Int){
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        
        let sheet1Json = ReadWriteJSON()
        let temp = sheet1Json.titleJsonFile()
        old_localFileNames = temp.reversed()
        
        if old_localFileNames.count > 0{
            sheet1Json.readJsonFIle(title: old_localFileNames[sheetIdx])
            content = sheet1Json.content
            location = sheet1Json.location
            textsize = sheet1Json.fontsize
            bgcolor = sheet1Json.bgcolor
            tcolor = sheet1Json.fontcolor
            // Wasn't populated here before -- a range operation immediately
            // after a fresh app launch (before any other load path had a
            // chance to set these) would silently lose style/formula
            // preservation for every cell. readJsonFIle now reads both
            // fields (see the matching addition there).
            cellStyleId = sheet1Json.styleId
            cellFormulaXml = sheet1Json.formulaXml
            COLUMNSIZE = sheet1Json.columnsize
            ROWSIZE = sheet1Json.rowsize
            appd.customSizedWidth = sheet1Json.customcellWidth
            appd.customSizedHeight = sheet1Json.customcellHeight
            appd.cswLocation = sheet1Json.ccwLocation
            appd.cshLocation = sheet1Json.cchLocation
            
        }
        
        //EXCEL FORMULA TRANSFORMATION STARTS
        //PI(),EXP(1)
        content = excel_fomula_transformation(src:content)
        
        //Taking out Empty Cells
        filterEmptyContent()
        
        //SOME THING WENT WRONG RESET PROCESS STARTS
        if location.count != content.count {
            let domain = Bundle.main.bundleIdentifier!
            UserDefaults.standard.removePersistentDomain(forName: domain)
            UserDefaults.standard.synchronize()
            
            location.removeAll()
            content.removeAll()
            
            bgcolor.removeAll()
            cursor = String()
            tcolor.removeAll()
            textsize.removeAll()
            
            initString()
        }
        
        if location.count != bgcolor.count || location.count != tcolor.count || location.count != textsize.count{
            bgcolor.removeAll()
            textsize.removeAll()
            tcolor.removeAll()
            
            
            
            switch UIDevice.current.userInterfaceIdiom {
            case .pad:
                for _ in 0..<location.count{
                    textsize.append("10")
                    bgcolor.append("white")
                    tcolor.append("black")
                }
                break
                
            default:
                for _ in 0..<location.count{
                    textsize.append("10")
                    bgcolor.append("white")
                    tcolor.append("black")
                }
                break
            }
        }
        
        // NEW_CELL_WIDTH/HEIGHT(+_LOCATION) used to be read back here, but
        // those UserDefaults keys are global, not scoped per sheet/file --
        // customSizedWidth/Height/cswLocation/cshLocation were already
        // correctly set from THIS sheet's own JSON sidecar just above, only
        // to be unconditionally clobbered here by whatever sheet last wrote
        // those global keys (see cellSizePatchClose, which now writes into
        // the per-sheet sidecar instead). That's what let a column/row
        // resized on one file bleed into every other sheet/file opened
        // afterward. Removed; the sidecar load above is the only source now.

        if (UserDefaults.standard.object(forKey: "NEWCsize") != nil) {
            COLUMNSIZE = UserDefaults.standard.object(forKey: "NEWCsize") as! Int
        }

        if (UserDefaults.standard.object(forKey: "NEWRsize") != nil) {
            ROWSIZE = UserDefaults.standard.object(forKey: "NEWRsize") as! Int
        }
    }
    
    @objc func input(){
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        appd.collectionViewCellSizeChanged = 0
        let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
        appd.wsSheetIndex = sheetIdx!
        print("wsSheetIndex",appd.wsSheetIndex)
        
        //let pasteboard = UIPasteboard.general
        //pasteboard.string = ""

        // See the matching comment on datainputFromOtherComtroller's call --
        // dead undo mechanism, skipped for CSV to avoid the COW-copy trap.
        if !isCSV {
            fontcolorClass.storeValues(rl:location,rc:content,rsize:ROWSIZE,csize:COLUMNSIZE)
        }

        var element: String = datainputview.stringbox.text!

        if element.hasPrefix("=") {
            let targets = ["sum", "average", "min", "max"]
            for target in targets {
                // （options: .caseInsensitive）
                element = element.replacingOccurrences(
                    of: target,
                    with: target.uppercased(),
                    options: .caseInsensitive
                )
            }
        }

        
        datainputview.stringbox.text = ""
        
        //add more complicated functionality
        if autoComplete(src: element).count > 1 {
            element = autoComplete(src: element)
        }
        
        
        let IP :String = cursor   //String(currentindex!.item) + String(currentindex!.section)
        let t_item = IP.components(separatedBy: ",")[0]
        let t_section = IP.components(separatedBy: ",")[1]
        
        let IP_i = Int(t_item)!
        let IP_s = Int(t_section)!
        var checkInput = element.replacingOccurrences(of: "→", with: "").replacingOccurrences(of: "↓", with: "")
        if !element.contains("...") && !element.contains(":"){
            element = element.replacingOccurrences(of: "→", with: "").replacingOccurrences(of: "↓", with: "")
        }
        
        var collocation = -1
        if element.contains("→"){
            let checkAlpha = alphabetOnlyString(text: element)
            if columnNames.index(of: checkAlpha) != nil {
                collocation = columnNames.index(of: checkAlpha)!
                checkInput = checkInput.replacingOccurrences(of: checkAlpha, with: String(collocation))
            }
        }
        
        if (element.contains(":") && element.contains("↓"))  || (element.contains(":") && element.contains("←")) || (element.contains(":") && element.contains("↑"))  || (element.contains(":") && element.contains("→")) {
            fillFormatSource = fillFormatSnapshot(originKey: IP, originRef: getExcelColumnName(columnNumber: IP_i) + String(IP_s))
            defer { fillFormatSource = nil }
            
            element = element.replacingOccurrences(of: "→", with: "").replacingOccurrences(of: "↓", with: "").replacingOccurrences(of: "↑", with: "").replacingOccurrences(of: "←", with: "")
            //20200502
            switch UIDevice.current.userInterfaceIdiom {
            case .phone:
                //storeInput(IPd: IP, elementd: element) implement this function in iphone too? i dont know it is a good idea
                let padAry = element.components(separatedBy: ":")
                
                if down_bool {
                    for idx in 0..<padAry.count{
                        let IPl = String(IP_i) + "," + String(IP_s+idx)
                        if IP_s+idx <= 0 {
                            //it's
                        }else{
                            var each = padAry[idx]
                            if each == "-"{
                                if location.contains(IPl){
                                    let i = location.index(of: IPl)
                                    each = content[i!]
                                }
                            }
                            storeInput(IPd: IPl, elementd: each)
                            let alphabet = getExcelColumnName(columnNumber: IP_i)
                            clipboard = clipboard + alphabet + String(IP_s+idx) + "+"
                            let rlt = excelEntry(srcString: each, cellId: alphabet + String(IP_s+idx)) ?? true
                            if(!rlt){
                                
                                if (!rlt) {
                                    let alert = UIAlertController(
                                        title: PanelStrings.somethingWentWrong,
                                        message: PanelStrings.recommendBackups,
                                        preferredStyle: .alert
                                    )

                                    let loadAction = UIAlertAction(title: PanelStrings.loadFromBackups, style: .default) { _ in
                                        self.moveToBackupsView()
                                    }
                                    
                                    let cancelAction = UIAlertAction(title: PanelStrings.cancel, style: .cancel, handler: nil)

                                    alert.addAction(loadAction)
                                    alert.addAction(cancelAction)

                                    self.present(alert, animated: true, completion: nil)
                                }

                                
                            }
                        }
                    }
                    datainputview.downArrow.setImage(UIImage(named: "downArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
                }
                
                if right_bool{
                    for idx in 0..<padAry.count{
                        let IPl = String(IP_i+idx) + "," + String(IP_s)
                        if IP_i+idx <= 0 {
                            //it's
                        }else{
                            var each = padAry[idx]
                            if each == "-"{
                                if location.contains(IPl){
                                    let i = location.index(of: IPl)
                                    each = content[i!]
                                }
                            }
                            storeInput(IPd: IPl, elementd: each)
                            let alphabet = getExcelColumnName(columnNumber: IP_i+idx)
                            clipboard = clipboard + alphabet + String(IP_s+idx) + "+"
                            excelEntry(srcString: each, cellId: alphabet + String(IP_s))
                        }
                    }
                    datainputview.rightArrow.setImage(UIImage(named: "rightArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
                }
                break
                
                
            case .pad:
                let padAry = element.components(separatedBy: ":")
                
                if down_bool {
                    for idx in 0..<padAry.count{
                        let IPl = String(IP_i) + "," + String(IP_s+idx)
                        if IP_s+idx <= 0 {
                            //it's
                        }else{
                            var each = padAry[idx]
                            if each == "-"{
                                if location.contains(IPl){
                                    let i = location.index(of: IPl)
                                    each = content[i!]
                                }
                            }
                            storeInput(IPd: IPl, elementd: each)
                            let alphabet = getExcelColumnName(columnNumber: IP_i)
                            clipboard = clipboard + alphabet + String(IP_s+idx) + "+"
                            excelEntry(srcString: each, cellId: alphabet + String(IP_s+idx))
                        }
                    }
                    datainputview.downArrow.setImage(UIImage(named: "downArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
                }
                
                
                
                if right_bool{
                    for idx in 0..<padAry.count{
                        let IPl = String(IP_i+idx) + "," + String(IP_s)
                        if IP_i+idx <= 0 {
                            //it's
                        }else{
                            var each = padAry[idx]
                            if each == "-"{
                                if location.contains(IPl){
                                    let i = location.index(of: IPl)
                                    each = content[i!]
                                }
                            }
                            storeInput(IPd: IPl, elementd: each)
                            let alphabet = getExcelColumnName(columnNumber: IP_i+idx)
                            clipboard = clipboard + alphabet + String(IP_s+idx) + "+"
                            excelEntry(srcString: each, cellId: alphabet + String(IP_s))
                        }
                    }
                    datainputview.rightArrow.setImage(UIImage(named: "rightArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
                }
                
                break
                
            default:
                storeInput(IPd: IP, elementd: element)
                let alphabet = getExcelColumnName(columnNumber: IP_i)
                excelEntry(srcString: element, cellId: alphabet + String(IP_s))
                break
            }
            XLSV.pasteboard.string = clipboard
            //It makes better UX by shiftting the selected cell
            changeaffected.removeAll()
            if right_bool{
                currentindex = IndexPath(item:currentindex.item+1, section: currentindex.section)
            }
            
            if down_bool{
                currentindex = IndexPath(item:currentindex.item, section: currentindex.section+1)
            }
            cursor = String(currentindex.item) + "," + String(realRow(forDisplaySection: currentindex.section))
            
            stringboxText = element
            return
        }
        
        
        //it take care of empty string
        // storeInput already recalculates this cell itself (full or scoped,
        // see recalculateAfterEdit). f_content is dead (never read anywhere,
        // only ever .removeAll()'d), kept as a no-op like its sibling call sites.
        storeInput(IPd: IP, elementd: element)
        f_content.removeAll()

        //always excel, no such thing as csv case
        if element == ""{
            //TODO want to modify xml
            element = " "
        }
        excelEntry(srcString: element,cellId: getIndexlabel())
        
        //It makes better UX
        changeaffected.removeAll()
        if right_bool{
            currentindex = IndexPath(item:currentindex.item+1, section: currentindex.section)
        }
        
        if down_bool{
            currentindex = IndexPath(item:currentindex.item, section: currentindex.section+1)
        }
        cursor = String(currentindex.item) + "," + String(realRow(forDisplaySection: currentindex.section))
        stringboxText = element
        
        return
    }
    
    @objc func virtual_input(source:String,cellId:String){
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        appd.collectionViewCellSizeChanged = 0
        let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
        appd.wsSheetIndex = sheetIdx!
        print("wsSheetIndex",appd.wsSheetIndex)
        
//        let pasteboard = UIPasteboard.general
//        pasteboard.string = ""

        // See the matching comment on datainputFromOtherComtroller's call --
        // dead undo mechanism, skipped for CSV to avoid the COW-copy trap.
        if !isCSV {
            fontcolorClass.storeValues(rl:location,rc:content,rsize:ROWSIZE,csize:COLUMNSIZE)
        }

        var element = source
        if element.hasPrefix("=") {
            let targets = ["sum", "average", "min", "max"]
            for target in targets {
                // （options: .caseInsensitive）
                element = element.replacingOccurrences(
                    of: target,
                    with: target.uppercased(),
                    options: .caseInsensitive
                )
            }
        }

        
        //add more complicated functionality
        if autoComplete(src: element).count > 1 {
            element = autoComplete(src: element)
        }
        
        
        let IP :String = cursor   //String(currentindex!.item) + String(currentindex!.section)
        let t_item = IP.components(separatedBy: ",")[0]
        let t_section = IP.components(separatedBy: ",")[1]
        
        let IP_i = Int(t_item)!
        let IP_s = Int(t_section)!
        var checkInput = element.replacingOccurrences(of: "→", with: "").replacingOccurrences(of: "↓", with: "")
        
        if !element.contains("...") && !element.contains(":"){
            element = element.replacingOccurrences(of: "→", with: "").replacingOccurrences(of: "↓", with: "")
        }
        
        var collocation = -1
        if element.contains("→"){
            let checkAlpha = alphabetOnlyString(text: element)
            if columnNames.index(of: checkAlpha) != nil {
                collocation = columnNames.index(of: checkAlpha)!
                checkInput = checkInput.replacingOccurrences(of: checkAlpha, with: String(collocation))
            }
        }
        
        if (element.contains(":") && element.contains("↓"))  || (element.contains(":") && element.contains("←")) || (element.contains(":") && element.contains("↑"))  || (element.contains(":") && element.contains("→")) {
            fillFormatSource = fillFormatSnapshot(originKey: IP, originRef: getExcelColumnName(columnNumber: IP_i) + String(IP_s))
            defer { fillFormatSource = nil }
            
            element = element.replacingOccurrences(of: "→", with: "").replacingOccurrences(of: "↓", with: "").replacingOccurrences(of: "↑", with: "").replacingOccurrences(of: "←", with: "")
            //20200502
            switch UIDevice.current.userInterfaceIdiom {
            case .phone:
                //storeInput(IPd: IP, elementd: element) implement this function in iphone too? i dont know it is a good idea
                let padAry = element.components(separatedBy: ":")
                
                if down_bool {
                    for idx in 0..<padAry.count{
                        let IPl = String(IP_i) + "," + String(IP_s+idx)
                        if IP_s+idx <= 0 {
                            //it's
                        }else{
                            var each = padAry[idx]
                            if each == "-"{
                                if location.contains(IPl){
                                    let i = location.index(of: IPl)
                                    each = content[i!]
                                }
                            }
                            storeInput(IPd: IPl, elementd: each)
                            let alphabet = getExcelColumnName(columnNumber: IP_i)
                            clipboard = clipboard + alphabet + String(IP_s+idx) + "+"
                            excelEntry(srcString: each, cellId: alphabet + String(IP_s+idx))
                        }
                    }
                }
                
                if right_bool{
                    for idx in 0..<padAry.count{
                        let IPl = String(IP_i+idx) + "," + String(IP_s)
                        if IP_i+idx <= 0 {
                            //it's
                        }else{
                            var each = padAry[idx]
                            if each == "-"{
                                if location.contains(IPl){
                                    let i = location.index(of: IPl)
                                    each = content[i!]
                                }
                            }
                            storeInput(IPd: IPl, elementd: each)
                            let alphabet = getExcelColumnName(columnNumber: IP_i+idx)
                            clipboard = clipboard + alphabet + String(IP_s+idx) + "+"
                            excelEntry(srcString: each, cellId: alphabet + String(IP_s))
                        }
                    }
                }
                break
                
                
            case .pad:
                let padAry = element.components(separatedBy: ":")
                
                if down_bool {
                    for idx in 0..<padAry.count{
                        let IPl = String(IP_i) + "," + String(IP_s+idx)
                        if IP_s+idx <= 0 {
                            //it's
                        }else{
                            var each = padAry[idx]
                            if each == "-"{
                                if location.contains(IPl){
                                    let i = location.index(of: IPl)
                                    each = content[i!]
                                }
                            }
                            storeInput(IPd: IPl, elementd: each)
                            let alphabet = getExcelColumnName(columnNumber: IP_i)
                            clipboard = clipboard + alphabet + String(IP_s+idx) + "+"
                            excelEntry(srcString: each, cellId: alphabet + String(IP_s+idx))
                        }
                    }
                }
                
                
                
                if right_bool{
                    for idx in 0..<padAry.count{
                        let IPl = String(IP_i+idx) + "," + String(IP_s)
                        if IP_i+idx <= 0 {
                            //it's
                        }else{
                            var each = padAry[idx]
                            if each == "-"{
                                if location.contains(IPl){
                                    let i = location.index(of: IPl)
                                    each = content[i!]
                                }
                            }
                            storeInput(IPd: IPl, elementd: each)
                            let alphabet = getExcelColumnName(columnNumber: IP_i+idx)
                            clipboard = clipboard + alphabet + String(IP_s+idx) + "+"
                            excelEntry(srcString: each, cellId: alphabet + String(IP_s))
                        }
                    }
                }
                
                break
                
            default:
                storeInput(IPd: IP, elementd: element)
                let alphabet = getExcelColumnName(columnNumber: IP_i)
                excelEntry(srcString: element, cellId: alphabet + String(IP_s))
                break
            }
            XLSV.pasteboard.string = clipboard
            //It makes better UX
            changeaffected.removeAll()
            if right_bool{
                currentindex = IndexPath(item:currentindex.item+1, section: currentindex.section)
            }
            
            if down_bool{
                currentindex = IndexPath(item:currentindex.item, section: currentindex.section+1)
            }
            cursor = String(currentindex.item) + "," + String(realRow(forDisplaySection: currentindex.section))
            return
        }
        
        //it take care of empty string
        // storeInput already recalculates this cell itself (full or scoped,
        // see recalculateAfterEdit). f_content is dead (never read anywhere,
        // only ever .removeAll()'d), kept as a no-op like its sibling call sites.
        // Multi-cell drag-fill callers (fillFunctionInSelectedCellContent /
        // fillDateInSelectedCellContent) still run their own full
        // calculatormode_update_main() pass after their loop of virtual_input
        // calls completes, so correctness across a filled range is unaffected.
        storeInput(IPd: IP, elementd: element)
        f_content.removeAll()

        //always excel, no such thing as csv case
        if element == ""{
            //TODO want to modify xml
            element = " "
        }
        excelEntry(srcString: element,cellId: cellId) //cellId, AB44, A5,B4...
        
        //It makes better UX
        changeaffected.removeAll()
        if right_bool{
            currentindex = IndexPath(item:currentindex.item+1, section: currentindex.section)
        }
        
        if down_bool{
            currentindex = IndexPath(item:currentindex.item, section: currentindex.section+1)
        }
        cursor = String(currentindex.item) + "," + String(realRow(forDisplaySection: currentindex.section))
        return
    }
    
    func excelEntry(srcString:String,cellId:String) -> Bool?
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        var element = srcString
        
        // \ / ? * : [ ] escaping command chars to literal
        let invalidChars = CharacterSet(charactersIn: "\\\"")
        element = element.components(separatedBy: invalidChars).joined()
        
        if isExcel && srcString.count > 0{
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            //excel work

            //https://p-space.jp/index.php/development/open-xml-sdk/84-openxmlsdk8
            //TODO save as a formula
            //if !element.hasPrefix("="){//mathematical expression doesnt support in Excel
                //update sheet1,or2,or3 or xml each data entry
                //date object
                //hh:mm case MAX 24*60*60[s]
            //TODO comment out for now
//                let hhmm = element.components(separatedBy: ":")
//                if hhmm.count == 2, let hh = Decimal(string: hhmm[0]), let mm = Decimal(string: hhmm[1]) {
//                    // Ensure hhmm array has two elements and both are successfully converted to Decimal
//                    
//                    // Calculate total number of seconds in a day
//                    let max = Decimal(24) * Decimal(60) * Decimal(60)
//                    
//                    // Calculate total number of seconds from HH:MM format
//                    let divid = hh * Decimal(60) * Decimal(60) + mm * Decimal(60)
//                    
//                    // Calculate the fraction representing the time
//                    element = String(describing: divid / max)
//                    numFmt = 20
//                }
//                
//                //date conversion
//                let dateString = element
//                // Create a DateFormatter to parse the date string
//                let dateFormatter = DateFormatter()
//                
//                // Create a DateFormatter to parse the date string
//                let dateFormatter2 = DateFormatter()
//                dateFormatter2.dateFormat = "MM/dd/yyyy"
//                
//                // Parse the date string
//                if let date = dateFormatter2.date(from: dateString) {
//                    // Define the Excel base date (January 1, 1900)
//                    let excelBaseDate = DateComponents(year: 1899, month: 12, day: 30)
//                    let calendar = Calendar(identifier: .gregorian)
//                    let excelBaseDateTimeInterval = calendar.date(from: excelBaseDate)!.timeIntervalSinceReferenceDate
//                    
//                    // Calculate the time interval between the given date and the Excel base date
//                    let dateTimeInterval = date.timeIntervalSinceReferenceDate
//                    let excelDateTimeInterval = dateTimeInterval - excelBaseDateTimeInterval
//                    
//                    // Calculate the corresponding serial number
//                    let serialNumber = Int(excelDateTimeInterval / (24 * 60 * 60))
//                    
//                    print("Excel serial number:", serialNumber) // Output: 39448
//                    element = String(serialNumber)
//                    numFmt = 14
//                    
//                }
                
            if element == " "{
                element = ""
            }
            let f_idx = f_location_alphabet.firstIndex(of: getIndexlabelForExcel())
            var calculated = ""
            if (f_idx != nil){
                calculated = f_calculated[f_idx!]
            }
            // Deferred write (see PendingXlsxChangeSet.swift): record in memory
            // instead of calling testUpdateStringBox on every keystroke. The
            // real xlsx write only happens at Export/Save/sheet-management ops/
            // the daily-backup dialog/backgrounding (flushPendingXlsxChangesIfNeeded).
            pendingXlsxChanges.record(sheetIndex: appd.wsSheetIndex, cellId: cellId, content: element, calculatedValue: calculated)
            if let fill = fillFormatSource, cellId != fill.originRef {
                pendingStyleChanges.record(sheetIndex: appd.wsSheetIndex, cellId: cellId,
                                           textColorHex: fill.style.textColorHex, fillColorHex: fill.style.fillColorHex,
                                           fontSize: fill.style.fontSize, bold: fill.style.bold,
                                           italic: fill.style.italic, underline: fill.style.underline,
                                           strike: fill.style.strike, fontName: fill.style.fontName)
                if let gridKey = PendingStyleEditKey(sheetIndex: appd.wsSheetIndex, cellId: cellId).gridKey,
                   let i = locationIndex(for: gridKey) {
                    applyStyleEditToSlot(fill.style, at: i)
                }
            }
            updateUnsavedDataReminderVisibility()
        }
        return true
    }
    
    //for delete purpose
    func excelEntryBulk(srcString:String,cellId:String,bka:[String] = [])
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        var element = srcString
        if isExcel && srcString.count > 0{
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            //excel work
            // numFmt is computed by the date/time parsing below but no longer
            // consumed (used to be passed to testUpdateStringBox) -- kept as a
            // no-op sink since this whole function has zero call sites today
            // (see the deferred-write comment above excelEntry) and the
            // element-mutation side effects below still matter if it's ever
            // wired up.
            var numFmt = 0

            //https://p-space.jp/index.php/development/open-xml-sdk/84-openxmlsdk8
            //TODO save as a formula
            //if !element.hasPrefix("="){//mathematical expression doesnt support in Excel
                //update sheet1,or2,or3 or xml each data entry
                //date object
                //hh:mm case MAX 24*60*60[s]
                let hhmm = element.components(separatedBy: ":")
                if hhmm.count == 2, let hh = Decimal(string: hhmm[0]), let mm = Decimal(string: hhmm[1]) {
                    // Ensure hhmm array has two elements and both are successfully converted to Decimal
                    
                    // Calculate total number of seconds in a day
                    let max = Decimal(24) * Decimal(60) * Decimal(60)
                    
                    // Calculate total number of seconds from HH:MM format
                    let divid = hh * Decimal(60) * Decimal(60) + mm * Decimal(60)
                    
                    // Calculate the fraction representing the time
                    element = String(describing: divid / max)
                    numFmt = 20
                }
                
                //date conversion
                let dateString = element
                // Create a DateFormatter to parse the date string
                let dateFormatter = DateFormatter()
                
                // Create a DateFormatter to parse the date string
                let dateFormatter2 = DateFormatter()
                dateFormatter2.dateFormat = "MM/dd/yyyy"
                
                // Parse the date string
                if let date = dateFormatter2.date(from: dateString) {
                    // Define the Excel base date (January 1, 1900)
                    let excelBaseDate = DateComponents(year: 1899, month: 12, day: 30)
                    let calendar = Calendar(identifier: .gregorian)
                    let excelBaseDateTimeInterval = calendar.date(from: excelBaseDate)!.timeIntervalSinceReferenceDate
                    
                    // Calculate the time interval between the given date and the Excel base date
                    let dateTimeInterval = date.timeIntervalSinceReferenceDate
                    let excelDateTimeInterval = dateTimeInterval - excelBaseDateTimeInterval
                    
                    // Calculate the corresponding serial number
                    let serialNumber = Int(excelDateTimeInterval / (24 * 60 * 60))
                    
                    print("Excel serial number:", serialNumber) // Output: 39448
                    element = String(serialNumber)
                    numFmt = 14
                    
                }
                
            if element == " "{
                element = ""
            }
            // Deferred write, same as excelEntry -- record the primary cell and
            // every bulk-delete target as cleared instead of writing to disk.
            pendingXlsxChanges.record(sheetIndex: appd.wsSheetIndex, cellId: cellId, content: element, calculatedValue: "")
            for clearedCellId in bka {
                pendingXlsxChanges.record(sheetIndex: appd.wsSheetIndex, cellId: clearedCellId, content: "", calculatedValue: "")
            }
            updateUnsavedDataReminderVisibility()
        }
    }

    //rowDeleteOperation
    func excelRowsDelete(rowRange:[Int] = [])
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if isExcel {
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            
            //fp: String = "", cellIdxString:String = "", ovwritten:[String] = [], ovwriting:[String] = []
            _ = serviceInstance.testRowsDeleteBox(fp: local_xlsx_file_path.isEmpty ? "" : local_xlsx_file_path, rowRange: rowRange, locationInExcel: locationInExcel)
            
            //sheet cell get touched
            appd.collectionViewCellSizeChanged = 1
            appd.cswLocation.removeAll()
            appd.customSizedWidth.removeAll()
            appd.cshLocation.removeAll()
            appd.customSizedHeight.removeAll()
            
            
            f_calculated.removeAll()
            f_content.removeAll()
            content.removeAll()
            location.removeAll()
            f_location_alphabet.removeAll()
            
            //print("sheet changed",indexPath.item)
            stringboxText = ""
        
            print("go to file view")
           
           
            
            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
//                self.present(targetViewController, animated: true, completion: nil)
                self.loadExcelSheet(idx: appd.wsSheetIndex){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                }
                
            }
        }
    }
    
    //excelRowsAdd
    func excelRowsAdd(rowRange:[Int] = [])
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if isExcel {
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            
            //fp: String = "", cellIdxString:String = "", ovwritten:[String] = [], ovwriting:[String] = []
            _ = serviceInstance.testRowsAddBox(fp: local_xlsx_file_path.isEmpty ? "" : local_xlsx_file_path, rowRange: rowRange, locationInExcel: locationInExcel)
            
            //sheet cell get touched
            appd.collectionViewCellSizeChanged = 1
            appd.cswLocation.removeAll()
            appd.customSizedWidth.removeAll()
            appd.cshLocation.removeAll()
            appd.customSizedHeight.removeAll()
            
            
            f_calculated.removeAll()
            f_content.removeAll()
            content.removeAll()
            location.removeAll()
            f_location_alphabet.removeAll()
            
            //print("sheet changed",indexPath.item)
            stringboxText = ""
        
            print("go to file view")
           
           
            
            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
                self.loadExcelSheet(idx: appd.wsSheetIndex){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                }
                
            }
        }
    }
    
    //excelRowsAdd
    func excelColsAdd(colRange:[Int] = [])
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if isExcel {
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            
            //fp: String = "", cellIdxString:String = "", ovwritten:[String] = [], ovwriting:[String] = []
            _ = serviceInstance.testColsAddBox(fp: local_xlsx_file_path.isEmpty ? "" : local_xlsx_file_path, colRange: colRange, locationInExcel: locationInExcel)
            
            //sheet cell get touched
            appd.collectionViewCellSizeChanged = 1
            appd.cswLocation.removeAll()
            appd.customSizedWidth.removeAll()
            appd.cshLocation.removeAll()
            appd.customSizedHeight.removeAll()
            
            
            f_calculated.removeAll()
            f_content.removeAll()
            content.removeAll()
            location.removeAll()
            f_location_alphabet.removeAll()
            
            //print("sheet changed",indexPath.item)
            stringboxText = ""
        
            print("go to file view")
           
           
            
            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
//                self.present(targetViewController, animated: true, completion: nil)
                self.loadExcelSheet(idx: appd.wsSheetIndex){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                }
                
            }
        }
    }
    
    func excelColsDelete(colRange:[Int] = [])
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if isExcel {
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            
            //fp: String = "", cellIdxString:String = "", ovwritten:[String] = [], ovwriting:[String] = []
            _ = serviceInstance.testColsDeleteBox(fp: local_xlsx_file_path.isEmpty ? "" : local_xlsx_file_path, colRange: colRange, locationInExcel: locationInExcel)
            
            //sheet cell get touched
            appd.collectionViewCellSizeChanged = 1
            appd.cswLocation.removeAll()
            appd.customSizedWidth.removeAll()
            appd.cshLocation.removeAll()
            appd.customSizedHeight.removeAll()
            
            
            f_calculated.removeAll()
            f_content.removeAll()
            content.removeAll()
            location.removeAll()
            f_location_alphabet.removeAll()
            
            //print("sheet changed",indexPath.item)
            stringboxText = ""
        
            print("go to file view")
           
           
            
            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
//                self.present(targetViewController, animated: true, completion: nil)
                self.loadExcelSheet(idx: appd.wsSheetIndex){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                }
            }
        }
    }
    
    func excelCopySheet(filename:String = "")
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if isExcel {
            // Structural sheet operation reading straight off disk -- must see
            // any not-yet-flushed edits first (see PendingXlsxChangeSet.swift).
            flushPendingXlsxChangesIfNeeded()

            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            // The whole sheet is copied (SheetDuplicator): column widths,
            // views, page setup, tables. The loaded sheet's real archive path
            // when known, else the sheetN.xml naming the rest of the app uses.
            let source = appd.loadedSheetArchivePath.isEmpty
                ? "xl/worksheets/sheet\(appd.wsSheetIndex).xml"
                : appd.loadedSheetArchivePath
            excelAddSheet(filename: filename, duplicateSourcePath: source)
        }
    }
    
    func excelAddSheet(filename:String = "", duplicateSourcePath: String? = nil)
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if isExcel {
            // Structural sheet operation -- see the matching comment in excelCopySheet.
            // Harmless no-op here when already flushed by an excelCopySheet caller.
            flushPendingXlsxChangesIfNeeded()

            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            
            
            print("wsSheetIndex",appd.wsSheetIndex)
            let message = PanelStrings.setSheetName
            let yes = "OK"
            let no = PanelStrings.no
            let locationstr = (NSLocale.preferredLanguages[0] as String?)!
            
            
            let alert = UIAlertController(title: PanelStrings.sheetName, message: message, preferredStyle: .alert)
            alert.addTextField()
            
            
            let confirmAction = UIAlertAction(title: yes, style: .default, handler: { action in
                var name = alert.textFields?[0].text
                
                let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
                
                //fp: String = "", cellIdxString:String = "", ovwritten:[String] = [], ovwriting:[String] = []
                let today: Date = Date()
                let dateFormatter: DateFormatter = DateFormatter()
                dateFormatter.dateFormat = "MM-dd-yyyy HH-mm-ss"
                if name == "" || (self.localFileNames.firstIndex(of: name!) != nil){
                    name = dateFormatter.string(from: today)
                }
            
                _ = serviceInstance.testAddSheetBox(fp: self.local_xlsx_file_path.isEmpty ? "" : self.local_xlsx_file_path,filename: name!, duplicateSourcePath: duplicateSourcePath)
                
                //Not got a new sheet in appd .. seems working
                let ic = iCloudViewController()
                ic.getExcelSheetNamesAndIds(path: self.local_xlsx_file_path)
                
                // The add can fail on a workbook it can't handle (the file is
                // then left unchanged) -- say so instead of crashing here.
                guard let nameId = appd.sheetNames.firstIndex(of: name!),
                      nameId < appd.sheetNameIds.count,
                      let newSheetIndex = Int(appd.sheetNameIds[nameId]) else {
                    let failed = UIAlertController(title: PanelStrings.error, message: PanelStrings.sheetAddFailed, preferredStyle: .alert)
                    failed.addAction(UIAlertAction(title: "OK", style: .default))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        self.present(failed, animated: true)
                    }
                    return
                }
                appd.wsSheetIndex = newSheetIndex
                
                
                //sheet cell get touched
                appd.collectionViewCellSizeChanged = 1
                appd.cswLocation.removeAll()
                appd.customSizedWidth.removeAll()
                appd.cshLocation.removeAll()
                appd.customSizedHeight.removeAll()
                
                
                self.f_calculated.removeAll()
                self.f_content.removeAll()
                self.content.removeAll()
                self.location.removeAll()
                self.f_location_alphabet.removeAll()
                
                //print("sheet changed",indexPath.item)
                self.stringboxText = ""
            
                print("go to file view")
               
                DispatchQueue.main.async {
                    self.loadExcelSheet(idx: Int(appd.wsSheetIndex)){
//                        print("after_sheetNameIds",appd.sheetNameIds)
//                        print("after_Names",appd.sheetNames)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            if let index = self.localFileNames.firstIndex(of: name!) {
                                self.currentFileNameCollectionViewIdx = IndexPath(item: index, section: 0)
                                self.FileCollectionView.reloadData()
                                self.myCollectionView.reloadData()
                            }else{
                                print("Index not found, something went wrong")
                            }
                        }
                    }
                }
                
//                // Present the target view controller after LoadingFileController's view has appeared
//                DispatchQueue.main.async {
//    //                self.present(targetViewController, animated: true, completion: nil)
//                    self.loadExcelSheet(idx: appd.wsSheetIndex){
//                        // Assuming `collectionView` is your UICollectionView instance
//                        if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
//                            customLayout.resetCellAttrsDictionaryItemZindex()
//                            customLayout.prepare()
//                            customLayout.invalidateLayout() // Call the method on the instance
//                            self.myCollectionView.reloadData()
//                            self.FileCollectionView.reloadData()
//                        } else {
//                            print("CustomCollectionViewLayout is not set as the current layout")
//                        }
//                    }
//                    
//                }
                
                if (self.customview2 != nil){
                    self.customview2.removeFromSuperview()
                }
                
            })
            
            alert.addAction(confirmAction)
            alert.addAction(UIAlertAction(title: no, style: .default, handler: nil))
            self.present(alert, animated: true)
        }
    }
    
    func excelDeleteSheet(filename:String = "")
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        
        if appd.sheetNames.count <= 1 {
            let errorAlert = UIAlertController(title: PanelStrings.error, message: PanelStrings.needOneSheet, preferredStyle: .alert)
            errorAlert.addAction(UIAlertAction(title: "OK", style: .default))
            self.present(errorAlert, animated: true)
            return
        }
        
        if isExcel {
            // Structural sheet operation -- see the matching comment in excelCopySheet.
            flushPendingXlsxChangesIfNeeded()

            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            let message = PanelStrings.setSheetName
            let yes = "OK"
            let no = PanelStrings.no
            let locationstr = (NSLocale.preferredLanguages[0] as String?)!
            
            
            let alert = UIAlertController(title: PanelStrings.sheetName, message: message, preferredStyle: .alert)
            alert.addTextField()
            
            alert.textFields?[0].text = localFileNames[currentFileNameCollectionViewIdx.item]
            
            let confirmAction = UIAlertAction(title: yes, style: .default, handler: { action in
                
                var name = alert.textFields?[0].text
                
                let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
                
                //fp: String = "", cellIdxString:String = "", ovwritten:[String] = [], ovwriting:[String] = []
                let today: Date = Date()
                let dateFormatter: DateFormatter = DateFormatter()
                dateFormatter.dateFormat = "MM-dd-yyyy HH-mm-ss"
                if name == ""{
                    name = dateFormatter.string(from: today)
                }
                print("before",appd.sheetNameIds)
                print("before",appd.sheetNames)
                _ = serviceInstance.testDeleteSheetBox(fp: self.local_xlsx_file_path.isEmpty ? "" : self.local_xlsx_file_path,sheetname: name!)
                
                //sheet cell get touched
                appd.collectionViewCellSizeChanged = 1
                appd.cswLocation.removeAll()
                appd.customSizedWidth.removeAll()
                appd.cshLocation.removeAll()
                appd.customSizedHeight.removeAll()
                
                self.f_calculated.removeAll()
                self.f_content.removeAll()
                self.content.removeAll()
                self.location.removeAll()
                self.f_location_alphabet.removeAll()
                
                //print("sheet changed",indexPath.item)
                self.stringboxText = ""
            
                print("go to file view")
                
                DispatchQueue.main.async {
                    appd.sheetNameIds.remove(at: Int(self.currentFileNameCollectionViewIdx.item))
                    appd.sheetNames.remove(at: Int(self.currentFileNameCollectionViewIdx.item))
                    appd.wsSheetIndex = Int(appd.sheetNameIds.first!)!
                    self.loadExcelSheet(idx: Int(appd.sheetNameIds.first!)!){
                        self.currentFileNameCollectionViewIdx = IndexPath(item: 0, section: 0)
                        self.FileCollectionView.reloadData()
                        self.myCollectionView.reloadData()
                        // Assuming `collectionView` is your UICollectionView instance
                    }
                }
               
                // Present the target view controller after LoadingFileController's view has appeared
                //self.customview2.removeFromSuperview()
                
            })
            
            alert.addAction(confirmAction)
            alert.addAction(UIAlertAction(title: no, style: .default, handler: nil))
            self.present(alert, animated: true)
        }
    }
    
    func excelChangeSheetName(filename:String = "")
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        
        
        
        if isExcel {
            // Structural sheet operation -- see the matching comment in excelCopySheet.
            flushPendingXlsxChangesIfNeeded()

            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            let message = PanelStrings.setNewSheetName
            let yes = "OK"
            let no = PanelStrings.no
            let locationstr = (NSLocale.preferredLanguages[0] as String?)!
            
            
            let alert = UIAlertController(title: PanelStrings.newSheetName, message: message, preferredStyle: .alert)
            alert.addTextField()
            
            let oldname = localFileNames[currentFileNameCollectionViewIdx.item]
            alert.textFields?[0].text = localFileNames[currentFileNameCollectionViewIdx.item]
            
            let confirmAction = UIAlertAction(title: yes, style: .default, handler: { action in
                
                var name = alert.textFields?[0].text ?? ""
                
                name = name.replacingOccurrences(of: "&", with: "&amp;")
                                         .replacingOccurrences(of: "<", with: "&lt;")
                
                if let index = self.localFileNames.firstIndex(of: name) {
                    let errorAlert = UIAlertController(title: PanelStrings.error, message: PanelStrings.duplicateSheetName, preferredStyle: .alert)
                    errorAlert.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(errorAlert, animated: true)
                    return
                }
                
             
                
                let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
                
                //fp: String = "", cellIdxString:String = "", ovwritten:[String] = [], ovwriting:[String] = []
                let today: Date = Date()
                let dateFormatter: DateFormatter = DateFormatter()
                dateFormatter.dateFormat = "MM-dd-yyyy HH-mm-ss"
                if name == ""{
                    name = dateFormatter.string(from: today)
                }
                print("before",appd.sheetNameIds)
                print("before",appd.sheetNames)
                _ = serviceInstance.testChangeSheetNameBox(fp: self.local_xlsx_file_path.isEmpty ? "" : self.local_xlsx_file_path,sheetname: oldname,newsheetname: name)
                
                //sheet cell get touched
                appd.collectionViewCellSizeChanged = 1
                appd.cswLocation.removeAll()
                appd.customSizedWidth.removeAll()
                appd.cshLocation.removeAll()
                appd.customSizedHeight.removeAll()
                
                self.f_calculated.removeAll()
                self.f_content.removeAll()
                self.content.removeAll()
                self.location.removeAll()
                self.f_location_alphabet.removeAll()
                
                //print("sheet changed",indexPath.item)
                self.stringboxText = ""
            
                print("go to file view")
                
                DispatchQueue.main.async {
                    appd.sheetNameIds.removeAll()
                    appd.sheetNames.removeAll()
                    appd.wsSheetIndex = Int(appd.wsSheetIndex)
                    self.loadExcelSheet(idx: Int(appd.wsSheetIndex)){
                        print("after_sheetNameIds",appd.sheetNameIds)
                        print("after_Names",appd.sheetNames)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            if let index = self.localFileNames.firstIndex(of: name) {
                                self.currentFileNameCollectionViewIdx = IndexPath(item: index, section: 0)
                                self.FileCollectionView.reloadData()
                            }
                        }
                    }
                }
               
                // Present the target view controller after LoadingFileController's view has appeared
                //self.customview2.removeFromSuperview()
                
            })
            
            alert.addAction(confirmAction)
            alert.addAction(UIAlertAction(title: no, style: .default, handler: nil))
            self.present(alert, animated: true)
        }
    }
    
    func storeInput(IPd:String, elementd:String)
    {
        // storeInput is the single chokepoint every cell content commit passes
        // through (typing + Enter, paste, formula results, clear), so this is
        // where runtime edit history gets recorded rather than at each caller.
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let oldValue = locationIndex(for: IPd).map { content[$0] } ?? ""
        if oldValue != elementd {
            let record = CellEditRecord(location: IPd, oldValue: oldValue, newValue: elementd, timestamp: Date())
            appd.editHistory.append(record)
            undoStack.record(record)
        }

        if elementd.replacingOccurrences(of: " ", with: "").count > 0{
            if let i = locationIndex(for: IPd) {

                content[i] = elementd
                location[i] = IPd

                // location[i] still equals IPd (that's how i was found), so
                // locationInExcel[i] is already correct -- no rebuild needed.
                if !isCSV {
                    recalculateAfterEdit(index: i, posKey: IPd)
                }

            }else{
                content.append(elementd)
                location.append(IPd)
                // cellStyleId must stay in lockstep with content/location -- a
                // new cell that skips this leaves cellStyleId.count one short,
                // which makes resolveCellStyles() bail (silently) for EVERY
                // cell, not just this one (see the guard at the top of
                // resolveCellStyles()). A brand-new cell typed by the user
                // (as opposed to one loaded from the original xlsx) has no
                // explicit style, matching cellStyleId's own "" convention.
                cellStyleId.append("")
                // Same lockstep requirement as cellStyleId above, and the
                // same reasoning: a brand-new user-typed cell has no
                // preserved formula fragment to carry forward.
                cellFormulaXml.append("")

                // A new cell starts with the plain look. (Carrying the 🎨
                // panel's last pick onto typed cells was removed 2026-12-04:
                // it was invisible until you typed. Style a range instead.)
                textsize.append("10")
                bgcolor.append("white")
                tcolor.append("black")

                // First entry into a previously-empty cell -- locationInExcel
                // needs a matching new entry appended (not rebuilt from scratch;
                // a full rebuild here was measured at 4.68s/keystroke on a
                // 100k-row file, with calculatormode_update_main() immediately
                // after it -- long enough to get the app killed by the watchdog
                // mid-calculation).
                if !isCSV {
                    let newIndex = content.count - 1
                    let parts = IPd.components(separatedBy: ",")
                    if let colStr = parts.first, let colInt = Int(colStr), let rowStr = parts.last {
                        let ref = getExcelColumnName(columnNumber: colInt) + rowStr
                        locationInExcel.append(ref)
                    } else {
                        locationInExcel.append("")
                    }
                    recalculateAfterEdit(index: newIndex, posKey: IPd)
                }
            }
        }else{
            if let i = locationIndex(for: IPd) {
                content.remove(at: i)
                location.remove(at: i)
                textsize.remove(at: i)
                bgcolor.remove(at: i)
                tcolor.remove(at: i)
                if i < cellStyleId.count {
                    cellStyleId.remove(at: i)
                }
                if !isCSV {
                    if i < locationInExcel.count {
                        locationInExcel.remove(at: i)
                    }
                    // Index-aligned with content/location like locationInExcel;
                    // leaving it behind shifted every later cell's formula
                    // fragment by one, which testRangeOperationsBox (row/col
                    // insert-delete) then wrote onto the wrong cells.
                    if i < cellFormulaXml.count {
                        cellFormulaXml.remove(at: i)
                    }
                    removeFormulaEntry(posKey: IPd)
                }
            }
        }

        // locationInExcel is updated incrementally above (just the touched
        // cell). f_location/f_calculated go through recalculateAfterEdit,
        // which is either a full calculatormode_update_main() rebuild (formulas
        // stay live everywhere) or the scoped recalculateSingleCell() (only the
        // edited cell updates immediately), per AppDelegate.fullFormulaRecalcEnabled
        // -- see SettingsViewController for the user-facing toggle.
    }

    // Reads AppDelegate.fullFormulaRecalcEnabled (user setting, see
    // SettingsViewController) to decide whether an edit triggers a full
    // whole-sheet recalc or just recalculates the cell that was touched.
    private func recalculateAfterEdit(index: Int, posKey: String) {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if appd.fullFormulaRecalcEnabled {
            calculatormode_update_main()
        } else {
            recalculateSingleCell(index: index, posKey: posKey)
        }
    }

    func saveuserD() {
        // location/content used to be dumped here in full (NEWTMLOCATION/
        // NEWTMCONTENT) on every single cell-edit commit, each followed by an
        // explicit synchronize() -- UserDefaults.set() already persists on its
        // own, synchronize() just forces a redundant synchronous full-plist
        // flush, and for a large sheet (100k+ cells) that's a severe freeze on
        // every return-key press. Nothing in the three active view controllers
        // ever reads those two keys back (only orphaned legacy screens do:
        // CalcViewController, SearchController, SharedReadFile, StyleReadFile,
        // inDevViewController -- none reachable from the current app flow), so
        // this was pure cost for no benefit. NEWCsize/NEWRsize are still read
        // back elsewhere (initString/initSheetData/isExcelSheetData's CSV
        // branch), so those stay -- just without synchronize().
        let appheight = UserDefaults.standard
        appheight.set(COLUMNSIZE, forKey: "NEWCsize")

        let appheight2 = UserDefaults.standard
        appheight2.set(ROWSIZE, forKey: "NEWRsize")
    }

    func alphabetOnlyString(text: String) -> String {
        let okayChars = Set("ABCDEFGHIJKLKMNOPQRSTUVWXYZ")
        return text.filter {okayChars.contains($0) }
    }

    // Used to dump bgcolor/tcolor/textsize (full sheet, every cell) into
    // UserDefaults on every cell-edit commit, each followed by an explicit
    // synchronize() -- same cost/dead-weight class as saveuserD's removed
    // writes above. Kept as a no-op rather than deleting the call sites, since
    // this is called from several places.
    func saveuserF(){

        
    }
    
    
    func show3() {
        
        if customview3 != nil{
            
            customview3.removeFromSuperview()
        }
        
        switch tag_int {
        case 0:
            customview3 = Customview3(frame: CGRect(x:5,y:50, width: 250,height: 155))
            break
        case 1:
            customview3 = Customview3(frame: CGRect(x:5,y:50, width: 250,height: 155))
            break
        case 2:
            customview3 = Customview3(frame: CGRect(x:5,y:50, width: 250,height: 155))
            break
        case 3:
            customview3 = Customview3(frame: CGRect(x:5,y:10, width: 250,height: 155))
            break
        case 4:
            customview3 = Customview3(frame: CGRect(x:5,y:200, width: 250,height: 155))
            break
        case 5:
            customview3 = Customview3(frame: CGRect(x:5,y:190, width: 250,height: 155))
            break
            
            
            
            
            
        default:
            customview3 = Customview3(frame: CGRect(x:5,y:150, width: 235,height: 155))
            break
            
        }
        
        
        
        
        customview3.layer.borderWidth = 1
        
        customview3.layer.cornerRadius = 8;
        
        
        customview3.layer.borderColor = UIColor.black.cgColor
        
        customview3.closebutton.addTarget(self, action: #selector(close), for: UIControl.Event.touchUpInside)
        
        
        //customview3.backbutton.addTarget(self, action: #selector(back2(_:)), for: UIControl.Event.touchUpInside)
        
        customview3.mcselector.addTarget(self, action: #selector(sliderValueChangedsearch), for: UIControl.Event.valueChanged)
        
        
        customview3.searchkbutton.addTarget(self, action: #selector(search), for: UIControl.Event.touchUpInside)
        
        customview3.replaceokbutton.addTarget(self, action: #selector(replace), for: UIControl.Event.touchUpInside)
        
        
        self.view.addSubview(customview3)
    }
    
    @objc func sliderValueChangedsearch(_ sender:Any){
        
        csview = !csview
    }
    
    @objc func search(){
        changeaffected.removeAll()
        search_text = customview3.searchfield.text!
        if customview3.mcselector.selectedSegmentIndex == 0 {
            for i in 0..<content.count {
                if content[i] == search_text{
                    changeaffected.append(location[i])
                }
            }
        }else {
            for i in 0..<content.count {
                if content[i].contains(search_text){
                    changeaffected.append(location[i])
                }
            }
        }
        saveuserD()
        myCollectionView.reloadData()
    }
    
    @objc func replace(){
        changeaffected.removeAll()
        search_text = customview3.searchfield.text!
        //complete
        if customview3.mcselector.selectedSegmentIndex == 0 {
            for i in 0..<content.count {
                if content[i] == search_text{
                    content[i] = customview3.replacefield.text!
                    changeaffected.append(location[i])
                    //TODO update sharedstring
                }
            }
        //partly
        }else {
            for i in 0..<content.count {
                if content[i].contains(search_text){
                    content[i] = content[i].replacingOccurrences(of: search_text, with: customview3.replacefield.text!)
                    changeaffected.append(location[i])
                    //TODO update sharedstring
                }
            }
        }
        
        myCollectionView.reloadData()
    }
    
    @objc func
    excel_sum_each(fidx:Int,fc:[String],fl:[String],fle:[String],fr:[String],lc:[String],ll:[String],lle:[String],lr:[String])->String{
        if fc[fidx].hasPrefix("=SUM("){
            return ExcelHelper().excel_sum(src: fc[fidx].uppercased(), cursor:fl[fidx],fc: fc,fl: fl,fle: fle,fr: fr,lc: lc,ll:ll,lle: lle,lr: lr)
        }
        return "calculation error"
    }
    
    @objc func excel_average_each(fidx:Int,fc:[String],fl:[String],fle:[String],fr:[String],lc:[String],ll:[String],lle:[String],lr:[String])->String{
        if fc[fidx].hasPrefix("=AVERAGE("){
            return ExcelHelper().excel_average(src: fc[fidx].uppercased(), cursor:fl[fidx],fc: fc,fl: fl,fle: fle,fr: fr,lc: lc,ll:ll,lle: lle,lr: lr)
        }
        return "calculation error"
    }
    
    @objc func excel_min_each(fidx:Int,fc:[String],fl:[String],fle:[String],fr:[String],lc:[String],ll:[String],lle:[String],lr:[String])->String{
        if fc[fidx].hasPrefix("=MIN("){
            return ExcelHelper().excel_min(src: fc[fidx].uppercased(), cursor:fl[fidx],fc: fc,fl: fl,fle: fle,fr: fr,lc: lc,ll:ll,lle: lle,lr: lr)
        }
        return "calculation error"
    }
    
    @objc func excel_max_each(fidx:Int,fc:[String],fl:[String],fle:[String],fr:[String],lc:[String],ll:[String],lle:[String],lr:[String])->String{
        if fc[fidx].hasPrefix("=MAX("){
            return ExcelHelper().excel_max(src: fc[fidx].uppercased(), cursor:fl[fidx],fc: fc,fl: fl,fle: fle,fr: fr,lc: lc,ll:ll,lle: lle,lr: lr)
        }
        return "calculation error"
    }
    
    func applyValue(formula: String, ref: String, value: String) -> String {
        let pattern = "\\b\(ref)(?!\\d)"
        
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return formula
        }
        
        let range = NSRange(location: 0, length: formula.utf16.count)
        return regex.stringByReplacingMatches(in: formula, options: [], range: range, withTemplate: value)
    }
    
    func isReadyToCalculate(expression:String) -> Bool{
        let charset: Set<Character> = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        if expression.contains(where: { charset.contains($0) }) {
            return false
        }
        return true
    }

    // Removes posKey's entry from f_location/f_location_alphabet/f_calculated,
    // if it has one -- used when a cell that used to hold a formula gets
    // overwritten with plain content or cleared entirely.
    private func removeFormulaEntry(posKey: String) {
        if let k = fLocationIndex(for: posKey) {
            f_calculated.remove(at: k)
            f_location_alphabet.remove(at: k)
            f_location.remove(at: k)
            invalidateFLocationIndexCache()
        }
    }

    // Scoped counterpart to calculatormode_update_main() -- recalculates just
    // the one cell that was actually edited (via storeInput's "edit" or "first
    // entry" cases) instead of rebuilding f_location/f_calculated for every
    // formula cell in the sheet. On a 100k-row file, calculatormode_update_main's
    // substitution loop is O(formulas * literals) and its own comment already
    // documents this as a crash risk at scale -- confirmed live via a PERF log
    // showing storeInput's own initExcelLocation() alone costing 4.68s per
    // keystroke, with calculatormode_update_main immediately after it and no
    // completion log, i.e. the app was killed mid-calculation. Used when
    // AppDelegate.fullFormulaRecalcEnabled is off (see recalculateAfterEdit).
    //
    // Tradeoff (accepted): this only updates the cell you just edited. Any OTHER
    // formula cell elsewhere that references this one will keep showing its
    // previously-computed value until it is itself re-entered -- formulas are no
    // longer "live" across the whole sheet on every edit. SUM/AVERAGE/MIN/MAX
    // still fall back to the full calculatormode_update_main() pass below, since
    // ExcelHelper's excel_sum/average/min/max already scan every literal cell
    // internally to resolve a range regardless of how they're called, so scoping
    // just this call site wouldn't avoid that cost anyway -- only direct
    // reference/arithmetic formulas (e.g. "=O2*2") get the fast path, which is
    // also exactly the case that was observed crashing.
    // The result Excel saved in the file for this formula cell, used when XLSV's own
    // evaluator can't compute it (unsupported function, table reference, text result...).
    // Only while the formula is still the one loaded from the file, so an edited formula
    // never shows a stale value. Inputs edited in-app can still leave it stale until the
    // file is recalculated in Excel.
    private func savedFormulaResult(key: String, formula: String) -> String? {
        let appd: AppDelegate = UIApplication.shared.delegate as! AppDelegate
        guard let saved = appd.formulaCachedValues[key] else { return nil }
        let strip = { (f: String) in f.replacingOccurrences(of: " ", with: "") }
        return strip(saved.formula) == strip(formula) ? saved.value : nil
    }

    // Re-evaluates conditional formatting against the current values (formula
    // results from f_calculated, text without the CellText apostrophe).
    func refreshConditionalFormats() {
        guard !sheetConditionalFormats.isEmpty else {
            if !cfLooks.isEmpty { cfLooks = [:] }
            return
        }
        cfLooks = sheetConditionalFormats.evaluate(keys: location) { key in
            if let k = self.fLocationIndex(for: key), k < self.f_calculated.count { return self.f_calculated[k] }
            if let i = self.locationIndex(for: key), i < self.content.count { return CellText.toFile(self.content[i]) }
            return ""
        }
    }

    private func recalculateSingleCell(index: Int, posKey: String) {
        guard index >= 0, index < content.count else { return }
        let raw = content[index]

        guard raw.hasPrefix("=") else {
            removeFormulaEntry(posKey: posKey)
            return
        }

        guard index < locationInExcel.count else { return }
        let excelLoc = locationInExcel[index]
        let formulaText = raw.replacingOccurrences(of: " ", with: "")

        let upper = formulaText.uppercased()
        if upper.hasPrefix("=SUM(") || upper.hasPrefix("=AVERAGE(") || upper.hasPrefix("=MIN(") || upper.hasPrefix("=MAX(") {
            calculatormode_update_main()
            return
        }

        var currentFormula = formulaText.replacingOccurrences(of: "=", with: "")
        for ref in extractCellIndices(from: currentFormula) {
            guard let refIdx = excelLocationIndex(for: ref), refIdx < content.count else { continue }
            var val: String? = nil
            let refContent = content[refIdx]
            if refContent.hasPrefix("="), refIdx < location.count, let k = fLocationIndex(for: location[refIdx]) {
                val = f_calculated[k]
            } else {
                let trimmed = refContent.trimmingCharacters(in: .whitespacesAndNewlines)
                if Double(trimmed) != nil { val = trimmed }
            }
            if let v = val {
                currentFormula = applyValue(formula: currentFormula, ref: ref, value: v)
            }
        }

        var resultStr = "error"
        if let numericValue = Double(currentFormula) {
            resultStr = String(numericValue)
        } else if isReadyToCalculate(expression: currentFormula) {
            let service = ASTCalculationService()
            if service.parseExpression(currentFormula) != nil, let result = try? service.evaluate(currentFormula) {
                resultStr = String(result)
            }
        }

        if Double(resultStr) == nil, let saved = savedFormulaResult(key: posKey, formula: raw) {
            resultStr = saved
        }

        if let k = fLocationIndex(for: posKey) {
            f_calculated[k] = resultStr
        } else {
            f_location.append(posKey)
            f_location_alphabet.append(excelLoc)
            f_calculated.append(resultStr)
            invalidateFLocationIndexCache()
        }
        refreshConditionalFormats()
    }

    @objc func calculatormode_update_main(isFullupdate: Bool = true){
//        if isFullupdate {
            f_calculated.removeAll()
            f_location.removeAll()
            f_location_alphabet.removeAll()
//        } TODO is this needed?
      
        // these are all made of formula records
        var filteredContent: [String] = []
        var filteredLocation: [String] = []
        var filteredLocationInExcel: [String] = []
        var filteredResult: [String] = []
        //oter
        var literalContent: [String] = []
        var literalLocation: [String] = []
        var literalLocationInExcel: [String] = []
        var literalResult: [String] = []

        // Loop through the content array and extract items with "=" prefix
        for (index, item) in content.enumerated() {
            //=100-AQ11
            if item.hasPrefix("=") {
                filteredContent.append(item.replacingOccurrences(of: " ", with: ""))
                filteredLocation.append(location[index])
                filteredLocationInExcel.append(locationInExcel[index])
                filteredResult.append("")
            }
            //42
            if !item.hasPrefix("=") {
                // Trimmed once here so every downstream use of literalContent
                // (including the formula-substitution loop further down)
                // sees the same value -- a stray leading/trailing whitespace
                // character (any Unicode whitespace, not just a plain space)
                // makes Double(item) return nil, which silently skips
                // substituting this cell into any formula that references
                // it, leaving that formula's result stuck at "error" even
                // though the value looks perfectly numeric when displayed.
                let trimmedItem = item.trimmingCharacters(in: .whitespacesAndNewlines)
                literalContent.append(trimmedItem)
                literalLocation.append(location[index])
                literalLocationInExcel.append(locationInExcel[index])
                if Double(trimmedItem) != nil{
                    literalResult.append(trimmedItem)
                }else{
                    literalResult.append("")
                }
            }
        }
        
        //Delete excel format PI()->pi EXP->e^
        //bug_check
        
        //topology sorting
        //content = ["=B1","10","=SUM(A1:B2)","Jack","=C3"],location["1,1","2,1","3,3","3,1",""]
    
        //Formatting log->LOG
//        content = elsvFormulaExpression(src:content)
        
        
        var tempStr = "sin(PI/4)^2"//"3*(3^-1)"//"sin(PI/3+PI/6)"//"((sin3)^2+(cos3)^2)"//"1/((1-0)/(2-0))"//"((30+3)*23-3)/5-1"//30 3 + 23 3 - *  count the number of
        
        //prevent index corruption. start with long ones. B111,B11,B1...
        // Substitutes only the refs each formula actually contains (see
        // FormulaRefIndex) -- same regex and same longest-first order as the
        // old loop over every literal cell in the sheet, minus the guaranteed
        // no-op pairs that made opening a formula-heavy file hang.
        let literalIndicesByLoc = FormulaRefIndex.indicesByLocation(literalLocationInExcel)
        let formulaIndicesByLoc = FormulaRefIndex.indicesByLocation(filteredLocationInExcel)

        //replaceing excelIndex with value if the value alredy exists
        for i in 0..<filteredContent.count {
            //Non Excel Function Expressions
            if !filteredContent[i].hasPrefix("=SUM(") && !filteredContent[i].hasPrefix("=AVERAGE(") && !filteredContent[i].hasPrefix("=MIN(") && !filteredContent[i].hasPrefix("=MAX("){
                let refs = FormulaRefIndex.tokens(in: filteredContent[i])
                    .filter { literalIndicesByLoc[$0] != nil }
                    .sorted(by: FormulaRefIndex.prepassOrder)
                for location in refs {
                    let content = literalContent[literalIndicesByLoc[location]![0]]
                    let pattern = "\\b\(location)\\b"
                    //replace only perfect match C11 not C1
                    filteredContent[i] = filteredContent[i].replacingOccurrences(
                        of: pattern,
                        with: content,
                        options: .regularExpression
                    )
                }
            }
        }

        let cs = CalculationService()
        
        
        // Build dependency graph: which formulas does each formula depend on?
        var dependencies: [Int: Set<Int>] = [:]
        for i in 0..<filteredContent.count {
            dependencies[i] = Set()
            let cellRefs = extractCellIndices(from: filteredContent[i].replacingOccurrences(of: "=", with: ""))
            for ref in cellRefs {
                if let refIdx = formulaIndicesByLoc[ref]?.first {
                    dependencies[i]?.insert(refIdx)
                }
            }
        }
        
        // Calculate in dependency order (topological sort)
        var calculated = Set<Int>()
        var maxIterations = filteredContent.count
        var iteration = 0
        
        while calculated.count < filteredContent.count && iteration < maxIterations {
            iteration += 1
            var madeProgress = false
            
            for i in 0..<filteredContent.count {
                if calculated.contains(i) { continue }
                
                // Check if all dependencies are calculated
                var canCalculate = true
                if let deps = dependencies[i] {
                    for dep in deps {
                        if !calculated.contains(dep) {
                            canCalculate = false
                            break
                        }
                    }
                }
                
                if !canCalculate { continue }
                
                madeProgress = true
                filteredResult[i] = "error"
                
                var currentFormula = filteredContent[i].replacingOccurrences(of: "=", with: "")

                // Only the literal/formula cells this formula references (see
                // FormulaRefIndex), visited in the same ascending-index order
                // the old every-cell loops used.
                let literalHits = FormulaRefIndex.tokens(in: currentFormula)
                    .flatMap { literalIndicesByLoc[$0] ?? [] }.sorted()
                for j in literalHits {
                    let val = literalContent[j]
                    if Double(val) != nil {
                        currentFormula = applyValue(formula: currentFormula, ref: literalLocationInExcel[j], value: val)
                    }
                }

                let formulaHits = FormulaRefIndex.tokens(in: currentFormula)
                    .flatMap { formulaIndicesByLoc[$0] ?? [] }.sorted()
                for j in formulaHits {
                    if calculated.contains(j), let val = Double(filteredResult[j]) {
                        currentFormula = applyValue(formula: currentFormula, ref: filteredLocationInExcel[j], value: String(val))
                    }
                }

                // Check if formula has already been fully resolved to a numeric value (e.g., "=B1" -> "1")
                if let numericValue = Double(currentFormula) {
                    filteredResult[i] = String(numericValue)
                } else if currentFormula.contains("SUM(") || currentFormula.contains("AVERAGE(") || currentFormula.contains("MAX(") || currentFormula.contains("MIN(") {
                    let rltstr: String
                    switch currentFormula {
                    case _ where currentFormula.contains("SUM("):
                        rltstr = excel_sum_each(fidx: i, fc: filteredContent, fl: filteredLocation, fle: filteredLocationInExcel, fr: filteredResult, lc: literalContent, ll: literalLocation, lle: literalLocationInExcel, lr: literalResult)
                    case _ where currentFormula.contains("AVERAGE("):
                        rltstr = excel_average_each(fidx: i, fc: filteredContent, fl: filteredLocation, fle: filteredLocationInExcel, fr: filteredResult, lc: literalContent, ll: literalLocation, lle: literalLocationInExcel, lr: literalResult)
                    case _ where currentFormula.contains("MIN("):
                        rltstr = excel_min_each(fidx: i, fc: filteredContent, fl: filteredLocation, fle: filteredLocationInExcel, fr: filteredResult, lc: literalContent, ll: literalLocation, lle: literalLocationInExcel, lr: literalResult)
                    case _ where currentFormula.contains("MAX("):
                        rltstr = excel_max_each(fidx: i, fc: filteredContent, fl: filteredLocation, fle: filteredLocationInExcel, fr: filteredResult, lc: literalContent, ll: literalLocation, lle: literalLocationInExcel, lr: literalResult)
                    default:
                        rltstr = "error"
                    }
                    if Double(rltstr) != nil {
                        filteredResult[i] = rltstr
                    }
                } else if isReadyToCalculate(expression: currentFormula) {
                    let service = ASTCalculationService()

                    do {
                        if let ast = service.parseExpression(currentFormula) {
                            print("Parsed successfully!")
                            let result = try service.evaluate(currentFormula)
                            filteredResult[i] = String(result)
                        }
                    } catch {
                        print("Error evaluating formula:", error)
                        filteredResult[i] = "Error"
                    }
                }
                
                if Double(filteredResult[i]) == nil,
                   let saved = savedFormulaResult(key: filteredLocation[i], formula: filteredContent[i]) {
                    filteredResult[i] = saved
                }
                calculated.insert(i)
            }
            
            if !madeProgress { break }
        }

        //update
        f_calculated = filteredResult
        f_location = filteredLocation
        f_location_alphabet = filteredLocationInExcel

        // See matching comment in FileFillViewController.calculatormode_update_main:
        // fLocationIndex(for:)'s count-based cache can't detect a same-count
        // reassignment of f_location (e.g. replacing one formula cell's
        // content with another), which leaves stale key->index mappings and
        // makes cellForItemAt fall back to showing the raw "=..." text.
        invalidateFLocationIndexCache()
        refreshConditionalFormats()
    }
    
    
    func extractCellIndices(from formula: String) -> [String] {
        // Define the regular expression pattern for cell references
        let pattern = "[A-Z]+[0-9]+"
        
        // Create a regular expression object
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return []
        }
        
        // Find matches in the input formula
        let matches = regex.matches(in: formula, options: [], range: NSRange(location: 0, length: formula.count))
        
        // Extract the matched strings
        let cellIndices = matches.map { match in
            (formula as NSString).substring(with: match.range)
        }
        
        return cellIndices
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
    
    // Ensures the cursor cell has a render slot so a style change previews live
    // in the grid. For xlsx it grows every array kept index-aligned with
    // `location` (the same set the deferred-write reload path re-establishes),
    // so cellStyleId / cellFormulaXml / locationInExcel never desync -- see
    // Claude memory project_pendingxlsx_deferred_write_gap. Returns the slot index.
    // MARK: - 🎨 panel targets (range styling)

    // Cells the 🎨 panel acts on: the selected rectangle while the range panel
    // is open (a drag-selection is live), otherwise just the cursor cell.
    // tempRangeSelected is not cleared when the range panel closes, so the
    // panel being on screen is what says the selection is still current.
    // key = grid key "col,row" (real row), ref = A1 address.
    func formatTargets() -> [(key: String, ref: String)] {
        if let panel = rsview, panel.superview != nil, !tempRangeSelected.isEmpty {
            var seen = Set<String>()
            var targets: [(key: String, ref: String)] = []
            targets.reserveCapacity(tempRangeSelected.count)
            for ip in tempRangeSelected {
                let row = realRow(forDisplaySection: ip.section)
                guard ip.item > 0, row > 0 else { continue }
                let key = "\(ip.item),\(row)"
                guard seen.insert(key).inserted else { continue }
                targets.append((key, getExcelColumnName(columnNumber: ip.item) + String(row)))
            }
            return targets
        }
        guard !cursor.isEmpty else { return [] }
        return [(cursor, isExcel ? getIndexlabelForExcel() : cursor)]
    }

    // Batch ensureRenderSlot: looks existing cells up through the index cache
    // and appends every missing one in one go. ensureRenderSlot's linear
    // location.index(of:) per cell would be (range size x sheet size) on a
    // big selection; the cache rebuilds once, on the next lookup.
    func ensureRenderSlots(_ targets: [(key: String, ref: String)]) -> [Int] {
        if targets.count == 1 {
            return [ensureRenderSlot(cursorKey: targets[0].key, excelRef: targets[0].ref)]
        }
        var slots = [Int](repeating: -1, count: targets.count)
        var missing: [Int] = []
        for (n, t) in targets.enumerated() {
            if let i = locationIndex(for: t.key) { slots[n] = i } else { missing.append(n) }
        }
        for n in missing {
            let t = targets[n]
            content.append("")
            location.append(t.key)
            if isExcel {
                locationInExcel.append(t.ref)
                cellStyleId.append("")
                cellFormulaXml.append("")
            }
            textsize.append("10")
            bgcolor.append("white")
            tcolor.append("black")
            slots[n] = location.count - 1
        }
        return slots
    }

    @discardableResult
    func ensureRenderSlot(cursorKey: String, excelRef: String) -> Int {
        if let i = location.index(of: cursorKey) { return i }
        if isExcel {
            content.append("")
            location.append(cursorKey)
            locationInExcel.append(excelRef)
            cellStyleId.append("")
            cellFormulaXml.append("")
            textsize.append("10")
            bgcolor.append("white")
            tcolor.append("black")
        } else {
            content.append("")
            location.append(cursorKey)
            textsize.append("10")
            bgcolor.append("white")
            tcolor.append("black")
        }
        return location.count - 1
    }

    func fonteditmode(){
        let isBg = FONTEDIT.hasPrefix("bg=")
        guard isBg || FONTEDIT.hasPrefix("color=") else { return }
        let value = FONTEDIT
            .replacingOccurrences(of: isBg ? "bg=" : "color=", with: "")
            .replacingOccurrences(of: " ", with: "")
        // CSV keeps using the JSON-sidecar path via formatbackaction -> saveAsLocalJson.
        applyCellStyleToTargets(isBg ? .fill : .textColor, value)
    }
    
    
    func deleteall(){
        
        datainputview.stringbox.text=""
    }
    
    
    
    
    
    //https://stackoverflow.com/questions/38894031/swift-how-to-detect-orientation-changes
    
    
    
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        isRotating = true
        coordinator.animate(alongsideTransition: nil) { _ in
            self.isRotating = false
            self.positionInputBar()
        }
        if UIDevice.current.orientation.isLandscape {
            
            orientaion = "L"
            SCREENSIZE = size.height
            SCREENSIZE_w = size.width
        } else {
            
            orientaion = "P"
            SCREENSIZE = size.height
            SCREENSIZE_w = size.width
        }
    }
    
    
    
    //https://stackoverflow.com/questions/44160111/what-is-the-equivalent-of-string-encoding-utf8-rawvalue-in-objective-c
    func swiftDataToString(someData:Data) -> String? {
        return String(data: someData, encoding: .utf8)
    }
    
    func swiftStringToData(someStr:String) ->Data? {
        return someStr.data(using: .utf8)
    }
    
    
    
    
    
    
    func getNumbers(array : [Double]) -> String {
        let stringArray = array.map{ String($0) }
        return stringArray.joined(separator: " ")
        
    }
    
    
    func cleanArray(InputArray:[String]) -> [String]{
        
        
        
        for i in 0..<InputArray.count {
            
            let tempStr = InputArray[i]
            
            if tempStr.count == 0{

                location[i] = "null"
                invalidateLocationIndexCache()
                content[i] = "null"

            }
            
            
            
        }
        
        
        
        return InputArray
    }
    
    func cleanArray2(InputArray:[String]) -> [String]{
        
        for i in 0..<InputArray.count {
            
            let tempStr = InputArray[i]
            
            
        }
        
        return InputArray
    }

    // MARK: - Row filter (Datafilter dialog, opened by tapping a column header)

    func openDatafilter(forColumn column: Int) {
        currentFilterColumn = column

        if datafilter == nil {
            datafilter = Datafilter(frame: CGRect(x: 15, y: 50, width: 290, height: 205))
            datafilter.closebutton.addTarget(self, action: #selector(closeDatafilter), for: .touchUpInside)
            datafilter.applybutton.addTarget(self, action: #selector(applyDatafilterTapped), for: .touchUpInside)
            datafilter.deselectbutton.addTarget(self, action: #selector(deselectDatafilterTapped), for: .touchUpInside)
        }

        // Pre-populate with whatever condition is already active on this
        // column, so reopening the dialog shows the current filter instead
        // of always starting blank.
        datafilter.conditionfield.text = columnFilters[column]?.displayString()
        datafilter.datefromfield.text = columnDateFilters[column]?.fromDisplayString()
        datafilter.datetofield.text = columnDateFilters[column]?.toDisplayString()

        if datafilter.superview == nil {
            self.view.addSubview(datafilter)
        }
    }

    @objc func closeDatafilter() {
        if datafilter != nil {
            datafilter.removeFromSuperview()
        }
    }

    @objc func applyDatafilterTapped() {
        guard currentFilterColumn >= 0 else { return }

        if let condition = ColumnFilterCondition.parse(datafilter.conditionfield.text ?? "") {
            columnFilters[currentFilterColumn] = condition
        } else {
            columnFilters.removeValue(forKey: currentFilterColumn)
        }

        if let dateCondition = DateFilterCondition.parse(from: datafilter.datefromfield.text ?? "", to: datafilter.datetofield.text ?? "") {
            columnDateFilters[currentFilterColumn] = dateCondition
        } else {
            columnDateFilters.removeValue(forKey: currentFilterColumn)
        }

        closeDatafilter()
        applyRowFilters()
    }

    @objc func deselectDatafilterTapped() {
        guard currentFilterColumn >= 0 else { return }
        columnFilters.removeValue(forKey: currentFilterColumn)
        columnDateFilters.removeValue(forKey: currentFilterColumn)
        closeDatafilter()
        applyRowFilters()
    }

    // Computes filteredOutRows/visibleRows once -- "before rendering cells" --
    // rather than re-evaluating every column filter per cell during scroll.
    // colA AND colB AND ... across columns; within one column, whichever of
    // the four fields were set are ANDed together (see
    // ColumnFilterCondition.matches). Uses locationIndex(for:)'s existing
    // O(1) (col,row) lookup cache -- no need for a separate per-column array,
    // content/location just aren't sorted by row at all.
    //
    // Non-matching rows are removed from the *display* coordinate space only
    // (visibleRows), never from content/location -- those keep their real,
    // absolute row numbers so formulas (which store row refs as literal
    // text, e.g. "=O2*2") and persisted xlsx data are never rewritten. See
    // the matching implementation/rationale in FileFillViewController.swift.
    func applyRowFilters() {
        // The row scan below is O(ROWSIZE * columnFilters.count) with zero
        // feedback otherwise -- on a large sheet that's a real, multi-second
        // freeze. showLoading()/hideLoading() don't make it faster (same
        // rationale as HomeController's mode-button overlay); the
        // DispatchQueue.main.async hop just gives the spinner one runloop
        // turn to actually paint before the synchronous work below blocks
        // the main thread.
        showLoading()
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            self.filteredOutRows.removeAll()

            if !self.columnFilters.isEmpty || !self.columnDateFilters.isEmpty {
                for row in 1..<self.ROWSIZE {
                    var rowPasses = true
                    for (col, condition) in self.columnFilters {
                        let key = "\(col),\(row)"
                        guard let i = self.locationIndex(for: key) else {
                            rowPasses = false
                            break
                        }
                        // Formula cells store the literal formula text in
                        // content[i] (e.g. "=A1+B1") -- filter against the
                        // calculated result instead, same lookup
                        // cellForItemAt uses to decide what to display.
                        let valueToCheck: String
                        if let fIdx = self.fLocationIndex(for: key), fIdx < self.f_calculated.count {
                            valueToCheck = self.f_calculated[fIdx]
                        } else {
                            valueToCheck = self.content[i]
                        }
                        guard condition.matches(valueToCheck) else {
                            rowPasses = false
                            break
                        }
                    }
                    if rowPasses {
                        for (col, dateCondition) in self.columnDateFilters {
                            let key = "\(col),\(row)"
                            guard let i = self.locationIndex(for: key) else {
                                rowPasses = false
                                break
                            }
                            let valueToCheck: String
                            if let fIdx = self.fLocationIndex(for: key), fIdx < self.f_calculated.count {
                                valueToCheck = self.f_calculated[fIdx]
                            } else {
                                valueToCheck = self.content[i]
                            }
                            // If this cell is styled as a date, valueToCheck
                            // is the raw Excel day-serial number (e.g.
                            // "45671"), not "yyyy/MM/dd" text -- convert
                            // before handing it to DateFilterCondition.
                            let dateCheckValue: String
                            if let asDate = self.excelDateIfFormatted(row: row, col: col, rawValue: valueToCheck) {
                                dateCheckValue = DateFilterCondition.dateFormatter.string(from: asDate)
                            } else {
                                dateCheckValue = valueToCheck
                            }
                            guard dateCondition.matches(dateCheckValue) else {
                                rowPasses = false
                                break
                            }
                        }
                    }
                    if !rowPasses {
                        self.filteredOutRows.insert(row)
                    }
                }
            }

            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            appd.rowFilterActive = !self.columnFilters.isEmpty || !self.columnDateFilters.isEmpty
            if appd.rowFilterActive {
                appd.visibleRows = (1..<self.ROWSIZE).filter { !self.filteredOutRows.contains($0) }
            } else {
                appd.visibleRows = []
            }

            // The grid just got smaller/reordered under the cursor -- if
            // currentindex no longer maps to a valid display row, clamp it back
            // to a safe position rather than letting every downstream frame/data
            // lookup keyed off currentindex run out of bounds.
            if let ci = self.currentindex, ci.section > 0 {
                let stillValid = appd.rowFilterActive
                    ? ci.section - 1 < appd.visibleRows.count
                    : true
                if !stillValid {
                    self.currentindex = appd.visibleRows.isEmpty ? nil : IndexPath(item: 1, section: 1)
                }
            }

            // The layout only rebuilds its row-count/each_height/yPOS arrays
            // (rather than taking the cheap "just refresh headers" path) when
            // dataSourceDidUpdate is true, which collectionViewCellSizeChanged
            // triggers -- see CustomCollectionViewLayout.prepare(). Without
            // this, reloadData() alone would leave the grid laid out at its
            // pre-filter row count.
            appd.collectionViewCellSizeChanged = 1
            self.myCollectionView.collectionViewLayout.invalidateLayout()
            self.myCollectionView.reloadData()

            self.hideLoading()
        }
    }

    // Single translation point between display coordinates (what
    // indexPath.section / currentindex.section are, once a filter has
    // compacted the grid) and real, absolute spreadsheet row numbers (what
    // content/location/formulas/persisted xlsx data are keyed by). Header
    // row (section == 0) and the no-filter case both fall through unchanged,
    // so call sites never need their own "if filtered" branch.
    func realRow(forDisplaySection section: Int) -> Int {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        guard appd.rowFilterActive, section > 0, section - 1 < appd.visibleRows.count else { return section }
        return appd.visibleRows[section - 1]
    }

    func getIndexlabel() -> String{

        let column = getExcelColumnName(columnNumber: currentindex.item)
        let row = realRow(forDisplaySection: currentindex.section)
        
        label.text = String(column)+String(row)
        
        if currentindex.item == 0{
            label.text = String(row)
        }
        
        if currentindex.section == 0{
            label.text = column
        }
        
        return String(column)+String(row)
    }
    
    func getIndexlabelForExcel(mode:Int=0) -> String{
        let column = getExcelColumnName(columnNumber: currentindex.item)
        let row = realRow(forDisplaySection: currentindex.section)
        switch mode {
        case 0:
            return String(column)+String(row)
        case 1:
            return String(column)
        case 2:
            return String(row)
        default:
            return String(column)+String(row)
        }
    }
    
    
    
    //removeSpecialCharsFrom FinalProduct
    @objc func removeSpecialCharsFromFpString(_ text: String) -> String {
        let okayChars : Set<Character> =
            Set("1234567890-,.")
        return String(text.filter {okayChars.contains($0) })
    }
    
    
    //TextFormatting currency
    
    //FBAction
    func up2dateAction(){
        
        //Font location
        tcolor.removeAll()
        //        tlocation.removeAll()
        textsize.removeAll()
        //        sizelocation.removeAll()
        bgcolor.removeAll()
        //        bglocation.removeAll()
        
    }
    
    @objc func keyboardWillShow(_ notification: Notification) {
        if let keyboardFrame: NSValue = notification.userInfo?[UIKeyboardFrameEndUserInfoKey] as? NSValue {
            let keyboardRectangle = keyboardFrame.cgRectValue
            let keyboardHeight = keyboardRectangle.height
            // Previously gated behind `if self.KEYBOARDLOCATION < 1.0`, so this only ever
            // fired once per process -- the very first keyboard height seen (predictive-text
            // QuickType bar visible or not, keyboard type, orientation, etc.) stuck for the
            // rest of the session. opendatainputview() positions the formula/input bar as
            // `SCREENSIZE - KEYBOARDLOCATION - 60`, i.e. directly off this value, so once the
            // real keyboard height diverged from that first-seen one, the bar floated at a
            // stale position -- confirmed via screenshot, the bar sitting mid-grid instead of
            // just above the actual keyboard. Always updating keeps it tracking the real,
            // current keyboard height on every show.
            UIView.animate(withDuration: 0.9) {
                self.KEYBOARDLOCATION = keyboardHeight
            }
        }
    }
    
    @objc func keyboardWillChangeFrame(_ notification: Notification) {
        guard let value = notification.userInfo?[UIKeyboardFrameEndUserInfoKey] as? NSValue else { return }
        lastKeyboardFrame = value.cgRectValue
        let duration = (notification.userInfo?[UIKeyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
        positionInputBar(animationDuration: duration)
    }

    // Moves the open input bar to just above the keyboard (or to the bottom
    // of the screen when there is no on-screen keyboard). Called when the bar
    // opens, whenever the keyboard frame changes, and after a rotation.
    private func positionInputBar(animationDuration: TimeInterval = 0) {
        guard datainputview != nil, datainputview.superview != nil, !inputBarMovedByUser else { return }
        let frame = Datainputview.placementFrame(size: datainputview.bounds.size,
                                                 x: datainputview.frame.minX,
                                                 keyboardFrameInScreen: lastKeyboardFrame,
                                                 in: view)
        if animationDuration > 0 {
            UIView.animate(withDuration: animationDuration) { self.datainputview.frame = frame }
        } else {
            datainputview.frame = frame
        }
    }

    @objc func keyboardWillHide(_ notification: Notification) {
        // The keyboard hides and comes back during a rotation; keep the bar
        // open (it is repositioned when the rotation finishes).
        if isRotating { return }
        // Only close the bar when its text field actually lost focus (e.g. the
        // iPad hide-keyboard key). With a hardware keyboard, iOS posts
        // keyboard-will-hide right as the field becomes first responder (the
        // on-screen keyboard is suppressed), which used to close the bar the
        // moment it opened. Checked on the next run-loop turn: a real dismissal
        // posts this while the field is still mid-resign.
        DispatchQueue.main.async {
            if self.datainputview != nil, !self.datainputview.stringbox.isFirstResponder {
                if self.pastemode == false && self.getRefmode == false {
                    self.terminate()
                }
            }
        }
        settingCellSelected = false
    }

    @objc func appDidBecomeActive() {
        let appd = UIApplication.shared.delegate as! AppDelegate
        if let matchIndex = appd.sheetNameIds.firstIndex(of: String(appd.wsSheetIndex)),
           matchIndex != currentFileNameCollectionViewIdx.item {
            currentFileNameCollectionViewIdx = IndexPath(item: matchIndex, section: 0)
            FileCollectionView.reloadData()
        }
    }

    @objc func moveDown(){
        down_bool = !down_bool
        up_bool = false
        right_bool = false
        left_bool = false
        datainputview.rightArrow.setImage(UIImage(named: "rightArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
        if down_bool {
            datainputview.downArrow.setImage(UIImage(named: "downArwRed")?.withRenderingMode(.alwaysOriginal), for: .normal)
            var str = ""
            str = datainputview.stringbox.text.replacingOccurrences(of: ";", with: ":")
            datainputview.stringbox.text = str.replacingOccurrences(of: "→", with: "").replacingOccurrences(of: "←", with: "").replacingOccurrences(of: "↑", with: "") + "↓"
        }else if !down_bool{
            datainputview.downArrow.setImage(UIImage(named: "downArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
            let str = datainputview.stringbox.text
            datainputview.stringbox.text = str!.replacingOccurrences(of: "↓", with: "")
        }
        
    }
    @objc func imoveDown(){
        down_bool = !down_bool
        up_bool = false
        right_bool = false
        left_bool = false
        datainputview.rightArrow.setImage(UIImage(named: "rightArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
        
        if down_bool {
            datainputview.downArrow.setImage(UIImage(named: "downArwRed")?.withRenderingMode(.alwaysOriginal), for: .normal)
            var str = ""
            str = datainputview.stringbox.text.replacingOccurrences(of: ";", with: ":")
            datainputview.stringbox.text = str.replacingOccurrences(of: "→", with: "").replacingOccurrences(of: "←", with: "").replacingOccurrences(of: "↑", with: "") + "↓"
        }else if !down_bool{
            datainputview.downArrow.setImage(UIImage(named: "downArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
            let str = datainputview.stringbox.text
            datainputview.stringbox.text = str!.replacingOccurrences(of: "↓", with: "")
        }
        
    }
    @objc func moveRight(){
        right_bool = !right_bool
        down_bool = false
        up_bool = false
        left_bool = false
        datainputview.downArrow.setImage(UIImage(named: "downArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
        if right_bool {
            datainputview.rightArrow.setImage(UIImage(named: "rightArwRed")?.withRenderingMode(.alwaysOriginal), for: .normal)
            var str = ""
            str = datainputview.stringbox.text.replacingOccurrences(of: ";", with: ":")
            datainputview.stringbox.text = str.replacingOccurrences(of: "↓", with: "").replacingOccurrences(of: "←", with: "").replacingOccurrences(of: "↑", with: "") + "→"
        }else if !right_bool{
            datainputview.rightArrow.setImage(UIImage(named: "rightArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
            let str = datainputview.stringbox.text
            datainputview.stringbox.text = str!.replacingOccurrences(of: "→", with: "")
        }
        
    }
    @objc func imoveRight(){
        right_bool = !right_bool
        down_bool = false
        up_bool = false
        left_bool = false
        datainputview.downArrow.setImage(UIImage(named: "downArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
        
        if right_bool {
            datainputview.rightArrow.setImage(UIImage(named: "rightArwRed")?.withRenderingMode(.alwaysOriginal), for: .normal)
            var str = ""
            str = datainputview.stringbox.text.replacingOccurrences(of: ";", with: ":")
            datainputview.stringbox.text = str.replacingOccurrences(of: "↓", with: "").replacingOccurrences(of: "←", with: "").replacingOccurrences(of: "↑", with: "") + "→"
        }else if !right_bool{
            datainputview.rightArrow.setImage(UIImage(named: "rightArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
            let str = datainputview.stringbox.text
            datainputview.stringbox.text = str!.replacingOccurrences(of: "→", with: "")
        }
        
    }
    func isExcelSheetData(sheetIdx:Int)->Bool{
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate

        // location/content/etc. below get fully replaced with a different sheet's
        // data -- the render-index caches key on these by count, which can't tell
        // that apart from "unchanged" when the new sheet has the same cell count.
        invalidateAllRenderIndexCaches()

        //localFileNames = ["sheet1"]
        
        //excel senario
        if isExcel && sheetIdx != -1{
            let sheet1Json = ReadWriteJSON()
            localFileNames = appd.sheetNameIds.map { "sheet\($0)" }
            print("sheetIdx",sheetIdx)
            if localFileNames.count > 0 {
                sheet1Json.readJsonFile(title:"sheet" + String(sheetIdx) + ".xml" )
                content = sheet1Json.content
                location = sheet1Json.location
                textsize = sheet1Json.fontsize
                bgcolor = sheet1Json.bgcolor
                tcolor = sheet1Json.fontcolor
                cellStyleId = sheet1Json.styleId
                cellFormulaXml = sheet1Json.formulaXml
                COLUMNSIZE = sheet1Json.columnsize
                ROWSIZE = sheet1Json.rowsize
                appd.customSizedWidth = sheet1Json.customcellWidth
                appd.customSizedHeight = sheet1Json.customcellHeight
                appd.cswLocation = sheet1Json.ccwLocation
                appd.cshLocation = sheet1Json.cchLocation
                return true
            }
            
            //the workbook is corrupted?
//            if localFileNames.count > 0 && sheet1Json.readJsonFile(title: "sheet" + String(appd.wsIndex)){
//                content = sheet1Json.content
//                location = sheet1Json.location
//                textsize = sheet1Json.fontsize
//                bgcolor = sheet1Json.bgcolor
//                tcolor = sheet1Json.fontcolor
//                COLUMNSIZE = sheet1Json.columnsize
//                ROWSIZE = sheet1Json.rowsize
//                appd.customSizedWidth = sheet1Json.customcellWidth
//                appd.customSizedHeight = sheet1Json.customcellHeight
//                appd.cswLocation = sheet1Json.ccwLocation
//                appd.cshLocation = sheet1Json.cchLocation
//                return true
//            }
//            
//            //
//            if localFileNames.count > 0 && !sheet1Json.readJsonFile(title: "sheet" + String(appd.wsIndex)){
//                print("something went wrong. maybe corrupt file.")
//            }
        }else{
            isExcel = false
            let sheet1Json = ReadWriteJSON()
            if sheet1Json.readJsonFile(title: "csv_sheet1"){
                content = sheet1Json.content
                location = sheet1Json.location
                textsize = sheet1Json.fontsize
                bgcolor = sheet1Json.bgcolor
                tcolor = sheet1Json.fontcolor
                COLUMNSIZE = sheet1Json.columnsize
                ROWSIZE = sheet1Json.rowsize
                // See matching comment in FileFillViewController.isExcelSheetData:
                // CustomCollectionViewLayout.prepare() floors its render grid on
                // appd.numberofRow/numberofColumn, which only xlsx import paths
                // set -- without this, CSV always rendered capped at the
                // 1001-row/201-column default regardless of the file's real size.
                appd.numberofRow = ROWSIZE
                appd.numberofColumn = COLUMNSIZE
                // See matching comment in FileFillViewController.isExcelSheetData:
                // appd.diff_start_index/diff_end_index only get reset inside the
                // xlsx-only ExcelHelper.readExcel2, so a CSV opened right after an
                // xlsx with merged cells inherited that xlsx's merge ranges. CSV has
                // no merge-cell concept at all -- always clear both on CSV load.
                appd.diff_start_index.removeAll()
                appd.diff_end_index.removeAll()
                // f_location/f_calculated/f_location_alphabet are only ever
                // populated OR cleared inside calculatormode_update_main(), which
                // is skipped entirely for CSV (if !isCSV) -- so switching from an
                // xlsx with formulas straight to a CSV left these full of the
                // xlsx's formula results, and cellForItemAt's fLocationIndex(for:)
                // lookup would still match against that stale data for any CSV
                // cell whose key happens to coincide with a leftover formula
                // location. CSV has no formula engine, so these must always be
                // empty for CSV. (invalidateAllRenderIndexCaches() already ran at
                // the top of this function, so fLocationIndexCache is already
                // invalidated too.)
                f_location.removeAll()
                f_location_alphabet.removeAll()
                f_calculated.removeAll()
                perfLog("PERF isExcelSheetData.csvBranch ROWSIZE=\(ROWSIZE) COLUMNSIZE=\(COLUMNSIZE) content=\(content.count) location=\(location.count)")
                appd.customSizedWidth = sheet1Json.customcellWidth
                appd.customSizedHeight = sheet1Json.customcellHeight
                appd.cswLocation = sheet1Json.ccwLocation
                appd.cshLocation = sheet1Json.cchLocation
                return false
            }
        }
        return false
    }
    
    func initSheetData(){
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        //EXCEL FORMULA TRANSFORMATION STARTS
        //PI(),EXP(1)
        // CSV mode never runs the formula engine (calculatormode_update_main is
        // already skipped for isCSV), so rewriting Excel function syntax here is
        // pure wasted work scanning every cell for CSV specifically.
        if !isCSV {
            content = excel_fomula_transformation(src:content)
        }

        //Taking out Empty Cells
        // storeInput() already removes a cell from content/location directly the
        // moment it's cleared to empty, and parseCSVFile never adds an empty
        // entry in the first place -- so for CSV mode, content/location are
        // already guaranteed clean by construction, and this full O(n) re-scan
        // finds nothing to remove. Confirmed via instrumentation in
        // FileFillViewController: ~3.5s at 1.4M cells, running redundantly on
        // every single edit. xlsx mode doesn't have that guarantee, so it still
        // filters normally.
        if !isCSV {
            filterEmptyContent()
        }

        //SOME THING WENT WRONG RESET PROCESS STARTS
        if location.count != content.count {
            let domain = Bundle.main.bundleIdentifier!
            UserDefaults.standard.removePersistentDomain(forName: domain)
            UserDefaults.standard.synchronize()
            
            location.removeAll()
            content.removeAll()
            
            bgcolor.removeAll()
            cursor = String()
            tcolor.removeAll()
            textsize.removeAll()
            
            initString()
        }
        
        if location.count != bgcolor.count || location.count != tcolor.count || location.count != textsize.count{
            bgcolor.removeAll()
            textsize.removeAll()
            tcolor.removeAll()
            
            
            
            switch UIDevice.current.userInterfaceIdiom {
            case .pad:
                for _ in 0..<location.count{
                    textsize.append("10")
                    bgcolor.append("white")
                    tcolor.append("black")
                }
                break
                
            default:
                for _ in 0..<location.count{
                    textsize.append("10")
                    bgcolor.append("white")
                    tcolor.append("black")
                }
                break
            }
        }
        
        // NEW_CELL_WIDTH/HEIGHT(+_LOCATION) used to be read back here too --
        // same cross-sheet/cross-file clobbering bug as the matching removal
        // in loadExcelSheet (see the comment there). This function doesn't
        // reload the JSON sidecar itself -- it re-derives from whatever
        // content/location/customSizedWidth/etc. the caller already has in
        // memory (e.g. patchJsonCacheAndRefresh, right after writing that
        // same in-memory state to the sidecar) -- so those UserDefaults keys
        // were only ever clobbering an already-correct in-memory value.

        // NEWCsize/NEWRsize hold whatever COLUMNSIZE/ROWSIZE happened to be at
        // the time of some earlier edit (saveuserD() persists them on every
        // edit, for any file), not a real per-file preference -- for CSV mode,
        // isExcelSheetData() just correctly computed COLUMNSIZE/ROWSIZE from
        // *this* file's actual parsed extent, and blindly overwriting that with
        // a stale value left over from a previous, unrelated (often much
        // smaller) file silently made most of a large CSV's rows/columns
        // unreachable in the grid. xlsx mode's existing behavior here is left
        // unchanged.
        if !isCSV {
            if (UserDefaults.standard.object(forKey: "NEWCsize") != nil) {
                COLUMNSIZE = UserDefaults.standard.object(forKey: "NEWCsize") as! Int
            }

            if (UserDefaults.standard.object(forKey: "NEWRsize") != nil) {
                ROWSIZE = UserDefaults.standard.object(forKey: "NEWRsize") as! Int
            }
        }



        if localFileNames.count == 0 {
            let newfile = "csv_sheet1"
            saveAsLocalJson(filename: newfile)
        }
        
    }
    
    //=EXP(A1) -> e^(A1), COMPLEX(x,y)
    //https://stackoverflow.com/questions/43012632/how-to-succinctly-get-the-first-5-characters-of-a-string-in-swift
    func excel_fomula_transformation(src:[String])->[String]{
        var ary = src
        for i in 0..<ary.count {
            if ary[i].contains("EXP"){
                ary[i] = ary[i].replacingOccurrences(of: "EXP", with: "e^")
            }
            if ary[i].contains("PI()"){
                ary[i] = ary[i].replacingOccurrences(of: "PI()", with: "pi")
            }
        }
        
        return ary
    }
    
    func getExcelColumnName(columnNumber: Int) -> String
    {
        // Same math as before (repeated base-26 division), but appends the
        // character directly instead of building a comma-joined ASCII-code
        // string and then re-splitting/re-parsing it back into characters --
        // called once per cell (1.4M+ times on a large sheet), so the round
        // trip's extra allocations added up.
        var dividend = columnNumber
        var columnName = ""

        while (dividend > 0)
        {
            let modulo = (dividend - 1) % 26
            columnName = String(UnicodeScalar(UInt8(65 + modulo))) + columnName
            dividend = (dividend - modulo) / 26
        }

        return columnName
    }
    
    @objc func close(){
        changeaffected.removeAll()
//        if selectedSheet >= 0{
        if selectedSheet >= localFileNames.startIndex && selectedSheet < localFileNames.endIndex{
            // CSV-only: csv_sheet1 is CSV's working copy. Unguarded, this also ran for xlsx sheets (~4s on a 1.4M-cell sheet: empty-cell filter + full JSON write) and overwrote the CSV copy with xlsx data.
            if !isExcel { saveAsLocalJson(filename: "csv_sheet1") } //localFileNames[selectedSheet])
        }
        self.customview3.removeFromSuperview()
    }
    
    //sendEmail
    @objc func excelEmail() {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let alert = UIAlertController(title: PanelStrings.exportFile, message: PanelStrings.nameXlsxFile, preferredStyle: .alert)

        alert.addTextField { textField in
            textField.placeholder = appd.excelfilename.isEmpty ? "XLSV Backup File" :appd.excelfilename
            textField.text = appd.excelfilename.isEmpty ? "XLSV_Backup_File" :appd.excelfilename

            textField.clearButtonMode = .whileEditing
        }

        let confirmAction = UIAlertAction(title: "OK", style: .default) { [weak self, weak alert] _ in
            guard let fileName = alert?.textFields?.first?.text, !fileName.isEmpty else {
                return
            }

            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            appd.excelfilename = fileName
            self?.presentExportDestinationChoice()
        }

        let cancelAction = UIAlertAction(title: PanelStrings.cancel, style: .cancel, handler: nil)

        alert.addAction(confirmAction)
        alert.addAction(cancelAction)

        self.present(alert, animated: true, completion: nil)

    }

    // Lets the user pick where the now-named export goes: straight to a Files
    // location (proceedToFilesExport, the default since it needs no Mail
    // account configured) or as a Mail attachment (proceedToMailExport, the
    // original export mechanism -- restored so it's still available for
    // whatever workflow specifically needs Mail).
    func presentExportDestinationChoice() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: PanelStrings.exportViaFiles, style: .default) { [weak self] _ in
            self?.proceedToFilesExport()
        })
        sheet.addAction(UIAlertAction(title: PanelStrings.sendViaEmail, style: .default) { [weak self] _ in
            self?.proceedToMailExport()
        })
        sheet.addAction(UIAlertAction(title: PanelStrings.cancel, style: .cancel))
        // Action sheets on iPad need a popover anchor or they crash outright --
        // there's no natural source button here (this can be reached from more
        // than one place), so anchor to the view's center.
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = self.view
            popover.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        self.present(sheet, animated: true, completion: nil)
    }

    func proceedToFilesExport() {
        // flushPendingXlsxChangesIfNeeded/writeXlsxEmail/csvexport below can
        // take real time on a large file -- showLoading()/hideLoading() give
        // the user feedback (doesn't make the export itself faster); the
        // DispatchQueue.main.async hop gives the spinner one runloop turn to
        // actually paint before the synchronous work blocks the main thread
        // (same pattern as applyRowFilters()/HomeController's overlay).
        showLoading()
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            // Explicit export/share action reading straight off disk below --
            // must see any not-yet-flushed edits first (see PendingXlsxChangeSet.swift).
            self.flushPendingXlsxChangesIfNeeded()

            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            //excel file creation
            let url = serviceInstance.writeXlsxEmail(fp: self.local_xlsx_file_path.isEmpty ? "" : self.local_xlsx_file_path)

            //save temp content
            var result = self.content
            for idx in 0..<self.f_calculated.count{
                if let l_idx = self.location.index(of: self.f_location[idx]){
                    result[l_idx] = self.f_calculated[idx]
                }
            }
            self.csvexport(result: result)

            let today: Date = Date()
            let dateFormatter: DateFormatter = DateFormatter()
            dateFormatter.dateFormat = "MM-dd-yyyy HH-mm-ss"
            let date = dateFormatter.string(from: today)

            var fileName = date + "_XLSV_"
            if appd.excelfilename != "" {
                fileName = fileName + appd.excelfilename
                fileName = fileName.removingPercentEncoding ?? fileName
            }
            if !fileName.hasSuffix(".xlsx") {
                fileName += ".xlsx"
            }

            // Was previously handed to MFMailComposeViewController as an in-memory
            // attachment -- that needed a configured Mail account and left the
            // saved copy wherever Mail happened to put it, both of which the daily
            // test/compare loop on this feature kept tripping over. A
            // UIDocumentPickerViewController(forExporting:) lets the user save
            // straight into any Files location (On My iPad, iCloud Drive, a
            // specific folder) with no Mail account needed, so copy both the xlsx
            // (its writeXlsxEmail-produced name won't match what the user typed
              // in the export alert) and the csv snapshot into the temp directory
            // under their final names first.
            var exportURLs: [URL] = []
            let tempDir = FileManager.default.temporaryDirectory

            if self.isExcel, let sourceURL = url {
                let renamedURL = tempDir.appendingPathComponent(fileName)
                try? FileManager.default.removeItem(at: renamedURL)
                if (try? FileManager.default.copyItem(at: sourceURL, to: renamedURL)) != nil {
                    exportURLs.append(renamedURL)
                }
            }

            if let csvData = self.data {
                let csvURL = tempDir.appendingPathComponent(date + ".csv")
                try? csvData.write(to: csvURL)
                exportURLs.append(csvURL)
            }

            self.hideLoading()

            guard !exportURLs.isEmpty else {
                self.showResultAlert(title: PanelStrings.exportFailed, message: PanelStrings.exportFailedMessage)
                return
            }

            let picker = UIDocumentPickerViewController(forExporting: exportURLs)
            picker.delegate = self
            self.present(picker, animated: true, completion: nil)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        showResultAlert(title: PanelStrings.exportComplete, message: PanelStrings.fileSaved)
    }

    // Restored original export mechanism (this whole file used to route
    // through this unconditionally before proceedToFilesExport replaced it as
    // the default) -- kept available via presentExportDestinationChoice's
    // "Send via Email" option for whatever workflow specifically wants a
    // Mail attachment rather than a Files save.
    func proceedToMailExport() {
        showLoading()
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            self.flushPendingXlsxChangesIfNeeded()

            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            let url = serviceInstance.writeXlsxEmail(fp: self.local_xlsx_file_path.isEmpty ? "" : self.local_xlsx_file_path)

            var result = self.content
            for idx in 0..<self.f_calculated.count{
                if let l_idx = self.location.index(of: self.f_location[idx]){
                    result[l_idx] = self.f_calculated[idx]
                }
            }
            self.csvexport(result: result)

            self.hideLoading()

            guard MFMailComposeViewController.canSendMail() else {
                self.showResultAlert(title: PanelStrings.mailNotAvailable, message: PanelStrings.mailNotConfigured)
                return
            }

            let today: Date = Date()
            let dateFormatter: DateFormatter = DateFormatter()
            dateFormatter.dateFormat = "MM-dd-yyyy HH-mm-ss"
            let date = dateFormatter.string(from: today)

            let mail = MFMailComposeViewController()
            mail.mailComposeDelegate = self
            mail.setSubject("from ios")

            var fileName = date + "_XLSV_"
            if appd.excelfilename != "" {
                fileName = fileName + appd.excelfilename
                fileName = fileName.removingPercentEncoding ?? fileName
            }
            if !fileName.hasSuffix(".xlsx") {
                fileName += ".xlsx"
            }

            if self.isExcel, let url2 = url, let fileData = NSData(contentsOfFile: url2.path) {
                mail.addAttachmentData(fileData as Data, mimeType: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", fileName: fileName)
            } else {
                print("noContent")
            }

            if let csvData = self.data {
                mail.addAttachmentData(csvData, mimeType: "text/csv", fileName: date + ".csv")
            }

            self.present(mail, animated: true, completion: nil)
        }
    }

    @objc func filesave() {
        let alert = UIAlertController(
            title: PanelStrings.saveBackup,
            message: PanelStrings.enterFileName,
            preferredStyle: .alert
        )
        
        // Add text field
        // Prefilled with the open file's name so Save works with one tap.
        let appdForName = UIApplication.shared.delegate as! AppDelegate
        let defaultName = ExcelHelper.defaultBackupName(filePath: local_xlsx_file_path)
        alert.addTextField { textField in
            textField.placeholder = PanelStrings.fileNameExample
            textField.text = defaultName
            textField.clearButtonMode = .whileEditing
        }
        
        // Save action
        // [weak self, weak alert] -- capturing `alert` itself (to read its own text
        // field) inside a closure that `alert` also owns (via addAction) is a
        // self-contained retain cycle: alert -> saveAction -> this closure -> alert.
        // That cycle needs no external reference to persist, so it never breaks on
        // its own even after the alert is dismissed -- and since this closure also
        // captures self, self stays trapped in it forever too.
        let saveAction = UIAlertAction(title: PanelStrings.save, style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let fileName = ExcelHelper.backupBaseName(fromTyped: alert?.textFields?.first?.text ?? "")

            if fileName.isEmpty {
                self.showResultAlert(title: PanelStrings.invalidName, message: PanelStrings.pleaseEnterFileName)
                return
            }

            // Same name as an existing backup: ask before replacing it.
            let appd = UIApplication.shared.delegate as! AppDelegate
            if !self.isCSV,
               let existing = ExcelHelper.namedXlsxBackupURL(name: fileName, filePath: self.local_xlsx_file_path, forFileFill: false),
               FileManager.default.fileExists(atPath: existing.path) {
                let confirm = UIAlertController(title: PanelStrings.backupExistsTitle,
                                                message: PanelStrings.backupExistsMessage(existing.lastPathComponent),
                                                preferredStyle: .alert)
                confirm.addAction(UIAlertAction(title: PanelStrings.cancel, style: .cancel))
                confirm.addAction(UIAlertAction(title: PanelStrings.replace, style: .destructive) { [weak self] _ in
                    self?.performBackupSave(fileName: fileName)
                })
                self.present(confirm, animated: true)
                return
            }
            self.performBackupSave(fileName: fileName)
        }
        
        // Cancel action
        alert.addAction(UIAlertAction(title: PanelStrings.cancel, style: .cancel))
        alert.addAction(saveAction)
        
        self.present(alert, animated: true)
    }

    /// The actual Save Backup write, after the name is validated/confirmed.
    private func performBackupSave(fileName: String) {

        // The disk write below (CSV or xlsx) can take real time on a
        // large file -- showLoading()/hideLoading() give the user
        // feedback (doesn't make the write itself faster); the
        // DispatchQueue.main.async hop gives the spinner one runloop
        // turn to actually paint before the synchronous work blocks the
        // main thread (same pattern as applyRowFilters()/proceedToEmail()).
        self.showLoading()
        DispatchQueue.main.async {
            // A CSV-mode sheet has no source .xlsx to hand off to
            // writeXlsxBackup -- write a .csv backup directly from content/
            // location instead, into the same Backups directory.
            if self.isCSV {
                let url = self.writeCsvBackup(filename: fileName)
                self.hideLoading()
                if url == nil {
                    self.showResultAlert(title: PanelStrings.saveFailed, message: PanelStrings.backupFailedMessage)
                } else {
                    self.showResultAlert(title: PanelStrings.backupSaved, message: PanelStrings.backupSavedMessage)
                }
                return
            }

            // Explicit save action reading straight off disk below -- must see
            // any not-yet-flushed edits first (see PendingXlsxChangeSet.swift).
            self.flushPendingXlsxChangesIfNeeded()

            let serviceInstance = Service(
                imp_sheetNumber: 0,
                imp_stringContents: [String](),
                imp_locations: [String](),
                imp_idx: [Int](),
                imp_fileName: "",
                imp_formula: [String]()
            )

            let appd = UIApplication.shared.delegate as! AppDelegate

            let url = serviceInstance.writeXlsxBackup(
                fp: self.local_xlsx_file_path.isEmpty ? "" : self.local_xlsx_file_path,
                filename: fileName
            )

            self.hideLoading()

            if url == nil {
                self.showResultAlert(title: PanelStrings.saveFailed, message: PanelStrings.backupFailedMessage)
            } else {
                self.showResultAlert(title: PanelStrings.backupSaved, message: PanelStrings.backupSavedMessage)
            }
        }
    }

    private func writeCsvBackup(filename: String) -> URL? {
        var locationIndex: [String: Int] = [:]
        locationIndex.reserveCapacity(location.count)
        for (idx, loc) in location.enumerated() {
            if locationIndex[loc] == nil {
                locationIndex[loc] = idx
            }
        }

        let csvString = NSMutableString()
        for i in (1..<ROWSIZE) {
            for j in (1..<COLUMNSIZE) {
                let path = String(j) + "," + String(i)
                if let k = locationIndex[path] {
                    if content[k].contains(",") {
                        csvString.append(content[k].replacingOccurrences(of: ",", with: "#comma#"))
                    } else if content[k].contains("\n") {
                        // dropped, matching csvexport's own handling
                    } else {
                        csvString.append(content[k])
                    }
                } else {
                    csvString.append("")
                }
                if j != COLUMNSIZE - 1 {
                    csvString.append(",")
                }
            }
            csvString.append("\n")
        }

        guard let data = (csvString as String).data(using: .utf8) else { return nil }
        guard let backupDirURL = ExcelHelper().getBackupDirectory() else { return nil }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmm"
        let timestamp = formatter.string(from: Date())
        let safeName = filename.replacingOccurrences(of: " ", with: "") == "" ? "backup" : filename
        let backupURL = backupDirURL.appendingPathComponent("\(safeName)_\(timestamp).csv")

        do {
            if FileManager.default.fileExists(atPath: backupURL.path) {
                try FileManager.default.removeItem(at: backupURL)
            }
            try data.write(to: backupURL, options: .atomic)
            return backupURL
        } catch {
            print("Failed to write CSV backup: \(error.localizedDescription)")
            return nil
        }
    }

    // Helper function to reduce duplication
    func showResultAlert(title: String, message: String) {
        let resultAlert = UIAlertController(
            title: title,
            message: message,
            preferredStyle: .alert
        )
        
        resultAlert.addAction(UIAlertAction(title: "OK", style: .default))
        self.present(resultAlert, animated: true)
    }
    
    
    @objc func takeDailyBackup(msg:String = "") {
        //make a backup
        let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        //excel backups
        let url = serviceInstance.writeXlsxBackup(fp: local_xlsx_file_path.isEmpty ? "" : local_xlsx_file_path,isAutoSave: true,msg: msg)
        
        
    }
    
    func uploadFileToICloud(url: URL,filename: String) {
        let fileManager = FileManager.default
        
        if let containerUrl = FileManager.default.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Documents") {
            if !FileManager.default.fileExists(atPath: containerUrl.path, isDirectory: nil) {
                do {
                    //create directory
                    try FileManager.default.createDirectory(at: containerUrl, withIntermediateDirectories: true, attributes: nil)
                }
                catch {
                    print(error.localizedDescription)
                }
            }
            
            let fileUrl = containerUrl.appendingPathComponent(filename.replacingOccurrences(of: ".xlsx", with: "") + ".xlsx")
            do {
                // Check if the file already exists in iCloud and remove it if it does
                if fileManager.fileExists(atPath: fileUrl.path) {
                    try fileManager.removeItem(at: fileUrl)
                }
                
                // Copy the file to iCloud Drive
                try fileManager.copyItem(at: url, to: fileUrl)
                
                // Verify the file was successfully copied
                if fileManager.fileExists(atPath: fileUrl.path) {
                    print("File verified to exist in iCloud Drive at: \(fileUrl.path)")
                } else {
                    print("File could not be verified in iCloud Drive")
                }
            } catch {
                print("Error uploading file to iCloud Drive: \(error.localizedDescription)")
            }
           
        }
    }
    
    func uploadFileToICloudCSV(filename: String) {
        let fileManager = FileManager.default
        
        // Get the path to the local file
        let pathDirectory = getRootDocumentsDirectory()
        let filePath = pathDirectory.appendingPathComponent("importedCSV").appendingPathComponent("tempCSV.csv")
        
        guard fileManager.fileExists(atPath: filePath.path) else {
            print("Local file does not exist at: \(filePath.path)")
            return
        }
        
        guard let containerUrl = fileManager.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Documents") else {
            print("iCloud container URL is not available.")
            return
        }
        
        let fileUrl = containerUrl.appendingPathComponent(filename.replacingOccurrences(of: ".csv", with: "") + ".csv")
        
        do {
            // Remove the file in iCloud if it already exists
            if fileManager.fileExists(atPath: fileUrl.path) {
                try fileManager.removeItem(at: fileUrl)
                print("Existing file in iCloud removed at: \(fileUrl.path)")
            }
            
            // Copy the file to iCloud Drive
            try fileManager.copyItem(at: filePath, to: fileUrl)
            print("File successfully uploaded to iCloud Drive at: \(fileUrl.path)")
            
        } catch {
            print("Error during file upload to iCloud: \(error.localizedDescription)")
        }
    }
    
    
    @IBAction func elsxExportAction(_ sender: Any) {
        // Used to call readAllJsonFiles() + createxlsxSheet() + a blocking
        // sleep(4) before exporting -- createxlsxSheet() is actually
        // excelAddSheet() under a stale name (silently adding a blank sheet
        // to the workbook on every export), and the sleep was just guessing
        // at how long that reload would take instead of waiting for it.
        // writeXlsxEmail/flushPendingXlsxChangesIfNeeded (see proceedToEmail)
        // already read the current on-disk state directly, so none of that
        // was actually needed to produce a correct export.
        excelEmail()
    }
    
    func readAllJsonFiles(){
        
        for i in 0..<localFileNames.count {
            
            //FileNameCollectionview Change Page
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            appd.collectionViewCellSizeChanged = 1
            appd.cswLocation.removeAll()
            appd.customSizedWidth.removeAll()
            appd.cshLocation.removeAll()
            appd.customSizedHeight.removeAll()
            
            
            f_calculated.removeAll()
            f_content.removeAll()
            content.removeAll()
            location.removeAll()
            f_location_alphabet.removeAll()
            
            //print("sheet changed",indexPath.item)
            selectedSheet = i
            stringboxText = ""
            
            
            initSheetData()
            //
            FileCollectionView.reloadData()
            fileTitle.text = localFileNames[selectedSheet]
            //
            
            calcPrep()
            if !isCSV {
                calculatormode_update_main()
            }

            DispatchQueue.main.async() {
                appd.collectionViewCellSizeChanged = 1
                self.myCollectionView.collectionViewLayout.invalidateLayout()
                self.myCollectionView.reloadData()
            }
        }
    }
    
    
    func rejectCapitalLetters(chaos:String) -> String{
        let capitalLetterRegEx = "[A-Z]"
        let exist = NSPredicate(format: "SELF MATCHES %@", capitalLetterRegEx).evaluate(with: chaos)
        if exist {
            return ""
        }else{
            return chaos
        }
    }
    
    func calcPrep(){
        
        
        for idx in 0..<content.count {
            let checkit = content[idx].replacingOccurrences(of: "¥", with: "").replacingOccurrences(of: "$", with: "").replacingOccurrences(of: "€", with: "")
            if Double(checkit) != nil{
                
                
                let number = location[idx].components(separatedBy: ",")[0]
                let number2 = location[idx].components(separatedBy: ",")[1]
                let intnumber = Int(number)
                let alphabets = getExcelColumnName(columnNumber: intnumber!)
                let each = String(alphabets + number2)//no need ","
                
            }
        }
    }
    
    func numberOnlyString(text: String) -> String {
        let okayChars = Set("1234567890")
        return text.filter {okayChars.contains($0) }
    }
    
    
    func excelFormulaExpression(src:String)->String{
        var formatted = src
        formatted = formatted.replacingOccurrences(of: "sqrt", with: "SQRT")
        formatted = formatted.replacingOccurrences(of: "logd", with: "LOG10")
        formatted = formatted.replacingOccurrences(of: "log", with: "LOG")
        formatted = formatted.replacingOccurrences(of: "pi", with: "PI()")
        formatted = formatted.replacingOccurrences(of: "e^", with: "EXP")
        return formatted
    }
    
    func elsvFormulaExpression(src:[String])->[String]{
        var formatted = src
        for i in 0..<formatted.count{
            formatted[i] = formatted[i].replacingOccurrences(of: "SQRT", with: "sqrt")
            formatted[i] = formatted[i].replacingOccurrences(of: "LOG10", with: "log10")
            formatted[i] = formatted[i].replacingOccurrences(of: "LOG", with: "log")
            formatted[i] = formatted[i].replacingOccurrences(of: "PI()", with: "pi")
            formatted[i] = formatted[i].replacingOccurrences(of: "EXP", with: "exp^")
        }
        
        return formatted
    }
    
    @objc func sinAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=sin("
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "sin("
        }
    }
    
    @objc func asinAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=asin("
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "asin("
        }
    }
    
    @objc func cosAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=cos("
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "cos("
        }
    }
    
    @objc func acosAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=acos("
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "acos("
        }
    }
    
    @objc func tanAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=tan("
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "tan("
        }
    }
    
    @objc func atanAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=atan("
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "atan("
        }
    }
    
    @objc func logdAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=log10("
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "log10("
        }
    }
    
    @objc func lnAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=log("
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "log("
        }
    }
    
    @objc func expAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=e"
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "e"
        }
    }
    
    @objc func powAction(){
        
        datainputview.stringbox.text = datainputview.stringbox.text + "^"
        
    }
    
    @objc func piAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=pi"
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "pi"
        }
    }
    
    @objc func plusmarkAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "="
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "+"
        }
    }
    
    @objc func crossAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "="
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "*"
        }
    }
    
    @objc func openBraceAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=("
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "("
        }
    }
    
    @objc func closeBraceAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "="
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + ")"
        }
    }
    
    @objc func commaAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "="
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + ","
        }
    }
    
    @objc func colonAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "="
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + ":"
        }
    }
    
    
    
    @objc func hwAction(){
        let targetViewController = self.storyboard!.instantiateViewController(withIdentifier: "HandwritingView")

        targetViewController.modalPresentationStyle = .overCurrentContext
        targetViewController.view.backgroundColor = UIColor.clear

        self.present(targetViewController, animated: true, completion: nil)

    }

    // Shows the dedicated speechView panel in place of datainputview and
    // immediately starts dictation -- matches the old single-tap-to-start
    // behavior datainputview's own mic button used to have directly, just
    // handed off to the new panel's own mic button as the stop control.
    @objc func openSpeechView(){
        guard let datainputview = datainputview else { return }
        datainputview.stringbox.resignFirstResponder()

        if speechview == nil {
            speechview = speechView(frame: CGRect(x: datainputview.frame.origin.x,
                                                    y: datainputview.frame.origin.y,
                                                    width: 210, height: 230))
            speechview.back.addTarget(self, action: #selector(closeSpeechView), for: UIControl.Event.touchUpInside)
            speechview.speechButton.addTarget(self, action: #selector(speechViewMicAction), for: UIControl.Event.touchUpInside)
            speechview.transcriptionView.text = speechPlaceholderHintText()
            self.view.addSubview(speechview)
        } else {
            // datainputview can get recreated at a different position (e.g.
            // keyboard/orientation changes) between opens -- keep speechview
            // aligned with wherever it currently is.
            speechview.frame.origin = datainputview.frame.origin
        }

        isSpeechInputModeActive = true
        datainputview.isHidden = true
        speechview.isHidden = false
        speechViewMicAction()
    }

    // Stops dictation (if still running -- addresses the mic otherwise
    // staying hot with no visible UI after the panel closes) and hands
    // control back to datainputview. The only place isSpeechInputModeActive
    // goes false -- voice commands must never close speech mode themselves,
    // only this button does.
    @objc func closeSpeechView(){
        isSpeechInputModeActive = false
        if speechInputHelper.isRecording {
            speechInputHelper.stop()
        }

        // Cleared here rather than left for the next openSpeechView() to
        // reset -- onStateChange(true) does reset speechLiveTranscript/
        // speechCommittedPrefix/speechRowFillHistory when recording starts
        // again, but that's lazy: until then this state just sits stale,
        // and speechview.transcriptionView specifically was never touched
        // by that reset at all, so reopening would briefly show whatever
        // was left on screen from before back was tapped.
        speechColonPauseWorkItem?.cancel()
        speechColonPauseWorkItem = nil
        speechLiveTranscript = ""
        speechCommittedPrefix = ""
        speechRowFillHistory.removeAll()
        speechview?.transcriptionView.text = ""

        speechview?.isHidden = true
        datainputview?.isHidden = false
        datainputview?.stringbox.becomeFirstResponder()
    }

    // Re-asserts speech-mode visibility (and keyboard state) after anything
    // that might have touched datainputview/speechview along the way --
    // commit's collection view reload runs didSelectItemAt, which sets
    // datainputview state and can leave/put datainputview.stringbox back as
    // first responder, popping the keyboard up and visually bumping
    // speechview. Explicitly resigning both text inputs here forces the
    // keyboard back down every time. Called after every voice-command
    // commit so speech mode only ever ends via closeSpeechView's explicit
    // back-button tap.
    private func enforceSpeechViewVisibilityIfActive(){
        guard isSpeechInputModeActive else { return }
        datainputview?.stringbox.resignFirstResponder()
        speechview?.transcriptionView.resignFirstResponder()
        datainputview?.isHidden = true
        speechview?.isHidden = false
    }

    // speechView's own mic button -- same toggle speechAction used to be,
    // just mirroring into speechview.transcriptionView instead of
    // datainputview.stringbox now that dictation has its own dedicated view.
    @objc func speechViewMicAction(){
        speechInputHelper.toggle(onResult: { [weak self] text in
            DispatchQueue.main.async {
                guard let self = self else { return }
                // Backing store for command-detection, kept separate from
                // speechview.transcriptionView (see speechLiveTranscript's
                // own comment) -- transcriptionView is still mirrored right
                // after so the user keeps seeing live dictation, but nothing
                // reads commands from it anymore.
                //
                // text is the recognizer's own raw transcript for whatever
                // it's heard since the last startNewSegment() -- it has no
                // idea we appended a ":" on a pause (appendColonAfterSpeechPause
                // resets the segment for exactly this reason), so the full
                // live value is always speechCommittedPrefix + text, never
                // text alone.
                self.speechLiveTranscript = self.speechCommittedPrefix + text
                self.speechview?.transcriptionView.text = self.speechLiveTranscript
                self.evaluateStringboxVoiceCommands()
            }
        }, onStateChange: { [weak self] isRecording in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.speechview?.speechButton.tintColor = isRecording ? .systemRed : nil
                if isRecording {
                    self.speechRowFillHistory.removeAll()
                    self.speechLiveTranscript = ""
                    self.speechCommittedPrefix = ""
                } else {
                    self.speechColonPauseWorkItem?.cancel()
                    self.speechColonPauseWorkItem = nil
                }
            }
        })
    }

    // Runs the voice-command checks against the live speech transcript --
    // deliberately its own String, not datainputview.stringbox.text.
    // Previously this read stringbox directly and was also wired to
    // textViewDidChange so typed "next"/"改行"/etc. worked too, but that
    // meant ordinary typed text merely *containing* one of those trigger
    // substrings partway through (a sentence with "next" in it, a literal
    // value like "A28") would intercept the keystroke -- clearing the box,
    // committing partial content, or jumping to a different cell mid-type.
    // Keeping speech's transcript in its own store means typing and voice
    // commands can never step on each other again, structurally, not just
    // by convention.
    //
    // All checks run against one concatenated, space-stripped copy of that
    // text rather than the raw formattedString: en-US recognition puts
    // spaces between words ("100 next 200") but ja-JP recognition generally
    // doesn't space out separate words the same way ("100次200" as one
    // run), and \b-word-boundary matching for "next"/"delete" would itself
    // fail once spaces are gone (a digit run right against a letter run has
    // no boundary between them), so both problems are solved together by
    // stripping spaces once and matching plain substrings throughout.
    private func evaluateStringboxVoiceCommands(){
        guard speechview != nil else { return }
        let history = speechConcatenatedHistory(speechLiveTranscript)

        let deleteRange = speechDeleteCommandRange(in: history)
        let nextRange = speechNextCommandRange(in: history)
        let lineBreakRange = speechLineBreakCommandRange(in: history)

        // Whichever trigger word was actually said/typed first wins, if
        // more than one shows up in the same (revised) transcript.
        let winnerBound = [deleteRange?.lowerBound, nextRange?.lowerBound, lineBreakRange?.lowerBound]
            .compactMap { $0 }
            .min()

        guard let winnerBound = winnerBound else {
            // No command matched -- leave the box content as-is, it's just
            // ordinary in-progress input, but arm the pause-triggered colon
            // append for whenever speech goes quiet.
            scheduleSpeechColonAppend()
            return
        }

        // A command matched -- cancel any pending colon append, it's moot
        // now that the segment is ending, and drop any colon prefix so it
        // doesn't leak into the next segment.
        speechColonPauseWorkItem?.cancel()
        speechColonPauseWorkItem = nil
        speechCommittedPrefix = ""

        if deleteRange?.lowerBound == winnerBound {
            speechLiveTranscript = ""
            speechview?.transcriptionView.text = ""
            speechInputHelper.startNewSegment()
            return
        }

        if let n = nextRange, n.lowerBound == winnerBound {
            let committed = speechFinalizeCommittedValue(String(history[history.startIndex..<n.lowerBound]))
            commitSpeechSegment(committed, advance: true)
            speechLiveTranscript = ""
            speechview?.transcriptionView.text = ""
            speechInputHelper.startNewSegment()
            return
        }

        if let lb = lineBreakRange, lb.lowerBound == winnerBound {
            let committed = speechFinalizeCommittedValue(String(history[history.startIndex..<lb.lowerBound]))
            if committed.isEmpty {
                // Nothing was dictated before "改行" this segment -- don't
                // commit at all. commitSpeechSegment("", ...) would still
                // call virtual_input, which turns "" into a single space and
                // writes it via excelEntry, silently blanking whatever's
                // already in the current cell. Just move to the row start.
                //
                // moveToRowFillStartOnNextRow() runs synchronously and
                // already sets stringbox.text to the target cell's real
                // content via its own navigateToSpeechIndexPath ->
                // didSelectItemAt call -- don't stomp that with a blind
                // clear afterward (that was the actual bug: it ran every
                // single time, unconditionally overwriting whatever
                // didSelectItemAt had just correctly loaded).
                moveToRowFillStartOnNextRow()
            } else {
                // Chained through the commit's own completion rather than
                // called right after it -- commitSpeechSegment's refresh
                // ends in its own delayed reselect of self.currentindex, so
                // calling moveToRowFillStartOnNextRow() synchronously right
                // after it was racing that delayed reselect, which could
                // still land afterward and overwrite the row-start
                // navigation back to wherever the plain column advance left
                // off. Same reasoning as above: no blind clear after this,
                // moveToRowFillStartOnNextRow's own navigation sets the
                // right content once it actually runs.
                commitSpeechSegment(committed, advance: true) { [weak self] in
                    self?.moveToRowFillStartOnNextRow()
                }
            }
            speechLiveTranscript = ""
            speechInputHelper.startNewSegment()
            return
        }
    }

    // Removed: this used to also run evaluateStringboxVoiceCommands() on
    // every keystroke so typed "next"/"改行"/etc. would trigger the same
    // behavior speech dictation gets. That broke ordinary typing -- any
    // manually-typed text that merely *contained* one of those trigger
    // substrings partway through (e.g. typing a sentence with "next" in
    // it, or a literal value like "A28") would immediately intercept the
    // keystroke: clear the box, commit partial content, or jump to a
    // different cell. Voice commands are speech-only again; typing is
    // back to being handled solely by textView(_:shouldChangeTextIn:)'s
    // Enter-key handling above.

    // Strips every Unicode whitespace variant, not just plain " " and the
    // ideographic space -- a stray character the recognizer inserts that
    // isn't one of those two (e.g. a no-break space) would otherwise sail
    // through into a committed cell value looking numeric but failing
    // Double(_:), which silently breaks any formula referencing that cell
    // (see calculatormode_update_main's literalContent trimming).
    private func speechConcatenatedHistory(_ text: String) -> String {
        let normalized = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
        return normalized.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    // Fires speechPauseColonDelay seconds after the *last* speech update
    // with no command in it -- every new update cancels and reschedules
    // this, so it only actually runs once things have gone quiet.
    private func scheduleSpeechColonAppend(){
        speechColonPauseWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.appendColonAfterSpeechPause()
        }
        speechColonPauseWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + speechPauseColonDelay, execute: workItem)
    }

    // Marks the pause with ":" so voice dictation can build up
    // virtual_input's existing ":"-separated bulk-fill syntax (e.g. "100"
    // <pause> "200" <pause> "300" -> "100:200:300") without having to say
    // "colon" out loud. The trailing "→" that actually activates
    // virtual_input's fill parsing gets appended once, at commit time, by
    // speechFinalizeCommittedValue -- not here on every pause, which would
    // produce "100:→200:→300" instead of the clean "100:200:300→".
    // Skips appending if the transcript already ends with one, so
    // back-to-back pauses with nothing new said don't pile up colons.
    //
    // Restarts the recognition segment here (unlike the delete/next/改行
    // commands, which end the whole segment) -- the recognizer's own
    // transcript otherwise keeps growing from before the pause, so without
    // resetting it, the next onResult would duplicate everything already
    // folded into the colon-terminated prefix.
    private func appendColonAfterSpeechPause(){
        guard !speechLiveTranscript.isEmpty, !speechLiveTranscript.hasSuffix(":") else { return }
        speechCommittedPrefix = speechLiveTranscript + ":"
        speechLiveTranscript = speechCommittedPrefix
        speechview?.transcriptionView.text = speechLiveTranscript
        speechInputHelper.startNewSegment()
    }

    // speechView.inputSelector's "→"/"↓" segments (index 0/1) -- picks
    // which direction voice-driven fills advance in, read fresh at each
    // commit rather than cached, since the user can flip the segmented
    // control mid-dictation.
    private var speechFillsDown: Bool {
        speechview?.inputSelector.selectedSegmentIndex == 1
    }

    // Appends the "→"/"↓" that activates virtual_input's ":"-separated
    // bulk-fill parsing, but only once and only when there's actually a
    // ":" in the committed value -- a plain single-value commit (no pause
    // in the middle) should stay a plain literal string, not gain a
    // trailing arrow it doesn't need.
    private func speechFinalizeCommittedValue(_ value: String) -> String {
        guard value.contains(":") else { return value }
        return value + (speechFillsDown ? "↓" : "→")
    }

    // Shown in transcriptionView while empty -- a quick reminder of the
    // command words in whatever language the recognizer is actually running
    // in, since the words themselves aren't otherwise discoverable from the
    // UI. Uses each language's first/simplest synonym from
    // speechLineBreakCommandRange/speechDeleteCommandRange above, not a
    // literal translation -- those functions are what actually decides what
    // counts as a command. "yes"/next-column-shift is left out here since
    // it's the least-used of the three and the hint is already dense.
    private func speechPlaceholderHintText() -> String {
        switch Locale.current.languageCode {
        case "ja": return "「次」= 改行　「消去」= 削除"
        case "fr": return "\"suivant\" = retour à la ligne, \"supprimer\" = supprimer"
        case "de": return "\"weiter\" = neue Zeile, \"löschen\" = löschen"
        case "da": return "\"næste\" = ny linje, \"slet\" = slet"
        case "es": return "\"siguiente\" = nueva línea, \"borrar\" = borrar"
        case "ru": return "\"далее\" = новая строка, \"удалить\" = удалить"
        case "tr": return "\"sonraki\" = yeni satır, \"sil\" = sil"
        case "pt": return "\"seguinte\" = nova linha, \"apagar\" = apagar"
        case "ko": return "\"다음\" = 줄 바꿈, \"삭제\" = 삭제"
        case "it": return "\"avanti\" = nuova riga, \"cancella\" = cancella"
        case "el": return "\"επόμενο\" = νέα γραμμή, \"διαγραφή\" = διαγραφή"
        case "sv": return "\"nästa\" = ny rad, \"radera\" = radera"
        case "nl": return "\"volgende\" = nieuwe regel, \"verwijderen\" = verwijderen"
        case "fi": return "\"seuraava\" = uusi rivi, \"poista\" = poista"
        case "pl": return "\"dalej\" = nowa linia, \"usuń\" = usuń"
        case "lv": return "\"tālāk\" = jauna rinda, \"dzēst\" = dzēst"
        case "uk": return "\"далі\" = новий рядок, \"видалити\" = видалити"
        case "cs": return "\"další\" = nový řádek, \"smazat\" = smazat"
        case "zh": return "「下一个」= 换行，「删除」= 删除"
        default:   return "\"ok\" = new line, \"delete\" = delete"
        }
    }

    // Plain substring search, not \b-bounded -- history has no spaces left
    // by the time this runs, so a word-boundary regex would never match a
    // trigger word sitting directly against a digit run (e.g. "100next200").
    // Earliest-matching word wins, same as the cross-command priority in
    // evaluateStringboxVoiceCommands -- lets any configured synonym in any
    // supported language trigger the command, since SFSpeechRecognizer only
    // ever recognizes in one locale at a time (Locale.current) so there's
    // no real risk of a word from an unused language accidentally matching.
    private func speechFirstMatch(_ words: [String], in history: String) -> Range<String.Index>? {
        words.compactMap { history.range(of: $0, options: .caseInsensitive) }
            .min { $0.lowerBound < $1.lowerBound }
    }

    // "next" -- commit + advance one column. Affirmative-style words
    // ("yes"/はい), not literal "next" -- that word is reserved for the
    // linebreak command below, matching the ja pattern already set.
    private func speechNextCommandRange(in history: String) -> Range<String.Index>? {
        speechFirstMatch([
            "yes", "yep",     // en
            "はい",                  // ja
            "oui", "d'accord",      // fr
            "ja",                   // de
            "ja",                   // da
            "sí", "vale",           // es
            "да",                   // ru
            "evet",                 // tr
            "sim",                  // pt
            "네", "예",               // ko
            "sì",                   // it
            "ναι",                  // el
            "ja",                   // sv
            "ja",                   // nl
            "kyllä",                // fi
            "tak",                  // pl
            "jā",                   // lv
            "так",                  // uk
            "ano",                  // cs
            "是", "好"                // zh
        ], in: history)
    }

    private func speechDeleteCommandRange(in history: String) -> Range<String.Index>? {
        speechFirstMatch([
            "delete",  // en
            "消去",     // ja
            "supprimer", // fr
            "löschen", // de
            "slet",    // da
            "borrar",  // es
            "удалить", // ru
            "sil",     // tr
            "apagar",  // pt
            "삭제",     // ko
            "cancella", // it
            "διαγραφή", // el
            "radera",  // sv
            "verwijderen", // nl
            "poista",  // fi
            "usuń",    // pl
            "dzēst",   // lv
            "видалити", // uk
            "smazat",  // cs
            "删除"      // zh
        ], in: history)
    }

    // "改行"/linebreak -- row-shift command. Continuation-style words
    // ("next"/次), not affirmative ones -- see speechNextCommandRange.
    private func speechLineBreakCommandRange(in history: String) -> Range<String.Index>? {
        speechFirstMatch([
            "linebreak", "next", "ok", // en
            "次",                   // ja
            "suivant",             // fr
            "weiter",              // de
            "næste",               // da
            "siguiente",           // es
            "далее",               // ru
            "sonraki",             // tr
            "seguinte",            // pt
            "다음",                  // ko
            "avanti",              // it
            "επόμενο",             // el
            "nästa",               // sv
            "volgende",            // nl
            "seuraava",            // fi
            "dalej",               // pl
            "tālāk",               // lv
            "далі",                // uk
            "další",               // cs
            "下一个"                 // zh
        ], in: history)
    }

    // Mirrors what a real tap on the cell does -- selectItem only updates
    // the visual highlight, the delegate call is what actually moves
    // currentindex/cursor and refreshes datainputview.stringbox.
    private func navigateToSpeechIndexPath(_ indexPath: IndexPath){
        myCollectionView.selectItem(at: indexPath,
                                     animated: true,
                                     scrollPosition: [.centeredVertically, .centeredHorizontally])
        collectionView(myCollectionView, didSelectItemAt: indexPath)
        enforceSpeechViewVisibilityIfActive()
    }

    // "改行"/"linebreak" -- return to the leftmost column filled so far
    // this row (speechRowFillHistory, recorded by commitSpeechSegment
    // below) and move one row down, then start a fresh history for that
    // new row. Mirrors Excel's
    // Tab-across-then-Enter behavior: Enter returns to where the row
    // started, one row down, not wherever Tab last left off.
    private func moveToRowFillStartOnNextRow(){
        defer { speechRowFillHistory.removeAll() }

        // Falls back to the current cell's own column/row when nothing's
        // been filled via "next" yet this session, so "改行" said on its
        // own still does something sensible: just move down one row at the
        // current column, instead of being a no-op.
        let firstRow = speechRowFillHistory.first?.indexPath.section ?? currentindex?.section
        let targetColumn = speechRowFillHistory.map({ $0.indexPath.item }).min() ?? currentindex?.item

        guard let firstRow = firstRow, let targetColumn = targetColumn else {
            enforceSpeechViewVisibilityIfActive()
            return
        }

        let targetRow = firstRow + 1
        guard targetColumn >= 1, targetColumn <= COLUMNSIZE, targetRow >= 1, targetRow <= ROWSIZE else {
            print("speech linebreak: target (\(targetColumn),\(targetRow)) out of bounds -- COLUMNSIZE=\(COLUMNSIZE) ROWSIZE=\(ROWSIZE)")
            speechview?.transcriptionView.text = ""
            enforceSpeechViewVisibilityIfActive()
            return
        }

        print("speech linebreak: moving to column \(targetColumn) row \(targetRow)")
        navigateToSpeechIndexPath(IndexPath(item: targetColumn, section: targetRow))
        // navigateToSpeechIndexPath -> didSelectItemAt already set
        // stringbox.text to this cell's real content -- nothing more to do.
    }

    // Mirrors what textView(_:shouldChangeTextIn:)'s Enter-key handling does
    // after input(), but via virtual_input(source:cellId:) since we're
    // committing a value that never went through datainputview.stringbox's
    // own editing flow -- using input() here would read+clear stringbox.text
    // out from under the live dictation still writing into it.
    //
    // advance controls whether the cursor moves afterward at all -- true
    // for "next"/"改行" (the latter then overrides the destination via
    // moveToRowFillStartOnNextRow anyway, but still wants right_bool/
    // down_bool's normal bookkeeping along the way). Which direction it
    // moves in when advancing follows speechFillsDown (speechView's →/↓
    // selector), read fresh here rather than cached.
    private func commitSpeechSegment(_ value: String, advance: Bool, completion: (() -> Void)? = nil){
        guard currentindex != nil else {
            completion?()
            return
        }

        let committedIndexPath = currentindex!
        let cellId = getIndexlabel()
        print("speech commit: writing \"\(value)\" to \(cellId) -- isExcel=\(isExcel) local_xlsx_file_path.isEmpty=\(local_xlsx_file_path.isEmpty)")
        let previousRightBool = right_bool
        let previousDownBool = down_bool
        let fillsDown = speechFillsDown
        right_bool = advance && !fillsDown
        down_bool = advance && fillsDown
        virtual_input(source: value, cellId: cellId)
        right_bool = previousRightBool
        down_bool = previousDownBool

        speechRowFillHistory.append((indexPath: committedIndexPath, value: value))

        saveuserF()
        saveuserD()
        if !isExcel{
            saveAsLocalJson(filename: "csv_sheet1")
        }

        let appd = UIApplication.shared.delegate as! AppDelegate
        applyCellEditAndRefresh(idx: appd.wsSheetIndex) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if self.myCollectionView.collectionViewLayout is CustomCollectionViewLayout {
                    // see the matching comment in shouldChangeTextIn: reloadData already
                    // happened via patchJsonCacheAndRefresh, and animated:false avoids the
                    // per-frame prepare() cost of an animated re-center on large grids.
                    self.myCollectionView.selectItem(at: self.currentindex,
                                                     animated: false,
                                                     scrollPosition: [.centeredVertically, .centeredHorizontally])
                    self.collectionView(self.myCollectionView, didSelectItemAt: self.currentindex)
                }
                self.enforceSpeechViewVisibilityIfActive()
                completion?()
            }
        }
    }

    @objc func barcodeAction(){
        #if !targetEnvironment(macCatalyst)
            let targetViewController = self.storyboard!.instantiateViewController(withIdentifier: "BarcodeView")

            targetViewController.modalPresentationStyle = .overCurrentContext
            targetViewController.view.backgroundColor = UIColor.clear

            self.present(targetViewController, animated: true, completion: nil)
        #endif

    }
    
    func isNumeric(_ str: String) -> Bool {
        // Check if the string is empty
        guard !str.isEmpty else {
            return false
        }
        
        // Define a character set containing decimal digits and the decimal point
        var decimalDigits = CharacterSet.decimalDigits
        decimalDigits.insert(".")
        
        // Check if the string contains only characters from the decimalDigits set
        return str.rangeOfCharacter(from: decimalDigits.inverted) == nil
    }

}

extension FileManager {
    
    open func secureCopyItem(at srcURL: URL, to dstURL: URL) -> Bool {
        do {
            if FileManager.default.fileExists(atPath: dstURL.path) {
                try FileManager.default.removeItem(at: dstURL)
            }
            try FileManager.default.copyItem(at: srcURL, to: dstURL)
        } catch (let error) {
            print("Cannot copy item at \(srcURL) to \(dstURL): \(error)")
            return false
        }
        return true
    }
    
}

extension UIApplication {
    
    func getKeyWindow() -> UIWindow? {
        if #available(iOS 13, *) {
            return windows.first { $0.isKeyWindow }
        } else {
            return keyWindow
        }
    }
    
    func makeSnapshot() -> UIImage? { return getKeyWindow()?.layer.makeSnapshot() }
}


extension CALayer {
    func makeSnapshot() -> UIImage? {
        let scale = UIScreen.main.scale
        UIGraphicsBeginImageContextWithOptions(frame.size, false, scale)
        defer { UIGraphicsEndImageContext() }
        guard let context = UIGraphicsGetCurrentContext() else { return nil }
        render(in: context)
        let screenshot = UIGraphicsGetImageFromCurrentImageContext()
        return screenshot
    }
}

extension UIView {
    func makeSnapshot() -> UIImage? {
        if #available(iOS 10.0, *) {
            let renderer = UIGraphicsImageRenderer(size: frame.size)
            return renderer.image { _ in drawHierarchy(in: bounds, afterScreenUpdates: true) }
        } else {
            return layer.makeSnapshot()
        }
    }
}

extension UIImage {
    convenience init?(snapshotOf view: UIView) {
        guard let image = view.makeSnapshot(), let cgImage = image.cgImage else { return nil }
        self.init(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
    }
}

extension UICollectionView {
    
    func scrollToNextItem() {
        let scrollOffset = CGFloat(floor(self.contentOffset.x + self.bounds.size.width))
        self.scrollToFrame(scrollOffset: scrollOffset)
    }
    
    func scrollToPreviousItem() {
        let scrollOffset = CGFloat(floor(self.contentOffset.x - self.bounds.size.width))
        self.scrollToFrame(scrollOffset: scrollOffset)
    }
    
    func scrollToFrame(scrollOffset : CGFloat) {
        guard scrollOffset <= self.contentSize.width - self.bounds.size.width else { return }
        guard scrollOffset >= 0 else { return }
        self.setContentOffset(CGPoint(x: scrollOffset, y: self.contentOffset.y), animated: true)
    }
    
}




@IBDesignable class UIMarginLabel: UILabel {

    @IBInspectable var topInset:       CGFloat = 0
    @IBInspectable var rightInset:     CGFloat = 0
    @IBInspectable var bottomInset:    CGFloat = 0
    @IBInspectable var leftInset:      CGFloat = 0

    // UILabel has no vertical-alignment API of its own -- its default drawText(in:)
    // already centers text within whatever rect it's given, which is why .center
    // below is a no-op. .top/.bottom work by shrinking the rect passed to super down
    // to the text's own natural height and pinning it to that edge, since a rect
    // exactly as tall as the text leaves super nothing to center within.
    enum VerticalAlignment {
        case top, center, bottom
    }
    var verticalAlignment: VerticalAlignment = .bottom

    override func drawText(in rect: CGRect) {
        let insets: UIEdgeInsets = UIEdgeInsets(top: self.topInset, left: self.leftInset, bottom: self.bottomInset, right: self.rightInset)
        self.setNeedsLayout()
        let insetRect = UIEdgeInsetsInsetRect(rect, insets)

        switch verticalAlignment {
        case .center:
            return super.drawText(in: insetRect)
        case .top, .bottom:
            let naturalHeight = self.sizeThatFits(CGSize(width: insetRect.width, height: .greatestFiniteMagnitude)).height
            let textHeight = min(naturalHeight, insetRect.height)
            var alignedRect = insetRect
            alignedRect.size.height = textHeight
            if verticalAlignment == .bottom {
                alignedRect.origin.y = insetRect.maxY - textHeight
            }
            return super.drawText(in: alignedRect)
        }
    }
}
extension Collection {
    func distance(to index: Index) -> Int { distance(from: startIndex, to: index) }
}
extension UIView {
    func setBorder(width: CGFloat, color: UIColor, sides: UIRectEdge) {
        layer.borderWidth = width
        layer.borderColor = color.cgColor
        
        // Clear existing borders
        layer.maskedCorners = []
        
        // Apply borders to specified sides
        if sides.contains(.top) {
            layer.maskedCorners.insert(.layerMinXMinYCorner)
            layer.maskedCorners.insert(.layerMaxXMinYCorner)
        }
        if sides.contains(.bottom) {
            layer.maskedCorners.insert(.layerMinXMaxYCorner)
            layer.maskedCorners.insert(.layerMaxXMaxYCorner)
        }
        if sides.contains(.left) {
            layer.maskedCorners.insert(.layerMinXMinYCorner)
            layer.maskedCorners.insert(.layerMinXMaxYCorner)
        }
        if sides.contains(.right) {
            layer.maskedCorners.insert(.layerMaxXMinYCorner)
            layer.maskedCorners.insert(.layerMaxXMaxYCorner)
        }
    }
}
struct ExcelCell {
    let excelRef: String // "A1", "B10" など
    let content: String
    // Empty string means "no style tracked for this cell" -- callers that
    // don't pass styleIds into testRangeOperationsBox leave every cell at
    // this default, same as before this field existed.
    let styleId: String
    // Empty string means "no preserved formula fragment for this cell" --
    // falls back to deriving formula/value from content, same as before
    // this field existed.
    let formulaXml: String

    // ソート用の行番号を取得
    var rowNumber: Int {
        return Int(excelRef.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()) ?? 0
    }
    
    // ソート用の列名を取得
    var columnName: String {
        return excelRef.components(separatedBy: CharacterSet.decimalDigits).joined()
    }
}
