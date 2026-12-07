import AppKit
import MarkupCore

/// The editor's text view. It passes clicks on list markers and links to
/// the controller, and lets the controller decide what copied text looks like
/// and how pasted text goes in.
@MainActor
final class EditorTextView: NSTextView {
    /// Called with the character index of a clicked list marker. Returns true
    /// if it handled the click.
    var markerClickHandler: ((Int) -> Bool)?

    /// Called with the character index of a clicked link, on a click that
    /// isn't a drag, has no modifier keys and isn't a double click.
    var linkClickHandler: ((Int) -> Void)?

    /// The plain text to put on the pasteboard for a range of the document.
    var plainTextForCopy: ((NSRange) -> String)?

    /// Called with pasted or dropped text. Returns true if it put the text
    /// in, or false to leave it to the text view.
    var pasteHandler: ((String) -> Bool)?

    // MARK: - Spelling and grammar

    static let checkSpellingKey = "MarkupCheckSpellingWhileTyping"
    static let checkGrammarKey = "MarkupCheckGrammarWithSpelling"
    static let correctSpellingKey = "MarkupCorrectSpellingAutomatically"

    /// Where the spelling and grammar settings are kept. They are shared by
    /// every editor using the same defaults, and survive relaunching.
    var checkingDefaults = UserDefaults.standard {
        didSet { applyCheckingDefaults() }
    }

    private var isObservingCheckingDefaults = false

    /// False while the text is Markdown source (the Markdown view of a
    /// Markdown file), where markers and code would be marked as misspelt:
    /// spelling and grammar aren't checked then, whatever the settings say,
    /// and the Edit menu's toggles change the settings for the other view.
    var checksSpelling = true {
        didSet {
            guard checksSpelling != oldValue else { return }
            applyCheckingDefaults()
        }
    }

    /// Whether spelling, grammar and correction leave code alone: lines in
    /// the Code style and inline code (`Settings.skipsSpellingInCode`).
    /// Changing it checks the text again.
    var skipsCheckingInCode = false {
        didSet {
            guard skipsCheckingInCode != oldValue else { return }
            recheckText()
        }
    }

    /// Turns checking off and on, which takes away the marks and checks the
    /// text again.
    func recheckText() {
        let spelling = isContinuousSpellCheckingEnabled, grammar = isGrammarCheckingEnabled
        isGrammarCheckingEnabled = false
        isContinuousSpellCheckingEnabled = false
        isContinuousSpellCheckingEnabled = spelling
        isGrammarCheckingEnabled = grammar
    }

    /// Whether any of `range` is code.
    func isCode(_ range: NSRange) -> Bool {
        guard let storage = textStorage, range.location < storage.length else { return false }
        let range = NSIntersectionRange(range, NSRange(location: 0, length: storage.length))
        var found = false
        storage.enumerateAttributes(in: range) { attributes, _, stop in
            if attributes[.inlineCode] != nil || (attributes[.blockStyle] as? Int) == BlockStyle.code.rawValue {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    /// `results` without the misspellings, grammar and corrections in code,
    /// when code is to be skipped.
    func resultsToKeep(_ results: [NSTextCheckingResult]) -> [NSTextCheckingResult] {
        guard skipsCheckingInCode else { return results }
        let skipped: NSTextCheckingResult.CheckingType = [.spelling, .grammar, .correction]
        return results.filter { skipped.intersection($0.resultType).isEmpty || !isCode($0.range) }
    }

    /// Leaves out what the checker found in code, when it is to be skipped.
    override func handleTextCheckingResults(_ results: [NSTextCheckingResult], forRange range: NSRange,
                                            types checkingTypes: NSTextCheckingTypes,
                                            options: [NSSpellChecker.OptionKey: Any] = [:],
                                            orthography: NSOrthography, wordCount: Int) {
        super.handleTextCheckingResults(resultsToKeep(results), forRange: range, types: checkingTypes, options: options,
                                        orthography: orthography, wordCount: wordCount)
    }

    private static let checkingKeys: [Selector: String] = [
        #selector(toggleContinuousSpellChecking(_:)): checkSpellingKey,
        #selector(toggleGrammarChecking(_:)): checkGrammarKey,
        #selector(toggleAutomaticSpellingCorrection(_:)): correctSpellingKey,
    ]

    /// Sets spelling and grammar checking from `checkingDefaults`. Spelling
    /// and grammar are checked by default. Automatic correction is off by
    /// default, because it changes words as you type.
    func applyCheckingDefaults() {
        checkingDefaults.register(defaults: [
            Self.checkSpellingKey: true,
            Self.checkGrammarKey: true,
            Self.correctSpellingKey: false,
        ])
        isContinuousSpellCheckingEnabled = checksSpelling && checkingDefaults.bool(forKey: Self.checkSpellingKey)
        isGrammarCheckingEnabled = checksSpelling && checkingDefaults.bool(forKey: Self.checkGrammarKey)
        isAutomaticSpellingCorrectionEnabled = checksSpelling && checkingDefaults.bool(forKey: Self.correctSpellingKey)

        if !isObservingCheckingDefaults {
            isObservingCheckingDefaults = true
            NotificationCenter.default.addObserver(self, selector: #selector(checkingDefaultsChanged(_:)),
                                                   name: .markupCheckingDefaultsChanged, object: nil)
        }
    }

    @objc private func checkingDefaultsChanged(_ notification: Notification) {
        guard notification.object as? UserDefaults === checkingDefaults else { return }
        applyCheckingDefaults()
    }

    // The Edit > Spelling and Grammar toggles. NSTextView changes only its
    // own setting, so save it and tell the other editors.

    override func toggleContinuousSpellChecking(_ sender: Any?) {
        guard checksSpelling else { return toggleCheckingDefault(Self.checkSpellingKey) }
        super.toggleContinuousSpellChecking(sender)
        saveCheckingDefaults()
    }

    override func toggleGrammarChecking(_ sender: Any?) {
        guard checksSpelling else { return toggleCheckingDefault(Self.checkGrammarKey) }
        super.toggleGrammarChecking(sender)
        saveCheckingDefaults()
    }

    override func toggleAutomaticSpellingCorrection(_ sender: Any?) {
        guard checksSpelling else { return toggleCheckingDefault(Self.correctSpellingKey) }
        super.toggleAutomaticSpellingCorrection(sender)
        saveCheckingDefaults()
    }

    /// Without checking, a toggle changes the setting alone.
    private func toggleCheckingDefault(_ key: String) {
        checkingDefaults.set(!checkingDefaults.bool(forKey: key), forKey: key)
        NotificationCenter.default.post(name: .markupCheckingDefaultsChanged, object: checkingDefaults)
    }

    // Without checking, the toggles are ticked as the settings are.
    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if !checksSpelling, let action = item.action, let key = Self.checkingKeys[action] {
            item.state = checkingDefaults.bool(forKey: key) ? .on : .off
            return true
        }
        return super.validateMenuItem(item)
    }

    private func saveCheckingDefaults() {
        checkingDefaults.set(isContinuousSpellCheckingEnabled, forKey: Self.checkSpellingKey)
        checkingDefaults.set(isGrammarCheckingEnabled, forKey: Self.checkGrammarKey)
        checkingDefaults.set(isAutomaticSpellingCorrectionEnabled, forKey: Self.correctSpellingKey)
        NotificationCenter.default.post(name: .markupCheckingDefaultsChanged, object: checkingDefaults)
    }

    // MARK: - List markers and links

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = markerIndex(at: point), markerClickHandler?(index) == true {
            return
        }
        if let linkClickHandler, event.clickCount == 1,
           event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           let index = linkIndex(at: point) {
            // A click follows the link; a drag selects, as usual.
            guard let next = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) else { return }
            if next.type == .leftMouseUp {
                linkClickHandler(index)
                return
            }
        }
        super.mouseDown(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        if linkClickHandler != nil, linkIndex(at: convert(event.locationInWindow, from: nil)) != nil {
            NSCursor.pointingHand.set()
        }
    }

    /// The index of the list marker drawn at `point`, in view coordinates.
    func markerIndex(at point: NSPoint) -> Int? {
        index(at: point, with: .listMarker)
    }

    /// The index of the link character drawn at `point`, in view
    /// coordinates.
    func linkIndex(at point: NSPoint) -> Int? {
        index(at: point, with: .markdownLink)
    }

    /// The index of the character drawn at `point`, if it has `key`.
    private func index(at point: NSPoint, with key: NSAttributedString.Key) -> Int? {
        guard let layoutManager, let textContainer, let textStorage else { return nil }
        let containerPoint = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: containerPoint, in: textContainer, fractionOfDistanceThroughGlyph: nil)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
        guard glyphRect.contains(containerPoint) else { return nil }
        let index = layoutManager.characterIndexForGlyph(at: glyph)
        return textStorage.attribute(key, at: index, effectiveRange: nil) != nil ? index : nil
    }

    /// The type a plain text view asks to write its text as: the old name for
    /// `.string`, which isn't equal to it.
    static let legacyStringType = NSPasteboard.PasteboardType("NSStringPboardType")

    override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string || type == Self.legacyStringType, let plainTextForCopy else {
            return super.writeSelection(to: pboard, type: type)
        }
        let text = selectedRanges.map { plainTextForCopy($0.rangeValue) }.joined(separator: "\n")
        return pboard.setString(text, forType: .string)
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string || type == Self.legacyStringType, let pasteHandler,
              let text = pboard.string(forType: .string), pasteHandler(text) else {
            return super.readSelection(from: pboard, type: type)
        }
        return true
    }
}

extension Notification.Name {
    /// Posted with the `UserDefaults` whose spelling and grammar settings an
    /// editor has just changed.
    static let markupCheckingDefaultsChanged = Notification.Name("MarkupCheckingDefaultsChanged")
}
