//
//  TVRemoteInputView.swift
//  NOS Teletekst
//
//  UIViewRepresentable overlay that captures Apple TV Siri Remote presses
//  and forwards them as key events to the SSH session.
//

import SwiftUI
import UIKit

struct TVRemoteInputView: UIViewRepresentable {
    let onUp: () -> Void
    let onDown: () -> Void
    let onLeft: () -> Void
    let onRight: () -> Void
    let onSelect: () -> Void
    let onPlayPause: () -> Void

    func makeUIView(context: Context) -> TVRemoteCaptureUIView {
        let view = TVRemoteCaptureUIView(
            onUp: onUp, onDown: onDown,
            onLeft: onLeft, onRight: onRight,
            onSelect: onSelect, onPlayPause: onPlayPause
        )
        return view
    }

    func updateUIView(_ uiView: TVRemoteCaptureUIView, context: Context) {
        DispatchQueue.main.async { uiView.becomeFirstResponder() }
    }
}

final class TVRemoteCaptureUIView: UIView {
    let onUp: () -> Void
    let onDown: () -> Void
    let onLeft: () -> Void
    let onRight: () -> Void
    let onSelect: () -> Void
    let onPlayPause: () -> Void

    init(
        onUp: @escaping () -> Void, onDown: @escaping () -> Void,
        onLeft: @escaping () -> Void, onRight: @escaping () -> Void,
        onSelect: @escaping () -> Void, onPlayPause: @escaping () -> Void
    ) {
        self.onUp = onUp; self.onDown = onDown
        self.onLeft = onLeft; self.onRight = onRight
        self.onSelect = onSelect; self.onPlayPause = onPlayPause
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        becomeFirstResponder()
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            switch press.type {
            case .upArrow:    onUp();       handled = true
            case .downArrow:  onDown();     handled = true
            case .leftArrow:  onLeft();     handled = true
            case .rightArrow: onRight();    handled = true
            case .select:     onSelect();   handled = true
            case .playPause:  onPlayPause(); handled = true
            default: break
            }
        }
        if !handled { super.pressesBegan(presses, with: event) }
    }
}
