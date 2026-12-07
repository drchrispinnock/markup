import AppKit
import MarkupCore

extension NSAttributedString.Key {
    /// A footnote's or endnote's reference or definition (`Footnote`),
    /// exactly as written, on the attachment character that shows it.
    /// Saving and copying write it back.
    static let markdownFootnote = NSAttributedString.Key("MarkupFootnote")
}

extension Footnote {
    /// The attachment character showing the footnote written `markdown`,
    /// with the `attributes` of the text around it.
    @MainActor
    static func attachmentString(markdown: String, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let footnote = Footnote(markdown: markdown)
        let attachment = NSTextAttachment()
        attachment.attachmentCell = FootnoteAttachmentCell()
        var attributes = attributes
        attributes[.attachment] = attachment
        attributes[.markdownFootnote] = markdown
        let kind = footnote?.isEndnote == true ? "Endnote" : "Footnote"
        attributes[.toolTip] = footnote.map { $0.isDefinition ? "\(kind) \($0.tag)" : "\(kind) \($0.tag)" } ?? kind
        return NSAttributedString(string: "\u{FFFC}", attributes: attributes)
    }
}

extension NSAttributedString {
    /// The number the footnote at `index` shows: footnotes are numbered in
    /// the order their references first appear, endnotes apart from them.
    /// A definition shows its reference's number; one with no reference
    /// shows its tag.
    func footnoteNumber(at index: Int) -> String? {
        guard let markdown = attribute(.markdownFootnote, at: index, effectiveRange: nil) as? String,
              let footnote = Footnote(markdown: markdown) else { return nil }
        var tags: [String] = []
        enumerateAttribute(.markdownFootnote, in: NSRange(location: 0, length: length)) { value, run, _ in
            guard let text = value as? String else { return }
            // Adjacent identical references make one run.
            for _ in 0..<run.length {
                guard let other = Footnote(markdown: text), !other.isDefinition, other.isEndnote == footnote.isEndnote,
                      !tags.contains(other.tag) else { continue }
                tags.append(other.tag)
            }
        }
        return tags.firstIndex(of: footnote.tag).map { String($0 + 1) } ?? footnote.tag
    }
}

/// Draws a footnote's number where it is referred to, raised and small, in
/// the accent colour (an endnote's in Roman numerals), and at the start of
/// its definition as the number in a tinted box.
final class FootnoteAttachmentCell: NSTextAttachmentCell {
    nonisolated private static func label(at index: Int, in storage: NSTextStorage?) -> (NSAttributedString, Bool)? {
        guard let storage, index < storage.length,
              let markdown = storage.attribute(.markdownFootnote, at: index, effectiveRange: nil) as? String,
              let footnote = Footnote(markdown: markdown), let number = storage.footnoteNumber(at: index) else { return nil }
        let font = storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont ?? NSFont.systemFont(ofSize: 15)
        let shown = footnote.isEndnote ? Int(number).map { ListNumbering.lowerRoman.text(for: $0) } ?? number : number
        let size = footnote.isDefinition ? font.pointSize * 0.8 : font.pointSize * 0.7
        let text = NSAttributedString(string: shown, attributes: [
            .font: NSFont.systemFont(ofSize: round(size), weight: footnote.isDefinition ? .semibold : .medium),
            .foregroundColor: NSColor.controlAccentColor,
        ])
        return (text, footnote.isDefinition)
    }

    nonisolated override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                                        glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        let storage = textContainer.layoutManager?.textStorage
        let font = storage.flatMap { charIndex < $0.length ? $0.attribute(.font, at: charIndex, effectiveRange: nil) as? NSFont : nil }
            ?? NSFont.systemFont(ofSize: 15)
        guard let (text, isDefinition) = Self.label(at: charIndex, in: storage) else { return .zero }
        let size = text.size()
        if isDefinition {
            // A box on the line, with a space after it.
            return NSRect(x: 0, y: font.descender, width: ceil(size.width) + 14, height: font.ascender - font.descender)
        }
        // Raised to the top of the line's capitals.
        return NSRect(x: 0, y: font.capHeight - size.height * 0.6, width: ceil(size.width) + 2, height: size.height)
    }

    nonisolated override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int,
                                   layoutManager: NSLayoutManager) {
        guard let (text, isDefinition) = Self.label(at: charIndex, in: layoutManager.textStorage) else { return }
        let size = text.size()
        guard isDefinition else {
            text.draw(at: NSPoint(x: cellFrame.minX + 1, y: cellFrame.minY))
            return
        }
        let box = NSRect(x: cellFrame.minX, y: cellFrame.midY - size.height / 2 - 1,
                         width: ceil(size.width) + 8, height: size.height + 2)
        NSColor.controlAccentColor.withAlphaComponent(0.15).setFill()
        NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3).fill()
        text.draw(at: NSPoint(x: box.minX + 4, y: box.minY + 1))
    }

    nonisolated override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {}
}
