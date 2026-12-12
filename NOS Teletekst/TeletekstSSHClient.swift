

//
//  TeletekstSSHClient.swift
//  NOS Teletekst
//
//  SSH connection to teletekst.nl using swift-nio-ssh.
//  Opens an interactive shell with a 40×24 PTY.
//

import Foundation
import NIOCore
import NIOPosix
import NIOSSH

@MainActor
final class TeletekstSSHClient {
    private let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
    private var connection: Channel?
    private var sessionChannel: Channel?

    var onData: (@Sendable (Data) -> Void)?
    var onDisconnect: (@Sendable () -> Void)?

    // MARK: - Connect

    func connect(host: String = "teletekst.nl", port: Int = 22) async throws {
        try Task.checkCancellation()
        let authDelegate = TeletekstAuthDelegate()
        let hostKeyDelegate = AcceptAllHostKeysDelegate()

        let bootstrap = ClientBootstrap(group: group)
            .channelInitializer { channel in
                let config = SSHClientConfiguration(
                    userAuthDelegate: authDelegate,
                    serverAuthDelegate: hostKeyDelegate
                )
                return channel.eventLoop.makeCompletedFuture {
                    let handler = NIOSSHHandler(
                        role: .client(config),
                        allocator: channel.allocator,
                        inboundChildChannelInitializer: nil
                    )
                    try channel.pipeline.syncOperations.addHandler(handler)
                }
            }

        let channel = try await bootstrap.connect(host: host, port: port).get()
        if Task.isCancelled {
            channel.close(promise: nil)
            throw CancellationError()
        }
        connection = channel

        let onDataCapture = onData
        let onCloseCapture = onDisconnect
        let sessionHandler = TeletekstSessionHandler(
            onData: { data in onDataCapture?(data) },
            onClose: { onCloseCapture?() }
        )

        let session = try await channel.eventLoop.flatSubmit {
            do {
                let handler = try channel.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                let promise = channel.eventLoop.makePromise(of: Channel.self)
                handler.createChannel(promise, channelType: .session) { childChannel, _ in
                    childChannel.pipeline.addHandler(sessionHandler)
                }
                return promise.futureResult
            } catch {
                return channel.eventLoop.makeFailedFuture(error)
            }
        }.get()

        try Task.checkCancellation()
        sessionChannel = session
    }

    // MARK: - Send

    func send(_ bytes: [UInt8]) {
        guard let channel = sessionChannel else { return }
        var buffer = channel.allocator.buffer(capacity: bytes.count)
        buffer.writeBytes(bytes)
        channel.writeAndFlush(buffer, promise: nil)
    }

    func sendString(_ s: String) { send(Array(s.utf8)) }

    // MARK: - Disconnect

    func disconnect() {
        sessionChannel?.close(promise: nil)
        connection?.close(promise: nil)
        group.shutdownGracefully { _ in }
    }
}

// MARK: - Auth delegate

private final class TeletekstAuthDelegate: NIOSSHClientUserAuthenticationDelegate, @unchecked Sendable {
    nonisolated(unsafe) private var attempts = 0

    nonisolated func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods,
        nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        attempts += 1
        if attempts == 1 {
            nextChallengePromise.succeed(
                NIOSSHUserAuthenticationOffer(username: "teletekst", serviceName: "", offer: .none)
            )
        } else if availableMethods.contains(.password) {
            nextChallengePromise.succeed(
                NIOSSHUserAuthenticationOffer(
                    username: "teletekst", serviceName: "",
                    offer: .password(.init(password: ""))
                )
            )
        } else {
            nextChallengePromise.succeed(nil)
        }
    }
}

// MARK: - Accept any host key

private final class AcceptAllHostKeysDelegate: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    nonisolated func validateHostKey(
        hostKey: NIOSSHPublicKey,
        validationCompletePromise: EventLoopPromise<Void>
    ) {
        validationCompletePromise.succeed(())
    }
}

// MARK: - Session channel handler

private final class TeletekstSessionHandler: ChannelDuplexHandler, @unchecked Sendable {
    typealias InboundIn = SSHChannelData
    typealias InboundOut = Never
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = SSHChannelData

    let onData: @Sendable (Data) -> Void
    let onClose: @Sendable () -> Void

    init(onData: @escaping @Sendable (Data) -> Void, onClose: @escaping @Sendable () -> Void) {
        self.onData = onData
        self.onClose = onClose
    }

    nonisolated func channelActive(context: ChannelHandlerContext) {
        let ptyRequest = SSHChannelRequestEvent.PseudoTerminalRequest(
            wantReply: true, term: "vt100",
            terminalCharacterWidth: 40, terminalRowHeight: 26,
            terminalPixelWidth: 0, terminalPixelHeight: 0,
            terminalModes: .init([:])
        )
        context.triggerUserOutboundEvent(ptyRequest, promise: nil)
        context.triggerUserOutboundEvent(SSHChannelRequestEvent.ShellRequest(wantReply: false), promise: nil)
    }

    nonisolated func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let channelData = unwrapInboundIn(data)
        guard case .byteBuffer(var buffer) = channelData.data else { return }
        let bytes = buffer.readBytes(length: buffer.readableBytes) ?? []
        if !bytes.isEmpty { onData(Data(bytes)) }
    }

    nonisolated func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let buffer = unwrapOutboundIn(data)
        context.write(
            wrapOutboundOut(SSHChannelData(type: .channel, data: .byteBuffer(buffer))),
            promise: promise
        )
    }

    nonisolated func channelInactive(context: ChannelHandlerContext) { onClose() }
    nonisolated func errorCaught(context: ChannelHandlerContext, error: Error) { context.close(promise: nil) }
}
