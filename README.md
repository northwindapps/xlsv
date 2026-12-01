# XLSV

XLSV is an iPhone and iPad app, written in Swift, for opening, editing and saving Excel `.xlsx` files (and CSV) directly on the device.

It edits the file itself, not a converted copy, so cell styles, merged cells, column widths and formulas it doesn't understand are kept when you save. It is not a full Excel replacement: see [Limitations](#limitations).

## Features

- **Read and write `.xlsx`**: open files from Files, iCloud Drive or another app's "Open in XLSV", edit cells, and export the result as `.xlsx`.
- **CSV**: import and export.
- **Two editing modes**
  - *Spreadsheet*: a grid for general editing, row/column insert and delete, range copy/paste, and fill.
  - *Form Fill*: for filling in an existing template one cell at a time, with the original layout and styles kept.
- **Formatting**: text and fill colour, font size, bold/italic, font family, and column width / row height. Changes are saved into the file's styles.
- **Display of Excel formatting**: merged cells, borders, number and date formats, table styles and conditional formatting are shown as Excel shows them.
- **Formulas**: recalculated on open and as you edit (see [Supported formulas](#supported-formulas)).
- **Other**: undo/redo of cell values, row filters, backups, voice input, a 3D graph "Playground" for plotting functions and sheet ranges, and a read-only viewer for images embedded in a sheet (Form Fill).
- **Large files**: sheets with around 100,000 rows × 15 columns (1.5M cells) open in about 12 seconds on an iPad (7th generation).

## Supported formulas

| Kind | Supported |
|---|---|
| Arithmetic | `+ - * / ^`, parentheses, cell references (e.g. `=A1*2+B3`) |
| Range functions | `SUM`, `AVERAGE`, `MIN`, `MAX` (e.g. `=SUM(A1:A10)`) |
| Math functions | `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `sqrt`, `abs`, `exp`, `log` (natural log), `floor`, `ceil`, `pi`, `e` |

For any other Excel function, XLSV shows the result Excel last saved in the file instead of recalculating it.

## Limitations

- **No macros**: VBA macros are not supported.
- **Limited Excel function coverage**: only the functions listed above are calculated. Other formulas keep their last saved result and are not updated when the cells they depend on change.
- **Display-only features**: conditional formatting and table styles are shown but can't be created or edited. Embedded images can be viewed in Form Fill mode but not added or changed.
- **Not supported**: charts, pivot tables, comments and data validation are not shown or editable.
- **File formats**: `.xlsx` and `.csv` only. Legacy `.xls`, `.xlsb`, `.ods` and Numbers files can't be opened.

## Requirements

- iOS / iPadOS 15.6 or later
- Xcode with the iOS SDK
- [CocoaPods](https://cocoapods.org)

## Building

```sh
git clone <repo-url>
cd xlsv
pod install
open XLSV.xcworkspace
```

Build the `XLSV` scheme. Use the `.xcworkspace`, not the `.xcodeproj`, so the pods are included.

Main dependencies: [CoreXLSX](https://github.com/CoreOffice/CoreXLSX), [ZIPFoundation](https://github.com/weichsel/ZIPFoundation), [SWXMLHash](https://github.com/drmohundro/SWXMLHash), [Zip](https://github.com/marmelroy/Zip), [SSZipArchive](https://github.com/ZipArchive/ZipArchive), [SwiftyXMLParser](https://github.com/yahoojapan/SwiftyXMLParser) and Google Mobile Ads.

## Credits

The scrolling grid was originally built on [MultiDirectionCollectionView](https://github.com/kwandrews7/MultiDirectionCollectionView) by kwandrews7, licensed under the MIT License.

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE) for details.

## Contributions

At this time, I am not accepting contributions for this project. Thank you for your understanding.
