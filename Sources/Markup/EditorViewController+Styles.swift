import AppKit
import MarkupCore

extension EditorViewController {
    /// Gives every line the selection touches the chosen style. List lines
    /// stop being list items.
    @objc func styleChosen(_ sender: NSPopUpButton) {
        let makesPart = sender.selectedTag() == Self.partTag
        guard let style = makesPart ? .heading1 : BlockStyle(rawValue: sender.selectedTag()) else { return }
        let selection = textView.selectedRange()
        var lines = (storage.string as NSString).paragraphRange(for: selection)

        let listLines = lineRanges(in: lines).filter { listItem(at: $0) != nil }
        for line in listLines.reversed() {
            replaceCharacters(in: NSRange(location: line.location, length: 1), with: NSAttributedString())
        }
        lines.length -= listLines.count

        if lines.length > 0 {
            changeAttributes(in: lines) {
                storage.addAttributes(style.attributes, range: lines)
                // Quote in the popup makes a blockquote, of an aside too.
                storage.removeAttribute(.quoteKind, range: lines)
                setPart(makesPart, in: lines)
                if style == .code {
                    // Code keeps its text as typed, without inline styles.
                    for key in NSAttributedString.Key.inlineFormatting {
                        storage.removeAttribute(key, range: lines)
                    }
                } else {
                    storage.removeAttribute(.codeFence, range: lines)
                }
                storage.applyInlineStyles(in: lines)
            }
            undoManager?.setActionName("Change Style")
        }
        if !listLines.isEmpty {
            let location = max(lines.location, selection.location - 1)
            textView.setSelectedRange(NSRange(location: location, length: selection.length == 0 ? 0 : NSMaxRange(lines) - location))
        }
        // An empty last line has no characters to style, so the choice is
        // remembered for it until something is typed.
        let caret = textView.selectedRange().location
        if lineRange(at: caret).length == 0 {
            emptyLineStyle = (caret, style)
            emptyLineFence = nil
            emptyLineQuoteKind = .blockquote
            emptyLineIsPart = makesPart
        }
        updateForSelection()
        view.window?.makeFirstResponder(textView)
    }

    /// The style of the line containing the caret. An empty last line has no
    /// characters, so it takes the style that would be typed into it.
    private var styleAtCaret: BlockStyle {
        let line = lineRange(at: textView.selectedRange().location)
        guard line.length > 0 else {
            return (textView.typingAttributes[.blockStyle] as? Int).flatMap(BlockStyle.init) ?? .paragraph
        }
        return storage.blockStyle(at: line.location)
    }

    /// Makes the typing attributes and the popup match the line at the caret.
    /// NSTextView would otherwise carry the previous line's style into the
    /// start of the next one.
    func updateForSelection() {
        guard !isShowingMarkdown else {
            textView.typingAttributes = Self.markdownAttributes
            return
        }
        defer { updateInlineStyleButtons() }
        let inlineStyles = inlineStylesAtCaret()
        let link = linkForTyping()
        let caret = textView.selectedRange().location
        let line = lineRange(at: caret)
        if let item = listItem(at: line) {
            emptyLineStyle = nil
            textView.typingAttributes = item.lineAttributes.withInlineStyles(inlineStyles, link: link)
            stylePopUp.selectItem(withTag: BlockStyle.paragraph.rawValue)
            stylePopUp.isEnabled = true
            return
        }
        let style: BlockStyle
        if line.length > 0 {
            style = storage.blockStyle(at: line.location)
            emptyLineStyle = nil
        } else if let remembered = emptyLineStyle, remembered.location == caret {
            style = remembered.style
        } else {
            style = .paragraph
            emptyLineStyle = nil
        }
        var attributes = style.attributes.withInlineStyles(inlineStyles, link: link)
        // Typing keeps the line's ID.
        attributes[.headingAnchor] = headingAnchor(in: line)
        if style == .table, line.length > 0 {
            // Typing stays in the cell.
            var cell = style.attributes
            cell[.paragraphStyle] = storage.attribute(.paragraphStyle, at: line.location, effectiveRange: nil)
            cell[.tableHeader] = storage.attribute(.tableHeader, at: line.location, effectiveRange: nil)
            attributes = cell.withInlineStyles(inlineStyles, link: link)
        }
        let part = style == .heading1 && (line.length > 0
            ? storage.attribute(.headingPart, at: line.location, effectiveRange: nil) != nil : emptyLineIsPart)
        if part {
            attributes[.headingPart] = true
            attributes[.paragraphStyle] = Self.partParagraphStyle
        }
        if style == .quote {
            // New quote lines are the same kind.
            let kind = line.length > 0 ? storage.quoteKind(at: line.location) : emptyLineQuoteKind
            attributes = kind.attributes.withInlineStyles(inlineStyles, link: link)
        }
        if style == .code {
            // New code lines belong to the same block.
            attributes[.codeFence] = line.length > 0
                ? storage.attribute(.codeFence, at: line.location, effectiveRange: nil) : emptyLineFence
        }
        textView.typingAttributes = attributes
        stylePopUp.selectItem(withTag: part ? Self.partTag : style.rawValue)
        // A cell can't be given another style.
        stylePopUp.isEnabled = style != .table
    }

    /// Return at the end of a heading starts a paragraph on the new line.
    func insertNewlineAfterHeading() -> Bool {
        let selection = textView.selectedRange()
        let contents = contentsRange(of: lineRange(at: selection.location))
        guard styleAtCaret.isHeading, selection.length == 0,
              selection.location == NSMaxRange(contents) else {
            return false
        }

        textView.insertNewline(nil)
        let newLine = lineRange(at: textView.selectedRange().location)
        if newLine.length > 0 {
            changeAttributes(in: newLine) {
                storage.addAttributes(BlockStyle.paragraph.attributes, range: newLine)
                storage.removeAttribute(.headingPart, range: newLine)
                storage.applyInlineStyles(in: newLine)
            }
        }
        updateForSelection()
        return true
    }
}
