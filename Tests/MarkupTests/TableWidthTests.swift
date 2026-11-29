import AppKit
import MarkupCore
import Testing
@testable import Markup

/// Leanpub's {width: "100%", column-widths: "20% 20% 60%"} above a table:
/// hidden, sizing the table, and set from Table Widths….
@MainActor
@Suite struct TableWidthTests {
    let document: MarkdownDocument
    let editor: EditorViewController

    init() {
        _ = NSApplication.shared
        document = MarkdownDocument()
        document.undoManager?.groupsByEvent = false
        document.makeWindowControllers()
        editor = document.editor
    }

    private var textView: EditorTextView { editor.textView }
    private var storage: NSTextStorage { editor.storage }

    private func step(_ action: () -> Void) {
        document.undoManager?.beginUndoGrouping()
        action()
        document.undoManager?.endUndoGrouping()
    }

    static let table = "| a   | b   | c   |\n| --- | --- | --- |\n| 1   | 2   | 3   |\n\nEnd"
    static let sized = #"{width: "80%", column-widths: "20% 20% 60%"}"# + "\n" + table

    private func percentage(_ block: NSTextBlock, _ dimension: NSTextBlock.Dimension) -> CGFloat? {
        block.valueType(for: dimension) == .percentageValueType ? block.value(for: dimension) : nil
    }

    private func columnWidth(_ location: Int) -> CGFloat? {
        editor.tableBlock(at: location).flatMap { percentage($0, .width) }
    }

    @Test func theLineIsHiddenAndSizesTheTable() throws {
        editor.load(markdown: Self.sized)
        #expect(textView.string.hasPrefix("\u{FFFC}\na\n"))
        #expect(storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle === HTMLComment.hiddenLineStyle)
        let table = try #require(editor.tableBlock(at: 2)?.table)
        #expect(table.contentWidthValueType == .percentageValueType && table.contentWidth == 80)
        #expect(columnWidth(2) == 20 && columnWidth(6) == 60)
        #expect(editor.markdown == Self.sized)
        #expect(editor.tableWidths(at: 2).width == 80)
        #expect(editor.tableWidths(at: 2).columns == [20, 20, 60])
        // Laid out so: the third column is three times as wide as the first.
        textView.layoutManager!.ensureLayout(for: textView.textContainer!)
        func cellWidth(_ location: Int) -> CGFloat {
            let layoutManager = textView.layoutManager!
            let block = editor.tableBlock(at: location)!
            let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: location, length: 2), actualCharacterRange: nil)
            return layoutManager.boundsRect(for: block, glyphRange: glyphs).width
        }
        #expect(cellWidth(6) > 2.5 * cellWidth(2))
        // A paragraph above a table that isn't an attribute list stays.
        editor.load(markdown: "Text\n" + Self.table)
        #expect(textView.string.hasPrefix("Text\na\n"))
    }

    @Test func setWritesTheLineAboveAndUndoTakesItAway() {
        editor.load(markdown: "Intro\n" + Self.table)
        step { editor.setTableWidths(width: 100, columnWidths: [20, 30, 50], forTableAt: 8) }
        #expect(editor.markdown == "Intro\n" + #"{width: "100%", column-widths: "20% 30% 50%"}"# + "\n" + Self.table)
        #expect(columnWidth(10) == 30)
        document.undoManager?.undo()
        #expect(editor.markdown == "Intro\n" + Self.table)
        #expect(columnWidth(8) == nil)
        #expect(textView.string.hasPrefix("Intro\na\n"))
    }

    @Test func setKeepsOtherAttributesAndClearingRemovesTheLine() {
        editor.load(markdown: #"{caption: "Sizes", width: "50%"}"# + "\n" + Self.table)
        // A column without a width leaves them all automatic.
        step { editor.setTableWidths(width: 60, columnWidths: [10, nil, 50], forTableAt: 2) }
        #expect(editor.markdown == #"{caption: "Sizes", width: "60%"}"# + "\n" + Self.table)
        step { editor.setTableWidths(width: nil, columnWidths: [nil, nil, nil], forTableAt: 2) }
        #expect(editor.markdown == #"{caption: "Sizes"}"# + "\n" + Self.table)

        editor.load(markdown: #"{width: "50%"}"# + "\n" + Self.table)
        step { editor.setTableWidths(width: nil, columnWidths: [nil, nil, nil], forTableAt: 2) }
        #expect(editor.markdown == Self.table)
        #expect(textView.string.hasPrefix("a\n"))
    }

    @Test func theTableMenuOffersTableWidths() throws {
        editor.load(markdown: "Intro\n" + Self.table)
        let event = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                     windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try #require(editor.textView(textView, menu: NSMenu(), for: event, at: 8))
        #expect(menu.items.first?.title == "Table Widths…")
        let paragraphMenu = try #require(editor.textView(textView, menu: NSMenu(), for: event, at: 1))
        #expect(!paragraphMenu.items.contains { $0.title == "Table Widths…" })
    }

    @Test func thePopoverShowsAndSetsTheWidths() {
        editor.load(markdown: #"{width: "90%"}"# + "\n" + Self.table)
        let controller = editor.makeTableWidthsController(at: 2)
        controller.loadView()
        #expect(controller.widthField.stringValue == "90")
        #expect(controller.columnFields.map(\.stringValue) == ["", "", ""])
        #expect(controller.totalLabel.stringValue == "Columns sized automatically")
        controller.even(nil)
        #expect(controller.columnFields.map(\.stringValue) == ["33", "33", "34"])
        #expect(controller.totalLabel.stringValue == "Columns total 100%")
        controller.widthField.stringValue = "100%"
        step { controller.set(nil) }
        #expect(editor.markdown == #"{width: "100%", column-widths: "33% 33% 34%"}"# + "\n" + Self.table)
    }

    @Test func aPastedLineAboveATableIsHidden() {
        editor.load(markdown: "\n" + Self.table)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        step { textView.insertText(#"{width: "50%"}"#, replacementRange: textView.selectedRange()) }
        #expect(textView.string.hasPrefix("\u{FFFC}\na\n"))
        #expect(editor.tableBlock(at: 2)?.table.contentWidth == 50)
        #expect(textView.selectedRange().location == 2)
        #expect(editor.markdown == #"{width: "50%"}"# + "\n" + Self.table)

        // Typed, it waits until the table is loaded again.
        editor.load(markdown: "\n" + Self.table)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        for character in #"{width: "50%"}"# {
            step { textView.insertText(String(character), replacementRange: textView.selectedRange()) }
        }
        #expect(textView.string.hasPrefix(#"{width: "50%"}"# + "\na\n"))

        // And a Markdown table pasted below one.
        editor.load(markdown: "")
        step { textView.insertText(#"{width: "40%"}"# + "\n| x |\n| - |\n| 1 |\n", replacementRange: textView.selectedRange()) }
        #expect(textView.string.hasPrefix("\u{FFFC}\nx\n"))
        #expect(editor.tableBlock(at: 2)?.table.contentWidth == 40)
    }
}
