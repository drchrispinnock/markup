import AppKit
import MarkupCore

/// The project's own words for the spelling checker, in `dictionary.txt`
/// (`ProjectDictionary`), which its editors accept
/// (`EditorViewController.applyProjectDictionary()`).
extension ProjectWindowController {
    /// Where the project's `dictionary.txt` may be: in the project folder,
    /// or in the one above it, as for a Leanpub book, whose project is its
    /// `manuscript` folder.
    var dictionaryURLs: [URL] {
        let name = ProjectDictionary.fileName
        return [root.appendingPathComponent(name), root.deletingLastPathComponent().appendingPathComponent(name)]
    }

    /// The words in the project's `dictionary.txt` files; none if there are
    /// none. Read each time, since the folder above isn't watched.
    func dictionaryWords() -> [String] {
        let texts = dictionaryURLs.compactMap { try? String(contentsOf: $0, encoding: .utf8) }
        return ProjectDictionary.words(from: texts.joined(separator: "\n"))
    }

    /// Adds `word` to `dictionary.txt` (the project folder's, or the one
    /// above if only that exists), making it if need be, and tells the
    /// editors. Returns false if it couldn't be written.
    @discardableResult
    func addToDictionary(_ word: String) -> Bool {
        let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
        let url = dictionaryURLs.first(where: exists) ?? dictionaryURLs[0]
        let text = try? String(contentsOf: url, encoding: .utf8)
        if let added = ProjectDictionary.adding(word, to: text) {
            do {
                try added.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                return false
            }
        }
        filesChanged()
        return true
    }
}
