import AppKit
import MarkupCore
import Testing
@testable import Markup

/// Markua's resources in the editor: figures' captions and attributes,
/// images on the web, video and audio.
@MainActor
@Suite(.serialized) struct ResourceTests {
    let document: MarkdownDocument
    let editor: EditorViewController
    let suiteName = "MarkupTests-\(UUID().uuidString)"
    let folder: URL

    init() throws {
        _ = NSApplication.shared
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("MarkupResources-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try ImageTests.writePNG(width: 800, height: 400, to: folder.appendingPathComponent("wide.png"))
        document = MarkdownDocument()
        document.undoManager?.groupsByEvent = false
        document.makeWindowControllers()
        editor = document.editor
        editor.settings = Settings(defaults: UserDefaults(suiteName: suiteName)!)
        editor.settings.imagesDirectory = folder
    }

    private func cleanUp() {
        editor.settings.defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: folder)
    }

    private var textView: EditorTextView { editor.textView }
    private var storage: NSTextStorage { editor.storage }

    private func cell(at index: Int) -> ImageAttachmentCell? {
        (storage.attribute(.attachment, at: index, effectiveRange: nil) as? NSTextAttachment)?.attachmentCell
            as? ImageAttachmentCell
    }

    private func frame(at index: Int, lineWidth: CGFloat = 500) throws -> NSRect {
        let container = textView.textContainer!
        return try #require(cell(at: index)).cellFrame(
            for: container, proposedLineFragment: NSRect(x: 0, y: 0, width: lineWidth, height: 20),
            glyphPosition: NSPoint(x: container.lineFragmentPadding, y: 0), characterIndex: index)
    }

    @Test func theAttributeLineAboveAFigureIsHiddenAndKept() throws {
        defer { cleanUp() }
        let markdown = "{width: 50%, align: right}\n![A wide one](wide.png)\n\n{width: 50%}\nText ![x](wide.png)"
        editor.load(markdown: markdown)
        #expect(storage.string == "\u{FFFC}\n\u{FFFC}\n\n{width: 50%}\nText \u{FFFC}")
        #expect(editor.markdown == markdown)
        #expect(ImageAttachmentCell.resourceAttributes(above: 2, in: storage)?.alignment == .right)
    }

    @Test func aFigureFitsTheTextAndTakesItsWidth() throws {
        defer { cleanUp() }
        editor.settings.centersImages = false
        editor.load(markdown: "![](wide.png)\n\n{width: 50%}\n![](wide.png)\n\n{width: 100px}\n![](wide.png)\n\nIn ![](wide.png) text")
        let padding = textView.textContainer!.lineFragmentPadding
        let textWidth = floor(500 - 2 * padding - 1)
        #expect(try frame(at: 0).size == NSSize(width: textWidth, height: floor(textWidth / 2)))
        #expect(try frame(at: 5).size == NSSize(width: floor(textWidth / 2), height: floor(textWidth / 4)))
        #expect(try frame(at: 10).size == NSSize(width: 100, height: 50))
        // In a line of text, the actual size.
        #expect(try frame(at: 16).size == NSSize(width: 800, height: 400))
    }

    @Test func aFiguresTextIsItsCaption() throws {
        defer { cleanUp() }
        editor.settings.centersImages = false
        try ImageTests.writePNG(width: 100, height: 50, to: folder.appendingPathComponent("small.png"))
        editor.load(markdown: "![A small one](small.png)\n\n![](small.png)")
        let captioned = try frame(at: 0)
        #expect(captioned.height > 50)
        #expect(captioned.width == 240)
        #expect(try frame(at: 3).size == NSSize(width: 100, height: 50))
    }

    @Test func aRightAlignedFigureTakesTheLine() throws {
        defer { cleanUp() }
        editor.settings.centersImages = false
        try ImageTests.writePNG(width: 100, height: 50, to: folder.appendingPathComponent("small.png"))
        editor.load(markdown: "{align: right}\n![](small.png)")
        #expect(try frame(at: 2).width > 100)
    }

    @Test func videoAndAudioAreDrawnAsSuch() throws {
        defer { cleanUp() }
        editor.settings.centersImages = false
        editor.load(markdown: "![Intro](intro.mp4)\n\n![](talk.mp3)")
        #expect(cell(at: 0)?.kind == .video)
        #expect(cell(at: 3)?.kind == .audio)
        #expect(try frame(at: 3).size == NSSize(width: 300, height: 36))
        #expect(editor.markdown == "![Intro](intro.mp4)\n\n![](talk.mp3)")
    }

    @Test func aPathGoingUpAFolderSaysSo() {
        defer { cleanUp() }
        editor.load(markdown: "![](../wide.png)")
        let tip = storage.attribute(.toolTip, at: 0, effectiveRange: nil) as? String
        #expect(tip?.contains("Markua doesn’t allow") == true)
    }

    @Test func aPastedAttributeLineAboveAFigureIsHidden() {
        defer { cleanUp() }
        editor.load(markdown: "\n![](wide.png)")
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        document.undoManager?.beginUndoGrouping()
        _ = editor.paste("{width: 50%}")
        document.undoManager?.endUndoGrouping()
        #expect(storage.string == "\u{FFFC}\n\u{FFFC}")
        #expect(editor.markdown == "{width: 50%}\n![](wide.png)")
    }

    @Test func anImageOnTheWebIsFetched() async throws {
        defer { cleanUp() }
        let data = try Data(contentsOf: folder.appendingPathComponent("wide.png"))
        let saved = WebImages.shared.fetch
        defer { WebImages.shared.fetch = saved; WebImages.shared.forget() }
        WebImages.shared.forget()
        WebImages.shared.fetch = { url in url.host == "example.com" ? data : nil }
        editor.load(markdown: "![](https://example.com/a.png) ![](https://nowhere.test/b.png)")
        let image = try #require(cell(at: 0))
        #expect(image.isLoading)
        for _ in 0..<100 where image.picture == nil || cell(at: 2)?.isLoading == true {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(image.picture?.size == NSSize(width: 800, height: 400))
        #expect(!image.isLoading)
        #expect(cell(at: 2)?.picture == nil)
        #expect(cell(at: 2)?.isLoading == false)
        #expect(editor.markdown == "![](https://example.com/a.png) ![](https://nowhere.test/b.png)")
    }
}
