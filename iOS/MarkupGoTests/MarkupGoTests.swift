import MarkupCore
import Testing
import UIKit
@testable import MarkupGo

/// Markdown read into the editor's text and written back unchanged,
/// including what the editor only shows as source.
@Suite struct RoundTripTests {
    @Test(arguments: [
        "",
        "Text",
        "Text\n",
        "# Title\n\nA *paragraph* with **bold**, ~~struck~~ and `code`.\n",
        "{id: ID1_intro}\n## Intro {#not-an-id}\n\nH~2~O and x^2^ and ==marked==.",
        "```swift\nlet x = 1\n\n```\nAfter\n```\nplain\n```",
        "- one\n- two\n  - nested\n\n1. first\n2) second\n\n> quoted *text*\n>\n> more",
        "---\ntitle: Hello\n---\n\n# Heading\n",
        "| a | b |\n|---|--:|\n| 1 | 2 |\n\nText after",
        "<!-- a comment\nover lines -->\nText [a link](https://example.com) and ![img](a.png)",
        "\\# not a heading\n\\- not a list\n\n{mainmatter}\n\n- [ ] task\n- [x] done",
        "Line with <!-- MARKUPTAG name-->value<!-- ENDMARKUPTAG --> in it",
        "* one\n1) two",
    ])
    func roundTrip(_ markdown: String) {
        let text = FormattedText.attributedString(fromMarkdown: markdown)
        #expect(FormattedText.markdown(from: text) == markdown)
    }

    @Test func formatsParagraphsHeadingsListsAndCode() {
        let text = FormattedText.attributedString(fromMarkdown: "# Title\n- [ ] task\n**bold**\n- item\n3. third")
        #expect(text.string == "Title\n- [ ] task\nbold\nitem\nthird")
        #expect(text.blockStyle(at: 0) == .heading1)
        #expect(text.sourceLine(at: 6) != nil)
        #expect(text.inlineStyles(at: 17) == [.bold])
        #expect(text.listItem(at: 22)?.marker == .bullet && text.listItem(at: 27)?.marker == .numbered)
        #expect(text.listNumber(atLineStart: 27) == 3)
    }

    @Test func editedSourceIsReadAgain() {
        let text = NSMutableAttributedString(attributedString: FormattedText.attributedString(fromMarkdown: "> one\nText"))
        text.replaceCharacters(in: NSRange(location: 2, length: 3), with: "uno")
        #expect(FormattedText.markdown(from: text) == "> uno\nText")
    }

    @Test func numbersCountOnFromTheFirstItem() {
        let text = FormattedText.attributedString(fromMarkdown: "4. a\n   - b\n5. c\n\n1. d")
        #expect(text.string == "a\nb\nc\n\nd")
        #expect(text.listNumber(atLineStart: 0) == 4 && text.listNumber(atLineStart: 4) == 5)
        #expect(text.listNumber(atLineStart: 7) == 1)
        #expect(ListItem(level: 1, marker: .numbered).markerText(number: 4) == "iv.")
        #expect(ListItem(level: 2, marker: .numbered).markerText(number: 28) == "ab.")
    }
}

/// The editor driven as typing would.
@MainActor @Suite struct EditorTests {
    let editor: EditorViewController
    let window: UIWindow

    init() {
        editor = EditorViewController(file: nil, markdown: "")
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.rootViewController = editor
        window.makeKeyAndVisible()
        editor.textView.becomeFirstResponder()
    }

    /// Types `text` as the keyboard does: asking the delegate first, which
    /// `insertText` alone doesn't.
    func type(_ text: String) {
        let textView = editor.textView
        for character in text.map(String.init)
        where editor.textView(textView, shouldChangeTextIn: textView.selectedRange, replacementText: character) {
            textView.insertText(character)
        }
    }

    func load(_ markdown: String, caret: Int) {
        editor.load(markdown: markdown)
        editor.textView.selectedRange = NSRange(location: caret, length: 0)
    }

    @Test func typingKeepsTheLineStyle() {
        load("# Title", caret: 5)
        type(" here")
        #expect(editor.markdown == "# Title here")
    }

    @Test func hashSpaceMakesAHeading() {
        type("## Plan")
        #expect(editor.markdown == "## Plan")
        #expect(editor.storage.string == "Plan")
    }

    @Test func returnAfterAHeadingStartsAParagraph() {
        load("# Title\nText", caret: 5)
        type("\nNext")
        #expect(editor.markdown == "# Title\nNext\nText")
        load("# Title", caret: 5)
        type("\nNext")
        #expect(editor.markdown == "# Title\nNext")
    }

    @Test func fenceStartsACodeBlockAndReturnStaysInIt() {
        // The block made at the end of the text keeps a newline after it,
        // to carry its style.
        type("```swift\nlet x = 1\n\nlet y = 2")
        #expect(editor.markdown == "```swift\nlet x = 1\n\nlet y = 2\n```\n")
        // The style menu ends it.
        type("\n")
        editor.setStyle(.paragraph)
        type("After")
        #expect(editor.markdown == "```swift\nlet x = 1\n\nlet y = 2\n```\nAfter\n")
    }

    @Test func codeLinesAreNotFormatted() {
        load("```\n**x**\n```", caret: 0)
        #expect(editor.storage.string == "**x**")
        editor.textView.selectedRange = NSRange(location: 0, length: 5)
        editor.toggle(.bold)
        #expect(editor.markdown == "```\n**x**\n```")
    }

    @Test func styleMenuChangesLinesAndUndoes() {
        load("One\nTwo", caret: 0)
        editor.textView.selectedRange = NSRange(location: 1, length: 4)
        editor.setStyle(.heading2)
        #expect(editor.markdown == "## One\n## Two")
        editor.textView.undoManager?.undo()
        #expect(editor.markdown == "One\nTwo")
        editor.setStyle(.code)
        #expect(editor.markdown == "```\nOne\nTwo\n```")
    }

    @Test func boldOnSelectionAndWhenTyping() {
        load("plain text", caret: 0)
        editor.textView.selectedRange = NSRange(location: 6, length: 4)
        editor.toggle(.bold)
        #expect(editor.markdown == "plain **text**")
        editor.textView.selectedRange = NSRange(location: 10, length: 0)
        editor.toggle(.bold)
        type(" more")
        #expect(editor.markdown == "plain **text** more")
    }

    @Test func splittingAHeadingKeepsItsIDOnTheFirstPart() {
        load("# One Two {#id}", caret: 4)
        type("\n")
        #expect(editor.markdown.components(separatedBy: "{#id}").count == 2)
        #expect(editor.markdown.hasPrefix("# One"))
        #expect(editor.markdown.hasSuffix("\n# Two"))
    }

    @Test func sourceLinesStayAsWritten() {
        load("Text\n- [ ] item\n> quote", caret: 0)
        editor.textView.selectedRange = NSRange(location: 11, length: 0)
        type("an ")
        #expect(editor.markdown == "Text\n- [ ] an item\n> quote")
    }

    @Test func markuaLeftAsWritten() {
        let markdown = "# Part One #\n\nText[^1] with `x^2`$ and _under_.\n\n[^1]: A note."
        load(markdown, caret: 0)
        #expect(editor.markdown == markdown)
    }

    // MARK: - Lists

    @Test func dashSpaceMakesABulletAndReturnContinuesIt() {
        type("- one\ntwo")
        #expect(editor.storage.string == "one\ntwo")
        #expect(editor.markdown == "- one\n- two")
        // Return on an empty item ends the list.
        type("\n\nAfter")
        #expect(editor.markdown == "- one\n- two\nAfter")
    }

    @Test func numberedItemsAreNumberedWhenSaved() {
        type("1. one\ntwo\nthree")
        #expect(editor.markdown == "1. one\n2. two\n3. three")
        // An item put in between renumbers those after it.
        editor.textView.selectedRange = NSRange(location: 3, length: 0)
        type("\nnew")
        #expect(editor.markdown == "1. one\n2. new\n3. two\n4. three")
    }

    @Test func tabNestsAndShiftTabUnnests() {
        type("- one\n\ttwo")
        #expect(editor.markdown == "- one\n  - two")
        // At most one level deeper than the item above; Tab in an item
        // never types a tab.
        type("\t")
        #expect(editor.markdown == "- one\n  - two")
        editor.outdent()
        #expect(editor.markdown == "- one\n- two")
        // Return on an empty nested item goes out a level.
        load("- one\n  - two", caret: 7)
        type("\n\n")
        #expect(editor.listItem(of: editor.lineRange(at: editor.storage.length))?.level == 0)
        type("three")
        #expect(editor.markdown == "- one\n  - two\n- three")
    }

    @Test func backspaceAtTheStartOfAnItemMakesItAParagraph() {
        load("- one\n- two", caret: 4)
        let textView = editor.textView
        if editor.textView(textView, shouldChangeTextIn: NSRange(location: 3, length: 1), replacementText: "") {
            textView.deleteBackward()
        }
        #expect(editor.markdown == "- one\ntwo")
    }

    @Test func theListButtonsToggleAndKeepItemsAsRead() {
        load("One\nTwo", caret: 0)
        editor.textView.selectedRange = NSRange(location: 0, length: 5)
        editor.toggleList(.numbered)
        #expect(editor.markdown == "1. One\n2. Two")
        editor.toggleList(.numbered)
        #expect(editor.markdown == "One\nTwo")
        editor.toggleList(.bullet)
        editor.textView.undoManager?.undo()
        #expect(editor.markdown == "One\nTwo")
        // Items read keep how they were written.
        load("* one\n1) two", caret: 0)
        type("x")
        // "* " is a bullet, as Markua has it, and keeps its "*".
        #expect(editor.markdown == "* xone\n1) two")
    }

    // MARK: - Renaming and spelling

    @Test func aNewNameKeepsTheFilesExtension() {
        #expect(editor.fileName(forTitle: "Chapter 2") == "Chapter 2.md")
        #expect(editor.fileName(forTitle: " notes.MD ") == "notes.MD")
        #expect(editor.fileName(forTitle: "") == nil && editor.fileName(forTitle: "a/b") == nil
            && editor.fileName(forTitle: ".hidden") == nil)
    }

    @Test func aMisspelledWordCanBeLearned() {
        load("Ethereumz is here", caret: 3)
        let word = editor.word(in: NSRange(location: 3, length: 0))
        #expect(word?.text == "Ethereumz")
        #expect(editor.isMisspelled("Ethereumz") && !editor.isMisspelled("here"))
        let titles = editor.spellingActions(for: NSRange(location: 0, length: 9)).compactMap { ($0 as? UIAction)?.title }
        #expect(titles == ["Learn Spelling"])
    }
}
