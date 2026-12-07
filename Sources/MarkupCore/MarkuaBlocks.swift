/// Markua's scene break: three or more asterisks alone on a line, spaces
/// between them allowed ("***", "* * *"), after up to three spaces.
public enum SceneBreak {
    public static let markdown = "* * *"

    public static func isSceneBreak(_ line: some StringProtocol) -> Bool {
        let spaces = line.prefix(while: { $0 == " " }).count
        guard spaces <= 3 else { return false }
        let rest = line.dropFirst(spaces)
        return rest.filter { $0 == "*" }.count >= 3 && rest.allSatisfy { $0 == "*" || $0 == " " || $0 == "\t" }
    }
}

/// A line that opens or closes one of Markua's blocks in its long form:
/// `{aside}` ... `{/aside}`, `{blurb}` ... `{/blurb}` (perhaps with
/// attributes, as in `{blurb, class: warning}`) and `{blockquote}` ...
/// `{/blockquote}`. The lines between are Markdown, as anywhere else.
public struct MarkuaBlockDelimiter: Equatable, Sendable {
    public enum Block: String, CaseIterable, Sendable {
        case aside, blurb, blockquote
    }

    public var block: Block
    /// Whether this is the closing line, `{/aside}`.
    public var isEnd: Bool
    /// The attributes after the name in an opening line, as written, such
    /// as "class: warning".
    public var attributes: String

    public init?(line: some StringProtocol) {
        guard line.hasPrefix("{"), line.hasSuffix("}") else { return nil }
        var inside = line.dropFirst().dropLast()[...]
        let isEnd = inside.first == "/"
        if isEnd { inside = inside.dropFirst() }
        let name = inside.prefix(while: { $0 != "," })
        guard let block = Block(rawValue: String(name)) else { return nil }
        let rest = inside.dropFirst(name.count)
        guard !isEnd || rest.isEmpty else { return nil }
        self.block = block
        self.isEnd = isEnd
        attributes = rest.dropFirst().trimmingSpaces
    }

    /// The value of the `class` attribute, if any, such as "warning".
    public var className: String? {
        for item in attributes.split(separator: ",") {
            let parts = item.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, parts[0].trimmingSpaces == "class" else { continue }
            return parts[1].trimmingSpaces.trimmingCharacters(of: "\"")
        }
        return nil
    }
}

private extension StringProtocol {
    var trimmingSpaces: String {
        String(drop(while: { $0 == " " }).reversed().drop(while: { $0 == " " }).reversed())
    }
}

private extension String {
    func trimmingCharacters(of character: Character) -> String {
        String(drop(while: { $0 == character }).reversed().drop(while: { $0 == character }).reversed())
    }
}
