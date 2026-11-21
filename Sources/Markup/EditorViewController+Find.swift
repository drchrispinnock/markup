import AppKit

/// Find across the project: what the find bar finds in a project's editor
/// is found in all of the project's files too, and the sidebar colours
/// those that have it (`ProjectWindowController+Find`).
extension EditorViewController {
    /// Tells the project the text being found as it is typed in the find
    /// bar, and that nothing is once the find bar closes.
    func watchFindBar(in scrollView: NSScrollView) {
        findBarObservation = scrollView.observe(\.isFindBarVisible) { [weak self] scrollView, _ in
            MainActor.assumeIsolated {
                guard let self, let project = self.document?.project, project.currentDocument === self.document else { return }
                // Shown, it may not have its text yet; typing will tell.
                if !scrollView.isFindBarVisible {
                    project.setProjectSearch(nil)
                } else if let text = self.findSearchField?.stringValue, !text.isEmpty {
                    project.setProjectSearch(text)
                }
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(findFieldChanged(_:)),
                                               name: NSControl.textDidChangeNotification, object: nil)
    }

    @objc private func findFieldChanged(_ notification: Notification) {
        guard let field = notification.object as? NSSearchField, field === findSearchField,
              let project = document?.project else { return }
        project.setProjectSearch(field.stringValue)
    }

    /// The find bar's search field, once it has been shown.
    var findSearchField: NSSearchField? {
        func field(in view: NSView) -> NSSearchField? {
            if let field = view as? NSSearchField { return field }
            for subview in view.subviews {
                if let found = field(in: subview) { return found }
            }
            return nil
        }
        return textView.enclosingScrollView?.findBarView.flatMap(field(in:))
    }

    /// Shows the find bar finding `query`, and selects its first match
    /// after the caret. The find pasteboard, which the find bar reads,
    /// gets `query` too, as Use Selection for Find would. Find Next goes
    /// first: with the find bar showing, it finds only once the search is
    /// done, later.
    func showFindBar(searching query: String) {
        let pasteboard = NSPasteboard(name: .find)
        pasteboard.clearContents()
        pasteboard.setString(query, forType: .string)
        let action = NSMenuItem()
        let isShowing = textView.enclosingScrollView?.isFindBarVisible == true
        if !isShowing {
            action.tag = NSTextFinder.Action.nextMatch.rawValue
            textView.performTextFinderAction(action)
        }
        action.tag = NSTextFinder.Action.showFindInterface.rawValue
        textView.performTextFinderAction(action)
        // A find bar already showing keeps its text, so is given this.
        if let field = findSearchField, field.stringValue != query {
            field.stringValue = query
            field.sendAction(field.action, to: field.target)
        }
    }
}
