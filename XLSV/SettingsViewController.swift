//
//  SettingsViewController.swift
//  MultiDirectionCollectionView
//
//  Created by yujinyano on 2018/09/07.
//  Copyright © 2018年 Credera. All rights reserved.
//

import UIKit

class SettingsViewController: UIViewController,UITextFieldDelegate {

     @IBOutlet weak var cellWidthlabel: UILabel!
    var idx:Int?

    @IBOutlet weak var `return`: UIButton!

    // Added purely in code (not the storyboard) so it appears consistently on
    // both storyboard scenes that reuse this class ("Settings" and
    // "SettingsViewController" identifiers) without depending on either
    // scene's own layout. Controls AppDelegate.fullFormulaRecalcEnabled, read
    // by ViewController/FileFillViewController's recalculateAfterEdit.
    private let fullFormulaRecalcLabel = UILabel()
    private let fullFormulaRecalcSwitch = UISwitch()

    private func setUpFullFormulaRecalcToggle() {
        let appd = UIApplication.shared.delegate as! AppDelegate

        fullFormulaRecalcLabel.text = PanelStrings.fullFormulaRecalc
        fullFormulaRecalcLabel.font = UIFont.systemFont(ofSize: 15)
        fullFormulaRecalcLabel.translatesAutoresizingMaskIntoConstraints = false

        fullFormulaRecalcSwitch.isOn = appd.fullFormulaRecalcEnabled
        fullFormulaRecalcSwitch.translatesAutoresizingMaskIntoConstraints = false
        fullFormulaRecalcSwitch.addTarget(self, action: #selector(fullFormulaRecalcToggled(_:)), for: .valueChanged)

        view.addSubview(fullFormulaRecalcLabel)
        view.addSubview(fullFormulaRecalcSwitch)

        NSLayoutConstraint.activate([
            fullFormulaRecalcSwitch.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            fullFormulaRecalcSwitch.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            fullFormulaRecalcLabel.centerYAnchor.constraint(equalTo: fullFormulaRecalcSwitch.centerYAnchor),
            fullFormulaRecalcLabel.trailingAnchor.constraint(equalTo: fullFormulaRecalcSwitch.leadingAnchor, constant: -8),
            fullFormulaRecalcLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16)
        ])
    }

    @objc private func fullFormulaRecalcToggled(_ sender: UISwitch) {
        let appd = UIApplication.shared.delegate as! AppDelegate
        appd.fullFormulaRecalcEnabled = sender.isOn
    }

    // MARK: - Language

    // The app's own language, independent of the device's. Stored the standard
    // way (the app's "AppleLanguages" default), which storyboards, .strings
    // files and PanelStrings (NSLocale.preferredLanguages) all read at launch,
    // so it applies on the next launch. xlsvLanguageOverride remembers that the
    // user picked one (AppleLanguages alone is always set by the system).
    static let languageOverrideKey = "xlsvLanguageOverride"
    static let languagePendingKey = "xlsvLanguagePending"

    /// Writes the chosen language where iOS reads it at the next launch. Called
    /// from AppDelegate.applicationDidEnterBackground, which always runs before
    /// the user can close and reopen the app.
    static func applyPendingLanguage() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: languagePendingKey) else { return }
        if let code = defaults.string(forKey: languageOverrideKey) {
            defaults.set([code], forKey: "AppleLanguages")
        } else {
            defaults.removeObject(forKey: "AppleLanguages")   // back to the device's languages
        }
        defaults.removeObject(forKey: languagePendingKey)
    }
    private static let languages: [(code: String, name: String)] = [
        ("en", "English"), ("ja", "日本語"), ("zh-Hans", "简体中文"), ("zh-Hant", "繁體中文"),
        ("fr", "Français"), ("de", "Deutsch"), ("es", "Español"), ("it", "Italiano"),
        ("ru", "Русский"), ("sv", "Svenska"), ("da", "Dansk"), ("ar", "العربية"),
    ]

    private let languageLabel = UILabel()
    private let languageButton = UIButton(type: .system)

    private func currentLanguageName() -> String {
        guard let code = UserDefaults.standard.string(forKey: Self.languageOverrideKey),
              let entry = Self.languages.first(where: { $0.code == code }) else { return PanelStrings.systemDefault }
        return entry.name
    }

    private func setUpLanguageRow() {
        languageLabel.text = PanelStrings.language
        languageLabel.font = UIFont.systemFont(ofSize: 15)
        languageButton.setTitle(currentLanguageName(), for: .normal)
        languageButton.titleLabel?.font = UIFont.systemFont(ofSize: 15)
        languageButton.addTarget(self, action: #selector(chooseLanguage), for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [languageLabel, languageButton])
        row.axis = .horizontal
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            row.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -56),
        ])
    }

    @objc private func chooseLanguage() {
        let sheet = UIAlertController(title: PanelStrings.language, message: nil, preferredStyle: .actionSheet)
        let current = UserDefaults.standard.string(forKey: Self.languageOverrideKey)
        sheet.addAction(UIAlertAction(title: (current == nil ? "✓ " : "") + PanelStrings.systemDefault, style: .default) { [weak self] _ in
            self?.applyLanguage(nil)
        })
        for lang in Self.languages {
            sheet.addAction(UIAlertAction(title: (current == lang.code ? "✓ " : "") + lang.name, style: .default) { [weak self] _ in
                self?.applyLanguage(lang.code)
            })
        }
        sheet.addAction(UIAlertAction(title: PanelStrings.cancel, style: .cancel))
        // iPad presents action sheets as popovers, which need an anchor.
        sheet.popoverPresentationController?.sourceView = languageButton
        sheet.popoverPresentationController?.sourceRect = languageButton.bounds
        present(sheet, animated: true)
    }

    private func applyLanguage(_ code: String?) {
        let defaults = UserDefaults.standard
        guard code != defaults.string(forKey: Self.languageOverrideKey) else { return }
        // Only the choice is stored here. AppleLanguages is written when the app
        // goes to the background (applyPendingLanguage): writing it now switched
        // PanelStrings text immediately while storyboard/xib text stayed in the
        // launch language, leaving a half-translated UI until the restart.
        if let code = code {
            defaults.set(code, forKey: Self.languageOverrideKey)
        } else {
            defaults.removeObject(forKey: Self.languageOverrideKey)
        }
        defaults.set(true, forKey: Self.languagePendingKey)
        languageButton.setTitle(currentLanguageName(), for: .normal)
        // iOS reads the app language once, at launch: an app can't switch it live.
        let alert = UIAlertController(title: PanelStrings.language, message: PanelStrings.languageRestart, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    // ↩︎ goes to Home. It used to share the "medium" cell-size action, so
    // leaving Settings silently reset the cell size and returned to the sheet.
    @IBAction func returnHome(_ sender: Any) {
        // Settings sits on top of the open sheet; save its unsaved edits before
        // that screen goes away.
        if let sheet = presentingViewController as? ViewController {
            _ = sheet.flushPendingXlsxChangesIfNeeded()
        } else if let sheet = presentingViewController as? FileFillViewController {
            _ = sheet.flushPendingXlsxChangesIfNeeded()
        }
        let home = storyboard!.instantiateViewController(withIdentifier: "Home")
        // Same as ViewController.moveToHome: dismiss the whole modal stack (a
        // presenter and its presented VC keep each other alive otherwise), then
        // swap the root.
        guard let window = view.window ?? UIApplication.shared.getKeyWindow() else { return }
        window.rootViewController?.dismiss(animated: false, completion: nil)
        window.rootViewController = home
        UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve, animations: nil, completion: nil)
    }

       @IBAction func exsmallCell(_ sender: Any) {
           let location1 = UserDefaults.standard
           location1.set(0, forKey: "cellSize")
           location1.synchronize()
           showAnimate()
       }
       @IBAction func smallCell(_ sender: Any) {
           let location1 = UserDefaults.standard
           location1.set(1, forKey: "cellSize")
           location1.synchronize()
           showAnimate()
       }
       
       @IBAction func middiumCell(_ sender: Any) {
           let location1 = UserDefaults.standard
           location1.set(2, forKey: "cellSize")
           location1.synchronize()
           showAnimate()
       }
       
       
       @IBAction func largeCell(_ sender: Any) {
           let location1 = UserDefaults.standard
           location1.set(3, forKey: "cellSize")
           location1.synchronize()
           showAnimate()
       }
    
    
    
    override func viewDidLoad() {
        super.viewDidLoad()

        setUpFullFormulaRecalcToggle()
        setUpLanguageRow()



        // Do any additional setup after loading the view.
    }
    
    override func viewDidAppear(_ animated: Bool) {
      
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }
    
    func showAnimate() -> Bool
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if appd.imported_xlsx_file_path == "" {
            let next = storyboard!.instantiateViewController(withIdentifier: "Home") as! HomeController
            next.modalPresentationStyle = .fullScreen
            self.present(next,animated: true, completion: nil)
            return true
        }
        
        print("go to file view")
        let targetViewController = self.storyboard!.instantiateViewController( withIdentifier: "LoadingFileController" ) as! LoadingFileController //Landscape
        targetViewController.idx = idx
        targetViewController.modalPresentationStyle = .fullScreen
        // Present the target view controller after LoadingFileController's view has appeared
        DispatchQueue.main.async {
            self.present(targetViewController, animated: true, completion: nil)
        }
        
        return true
        
    }
    

    /*
    // MARK: - Navigation

    // In a storyboard-based application, you will often want to do a little preparation before navigation
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        // Get the new view controller using segue.destinationViewController.
        // Pass the selected object to the new view controller.
    }
    */
 

}
