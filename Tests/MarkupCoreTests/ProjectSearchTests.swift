import MarkupCore
import Testing

@Suite struct ProjectSearchTests {
    @Test func searchesTheTextAsTheFormattedViewShowsIt() {
        let markdown = "---\ntitle: Staking\n---\n# **Stak**ing\n- [a link](#x) here\n```\n**raw**\n```"
        #expect(ProjectSearch.searchableText(inMarkdown: markdown) == "Staking\na link here\n**raw**")
    }

    @Test func countsMatchesIgnoringCase() {
        #expect(ProjectSearch.matchCount(of: "aa", in: "AAAa aa") == 3)
        #expect(ProjectSearch.matchCount(of: "x", in: "abc") == 0)
        #expect(ProjectSearch.matchCount(of: "", in: "abc") == 0)
    }
}
