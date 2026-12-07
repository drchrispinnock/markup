import AppKit
import Testing
@testable import Markup

/// Files changed on disk by another app while open.
@MainActor
@Suite struct FileChangeTests {
    let folder: URL
    let url: URL
    let document: MarkdownDocument

    init() throws {
        _ = NSApplication.shared
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("MarkupTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent("file.md")
        try "# Title {#t}\n\nOld text\n".write(to: url, atomically: true, encoding: .utf8)
        document = try MarkdownDocument(contentsOf: url, ofType: "net.daringfireball.markdown")
        _ = document.editor.view
    }

    /// Writes `text` to the file as another app would, a minute later than
    /// it was read, so the change shows whatever the clock's resolution.
    private func changeFile(to text: String) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
        let later = (document.fileModificationDate ?? Date()).addingTimeInterval(60)
        try FileManager.default.setAttributes([.modificationDate: later], ofItemAtPath: url.path)
    }

    private func edit() {
        let textView = document.editor.textView
        textView.setSelectedRange(NSRange(location: textView.string.count, length: 0))
        textView.insertText("!", replacementRange: textView.selectedRange())
        document.updateChangeCount(.changeDone)
    }

    @Test func unchangedDocumentIsReadAgain() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var asked = false
        document.askAboutChange = { _, _, _ in asked = true }
        try changeFile(to: "# Title {#t}\n\nNew text\n")
        document.fileDidChange()
        #expect(!asked)
        #expect(document.editor.markdown == "# Title {#t}\n\nNew text\n")
        #expect(!document.isDocumentEdited)
    }

    @Test func discardingChangesReadsTheFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        edit()
        var buttons: [String] = []
        document.askAboutChange = { alert, _, respond in
            buttons = alert.buttons.map(\.title)
            respond(.alertSecondButtonReturn)
        }
        try changeFile(to: "# Title {#t}\n\nNew text\n")
        document.fileDidChange()
        #expect(buttons == ["Overwrite", "Discard Changes", "Save As…"])
        #expect(document.editor.markdown == "# Title {#t}\n\nNew text\n")
        #expect(!document.isDocumentEdited)
    }

    @Test func fileTouchedWithoutChangeIsLeftAlone() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        edit()
        let edited = document.editor.markdown
        var asked = false
        document.askAboutChange = { _, _, _ in asked = true }
        try changeFile(to: edited)
        document.fileDidChange()
        #expect(!asked)
        #expect(document.isDocumentEdited)
    }

    @Test func markdownViewShowsTheNewMarkdown() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        document.editor.setShowingMarkdown(true)
        try changeFile(to: "# Title {#t}\n\n*New* text\n")
        document.fileDidChange()
        #expect(document.editor.isShowingMarkdown)
        #expect(document.editor.textView.string == "# Title {#t}\n\n*New* text\n")
    }
}
