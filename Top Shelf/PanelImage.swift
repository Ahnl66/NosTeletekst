import UIKit

@MainActor
enum PanelImage {
    static func png(for grid: [[TeletekstCell]], size: CGSize, scale: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = CGFloat(scale)
        format.opaque = true
        format.preferredRange = .standard

        // Draw into a bitmap so the extension can render without a SwiftUI window.
        return UIGraphicsImageRenderer(size: size, format: format).pngData { drawing in
            let context = drawing.cgContext
            context.setFillColor(UIColor.black.cgColor)
            context.fill(CGRect(origin: .zero, size: size))

            let height = min(size.height - 24, size.width * 3 / 4)
            let width = min(size.width, height * 4 / 3 * 1.5)
            let origin = CGPoint(x: (size.width - width) / 2, y: (size.height - height) / 2)
            let cellWidth = width / CGFloat(ANSIParser.cols)
            let cellHeight = height / CGFloat(ANSIParser.visibleRows)
            let x = (0...ANSIParser.cols).map { (origin.x + CGFloat($0) * cellWidth).rounded() }
            let y = (0...ANSIParser.visibleRows).map { (origin.y + CGFloat($0) * cellHeight).rounded() }

            let reference = font(size: 100, bold: false)
            let pointSize = 100 * cellHeight / reference.lineHeight
            let regular = font(size: pointSize, bold: false)
            let bold = font(size: pointSize, bold: true)
            let advance = ("M" as NSString).size(withAttributes: [.font: regular]).width
            let stretch = cellWidth / advance

            for (row, cells) in grid.prefix(ANSIParser.visibleRows).enumerated() {
                for (column, cell) in cells.prefix(ANSIParser.cols).enumerated() {
                    let rect = CGRect(x: x[column], y: y[row],
                                      width: x[column + 1] - x[column], height: y[row + 1] - y[row])
                    drawCell(cell, in: rect, context: context, font: cell.bold ? bold : regular,
                             stretch: stretch)
                }
            }
        }
    }

    private static func font(size: CGFloat, bold: Bool) -> UIFont {
        UIFont(name: bold ? "Menlo-Bold" : "Menlo-Regular", size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    private static func drawCell(_ cell: TeletekstCell, in rect: CGRect, context: CGContext,
                                 font: UIFont, stretch: CGFloat) {
        context.setFillColor(UIColor(cell.bg).cgColor)
        context.fill(rect)

        let foreground = UIColor(cell.fg)
        if let mask = TeletekstGridView.mosaicMask(for: cell.character) {
            context.setFillColor(foreground.cgColor)
            let x = [rect.minX, rect.midX, rect.maxX].map { $0.rounded() }
            let y = (0...3).map { (rect.minY + CGFloat($0) * rect.height / 3).rounded() }
            for index in 0..<6 where mask & (1 << index) != 0 {
                let column = index % 2
                let row = index / 2
                context.fill(CGRect(x: x[column], y: y[row],
                                    width: x[column + 1] - x[column], height: y[row + 1] - y[row]))
            }
        } else if cell.character != " " {
            let text = String(cell.character) as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: foreground]
            let size = text.size(withAttributes: attributes)

            context.saveGState()
            context.translateBy(x: rect.midX, y: rect.midY)
            context.scaleBy(x: stretch, y: 1)
            text.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2), withAttributes: attributes)
            context.restoreGState()
        }
    }
}
