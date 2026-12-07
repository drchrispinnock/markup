/// How a list item is marked: a bullet, a checkbox, or a number.
public enum ListMarker: Int, Sendable {
    case bullet = 0
    case unchecked = 1
    case checked = 2
    case numbered = 3

    /// The Markdown after the "- ": the task box, if any.
    var markdown: String {
        switch self {
        case .bullet, .numbered: ""
        case .unchecked: "[ ] "
        case .checked: "[x] "
        }
    }
}

/// How a numbered list counts: 1, 2, 3; a, b, c; A, B, C; i, ii, iii; or
/// I, II, III. Markua has them all; Markdown only digits.
public enum ListNumbering: String, CaseIterable, Sendable {
    case decimal = "1"
    case lowerAlpha = "a"
    case upperAlpha = "A"
    case lowerRoman = "i"
    case upperRoman = "I"

    /// `number` counted this way: "3", "c", "C", "iii" or "III".
    public func text(for number: Int) -> String {
        switch self {
        case .decimal: String(number)
        case .lowerAlpha: Self.letters(number)
        case .upperAlpha: Self.letters(number).uppercased()
        case .lowerRoman: Self.roman(number)
        case .upperRoman: Self.roman(number).uppercased()
        }
    }

    /// The numbering and number of a marker's letters, such as "iv" or "c":
    /// Roman numerals if they read as one longer than a letter, or "i";
    /// otherwise a single letter counts from "a". Nil for anything else.
    /// Only numerals of "i", "v" and "x" (up to 39) are read, so that words
    /// such as "mix." starting a line stay text.
    static func parse(_ word: some StringProtocol) -> (numbering: ListNumbering, number: Int)? {
        guard !word.isEmpty, word.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        let isUpper = word.allSatisfy(\.isUppercase)
        guard isUpper || word.allSatisfy(\.isLowercase) else { return nil }
        let lower = word.lowercased()
        if lower == "i" || lower.count > 1, lower.allSatisfy({ "ivx".contains($0) }), let number = romanValue(lower) {
            return (isUpper ? .upperRoman : .lowerRoman, number)
        }
        guard lower.count == 1, let scalar = lower.unicodeScalars.first else { return nil }
        return (isUpper ? .upperAlpha : .lowerAlpha, Int(scalar.value) - 96)
    }

    private static let romanValues = [(1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"),
                                      (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i")]

    /// `number` in lower-case Roman numerals.
    static func roman(_ number: Int) -> String {
        guard number > 0, number < 4000 else { return String(number) }
        var rest = number
        var text = ""
        for (value, numeral) in romanValues {
            while rest >= value {
                text += numeral
                rest -= value
            }
        }
        return text
    }

    /// The value of `text`, lower-case Roman numerals written the usual way.
    private static func romanValue(_ text: String) -> Int? {
        var rest = Substring(text)
        var value = 0
        for (amount, numeral) in romanValues {
            while rest.hasPrefix(numeral) {
                value += amount
                rest = rest.dropFirst(numeral.count)
            }
        }
        guard rest.isEmpty, value > 0, roman(value) == text else { return nil }
        return value
    }

    /// `number` as a, b... z, aa, ab...
    static func letters(_ number: Int) -> String {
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

public struct ListItem: Sendable {
    /// The nesting depth, 0 for a top-level item.
    public var level: Int
    public var marker: ListMarker
    /// A numbered item's number. Markdown readers number a list from its
    /// first item's number, whatever the others say.
    public var number: Int
    /// The spaces and marker the item was read with, such as "   1) ", so
    /// that it is written back as it was. Nil for an item made anew, which
    /// is written in the usual form.
    public var written: String?
    /// How a numbered item counts, as its list's first item was written:
    /// digits, letters or Roman numerals.
    public var numbering = ListNumbering.decimal
    /// The character a bullet or task is written with, "-" or Markua's "*".
    public var bullet: Character = "-"

    public init(level: Int, marker: ListMarker, number: Int = 1) {
        self.level = level
        self.marker = marker
        self.number = number
    }

    /// The marker in the usual form: "- " (or "* "), then the task box, if
    /// any, or the number and ". ".
    public var markerMarkdown: String {
        marker == .numbered ? numbering.text(for: number) + ". " : String(bullet) + " " + marker.markdown
    }

    /// How far the item's text is from the start of its marker, which is
    /// where the items nested in it start: after "- " or "1. ".
    var contentOffset: Int {
        marker == .numbered ? numbering.text(for: number).count + 2 : 2
    }

    /// The Markdown that starts the line, out of context: two spaces per
    /// level, then the marker. In a document, an item nested in a numbered
    /// one is indented to line up with its text (`MarkdownCodec`).
    public var markdown: String {
        String(repeating: "  ", count: level) + markerMarkdown
    }
}

extension ListItem: Equatable {
    /// Items are equal whatever they were written as (whatever their bullet
    /// character), and bullets and tasks whatever their number.
    public static func == (a: ListItem, b: ListItem) -> Bool {
        a.level == b.level && a.marker == b.marker
            && (a.marker != .numbered || (a.number == b.number && a.numbering == b.numbering))
    }
}

/// A list item's marker at the start of a line, before its level is known.
struct ListPrefix {
    var indent: Int
    var marker: ListMarker
    var number: Int
    var numbering = ListNumbering.decimal
    /// A bullet's character, "-" or "*".
    var bullet: Character = "-"
    /// The marker as written, such as "- [ ] " or "1) ".
    var text: String

    var length: Int { indent + text.count }
    /// The column the item's text starts at, where items nested in it start.
    var contentColumn: Int { indent + (marker == .numbered ? text.count : 2) }

    /// The marker that `line` starts with: any spaces, then "- " or "* "
    /// and perhaps a task box, or a number, "." or ")", and a space. A
    /// number is one to nine digits, a letter, or Roman numerals
    /// (`ListNumbering`). A scene break, "* * *", isn't a bullet.
    init?(of line: some StringProtocol) {
        let indent = line.prefix(while: { $0 == " " }).count
        let rest = line.dropFirst(indent)
        if rest.hasPrefix("- ") || (rest.hasPrefix("* ") && !SceneBreak.isSceneBreak(line)) {
            let bullet = rest.first!
            let marker = MarkdownCodec.taskMarker(of: rest.dropFirst(2)) ?? .bullet
            self.init(indent: indent, marker: marker, number: 1, text: String(bullet) + " " + marker.markdown)
            self.bullet = bullet
            return
        }
        let digits = rest.prefix(while: \.isASCIIDigit)
        let word = digits.isEmpty ? rest.prefix(while: { $0.isASCII && $0.isLetter }) : digits
        let after = rest.dropFirst(word.count)
        guard let delimiter = after.first, delimiter == "." || delimiter == ")", after.dropFirst().first == " "
        else { return nil }
        let text = String(word) + String(delimiter) + " "
        if digits.isEmpty {
            guard let (numbering, number) = ListNumbering.parse(word) else { return nil }
            self.init(indent: indent, marker: .numbered, number: number, text: text)
            self.numbering = numbering
        } else {
            guard (1...9).contains(digits.count), let number = Int(digits) else { return nil }
            self.init(indent: indent, marker: .numbered, number: number, text: text)
        }
    }

    private init(indent: Int, marker: ListMarker, number: Int, text: String) {
        self.indent = indent
        self.marker = marker
        self.number = number
        self.text = text
    }
}

/// The lists open at a line, as a Markdown reader sees them: each level's
/// item's indent and the column its text starts at. An item is nested in
/// the item above if it starts at or after that item's text (but less than
/// four columns after, which would be code), and is a sibling if it starts
/// between that item's marker and its text. With no item to go in, one
/// indented by up to three spaces starts a list.
struct ListContext {
    private var indents: [Int] = []
    private var columns: [Int] = []

    /// The level an item with `prefix` would have here, or nil if it can't
    /// be an item.
    func level(of prefix: ListPrefix) -> Int? {
        for level in indents.indices.reversed() {
            if prefix.indent >= columns[level], prefix.indent < columns[level] + 4 { return level + 1 }
            if prefix.indent >= indents[level], prefix.indent < columns[level] { return level }
        }
        return prefix.indent <= 3 ? 0 : nil
    }

    /// Takes in an item with `prefix` at `level`.
    mutating func add(_ prefix: ListPrefix, at level: Int) {
        indents = Array(indents.prefix(level)) + [prefix.indent]
        columns = Array(columns.prefix(level)) + [prefix.contentColumn]
    }

    /// Ends the lists, as a line of text does. A blank line doesn't.
    mutating func end() {
        indents = []
        columns = []
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
