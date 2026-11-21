import UIKit

/// Learn Spelling, which iPadOS doesn't offer: the edit menu for a word the
/// spelling checker marks gets Learn Spelling, which adds it to the words
/// `UITextChecker` knows, and for a word learned, Unlearn Spelling.
extension EditorViewController {
    /// The word `range` selects, or the word around it when it is a caret.
    func word(in range: NSRange) -> (range: NSRange, text: String)? {
        var wordRange = range
        if range.length == 0 {
            guard let position = textView.position(from: textView.beginningOfDocument, offset: range.location),
                  let found = textView.tokenizer.rangeEnclosingPosition(position, with: .word,
                                                                        inDirection: .storage(.backward))
                      ?? textView.tokenizer.rangeEnclosingPosition(position, with: .word, inDirection: .storage(.forward))
            else { return nil }
            wordRange = NSRange(location: textView.offset(from: textView.beginningOfDocument, to: found.start),
                                length: textView.offset(from: found.start, to: found.end))
        }
        let text = string.substring(with: wordRange).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        return (wordRange, text)
    }

    /// The language the checker uses: the keyboard's, or the first it has.
    var spellingLanguage: String {
        let preferred = textView.textInputMode?.primaryLanguage ?? Locale.preferredLanguages.first ?? "en"
        let languages = UITextChecker.availableLanguages
        if languages.contains(preferred) { return preferred }
        let base = String(preferred.prefix(2))
        return languages.first { $0.hasPrefix(base) } ?? languages.first ?? "en"
    }

    func isMisspelled(_ word: String) -> Bool {
        let checker = UITextChecker()
        let range = checker.rangeOfMisspelledWord(in: word, range: NSRange(location: 0, length: (word as NSString).length),
                                                  startingAt: 0, wrap: false, language: spellingLanguage)
        return range.location != NSNotFound
    }

    /// Learn Spelling or Unlearn Spelling for the word in `range`, if it
    /// has one.
    func spellingActions(for range: NSRange) -> [UIMenuElement] {
        guard textView.spellCheckingType != .no, let (_, word) = word(in: range) else { return [] }
        if UITextChecker.hasLearnedWord(word) {
            return [UIAction(title: "Unlearn Spelling", image: UIImage(systemName: "text.badge.minus")) { [weak self] _ in
                UITextChecker.unlearnWord(word)
                self?.recheckSpelling()
            }]
        }
        guard isMisspelled(word) else { return [] }
        return [UIAction(title: "Learn Spelling", image: UIImage(systemName: "text.badge.plus")) { [weak self] _ in
            UITextChecker.learnWord(word)
            self?.recheckSpelling()
        }]
    }

    /// Has the text view check the text again, so a word just learned loses
    /// its underline.
    func recheckSpelling() {
        let type = textView.spellCheckingType
        textView.spellCheckingType = .no
        textView.setNeedsDisplay()
        DispatchQueue.main.async { [weak self] in
            self?.textView.spellCheckingType = type
            self?.textView.setNeedsDisplay()
        }
    }
}

extension EditorViewController {
    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                  suggestedActions: [UIMenuElement]) -> UIMenu? {
        let actions = spellingActions(for: range)
        guard !actions.isEmpty else { return nil }
        return UIMenu(children: suggestedActions + [UIMenu(options: .displayInline, children: actions)])
    }
}
