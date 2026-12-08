import Foundation

/// A project's own words for the spelling checker: `dictionary.txt` in the
/// project folder, one word per line. Blank lines and lines starting with `#`
/// are left out, as are spaces around a word.
public enum ProjectDictionary {
    public static let fileName = "dictionary.txt"

    /// The words in a `dictionary.txt`, each once, in order.
    public static func words(from text: String) -> [String] {
        var seen = Set<String>()
        var words: [String] = []
        for line in text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline) {
            let word = line.trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty, !word.hasPrefix("#"), seen.insert(word).inserted else { continue }
            words.append(word)
        }
        return words
    }

    /// `text` (a `dictionary.txt`, or nil for none yet) with `word` added on
    /// a line of its own at the end, or nil if it is already there.
    public static func adding(_ word: String, to text: String?) -> String? {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return nil }
        let text = text ?? ""
        guard !words(from: text).contains(word) else { return nil }
        let separator = text.isEmpty || text.hasSuffix("\n") ? "" : "\n"
        return text + separator + word + "\n"
    }
}
