import Foundation

/// A small read-only XML tree built with `XMLParser` (FolioReader stays iOS-portable, so no `XMLDocument`).
/// Element and attribute names are local names: namespace prefixes are dropped (`dc:title` → `title`,
/// `epub:type` → `type`), which is all EPUB package files need.
final class XMLTree: Sendable {
    let name: String
    let attributes: [String: String]
    let children: [XMLTree]
    /// All text inside the element, descendants included, in document order.
    let text: String

    init(name: String, attributes: [String: String], children: [XMLTree], text: String) {
        self.name = name
        self.attributes = attributes
        self.children = children
        self.text = text
    }

    /// The document element, or `nil` if `data` isn't well-formed XML.
    static func parse(_ data: Data) -> XMLTree? {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = builder
        guard parser.parse() else { return nil }
        return builder.root
    }

    subscript(attribute: String) -> String? { attributes[attribute] }

    /// The trimmed text, `nil` if empty. Runs of whitespace collapse to one space.
    var trimmedText: String? {
        let words = text.split(whereSeparator: \.isWhitespace)
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    func children(named name: String) -> [XMLTree] { children.filter { $0.name == name } }
    func child(named name: String) -> XMLTree? { children.first { $0.name == name } }

    /// The first element named `name` in document order (depth first), this element included.
    func first(named name: String, where predicate: (XMLTree) -> Bool = { _ in true }) -> XMLTree? {
        if self.name == name, predicate(self) { return self }
        for child in children {
            if let found = child.first(named: name, where: predicate) { return found }
        }
        return nil
    }

    /// All elements named `name` in document order, this element included.
    func all(named name: String) -> [XMLTree] {
        (self.name == name ? [self] : []) + children.flatMap { $0.all(named: name) }
    }

    private final class Builder: NSObject, XMLParserDelegate {
        private final class Open {
            let name: String
            let attributes: [String: String]
            var children: [XMLTree] = []
            var text = ""
            init(name: String, attributes: [String: String]) {
                self.name = name
                self.attributes = attributes
            }
        }

        private var stack: [Open] = []
        var root: XMLTree?

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            var local: [String: String] = [:]
            for (key, value) in attributes {
                let name = key.split(separator: ":").last.map(String.init) ?? key
                if local[name] == nil || !key.contains(":") { local[name] = value }
            }
            stack.append(Open(name: Self.localName(elementName), attributes: local))
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            for open in stack { open.text += string }
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            guard let string = String(data: CDATABlock, encoding: .utf8) else { return }
            for open in stack { open.text += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?) {
            guard let open = stack.popLast() else { return }
            let element = XMLTree(name: open.name, attributes: open.attributes, children: open.children, text: open.text)
            if let parent = stack.last {
                parent.children.append(element)
            } else {
                root = element
            }
        }

        private static func localName(_ name: String) -> String {
            name.split(separator: ":").last.map(String.init) ?? name
        }
    }
}
