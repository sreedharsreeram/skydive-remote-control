import Foundation
import NIOCore
import NIOHTTP1
import NIOWebSocket

/// A pairing key is never put in a WebSocket URL. The authenticated HTTP
/// request issues one short-lived upgrade ticket for the current router.
@MainActor
final class Voice {
    private var ticket: (value: String, expiry: ContinuousClock.Instant)?
    private var client: Channel?
    private var output: VoiceOutput?
    private var watchdog: Task<Void, Never>?
    private var deadline = ContinuousClock.now
    private var received = 0
    private var ended = false
    private let demo: Bool
    init(demo: Bool) { self.demo = demo }

    func issue() -> Reply {
        guard client == nil else { return Reply(.conflict, "Another phone is talking.") }
        if !demo {
            do { _ = try VoiceOutput.inputUID() }
            catch { return Reply(.conflict, Self.reason(error)) }
        }
        let value = "ptt." + UUID().uuidString
        ticket = (value, .now + .seconds(12))
        return Reply(.ok, value)
    }

    func redeem(_ value: String) -> Bool {
        guard let ticket, value == ticket.value, .now < ticket.expiry else { return false }
        self.ticket = nil
        return true
    }

    private static func reason(_ error: Error) -> String {
        (error as? VoiceOutput.Failure)?.message ?? "Audio unavailable."
    }

    private func tell(_ channel: Channel, _ message: String, close: Bool = false) {
        let frame = WebSocketFrame(fin: true, opcode: .text, data: channel.allocator.buffer(string: message))
        channel.writeAndFlush(frame).whenComplete { _ in
            if close { channel.close(promise: nil) }
        }
    }

    func begin(_ channel: Channel, enabled: Bool) {
        guard enabled, client == nil, channel.isActive, demo || Skydive.unlocked else {
            return tell(channel, "Mac unavailable or busy.", close: true)
        }
        do {
            if !demo { output = try VoiceOutput() }
        } catch { return tell(channel, Self.reason(error), close: true) }
        client = channel
        received = 0
        ended = false
        deadline = .now + .seconds(8)
        let limit = ContinuousClock.now + .seconds(65)
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self, self.client === channel else { return }
                if ContinuousClock.now >= self.deadline || ContinuousClock.now >= limit ||
                    (!self.demo && (!Skydive.unlocked || (try? VoiceOutput.inputUID()) == nil)) {
                    self.cancel()
                    return
                }
            }
        }
        tell(channel, "ready")
    }

    func receive(_ data: Data, on channel: Channel) {
        guard client === channel, !ended else { return }
        do { try output?.enqueue(data) }
        catch { cancel(Self.reason(error)); return }
        received += 1
        deadline = .now + .seconds(2)
        if received == 1 { tell(channel, "streaming") }
    }

    func finish(_ channel: Channel) {
        guard client === channel, !ended else { return }
        ended = true
        // Drain only the bounded tail that was captured before release.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self, self.client === channel else { return }
            self.cancel("ended \(self.received)")
        }
    }

    func disconnected(_ channel: Channel) {
        if client === channel { cancel() }
    }

    func cancel(_ reason: String = "Voice connection closed.") {
        ticket = nil
        watchdog?.cancel()
        watchdog = nil
        output = nil
        if let client, client.isActive { tell(client, reason, close: true) }
        client = nil
    }
}

private final class VoiceHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = WebSocketFrame
    let router: Router
    init(_ router: Router) { self.router = router }

    func handlerAdded(context: ChannelHandlerContext) {
        let channel = context.channel
        DispatchQueue.main.async { [router] in router.voice.begin(channel, enabled: router.enabled) }
    }
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let frame = unwrapInboundIn(data)
        let channel = context.channel
        guard frame.fin, frame.maskKey != nil else { return channel.close(promise: nil) }
        let bytes = frame.unmaskedData
        switch frame.opcode {
        case .binary where bytes.readableBytes == 640:
            let block = Data(bytes.readableBytesView)
            DispatchQueue.main.async { [router] in router.voice.receive(block, on: channel) }
        case .text where String(buffer: bytes) == "end":
            DispatchQueue.main.async { [router] in router.voice.finish(channel) }
        case .ping:
            channel.writeAndFlush(WebSocketFrame(fin: true, opcode: .pong, data: bytes), promise: nil)
        case .pong: break
        default: channel.close(promise: nil)
        }
    }
    func channelInactive(context: ChannelHandlerContext) {
        let channel = context.channel
        DispatchQueue.main.async { [router] in router.voice.disconnected(channel) }
        context.fireChannelInactive()
    }
    func errorCaught(context: ChannelHandlerContext, error: Error) { context.close(promise: nil) }
}

func voiceUpgrader(router: Router) -> NIOWebSocketServerUpgrader {
    NIOWebSocketServerUpgrader(maxFrameSize: 640, shouldUpgrade: { channel, head in
        guard head.uri == "/voice", head.method == .GET,
              let value = head.headers.first(name: "Sec-WebSocket-Protocol"), value.hasPrefix("ptt.") else {
            return channel.eventLoop.makeSucceededFuture(nil)
        }
        let promise = channel.eventLoop.makePromise(of: HTTPHeaders?.self)
        DispatchQueue.main.async {
            let ok = router.enabled && router.voice.redeem(value)
            promise.succeed(ok ? HTTPHeaders([("Sec-WebSocket-Protocol", value)]) : nil)
        }
        return promise.futureResult
    }, upgradePipelineHandler: { channel, _ in
        channel.pipeline.addHandler(VoiceHandler(router))
    })
}
