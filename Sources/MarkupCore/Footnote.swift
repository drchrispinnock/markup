/// Markua's footnotes and endnotes: a reference, `[^tag]` (or `[^^tag]` for
/// an endnote), in the text, and a definition, `[^tag]: text`, starting a
/// line of its own. Each is kept whole, as written.
public struct Footnote: Equatable, Sendable {
    public var tag: String
    public var isEndnote: Bool
    /// Whether this starts a definition, `[^tag]: `, rather than being a
    /// reference.
    public var isDefinition: Bool

    public init(tag: String, isEndnote: Bool = false, isDefinition: Bool = false) {
        self.tag = tag
        self.isEndnote = isEndnote
        self.isDefinition = isDefinition
    }

    /// How it is usually written: `[^tag]`, `[^^tag]`, or `[^tag]: `.
    public var markdown: String {
        (isEndnote ? "[^^" : "[^") + tag + "]" + (isDefinition ? ": " : "")
    }

    /// The footnote written as `markdown`, if it is exactly one.
    public init?(markdown: String) {
        guard let found = Self.footnotes(in: markdown).first, found.range == 0..<markdown.utf16.count else { return nil }
        self = found.footnote
    }

    /// The references and definitions in `text`, a line, with their ranges
    /// as UTF-16 offsets. A definition is at the start of the line, its
    /// range taking the colon and a space after it. A tag is any characters
    /// but brackets, carets and whitespace.
    public static func footnotes(in text: String) -> [(range: Range<Int>, footnote: Footnote)] {
        let units = Array(text.utf16)
        var found: [(range: Range<Int>, footnote: Footnote)] = []
        var index = 0
        let open = UInt16(UInt8(ascii: "[")), caret = UInt16(UInt8(ascii: "^")), close = UInt16(UInt8(ascii: "]"))
        let colon = UInt16(UInt8(ascii: ":")), space = UInt16(UInt8(ascii: " "))
        let backslash = UInt16(UInt8(ascii: "\\"))
        while index + 3 < units.count {
            guard units[index] == open, units[index + 1] == caret, index == 0 || units[index - 1] != backslash else {
                index += 1
                continue
            }
            let isEndnote = units[index + 2] == caret
            let start = index + (isEndnote ? 3 : 2)
            var end = start
            while end < units.count, ![open, close, caret, space, 0x09].contains(units[end]) { end += 1 }
            guard end > start, end < units.count, units[end] == close else {
                index += 1
                continue
            }
            let tag = String(decoding: units[start..<end], as: UTF16.self)
            var upper = end + 1
            let isDefinition = index == 0 && upper < units.count && units[upper] == colon
            if isDefinition {
                upper += 1
                if upper < units.count, units[upper] == space { upper += 1 }
            }
            found.append((index..<upper, Footnote(tag: tag, isEndnote: isEndnote, isDefinition: isDefinition)))
            index = upper
        }
        return found
    }
}
