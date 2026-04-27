//
//  TeletekstGridView.swift
//  NOS Teletekst
//
//  Renders the 40×24 ANSI teletext grid using SwiftUI Canvas.
//  Displayed full-screen with a 4:3 aspect ratio.
//

import SwiftUI

struct TeletekstGridView: View {
    let grid: [[TeletekstCell]]

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                let cols = ANSIParser.cols
                let rows = ANSIParser.visibleRows   // only render visible rows
                let cellW = size.width  / CGFloat(cols)
                let cellH = size.height / CGFloat(rows)
                let fontSize = cellH * 0.95          // fill more of the cell height

                for row in 0..<min(rows, grid.count) {
                    let rowCells = grid[row]
                    for col in 0..<min(cols, rowCells.count) {
                        let cell = rowCells[col]
                        let x = CGFloat(col) * cellW
                        let y = CGFloat(row) * cellH
                        let rect = CGRect(x: x, y: y, width: cellW + 0.5, height: cellH + 0.5)

                        // Background fill
                        context.fill(Path(rect), with: .color(cell.bg))

                        // Character
                        if cell.character != " " {
                            let weight: Font.Weight = cell.bold ? .bold : .regular
                            let text = Text(String(cell.character))
                                .font(.system(size: fontSize, weight: weight, design: .monospaced))
                                .foregroundColor(cell.fg)
                            let resolved = context.resolve(text)
                            let cx = x + cellW * 0.5
                            let cy = y + cellH * 0.5
                            let glyphW = resolved.measure(in: CGSize(width: cellW * 2, height: cellH)).width
                            if glyphW > 0 {
                                // +1pt overdraw closes the ~1px gap between characters
                                let scaleX = (cellW + 1) / glyphW
                                var copy = context
                                copy.concatenate(
                                    CGAffineTransform(translationX: cx, y: cy)
                                        .scaledBy(x: scaleX, y: 1)
                                        .translatedBy(x: -cx, y: -cy)
                                )
                                copy.draw(resolved, at: CGPoint(x: cx, y: cy), anchor: .center)
                            } else {
                                context.draw(resolved, at: CGPoint(x: cx, y: cy), anchor: .center)
                            }
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color.black)
    }
}

#Preview {
    TeletekstGridView(grid: ANSIParser.emptyGrid())
        .frame(width: 800, height: 600)
}
