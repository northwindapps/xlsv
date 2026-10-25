//
//  PlaygroundViewController.swift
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
//import GoogleMobileAds
import SwiftUI
import SceneKit


let reuseIdentifierP = "customCellP"
var SCREENSIZE_w2 = ScreenSize.SCREEN_WIDTH
var SCREENSIZE2 = ScreenSize.SCREEN_HEIGHT

var fontcolorClass2 = colorclass()

var pasteboard2 = UIPasteboard.general


// A rectangular grid of values plotted as-is (no fitting): one vertex per value.
// Either a block of sheet cells, or a 3-column list (X, Y, value) pivoted into a grid.
// Missing / non-numeric values are nil and leave a hole in the mesh.
struct SheetDataGrid {
    let range: String           // e.g. "B2:M20" -- shown under the graph
    // Grid (item, section) of the first data cell (A = 1, row 1 = 1) when each value
    // *is* a sheet cell, so selected cells can be marked on the surface. nil for pivots.
    let sheetOrigin: (column: Int, row: Int)?
    let columns: Int
    let rows: Int
    let values: [Double?]       // row-major, rows * columns
    let columnLabels: [String]  // header text / column letters / X values
    let rowLabels: [String]     // header text / row numbers / Y values
    // Numeric X / Y of each column / row when the pivot's axes are numbers, so uneven
    // steps (1, 2, 5, 10) are spaced by value rather than evenly. nil = evenly spaced.
    var columnPositions: [Double]? = nil
    var rowPositions: [Double]? = nil
    var axisNames = GraphAxisNames()
    let minValue: Double
    let maxValue: Double
}

// A 3-column list whose X and Y are both numeric but don't fall on a grid (e.g. price,
// volume, profit per deal) -- drawn as a point cloud.
struct SheetScatterData {
    let range: String
    let xs: [Double]
    let ys: [Double]
    let zs: [Double]
    var axisNames = GraphAxisNames()
}

struct GraphAxisNames {
    var x = "X"
    var y = "Y"
    var z = "Z"
}

struct GraphAxisTick {
    let position: Float
    let label: String
}

// Where the three axes meet (0 = centred, as for formulas; -5 = box corner, for data)
// plus the tick marks along each axis.
struct GraphAxes {
    let cross: Float
    var names = GraphAxisNames()
    let x: [GraphAxisTick]
    let y: [GraphAxisTick]
    let z: [GraphAxisTick]
}

// Owns the surface mesh for SceneKitGraphView -- either a formula z = f(x, y, t) or a
// block of sheet data -- so the mesh can be rebuilt whenever t changes (play/pause + t
// slider in PlaygroundViewController).
// The formula is parsed once and evaluated with x/y/t bound as variables -- the old
// approach string-replaced "x"/"y" with numbers, which also mangled function names
// that contain those letters (exp, max), and would have broken sqrt/tan/atan for "t".
final class GraphAnimator: NSObject {
    static let resolution = 51
    static let timeRange: ClosedRange<Double> = 0...(2 * Double.pi)
    // radians of t per second of playback
    static let playbackSpeed = 1.0

    private static let allowedVariables: Set<String> = ["x", "y", "t", "pi", "e"]

    private let service = ASTCalculationService()
    private let ast: ASTNode?
    private let data: SheetDataGrid?
    private let scatter: SheetScatterData?
    let usesTime: Bool
    let columns: Int
    let rows: Int

    private(set) var time: Double = 0
    var isPlaying: Bool { displayLink != nil }
    var onTimeChanged: ((Double) -> Void)?

    weak var graphNode: SCNNode?
    private var dotNodes: [String: SCNNode] = [:]
    // Same "col,row" format as PlaygroundViewController.selectedStrings, which counts
    // from B2 (where the formula graph writes its values).
    var selectedIndices: Set<String> = [] {
        didSet {
            if selectedIndices != oldValue { rebuildSelectionDots() }
        }
    }

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?

    init(expression: String) {
        let parser = ASTCalculationService()
        let parsed = try? parser.parseExpressionStrict(expression)
        ast = parsed
        data = nil
        scatter = nil
        usesTime = parsed.map { parser.variableNames(in: $0).contains("t") } ?? false
        columns = GraphAnimator.resolution
        rows = GraphAnimator.resolution
        super.init()
    }

    init(data: SheetDataGrid) {
        ast = nil
        self.data = data
        scatter = nil
        usesTime = false
        columns = data.columns
        rows = data.rows
        super.init()
    }

    init(scatter: SheetScatterData) {
        ast = nil
        data = nil
        self.scatter = scatter
        usesTime = false
        columns = 0
        rows = 0
        super.init()
    }

    var isScatter: Bool { scatter != nil }

    // Point clouds have no grid to colour.
    var supportsHeatmap: Bool { scatter == nil }

    var axisNames: GraphAxisNames { data?.axisNames ?? scatter?.axisNames ?? GraphAxisNames() }

    // Unscaled value at a grid point -- the cell's number, or the formula's result
    // without the ±5 clamp the 3D view applies.
    func rawValue(column: Int, row: Int) -> Double? {
        if let data = data {
            return data.values[row * columns + column]
        }
        guard let ast = ast,
              let result = try? service.evaluate(ast, variables: ["x": Double(xCoordinate(column)), "y": Double(yCoordinate(row)), "t": time]),
              result.isFinite else { return nil }
        return result
    }

    func columnLabel(_ column: Int) -> String {
        return data?.columnLabels[column] ?? GraphAnimator.compactNumber(Double(xCoordinate(column)))
    }

    func rowLabel(_ row: Int) -> String {
        return data?.rowLabels[row] ?? GraphAnimator.compactNumber(Double(yCoordinate(row)))
    }

    deinit {
        displayLink?.invalidate()
    }

    // Must parse completely, use both x and y, and nothing besides x/y/t/pi/e.
    static func isValidExpression(_ expression: String) -> Bool {
        let service = ASTCalculationService()
        guard let ast = try? service.parseExpressionStrict(expression) else { return false }
        let names = service.variableNames(in: ast)
        return names.contains("x") && names.contains("y") && names.isSubset(of: allowedVariables)
    }

    func xCoordinate(_ column: Int) -> Float {
        if let positions = data?.columnPositions {
            return GraphAnimator.scaled(positions[column], positions.min() ?? 0, positions.max() ?? 0)
        }
        return columns > 1 ? Float(column) / Float(columns - 1) * 10 - 5 : 0
    }

    func yCoordinate(_ row: Int) -> Float {
        if let positions = data?.rowPositions {
            return GraphAnimator.scaled(positions[row], positions.min() ?? 0, positions.max() ?? 0)
        }
        return rows > 1 ? Float(row) / Float(rows - 1) * 10 - 5 : 0
    }

    // min...max -> -5...5 (0 when there's no spread)
    static func scaled(_ value: Double, _ minValue: Double, _ maxValue: Double) -> Float {
        let span = maxValue - minValue
        return span > 0 ? Float((value - minValue) / span * 10 - 5) : 0
    }

    // Labels for an axis scaled from min...max, at the same 5 spots as the z axis.
    static func valueTicks(_ minValue: Double, _ maxValue: Double) -> [GraphAxisTick] {
        return [-5, -2.5, 0, 2.5, 5].map { (position: Float) -> GraphAxisTick in
            var value = minValue + Double((position + 5) / 10) * (maxValue - minValue)
            // the midpoint of -0.9952...0.9965 is 0.0006, which should just read 0
            if abs(value) < abs(maxValue - minValue) * 1e-3 { value = 0 }
            return GraphAxisTick(position: position, label: GraphAnimator.compactNumber(value))
        }
    }

    // Height of grid point (column, row), or nil for a hole (domain error, blank cell...).
    func z(column: Int, row: Int) -> Float? {
        if let data = data {
            guard let value = data.values[row * columns + column] else { return nil }
            // Data is scaled to fill -5...5; the z tick labels show the real values.
            return GraphAnimator.scaled(value, data.minValue, data.maxValue)
        }
        guard let ast = ast,
              let result = try? service.evaluate(ast, variables: ["x": Double(xCoordinate(column)), "y": Double(yCoordinate(row)), "t": time]),
              result.isFinite else { return nil }
        // ✅ clamp to [-5, 5] i personally like withough clamp but ..
        return max(-5.0, min(5.0, Float(result)))
    }

    func axes() -> GraphAxes {
        if let scatter = scatter {
            var axes = GraphAxes(cross: -5,
                                 x: GraphAnimator.valueTicks(scatter.xs.min() ?? 0, scatter.xs.max() ?? 0),
                                 y: GraphAnimator.valueTicks(scatter.ys.min() ?? 0, scatter.ys.max() ?? 0),
                                 z: GraphAnimator.valueTicks(scatter.zs.min() ?? 0, scatter.zs.max() ?? 0))
            axes.names = scatter.axisNames
            return axes
        }
        guard let data = data else {
            let ticks = stride(from: -5, through: 5, by: 1).filter { $0 != 0 }.map {
                GraphAxisTick(position: Float($0), label: "\($0)")
            }
            return GraphAxes(cross: 0, x: ticks, y: ticks, z: ticks)
        }

        // At most ~10 labels per axis so wide blocks stay readable.
        func ticks(count: Int, labels: [String], coordinate: (Int) -> Float) -> [GraphAxisTick] {
            let step = max(1, Int((Double(count) / 10).rounded(.up)))
            return stride(from: 0, to: count, by: step).map {
                GraphAxisTick(position: coordinate($0), label: String(labels[$0].prefix(8)))
            }
        }
        var axes = GraphAxes(cross: -5,
                             x: ticks(count: columns, labels: data.columnLabels, coordinate: xCoordinate),
                             y: ticks(count: rows, labels: data.rowLabels, coordinate: yCoordinate),
                             z: GraphAnimator.valueTicks(data.minValue, data.maxValue))
        axes.names = data.axisNames
        return axes
    }

    static func compactNumber(_ value: Double) -> String {
        let magnitude = abs(value)
        if magnitude >= 1_000_000_000 { return String(format: "%.3gB", value / 1_000_000_000) }
        if magnitude >= 1_000_000 { return String(format: "%.3gM", value / 1_000_000) }
        if magnitude >= 10_000 { return String(format: "%.3gk", value / 1_000) }
        return String(format: "%.4g", value)
    }

    // One "x,y" entry per grid point at the current t (0 where invalid), like makeGeometry's.
    func surfaceValues() -> [String: Float] {
        var results: [String: Float] = [:]
        for y in 0..<rows {
            for x in 0..<columns {
                results["\(x),\(y)"] = z(column: x, row: y) ?? 0
            }
        }
        return results
    }

    // `results` gets one "x,y" entry per grid point (0 where invalid), as before.
    func makeGeometry(results: inout [String: Float]) -> SCNGeometry {
        if let scatter = scatter {
            return makePointCloud(scatter)
        }
        var vertices = [SCNVector3]()
        var valid = [Bool]()
        vertices.reserveCapacity(columns * rows)
        valid.reserveCapacity(columns * rows)

        for y in 0..<rows {
            for x in 0..<columns {
                let zf = z(column: x, row: y)

                // Always append exactly one entry per (x,y) so `vertices`/`valid`
                // stay perfectly aligned with the i = y * columns + x indexing
                // used below — appending conditionally caused index-out-of-range
                // crashes whenever parsing/evaluation failed for a point.
                vertices.append(SCNVector3(xCoordinate(x), zf ?? 0, yCoordinate(y)))
                valid.append(zf != nil)
                results["\(x),\(y)"] = zf ?? 0
            }
        }

        var indices = [Int32]()
        for y in 0..<rows-1 {
            for x in 0..<columns-1 {
                let i0 = y * columns + x
                let i1 = i0 + 1
                let i2 = i0 + columns
                let i3 = i0 + columns + 1

                // ❌ Skip if any corner is invalid
                if !valid[i0] || !valid[i1] || !valid[i2] || !valid[i3] {
                    continue
                }

                // ✅ Add triangles
                indices.append(contentsOf: [
                    Int32(i0), Int32(i2), Int32(i1),
                    Int32(i1), Int32(i2), Int32(i3)
                ])
            }
        }

        let source = SCNGeometrySource(vertices: vertices)
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [source], elements: [element])
    }

    // One point per record, each axis scaled to -5...5 independently.
    private func makePointCloud(_ scatter: SheetScatterData) -> SCNGeometry {
        let xRange = (scatter.xs.min() ?? 0, scatter.xs.max() ?? 0)
        let yRange = (scatter.ys.min() ?? 0, scatter.ys.max() ?? 0)
        let zRange = (scatter.zs.min() ?? 0, scatter.zs.max() ?? 0)
        var vertices = [SCNVector3]()
        vertices.reserveCapacity(scatter.xs.count)
        for i in 0..<scatter.xs.count {
            vertices.append(SCNVector3(GraphAnimator.scaled(scatter.xs[i], xRange.0, xRange.1),
                                       GraphAnimator.scaled(scatter.zs[i], zRange.0, zRange.1),
                                       GraphAnimator.scaled(scatter.ys[i], yRange.0, yRange.1)))
        }
        let source = SCNGeometrySource(vertices: vertices)
        let element = SCNGeometryElement(indices: (0..<Int32(vertices.count)).map { $0 }, primitiveType: .point)
        element.pointSize = 0.15
        element.minimumPointScreenSpaceRadius = 3
        element.maximumPointScreenSpaceRadius = 8
        return SCNGeometry(sources: [source], elements: [element])
    }

    func setTime(_ newTime: Double) {
        time = min(max(newTime, GraphAnimator.timeRange.lowerBound), GraphAnimator.timeRange.upperBound)
        rebuildSurface()
        onTimeChanged?(time)
    }

    func play() {
        guard usesTime, displayLink == nil else { return }
        lastTimestamp = nil
        // The proxy keeps CADisplayLink (which retains its target) from retaining
        // the animator, so dropping the animator stops playback via deinit.
        let link = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.tick(_:)))
        link.preferredFramesPerSecond = 30
        link.add(to: .main, forMode: .commonModes)
        displayLink = link
    }

    func pause() {
        displayLink?.invalidate()
        displayLink = nil
    }

    fileprivate func tick(_ link: CADisplayLink) {
        defer { lastTimestamp = link.timestamp }
        guard let last = lastTimestamp else { return }
        let span = GraphAnimator.timeRange.upperBound - GraphAnimator.timeRange.lowerBound
        var next = time + (link.timestamp - last) * GraphAnimator.playbackSpeed
        if next > GraphAnimator.timeRange.upperBound {
            next -= span
        }
        setTime(next)
    }

    private func rebuildSurface() {
        guard let graphNode = graphNode else { return }
        var unused: [String: Float] = [:]
        let geometry = makeGeometry(results: &unused)
        geometry.materials = graphNode.geometry?.materials ?? []
        graphNode.geometry = geometry
        updateSelectionDotPositions()
    }

    private func rebuildSelectionDots() {
        dotNodes.values.forEach { $0.removeFromParentNode() }
        dotNodes = [:]
        guard let graphNode = graphNode else { return }

        for indexStr in selectedIndices {
            guard gridPoint(forSelection: indexStr) != nil else { continue }
            let dot = SCNSphere(radius: 0.1)
            dot.firstMaterial?.diffuse.contents = UIColor.systemRed
            let dotNode = SCNNode(geometry: dot)
            graphNode.addChildNode(dotNode)
            dotNodes[indexStr] = dotNode
        }
        updateSelectionDotPositions()
    }

    // selectedStrings counts from B2; a data plot's block can start anywhere.
    private func gridPoint(forSelection indexStr: String) -> (column: Int, row: Int)? {
        let components = indexStr.split(separator: ",")
        guard components.count == 2, var x = Int(components[0]), var y = Int(components[1]) else { return nil }
        if scatter != nil { return nil }
        if let data = data {
            // pivoted values aren't sheet cells, so there's nothing to mark
            guard let origin = data.sheetOrigin else { return nil }
            x += 2 - origin.column
            y += 2 - origin.row
        }
        guard (0..<columns).contains(x), (0..<rows).contains(y) else { return nil }
        return (x, y)
    }

    // Dots are kept and only moved on each frame, rather than recreated.
    private func updateSelectionDotPositions() {
        for (indexStr, dotNode) in dotNodes {
            guard let point = gridPoint(forSelection: indexStr) else { continue }
            if let zf = z(column: point.column, row: point.row) {
                dotNode.isHidden = false
                dotNode.position = SCNVector3(xCoordinate(point.column), zf, yCoordinate(point.row))
            } else {
                dotNode.isHidden = true
            }
        }
    }
}

private final class DisplayLinkProxy: NSObject {
    weak var target: GraphAnimator?

    init(_ target: GraphAnimator) {
        self.target = target
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let target = target else {
            link.invalidate()
            return
        }
        target.tick(link)
    }
}

// Flat alternative to the 3D surface: the same grid drawn as coloured cells, row 0 at
// the top like the sheet. Easier to read exactly than 3D (no peaks hiding what's behind
// them); tap a cell to read its value.
// Colour: one-hue blue ramp (light = low) for magnitude; when the data crosses zero,
// a diverging red (negative) / grey (0) / blue (positive) scale centred on 0.
final class HeatmapView: UIView {
    private let animator: GraphAnimator
    private var values: [Double?] = []
    private var minValue = 0.0
    private var maxValue = 0.0
    private var selectedCell: (column: Int, row: Int)?
    private let readout = UILabel()

    // Space left for the overlay's own buttons / caption / time controls.
    var contentInsets = UIEdgeInsets(top: 46, left: 8, bottom: 36, right: 8) {
        didSet { setNeedsLayout(); setNeedsDisplay() }
    }

    private static let labelFont = UIFont.systemFont(ofSize: 9)
    private static let legendHeight: CGFloat = 22
    private static let columnLabelHeight: CGFloat = 12

    init(animator: GraphAnimator) {
        self.animator = animator
        super.init(frame: .zero)
        backgroundColor = HeatmapView.dynamic(light: 0xfcfcfb, dark: 0x1a1a19)
        contentMode = .redraw

        readout.font = .systemFont(ofSize: 11, weight: .medium)
        readout.textColor = .label
        readout.backgroundColor = HeatmapView.dynamic(light: 0xffffff, dark: 0x2c2c2a)
        readout.layer.cornerRadius = 4
        readout.layer.borderWidth = 0.5
        readout.layer.borderColor = UIColor.separator.cgColor
        readout.clipsToBounds = true
        readout.textAlignment = .center
        readout.isHidden = true
        addSubview(readout)

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap(_:))))
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // Re-reads every value (call when t changes).
    func reload() {
        values = []
        values.reserveCapacity(animator.columns * animator.rows)
        for row in 0..<animator.rows {
            for column in 0..<animator.columns {
                values.append(animator.rawValue(column: column, row: row))
            }
        }
        let present = values.compactMap { $0 }
        minValue = present.min() ?? 0
        maxValue = present.max() ?? 0
        updateReadout()
        setNeedsDisplay()
    }

    private var isDiverging: Bool { minValue < 0 && maxValue > 0 }

    private var rowLabelWidth: CGFloat {
        let widest = (0..<animator.rows).map {
            (animator.rowLabel($0) as NSString).size(withAttributes: [.font: HeatmapView.labelFont]).width
        }.max() ?? 0
        return min(ceil(widest) + 4, 56)
    }

    private var gridRect: CGRect {
        let insets = contentInsets
        let left = insets.left + rowLabelWidth
        let top = insets.top
        let bottom = bounds.height - insets.bottom - HeatmapView.legendHeight - HeatmapView.columnLabelHeight
        return CGRect(x: left, y: top, width: max(0, bounds.width - insets.right - left), height: max(0, bottom - top))
    }

    private func cellRect(column: Int, row: Int, in grid: CGRect) -> CGRect {
        let w = grid.width / CGFloat(animator.columns)
        let h = grid.height / CGFloat(animator.rows)
        // 1pt surface gap between cells once they're big enough to afford it
        let gap: CGFloat = min(w, h) >= 8 ? 1 : 0
        return CGRect(x: grid.minX + CGFloat(column) * w, y: grid.minY + CGFloat(row) * h, width: w, height: h)
            .insetBy(dx: gap / 2, dy: gap / 2)
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), animator.columns > 0, animator.rows > 0 else { return }
        let grid = gridRect
        guard grid.width > 0, grid.height > 0 else { return }
        let dark = traitCollection.userInterfaceStyle == .dark

        // Fractional cell edges otherwise antialias into faint seams on dense grids.
        context.saveGState()
        context.setShouldAntialias(false)
        for row in 0..<animator.rows {
            for column in 0..<animator.columns {
                guard let value = values[row * animator.columns + column] else { continue }
                context.setFillColor(color(for: value, dark: dark).cgColor)
                context.fill(cellRect(column: column, row: row, in: grid))
            }
        }
        context.restoreGState()

        if let selected = selectedCell {
            context.setStrokeColor(UIColor.label.cgColor)
            context.setLineWidth(2)
            context.stroke(cellRect(column: selected.column, row: selected.row, in: grid).insetBy(dx: -1, dy: -1))
        }

        drawAxisLabels(grid: grid)
        drawLegend(grid: grid, dark: dark)
    }

    // Sparse labels: as many as fit without overlapping.
    private func drawAxisLabels(grid: CGRect) {
        let attributes: [NSAttributedString.Key: Any] = [.font: HeatmapView.labelFont, .foregroundColor: UIColor.secondaryLabel]

        let rowHeight = grid.height / CGFloat(animator.rows)
        let rowStep = max(1, Int((12 / rowHeight).rounded(.up)))
        for row in stride(from: 0, to: animator.rows, by: rowStep) {
            let text = animator.rowLabel(row) as NSString
            let size = text.size(withAttributes: attributes)
            let y = grid.minY + (CGFloat(row) + 0.5) * rowHeight - size.height / 2
            text.draw(in: CGRect(x: grid.minX - rowLabelWidth, y: y, width: rowLabelWidth - 3, height: size.height), withAttributes: rightAligned(attributes))
        }

        let columnWidth = grid.width / CGFloat(animator.columns)
        let widest = (0..<animator.columns).map { (animator.columnLabel($0) as NSString).size(withAttributes: attributes).width }.max() ?? 0
        let columnStep = max(1, Int(((widest + 6) / columnWidth).rounded(.up)))
        for column in stride(from: 0, to: animator.columns, by: columnStep) {
            let text = animator.columnLabel(column) as NSString
            let size = text.size(withAttributes: attributes)
            let x = grid.minX + (CGFloat(column) + 0.5) * columnWidth - size.width / 2
            text.draw(at: CGPoint(x: x, y: grid.maxY + 1), withAttributes: attributes)
        }
    }

    private func drawLegend(grid: CGRect, dark: Bool) {
        let barWidth = min(140, grid.width)
        let bar = CGRect(x: grid.midX - barWidth / 2, y: grid.maxY + HeatmapView.columnLabelHeight + 2, width: barWidth, height: 6)
        let steps = 40
        for i in 0..<steps {
            let fraction = Double(i) / Double(steps - 1)
            color(for: minValue + fraction * (maxValue - minValue), dark: dark).setFill()
            UIRectFill(CGRect(x: bar.minX + bar.width * CGFloat(i) / CGFloat(steps), y: bar.minY,
                              width: bar.width / CGFloat(steps) + 0.5, height: bar.height))
        }

        let attributes: [NSAttributedString.Key: Any] = [.font: HeatmapView.labelFont, .foregroundColor: UIColor.secondaryLabel]
        let low = GraphAnimator.compactNumber(minValue) as NSString
        let high = GraphAnimator.compactNumber(maxValue) as NSString
        let labelY = bar.maxY + 1
        low.draw(at: CGPoint(x: bar.minX, y: labelY), withAttributes: attributes)
        let highSize = high.size(withAttributes: attributes)
        high.draw(at: CGPoint(x: bar.maxX - highSize.width, y: labelY), withAttributes: attributes)
        if isDiverging {
            let zero = "0" as NSString
            let zeroX = bar.minX + bar.width * CGFloat(-minValue / (maxValue - minValue))
            zero.draw(at: CGPoint(x: zeroX - zero.size(withAttributes: attributes).width / 2, y: labelY), withAttributes: attributes)
        }
    }

    private func rightAligned(_ attributes: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        var result = attributes
        result[.paragraphStyle] = style
        return result
    }

    // MARK: colour

    // Sequential blue 100 -> 700 (light mode: low recedes toward the light surface;
    // dark mode flips the anchor so low recedes toward the dark surface).
    private static let sequentialStops: [UInt32] = [0xcde2fb, 0x86b6ef, 0x3987e5, 0x1c5cab, 0x0d366b]
    // Diverging arms from the neutral midpoint outwards.
    private static let blueArmLight: [UInt32] = [0xf0efec, 0x9ec5f4, 0x3987e5, 0x184f95]
    private static let redArmLight: [UInt32] = [0xf0efec, 0xf2b0aa, 0xe34948, 0x9e2a2a]
    private static let blueArmDark: [UInt32] = [0x383835, 0x1c5cab, 0x3987e5, 0x9ec5f4]
    private static let redArmDark: [UInt32] = [0x383835, 0x8f2a2a, 0xe34948, 0xf2b0aa]

    private func color(for value: Double, dark: Bool) -> UIColor {
        if isDiverging {
            let extent = max(abs(minValue), abs(maxValue))
            let fraction = min(1, abs(value) / extent)
            let arm = value >= 0 ? (dark ? HeatmapView.blueArmDark : HeatmapView.blueArmLight)
                                 : (dark ? HeatmapView.redArmDark : HeatmapView.redArmLight)
            return HeatmapView.interpolate(arm, fraction)
        }
        let span = maxValue - minValue
        let fraction = span > 0 ? (value - minValue) / span : 0.5
        let stops = dark ? Array(HeatmapView.sequentialStops.reversed()) : HeatmapView.sequentialStops
        return HeatmapView.interpolate(stops, fraction)
    }

    private static func interpolate(_ stops: [UInt32], _ fraction: Double) -> UIColor {
        let position = max(0, min(1, fraction)) * Double(stops.count - 1)
        let i = min(Int(position), stops.count - 2)
        let f = CGFloat(position - Double(i))
        func channel(_ hex: UInt32, _ shift: UInt32) -> CGFloat { return CGFloat((hex >> shift) & 0xff) / 255 }
        let a = stops[i], b = stops[i + 1]
        return UIColor(red: channel(a, 16) + (channel(b, 16) - channel(a, 16)) * f,
                       green: channel(a, 8) + (channel(b, 8) - channel(a, 8)) * f,
                       blue: channel(a, 0) + (channel(b, 0) - channel(a, 0)) * f,
                       alpha: 1)
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> UIColor {
        return UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                           blue: CGFloat(hex & 0xff) / 255, alpha: 1)
        }
    }

    // MARK: tap to read

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: self)
        let grid = gridRect
        if grid.contains(point) {
            let column = min(animator.columns - 1, Int((point.x - grid.minX) / (grid.width / CGFloat(animator.columns))))
            let row = min(animator.rows - 1, Int((point.y - grid.minY) / (grid.height / CGFloat(animator.rows))))
            select(column: column, row: row)
        } else {
            select(column: nil, row: nil)
        }
    }

    // nil clears the selection.
    func select(column: Int?, row: Int?) {
        if let column = column, let row = row {
            selectedCell = (column, row)
        } else {
            selectedCell = nil
        }
        updateReadout()
        setNeedsDisplay()
    }

    private func updateReadout() {
        guard let cell = selectedCell, cell.column < animator.columns, cell.row < animator.rows else {
            readout.isHidden = true
            return
        }
        let names = animator.axisNames
        let value = values[cell.row * animator.columns + cell.column]
        let valueText = value.map { GraphAnimator.compactNumber($0) } ?? "—"
        readout.text = "  \(names.y) \(animator.rowLabel(cell.row)) · \(names.x) \(animator.columnLabel(cell.column)) · \(names.z) \(valueText)  "
        readout.isHidden = false
        setNeedsLayout()
    }

    // Tooltip-style: just above the tapped cell, or below it when there's no room.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let cell = selectedCell else { return }
        let size = readout.sizeThatFits(CGSize(width: bounds.width - 8, height: 20))
        let width = min(size.width, bounds.width - 8)
        let target = cellRect(column: cell.column, row: cell.row, in: gridRect)
        var y = target.minY - 24
        if y < contentInsets.top - 8 {
            y = target.maxY + 4
        }
        let x = min(max(4, target.midX - width / 2), bounds.width - 4 - width)
        readout.frame = CGRect(x: x, y: y, width: width, height: 20)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        readout.layer.borderColor = UIColor.separator.cgColor
        setNeedsDisplay()
    }
}

struct SceneKitGraphView: UIViewRepresentable {
    var functionExpression: String
    var animator: GraphAnimator? = nil
    var onDataGenerated: (([String: Float]) -> Void)?
    var selectedIndices: Set<String> = []

    final class Coordinator {
        let animator: GraphAnimator
        init(animator: GraphAnimator) {
            self.animator = animator
        }
    }

    func makeCoordinator() -> Coordinator {
        return Coordinator(animator: animator ?? GraphAnimator(expression: functionExpression))
    }

    func makeUIView(context: Context) -> SCNView {
            let animator = context.coordinator.animator
            let scnView = SCNView()
            scnView.scene = SCNScene()
            scnView.allowsCameraControl = true
            scnView.autoenablesDefaultLighting = true
            scnView.backgroundColor = .clear
            
            addAxes(to: scnView.scene!.rootNode, axes: animator.axes())
            
            var results: [String: Float] = [:]
            let geometry = animator.makeGeometry(results: &results)
            
            let material = SCNMaterial()
            material.diffuse.contents = UIColor.systemCyan.withAlphaComponent(0.8) // 少し透けさせる
            material.specular.contents = UIColor(white: 0.2, alpha: 0.8)
            material.isDoubleSided = true
            if animator.isScatter {
                // points have no meaningful normals to light
                material.lightingModel = .constant
                material.diffuse.contents = UIColor.systemOrange
            }
            geometry.materials = [material]
            
            let node = SCNNode(geometry: geometry)
            
            node.name = "GraphNode"
            
            scnView.scene?.rootNode.addChildNode(node)
            animator.graphNode = node
            
            DispatchQueue.main.async {
                self.onDataGenerated?(results)
            }
            
            return scnView
    }
    
    // 軸を追加するヘルパー関数
    private func addAxes(to rootNode: SCNNode, axes: GraphAxes) {
        let axisLength: Float = 10.0
        let radius: CGFloat = 0.02
        let tickLength: CGFloat = 0.025
        
        func createText(_ text: String, color: UIColor, pos: SCNVector3, size: CGFloat = 0.3) {
            let textGeo = SCNText(string: text, extrusionDepth: 0.01)
            textGeo.font = UIFont.boldSystemFont(ofSize: size)
            textGeo.firstMaterial?.diffuse.contents = color
            
            // 修正ポイント：テキストのバウンディングボックスを取得して中心を割り出す
            let (min, max) = textGeo.boundingBox
            let dx = (max.x - min.x) / 2.0
            let dy = (max.y - min.y) / 2.0
            
            let node = SCNNode(geometry: textGeo)
            // 中心を合わせるためにオフセットを引く
            node.pivot = SCNMatrix4MakeTranslation(min.x + dx, min.y + dy, 0)
            node.position = pos
            node.constraints = [SCNBillboardConstraint()]
            rootNode.addChildNode(node)
        }

        // Formulas: axes cross at the origin. Data: they run along the box's edges
        // (cross = -5) so they don't cut through the surface.
        let c = axes.cross

        // X軸 (赤)
        let xNode = SCNNode(geometry: SCNCylinder(radius: radius, height: CGFloat(axisLength)))
        xNode.geometry?.firstMaterial?.diffuse.contents = UIColor.red
        xNode.eulerAngles.z = Float.pi / 2
        xNode.position = SCNVector3(0, c, c)
        rootNode.addChildNode(xNode)
        createText(axes.names.x, color: .red, pos: SCNVector3(5.5, c, c), size: 0.5)

        // Z軸 (緑: 高さ) -> SceneKitのY方向
        let zNode = SCNNode(geometry: SCNCylinder(radius: radius, height: CGFloat(axisLength)))
        zNode.geometry?.firstMaterial?.diffuse.contents = UIColor.green
        zNode.position = SCNVector3(c, 0, c)
        rootNode.addChildNode(zNode)
        createText(axes.names.z, color: .green, pos: SCNVector3(c, 5.5, c), size: 0.5)

        // Y軸 (青: 奥行き) -> SceneKitのZ方向
        let yNode = SCNNode(geometry: SCNCylinder(radius: radius, height: CGFloat(axisLength)))
        yNode.geometry?.firstMaterial?.diffuse.contents = UIColor.blue
        yNode.eulerAngles.x = Float.pi / 2
        yNode.position = SCNVector3(c, c, 0)
        rootNode.addChildNode(yNode)
        createText(axes.names.y, color: .blue, pos: SCNVector3(c, c, 5.5), size: 0.5)

        // 目盛り
        for tick in axes.x {
            let xTick = SCNNode(geometry: SCNBox(width: CGFloat(tickLength), height: 0.2, length: 0.05, chamferRadius: 0))
            xTick.position = SCNVector3(tick.position, c, c)
            rootNode.addChildNode(xTick)
            createText(tick.label, color: .red, pos: SCNVector3(tick.position, c - 0.4, c))
        }

        // Z軸 (高さ)
        for tick in axes.z {
            let zTick = SCNNode(geometry: SCNBox(width: 0.2, height: CGFloat(tickLength), length: 0.05, chamferRadius: 0))
            zTick.position = SCNVector3(c, tick.position, c)
            rootNode.addChildNode(zTick)
            createText(tick.label, color: .green, pos: SCNVector3(c - 0.6, tick.position, c))
        }

        // Y軸 (奥行き)
        for tick in axes.y {
            let yTick = SCNNode(geometry: SCNBox(width: 0.05, height: 0.2, length: CGFloat(tickLength), chamferRadius: 0))
            yTick.position = SCNVector3(c, c, tick.position)
            rootNode.addChildNode(yTick)
            createText(tick.label, color: .blue, pos: SCNVector3(c, c - 0.4, tick.position))
        }
    }
    
    // Selection dots live in GraphAnimator so they can follow the surface as t moves.
    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.animator.selectedIndices = selectedIndices
    }

}

struct ContentView: View {
    @State var functionExpression: String = "sin(xf) * cos(yf)"
        @State private var results: [String: Float] = [:]

        var body: some View {
            SceneKitGraphView(
                functionExpression: functionExpression,
                onDataGenerated: { data in
                    self.results = data
                }
            )
            .edgesIgnoringSafeArea(.all)
        }
}


class PlaygroundViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate,UITextFieldDelegate,UITextViewDelegate,MFMailComposeViewControllerDelegate,UICollectionViewDelegateFlowLayout,UIDocumentPickerDelegate,UIGestureRecognizerDelegate{
    
    var hostingController: UIHostingController<SceneKitGraphView>?
    var graphAnimator: GraphAnimator?
    var graphExpression: String?
    weak var graphPlayButton: UIButton?
    weak var graphTimeSlider: UISlider?
    weak var graphTimeLabel: UILabel?
    weak var graphHeatmapView: HeatmapView?
    weak var graphModeButton: UIButton?
    var selectedStrings: Set<String> = []

    var idx:Int?
//    @IBOutlet weak var bannerview: GADBannerView!
    @IBOutlet weak var menuButton: UIButton!
    @IBOutlet weak var fileTitle: UILabel!
    
    @IBOutlet weak var FileCollectionView: UICollectionView!
    var KEYBOARDLOCATION:CGFloat = 0.0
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
    
    var selection_bool = false
    
    
    @IBOutlet weak var label: UILabel!
    
    @IBOutlet weak var myCollectionView: UICollectionView!
    
    
    var customview2 :Customview3!
    var Fview :formatview!
    var datainputview :Datainputview!
    let speechInputHelper = SpeechInputHelper()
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
    
    //User feedback
    var selectingColor = "black"
    var selectingSize = 10
    var selectingBgColor = "white"
    
    //isExcelFile?
    var isExcel = false
    var isCSV = false
    var isMail = false
//    var sheetIdx = 0
    
    //RangeSelection reset at the start
    var tempRangeSelected = [IndexPath]()
    
    //
    var localFileName = [String]()
    var currentFileNameCollectionViewIdx = IndexPath(item: 0, section: 0)
    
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
            
            
            if rowsize < 1{
                rowsize = 1
            }
            
            
            
            ROWSIZE = rowsize
            
            
            appd.numberofRow = rowsize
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
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        //something went wrong maybe fix it in future..maybe
        if location.count != textsize.count{
            textsize.removeAll()
            bgcolor.removeAll()
            tcolor.removeAll()
            for _ in 0..<location.count{
                textsize.append(String(selectingSize))
                bgcolor.append(selectingBgColor)
                tcolor.append(selectingColor)
            }
        }
        
        //Render
        if collectionView === myCollectionView{
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: reuseIdentifierP, for: indexPath) as! CustomCollectionViewCell
            
            
            cell.label2?.lineBreakMode = .byWordWrapping // or NSLineBreakMode.ByWordWrapping
            cell.label2?.numberOfLines = 0
            // Playground keeps one uniform font size across all cells, so
            // (unlike ViewController/FileFillViewController) auto-shrinking
            // is disabled here -- overflowing single-line text truncates
            // instead of shrinking its font.
            cell.label2?.adjustsFontSizeToFitWidth = false
            cell.layer.borderWidth = 0.0
            cell.backgroundColor = UIColor.white
            cell.layer.borderColor = UIColor.white.cgColor
            cell.label2?.layer.borderColor = UIColor.white.cgColor
            cell.label2?.layer.borderWidth = 0.0
            
            removePanGestureRecognizerFromCell(cell)
            
            //content
            if location.contains(String(indexPath.item)+","+String(indexPath.section)){
                
                let i = location.index(of: String(indexPath.item)+","+String(indexPath.section))
                
                //cell.label2?.text = content[i!].replacingOccurrences(of: "\"\"", with: "\n")
                let notFunc = content[i!]//.replacingOccurrences(of: "\"\"", with: "\n").replacingOccurrences(of: "\n", with: "\n")
                if f_location.contains(String(indexPath.item)+","+String(indexPath.section)){
                    let idx = f_location.index(of: String(indexPath.item)+","+String(indexPath.section))
                    if f_calculated.count-1 < idx!{
                        cell.label2?.text = "error"
                    }else{
                        cell.label2?.text = f_calculated[idx!]
                    }
                    let fl: CGFloat = CGFloat((textsize[i!] as NSString).doubleValue)
                    cell.label2?.font = UIFont.italicSystemFont(ofSize: fl)
                    //                tcolor[i!] = "gray"
                    cell.label2?.textAlignment = .right
                    
                }else if Double(notFunc) != nil {
                    cell.label2?.text = notFunc
                    let fl: CGFloat = CGFloat((textsize[i!] as NSString).doubleValue)
                    cell.label2?.font = UIFont.systemFont(ofSize: fl)
                    cell.label2?.textAlignment = .right
                }else{
                    cell.label2?.text = notFunc
                    let fl: CGFloat = CGFloat((textsize[i!] as NSString).doubleValue)
                    cell.label2?.font = UIFont.systemFont(ofSize: fl)
                    cell.label2?.textAlignment = .left
                }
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

            #if !targetEnvironment(macCatalyst)
            if selection_bool {
                //number or fx only
                let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePanGesture(_:)))
                cell.addGestureRecognizer(panGesture)
            }
            #else
            let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePanGesture(_:)))
            cell.addGestureRecognizer(panGesture)
            #endif
        
            
            
            //Border
            cell.layer.borderWidth = 0.3
            cell.layer.borderColor = UIColor.lightGray.cgColor
            cell.label2?.layer.borderWidth = 0.0
            cell.label2?.layer.borderColor = nil
            
            if cursor == (String(indexPath.item)+","+String(indexPath.section)) {
                cell.label2?.layer.borderColor = UIColor(red: 255/255, green: 0/255, blue: 51/255, alpha: 1).cgColor
                cell.label2?.layer.borderWidth = 3.0
            }else if(changeaffected.contains(String(indexPath.item)+","+String(indexPath.section))){
                    
                cell.label2?.layer.borderColor = UIColor(red: 255/255, green: 0/255, blue: 51/255, alpha: 1).cgColor
                cell.label2?.layer.borderWidth = 3.0
            }
            else{
                // Matches the same fix in ViewController.swift: this 0.5pt orange
                // "not selected" indicator, drawn on every non-cursor cell,
                // blended with the cell's own gray grid border into a muddy
                // gold/yellow line rather than reading as two separate lines.
                cell.label2?.layer.borderWidth = 0
            }
            
            
            //BG
            cell.label2?.backgroundColor  = UIColor.white
            if location.contains(String(indexPath.item)+","+String(indexPath.section)){
                let i = location.index(of: String(indexPath.item)+","+String(indexPath.section))
                
                if bgcolor[i!].count > 0 {
                    
                    switch bgcolor[i!] {
                    case "green":
                        cell.label2?.backgroundColor  = UIColor(red: 0/255, green: 102/255, blue: 0/255, alpha: 1)
                        
                    case "water":
                        cell.label2?.backgroundColor  = UIColor(red: 0/255, green: 255/255, blue: 255/255, alpha: 1)
                        
                    case "yellow":
                        cell.label2?.backgroundColor = UIColor(red: 255/255, green: 255/255, blue: 0/255, alpha: 1)
                        
                    case "orange":
                        cell.label2?.backgroundColor = UIColor(red: 255/255, green: 102/255, blue: 0/255, alpha: 1)
                        
                    case "lightGray":
                        cell.label2?.backgroundColor  = UIColor.lightGray
                        
                    case "magenta":
                        cell.label2?.backgroundColor = UIColor(red: 255/255, green: 0/255, blue: 255/255, alpha: 1)
                        
                    case "blue":
                        cell.label2?.backgroundColor  = UIColor(red: 51/255, green: 153/255, blue: 255/255, alpha: 1)
                        
                    case "red":
                        cell.label2?.backgroundColor  = UIColor(red: 255/255, green: 0/255, blue: 0/255, alpha: 1)
                        
                    case "brown":
                        cell.label2?.backgroundColor  = UIColor(red: 102/255, green: 61/255, blue: 0/255, alpha: 1)
                        
                    case "purple":
                        cell.label2?.backgroundColor  = UIColor(red: 40/255, green: 0/255, blue: 100/255, alpha: 1)
                        
                    case "gray":
                        cell.label2?.backgroundColor = UIColor.gray
                        
                    case "white":
                        cell.label2?.backgroundColor  = UIColor.white
                        
                    default:
                        cell.label2?.backgroundColor  = UIColor.white
                        
                    }
                }
                
                if tcolor[i!].count > 0{
                    
                    //textcolor
                    switch tcolor[i!] {
                    case "green":
                        cell.label2?.textColor  = UIColor(red: 0/255, green: 102/255, blue: 0/255, alpha: 1)
                        
                    case "water":
                        cell.label2?.textColor  = UIColor(red: 0/255, green: 255/255, blue: 255/255, alpha: 1)
                        
                    case "yellow":
                        cell.label2?.textColor = UIColor(red: 255/255, green: 255/255, blue: 0/255, alpha: 1)
                        
                    case "orange":
                        cell.label2?.textColor = UIColor(red: 255/255, green: 102/255, blue: 0/255, alpha: 1)
                        
                    case "lightGray":
                        cell.label2?.textColor   = UIColor.lightGray
                        
                    case "magenta":
                        cell.label2?.textColor = UIColor(red: 255/255, green: 0/255, blue: 255/255, alpha: 1)
                        
                    case "blue":
                        cell.label2?.textColor  = UIColor(red: 51/255, green: 153/255, blue: 255/255, alpha: 1)
                        
                    case "red":
                        cell.label2?.textColor   = UIColor(red: 255/255, green: 0/255, blue: 0/255, alpha: 1)
                        
                    case "brown":
                        cell.label2?.textColor  = UIColor(red: 102/255, green: 61/255, blue: 0/255, alpha: 1)
                        
                    case "purple":
                        cell.label2?.textColor  = UIColor(red: 40/255, green: 0/255, blue: 100/255, alpha: 1)
                        
                    case "gray":
                        cell.label2?.textColor = UIColor.gray
                        
                    case "white":
                        cell.label2?.textColor  = UIColor.white
                    default:
                        cell.label2?.textColor  = UIColor.black
                        
                    }
                    
                }
                
            }else{
                cell.label2?.backgroundColor = UIColor.white
                cell.label2?.textColor = UIColor.black
                
                if indexPath.item == 0{
                    
                    if indexPath.section > 0{
                        cell.label2?.text = String(indexPath.section)
                        rowinNumber.append("r" + String(indexPath.section))
                    }
                    
                    cell.label2?.backgroundColor = UIColor.lightGray//UIColor(red: 144/255, green: 238/255, blue: 144/255, alpha: 1.0)
                    cell.label2?.layer.borderColor = UIColor.white.cgColor
                    cell.label2?.layer.borderWidth = 0.7
                    cell.setBorder(width: 0.8, color: UIColor.lightGray, sides: .bottom)
                    cell.label2?.textColor = UIColor.black
                    cell.label2?.textAlignment = .center
                    // The row-number/column-letter columns share INDEX_WIDTH/
                    // INDEX_HEIGHT, which can shrink well below what a fixed
                    // font size needs for 2-3 digit row numbers -- shrink the
                    // text to fit instead of clipping it (matches ViewController.swift).
                    cell.label2?.adjustsFontSizeToFitWidth = true
                    cell.label2?.minimumScaleFactor = 0.4
                    cell.label2?.numberOfLines = 1
                }else if indexPath.section == 0{



                    if indexPath.item > 0{//0,0 == greyzone
                        cell.label2?.text = getExcelColumnName(columnNumber: indexPath.item)//ABCDE...
                        columninNumber.append(getExcelColumnName(columnNumber: indexPath.item))
                    }

                    cell.label2?.layer.borderColor = UIColor.white.cgColor
                    cell.label2?.layer.borderWidth = 0.7
                    cell.label2?.backgroundColor = UIColor.lightGray//UIColor(red: 144/255, green: 238/255, blue: 144/255, alpha: 1.0)
                    cell.label2?.textColor = UIColor.black
                    cell.label2?.textAlignment = .center
                    cell.label2?.adjustsFontSizeToFitWidth = true
                    cell.label2?.minimumScaleFactor = 0.4
                    cell.label2?.numberOfLines = 1
                }else{
                    //normal cells
                    cell.label2?.backgroundColor = UIColor.white
                    cell.label2?.textColor = UIColor.black
                }
            }
            
            //http://stackoverflow.com/questions/29381994/swift-check-string-for-nil-empty
            //http://qiita.com/satomyumi/items/b0d071cc906574086ac4
            
            //print("width size",cell.frame.width)
            let predifinedIds = [31]
            let ipstr = String(indexPath.section) + "," + String(indexPath.row)
            let styleId = appd.excelStyleLocation.firstIndex(of: ipstr)
            if (styleId != nil && (appd.excelStyleIdx[styleId!] != -1) && appd.cellXfs.count != 0 && appd.numFmtIds.count != 0 && appd.numFmts.count != 0 && appd.excelStyleIdx.count != 0){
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
                            dateFormatter.dateFormat = "d"
                            
                            // Convert Date to String
                            let dateString = dateFormatter.string(from: date)
                            cell.label2.text = dateString
                        }
                    }
                    
                }
                // Playground mode is a blank, xlsx-style-free canvas -- this whole
                // borderId-driven block (and the width:0.5 lightGray fallback below)
                // used to draw a grid border on every cell by default. Removed: no
                // border should ever be drawn here except the cursor/selection one
                // set further up in this method.
                _ = borderId
            }
            
            return cell
            
        }else{
            //sheet cell
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cellTabP", for: indexPath) as! FileCollectionViewCell
            let title = localFileNames[indexPath.item]
            cell.FileLabel.text = title
            
            if isExcel && currentFileNameCollectionViewIdx != IndexPath() && indexPath.item == currentFileNameCollectionViewIdx.item{
                cell.FileLabel.backgroundColor = UIColor.lightGray
                cell.FileLabel.textColor = UIColor.white
                return cell
            }
            
            //if !isExcel && indexPath.item == selectedSheet {
            if !isExcel && indexPath.item == selectedSheet {
                cell.FileLabel.backgroundColor = UIColor.lightGray
                cell.FileLabel.textColor = UIColor.white
                return cell
            }

            cell.FileLabel.backgroundColor = UIColor.white
            cell.FileLabel.textColor = UIColor(red: 0/255, green: 122/255, blue: 255/255, alpha: 1)
            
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
    
    
    //Hiding Keyboard
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if(text == "\n") {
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
            
            
            let locationIdx = location.firstIndex(of: cursor)
            if locationIdx != nil && content[locationIdx!] != ""{
                datainputview.stringbox.text = content[locationIdx!]
            }
            
            DispatchQueue.main.async {
                let appd = UIApplication.shared.delegate as! AppDelegate
           
              
                    
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        self.csvSheetLoad(){
                            if self.myCollectionView.collectionViewLayout is CustomCollectionViewLayout {
                                self.myCollectionView.collectionViewLayout.invalidateLayout()
                                self.myCollectionView.reloadData()
                                
                                self.myCollectionView.selectItem(at: self.currentindex,
                                                                 animated: true,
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
        if collectionView === myCollectionView{
            //reset change history
            currentindex = indexPath
            cursor = String(currentindex!.item)+","+String(currentindex!.section)
            
            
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
                    //do nothing
                    //settingCellSelected  = true
                    //numberviewopen()
                    
                }else{
                    //version 1.3.6 csv mode only not in excel file viewer mode
                    //if !isExcel && !settingCellSelected{
                    if !settingCellSelected{
                        if datainputview == nil{
                            //if there's not
                            opendatainputview()
                        
                        }
                        let locationIdx = location.firstIndex(of: cursor)
                        if (locationIdx != nil) && datainputview != nil {
                            datainputview.stringbox.text = content[locationIdx!]
                        }
                        if (locationIdx == nil && datainputview != nil){
                            datainputview.stringbox.text = ""
                        }
                        DispatchQueue.main.async() {
                            let appd = UIApplication.shared.delegate as! AppDelegate
                            appd.collectionViewCellSizeChanged = 1
                            self.myCollectionView.collectionViewLayout.invalidateLayout()
                            self.myCollectionView.reloadData()
                        }
                    }
                }
            
        }else{
            //FileNameCollectionview Change Page
            //sheet cell get touched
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
                self.createxlsxSheet()
            })

            alert.addAction(UIAlertAction(title: msgDup, style: .default) { _ in
                self.excelCopySheet()
            })

            alert.addAction(UIAlertAction(title: msgDel, style: .destructive) { _ in
                self.deletexlsxSheet()
            })

            alert.addAction(UIAlertAction(title: msgRen, style: .default) { _ in
                self.excelChangeSheetName()
            })

            alert.addAction(UIAlertAction(title: msgCancel, style: .cancel))
            
            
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
            self.currentFileNameCollectionViewIdx = indexPath
            let sheetIdx = Int(appd.sheetNameIds[indexPath.item])
            print(self.currentFileNameCollectionViewIdx.item)

            DispatchQueue.main.async {
                self.loadExcelSheet(idx:Int(appd.sheetNameIds[indexPath.item])! ){
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                        self.present(alert, animated: true)
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                }

            }
      
        }
    }
    
    func loadExcelSheet(idx: Int, completion: (() -> Void)? = nil) {
        do {
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            if appd.imported_xlsx_file_path == "" {
                self.isExcel = false
            }
            
            if appd.imported_xlsx_file_path != "" {
                print("yourExcelfile",appd.imported_xlsx_file_path)
                let ehp = ExcelHelper()
                ehp.readExcel2(path: appd.imported_xlsx_file_path, wsIndex: idx)
                // Playground mode is meant to be a plain, xlsx-style-free canvas,
                // but CustomCollectionViewLayout (shared with the main
                // ViewController) renders merged cells purely from
                // appd.diff_start_index/diff_end_index, which readExcel2 just
                // repopulated from the real file with no notion of which view
                // controller is asking -- clear them so playground mode never
                // shows merged cells.
                appd.diff_start_index.removeAll()
                appd.diff_end_index.removeAll()
                // Do any additional setup after loading the view.
                let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
                let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                //let url = serviceInstance.testSandBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path)
                let notUsed = serviceInstance.testReadXMLSandBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path)

                self.isExcel = true
            }
            
            //checkSheet
            isExcelSheetData(sheetIdx: idx)
            initSheetData()
            fontcolorClass2.storeValues(rl:location,rc:content,rsize:ROWSIZE,csize:COLUMNSIZE)
            initExcelLocation()
            
            
            localFileNames = appd.sheetNames //sheet1,sheet2
            FileCollectionView.reloadData()
            
            
            
            
            
            for idx in 0..<COLUMNSIZE {
                let letters = getExcelColumnName(columnNumber: idx)
                columnNames.append(letters)
            }
            
            //Finally calculate
            calculatormode_update_main()
            completion?()
            
        }catch {
            print(error)
        }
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
                if Double(SCREENSIZE2) != nil && Double(KEYBOARDLOCATION) != nil &&  SCREENSIZE2 > 0 &&  KEYBOARDLOCATION > 0 && Int(SCREENSIZE2 - KEYBOARDLOCATION - 60.0) > 0 {
                    // The result is an integer and greater than 0
                    datainputview = Datainputview(frame: CGRect(x:0,y:Int(SCREENSIZE2 - KEYBOARDLOCATION - 60.0), width: 360,height: 60))

                } else {
                    datainputview = Datainputview(frame: CGRect(x:0,y:200, width: 360,height: 60))
                }



                datainputview.downArrow.addTarget(self, action: #selector(imoveDown), for: UIControl.Event.touchUpInside)
                datainputview.rightArrow.addTarget(self, action: #selector(imoveRight), for: UIControl.Event.touchUpInside)
                datainputview.handWritingInputButton.addTarget(self, action: #selector(hwAction), for: UIControl.Event.touchUpInside)
                // Disabled here (not wired to speechAction) -- this
                // controller's speech feature never got the round of fixes
                // ViewController's did (threading race, decoupling from
                // datainputview, the speechView panel, etc.), so it's turned
                // off rather than left reachable in a known-buggier state.
                datainputview.speechButton.isEnabled = false
                
                break
            case .pad:
                
                // It's an iPad
                datainputview = Datainputview(frame: CGRect(x:Int(60),y:Int(SCREENSIZE2 - KEYBOARDLOCATION - 160.0), width: 642,height: 160))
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
            
                datainputview.piButton.addTarget(self, action: #selector(piAction), for: UIControl.Event.touchUpInside)
               
                datainputview.plusButton.addTarget(self, action: #selector(plusmarkAction), for: UIControl.Event.touchUpInside)
                datainputview.crossButton.addTarget(self, action: #selector(crossAction), for: UIControl.Event.touchUpInside)
                datainputview.openBraceButton.addTarget(self, action: #selector(openBraceAction), for: UIControl.Event.touchUpInside)
                datainputview.closeBraceButton.addTarget(self, action: #selector(closeBraceAction), for: UIControl.Event.touchUpInside)
                datainputview.commaButton.addTarget(self, action: #selector(commaAction), for: UIControl.Event.touchUpInside)
                datainputview.colonButton.addTarget(self, action: #selector(colonAction), for: UIControl.Event.touchUpInside)
                
            
                datainputview.handWritingInputButton.addTarget(self, action: #selector(hwAction), for: UIControl.Event.touchUpInside)
                // Disabled here (not wired to speechAction) -- this
                // controller's speech feature never got the round of fixes
                // ViewController's did (threading race, decoupling from
                // datainputview, the speechView panel, etc.), so it's turned
                // off rather than left reachable in a known-buggier state.
                datainputview.speechButton.isEnabled = false
                
                let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
                datainputview.addGestureRecognizer(panGesture)
                datainputview.isUserInteractionEnabled = true
                
                break
            case .unspecified:
                // Uh, oh! What could it be?
                if Double(SCREENSIZE2) != nil && Double(KEYBOARDLOCATION) != nil &&  SCREENSIZE2 > 0 &&  KEYBOARDLOCATION > 0 && Int(SCREENSIZE2 - KEYBOARDLOCATION - 60.0) > 0 {
                    // The result is an integer and greater than 0
                    datainputview = Datainputview(frame: CGRect(x:0,y:Int(SCREENSIZE2 - KEYBOARDLOCATION - 60.0), width: 360,height: 60))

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
        
        datainputview.okbutton.addTarget(self, action: #selector(PlaygroundViewController.terminate), for: UIControl.Event.touchUpInside)
        
        datainputview.returnbutton.addTarget(self, action: #selector(PlaygroundViewController.restore), for: UIControl.Event.touchUpInside)
        
//        datainputview.copyButton.addTarget(self, action: #selector(PlaygroundViewController.copyText), for: UIControl.Event.touchUpInside)
        
//        datainputview.fontbutton.addTarget(self, action: #selector(endterDelete), for: UIControl.Event.touchUpInside)
        
        //give user a hint
        datainputview.getValuesButton.addTarget(self, action: #selector(showHint), for: UIControl.Event.touchUpInside)
        
//        datainputview.getRefButton.addTarget(self, action: #selector(getRef), for: UIControl.Event.touchUpInside)
        
        datainputview.stringbox.becomeFirstResponder()
        
        let locationstr = (NSLocale.preferredLanguages[0] as String?)!
//        if locationstr.contains("ja"){
//            datainputview.fontbutton.setTitle("消去", for: .normal)
//        }else if locationstr.contains("fr"){
//            datainputview.fontbutton.setTitle("supprimer", for: .normal)
//        }else if locationstr.contains("zh"){
//            datainputview.fontbutton.setTitle("删除", for: .normal)
//        }else if locationstr.contains("de"){
//            datainputview.fontbutton.setTitle("Löschen", for: .normal)
//        }else if locationstr.contains("it"){
//            datainputview.fontbutton.setTitle("Cancellare", for: .normal)
//        }else if locationstr.contains("ru"){
//            datainputview.fontbutton.setTitle("удалить", for: .normal)
//        }else if locationstr.contains("es"){
//            datainputview.fontbutton.setTitle("borrar", for: .normal)
//        }else if locationstr == "sv"{
//            datainputview.fontbutton.setTitle("radera", for: .normal)
//        }else{
//            datainputview.fontbutton.setTitle("Delete", for: .normal)
//        }
        
        
        if sum_str.count > 0 {
            datainputview.stringbox.text = sum_str
            sum_str = ""
        }
        
        self.view.addSubview(datainputview)
        
        
        //http://studyswift.blogspot.jp/2015/01/showhide-keyboard-while-using.html
        //https://stackoverflow.com/questions/46375700/programmatically-create-touchupinside-event-for-uitextfield
        
        
        
    }
    
    //https://stackoverflow.com/questions/30937342/check-if-a-subview-is-in-a-view-using-swift
    @objc func showHint(){
        if Hintview != nil{
            if self.view.subviews.contains(Hintview){
                Hintview.removeFromSuperview()
            }else{
                Hintview = Hint(frame: CGRect(x:Int(15),y:Int(50), width: 300,height: 413))
                Hintview.hintCloseButton.addTarget(self, action: #selector(PlaygroundViewController.closeHview), for: UIControl.Event.touchUpInside)
                
                self.view.addSubview(Hintview)
            }
        }else{
            Hintview = Hint(frame: CGRect(x:Int(15),y:Int(50), width: 300,height: 413))
            Hintview.hintCloseButton.addTarget(self, action: #selector(PlaygroundViewController.closeHview), for: UIControl.Event.touchUpInside)
            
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
    
    
    @objc func endterDelete(){
        
        if pastemode == false {
            pastemode = true
            
            datainputview.fontbutton.setTitleColor(UIColor.red, for: .normal)
        }else if pastemode == true {
            pastemode = false
            
            datainputview.fontbutton.setTitleColor(UIColor.white, for: .normal)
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
        selection_bool = false
        myCollectionView.reloadData()
        self.customview2.removeFromSuperview()
    }
    
    @objc func backRS(_ sender:UIButton)
    {
        selection_bool = false
        myCollectionView.reloadData()
        self.rsview.removeFromSuperview()
    }
    
    @objc func backRS2()
    {
        selection_bool = false
        myCollectionView.reloadData()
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
    
    
    
    @objc func localload(_ sender:UIButton)
    {
        
        location.removeAll()
        content.removeAll()
        
        //Font location
        //        bglocation.removeAll()
        //        tlocation.removeAll()
        //        sizelocation.removeAll()
        
        
        tcolor.removeAll()
        textsize.removeAll()
        bgcolor.removeAll()
        
        
        self.customview2.removeFromSuperview()
        
        performSegue(withIdentifier: "previousData", sender: nil)
        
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
        
        
        let alert = UIAlertController(title: "Alert", message: message, preferredStyle: .alert)
        
        
        alert.addAction(UIAlertAction(title: yes, style: .default, handler: { action in
            //reset all
            self.location.removeAll()
            self.content.removeAll()
            self.bgcolor.removeAll()
            self.cursor = String()
            self.tcolor.removeAll()
            self.textsize.removeAll()
            
            let domain = Bundle.main.bundleIdentifier!
            UserDefaults.standard.removePersistentDomain(forName: domain)
            UserDefaults.standard.synchronize()
            
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            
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
        
        
        let alert = UIAlertController(title: "Alert", message: message, preferredStyle: .alert)
        
        
        alert.addAction(UIAlertAction(title: yes, style: .default, handler: { action in
            //reset all
            self.location.removeAll()
            self.content.removeAll()
            self.bgcolor.removeAll()
            self.cursor = String()
            self.tcolor.removeAll()
            self.textsize.removeAll()
            
            
            let domain = Bundle.main.bundleIdentifier!
            UserDefaults.standard.removePersistentDomain(forName: domain)
            UserDefaults.standard.synchronize()
            
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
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
            appd.imported_xlsx_file_path = ""
            appd.imported_xlsx_file_path = ""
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
      
        self.saveAsLocalJson(filename: "csv_sheet1")
        // Present the target view controller after LoadingFileController's view has appeared
        DispatchQueue.main.async {
            self.present(targetViewController, animated: true, completion: nil)
        }
        
    }
    
    @objc func resetStyle(_ sender:UIButton){
        
        var message = "Current cell styles will be lost. Is that alright?"
        var yes = "OK"
        var no = "No"
        let locationstr = (NSLocale.preferredLanguages[0] as String?)!
        
        if locationstr.contains( "ja")
        {
            message = "現在のセルスタイルは失われます。それは大丈夫ですか？"
            yes = "はい"
            no = "いいえ"
        }else if locationstr.contains( "fr")
        {
            message = "Les styles de cellule actuels seront perdus. C'est bien?"
            yes = "oui"
            no = "non"
        }else if locationstr.contains( "zh"){
            
            message = "当前的单元格样式将丢失。这样好吗？"
            yes = "是"
            no = "否"
        }else if locationstr.contains( "de")
        {
            
            message = "Aktuelle Zellstile gehen verloren. Ist das richtig?"
            yes = "ja"
            no = "nein"
        }else if locationstr.contains( "it")
        {
            
            message = "Gli stili di cella correnti andranno persi. Va bene?"
            yes = "si"
            no = "no"
        }else if locationstr.contains( "ru")
        {
            
            message = "Текущие стили ячеек будут потеряны. Все в порядке?"
            yes = "да"
            no = "нет"
        }else if locationstr.contains("sv")
        {
            message = "Nuvarande cellstilar kommer att gå förlorade. Är det okej?"
            yes = "ja"
            no = "nej"
        }else if locationstr.contains("da")
        {
            message = "Nuværende celleformater vil gå tabt. Er det okay?"
            yes = "ja"
            no = "nej"
        }else if locationstr.contains("ar")
        {
            message = "ستفقد أنماط الخلية الحالية. هل هذا جيد؟"
            yes = "نعم"
            no = "لا"
            
        }else if locationstr.contains("es")
        {
            message = "Se perderán los estilos de celda actuales. ¿Está eso bien?"
            yes = "si"
            no = "no"
        }else{
            
        }
        
        
        let alert = UIAlertController(title: "Alert", message: message, preferredStyle: .alert)
        
        
        alert.addAction(UIAlertAction(title: yes, style: .default, handler: { action in
            //reset all
            
            self.bgcolor.removeAll()
            self.cursor = String()
            self.tcolor.removeAll()
            self.textsize.removeAll()
            
            
            switch UIDevice.current.userInterfaceIdiom {
            case .pad:
                for _ in 0..<self.content.count{
                    self.textsize.append(String(self.selectingSize))
                    self.bgcolor.append(self.selectingBgColor)
                    self.tcolor.append(self.selectingColor)
                }
                break
                
            default:
                for _ in 0..<self.content.count{
                    self.textsize.append(String(self.selectingSize))
                    self.bgcolor.append(self.selectingBgColor)
                    self.tcolor.append(self.selectingColor)
                }
                break
            }
            
            
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            appd.cswLocation.removeAll()
            appd.cshLocation.removeAll()
            appd.customSizedWidth.removeAll()
            appd.customSizedHeight.removeAll()
            
            let r2 = UserDefaults.standard
            r2.set(appd.customSizedWidth, forKey: "NEW_CELL_WIDTH")
            r2.synchronize()
            
            let r3 = UserDefaults.standard
            r3.set(appd.cswLocation, forKey: "NEW_CELL_WIDTH_LOCATION")
            r3.synchronize()
            
            let r1 = UserDefaults.standard
            r1.set(appd.customSizedHeight, forKey: "NEW_CELL_HEIGHT")
            r1.synchronize()
            
            let r4 = UserDefaults.standard
            r4.set(appd.cshLocation, forKey: "NEW_CELL_HEIGHT_LOCATION")
            r4.synchronize()
            
            //if self.selectedSheet >= 0{
                self.saveAsLocalJson(filename: "csv_sheet1")
            //}
            
            DispatchQueue.main.async() {
                appd.collectionViewCellSizeChanged = 1
                self.myCollectionView.collectionViewLayout.invalidateLayout()
                self.myCollectionView.reloadData()
                appd.collectionViewCellSizeChanged = 0
            }

            self.customview2.removeFromSuperview()

        }))
        alert.addAction(UIAlertAction(title: no, style: .default, handler: nil))
        
        self.present(alert, animated: true)
        
        
        
        self.customview2.removeFromSuperview()
        
    }
    
    
    override func viewDidLoad() {
        hiddenTextField.becomeFirstResponder()
        myCollectionView.layer.borderWidth = 1.0
        myCollectionView.layer.borderColor = UIColor.gray.cgColor
        
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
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
        
        isCSV = true
        
        if appd.imported_xlsx_file_path == "" && isCSV == false{
            let pathDirectory = getRootDocumentsDirectory()
            let filePath = pathDirectory.appendingPathComponent("importedExcel").appendingPathComponent("initialXLSX.xlsx")
            let fileExists = FileManager.default.fileExists(atPath: filePath.path)
            isExcel = true
            if fileExists{
                appd.imported_xlsx_file_path=filePath.path
                let icc = iCloudViewController()
                icc.readExcel(path: filePath.path)
                
            }
            if !fileExists {
                print("File doesn't exist at path: \(filePath.path)")
                //loadinitialXLSX so it's reading from actual file
                if let filePath2 = Bundle.main.path(forResource: "initialXLSX", ofType: "xlsx"){
                    do {
                        let icc = iCloudViewController()
                        icc.loadInitialXLSX(url: URL(fileURLWithPath: filePath2))
                        //                    appd.imported_xlsx_file_path=filePath.path
                        //                    icc.readExcel(path: filePath.path)
                    } catch {
                        print("Error reading file: \(error)")
                    }
                }
            }
        }
        
        //checkSheet
        let initialIdx = "-1" //appd.sheetNameIds.first ?? "-1"
        isExcelSheetData(sheetIdx: Int(initialIdx)!)

        // Playground mode is meant to be a blank canvas, not a copy of whatever
        // was last on screen -- isExcelSheetData(-1) reads "csv_sheet1", which
        // the main ViewController keeps in sync with its live editing session
        // (saveAsLocalJson gets called after nearly every edit there), so
        // without this, playground mode opened with that content already filled
        // in. Clear before initSheetData/storeValues/initExcelLocation run, so
        // every downstream lookup they build is derived from the empty arrays
        // rather than the just-loaded real content.
        content.removeAll()
        location.removeAll()

        initSheetData()
        fontcolorClass2.storeValues(rl:location,rc:content,rsize:ROWSIZE,csize:COLUMNSIZE)
        initExcelLocation()

        // Playground mode is meant to be a plain, xlsx-style-free canvas, but
        // CustomCollectionViewLayout (shared with the main ViewController)
        // renders merged cells purely from appd.diff_start_index/diff_end_index
        // -- this viewDidLoad never re-parses the file, so those arrays just
        // carry over unchanged from whatever the main ViewController last set.
        // Clear them so playground mode never shows merged cells.
        appd.diff_start_index.removeAll()
        appd.diff_end_index.removeAll()

        // isExcelSheetData(-1) just set these from "csv_sheet1"'s stored custom
        // row/column size overrides -- same leftover-state problem as the merge
        // ranges above, just for sizing instead of merging. Without this, some
        // rows/columns rendered at whatever size they last had in the main
        // ViewController instead of the uniform default.
        appd.customSizedWidth.removeAll()
        appd.customSizedHeight.removeAll()
        appd.cswLocation.removeAll()
        appd.cshLocation.removeAll()
        appd.customSizedWidth_temp.removeAll()
        appd.customSizedHeight_temp.removeAll()
        appd.cswLocation_temp.removeAll()
        appd.cshLocation_temp.removeAll()

        // The gray shading the user was still seeing was xlsx style data, not
        // a border: cellForItemAt (further down in this file) looks up
        // appd.excelStyleLocation for every cell and, on a match, applies
        // appd.border_lefts/rights/tops/bottoms via cell.setBorder(...). None
        // of that state is ever populated by Playground mode itself -- it's
        // whatever the main ViewController last parsed from the real xlsx
        // file. Clearing excelStyleLocation makes that lookup miss for every
        // cell (styleId == nil), so the whole legacy style/border block is
        // skipped entirely.
        appd.excelStyleLocation.removeAll()
        appd.excelStyleLocationAlphabet.removeAll()
        appd.excelStyleIdx.removeAll()

        appd.collectionViewCellSizeChanged = 1


        
        
       
//        bannerview.isHidden = true
//        bannerview.delegate = self
//        bannerview.adUnitID = "ca-app-pub-5284441033171047/5452654189"
//        bannerview.rootViewController = self
//        bannerview.load(GADRequest())
        
        Thread.sleep(forTimeInterval: 0.5)
        let pointA = CGPoint.init(x: 600, y: 600)
        myCollectionView.setContentOffset(pointA, animated: true)
        myCollectionView.scrollToNextItem()
        
        localFileNames = []//appd.sheetNames //sheet1,sheet2
        FileCollectionView.reloadData()
        
        
        
        
        
        for idx in 0..<COLUMNSIZE {
            let letters = getExcelColumnName(columnNumber: idx)
            columnNames.append(letters)
        }
        
        //Finally calculate
        calculatormode_update_main()

        
        
        DispatchQueue.main.async() {
            appd.collectionViewCellSizeChanged = 1
            self.myCollectionView.collectionViewLayout.invalidateLayout()
            self.myCollectionView.reloadData()
        }
        
        //checkAndUpdateLaunchDateAlsoTakeDailyBackup()
        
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
        
        #if !targetEnvironment(macCatalyst)
        let doubleTapGesture = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTapGesture.numberOfTapsRequired = 2
        myCollectionView.addGestureRecognizer(doubleTapGesture)
        #endif

    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        graphViewAlert()




    }
    
    @objc func graphViewAlert(){
        //new graph creation feature
        var title = "3D Graph Visualization"
        var message = "Enter a function of x and y (e.g., sin(x) * cos(y)). Add t to animate it (e.g., sin(x - t) * cos(y)), or enter a cell range (e.g., B2:M20) to plot sheet data."
        var display = "Display"
        var cancel = "Cancel"
        var invalidTitle = "Invalid Input"
        var invalidMessage = "The expression couldn't be read. Use x and y (and optionally t), e.g. sin(x - t) * cos(y). A cell range needs at least 2×2 cells with numbers, e.g. B2:M20."
        var ok = "OK"

        let locationstr = (NSLocale.preferredLanguages[0] as String?)!

        if locationstr.contains("fr")
        {
            title = "Visualisation graphique 3D"
            message = "Entrez une fonction de x et y (ex : sin(x) * cos(y)). Ajoutez t pour l'animer (ex : sin(x - t) * cos(y)), ou saisissez une plage de cellules (ex : B2:M20) pour tracer les données de la feuille."
            display = "Afficher"
            cancel = "Annuler"
            invalidTitle = "Entrée invalide"
            invalidMessage = "Expression illisible. Utilisez x et y (et éventuellement t), ex : sin(x - t) * cos(y). Une plage doit contenir au moins 2×2 cellules avec des nombres, ex : B2:M20."
            ok = "OK"
        }else if locationstr.contains("de")
        {
            title = "3D-Grafikvisualisierung"
            message = "Geben Sie eine Funktion von x und y ein (z. B. sin(x) * cos(y)). Fügen Sie t hinzu, um sie zu animieren (z. B. sin(x - t) * cos(y)), oder einen Zellbereich (z. B. B2:M20), um Tabellendaten darzustellen."
            display = "Anzeigen"
            cancel = "Abbrechen"
            invalidTitle = "Ungültige Eingabe"
            invalidMessage = "Der Ausdruck konnte nicht gelesen werden. Verwenden Sie x und y (optional t), z. B. sin(x - t) * cos(y). Ein Zellbereich braucht mindestens 2×2 Zellen mit Zahlen, z. B. B2:M20."
            ok = "OK"
        }else if locationstr.contains("da")
        {
            title = "3D-grafvisualisering"
            message = "Indtast en funktion af x og y (f.eks. sin(x) * cos(y)). Tilføj t for at animere den (f.eks. sin(x - t) * cos(y)), eller et celleområde (f.eks. B2:M20) for at plotte arkets data."
            display = "Vis"
            cancel = "Annuller"
            invalidTitle = "Ugyldigt input"
            invalidMessage = "Udtrykket kunne ikke læses. Brug x og y (og evt. t), f.eks. sin(x - t) * cos(y). Et celleområde skal have mindst 2×2 celler med tal, f.eks. B2:M20."
            ok = "OK"
        }else if locationstr.contains("es")
        {
            title = "Visualización de gráfico 3D"
            message = "Introduce una función de x e y (p. ej., sin(x) * cos(y)). Añade t para animarla (p. ej., sin(x - t) * cos(y)), o un rango de celdas (p. ej., B2:M20) para graficar los datos de la hoja."
            display = "Mostrar"
            cancel = "Cancelar"
            invalidTitle = "Entrada no válida"
            invalidMessage = "No se pudo leer la expresión. Usa x e y (y opcionalmente t), p. ej., sin(x - t) * cos(y). Un rango necesita al menos 2×2 celdas con números, p. ej., B2:M20."
            ok = "OK"
        }

        let alert = UIAlertController(
            title: title,
            message: message,
            preferredStyle: .alert
        )

        let selectedRange = selectedRangeText()
        alert.addTextField { textField in
            textField.placeholder = "sin(x) * cos(y)"
            textField.text = selectedRange ?? "sin(x) * cos(y)"
            textField.autocapitalizationType = .none
            textField.autocorrectionType = .no
        }

        // [weak self, weak alert] -- capturing `alert` itself (to read its own text
        // field) inside a closure that `alert` also owns (via addAction) is a
        // self-contained retain cycle: alert -> showAction -> this closure -> alert.
        // That cycle needs no external reference to persist, so it never breaks on
        // its own even after the alert is dismissed -- and since this closure also
        // captures self, self stays trapped in it forever too. Since graphViewAlert()
        // runs on every viewDidAppear, this alone was enough to leak the whole
        // PlaygroundViewController on every single open, independent of the
        // navigation-level fixes elsewhere.
        let showError: () -> Void = { [weak self] in
            let errorAlert = UIAlertController(
                    title: invalidTitle,
                    message: invalidMessage,
                    preferredStyle: .alert
                )
                errorAlert.addAction(UIAlertAction(title: ok, style: .default) { [weak self] _ in
                    self?.graphViewAlert()
                })
                self?.present(errorAlert, animated: true)
        }

        let showAction = UIAlertAction(title: display, style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            if let expression = alert?.textFields?.first?.text {
                let range = self.parseCellRange(expression)
                if let range = range, range.lastColumn - range.firstColumn == 2 {
                    // 3 columns could be a narrow grid or an X / Y / value list -- ask.
                    self.askGridOrList(range: range, showError: showError)
                } else if let range = range, let data = self.makeSheetDataGrid(range: range) {
                    self.setupDataGraphView(animator: GraphAnimator(data: data), title: data.range)
                } else if range == nil && GraphAnimator.isValidExpression(expression) {
                    print("User entered: \(expression)")
                    self.setupGraphView(expression: expression)
                }else{
                    showError()
                }
            }
        }

        let cancelAction = UIAlertAction(title: cancel, style: .cancel, handler: nil)

        alert.addAction(showAction)
        alert.addAction(cancelAction)

        self.present(alert, animated: true, completion: nil)
    }
    
 
    func askGridOrList(range: (firstColumn: Int, firstRow: Int, lastColumn: Int, lastRow: Int), showError: @escaping () -> Void) {
        var title = "How is this data laid out?"
        var message = "Grid: the cells are the values.\nList: one record per row — X, Y, value."
        var grid = "Grid"
        var listSum = "List (sum duplicates)"
        var listAverage = "List (average duplicates)"
        var cancel = "Cancel"

        let locationstr = (NSLocale.preferredLanguages[0] as String?)!
        if locationstr.contains("fr") {
            title = "Comment ces données sont-elles organisées ?"
            message = "Grille : les cellules sont les valeurs.\nListe : un enregistrement par ligne — X, Y, valeur."
            grid = "Grille"
            listSum = "Liste (additionner les doublons)"
            listAverage = "Liste (moyenne des doublons)"
            cancel = "Annuler"
        } else if locationstr.contains("de") {
            title = "Wie sind diese Daten aufgebaut?"
            message = "Raster: Die Zellen sind die Werte.\nListe: ein Datensatz pro Zeile — X, Y, Wert."
            grid = "Raster"
            listSum = "Liste (Duplikate summieren)"
            listAverage = "Liste (Duplikate mitteln)"
            cancel = "Abbrechen"
        } else if locationstr.contains("da") {
            title = "Hvordan er dataene opstillet?"
            message = "Gitter: cellerne er værdierne.\nListe: én post pr. række — X, Y, værdi."
            grid = "Gitter"
            listSum = "Liste (summér dubletter)"
            listAverage = "Liste (gennemsnit af dubletter)"
            cancel = "Annuller"
        } else if locationstr.contains("es") {
            title = "¿Cómo están organizados estos datos?"
            message = "Cuadrícula: las celdas son los valores.\nLista: un registro por fila — X, Y, valor."
            grid = "Cuadrícula"
            listSum = "Lista (sumar duplicados)"
            listAverage = "Lista (promediar duplicados)"
            cancel = "Cancelar"
        }

        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: grid, style: .default) { [weak self] _ in
            guard let self = self else { return }
            if let data = self.makeSheetDataGrid(range: range) {
                self.setupDataGraphView(animator: GraphAnimator(data: data), title: data.range)
            } else {
                showError()
            }
        })
        for average in [false, true] {
            alert.addAction(UIAlertAction(title: average ? listAverage : listSum, style: .default) { [weak self] _ in
                guard let self = self else { return }
                if let animator = self.makeSheetListAnimator(range: range, average: average) {
                    self.setupDataGraphView(animator: animator, title: self.rangeText(range))
                } else {
                    showError()
                }
            })
        }
        alert.addAction(UIAlertAction(title: cancel, style: .cancel, handler: nil))
        present(alert, animated: true, completion: nil)
    }

    func setupGraphView(expression:String) {
            var graphData: [String: Float] = [:]
            self.content = [] // クラスのプロパティを初期化
            self.location = []
            self.locationInExcel = []
            
            self.textsize = []
            self.tcolor = []
            self.bgcolor = []

        tearDownHostingControllerIfPresent()
        let animator = GraphAnimator(expression: expression)
        self.graphAnimator = animator
        self.graphExpression = expression

        let swiftUIView = SceneKitGraphView(functionExpression: expression, animator: animator) { data in
                graphData = data
                //sort is needed for keeping constistancy
                for key in data.keys.sorted() {
                    if let val = data[key] {
                        self.content.append(String(val))    // "0.841"
                        let components = key.split(separator: ",")
                        
                        if components.count == 2,
                           let colNum = Int(components[0]),
                           let rowNum = Int(components[1]) {
                            
                            // Data starts at B2 (row 1 / column A hold the axis values).
                            let excelCol = ExcelHelper().GetExcelColumnName(columnNumber: colNum + 2)
                            
                            let excelRow = rowNum + 2
                            
                            self.locationInExcel.append("\(excelCol)\(excelRow)")
                            
                            let adjustedKey = "\(colNum + 2),\(rowNum + 2)"
                            self.location.append(adjustedKey)
                            
                        }
                        
                        self.textsize.append(String(self.selectingSize))
                        self.bgcolor.append(self.selectingBgColor)
                        self.tcolor.append(self.selectingColor)
                    }
                }
            
            let resolution = 51
            for x in 1...resolution {
                let xf = Float(x - 1) / Float(resolution - 1) * 10 - 5
                let colName = ExcelHelper().GetExcelColumnName(columnNumber: x + 1) // 2列目(B)から開始
                let cellAddress = "\(colName)1" // 1行目固定
                
                self.content.append(String(format: "%.2f", xf))
                self.locationInExcel.append(cellAddress)
                self.location.append("\(x + 1),1") // 管理用インデックス
                
                self.textsize.append(String(self.selectingSize))
                self.bgcolor.append(self.selectingBgColor)
                self.tcolor.append(self.selectingColor)
            }

            

            for y in 1...resolution {
                let yf = Float(y - 1) / Float(resolution - 1) * 10 - 5
                let colName = ExcelHelper().GetExcelColumnName(columnNumber: 1) // 1列目(A)固定
                let cellAddress = "\(colName)\(y + 1)" // 2行目から開始
                
                self.content.append(String(format: "%.2f", yf))
                self.locationInExcel.append(cellAddress)
                self.location.append("1,\(y + 1)") // 管理用インデックス
                
                // スタイル設定
                self.textsize.append(String(self.selectingSize))
                self.bgcolor.append(self.selectingBgColor)
                self.tcolor.append(self.selectingColor)
            }
            
           
         
                self.content.append(self.graphHeaderText(expression: expression, animator: animator))
                self.locationInExcel.append("A1")
                self.location.append("1,1") // 管理用インデックス
                self.textsize.append(String(self.selectingSize))
                self.bgcolor.append(self.selectingBgColor)
                self.tcolor.append(self.selectingColor)


                
                print("csv_sheet1 saved")
                self.saveAsLocalJson(filename: "csv_sheet1")
                let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
                let initialIdx = appd.sheetNameIds.first ?? "-1"
                self.isExcelSheetData(sheetIdx: Int(initialIdx)!)
                self.initSheetData()
                //self.fontcolorClass2.storeValues(rl:location,rc:content,rsize:ROWSIZE,csize:COLUMNSIZE)
                //self.initExcelLocation()
                print("データ格納完了: \(self.location.count)件")
                self.myCollectionView.reloadData()
                
            }

            presentGraphOverlay(swiftUIView, title: expression, animator: animator)
        }

    // Plots a block of existing sheet cells as-is. Unlike setupGraphView this never
    // writes to the sheet.
    func setupDataGraphView(animator: GraphAnimator, title: String) {
        tearDownHostingControllerIfPresent()
        self.graphAnimator = animator
        self.graphExpression = nil

        let swiftUIView = SceneKitGraphView(functionExpression: title, animator: animator, onDataGenerated: nil)
        presentGraphOverlay(swiftUIView, title: title, animator: animator)
    }

    // Shared by the formula and sheet-data graphs: the draggable overlay with its
    // close button, caption, and (for formulas using t) the playback controls.
    func presentGraphOverlay(_ swiftUIView: SceneKitGraphView, title: String, animator: GraphAnimator) {
            let hc = UIHostingController(rootView: swiftUIView)
            self.hostingController = hc

            addChildViewController(hc)
            view.addSubview(hc.view)
            
            hc.view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                hc.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
                hc.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                hc.view.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.5),
                hc.view.heightAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.5)
            ])
            hc.didMove(toParent: self)

            // Heatmap sits over the 3D view (hidden until toggled); the buttons and
            // caption added below stay on top of either.
            if animator.supportsHeatmap {
                let heatmap = HeatmapView(animator: animator)
                heatmap.contentInsets.bottom = animator.usesTime ? 74 : 36
                heatmap.isHidden = true
                heatmap.translatesAutoresizingMaskIntoConstraints = false
                hc.view.addSubview(heatmap)
                NSLayoutConstraint.activate([
                    heatmap.topAnchor.constraint(equalTo: hc.view.topAnchor),
                    heatmap.bottomAnchor.constraint(equalTo: hc.view.bottomAnchor),
                    heatmap.leadingAnchor.constraint(equalTo: hc.view.leadingAnchor),
                    heatmap.trailingAnchor.constraint(equalTo: hc.view.trailingAnchor)
                ])
                graphHeatmapView = heatmap
            }
            
            //
            let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            panGesture.delegate = self
            hc.view.addGestureRecognizer(panGesture)
            hc.view.isUserInteractionEnabled = true

            //pseudo button
            let dragButton = UIButton(type: .system)
            dragButton.setTitle("●", for: .normal)
            dragButton.backgroundColor = UIColor.black.withAlphaComponent(0.5)
            dragButton.setTitleColor(.white, for: .normal)
            dragButton.layer.cornerRadius = 15
            dragButton.translatesAutoresizingMaskIntoConstraints = false
            hc.view.addSubview(dragButton)
            
            let closeButton = UIButton(type: .system)
            closeButton.setTitle("✕", for: .normal)
            closeButton.backgroundColor = UIColor.black.withAlphaComponent(0.5)
            closeButton.setTitleColor(.white, for: .normal)
            closeButton.layer.cornerRadius = 15
            closeButton.translatesAutoresizingMaskIntoConstraints = false
            closeButton.addTarget(self, action: #selector(closeGraph), for: .touchUpInside)

            hc.view.addSubview(closeButton)
            NSLayoutConstraint.activate([
                closeButton.topAnchor.constraint(equalTo: hc.view.topAnchor, constant: 8),
                closeButton.trailingAnchor.constraint(equalTo: hc.view.trailingAnchor, constant: -8),
                closeButton.widthAnchor.constraint(equalToConstant: 30),
                closeButton.heightAnchor.constraint(equalToConstant: 30),
                
                dragButton.topAnchor.constraint(equalTo: hc.view.topAnchor, constant: 8),
                dragButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -8),
                dragButton.widthAnchor.constraint(equalToConstant: 30),
                dragButton.heightAnchor.constraint(equalToConstant: 30)
            ])

            if animator.supportsHeatmap {
                // ▦ = switch to heatmap, 3D = switch back
                let modeButton = UIButton(type: .system)
                modeButton.setTitle("▦", for: .normal)
                modeButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
                modeButton.backgroundColor = UIColor.black.withAlphaComponent(0.5)
                modeButton.setTitleColor(.white, for: .normal)
                modeButton.layer.cornerRadius = 15
                modeButton.translatesAutoresizingMaskIntoConstraints = false
                modeButton.addTarget(self, action: #selector(toggleGraphMode), for: .touchUpInside)
                hc.view.addSubview(modeButton)
                NSLayoutConstraint.activate([
                    modeButton.topAnchor.constraint(equalTo: hc.view.topAnchor, constant: 8),
                    modeButton.trailingAnchor.constraint(equalTo: dragButton.leadingAnchor, constant: -8),
                    modeButton.widthAnchor.constraint(equalToConstant: 30),
                    modeButton.heightAnchor.constraint(equalToConstant: 30)
                ])
                graphModeButton = modeButton
            }
        
        
            // 1. ラベルの作成
            let expressionLabel = UILabel()
            expressionLabel.text = title // 数式 or セル範囲
            expressionLabel.textColor = .white
            expressionLabel.backgroundColor = UIColor.black.withAlphaComponent(0.4) // 背景を少し暗くして読みやすく
            expressionLabel.font = .systemFont(ofSize: 12, weight: .medium)
            expressionLabel.textAlignment = .center
            expressionLabel.layer.cornerRadius = 4
            expressionLabel.clipsToBounds = true
            expressionLabel.translatesAutoresizingMaskIntoConstraints = false

            hc.view.addSubview(expressionLabel)

            // 2. レイアウト設定（下部に固定）
            NSLayoutConstraint.activate([
                expressionLabel.bottomAnchor.constraint(equalTo: hc.view.bottomAnchor, constant: -8),
                expressionLabel.leadingAnchor.constraint(equalTo: hc.view.leadingAnchor, constant: 8),
                expressionLabel.trailingAnchor.constraint(equalTo: hc.view.trailingAnchor, constant: -8),
                expressionLabel.heightAnchor.constraint(equalToConstant: 20)
            ])

            if animator.usesTime {
                addGraphTimeControls(to: hc.view, above: expressionLabel)
            }

        }
    
    
        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let targetView = gesture.view else { return }
            let translation = gesture.translation(in: view)
            
            if gesture.state == .began {
                targetView.translatesAutoresizingMaskIntoConstraints = true
            }
            
            if gesture.state == .changed {
                targetView.center = CGPoint(
                    x: targetView.center.x + translation.x,
                    y: targetView.center.y + translation.y
                )
                gesture.setTranslation(.zero, in: view)
            }
        }

        // ▶︎/❚❚ + t slider + "t = 1.23" readout, only for formulas that use t.
        func addGraphTimeControls(to container: UIView, above anchorView: UIView) {
            let playButton = UIButton(type: .system)
            playButton.setTitle("▶︎", for: .normal)
            playButton.backgroundColor = UIColor.black.withAlphaComponent(0.5)
            playButton.setTitleColor(.white, for: .normal)
            playButton.layer.cornerRadius = 15
            playButton.translatesAutoresizingMaskIntoConstraints = false
            playButton.addTarget(self, action: #selector(toggleGraphPlayback), for: .touchUpInside)

            let slider = UISlider()
            slider.minimumValue = Float(GraphAnimator.timeRange.lowerBound)
            slider.maximumValue = Float(GraphAnimator.timeRange.upperBound)
            slider.value = 0
            slider.translatesAutoresizingMaskIntoConstraints = false
            slider.addTarget(self, action: #selector(graphTimeSliderChanged(_:)), for: .valueChanged)
            slider.addTarget(self, action: #selector(graphTimeSliderReleased(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])

            let timeLabel = UILabel()
            timeLabel.textColor = .white
            timeLabel.backgroundColor = UIColor.black.withAlphaComponent(0.4)
            timeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            timeLabel.textAlignment = .center
            timeLabel.layer.cornerRadius = 4
            timeLabel.clipsToBounds = true
            timeLabel.translatesAutoresizingMaskIntoConstraints = false

            container.addSubview(playButton)
            container.addSubview(slider)
            container.addSubview(timeLabel)

            NSLayoutConstraint.activate([
                playButton.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
                playButton.bottomAnchor.constraint(equalTo: anchorView.topAnchor, constant: -8),
                playButton.widthAnchor.constraint(equalToConstant: 30),
                playButton.heightAnchor.constraint(equalToConstant: 30),

                slider.leadingAnchor.constraint(equalTo: playButton.trailingAnchor, constant: 8),
                slider.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),
                slider.trailingAnchor.constraint(equalTo: timeLabel.leadingAnchor, constant: -8),

                timeLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
                timeLabel.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),
                timeLabel.widthAnchor.constraint(equalToConstant: 64),
                timeLabel.heightAnchor.constraint(equalToConstant: 20)
            ])

            graphPlayButton = playButton
            graphTimeSlider = slider
            graphTimeLabel = timeLabel
            updateGraphTimeLabel(GraphAnimator.timeRange.lowerBound)

            graphAnimator?.onTimeChanged = { [weak self] time in
                self?.graphTimeSlider?.value = Float(time)
                self?.updateGraphTimeLabel(time)
                if let heatmap = self?.graphHeatmapView, !heatmap.isHidden {
                    heatmap.reload()
                }
            }
        }

        @objc func toggleGraphMode() {
            guard let heatmap = graphHeatmapView else { return }
            heatmap.isHidden.toggle()
            if !heatmap.isHidden {
                heatmap.reload()
            }
            graphModeButton?.setTitle(heatmap.isHidden ? "▦" : "3D", for: .normal)
        }

        func updateGraphTimeLabel(_ time: Double) {
            graphTimeLabel?.text = String(format: "t = %.2f", time)
        }

        @objc func toggleGraphPlayback() {
            guard let animator = graphAnimator else { return }
            if animator.isPlaying {
                animator.pause()
                refreshGridFromGraph()
            } else {
                animator.play()
            }
            graphPlayButton?.setTitle(animator.isPlaying ? "❚❚" : "▶︎", for: .normal)
        }

        @objc func graphTimeSliderReleased(_ slider: UISlider) {
            refreshGridFromGraph()
        }

        // "B2:M20" -> grid (item, section) bounds, A = 1 / row 1 = 1. nil if it isn't a range.
        func parseCellRange(_ text: String) -> (firstColumn: Int, firstRow: Int, lastColumn: Int, lastRow: Int)? {
            let cleaned = text.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "$", with: "").uppercased()
            let pattern = "^([A-Z]{1,3})([0-9]+):([A-Z]{1,3})([0-9]+)$"
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
                  match.numberOfRanges == 5 else { return nil }
            func group(_ i: Int) -> String {
                return Range(match.range(at: i), in: cleaned).map { String(cleaned[$0]) } ?? ""
            }
            let c1 = excelColumnToIndex(group(1)), c2 = excelColumnToIndex(group(3))
            guard let r1 = Int(group(2)), let r2 = Int(group(4)), r1 > 0, r2 > 0 else { return nil }
            return (min(c1, c2), min(r1, r2), max(c1, c2), max(r1, r2))
        }

        // Bounding range of the current multi-cell selection, to prefill the graph prompt.
        func selectedRangeText() -> String? {
            let cells = tempRangeSelected.filter { $0.item > 0 && $0.section > 0 }
            guard cells.count > 1,
                  let minCol = cells.map({ $0.item }).min(), let maxCol = cells.map({ $0.item }).max(),
                  let minRow = cells.map({ $0.section }).min(), let maxRow = cells.map({ $0.section }).max(),
                  minCol != maxCol, minRow != maxRow else { return nil }
            return "\(indexToExcelColumn(minCol))\(minRow):\(indexToExcelColumn(maxCol))\(maxRow)"
        }

        // Reads the block's displayed values (formula results where there are formulas).
        // A first row / first column with no numbers but some text is taken as labels.
        // nil if what's left can't make at least one 2×2 patch of surface.
        func makeSheetDataGrid(range selectedRange: (firstColumn: Int, firstRow: Int, lastColumn: Int, lastRow: Int)) -> SheetDataGrid? {
            let maxSide = 200
            // Selections are often generous (B2:C200 over 51 filled rows); the blank
            // margin would otherwise squeeze the real data into one corner of the box.
            guard (selectedRange.lastColumn - selectedRange.firstColumn + 1) * (selectedRange.lastRow - selectedRange.firstRow + 1) <= 1_000_000,
                  let (range, raw) = trimEmptyEdges(selectedRange, readSheetBlock(selectedRange)) else { return nil }
            var columns = range.lastColumn - range.firstColumn + 1
            var rows = range.lastRow - range.firstRow + 1
            guard columns >= 2, rows >= 2, columns <= maxSide + 1, rows <= maxSide + 1 else { return nil }

            let numbers = raw.map { $0.map(sheetNumber) }

            let hasHeaderRow = (1..<columns).allSatisfy { numbers[0][$0] == nil } && (1..<columns).contains { !raw[0][$0].isEmpty }
            let hasHeaderColumn = (1..<rows).allSatisfy { numbers[$0][0] == nil } && (1..<rows).contains { !raw[$0][0].isEmpty }
            let rowOffset = hasHeaderRow ? 1 : 0
            let columnOffset = hasHeaderColumn ? 1 : 0
            columns -= columnOffset
            rows -= rowOffset
            guard columns >= 2, rows >= 2, columns <= maxSide, rows <= maxSide else { return nil }

            var values: [Double?] = []
            for r in 0..<rows {
                for c in 0..<columns {
                    values.append(numbers[r + rowOffset][c + columnOffset])
                }
            }
            let hasPatch = (0..<rows-1).contains { r in
                (0..<columns-1).contains { c in
                    values[r * columns + c] != nil && values[r * columns + c + 1] != nil &&
                    values[(r + 1) * columns + c] != nil && values[(r + 1) * columns + c + 1] != nil
                }
            }
            let present = values.compactMap { $0 }
            guard hasPatch, let minValue = present.min(), let maxValue = present.max() else { return nil }

            let firstDataColumn = range.firstColumn + columnOffset
            let firstDataRow = range.firstRow + rowOffset
            let columnLabels = (0..<columns).map { c -> String in
                hasHeaderRow ? raw[0][c + columnOffset] : indexToExcelColumn(firstDataColumn + c)
            }
            let rowLabels = (0..<rows).map { r -> String in
                hasHeaderColumn ? raw[r + rowOffset][0] : String(firstDataRow + r)
            }

            return SheetDataGrid(range: rangeText(range),
                                 sheetOrigin: (firstDataColumn, firstDataRow),
                                 columns: columns, rows: rows, values: values,
                                 columnLabels: columnLabels, rowLabels: rowLabels,
                                 minValue: minValue, maxValue: maxValue)
        }

        // Drops blank rows/columns around the block. nil if it's entirely blank.
        func trimEmptyEdges(_ range: (firstColumn: Int, firstRow: Int, lastColumn: Int, lastRow: Int), _ block: [[String]]) -> ((firstColumn: Int, firstRow: Int, lastColumn: Int, lastRow: Int), [[String]])? {
            var range = range
            var raw = block
            while let last = raw.last, last.allSatisfy({ $0.isEmpty }) { raw.removeLast(); range.lastRow -= 1 }
            while let first = raw.first, first.allSatisfy({ $0.isEmpty }) { raw.removeFirst(); range.firstRow += 1 }
            guard !raw.isEmpty else { return nil }
            while raw[0].count > 1, raw.allSatisfy({ $0.last!.isEmpty }) {
                raw = raw.map { Array($0.dropLast()) }
                range.lastColumn -= 1
            }
            while raw[0].count > 1, raw.allSatisfy({ $0.first!.isEmpty }) {
                raw = raw.map { Array($0.dropFirst()) }
                range.firstColumn += 1
            }
            return (range, raw)
        }

        func rangeText(_ range: (firstColumn: Int, firstRow: Int, lastColumn: Int, lastRow: Int)) -> String {
            return "\(indexToExcelColumn(range.firstColumn))\(range.firstRow):\(indexToExcelColumn(range.lastColumn))\(range.lastRow)"
        }

        // Displayed text of every cell in the block, [row][column], trimmed ("" if empty).
        // Formula cells give their calculated result.
        func readSheetBlock(_ range: (firstColumn: Int, firstRow: Int, lastColumn: Int, lastRow: Int)) -> [[String]] {
            var contentIndex: [String: Int] = [:]
            for (i, loc) in location.enumerated() { contentIndex[loc] = i }
            var formulaIndex: [String: Int] = [:]
            for (i, loc) in f_location.enumerated() { formulaIndex[loc] = i }

            func text(_ column: Int, _ row: Int) -> String {
                let loc = "\(column),\(row)"
                if let i = formulaIndex[loc], i < f_calculated.count {
                    return f_calculated[i].trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if let i = contentIndex[loc], i < content.count {
                    return content[i].trimmingCharacters(in: .whitespacesAndNewlines)
                }
                return ""
            }
            return (range.firstRow...range.lastRow).map { r in
                (range.firstColumn...range.lastColumn).map { c in text(c, r) }
            }
        }

        // "1,234" / "$12.50" -> number; nil for text, blanks, "Error" etc.
        func sheetNumber(_ text: String) -> Double? {
            var cleaned = text.replacingOccurrences(of: ",", with: "")
            if let first = cleaned.first, "$¥€£".contains(first) { cleaned.removeFirst() }
            guard let value = Double(cleaned), value.isFinite else { return nil }
            return value
        }

        // A 3-column list (X, Y, value), one record per row, optionally under a header row.
        // Text or repeating X/Y values are pivoted into a grid (duplicates summed or
        // averaged, like a pivot table); numeric X/Y that don't line up on a grid become a
        // point cloud. nil if there's nothing plottable.
        func makeSheetListAnimator(range: (firstColumn: Int, firstRow: Int, lastColumn: Int, lastRow: Int), average: Bool) -> GraphAnimator? {
            let maxSide = 200
            let maxPoints = 10_000
            var raw = readSheetBlock(range)
            guard raw.first?.count == 3 else { return nil }

            var names = GraphAxisNames()
            if let header = raw.first, sheetNumber(header[2]) == nil, !header[2].isEmpty {
                names = GraphAxisNames(x: String(header[0].prefix(12)), y: String(header[1].prefix(12)), z: String(header[2].prefix(12)))
                raw.removeFirst()
            }

            let records = raw.compactMap { row -> (x: String, y: String, z: Double)? in
                guard !row[0].isEmpty, !row[1].isEmpty, let z = sheetNumber(row[2]) else { return nil }
                return (row[0], row[1], z)
            }
            guard records.count >= 3, records.count <= maxPoints else { return nil }

            let xNumbers = records.compactMap { sheetNumber($0.x) }
            let yNumbers = records.compactMap { sheetNumber($0.y) }
            let xNumeric = xNumbers.count == records.count
            let yNumeric = yNumbers.count == records.count

            // Distinct axis values: numbers sorted ascending, text in first-seen order (so
            // Jan, Feb, Mar stay in sheet order). Keyed by value so "1" and "1.0" merge.
            func axisKeys(_ texts: [String], numeric: Bool) -> (keys: [String], index: [String: Int]) {
                var keys: [String] = []
                var index: [String: Int] = [:]
                let normalized = numeric ? texts.map { String(sheetNumber($0)!) } : texts
                let ordered = numeric ? Array(Set(normalized)).sorted { Double($0)! < Double($1)! } : normalized
                for key in ordered where index[key] == nil {
                    index[key] = keys.count
                    keys.append(key)
                }
                return (keys, index)
            }
            let xAxis = axisKeys(records.map { $0.x }, numeric: xNumeric)
            let yAxis = axisKeys(records.map { $0.y }, numeric: yNumeric)
            func xKey(_ text: String) -> String { return xNumeric ? String(sheetNumber(text)!) : text }
            func yKey(_ text: String) -> String { return yNumeric ? String(sheetNumber(text)!) : text }

            let columns = xAxis.keys.count
            let rows = yAxis.keys.count
            var sums = [Double](repeating: 0, count: columns * rows)
            var counts = [Int](repeating: 0, count: columns * rows)
            for record in records {
                let i = yAxis.index[yKey(record.y)]! * columns + xAxis.index[xKey(record.x)]!
                sums[i] += record.z
                counts[i] += 1
            }
            let filled = counts.filter { $0 > 0 }.count

            // Numeric X and Y that mostly don't share values (each deal has its own price
            // and volume) can't be pivoted into a sensible grid.
            let scatterLike = xNumeric && yNumeric && (columns > maxSide || rows > maxSide || Double(filled) < 0.5 * Double(columns * rows))
            if scatterLike {
                return GraphAnimator(scatter: SheetScatterData(range: rangeText(range),
                                                               xs: xNumbers, ys: yNumbers, zs: records.map { $0.z },
                                                               axisNames: names))
            }

            guard columns >= 2, rows >= 2, columns <= maxSide, rows <= maxSide else { return nil }
            let values: [Double?] = (0..<columns * rows).map { i in
                counts[i] == 0 ? nil : (average ? sums[i] / Double(counts[i]) : sums[i])
            }
            let present = values.compactMap { $0 }
            guard let minValue = present.min(), let maxValue = present.max() else { return nil }

            var grid = SheetDataGrid(range: rangeText(range), sheetOrigin: nil,
                                     columns: columns, rows: rows, values: values,
                                     columnLabels: xAxis.keys.map { xNumeric ? GraphAnimator.compactNumber(Double($0)!) : $0 },
                                     rowLabels: yAxis.keys.map { yNumeric ? GraphAnimator.compactNumber(Double($0)!) : $0 },
                                     minValue: minValue, maxValue: maxValue)
            if xNumeric { grid.columnPositions = xAxis.keys.map { Double($0)! } }
            if yNumeric { grid.rowPositions = yAxis.keys.map { Double($0)! } }
            grid.axisNames = names
            return GraphAnimator(data: grid)
        }

        // A1 holds the formula; for animated ones it also records which t the grid shows.
        func graphHeaderText(expression: String, animator: GraphAnimator) -> String {
            guard animator.usesTime else { return expression }
            return expression + String(format: "  [t = %.2f]", animator.time)
        }

        // Rewrites the surface cells (B2 onward) and A1 with the values at the current t.
        // Only runs when playback stops / the slider is released, not per frame. Cells are
        // updated in place, so anything else the user has typed into the sheet survives.
        func refreshGridFromGraph() {
            guard let animator = graphAnimator, animator.usesTime else { return }
            let expression = graphExpression ?? ""

            var indexByLocation: [String: Int] = [:]
            for (i, loc) in location.enumerated() {
                indexByLocation[loc] = i
            }

            func setCell(_ loc: String, _ text: String) {
                if let i = indexByLocation[loc] {
                    content[i] = text
                } else {
                    // The user cleared this cell since the graph was drawn.
                    content.append(text)
                    location.append(loc)
                    textsize.append(String(selectingSize))
                    bgcolor.append(selectingBgColor)
                    tcolor.append(selectingColor)
                    indexByLocation[loc] = location.count - 1
                }
            }

            for (key, value) in animator.surfaceValues() {
                let components = key.split(separator: ",")
                guard components.count == 2, let x = Int(components[0]), let y = Int(components[1]) else { continue }
                setCell("\(x + 2),\(y + 2)", String(value))
            }
            setCell("1,1", graphHeaderText(expression: expression, animator: animator))

            saveAsLocalJson(filename: "csv_sheet1")
            // formulas elsewhere in the sheet may reference the surface cells
            calculatormode_update_main()
            myCollectionView.reloadData()
        }

        // Dragging the slider takes over from playback.
        @objc func graphTimeSliderChanged(_ slider: UISlider) {
            guard let animator = graphAnimator else { return }
            if animator.isPlaying {
                animator.pause()
                graphPlayButton?.setTitle("▶︎", for: .normal)
            }
            animator.setTime(Double(slider.value))
        }

        // Keeps the graph overlay's drag-to-move pan from stealing the slider/button touches.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if gestureRecognizer.view === hostingController?.view, touch.view is UIControl {
                return false
            }
            return true
        }

        @objc func closeGraph() {
            guard let hc = hostingController else { return }
            graphAnimator?.pause()
            graphAnimator = nil

            UIView.animate(withDuration: 0.3, animations: {
                hc.view.alpha = 0
            }) { _ in
                hc.willMove(toParent: nil)
                hc.view.removeFromSuperview()
                hc.removeFromParentViewController()
                self.hostingController = nil
            }
        }

        // Same teardown as closeGraph(), minus the fade -- for call sites that are
        // about to leave this screen entirely rather than just closing the graph
        // overlay, where waiting on an animation's completion isn't necessary.
        func tearDownHostingControllerIfPresent() {
            graphAnimator?.pause()
            graphAnimator = nil
            guard let hc = hostingController else { return }
            hc.willMove(toParent: nil)
            hc.view.removeFromSuperview()
            hc.removeFromParentViewController()
            self.hostingController = nil
        }


    
    func checkAndUpdateLaunchDateAlsoTakeDailyBackup() {
        let calendar = Calendar.current
        let today = Date()
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate

        if !calendar.isDate(appd.lastLaunchDate, inSameDayAs: today) {
            appd.lastLaunchDate = today
            takeDailyBackup(msg: "daily_")
            UserDefaults.standard.set(today, forKey: "lastLaunchDateKey")
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            let rlt = serviceInstance.removeXlsxBackup()
            if rlt == false{
                print("auto backup removal failed")
            }
        }
    }
    
    @objc private func localSave(){
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let pathDirectory = getRootDocumentsDirectory()
        let overWrittenfilePath = pathDirectory.appendingPathComponent("importedExcel").appendingPathComponent("initialXLSX.xlsx")
        
        let overWritingfilePath = appd.imported_xlsx_file_path
        do {
            let fileManager = FileManager.default
            try fileManager.replaceItemAt(overWrittenfilePath, withItemAt: URL(fileURLWithPath:overWritingfilePath))
            print("File replaced successfully at path: \(overWrittenfilePath.path)")
            appd.imported_xlsx_file_path = overWrittenfilePath.path
        } catch {
            print("Error replacing file: \(error.localizedDescription)")
        }

    }
    
    //Filename Change
    @objc private func handleDoubleTap2(_ gesture: UITapGestureRecognizer) {
        let location = gesture.location(in: FileCollectionView)
        
        if let indexPath = FileCollectionView.indexPathForItem(at: location) {
            print("Double-tapped cell at \(indexPath)")
            // Perform your double-tap action here
        }
        //sheet name mangament
        excelChangeSheetName()
        
        
    }
    
    //
    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        let location = gesture.location(in: myCollectionView)
        
        if let indexPath = myCollectionView.indexPathForItem(at: location) {
            print("Double-tapped cell at \(indexPath)")
            // Perform your double-tap action here
        }
        
        selection_bool = true
        myCollectionView.reloadData()
    }
    
    @objc private func handleSingleTap(_ gesture: UITapGestureRecognizer) {
        let location = gesture.location(in: myCollectionView)
        
        if let indexPath = myCollectionView.indexPathForItem(at: location) {
            print("Single-tapped cell at \(indexPath)")
            // Perform your single-tap action here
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
    
    @objc func handlePanGesture(_ gesture: UIPanGestureRecognizer) {
        guard let cell = gesture.view as? CustomCollectionViewCell,
                //touched cell index not selected index
                let indexPath = myCollectionView.indexPath(for: cell)
        else { return }
        let startRow = indexPath.section
        let startCol = indexPath.item
        let idxInLocation = location.firstIndex(of: cursor) ?? -1
        let lIndex = locationInExcel.firstIndex(of: label.text ?? "") ?? -1
        
        switch gesture.state {
        case .began:
            print("start")
            tempRangeSelected = []
            tempRangeSelected.append(indexPath)
            // Change background color to indicate dragging started
            cell.label2.backgroundColor = UIColor.systemBlue // Change the color dynamically
            let locationCG = gesture.location(in: myCollectionView)
            if let newIndexPath = myCollectionView.indexPathForItem(at: locationCG) {
                if let cell2 = myCollectionView.cellForItem(at: newIndexPath) as? CustomCollectionViewCell {
                    //cell2.label2.layer.borderWidth = 1.0
                    cell2.label2.backgroundColor = UIColor.systemBlue
                    if (tempRangeSelected.firstIndex(of: newIndexPath) == nil){
                        tempRangeSelected.append(newIndexPath)
                    }
                }
            }
            break
            
        case .changed:
            let locationCG = gesture.location(in: myCollectionView)
            if let newIndexPath = myCollectionView.indexPathForItem(at: locationCG) {
                if let cell2 = myCollectionView.cellForItem(at: newIndexPath) as? CustomCollectionViewCell {
                    //cell2.label2.layer.borderWidth = 1.0
                    cell2.label2.backgroundColor = UIColor.systemBlue
                    if (tempRangeSelected.firstIndex(of: newIndexPath) == nil){
                        tempRangeSelected.append(newIndexPath)
                    }
                }
                
                //for 3D Graph
                let indexStr = "\(newIndexPath.item - 2),\(newIndexPath.section - 2)"
                    selectedStrings.insert(indexStr)
                    
                }
            break
            
        case .ended, .cancelled:
            
            updateGraphSelection()
            let locationCG = gesture.location(in: myCollectionView)
            if let newIndexPath = myCollectionView.indexPathForItem(at: locationCG) {
                tempRangeSelected.append(newIndexPath)
            }
            print("selected(row,col)",tempRangeSelected)
            // Restore the original background color
            print("ended")
            
            let sortedSelection = Array(Set(tempRangeSelected)).sorted {
                $0.section == $1.section ? $0.item < $1.item : $0.section < $1.section
            }
            
            // on the same row 
            let isSingleRow = tempRangeSelected.allSatisfy { $0.section == tempRangeSelected.first?.section }

            // on the same column
            let isSingleCol = tempRangeSelected.allSatisfy { $0.item == tempRangeSelected.first?.item }

            if isSingleRow && isSingleCol {
                //TODO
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
                                    self.takeDailyBackup(msg: "before_seqDate_")
                                    if isSingleCol{
                                        self.fillDateInSelectedCellContent(direction: 0)
                                    }else{
                                        self.fillDateInSelectedCellContent(direction: 1)
                                    }
                                })
                                alert.addAction(UIAlertAction(title: msgMore, style: .default){ _ in
                                    self.panGestureShow2()
                                })
                                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel){ _ in
                                    self.selection_bool = false
                                    self.myCollectionView.reloadData()
                                })
                                self.present(alert, animated: true)
                            }else if(inputText.replacingOccurrences(of: " ", with: "").hasPrefix("=")){
                                let alert = UIAlertController(title: titleLabel,
                                                              message: msgFunction,
                                                            preferredStyle: .alert)
                                
                                alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
                                    self.takeDailyBackup(msg: "before_seqFunc_")
                                    if isSingleCol{
                                        self.fillFunctionInSelectedCellContent(direction: 0)
                                    }else{
                                        self.fillFunctionInSelectedCellContent(direction: 1)
                                    }
                                })
                                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel){ _ in
                                    self.selection_bool = false
                                    self.myCollectionView.reloadData()
                                })
                                alert.addAction(UIAlertAction(title: msgMore, style: .default){ _ in
                                    self.panGestureShow2()
                                })
                                self.present(alert, animated: true)
                            }
                            else{
                                //TODO
                                panGestureShow2()
                            }
                }else{
                    //TODO improve UX
                    panGestureShow2()
                }
               
            } else {
                //TODO
                //panGestureShow2()
            }

           
            
            //myCollectionView.reloadData()
            break
        default:
            break
        }
    }
    
    func updateGraphSelection() {
        self.hostingController?.rootView.selectedIndices = selectedStrings
    }
    
    func isValidDate(text: String) -> Bool {
        let pattern = "^\\d{4}/\\d{2}/\\d{2}$"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    func fillTempRangeSelectedWithRange(fromCol: Int = 3, toCol: Int = 123, fromRow: Int = 3, toRow: Int = 123) {
        tempRangeSelected = []
        for row in fromRow...toRow {
            for col in fromCol...toCol {
                tempRangeSelected.append(IndexPath(item: col, section: row))
            }
        }
    }
    
    func mapZToTempRangeSelected() -> [Double] {
        return tempRangeSelected.map { indexPath in
            let x = Double(indexPath.item)
            let y = Double(indexPath.section)
            return sin(x) * cos(y)
        }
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
        
        rsview.deletevalues.isHidden = true
        //rsview.deletevalues.addTarget(self, action: #selector(clearSelectedCellContent), for: UIControl.Event.touchUpInside)
                
        rsview.deleterow.isHidden = true //addTarget(self, action: #selector(rowDeleteOperation), for: UIControl.Event.touchUpInside)
        
        rsview.insertrow.isHidden = true// addTarget(self, action: #selector(rowInsertOperation), for: UIControl.Event.touchUpInside)
        
        rsview.insertcol.isHidden = true //addTarget(self, action: #selector(columnInsertOperation), for: UIControl.Event.touchUpInside)
        
        rsview.deletecol.isHidden = true//.addTarget(self, action: #selector(columnDeleteOperation), for: UIControl.Event.touchUpInside)
        
        
        rsview.copyandpaste.isHidden = true
        //rsview.copyandpaste.addTarget(self, action: #selector(copyPasteSelectedCellContent), for: UIControl.Event.touchUpInside)

        rsview.return.addTarget(self, action: #selector(PlaygroundViewController.backRS(_:)), for: UIControl.Event.touchUpInside)
        
        
        self.view.addSubview(rsview)
    }
    
    @objc func rowInsertOperation() {
        if isCSV {
//            takeDailyBackup(msg: "before_rowInsert_")
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
//            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
//            appd.wsSheetIndex = sheetIdx!
//            print("wsSheetIndex",appd.wsSheetIndex)
            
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
            
            content = content.filter { $0 != "" }
            locationInExcel = locationInExcel.filter { $0 != "" }
            print("newcontent(col,row)",content)
            print("newExcellocation(col,row)",locationInExcel)
            
            
//            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
//            let rlt = serviceInstance.testRangeOperationsBox(fp: appd.imported_xlsx_file_path,content: content, locationInExcel:locationInExcel )
//            
//            if rlt == nil{
//                print("Something went wrong")
//                return
//            }
            
            if !isExcel {
                saveAsLocalJson(filename: "csv_sheet1")
                let initialIdx = appd.sheetNameIds.first ?? "-1"
                isExcelSheetData(sheetIdx: Int(initialIdx)!)
            }
            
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
            tempRangeSelected = []
            
            
            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
                //                self.present(targetViewController, animated: true, completion: nil)
                //self.loadExcelSheet(idx: appd.wsSheetIndex){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                //}
                
            }
        }
    }
    
    
    @objc func rowDeleteOperation() {
        if isCSV {
//            takeDailyBackup(msg: "before_rowDelete_")
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
//            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
//            appd.wsSheetIndex = sheetIdx!
//            print("wsSheetIndex",appd.wsSheetIndex)
//            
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
                    locationInExcel[i] = ""
                    content[i] = ""
                    tcolor[i] = ""
                    textsize[i] = ""
                    bgcolor[i] = ""
                } else if row > minRow {
                    //shift + 1
                    let newRow = row - numberOfRowsToDelete
                    location[i] = "\(col),\(newRow)"
                    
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
            
            content = content.filter { $0 != "" }
            locationInExcel = locationInExcel.filter { $0 != "" }
            print("newcontent(col,row)",content)
            print("newExcellocation(col,row)",locationInExcel)
            
            
//            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
//            let rlt = serviceInstance.testRangeOperationsBox(fp: appd.imported_xlsx_file_path,content: content, locationInExcel:locationInExcel )
//            
//            if rlt == nil{
//                print("Something went wrong")
//                return
//            }
            if !isExcel {
                saveAsLocalJson(filename: "csv_sheet1")
                let initialIdx = appd.sheetNameIds.first ?? "-1"
                isExcelSheetData(sheetIdx: Int(initialIdx)!)
                initExcelLocation()
            }
            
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
            tempRangeSelected = []
            
            
            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
                //                self.present(targetViewController, animated: true, completion: nil)
                //self.loadExcelSheet(idx: appd.wsSheetIndex){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                //}
                
            }
        }
    }

    
    @objc func columnInsertOperation(){
        if isCSV {
//            takeDailyBackup(msg: "before_colInsert_")
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
//            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
//            appd.wsSheetIndex = sheetIdx!
//            print("wsSheetIndex",appd.wsSheetIndex)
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
            
            content = content.filter { $0 != "" }
            locationInExcel = locationInExcel.filter { $0 != "" }
            print("newcontent(col,row)",content)
            print("newExcellocation(col,row)",locationInExcel)
            
            
//            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
//            let rlt = serviceInstance.testRangeOperationsBox(fp: appd.imported_xlsx_file_path,content: content, locationInExcel:locationInExcel )
//            
//            if rlt == nil{
//                print("Something went wrong")
//                return
//            }
            if !isExcel {
                saveAsLocalJson(filename: "csv_sheet1")
                let initialIdx = appd.sheetNameIds.first ?? "-1"
                isExcelSheetData(sheetIdx: Int(initialIdx)!)
                initExcelLocation()
            }
            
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
            tempRangeSelected = []
            
            
            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
                //                self.present(targetViewController, animated: true, completion: nil)
//                self.loadExcelSheet(idx: appd.wsSheetIndex){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
//                }
                
            }
        }
    }
    
    @objc func columnDeleteOperation() {
        if isCSV {
//            takeDailyBackup(msg: "before_colDel_")
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
//            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
//            appd.wsSheetIndex = sheetIdx!
//            print("wsSheetIndex",appd.wsSheetIndex)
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
                    locationInExcel[i] = ""
                    content[i] = ""
                    tcolor[i] = ""
                    textsize[i] = ""
                    bgcolor[i] = ""
                } else if col > minCol {
                    let newCol = col - numberOfColsToDelete
                    location[i] = "\(newCol),\(row)"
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
            
            content = content.filter { $0 != "" }
            locationInExcel = locationInExcel.filter { $0 != "" }
            print("newcontent(col,row)",content)
            print("newExcellocation(col,row)",locationInExcel)
            
            
//            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
//            let rlt = serviceInstance.testRangeOperationsBox(fp: appd.imported_xlsx_file_path,content: content, locationInExcel:locationInExcel )
//            
//            if rlt == nil{
//                print("Something went wrong")
//                return
//            }
            
            if !isExcel {
                saveAsLocalJson(filename: "csv_sheet1")
                let initialIdx = appd.sheetNameIds.first ?? "-1"
                isExcelSheetData(sheetIdx: Int(initialIdx)!)
                initExcelLocation()
            }
            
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
            tempRangeSelected = []
            
            
            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
                //                self.present(targetViewController, animated: true, completion: nil)
                //self.loadExcelSheet(idx: appd.wsSheetIndex){
                    // Assuming `collectionView` is your UICollectionView instance
                    if let customLayout = self.myCollectionView.collectionViewLayout as? CustomCollectionViewLayout {
                        customLayout.resetCellAttrsDictionaryItemZindex()
                        customLayout.prepare()
                        customLayout.invalidateLayout() // Call the method on the instance
                        self.myCollectionView.reloadData()
                    } else {
                        print("CustomCollectionViewLayout is not set as the current layout")
                    }
                //}
                
            }
        }
        backRS2()
    }
    
    @objc func clearSelectedCellContent(){
        if isCSV {
//            takeDailyBackup(msg: "before_cellDel_")
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
//            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
//            appd.wsSheetIndex = sheetIdx!
//            print("wsSheetIndex",appd.wsSheetIndex)
            
            for (i,each) in tempRangeSelected.enumerated() {
                let column = each.item
                let row = each.section
                //(column,row) location
                let locIndex = location.firstIndex(of: String(column)+","+String(row))
                if locIndex == nil{
                    continue
                }
                
                
                //excel
                changeaffected.removeAll()
                
                
                if location.count > locIndex!{
                    location[locIndex!] = ""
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
                }
            }
            
            content = content.filter { $0 != "" }
            locationInExcel = locationInExcel.filter { $0 != "" }
            location = location.filter { $0 != "" }
            f_calculated = f_calculated.filter { $0 != "" }
            
//            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
//            let rlt = serviceInstance.testRangeOperationsBox(fp: appd.imported_xlsx_file_path,content: content, locationInExcel:locationInExcel )
//            
//            if rlt == nil{
//                print("Something went wrong")
//                return
//            }
            if !isExcel {
                saveAsLocalJson(filename: "csv_sheet1")
            }
            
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
            tempRangeSelected = []
            
            
            
            
            // Present the target view controller after LoadingFileController's view has appeared
            DispatchQueue.main.async {
                //                self.present(targetViewController, animated: true, completion: nil)
                
               
                self.csvSheetLoad(){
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
    
    func csvSheetLoad(completion: (() -> Void)? = nil) {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let initialIdx = appd.sheetNameIds.first ?? "-1"
        isExcelSheetData(sheetIdx: Int(initialIdx)!)
        initExcelLocation()
        calculatormode_update_main()
        completion?()
    }

    @objc func copyPasteSelectedCellContent() {
        
            //
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            let ecol = ExcelHelper().GetExcelColumnName(columnNumber: currentindex.item)
            let alert = UIAlertController(
                title: "Copy & Paste Selected Cell Values",
                message: "Do you want to paste them starting from cell " + ecol + String(currentindex.section) + "?",
                preferredStyle: .alert
            )
            
            alert.addAction(UIAlertAction(title: "Yes", style: .default) { _ in

                //find copy origin point(left top)
                let minCol = self.tempRangeSelected.map { $0.item }.min() ?? 0
                let minRow = self.tempRangeSelected.map { $0.section }.min() ?? 0
                
                //find paste origin point
                let destBaseCol = self.currentindex.item
                let destBaseRow = self.currentindex.section
                
                var locationIndex: [String: Int] = [:]
                locationIndex.reserveCapacity(self.location.count)
                for (idx, loc) in self.location.enumerated() {
                    if locationIndex[loc] == nil {
                        locationIndex[loc] = idx
                    }
                }

                var copyBuffer: [(colOffset: Int, rowOffset: Int, value: String)] = []

                for each in self.tempRangeSelected {
                    if let idx = locationIndex["\(each.item),\(each.section)"] {
                        copyBuffer.append((
                            colOffset: each.item - minCol,
                            rowOffset: each.section - minRow,
                            value: self.content[idx]
                        ))
                    }
                }

                //start copying
                for item in copyBuffer {
                    let destCol = destBaseCol + item.colOffset
                    let destRow = destBaseRow + item.rowOffset
                    let destLocStr = "\(destCol),\(destRow)"

                    if let existingIdx = locationIndex[destLocStr] {
                        self.content[existingIdx] = item.value
                    } else {
                        locationIndex[destLocStr] = self.location.count
                        self.location.append(destLocStr)
                        self.content.append(item.value)
                        self.textsize.append(String(self.selectingSize))
                        self.tcolor.append(self.selectingColor)
                        self.bgcolor.append(self.selectingBgColor)
                        let excelCol = ExcelHelper().GetExcelColumnName(columnNumber: destCol)
                        self.locationInExcel.append("\(excelCol)\(destRow)")
                    }
                }

              

                
                //print("sheet changed",indexPath.item)
                self.stringboxText = ""
                
                print("go to file view")
                self.tempRangeSelected = []
                
                if !self.isExcel {
                    self.saveAsLocalJson(filename: "csv_sheet1")
                    let initialIdx = appd.sheetNameIds.first ?? "-1"
                    self.isExcelSheetData(sheetIdx: Int(initialIdx)!)
                    self.initExcelLocation()
                }
                
                
                // Present the target view controller after LoadingFileController's view has appeared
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
                
            })
            alert.addAction(UIAlertAction(title: "No", style: .cancel){ _ in
            })
            self.present(alert, animated: true)
        
        backRS2()
    }
    
    @objc func fillDateInSelectedCellContent(direction:Int ) {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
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

        for (i, each) in sortedSelection.enumerated() {
            if i == sortedSelection.count - 1 {
                print("This is the last item")
                continue
            }
            let column = each.item
            let row = each.section
            let posKey = "\(column),\(row)"
            
            if let nextDate = calendar.date(byAdding: .day, value: i, to: startDate) {
                let nextDateString = formatter.string(from: nextDate)
                generatedDates.append(nextDateString)
            }

            if let j = location.firstIndex(of: posKey) {
                excelIndice.append(locationInExcel[j])
                
                location.remove(at: j)
                locationInExcel.remove(at: j)
                content.remove(at: j)
                tcolor.remove(at: j)
                textsize.remove(at: j)
                bgcolor.remove(at: j)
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
            let initialIdx = appd.sheetNameIds.first ?? "-1"
            isExcelSheetData(sheetIdx: Int(initialIdx)!)
            initExcelLocation()
        }

        calculatormode_update_main()
        myCollectionView.reloadData()
        backRS2()
    }
    
    @objc func fillFunctionInSelectedCellContent(direction: Int) {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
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

        var excelIndice = [String]()
        var generatedFormulas = [String]()

        for (i, each) in sortedSelection.enumerated() {
            if i == sortedSelection.count - 1 {
                print("This is the last item")
                continue
            }
            let posKey = "\(each.item),\(each.section)"
            
            let colOffset = each.item - firstIndexPath.item
            let rowOffset = each.section - firstIndexPath.section
            let newFormula = shiftFormula(baseFormula, colOffset: colOffset, rowOffset: rowOffset)
            generatedFormulas.append(newFormula)

            if let j = location.firstIndex(of: posKey) {
                excelIndice.append(locationInExcel[j])
                
                location.remove(at: j)
                locationInExcel.remove(at: j)
                content.remove(at: j)
                tcolor.remove(at: j)
                textsize.remove(at: j)
                bgcolor.remove(at: j)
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
            
            
        

        if !isExcel {
            saveAsLocalJson(filename: "csv_sheet1")
            let initialIdx = appd.sheetNameIds.first ?? "-1"
            isExcelSheetData(sheetIdx: Int(initialIdx)!)
            initExcelLocation()
        }
        calculatormode_update_main()
        myCollectionView.reloadData()
        backRS2()
    }

    func shiftFormula(_ formula: String, colOffset: Int, rowOffset: Int) -> String {
        // セル番地（例: A1, B10, AA100）にマッチする正規表現
        let pattern = "([A-Z]+)([0-9]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return formula }
        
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
//    func bannerViewDidReceiveAd(_ bannerView: GADBannerView) {
//        bannerview.isHidden = false
//      print("bannerViewDidReceiveAd")
//    }
//
//    func bannerView(_ bannerView: GADBannerView, didFailToReceiveAdWithError error: Error) {
//        bannerview.isHidden = true
//      print("bannerView:didFailToReceiveAdWithError: \(error.localizedDescription)")
//    }
    
    func getRootDocumentsDirectory() -> URL {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }
    
    func initExcelLocation(){
        //updating locationInExcel(is content already loaded at here?)
        locationInExcel.removeAll()
        for i in 0..<location.count{
            let colStr = location[i].components(separatedBy:",").first
            if let colInt = Int(colStr ?? ""), let rowStr = location[i].components(separatedBy:",").last{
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
        (content,location,COLUMNSIZE,ROWSIZE) = fontcolorClass2.outValues()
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
    
    
    @objc func movetosearchreplace(_ sender:UIButton){
        show3()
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
            customview2 = Customview3(frame: CGRect(x:5,y:50, width: 250,height: 200))
            break
        case 1:
            customview2 = Customview3(frame: CGRect(x:5,y:50, width: 250,height: 200))
            break
        case 2:
            customview2 = Customview3(frame: CGRect(x:5,y:50, width: 250,height: 200))
            break
        case 3:
            customview2 = Customview3(frame: CGRect(x:5,y:50, width: 250,height: 200))
            break
        case 4:
            customview2 = Customview3(frame: CGRect(x:5,y:50, width: 250,height: 200))
            break
        case 5:
            customview2 = Customview3(frame: CGRect(x:5,y:50, width: 250,height: 200))
            break
            
            
            
            
            
        default:
            customview2 = Customview3(frame: CGRect(x:5,y:50, width: 235,height: 200))
            break
            
        }
        
        
        
        
        customview2.layer.borderWidth = 1
        
        customview2.layer.cornerRadius = 8;
        
        
        customview2.layer.borderColor = UIColor.black.cgColor
        
        customview2.closebutton.addTarget(self, action: #selector(close), for: UIControl.Event.touchUpInside)
        
        customview2.quitbutton.addTarget(self, action: #selector(moveToHome), for: UIControl.Event.touchUpInside)
        
        customview2.graphbutton.addTarget(self, action: #selector(graphViewAlert), for: UIControl.Event.touchUpInside)
        
        //customview3.backbutton.addTarget(self, action: #selector(back2(_:)), for: UIControl.Event.touchUpInside)
        
        customview2.csvexportbutton.addTarget(self, action: #selector(exportCSVFromSearchPopup), for: UIControl.Event.touchUpInside)

        // Added in code rather than in Customviewboard3.xib: the panel grows by one row
        // and Exit Playground (pinned to the bottom) moves down to make room.
        customview2.frame.size.height += 44
        let openFileButton = UIButton(type: .system)
        openFileButton.setTitle("Open File", for: .normal)
        openFileButton.translatesAutoresizingMaskIntoConstraints = false
        openFileButton.addTarget(self, action: #selector(confirmOpenFileForPlayground), for: .touchUpInside)
        customview2.addSubview(openFileButton)
        NSLayoutConstraint.activate([
            openFileButton.topAnchor.constraint(equalTo: customview2.csvexportbutton.bottomAnchor, constant: 11),
            openFileButton.centerXAnchor.constraint(equalTo: customview2.csvexportbutton.centerXAnchor),
            openFileButton.heightAnchor.constraint(equalToConstant: 34)
        ])
        
        self.view.addSubview(customview2)
        
    }
    
    
    // MARK: - Open File (read-only import)

    // Copies an xlsx/csv file's values into this scratch sheet (csv_sheet1, the same
    // sidecar Playground already saves to). The picked file is only read, and nothing
    // here goes near Spreadsheet / Form Fill's working files or the Backups screen's
    // restore path (which overwrites those).
    @objc func confirmOpenFileForPlayground() {
        if customview2 != nil {
            customview2.removeFromSuperview()
        }

        var title = "Open File"
        var message = "Load an .xlsx or .csv file's values into Playground? This replaces the current Playground sheet. The file itself isn't changed."
        var choose = "Choose File"
        var cancel = "Cancel"
        let locationstr = (NSLocale.preferredLanguages[0] as String?)!
        if locationstr.contains("fr") {
            title = "Ouvrir un fichier"
            message = "Charger les valeurs d'un fichier .xlsx ou .csv dans Playground ? Cela remplace la feuille Playground actuelle. Le fichier lui-même n'est pas modifié."
            choose = "Choisir un fichier"
            cancel = "Annuler"
        } else if locationstr.contains("de") {
            title = "Datei öffnen"
            message = "Die Werte einer .xlsx- oder .csv-Datei in Playground laden? Das ersetzt das aktuelle Playground-Blatt. Die Datei selbst wird nicht verändert."
            choose = "Datei wählen"
            cancel = "Abbrechen"
        } else if locationstr.contains("da") {
            title = "Åbn fil"
            message = "Indlæse værdierne fra en .xlsx- eller .csv-fil i Playground? Det erstatter det nuværende Playground-ark. Selve filen ændres ikke."
            choose = "Vælg fil"
            cancel = "Annuller"
        } else if locationstr.contains("es") {
            title = "Abrir archivo"
            message = "¿Cargar los valores de un archivo .xlsx o .csv en Playground? Esto reemplaza la hoja actual de Playground. El archivo en sí no se modifica."
            choose = "Elegir archivo"
            cancel = "Cancelar"
        }

        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: choose, style: .default) { [weak self] _ in
            guard let self = self else { return }
            let picker = UIDocumentPickerViewController(
                documentTypes: ["org.openxmlformats.spreadsheetml.sheet", "public.comma-separated-values-text"],
                in: .import)
            picker.delegate = self
            self.present(picker, animated: true, completion: nil)
        })
        alert.addAction(UIAlertAction(title: cancel, style: .cancel, handler: nil))
        present(alert, animated: true, completion: nil)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        switch url.pathExtension.lowercased() {
        case "csv":
            withPlaygroundLoading { [weak self] in
                let parsed = ExcelHelper().parseCSVFile(at: url)
                self?.replacePlaygroundSheet(content: parsed.content, location: parsed.location,
                                             rowSize: parsed.rowSize, columnSize: parsed.columnSize)
            }
        case "xlsx":
            let sheets = ExcelHelper().xlsxSheetList(path: url.path)
            if sheets.count > 1 {
                askWhichSheet(sheets) { [weak self] sheet in
                    self?.importXlsxSheet(url: url, sheetPath: sheet.path)
                }
            } else if let sheet = sheets.first {
                importXlsxSheet(url: url, sheetPath: sheet.path)
            } else {
                showOpenFileFailed()
            }
        default:
            showOpenFileFailed()
        }
    }

    func askWhichSheet(_ sheets: [(name: String, path: String)], completion: @escaping ((name: String, path: String)) -> Void) {
        let alert = UIAlertController(title: "Sheet", message: nil, preferredStyle: .alert)
        for sheet in sheets.prefix(20) {
            alert.addAction(UIAlertAction(title: sheet.name, style: .default) { _ in
                completion(sheet)
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
        present(alert, animated: true, completion: nil)
    }

    func importXlsxSheet(url: URL, sheetPath: String) {
        withPlaygroundLoading { [weak self] in
            guard let self = self else { return }
            guard let parsed = ExcelHelper().readXlsxValues(path: url.path, sheetPath: sheetPath) else {
                self.showOpenFileFailed()
                return
            }
            let appd = UIApplication.shared.delegate as! AppDelegate
            self.replacePlaygroundSheet(content: parsed.content, location: parsed.location,
                                        rowSize: max(appd.DEFAULT_ROW_NUMBER, parsed.maxRow + 10),
                                        columnSize: max(appd.DEFAULT_COLUMN_NUMBER, parsed.maxColumn + 1))
        }
    }

    func replacePlaygroundSheet(content newContent: [String], location newLocation: [String], rowSize: Int, columnSize: Int) {
        // an open graph would still be showing (and selecting into) the old data
        tearDownHostingControllerIfPresent()

        isExcel = false
        content = newContent
        location = newLocation
        textsize = newContent.map { _ in String(selectingSize) }
        bgcolor = newContent.map { _ in selectingBgColor }
        tcolor = newContent.map { _ in selectingColor }
        locationInExcel = []
        ROWSIZE = rowSize
        COLUMNSIZE = columnSize

        saveAsLocalJson(filename: "csv_sheet1")
        csvSheetLoad {
            self.myCollectionView.collectionViewLayout.invalidateLayout()
            self.myCollectionView.reloadData()
        }
    }

    func showOpenFileFailed() {
        let alert = UIAlertController(title: "Open File", message: "This file couldn't be read.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
        present(alert, animated: true, completion: nil)
    }

    // Same overlay + spinner as HomeController. The work still runs on the main thread
    // (parseCSVFile reads AppDelegate); the async hop just lets the spinner paint first.
    func withPlaygroundLoading(_ work: @escaping () -> Void) {
        let overlay = UIView(frame: view.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        let spinner = UIActivityIndicatorView(activityIndicatorStyle: .whiteLarge)
        spinner.center = CGPoint(x: overlay.bounds.midX, y: overlay.bounds.midY)
        spinner.autoresizingMask = [.flexibleTopMargin, .flexibleBottomMargin, .flexibleLeftMargin, .flexibleRightMargin]
        overlay.addSubview(spinner)
        view.addSubview(overlay)
        spinner.startAnimating()

        DispatchQueue.main.async {
            work()
            overlay.removeFromSuperview()
        }
    }

    @objc func quitPlaygroundAction(){
//        let storyboard = UIStoryboard(name: "Main", bundle: nil)

        // The 3D graph feature (setupGraphView) embeds a UIHostingController whose
        // SwiftUI rootView holds a closure capturing self strongly -- self retains it
        // via `children`/hostingController, and the closure retains self back. Only
        // closeGraph() (the graph's own "x" button) broke that cycle; exiting
        // Playground directly while the graph was still open left it fully intact,
        // keeping this whole view controller alive forever regardless of any
        // navigation-level fix. Tear it down here too, non-animated since the screen
        // is going away anyway.
        tearDownHostingControllerIfPresent()

        let targetViewController = self.storyboard!.instantiateViewController(withIdentifier: "LoadingFileController") as! LoadingFileController

        // This screen was reached via HomeController.present(...), a real modal
        // presentation -- presenter and presented view controller hold each other
        // strongly. Swapping window.rootViewController directly (without dismissing
        // first) only drops the window's reference; the old HomeController and this
        // VC keep each other alive forever, leaking both plus everything retained
        // (e.g. CustomCollectionViewLayout's full cellAttrsDictionary). dismiss()
        // as fire-and-forget cleanup to break that pair -- deliberately NOT nesting
        // the root swap inside its completion, since when this VC was instead
        // reached via another moveToX root swap (no presentation involved, e.g. from
        // ViewController/FileFillViewController's own moveToPlayground()) there is
        // nothing to dismiss and the completion handler firing in that case isn't
        // something to depend on; the swap below always runs regardless. (An earlier
        // version of this fix nested the swap inside the completion, which left this
        // exact "Exit Playground" button non-functional whenever Playground was
        // reached via a root swap instead of a presentation.)
        self.dismiss(animated: false, completion: nil)
        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let window = windowScene.windows.first(where: { $0.isKeyWindow }) {

            window.rootViewController = targetViewController

            UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve, animations: nil, completion: nil)
        }

    }

    @objc func moveToHome(){
        // See quitPlaygroundAction() above for why this has to run before leaving.
        tearDownHostingControllerIfPresent()

        let storyboard = UIStoryboard(name: "Main", bundle: nil)
        let targetViewController = storyboard.instantiateViewController(withIdentifier: "Home") as! HomeController

        // Playground keeps no dedicated working file of its own (unlike FileFillViewController's
        // "_ff" copy), so whatever file it had open stays on appd.imported_xlsx_file_path unless
        // cleared here -- otherwise the next screen opened from Home would inherit it.
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        appd.imported_xlsx_file_path = ""

        // See quitPlaygroundAction() above for why dismiss() runs as fire-and-forget
        // cleanup rather than gating the root swap on its completion firing.
        self.dismiss(animated: false, completion: nil)
        if let window = UIApplication.shared.windows.first(where: { $0.isKeyWindow }) {
            window.rootViewController = targetViewController
            UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve, animations: nil, completion: nil)
        }

    }
    
    @objc func saveOniCloudAction(){
        
        var message = "Do you save this file on iCloud?"
        var yes = "OK"
        var no = "No"
        let locationstr = (NSLocale.preferredLanguages[0] as String?)!
        
        if locationstr.contains( "ja")
        {
            message = "このファイルをiCloudに保存しますか？"
            yes = "はい"
            no = "いいえ"
        }else if locationstr.contains( "fr")
        {
            message = "Enregistrez-vous ce fichier sur iCloud ?"
            yes = "oui"
            no = "non"
        }else if locationstr.contains( "zh"){
            
            message = "您是否将此文件保存在 iCloud 上？"
            yes = "是"
            no = "否"
        }else if locationstr.contains( "de")
        {
            
            message = "Speichern Sie diese Datei in iCloud?"
            yes = "ja"
            no = "nein"
        }else if locationstr.contains( "it")
        {
            
            message = "Salvi questo file su iCloud?"
            yes = "si"
            no = "no"
        }else if locationstr.contains( "ru")
        {
            
            message = "Вы сохраняете этот файл в iCloud?"
            yes = "да"
            no = "нет"
        }else if locationstr.contains("da")
        {
            message = "Gemmer du denne fil på iCloud?"
            yes = "ja"
            no = "nej"
        }else if locationstr.contains("es")
        {
            message = "¿Guardas este archivo en iCloud?"
            yes = "si"
            no = "no"
        }else{
            
        }
        
        
        let alert = UIAlertController(title: "FILE NAME", message: message, preferredStyle: .alert)
        alert.addTextField()
        
        if isExcel{
            //
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            let url = serviceInstance.writeXlsxEmail(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path)
            
            alert.textFields?[0].text = (url?.pathExtension == "xlsx") ? url?.lastPathComponent : "can't find an xlsx file"
            
            let confirmAction = UIAlertAction(title: yes, style: .default, handler: { action in
                let name = alert.textFields![0].text
                if name!.count > 0 {
                    if let url2 = url{
                        self.uploadFileToICloud(url: url2,filename: name!)
                    }
                }
            })
            
            alert.addAction(confirmAction)
            alert.addAction(UIAlertAction(title: no, style: .default, handler: nil))
            
            self.present(alert, animated: true)
            self.customview2.removeFromSuperview()
        }
        
        if isCSV{
            //
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            let url = serviceInstance.writeXlsxEmail(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path)
            //csv
            //save temp content
            var result = content
            for idx in 0..<f_calculated.count{
                if let l_idx = location.index(of: f_location[idx]){
                    result[l_idx] = f_calculated[idx]
                }
            }
            csvexport(result: result)
            
            alert.textFields?[0].text = "tempCSV.csv"
            
            let confirmAction = UIAlertAction(title: yes, style: .default, handler: { action in
                let name = alert.textFields![0].text
                if name!.count > 0 {
                    self.uploadFileToICloudCSV(filename: name!)
                }
            })
            
            alert.addAction(confirmAction)
            alert.addAction(UIAlertAction(title: no, style: .default, handler: nil))
            
            self.present(alert, animated: true)
            self.customview2.removeFromSuperview()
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
        present(targetViewController, animated: true, completion: nil)
        if customview2 != nil{
            customview2.removeFromSuperview()
        }
    }
    
    @objc func filterEmptyContent(){
        var filterContent = [String]()
        var filterLocation = [String]()
        var filterFontSize = [String]()
        var filterFontColor = [String]()
        var filterBgColor = [String]()
        for i in 0..<content.count {
            let check = content[i].replacingOccurrences(of: " ", with: "")
            if check.count != 0{
                filterContent.append(content[i])
                filterLocation.append(location[i])
                
                filterFontSize.append(textsize[i])
                
                
                
                filterFontColor.append(tcolor[i])
                filterBgColor.append(bgcolor[i])
            }
            
        }
        
        content = filterContent
        location = filterLocation
        textsize = filterFontSize
        tcolor = filterFontColor
        bgcolor = filterBgColor
    }
    @objc func saveAsLocalJson(filename:String) {
        filterEmptyContent()
        
        let appDelegate:AppDelegate = UIApplication.shared.delegate as! AppDelegate
        
        let today: Date = Date()
        let dateFormatter: DateFormatter = DateFormatter()
        dateFormatter.dateFormat = "MM-dd-yyyy HH-mm-ss"
        let date = dateFormatter.string(from: today)
        
        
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
        
        
        let test = ReadWriteJSON()
        test.saveJsonFile(source: dict, title: filename)
        
        
        
    }
    
    @objc func deleteLocalJson(filename:String) {
        
        let test = ReadWriteJSON()
        test.deleteJsonFile(title: filename)
    }
    
    @objc func saveJSONAction(_ sender:UIButton){
        
        var message = "Do you save this file?"
        var yes = "OK"
        var no = "No"
        let locationstr = (NSLocale.preferredLanguages[0] as String?)!
        
        if locationstr.contains( "ja")
        {
            message = "このファイルを保存しますか？"
            yes = "はい"
            no = "いいえ"
        }else if locationstr.contains( "fr")
        {
            message = "Enregistrez-vous ce fichier?"
            yes = "oui"
            no = "non"
        }else if locationstr.contains( "zh"){
            
            message = "您保存此文件吗？"
            yes = "是"
            no = "否"
        }else if locationstr.contains( "de")
        {
            
            message = "Speichern Sie diese Datei?"
            yes = "ja"
            no = "nein"
        }else if locationstr.contains( "it")
        {
            
            message = "Salvi questo file?"
            yes = "si"
            no = "no"
        }else if locationstr.contains( "ru")
        {
            
            message = "Вы сохраняете этот файл?"
            yes = "да"
            no = "нет"
        }else if locationstr.contains("sv")
        {
            message = "Sparar du den här filen?"
            yes = "ja"
            no = "nej"
        }else if locationstr.contains("da")
        {
            message = "Gemmer du denne fil?"
            yes = "ja"
            no = "nej"
        }else if locationstr.contains("ar")
        {
            message = "هل تحفظ هذا الملف؟"
            yes = "نعم"
            no = "لا"
            
        }else if locationstr.contains("es")
        {
            message = "¿Guarda este archivo?"
            yes = "si"
            no = "no"
        }else{
            
        }
        
        
        let alert = UIAlertController(title: "FILE NAME", message: message, preferredStyle: .alert)
        alert.addTextField()
        
        if selectedSheet >= localFileName.startIndex && selectedSheet < localFileName.endIndex{
            alert.textFields![0].text = localFileName[selectedSheet]
        }
        
        let confirmAction = UIAlertAction(title: yes, style: .default, handler: { action in
            let name = alert.textFields![0].text
            
            if name!.count > 0 {
                self.saveAsLocalJson(filename:name!.replacingOccurrences(of: " ", with: "_"))
            }
            
            let test = ReadWriteJSON()
            let temp = test.titleJsonFile()
            
            self.localFileName = temp.reversed()
            
            self.FileCollectionView.reloadData()
            
            self.customview2.removeFromSuperview()
            
            self.fileTitle.text = name!.replacingOccurrences(of: " ", with: "_")
            
        })
        
        alert.addAction(confirmAction)
        alert.addAction(UIAlertAction(title: no, style: .default, handler: nil))
        
        self.present(alert, animated: true)
        
        
        
        self.customview2.removeFromSuperview()
        
    }
    
    @objc func deleteJSONAction(_ sender:UIButton){
        
        var message = "Do you delete this file?"
        var yes = "OK"
        var no = "No"
        let locationstr = (NSLocale.preferredLanguages[0] as String?)!
        
        if locationstr.contains( "ja")
        {
            message = "このファイルを削除しますか？"
            yes = "はい"
            no = "いいえ"
        }else if locationstr.contains( "fr")
        {
            message = "Supprimez-vous ce fichier?"
            yes = "oui"
            no = "non"
        }else if locationstr.contains( "zh"){
            
            message = "是否删除此文件？"
            yes = "是"
            no = "否"
        }else if locationstr.contains( "de")
        {
            
            message = "Löschen Sie diese Datei?"
            yes = "ja"
            no = "nein"
        }else if locationstr.contains( "it")
        {
            
            message = "Elimina questo file?"
            yes = "si"
            no = "no"
        }else if locationstr.contains( "ru")
        {
            
            message = "Вы удаляете этот файл?"
            yes = "да"
            no = "нет"
        }else if locationstr.contains("sv")
        {
            message = "Tar du bort den här filen?"
            yes = "ja"
            no = "nej"
        }else if locationstr.contains("da")
        {
            message = "Slet du denne fil?"
            yes = "ja"
            no = "nej"
        }else if locationstr.contains("ar")
        {
            message = "هل تحذف هذا الملف؟"
            yes = "نعم"
            no = "لا"
            
        }else if locationstr.contains("es")
        {
            message = "¿Eliminas este archivo?"
            yes = "si"
            no = "no"
        }else{
            
        }
        
        
        let alert = UIAlertController(title: "FILE NAME", message: message, preferredStyle: .alert)
        alert.addTextField()
        
        
//        if  selectedSheet >= 0 && localFileName.count > 0 {
        if selectedSheet >= localFileName.startIndex && selectedSheet < localFileName.endIndex{
            alert.textFields![0].text = localFileName[selectedSheet]
        }
        
        let confirmAction = UIAlertAction(title: yes, style: .default, handler: { action in
            let name = alert.textFields![0].text
            
            self.deleteLocalJson(filename:name!)
            
            let test = ReadWriteJSON()
            let temp = test.titleJsonFile()
            
            self.localFileName = temp.reversed()
            
            self.FileCollectionView.reloadData()
            
            self.customview2.removeFromSuperview()
            
            self.fileTitle.text = ""
            
        })
        
        alert.addAction(confirmAction)
        alert.addAction(UIAlertAction(title: no, style: .default, handler: nil))
        
        self.present(alert, animated: true)
        
        
        
        self.customview2.removeFromSuperview()
        
    }
    
    @objc func fontediting() {
        
        if Fview != nil {
            Fview.removeFromSuperview()
        }
        
        if customview2 != nil{
            
            customview2.removeFromSuperview()
        }
        
        
        Fview = formatview(frame: CGRect(x:10,y:30, width: 300,height: 150))
        
        
        
        Fview .layer.borderWidth = 1
        
        Fview .layer.cornerRadius = 8;
        
        Fview .layer.borderColor = UIColor.black.cgColor
        
        Fview .color5.layer.borderWidth = 1
        
        Fview .color5.layer.borderColor = UIColor.black.cgColor
        
        Fview.formatBackButton.addTarget(self, action: #selector(PlaygroundViewController.formatbackaction(_:)), for: UIControl.Event.touchUpInside)
        
        Fview.color1.addTarget(self, action: #selector(PlaygroundViewController.c1(_:)), for: UIControl.Event.touchUpInside)
        Fview.color2.addTarget(self, action: #selector(PlaygroundViewController.c2(_:)), for: UIControl.Event.touchUpInside)
        
        Fview.color5.addTarget(self, action: #selector(PlaygroundViewController.c5(_:)), for: UIControl.Event.touchUpInside)
        Fview.color6.addTarget(self, action: #selector(PlaygroundViewController.c6(_:)), for: UIControl.Event.touchUpInside)
        Fview.color7.addTarget(self, action: #selector(PlaygroundViewController.c7(_:)), for: UIControl.Event.touchUpInside)
        Fview.color8.addTarget(self, action: #selector(PlaygroundViewController.c8(_:)), for: UIControl.Event.touchUpInside)
        Fview.color9.addTarget(self, action: #selector(PlaygroundViewController.c9(_:)), for: UIControl.Event.touchUpInside)
        Fview.color10.addTarget(self, action: #selector(PlaygroundViewController.c10(_:)), for: UIControl.Event.touchUpInside)
        Fview.color11.addTarget(self, action: #selector(PlaygroundViewController.c11(_:)), for: UIControl.Event.touchUpInside)
        Fview.color12.addTarget(self, action: #selector(PlaygroundViewController.c12(_:)), for: UIControl.Event.touchUpInside)
        Fview.color13.addTarget(self, action: #selector(PlaygroundViewController.c13(_:)), for: UIControl.Event.touchUpInside)
        Fview.color14.addTarget(self, action: #selector(PlaygroundViewController.c14(_:)), for: UIControl.Event.touchUpInside)
        Fview.color15.addTarget(self, action: #selector(PlaygroundViewController.c15(_:)), for: UIControl.Event.touchUpInside)
        Fview.sizeslider.addTarget(self, action: #selector(PlaygroundViewController.sliderValueChanged(_:)), for: UIControl.Event.valueChanged)
        
        self.view.addSubview(Fview)
        
        
        
    }
    
    @objc func sliderValueChanged(_ sender:Any){
        let rounded = Int(floor(Fview.sizeslider.value))
        Fview.sizelabel.text = String(rounded)
        
        let IP :String = cursor
        
        
        switch UIDevice.current.userInterfaceIdiom {
        case .pad:
            if location.index(of: IP) == nil{
                content.append("")
                location.append(IP)
                textsize.append(String(selectingSize))
                bgcolor.append(selectingBgColor)
                tcolor.append(selectingColor)
            }
            break
            
        default:
            if location.index(of: IP) == nil{
                content.append("")
                location.append(IP)
                textsize.append(String(selectingSize))
                bgcolor.append(selectingBgColor)
                tcolor.append(selectingColor)
            }
            break
        }
        
        
        
        let i = location.index(of: IP)
        textsize[i!] = String(rounded)
        selectingSize = rounded
        
        myCollectionView.reloadData()
        
        saveuserF()
        saveuserD()
        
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
//        numberview.back.addTarget(self, action: #selector(PlaygroundViewController.backactionnum(_:)), for: UIControl.Event.touchUpInside)
//        
//        numberview.plusOne.addTarget(self, action: #selector(PlaygroundViewController.plusAction(_:)), for: UIControl.Event.touchUpInside)
//        
//        
//        numberview.minusOne.addTarget(self, action: #selector(PlaygroundViewController.minusAction(_:)), for: UIControl.Event.touchUpInside)
//        
//        numberview.width_height_selector.setTitle(width, forSegmentAt: 0)
//        numberview.width_height_selector.setTitle(height, forSegmentAt: 1)
//        
//        
//        self.view.addSubview(numberview)
//    }
//    
    
    
    
    //*********************//
    
    
    @objc func formatbackaction(_ sender:UIButton)
    {
        
        
        
        //
        
        //if selectedSheet >= localFileNames.startIndex && selectedSheet < localFileNames.endIndex {
            saveAsLocalJson(filename: "csv_sheet1")
        //}
        
        Fview.removeFromSuperview()
    }
    
    @objc func c1(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=water"
            selectingColor="water"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=water"
            selectingBgColor="water"
        }
        
        fonteditmode()
        
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c2(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=brown"
            selectingColor="brown"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=brown"
            selectingBgColor="brown"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c5(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=white"
            selectingColor="white"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=white"
            selectingBgColor="white"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c6(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=blue"
            selectingColor="blue"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=blue"
            selectingBgColor="blue"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c7(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=magenta"
            selectingColor="magenta"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=magenta"
            selectingBgColor="magenta"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c8(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=red"
            selectingColor="red"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=red"
            selectingBgColor="red"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c9(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=orange"
            selectingColor="orange"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=orange"
            selectingBgColor="orange"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c10(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=black"
            selectingColor="black"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=black"
            selectingBgColor="black"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c11(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=green"
            selectingColor="green"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=green"
            selectingBgColor="green"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c12(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=gray"
            selectingColor="gray"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=gray"
            selectingBgColor="gray"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c13(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=purple"
            selectingColor="purple"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=purple"
            selectingBgColor="purple"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c14(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=yellow"
            selectingColor="yellow"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=yellow"
            selectingBgColor="yellow"
        }
        
        fonteditmode()
        
        //Fview.removeFromSuperview()
        
        
    }
    
    @objc func c15(_ sender:UIButton)
    {
        if Fview.fontsegment.selectedSegmentIndex == 0{
            FONTEDIT = "color=lightGray"
            selectingColor="lightGray"
        }else if Fview.fontsegment.selectedSegmentIndex == 1{
            FONTEDIT = "bg=lightGray"
            selectingBgColor="lightGray"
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
    
    
    
    @objc func resetAll (){
        //reset all
        self.location.removeAll()
        self.content.removeAll()
        self.bgcolor.removeAll()
        self.cursor = String()
        self.tcolor.removeAll()
        self.textsize.removeAll()
        let domain = Bundle.main.bundleIdentifier!
        UserDefaults.standard.removePersistentDomain(forName: domain)
        UserDefaults.standard.synchronize()
        
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        appd.cswLocation.removeAll()
        appd.cshLocation.removeAll()
        appd.customSizedWidth.removeAll()
        appd.customSizedHeight.removeAll()
        appd.sheetNames = [String]()
        saveuserD()
        saveuserF()
        
        let targetViewController = self.storyboard!.instantiateViewController( withIdentifier: "LoadingViewController" )//Landscape
        targetViewController.modalPresentationStyle = .fullScreen
        self.present( targetViewController, animated: true, completion: nil)
        
    }
    
    @objc func plusAction(_ sender:UIButton)
    {
        let indexItem = Int(currentindex.item)
        let indexSection = Int(currentindex.section)
        var plus = 0
        let horrible = UserDefaults.standard
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        
        if indexSection == 0{
            
            (location,content) = fontcolorClass2.horribleMethod4Col(tempArray: location,tempArrayContent: content, colInt: indexItem)
            
            
            plus = COLUMNSIZE+1
            
            horrible.set(plus, forKey: "NEWCsize")
            horrible.synchronize()
            
            
            
        }else if indexItem == 0{
            
            (location,content) = fontcolorClass2.horribleMethod4Row(tempArray: location,tempArrayContent: content, rowInt: indexSection)
            
            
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
            saveAsLocalJson(filename: "csv_sheet1")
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
            
            (location,content) = fontcolorClass2.horribleMethod4ColMinus(tempArray: location,tempArrayContent:content , colInt: indexItem)
            
            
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
            
            (location,content) = fontcolorClass2.horribleMethod4RowMinus(tempArray: location,tempArrayContent: content, rowInt: indexSection)
            
            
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
            saveAsLocalJson(filename: "csv_sheet1")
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
                        var product = ""
                        for i in 0 ..< Int(ary[1])!{
                            product = product + ary[0] + ":"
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
    @objc func copyText(){
        
//        cursor = String(currentindex!.item)+","+String(currentindex!.section)
//        if location.contains(cursor){
//            let i = location.index(of: cursor)
//
//            datainputview.stringbox.text = datainputview.stringbox.text  + content[i!]
//
//            //new functionality
//            let ary = datainputview.stringbox.text.components(separatedBy: "+")
//            for i in 0..<COLUMNSIZE {
//                for j in 0..<ary.count {
//                    if ary[j].contains(getExcelColumnName(columnNumber:COLUMNSIZE-i)){
//                        let item = ary[j].replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "")
//                        let row = numberOnlyString(text: item)
//
//                        if row.count > 0{
//                            let original = getExcelColumnName(columnNumber:COLUMNSIZE-i)
//                            let change = item.replacingOccurrences(of: original, with: String(COLUMNSIZE-i) + ",")
//                            changeaffected.append(change)
//                        }
//                    }
//                }
//            }
//        }
        
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        appd.collectionViewCellSizeChanged = 0
        //pasteboard2.string = ""
        
        
        
        fontcolorClass2.storeValues(rl:location,rc:content,rsize:ROWSIZE,csize:COLUMNSIZE)
        
        
        var element :String = datainputview.stringbox.text!
        datainputview.stringbox.text = ""
        
        //add more complicated functionality
        if autoComplete(src: element).count > 1 {
            element = autoComplete(src: element)
        }
        
        
        let IP :String = cursor   //String(currentindex!.item) + String(currentindex!.section)
        let t_item = IP.components(separatedBy: ",")[0]
        let t_section = IP.components(separatedBy: ",")[1]
        
        let IP_i = Int(t_item)!
        var IP_s = Int(t_section)!
        var checkInt = element.replacingOccurrences(of: "→", with: "").replacingOccurrences(of: "↓", with: "")
        
        var collocation = -1
        if element.contains("→"){
            let checkAlpha = alphabetOnlyString(text: element)
            if columnNames.index(of: checkAlpha) != nil {
                collocation = columnNames.index(of: checkAlpha)!
                checkInt = checkInt.replacingOccurrences(of: checkAlpha, with: String(collocation))
            }
        }
        
        if element.contains(" ") && down_bool == true || element.contains(" ") && left_bool == true || element.contains(" ") && up_bool == true || element.contains(" ") && right_bool == true{
            
            element = element.replacingOccurrences(of: "→", with: "").replacingOccurrences(of: "↓", with: "").replacingOccurrences(of: "↑", with: "").replacingOccurrences(of: "←", with: "")
            //20200502
            switch UIDevice.current.userInterfaceIdiom {
            case .phone:
                //storeInput(IPd: IP, elementd: element) implement this function in iphone too? i dont know it is a good idea
                var padAry = element.components(separatedBy: " ")
                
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
                        }
                    }
                }
                else if right_bool{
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
                        }
                    }
                }
                
                break
                
            case .pad:
                
                var padAry = element.components(separatedBy: " ")
                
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
                        }
                    }
                }
                else if up_bool {
                    for idx in 0..<padAry.count{
                        let IPl = String(IP_i) + "," + String(IP_s-idx)
                        if IP_s-idx <= 0 {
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
                            
                        }
                    }
                }
                else if left_bool{
                    for idx in 0..<padAry.count{
                        let IPl = String(IP_i-idx) + "," + String(IP_s)
                        if IP_i-idx <= 0 {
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
                            
                        }
                    }
                }
                else if right_bool{
                    var modulo = 0
                    for idx in 0..<padAry.count{
                        modulo = idx % 8
                        if modulo == 0 {
                            IP_s += 1
                        }
                        let IPl = String(IP_i+modulo + 1) + "," + String(IP_s)
                     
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
                        }
                    }
                }
                
                break
                
            default:
                storeInput(IPd: IP, elementd: element)
                break
            }
            pasteboard2.string = clipboard
        }
        
        stringboxText = ""
        myCollectionView.reloadData()
        
    }
    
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
                    textsize.append(String(selectingSize))
                    bgcolor.append(selectingBgColor)
                    tcolor.append(selectingColor)
                }
                break
                
            default:
                for _ in 0..<location.count{
                    textsize.append(String(selectingSize))
                    bgcolor.append(selectingBgColor)
                    tcolor.append(selectingColor)
                }
                break
            }
        }
        
        //FOR COLLECTIONVIEW
        if (UserDefaults.standard.object(forKey: "NEW_CELL_WIDTH") != nil) {
            appd.customSizedWidth = UserDefaults.standard.object(forKey: "NEW_CELL_WIDTH") as! Array
        }
        
        if (UserDefaults.standard.object(forKey: "NEW_CELL_HEIGHT") != nil) {
            appd.customSizedHeight = UserDefaults.standard.object(forKey: "NEW_CELL_HEIGHT") as! Array
        }
        
        if (UserDefaults.standard.object(forKey: "NEW_CELL_WIDTH_LOCATION") != nil) {
            appd.cswLocation = UserDefaults.standard.object(forKey: "NEW_CELL_WIDTH_LOCATION") as! Array
        }
        
        if (UserDefaults.standard.object(forKey: "NEW_CELL_HEIGHT_LOCATION") != nil) {
            appd.cshLocation = UserDefaults.standard.object(forKey: "NEW_CELL_HEIGHT_LOCATION") as! Array
        }
        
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
        
        
        fontcolorClass2.storeValues(rl:location,rc:content,rsize:ROWSIZE,csize:COLUMNSIZE)
        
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
//                            let rlt = excelEntry(srcString: each, cellId: alphabet + String(IP_s+idx)) ?? true
//                            if(!rlt){
//                                
//                                if (!rlt) {
//                                    let alert = UIAlertController(
//                                        title: "Something went wrong",
//                                        message: "We recommend loading from backups.",
//                                        preferredStyle: .alert
//                                    )
//
//                                    let loadAction = UIAlertAction(title: "Load from Backups", style: .default) { _ in
//                                        self.moveToBackupsView()
//                                    }
//                                    
//                                    let cancelAction = UIAlertAction(title: "Cancel", style: .cancel, handler: nil)
//
//                                    alert.addAction(loadAction)
//                                    alert.addAction(cancelAction)
//
//                                    self.present(alert, animated: true, completion: nil)
//                                }
//
//                                
//                            }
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
                            //excelEntry(srcString: each, cellId: alphabet + String(IP_s))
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
                            //excelEntry(srcString: each, cellId: alphabet + String(IP_s+idx))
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
                            //excelEntry(srcString: each, cellId: alphabet + String(IP_s))
                        }
                    }
                    datainputview.rightArrow.setImage(UIImage(named: "rightArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
                }
                
                break
                
            default:
                storeInput(IPd: IP, elementd: element)
                let alphabet = getExcelColumnName(columnNumber: IP_i)
                //excelEntry(srcString: element, cellId: alphabet + String(IP_s))
                break
            }
            pasteboard2.string = clipboard
            //It makes better UX by shiftting the selected cell
            changeaffected.removeAll()
            if right_bool{
                currentindex = IndexPath(item:currentindex.item+1, section: currentindex.section)
            }
            
            if down_bool{
                currentindex = IndexPath(item:currentindex.item, section: currentindex.section+1)
            }
            cursor = String(currentindex.item) + "," + String(currentindex.section)
            
            stringboxText = element
            return
        }
        
        
        //it take care of empty string
        storeInput(IPd: IP, elementd: element)
        
        //if element.hasPrefix("="){
        f_content.removeAll()
        f_calculated.removeAll()
        f_location_alphabet.removeAll()
        f_location.removeAll()
        

        
        //always excel, no such thing as csv case
        if element == ""{
            //TODO want to modify xml
            element = " "
        }
        //excelEntry(srcString: element,cellId: getIndexlabel())
        
        //It makes better UX
        changeaffected.removeAll()
        if right_bool{
            currentindex = IndexPath(item:currentindex.item+1, section: currentindex.section)
        }
        
        if down_bool{
            currentindex = IndexPath(item:currentindex.item, section: currentindex.section+1)
        }
        cursor = String(currentindex.item) + "," + String(currentindex.section)
        stringboxText = element
        
        return
    }
    
    @objc func virtual_input(source:String,cellId:String){
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        appd.collectionViewCellSizeChanged = 0
//        let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
//        appd.wsSheetIndex = sheetIdx!
//        print("wsSheetIndex",appd.wsSheetIndex)
        
//        let pasteboard2 = UIPasteboard.general
//        pasteboard2.string = ""
        
        fontcolorClass2.storeValues(rl:location,rc:content,rsize:ROWSIZE,csize:COLUMNSIZE)
        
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
                            //excelEntry(srcString: each, cellId: alphabet + String(IP_s+idx))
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
                            //excelEntry(srcString: each, cellId: alphabet + String(IP_s))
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
                            //excelEntry(srcString: each, cellId: alphabet + String(IP_s+idx))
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
                            //excelEntry(srcString: each, cellId: alphabet + String(IP_s))
                        }
                    }
                }
                
                break
                
            default:
                storeInput(IPd: IP, elementd: element)
                let alphabet = getExcelColumnName(columnNumber: IP_i)
                //excelEntry(srcString: element, cellId: alphabet + String(IP_s))
                break
            }
            pasteboard2.string = clipboard
            //It makes better UX
            changeaffected.removeAll()
            if right_bool{
                currentindex = IndexPath(item:currentindex.item+1, section: currentindex.section)
            }
            
            if down_bool{
                currentindex = IndexPath(item:currentindex.item, section: currentindex.section+1)
            }
            cursor = String(currentindex.item) + "," + String(currentindex.section)
            return
        }
        
        //it take care of empty string
        storeInput(IPd: IP, elementd: element)
        
        //if element.hasPrefix("="){
        f_content.removeAll()
        f_calculated.removeAll()
        f_location_alphabet.removeAll()
        f_location.removeAll()
        //calculatormode_update_main()

        
        //always excel, no such thing as csv case
        if element == ""{
            //TODO want to modify xml
            element = " "
        }
        //excelEntry(srcString: element,cellId: cellId) //cellId, AB44, A5,B4...
        
        //It makes better UX
        changeaffected.removeAll()
        if right_bool{
            currentindex = IndexPath(item:currentindex.item+1, section: currentindex.section)
        }
        
        if down_bool{
            currentindex = IndexPath(item:currentindex.item, section: currentindex.section+1)
        }
        cursor = String(currentindex.item) + "," + String(currentindex.section)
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
            var numFmt = 0
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            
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
            let f_idx = f_location_alphabet.firstIndex(of: getIndexlabelForExcel())
            var calculated = ""
            if (f_idx != nil){
                calculated = f_calculated[f_idx!]
            }
            let isOK = serviceInstance.testUpdateStringBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path, input: element, cellIdxString: cellId,numFmt:numFmt,calculated: f_calculated,calculated_location: f_location_alphabet,content: content, locationInExcel: locationInExcel)
            
            if !(isOK ?? false){
                return false
            }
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
            var numFmt = 0
            let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            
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
            _ = serviceInstance.testUpdateStringBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path, input: element, cellIdxString: cellId,numFmt:numFmt,bulkAry: bka,content: content,locationInExcel: locationInExcel)
            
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
            _ = serviceInstance.testRowsDeleteBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path, rowRange: rowRange, locationInExcel: locationInExcel)
            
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
            _ = serviceInstance.testRowsAddBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path, rowRange: rowRange, locationInExcel: locationInExcel)
            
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
            _ = serviceInstance.testColsAddBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path, colRange: colRange, locationInExcel: locationInExcel)
            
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
            _ = serviceInstance.testColsDeleteBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path, colRange: colRange, locationInExcel: locationInExcel)
            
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
            
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            let service = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
            
            
            let rlt = service.testGetSheetDataBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path)
            
            
            if rlt == nil{
                print("Error: sheetData is nil")
                return
            }
            excelAddSheet(filename: filename,copySheetData: rlt!)
        }
        
        
    }
    
    func excelAddSheet(filename:String = "", copySheetData:String = "")
    {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        if isExcel {
            
            
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            
            
            print("wsSheetIndex",appd.wsSheetIndex)
            var message = "Set a sheet name."
            var yes = "OK"
            var no = "No"
            let locationstr = (NSLocale.preferredLanguages[0] as String?)!
            
            
            let alert = UIAlertController(title: "SHEET NAME", message: message, preferredStyle: .alert)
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
            
                _ = serviceInstance.testAddSheetBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path,filename: name!,copySheetData: copySheetData)
                
                //Not got a new sheet in appd .. seems working
                let ic = iCloudViewController()
                ic.getExcelSheetNamesAndIds(path: appd.imported_xlsx_file_path)
                
                let nameId = appd.sheetNames.firstIndex(of: name!)
                //TODO Fetch New One's sheetIndex from xml
                let sheetId = appd.sheetNameIds[nameId!]
                appd.wsSheetIndex = Int(sheetId)!
                
                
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
            let errorAlert = UIAlertController(title: "ERROR", message: "The book needs at least one sheet.", preferredStyle: .alert)
            errorAlert.addAction(UIAlertAction(title: "OK", style: .default))
            self.present(errorAlert, animated: true)
            return
        }
        
        if isExcel {
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            var message = "Set a sheet name."
            var yes = "OK"
            var no = "No"
            let locationstr = (NSLocale.preferredLanguages[0] as String?)!
            
            
            let alert = UIAlertController(title: "SHEET NAME", message: message, preferredStyle: .alert)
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
                _ = serviceInstance.testDeleteSheetBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path,sheetname: name!)
                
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
            let sheetIdx = Int(appd.sheetNameIds[self.currentFileNameCollectionViewIdx.item])
            appd.wsSheetIndex = sheetIdx!
            print("wsSheetIndex",appd.wsSheetIndex)
            var message = "Set a new sheet name."
            var yes = "OK"
            var no = "No"
            let locationstr = (NSLocale.preferredLanguages[0] as String?)!
            
            
            let alert = UIAlertController(title: "NEW SHEET NAME", message: message, preferredStyle: .alert)
            alert.addTextField()
            
            let oldname = localFileNames[currentFileNameCollectionViewIdx.item]
            alert.textFields?[0].text = localFileNames[currentFileNameCollectionViewIdx.item]
            
            let confirmAction = UIAlertAction(title: yes, style: .default, handler: { action in
                
                var name = alert.textFields?[0].text ?? ""
                
                name = name.replacingOccurrences(of: "&", with: "&amp;")
                                         .replacingOccurrences(of: "<", with: "&lt;")
                
                if let index = self.localFileNames.firstIndex(of: name) {
                    let errorAlert = UIAlertController(title: "ERROR", message: "Duplication in sheet names", preferredStyle: .alert)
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
                _ = serviceInstance.testChangeSheetNameBox(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path,sheetname: oldname,newsheetname: name)
                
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
        if elementd.replacingOccurrences(of: " ", with: "").count > 0{
            if location.contains(IPd){
                let i = location.index(of: IPd)
                
                content[i!] = elementd
                location[i!] = IPd
                
                
            }else{
                content.append(elementd)
                location.append(IPd)
                
                switch UIDevice.current.userInterfaceIdiom {
                case .pad:
                    //updated
                    textsize.append(String(selectingSize))
                    bgcolor.append(selectingBgColor)
                    tcolor.append(selectingColor)
                    break
                    
                default:
                    //updated
                    textsize.append(String(selectingSize))
                    bgcolor.append(selectingBgColor)
                    tcolor.append(selectingColor)
                    break
                }
                
            }
        }else{
            if location.contains(IPd){
                if let i = location.index(of: IPd){
                    content.remove(at: i)
                    location.remove(at: i)
                    textsize.remove(at: i)
                    bgcolor.remove(at: i)
                    tcolor.remove(at: i)
                }
                
            }
        }
        
        //updating locationInExcel
        initExcelLocation()
    }
    
    func saveuserD() {
        
        let location1 = UserDefaults.standard
        location1.set(location, forKey: "NEWTMLOCATION")
        location1.synchronize()
        
        let content1 = UserDefaults.standard
        content1.set(content, forKey: "NEWTMCONTENT")
        content1.synchronize()
        
        let appheight = UserDefaults.standard
        appheight.set(COLUMNSIZE, forKey: "NEWCsize")
        appheight.synchronize()
        
        let appheight2 = UserDefaults.standard
        appheight2.set(ROWSIZE, forKey: "NEWRsize")
        appheight2.synchronize()
        
    }
    
    func alphabetOnlyString(text: String) -> String {
        let okayChars = Set("ABCDEFGHIJKLKMNOPQRSTUVWXYZ")
        return text.filter {okayChars.contains($0) }
    }
    
    func saveuserF(){
        
        
        
        let content2 = UserDefaults.standard
        content2.set(bgcolor, forKey: "NEWTMBGCOLOR")
        content2.synchronize()
        
        
        
        let content3 = UserDefaults.standard
        content3.set(tcolor, forKey: "NEWTMTCOLOR")
        content3.synchronize()
        
        let content4 = UserDefaults.standard
        content4.set(textsize, forKey: "NEWTMSIZE")
        content4.synchronize()
        
        
        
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
    
    @objc func exportCSVFromSearchPopup() {
        var result = content
        for idx in 0..<f_calculated.count {
            if let l_idx = location.index(of: f_location[idx]) {
                result[l_idx] = f_calculated[idx]
            }
        }
        csvexport(result: result)

        if customview2 != nil {
            customview2.removeFromSuperview()
        }
        if customview3 != nil {
            customview3.removeFromSuperview()
        }

        guard MFMailComposeViewController.canSendMail() else { return }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "MM-dd-yyyy HH-mm-ss"
        let date = dateFormatter.string(from: Date())

        let mail = MFMailComposeViewController()
        mail.mailComposeDelegate = self
        mail.setSubject("from ios")
        mail.addAttachmentData(data!, mimeType: "text/csv", fileName: date + ".csv")

        present(mail, animated: true)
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
    
    @objc func calculatormode_update_main(isFullupdate: Bool = true){
        if isFullupdate {
            f_calculated.removeAll()
            f_location.removeAll()
            f_location_alphabet.removeAll()
        }
      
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
                if index<locationInExcel.count{
                    // Trimmed once here so every downstream use of
                    // literalContent (including the formula-substitution
                    // loop further down) sees the same value -- a stray
                    // leading/trailing whitespace character makes
                    // Double(item) return nil, which silently skips
                    // substituting this cell into any formula that
                    // references it, leaving that formula's result stuck at
                    // "error" even though the value looks perfectly numeric
                    // when displayed. See the matching fix in
                    // ViewController.swift/FileFillViewController.swift.
                    let trimmedItem = item.trimmingCharacters(in: .whitespacesAndNewlines)
                    literalContent.append(trimmedItem)
                    literalLocation.append(location[index])
                    literalLocationInExcel.append(locationInExcel[index])
                    if Double(trimmedItem) != nil{
                        literalResult.append(trimmedItem)
                    }else{
                        literalResult.append("")
                    }
                }else{
                    print("Error at calculationmain "+item,location[index])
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
        let combined = zip(literalLocationInExcel, literalContent).sorted { $0.0.count > $1.0.count }
        
        let sortedCombined = combined.sorted { (a, b) -> Bool in
            if a.0.count != b.0.count {
                return a.0.count > b.0.count
            }
            return a.0 > b.0
        }
        
        //replaceing excelIndex with value if the value alredy exists
        for i in 0..<filteredContent.count {
            //Non Excel Function Expressions
            if !filteredContent[i].hasPrefix("=SUM(") && !filteredContent[i].hasPrefix("=AVERAGE(") && !filteredContent[i].hasPrefix("=MIN(") && !filteredContent[i].hasPrefix("=MAX("){
                for (location, content) in sortedCombined {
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
                if let refIdx = filteredLocationInExcel.firstIndex(of: ref) {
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
                
                for j in 0..<literalLocationInExcel.count {
                    let val = literalContent[j]
                    if Double(val) != nil {
                        currentFormula = applyValue(formula: currentFormula, ref: literalLocationInExcel[j], value: val)
                    }
                }
                
                for j in 0..<filteredResult.count {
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
//                    let res = cs.execute(expression: currentFormula)
//                    if let doubleVal = Double(res ?? "") {
//                        filteredResult[i] = String(doubleVal)
//                    } else {
//                        filteredResult[i] = "Error"
//                    }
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
                
                calculated.insert(i)
            }
            
            if !madeProgress { break }
        }

        //update
        f_calculated = filteredResult
        f_location = filteredLocation
        f_location_alphabet = filteredLocationInExcel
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
    
    func fonteditmode(){
        
        //let IP = IndexPath(row: currentindex.section, section: currentindex.section)
        let IP :String = cursor
        
        if location.index(of: IP) != nil{
            
        }else{
            
            switch UIDevice.current.userInterfaceIdiom {
            case .pad:
                content.append("")
                location.append(IP)
                textsize.append(String(selectingSize))
                bgcolor.append(selectingBgColor)
                tcolor.append(selectingColor)
                break
                
            default:
                content.append("")
                location.append(IP)
                textsize.append(String(selectingSize))
                bgcolor.append(selectingBgColor)
                tcolor.append(selectingColor)
                break
            }
            
        }
        
        let i = location.index(of: IP)
        
        if FONTEDIT.hasPrefix("bg="){
            
            let value = FONTEDIT.replacingOccurrences(of: "bg=", with: "").replacingOccurrences(of: " ", with: "")
            //            bgcolor.append(value.replacingOccurrences(of: " ", with: ""))
            
            bgcolor[i!] = value
            //print("bg",bgcolor[i!])
            
            
        }else if FONTEDIT.hasPrefix("color="){
            
            
            let value2 = FONTEDIT.replacingOccurrences(of: "color=", with: "").replacingOccurrences(of: " ", with: "")
            //            tcolor.append(value2.replacingOccurrences(of: " ", with: ""))
            tcolor[i!] = value2
            //print("font",tcolor[i!])
        }
        
        
        myCollectionView.reloadData()
        
        
    }
    
    
    func deleteall(){
        
        datainputview.stringbox.text=""
    }
    
    
    
    
    
    //https://stackoverflow.com/questions/38894031/swift-how-to-detect-orientation-changes
    
    
    
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        if UIDevice.current.orientation.isLandscape {
            
            orientaion = "L"
            SCREENSIZE2 = size.height
            SCREENSIZE_w2 = size.width
        } else {
            
            orientaion = "P"
            SCREENSIZE2 = size.height
            SCREENSIZE_w2 = size.width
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
    
    func getIndexlabel() -> String{
        
        let column = getExcelColumnName(columnNumber: currentindex.item)
        let row = currentindex.section
        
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
        let row = currentindex.section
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
    @objc func currencyFormat(tempStr:String)->String{
        
        var fp = ""
        var tempD = 0.0
        
        if let calculated = Double(tempStr){
            
            let formatter = NumberFormatter()
            formatter.locale = Locale.current // Change this to another locale if you want to force a specific locale, otherwise this is redundant as the current locale is the default already
            formatter.numberStyle = .currency
            tempD = Double(tempStr)!
            //tipAmountLabel.text = "Tip Amount: \(formattedTipAmount)"
            fp = formatter.string(from: tempD as NSNumber)!
            //removeCrrencySign
            fp = removeSpecialCharsFromFpString(fp)
            return fp
        }
        //https://stackoverflow.com/questions/41558832/how-to-format-a-double-into-currency-swift-3
        return tempStr
    }
    
    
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
            UIView.animate(withDuration: 0.2) {
                if self.KEYBOARDLOCATION < 1.0{
                    self.KEYBOARDLOCATION = keyboardHeight
                }
            }
        }
    }
    
    @objc func keyboardWillHide(_ notification: Notification) {
        if datainputview != nil{
            if pastemode == false && getRefmode == false{
                terminate()
            }
         
        }
        settingCellSelected = false
    }
    
    @objc func moveUp(){
        
        up_bool = !up_bool
        down_bool = false
        right_bool = false
        left_bool = false
        datainputview.downArrow.setImage(UIImage(named: "downArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
        datainputview.rightArrow.setImage(UIImage(named: "rightArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
        datainputview.leftArrow.setImage(UIImage(named: "leftArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
        
        if up_bool{
            datainputview.upArrow.setImage(UIImage(named: "upArwRed")?.withRenderingMode(.alwaysOriginal), for: .normal)
        }else if !up_bool{
            datainputview.upArrow.setImage(UIImage(named: "upArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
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
    @objc func moveLeft(){
        left_bool = !left_bool
        down_bool = false
        right_bool = false
        up_bool = false
        datainputview.downArrow.setImage(UIImage(named: "downArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
        datainputview.rightArrow.setImage(UIImage(named: "rightArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
        datainputview.upArrow.setImage(UIImage(named: "upArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
        
        if left_bool {
            datainputview.leftArrow.setImage(UIImage(named: "leftArwRed")?.withRenderingMode(.alwaysOriginal), for: .normal)
        }else if !left_bool{
            datainputview.leftArrow.setImage(UIImage(named: "leftArwWhite")?.withRenderingMode(.alwaysOriginal), for: .normal)
        }
        
    }
    
    func isExcelSheetData(sheetIdx:Int)->Bool{
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        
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
                print("textsize",textsize)
                bgcolor = sheet1Json.bgcolor
                tcolor = sheet1Json.fontcolor
                COLUMNSIZE = sheet1Json.columnsize
                ROWSIZE = sheet1Json.rowsize
                appd.customSizedWidth = sheet1Json.customcellWidth
                appd.customSizedHeight = sheet1Json.customcellHeight
                appd.cswLocation = sheet1Json.ccwLocation
                appd.cshLocation = sheet1Json.cchLocation
                return true
            }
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
                    textsize.append(String(selectingSize))
                    bgcolor.append(selectingBgColor)
                    tcolor.append(selectingColor)
                }
                break
                
            default:
                for _ in 0..<location.count{
                    textsize.append(String(selectingSize))
                    bgcolor.append(selectingBgColor)
                    tcolor.append(selectingColor)
                }
                break
            }
        }
        
        //FOR COLLECTIONVIEW
        if (UserDefaults.standard.object(forKey: "NEW_CELL_WIDTH") != nil) {
            appd.customSizedWidth = UserDefaults.standard.object(forKey: "NEW_CELL_WIDTH") as! Array
        }
        
        if (UserDefaults.standard.object(forKey: "NEW_CELL_HEIGHT") != nil) {
            appd.customSizedHeight = UserDefaults.standard.object(forKey: "NEW_CELL_HEIGHT") as! Array
        }
        
        if (UserDefaults.standard.object(forKey: "NEW_CELL_WIDTH_LOCATION") != nil) {
            appd.cswLocation = UserDefaults.standard.object(forKey: "NEW_CELL_WIDTH_LOCATION") as! Array
        }
        
        if (UserDefaults.standard.object(forKey: "NEW_CELL_HEIGHT_LOCATION") != nil) {
            appd.cshLocation = UserDefaults.standard.object(forKey: "NEW_CELL_HEIGHT_LOCATION") as! Array
        }
        
        if (UserDefaults.standard.object(forKey: "NEWCsize") != nil) {
            COLUMNSIZE = UserDefaults.standard.object(forKey: "NEWCsize") as! Int
        }
        
        if (UserDefaults.standard.object(forKey: "NEWRsize") != nil) {
            ROWSIZE = UserDefaults.standard.object(forKey: "NEWRsize") as! Int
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
    
    @objc func close(){
        changeaffected.removeAll()
//        if selectedSheet >= 0{
        if selectedSheet >= localFileNames.startIndex && selectedSheet < localFileNames.endIndex{
            saveAsLocalJson(filename: "csv_sheet1")//localFileNames[selectedSheet])
        }
        self.customview2.removeFromSuperview()
    }
    
    //sendEmail
    @objc func excelEmail() {
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        let alert = UIAlertController(title: "File Export via Email", message: "Name the xlsx file", preferredStyle: .alert)
        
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
            self?.proceedToEmail()
        }
        
        let cancelAction = UIAlertAction(title: "Cancel", style: .cancel, handler: nil)
        
        alert.addAction(confirmAction)
        alert.addAction(cancelAction)
        
        self.present(alert, animated: true, completion: nil)
        
    }

    func proceedToEmail() {
        isMail = true
        let serviceInstance = Service(imp_sheetNumber: 0, imp_stringContents: [String](), imp_locations: [String](), imp_idx: [Int](), imp_fileName: "",imp_formula:[String]())
        let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
        //excel file creation
        let url = serviceInstance.writeXlsxEmail(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path)
        
        //save temp content
        var result = content
        for idx in 0..<f_calculated.count{
            if let l_idx = location.index(of: f_location[idx]){
                result[l_idx] = f_calculated[idx]
            }
        }
        csvexport(result: result)
        if MFMailComposeViewController.canSendMail() {
            let today: Date = Date()
            let dateFormatter: DateFormatter = DateFormatter()
            dateFormatter.dateFormat = "MM-dd-yyyy HH-mm-ss"
            var date = dateFormatter.string(from: today)

            let mail = MFMailComposeViewController()
            mail.mailComposeDelegate = self

            mail.setSubject("from ios")

            //creating backup file name

            var fileName = date + "_XLSV_"
            let appd : AppDelegate = UIApplication.shared.delegate as! AppDelegate
            if appd.excelfilename != ""{
                fileName = fileName + appd.excelfilename
                fileName = fileName.removingPercentEncoding!
                if !fileName.hasSuffix(".xlsx"){
                    fileName += ".xlsx"
                }
            }
            
            
            //print("PlaygroundViewController" ,filePath)
            if isExcel, let url2 = url, let fileData = NSData(contentsOfFile: url2.path) {
                mail.addAttachmentData(fileData as Data, mimeType: " application/vnd.openxmlformats-officedocument.spreadsheet", fileName: fileName)
            }else{
                print("noContent")
            }

            //csv
            mail.addAttachmentData(data!, mimeType: "text/csv", fileName: date + ".csv")

            present(mail, animated: true, completion: nil)
            
            isMail = false
        } else {
            // show failure alert
        }
    }


    @objc func filesave() {
        let alert = UIAlertController(
            title: "Save Backup",
            message: "Enter a file name",
            preferredStyle: .alert
        )
        
        // Add text field
        alert.addTextField { textField in
            textField.placeholder = "e.g. backup.xlsx"
        }
        
        // Save action
        // [weak self, weak alert] -- capturing `alert` itself (to read its own text
        // field) inside a closure that `alert` also owns (via addAction) is a
        // self-contained retain cycle: alert -> saveAction -> this closure -> alert.
        // That cycle needs no external reference to persist, so it never breaks on
        // its own even after the alert is dismissed -- and since this closure also
        // captures self, self stays trapped in it forever too. Same fix already
        // applied correctly in excelEmail() above; mirroring it here.
        let saveAction = UIAlertAction(title: "Save", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let fileName = alert?.textFields?.first?.text ?? ""

            if fileName.isEmpty {
                self.showResultAlert(title: "Invalid Name", message: "Please enter a file name.")
                return
            }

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
                fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path,
                filename: fileName
            )

            if url == nil {
                self.showResultAlert(title: "Save Failed", message: "Something went wrong while making a backup.")
            } else {
                self.showResultAlert(title: "Backup Saved", message: "Your file has been saved successfully.")
            }
        }
        
        // Cancel action
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(saveAction)
        
        self.present(alert, animated: true)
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
        let url = serviceInstance.writeXlsxBackup(fp: appd.imported_xlsx_file_path.isEmpty ? "" : appd.imported_xlsx_file_path,isAutoSave: true,msg: msg)
        
        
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
        readAllJsonFiles()
        createxlsxSheet()
        sleep(4)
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
            calculatormode_update_main()
            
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
    
    @objc func sqrtAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=sqrt("
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "sqrt("
        }
    }
    
    @objc func complexAction(){
        
        datainputview.stringbox.text = "=COMPLEX("
        
    }
    
    @objc func piAction(){
        let check = datainputview.stringbox.text.replacingOccurrences(of: " ", with: "")
        if check.count == 0  {
            datainputview.stringbox.text = "=pi"
        }else{
            datainputview.stringbox.text = datainputview.stringbox.text + "pi"
        }
    }
    
    @objc func imsumAction(){
        
        datainputview.stringbox.text = "=IMSUM("
        
    }
    
    @objc func imsubAction(){
        datainputview.stringbox.text = "=IMSUB("
    }
    
    @objc func improAction(){
        datainputview.stringbox.text = "=IMPRODUCT("
    }
    
    @objc func imargAction(){
        datainputview.stringbox.text = "=IMARGUMENT("
    }
    
    @objc func imdivAction(){
        datainputview.stringbox.text = "=IMDIV("
    }
    
    @objc func imabsAction(){
        datainputview.stringbox.text = "=IMABS("
    }
    
    @objc func imrectAction(){
        datainputview.stringbox.text = "=IMRECTANGULAR("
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

        // 1. プレゼンテーションスタイルを「重ね合わせ」に設定
        targetViewController.modalPresentationStyle = .overCurrentContext

        // 2. 遷移先の背景を透明にする（Storyboard側で設定してもOK）
        targetViewController.view.backgroundColor = UIColor.clear

        self.present(targetViewController, animated: true, completion: nil)

    }

    @objc func speechAction(){
        speechInputHelper.toggle(onResult: { [weak self] text in
            self?.datainputview?.stringbox.text = text
        }, onStateChange: { [weak self] isRecording in
            self?.datainputview?.speechButton.tintColor = isRecording ? .systemRed : nil
        })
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
//
//extension FileManager {
//    
//    open func secureCopyItem(at srcURL: URL, to dstURL: URL) -> Bool {
//        do {
//            if FileManager.default.fileExists(atPath: dstURL.path) {
//                try FileManager.default.removeItem(at: dstURL)
//            }
//            try FileManager.default.copyItem(at: srcURL, to: dstURL)
//        } catch (let error) {
//            print("Cannot copy item at \(srcURL) to \(dstURL): \(error)")
//            return false
//        }
//        return true
//    }
//    
//}
//
//extension UIApplication {
//    
//    func getKeyWindow() -> UIWindow? {
//        if #available(iOS 13, *) {
//            return windows.first { $0.isKeyWindow }
//        } else {
//            return keyWindow
//        }
//    }
//    
//    func makeSnapshot() -> UIImage? { return getKeyWindow()?.layer.makeSnapshot() }
//}
//
//
//extension CALayer {
//    func makeSnapshot() -> UIImage? {
//        let scale = UIScreen.main.scale
//        UIGraphicsBeginImageContextWithOptions(frame.size, false, scale)
//        defer { UIGraphicsEndImageContext() }
//        guard let context = UIGraphicsGetCurrentContext() else { return nil }
//        render(in: context)
//        let screenshot = UIGraphicsGetImageFromCurrentImageContext()
//        return screenshot
//    }
//}
//
//extension UIView {
//    func makeSnapshot() -> UIImage? {
//        if #available(iOS 10.0, *) {
//            let renderer = UIGraphicsImageRenderer(size: frame.size)
//            return renderer.image { _ in drawHierarchy(in: bounds, afterScreenUpdates: true) }
//        } else {
//            return layer.makeSnapshot()
//        }
//    }
//}
//
//extension UIImage {
//    convenience init?(snapshotOf view: UIView) {
//        guard let image = view.makeSnapshot(), let cgImage = image.cgImage else { return nil }
//        self.init(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
//    }
//}
//
//extension UICollectionView {
//    
//    func scrollToNextItem() {
//        let scrollOffset = CGFloat(floor(self.contentOffset.x + self.bounds.size.width))
//        self.scrollToFrame(scrollOffset: scrollOffset)
//    }
//    
//    func scrollToPreviousItem() {
//        let scrollOffset = CGFloat(floor(self.contentOffset.x - self.bounds.size.width))
//        self.scrollToFrame(scrollOffset: scrollOffset)
//    }
//    
//    func scrollToFrame(scrollOffset : CGFloat) {
//        guard scrollOffset <= self.contentSize.width - self.bounds.size.width else { return }
//        guard scrollOffset >= 0 else { return }
//        self.setContentOffset(CGPoint(x: scrollOffset, y: self.contentOffset.y), animated: true)
//    }
//    
//}
//
//
//
//
//@IBDesignable class UIMarginLabel: UILabel {
//    
//    @IBInspectable var topInset:       CGFloat = 0
//    @IBInspectable var rightInset:     CGFloat = 0
//    @IBInspectable var bottomInset:    CGFloat = 0
//    @IBInspectable var leftInset:      CGFloat = 0
//    
//    
//    
//    override func drawText(in rect: CGRect) {
//        let insets: UIEdgeInsets = UIEdgeInsets(top: self.topInset, left: self.leftInset, bottom: self.bottomInset, right: self.rightInset)
//        self.setNeedsLayout()
//        return super.drawText(in: UIEdgeInsetsInsetRect(rect, insets))
//    }
//}
//extension Collection {
//    func distance(to index: Index) -> Int { distance(from: startIndex, to: index) }
//}
//extension UIView {
//    func setBorder(width: CGFloat, color: UIColor, sides: UIRectEdge) {
//        layer.borderWidth = width
//        layer.borderColor = color.cgColor
//        
//        // Clear existing borders
//        layer.maskedCorners = []
//        
//        // Apply borders to specified sides
//        if sides.contains(.top) {
//            layer.maskedCorners.insert(.layerMinXMinYCorner)
//            layer.maskedCorners.insert(.layerMaxXMinYCorner)
//        }
//        if sides.contains(.bottom) {
//            layer.maskedCorners.insert(.layerMinXMaxYCorner)
//            layer.maskedCorners.insert(.layerMaxXMaxYCorner)
//        }
//        if sides.contains(.left) {
//            layer.maskedCorners.insert(.layerMinXMinYCorner)
//            layer.maskedCorners.insert(.layerMinXMaxYCorner)
//        }
//        if sides.contains(.right) {
//            layer.maskedCorners.insert(.layerMaxXMinYCorner)
//            layer.maskedCorners.insert(.layerMaxXMaxYCorner)
//        }
//    }
//}
//struct ExcelCell {
//    let excelRef: String // "A1", "B10" など
//    let content: String
//    
//    // ソート用の行番号を取得
//    var rowNumber: Int {
//        return Int(excelRef.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()) ?? 0
//    }
//    
//    // ソート用の列名を取得
//    var columnName: String {
//        return excelRef.components(separatedBy: CharacterSet.decimalDigits).joined()
//    }
//}
