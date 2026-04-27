//
//  NumberPadView.swift
//  NOS Teletekst
//
//  Overlay number pad for entering a 3-digit teletext page number.
//  Activated by Play/Pause on the Apple TV remote.
//

import SwiftUI

struct NumberPadView: View {
    @Binding var isShowing: Bool
    let onPageNumber: (Int) -> Void

    @State private var digits: [Int] = []
    private let maxDigits = 3

    var body: some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()

            VStack(spacing: 40) {
                // Page number display
                HStack(spacing: 12) {
                    ForEach(0..<maxDigits, id: \.self) { i in
                        Text(i < digits.count ? "\(digits[i])" : "_")
                            .font(.system(size: 80, weight: .bold, design: .monospaced))
                            .foregroundColor(i < digits.count ? .yellow : .gray)
                            .frame(width: 80)
                    }
                }
                .padding(.bottom, 20)

                // Number grid 1–9 + 0
                VStack(spacing: 20) {
                    ForEach([[1,2,3],[4,5,6],[7,8,9],[0]], id: \.self) { row in
                        HStack(spacing: 20) {
                            ForEach(row, id: \.self) { n in
                                NumberButton(number: n) {
                                    appendDigit(n)
                                }
                            }
                        }
                    }
                }

                HStack(spacing: 40) {
                    Button("Annuleren") {
                        isShowing = false
                        digits = []
                    }
                    .buttonStyle(TeletekstButtonStyle(color: .red))

                    Button("Wis") {
                        if !digits.isEmpty { digits.removeLast() }
                    }
                    .buttonStyle(TeletekstButtonStyle(color: .gray))
                }
            }
            .padding(60)
        }
    }

    private func appendDigit(_ n: Int) {
        guard digits.count < maxDigits else { return }
        digits.append(n)
        if digits.count == maxDigits {
            let page = digits[0] * 100 + digits[1] * 10 + digits[2]
            onPageNumber(page)
            digits = []
            isShowing = false
        }
    }
}

private struct NumberButton: View {
    let number: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("\(number)")
                .font(.system(size: 48, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
                .frame(width: 110, height: 90)
                .background(Color(white: 0.2))
                .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }
}

private struct TeletekstButtonStyle: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(.white)
            .padding(.horizontal, 30)
            .padding(.vertical, 14)
            .background(color.opacity(configuration.isPressed ? 0.5 : 0.8))
            .cornerRadius(10)
    }
}
