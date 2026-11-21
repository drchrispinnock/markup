import AppKit
import MarkupCore

/// Find across the project: while the find bar shows in the project's
/// editor, the sidebar marks the files (and the folders holding them) that
/// have its text, and choosing one shows its find bar with the same text,
/// at the first match.
extension ProjectWindowController {
    /// Sets the text being found (nil or empty when the find bar closes),
    /// marking the files that have it once typing pauses.
    func setProjectSearch(_ query: String?) {
        let query = query.flatMap { $0.isEmpty ? nil : $0 }
        guard query != projectSearch else { return }
        projectSearch = query
        scheduleSearchUpdate()
    }

    /// Marks the files again once things settle, after an edit or a change
    /// on disk, if something is being found.
    func scheduleSearchUpdate(delay: TimeInterval = 0.2) {
        searchUpdate?.cancel()
        let update = DispatchWorkItem { [weak self] in self?.updateSearchMatches() }
        searchUpdate = update
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: update)
    }

    /// Marks the files with the text being found in the sidebar.
    func updateSearchMatches() {
        searchUpdate?.cancel()
        searchUpdate = nil
        sidebar.setMatches(projectSearch.map(searchMatches(for:)) ?? [:])
    }

    /// How many times each of the project's Markdown files with `query` has
    /// it, open ones as edited.
    func searchMatches(for query: String) -> [URL: Int] {
        var matches: [URL: Int] = [:]
        var texts: [URL: (markdown: String, text: String)] = [:]
        for file in markdownFiles() {
            let text = searchableTexts[file.url].flatMap { $0.markdown == file.markdown ? $0.text : nil }
                ?? ProjectSearch.searchableText(inMarkdown: file.markdown)
            texts[file.url] = (file.markdown, text)
            let count = ProjectSearch.matchCount(of: query, in: text)
            if count > 0 { matches[file.url] = count }
        }
        searchableTexts = texts
        return matches
    }

    /// Shows the find bar in `editor` with the text being found, at its
    /// first match, as when a marked file is chosen.
    func continueSearch(in editor: EditorViewController) {
        guard let projectSearch else { return }
        editor.showFindBar(searching: projectSearch)
    }
}
