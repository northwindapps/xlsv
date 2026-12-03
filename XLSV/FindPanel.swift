//
//  FindPanel.swift
//  XLSV
//
//  Find (no replace) for both Spreadsheet (ViewController) and Form Fill
//  (FileFillViewController). Read-only on purpose: it only moves the cursor,
//  through the controller's normal didSelectItemAt path, so it never touches
//  content/location, shared strings, pending xlsx changes or undo.
//

import UIKit

/// Pure matching over a sheet's parallel arrays -- no UIKit, safe to run off
/// the main thread on array snapshots, and unit-testable.
enum SheetFind {
    struct Match: Equatable {
        let col: Int
        let row: Int
    }

    /// Case-, diacritic- and full/half-width-insensitive "contains" match,
    /// against what the cell *shows*: a formula cell is matched by its
    /// calculated value, not its "=..." text (the same rule the column filter
    /// uses). Header row/column (row 0 / col 0) are skipped. When
    /// `visibleRows` is non-nil (row filter active) only those rows count,
    /// since a hidden row can't be selected. Results are row-major, like
    /// Excel's "search by rows".
    static func matches(query: String,
                        content: [String],
                        location: [String],
                        fLocation: [String],
                        fCalculated: [String],
                        visibleRows: Set<Int>?) -> [Match] {
        guard !query.isEmpty else { return [] }
        var calculated: [String: String] = [:]
        calculated.reserveCapacity(fLocation.count)
        for (i, loc) in fLocation.enumerated() where i < fCalculated.count && calculated[loc] == nil {
            calculated[loc] = fCalculated[i]
        }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        var seen = Set<String>()
        var result: [Match] = []
        let n = min(content.count, location.count)
        for i in 0..<n {
            let loc = location[i]
            guard let comma = loc.firstIndex(of: ","),
                  let col = Int(loc[..<comma]),
                  let row = Int(loc[loc.index(after: comma)...]),
                  col > 0, row > 0 else { continue }
            if let visible = visibleRows, !visible.contains(row) { continue }
            // locationIndex(for:) resolves a duplicated key to its first
            // entry, so only the first one is what the grid shows.
            guard seen.insert(loc).inserted else { continue }
            let text = calculated[loc] ?? content[i]
            if text.range(of: query, options: options) != nil {
                result.append(Match(col: col, row: row))
            }
        }
        result.sort { $0.row != $1.row ? $0.row < $1.row : $0.col < $1.col }
        return result
    }

    static func contains(_ text: String, _ query: String) -> Bool {
        !query.isEmpty && text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil
    }
}

/// Floating one-line bar: [ query field ][ 3/12 ][ ◀ ][ ▶ ][ ✕ ].
/// Return in the field = next match. The controller supplies the search and
/// the jump; the panel only keeps the query, the matches and the position.
final class FindPanel: UIView, UITextFieldDelegate {
    /// Runs the search (async is fine) and calls back on the main thread.
    var search: ((String, @escaping ([SheetFind.Match]) -> Void) -> Void)?
    /// Moves the cursor to the match. Returns false when the cell no longer
    /// shows the query (edited, or another sheet is open) -- the panel then
    /// searches again instead of jumping to a stale address.
    var select: ((SheetFind.Match, String) -> Bool)?
    var onClose: (() -> Void)?

    private let field = UITextField()
    private let countLabel = UILabel()
    private let spinner = UIActivityIndicatorView(activityIndicatorStyle: .medium)
    private var matches: [SheetFind.Match] = []
    private var position = -1
    private var searchedQuery: String?
    private var searching = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        build()
    }

    private func build() {
        backgroundColor = .white
        layer.borderWidth = 1
        layer.borderColor = UIColor(white: 0.8, alpha: 1).cgColor
        layer.cornerRadius = 8

        field.placeholder = PanelStrings.find
        field.borderStyle = .roundedRect
        field.returnKeyType = .search
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.clearButtonMode = .whileEditing
        field.font = .systemFont(ofSize: 15)
        field.delegate = self
        field.addTarget(self, action: #selector(queryChanged), for: .editingChanged)

        countLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        countLabel.textColor = .darkGray
        countLabel.textAlignment = .center
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        spinner.hidesWhenStopped = true

        let prev = makeButton("◀", PanelStrings.findPrevious, #selector(previousTapped))
        let next = makeButton("▶", PanelStrings.findNext, #selector(nextTapped))
        let close = makeButton("✕", PanelStrings.close, #selector(closeTapped))

        let countBox = UIView()
        countBox.translatesAutoresizingMaskIntoConstraints = false
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        countBox.addSubview(countLabel)
        countBox.addSubview(spinner)

        let stack = UIStackView(arrangedSubviews: [field, countBox, prev, next, close])
        stack.axis = .horizontal
        stack.spacing = 4
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            countBox.widthAnchor.constraint(equalToConstant: 64),
            countBox.heightAnchor.constraint(equalTo: stack.heightAnchor),
            countLabel.leadingAnchor.constraint(equalTo: countBox.leadingAnchor),
            countLabel.trailingAnchor.constraint(equalTo: countBox.trailingAnchor),
            countLabel.centerYAnchor.constraint(equalTo: countBox.centerYAnchor),
            spinner.centerXAnchor.constraint(equalTo: countBox.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: countBox.centerYAnchor),
        ])
        updateCount()
    }

    private func makeButton(_ title: String, _ label: String, _ action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 17)
        b.accessibilityLabel = label
        b.addTarget(self, action: action, for: .touchUpInside)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 32).isActive = true
        return b
    }

    func focus() {
        field.becomeFirstResponder()
    }

    func close() {
        field.resignFirstResponder()
        removeFromSuperview()
        onClose?()
    }

    // MARK: - Actions

    @objc private func queryChanged() {
        // Typing invalidates the old result; the next Return/◀/▶ re-searches.
        matches = []
        position = -1
        searchedQuery = nil
        updateCount()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        step(+1)
        return false
    }

    @objc private func nextTapped() { step(+1) }
    @objc private func previousTapped() { step(-1) }
    @objc private func closeTapped() { close() }

    private func step(_ direction: Int) {
        let query = field.text ?? ""
        guard !query.isEmpty, !searching else { return }
        if searchedQuery == query, !matches.isEmpty {
            position = (position + direction + matches.count) % matches.count
            jump(query: query, retried: false)
        } else {
            runSearch(query) { [weak self] in
                guard let self = self, !self.matches.isEmpty else { return }
                self.position = direction > 0 ? 0 : self.matches.count - 1
                self.jump(query: query, retried: true)
            }
        }
    }

    private func jump(query: String, retried: Bool) {
        guard position >= 0, position < matches.count else { return }
        updateCount()
        if select?(matches[position], query) == true || retried { return }
        // Stale match (cell edited or sheet changed): search again and carry
        // on from the same place in reading order.
        let stale = matches[position]
        runSearch(query) { [weak self] in
            guard let self = self, !self.matches.isEmpty else { return }
            self.position = self.matches.firstIndex {
                $0.row > stale.row || ($0.row == stale.row && $0.col >= stale.col)
            } ?? 0
            self.jump(query: query, retried: true)
        }
    }

    private func runSearch(_ query: String, then: @escaping () -> Void) {
        guard let search = search else { return }
        searching = true
        countLabel.text = ""
        spinner.startAnimating()
        search(query) { [weak self] found in
            guard let self = self else { return }
            self.searching = false
            self.spinner.stopAnimating()
            // The user kept typing while this ran -- drop the result.
            guard (self.field.text ?? "") == query else { self.updateCount(); return }
            self.matches = found
            self.searchedQuery = query
            self.position = -1
            self.updateCount()
            then()
        }
    }

    private func updateCount() {
        if searchedQuery == nil {
            countLabel.text = ""
        } else if matches.isEmpty {
            countLabel.text = "0/0"
        } else {
            countLabel.text = "\(max(position, 0) + 1)/\(matches.count)"
        }
    }
}
