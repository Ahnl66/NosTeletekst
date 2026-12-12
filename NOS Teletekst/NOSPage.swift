import Foundation
import SwiftUI
import libxml2

struct NOSPage: Decodable {
    let content: String

    struct Link {
        let page: Int
        let row: Int
        let column: Int
    }

    struct Rendered {
        let grid: [[TeletekstCell]]
        let links: [Link]
    }

    @MainActor
    static func grid(from data: Data) throws -> [[TeletekstCell]]? {
        try rendered(from: data)?.grid
    }

    @MainActor
    static func rendered(from data: Data) throws -> Rendered? {
        let page = try JSONDecoder().decode(Self.self, from: data)
        // NOS returns HTML fragments, including named HTML entities and bare ampersands.
        let content = page.content.replacing(#/&(?:([A-Za-z][A-Za-z0-9]*);|#[0-9]+;|#x[0-9A-Fa-f]+;)?/#) { match in
            guard let name = match.1 else {
                return match.0 == "&" ? "&amp;" : String(match.0)
            }
            if let entity = htmlEntityLookup(Array(name.utf8) + [0]) {
                return "&#\(entity.pointee.value);"
            }
            if name == "apos" { return "&#39;" }
            return "&amp;\(name);"
        }
        let parser = XMLParser(data: Data("<page>\(content)</page>".utf8))
        let reader = PageReader()
        parser.delegate = reader
        guard parser.parse(), reader.grid.contains(where: { row in
            row.contains { $0.character != " " }
        }) else { return nil }
        return Rendered(grid: reader.grid, links: reader.links)
    }
}

private final class PageReader: NSObject, XMLParserDelegate {
    private static let colors: [String: Color] = [
        "black": .black, "red": Color(red: 1, green: 0, blue: 0),
        "green": Color(red: 0, green: 1, blue: 0), "blue": Color(red: 0, green: 0, blue: 1),
        "yellow": .yellow, "cyan": Color(red: 0, green: 1, blue: 1),
        "magenta": Color(red: 1, green: 0, blue: 1), "white": .white
    ]

    private(set) var grid: [[TeletekstCell]]
    private(set) var links: [NOSPage.Link] = []
    private var activeLink: NOSPage.Link?
    private var styles = [TeletekstCell()]
    private var row = 0
    private var column = 0

    @MainActor
    override init() {
        grid = ANSIParser.emptyGrid()
        super.init()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        if elementName == "a",
           let match = attributeDict["href"]?.wholeMatch(of: #/#([1-8][0-9]{2})(?:[/-][0-9]+)?/#),
           let page = Int(match.1) {
            activeLink = NOSPage.Link(page: page, row: row, column: column)
        }
        var style = styles.last!
        for name in (attributeDict["class"] ?? "").split(whereSeparator: \.isWhitespace) {
            if name.hasPrefix("bg-"), let color = Self.colors[String(name.dropFirst(3))] {
                style.bg = color
            } else if let color = Self.colors[String(name)] {
                style.fg = color
            }
        }
        styles.append(style)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        if elementName == "a", let link = activeLink {
            activeLink = nil
            let digits = link.column..<(link.column + 3)
            if row == link.row, column >= digits.upperBound,
               row < grid.count, digits.upperBound <= grid[row].count,
               String(grid[row][digits].map(\.character)) == String(link.page) {
                links.append(link)
            }
        }
        styles.removeLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        for character in string {
            if character.isNewline {
                row += 1
                column = 0
            } else if row < grid.count, column < grid[row].count {
                var cell = styles.last!
                cell.character = Self.teletextCharacter(character)
                grid[row][column] = cell
                column += 1
            }
        }
    }

    private static func teletextCharacter(_ character: Character) -> Character {
        guard let code = character.unicodeScalars.first?.value,
              (0xF020...0xF03F).contains(code) || (0xF060...0xF07F).contains(code)
        else { return character == "\u{A0}" ? " " : character }

        // NOS encodes the six teletext mosaic bits in private-use characters.
        let mask = (code & 0x1F) | ((code & 0x40) >> 1)
        switch mask {
        case 0: return " "
        case 0b010101: return "▌"
        case 0b101010: return "▐"
        case 0b111111: return "█"
        default:
            var offset = mask - 1
            if mask > 0b010101 { offset -= 1 }
            if mask > 0b101010 { offset -= 1 }
            return Character(Unicode.Scalar(0x1FB00 + offset)!)
        }
    }
}
