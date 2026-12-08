import Foundation

/// What Markua makes of an image's Markdown, `![text](path)`: a resource,
/// whose text is its caption (not alt text, as in CommonMark), and whose
/// path may be a web address and may be a video or audio file.
extension MarkdownImage {
    /// The kind of file a resource is, by its path's extension.
    public enum ResourceKind: Equatable, Sendable {
        case image, video, audio
    }

    public static let videoExtensions: Set<String> = ["mp4", "m4v", "mov", "webm", "ogv", "avi", "mkv"]
    public static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "ogg", "oga", "flac", "aiff"]

    /// Video or audio by the path's extension (before any query), else an
    /// image.
    public var resourceKind: ResourceKind {
        let path = self.path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? self.path
        let pathExtension = (path as NSString).pathExtension.lowercased()
        if Self.videoExtensions.contains(pathExtension) { return .video }
        if Self.audioExtensions.contains(pathExtension) { return .audio }
        return .image
    }

    /// The web address of a resource on the web: an `http` or `https` one,
    /// or `//` (taken as `https`).
    public var webURL: URL? {
        let lowercased = path.lowercased()
        if lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://") { return URL(string: path) }
        if path.hasPrefix("//") { return URL(string: "https:" + path) }
        return nil
    }

    /// Why Markua wouldn't accept the path, or nil: a local path may not
    /// go up a folder (`../`).
    public var markuaPathProblem: String? {
        guard webURL == nil else { return nil }
        let components = path.split(separator: "/")
        return components.contains("..") ? "Markua doesn’t allow “..” in a resource’s path" : nil
    }
}

/// The attributes Markua gives a figure (an image, video or audio on a line
/// of its own) in an attribute list on the line above it:
/// `{alt: "x", width: 50%, align: right}`.
public struct ResourceAttributes: Equatable, Sendable {
    /// A width or height: a percentage of the text's width, or points
    /// (written `300px` or `300`).
    public enum Length: Equatable, Sendable {
        case percent(Double)
        case points(Double)

        public init?(_ text: String) {
            let text = text.trimmingCharacters(in: .whitespaces).lowercased()
            if text.hasSuffix("%"), let value = Double(text.dropLast()), value > 0 {
                self = .percent(value)
            } else if text.hasSuffix("px"), let value = Double(text.dropLast(2)), value > 0 {
                self = .points(value)
            } else if let value = Double(text), value > 0 {
                self = .points(value)
            } else {
                return nil
            }
        }

        /// The length in points, in a text `width` wide.
        public func points(in width: Double) -> Double {
            switch self {
            case .percent(let percent): return width * percent / 100
            case .points(let points): return points
            }
        }
    }

    public enum Alignment: String, Equatable, Sendable {
        case left, center, right
    }

    public var alt: String?
    public var title: String?
    public var caption: String?
    public var width: Length?
    public var height: Length?
    public var alignment: Alignment?
    public var fullbleed = false
    public var poster: String?

    public init() {}

    /// The attributes in `list`: `alt`, `title`, `caption`, `width`,
    /// `height`, `align` (or `float`; `centre` and `middle` too),
    /// `fullbleed: true` and `poster`.
    public init(_ list: AttributeList) {
        let attributes = list.attributes
        alt = attributes["alt"]
        title = attributes["title"]
        caption = attributes["caption"]
        width = attributes["width"].flatMap(Length.init)
        height = attributes["height"].flatMap(Length.init)
        let align = (attributes["align"] ?? attributes["float"])?.lowercased()
        alignment = align.flatMap { ["centre": "center", "middle": "center", "inside": "left", "outside": "right"][$0] ?? $0 }
            .flatMap(Alignment.init(rawValue:))
        fullbleed = attributes["fullbleed"]?.lowercased() == "true"
        poster = attributes["poster"]
    }
}
