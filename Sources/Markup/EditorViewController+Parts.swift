import AppKit
import MarkupCore

extension NSAttributedString.Key {
    /// True on every character of a level 1 heading that is a part,
    /// Markua's `# Part #`. It is shown centred.
    static let headingPart = NSAttributedString.Key("MarkupHeadingPart")
}

/// Markua's parts: a level 1 heading written `# Part #`, shown centred. The
/// style popup has Part above Heading 1, and typing " #" at the end of a
/// level 1 heading makes it one.
extension EditorViewController {
    /// The style popup's Part item's tag, which isn't a `BlockStyle`.
    static let partTag = 100

    /// The paragraph style of a part's line: centred.
    static let partParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        return style
    }()

    /// Whether `line` is a part's heading.
    func isPart(_ line: NSRange) -> Bool {
        line.length > 0 && storage.blockStyle(at: line.location) == .heading1
            && storage.attribute(.headingPart, at: line.location, effectiveRange: nil) != nil
    }

    /// Makes `range`, lines in Heading 1, a part's, or not. Call inside
    /// `changeAttributes`.
    func setPart(_ isPart: Bool, in range: NSRange) {
        if isPart {
            storage.addAttributes([.headingPart: true, .paragraphStyle: Self.partParagraphStyle], range: range)
        } else {
            storage.removeAttribute(.headingPart, range: range)
        }
    }

    /// Makes a level 1 heading whose text " #" was just typed at the end of
    /// a part, without the " #". Returns whether it did.
    func convertPartSuffix(of line: NSRange, after edit: NSRange) -> Bool {
        guard line.length > 0, storage.blockStyle(at: line.location) == .heading1, !isPart(line),
              listItem(at: line) == nil else { return false }
        let contents = contentsRange(of: line)
        let text = (storage.string as NSString).substring(with: contents)
        guard text.count > 2, text.hasSuffix(" #"), NSMaxRange(edit) == NSMaxRange(contents) else { return false }
        let selection = textView.selectedRange()
        replaceCharacters(in: NSRange(location: NSMaxRange(contents) - 2, length: 2), with: NSAttributedString())
        let heading = lineRange(at: line.location)
        changeAttributes(in: heading) { setPart(true, in: heading) }
        textView.setSelectedRange(NSRange(location: min(selection.location, NSMaxRange(contents) - 2), length: 0))
        updateForSelection()
        return true
    }
}
