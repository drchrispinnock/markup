import AppKit
import MarkupCore

extension NSAttributedString.Key {
    /// The Markdown of an inline image, exactly as written, on the attachment
    /// character that shows it. Saving and copying write it back unchanged.
    static let markdownImage = NSAttributedString.Key("MarkupMarkdownImage")
}

extension MarkdownImage {
    /// The attachment character that shows the image, video or audio.
    /// `markdown` is the image's Markdown as written, and `attributes` are
    /// the line's. An image on the web is fetched (`WebImages`), and drawn
    /// once it comes.
    @MainActor
    func attachmentString(markdown: String, attributes: [NSAttributedString.Key: Any],
                          folders: [URL]) -> NSAttributedString {
        let attachment = NSTextAttachment()
        let kind = resourceKind
        let url = fileURL(in: folders)
        var picture: NSImage?
        var code: String?
        if kind == .image, let web = webURL {
            picture = WebImages.shared.image(at: web)
        } else if kind == .image {
            picture = url.flatMap(NSImage.init(contentsOf:))
            code = picture == nil ? includedText(at: url) : nil
        }
        let cell = ImageAttachmentCell(picture: picture, code: code, path: path, caption: alt, kind: kind,
                                       isFound: url != nil || webURL != nil, folders: folders)
        if kind == .image, let web = webURL, picture == nil {
            cell.isLoading = !WebImages.shared.hasFailed(web)
            WebImages.shared.load(web) { [weak cell] image in cell?.loaded(image) }
        }
        attachment.attachmentCell = cell
        var attributes = attributes
        attributes[.attachment] = attachment
        attributes[.markdownImage] = markdown
        if attributes[.toolTip] == nil {
            attributes[.toolTip] = [path, markuaPathProblem].compactMap { $0 }.joined(separator: "\n")
        }
        return NSAttributedString(string: "\u{FFFC}", attributes: attributes)
    }

    /// The text of a file that isn't a picture, as Leanpub includes a
    /// resource such as a configuration file in the book as code; nil if
    /// it isn't text.
    func includedText(in folders: [URL]) -> String? {
        let url = fileURL(in: folders)
        return url.flatMap(NSImage.init(contentsOf:)) == nil ? includedText(at: url) : nil
    }

    private func includedText(at url: URL?) -> String? {
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return text.hasSuffix("\n") ? String(text.dropLast()) : text
    }

    /// The image's file: the path looked up in each folder in turn. A path
    /// starting with "/", such as Jekyll's "/assets/a.png" from the website's
    /// root, is looked up without it, and failing that is the file at that
    /// full path, as Insert Image writes for one in none of the folders. Nil
    /// for web addresses, "//" ones included, and for files that can't be
    /// found.
    func fileURL(in folders: [URL]) -> URL? {
        guard !path.isEmpty, !path.contains("://"), !path.hasPrefix("//") else { return nil }
        // Markdown paths are URLs, so spaces may be written as %20.
        let paths = [path, path.removingPercentEncoding].compactMap { $0 }
        let relative = paths.map { $0.hasPrefix("/") ? String($0.dropFirst()) : $0 }
        let candidates = folders.flatMap { folder in relative.map { folder.appendingPathComponent($0) } }
            + paths.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0) }
        return candidates.first { url in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
        }
    }
}

/// Images on the web, fetched once and kept, so that each editor showing
/// one gets it. Tests replace `fetch`.
@MainActor
final class WebImages {
    static let shared = WebImages()

    var fetch: @Sendable (URL) async -> Data? = { url in try? await URLSession.shared.data(from: url).0 }

    private var images: [URL: NSImage] = [:]
    private var failed: Set<URL> = []
    private var waiting: [URL: [(NSImage?) -> Void]] = [:]

    /// The image at `url`, if it has come.
    func image(at url: URL) -> NSImage? { images[url] }

    /// Whether fetching the image at `url` failed.
    func hasFailed(_ url: URL) -> Bool { failed.contains(url) }

    /// Calls `then` with the image at `url`, fetching it if need be, or nil
    /// if it can't be had.
    func load(_ url: URL, then: @escaping (NSImage?) -> Void) {
        if let image = images[url] { return then(image) }
        if failed.contains(url) { return then(nil) }
        if waiting[url] != nil {
            waiting[url]!.append(then)
            return
        }
        waiting[url] = [then]
        let fetch = self.fetch
        Task {
            let image = await fetch(url).flatMap(NSImage.init(data:))
            if let image { images[url] = image } else { failed.insert(url) }
            for waiter in waiting.removeValue(forKey: url) ?? [] { waiter(image) }
        }
    }

    /// Forgets every image, so they are fetched again (View > Reload Images).
    func forget() {
        images = [:]
        failed = []
    }
}

/// Draws a resource: an image, or a placeholder naming the path if it can't
/// be found (or while one on the web is coming), a video as a frame with a
/// play button (its `poster` in it, if any) and audio as a bar. A text
/// file, which Leanpub includes as code, is drawn as a code block across the
/// text, under the caption from the attribute list above it
/// (`{caption: "x", format: ini}`), if any.
///
/// A figure, a resource alone on its line, takes Markua's attributes from
/// the attribute list on the (hidden) line above it (`ResourceAttributes`):
/// its width or height, alignment and caption. Its text, `[text]`, is its
/// caption, drawn under it. A figure wider than the text is shrunk to fit;
/// an image in a line of text is drawn at its actual size.
final class ImageAttachmentCell: NSTextAttachmentCell {
    private(set) var picture: NSImage?
    /// The text of an included text file.
    let code: String?
    let path: String
    /// The resource's text, Markua's caption.
    let captionText: String
    let kind: MarkdownImage.ResourceKind
    /// Whether the file was found (or is on the web).
    let isFound: Bool
    /// Where a video's poster is looked for.
    let folders: [URL]
    /// Whether an image on the web is still coming.
    var isLoading = false

    init(picture: NSImage?, code: String? = nil, path: String, caption: String = "",
         kind: MarkdownImage.ResourceKind = .image, isFound: Bool = true, folders: [URL] = []) {
        self.picture = picture
        self.code = code
        self.path = path
        self.captionText = caption
        self.kind = kind
        self.isFound = isFound
        self.folders = folders
        super.init(imageCell: nil)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private static let placeholderAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13),
        .foregroundColor: NSColor.secondaryLabelColor,
    ]

    private var placeholderText: String { isLoading ? "Loading image: \(path)" : "Image not found: \(path)" }

    /// Whether the cell draws the not-found (or loading) placeholder.
    private var isPlaceholder: Bool { kind == .image && picture == nil }

    private static let videoSize = NSSize(width: 320, height: 180)
    private static let audioSize = NSSize(width: 300, height: 36)

    /// The resource's own size: the image's, a video's poster's (or 16:9),
    /// audio's bar.
    private var naturalSize: NSSize {
        switch kind {
        case .image:
            guard let picture, picture.size.width > 0, picture.size.height > 0 else { return .zero }
            return picture.size
        case .video:
            if let poster, poster.size.width > 0, poster.size.height > 0 {
                return NSSize(width: Self.videoSize.width, height: floor(Self.videoSize.width * poster.size.height / poster.size.width))
            }
            return Self.videoSize
        case .audio:
            return Self.audioSize
        }
    }

    private func placeholderSize(fittingWidth maxWidth: CGFloat) -> NSSize {
        let text = (placeholderText as NSString).size(withAttributes: Self.placeholderAttributes)
        return NSSize(width: min(ceil(text.width) + 20, maxWidth), height: 28)
    }

    /// The resource's size in a figure in text `textWidth` wide, with its
    /// attributes: its width (or height) as set, or full width if
    /// fullbleed, the other in proportion, and no wider than the text.
    func figureSize(textWidth: CGFloat, attributes: ResourceAttributes?) -> NSSize {
        let natural = naturalSize
        guard natural.width > 0, natural.height > 0 else { return natural }
        var size = natural
        let ratio = natural.height / natural.width
        if attributes?.fullbleed == true {
            size = NSSize(width: textWidth, height: textWidth * ratio)
        } else if let width = attributes?.width?.points(in: Double(textWidth)) {
            let height = attributes?.height.map { CGFloat($0.points(in: Double(textWidth))) } ?? CGFloat(width) * ratio
            size = NSSize(width: CGFloat(width), height: height)
        } else if let height = attributes?.height?.points(in: Double(textWidth)) {
            size = NSSize(width: CGFloat(height) / ratio, height: CGFloat(height))
        }
        if size.width > textWidth {
            size = NSSize(width: textWidth, height: size.height * textWidth / size.width)
        }
        return NSSize(width: max(floor(size.width), 1), height: max(floor(size.height), 1))
    }

    // MARK: - Layout

    /// Where things go, as last laid out: the resource's size, the caption
    /// under it, the width of the two together and how they are aligned in
    /// the cell.
    private var contentSize: NSSize = .zero
    private var figureCaption: String?
    private var captionHeight: CGFloat = 0
    private var blockWidth: CGFloat = 0
    private var figureAlignment: ResourceAttributes.Alignment = .left
    private weak var layoutManager: NSLayoutManager?

    private static let figureCaptionAttributes: [NSAttributedString.Key: Any] = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        return [
            .font: NSFontManager.shared.convert(NSFont.systemFont(ofSize: 12), toHaveTrait: .italicFontMask),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
        ]
    }()

    // The text system lays out on the main thread.

    override func cellSize() -> NSSize {
        MainActor.assumeIsolated {
            isPlaceholder ? placeholderSize(fittingWidth: .greatestFiniteMagnitude) : naturalSize
        }
    }

    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                            glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        nonisolated(unsafe) let textContainer = textContainer
        return MainActor.assumeIsolated {
            layoutManager = textContainer.layoutManager
            let textStorage = textContainer.layoutManager?.textStorage
            // Less a point, so that the newline after it stays on the line.
            let rest = max(floor(lineFrag.width - textContainer.lineFragmentPadding - position.x - 1), 16)
            if let code, let textStorage {
                caption = Self.caption(above: charIndex, in: textStorage)
                blockWidth = 0
                let width = max(rest, 100)
                return NSRect(origin: .zero, size: NSSize(width: width, height: codeLayout(code, width: width).height))
            }
            let isFigure = textStorage.map { Self.isAloneOnLine(at: charIndex, in: $0) } ?? false
            let attributes = isFigure ? textStorage.flatMap { Self.resourceAttributes(above: charIndex, in: $0) } : nil
            let textWidth = max(lineFrag.width - 2 * textContainer.lineFragmentPadding - 1, 16)
            if isPlaceholder {
                contentSize = placeholderSize(fittingWidth: max(lineFrag.width - 2, 16))
            } else if isFigure {
                contentSize = figureSize(textWidth: textWidth, attributes: attributes)
            } else {
                contentSize = naturalSize
            }
            // A figure's caption: its text, or the caption attribute.
            let caption = isFigure ? (attributes?.caption ?? captionText) : ""
            figureCaption = caption.isEmpty ? nil : caption
            blockWidth = contentSize.width
            captionHeight = 0
            if let figureCaption {
                blockWidth = min(max(contentSize.width, 240), textWidth)
                captionHeight = ceil((figureCaption as NSString).boundingRect(
                    with: NSSize(width: blockWidth, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin], attributes: Self.figureCaptionAttributes).height) + 4
            }
            let centres = (textContainer.layoutManager as? EditorLayoutManager)?.centersImages == true
            figureAlignment = attributes?.alignment ?? (centres ? .center : .left)
            let height = contentSize.height + captionHeight
            // A centred or right-aligned figure's cell takes the rest of the
            // line, and the figure is drawn in it.
            guard isFigure, figureAlignment != .left, textContainer.layoutManager is EditorLayoutManager else {
                return NSRect(origin: .zero, size: NSSize(width: blockWidth, height: height))
            }
            return NSRect(origin: .zero, size: NSSize(width: max(blockWidth, rest), height: height))
        }
    }

    /// Whether the image at `index` is the only thing shown on its line, so
    /// that it is a figure: everything else there is white space or hidden
    /// (comments and HTML tags), and it isn't in a table cell, whose
    /// alignment is its own.
    static func isAloneOnLine(at index: Int, in text: NSAttributedString) -> Bool {
        guard index < text.length, text.blockStyle(at: index) != .table else { return false }
        let string = text.string as NSString
        let line = string.lineRange(for: NSRange(location: index, length: 0))
        for other in line.location..<NSMaxRange(line) where other != index {
            let character = string.character(at: other)
            if let scalar = Unicode.Scalar(character), CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            let attributes = text.attributes(at: other, effectiveRange: nil)
            if attributes[.markdownComment] != nil || attributes[.markdownHTML] != nil { continue }
            return false
        }
        return true
    }

    // An image sits on the baseline. The placeholder is centred on the
    // line's text instead.
    override func cellBaselineOffset() -> NSPoint {
        MainActor.assumeIsolated { NSPoint(x: 0, y: isPlaceholder && code == nil ? -9 : 0) }
    }

    /// Called with the image on the web once it comes (or nil if it
    /// can't): draws it.
    @MainActor
    func loaded(_ image: NSImage?) {
        picture = image
        isLoading = false
        guard let layoutManager, let textStorage = layoutManager.textStorage else { return }
        textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textStorage.length)) { value, range, stop in
            guard (value as? NSTextAttachment)?.attachmentCell === self else { return }
            layoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
            layoutManager.invalidateDisplay(forCharacterRange: range)
            stop.pointee = true
        }
    }

    // MARK: - The attribute list above

    /// The attribute list on the hidden line above the line at `index`.
    static func attributeList(above index: Int, in text: NSAttributedString) -> AttributeList? {
        let string = text.string as NSString
        let line = string.lineRange(for: NSRange(location: index, length: 0))
        guard line.location > 0 else { return nil }
        let above = string.lineRange(for: NSRange(location: line.location - 1, length: 0))
        guard above.length > 0, let markdown = text.attribute(.markdownComment, at: above.location, effectiveRange: nil) as? String
        else { return nil }
        return AttributeList(line: markdown)
    }

    static func caption(above index: Int, in text: NSAttributedString) -> String? {
        attributeList(above: index, in: text)?["caption"]
    }

    static func resourceAttributes(above index: Int, in text: NSAttributedString) -> ResourceAttributes? {
        attributeList(above: index, in: text).map(ResourceAttributes.init)
    }

    /// A video's poster: the `poster` attribute's image.
    private var poster: NSImage? {
        guard kind == .video, let layoutManager, let textStorage = layoutManager.textStorage else { return nil }
        var index: Int?
        textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textStorage.length)) { value, range, stop in
            if (value as? NSTextAttachment)?.attachmentCell === self {
                index = range.location
                stop.pointee = true
            }
        }
        guard let index, let path = Self.resourceAttributes(above: index, in: textStorage)?.poster else { return nil }
        return MarkdownImage(alt: "", path: path).fileURL(in: folders).flatMap(NSImage.init(contentsOf:))
    }

    // MARK: - Included text

    /// The caption of the included file, from the attribute list on the
    /// hidden line above it, as last laid out.
    private var caption: String?
    private static let codePadding: CGFloat = 8
    private static let captionAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 11, weight: .medium),
        .foregroundColor: NSColor.secondaryLabelColor,
    ]

    private static func codeText(_ code: String) -> NSAttributedString {
        NSAttributedString(string: code, attributes: [.font: BlockStyle.code.font(for: []), .foregroundColor: NSColor.textColor])
    }

    /// Where the caption and code go in a cell `width` wide, from its top,
    /// and the cell's height.
    private func codeLayout(_ code: String, width: CGFloat) -> (caption: NSRect?, box: NSRect, text: NSRect, height: CGFloat) {
        var y: CGFloat = 4
        var captionRect: NSRect?
        if let caption, !caption.isEmpty {
            let height = ceil((caption as NSString).size(withAttributes: Self.captionAttributes).height)
            captionRect = NSRect(x: 0, y: y, width: width, height: height)
            y += height + 4
        }
        let textWidth = width - 2 * Self.codePadding
        let textHeight = ceil(Self.codeText(code).boundingRect(with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
                                                               options: [.usesLineFragmentOrigin]).height)
        let box = NSRect(x: 0, y: y, width: width, height: textHeight + 2 * Self.codePadding)
        let text = box.insetBy(dx: Self.codePadding, dy: Self.codePadding)
        return (captionRect, box, text, box.maxY + 4)
    }

    private func drawCode(_ code: String, in cellFrame: NSRect) {
        let layout = codeLayout(code, width: cellFrame.width)
        let offset = { (rect: NSRect) in rect.offsetBy(dx: cellFrame.minX, dy: cellFrame.minY) }
        if let caption, let rect = layout.caption {
            (caption as NSString).draw(with: offset(rect), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                       attributes: Self.captionAttributes)
        }
        InlineStyle.codeBackground.setFill()
        NSBezierPath(roundedRect: offset(layout.box), xRadius: 4, yRadius: 4).fill()
        Self.codeText(code).draw(with: offset(layout.text), options: [.usesLineFragmentOrigin])
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        if let code {
            drawCode(code, in: cellFrame)
            return
        }
        // The figure, the resource above its caption, is placed in the cell
        // as it is aligned.
        let block = blockWidth > 0 ? min(blockWidth, cellFrame.width) : cellFrame.width
        let blockX: CGFloat
        switch figureAlignment {
        case .left: blockX = cellFrame.minX
        case .center: blockX = cellFrame.minX + floor((cellFrame.width - block) / 2)
        case .right: blockX = cellFrame.maxX - block
        }
        let size = contentSize == .zero ? cellFrame.size : contentSize
        let content = NSRect(x: blockX + floor((block - size.width) / 2), y: cellFrame.minY,
                             width: min(size.width, cellFrame.width), height: min(size.height, cellFrame.height))
        if let figureCaption, captionHeight > 0 {
            (figureCaption as NSString).draw(
                with: NSRect(x: blockX, y: content.maxY + 4, width: block, height: captionHeight - 4),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: Self.figureCaptionAttributes)
        }
        switch kind {
        case .video: return drawVideo(in: content)
        case .audio: return drawAudio(in: content)
        case .image: break
        }
        if let picture {
            picture.draw(in: content, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return
        }
        drawPlaceholder(placeholderText, in: content)
    }

    private func drawPlaceholder(_ text: String, in rect: NSRect) {
        let box = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        NSColor.quaternaryLabelColor.setFill()
        box.fill()
        NSColor.separatorColor.setStroke()
        box.stroke()
        let textRect = rect.insetBy(dx: 10, dy: 0)
        let textHeight = (text as NSString).size(withAttributes: Self.placeholderAttributes).height
        (text as NSString).draw(
            with: NSRect(x: textRect.minX, y: textRect.midY - textHeight / 2, width: textRect.width, height: textHeight),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: Self.placeholderAttributes)
    }

    private var fileName: String {
        let name = (path.split(separator: "?").first.map(String.init) ?? path) as NSString
        return isFound ? name.lastPathComponent : "Not found: \(path)"
    }

    private static let mediaNameAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 11, weight: .medium),
        .foregroundColor: NSColor.white,
    ]

    /// A video: its poster, or a dark frame, with a play button and its
    /// file's name.
    private func drawVideo(in rect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let frame = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        frame.addClip()
        NSColor(white: 0.12, alpha: 1).setFill()
        rect.fill()
        poster?.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let radius = min(28, rect.height / 4)
        let circle = NSRect(x: rect.midX - radius, y: rect.midY - radius, width: 2 * radius, height: 2 * radius)
        NSColor(white: 0, alpha: 0.55).setFill()
        NSBezierPath(ovalIn: circle).fill()
        let play = NSBezierPath()
        play.move(to: NSPoint(x: circle.midX - radius * 0.3, y: circle.midY - radius * 0.45))
        play.line(to: NSPoint(x: circle.midX + radius * 0.5, y: circle.midY))
        play.line(to: NSPoint(x: circle.midX - radius * 0.3, y: circle.midY + radius * 0.45))
        play.close()
        NSColor.white.setFill()
        play.fill()
        (fileName as NSString).draw(
            with: NSRect(x: rect.minX + 8, y: rect.maxY - 20, width: rect.width - 16, height: 16),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: Self.mediaNameAttributes)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Audio: a bar with a speaker and its file's name.
    private func drawAudio(in rect: NSRect) {
        let bar = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: rect.height / 2, yRadius: rect.height / 2)
        NSColor.quaternaryLabelColor.setFill()
        bar.fill()
        NSColor.separatorColor.setStroke()
        bar.stroke()
        let text = "\u{1F50A}  " + fileName
        let textHeight = (text as NSString).size(withAttributes: Self.placeholderAttributes).height
        (text as NSString).draw(
            with: NSRect(x: rect.minX + 14, y: rect.midY - textHeight / 2, width: rect.width - 28, height: textHeight),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: Self.placeholderAttributes)
    }
}
