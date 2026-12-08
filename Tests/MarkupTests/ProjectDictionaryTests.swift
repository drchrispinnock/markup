import AppKit
import MarkupCore
import Testing
@testable import Markup

/// The project's dictionary.txt: words the spelling checker accepts in the
/// project's files.
@MainActor
@Suite(.serialized) struct ProjectDictionaryEditorTests {
    let suiteName = "MarkupTests-\(UUID().uuidString)"
    let folder: URL
    let project: ProjectWindowController
    let document: MarkdownDocument

    init() throws {
        _ = NSApplication.shared
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("MarkupDictionaryTests-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("# Words\nQwzzlefrob\n".utf8).write(to: folder.appendingPathComponent("dictionary.txt"))
        try Data("Qwzzlefrob and Brnaxolite.\n".utf8).write(to: folder.appendingPathComponent("this.md"))
        project = ProjectWindowController(root: folder)
        document = try MarkdownDocument(contentsOf: folder.appendingPathComponent("this.md"), ofType: "net.daringfireball.markdown")
        let defaults = UserDefaults(suiteName: suiteName)!
        document.editor.textView.checkingDefaults = defaults
        document.editor.settings = Settings(defaults: defaults)
        project.show(document)
        document.editor.applyProjectDictionary()
    }

    private var editor: EditorViewController { document.editor }

    private func cleanUp() {
        UserDefaults().removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: folder)
    }

    private var dictionary: String? {
        try? String(contentsOf: folder.appendingPathComponent("dictionary.txt"), encoding: .utf8)
    }

    @Test func theProjectsWordsAreAccepted() {
        defer { cleanUp() }
        #expect(editor.projectDictionaryWords == ["Qwzzlefrob"])
        #expect(editor.misspelledWord(at: 2) == nil)
        #expect(editor.misspelledWord(at: 17) == NSRange(location: 15, length: 10))
    }

    @Test func learnSpellingInProjectAddsTheWord() {
        defer { cleanUp() }
        let menu = NSMenu()
        menu.addItem(withTitle: "Learn Spelling", action: nil, keyEquivalent: "")
        menu.addItem(withTitle: "Ignore Spelling", action: nil, keyEquivalent: "")
        editor.addLearnInProjectItem(to: menu, at: 17)
        #expect(menu.items.map(\.title) == ["Learn Spelling", "Learn Spelling in Project", "Ignore Spelling"])

        let item = menu.items[1]
        editor.learnSpellingInProject(item)
        #expect(dictionary == "# Words\nQwzzlefrob\nBrnaxolite\n")
        #expect(editor.projectDictionaryWords == ["Qwzzlefrob", "Brnaxolite"])
        #expect(editor.misspelledWord(at: 17) == nil)

        // Not offered for a word that is accepted.
        let other = NSMenu()
        editor.addLearnInProjectItem(to: other, at: 2)
        #expect(other.items.isEmpty)
    }

    @Test func editingTheFileElsewhereIsFollowed() throws {
        defer { cleanUp() }
        try Data("Brnaxolite\n".utf8).write(to: folder.appendingPathComponent("dictionary.txt"))
        project.filesChanged()
        #expect(editor.misspelledWord(at: 17) == nil)
        #expect(editor.misspelledWord(at: 2) == NSRange(location: 0, length: 10))
    }

    @Test func aFileOutsideAProjectIsOfferedNothing() {
        defer { cleanUp() }
        let alone = MarkdownDocument()
        alone.makeWindowControllers()
        alone.editor.load(markdown: "Brnaxolite")
        let menu = NSMenu()
        alone.editor.addLearnInProjectItem(to: menu, at: 2)
        #expect(menu.items.isEmpty)
    }
}
