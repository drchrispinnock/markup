import AppKit
import MarkupCore

/// Bold, italic, strikethrough, inline code, subscript and superscript: the
/// header's buttons and the Format menu. With text selected they apply the
/// style to it, or take it off if it all already has it. With no selection
/// they change what is typed next. Subscript and superscript each take off
/// the other. Code blocks keep their text as typed, so these don't apply in
/// them.
extension EditorViewController {
    @objc func toggleBold(_ sender: Any?) {
        toggle(.bold, actionName: "Bold")
    }

    @objc func toggleItalic(_ sender: Any?) {
        toggle(.italic, actionName: "Italic")
    }

    @objc func toggleStrikethrough(_ sender: Any?) {
        toggle(.strikethrough, actionName: "Strikethrough")
    }

    @objc func toggleCode(_ sender: Any?) {
        toggle(.code, actionName: "Code")
    }

    @objc func toggleHighlight(_ sender: Any?) {
        toggle(.highlight, actionName: "Highlight")
    }

    @objc func toggleUnderline(_ sender: Any?) {
        toggle(.underline, actionName: "Underline")
    }

    @objc func toggleSubscript(_ sender: Any?) {
        toggle(.subscript, actionName: "Subscript")
    }

    @objc func toggleSuperscript(_ sender: Any?) {
        toggle(.superscript, actionName: "Superscript")
    }

    /// The header button for `style`. Highlight and underline have only a
    /// menu item.
    func button(for style: InlineStyle) -> NSButton? {
        switch style {
        case .bold: boldButton
        case .italic: italicButton
        case .strikethrough: strikethroughButton
        case .code: codeButton
        case .subscript: subscriptButton
        case .superscript: superscriptButton
        case .highlight, .underline: nil
        }
    }

    private func toggle(_ style: InlineStyle, actionName: String) {
        guard !isShowingMarkdown else { return }
        let opposite: InlineStyle? = switch style {
        case .subscript: .superscript
        case .superscript: .subscript
        default: nil
        }
        let selection = textView.selectedRange()
        if selection.length == 0 {
            var styles = inlineStylesAtCaret()
            if styles.contains(style) {
                styles.remove(style)
            } else {
                styles.insert(style)
                if let opposite { styles.remove(opposite) }
            }
            typingStyles = (selection.location, styles)
            updateForSelection()
            return
        }
        let turnOn = !isAll(style, in: selection)
        changeAttributes(in: selection) {
            storage.enumerateAttribute(.blockStyle, in: selection) { value, run, _ in
                guard value as? Int != BlockStyle.code.rawValue else { return }
                if turnOn {
                    storage.addAttribute(style.key, value: true, range: run)
                    if let opposite { storage.removeAttribute(opposite.key, range: run) }
                } else {
                    storage.removeAttribute(style.key, range: run)
                }
            }
            storage.applyInlineStyles(in: selection)
        }
        undoManager?.setActionName(actionName)
        updateForSelection()
        view.window?.makeFirstResponder(textView)
    }

    /// Whether every character of `range` that can be styled has `style`.
    /// Newlines, list markers and code blocks don't count.
    func isAll(_ style: InlineStyle, in range: NSRange) -> Bool {
        let string = storage.string as NSString
        var sawText = false
        for index in range.location..<NSMaxRange(range) {
            guard string.character(at: index) != 0x0A, storage.attribute(.listMarker, at: index, effectiveRange: nil) == nil,
                  storage.blockStyle(at: index) != .code
            else { continue }
            guard storage.attribute(style.key, at: index, effectiveRange: nil) != nil else { return false }
            sawText = true
        }
        return sawText
    }

    /// The inline styles that typing at the caret gives: those chosen with
    /// the buttons at this spot, else those of the character before the
    /// caret on its line, else of the one after.
    func inlineStylesAtCaret() -> Set<InlineStyle> {
        let selection = textView.selectedRange()
        if selection.length > 0 {
            return storage.inlineStyles(at: selection.location)
        }
        if let chosen = typingStyles, chosen.location == selection.location {
            return chosen.styles
        }
        typingStyles = nil
        let line = lineRange(at: selection.location)
        if line.length > 0, storage.blockStyle(at: line.location) == .code {
            return []
        }
        let contents = contentsRange(of: line)
        let start = listItem(at: line) != nil ? contents.location + 1 : contents.location
        if selection.location > start {
            return storage.inlineStyles(at: selection.location - 1)
        }
        return selection.location < NSMaxRange(contents) ? storage.inlineStyles(at: selection.location) : []
    }

    /// Whether the selection all has `style`, or typing at the caret would
    /// give it. Its button and menu item are ticked then.
    func isOn(_ style: InlineStyle) -> Bool {
        let selection = textView.selectedRange()
        return selection.length > 0 ? isAll(style, in: selection) : textView.typingAttributes[style.key] != nil
    }

    func updateInlineStyleButtons() {
        for style in InlineStyle.allCases {
            button(for: style)?.state = isOn(style) ? .on : .off
        }
    }
}
