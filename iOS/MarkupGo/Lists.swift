import MarkupCore
import UIKit

/// Bulleted and numbered lists. As on the Mac, the text has no markers: a
/// list line carries its `ListItem` (`.listItem`) and an indented paragraph
/// style on every character, and `CodeLayoutManager` draws the bullet or
/// number in the indent. A numbered item's number isn't kept but worked out
/// from the items above (`listNumber(atLineStart:)`), both when drawn and
/// when saved. Task lists (`- [ ] `) are still shown as Markdown source.
extension NSAttributedString.Key {
    /// The `ListItem` of a list line, on every character of it, as a
    /// `ListItemValue`.
    static let listItem = NSAttributedString.Key("MarkupListItem")
}

/// A `ListItem` as an attribute. Items are equal however they were written
/// (`1.` or `1)`), and the text storage shares equal attribute values, so
/// an item read from a file could take the place of one made anew, or the
/// other way round, and be written differently. This counts how it was
/// written too.
final class ListItemValue: NSObject {
    let item: ListItem

    init(_ item: ListItem) {
        self.item = item
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? ListItemValue else { return false }
        return other.item == item && other.item.number == item.number && other.item.written == item.written
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(item.level)
        hasher.combine(item.marker.rawValue)
        hasher.combine(item.number)
        hasher.combine(item.written)
        return hasher.finalize()
    }
}

extension ListItem {
    /// Whether the editor formats an item with `marker`: bullets and
    /// numbers, not task boxes.
    static func isFormatted(_ marker: ListMarker) -> Bool {
        marker == .bullet || marker == .numbered
    }

    /// The deepest level the editor nests to.
    static let maximumLevel = 8

    /// Where the item's text starts, and its wrapped lines.
    static func indent(ofLevel level: Int) -> CGFloat {
        CGFloat(32 + 26 * level)
    }

    static func paragraphStyle(level: Int) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.firstLineHeadIndent = indent(ofLevel: level)
        style.headIndent = indent(ofLevel: level)
        return style
    }

    /// The line attributes of an item: a paragraph with this item, indented.
    var attributes: [NSAttributedString.Key: Any] {
        var attributes = BlockStyle.paragraph.attributes
        attributes[.listItem] = ListItemValue(self)
        attributes[.paragraphStyle] = Self.paragraphStyle(level: level)
        return attributes
    }

    /// What is drawn for the item: a bullet that changes with the level, or
    /// `number` as `1.`, `i.` or `a.` by level, round again, as on the Mac.
    func markerText(number: Int) -> String {
        guard marker == .numbered else { return ["•", "◦", "▪︎"][level % 3] }
        switch level % 3 {
        case 1: return Self.roman(number) + "."
        case 2: return Self.letters(number) + "."
        default: return "\(number)."
        }
    }

    private static func roman(_ number: Int) -> String {
        guard number > 0, number < 4000 else { return String(number) }
        let numerals: [(Int, String)] = [(1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"),
                                         (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i")]
        var rest = number
        var text = ""
        for (value, numeral) in numerals {
            while rest >= value {
                text += numeral
                rest -= value
            }
        }
        return text
    }

    private static func letters(_ number: Int) -> String {
        guard number > 0 else { return String(number) }
        var rest = number
        var text = ""
        while rest > 0 {
            rest -= 1
            text = String(UnicodeScalar(UInt8(97 + rest % 26))) + text
            rest /= 26
        }
        return text
    }
}

extension NSAttributedString {
    func listItem(at location: Int) -> ListItem? {
        guard location < length else { return nil }
        return (attribute(.listItem, at: location, effectiveRange: nil) as? ListItemValue)?.item
    }

    /// The number of the numbered item on the line starting at `lineStart`:
    /// the list's first item's number, counting on for each numbered item
    /// above at the same level. Deeper items don't count; a line that isn't
    /// an item, a shallower item, or a bullet at the same level ends the
    /// list.
    func listNumber(atLineStart lineStart: Int) -> Int {
        guard let item = listItem(at: lineStart) else { return 1 }
        let string = string as NSString
        var first = item.number
        var count = 0
        var location = lineStart
        while location > 0 {
            let above = string.lineRange(for: NSRange(location: location - 1, length: 0))
            location = above.location
            guard let other = listItem(at: above.location), other.level >= item.level else { break }
            if other.level > item.level { continue }
            guard other.marker == .numbered else { break }
            first = other.number
            count += 1
        }
        return first + count
    }
}

extension EditorViewController {
    /// The list item of `line`, or of what is typed there if it is the
    /// empty last line.
    func listItem(of line: NSRange) -> ListItem? {
        if line.length > 0 { return storage.listItem(at: line.location) }
        if let pendingStyle, pendingStyle.location == line.location { return pendingStyle.list }
        return nil
    }

    /// Makes the selected lines items with `marker`, or paragraphs if they
    /// all are such items already. Lines shown as Markdown are left alone.
    func toggleList(_ marker: ListMarker) {
        let lines = lineRanges(in: textView.selectedRange).filter { !isSource($0) }
        let isOn = lines.allSatisfy { listItem(of: $0)?.marker == marker }
        for line in lines {
            let level = listItem(of: line)?.level ?? 0
            setListItem(isOn ? nil : ListItem(level: level, marker: marker), of: line)
        }
        textView.undoManager?.setActionName(isOn ? "Remove List" : "List")
        updateForSelection()
        file?.updateChangeCount(.done)
    }

    /// Gives `line` `item`'s attributes, or makes it a paragraph, undoably.
    func setListItem(_ item: ListItem?, of line: NSRange) {
        guard line.length > 0 else {
            pendingStyle = (line.location, .paragraph, nil, item)
            return
        }
        changeAttributes(in: line) { text in
            let attributes = item?.attributes ?? BlockStyle.paragraph.attributes
            text.addAttributes(attributes, range: line)
            text.removeAttribute(.codeFence, range: line)
            text.removeAttribute(.headingAnchor, range: line)
            if item == nil { text.removeAttribute(.listItem, range: line) }
        }
        redrawListMarkers(from: line.location)
    }

    /// Nests the selected items a level deeper (by `change` 1) or less
    /// deep (-1): at most one deeper than the item above. Returns whether
    /// any line is an item.
    @discardableResult
    func indentList(by change: Int) -> Bool {
        let lines = lineRanges(in: textView.selectedRange).filter { listItem(of: $0) != nil }
        guard !lines.isEmpty else { return false }
        for line in lines {
            var item = listItem(of: line)!
            let above = line.location > 0 ? storage.listItem(at: lineRange(at: line.location - 1).location) : nil
            let deepest = min((above?.level ?? -1) + 1, ListItem.maximumLevel)
            let level = max(0, min(item.level + change, max(deepest, change < 0 ? 0 : item.level)))
            guard level != item.level else { continue }
            item.level = level
            // Its Markdown as read had the old indent.
            item.written = nil
            setListItem(item, of: line)
        }
        textView.undoManager?.setActionName(change > 0 ? "Indent" : "Outdent")
        updateForSelection()
        file?.updateChangeCount(.done)
        return true
    }

    /// Numbers are worked out from the lines above when drawn, so a change
    /// to one item can change those below it, which are redrawn.
    func redrawListMarkers(from location: Int) {
        guard let layoutManager = textView.layoutManager as NSLayoutManager? else { return }
        let start = lineRange(at: min(location, storage.length)).location
        layoutManager.invalidateDisplay(forCharacterRange: NSRange(location: start, length: storage.length - start))
    }
}

/// Shades code blocks across the text's width, and draws list items'
/// bullets and numbers in their indent.
final class CodeLayoutManager: NSLayoutManager {
    /// The item typed on the empty last line, which has no characters to
    /// carry it, drawn in the extra line fragment.
    var pendingListItem: ListItem?

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let textStorage, let context = UIGraphicsGetCurrentContext() else { return }
        context.setFillColor(InlineStyle.codeBackground.cgColor)
        enumerateLineFragments(forGlyphRange: glyphsToShow) { rect, _, container, glyphRange, _ in
            let index = self.characterIndexForGlyph(at: glyphRange.location)
            guard index < textStorage.length, textStorage.blockStyle(at: index) == .code,
                  textStorage.sourceLine(at: index) == nil else { return }
            context.fill(CGRect(x: origin.x, y: rect.minY + origin.y, width: container.size.width, height: rect.height))
        }
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let textStorage else { return }
        let string = textStorage.string as NSString
        enumerateLineFragments(forGlyphRange: glyphsToShow) { rect, _, _, glyphRange, _ in
            let index = self.characterIndexForGlyph(at: glyphRange.location)
            // Only a line's first fragment, not its wrapped ones.
            guard index < textStorage.length, index == 0 || string.character(at: index - 1) == 0x0A,
                  let item = textStorage.listItem(at: index) else { return }
            let number = item.marker == .numbered ? textStorage.listNumber(atLineStart: index) : 0
            let baseline = self.location(forGlyphAt: glyphRange.location).y
            self.drawMarker(item.markerText(number: number), level: item.level,
                            baseline: rect.minY + origin.y + baseline, origin: origin)
        }
        if let pendingListItem, extraLineFragmentTextContainer != nil, !extraLineFragmentRect.isEmpty {
            var number = 1
            if pendingListItem.marker == .numbered {
                // Numbered after the items above it.
                let probe = NSMutableAttributedString(attributedString: textStorage)
                probe.append(NSAttributedString(string: " ", attributes: pendingListItem.attributes))
                number = probe.listNumber(atLineStart: textStorage.length)
            }
            let font = BlockStyle.paragraph.font
            drawMarker(pendingListItem.markerText(number: number), level: pendingListItem.level,
                       baseline: extraLineFragmentRect.minY + origin.y + font.ascender + max(0, (extraLineFragmentRect.height
                           - font.lineHeight) / 2), origin: origin)
        }
    }

    private func drawMarker(_ text: String, level: Int, baseline: CGFloat, origin: CGPoint) {
        let font = BlockStyle.paragraph.font
        let marker = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.secondaryLabel])
        let width = ceil(marker.size().width)
        let padding = textContainers.first?.lineFragmentPadding ?? 0
        let right = origin.x + padding + ListItem.indent(ofLevel: level) - 8
        marker.draw(at: CGPoint(x: right - width, y: baseline - font.ascender))
    }
}
