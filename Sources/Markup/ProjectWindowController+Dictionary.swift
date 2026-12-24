import AppKit
import MarkupCore

/// The project's own words for the spelling checker, in `dictionary.txt`
/// (`ProjectDictionary`), which its editors accept
/// (`EditorViewController.applyProjectDictionary()`).
extension ProjectWindowController {
    /// The project's `dictionary.txt`, in the project folder (for a
    /// Leanpub book, its `manuscript` folder).
    var dictionaryURL: URL {
        root.appendingPathComponent(ProjectDictionary.fileName)
    }

    /// The words in the project's `dictionary.txt`; none if there is none.
    func dictionaryWords() -> [String] {
        let text = (try? String(contentsOf: dictionaryURL, encoding: .utf8)) ?? ""
        return ProjectDictionary.words(from: text)
    }

    /// Adds `word` to the project's `dictionary.txt`, making it if need be,
    /// and tells the editors. Returns false if it couldn't be written.
    @discardableResult
    func addToDictionary(_ word: String) -> Bool {
        let url = dictionaryURL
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
