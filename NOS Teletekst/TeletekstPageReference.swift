import Foundation

enum TeletekstDirection {
    case up, down, left, right
}

struct TeletekstPageReference: Equatable {
    let page: Int
    let row: Int
    let column: Int

    var columns: Range<Int> { column..<(column + 3) }

    static func pageNumber(in grid: [[TeletekstCell]]) -> Int? {
        grid.first.flatMap { pageNumber(in: $0) }
    }

    static func pageNumber(in header: [TeletekstCell]) -> Int? {
        let text = String(header.map(\.character))
        return text.firstMatch(of: #/\bNOS +([0-9]{3})\b/#).flatMap { Int($0.1) }
    }

    static func references(in grid: [[TeletekstCell]], from webPage: NOSPage.Rendered? = nil) -> [Self] {
        let isFrontPage = pageNumber(in: grid) == 100
        let visible = grid.prefix(ANSIParser.visibleRows)
        let isIndexPage = visible.dropFirst().prefix(4).contains { row in
            String(row.map(\.character)).contains(#/(?i)\bindex\b/#)
        }
        let isMarketTable = visible.contains { row in
            String(row.map(\.character)).localizedCaseInsensitiveContains("bron:Infront")
        }
        let linksByRow = Dictionary(grouping: webPage?.links ?? [], by: \.row)
        return visible.dropFirst().dropLast().enumerated().flatMap { index, cells in
            let row = index + 1
            if let webPage, row < webPage.grid.count,
               let references = alignedWebReferences(
                   linksByRow[row] ?? [], in: cells, webRow: webPage.grid[row], isMarketTable: isMarketTable
               ) {
                return references
            }
            return references(
                in: cells, row: row, isFrontPage: isFrontPage,
                isIndexPage: isIndexPage, isMarketTable: isMarketTable
            )
        }
    }

    private static func alignedWebReferences(
        _ links: [NOSPage.Link], in cells: [TeletekstCell], webRow: [TeletekstCell], isMarketTable: Bool
    ) -> [Self]? {
        let display = comparableText(cells)
        let source = comparableText(webRow)
        guard display.text == source.text else { return nil }
        let offset = display.leadingSpaces - source.leadingSpaces
        let text = String(cells.map(\.character))
        let numericRow = isMarketTable || containsPrices(text)
        return links.compactMap { link in
            let column = link.column + offset
            let end = column + 3
            guard column >= 0, end <= cells.count, end <= text.count,
                  String(cells[column..<end].map(\.character)) == String(link.page)
            else { return nil }

            let startIndex = text.index(text.startIndex, offsetBy: column)
            let endIndex = text.index(startIndex, offsetBy: 3)
            let prefix = text[..<startIndex]
            let suffix = text[endIndex...]
            if isExplicitReference(prefix) {
                return Self(page: link.page, row: link.row, column: column)
            }
            // NOS also automatically links digits inside quotes and ordinary quantities.
            guard !numericRow,
                  prefix.last?.isNumber != true, prefix.last?.isLetter != true,
                  suffix.first?.isNumber != true, suffix.first?.isLetter != true,
                  !suffix.contains(#/(?i)^ +(?:euro|miljoen|miljard|procent|mensen|personen|kilometer|kilogram)\b/#)
            else { return nil }
            return Self(page: link.page, row: link.row, column: column)
        }
    }

    private static func comparableText(_ row: [TeletekstCell]) -> (text: String, leadingSpaces: Int) {
        let characters = row.map { cell -> Character in
            guard let scalar = cell.character.unicodeScalars.first?.value else { return cell.character }
            if (0x2580...0x259F).contains(scalar) || (0x1FB00...0x1FB3B).contains(scalar) {
                return " "
            }
            return cell.character
        }
        return (
            String(characters).trimmingCharacters(in: .whitespaces)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "nl")),
            characters.prefix(while: \.isWhitespace).count
        )
    }

    private static func containsPrices(_ text: String) -> Bool {
        // A schedule's leading airtime uses a decimal point, just like some prices.
        let airtime = text.firstMatch(of: #/^ *(?:[01][0-9]|2[0-3])[.:][0-5][0-9] {2,}/#)
        let programOrTable = text[(airtime?.range.upperBound ?? text.startIndex)...]
        return programOrTable.contains(#/[0-9]+(?:\.[0-9]{3})*,[0-9]{1,2}(?![0-9])|[0-9]\s*%|[0-9]\.[0-9]/#)
    }

    private static func isExplicitReference(_ prefix: Substring) -> Bool {
        prefix.contains(#/(?i)\b(?:pagina(?:['’]?s)?|pag\.?|blz\.?|zie(?: ook)?|\w*overzicht|vervolg|meer op|informatie .+ op)[ :]*$/#)
    }

    private static func references(
        in cells: [TeletekstCell], row: Int, isFrontPage: Bool, isIndexPage: Bool, isMarketTable: Bool
    ) -> [Self] {
        let text = String(cells.map(\.character))
        let matches = text.matches(of: #/([1-8][0-9]{2})(?:/[1-9][0-9]?(?:\+[1-9][0-9]?)*)?/#).filter { match in
            let before = text[..<match.range.lowerBound].last
            let after = text[match.range.upperBound...].first
            return before?.isLetter != true && before?.isNumber != true &&
                after?.isLetter != true && after?.isNumber != true
        }
        guard !matches.isEmpty else { return [] }

        let hasPrices = containsPrices(text)
        var groups: [[Regex<(Substring, Substring)>.Match]] = []
        for match in matches {
            if let previous = groups.last?.last,
               text[previous.range.upperBound..<match.range.lowerBound]
                   .wholeMatch(of: #/(?:[ ,–-]+| +en +)/#) != nil {
                groups[groups.count - 1].append(match)
            } else {
                groups.append([match])
            }
        }

        return groups.flatMap { group -> [Self] in
            let start = group[0].range.lowerBound
            let end = group[group.count - 1].range.upperBound
            let column = text.distance(from: text.startIndex, to: start)
            let prefix = text[..<start]
            let suffix = text[end...]
            if !isExplicitReference(prefix) {
                guard !hasPrices, !isMarketTable else { return [] }
                let label = prefix.trimmingCharacters(in: .whitespaces)
                let hasLabel = label.contains(where: \.isLetter)
                let previousColumn = prefix.lastIndex(where: { !$0.isWhitespace }).map {
                    text.distance(from: text.startIndex, to: $0)
                }
                let styleChanges = previousColumn.map {
                    cells[$0].fg != cells[column].fg || cells[$0].bg != cells[column].bg
                } ?? false
                let rightAligned = suffix.allSatisfy(\.isWhitespace) && column >= ANSIParser.cols - 6
                let endsField = suffix.allSatisfy(\.isWhitespace) || suffix.hasPrefix("  ") || suffix.hasPrefix("/")
                let isFrontPageColumn = isFrontPage && (rightAligned || (column >= 12 && suffix.hasPrefix("  ")))
                let isSectionDivider = suffix.contains(#/^\/\p{L}/#)
                let hasLinkLayout = hasLabel && endsField && (label.hasSuffix("..") ||
                    prefix.hasSuffix("  ") || styleChanges || isFrontPageColumn || isSectionDivider)
                // Some indexes put the page number before the label in each column.
                let startsIndexColumn = isIndexPage && (label.isEmpty || prefix.hasSuffix("  ")) &&
                    suffix.contains(#/^ +\p{L}/#)
                let isReferenceList = group.count > 1 && label.isEmpty && endsField
                guard hasLinkLayout || startsIndexColumn || isReferenceList else { return [] }
            }
            return group.compactMap { match in
                guard let page = Int(match.1) else { return nil }
                let column = text.distance(from: text.startIndex, to: match.range.lowerBound)
                return Self(page: page, row: row, column: column)
            }
        }
    }

    func neighbor(in direction: TeletekstDirection, among references: [Self]) -> Self? {
        switch direction {
        case .left:
            return references.last { $0.row == row && $0.column < column }
        case .right:
            return references.first { $0.row == row && $0.column > column }
        case .up, .down:
            return references.filter { direction == .up ? $0.row < row : $0.row > row }.min {
                (abs($0.row - row), abs($0.column - column), $0.column) <
                    (abs($1.row - row), abs($1.column - column), $1.column)
            }
        }
    }
}
