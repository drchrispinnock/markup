import AppKit
import MarkupCore

/// A Markdown file. The Objective-C name matches `NSDocumentClass` in Info.plist.
///
/// The document owns its editor, which is shown either in the document's own
/// window or in a project window. A project window shows one document at a
/// time; the others stay open, with their editors, unsaved changes and undo,
/// while the window shows another file.
@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    /// The Markdown read from disk. Once the editor exists, it holds the live
    /// content and this is not kept up to date.
    private var markdown = ""

    /// True for a file that isn't Markdown, which is edited as it is, with no
    /// formatting. Any plain text opens (see Info.plist), but only `.md` and
    /// `.markdown` files are Markdown. New documents are Markdown.
    private(set) var isPlainText = false

    nonisolated static let markdownExtensions: Set<String> = ["md", "markdown"]

    /// The project window this document is shown in, if any.
    weak var project: ProjectWindowController?

    // Classic Save / Save As behaviour rather than autosaving in place.
    override class var autosavesInPlace: Bool { false }

    private(set) var editorIfLoaded: EditorViewController?

    /// The document's editor, made with the Markdown read from disk.
    var editor: EditorViewController {
        if let editorIfLoaded { return editorIfLoaded }
        let editor = EditorViewController(plainText: isPlainText)
        editor.document = self
        editor.load(markdown: markdown)
        editorIfLoaded = editor
        return editor
    }

    override func makeWindowControllers() {
        let controller = DocumentWindowController(editor: editor)
        // A file's window opens where it was last, as when reopened at launch.
        if let fileURL {
            controller.window?.setFrameAutosaveName("MarkupDocument \(fileURL.path)")
        }
        addWindowController(controller)
    }

    /// Its project stops keeping it, as when its own window closes.
    override func close() {
        let project = self.project
        super.close()
        project?.documentClosed(self)
    }

    /// A document shown in a project window is shown there, not given a
    /// window of its own, as when File > Open picks it again.
    override func showWindows() {
        if windowControllers.isEmpty, let project {
            project.show(self)
        } else {
            super.showWindows()
        }
    }

    /// The document's Markdown, from the editor if there is one.
    var currentMarkdown: String {
        editorIfLoaded?.markdown ?? markdown
    }

    // Headings get their IDs before the save starts, so the document isn't
    // left edited by IDs added in the Markdown view.
    override func save(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
                       completionHandler: @escaping (Error?) -> Void) {
        addMissingHeadingIDs(fileName: url.lastPathComponent)
        super.save(to: url, ofType: typeName, for: saveOperation, completionHandler: completionHandler)
    }

    /// Gives every heading without an ID a new one, as set in `Settings`,
    /// unlike any other ID in the project's files.
    func addMissingHeadingIDs(fileName: String?) {
        let settings = editorIfLoaded?.settings ?? .shared
        guard !isPlainText, settings.addsHeadingIDs else { return }
        editor.addMissingHeadingIDs(scheme: settings.headingIDScheme, form: settings.headingIDForm,
                                    fileName: fileName, taken: idsInOtherFiles())
    }

    /// The ID of the document's heading number `index` (counting from 0),
    /// given one first if it has none (as `settings` say, whether or not
    /// saving adds them), which leaves the document edited.
    func headingID(at index: Int, settings: Settings) -> String? {
        let headings = editor.headings
        guard headings.indices.contains(index) else { return nil }
        if let anchor = headings[index].anchor, anchor.hasID { return anchor.id }
        editor.addMissingHeadingIDs(scheme: settings.headingIDScheme, form: settings.headingIDForm,
                                    fileName: fileURL?.lastPathComponent, taken: idsInOtherFiles(), onlyHeading: index)
        // In the Formatted view the ID is an attribute, which isn't an edit.
        if !editor.isShowingMarkdown { updateChangeCount(.changeDone) }
        return editor.headings[index].anchor?.id
    }

    /// The heading IDs in the project's other Markdown files.
    private func idsInOtherFiles() -> Set<String> {
        let own = fileURL?.standardizedFileURL
        return Set((project?.headingIDs() ?? []).filter { $0.url != own }.flatMap(\.ids))
    }

    override func data(ofType typeName: String) throws -> Data {
        Data(currentMarkdown.utf8)
    }

    // Decided by the extension rather than the type, because another app's
    // type for .md files reaches here as plain text.
    override func read(from url: URL, ofType typeName: String) throws {
        let isPlainText = !Self.markdownExtensions.contains(url.pathExtension.lowercased())
        // On the main thread, as for read(from:ofType:) with data below.
        MainActor.assumeIsolated {
            self.isPlainText = isPlainText
        }
        try super.read(from: url, ofType: typeName)
    }

    override func read(from data: Data, ofType typeName: String) throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        // Reads happen on the main thread unless canConcurrentlyReadDocuments
        // is overridden to return true.
        MainActor.assumeIsolated {
            markdown = text.replacingOccurrences(of: "\r\n", with: "\n")
        }
    }

    // MARK: - Changes made by other apps

    /// Reading the file again shows it in the editor too.
    override func revert(toContentsOf url: URL, ofType typeName: String) throws {
        try super.revert(toContentsOf: url, ofType: typeName)
        editorIfLoaded?.reload(markdown: markdown)
    }

    // NSDocument is the file's presenter, so it hears of changes other apps
    // (or another Mac, through iCloud) make, though not of its own saves.
    nonisolated override func presentedItemDidChange() {
        super.presentedItemDidChange()
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated { fileDidChange() }
        }
    }

    /// Whether the user is being asked what to do about a change on disk.
    private var isAskingAboutChange = false

    /// Shows the alert about a change on disk and calls back with the button
    /// chosen. Tests replace it.
    var askAboutChange: (NSAlert, NSWindow?, @escaping (NSApplication.ModalResponse) -> Void) -> Void = { alert, window, respond in
        if let window {
            alert.beginSheetModal(for: window, completionHandler: respond)
        } else {
            respond(alert.runModal())
        }
    }

    /// The file was changed by something else: without unsaved changes it is
    /// read again; with them the user chooses between keeping theirs (saving
    /// over the file), the file's (discarding theirs) or both (saving theirs
    /// as a new file).
    func fileDidChange() {
        guard !isAskingAboutChange, let fileURL, let fileType,
              // Not URL's resource values, which are cached.
              let modified = try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.modificationDate] as? Date,
              modified != fileModificationDate
        else { return }
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        if text == currentMarkdown {
            // Touched, or changed to what is shown: nothing to do.
            fileModificationDate = modified
            return
        }
        guard isDocumentEdited else {
            revertToFile(fileURL, ofType: fileType)
            return
        }
        isAskingAboutChange = true
        let alert = NSAlert()
        alert.messageText = "“\(displayName ?? fileURL.lastPathComponent)” has been changed by another application."
        alert.informativeText = "You have unsaved changes. Keep yours and overwrite the file, discard yours "
            + "and show the file as it is now, or save yours as a new file."
        alert.addButton(withTitle: "Overwrite")
        alert.addButton(withTitle: "Discard Changes")
        alert.addButton(withTitle: "Save As…")
        let respond = { [self] (response: NSApplication.ModalResponse) in
            isAskingAboutChange = false
            switch response {
            case .alertFirstButtonReturn:
                // Saving over a file changed since it was read asks again.
                fileModificationDate = modified
                save(nil)
            case .alertSecondButtonReturn:
                revertToFile(fileURL, ofType: fileType)
            default:
                saveAs(nil)
            }
        }
        askAboutChange(alert, editorIfLoaded?.view.window, respond)
    }

    private func revertToFile(_ url: URL, ofType type: String) {
        do {
            try revert(toContentsOf: url, ofType: type)
        } catch {
            presentError(error)
        }
    }

    // Project windows mark the files with unsaved changes.
    override func updateChangeCount(_ change: NSDocument.ChangeType) {
        super.updateChangeCount(change)
        NotificationCenter.default.post(name: .markdownDocumentEditedChanged, object: self)
    }

    override func updateChangeCount(withToken changeCountToken: Any, for saveOperation: NSDocument.SaveOperationType) {
        super.updateChangeCount(withToken: changeCountToken, for: saveOperation)
        NotificationCenter.default.post(name: .markdownDocumentEditedChanged, object: self)
    }
}

extension Notification.Name {
    /// Posted by a `MarkdownDocument` when it may have gained or lost unsaved
    /// changes, or been saved under a new name.
    static let markdownDocumentEditedChanged = Notification.Name("MarkupDocumentEditedChanged")
}
