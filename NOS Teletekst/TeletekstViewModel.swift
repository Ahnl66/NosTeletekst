//
//  TeletekstViewModel.swift
//  NOS Teletekst
//

import Combine
import Foundation
import SwiftUI

@MainActor
class TeletekstViewModel: ObservableObject {

    @Published var connectionState: ConnectionState = .disconnected
    @Published var errorMessage: String? = nil
    @Published var showNumberPad = false
    @Published var rawBytesReceived: Int = 0   // debug counter

    let parser = ANSIParser()

    private var activeClient: TeletekstSSHClient?
    private var reconnectTask: Task<Void, Never>?
    private var pendingPage: Int?

    enum ConnectionState: Equatable {
        case disconnected, connecting, connected
    }

    // MARK: - Lifecycle

    func start() {
        Task { await connect() }
    }

    func stop() {
        reconnectTask?.cancel()
        reconnectTask = nil
        activeClient?.disconnect()
        activeClient = nil
        connectionState = .disconnected
    }

    // MARK: - Connection

    private func connect() async {
        guard connectionState == .disconnected else { return }
        connectionState = .connecting
        errorMessage = nil

        // Create a fresh client each time so the NIO event loop group is new
        let client = TeletekstSSHClient()
        activeClient = client

        client.onData = { [weak self] data in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.rawBytesReceived += data.count
                self.parser.feed(data)
            }
        }
        client.onDisconnect = { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleDisconnect()
            }
        }

        do {
            try await client.connect()
            connectionState = .connected
            if let page = pendingPage {
                pendingPage = nil
                goToPage(page)
            }
        } catch {
            connectionState = .disconnected
            errorMessage = error.localizedDescription
            activeClient = nil
            scheduleReconnect()
        }
    }

    private func handleDisconnect() {
        guard connectionState == .connected || connectionState == .connecting else { return }
        connectionState = .disconnected
        activeClient = nil
        scheduleReconnect()
    }

    private func scheduleReconnect() {
        reconnectTask?.cancel()
        reconnectTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            await connect()
        }
    }

    // MARK: - Remote input

    func sendKey(_ bytes: [UInt8]) {
        guard connectionState == .connected else { return }
        activeClient?.send(bytes)
    }

    func sendString(_ s: String) {
        guard connectionState == .connected else { return }
        activeClient?.sendString(s)
    }

    func navigateUp()    { sendKey([0x1B, 0x5B, 0x41]) }
    func navigateDown()  { sendKey([0x1B, 0x5B, 0x42]) }
    func navigateRight() { sendKey([0x1B, 0x5B, 0x43]) }
    func navigateLeft()  { sendKey([0x1B, 0x5B, 0x44]) }
    func selectItem()    { sendKey([0x0D]) }

    func goToPage(_ number: Int) {
        guard connectionState == .connected else {
            pendingPage = number
            return
        }
        sendString("\(number)\r")
    }
}
