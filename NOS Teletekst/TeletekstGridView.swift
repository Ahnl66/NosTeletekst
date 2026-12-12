//
//  TeletekstGridView.swift
//  NOS Teletekst
//

import SwiftUI
import UIKit

struct TeletekstGridView: View {
    let grid: [[TeletekstCell]]
    var highlightedCells: (row: Int, columns: Range<Int>)? = nil

    @Environment(\.displayScale) private var displayScale

    private static let pageAspectRatio: CGFloat = 4.0 / 3.0
    private static let referenceSize: CGFloat = 100
    private static let regularFont = UIFont(name: "Menlo-Regular", size: referenceSize)
    private static let boldFont = UIFont(name: "Menlo-Bold", size: referenceSize)
    private static let fontMetrics = regularFont ?? .monospacedSystemFont(ofSize: referenceSize, weight: .regular)
    private static let characterAdvance = ("M" as NSString).size(withAttributes: [.font: fontMetrics]).width

    var body: some View {
        Canvas { context, size in
            let columns = ANSIParser.cols
            let rows = ANSIParser.visibleRows
            let pageHeight = min(size.height, size.width / Self.pageAspectRatio)
            let pageWidth = pageHeight * Self.pageAspectRatio
            let cellWidth = pageWidth / CGFloat(columns)
            let cellHeight = pageHeight / CGFloat(rows)
            let originX = (size.width - pageWidth) / 2
            let originY = (size.height - pageHeight) / 2
            let columnEdges = (0...columns).map { pixelAligned(originX + CGFloat($0) * cellWidth) }
            let rowEdges = (0...rows).map { pixelAligned(originY + CGFloat($0) * cellHeight) }
            let fontSize = Self.referenceSize * cellHeight / Self.fontMetrics.lineHeight
            let regular = textFont(size: fontSize, bold: false)
            let bold = textFont(size: fontSize, bold: true)
            let cellAspectRatio = Self.pageAspectRatio * CGFloat(rows) / CGFloat(columns)
            let textStretch = cellAspectRatio * Self.fontMetrics.lineHeight / Self.characterAdvance
            var textContext = context
            textContext.scaleBy(x: textStretch, y: 1)

            for row in 0..<min(rows, grid.count) {
                for column in 0..<min(columns, grid[row].count) {
                    var cell = grid[row][column]
                    if let highlightedCells, highlightedCells.row == row,
                       highlightedCells.columns.contains(column) {
                        (cell.fg, cell.bg) = (cell.bg, cell.fg)
                    }
                    let rect = CGRect(
                        x: columnEdges[column], y: rowEdges[row],
                        width: columnEdges[column + 1] - columnEdges[column],
                        height: rowEdges[row + 1] - rowEdges[row]
                    )
                    context.fill(Path(rect), with: .color(cell.bg), style: FillStyle(antialiased: false))

                    if let mosaic = Self.mosaicMask(for: cell.character) {
                        context.fill(mosaicPath(mosaic, in: rect), with: .color(cell.fg),
                                     style: FillStyle(antialiased: false))
                    } else if cell.character != " " {
                        let text = Text(String(cell.character))
                            .font(cell.bold ? bold : regular)
                            .foregroundStyle(cell.fg)
                        textContext.draw(text, at: CGPoint(x: rect.midX / textStretch, y: rect.midY))
                    }
                }
            }
        }
        .background(.black)
    }

    private func textFont(size: CGFloat, bold: Bool) -> Font {
        if let font = bold ? Self.boldFont : Self.regularFont {
            return .custom(font.fontName, fixedSize: size)
        }
        return .system(size: size, weight: bold ? .bold : .regular, design: .monospaced)
    }

    private func pixelAligned(_ coordinate: CGFloat) -> CGFloat {
        (coordinate * displayScale).rounded() / displayScale
    }

    static func mosaicMask(for character: Character) -> Int? {
        guard let scalar = character.unicodeScalars.first?.value else { return nil }
        switch scalar {
        case 0x2588: return 0b111111 // Full block
        case 0x258C: return 0b010101 // Left half
        case 0x2590: return 0b101010 // Right half
        case 0x1FB00...0x1FB3B:
            // Sextants are ordered by bit mask, omitting the existing half and full blocks.
            var mask = Int(scalar - 0x1FB00) + 1
            if mask >= 0b010101 { mask += 1 }
            if mask >= 0b101010 { mask += 1 }
            return mask
        default: return nil
        }
    }

    private func mosaicPath(_ mask: Int, in rect: CGRect) -> Path {
        let x = [rect.minX, pixelAligned(rect.midX), rect.maxX]
        let y = [rect.minY, pixelAligned(rect.minY + rect.height / 3),
                 pixelAligned(rect.maxY - rect.height / 3), rect.maxY]
        var path = Path()
        for index in 0..<6 where mask & (1 << index) != 0 {
            let column = index % 2
            let row = index / 2
            path.addRect(CGRect(x: x[column], y: y[row],
                                width: x[column + 1] - x[column], height: y[row + 1] - y[row]))
        }
        return path
    }
}

#Preview {
    TeletekstGridView(grid: ANSIParser.emptyGrid())
        .frame(width: 800, height: 600)
}
