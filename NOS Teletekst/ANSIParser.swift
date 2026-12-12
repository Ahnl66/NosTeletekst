//
//  ANSIParser.swift
//  NOS Teletekst
//
//  Parses VT100/ANSI escape sequences into a 40×24 character grid.
//

import Combine
import Foundation
import SwiftUI

struct TeletekstCell: Equatable {
    var character: Character = " "
    var fg: Color = .white
    var bg: Color = .black
    var bold: Bool = false
}

@MainActor
class ANSIParser: ObservableObject {
    static let cols = 40
    static let rows = 27        // PTY is 26 rows + 1 scroll buffer
    static let visibleRows = 25 // show rows 0-24; row 25 (Pagina/Help/Sluiten) hidden

    @Published var grid: [[TeletekstCell]] = ANSIParser.emptyGrid()
    private(set) var completedHeader: [TeletekstCell]?
    private(set) var completedPage = false
    private var readingPage = false

    private var internal_grid: [[TeletekstCell]] = ANSIParser.emptyGrid()
    private var cursorRow = 0
    private var cursorCol = 0
    private var currentFg: Color = .white
    private var currentBg: Color = .black
    private var bold = false

    private enum ParseState { case normal, escape, csi }
    private var parseState: ParseState = .normal
    private var csiBuffer = ""

    // UTF-8 multi-byte accumulator
    private var utf8Buf: [UInt8] = []
    private var utf8Remaining = 0

    static func emptyGrid() -> [[TeletekstCell]] {
        Array(repeating: Array(repeating: TeletekstCell(), count: cols), count: rows)
    }

    func feed(_ data: Data) {
        completedHeader = nil
        completedPage = false
        for byte in data {
            let wasInHeader = cursorRow == 0
            processByte(byte)
            if wasInHeader && cursorRow != 0 {
                completedHeader = internal_grid[0]
                completedPage = false
                readingPage = true
            }
            if readingPage && cursorRow >= Self.visibleRows {
                completedPage = true
                readingPage = false
            }
        }
        // Publish once per batch for performance
        grid = internal_grid
    }

    // MARK: - Byte processing

    private func processByte(_ byte: UInt8) {
        // If we're inside an ANSI escape sequence, handle raw bytes directly
        if parseState != .normal {
            processRawByte(byte)
            return
        }

        // UTF-8 multi-byte accumulation
        if utf8Remaining > 0 {
            if byte & 0xC0 == 0x80 {
                // Valid continuation byte
                utf8Buf.append(byte)
                utf8Remaining -= 1
                if utf8Remaining == 0 {
                    flushUtf8()
                }
            } else {
                // Invalid continuation – discard and reprocess as new byte
                utf8Buf = []
                utf8Remaining = 0
                processByte(byte)
            }
            return
        }

        // Determine how many continuation bytes this leading byte expects
        if byte & 0x80 == 0 {
            // ASCII single byte (0x00–0x7F)
            processRawByte(byte)
        } else if byte & 0xE0 == 0xC0 {
            utf8Buf = [byte]; utf8Remaining = 1
        } else if byte & 0xF0 == 0xE0 {
            utf8Buf = [byte]; utf8Remaining = 2
        } else if byte & 0xF8 == 0xF0 {
            utf8Buf = [byte]; utf8Remaining = 3
        } else {
            // Bare high byte (Latin-1 fallback) – treat as UnicodeScalar directly
            if let scalar = Unicode.Scalar(UInt32(byte)) {
                processChar(Character(scalar))
            }
        }
    }

    private func flushUtf8() {
        if let str = String(bytes: utf8Buf, encoding: .utf8), let ch = str.unicodeScalars.first {
            processChar(Character(ch))
        }
        utf8Buf = []
    }

    private func processRawByte(_ byte: UInt8) {
        switch parseState {
        case .normal:
            switch byte {
            case 0x1B: parseState = .escape
            case 0x0D: cursorCol = 0
            case 0x0A: advanceLine()
            case 0x08: if cursorCol > 0 { cursorCol -= 1 }
            case 0x07: break // bell
            case 0x20...0x7E:
                if let scalar = Unicode.Scalar(UInt32(byte)) {
                    processChar(Character(scalar))
                }
            default: break
            }
        case .escape:
            switch byte {
            case 0x5B: // [  → CSI
                parseState = .csi
                csiBuffer = ""
            case 0x63: // c → RIS (full reset)
                resetAll()
                parseState = .normal
            case 0x44: // D → IND (linefeed)
                advanceLine()
                parseState = .normal
            case 0x4D: // M → RI (reverse linefeed)
                if cursorRow > 0 { cursorRow -= 1 }
                parseState = .normal
            default:
                parseState = .normal
            }
        case .csi:
            if (byte >= 0x30 && byte <= 0x3F) || byte == 0x3B {
                csiBuffer.append(Character(UnicodeScalar(byte)))
            } else if byte >= 0x40 && byte <= 0x7E {
                handleCSI(final: byte, params: csiBuffer)
                parseState = .normal
                csiBuffer = ""
            } else {
                parseState = .normal
                csiBuffer = ""
            }
        }
    }

    private func processChar(_ c: Character) {
        putChar(c)
    }

    // MARK: - CSI handler

    private func handleCSI(final: UInt8, params: String) {
        let p = parseCSIParams(params)
        switch final {
        case 0x41: // A – CUU
            cursorRow = max(0, cursorRow - max(1, p[0]))
        case 0x42: // B – CUD
            cursorRow = min(Self.rows - 1, cursorRow + max(1, p[0]))
        case 0x43: // C – CUF
            cursorCol = min(Self.cols - 1, cursorCol + max(1, p[0]))
        case 0x44: // D – CUB
            cursorCol = max(0, cursorCol - max(1, p[0]))
        case 0x47: // G – CHA (cursor horizontal absolute)
            cursorCol = max(0, min(Self.cols - 1, max(1, p[0]) - 1))
        case 0x48, 0x66: // H, f – CUP
            cursorRow = max(0, min(Self.rows - 1, max(1, p[0]) - 1))
            cursorCol = max(0, min(Self.cols - 1, max(1, p.count > 1 ? p[1] : 1) - 1))
        case 0x4A: // J – ED
            let mode = p[0]
            if mode == 0 {
                // Clear from cursor to end
                for c in cursorCol..<Self.cols { internal_grid[cursorRow][c] = blankCell() }
                for r in (cursorRow + 1)..<Self.rows { internal_grid[r] = blankRow() }
            } else if mode == 1 {
                for r in 0..<cursorRow { internal_grid[r] = blankRow() }
                for c in 0...cursorCol { internal_grid[cursorRow][c] = blankCell() }
            } else {
                clearScreen()
            }
        case 0x4B: // K – EL
            let mode = p[0]
            if mode == 0 {
                for c in cursorCol..<Self.cols { internal_grid[cursorRow][c] = blankCell() }
            } else if mode == 1 {
                for c in 0...cursorCol { internal_grid[cursorRow][c] = blankCell() }
            } else {
                internal_grid[cursorRow] = blankRow()
            }
        case 0x4C: // L – IL (insert lines)
            let n = max(1, p[0])
            for _ in 0..<n {
                internal_grid.insert(blankRow(), at: cursorRow)
                if internal_grid.count > Self.rows { internal_grid.removeLast() }
            }
        case 0x4D: // M – DL (delete lines)
            let n = max(1, p[0])
            for _ in 0..<n {
                if cursorRow < internal_grid.count { internal_grid.remove(at: cursorRow) }
                internal_grid.append(blankRow())
            }
        case 0x6D: // m – SGR
            applySGR(p)
        case 0x72: // r – DECSTBM (scroll region — ignore but accept)
            break
        case 0x68, 0x6C: // h, l – mode set/reset (ignore)
            break
        default:
            break
        }
    }

    // MARK: - SGR

    private func applySGR(_ params: [Int]) {
        var i = 0
        while i < params.count {
            let v = params[i]
            switch v {
            case 0:
                currentFg = .white; currentBg = .black; bold = false
            case 1: bold = true
            case 2, 22: bold = false
            case 5, 25: break // blink — ignore
            case 7: swap(&currentFg, &currentBg) // reverse
            case 27: break
            case 30...37: currentFg = ansiColor(v - 30, bright: bold)
            case 38:
                if i + 2 < params.count && params[i + 1] == 5 {
                    currentFg = ansi256(params[i + 2]); i += 2
                } else if i + 4 < params.count && params[i + 1] == 2 {
                    currentFg = Color(red: Double(params[i+2])/255, green: Double(params[i+3])/255, blue: Double(params[i+4])/255)
                    i += 4
                }
            case 39: currentFg = .white
            case 40...47: currentBg = ansiColor(v - 40, bright: false)
            case 48:
                if i + 2 < params.count && params[i + 1] == 5 {
                    currentBg = ansi256(params[i + 2]); i += 2
                } else if i + 4 < params.count && params[i + 1] == 2 {
                    currentBg = Color(red: Double(params[i+2])/255, green: Double(params[i+3])/255, blue: Double(params[i+4])/255)
                    i += 4
                }
            case 49: currentBg = .black
            case 90...97: currentFg = ansiColor(v - 90, bright: true)
            case 100...107: currentBg = ansiColor(v - 100, bright: true)
            default: break
            }
            i += 1
        }
    }

    // MARK: - Colors

    private static let teletekstColors: [(Double, Double, Double)] = [
        (0, 0, 0),           // black
        (1, 0, 0),           // bright red
        (0, 1, 0),           // bright green
        (1, 1, 0),           // bright yellow
        (0, 0, 1),           // bright blue
        (1, 0, 1),           // bright magenta
        (0, 1, 1),           // bright cyan
        (1, 1, 1)            // bright white
    ]

    private func ansiColor(_ index: Int, bright: Bool) -> Color {
        guard index >= 0 && index < 8 else { return .white }
        if index == 0 && bright { return Color(white: 0.4) }
        let c = Self.teletekstColors[index]
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    private func ansi256(_ index: Int) -> Color {
        if index < 8 { return ansiColor(index, bright: false) }
        if index < 16 { return ansiColor(index - 8, bright: true) }
        if index < 232 {
            let n = index - 16
            let b = Double(n % 6) / 5.0
            let g = Double((n / 6) % 6) / 5.0
            let r = Double(n / 36) / 5.0
            return Color(red: r, green: g, blue: b)
        }
        let v = Double(index - 232) / 23.0
        return Color(white: v)
    }

    // MARK: - Helpers

    private func blankCell() -> TeletekstCell {
        TeletekstCell(character: " ", fg: currentFg, bg: currentBg)
    }

    private func blankRow() -> [TeletekstCell] {
        Array(repeating: TeletekstCell(), count: Self.cols)
    }

    private func putChar(_ c: Character) {
        guard cursorRow >= 0 && cursorRow < Self.rows,
              cursorCol >= 0 && cursorCol < Self.cols else { return }
        internal_grid[cursorRow][cursorCol] = TeletekstCell(
            character: c, fg: currentFg, bg: currentBg, bold: bold
        )
        cursorCol += 1
        if cursorCol >= Self.cols { cursorCol = 0; advanceLine() }
    }

    private func advanceLine() {
        cursorRow += 1
        if cursorRow >= Self.rows {
            cursorRow = Self.rows - 1
            internal_grid.removeFirst()
            internal_grid.append(blankRow())
        }
    }

    private func clearScreen() {
        internal_grid = Self.emptyGrid()
        cursorRow = 0; cursorCol = 0
    }

    private func resetAll() {
        clearScreen()
        currentFg = .white; currentBg = .black; bold = false
    }

    private func parseCSIParams(_ s: String, defaultVal: Int = 0) -> [Int] {
        if s.isEmpty { return [defaultVal] }
        return s.split(separator: ";", omittingEmptySubsequences: false)
            .map { Int($0) ?? defaultVal }
    }
}
