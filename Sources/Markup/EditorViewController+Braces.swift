import AppKit
import MarkupCore

extension NSAttributedString.Key {
    /// On a "{" starting a paragraph that was written "\{": Markua reads a
    /// line starting with "{" as an attribute list or directive, so a "{"
    /// that is just text is escaped. One without it is written as it is.
    static let escapedBrace = NSAttributedString.Key("MarkupEscapedBrace")
}

/// Escaping "{" at the start of a paragraph, as Markua needs: `\{` is shown
/// as "{" carrying `.escapedBrace`, and written back with its backslash.
/// "\{" typed at the start of a paragraph becomes one.
extension EditorViewController {
    /// `text` with `.escapedBrace` on its first character, a "{".
    static func markingEscapedBrace(_ text: NSAttributedString) -> NSAttributedString {
        let marked = NSMutableAttributedString(attributedString: text)
        if marked.length > 0, (marked.string as NSString).character(at: 0) == 0x7B {
            marked.addAttribute(.escapedBrace, value: true, range: NSRange(location: 0, length: 1))
        }
        return marked
    }

    /// Whether the line starts with an escaped "{".
    func startsWithEscapedBrace(_ line: NSRange) -> Bool {
        line.length > 0 && storage.attribute(.escapedBrace, at: line.location, effectiveRange: nil) != nil
            && (storage.string as NSString).character(at: line.location) == 0x7B
    }

    /// `markdown`, the Markdown of a paragraph's text starting at `location`,
    /// with a backslash before its "{" if that is escaped.
    func escapingBrace(_ markdown: String, at location: Int) -> String {
        guard markdown.hasPrefix("{"), location < storage.length, listItem(at: lineRange(at: location)) == nil,
              storage.blockStyle(at: location) == .paragraph, startsWithEscapedBrace(lineRange(at: location))
        else { return markdown }
        return "\\" + markdown
    }

    /// "\{" typed or pasted at the start of a paragraph: takes the
    /// backslash away and marks the "{".
    func convertBraceEscape(of line: NSRange, after edit: NSRange) -> Bool {
        guard line.length > 1, listItem(at: line) == nil, !isTableLine(line),
              storage.blockStyle(at: line.location) == .paragraph, edit.location <= line.location + 1 else { return false }
        let string = storage.string as NSString
        guard string.character(at: line.location) == 0x5C, string.character(at: line.location + 1) == 0x7B,
              storage.attribute(.markdownComment, at: line.location, effectiveRange: nil) == nil else { return false }
        let selection = textView.selectedRange()
        replaceCharacters(in: NSRange(location: line.location, length: 1), with: NSAttributedString())
        changeAttributes(in: NSRange(location: line.location, length: 1)) {
            storage.addAttribute(.escapedBrace, value: true, range: NSRange(location: line.location, length: 1))
        }
        let caret = selection.location > line.location ? selection.location - 1 : selection.location
        textView.setSelectedRange(NSRange(location: caret, length: 0))
        return true
    }
}
