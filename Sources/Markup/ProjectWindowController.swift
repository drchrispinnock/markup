import AppKit
import MarkupCore

/// A window for a folder (File > Open Project): a sidebar listing the folder's
/// Markdown and plain text files, and the editor of the one chosen.
///
/// Each file chosen is opened as a `MarkdownDocument` without a window of its
/// own, and stays open while the window shows other files, keeping its
/// unsaved changes and undo. The window controller isn't any document's
/// window controller; it passes document actions (Save, Print...) to the
/// document shown, and asks about each file's unsaved changes when closed.
@MainActor
final class ProjectWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    let root: URL
    let sidebar: ProjectSidebarController
    private let splitViewController = NSSplitViewController()
    private let editorContainer = NSViewController()
    private let placeholder = NSTextField(labelWithString: "Choose a file in the sidebar.")

    /// The documents opened in this window, in the order they were opened.
    private(set) var documents: [MarkdownDocument] = []
    /// The document shown.
    private(set) var currentDocument: MarkdownDocument?

    /// The project's Markdown files as last read from disk
    /// (`markdownFiles()`), until the folder changes.
    var filesOnDisk: [(url: URL, markdown: String, ids: Set<String>)]?

    /// The values in the project's `variables.txt` and `tags.txt` as last
    /// read (`variableValues()`), until the folder changes: `.some(nil)`
    /// when there is neither.
    var variableValuesOnDisk: [String: String]??
    /// The project's `bibliography.txt` as last read (`bibliography()`),
    /// likewise.
    var bibliographyOnDisk: Bibliography??
    /// The words in the project's `dictionary.txt` as last read
    /// (`dictionaryWords()`), likewise.
    var dictionaryWordsOnDisk: [String]?
    /// How many files `updateTags(from:)` would change (`outOfDateFileCount`),
    /// until the folder changes.
    var outOfDateFiles: Int?

    /// The text the editor's find bar is finding, whose files the sidebar
    /// marks (`setProjectSearch`), or nil.
    var projectSearch: String?
    /// The update of the sidebar's marks waiting for typing to pause.
    var searchUpdate: DispatchWorkItem?
    /// Each file's text to search, and the Markdown it came from, kept
    /// while the Markdown is the same.
    var searchableTexts: [URL: (markdown: String, text: String)] = [:]

    /// Moves a file or folder to the Trash (Delete in the sidebar's menu).
    /// Tests delete it instead, so as not to fill the Trash.
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    /// Documents still to ask about while closing.
    private var documentsToReview: [MarkdownDocument] = []

    /// Called once the window has closed.
    var onClose: (() -> Void)?

    init(root: URL) {
        self.root = root.standardizedFileURL
        sidebar = ProjectSidebarController(root: self.root)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        editorContainer.view = NSView()
        placeholder.textColor = .secondaryLabelColor
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        editorContainer.view.addSubview(placeholder)
        NSLayoutConstraint.activate([
            placeholder.centerXAnchor.constraint(equalTo: editorContainer.view.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: editorContainer.view.centerYAnchor),
        ])

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        // Wide enough for names a few folders deep, under the project folder.
        sidebarItem.minimumThickness = 200
        sidebarItem.maximumThickness = 400
        splitViewController.addSplitViewItem(sidebarItem)
        let editorItem = NSSplitViewItem(viewController: editorContainer)
        editorItem.minimumThickness = 400
        splitViewController.addSplitViewItem(editorItem)
        splitViewController.splitView.autosaveName = "MarkupProjectSplit"

        window.contentViewController = splitViewController
        window.setContentSize(NSSize(width: 1100, height: 700))
        window.minSize = NSSize(width: 640, height: 360)
        window.center()
        window.setFrameAutosaveName("MarkupProject \(self.root.path)")
        window.delegate = self

        // The sidebar's show / hide button, in the title bar.
        let toolbar = NSToolbar(identifier: "MarkupProject")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unifiedCompact

        sidebar.onChoose = { [unowned self] url in open(url) }
        sidebar.onFolderChange = { [weak self] in self?.filesChanged() }
        sidebar.menuTarget = self
        updateTitle()

        NotificationCenter.default.addObserver(self, selector: #selector(documentEditedChanged(_:)),
                                               name: .markdownDocumentEditedChanged, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Showing files

    /// Opens the file at `url` and shows it, then calls `then`. A file
    /// already open in a window of its own is brought to the front there
    /// instead. `finally` is called once it's done, whether or not it opened.
    func open(_ url: URL, then: ((MarkdownDocument) -> Void)? = nil, finally: (() -> Void)? = nil) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: false) { [weak self] document, _, error in
            defer { finally?() }
            guard let self else { return }
            if let document = document as? MarkdownDocument {
                show(document)
                then?(document)
            } else if let error {
                presentError(error, modalFor: window!, delegate: nil, didPresent: nil, contextInfo: nil)
            }
        }
    }

    /// Shows `document`'s editor in the window.
    func show(_ document: MarkdownDocument) {
        // A document has one editor, so one place to show it.
        if !document.windowControllers.isEmpty {
            document.showWindows()
            sidebar.select(currentDocument?.fileURL)
            return
        }
        if let other = document.project, other !== self {
            other.show(document)
            other.showWindow(nil)
            sidebar.select(currentDocument?.fileURL)
            return
        }
        adopt(document)

        let isSwitching = currentDocument !== document
        if isSwitching {
            currentDocument?.editorIfLoaded?.removeFromParent()
            currentDocument?.editorIfLoaded?.view.removeFromSuperview()
            currentDocument = document

            let editor = document.editor
            editorContainer.addChild(editor)
            editor.view.translatesAutoresizingMaskIntoConstraints = false
            editorContainer.view.addSubview(editor.view)
            NSLayoutConstraint.activate([
                editor.view.topAnchor.constraint(equalTo: editorContainer.view.safeAreaLayoutGuide.topAnchor),
                editor.view.leadingAnchor.constraint(equalTo: editorContainer.view.leadingAnchor),
                editor.view.trailingAnchor.constraint(equalTo: editorContainer.view.trailingAnchor),
                editor.view.bottomAnchor.constraint(equalTo: editorContainer.view.bottomAnchor),
            ])
            placeholder.isHidden = true
        }
        window?.makeFirstResponder(document.editor.textView)
        sidebar.select(document.fileURL)
        updateTitle()
        if isSwitching { continueSearch(in: document.editor) }
    }

    /// Shows `document` in a window of its own, taking it out of the pane.
    func showInOwnWindow(_ document: MarkdownDocument) {
        if document.windowControllers.isEmpty {
            if document.project == nil { adopt(document) }
            if currentDocument === document { clearPane() }
            document.makeWindowControllers()
        }
        document.showWindows()
        sidebar.select(currentDocument?.fileURL)
    }

    /// Stops showing the current document, showing the placeholder instead.
    private func clearPane() {
        currentDocument?.editorIfLoaded?.removeFromParent()
        currentDocument?.editorIfLoaded?.view.removeFromSuperview()
        currentDocument = nil
        placeholder.isHidden = false
        updateTitle()
    }

    /// Stops keeping `document`, which has closed (its own window, say).
    func documentClosed(_ document: MarkdownDocument) {
        if currentDocument === document { clearPane() }
        documents.removeAll { $0 === document }
    }

    /// Closes `document`, whose file has gone, without asking about unsaved
    /// changes, and stops showing it.
    func forget(_ document: MarkdownDocument) {
        if currentDocument === document { clearPane() }
        documents.removeAll { $0 === document }
        document.project = nil
        if document.windowControllers.isEmpty { document.close() }
        updateTitle()
    }

    /// Makes `document` one of the window's, without showing it.
    func adopt(_ document: MarkdownDocument) {
        document.project = self
        if !documents.contains(where: { $0 === document }) {
            documents.append(document)
        }
    }

    private func updateTitle() {
        guard let window else { return }
        if let currentDocument {
            window.title = currentDocument.displayName
            window.subtitle = root.lastPathComponent
            window.representedURL = currentDocument.fileURL
            window.isDocumentEdited = currentDocument.isDocumentEdited
        } else {
            window.title = root.lastPathComponent
            window.subtitle = ""
            window.representedURL = root
            window.isDocumentEdited = false
        }
    }

    @objc private func documentEditedChanged(_ notification: Notification) {
        guard let document = notification.object as? MarkdownDocument,
              documents.contains(where: { $0 === document }) else { return }
        sidebar.reloadEditedMarks(edited: Set(documents.filter(\.isDocumentEdited).compactMap(\.fileURL)))
        if document === currentDocument {
            updateTitle()
            sidebar.select(document.fileURL)
        }
    }

    // MARK: - Responder chain

    /// Save, Save As, Print and the like go to the document shown.
    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        if let currentDocument, currentDocument.responds(to: action) {
            return currentDocument
        }
        return super.supplementalTarget(forAction: action, sender: sender)
    }

    // MARK: - NSWindowDelegate

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        currentDocument?.undoManager
    }

    /// Asks about each file with unsaved changes in turn, showing it, before
    /// the window closes. Those in windows of their own stay open.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        documentsToReview = documents.filter { $0.isDocumentEdited && $0.windowControllers.isEmpty }
        guard documentsToReview.isEmpty else {
            reviewNextDocument()
            return false
        }
        return true
    }

    private func reviewNextDocument() {
        guard !documentsToReview.isEmpty else {
            window?.close()
            return
        }
        let document = documentsToReview.removeFirst()
        show(document)
        document.canClose(withDelegate: self, shouldClose: #selector(document(_:shouldClose:contextInfo:)),
                          contextInfo: nil)
    }

    @objc private func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) {
        if shouldClose {
            reviewNextDocument()
        } else {
            documentsToReview = []
        }
    }

    func windowWillClose(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self, name: .markdownDocumentEditedChanged, object: nil)
        for document in documents where document.project === self {
            document.project = nil
            if document.windowControllers.isEmpty {
                document.close()
            }
        }
        documents = []
        currentDocument = nil
        sidebar.stopWatching()
        onClose?()
    }

    // MARK: - NSToolbarDelegate

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        NSToolbarItem(itemIdentifier: itemIdentifier)
    }
}
