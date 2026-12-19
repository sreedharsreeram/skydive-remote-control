import Foundation
import NIOCore
import NIOPosix
import NIOHTTP1

struct Reply {
    let status: HTTPResponseStatus
    let type: String
    let data: Data

    init(_ status: HTTPResponseStatus, _ message: String) {
        self.status = status
        type = "application/json"
        data = try! JSONEncoder().encode(["message": message])
    }
    init(asset: Data, type: String) {
        status = .ok
        self.type = type
        data = asset
    }

    static let assets: [String: String] = [
        "/": "text/html; charset=utf-8", "/app.js": "text/javascript",
        "/style.css": "text/css", "/app.webmanifest": "application/manifest+json",
        "/icon.png": "image/png", "/touch.png": "image/png", "/small.png": "image/png",
        "/player.js": "text/javascript", "/mic.js": "text/javascript", "/pcm.js": "text/javascript", "/sw.js": "text/javascript"
    ]

    static func asset(_ path: String) -> Reply? {
        guard let mime = assets[path] else { return nil }
        let root = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
        guard let file = root.resourceURL?.appendingPathComponent("Web/" + (path == "/" ? "index.html" : String(path.dropFirst()))),
              let data = try? Data(contentsOf: file) else { return Reply(.notFound, "Rebuild the Mac companion.") }
        return Reply(asset: data, type: mime)
    }

    init(jpeg: Data) {
        status = .ok
        type = "image/jpeg"
        data = jpeg
    }
}

struct Command: Decodable { let instruction: String }

@MainActor
final class Router {
    let demo: Bool
    var enabled = true
    var sharing = false {
        didSet { if !sharing { hiddenWindow = nil } }
    }
    var hiddenWindow: PreviewWindow?
    var sending = false
    var capturing = false
    var generation = 0
    var demoRunning = false
    let sky = Skydive()
    let voice: Voice

    init(demo: Bool) {
        self.demo = demo
        voice = Voice(demo: demo)
        sharing = demo
    }

    func route(_ method: HTTPMethod, _ path: String, _ body: Data) async -> Reply {
        guard enabled else { return Reply(.serviceUnavailable, "Remote paused on Mac.") }
        if !demo && !Skydive.unlocked { return Reply(.locked, "Mac session unavailable.") }
        let current = generation
        switch (method, path) {
        case (.GET, "/status"):
            if demo { return Reply(.ok, demoRunning ? "Demo command received." : "Demo ready.") }
            return Reply(.ok, sky.status)
        case (.GET, "/frame"):
            guard sharing else { return Reply(.forbidden, "On your Mac, choose Remote → Share Main Display in the top menu bar.") }
            guard !capturing else { return Reply(.tooManyRequests, "Preview busy.") }
            capturing = true
            defer { capturing = false }
            if demo { return Reply(jpeg: Preview.sample) }
            let selected = hiddenWindow
            guard let jpeg = try? await Preview.frame(hiding: selected), enabled, sharing,
                  current == generation, Skydive.unlocked else {
                return Reply(.serviceUnavailable, "Check Screen Recording permission and Mac display.")
            }
            guard selected == hiddenWindow else { return Reply(.tooManyRequests, "Preview changed.") }
            return Reply(jpeg: jpeg)
        case (.POST, "/voice-ticket"), (.POST, "/voice-standby"):
            return voice.issue(standby: path == "/voice-standby")
        case (.POST, "/stop"):
            voice.reset()
            generation += 1
            if demo { demoRunning = false; return Reply(.ok, "Demo stopped.") }
            return sky.stop()
        case (.POST, "/command"):
            guard let command = try? JSONDecoder().decode(Command.self, from: body),
                  !command.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  command.instruction.utf16.count <= 1000,
                  command.instruction.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
            else { return Reply(.badRequest, "Use one line of up to 1,000 characters.") }
            guard !voice.busy else { return Reply(.conflict, "Finish speaking before sending text.") }
            guard !sending else { return Reply(.conflict, "Another command is being entered.") }
            if demo { demoRunning = true; return Reply(.ok, "Demo command received.") }
            sending = true
            defer { sending = false }
            return await sky.submit(command.instruction) { self.enabled && self.generation == current }
        default: return Reply(.notFound, "Unknown request.")
        }
    }
}

// One small request per connection. No arbitrary key, file or shell operations.
private final class HTTPHandler: ChannelInboundHandler, RemovableChannelHandler, @unchecked Sendable {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart
    let token: String
    let router: Router
    var head: HTTPRequestHead?
    var body = Data()
    var done = false
    var timeout: Scheduled<Void>?
    init(token: String, router: Router) { self.token = token; self.router = router }

    func channelActive(context: ChannelHandlerContext) {
        let channel = context.channel
        timeout = channel.eventLoop.scheduleTask(in: .seconds(12)) { [weak channel] in
            channel?.close(promise: nil)
        }
        context.fireChannelActive()
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        guard !done else { return }
        let channel = context.channel
        switch unwrapInboundIn(data) {
        case .head(let request):
            if request.method == .GET, let asset = Reply.asset(request.uri) {
                done = true
                return send(asset, channel)
            }
            guard request.headers["authorization"] == ["Bearer " + token] else {
                done = true
                return send(Reply(.unauthorized, "Check the pairing key."), channel)
            }
            head = request
        case .body(let bytes):
            guard body.count + bytes.readableBytes <= 8192 else {
                done = true
                return send(Reply(.payloadTooLarge, "Request too large."), channel)
            }
            body.append(contentsOf: bytes.readableBytesView)
        case .end:
            guard let head else { return }
            done = true
            Task { @MainActor [body, router] in
                guard channel.isActive else { return }
                let reply = await router.route(head.method, head.uri, body)
                channel.eventLoop.execute { self.send(reply, channel) }
            }
        }
    }

    private func send(_ reply: Reply, _ channel: Channel) {
        var headers = HTTPHeaders()
        if head?.uri == "/status", reply.status == .ok {
            headers.add(name: "X-Remote-Preview-Title", value: PreviewWindow.liveTitle)
        }
        headers.add(name: "Content-Type", value: reply.type)
        headers.add(name: "Content-Length", value: String(reply.data.count))
        headers.add(name: "Cache-Control", value: "no-store")
        headers.add(name: "X-Content-Type-Options", value: "nosniff")
        headers.add(name: "Referrer-Policy", value: "no-referrer")
        headers.add(name: "Content-Security-Policy", value: "default-src 'self'; img-src 'self' blob:; media-src 'self' blob:; frame-ancestors 'none'; base-uri 'none'; form-action 'none'; object-src 'none'")
        headers.add(name: "Connection", value: "close")
        let response = HTTPResponseHead(version: .http1_1, status: reply.status, headers: headers)
        channel.write(HTTPServerResponsePart.head(response), promise: nil)
        let buffer = channel.allocator.buffer(bytes: reply.data)
        channel.write(HTTPServerResponsePart.body(.byteBuffer(buffer)), promise: nil)
        channel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { _ in channel.close(promise: nil) }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) { context.close(promise: nil) }
}

func listen(token: String, router: Router, port: Int) throws -> Channel {
    try ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
        .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
        .childChannelInitializer { channel in
            let http = HTTPHandler(token: token, router: router)
            return channel.pipeline.configureHTTPServerPipeline(withServerUpgrade: (
                upgraders: [voiceUpgrader(router: router)],
                completionHandler: { context in
                    http.timeout?.cancel()
                    context.pipeline.removeHandler(http, promise: nil)
                }
            )).flatMap {
                channel.pipeline.addHandler(http)
            }
        }.bind(host: "127.0.0.1", port: port).wait()
}
