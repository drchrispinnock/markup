import AppKit
import MarkupCore

/// Markua's footnotes and endnotes. A reference, `[^1]`, is one attachment
/// character showing the note's number, raised; a definition starting a
/// line, `[^1]: `, one showing the number in a box (`FootnoteAttachmentCell`).
/// Both keep their Markdown (`.markdownFootnote`) to save. Insert >
/// Footnote and Endnote put a reference at the caret and its definition on
/// a new line at the end of the document, where the caret goes to type it.
extension EditorViewController {
    @objc func insertFootnote(_ sender: Any?) {
        insertNote(isEndnote: false)
    }

    @objc func insertEndnote(_ sender: Any?) {
        insertNote(isEndnote: true)
    }

    private func insertNote(isEndnote: Bool) {
        guard !isShowingMarkdown, !isPlainText else { return }
        let selection = textView.selectedRange()
        // The next number not taken by a note of this kind.
        var taken = Set<String>()
        storage.enumerateAttribute(.markdownFootnote, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            if let markdown = value as? String, let note = Footnote(markdown: markdown), note.isEndnote == isEndnote {
                taken.insert(note.tag)
            }
        }
        var number = 1
        while taken.contains(String(number)) { number += 1 }
        let tag = String(number)

        let reference = Footnote(tag: tag, isEndnote: isEndnote)
        let referenceText = Footnote.attachmentString(markdown: reference.markdown, attributes: textView.typingAttributes)
        let at = NSMaxRange(selection)
        replaceCharacters(in: NSRange(location: at, length: 0), with: referenceText)

        // The definition, on a line of its own at the end, after a blank line.
        let paragraph = BlockStyle.paragraph.attributes
        let definition = NSMutableAttributedString()
        let string = storage.string as NSString
        if storage.length > 0 {
            let endsWithNewline = string.character(at: storage.length - 1) == 0x0A
            definition.append(NSAttributedString(string: endsWithNewline ? "\n" : "\n\n", attributes: paragraph))
        }
        let note = Footnote(tag: tag, isEndnote: isEndnote, isDefinition: true)
        definition.append(Footnote.attachmentString(markdown: note.markdown, attributes: paragraph))
        let end = storage.length
        replaceCharacters(in: NSRange(location: end, length: 0), with: definition)
        textView.setSelectedRange(NSRange(location: storage.length, length: 0))
        textView.scrollRangeToVisible(textView.selectedRange())
        view.window?.makeFirstResponder(textView)
        undoManager?.setActionName(isEndnote ? "Insert Endnote" : "Insert Footnote")
        updateForSelection()
    }

    /// Replaces typed or pasted footnote references and definitions that the
    /// edit touched with their attachments. A reference typed at the start of
    /// a line becomes a definition once ": " follows it.
    func convertFootnotes(in line: NSRange, after edit: NSRange) {
        let contents = contentsRange(of: line)
        let string = storage.string as NSString
        for (found, footnote) in Footnote.footnotes(in: string.substring(with: contents)).reversed() {
            let range = NSRange(location: contents.location + found.lowerBound, length: found.count)
            let touched = edit.length > 0
                ? NSIntersectionRange(range, edit).length > 0
                : range.location < edit.location && edit.location < NSMaxRange(range)
            guard touched, !isInlineCode(range), !followsUnclosedBacktick(range, in: contents) else { continue }
            // A definition being typed waits for its space.
            if footnote.isDefinition, !string.substring(with: range).hasSuffix(" "), NSMaxRange(range) == NSMaxRange(contents) {
                continue
            }
            replace(range, withFootnote: string.substring(with: range))
        }
        // "[^1]" converted at the start of a line, then ": " typed.
        let current = lineRange(at: line.location)
        let start = contentsRange(of: current)
        guard start.length >= 3, listItem(at: current) == nil,
              let markdown = storage.attribute(.markdownFootnote, at: start.location, effectiveRange: nil) as? String,
              let footnote = Footnote(markdown: markdown), !footnote.isDefinition,
              (storage.string as NSString).substring(with: NSRange(location: start.location + 1, length: 2)) == ": ",
              NSLocationInRange(edit.location, NSRange(location: start.location + 1, length: 2))
        else { return }
        replace(NSRange(location: start.location, length: 3), withFootnote: markdown + ": ")
    }

    private func replace(_ range: NSRange, withFootnote markdown: String) {
        let selection = textView.selectedRange()
        let note = Footnote.attachmentString(markdown: markdown, attributes: storage.attributes(at: range.location, effectiveRange: nil))
        replaceCharacters(in: range, with: note)
        let caret = selection.location >= NSMaxRange(range) ? selection.location - range.length + 1
            : selection.location > range.location ? range.location + 1
            : selection.location
        textView.setSelectedRange(NSRange(location: caret, length: 0))
    }

    /// Notes are numbered when drawn, from the whole text, so an edit that
    /// adds or takes away one renumbers those after it, which are redrawn.
    func redrawFootnotes(after edit: NSRange, changeInLength delta: Int) {
        guard let layoutManager = textView.layoutManager, storage.length > 0 else { return }
        let string = storage.string as NSString
        let added = NSMaxRange(edit) <= string.length
            && string.rangeOfCharacter(from: CharacterSet(charactersIn: "\u{FFFC}"), range: edit).location != NSNotFound
        guard added || delta < 0 else { return }
        layoutManager.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: storage.length))
    }
}
