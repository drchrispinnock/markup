import AppKit
import MarkupCore

/// File > Print prints the document formatted, as the editor shows it,
/// whichever view the window is in. Plain text prints as it is.
extension MarkdownDocument {
    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        let printInfo = self.printInfo.copy() as! NSPrintInfo
        printInfo.dictionary().addEntries(from: printSettings)
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = false
        printInfo.isVerticallyCentered = false

        let pageWidth = printInfo.paperSize.width - printInfo.leftMargin - printInfo.rightMargin
        let operation = NSPrintOperation(view: Self.printView(for: currentMarkdown, plainText: isPlainText,
                                                                   imageFolders: imageFolders, width: pageWidth), printInfo: printInfo)
        operation.jobTitle = displayName
        return operation
    }

    /// The folders the document's images are looked up in.
    var imageFolders: [URL] {
        editorIfLoaded?.imageFolders ?? Settings.shared.imageFolders(forDocumentAt: fileURL)
    }

    /// A text view holding the formatted document, as tall as its text.
    /// It has no window, no spelling underlines and no caret.
    static func printView(for markdown: String, plainText: Bool, imageFolders: [URL],
                          width: CGFloat) -> NSTextView {
        let textView = NSTextView(usingTextLayoutManager: false)
        let layoutManager = EditorLayoutManager()
        layoutManager.centersImages = Settings.shared.centersImages
        textView.textContainer?.replaceLayoutManager(layoutManager)
        textView.frame = NSRect(x: 0, y: 0, width: width, height: 0)
        textView.isEditable = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.drawsBackground = false
        // Dark text on paper, even in dark mode. Colours such as
        // `NSColor.textColor` take their value from the view's appearance.
        textView.appearance = NSAppearance(named: .aqua)

        textView.textStorage?.setAttributedString(
            plainText ? NSAttributedString(string: markdown, attributes: EditorViewController.markdownAttributes)
                      : withTagsAsText(withoutDivisions(
                          EditorViewController.formattedText(fromMarkdown: markdown, imageFolders: imageFolders))))
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        textView.sizeToFit()
        return textView
    }

    /// The text without the lines shown as labelled rules (Leanpub's
    /// divisions, and the lines opening and closing asides, blurbs and blockquotes),
    /// which are instructions, not text. A scene break is part of the book,
    /// so it prints, as centred asterisks.
    private static func withoutDivisions(_ formatted: NSAttributedString) -> NSAttributedString {
        let text = NSMutableAttributedString(attributedString: formatted)
        var divisions: [(range: NSRange, isSceneBreak: Bool)] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let cell = (value as? NSTextAttachment)?.attachmentCell as? DivisionAttachmentCell else { return }
            divisions.append((range, cell.label == LeanpubDivision.sceneBreak.title.uppercased()))
        }
        // From the end, so that the ranges before stay right.
        for division in divisions.reversed() {
            if division.isSceneBreak {
                var attributes = BlockStyle.paragraph.attributes
                let style = NSMutableParagraphStyle()
                style.setParagraphStyle(attributes[.paragraphStyle] as? NSParagraphStyle ?? .default)
                style.alignment = .center
                attributes[.paragraphStyle] = style
                text.replaceCharacters(in: division.range, with: NSAttributedString(string: "* * *", attributes: attributes))
                continue
            }
            var line = (text.string as NSString).lineRange(for: division.range)
            // Of the blank lines above and below it, one is enough.
            let string = text.string as NSString
            let isAfterBlank = line.location == 0 || string.substring(to: line.location).hasSuffix("\n\n")
            if isAfterBlank, NSMaxRange(line) < string.length, string.character(at: NSMaxRange(line)) == 0x0A {
                line.length += 1
            }
            text.deleteCharacters(in: line)
        }
        return text
    }

    /// The text with each variable's and citation's value as ordinary text,
    /// in the style of the text around it, without the editor's shading.
    private static func withTagsAsText(_ formatted: NSAttributedString) -> NSAttributedString {
        let text = NSMutableAttributedString(attributedString: formatted)
        var tags: [(range: NSRange, value: NSAttributedString)] = []
        // By attachment, as adjacent identical tags make one run of tags.
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard value != nil,
                  let tag = text.attribute(.markupTag, at: range.location, effectiveRange: nil) as? MarkupTag else { return }
            var attributes = text.attributes(at: range.location, effectiveRange: nil)
            for key in [.attachment, .markupTag, .toolTip] as [NSAttributedString.Key] { attributes[key] = nil }
            tags.append((range, NSAttributedString(string: tag.value, attributes: attributes)))
        }
        for tag in tags.reversed() { text.replaceCharacters(in: tag.range, with: tag.value) }
        return text
    }
}
