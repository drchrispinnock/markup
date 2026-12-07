import AppKit
import MarkupCore

extension NSAttributedString.Key {
    /// The `BlockStyle` raw value of the line a character belongs to. Every
    /// character of a line, including its newline, carries the same value.
    static let blockStyle = NSAttributedString.Key("MarkupBlockStyle")
    /// The `CodeFence` of a code block, on every character of the block,
    /// when it isn't plain "```". A change of fence between two code lines
    /// starts a new block.
    static let codeFence = NSAttributedString.Key("MarkupCodeFence")
    /// True on every character of a table's header cells, which are bold.
    static let tableHeader = NSAttributedString.Key("MarkupTableHeader")
    /// A heading's ID (`HeadingAnchor`), on every character of the line. It
    /// isn't shown, and only a heading writes it.
    static let headingAnchor = NSAttributedString.Key("MarkupHeadingAnchor")
    /// An aside's or blurb's `QuoteKind` raw value ("A", "T"...), on every
    /// character of a quote line that is one. A blockquote has none.
    static let quoteKind = NSAttributedString.Key("MarkupQuoteKind")
}

extension BlockStyle {
    var font: NSFont {
        switch self {
        case .heading1: .systemFont(ofSize: 28, weight: .bold)
        case .heading2: .systemFont(ofSize: 22, weight: .bold)
        case .heading3: .systemFont(ofSize: 18, weight: .semibold)
        case .heading4: .systemFont(ofSize: 16, weight: .semibold)
        case .heading5: .systemFont(ofSize: 15, weight: .semibold)
        case .heading6: .systemFont(ofSize: 14, weight: .semibold)
        case .paragraph: .systemFont(ofSize: 15)
        case .code, .frontMatter: .monospacedSystemFont(ofSize: 13.5, weight: .regular)
        case .table: .systemFont(ofSize: 15)
        case .quote: .systemFont(ofSize: 15)
        }
    }

    /// How far a quote's text is indented, past the bar drawn beside it.
    static let quoteIndent: CGFloat = 18

    var paragraphStyle: NSParagraphStyle {
        guard self == .quote else { return .default }
        let style = NSMutableParagraphStyle()
        style.firstLineHeadIndent = Self.quoteIndent
        style.headIndent = Self.quoteIndent
        return style
    }

    var attributes: [NSAttributedString.Key: Any] {
        [
            .blockStyle: rawValue,
            .font: font,
            .foregroundColor: NSColor.textColor,
            .paragraphStyle: paragraphStyle,
        ]
    }
}

extension NSAttributedString {
    func blockStyle(at location: Int) -> BlockStyle {
        (attribute(.blockStyle, at: location, effectiveRange: nil) as? Int).flatMap(BlockStyle.init) ?? .paragraph
    }

    /// The kind of the quote line at `location`: a blockquote unless it
    /// carries an aside's or blurb's kind.
    func quoteKind(at location: Int) -> QuoteKind {
        (attribute(.quoteKind, at: location, effectiveRange: nil) as? String).flatMap(QuoteKind.init) ?? .blockquote
    }
}

extension QuoteKind {
    /// The attributes of a quote line of this kind: the Quote style's, with
    /// the kind, a tooltip naming it, and centred text for "C>".
    var attributes: [NSAttributedString.Key: Any] {
        var attributes = BlockStyle.quote.attributes
        guard self != .blockquote else { return attributes }
        attributes[.quoteKind] = rawValue
        if self == .center {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            attributes[.paragraphStyle] = style
        }
        return attributes
    }

    /// The colour an aside's or blurb's lines are tinted, and its bar drawn.
    var tint: NSColor {
        switch self {
        case .blockquote, .center: .clear
        case .aside: .systemGray
        case .blurb, .discussion: .systemTeal
        case .error: .systemRed
        case .information: .systemBlue
        case .question: .systemPurple
        case .tip: .systemGreen
        case .warning: .systemOrange
        case .exercise: .systemIndigo
        }
    }
}
