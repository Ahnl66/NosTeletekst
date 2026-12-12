//
//  TeletekstViewModel.swift
//  NOS Teletekst
//

import Combine
import Foundation
import Network
import SwiftUI

@MainActor
class TeletekstViewModel: ObservableObject {

    @Published private(set) var connectionState: ConnectionState = .connecting
    @Published var showNumberPad = false
    @Published private(set) var grid = ANSIParser.emptyGrid()
    @Published private(set) var selectedReference: TeletekstPageReference?
    @Published private(set) var currentPage: Int?

    private var parser = ANSIParser()
    private var client: TeletekstSSHClient?
    private var connectionTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var connectionMessageTask: Task<Void, Never>?
    private var networkMonitor: NWPathMonitor?
    private var networkAvailable = false
    private var retryIndex = 0
    private var pendingPage: Int?
    private var pageHistory: [HistoryEntry] = []
    private var backDestination: HistoryEntry?
    private var linkNavigation: (destination: Int, origin: HistoryEntry)?
    private var selectionToRestore: HistoryEntry?
    private var lastDisplayedPage: HistoryEntry?
    private var missingPageOrigin: HistoryEntry?
    private var missingPageReturnTask: Task<Void, Never>?
    private var referencePage: String?
    private var webPage: NOSPage.Rendered?
    private var referenceTask: Task<Void, Never>?
    private var pendingSwipes: [TeletekstDirection] = []
    private var pendingSelection = false

    private struct HistoryEntry {
        let page: Int
        var subpage: Int? = nil
        var reference: TeletekstPageReference? = nil

        var command: String {
            subpage.map { "\(page)-\($0)\r" } ?? "\(page)\r"
        }
    }

    private static let retryDelays: [Duration] = [
        .milliseconds(250), .milliseconds(500), .seconds(1), .seconds(2), .seconds(5)
    ]
    private static let referenceSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 1
        return URLSession(configuration: configuration)
    }()

    enum ConnectionState: Equatable {
        case disconnected, connecting, connected
    }

    // MARK: - Lifecycle

    func start() {
        guard networkMonitor == nil else { return }
        let monitor = NWPathMonitor()
        networkMonitor = monitor
        monitor.pathUpdateHandler = { [weak self, weak monitor] path in
            let available = path.status == .satisfied
            Task { @MainActor [weak self, weak monitor] in
                guard let self, let monitor, self.networkMonitor === monitor else { return }
                let becameAvailable = available && !self.networkAvailable
                self.networkAvailable = available
                if becameAvailable { self.retryIfWaiting() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "TeletekstNetworkMonitor"))
        scheduleConnectionMessage()
        connect()
    }

    func stop() {
        networkMonitor?.cancel()
        networkMonitor = nil
        networkAvailable = false
        retryIndex = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        connectionMessageTask?.cancel()
        connectionMessageTask = nil
        closeConnection()
        currentPage = nil
        lastDisplayedPage = nil
        pageHistory.removeAll()
        connectionState = .connecting
    }

    func retryIfWaiting() {
        guard reconnectTask != nil else { return }
        reconnectTask?.cancel()
        reconnectTask = nil
        retryIndex = 0
        connect()
    }

    // MARK: - Connection

    private func connect() {
        guard client == nil, networkMonitor != nil else { return }
        parser = ANSIParser()
        let client = TeletekstSSHClient()
        self.client = client

        client.onData = { [weak self, weak client] data in
            Task { @MainActor [weak self, weak client] in
                guard let self, let client, self.client === client else { return }
                self.parser.feed(data)
                if let header = self.parser.completedHeader,
                   let page = TeletekstPageReference.pageNumber(in: header) {
                    self.recordDisplayedPage(page)
                }
                let grid = self.parser.grid
                if let selected = self.selectedReference,
                   (TeletekstPageReference.pageNumber(in: self.grid) != TeletekstPageReference.pageNumber(in: grid) ||
                    !TeletekstPageReference.references(in: grid, from: self.webPage).contains(selected)) {
                    self.cancelSwipeSelection()
                }
                self.grid = grid
                if self.parser.completedPage {
                    self.handleCompletedPage()
                }
                if self.connectionState != .connected,
                   self.grid.prefix(ANSIParser.visibleRows).contains(where: { row in
                       row.contains { $0.character != " " }
                   }) {
                    self.retryIndex = 0
                    self.connectionMessageTask?.cancel()
                    self.connectionMessageTask = nil
                    self.connectionState = .connected
                }
            }
        }
        client.onDisconnect = { [weak self, weak client] in
            Task { @MainActor [weak self, weak client] in
                guard let self, let client, self.client === client else { return }
                self.scheduleReconnect()
            }
        }

        connectionTask = Task { [weak self] in
            do {
                try await client.connect()
                guard let self, self.client === client else { return }
                self.connectionTask = nil
                if let page = self.pendingPage {
                    self.pendingPage = nil
                    client.sendString("\(page)\r")
                }
            } catch {
                guard let self, self.client === client else { return }
                self.scheduleReconnect()
            }
        }
    }

    private func closeConnection() {
        cancelSwipeSelection()
        backDestination = nil
        linkNavigation = nil
        resetReferenceSource()
        clearMissingPage()
        connectionTask?.cancel()
        connectionTask = nil
        let closedClient = client
        client = nil
        closedClient?.disconnect()
    }

    private func scheduleReconnect() {
        closeConnection()
        if connectionState == .connected {
            connectionState = .connecting
            scheduleConnectionMessage()
        }
        let delay = Self.retryDelays[retryIndex]
        retryIndex = min(retryIndex + 1, Self.retryDelays.count - 1)
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.reconnectTask = nil
            self?.connect()
        }
    }

    private func scheduleConnectionMessage() {
        connectionMessageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, self.connectionState == .connecting else { return }
            self.connectionMessageTask = nil
            self.connectionState = .disconnected
        }
    }

    // MARK: - Remote input

    func sendKey(_ bytes: [UInt8]) {
        guard connectionState == .connected else { return }
        client?.send(bytes)
    }

    func sendString(_ s: String) {
        guard connectionState == .connected else { return }
        client?.sendString(s)
    }

    func pressDirection(_ direction: TeletekstDirection) {
        guard !showNumberPad, missingPageOrigin == nil else { return }
        cancelSwipeSelection()
        backDestination = nil
        linkNavigation = nil
        let key: UInt8
        switch direction {
        case .up: key = 0x41
        case .down: key = 0x42
        case .right: key = 0x43
        case .left: key = 0x44
        }
        sendKey([0x1B, 0x5B, key])
    }

    func swipe(_ direction: TeletekstDirection) {
        guard connectionState == .connected, !showNumberPad, missingPageOrigin == nil else { return }
        if referencePage == nil || referenceTask != nil {
            if !pendingSelection { pendingSwipes.append(direction) }
            return
        }
        selectionToRestore = nil
        let references = TeletekstPageReference.references(in: grid, from: webPage)
        guard let selectedReference else {
            self.selectedReference = references.first
            return
        }
        if let next = selectedReference.neighbor(in: direction, among: references) {
            self.selectedReference = next
        }
    }

    func cancelSwipeSelection() {
        selectionToRestore = nil
        pendingSwipes.removeAll()
        pendingSelection = false
        guard selectedReference != nil else { return }
        selectedReference = nil
    }

    func selectItem() {
        guard missingPageOrigin == nil else { return }
        if !pendingSwipes.isEmpty {
            pendingSelection = true
            return
        }
        if let selectedReference {
            navigateToPage(selectedReference.page, returningTo: selectedReference)
        } else {
            backDestination = nil
            linkNavigation = nil
            sendKey([0x0D])
        }
    }

    var canExitOnBack: Bool {
        connectionState == .connected && currentPage == 100 && missingPageOrigin == nil &&
            selectedReference == nil && !showNumberPad
    }

    func goBack() {
        if showNumberPad {
            showNumberPad = false
            return
        }
        if missingPageOrigin != nil {
            returnFromMissingPage()
            return
        }
        cancelSwipeSelection()
        guard connectionState == .connected, let currentPage, currentPage != 100 else { return }
        linkNavigation = nil
        let destination = pageHistory.last ?? HistoryEntry(page: 100)
        backDestination = destination
        sendString(destination.command)
    }

    private func recordDisplayedPage(_ page: Int) {
        guard page != currentPage else { return }
        resetReferenceSource()
        pendingSwipes.removeAll()
        pendingSelection = false
        if let backDestination, page == backDestination.page {
            // Only remove the history entry once its page is actually displayed.
            if pageHistory.last?.page == page { pageHistory.removeLast() }
            selectionToRestore = backDestination.reference == nil ? nil : backDestination
        } else if let currentPage {
            let origin = linkNavigation.flatMap { $0.destination == page ? $0.origin : nil }
            pageHistory.append(origin ?? HistoryEntry(page: currentPage))
            selectionToRestore = nil
        }
        backDestination = nil
        linkNavigation = nil
        currentPage = page
    }

    func goToPage(_ number: Int) {
        navigateToPage(number, returningTo: nil)
    }

    private func navigateToPage(_ number: Int, returningTo reference: TeletekstPageReference?) {
        clearMissingPage()
        if let reference, let currentPage, currentPage != number {
            let origin = HistoryEntry(page: currentPage, subpage: displayedSubpage, reference: reference)
            linkNavigation = (number, origin)
        } else {
            linkNavigation = nil
        }
        cancelSwipeSelection()
        backDestination = nil
        guard connectionState == .connected, connectionTask == nil else {
            pendingPage = number
            return
        }
        sendString("\(number)\r")
    }

    private var displayedSubpage: Int? {
        guard grid.count > 1 else { return nil }
        let line = String(grid[1].map(\.character))
        return line.firstMatch(of: #/(?:^| )([1-9][0-9]*)/[1-9][0-9]* *$/#).flatMap { Int($0.1) }
    }

    private func handleCompletedPage() {
        if let page = TeletekstPageReference.pageNumber(in: grid) {
            clearMissingPage()
            lastDisplayedPage = HistoryEntry(page: page, subpage: displayedSubpage)
            loadReferencesForDisplayedPage()
        } else if grid.count > 2,
                  String(grid[2].map(\.character)).trimmingCharacters(in: .whitespaces) == "Pagina niet gevonden" {
            scheduleReturnFromMissingPage()
        }
    }

    private func scheduleReturnFromMissingPage() {
        guard missingPageOrigin == nil else { return }
        missingPageOrigin = linkNavigation?.origin ?? lastDisplayedPage ?? HistoryEntry(page: 100)
        linkNavigation = nil
        backDestination = nil
        cancelSwipeSelection()
        resetReferenceSource()
        missingPageReturnTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.returnFromMissingPage()
        }
    }

    private func returnFromMissingPage() {
        guard let origin = missingPageOrigin, missingPageReturnTask != nil else { return }
        missingPageReturnTask?.cancel()
        missingPageReturnTask = nil
        selectionToRestore = origin.reference == nil ? nil : origin
        sendString(origin.command)
    }

    private func clearMissingPage() {
        missingPageReturnTask?.cancel()
        missingPageReturnTask = nil
        missingPageOrigin = nil
    }

    private func restoreSelectionIfReady() {
        guard let entry = selectionToRestore, let reference = entry.reference, entry.page == currentPage,
              entry.subpage == nil || entry.subpage == displayedSubpage else { return }
        selectionToRestore = nil
        let references = TeletekstPageReference.references(in: grid, from: webPage)
        selectedReference = references.first { $0 == reference } ?? references
            .filter { $0.page == reference.page }
            .min {
                (abs($0.row - reference.row), abs($0.column - reference.column)) <
                    (abs($1.row - reference.row), abs($1.column - reference.column))
            }
    }

    private func resetReferenceSource() {
        referenceTask?.cancel()
        referenceTask = nil
        referencePage = nil
        webPage = nil
    }

    private func loadReferencesForDisplayedPage() {
        guard let currentPage else { return }
        let page = displayedSubpage.map { "\(currentPage)-\($0)" } ?? String(currentPage)
        guard page != referencePage else {
            if referenceTask == nil { restoreSelectionIfReady() }
            return
        }
        resetReferenceSource()
        referencePage = page
        let url = URL(string: "https://teletekst-data.nos.nl/json/\(page)")!
        referenceTask = Task { [weak self] in
            let result = try? await Self.referenceSession.data(from: url)
            guard !Task.isCancelled, let self else { return }
            self.referenceTask = nil
            if let (data, response) = result, (response as? HTTPURLResponse)?.statusCode == 200 {
                self.webPage = try? NOSPage.rendered(from: data)
            }
            self.restoreSelectionIfReady()
            let swipes = self.pendingSwipes
            let select = self.pendingSelection
            self.pendingSwipes.removeAll()
            self.pendingSelection = false
            for direction in swipes { self.swipe(direction) }
            if select { self.selectItem() }
        }
    }
}
