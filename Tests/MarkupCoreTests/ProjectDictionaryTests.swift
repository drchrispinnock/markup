import MarkupCore
import Testing

struct ProjectDictionaryTests {
    @Test func wordsSkipBlankAndCommentLinesAndRepeats() {
        let text = "# Names\nOctez\n\n  Tezos \nOctez\r\nLeanpub"
        #expect(ProjectDictionary.words(from: text) == ["Octez", "Tezos", "Leanpub"])
        #expect(ProjectDictionary.words(from: "") == [])
    }

    @Test func addingPutsTheWordOnALineOfItsOwn() {
        #expect(ProjectDictionary.adding("Octez", to: nil) == "Octez\n")
        #expect(ProjectDictionary.adding("Octez", to: "Tezos") == "Tezos\nOctez\n")
        #expect(ProjectDictionary.adding("Octez", to: "Tezos\n") == "Tezos\nOctez\n")
        #expect(ProjectDictionary.adding("Tezos", to: "# x\nTezos\n") == nil)
        #expect(ProjectDictionary.adding(" ", to: "Tezos\n") == nil)
    }
}
