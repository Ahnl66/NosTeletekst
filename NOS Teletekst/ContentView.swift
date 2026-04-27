//
//  ContentView.swift
//  NOS Teletekst
//

import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = TeletekstViewModel()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // ── Teletext grid (4:3 centred in 16:9) ────────────────────
            GeometryReader { geo in
                let w = min(geo.size.width, geo.size.height * 4.0 / 3.0)
                let h = w * 3.0 / 4.0
                TeletekstGridView(grid: viewModel.parser.grid)
                    .frame(width: w, height: h)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            .ignoresSafeArea()

            // ── Invisible remote-capture overlay ────────────────────────
            TVRemoteInputView(
                onUp:        { viewModel.navigateUp()    },
                onDown:      { viewModel.navigateDown()  },
                onLeft:      { viewModel.navigateLeft()  },
                onRight:     { viewModel.navigateRight() },
                onSelect:    { viewModel.selectItem()    },
                onPlayPause: { viewModel.showNumberPad = true }
            )
            .ignoresSafeArea()

            // ── Full-screen status / error overlay ──────────────────────
            statusOverlay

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
        .animation(.easeInOut(duration: 0.25), value: viewModel.showNumberPad)
        .animation(.easeInOut(duration: 0.4), value: viewModel.connectionState)
    }

    // MARK: - Status overlay

    @ViewBuilder
    private var statusOverlay: some View {
        switch viewModel.connectionState {

        case .connecting:
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 40) {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(3)
                        .tint(.yellow)
                    Text("Verbinden met teletekst.nl…")
                        .font(.title)
                        .foregroundColor(.white)
                }
            }
            .transition(.opacity)

        case .disconnected:
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 32) {
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                        .font(.system(size: 80))
                        .foregroundColor(.red)
                    Text("Geen verbinding")
                        .font(.title)
                        .foregroundColor(.white)
                    if let err = viewModel.errorMessage {
                        Text(err)
                            .font(.body)
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 80)
                    }
                    Text("Opnieuw proberen over 5 seconden…")
                        .font(.callout)
                        .foregroundColor(.yellow)
                }
            }
            .transition(.opacity)

        case .connected:
            // Show a small debug badge in corner when no data yet
            if viewModel.rawBytesReceived == 0 {
                VStack {
                    HStack {
                        Spacer()
                        Text("Wachten op data…")
                            .font(.caption2)
                            .foregroundColor(.yellow)
                            .padding(8)
                            .background(Color.black.opacity(0.6))
                            .cornerRadius(6)
                            .padding(20)
                    }
                    Spacer()
                }
                .transition(.opacity)
            }
        }
    }
}

#Preview {
    ContentView()
}
