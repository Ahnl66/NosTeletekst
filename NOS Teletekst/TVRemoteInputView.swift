//
//  TVRemoteInputView.swift
//  NOS Teletekst
//
//  UIViewRepresentable overlay for Siri Remote swipes and button presses.
//

import SwiftUI
import UIKit

struct TVRemoteInputView: UIViewRepresentable {
    let onSwipe: (TeletekstDirection) -> Void
    let onDirectionPress: (TeletekstDirection) -> Void
    let onSelect: () -> Void
    let onLongSelect: () -> Void
    let onPlayPause: () -> Void

    func makeUIView(context: Context) -> TVRemoteCaptureUIView {
        let view = TVRemoteCaptureUIView(
            onSwipe: onSwipe, onDirectionPress: onDirectionPress,
            onSelect: onSelect, onLongSelect: onLongSelect, onPlayPause: onPlayPause
        )
        return view
    }

    func updateUIView(_ uiView: TVRemoteCaptureUIView, context: Context) {
        DispatchQueue.main.async { uiView.becomeFirstResponder() }
    }
}

final class TVRemoteCaptureUIView: UIView {
    let onSwipe: (TeletekstDirection) -> Void
    let onDirectionPress: (TeletekstDirection) -> Void
    let onSelect: () -> Void
    let onLongSelect: () -> Void
    let onPlayPause: () -> Void

    private var selectHoldTask: Task<Void, Never>?
    private var didHoldSelect = false

    init(
        onSwipe: @escaping (TeletekstDirection) -> Void,
        onDirectionPress: @escaping (TeletekstDirection) -> Void,
        onSelect: @escaping () -> Void, onLongSelect: @escaping () -> Void,
        onPlayPause: @escaping () -> Void
    ) {
        self.onSwipe = onSwipe
        self.onDirectionPress = onDirectionPress
        self.onSelect = onSelect; self.onPlayPause = onPlayPause
        self.onLongSelect = onLongSelect
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = true
        for direction: UISwipeGestureRecognizer.Direction in [.up, .down, .left, .right] {
            let recognizer = UISwipeGestureRecognizer(target: self, action: #selector(didSwipe(_:)))
            recognizer.direction = direction
            recognizer.allowedPressTypes = []
            addGestureRecognizer(recognizer)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var canBecomeFirstResponder: Bool { true }
    override var canBecomeFocused: Bool { true }

    @objc private func didSwipe(_ recognizer: UISwipeGestureRecognizer) {
        switch recognizer.direction {
        case .up: onSwipe(.up)
        case .down: onSwipe(.down)
        case .left: onSwipe(.left)
        case .right: onSwipe(.right)
        default: break
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            becomeFirstResponder()
        } else {
            resetSelectPress()
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            switch press.type {
            case .upArrow:    onDirectionPress(.up);    handled = true
            case .downArrow:  onDirectionPress(.down);  handled = true
            case .leftArrow:  onDirectionPress(.left);  handled = true
            case .rightArrow: onDirectionPress(.right); handled = true
            case .select:     startSelectPress(); handled = true
            case .playPause:  onPlayPause(); handled = true
            default: break
            }
        }
        if !handled { super.pressesBegan(presses, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let otherPresses = presses.filter { $0.type != .select }
        if otherPresses.count != presses.count {
            let shouldSelect = selectHoldTask != nil && !didHoldSelect
            resetSelectPress()
            if shouldSelect { onSelect() }
        }
        if !otherPresses.isEmpty { super.pressesEnded(otherPresses, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let otherPresses = presses.filter { $0.type != .select }
        if otherPresses.count != presses.count { resetSelectPress() }
        if !otherPresses.isEmpty { super.pressesCancelled(otherPresses, with: event) }
    }

    private func startSelectPress() {
        guard selectHoldTask == nil else { return }
        selectHoldTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(500))
                try Task.checkCancellation()
            } catch {
                return
            }
            guard let self else { return }
            self.didHoldSelect = true
            self.onLongSelect()
        }
    }

    private func resetSelectPress() {
        selectHoldTask?.cancel()
        selectHoldTask = nil
        didHoldSelect = false
    }
}
