/// What a quote line is: a blockquote ("> "), or one of Markua's asides
/// ("A> ") and blurbs ("B> ", and the blurbs with a class: "T> " a tip,
/// "W> " a warning and so on, and "C> " centred text).
public enum QuoteKind: String, CaseIterable, Sendable {
    case blockquote = ""
    case aside = "A"
    case blurb = "B"
    case center = "C"
    case discussion = "D"
    case error = "E"
    case information = "I"
    case question = "Q"
    case tip = "T"
    case warning = "W"
    case exercise = "X"

    /// The marker before the ">", such as "A".
    public var letter: String { rawValue }

    /// The usual prefix of a line of this kind: "> " or "A> ".
    public var prefix: String { rawValue + "> " }

    public var title: String {
        switch self {
        case .blockquote: "Quote"
        case .aside: "Aside"
        case .blurb: "Blurb"
        case .center: "Centred"
        case .discussion: "Discussion"
        case .error: "Error"
        case .information: "Information"
        case .question: "Question"
        case .tip: "Tip"
        case .warning: "Warning"
        case .exercise: "Exercise"
        }
    }

    /// The kind and length of the quote marker `text` starts with: up to
    /// three spaces, a kind's letter if any, ">", and a space if there is
    /// one. An aside's or blurb's letter needs a space after the ">", or
    /// nothing, so that "A>B" stays text.
    public static func prefix(of text: some StringProtocol) -> (kind: QuoteKind, length: Int)? {
        let spaces = text.prefix(while: { $0 == " " }).count
        guard spaces <= 3 else { return nil }
        let rest = text.dropFirst(spaces)
        if rest.first == ">" {
            return (.blockquote, spaces + 1 + (rest.dropFirst().first == " " ? 1 : 0))
        }
        guard let letter = rest.first, let kind = QuoteKind(rawValue: String(letter)), kind != .blockquote else { return nil }
        let after = rest.dropFirst()
        if after == ">" { return (kind, spaces + 2) }
        guard after.hasPrefix("> ") else { return nil }
        return (kind, spaces + 3)
    }
}
