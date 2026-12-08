import AppKit
import MarkupCore

/// The project's own words for the spelling checker, in `dictionary.txt`
/// (`ProjectDictionary`), which its editors accept
/// (`EditorViewController.applyProjectDictionary()`).
extension ProjectWindowController {
    /// The words in the project's `dictionary.txt`; none if there is none.
    func dictionaryWords() -> [String] {
        if let read = dictionaryWordsOnDisk { return read }
        let text = try? String(contentsOf: root.appendingPathComponent(ProjectDictionary.fileName), encoding: .utf8)
        let words = text.map(ProjectDictionary.words(from:)) ?? []
        dictionaryWordsOnDisk = words
        return words
    }

    /// Adds `word` to `dictionary.txt`, making it if need be, and tells the
    /// editors. Returns false if it couldn't be written.
    @discardableResult
    func addToDictionary(_ word: String) -> Bool {
        let url = root.appendingPathComponent(ProjectDictionary.fileName)
        let text = try? String(contentsOf: url, encoding: .utf8)
        guard let added = ProjectDictionary.adding(word, to: text) else { return true }
        do {
            try added.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            return false
        }
        filesChanged()
        return true
    }
}
