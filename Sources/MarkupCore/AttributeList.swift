import Foundation

/// A Leanpub (Markua) attribute list alone on a line, such as
/// `{caption: "/etc/default/octez-node", format: ini}`, which sets
/// attributes of the block below it. Values may be quoted, with `\"` for a
/// quote inside. A heading's ID (`{#x}`) and a line without a `key: value`,
/// such as `{begin-hanging-paragraphs}`, aren't attribute lists.
public struct AttributeList: Equatable, Sendable {
    /// The attributes in the order written.
    public var items: [Item]

    public struct Item: Equatable, Sendable {
        public var key: String
        public var value: String {
            didSet { if value != oldValue { written = nil } }
        }
        /// The value as read, quotes and all, so it is written back so.
        public var written: String?

        public init(key: String, value: String, written: String? = nil) {
            self.key = key
            self.value = value
            self.written = written
        }
    }

    public init(items: [Item]) {
        self.items = items
    }

    public var attributes: [String: String] {
        Dictionary(items.map { ($0.key, $0.value) }, uniquingKeysWith: { _, last in last })
    }

    public init?(line: some StringProtocol) {
        let characters = Array(line.trimmingCharacters(in: .whitespaces))
        guard characters.count >= 2, characters.first == "{", characters.last == "}", characters[1] != "#" else { return nil }
        let inner = characters[1..<characters.count - 1]
        var items: [Item] = []
        var index = inner.startIndex
        func skipSpaces() { while index < inner.endIndex, inner[index] == " " { index += 1 } }
        while true {
            skipSpaces()
            let keyStart = index
            while index < inner.endIndex, inner[index].isLetter || inner[index].isNumber || inner[index] == "_" || inner[index] == "-" {
                index += 1
            }
            guard index > keyStart else { return nil }
            let key = String(inner[keyStart..<index])
            skipSpaces()
            guard index < inner.endIndex, inner[index] == ":" else { return nil }
            index += 1
            skipSpaces()
            var value = ""
            let valueStart = index
            if index < inner.endIndex, inner[index] == "\"" {
                index += 1
                while index < inner.endIndex, inner[index] != "\"" {
                    if inner[index] == "\\", index + 1 < inner.endIndex { index += 1 }
                    value.append(inner[index])
                    index += 1
                }
                guard index < inner.endIndex else { return nil }
                index += 1
                skipSpaces()
            } else {
                while index < inner.endIndex, inner[index] != "," {
                    value.append(inner[index])
                    index += 1
                }
                value = value.trimmingCharacters(in: .whitespaces)
            }
            let written = String(inner[valueStart..<index]).trimmingCharacters(in: .whitespaces)
            items.append(Item(key: key, value: value, written: written))
            guard index < inner.endIndex else { break }
            guard inner[index] == "," else { return nil }
            index += 1
        }
        self.items = items
    }

    /// The value of `key`; setting nil removes it, and a new key goes last.
    public subscript(key: String) -> String? {
        get { items.last { $0.key == key }?.value }
        set {
            if let newValue {
                if let index = items.firstIndex(where: { $0.key == key }) {
                    items[index].value = newValue
                    let later = items.indices.filter { $0 > index && items[$0].key == key }
                    for duplicate in later.reversed() { items.remove(at: duplicate) }
                } else {
                    items.append(Item(key: key, value: newValue))
                }
            } else {
                items.removeAll { $0.key == key }
            }
        }
    }

    /// The line, such as `{width: "100%", format: ini}`. A value is written
    /// as it was read, or if new, quoted unless it is just letters, digits,
    /// `-`, `_` and `.`.
    public var line: String {
        "{" + items.map { item in
            if let written = item.written { return "\(item.key): \(written)" }
            let plain = !item.value.isEmpty && item.value.allSatisfy { $0.isLetter || $0.isNumber || "-_.".contains($0) }
            let value = plain ? item.value
                : "\"" + item.value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
            return "\(item.key): \(value)"
        }.joined(separator: ", ") + "}"
    }
}

extension AttributeList {
    /// A table's `width`, as a percentage of the page, if it is one.
    public var tableWidth: Double? {
        get { self["width"].flatMap(Self.percentage) }
        set { self["width"] = newValue.map(Self.percentText) }
    }

    /// A table's `column-widths`, each a percentage, if they all are.
    public var columnWidths: [Double]? {
        get {
            guard let text = self["column-widths"] else { return nil }
            let widths = text.split(separator: " ").map { Self.percentage(String($0)) }
            guard !widths.isEmpty, widths.allSatisfy({ $0 != nil }) else { return nil }
            return widths.map { $0! }
        }
        set { self["column-widths"] = newValue.map { $0.map(Self.percentText).joined(separator: " ") } }
    }

    private static func percentage(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix("%"), let value = Double(trimmed.dropLast()), value > 0 else { return nil }
        return value
    }

    private static func percentText(_ value: Double) -> String {
        (value == value.rounded() ? String(Int(value)) : String(value)) + "%"
    }
}
