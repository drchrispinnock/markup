import Testing
@testable import MarkupCore

@Suite struct AttributeListTests {
    @Test func readsKeysAndValues() {
        let list = AttributeList(line: #"{caption: "/etc/default/octez-node", format: ini}"#)
        #expect(list?.attributes == ["caption": "/etc/default/octez-node", "format": "ini"])
        #expect(AttributeList(line: #" {caption: "a, \"b\"",width:50%} "#)?.attributes == ["caption": #"a, "b""#, "width": "50%"])
    }

    @Test func otherBracesAreNot() {
        for line in ["{#id}", "{begin-hanging-paragraphs}", "{}", "{caption: \"open}", "{a: 1 b: 2", "text {a: 1}"] {
            #expect(AttributeList(line: line) == nil, "\(line)")
        }
    }
}

@Suite struct AttributeListWritingTests {
    @Test func writesItsItemsInOrderQuotingWhereNeeded() {
        var list = AttributeList(line: #"{caption: "a \"b\"", format: ini}"#)!
        #expect(list.line == #"{caption: "a \"b\"", format: ini}"#)
        list["width"] = "100%"
        list["format"] = nil
        #expect(list.line == #"{caption: "a \"b\"", width: "100%"}"#)
    }

    @Test func readsAndSetsTableWidths() {
        var list = AttributeList(line: #"{width: "100%", column-widths: "20% 20% 60%"}"#)!
        #expect(list.tableWidth == 100)
        #expect(list.columnWidths == [20, 20, 60])
        list.tableWidth = 80
        list.columnWidths = [25, 75.5]
        #expect(list.line == #"{width: "80%", column-widths: "25% 75.5%"}"#)
        list.columnWidths = nil
        #expect(list.line == #"{width: "80%"}"#)
        #expect(AttributeList(line: #"{width: "wide", column-widths: "20% x"}"#)?.columnWidths == nil)
    }
}

@Suite struct AttributeListValueTests {
    @Test func valuesAreWrittenBackAsReadUntilChanged() {
        var list = AttributeList(line: #"{caption: "Sizes", width:50%}"#)!
        #expect(list.line == #"{caption: "Sizes", width: 50%}"#)
        list["width"] = "60%"
        #expect(list.line == #"{caption: "Sizes", width: "60%"}"#)
    }
}
