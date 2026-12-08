import AppKit
import MarkupCore
import Testing
@testable import Markup

/// Markua in the editor: asides and blurbs, scene breaks, and the rest.
@MainActor
@Suite struct MarkuaEditorTests {
    let document: MarkdownDocument
    let editor: EditorViewController

    init() {
        _ = NSApplication.shared
        document = MarkdownDocument()
        document.undoManager?.groupsByEvent = false
        document.makeWindowControllers()
        editor = document.editor
    }

    private var textView: EditorTextView { editor.textView }
    private var storage: NSTextStorage { textView.textStorage! }

    private func step(_ action: () -> Void) {
        document.undoManager?.beginUndoGrouping()
        action()
        document.undoManager?.endUndoGrouping()
    }

    private func type(_ text: String) {
        for character in text {
            step { textView.insertText(String(character), replacementRange: textView.selectedRange()) }
        }
    }

    private func press(_ command: Selector) {
        step { textView.doCommand(by: command) }
    }

    private func isDivision(at index: Int) -> Bool {
        (storage.attribute(.attachment, at: index, effectiveRange: nil) as? NSTextAttachment)?.attachmentCell
            is DivisionAttachmentCell
    }

    // MARK: - Asides and blurbs

    @Test func asidesAndBlurbsLoadAndSaveAsWritten() {
        let markdown = "A> An aside\nA> *more*\n\nT> A tip\n> Quote"
        editor.load(markdown: markdown)
        #expect(textView.string == "An aside\nmore\n\nA tip\nQuote")
        #expect(storage.blockStyle(at: 0) == .quote)
        #expect(storage.quoteKind(at: 0) == .aside)
        #expect(storage.quoteKind(at: 16) == .tip)
        #expect(storage.quoteKind(at: 22) == .blockquote)
        #expect(editor.markdown == markdown)
    }

    @Test func typingTheLetterAndAngleMakesOne() {
        type("W> Careful")
        #expect(textView.string == "Careful")
        #expect(storage.quoteKind(at: 0) == .warning)
        press(#selector(NSResponder.insertNewline(_:)))
        type("now")
        #expect(editor.markdown == "W> Careful\nW> now")
        // Return on an empty last line ends it.
        press(#selector(NSResponder.insertNewline(_:)))
        press(#selector(NSResponder.insertNewline(_:)))
        type("After")
        #expect(editor.markdown == "W> Careful\nW> now\nAfter")
    }

    @Test func backspaceAtTheStartMakesAParagraph() {
        editor.load(markdown: "B> Blurb")
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        press(#selector(NSResponder.deleteBackward(_:)))
        #expect(editor.markdown == "Blurb")
        #expect(storage.attribute(.quoteKind, at: 0, effectiveRange: nil) == nil)
    }

    @Test func choosingQuoteMakesABlockquote() {
        editor.load(markdown: "A> Aside")
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        step {
            editor.stylePopUp.selectItem(withTag: BlockStyle.quote.rawValue)
            editor.styleChosen(editor.stylePopUp)
        }
        #expect(editor.markdown == "> Aside")
    }

    @Test func joiningLinesKeepsTheFirstLinesKind() {
        editor.load(markdown: "A> One\nT> Two")
        textView.setSelectedRange(NSRange(location: 3, length: 0))
        press(#selector(NSResponder.deleteForward(_:)))
        #expect(editor.markdown == "A> OneTwo")
    }

    @Test func copyingAWholeLineWritesItsLetter() {
        editor.load(markdown: "I> Note")
        #expect(editor.plainText(for: NSRange(location: 0, length: 4)) == "I> Note")
    }

    // MARK: - Scene breaks and block lines

    @Test func sceneBreaksAndBlockLinesAreRulesSavedAsWritten() {
        let markdown = "One\n* * *\nTwo\n***\n{aside}\nInside\n{/aside}\n{blurb, class: tip}\nB\n{/blurb}"
        editor.load(markdown: markdown)
        #expect(textView.string == "One\n\u{FFFC}\nTwo\n\u{FFFC}\n\u{FFFC}\nInside\n\u{FFFC}\n\u{FFFC}\nB\n\u{FFFC}")
        #expect(isDivision(at: 4) && isDivision(at: 10) && isDivision(at: 12) && isDivision(at: 21))
        #expect(editor.markdown == markdown)
    }

    @Test func aTypedSceneBreakWaitsForReturn() {
        type("***")
        #expect(textView.string == "***")
        press(#selector(NSResponder.insertNewline(_:)))
        #expect(isDivision(at: 0))
        type("Next")
        #expect(editor.markdown == "***\nNext")
    }

    @Test func boldItalicStillTypes() {
        type("***both*** done")
        #expect(editor.markdown == "***both*** done")
    }

    @Test func insertSceneBreak() {
        editor.load(markdown: "One")
        textView.setSelectedRange(NSRange(location: 3, length: 0))
        let item = NSMenuItem(title: "", action: #selector(EditorViewController.insertLeanpubDivision(_:)), keyEquivalent: "")
        item.tag = LeanpubDivision.allCases.firstIndex(of: .sceneBreak)!
        step { editor.insertLeanpubDivision(item) }
        #expect(editor.markdown == "One\n* * *")
    }

    // MARK: - Underline

    @Test func underlineLoadsShowsAndSaves() {
        editor.load(markdown: "An _underlined_ word, and snake_case")
        #expect(textView.string == "An underlined word, and snake_case")
        #expect(storage.attribute(.inlineUnderline, at: 3, effectiveRange: nil) != nil)
        #expect(storage.attribute(.underlineStyle, at: 3, effectiveRange: nil) != nil)
        #expect(storage.attribute(.underlineStyle, at: 0, effectiveRange: nil) == nil)
        #expect(editor.markdown == "An _underlined_ word, and snake_case")
    }

    @Test func typedUnderscoresUnderline() {
        type("a _b_ c and snake_case_x")
        #expect(textView.string == "a b c and snake_case_x")
        #expect(storage.attribute(.inlineUnderline, at: 2, effectiveRange: nil) != nil)
        #expect(editor.markdown == "a _b_ c and snake_case_x")
    }

    @Test func formatUnderlineToggles() {
        editor.load(markdown: "word")
        textView.setSelectedRange(NSRange(location: 0, length: 4))
        step { editor.toggleUnderline(nil) }
        #expect(editor.markdown == "_word_")
        step { editor.toggleUnderline(nil) }
        #expect(editor.markdown == "word")
    }

    // MARK: - Lists

    @Test func letteredListsKeepCountingWithLetters() {
        editor.load(markdown: "a. one\nb. two")
        #expect(storage.listNumbering(atLineStart: 5).numbering == .lowerAlpha)
        textView.setSelectedRange(NSRange(location: storage.length, length: 0))
        press(#selector(NSResponder.insertNewline(_:)))
        type("three")
        #expect(editor.markdown == "a. one\nb. two\nc. three")
    }

    @Test func romanListsStartWhereTheyStart() {
        editor.load(markdown: "iii. three\niv. four")
        #expect(storage.listNumbering(atLineStart: 7).number == 4)
        #expect(editor.markdown == "iii. three\niv. four")
    }

    @Test func asteriskBulletsStayAsterisks() {
        editor.load(markdown: "* one")
        textView.setSelectedRange(NSRange(location: storage.length, length: 0))
        press(#selector(NSResponder.insertNewline(_:)))
        type("two")
        #expect(editor.markdown == "* one\n* two")
    }

    @Test func typingAnAsteriskAndSpaceMakesABullet() {
        type("* item")
        #expect(editor.listItem(at: NSRange(location: 0, length: storage.length))?.marker == .bullet)
        #expect(editor.markdown == "* item")
    }

    @Test func typingALetterMakesALetteredList() {
        type("a. first")
        press(#selector(NSResponder.insertNewline(_:)))
        type("second")
        #expect(editor.markdown == "a. first\nb. second")
    }

    // MARK: - Footnotes

    private func isFootnote(at index: Int) -> Bool {
        storage.attribute(.markdownFootnote, at: index, effectiveRange: nil) != nil
    }

    @Test func footnotesLoadNumberedAndSaveAsWritten() {
        let markdown = "One.[^b] Two.[^a] Again.[^b] End.[^^z]\n\n[^a]: Note A.\n[^b]: Note B."
        editor.load(markdown: markdown)
        #expect(textView.string == "One.\u{FFFC} Two.\u{FFFC} Again.\u{FFFC} End.\u{FFFC}\n\n\u{FFFC}Note A.\n\u{FFFC}Note B.")
        #expect(storage.footnoteNumber(at: 4) == "1")
        #expect(storage.footnoteNumber(at: 10) == "2")
        #expect(storage.footnoteNumber(at: 18) == "1")
        #expect(storage.footnoteNumber(at: 24) == "1")
        // Definitions show their reference's number.
        #expect(storage.footnoteNumber(at: 27) == "2")
        #expect(storage.footnoteNumber(at: 36) == "1")
        #expect(editor.markdown == markdown)
    }

    @Test func typedReferencesAndDefinitionsConvert() {
        type("Text[^1] more")
        #expect(textView.string == "Text\u{FFFC} more")
        press(#selector(NSResponder.insertNewline(_:)))
        type("[^1]: The note")
        #expect(isFootnote(at: 11))
        #expect(textView.string.hasSuffix("\u{FFFC}The note"))
        #expect(editor.markdown == "Text[^1] more\n[^1]: The note")
    }

    @Test func insertFootnoteAddsReferenceAndDefinition() {
        editor.load(markdown: "Para one.\n\nPara two.[^1]\n\n[^1]: Old.")
        textView.setSelectedRange(NSRange(location: 9, length: 0))
        step { editor.insertFootnote(nil) }
        #expect(editor.markdown == "Para one.[^2]\n\nPara two.[^1]\n\n[^1]: Old.\n\n[^2]: ")
        document.undoManager?.undo()
        #expect(editor.markdown == "Para one.\n\nPara two.[^1]\n\n[^1]: Old.")
        document.undoManager?.redo()
        textView.setSelectedRange(NSRange(location: storage.length, length: 0))
        type("New.")
        #expect(editor.markdown == "Para one.[^2]\n\nPara two.[^1]\n\n[^1]: Old.\n\n[^2]: New.")
    }

    @Test func insertEndnoteNumbersEndnotesApart() {
        editor.load(markdown: "A.[^1]")
        textView.setSelectedRange(NSRange(location: storage.length, length: 0))
        step { editor.insertEndnote(nil) }
        type("E.")
        #expect(editor.markdown == "A.[^1][^^1]\n\n[^^1]: E.")
    }

    @Test func copyingWritesTheMarkdown() {
        editor.load(markdown: "A.[^1]")
        #expect(editor.plainText(for: NSRange(location: 0, length: storage.length)) == "A.[^1]")
    }

    // MARK: - Parts

    @Test func partsLoadCentredAndSave() {
        editor.load(markdown: "# Part One #\n\n# Chapter")
        #expect(textView.string == "Part One\n\n# Chapter".replacingOccurrences(of: "# ", with: ""))
        #expect(editor.isPart(editor.lineRange(at: 0)))
        #expect(!editor.isPart(editor.lineRange(at: 10)))
        let style = storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect(style?.alignment == .center)
        #expect(editor.markdown == "# Part One #\n\n# Chapter")
    }

    @Test func typingAHashAtTheEndMakesAPart() {
        type("# Part Two #")
        #expect(textView.string == "Part Two")
        #expect(editor.isPart(editor.lineRange(at: 0)))
        #expect(editor.markdown == "# Part Two #")
        press(#selector(NSResponder.insertNewline(_:)))
        type("Text")
        #expect(!editor.isPart(editor.lineRange(at: 9)))
        #expect(editor.markdown == "# Part Two #\nText")
    }

    @Test func thePopupMakesAPartAndBack() {
        editor.load(markdown: "Title")
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        step {
            editor.stylePopUp.selectItem(withTag: EditorViewController.partTag)
            editor.styleChosen(editor.stylePopUp)
        }
        #expect(editor.markdown == "# Title #")
        #expect(editor.stylePopUp.selectedTag() == EditorViewController.partTag)
        step {
            editor.stylePopUp.selectItem(withTag: BlockStyle.heading1.rawValue)
            editor.styleChosen(editor.stylePopUp)
        }
        #expect(editor.markdown == "# Title")
    }

    @Test func includeInBookTogglesBookFalse() {
        editor.load(markdown: "{id: x}\n# Extra")
        let line = editor.lineRange(at: 0)
        step { editor.setInBook(false, inHeading: line) }
        #expect(editor.markdown == "{id: x, book: false}\n# Extra")
        step { editor.setInBook(true, inHeading: line) }
        #expect(editor.markdown == "{id: x}\n# Extra")
    }

    @Test func mathsIsLeftAlone() {
        let markdown = "So `x^2`$ is it.\n\n```$\n\\frac{1}{2}\n```"
        editor.load(markdown: markdown)
        #expect(editor.markdown == markdown)
    }

    // MARK: - Tilde fences and automatic links

    @Test func tildeFencesLoadAsCodeAndSaveAsWritten() {
        let markdown = "~~~ruby\nputs 1\n~~~\nText"
        editor.load(markdown: markdown)
        #expect(textView.string == "puts 1\nText")
        #expect(storage.blockStyle(at: 0) == .code)
        #expect(editor.markdown == markdown)
    }

    @Test func automaticLinksShowAsLinksAndSaveAsWritten() {
        let markdown = "Go to <https://leanpub.com> now."
        editor.load(markdown: markdown)
        #expect(textView.string == "Go to https://leanpub.com now.")
        #expect(storage.attribute(.markdownLink, at: 8, effectiveRange: nil) as? String == "https://leanpub.com")
        #expect(editor.markdown == markdown)
        // Change Link… makes it an ordinary one.
        step { editor.setLink("https://example.com", in: NSRange(location: 6, length: 19)) }
        #expect(editor.markdown == "Go to [https://leanpub.com](https://example.com) now.")
    }

    @Test func typedAutomaticLinksConvert() {
        type("See <https://a.com> ok")
        #expect(textView.string == "See https://a.com ok")
        #expect(editor.markdown == "See <https://a.com> ok")
    }

    // MARK: - Escaped braces

    @Test func anEscapedBraceShowsAsABraceAndSavesEscaped() {
        let markdown = "\\{mainmatter}\n{mainmatter}\n\\{not *an* attribute} list\n{quiz}\nText \\{x}"
        editor.load(markdown: markdown)
        #expect(textView.string == "{mainmatter}\n\u{FFFC}\n{not an attribute} list\n{quiz}\nText \\{x}")
        #expect(!isDivision(at: 0))
        #expect(isDivision(at: 13))
        #expect(storage.attribute(.inlineItalic, at: 20, effectiveRange: nil) != nil)
        #expect(editor.markdown == markdown)
    }

    @Test func typingBackslashBraceMakesAnEscapedBrace() {
        type("\\{mainmatter}")
        #expect(textView.string == "{mainmatter}")
        #expect(!isDivision(at: 0))
        #expect(editor.markdown == "\\{mainmatter}")

        // Deleting it and typing "{" makes a directive.
        step { textView.setSelectedRange(NSRange(location: 1, length: 0)) }
        press(#selector(NSResponder.deleteBackward(_:)))
        type("{")
        #expect(editor.markdown == "{mainmatter}")
    }

    @Test func copyingAnEscapedBraceKeepsItsBackslash() {
        editor.load(markdown: "\\{x} y")
        #expect(editor.plainText(for: NSRange(location: 0, length: 5)) == "\\{x} y")
        #expect(editor.plainText(for: NSRange(location: 1, length: 4)) == "x} y")
    }

    // MARK: - Settings

    @Test func settingsAreHiddenBehindTheBadge() {
        let markdown = "{\nsoft-breaks: break\n}\n\n# One"
        editor.load(markdown: markdown)
        #expect(textView.string == "\nOne")
        #expect(!editor.frontMatterBadge.isHidden)
        #expect(editor.frontMatterBadge.title == "Settings")
        #expect(editor.frontMatterBadge.toolTip?.hasPrefix("soft-breaks: break\n\n") == true)
        #expect(editor.markdown == markdown)
        editor.load(markdown: "---\ntitle: x\n---\nText")
        #expect(editor.frontMatterBadge.title == "Front Matter")
    }
}
