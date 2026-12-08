import MarkupCore
import Testing

struct MarkuaResourceTests {
    @Test func theKindComesFromTheExtension() {
        #expect(MarkdownImage(alt: "", path: "a.png").resourceKind == .image)
        #expect(MarkdownImage(alt: "", path: "clips/intro.MP4").resourceKind == .video)
        #expect(MarkdownImage(alt: "", path: "https://x.com/a.mov?t=1").resourceKind == .video)
        #expect(MarkdownImage(alt: "", path: "talk.m4a").resourceKind == .audio)
    }

    @Test func webAddresses() {
        #expect(MarkdownImage(alt: "", path: "https://x.com/a.png").webURL?.absoluteString == "https://x.com/a.png")
        #expect(MarkdownImage(alt: "", path: "HTTP://x.com/a.png").webURL != nil)
        #expect(MarkdownImage(alt: "", path: "//x.com/a.png").webURL?.absoluteString == "https://x.com/a.png")
        #expect(MarkdownImage(alt: "", path: "a.png").webURL == nil)
        #expect(MarkdownImage(alt: "", path: "/a.png").webURL == nil)
    }

    @Test func markuaDoesntAllowGoingUpAFolder() {
        #expect(MarkdownImage(alt: "", path: "../images/a.png").markuaPathProblem != nil)
        #expect(MarkdownImage(alt: "", path: "images/../a.png").markuaPathProblem != nil)
        #expect(MarkdownImage(alt: "", path: "resources/a..b.png").markuaPathProblem == nil)
        #expect(MarkdownImage(alt: "", path: "https://x.com/../a.png").markuaPathProblem == nil)
    }

    @Test func attributes() throws {
        let list = try #require(AttributeList(line: "{alt: \"A cat\", width: 50%, height: 200px, float: Right, fullbleed: true}"))
        let attributes = ResourceAttributes(list)
        #expect(attributes.alt == "A cat")
        #expect(attributes.width == .percent(50))
        #expect(attributes.height == .points(200))
        #expect(attributes.alignment == .right)
        #expect(attributes.fullbleed)
        #expect(ResourceAttributes(AttributeList(line: "{align: centre, width: x}")!).alignment == .center)
        #expect(ResourceAttributes(AttributeList(line: "{align: centre, width: x}")!).width == nil)
        #expect(ResourceAttributes.Length("300")?.points(in: 500) == 300)
        #expect(ResourceAttributes.Length("40%")?.points(in: 500) == 200)
    }
}
