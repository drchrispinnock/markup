import Foundation

/// Searching a project's files for the text in the find bar, so that the
/// sidebar can mark the files that have it.
public enum ProjectSearch {
    /// The text of `markdown` as the Formatted view shows it, near enough
    /// to search: without front matter, list and heading markers or inline
    /// Markdown, and links as their text; code and tables as written.
    public static func searchableText(inMarkdown markdown: String) -> String {
        MarkdownCodec.lines(fromMarkdown: markdown).compactMap { line -> String? in
            switch line.style {
            case .frontMatter: return nil
            case .code, .table: return line.text
            default: return InlineMarkdown.spans(in: line.text).map(\.text).joined()
            }
        }.joined(separator: "\n")
    }

    /// How many times `query` is in `text`, ignoring case, as the find bar
    /// does unless told otherwise. Matches don't overlap.
    public static func matchCount(of query: String, in text: String) -> Int {
        guard !query.isEmpty else { return 0 }
        var count = 0
        var searchRange = text.startIndex..<text.endIndex
        while let found = text.range(of: query, options: .caseInsensitive, range: searchRange) {
            count += 1
            searchRange = found.upperBound..<text.endIndex
        }
        return count
    }
}
