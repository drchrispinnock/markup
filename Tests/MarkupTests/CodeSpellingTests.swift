import AppKit
import MarkupCore
import Testing
@testable import Markup

/// Settings > Turn off the spelling checker in code.
@MainActor
@Suite(.serialized) struct CodeSpellingTests {
    let suiteName = "MarkupTests-\(UUID().uuidString)"
    let settings: Settings
    let editor: EditorViewController

    init() {
        _ = NSApplication.shared
        let defaults = UserDefaults(suiteName: suiteName)!
        settings = Settings(defaults: defaults)
        let document = MarkdownDocument()
        document.makeWindowControllers()
        editor = document.editor
        editor.textView.checkingDefaults = defaults
        editor.settings = settings
    }

    /// Where the text view keeps a misspelling found at every "teh", as
    /// the checker would find them.
    private func markedMisspellings() -> [Int] {
        let string = editor.textView.string as NSString
        var results: [NSTextCheckingResult] = []
        var search = NSRange(location: 0, length: string.length)
        while case let found = string.range(of: "teh", range: search), found.location != NSNotFound {
            results.append(.spellCheckingResult(range: found))
            search = NSRange(location: NSMaxRange(found), length: string.length - NSMaxRange(found))
        }
        return editor.textView.resultsToKeep(results).map(\.range.location)
    }

    @Test func codeIsCheckedUnlessTurnedOff() {
        defer { UserDefaults().removePersistentDomain(forName: suiteName) }
        editor.load(markdown: "Para teh and `teh x`.\n\n```\nteh\n```\nEnd teh")
        #expect(editor.textView.string == "Para teh and teh x.\n\nteh\nEnd teh")
        #expect(!settings.skipsSpellingInCode)
        #expect(markedMisspellings() == [5, 13, 21, 29])

        settings.skipsSpellingInCode = true
        #expect(editor.textView.skipsCheckingInCode)
        #expect(markedMisspellings() == [5, 29])

        settings.skipsSpellingInCode = false
        #expect(!editor.textView.skipsCheckingInCode)
        #expect(markedMisspellings() == [5, 13, 21, 29])
    }

    @Test func theSettingIsSaved() {
        defer { UserDefaults().removePersistentDomain(forName: suiteName) }
        settings.skipsSpellingInCode = true
        #expect(Settings(defaults: UserDefaults(suiteName: suiteName)!).skipsSpellingInCode)
    }
}
