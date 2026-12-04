import Foundation
import SwiftUI

struct NOSPage: Decodable {
    let content: String

    @MainActor
    static func grid(from data: Data) throws -> [[TeletekstCell]]? {
        let page = try JSONDecoder().decode(Self.self, from: data)
        // NOS returns a fragment of spans and links with numeric character references.
        let parser = XMLParser(data: Data("<page>\(page.content)</page>".utf8))
        let reader = PageReader()
        parser.delegate = reader
        guard parser.parse(), reader.grid.contains(where: { row in
            row.contains { $0.character != " " }
        }) else { return nil }
        return reader.grid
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
