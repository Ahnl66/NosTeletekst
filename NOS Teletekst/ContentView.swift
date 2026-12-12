//
//  ContentView.swift
//  NOS Teletekst
//

import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var viewModel = TeletekstViewModel()

    private var highlightedCells: (row: Int, columns: Range<Int>)? {
        viewModel.selectedReference.map { (row: $0.row, columns: $0.columns) }
    }

    private var backAction: (() -> Void)? {
        viewModel.canExitOnBack ? nil : { viewModel.goBack() }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TeletekstGridView(
                grid: viewModel.grid,
                highlightedCells: highlightedCells
            )

            // ── Invisible remote-capture overlay ────────────────────────
            if !viewModel.showNumberPad {
                TVRemoteInputView(
                    onSwipe: { viewModel.swipe($0) },
                    onDirectionPress: { viewModel.pressDirection($0) },
                    onSelect: { viewModel.selectItem() },
                    onLongSelect: { viewModel.goToPage(100) },
                    onPlayPause: {
                        viewModel.cancelSwipeSelection()
                        viewModel.showNumberPad = true
                    }
                )
                .ignoresSafeArea()
            }

            if viewModel.connectionState == .disconnected {
                connectionErrorOverlay
            }

            // ── Number pad ──────────────────────────────────────────────
            if viewModel.showNumberPad {
                NumberPadView(isShowing: $viewModel.showNumberPad) { page in
                    viewModel.goToPage(page)
                }
                .transition(.opacity)
                .zIndex(20)
            }
        }
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
        .onExitCommand(perform: backAction)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.retryIfWaiting() }
        }
        .onOpenURL { url in
            guard url.scheme == "nos-teletekst", url.host == "page", url.path == "/101" else { return }
            viewModel.showNumberPad = false
            viewModel.goToPage(101)
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.showNumberPad)
    }

    private var connectionErrorOverlay: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 32) {
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 80))
                    .foregroundColor(.red)
                Text("Geen verbinding met teletekst.nl")
                    .font(.title)
                    .foregroundColor(.white)
                Text("Opnieuw proberen…")
                    .font(.callout)
                    .foregroundColor(.yellow)
            }
        }
    }
}

#Preview {
    ContentView()
}
