import AppKit
import MarkupCore

/// Tables (`MarkdownTable`), shown as a grid like a word processor's: an
/// `NSTextTable` whose cells are paragraphs, one per cell, row by row, each
/// with a `NSTextTableBlock` in its paragraph style. The header cells are
/// bold (`.tableHeader`) on a shaded background. Saving writes a Markdown
/// table with its columns lined up.
///
/// The table button and Format > Table insert one, Tab and Shift-Tab move
/// between cells, and Return adds a row. Edits that would merge cells, or
/// split one, aren't allowed.
extension EditorViewController {
    /// The number of columns the table popover suggests: the last chosen.
    static var tableColumns = 3

    static let tableBorderColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.25) : NSColor(white: 0, alpha: 0.25)
    }

    static let tableHeaderBackground = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.05)
    }

    // MARK: - Inserting

    /// The table button and Format > Table: asks for the number of columns
    /// in a popover below the button, then inserts the table.
    @objc func insertTable(_ sender: Any?) {
        guard !isShowingMarkdown else { return }
        present(makeTableSizeController(), asPopoverRelativeTo: tableButton.bounds, of: tableButton,
                preferredEdge: tableButton.isFlipped ? .maxY : .minY, behavior: .transient)
    }

    func makeTableSizeController() -> TableSizeController {
        TableSizeController(columns: Self.tableColumns) { [weak self] columns in
            Self.tableColumns = columns
            self?.insertTable(columns: columns)
        }
    }

    /// Inserts an empty table of `columns` columns, a header and one row, on
    /// the caret's line if that is an empty paragraph, or else below the
    /// line (or below the table it is in). The first header cell gets the
    /// caret.
    func insertTable(columns: Int) {
        guard !isShowingMarkdown, columns > 0 else { return }
        var line = lineRange(at: textView.selectedRange().location)
        if isTableLine(line) { line = tableLines(around: line).last! }
        let text = NSMutableAttributedString()
        let location: Int
        if contentsRange(of: line).length == 0, !isTableLine(line) {
            location = line.location
        } else if NSMaxRange(contentsRange(of: line)) == NSMaxRange(line) {
            // The last line, with no newline to end it.
            location = NSMaxRange(line)
            text.append(NSAttributedString(string: "\n", attributes: storage.attributes(at: line.location, effectiveRange: nil)))
        } else {
            location = NSMaxRange(line)
        }
        let separated = isTableLine(line)
        if separated {
            // A blank line keeps the tables apart.
            text.append(NSAttributedString(string: "\n", attributes: BlockStyle.paragraph.attributes))
        }
        let start = location + text.length
        text.append(Self.tableText(MarkdownTable.Table(columns: columns), imageFolders: imageFolders))
        replaceCharacters(in: NSRange(location: location, length: 0), with: text)
        undoManager?.setActionName("Insert Table")
        emptyLineStyle = nil
        select(cell: lineRange(at: start))
        view.window?.makeFirstResponder(textView)
    }

    // MARK: - Building tables

    /// `table` as the editor shows it: one paragraph per cell, each ending
    /// in a newline, so even an empty cell has a character.
    static func tableText(_ table: MarkdownTable.Table, attributes: AttributeList? = nil,
                          imageFolders: [URL]) -> NSAttributedString {
        let textTable = makeTextTable(columns: table.header.count, attributes: attributes)
        let text = NSMutableAttributedString()
        for (row, cells) in ([table.header] + table.rows).enumerated() {
            for (column, cell) in cells.enumerated() {
                let attributes = cellAttributes(in: textTable, row: row, column: column,
                                                alignment: table.alignments[column].textAlignment)
                text.append(inlineText(cell + "\n", attributes: attributes, imageFolders: imageFolders))
            }
        }
        return text
    }

    /// A table as wide as the text, or as Leanpub's `width` attribute has
    /// it, with thin borders between its cells. With `column-widths` for
    /// each column, those are the columns' widths.
    static func makeTextTable(columns: Int, attributes: AttributeList? = nil) -> NSTextTable {
        let table = SizedTextTable()
        table.numberOfColumns = columns
        table.collapsesBorders = true
        table.hidesEmptyCells = false
        table.setContentWidth(min(attributes?.tableWidth ?? 100, 100), type: .percentageValueType)
        if let widths = attributes?.columnWidths, widths.count == columns {
            table.columnWidths = widths
            table.layoutAlgorithm = .fixedLayoutAlgorithm
        } else {
            table.layoutAlgorithm = .automaticLayoutAlgorithm
        }
        return table
    }

    /// The attributes of a cell's text: the cell's block, the column's
    /// alignment and, in the header, bold.
    static func cellAttributes(in table: NSTextTable, row: Int, column: Int,
                               alignment: NSTextAlignment) -> [NSAttributedString.Key: Any] {
        let block = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
        block.setWidth(1, type: .absoluteValueType, for: .border)
        block.setBorderColor(tableBorderColor)
        block.setWidth(6, type: .absoluteValueType, for: .padding)
        block.setWidth(8, type: .absoluteValueType, for: .padding, edge: .minX)
        block.setWidth(8, type: .absoluteValueType, for: .padding, edge: .maxX)
        if row == 0 { block.backgroundColor = tableHeaderBackground }
        if let widths = (table as? SizedTextTable)?.columnWidths, widths.indices.contains(column) {
            // A share of the table's width, as the column widths add up.
            let total = widths.reduce(0, +)
            block.setValue(100 * widths[column] / total, type: .percentageValueType, for: .width)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.textBlocks = [block]
        paragraph.alignment = alignment
        var attributes = BlockStyle.table.attributes
        attributes[.paragraphStyle] = paragraph
        attributes[.tableHeader] = row == 0 ? true : nil
        return attributes.withInlineStyles([])
    }

    // MARK: - Finding cells

    /// The table cell that the paragraph at `location` is, if it is one.
    func tableBlock(at location: Int) -> NSTextTableBlock? {
        guard location < storage.length else { return nil }
        return (storage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)?
            .textBlocks.last as? NSTextTableBlock
    }

    /// Whether `line` is a table cell.
    func isTableLine(_ line: NSRange) -> Bool {
        line.length > 0 && tableBlock(at: line.location) != nil
    }

    /// The cells of the table that the cell `line` is in, in order.
    func tableLines(around line: NSRange) -> [NSRange] {
        guard let table = tableBlock(at: line.location)?.table else { return [line] }
        func isInTable(_ line: NSRange) -> Bool { line.length > 0 && tableBlock(at: line.location)?.table === table }
        var first = line
        while first.location > 0 {
            let previous = lineRange(at: first.location - 1)
            guard isInTable(previous) else { break }
            first = previous
        }
        var lines = [first]
        while NSMaxRange(lines.last!) < storage.length {
            let next = lineRange(at: NSMaxRange(lines.last!))
            guard isInTable(next) else { break }
            lines.append(next)
        }
        return lines
    }

    private func columns(of cells: [NSRange]) -> Int {
        max(1, cells.first.flatMap { tableBlock(at: $0.location)?.table.numberOfColumns } ?? 1)
    }

    /// The Markdown of a table's cells.
    func markdownTable(of cells: [NSRange]) -> MarkdownTable.Table {
        let columns = columns(of: cells)
        var rows = stride(from: 0, to: cells.count, by: columns).map { start in
            cells[start..<min(start + columns, cells.count)].map { inlineMarkdown(in: contentsRange(of: $0)) }
        }
        rows[rows.count - 1] += Array(repeating: "", count: columns - rows[rows.count - 1].count)
        let alignments = cells.prefix(columns).map { cell in
            TableAlignment(
                (storage.attribute(.paragraphStyle, at: cell.location, effectiveRange: nil) as? NSParagraphStyle)?.alignment ?? .natural)
        }
        return MarkdownTable.Table(header: rows[0], alignments: alignments, rows: Array(rows.dropFirst()))
    }

    /// Selects a cell's text, so typing replaces it, or puts the caret in an
    /// empty cell.
    private func select(cell: NSRange) {
        let contents = contentsRange(of: cell)
        textView.setSelectedRange(contents)
        textView.scrollRangeToVisible(contents)
        updateForSelection()
    }

    // MARK: - Commands

    /// Adds an empty row below row `row` of the table whose cells are
    /// `cells`, and puts the caret in its first cell.
    private func addTableRow(below row: Int, of cells: [NSRange]) {
        let columns = columns(of: cells)
        let lastCell = cells[min(cells.count, (row + 1) * columns) - 1]
        guard let block = tableBlock(at: lastCell.location) else { return }
        let text = NSMutableAttributedString()
        for column in 0..<columns {
            let alignment = (storage.attribute(.paragraphStyle, at: cells[column].location, effectiveRange: nil)
                as? NSParagraphStyle)?.alignment ?? .natural
            text.append(NSAttributedString(string: "\n", attributes: Self.cellAttributes(
                in: block.table, row: row + 1, column: column, alignment: alignment)))
        }
        let location = NSMaxRange(lastCell)
        replaceCharacters(in: NSRange(location: location, length: 0), with: text)
        undoManager?.setActionName("Add Row")
        select(cell: lineRange(at: location))
    }

    /// Tab and Shift-Tab in a table select the next or previous cell. Tab in
    /// the last cell adds a row. Returns false outside tables.
    func moveToCell(forward: Bool) -> Bool {
        let line = lineRange(at: textView.selectedRange().location)
        guard isTableLine(line) else { return false }
        let cells = tableLines(around: line)
        let index = cells.firstIndex { $0.location == line.location }!
        let target = forward ? index + 1 : index - 1
        if cells.indices.contains(target) {
            select(cell: cells[target])
        } else if target == cells.count {
            addTableRow(below: (cells.count - 1) / columns(of: cells), of: cells)
        }
        return true
    }

    /// Return in a table adds a row below the caret's row. In an empty last
    /// row it ends the table instead: the row becomes an empty paragraph.
    func insertNewlineInTable() -> Bool {
        let selection = textView.selectedRange()
        let line = lineRange(at: selection.location)
        guard isTableLine(line) else { return false }
        let cells = tableLines(around: line)
        let columns = columns(of: cells)
        let row = cells.firstIndex { $0.location == line.location }! / columns
        let rowCells = cells[(row * columns)..<min(cells.count, (row + 1) * columns)]
        let isLastRow = rowCells.last?.location == cells.last?.location
        guard row > 0, isLastRow, rowCells.allSatisfy({ contentsRange(of: $0).length == 0 }) else {
            addTableRow(below: row, of: cells)
            return true
        }
        let rowRange = NSRange(location: rowCells.first!.location, length: NSMaxRange(rowCells.last!) - rowCells.first!.location)
        replaceCharacters(in: rowRange, with: NSAttributedString(string: "\n", attributes: BlockStyle.paragraph.attributes))
        undoManager?.setActionName("End Table")
        textView.setSelectedRange(NSRange(location: rowRange.location, length: 0))
        updateForSelection()
        return true
    }

    // MARK: - Keeping tables whole

    /// Whether to let the text view replace `range` with `replacement`. Within
    /// one cell anything goes, except that a newline would split the cell,
    /// so it is typed as a space. Otherwise an edit may remove whole rows,
    /// but not merge cells or join a paragraph onto one.
    func allowsTableEdit(in range: NSRange, replacement: String) -> Bool {
        let touched = lineRanges(in: range).filter(isTableLine)
        let end = NSMaxRange(range)
        // Deleting the newline before a table from inside a line would join
        // that line onto the first cell.
        if range.length > 0, end < storage.length, isTableLine(lineRange(at: end)), !isTableLine(lineRange(at: end - 1)),
           lineRange(at: range.location).location != range.location {
            return false
        }
        guard let first = touched.first else { return true }
        if touched.count == 1, range.location >= first.location, end <= NSMaxRange(contentsRange(of: first)) {
            guard replacement.contains("\n") else { return true }
            let text = replacement.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
            replaceCharacters(in: range, with: NSAttributedString(string: text, attributes: textView.typingAttributes))
            textView.setSelectedRange(NSRange(location: range.location + (text as NSString).length, length: 0))
            return false
        }
        // Every cell touched must go, and with it the rest of its row.
        guard touched.allSatisfy({ $0.location >= range.location && NSMaxRange($0) <= end }) else { return false }
        var checked: Set<Int> = []
        for line in touched {
            let cells = tableLines(around: line)
            guard checked.insert(cells[0].location).inserted else { continue }
            let columns = columns(of: cells)
            for (index, cell) in cells.enumerated() where cell.location >= range.location && NSMaxRange(cell) <= end {
                let row = cells[(index / columns * columns)..<min(cells.count, (index / columns + 1) * columns)]
                guard row.allSatisfy({ $0.location >= range.location && NSMaxRange($0) <= end }) else { return false }
            }
        }
        return true
    }

    /// Gives each cell of the tables that `range` touches the block for its
    /// place, row by row, and bold header cells. Called after every edit, so
    /// adding or removing rows keeps the grid in order.
    func updateTables(in range: NSRange) {
        var updated: Set<Int> = []
        for line in lineRanges(in: range) where isTableLine(line) {
            let cells = tableLines(around: line)
            guard updated.insert(cells[0].location).inserted, let table = tableBlock(at: cells[0].location)?.table
            else { continue }
            let columns = columns(of: cells)
            for (index, cell) in cells.enumerated() {
                let (row, column) = (index / columns, index % columns)
                let block = tableBlock(at: cell.location)
                let isHeader = row == 0
                guard block?.startingRow != row || block?.startingColumn != column
                        || (storage.attribute(.tableHeader, at: cell.location, effectiveRange: nil) != nil) != isHeader
                else { continue }
                let alignment = (storage.attribute(.paragraphStyle, at: cell.location, effectiveRange: nil)
                    as? NSParagraphStyle)?.alignment ?? .natural
                let attributes = Self.cellAttributes(in: table, row: row, column: column, alignment: alignment)
                changeAttributes(in: cell) {
                    storage.addAttribute(.paragraphStyle, value: attributes[.paragraphStyle]!, range: cell)
                    if isHeader {
                        storage.addAttribute(.tableHeader, value: true, range: cell)
                    } else {
                        storage.removeAttribute(.tableHeader, range: cell)
                    }
                    storage.applyInlineStyles(in: cell)
                }
            }
        }
    }

    /// Turns paragraphs around the edit that form a Markdown table, typed or
    /// pasted, into a table. Only an edit that adds a newline does this, so
    /// a table being typed converts when Return ends its delimiter row. The
    /// caret goes to the first cell after the header, adding a row if there
    /// is none.
    func convertTables(after edit: NSRange) {
        guard NSMaxRange(edit) <= storage.length, (storage.string as NSString).substring(with: edit).contains("\n")
        else { return }
        var lines: [NSRange] = []
        var location = lineRange(at: edit.location).location
        // The line above may be a header whose delimiter row was just typed.
        if location > 0 { location = lineRange(at: location - 1).location }
        while location < storage.length, location <= NSMaxRange(edit) {
            let line = lineRange(at: location)
            lines.append(line)
            location = NSMaxRange(line)
        }
        let isParagraph = { (line: NSRange) in
            line.length > 0 && !self.isTableLine(line) && self.listItem(at: line) == nil
                && self.storage.blockStyle(at: line.location) == .paragraph
        }
        let texts = lines.map { isParagraph($0) ? inlineMarkdown(in: contentsRange(of: $0)) : "" }
        var index = 0
        while index < lines.count {
            guard isParagraph(lines[index]),
                  let count = MarkdownTable.rowCount(startingAt: index, in: texts, startsBlock: { !isParagraph(lines[$0]) }),
                  var table = MarkdownTable.table(from: texts[index..<index + count].map { $0 })
            else {
                index += 1
                continue
            }
            if table.rows.isEmpty { table.rows = [Array(repeating: "", count: table.header.count)] }
            // Each cell ends in a newline, which takes the place of the last
            // line's.
            let first = lines[index], last = lines[index + count - 1]
            let range = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
            let text = Self.tableText(table, imageFolders: imageFolders)
            replaceCharacters(in: range, with: text)
            undoManager?.setActionName("Table")
            // An attribute list above it sizes it, and becomes one character.
            var start = first.location
            if start > 0, case let above = lineRange(at: start - 1), case let length = storage.length,
               convertTableAttributeLine(above) {
                start -= length - storage.length
            }
            let cells = tableLines(around: lineRange(at: start))
            select(cell: cells[min(columns(of: cells), cells.count - 1)])
            return
        }
    }
}

/// A table that knows the column widths it was given (`column-widths`), so
/// that cells made later get them too.
final class SizedTextTable: NSTextTable {
    var columnWidths: [Double]?
}

// MARK: - Widths

/// Leanpub's `{width: "100%", column-widths: "20% 20% 60%"}` on the line
/// above a table. The line is hidden, as a comment is, and sizes the table;
/// right-clicking the table offers Table Widths…, which edits it.
extension EditorViewController {
    /// The hidden attribute line above the table whose cells are `cells`,
    /// and its attributes.
    func tableAttributeLine(above cells: [NSRange]) -> (line: NSRange, attributes: AttributeList)? {
        guard let first = cells.first, first.location > 0 else { return nil }
        let line = lineRange(at: first.location - 1)
        guard line.length > 0, !isTableLine(line),
              let markdown = storage.attribute(.markdownComment, at: line.location, effectiveRange: nil) as? String,
              let attributes = AttributeList(line: markdown) else { return nil }
        return (line, attributes)
    }

    /// A paragraph that is an attribute list just above a table or a figure
    /// (an image alone on its line), pasted (`edit` covering it) or with the
    /// caret elsewhere, is hidden and sizes the table, or sets the figure's
    /// attributes. Not while being typed, since it would vanish.
    func convertTableAttributeLine(_ line: NSRange, after edit: NSRange? = nil) -> Bool {
        guard line.length > 0, NSMaxRange(line) < storage.length, !isTableLine(line), listItem(at: line) == nil,
              storage.blockStyle(at: line.location) == .paragraph, !startsWithEscapedBrace(line),
              storage.attribute(.markdownComment, at: line.location, effectiveRange: nil) == nil else { return false }
        let isAboveTable = isTableLine(lineRange(at: NSMaxRange(line)))
        guard isAboveTable || isFigureLine(lineRange(at: NSMaxRange(line))) else { return false }
        let contents = contentsRange(of: line)
        let selection = textView.selectedRange()
        let pasted = edit.map { $0.location <= contents.location && NSMaxRange($0) >= NSMaxRange(contents) } ?? false
        guard pasted || selection.location < line.location || selection.location > NSMaxRange(contents) else { return false }
        let text = inlineMarkdown(in: contents)
        guard let attributes = AttributeList(line: text) else { return false }
        if isAboveTable { resizeTable(at: NSMaxRange(line), to: attributes) }
        replaceCharacters(in: contents, with: Self.hiddenAttributeLine(text, newline: false))
        if !isAboveTable {
            // The figure reads its attributes when laid out.
            textView.layoutManager?.invalidateLayout(forCharacterRange: lineRange(at: contents.location + 2),
                                                     actualCharacterRange: nil)
        }
        if selection.location >= NSMaxRange(contents) {
            // After the line, or at its end: the first cell.
            let shift = contents.length - 1
            textView.setSelectedRange(selection.location > NSMaxRange(contents)
                ? NSRange(location: selection.location - shift, length: selection.length)
                : NSRange(location: contents.location + 2, length: 0))
        }
        return true
    }

    /// Whether `line` is a figure: an image alone on it.
    func isFigureLine(_ line: NSRange) -> Bool {
        let contents = contentsRange(of: line)
        var images: [Int] = []
        storage.enumerateAttribute(.markdownImage, in: contents) { value, run, _ in
            if value != nil { images += Array(run.location..<NSMaxRange(run)) }
        }
        return images.count == 1 && ImageAttachmentCell.isAloneOnLine(at: images[0], in: storage)
    }

    /// An attribute list's hidden line, with or without its newline.
    private static func hiddenAttributeLine(_ markdown: String, newline: Bool) -> NSAttributedString {
        var attributes = BlockStyle.paragraph.attributes
        attributes[.paragraphStyle] = HTMLComment.hiddenLineStyle
        let text = NSMutableAttributedString(attributedString: HTMLComment.attachmentString(markdown: markdown, attributes: attributes))
        if newline { text.append(NSAttributedString(string: "\n", attributes: attributes)) }
        return text
    }

    /// Gives the table with a cell at `location` the widths of
    /// `attributes`, undoably: a new `NSTextTable` for every cell.
    private func resizeTable(at location: Int, to attributes: AttributeList?) {
        let cells = tableLines(around: lineRange(at: location))
        let columns = columns(of: cells)
        let table = Self.makeTextTable(columns: columns, attributes: attributes)
        let range = NSRange(location: cells[0].location, length: NSMaxRange(cells.last!) - cells[0].location)
        changeAttributes(in: range) {
            for (index, cell) in cells.enumerated() {
                let alignment = (storage.attribute(.paragraphStyle, at: cell.location, effectiveRange: nil)
                    as? NSParagraphStyle)?.alignment ?? .natural
                let cellAttributes = Self.cellAttributes(in: table, row: index / columns, column: index % columns,
                                                         alignment: alignment)
                storage.addAttribute(.paragraphStyle, value: cellAttributes[.paragraphStyle]!, range: cell)
            }
        }
    }

    /// The table's width and column widths, as percentages, from its
    /// attribute line; nil where there are none.
    func tableWidths(at location: Int) -> (width: Double?, columns: [Double?]) {
        let cells = tableLines(around: lineRange(at: location))
        let count = columns(of: cells)
        let attributes = tableAttributeLine(above: cells)?.attributes
        let widths = attributes?.columnWidths.flatMap { $0.count == count ? $0 : nil }
        return (attributes?.tableWidth, (0..<count).map { widths?[$0] })
    }

    /// Sets the table's `width` and `column-widths` on the line above it,
    /// keeping its other attributes, and sizes it to them. Without either,
    /// or other attributes, the line goes. Column widths count only when
    /// every column has one.
    func setTableWidths(width: Double?, columnWidths: [Double?], forTableAt location: Int) {
        let cells = tableLines(around: lineRange(at: location))
        guard isTableLine(cells[0]) else { return }
        let existing = tableAttributeLine(above: cells)
        var attributes = existing?.attributes ?? AttributeList(items: [])
        attributes.tableWidth = width
        let widths = columnWidths.compactMap { $0 }
        attributes.columnWidths = widths.count == columnWidths.count && !widths.isEmpty ? widths : nil
        guard attributes != existing?.attributes else { return }
        resizeTable(at: cells[0].location, to: attributes)
        if let existing {
            if attributes.items.isEmpty {
                replaceCharacters(in: existing.line, with: NSAttributedString())
            } else {
                replaceCharacters(in: contentsRange(of: existing.line), with: Self.hiddenAttributeLine(attributes.line, newline: false))
            }
        } else {
            replaceCharacters(in: NSRange(location: cells[0].location, length: 0),
                              with: Self.hiddenAttributeLine(attributes.line, newline: true))
        }
        undoManager?.setActionName("Table Widths")
        updateForSelection()
    }

    /// Adds Table Widths… to the top of `menu` when the character at
    /// `index` is in a table.
    func addTableWidthsItem(to menu: NSMenu, at index: Int) {
        guard !isPlainText, index < storage.length, isTableLine(lineRange(at: index)) else { return }
        let item = NSMenuItem(title: "Table Widths…", action: #selector(showTableWidths(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = index
        item.toolTip = "Leanpub's width and column-widths ({width: \"100%\", column-widths: \"20% 30% 50%\"} above the table)"
        menu.insertItem(.separator(), at: 0)
        menu.insertItem(item, at: 0)
    }

    @objc func showTableWidths(_ sender: NSMenuItem) {
        guard let index = sender.representedObject as? Int, index < storage.length, isTableLine(lineRange(at: index))
        else { return }
        let cells = tableLines(around: lineRange(at: index))
        let controller = makeTableWidthsController(at: index)
        // Below the table's first row.
        guard let layoutManager = textView.layoutManager, let container = textView.textContainer else { return }
        let header = NSRange(location: cells[0].location, length: NSMaxRange(cells[min(columns(of: cells), cells.count) - 1]) - cells[0].location)
        layoutManager.ensureLayout(for: container)
        var rect = layoutManager.boundingRect(forGlyphRange: layoutManager.glyphRange(forCharacterRange: header, actualCharacterRange: nil),
                                              in: container)
        rect = rect.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
        present(controller, asPopoverRelativeTo: rect, of: textView, preferredEdge: .maxY, behavior: .transient)
    }

    func makeTableWidthsController(at location: Int) -> TableWidthsController {
        let widths = tableWidths(at: location)
        return TableWidthsController(width: widths.width, columnWidths: widths.columns) { [weak self] width, columns in
            guard let self, location < storage.length else { return }
            setTableWidths(width: width, columnWidths: columns, forTableAt: location)
            view.window?.makeFirstResponder(textView)
        }
    }
}

/// The Table Widths popover: the table's width and each column's, as
/// percentages, any left empty, and the columns' total. Set writes them.
final class TableWidthsController: NSViewController {
    let widthField = NSTextField()
    private(set) var columnFields: [NSTextField] = []
    let totalLabel = NSTextField(labelWithString: "")
    let setButton = NSButton(title: "Set", target: nil, action: nil)
    let evenButton = NSButton(title: "Even", target: nil, action: nil)
    private let width: Double?
    private let columnWidths: [Double?]
    private let onSet: (Double?, [Double?]) -> Void

    init(width: Double?, columnWidths: [Double?], onSet: @escaping (Double?, [Double?]) -> Void) {
        self.width = width
        self.columnWidths = columnWidths
        self.onSet = onSet
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func text(_ value: Double?) -> String {
        guard let value else { return "" }
        return value == value.rounded() ? String(Int(value)) : String(value)
    }

    private static func value(_ field: NSTextField) -> Double? {
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        let number = Double(text.hasSuffix("%") ? String(text.dropLast()) : text)
        return number.flatMap { $0 > 0 ? $0 : nil }
    }

    private func percentField(_ field: NSTextField, placeholder: String) -> NSStackView {
        field.placeholderString = placeholder
        field.alignment = .right
        field.widthAnchor.constraint(equalToConstant: 52).isActive = true
        field.target = self
        field.action = #selector(set(_:))
        NotificationCenter.default.addObserver(self, selector: #selector(fieldChanged(_:)),
                                               name: NSControl.textDidChangeNotification, object: field)
        let row = NSStackView(views: [field, NSTextField(labelWithString: "%")])
        row.spacing = 2
        return row
    }

    override func loadView() {
        widthField.stringValue = Self.text(width)
        let grid = NSGridView(views: [[NSTextField(labelWithString: "Table width:"), percentField(widthField, placeholder: "100")]])
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        for (index, value) in columnWidths.enumerated() {
            let field = NSTextField()
            field.stringValue = Self.text(value)
            columnFields.append(field)
            grid.addRow(with: [NSTextField(labelWithString: "Column \(index + 1):"), percentField(field, placeholder: "auto")])
        }
        grid.addRow(with: [NSGridCell.emptyContentView, totalLabel])
        totalLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        totalLabel.textColor = .secondaryLabelColor
        updateTotal()

        evenButton.target = self
        evenButton.action = #selector(even(_:))
        evenButton.toolTip = "Gives every column the same width"
        setButton.target = self
        setButton.action = #selector(set(_:))
        setButton.keyEquivalent = "\r"
        let buttons = NSStackView(views: [evenButton, setButton])
        let stack = NSStackView(views: [grid, buttons])
        stack.orientation = .vertical
        stack.alignment = .trailing
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
        ])
        view = container
        preferredContentSize = container.fittingSize
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(widthField)
        widthField.currentEditor()?.selectAll(nil)
    }

    @objc private func fieldChanged(_ notification: Notification) {
        updateTotal()
    }

    /// "Columns total 100%", once every column has a width.
    private func updateTotal() {
        let values = columnFields.map(Self.value)
        if values.allSatisfy({ $0 != nil }) {
            totalLabel.stringValue = "Columns total \(Self.text(values.reduce(0) { $0 + $1! }))%"
        } else {
            totalLabel.stringValue = values.allSatisfy { $0 == nil } ? "Columns sized automatically" : "Give every column a width"
        }
    }

    /// Even: every column the same share, the remainder to the last.
    @objc func even(_ sender: Any?) {
        guard !columnFields.isEmpty else { return }
        let share = 100 / columnFields.count
        for (index, field) in columnFields.enumerated() {
            field.stringValue = String(index == columnFields.count - 1 ? 100 - share * (columnFields.count - 1) : share)
        }
        updateTotal()
    }

    @objc func set(_ sender: Any?) {
        let width = Self.value(widthField)
        let columns = columnFields.map(Self.value)
        if presentingViewController != nil { dismiss(self) }
        onSet(width, columns)
    }
}

private extension TableAlignment {
    init(_ alignment: NSTextAlignment) {
        switch alignment {
        case .left: self = .left
        case .center: self = .center
        case .right: self = .right
        default: self = .none
        }
    }

    var textAlignment: NSTextAlignment {
        switch self {
        case .none: .natural
        case .left: .left
        case .center: .center
        case .right: .right
        }
    }
}

/// The table popover: "Cols:" with a number field and a stepper,
/// and an Insert button. The up and down arrow keys step the number too.
final class TableSizeController: NSViewController, NSTextFieldDelegate {
    static let columnRange = 1...20

    let field = NSTextField()
    let stepper = NSStepper()
    let insertButton = NSButton(title: "Insert", target: nil, action: nil)
    private let onInsert: (Int) -> Void

    init(columns: Int, onInsert: @escaping (Int) -> Void) {
        self.onInsert = onInsert
        super.init(nibName: nil, bundle: nil)
        self.columns = columns
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The number shown, kept within `columnRange`.
    var columns: Int {
        get { Self.clamped(field.integerValue) }
        set {
            let value = Self.clamped(newValue)
            field.integerValue = value
            stepper.integerValue = value
        }
    }

    private static func clamped(_ value: Int) -> Int {
        min(max(value, columnRange.lowerBound), columnRange.upperBound)
    }

    override func loadView() {
        let formatter = NumberFormatter()
        formatter.allowsFloats = false
        formatter.minimum = Self.columnRange.lowerBound as NSNumber
        formatter.maximum = Self.columnRange.upperBound as NSNumber
        field.formatter = formatter
        field.alignment = .right
        field.delegate = self
        field.target = self
        field.action = #selector(fieldChanged(_:))
        field.widthAnchor.constraint(equalToConstant: 44).isActive = true

        stepper.minValue = Double(Self.columnRange.lowerBound)
        stepper.maxValue = Double(Self.columnRange.upperBound)
        stepper.valueWraps = false
        stepper.target = self
        stepper.action = #selector(stepperChanged(_:))

        insertButton.target = self
        insertButton.action = #selector(insert(_:))
        insertButton.keyEquivalent = "\r"

        let row = NSStackView(views: [NSTextField(labelWithString: "Cols:"), field, stepper])
        row.spacing = 6
        let stack = NSStackView(views: [row, insertButton])
        stack.orientation = .vertical
        stack.alignment = .trailing
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        // A margin around the controls. The popover ignores a stack view's
        // edge insets.
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
        ])
        view = container
        preferredContentSize = container.fittingSize
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    @objc private func fieldChanged(_ sender: NSTextField) {
        columns = sender.integerValue
    }

    @objc private func stepperChanged(_ sender: NSStepper) {
        columns = sender.integerValue
    }

    /// Up and down change the number.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        let step = selector == #selector(NSResponder.moveUp(_:)) ? 1 : selector == #selector(NSResponder.moveDown(_:)) ? -1 : 0
        guard step != 0 else { return false }
        columns = Self.clamped(Int(textView.string) ?? columns) + step
        textView.selectAll(nil)
        return true
    }

    @objc func insert(_ sender: Any?) {
        let columns = Self.clamped(Int(field.currentEditor()?.string ?? field.stringValue) ?? self.columns)
        if presentingViewController != nil { dismiss(self) }
        onInsert(columns)
    }
}
