import AppKit
import MarkupCore
import Testing
@testable import Markup

/// Find across a project: the sidebar colours the files that have the text
/// the find bar is finding.
@MainActor
@Suite struct ProjectFindTests {
    let folder: URL
    let project: ProjectWindowController

    init() throws {
        _ = NSApplication.shared
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("MarkupProjectFind-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("part/deeper"), withIntermediateDirectories: true)
        try Data("# Delegating\nStaking is good.".utf8).write(to: folder.appendingPathComponent("one.md"))
        try Data("**Stak**ing again, and STAKING".utf8).write(to: folder.appendingPathComponent("part/deeper/two.md"))
        try Data("---\nkeywords: staking\n---\nNothing here".utf8).write(to: folder.appendingPathComponent("part/three.md"))
        project = ProjectWindowController(root: folder)
    }

    private func cleanUp() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func url(_ path: String) -> URL { folder.appendingPathComponent(path) }

    private func open(_ path: String) throws -> MarkdownDocument {
        let document = try MarkdownDocument(contentsOf: url(path), ofType: "net.daringfireball.markdown")
        document.undoManager?.groupsByEvent = false
        project.show(document)
        return document
    }

    @Test func colorsTheFilesWithMatchesAndTheirFolders() {
        defer { cleanUp() }
        project.setProjectSearch("staking")
        project.updateSearchMatches()
        let sidebar = project.sidebar
        #expect(sidebar.matchCounts == [url("one.md").path: 1, url("part/deeper/two.md").path: 2])
        #expect(sidebar.hasMatches(url("part")) && sidebar.hasMatches(url("part/deeper")) && sidebar.hasMatches(folder))
        // Front matter isn't searched, as the Formatted view doesn't show it.
        #expect(!sidebar.hasMatches(url("part/three.md")))

        project.setProjectSearch(nil)
        project.updateSearchMatches()
        #expect(sidebar.matchCounts.isEmpty && !sidebar.hasMatches(url("part")))
    }

    @Test func openDocumentsAreSearchedAsEdited() throws {
        defer { cleanUp() }
        let document = try open("part/three.md")
        document.undoManager?.beginUndoGrouping()
        document.editor.textView.insertText("Staking ", replacementRange: NSRange(location: 0, length: 0))
        document.undoManager?.endUndoGrouping()
        project.setProjectSearch("staking")
        project.updateSearchMatches()
        #expect(project.sidebar.matchCounts[url("part/three.md").path] == 1)
    }

    @Test func typingInTheFindBarSearchesTheProject() throws {
        defer { cleanUp() }
        let document = try open("one.md")
        document.editor.showFindBar(searching: "again")
        let field = try #require(document.editor.findSearchField)
        field.stringValue = "again"
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
        #expect(project.projectSearch == "again")

        // A file chosen then shows its find bar finding the same text.
        let other = try open("part/deeper/two.md")
        #expect(other.editor.textView.enclosingScrollView?.isFindBarVisible == true)
        #expect(other.editor.findSearchField?.stringValue == "again")
        #expect(other.editor.textView.selectedRange() == NSRange(location: 8, length: 5))

        // Closing the find bar stops it.
        let close = NSMenuItem()
        close.tag = NSTextFinder.Action.hideFindInterface.rawValue
        other.editor.textView.performTextFinderAction(close)
        #expect(project.projectSearch == nil)
    }
}
