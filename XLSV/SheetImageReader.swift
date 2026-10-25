//
//  SheetImageReader.swift
//  XLSV
//
//  Read-only lookup of pictures embedded in an xlsx worksheet. Follows
//  sheetN.xml's rels -> drawingN.xml anchors -> drawingN.xml's rels -> xl/media/*
//  straight out of the zip (same ZIPFoundation Archive readExcel2 uses), so it
//  doesn't depend on the unziped/ folder being current.
//
//  Only cell-anchored pictures (twoCellAnchor / oneCellAnchor) are returned;
//  absoluteAnchor pictures, charts, shapes and Excel 365's in-cell IMAGE()
//  pictures (xl/richData) have no single owning cell here and are skipped.
//

import UIKit
import ZIPFoundation

struct SheetImageReader {

    // Keyed the same way as FileFillViewController's location/cellForItemAt keys:
    // "col,row", both 1-based (A1 -> "1,1"). Drawing anchors are 0-based, hence +1.
    // Values are archive entry paths (e.g. "xl/media/image1.png"), in anchor order.
    static func imageMap(xlsxPath: String, sheetArchivePath: String) -> [String: [String]] {
        guard !xlsxPath.isEmpty, !sheetArchivePath.isEmpty,
              let archive = Archive(url: URL(fileURLWithPath: xlsxPath), accessMode: .read) else {
            return [:]
        }
        let sheetPath = sheetArchivePath.hasPrefix("/") ? String(sheetArchivePath.dropFirst()) : sheetArchivePath

        var result = [String: [String]]()
        let sheetRels = readRels(archive: archive, partPath: sheetPath)
        for rel in sheetRels where rel.type.hasSuffix("/drawing") {
            let drawingPath = resolve(target: rel.target, relativeTo: sheetPath)
            guard let drawingData = extract(archive: archive, path: drawingPath) else { continue }
            let drawingRels = readRels(archive: archive, partPath: drawingPath)
            var mediaById = [String: String]()
            for r in drawingRels where r.type.hasSuffix("/image") && r.targetMode != "External" {
                mediaById[r.id] = resolve(target: r.target, relativeTo: drawingPath)
            }

            let parser = DrawingAnchorParser()
            parser.parse(drawingData)
            for anchor in parser.anchors {
                guard let media = mediaById[anchor.embedId] else { continue }
                let key = String(anchor.col + 1) + "," + String(anchor.row + 1)
                result[key, default: []].append(media)
            }
        }
        return result
    }

    static func loadImage(xlsxPath: String, entryPath: String) -> UIImage? {
        guard let archive = Archive(url: URL(fileURLWithPath: xlsxPath), accessMode: .read),
              let data = extract(archive: archive, path: entryPath) else { return nil }
        return UIImage(data: data)
    }

    // MARK: - zip / rels helpers

    private static func extract(archive: Archive, path: String) -> Data? {
        guard let entry = archive[path] else { return nil }
        var data = Data()
        // Same reasoning as readExcel2: the checksum is never used.
        guard (try? archive.extract(entry, skipCRC32: true) { data += $0 }) != nil else { return nil }
        return data
    }

    private struct Rel {
        let id: String
        let type: String
        let target: String
        let targetMode: String
    }

    // xl/worksheets/sheet1.xml -> xl/worksheets/_rels/sheet1.xml.rels
    private static func readRels(archive: Archive, partPath: String) -> [Rel] {
        let dir = (partPath as NSString).deletingLastPathComponent
        let name = (partPath as NSString).lastPathComponent
        let relsPath = dir.isEmpty ? "_rels/\(name).rels" : "\(dir)/_rels/\(name).rels"
        guard let data = extract(archive: archive, path: relsPath) else { return [] }
        let parser = RelsParser()
        parser.parse(data)
        return parser.rels
    }

    // Rels targets are relative to the owning part's folder ("../media/image1.png"),
    // except that some producers (openpyxl) write absolute "/xl/..." targets.
    private static func resolve(target: String, relativeTo partPath: String) -> String {
        if target.hasPrefix("/") { return String(target.dropFirst()) }
        var components = (partPath as NSString).deletingLastPathComponent
            .split(separator: "/").map(String.init)
        for piece in target.split(separator: "/").map(String.init) {
            if piece == ".." {
                if !components.isEmpty { components.removeLast() }
            } else if piece != "." {
                components.append(piece)
            }
        }
        return components.joined(separator: "/")
    }

    // MARK: - XML parsers
    // XMLParser with namespace processing (rather than SWXMLHash) so matching is on
    // local names -- producers aren't consistent about the xdr:/a:/r: prefixes.

    private final class RelsParser: NSObject, XMLParserDelegate {
        var rels = [Rel]()

        func parse(_ data: Data) {
            let p = XMLParser(data: data)
            p.shouldProcessNamespaces = true
            p.delegate = self
            p.parse()
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            guard elementName == "Relationship",
                  let id = attributeDict["Id"], let target = attributeDict["Target"] else { return }
            rels.append(Rel(id: id, type: attributeDict["Type"] ?? "", target: target,
                            targetMode: attributeDict["TargetMode"] ?? ""))
        }
    }

    private struct Anchor {
        let col: Int
        let row: Int
        let embedId: String
    }

    private final class DrawingAnchorParser: NSObject, XMLParserDelegate {
        var anchors = [Anchor]()

        private var inCellAnchor = false
        private var inFrom = false
        private var currentElement = ""
        private var text = ""
        private var col: Int?
        private var row: Int?
        private var embedIds = [String]()

        func parse(_ data: Data) {
            let p = XMLParser(data: data)
            p.shouldProcessNamespaces = true
            p.delegate = self
            p.parse()
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            switch elementName {
            case "twoCellAnchor", "oneCellAnchor":
                inCellAnchor = true
                col = nil
                row = nil
                embedIds = []
            case "from" where inCellAnchor:
                inFrom = true
            case "col", "row":
                currentElement = elementName
                text = ""
            case "blip" where inCellAnchor:
                // With namespace processing on, the r:embed attribute arrives as "r:embed"
                // on some parsers and "embed" on others -- accept either.
                if let id = attributeDict["r:embed"] ?? attributeDict["embed"] {
                    embedIds.append(id)
                } else if let id = attributeDict.first(where: { $0.key.hasSuffix(":embed") })?.value {
                    embedIds.append(id)
                }
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if !currentElement.isEmpty { text += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            switch elementName {
            case "col", "row":
                if inFrom, let v = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    if elementName == "col" { col = v } else { row = v }
                }
                currentElement = ""
            case "from":
                inFrom = false
            case "twoCellAnchor", "oneCellAnchor":
                if let col = col, let row = row {
                    for id in embedIds {
                        anchors.append(Anchor(col: col, row: row, embedId: id))
                    }
                }
                inCellAnchor = false
            default:
                break
            }
        }
    }
}

// Full-screen, read-only viewer for one cell's picture(s): pinch / double-tap to
// zoom, swipe left/right between pictures when a cell has more than one.
final class SheetImageViewerController: UIViewController, UIScrollViewDelegate {

    private let xlsxPath: String
    private let entryPaths: [String]
    private let cellName: String
    private var index = 0

    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()

    init(xlsxPath: String, entryPaths: [String], cellName: String) {
        self.xlsxPath = xlsxPath
        self.entryPaths = entryPaths
        self.cellName = cellName
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 6
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scrollView.addSubview(imageView)

        messageLabel.textColor = .lightGray
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.isHidden = true
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(messageLabel)

        titleLabel.textColor = .white
        titleLabel.font = .boldSystemFont(ofSize: 16)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleLabel)

        let closeButton = UIButton(type: .system)
        closeButton.setTitle("Close", for: .normal)
        closeButton.setTitleColor(.white, for: .normal)
        closeButton.titleLabel?.font = .boldSystemFont(ofSize: 17)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(closeButton)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 44),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            closeButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),

            titleLabel.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),

            messageLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            messageLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
        ])

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        if entryPaths.count > 1 {
            let left = UISwipeGestureRecognizer(target: self, action: #selector(nextImage))
            left.direction = .left
            let right = UISwipeGestureRecognizer(target: self, action: #selector(previousImage))
            right.direction = .right
            scrollView.addGestureRecognizer(left)
            scrollView.addGestureRecognizer(right)
        }

        showImage(at: 0)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if scrollView.zoomScale == 1 {
            imageView.frame = scrollView.bounds
            scrollView.contentSize = scrollView.bounds.size
        }
    }

    private func showImage(at i: Int) {
        index = i
        scrollView.setZoomScale(1, animated: false)
        let counter = entryPaths.count > 1 ? "  (\(i + 1)/\(entryPaths.count))" : ""
        titleLabel.text = cellName + counter

        let entry = entryPaths[i]
        if let image = SheetImageReader.loadImage(xlsxPath: xlsxPath, entryPath: entry) {
            imageView.image = image
            messageLabel.isHidden = true
        } else {
            // e.g. .emf/.wmf, which UIImage can't decode.
            imageView.image = nil
            messageLabel.text = "Can't display this image format\n(\((entry as NSString).lastPathComponent))"
            messageLabel.isHidden = false
        }
        view.setNeedsLayout()
    }

    @objc private func nextImage() {
        guard index + 1 < entryPaths.count else { return }
        showImage(at: index + 1)
    }

    @objc private func previousImage() {
        guard index > 0 else { return }
        showImage(at: index - 1)
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if scrollView.zoomScale > 1 {
            scrollView.setZoomScale(1, animated: true)
        } else {
            let point = gesture.location(in: imageView)
            let size = CGSize(width: scrollView.bounds.width / 3, height: scrollView.bounds.height / 3)
            scrollView.zoom(to: CGRect(origin: CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2),
                                       size: size), animated: true)
        }
    }

    @objc private func closeTapped() {
        dismiss(animated: true)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    // Swipe-to-switch only makes sense at 1x; when zoomed, horizontal drags pan.
    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        scrollView.gestureRecognizers?
            .compactMap { $0 as? UISwipeGestureRecognizer }
            .forEach { $0.isEnabled = scrollView.zoomScale <= 1 }
    }
}
