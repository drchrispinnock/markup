import AppKit
import MarkupCore

/// The project's own words for the spelling checker (`dictionary.txt`,
/// `ProjectDictionary`): the editor of a file in a project accepts them, and
/// right-clicking a misspelt word offers Learn Spelling in Project, which
/// adds it to the file.
extension EditorViewController {
    /// Tells the spelling checker to accept the project's words in this
    /// editor, as well as those Ignore Spelling has added, and checks the
    /// text again if they changed.
    func applyProjectDictionary() {
        let words = document?.project?.dictionaryWords() ?? []
        guard words != projectDictionaryWords else { return }
        let checker = NSSpellChecker.shared
        let tag = textView.spellCheckerDocumentTag
        let previous = Set(projectDictionaryWords)
        let ignored = (checker.ignoredWords(inSpellDocumentWithTag: tag) ?? []).filter { !previous.contains($0) }
        checker.setIgnoredWords(ignored + words, inSpellDocumentWithTag: tag)
        projectDictionaryWords = words
        textView.recheckText()
    }

    /// The misspelt word that the character at `index` is in, if the text
    /// is being checked there.
    func misspelledWord(at index: Int) -> NSRange? {
        guard textView.isContinuousSpellCheckingEnabled, index < storage.length else { return nil }
        let word = textView.selectionRange(forProposedRange: NSRange(location: index, length: 0), granularity: .selectByWord)
        guard word.length > 0, !(textView.skipsCheckingInCode && textView.isCode(word)) else { return nil }
        let text = (storage.string as NSString).substring(with: word)
        let found = NSSpellChecker.shared.checkSpelling(of: text, startingAt: 0, language: nil, wrap: false,
                                                        inSpellDocumentWithTag: textView.spellCheckerDocumentTag,
                                                        wordCount: nil)
        guard found.location != NSNotFound else { return nil }
        return NSRange(location: word.location + found.location, length: found.length)
    }

    /// Adds Learn Spelling in Project after Learn Spelling (or at the top)
    /// when the character at `index` is in a misspelt word and the file is
    /// in a project.
    func addLearnInProjectItem(to menu: NSMenu, at index: Int) {
        guard document?.project != nil, let range = misspelledWord(at: index) else { return }
        let word = (storage.string as NSString).substring(with: range)
        let item = NSMenuItem(title: "Learn Spelling in Project", action: #selector(learnSpellingInProject(_:)),
                              keyEquivalent: "")
        item.target = self
        item.representedObject = word
        item.toolTip = "Adds “\(word)” to the project’s \(ProjectDictionary.fileName)"
        if let learn = menu.items.firstIndex(where: { $0.title == "Learn Spelling" }) {
            menu.insertItem(item, at: learn + 1)
        } else {
            menu.insertItem(.separator(), at: 0)
            menu.insertItem(item, at: 0)
        }
    }

    /// Learn Spelling in Project: adds the word to `dictionary.txt`, which
    /// every editor in the project then accepts.
    @objc func learnSpellingInProject(_ sender: NSMenuItem) {
        guard let word = sender.representedObject as? String, let project = document?.project else { return }
        if !project.addToDictionary(word) { NSSound.beep() }
    }
}
