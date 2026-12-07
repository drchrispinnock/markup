import MarkupCore
import Testing

/// Markua's asides, blurbs, scene breaks, and the rest.
@Suite struct MarkuaCodecTests {
    private func roundTrips(_ markdown: String) -> Bool {
        MarkdownCodec.markdown(from: MarkdownCodec.lines(fromMarkdown: markdown)) == markdown
    }

    @Test func asidesAndBlurbsAreQuoteLinesOfTheirKind() {
        let lines = MarkdownCodec.lines(fromMarkdown: "A> An aside\nB> A blurb\nT> A tip\nW>\n> Quote\nZ> Not one\nA>B")
        #expect(lines.map(\.style) == [.quote, .quote, .quote, .quote, .quote, .paragraph, .paragraph])
        #expect(lines.map(\.quoteKind) == [.aside, .blurb, .tip, .warning, .blockquote, .blockquote, .blockquote])
        #expect(lines[0].text == "An aside")
        #expect(lines[3].text == "")
    }

    @Test func asidesRoundTripAndNewOnesAreWrittenWithTheirLetter() {
        #expect(roundTrips("A> An aside\nA>\n  B> Indented\nX> Exercise\n\\A> not an aside"))
        var line = Line(style: .quote, text: "Careful")
        line.quoteKind = .warning
        #expect(MarkdownCodec.markdown(from: [line]) == "W> Careful")
        // A paragraph that would read as one is escaped.
        #expect(MarkdownCodec.markdown(from: [Line(style: .paragraph, text: "T> not a tip")]) == "\\T> not a tip")
        #expect(MarkdownCodec.lines(fromMarkdown: "\\T> not a tip") == [Line(style: .paragraph, text: "T> not a tip")])
    }

    @Test func aChangedKindIsWrittenWithItsOwnLetter() {
        var lines = MarkdownCodec.lines(fromMarkdown: "A>  two spaces")
        lines[0].quoteKind = .blurb
        #expect(MarkdownCodec.markdown(from: lines) == "B>  two spaces")
    }

    @Test func sceneBreaks() {
        for line in ["***", "* * *", "  *  *  *", "*****", "* * *  "] {
            #expect(SceneBreak.isSceneBreak(line), "\(line)")
        }
        for line in ["**", "* * x", "    ***", "***bold***", "- - -"] {
            #expect(!SceneBreak.isSceneBreak(line), "\(line)")
        }
    }

    @Test func blockDelimiters() {
        #expect(MarkuaBlockDelimiter(line: "{aside}") == MarkuaBlockDelimiter(line: "{aside}"))
        let blurb = MarkuaBlockDelimiter(line: "{blurb, class: warning}")
        #expect(blurb?.block == .blurb)
        #expect(blurb?.isEnd == false)
        #expect(blurb?.className == "warning")
        #expect(MarkuaBlockDelimiter(line: "{/blockquote}")?.isEnd == true)
        #expect(MarkuaBlockDelimiter(line: "{/aside, x: y}") == nil)
        #expect(MarkuaBlockDelimiter(line: "{asides}") == nil)
        #expect(MarkuaBlockDelimiter(line: "{mainmatter}") == nil)
    }

    // MARK: - Underscores

    @Test func underscoresUnderlineAndBolden() {
        #expect(InlineMarkdown.spans(in: "_u_ __b__ ___bu___") == [
            InlineSpan("u", styles: [.underline]), InlineSpan(" "), InlineSpan("b", styles: [.bold]), InlineSpan(" "),
            InlineSpan("bu", styles: [.bold, .underline]),
        ])
        #expect(InlineMarkdown.spans(in: "_***all***_") == [InlineSpan("all", styles: [.bold, .italic, .underline])])
    }

    @Test func underscoresInsideWordsAreText() {
        for text in ["snake_case_name", "a_b", "file_1.txt and x_2"] {
            #expect(InlineMarkdown.spans(in: text) == [InlineSpan(text)], "\(text)")
        }
    }

    @Test func underlineIsWrittenWithUnderscores() {
        #expect(InlineMarkdown.markdown(for: [InlineSpan("u", styles: [.underline])]) == "_u_")
        #expect(InlineMarkdown.markdown(for: [InlineSpan("x", styles: [.underline, .bold])]) == "_**x**_")
        #expect(InlineMarkdown.markdown(for: [InlineSpan("snake_case")]) == "snake_case")
        // Literal underscores that would underline are escaped.
        let literal = [InlineSpan("_not_ underlined")]
        let written = InlineMarkdown.markdown(for: literal)
        #expect(written != "_not_ underlined")
        #expect(InlineMarkdown.spans(in: written) == literal)
    }

    @Test func boldFromUnderscoresIsWrittenWithAsterisks() {
        let lines = MarkdownCodec.lines(fromMarkdown: "a __b__ c")
        #expect(InlineMarkdown.markdown(for: InlineMarkdown.spans(in: lines[0].text)) == "a **b** c")
    }

    // MARK: - Lists

    @Test func asteriskBulletsAndTasks() {
        let lines = MarkdownCodec.lines(fromMarkdown: "* one\n* [ ] task\n  * nested\n* * *")
        #expect(lines.map { $0.list?.marker } == [.bullet, .unchecked, .bullet, nil])
        #expect(lines.map { $0.list?.level } == [0, 0, 1, nil])
        #expect(lines[0].list?.bullet == "*")
        #expect(lines[3].text == "* * *")
        #expect(roundTrips("* one\n* [ ] task\n  * nested\n* * *"))
        var item = ListItem(level: 0, marker: .bullet)
        item.bullet = "*"
        #expect(MarkdownCodec.markdown(from: [Line(style: .paragraph, text: "new", list: item)]) == "* new")
    }

    @Test func letterAndRomanLists() {
        let markdown = "a. one\nb) two\nA. Three\ni. four\nii. five\nIV. six\nc. seven"
        let items = MarkdownCodec.lines(fromMarkdown: markdown).compactMap(\.list)
        #expect(items.map(\.numbering) == [.lowerAlpha, .lowerAlpha, .upperAlpha, .lowerRoman, .lowerRoman, .upperRoman,
                                           .lowerAlpha])
        #expect(items.map(\.number) == [1, 2, 1, 1, 2, 4, 3])
        #expect(roundTrips(markdown))
    }

    @Test func numberingIsWrittenAsItCounts() {
        var item = ListItem(level: 0, marker: .numbered, number: 4)
        item.numbering = .lowerRoman
        #expect(item.markerMarkdown == "iv. ")
        item.numbering = .upperAlpha
        #expect(item.markerMarkdown == "D. ")
        item.numbering = .lowerAlpha
        item.number = 28
        #expect(item.markerMarkdown == "ab. ")
    }

    @Test func wordsAreNotNumbers() {
        for text in ["mix. it", "Hello. World", "ab. cd", "e.g. this", "a.b", "Mr. Smith"] {
            #expect(MarkdownCodec.lines(fromMarkdown: text)[0].list == nil, "\(text)")
        }
    }

    @Test func paragraphsThatWouldBeLettersAreEscaped() {
        for text in ["a. not a list", "iv) not either", "* not a bullet"] {
            let line = Line(style: .paragraph, text: text)
            let written = MarkdownCodec.markdown(from: [line])
            #expect(written != text, "\(text)")
            #expect(MarkdownCodec.lines(fromMarkdown: written) == [line], "\(text)")
        }
    }

    // MARK: - Footnotes

    @Test func footnoteReferencesAndDefinitions() {
        let found = Footnote.footnotes(in: "[^a]: A note[^1] and [^^end] but not [^ x] or \\[^2]")
        #expect(found.map(\.footnote) == [Footnote(tag: "a", isDefinition: true), Footnote(tag: "1"),
                                          Footnote(tag: "end", isEndnote: true)])
        #expect(found[0].range == 0..<6)
        #expect(Footnote(markdown: "[^^x]") == Footnote(tag: "x", isEndnote: true))
        #expect(Footnote(markdown: "[^x] ") == nil)
    }

    @Test func footnotesAreKeptWholeByTheInlineParser() {
        #expect(InlineMarkdown.spans(in: "*a*[^1]") == [InlineSpan("a", styles: [.italic]), InlineSpan("[^1]")])
        // Written back without escaping its brackets or caret.
        #expect(InlineMarkdown.markdown(for: [InlineSpan("x and [^1]")]) == "x and [^1]")
        #expect(roundTrips("Text.[^1] More.[^^e]\n\n[^1]: The *note*.\n[^^e]: The end."))
    }

    // MARK: - Parts and headings

    @Test func partsAreLevelOneHeadingsEndingWithAHash() {
        let lines = MarkdownCodec.lines(fromMarkdown: "# Part One #\n# Chapter\n## Not a part #\n# Ends \\#")
        #expect(lines[0].style == .heading1 && lines[0].text == "Part One" && lines[0].isPart)
        #expect(!lines[1].isPart)
        #expect(lines[2].text == "Not a part #" && !lines[2].isPart)
        #expect(lines[3].text == "Ends #" && !lines[3].isPart)
        #expect(roundTrips("{id: p1}\n# Part One #\n\n# Chapter\n## Not a part #\n# Ends \\#"))
        // A heading 1 ending " #" that isn't a part is escaped.
        #expect(MarkdownCodec.markdown(from: [Line(style: .heading1, text: "C #")]) == "# C \\#")
        var part = Line(style: .heading1, text: "P")
        part.isPart = true
        #expect(MarkdownCodec.markdown(from: [part]) == "# P #")
    }

    @Test func bookFalseLeavesAHeadingOutOfTheBook() {
        var anchor = MarkdownCodec.lines(fromMarkdown: "{id: x, book: false}\n# H")[0].anchor!
        #expect(!anchor.isInBook)
        anchor.isInBook = true
        #expect(anchor.markdown == "{id: x}")
        anchor.isInBook = false
        #expect(anchor.markdown == "{id: x, book: false}")
        #expect(roundTrips("{book: false}\n# Extra"))
    }

    // MARK: - Maths is left alone

    @Test func mathsRoundTrips() {
        #expect(roundTrips("Einstein: `E = mc^2`$, and `\\frac{a}{b}`$ too."))
        #expect(roundTrips("```$\n\\int_0^1 x^2 \\, dx\n```"))
        #expect(roundTrips("```latex\n\\sum_{i=1}^n i\n```"))
        let lines = MarkdownCodec.lines(fromMarkdown: "```$\n# not a heading\n- nor a list\n```")
        #expect(lines.allSatisfy { $0.style == .code })
    }

    // MARK: - Tilde fences

    @Test func tildeFencesAreCodeBlocks() {
        let lines = MarkdownCodec.lines(fromMarkdown: "~~~ruby\nputs 1\n```\n~~~\nAfter")
        #expect(lines.map(\.style) == [.code, .code, .paragraph])
        #expect(lines[0].fence == CodeFence(backticks: 3, info: "ruby", character: "~"))
        #expect(lines[1].text == "```")
        #expect(roundTrips("~~~ruby\nputs 1\n```\n~~~\nAfter"))
        #expect(roundTrips("~~~~\n~~~\n~~~~"))
        // A paragraph that would open one is escaped.
        let written = MarkdownCodec.markdown(from: [Line(style: .paragraph, text: "~~~"), Line(style: .paragraph, text: "x"),
                                                    Line(style: .paragraph, text: "~~~")])
        #expect(MarkdownCodec.lines(fromMarkdown: written).allSatisfy { $0.style == .paragraph })
    }

    // MARK: - Automatic links

    @Test func automaticLinksAreRead() {
        #expect(InlineMarkdown.spans(in: "See <https://leanpub.com/x> now") == [
            InlineSpan("See "), InlineSpan("https://leanpub.com/x", link: "https://leanpub.com/x", isAutolink: true),
            InlineSpan(" now"),
        ])
        // Emphasis inside is literal.
        #expect(InlineMarkdown.spans(in: "<https://a.com/*x*>").first?.text == "https://a.com/*x*")
        // Not without a scheme, or with a space.
        #expect(InlineMarkdown.spans(in: "<a> <x:> <ab:c d>") == [InlineSpan("<a> <x:> <ab:c d>")])
    }

    @Test func automaticLinksAreWrittenBack() {
        for markdown in ["See <https://leanpub.com/x> now", "**<https://a.com>**", "[https://a.com](https://a.com)"] {
            #expect(InlineMarkdown.markdown(for: InlineMarkdown.spans(in: markdown)) == markdown)
        }
        // Once its text isn't its destination, it is an ordinary link.
        #expect(InlineMarkdown.markdown(for: [InlineSpan("site", link: "https://a.com", isAutolink: true)])
            == "[site](https://a.com)")
        // Text typed into one makes all of it ordinary.
        #expect(InlineMarkdown.markdown(for: [InlineSpan("https://a", link: "https://a.com", isAutolink: true),
                                              InlineSpan("b", link: "https://a.com")]) == "[https://ab](https://a.com)")
        // Text that would read as one is escaped.
        #expect(InlineMarkdown.markdown(for: [InlineSpan("<https://a.com>")]) == "\\<https://a.com>")
        for markdown in ["\\<https://a.com> *x*", "\\<br> <span>"] {
            #expect(InlineMarkdown.markdown(for: InlineMarkdown.spans(in: markdown)) == markdown)
        }
    }
}

