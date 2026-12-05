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

    /// Font size as the panel shows it: "11", "10.5" -- the cell's real size,
    /// not truncated (xlsx sizes can be fractional, e.g. 10.5 in Japanese forms).
    static func sizeText(_ size: Double) -> String {
        if size == size.rounded() { return String(Int(size)) }
        return String(format: "%g", size)
    }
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

        installFontToggles()
    }

    // Bold / Italic / Underline / Strikethrough as independent toggles (the old
    // Normal|Bold|Italic segmented control couldn't combine styles). The xib's
    // segmented control stays only as the layout slot: hidden, the toggles take
    // its frame.
    let boldButton = UIButton(type: .custom)
    let italicButton = UIButton(type: .custom)
    let underlineButton = UIButton(type: .custom)
    let strikeButton = UIButton(type: .custom)

    private func installFontToggles() {
        guard let slot = normalBoldItalicselector, let host = slot.superview else { return }
        slot.isHidden = true
        let stack = UIStackView(arrangedSubviews: [boldButton, italicButton, underlineButton, strikeButton])
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 8
        stack.frame = slot.frame
        stack.autoresizingMask = slot.autoresizingMask
        host.addSubview(stack)

        let specs: [(UIButton, String, UIFont, [NSAttributedStringKey: Any], String)] = [
            (boldButton, "B", .boldSystemFont(ofSize: 18), [:], PanelStrings.bold),
            (italicButton, "I", .italicSystemFont(ofSize: 18), [:], PanelStrings.italic),
            (underlineButton, "U", .systemFont(ofSize: 18), [.underlineStyle: NSUnderlineStyle.styleSingle.rawValue], PanelStrings.underline),
            (strikeButton, "S", .systemFont(ofSize: 18), [.strikethroughStyle: NSUnderlineStyle.styleSingle.rawValue], PanelStrings.strikethrough),
        ]
        for (button, title, font, decoration, label) in specs {
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = font
            button.accessibilityLabel = label
            button.layer.cornerRadius = 6
            button.layer.borderWidth = 1
            button.layer.borderColor = UIColor.systemBlue.cgColor
            if !decoration.isEmpty {
                for (state, color) in [(UIControlState.normal, UIColor.systemBlue), (UIControlState.selected, UIColor.white)] {
                    var attrs = decoration
                    attrs[.font] = font
                    attrs[.foregroundColor] = color
                    button.setAttributedTitle(NSAttributedString(string: title, attributes: attrs), for: state)
                }
            }
        }
        setFontToggles(bold: false, italic: false, underline: false, strike: false)
    }

    /// Shows the toggles' on/off state (filled blue = on).
    func setFontToggles(bold: Bool, italic: Bool, underline: Bool, strike: Bool) {
        for (button, on) in [(boldButton, bold), (italicButton, italic),
                             (underlineButton, underline), (strikeButton, strike)] {
            button.isSelected = on
            button.backgroundColor = on ? .systemBlue : .clear
            button.setTitleColor(.systemBlue, for: .normal)
            button.setTitleColor(.white, for: .selected)
            button.accessibilityTraits = on ? (UIAccessibilityTraitButton | UIAccessibilityTraitSelected) : UIAccessibilityTraitButton
        }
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
    var onSelect: ((CellFontCatalog.Entry) -> Void)?

    /// The cursor cell's font when it isn't one of CellFontCatalog.entries
    /// (e.g. "Comic Sans MS" from the file): shown as an extra first row so the
    /// panel names the real font instead of claiming "Default".
    private(set) var fileFontName: String?

    private var rows: [CellFontCatalog.Entry] {
        guard let name = fileFontName else { return CellFontCatalog.entries }
        return [CellFontCatalog.Entry(label: name, xlsxName: name)] + CellFontCatalog.entries
    }

    /// Point the picker at the cell's xlsx font name. `workbookDefault` is
    /// fonts[0]; that name (or "") selects "Default".
    func show(fontName name: String, workbookDefault: String, in picker: UIPickerView) {
        let isDefault = name.isEmpty || name.caseInsensitiveCompare(workbookDefault) == .orderedSame
        let listed = CellFontCatalog.entries.contains { $0.xlsxName?.caseInsensitiveCompare(name) == .orderedSame }
        fileFontName = (isDefault || listed) ? nil : name
        picker.reloadAllComponents()
        let row: Int
        if isDefault { row = fileFontName == nil ? 0 : 1 }
        else if fileFontName != nil { row = 0 }
        else { row = CellFontCatalog.row(forXlsxName: name) }
        picker.selectRow(row, inComponent: 0, animated: false)
    }

    func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }

    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        rows.count
    }

    func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat { 28 }

    func pickerView(_ pickerView: UIPickerView, viewForRow row: Int, forComponent component: Int, reusing view: UIView?) -> UIView {
        let label = (view as? UILabel) ?? UILabel()
        let entry = rows[row]
        label.text = entry.xlsxName == nil ? PanelStrings.defaultFont : entry.label
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        if let name = entry.xlsxName, let family = CellFontCatalog.iosFamily(forXlsxName: name) {
            label.font = UIFont(descriptor: UIFontDescriptor(fontAttributes: [.family: family]), size: 16)
        } else {
            label.font = .systemFont(ofSize: 16)
        }
        return label
    }

    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        let all = rows
        guard row < all.count else { return }
        onSelect?(all[row])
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

    static var backupExistsTitle: String {
        pick(["ja": "同じ名前のバックアップがあります", "zh": "已存在同名备份", "zh-Hant": "已有同名備份",
              "fr": "Une sauvegarde porte déjà ce nom", "de": "Sicherung existiert bereits", "es": "Ya existe una copia con ese nombre",
              "it": "Esiste già un backup con questo nome", "ru": "Копия с таким именем уже есть", "sv": "Säkerhetskopian finns redan",
              "da": "Sikkerhedskopien findes allerede", "ar": "توجد نسخة احتياطية بهذا الاسم"], en: "Backup already exists")
    }

    static func backupExistsMessage(_ name: String) -> String {
        pick(["ja": "「\(name)」を置き換えますか？", "zh": "要替换“\(name)”吗？", "zh-Hant": "要取代「\(name)」嗎？",
              "fr": "Remplacer « \(name) » ?", "de": "„\(name)“ ersetzen?", "es": "¿Reemplazar «\(name)»?",
              "it": "Sostituire «\(name)»?", "ru": "Заменить «\(name)»?", "sv": "Ersätta ”\(name)”?",
              "da": "Erstat “\(name)”?", "ar": "استبدال «\(name)»؟"], en: "Replace \u{201C}\(name)\u{201D}?")
    }

    static var replace: String {
        pick(["ja": "置き換える", "zh": "替换", "zh-Hant": "取代",
              "fr": "Remplacer", "de": "Ersetzen", "es": "Reemplazar",
              "it": "Sostituisci", "ru": "Заменить", "sv": "Ersätt",
              "da": "Erstat", "ar": "استبدال"], en: "Replace")
    }

    static var language: String {
        pick(["ja": "言語", "zh": "语言", "zh-Hant": "語言",
              "fr": "Langue", "de": "Sprache", "es": "Idioma",
              "it": "Lingua", "ru": "Язык", "sv": "Språk",
              "da": "Sprog", "ar": "اللغة"], en: "Language")
    }

    static var systemDefault: String {
        pick(["ja": "端末の設定", "zh": "跟随系统", "zh-Hant": "跟隨系統",
              "fr": "Langue de l'appareil", "de": "Gerätesprache", "es": "Idioma del dispositivo",
              "it": "Lingua del dispositivo", "ru": "Как на устройстве", "sv": "Enhetens språk",
              "da": "Enhedens sprog", "ar": "لغة الجهاز"], en: "Device language")
    }

    static var languageRestart: String {
        pick(["ja": "XLSVを閉じて再度開くと、新しい言語が適用されます。",
              "zh": "关闭并重新打开 XLSV 后即可使用新语言。",
              "zh-Hant": "關閉並重新開啟 XLSV 後即可使用新語言。",
              "fr": "Fermez puis rouvrez XLSV pour appliquer la nouvelle langue.",
              "de": "Schließen Sie XLSV und öffnen Sie es erneut, um die neue Sprache zu verwenden.",
              "es": "Cierra y vuelve a abrir XLSV para aplicar el nuevo idioma.",
              "it": "Chiudi e riapri XLSV per applicare la nuova lingua.",
              "ru": "Закройте и снова откройте XLSV, чтобы применить новый язык.",
              "sv": "Stäng och öppna XLSV igen för att använda det nya språket.",
              "da": "Luk og åbn XLSV igen for at bruge det nye sprog.",
              "ar": "أغلق XLSV ثم أعد فتحه لتطبيق اللغة الجديدة."],
             en: "Close and reopen XLSV to use the new language.")
    }

    static var saveBlockedTitle: String {
        pick(["ja": "保存できませんでした", "zh": "无法保存", "zh-Hant": "無法儲存",
              "fr": "Enregistrement impossible", "de": "Speichern nicht möglich", "es": "No se pudo guardar",
              "it": "Impossibile salvare", "ru": "Не удалось сохранить", "sv": "Kunde inte spara",
              "da": "Kunne ikke gemme", "ar": "تعذّر الحفظ"], en: "Couldn't save")
    }

    static var saveBlockedMessage: String {
        pick(["ja": "この変更を保存するとファイルが壊れる可能性があるため、保存を中止しました。元のファイルはそのままです。",
              "zh": "保存此更改可能会损坏文件，因此已停止保存。原文件保持不变。",
              "zh-Hant": "儲存此變更可能會損壞檔案，因此已停止儲存。原始檔案保持不變。",
              "fr": "Cette modification risquait d'endommager le fichier ; l'enregistrement a été annulé. Le fichier d'origine est intact.",
              "de": "Diese Änderung hätte die Datei beschädigen können, daher wurde nicht gespeichert. Die Originaldatei ist unverändert.",
              "es": "Este cambio podría dañar el archivo, así que no se guardó. El archivo original no se ha modificado.",
              "it": "Questa modifica avrebbe potuto danneggiare il file, quindi non è stata salvata. Il file originale è invariato.",
              "ru": "Это изменение могло повредить файл, поэтому сохранение отменено. Исходный файл не изменён.",
              "sv": "Ändringen kunde ha skadat filen, så den sparades inte. Originalfilen är oförändrad.",
              "da": "Ændringen kunne have beskadiget filen, så den blev ikke gemt. Den originale fil er uændret.",
              "ar": "قد يؤدي هذا التغيير إلى تلف الملف، لذلك لم يتم الحفظ. الملف الأصلي لم يتغير."],
             en: "This change would have damaged the file, so it wasn't saved. Your original file is unchanged.")
    }

    static var find: String {
        pick(["ja": "検索", "zh": "查找", "zh-Hant": "尋找",
              "fr": "Rechercher", "de": "Suchen", "es": "Buscar",
              "it": "Trova", "ru": "Найти", "sv": "Sök",
              "da": "Søg", "ar": "بحث"], en: "Find")
    }

    static var findNext: String {
        pick(["ja": "次を検索", "zh": "查找下一个", "zh-Hant": "找下一個",
              "fr": "Suivant", "de": "Weitersuchen", "es": "Buscar siguiente",
              "it": "Trova successivo", "ru": "Найти далее", "sv": "Sök nästa",
              "da": "Søg næste", "ar": "البحث عن التالي"], en: "Find next")
    }

    static var findPrevious: String {
        pick(["ja": "前を検索", "zh": "查找上一个", "zh-Hant": "找上一個",
              "fr": "Précédent", "de": "Rückwärts suchen", "es": "Buscar anterior",
              "it": "Trova precedente", "ru": "Найти назад", "sv": "Sök föregående",
              "da": "Søg forrige", "ar": "البحث عن السابق"], en: "Find previous")
    }

    static var close: String {
        pick(["ja": "閉じる", "zh": "关闭", "zh-Hant": "關閉",
              "fr": "Fermer", "de": "Schließen", "es": "Cerrar",
              "it": "Chiudi", "ru": "Закрыть", "sv": "Stäng",
              "da": "Luk", "ar": "إغلاق"], en: "Close")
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

    // Format panel font-style toggles (accessibility labels).

    static var bold: String {
        pick(["ja": "太字", "zh": "粗体", "zh-Hant": "粗體",
              "fr": "Gras", "de": "Fett", "es": "Negrita",
              "it": "Grassetto", "ru": "Жирный", "sv": "Fet",
              "da": "Fed", "ar": "غامق"], en: "Bold")
    }

    static var italic: String {
        pick(["ja": "斜体", "zh": "斜体", "zh-Hant": "斜體",
              "fr": "Italique", "de": "Kursiv", "es": "Cursiva",
              "it": "Corsivo", "ru": "Курсив", "sv": "Kursiv",
              "da": "Kursiv", "ar": "مائل"], en: "Italic")
    }

    static var underline: String {
        pick(["ja": "下線", "zh": "下划线", "zh-Hant": "底線",
              "fr": "Souligné", "de": "Unterstrichen", "es": "Subrayado",
              "it": "Sottolineato", "ru": "Подчёркнутый", "sv": "Understruken",
              "da": "Understreget", "ar": "تسطير"], en: "Underline")
    }

    static var strikethrough: String {
        pick(["ja": "取り消し線", "zh": "删除线", "zh-Hant": "刪除線",
              "fr": "Barré", "de": "Durchgestrichen", "es": "Tachado",
              "it": "Barrato", "ru": "Зачёркнутый", "sv": "Genomstruken",
              "da": "Gennemstreget", "ar": "يتوسطه خط"], en: "Strikethrough")
    }

    // Cell-size patch panel's slider labels ("Width: 120").
    static var width: String {
        pick(["ja": "幅", "zh": "宽度", "zh-Hant": "寬度",
              "fr": "Largeur", "de": "Breite", "es": "Ancho",
              "it": "Larghezza", "ru": "Ширина", "sv": "Bredd",
              "da": "Bredde", "ar": "العرض"], en: "Width")
    }

    static var height: String {
        pick(["ja": "高さ", "zh": "高度", "zh-Hant": "高度",
              "fr": "Hauteur", "de": "Höhe", "es": "Alto",
              "it": "Altezza", "ru": "Высота", "sv": "Höjd",
              "da": "Højde", "ar": "الارتفاع"], en: "Height")
    }

    // Range panel's Copy / Paste buttons and paste confirmation.
    static var copy: String {
        pick(["ja": "コピー", "zh": "复制", "zh-Hant": "複製",
              "fr": "Copier", "de": "Kopieren", "es": "Copiar",
              "it": "Copia", "ru": "Копировать", "sv": "Kopiera",
              "da": "Kopiér", "ar": "نسخ"], en: "Copy")
    }

    static var paste: String {
        pick(["ja": "貼り付け", "zh": "粘贴", "zh-Hant": "貼上",
              "fr": "Coller", "de": "Einfügen", "es": "Pegar",
              "it": "Incolla", "ru": "Вставить", "sv": "Klistra in",
              "da": "Indsæt", "ar": "لصق"], en: "Paste")
    }

    static func copied(_ count: Int) -> String {
        pick(["ja": "コピー済み (\(count))", "zh": "已复制 (\(count))", "zh-Hant": "已複製 (\(count))",
              "fr": "Copié (\(count))", "de": "Kopiert (\(count))", "es": "Copiado (\(count))",
              "it": "Copiato (\(count))", "ru": "Скопировано (\(count))", "sv": "Kopierat (\(count))",
              "da": "Kopieret (\(count))", "ar": "تم النسخ (\(count))"], en: "Copied (\(count))")
    }

    static var sheetAddFailed: String {
        pick(["ja": "シートを追加できませんでした。ファイルは変更されていません。",
              "zh": "无法添加工作表。文件未更改。", "zh-Hant": "無法新增工作表。檔案未變更。",
              "fr": "Impossible d'ajouter la feuille. Le fichier n'a pas été modifié.",
              "de": "Blatt konnte nicht hinzugefügt werden. Die Datei wurde nicht geändert.",
              "es": "No se pudo añadir la hoja. El archivo no se modificó.",
              "it": "Impossibile aggiungere il foglio. Il file non è stato modificato.",
              "ru": "Не удалось добавить лист. Файл не изменён.",
              "sv": "Det gick inte att lägga till bladet. Filen har inte ändrats.",
              "da": "Arket kunne ikke tilføjes. Filen er ikke ændret.",
              "ar": "تعذّرت إضافة الورقة. لم يتم تغيير الملف."],
             en: "Couldn't add the sheet. The file was not changed.")
    }

    static var pasteFailed: String {
        pick(["ja": "貼り付けできませんでした。シートは変更されていません。",
              "zh": "无法粘贴。工作表未更改。", "zh-Hant": "無法貼上。工作表未變更。",
              "fr": "Impossible de coller. La feuille n'a pas été modifiée.",
              "de": "Einfügen fehlgeschlagen. Das Blatt wurde nicht geändert.",
              "es": "No se pudo pegar. La hoja no se modificó.",
              "it": "Impossibile incollare. Il foglio non è stato modificato.",
              "ru": "Не удалось вставить. Лист не изменён.",
              "sv": "Det gick inte att klistra in. Bladet har inte ändrats.",
              "da": "Kunne ikke indsætte. Arket er ikke ændret.",
              "ar": "تعذّر اللصق. لم يتم تغيير الورقة."],
             en: "Couldn't paste. The sheet was not changed.")
    }

    static var pasteCopiedValues: String {
        pick(["ja": "コピーした値を貼り付け", "zh": "粘贴已复制的值", "zh-Hant": "貼上已複製的值",
              "fr": "Coller les valeurs copiées", "de": "Kopierte Werte einfügen", "es": "Pegar valores copiados",
              "it": "Incolla valori copiati", "ru": "Вставить скопированные значения", "sv": "Klistra in kopierade värden",
              "da": "Indsæt kopierede værdier", "ar": "لصق القيم المنسوخة"], en: "Paste Copied Values")
    }

    static var pasteValuesOnly: String {
        pick(["ja": "値のみ", "zh": "仅值", "zh-Hant": "僅值",
              "fr": "Valeurs uniquement", "de": "Nur Werte", "es": "Solo valores",
              "it": "Solo valori", "ru": "Только значения", "sv": "Endast värden",
              "da": "Kun værdier", "ar": "القيم فقط"], en: "Values only")
    }

    static var pasteFormattingOnly: String {
        pick(["ja": "書式のみ", "zh": "仅格式", "zh-Hant": "僅格式",
              "fr": "Mise en forme uniquement", "de": "Nur Formatierung", "es": "Solo formato",
              "it": "Solo formattazione", "ru": "Только формат", "sv": "Endast formatering",
              "da": "Kun formatering", "ar": "التنسيق فقط"], en: "Formatting only")
    }

    static func pasteConfirm(count: Int, cell: String) -> String {
        pick(["ja": "コピーした\(count)個のセルをセル\(cell)から貼り付けますか？",
              "zh": "从单元格\(cell)开始粘贴\(count)个已复制的单元格？",
              "zh-Hant": "從儲存格\(cell)開始貼上\(count)個已複製的儲存格？",
              "fr": "Coller \(count) cellule(s) copiée(s) à partir de la cellule \(cell) ?",
              "de": "\(count) kopierte Zelle(n) ab Zelle \(cell) einfügen?",
              "es": "¿Pegar \(count) celda(s) copiada(s) a partir de la celda \(cell)?",
              "it": "Incollare \(count) celle copiate a partire dalla cella \(cell)?",
              "ru": "Вставить скопированные ячейки (\(count)), начиная с ячейки \(cell)?",
              "sv": "Klistra in \(count) kopierade cell(er) från cell \(cell)?",
              "da": "Indsæt \(count) kopierede celle(r) fra celle \(cell)?",
              "ar": "لصق \(count) خلية منسوخة بدءًا من الخلية \(cell)؟"],
             en: "Paste \(count) copied cell(s) starting from cell \(cell)?")
    }

    static var yes: String {
        pick(["ja": "はい", "zh": "是", "zh-Hant": "是",
              "fr": "Oui", "de": "Ja", "es": "Sí",
              "it": "Sì", "ru": "Да", "sv": "Ja",
              "da": "Ja", "ar": "نعم"], en: "Yes")
    }

    static var no: String {
        pick(["ja": "いいえ", "zh": "否", "zh-Hant": "否",
              "fr": "Non", "de": "Nein", "es": "No",
              "it": "No", "ru": "Нет", "sv": "Nej",
              "da": "Nej", "ar": "لا"], en: "No")
    }

    static var cancel: String {
        pick(["ja": "キャンセル", "zh": "取消", "zh-Hant": "取消",
              "fr": "Annuler", "de": "Abbrechen", "es": "Cancelar",
              "it": "Annulla", "ru": "Отмена", "sv": "Avbryt",
              "da": "Annuller", "ar": "إلغاء"], en: "Cancel")
    }

    static var save: String {
        pick(["ja": "保存", "zh": "保存", "zh-Hant": "儲存",
              "fr": "Enregistrer", "de": "Sichern", "es": "Guardar",
              "it": "Salva", "ru": "Сохранить", "sv": "Spara",
              "da": "Gem", "ar": "حفظ"], en: "Save")
    }

    static var error: String {
        pick(["ja": "エラー", "zh": "错误", "zh-Hant": "錯誤",
              "fr": "Erreur", "de": "Fehler", "es": "Error",
              "it": "Errore", "ru": "Ошибка", "sv": "Fel",
              "da": "Fejl", "ar": "خطأ"], en: "ERROR")
    }

    static var selectCellFirst: String {
        pick(["ja": "先にセルを選択してください。", "zh": "请先选择一个单元格。", "zh-Hant": "請先選擇一個儲存格。",
              "fr": "Sélectionnez d’abord une cellule.", "de": "Wählen Sie zuerst eine Zelle aus.", "es": "Seleccione primero una celda.",
              "it": "Seleziona prima una cella.", "ru": "Сначала выберите ячейку.", "sv": "Välj en cell först.",
              "da": "Vælg først en celle.", "ar": "حدد خلية أولاً."], en: "Select a cell first.")
    }

    static var alert: String {
        pick(["ja": "確認", "zh": "提示", "zh-Hant": "提示",
              "fr": "Attention", "de": "Hinweis", "es": "Aviso",
              "it": "Avviso", "ru": "Внимание", "sv": "Obs!",
              "da": "Bemærk", "ar": "تنبيه"], en: "Alert")
    }

    // Daily-backup prompt when there are unsaved edits.
    static var unsavedChanges: String {
        pick(["ja": "未保存の変更", "zh": "未保存的更改", "zh-Hant": "未儲存的變更",
              "fr": "Modifications non enregistrées", "de": "Nicht gesicherte Änderungen", "es": "Cambios sin guardar",
              "it": "Modifiche non salvate", "ru": "Несохранённые изменения", "sv": "Osparade ändringar",
              "da": "Ikke-gemte ændringer", "ar": "تغييرات غير محفوظة"], en: "Unsaved Changes")
    }

    static var saveBeforeBackup: String {
        pick(["ja": "未保存の変更があります。今日のバックアップの前に保存しますか？",
              "zh": "您有未保存的更改。要在今天备份之前保存吗？",
              "zh-Hant": "您有未儲存的變更。要在今天備份之前儲存嗎？",
              "fr": "Vous avez des modifications non enregistrées. Les enregistrer avant la sauvegarde du jour ?",
              "de": "Es gibt nicht gesicherte Änderungen. Vor der heutigen Sicherung speichern?",
              "es": "Tiene cambios sin guardar. ¿Guardarlos antes de la copia de seguridad de hoy?",
              "it": "Ci sono modifiche non salvate. Salvarle prima del backup di oggi?",
              "ru": "Есть несохранённые изменения. Сохранить их перед сегодняшней резервной копией?",
              "sv": "Du har osparade ändringar. Spara dem före dagens säkerhetskopia?",
              "da": "Du har ikke-gemte ændringer. Gem dem før dagens sikkerhedskopi?",
              "ar": "لديك تغييرات غير محفوظة. هل تريد حفظها قبل النسخ الاحتياطي اليوم؟"],
             en: "You have unsaved changes. Save them now before today's backup?")
    }

    static var saveNow: String {
        pick(["ja": "今すぐ保存", "zh": "立即保存", "zh-Hant": "立即儲存",
              "fr": "Enregistrer", "de": "Jetzt sichern", "es": "Guardar ahora",
              "it": "Salva ora", "ru": "Сохранить", "sv": "Spara nu",
              "da": "Gem nu", "ar": "احفظ الآن"], en: "Save now")
    }

    static var notNow: String {
        pick(["ja": "後で", "zh": "以后再说", "zh-Hant": "稍後",
              "fr": "Plus tard", "de": "Später", "es": "Ahora no",
              "it": "Non ora", "ru": "Не сейчас", "sv": "Inte nu",
              "da": "Ikke nu", "ar": "ليس الآن"], en: "Not now")
    }

    // Shown when a cell write fails.
    static var somethingWentWrong: String {
        pick(["ja": "問題が発生しました", "zh": "出现问题", "zh-Hant": "發生問題",
              "fr": "Un problème est survenu", "de": "Etwas ist schiefgelaufen", "es": "Algo salió mal",
              "it": "Si è verificato un problema", "ru": "Что-то пошло не так", "sv": "Något gick fel",
              "da": "Noget gik galt", "ar": "حدث خطأ ما"], en: "Something went wrong")
    }

    static var recommendBackups: String {
        pick(["ja": "バックアップからの読み込みをおすすめします。", "zh": "建议从备份中加载。", "zh-Hant": "建議從備份載入。",
              "fr": "Nous vous conseillons de charger une sauvegarde.", "de": "Wir empfehlen, eine Sicherung zu laden.", "es": "Le recomendamos cargar una copia de seguridad.",
              "it": "Consigliamo di caricare un backup.", "ru": "Рекомендуем загрузить резервную копию.", "sv": "Vi rekommenderar att läsa in en säkerhetskopia.",
              "da": "Vi anbefaler at indlæse en sikkerhedskopi.", "ar": "نوصي بالتحميل من النسخ الاحتياطية."], en: "We recommend loading from backups.")
    }

    static var loadFromBackups: String {
        pick(["ja": "バックアップから読み込む", "zh": "从备份加载", "zh-Hant": "從備份載入",
              "fr": "Charger une sauvegarde", "de": "Sicherung laden", "es": "Cargar copia de seguridad",
              "it": "Carica da backup", "ru": "Загрузить из резервной копии", "sv": "Läs in säkerhetskopia",
              "da": "Indlæs sikkerhedskopi", "ar": "التحميل من النسخ الاحتياطية"], en: "Load from Backups")
    }

    // Sheet add / delete / rename.
    static var sheetName: String {
        pick(["ja": "シート名", "zh": "工作表名称", "zh-Hant": "工作表名稱",
              "fr": "Nom de la feuille", "de": "Blattname", "es": "Nombre de la hoja",
              "it": "Nome del foglio", "ru": "Имя листа", "sv": "Bladnamn",
              "da": "Arknavn", "ar": "اسم الورقة"], en: "SHEET NAME")
    }

    static var newSheetName: String {
        pick(["ja": "新しいシート名", "zh": "新工作表名称", "zh-Hant": "新工作表名稱",
              "fr": "Nouveau nom de feuille", "de": "Neuer Blattname", "es": "Nuevo nombre de hoja",
              "it": "Nuovo nome del foglio", "ru": "Новое имя листа", "sv": "Nytt bladnamn",
              "da": "Nyt arknavn", "ar": "اسم الورقة الجديد"], en: "NEW SHEET NAME")
    }

    static var setSheetName: String {
        pick(["ja": "シート名を入力してください。", "zh": "请输入工作表名称。", "zh-Hant": "請輸入工作表名稱。",
              "fr": "Saisissez un nom de feuille.", "de": "Geben Sie einen Blattnamen ein.", "es": "Introduzca un nombre de hoja.",
              "it": "Inserisci un nome per il foglio.", "ru": "Введите имя листа.", "sv": "Ange ett bladnamn.",
              "da": "Angiv et arknavn.", "ar": "أدخل اسم الورقة."], en: "Set a sheet name.")
    }

    static var setNewSheetName: String {
        pick(["ja": "新しいシート名を入力してください。", "zh": "请输入新的工作表名称。", "zh-Hant": "請輸入新的工作表名稱。",
              "fr": "Saisissez un nouveau nom de feuille.", "de": "Geben Sie einen neuen Blattnamen ein.", "es": "Introduzca un nuevo nombre de hoja.",
              "it": "Inserisci un nuovo nome per il foglio.", "ru": "Введите новое имя листа.", "sv": "Ange ett nytt bladnamn.",
              "da": "Angiv et nyt arknavn.", "ar": "أدخل اسمًا جديدًا للورقة."], en: "Set a new sheet name.")
    }

    static var needOneSheet: String {
        pick(["ja": "ブックには少なくとも1つのシートが必要です。", "zh": "工作簿至少需要一个工作表。", "zh-Hant": "活頁簿至少需要一個工作表。",
              "fr": "Le classeur doit contenir au moins une feuille.", "de": "Die Mappe braucht mindestens ein Blatt.", "es": "El libro necesita al menos una hoja.",
              "it": "La cartella deve avere almeno un foglio.", "ru": "В книге должен быть хотя бы один лист.", "sv": "Arbetsboken måste ha minst ett blad.",
              "da": "Projektmappen skal have mindst ét ark.", "ar": "يجب أن يحتوي المصنف على ورقة واحدة على الأقل."], en: "The book needs at least one sheet.")
    }

    static var duplicateSheetName: String {
        pick(["ja": "同じ名前のシートがあります", "zh": "工作表名称重复", "zh-Hant": "工作表名稱重複",
              "fr": "Ce nom de feuille existe déjà", "de": "Blattname bereits vorhanden", "es": "Nombre de hoja duplicado",
              "it": "Nome del foglio duplicato", "ru": "Лист с таким именем уже есть", "sv": "Bladnamnet finns redan",
              "da": "Arknavnet findes allerede", "ar": "اسم الورقة مكرر"], en: "Duplication in sheet names")
    }

    // Export.
    static var exportFile: String {
        pick(["ja": "ファイルを書き出す", "zh": "导出文件", "zh-Hant": "匯出檔案",
              "fr": "Exporter le fichier", "de": "Datei exportieren", "es": "Exportar archivo",
              "it": "Esporta file", "ru": "Экспорт файла", "sv": "Exportera fil",
              "da": "Eksportér fil", "ar": "تصدير الملف"], en: "Export File")
    }

    static var nameXlsxFile: String {
        pick(["ja": "xlsxファイルの名前を入力してください", "zh": "请为xlsx文件命名", "zh-Hant": "請為xlsx檔案命名",
              "fr": "Nommez le fichier xlsx", "de": "Name der xlsx-Datei", "es": "Asigne un nombre al archivo xlsx",
              "it": "Assegna un nome al file xlsx", "ru": "Введите имя файла xlsx", "sv": "Namnge xlsx-filen",
              "da": "Navngiv xlsx-filen", "ar": "سمِّ ملف xlsx"], en: "Name the xlsx file")
    }

    static var exportViaFiles: String {
        pick(["ja": "「ファイル」に書き出す", "zh": "通过“文件”导出", "zh-Hant": "透過「檔案」匯出",
              "fr": "Exporter vers Fichiers", "de": "In „Dateien“ exportieren", "es": "Exportar a Archivos",
              "it": "Esporta in File", "ru": "Экспорт в «Файлы»", "sv": "Exportera till Filer",
              "da": "Eksportér til Filer", "ar": "التصدير عبر الملفات"], en: "Export via Files")
    }

    static var sendViaEmail: String {
        pick(["ja": "メールで送信", "zh": "通过邮件发送", "zh-Hant": "透過郵件傳送",
              "fr": "Envoyer par e-mail", "de": "Per E-Mail senden", "es": "Enviar por correo",
              "it": "Invia per e-mail", "ru": "Отправить по почте", "sv": "Skicka via e-post",
              "da": "Send via e-mail", "ar": "الإرسال عبر البريد"], en: "Send via Email")
    }

    static var exportFailed: String {
        pick(["ja": "書き出しに失敗しました", "zh": "导出失败", "zh-Hant": "匯出失敗",
              "fr": "Échec de l’exportation", "de": "Export fehlgeschlagen", "es": "Error al exportar",
              "it": "Esportazione non riuscita", "ru": "Ошибка экспорта", "sv": "Exporten misslyckades",
              "da": "Eksport mislykkedes", "ar": "فشل التصدير"], en: "Export Failed")
    }

    static var exportFailedMessage: String {
        pick(["ja": "ファイルの準備中に問題が発生しました。", "zh": "准备文件时出现问题。", "zh-Hant": "準備檔案時發生問題。",
              "fr": "Un problème est survenu lors de la préparation du fichier.", "de": "Beim Vorbereiten der Datei ist ein Fehler aufgetreten.", "es": "Algo salió mal al preparar el archivo.",
              "it": "Si è verificato un problema durante la preparazione del file.", "ru": "Не удалось подготовить файл.", "sv": "Något gick fel när filen förbereddes.",
              "da": "Noget gik galt under klargøringen af filen.", "ar": "حدث خطأ أثناء تجهيز الملف."], en: "Something went wrong while preparing the file.")
    }

    static var exportComplete: String {
        pick(["ja": "書き出し完了", "zh": "导出完成", "zh-Hant": "匯出完成",
              "fr": "Exportation terminée", "de": "Export abgeschlossen", "es": "Exportación completada",
              "it": "Esportazione completata", "ru": "Экспорт завершён", "sv": "Exporten är klar",
              "da": "Eksport fuldført", "ar": "اكتمل التصدير"], en: "Export Complete")
    }

    static var fileSaved: String {
        pick(["ja": "ファイルを保存しました。", "zh": "文件已保存。", "zh-Hant": "檔案已儲存。",
              "fr": "Votre fichier a été enregistré.", "de": "Die Datei wurde gesichert.", "es": "El archivo se ha guardado.",
              "it": "Il file è stato salvato.", "ru": "Файл сохранён.", "sv": "Filen har sparats.",
              "da": "Filen er gemt.", "ar": "تم حفظ الملف."], en: "Your file has been saved.")
    }

    static var mailNotAvailable: String {
        pick(["ja": "メールを利用できません", "zh": "邮件不可用", "zh-Hant": "無法使用郵件",
              "fr": "Mail indisponible", "de": "Mail nicht verfügbar", "es": "Correo no disponible",
              "it": "Mail non disponibile", "ru": "Почта недоступна", "sv": "E-post är inte tillgänglig",
              "da": "Mail er ikke tilgængelig", "ar": "البريد غير متاح"], en: "Mail Not Available")
    }

    static var mailNotConfigured: String {
        pick(["ja": "このデバイスはメール送信の設定がされていません。", "zh": "此设备未设置邮件发送。", "zh-Hant": "此裝置未設定郵件傳送。",
              "fr": "Cet appareil n’est pas configuré pour envoyer des e-mails.", "de": "Auf diesem Gerät ist kein E-Mail-Versand eingerichtet.", "es": "Este dispositivo no está configurado para enviar correo.",
              "it": "Questo dispositivo non è configurato per inviare e-mail.", "ru": "На этом устройстве не настроена отправка почты.", "sv": "Den här enheten är inte inställd för att skicka e-post.",
              "da": "Denne enhed er ikke sat op til at sende mail.", "ar": "هذا الجهاز غير مهيأ لإرسال البريد."], en: "This device isn't configured to send mail.")
    }

    // Save backup.
    static var saveBackup: String {
        pick(["ja": "バックアップを保存", "zh": "保存备份", "zh-Hant": "儲存備份",
              "fr": "Enregistrer une sauvegarde", "de": "Sicherung speichern", "es": "Guardar copia de seguridad",
              "it": "Salva backup", "ru": "Сохранить копию", "sv": "Spara säkerhetskopia",
              "da": "Gem sikkerhedskopi", "ar": "حفظ نسخة احتياطية"], en: "Save Backup")
    }

    static var enterFileName: String {
        pick(["ja": "ファイル名を入力してください", "zh": "请输入文件名", "zh-Hant": "請輸入檔案名稱",
              "fr": "Saisissez un nom de fichier", "de": "Dateinamen eingeben", "es": "Introduzca un nombre de archivo",
              "it": "Inserisci un nome file", "ru": "Введите имя файла", "sv": "Ange ett filnamn",
              "da": "Angiv et filnavn", "ar": "أدخل اسم الملف"], en: "Enter a file name")
    }

    static var fileNameExample: String {
        pick(["ja": "例: backup.xlsx", "zh": "例如 backup.xlsx", "zh-Hant": "例如 backup.xlsx",
              "fr": "ex. backup.xlsx", "de": "z.B. backup.xlsx", "es": "ej. backup.xlsx",
              "it": "es. backup.xlsx", "ru": "напр. backup.xlsx", "sv": "t.ex. backup.xlsx",
              "da": "f.eks. backup.xlsx", "ar": "مثال: backup.xlsx"], en: "e.g. backup.xlsx")
    }

    static var invalidName: String {
        pick(["ja": "無効な名前", "zh": "名称无效", "zh-Hant": "名稱無效",
              "fr": "Nom non valide", "de": "Ungültiger Name", "es": "Nombre no válido",
              "it": "Nome non valido", "ru": "Недопустимое имя", "sv": "Ogiltigt namn",
              "da": "Ugyldigt navn", "ar": "اسم غير صالح"], en: "Invalid Name")
    }

    static var pleaseEnterFileName: String {
        pick(["ja": "ファイル名を入力してください。", "zh": "请输入文件名。", "zh-Hant": "請輸入檔案名稱。",
              "fr": "Veuillez saisir un nom de fichier.", "de": "Bitte einen Dateinamen eingeben.", "es": "Introduzca un nombre de archivo.",
              "it": "Inserisci un nome file.", "ru": "Пожалуйста, введите имя файла.", "sv": "Ange ett filnamn.",
              "da": "Angiv et filnavn.", "ar": "يرجى إدخال اسم الملف."], en: "Please enter a file name.")
    }

    static var saveFailed: String {
        pick(["ja": "保存に失敗しました", "zh": "保存失败", "zh-Hant": "儲存失敗",
              "fr": "Échec de l’enregistrement", "de": "Speichern fehlgeschlagen", "es": "Error al guardar",
              "it": "Salvataggio non riuscito", "ru": "Не удалось сохранить", "sv": "Det gick inte att spara",
              "da": "Kunne ikke gemme", "ar": "فشل الحفظ"], en: "Save Failed")
    }

    static var backupFailedMessage: String {
        pick(["ja": "バックアップの作成中に問題が発生しました。", "zh": "创建备份时出现问题。", "zh-Hant": "建立備份時發生問題。",
              "fr": "Un problème est survenu lors de la sauvegarde.", "de": "Beim Erstellen der Sicherung ist ein Fehler aufgetreten.", "es": "Algo salió mal al crear la copia de seguridad.",
              "it": "Si è verificato un problema durante il backup.", "ru": "Не удалось создать резервную копию.", "sv": "Något gick fel när säkerhetskopian skapades.",
              "da": "Noget gik galt under oprettelsen af sikkerhedskopien.", "ar": "حدث خطأ أثناء إنشاء النسخة الاحتياطية."], en: "Something went wrong while making a backup.")
    }

    static var backupSaved: String {
        pick(["ja": "バックアップを保存しました", "zh": "备份已保存", "zh-Hant": "備份已儲存",
              "fr": "Sauvegarde enregistrée", "de": "Sicherung gespeichert", "es": "Copia de seguridad guardada",
              "it": "Backup salvato", "ru": "Копия сохранена", "sv": "Säkerhetskopian sparades",
              "da": "Sikkerhedskopi gemt", "ar": "تم حفظ النسخة الاحتياطية"], en: "Backup Saved")
    }

    static var backupSavedMessage: String {
        pick(["ja": "ファイルを保存しました。", "zh": "文件已成功保存。", "zh-Hant": "檔案已成功儲存。",
              "fr": "Votre fichier a bien été enregistré.", "de": "Die Datei wurde erfolgreich gesichert.", "es": "El archivo se ha guardado correctamente.",
              "it": "Il file è stato salvato correttamente.", "ru": "Файл успешно сохранён.", "sv": "Filen har sparats.",
              "da": "Filen er gemt.", "ar": "تم حفظ الملف بنجاح."], en: "Your file has been saved successfully.")
    }

    // Settings screen toggle.
    static var fullFormulaRecalc: String {
        pick(["ja": "数式をすべて再計算", "zh": "完全重新计算公式", "zh-Hant": "完整重新計算公式",
              "fr": "Recalcul complet des formules", "de": "Vollständige Neuberechnung", "es": "Recálculo completo de fórmulas",
              "it": "Ricalcolo completo formule", "ru": "Полный пересчёт формул", "sv": "Fullständig omräkning",
              "da": "Fuld genberegning", "ar": "إعادة حساب كل الصيغ"], en: "Full Formula Recalc")
    }
}
