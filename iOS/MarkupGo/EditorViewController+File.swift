import UIKit

extension EditorViewController {
    /// Shows the file's name, which a tap on it renames, and a Save & Close
    /// button, and has the file save this editor's Markdown and reload it
    /// when it changes elsewhere.
    func connectFile() {
        guard let file else { return }
        navigationItem.title = file.localizedName
        navigationItem.largeTitleDisplayMode = .never
        // Tapping the title shows the file's menu, with Rename.
        navigationItem.style = .editor
        navigationItem.renameDelegate = self
        navigationItem.documentProperties = UIDocumentProperties(url: file.fileURL)
        navigationItem.titleMenuProvider = { suggested in UIMenu(children: suggested) }
        let close = UIBarButtonItem(title: "Save & Close", style: .plain, target: nil, action: nil)
        close.primaryAction = UIAction(title: "Save & Close") { [weak self] _ in
            self?.close()
            self?.dismiss(animated: true)
        }
        navigationItem.rightBarButtonItem = close
        file.currentMarkdown = { [weak self] in
            MainActor.assumeIsolated { self?.markdown } ?? file.markdown
        }
        file.didReload = { [weak self] markdown in
            MainActor.assumeIsolated {
                guard let self, markdown != self.markdown else { return }
                let selection = self.textView.selectedRange
                self.load(markdown: markdown)
                self.textView.selectedRange = NSRange(location: min(selection.location, self.storage.length), length: 0)
            }
        }
    }

    /// Saves and closes the file.
    func close() {
        guard let file else { return }
        textView.resignFirstResponder()
        // The file saves after this editor has gone.
        let markdown = markdown
        file.currentMarkdown = { markdown }
        file.didReload = nil
        file.close { _ in }
    }

    /// The name the file gets for `title`, typed as its new name: with the
    /// file's extension unless it was typed, or nil if it can't be a name.
    func fileName(forTitle title: String) -> String? {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains(":") else { return nil }
        let pathExtension = file?.fileURL.pathExtension ?? "md"
        guard !pathExtension.isEmpty, !name.lowercased().hasSuffix("." + pathExtension.lowercased()) else { return name }
        return name + "." + pathExtension
    }

    /// Renames the file to `name` through the document browser, which keeps
    /// iCloud Drive and other providers in step, and shows its new name.
    func renameFile(to name: String) {
        guard let file, name != file.fileURL.lastPathComponent else {
            navigationItem.title = file?.localizedName
            return
        }
        guard let browser = navigationController?.presentingViewController as? UIDocumentBrowserViewController else { return }
        // Saved first, so that what moves is what is shown. UIDocument
        // isn't Sendable, but is used on the main queue throughout.
        nonisolated(unsafe) let document = file
        Task { @MainActor in
            _ = await document.save(to: document.fileURL, for: .forOverwriting)
            do {
                let url = try await browser.renameDocument(at: document.fileURL, proposedName: name)
                navigationItem.title = url.deletingPathExtension().lastPathComponent
                navigationItem.documentProperties = UIDocumentProperties(url: url)
            } catch {
                navigationItem.title = document.localizedName
                let alert = UIAlertController(title: "The file couldn’t be renamed.", message: error.localizedDescription,
                                              preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }
}

extension EditorViewController: UINavigationItemRenameDelegate {
    func navigationItemShouldBeginRenaming(_ navigationItem: UINavigationItem) -> Bool {
        file != nil
    }

    func navigationItem(_ navigationItem: UINavigationItem, shouldEndRenamingWith title: String) -> Bool {
        fileName(forTitle: title) != nil
    }

    func navigationItem(_ navigationItem: UINavigationItem, didEndRenamingWith title: String) {
        guard let name = fileName(forTitle: title) else {
            navigationItem.title = file?.localizedName
            return
        }
        renameFile(to: name)
    }
}
