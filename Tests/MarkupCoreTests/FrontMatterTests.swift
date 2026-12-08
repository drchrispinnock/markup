import Testing
@testable import MarkupCore

@Suite struct FrontMatterTests {
    static let jekyll = "---\nlayout: post\n# a YAML comment\ntitle: Stacey's\n---\n\n# Heading\nText"

    @Test func readsFrontMatterAsItsOwnLines() {
        let lines = MarkdownCodec.lines(fromMarkdown: Self.jekyll)
        #expect(lines.prefix(5).allSatisfy { $0.style == .frontMatter })
        #expect(lines.prefix(5).map(\.text) == ["---", "layout: post", "# a YAML comment", "title: Stacey's", "---"])
        #expect(Array(lines.dropFirst(5)) == [Line(style: .paragraph, text: ""), Line(style: .heading1, text: "Heading"),
                                              Line(style: .paragraph, text: "Text")])
    }

    @Test(arguments: [jekyll, "---\na: 1\n...\nText", "---  \na: 1\n---\t", "---\n---\n", "---\n- x\n---\n- y"])
    func roundTrips(markdown: String) {
        #expect(MarkdownCodec.markdown(from: MarkdownCodec.lines(fromMarkdown: markdown)) == markdown)
    }

    @Test(arguments: ["---\n\na: 1\n---", "---\na: 1", "Text\n---\na: 1\n---", " ---\na: 1\n---", "----\na: 1\n----", "---"])
    func otherTextIsNotFrontMatter(markdown: String) {
        #expect(MarkdownCodec.frontMatter(in: markdown) == nil)
        #expect(!MarkdownCodec.lines(fromMarkdown: markdown).contains { $0.style == .frontMatter })
    }

    @Test func splitsOffTheFrontMatter() {
        let split = MarkdownCodec.frontMatter(in: "---\na: 1\n---\nText\n")
        #expect(split?.frontMatter == "---\na: 1\n---\n")
        #expect(split?.body == "Text\n")
        let alone = MarkdownCodec.frontMatter(in: "---\na: 1\n...")
        #expect(alone?.frontMatter == "---\na: 1\n...")
        #expect(alone?.body == "")
    }

    @Test func holdsNoHeadingsLinksOrValues() {
        let markdown = "---\n# x {#id}\nlink: [a](#b)\nv: <!-- MARKUPTAG a-->old<!-- ENDMARKUPTAG -->\n---\nText"
        #expect(MarkdownCodec.headingIDs(inMarkdown: markdown).isEmpty)
        #expect(HeadingReference.occurrences(inMarkdown: markdown).isEmpty)
        #expect(MarkupTag.updating(markdown: markdown, from: TagSources(variables: ["a": "new"])) == markdown)
    }
}

/// Markua's settings blocks at the start of a file, kept as front matter.
struct MarkuaSettingsTests {
    @Test func settingsBlocksAreFrontMatter() {
        let markdown = "{\nsoft-breaks: break\ntitle: My Book\n}\n\n{\n  italicize-underlines: true\n}\n\n# One"
        let lines = MarkdownCodec.lines(fromMarkdown: markdown)
        #expect(lines.prefix(8).allSatisfy { $0.style == .frontMatter })
        #expect(lines[8] == Line(style: .paragraph, text: ""))
        #expect(lines[9].style == .heading1)
        #expect(MarkdownCodec.markdown(from: lines) == markdown)
        let split = MarkdownCodec.frontMatter(in: markdown)
        #expect(split?.frontMatter == "{\nsoft-breaks: break\ntitle: My Book\n}\n\n{\n  italicize-underlines: true\n}\n")
        #expect(split?.body == "\n# One")
        #expect(MarkdownCodec.isMarkuaSettings(split!.frontMatter))
        #expect(MarkdownCodec.frontMatter(in: "{\n\"title\": \"x\",\n\"a\": 1\n}")?.body == "")
    }

    @Test(arguments: ["{\nnot settings\n}", "{\n}\nText", "Text\n{\na: b\n}", "{\na: b\nno close", "{aside}\nx\n{/aside}"])
    func otherBracesAreNotSettings(markdown: String) {
        #expect(MarkdownCodec.frontMatter(in: markdown) == nil)
    }
}
