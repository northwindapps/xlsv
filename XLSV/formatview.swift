//
//  formatview.swift
//  TableGeneratorAdfree
//
//  Created by 矢野悠人 on 2017/01/11.
//  Copyright © 2017年 yumiya. All rights reserved.
//

import UIKit

class formatview: UIView {
    var lastLocation = CGPoint(x: 0, y: 0)
    
    @IBOutlet weak var fontsegment: UISegmentedControl!
    @IBOutlet weak var formatBackButton: UIButton!
    @IBOutlet weak var color1: UIButton!
    @IBOutlet weak var color2: UIButton!
    
    @IBOutlet weak var color5: UIButton!
    @IBOutlet weak var color6: UIButton!
    @IBOutlet weak var color7: UIButton!
    @IBOutlet weak var color8: UIButton!
    @IBOutlet weak var color9: UIButton!
    @IBOutlet weak var color10: UIButton!
    @IBOutlet weak var color11: UIButton!
    @IBOutlet weak var color12: UIButton!
    @IBOutlet weak var color13: UIButton!
    @IBOutlet weak var color14: UIButton!
    @IBOutlet weak var color15: UIButton!
    @IBOutlet weak var sizeslider: UISlider!
    @IBOutlet weak var sizelabel: UILabel!
    
    @IBOutlet weak var fonttypeselector: UIPickerView!
    let fontPickerSource = FontFamilyPickerSource()
    
    @IBOutlet weak var normalBoldItalicselector: UISegmentedControl!
    
    /*
     // Only override drawRect: if you perform custom drawing.
     // An empty implementation adversely affects performance during animation.
     override func drawRect(rect: CGRect) {
     // Drawing code
     }
     */
    @IBOutlet weak var fontSeg: UISegmentedControl!
    
    var view:UIView!
    
    override init(frame: CGRect)
    {
        super.init(frame: frame)
        
        // Initialization code
        let panRecognizer = UIPanGestureRecognizer(target:self, action:#selector(detectPan))
        self.gestureRecognizers = [panRecognizer]
        setup()
    }
    
    required init(coder aDecoder:NSCoder)
    {
        super.init(coder:aDecoder)!
        
       
        
        setup()
    }
    
    func setup()
    {
        view = loadviewfromNib()
        view.frame = bounds
        //http://stackoverflow.com/questions/30867325/binary-operator-cannot-be-applied-to-two-UIView.AutoresizingMask-operands
        view.autoresizingMask = [UIView.AutoresizingMask.flexibleWidth, UIView.AutoresizingMask.flexibleHeight]
        
        
        addSubview(view)
        
    }
    
    @objc func detectPan(_ recognizer:UIPanGestureRecognizer) {
         let translation  = recognizer.translation(in: self.superview)
         self.center = CGPoint(x: lastLocation.x + translation.x, y: lastLocation.y + translation.y)
     }
     
     override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
         // Promote the touched view
         self.superview?.bringSubview(toFront: self)
         
         // Remember original location
         lastLocation = self.center
     }
    
    //http://stackoverflow.com/questions/34658838/instantiate-view-from-nib-throws-error
    func loadviewfromNib() ->UIView
    {
        let bundle = Bundle(for: type(of: self))
        let nib = UINib(nibName: "formatviewboard",bundle: bundle)
        let view = nib.instantiate(withOwner: self, options: nil)[0] as! UIView
        
        return view
    }
    
    
}

// Font families offered by the format panel's picker, and the mapping from an
// xlsx <font><name val> to an iOS family for the in-grid preview. xlsx names
// are plain strings Excel/Numbers render as-is, so file fidelity is never the
// issue -- only the preview is: Excel's own defaults (Calibri, Aptos, MS Gothic,
// Meiryo...) don't ship on iOS, so they fall back to the system font or the
// closest bundled Japanese face.
enum CellFontCatalog {
    struct Entry {
        let label: String
        let xlsxName: String?   // nil = the workbook's default font (fonts[0])
    }

    static let entries: [Entry] = [
        Entry(label: "Default", xlsxName: nil),
        Entry(label: "Arial", xlsxName: "Arial"),
        Entry(label: "Helvetica", xlsxName: "Helvetica"),
        Entry(label: "Verdana", xlsxName: "Verdana"),
        Entry(label: "Trebuchet MS", xlsxName: "Trebuchet MS"),
        Entry(label: "Georgia", xlsxName: "Georgia"),
        Entry(label: "Times New Roman", xlsxName: "Times New Roman"),
        Entry(label: "Courier New", xlsxName: "Courier New"),
        Entry(label: "MS Gothic (ゴシック)", xlsxName: "MS Gothic"),
        Entry(label: "MS Mincho (明朝)", xlsxName: "MS Mincho"),
        Entry(label: "Meiryo (メイリオ)", xlsxName: "Meiryo"),
    ]

    private static let gothic = "Hiragino Sans"
    private static let mincho = "Hiragino Mincho ProN"
    private static let aliases: [String: String] = [
        "ms gothic": gothic, "ms pgothic": gothic, "ｍｓ ゴシック": gothic, "ｍｓ ｐゴシック": gothic,
        "meiryo": gothic, "meiryo ui": gothic, "メイリオ": gothic,
        "yu gothic": gothic, "yugothic": gothic, "游ゴシック": gothic,
        "ms mincho": mincho, "ms pmincho": mincho, "ｍｓ 明朝": mincho, "ｍｓ ｐ明朝": mincho,
        "yu mincho": mincho, "yumincho": mincho, "游明朝": mincho,
    ]

    // Resolved per name once -- cellFont() runs for every visible cell.
    private static var familyCache: [String: String?] = [:]

    /// The iOS family to preview `xlsxName` with, or nil for the system font.
    static func iosFamily(forXlsxName xlsxName: String) -> String? {
        guard !xlsxName.isEmpty else { return nil }
        if let cached = familyCache[xlsxName] { return cached }
        let candidate = aliases[xlsxName.lowercased()] ?? xlsxName
        let resolved: String? = UIFont.fontNames(forFamilyName: candidate).isEmpty ? nil : candidate
        familyCache[xlsxName] = resolved
        return resolved
    }

    /// Picker row for a cell's current xlsx font name ("" / default font -> row 0).
    static func row(forXlsxName name: String) -> Int {
        guard !name.isEmpty else { return 0 }
        return entries.firstIndex(where: { $0.xlsxName?.caseInsensitiveCompare(name) == .orderedSame }) ?? 0
    }
}

// dataSource/delegate for formatview.fonttypeselector. UIPickerView holds both
// weakly, so formatview keeps this alive.
final class FontFamilyPickerSource: NSObject, UIPickerViewDataSource, UIPickerViewDelegate {
    var onSelect: ((Int) -> Void)?   // row in CellFontCatalog.entries

    func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }

    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        CellFontCatalog.entries.count
    }

    func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat { 28 }

    func pickerView(_ pickerView: UIPickerView, viewForRow row: Int, forComponent component: Int, reusing view: UIView?) -> UIView {
        let label = (view as? UILabel) ?? UILabel()
        let entry = CellFontCatalog.entries[row]
        label.text = entry.xlsxName == nil ? PanelStrings.defaultFont : entry.label
        label.textAlignment = .center
        if let name = entry.xlsxName, let family = CellFontCatalog.iosFamily(forXlsxName: name) {
            label.font = UIFont(descriptor: UIFontDescriptor(fontAttributes: [.family: family]), size: 16)
        } else {
            label.font = .systemFont(ofSize: 16)
        }
        return label
    }

    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        onSelect?(row)
    }
}

// Strings for the programmatic format/cell-size controls. The project has no
// Localizable.strings -- like the rest of the code, this picks by the preferred
// language's prefix, covering every .lproj the app ships, English otherwise.
enum PanelStrings {
    private static func pick(_ table: [String: String], en: String) -> String {
        let lang = NSLocale.preferredLanguages.first ?? "en"
        // zh-Hant must be checked before the bare "zh" fallback (Simplified).
        if lang.hasPrefix("zh-Hant"), let s = table["zh-Hant"] { return s }
        for (prefix, s) in table where prefix != "zh-Hant" && lang.hasPrefix(prefix) { return s }
        return en
    }

    static var cellSize: String {
        pick(["ja": "セルの大きさ", "zh": "单元格大小", "zh-Hant": "儲存格大小",
              "fr": "Taille des cellules", "de": "Zellengröße", "es": "Tamaño de celda",
              "it": "Dimensione celle", "ru": "Размер ячеек", "sv": "Cellstorlek",
              "da": "Cellestørrelse", "ar": "حجم الخلية"], en: "Cell size")
    }

    static var cellFormat: String {
        pick(["ja": "セルの書式", "zh": "单元格格式", "zh-Hant": "儲存格格式",
              "fr": "Format de cellule", "de": "Zellenformat", "es": "Formato de celda",
              "it": "Formato cella", "ru": "Формат ячейки", "sv": "Cellformat",
              "da": "Celleformat", "ar": "تنسيق الخلية"], en: "Cell format")
    }

    static var undo: String {
        pick(["ja": "取り消す", "zh": "撤销", "zh-Hant": "還原",
              "fr": "Annuler", "de": "Widerrufen", "es": "Deshacer",
              "it": "Annulla", "ru": "Отменить", "sv": "Ångra",
              "da": "Fortryd", "ar": "تراجع"], en: "Undo")
    }

    static var redo: String {
        pick(["ja": "やり直す", "zh": "重做", "zh-Hant": "重做",
              "fr": "Rétablir", "de": "Wiederholen", "es": "Rehacer",
              "it": "Ripeti", "ru": "Повторить", "sv": "Gör om",
              "da": "Annuller fortryd", "ar": "إعادة"], en: "Redo")
    }

    static var defaultFont: String {
        pick(["ja": "既定", "zh": "默认", "zh-Hant": "預設",
              "fr": "Par défaut", "de": "Standard", "es": "Predeterminada",
              "it": "Predefinito", "ru": "По умолчанию", "sv": "Standard",
              "da": "Standard", "ar": "افتراضي"], en: "Default")
    }
}
