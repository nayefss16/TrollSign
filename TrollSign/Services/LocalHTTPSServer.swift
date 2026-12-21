import Foundation
import NIOCore
import NIOPosix
import NIOHTTP1
import NIOSSL

enum LocalHTTPSServerError: LocalizedError {
    case tlsSetupFailed(String)
    case bindFailed(String)

    var errorDescription: String? {
        switch self {
        case .tlsSetupFailed(let detail):
            return "TLS certificate setup failed: \(detail)"
        case .bindFailed(let detail):
            return "Could not start local HTTPS server: \(detail)"
        }
    }
}

struct HostedInstallPayload {
    let manifestData: Data
    let ipaURL: URL
    let iconData: Data?
}

final class LocalHTTPSServer {
    private var group: MultiThreadedEventLoopGroup?
    private var serverChannel: Channel?
    private let payloadLock = NSLock()
    private var currentPayload: HostedInstallPayload?

    private(set) var activePort: Int?

    func start(port: Int, certURL: URL, keyURL: URL, payload: HostedInstallPayload) throws {
        stop()
        updatePayload(payload)

        let sslContext: NIOSSLContext
        do {
            let certChain = try NIOSSLCertificate.fromPEMFile(certURL.path).map {
                NIOSSLCertificateSource.certificate($0)
            }
            let privateKey = try NIOSSLPrivateKey(file: keyURL.path, format: .pem)
            var tlsConfig = TLSConfiguration.makeServerConfiguration(
                certificateChain: certChain,
                privateKey: .privateKey(privateKey)
            )
            tlsConfig.minimumTLSVersion = .tlsv12
            sslContext = try NIOSSLContext(configuration: tlsConfig)
        } catch {
            throw LocalHTTPSServerError.tlsSetupFailed(error.localizedDescription)
        }

        let eventLoopGroup = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        let bootstrap = ServerBootstrap(group: eventLoopGroup)
            .serverChannelOption(ChannelOptions.backlog, value: 256)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { [weak self] channel in
                let sslHandler = NIOSSLServerHandler(context: sslContext)
                return channel.pipeline.addHandler(sslHandler).flatMap {
                    channel.pipeline.configureHTTPServerPipeline(withErrorHandling: true).flatMap {
                        channel.pipeline.addHandler(InstallHTTPHandler(payloadProvider: {
                            self?.readPayload()
                        }))
                    }
                }
            }
            .childChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)

        do {
            let channel = try bootstrap.bind(host: "127.0.0.1", port: port).wait()
            self.group = eventLoopGroup
            self.serverChannel = channel
            self.activePort = port
        } catch {
            try? eventLoopGroup.syncShutdownGracefully()
            throw LocalHTTPSServerError.bindFailed(error.localizedDescription)
        }
    }

    func updatePayload(_ payload: HostedInstallPayload) {
        payloadLock.lock()
        currentPayload = payload
        payloadLock.unlock()
    }

    private func readPayload() -> HostedInstallPayload? {
        payloadLock.lock()
        let copy = currentPayload
        payloadLock.unlock()
        return copy
    }

    func stop() {
        if let channel = serverChannel {
            try? channel.close().wait()
            serverChannel = nil
        }
        if let group = group {
            try? group.syncShutdownGracefully()
            self.group = nil
        }
        activePort = nil
    }

    deinit {
        stop()
    }
}

private final class InstallHTTPHandler: ChannelInboundHandler {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    private let payloadProvider: () -> HostedInstallPayload?
    private let fileIOQueue = DispatchQueue(label: "com.trollsign.https.fileio", qos: .userInitiated)
    private var currentRequestHead: HTTPRequestHead?

    init(payloadProvider: @escaping () -> HostedInstallPayload?) {
        self.payloadProvider = payloadProvider
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)
        switch part {
        case .head(let head):
            currentRequestHead = head
        case .body:
            break
        case .end:
            guard let request = currentRequestHead else { return }
            currentRequestHead = nil
            handleRequest(request, context: context)
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        context.close(promise: nil)
    }

    private func handleRequest(_ request: HTTPRequestHead, context: ChannelHandlerContext) {
        guard let payload = payloadProvider() else {
            sendSimpleResponse(context: context, status: .serviceUnavailable, contentType: "text/plain", body: Data("No active install payload".utf8))
            return
        }

        let path = request.uri.split(separator: "?").first.map(String.init) ?? request.uri
        let isHead = (request.method == .HEAD)

        switch path {
        case "/manifest.plist":
            sendDataResponse(
                context: context,
                status: .ok,
                contentType: "application/xml",
                data: payload.manifestData,
                headOnly: isHead
            )
        case "/icon.png":
            if let iconData = payload.iconData {
                sendDataResponse(
                    context: context,
                    status: .ok,
                    contentType: "image/png",
                    data: iconData,
                    headOnly: isHead
                )
            } else {
                sendSimpleResponse(context: context, status: .notFound, contentType: "text/plain", body: Data("No icon".utf8))
            }
        case "/app.ipa":
            streamFile(
                context: context,
                fileURL: payload.ipaURL,
                contentType: "application/octet-stream",
                rangeHeader: request.headers.first(name: "Range"),
                headOnly: isHead
            )
        default:
            sendSimpleResponse(context: context, status: .notFound, contentType: "text/plain", body: Data("Not Found".utf8))
        }
    }

    private func sendSimpleResponse(context: ChannelHandlerContext, status: HTTPResponseStatus, contentType: String, body: Data) {
        sendDataResponse(context: context, status: status, contentType: contentType, data: body, headOnly: false)
    }

    private func sendDataResponse(
        context: ChannelHandlerContext,
        status: HTTPResponseStatus,
        contentType: String,
        data: Data,
        headOnly: Bool
    ) {
        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: contentType)
        headers.add(name: "Content-Length", value: "\(data.count)")
        headers.add(name: "Cache-Control", value: "no-store")
        headers.add(name: "Connection", value: "close")

        let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
        context.write(wrapOutboundOut(.head(head)), promise: nil)

        if !headOnly && !data.isEmpty {
            var buffer = context.channel.allocator.buffer(capacity: data.count)
            buffer.writeBytes(data)
            context.write(wrapOutboundOut(.body(.byteBuffer(buffer))), promise: nil)
        }

        context.writeAndFlush(wrapOutboundOut(.end(nil))).whenComplete { _ in
            context.close(promise: nil)
        }
    }

    private func streamFile(
        context: ChannelHandlerContext,
        fileURL: URL,
        contentType: String,
        rangeHeader: String?,
        headOnly: Bool
    ) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let totalSize = (attrs[.size] as? NSNumber)?.int64Value,
              totalSize > 0 else {
            sendSimpleResponse(context: context, status: .notFound, contentType: "text/plain", body: Data("IPA not found".utf8))
            return
        }

        var startOffset: Int64 = 0
        var endOffset: Int64 = totalSize - 1
        var status: HTTPResponseStatus = .ok

        if let rangeHeader,
           let parsed = parseByteRange(rangeHeader, totalSize: totalSize) {
            startOffset = parsed.lowerBound
            endOffset = parsed.upperBound
            status = .partialContent
        }

        let length = (endOffset - startOffset) + 1

        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: contentType)
        headers.add(name: "Content-Length", value: "\(length)")
        headers.add(name: "Accept-Ranges", value: "bytes")
        headers.add(name: "Cache-Control", value: "no-store")
        headers.add(name: "Connection", value: "close")
        if status == .partialContent {
            headers.add(name: "Content-Range", value: "bytes \(startOffset)-\(endOffset)/\(totalSize)")
        }

        let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
        context.writeAndFlush(wrapOutboundOut(.head(head)), promise: nil)

        if headOnly {
            context.writeAndFlush(wrapOutboundOut(.end(nil))).whenComplete { _ in
                context.close(promise: nil)
            }
            return
        }

        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            context.close(promise: nil)
            return
        }

        do {
            try handle.seek(toOffset: UInt64(startOffset))
        } catch {
            try? handle.close()
            context.close(promise: nil)
            return
        }

        let channel = context.channel
        let eventLoop = context.eventLoop
        let chunkSize = 256 * 1024

        func sendNextChunk(remaining: Int64) {
            guard remaining > 0 else {
                try? handle.close()
                eventLoop.execute {
                    guard channel.isActive else { return }
                    channel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { _ in
                        channel.close(promise: nil)
                    }
                }
                return
            }

            fileIOQueue.async {
                let toRead = Int(min(Int64(chunkSize), remaining))
                let chunk: Data
                do {
                    chunk = try handle.read(upToCount: toRead) ?? Data()
                } catch {
                    try? handle.close()
                    eventLoop.execute { channel.close(promise: nil) }
                    return
                }

                guard !chunk.isEmpty else {
                    try? handle.close()
                    eventLoop.execute {
                        guard channel.isActive else { return }
                        channel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { _ in
                            channel.close(promise: nil)
                        }
                    }
                    return
                }

                eventLoop.execute {
                    guard channel.isActive else {
                        try? handle.close()
                        return
                    }
                    var buffer = channel.allocator.buffer(capacity: chunk.count)
                    buffer.writeBytes(chunk)
                    channel.writeAndFlush(HTTPServerResponsePart.body(.byteBuffer(buffer))).whenComplete { result in
                        switch result {
                        case .success:
                            sendNextChunk(remaining: remaining - Int64(chunk.count))
                        case .failure:
                            try? handle.close()
                            channel.close(promise: nil)
                        }
                    }
                }
            }
        }

        sendNextChunk(remaining: length)
    }

    private func parseByteRange(_ header: String, totalSize: Int64) -> ClosedRange<Int64>? {
        let trimmed = header.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("bytes=") else { return nil }
        let spec = String(trimmed.dropFirst("bytes=".count))
        guard !spec.contains(",") else { return nil }
        let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
        guard bounds.count == 2 else { return nil }

        let startStr = String(bounds[0])
        let endStr = String(bounds[1])

        if startStr.isEmpty, let suffix = Int64(endStr), suffix > 0 {
            let start = max(0, totalSize - suffix)
            return start...(totalSize - 1)
        }

        guard let start = Int64(startStr), start >= 0, start < totalSize else { return nil }
        if endStr.isEmpty {
            return start...(totalSize - 1)
        }
        guard let end = Int64(endStr), end >= start else { return nil }
        return start...min(end, totalSize - 1)
    }
}
