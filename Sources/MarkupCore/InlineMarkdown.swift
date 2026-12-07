/// A style that applies to part of a line.
public enum InlineStyle: CaseIterable, Sendable {
    case bold
    case italic
    case strikethrough
    /// Inline code. Its text is literal: nothing inside it is read as
    /// Markdown.
    case code
    case `subscript`
    case superscript
    case highlight
    /// Markua's underline, `_underline_`.
    case underline

    /// The delimiter written on each side: `**bold**`, `*italic*`,
    /// `~~strikethrough~~`, `` `code` ``, `H~2~O`, `x^2^`, `==highlight==`,
    /// `_underline_`.
    /// Code needs more
    /// backticks if its text has some.
    public var delimiter: String {
        switch self {
        case .bold: "**"
        case .italic: "*"
        case .strikethrough: "~~"
        case .code: "`"
        case .subscript: "~"
        case .superscript: "^"
        case .highlight: "=="
        case .underline: "_"
        }
    }
}

/// A run of text with the same inline styles, and the same link if any.
public struct InlineSpan: Equatable, Sendable {
    public var text: String
    public var styles: Set<InlineStyle>
    /// Where the text links to: a URL, a file, or any other reference.
    public var link: String?
    /// Whether the link was written as an automatic link, `<https://x>`,
    /// its text its destination. Written so again while its text still is.
    public var isAutolink: Bool

    public init(_ text: String, styles: Set<InlineStyle> = [], link: String? = nil, isAutolink: Bool = false) {
        self.text = text
        self.styles = styles
        self.link = link
        self.isAutolink = link != nil && isAutolink
    }

    public init(_ text: String, bold: Bool = false, italic: Bool = false, strikethrough: Bool = false,
                code: Bool = false, subscript: Bool = false, superscript: Bool = false) {
        self.init(text, styles: Set([bold ? .bold : nil, italic ? .italic : nil, strikethrough ? .strikethrough : nil,
                                     code ? .code : nil, `subscript` ? .subscript : nil,
                                     superscript ? .superscript : nil].compactMap { $0 }))
    }

    public var bold: Bool { styles.contains(.bold) }
    public var italic: Bool { styles.contains(.italic) }
    public var strikethrough: Bool { styles.contains(.strikethrough) }
    public var code: Bool { styles.contains(.code) }
    public var `subscript`: Bool { styles.contains(.subscript) }
    public var superscript: Bool { styles.contains(.superscript) }
    public var highlight: Bool { styles.contains(.highlight) }
    public var underline: Bool { styles.contains(.underline) }
}

/// Bold, italic, strikethrough, code, subscript and superscript within a
/// line: `**bold**`, `*italic*`, `***both***`, `~~strikethrough~~`,
/// `` `code` ``, `H~2~O`, `x^2^` and `==highlight==`, and links,
/// `[text](destination)`. Tags, images, HTML comments and the HTML tags
/// `HTMLTag` reads are kept whole, as their Markdown. A backslash makes an asterisk, tilde, backtick, caret, equals sign or
/// bracket literal (`\*`, `\~`, `` \` ``, `\^`, `\=`, `\[`, `\]`).
///
/// Code spans are read first, as in CommonMark: a run of backticks up to the
/// next run of the same length, with the text between taken literally (and
/// one space trimmed from each end if both have one).
///
/// Delimiters are matched much as CommonMark (and GitHub, for
/// strikethrough) match them: a run of asterisks, or of up to three tildes,
/// can open if it isn't followed by whitespace, and can close if it isn't
/// preceded by whitespace. CommonMark's "rule of 3" applies to asterisk runs
/// that can do both. Tildes pair up like asterisks, two for strikethrough and
/// one for subscript, so `~~~x~~~` is both. Highlight is a pair of equals
/// signs, matched as strikethrough's tildes are.
///
/// Subscript (`~`) and superscript (`^`) are as in Pandoc: they may be inside
/// a word, and the text between can't contain whitespace (except within
/// code or an image), so `x^2 + y^2` and `a ~ b ~ c` stay as they are.
/// Underscores are Markua's: one underlines, `_underline_`, two make bold,
/// `__bold__` (written back as `**bold**`), and three both. As in
/// CommonMark, a run of underscores can't open or close inside a word, so
/// `snake_case_name` stays as it is.
///
/// A link's text is read on its own, so emphasis inside it pairs up inside
/// it, and it can't hold another link. Code spans take precedence over its
/// brackets. Text with no characters, `[](x)`, isn't a link. A link's title,
/// as in `[a](b "title")`, isn't kept.
public enum InlineMarkdown {
    /// A styled range found in Markdown, with its opening and closing
    /// delimiters as UTF-16 offsets.
    public struct Emphasis: Equatable, Sendable {
        public var opening: Range<Int>
        public var closing: Range<Int>
        public var style: InlineStyle
    }

    /// A link found in Markdown: its whole range, the range of its text,
    /// as UTF-16 offsets, and its destination.
    public struct Link: Equatable, Sendable {
        public var range: Range<Int>
        public var text: Range<Int>
        public var destination: String
        /// Whether it is an automatic link, `<https://x>`.
        public var isAutolink = false
    }

    public static func spans(in text: String) -> [InlineSpan] {
        parse(text).spans
    }

    public static func emphases(in text: String) -> [Emphasis] {
        parse(text).emphases
    }

    public static func links(in text: String) -> [Link] {
        parse(text).links
    }

    /// Markdown for `spans`. Spaces at the edges of styled text are written
    /// outside the delimiters, since a style can't start or end with one.
    /// Subscript and superscript can't hold whitespace, so they leave out
    /// spaces. Literal asterisks, tildes, carets and brackets are escaped
    /// only if they would otherwise be read as delimiters or links.
    public static func markdown(for spans: [InlineSpan]) -> String {
        let units = units(of: spans)
        let plain = write(units, escaping: false)
        return Self.spans(in: plain) == merged(units) ? plain : write(units, escaping: true)
    }

    // MARK: - Reading

    private static let star = UInt16(UInt8(ascii: "*"))
    private static let tilde = UInt16(UInt8(ascii: "~"))
    private static let backtick = UInt16(UInt8(ascii: "`"))
    private static let caret = UInt16(UInt8(ascii: "^"))
    private static let equals = UInt16(UInt8(ascii: "="))
    private static let underscore = UInt16(UInt8(ascii: "_"))
    private static let openBracket = UInt16(UInt8(ascii: "["))
    private static let closeBracket = UInt16(UInt8(ascii: "]"))
    private static let escapable = [star, tilde, backtick, caret, equals, underscore, openBracket, closeBracket]
    private static let lessThan = UInt16(UInt8(ascii: "<"))
    private static let space = UInt16(UInt8(ascii: " "))
    private static let backslash = UInt16(UInt8(ascii: "\\"))

    private static func isWhitespace(_ unit: UInt16) -> Bool {
        unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D
    }

    /// Whether `unit` is part of a word, which an underscore next to it
    /// can't open or close emphasis in.
    private static func isWordCharacter(_ unit: UInt16) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return true }
        return scalar.properties.isAlphabetic || ("0"..."9").contains(scalar)
    }

    private enum Token {
        case text([UInt16])
        /// A code span's text, and its opening and closing delimiters
        /// (including any trimmed space).
        case code([UInt16], opening: Range<Int>, closing: Range<Int>)
        /// A link's text, already read, and its destination.
        case link([InlineSpan], destination: String)
        /// An automatic link, `<https://x>`: its destination.
        case autolink(String)
        /// A run of `length` asterisks, tildes, carets or equals signs. Those
        /// not yet used
        /// are lo..<hi.
        case delimiter(character: UInt16, lo: Int, hi: Int, length: Int, canOpen: Bool, canClose: Bool)
    }

    /// The parts of `text` that are kept whole, in order: tags, then
    /// comments, then HTML tags (`HTMLTag`), then images, then footnotes. Tags come first,
    /// since theirs are comments, and comments next: an image inside one is
    /// part of it.
    static func wholeRanges(in text: String) -> [Range<Int>] {
        var wholes = MarkupTag.tags(in: text).map(\.range)
        wholes += HTMLComment.ranges(in: text).filter { comment in !wholes.contains { $0.overlaps(comment) } }
        wholes += HTMLTag.tags(in: text).map(\.range).filter { tag in !wholes.contains { $0.overlaps(tag) } }
        wholes += MarkdownImage.images(in: text).map(\.range).filter { image in !wholes.contains { $0.overlaps(image) } }
        wholes += Footnote.footnotes(in: text).map(\.range).filter { note in !wholes.contains { $0.overlaps(note) } }
        return wholes.sorted { $0.lowerBound < $1.lowerBound }
    }

    private static func parse(_ text: String, readsLinks: Bool = true)
        -> (spans: [InlineSpan], emphases: [Emphasis], links: [Link]) {
        let units = Array(text.utf16)
        let wholes = wholeRanges(in: text)

        var tokens: [Token] = []
        var emphases: [Emphasis] = []
        var links: [Link] = []
        // Whitespace that is part of the text, not inside code or an image.
        var isTextWhitespace = units.map(isWhitespace)
        func appendText(_ text: some Collection<UInt16>) {
            if case .text(let previous)? = tokens.last {
                tokens[tokens.count - 1] = .text(previous + text)
            } else {
                tokens.append(.text(Array(text)))
            }
        }
        var index = 0
        while index < units.count {
            let unit = units[index]
            // "\<" is an escape only where an automatic link would start, so
            // "\<br>" keeps its backslash.
            if unit == backslash, index + 1 < units.count,
               escapable.contains(units[index + 1]) || (units[index + 1] == lessThan && autolinkEnd(in: units, at: index + 1) != nil) {
                appendText([units[index + 1]])
                index += 2
            } else if unit == backtick {
                var end = index
                while end < units.count, units[end] == backtick { end += 1 }
                guard let closing = closingRun(of: end - index, in: units, from: end) else {
                    appendText(units[index..<end])
                    index = end
                    continue
                }
                var content = Array(units[end..<closing.lowerBound])
                var opening = index..<end, closingRange = closing
                if content.count >= 2, content.first == space, content.last == space, content.contains(where: { $0 != space }) {
                    content = Array(content.dropFirst().dropLast())
                    opening = opening.lowerBound..<opening.upperBound + 1
                    closingRange = closingRange.lowerBound - 1..<closingRange.upperBound
                }
                tokens.append(.code(content, opening: opening, closing: closingRange))
                isTextWhitespace.replaceSubrange(index..<closing.upperBound,
                                                 with: repeatElement(false, count: closing.upperBound - index))
                index = closing.upperBound
            } else if let whole = wholes.first(where: { $0.lowerBound == index }) {
                appendText(units[whole])
                isTextWhitespace.replaceSubrange(whole, with: repeatElement(false, count: whole.count))
                index = whole.upperBound
            } else if unit == lessThan, readsLinks, let end = autolinkEnd(in: units, at: index) {
                let destination = String(decoding: units[index + 1..<end - 1], as: UTF16.self)
                tokens.append(.autolink(destination))
                links.append(Link(range: index..<end, text: index + 1..<end - 1, destination: destination, isAutolink: true))
                isTextWhitespace.replaceSubrange(index..<end, with: repeatElement(false, count: end - index))
                index = end
            } else if unit == openBracket, readsLinks, let (textRange, destination, end) = link(in: units, at: index) {
                let inner = parse(String(decoding: units[textRange], as: UTF16.self), readsLinks: false)
                tokens.append(.link(inner.spans, destination: destination))
                let offset = textRange.lowerBound
                emphases += inner.emphases.map { emphasis in
                    Emphasis(opening: emphasis.opening.lowerBound + offset..<emphasis.opening.upperBound + offset,
                             closing: emphasis.closing.lowerBound + offset..<emphasis.closing.upperBound + offset,
                             style: emphasis.style)
                }
                links.append(Link(range: index..<end, text: textRange, destination: destination))
                isTextWhitespace.replaceSubrange(index..<end, with: repeatElement(false, count: end - index))
                index = end
            } else if [star, tilde, caret, equals, underscore].contains(unit) {
                var end = index
                while end < units.count, units[end] == unit { end += 1 }
                // Up to three tildes mark strikethrough and subscript, only
                // a single caret superscript, and only two equals signs
                // highlight.
                let isDelimiter = switch unit {
                case star, underscore: true
                case tilde: end - index <= 3
                case caret: end - index == 1
                default: end - index == 2
                }
                guard isDelimiter else {
                    appendText(units[index..<end])
                    index = end
                    continue
                }
                let before = index > 0 ? units[index - 1] : nil
                let after = end < units.count ? units[end] : nil
                var canOpen = after.map { !isWhitespace($0) } ?? false
                var canClose = before.map { !isWhitespace($0) } ?? false
                if unit == underscore {
                    canOpen = canOpen && !(before.map(isWordCharacter) ?? false)
                    canClose = canClose && !(after.map(isWordCharacter) ?? false)
                }
                tokens.append(.delimiter(character: unit, lo: index, hi: end, length: end - index,
                                         canOpen: canOpen, canClose: canClose))
                index = end
            } else {
                appendText([unit])
                index += 1
            }
        }

        // Match each closer with the nearest opener of the same character
        // that it may close. Asterisks and tildes are used two at a time
        // (bold, strikethrough) where both runs have two, else one (italic,
        // subscript). Openers between the two can no longer be closed.
        // Subscript and superscript can't span whitespace.
        var regions: [(opener: Int, closer: Int, style: InlineStyle)] = []
        var openers: [Int] = []
        for closer in tokens.indices {
            guard case .delimiter(let character, var lo, let hi, let length, let canOpen, let canClose) = tokens[closer]
            else { continue }
            while canClose, lo < hi, let position = openers.lastIndex(where: { opener in
                guard case .delimiter(let openerCharacter, let openerLo, let openerHi, let openerLength, _,
                                      let openerCanClose) = tokens[opener],
                      openerCharacter == character else { return false }
                // Tildes pair with as many tildes, except that a run of three
                // can be split into strikethrough and subscript.
                if character == tilde, hi - lo != openerHi - openerLo, length != 3, openerLength != 3 {
                    return false
                }
                if character == caret || (character == tilde && min(hi - lo, openerHi - openerLo) == 1) {
                    return !isTextWhitespace[openerHi..<lo].contains(true)
                }
                // The rule of 3: an asterisk run that can both open and
                // close doesn't match one whose combined length is a
                // multiple of 3, unless both lengths are.
                return (character != star && character != underscore)
                    || !((canOpen || openerCanClose) && (length + openerLength) % 3 == 0
                         && !(length % 3 == 0 && openerLength % 3 == 0))
            }) {
                let opener = openers[position]
                guard case .delimiter(_, let openerLo, var openerHi, let openerLength, let openerCanOpen,
                                      let openerCanClose) = tokens[opener] else { break }
                let used = character == caret ? 1 : hi - lo >= 2 && openerHi - openerLo >= 2 ? 2 : 1
                let style: InlineStyle = switch character {
                case tilde: used == 2 ? .strikethrough : .subscript
                case caret: .superscript
                case equals: .highlight
                case underscore: used == 2 ? .bold : .underline
                default: used == 2 ? .bold : .italic
                }
                emphases.append(Emphasis(opening: openerHi - used..<openerHi, closing: lo..<lo + used, style: style))
                regions.append((opener, closer, style))
                openerHi -= used
                lo += used
                tokens[opener] = .delimiter(character: character, lo: openerLo, hi: openerHi, length: openerLength,
                                            canOpen: openerCanOpen, canClose: openerCanClose)
                openers.removeSubrange((openerHi == openerLo ? position : position + 1)...)
            }
            tokens[closer] = .delimiter(character: character, lo: lo, hi: hi, length: length,
                                        canOpen: canOpen, canClose: canClose)
            if canOpen, lo < hi { openers.append(closer) }
        }

        var spans: [InlineSpan] = []
        func append(_ span: InlineSpan) {
            guard !span.text.isEmpty else { return }
            if let last = spans.last, last.styles == span.styles, last.link == span.link,
               last.isAutolink == span.isAutolink {
                spans[spans.count - 1].text += span.text
            } else {
                spans.append(span)
            }
        }
        for (index, token) in tokens.enumerated() {
            let styles = Set(regions.filter { $0.opener < index && index < $0.closer }.map(\.style))
            switch token {
            case .text(let units):
                append(InlineSpan(String(decoding: units, as: UTF16.self), styles: styles))
            case .code(let units, _, _):
                append(InlineSpan(String(decoding: units, as: UTF16.self), styles: styles.union([.code])))
            case .link(let inner, let destination):
                for span in inner {
                    append(InlineSpan(span.text, styles: styles.union(span.styles), link: destination))
                }
            case .autolink(let destination):
                append(InlineSpan(destination, styles: styles, link: destination, isAutolink: true))
            case .delimiter(let character, let lo, let hi, _, _, _):
                append(InlineSpan(String(decoding: Array(repeating: character, count: hi - lo), as: UTF16.self),
                                  styles: styles))
            }
        }
        for case .code(_, let opening, let closing) in tokens {
            emphases.append(Emphasis(opening: opening, closing: closing, style: .code))
        }
        return (spans, emphases.sorted { $0.opening.lowerBound < $1.opening.lowerBound }, links)
    }

    /// The link whose `[` is at `start`: the range of its text, its
    /// destination, and the offset just past it. Brackets in the text must
    /// pair up, unless escaped or in code.
    private static func link(in units: [UInt16], at start: Int) -> (Range<Int>, String, Int)? {
        var index = start + 1
        var depth = 0
        while index < units.count {
            let unit = units[index]
            if unit == backslash {
                index += 2
                continue
            }
            if unit == backtick {
                var end = index
                while end < units.count, units[end] == backtick { end += 1 }
                index = closingRun(of: end - index, in: units, from: end)?.upperBound ?? end
                continue
            }
            if unit == openBracket {
                depth += 1
            } else if unit == closeBracket {
                if depth == 0 { break }
                depth -= 1
            }
            index += 1
        }
        guard index < units.count, index > start + 1,
              let (destination, end) = LinkDestination.parse(units, at: index + 1) else { return nil }
        return (start + 1..<index, destination, end)
    }

    /// The offset just past the automatic link whose `<` is at `start`, as
    /// CommonMark has them: a scheme of 2 to 32 characters (a letter, then
    /// letters, digits, `+`, `.` or `-`), a colon, then anything but
    /// spaces, control characters and angle brackets, and `>`.
    private static func autolinkEnd(in units: [UInt16], at start: Int) -> Int? {
        func isLetter(_ unit: UInt16) -> Bool { (65...90).contains(unit) || (97...122).contains(unit) }
        var index = start + 1
        guard index < units.count, isLetter(units[index]) else { return nil }
        while index < units.count, isLetter(units[index]) || (48...57).contains(units[index])
                || [43, 46, 45].contains(units[index]) { index += 1 }
        guard (2...32).contains(index - start - 1), index < units.count, units[index] == 58 else { return nil }
        index += 1
        while index < units.count, units[index] > 32, units[index] != 127, units[index] != lessThan,
              units[index] != 62 { index += 1 }
        guard index < units.count, units[index] == 62 else { return nil }
        return index + 1
    }

    /// Whether `destination` can be written as an automatic link.
    static func isAutolink(_ destination: String) -> Bool {
        let units = Array(("<" + destination + ">").utf16)
        return autolinkEnd(in: units, at: 0) == units.count
    }

    /// The next run of exactly `length` backticks from `start`.
    private static func closingRun(of length: Int, in units: [UInt16], from start: Int) -> Range<Int>? {
        var index = start
        while index < units.count {
            guard units[index] == backtick else { index += 1; continue }
            var end = index
            while end < units.count, units[end] == backtick { end += 1 }
            if end - index == length { return index..<end }
            index = end
        }
        return nil
    }

    // MARK: - Writing

    /// A character, a whole image, comment or code span, with its styles and
    /// link. Writing turns each link into one verbatim unit.
    private struct Unit {
        var text: String
        /// Written as it is: an image, a comment, or a link already written.
        var isVerbatim: Bool
        var styles: Set<InlineStyle>
        var link: String?
        var isAutolink = false
        var isCode: Bool { styles.contains(.code) }
        var isSpace: Bool { !isVerbatim && !isCode && text.allSatisfy(\.isWhitespace) }
    }

    private static func units(of spans: [InlineSpan]) -> [Unit] {
        var units: [Unit] = []
        for span in spans {
            guard !span.code else {
                units.append(Unit(text: span.text, isVerbatim: false, styles: span.styles, link: span.link,
                                  isAutolink: span.isAutolink))
                continue
            }
            let utf16 = Array(span.text.utf16)
            var index = 0
            let wholes = wholeRanges(in: span.text)
            for whole in wholes + [utf16.count..<utf16.count] {
                for character in String(decoding: utf16[index..<whole.lowerBound], as: UTF16.self) {
                    units.append(Unit(text: String(character), isVerbatim: false, styles: span.styles, link: span.link,
                                      isAutolink: span.isAutolink))
                }
                if !whole.isEmpty {
                    units.append(Unit(text: String(decoding: utf16[whole], as: UTF16.self), isVerbatim: true,
                                      styles: span.styles, link: span.link, isAutolink: span.isAutolink))
                }
                index = whole.upperBound
            }
        }
        // A link is automatic only if all of it is: text typed into one
        // makes it an ordinary link.
        var start = 0
        while start < units.count {
            var end = start + 1
            while end < units.count, units[start].link != nil, units[end].link == units[start].link { end += 1 }
            if units[start..<end].contains(where: { !$0.isAutolink }) {
                for index in start..<end { units[index].isAutolink = false }
            }
            start = end
        }
        // A style can't start or end with a space, so leave those out.
        // Subscript and superscript can't have any.
        for (index, unit) in units.enumerated() where unit.isSpace {
            units[index].styles.subtract([.subscript, .superscript])
        }
        for style in InlineStyle.allCases where style != .code {
            var start = 0
            while start < units.count {
                guard units[start].styles.contains(style) else { start += 1; continue }
                var end = start
                while end < units.count, units[end].styles.contains(style) { end += 1 }
                var lo = start, hi = end
                while lo < hi, units[lo].isSpace { units[lo].styles.remove(style); lo += 1 }
                while hi > lo, units[hi - 1].isSpace { units[hi - 1].styles.remove(style); hi -= 1 }
                start = end
            }
        }
        return units
    }

    private static func merged(_ units: [Unit]) -> [InlineSpan] {
        var spans: [InlineSpan] = []
        for unit in units {
            if let last = spans.last, last.styles == unit.styles, last.link == unit.link,
               last.isAutolink == unit.isAutolink {
                spans[spans.count - 1].text += unit.text
            } else {
                spans.append(InlineSpan(unit.text, styles: unit.styles, link: unit.link, isAutolink: unit.isAutolink))
            }
        }
        return spans
    }

    private static func write(_ units: [Unit], escaping: Bool) -> String {
        let units = linksWritten(units, escaping: escaping)
        var markdown = ""
        var open: [InlineStyle] = []   // outermost first
        func isWanted(_ style: InlineStyle, at index: Int) -> Bool {
            index < units.count && units[index].styles.contains(style)
        }
        /// Where the style running at `index` ends.
        func end(of style: InlineStyle, from index: Int) -> Int {
            var end = index
            while isWanted(style, at: end) { end += 1 }
            return end
        }
        /// Whether the plain text from `index` reads as an automatic link.
        func startsAutolink(at index: Int) -> Bool {
            var text = ""
            var position = index
            while position < units.count, !units[position].isVerbatim, !units[position].isCode, text.utf16.count < 1000 {
                text += units[position].text
                if units[position].text == ">" { break }
                position += 1
            }
            let utf16 = Array(text.utf16)
            return autolinkEnd(in: utf16, at: 0) == utf16.count
        }
        for index in 0...units.count {
            // The styles that should be open here, the one that lasts
            // longest outermost, so it can stay open while the others close.
            // Where two overlap without one containing the other, the one
            // ending first is closed and reopened inside.
            // Highlight goes outside strikethrough, and strikethrough outside
            // bold and italic, where they start and end together, as in
            // ==~~**this**~~==.
            // Code is written as a whole span, inside the others.
            // Underline goes outside bold and italic, as in Markua's
            // _***all three***_.
            let wanted = open.filter { isWanted($0, at: index) }
                + [InlineStyle.highlight, .strikethrough, .underline, .bold, .italic, .superscript, .subscript]
                    .filter { isWanted($0, at: index) && !open.contains($0) }
            let desired = wanted.enumerated().sorted { a, b in
                let (endA, endB) = (end(of: a.element, from: index), end(of: b.element, from: index))
                return endA != endB ? endA > endB : a.offset < b.offset
            }.map(\.element)
            var kept = 0
            while kept < open.count, kept < desired.count, open[kept] == desired[kept] { kept += 1 }
            for style in open[kept...].reversed() { markdown += style.delimiter }
            open.removeSubrange(kept...)
            guard index < units.count else { break }
            for style in desired[kept...] {
                markdown += style.delimiter
                open.append(style)
            }
            let unit = units[index]
            if unit.isCode {
                markdown += codeSpan(unit.text)
            } else if escaping, !unit.isVerbatim,
                      ["*", "~", "`", "^", "=", "_", "[", "]"].contains(unit.text) || (unit.text == "<" && startsAutolink(at: index)) {
                markdown += "\\" + unit.text
            } else {
                markdown += unit.text
            }
        }
        return markdown
    }

    /// `units` with each run linking to the same place written as one
    /// verbatim unit, `[text](destination)`, which has the styles all of its
    /// text has. The text is written inside the brackets with its other
    /// styles.
    private static func linksWritten(_ units: [Unit], escaping: Bool) -> [Unit] {
        var result: [Unit] = []
        var index = 0
        while index < units.count {
            guard let link = units[index].link else {
                result.append(units[index])
                index += 1
                continue
            }
            var end = index
            let isAutolink = units[index].isAutolink
            while end < units.count, units[end].link == link, units[end].isAutolink == isAutolink { end += 1 }
            var inner = Array(units[index..<end])
            let common = inner.dropFirst().reduce(inner[0].styles) { $0.intersection($1.styles) }.subtracting([.code])
            // An automatic link whose text is still its destination, with no
            // styles but those around it, is written so again.
            if isAutolink, inner.map(\.text).joined() == link, inner.allSatisfy({ $0.styles == common }),
               Self.isAutolink(link) {
                result.append(Unit(text: "<" + link + ">", isVerbatim: true, styles: common))
                index = end
                continue
            }
            for position in inner.indices {
                inner[position].styles.subtract(common)
                inner[position].link = nil
            }
            result.append(Unit(text: "[" + write(inner, escaping: escaping) + "]" + LinkDestination.markdown(link),
                               isVerbatim: true, styles: common))
            index = end
        }
        return result
    }

    /// `text` as a code span: in a run of backticks that doesn't appear in
    /// it, with spaces added inside if it starts or ends with a backtick, or
    /// with a space at both ends.
    private static func codeSpan(_ text: String) -> String {
        var runs: Set<Int> = []
        var run = 0
        for character in text + " " {
            if character == "`" { run += 1 } else if run > 0 { runs.insert(run); run = 0 }
        }
        var length = 1
        while runs.contains(length) { length += 1 }
        let delimiter = String(repeating: "`", count: length)
        let needsSpaces = text.first == "`" || text.last == "`"
            || (text.count >= 2 && text.first == " " && text.last == " " && text.contains { $0 != " " })
        return needsSpaces ? delimiter + " " + text + " " + delimiter : delimiter + text + delimiter
    }
}
