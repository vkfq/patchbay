import Foundation
import Network
import Observation

/// The browser drop: while it runs, any browser on the same Wi-Fi can open
/// `url`, send files to this device and download the ones it received.
/// No app needed on the other side.
///
/// The address carries a random code, so other devices on the network can't
/// guess their way in. Plain HTTP on the local network, like the wire
/// protocol until M3 adds encryption.
@MainActor
@Observable
public final class WebDropServer {
    public private(set) var isRunning = false
    /// What to type in the browser, e.g. `http://192.168.1.20:8080/k7m2qp`.
    public private(set) var url: String?
    public private(set) var problem: String?

    private let service: LocalPeerService
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var code = WebDropServer.makeCode()

    public static let preferredPort: UInt16 = 8080

    public init(service: LocalPeerService) {
        self.service = service
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        problem = nil
        code = Self.makeCode()
        listen(on: NWEndpoint.Port(rawValue: Self.preferredPort))
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        url = nil
    }

    /// Re-creates the listener after the app comes back from the
    /// background, keeping the same address if the port is still free.
    public func resume() {
        guard isRunning else { return }
        listener?.cancel()
        listener = nil
        listen(on: NWEndpoint.Port(rawValue: Self.preferredPort))
    }

    private func listen(on port: NWEndpoint.Port?) {
        let triedPreferred = port != nil
        do {
            let parameters = NWParameters.tcp
            let listener: NWListener
            if let port {
                listener = try NWListener(using: parameters, on: port)
            } else {
                listener = try NWListener(using: parameters)
            }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                let identity = listener.map { ObjectIdentifier($0) }
                let boundPort = listener?.port?.rawValue
                Task { @MainActor in
                    self?.listenerChanged(state, identity: identity, port: boundPort, triedPreferred: triedPreferred)
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                let channel = WireChannel(connection: connection)
                Task { @MainActor in self?.accept(channel) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            if triedPreferred {
                listen(on: nil)
            } else {
                problem = "Could not start: \(error.localizedDescription)"
                isRunning = false
            }
        }
    }

    private func listenerChanged(_ state: NWListener.State, identity: ObjectIdentifier?, port: UInt16?, triedPreferred: Bool) {
        // Ignore news from a listener that has since been replaced.
        guard let listener, ObjectIdentifier(listener) == identity else { return }
        switch state {
        case .ready:
            guard let port else { return }
            if let address = Self.wifiAddress() {
                let link = "http://\(address):\(port)/\(code)"
                url = link
                problem = nil
                service.log("Browser drop at \(link)")
            } else {
                url = nil
                problem = "Connect to Wi-Fi to receive from a browser."
            }
        case .failed(let error):
            listener.cancel()
            self.listener = nil
            if triedPreferred {
                // Port 8080 taken (or refused): any free port will do.
                listen(on: nil)
            } else {
                problem = "Stopped: \(error.localizedDescription)"
                isRunning = false
                url = nil
            }
        default:
            break
        }
    }

    // MARK: Requests

    private func accept(_ channel: WireChannel) {
        let peer = Self.describe(channel.connection.endpoint)
        let inbox = service.inbox
        let code = code
        Task {
            do {
                try await channel.open()
                let head = try await Self.readHead(from: channel)
                try await route(head, over: channel, peer: peer, inbox: inbox, code: code)
            } catch {
                try? await channel.send(HTTPResponse.message(status: 400, reason: "Bad Request", type: "text/plain", body: Data("\(error.localizedDescription)\n".utf8)))
            }
            channel.close()
        }
    }

    private func route(_ head: HTTPRequestHead, over channel: WireChannel, peer: String, inbox: URL, code: String) async throws {
        let base = "/\(code)"
        guard head.path == base || head.path.hasPrefix(base + "/") else {
            try await channel.send(HTTPResponse.message(status: 404, reason: "Not Found", type: "text/plain", body: Data("Not found. Check the address on the iPhone.\n".utf8)))
            return
        }
        let route = String(head.path.dropFirst(base.count))

        switch (head.method, route) {
        case ("GET", ""), ("GET", "/"):
            let page = WebDropPage.html(deviceName: service.advertisedName, base: base)
            try await channel.send(HTTPResponse.message(status: 200, reason: "OK", type: "text/html; charset=utf-8", body: Data(page.utf8)))

        case ("POST", "/upload"):
            try await receiveUpload(head, over: channel, peer: peer, inbox: inbox)

        case ("GET", "/files"):
            let body = try JSONEncoder().encode(Self.listFiles(in: inbox))
            try await channel.send(HTTPResponse.message(status: 200, reason: "OK", type: "application/json", body: body))

        case ("GET", _) where route.hasPrefix("/files/"):
            let name = FileTransfer.safeName(String(route.dropFirst("/files/".count)))
            try await Self.sendFile(inbox.appendingPathComponent(name), over: channel)

        default:
            try await channel.send(HTTPResponse.message(status: 405, reason: "Method Not Allowed", type: "text/plain", body: Data()))
        }
    }

    private func receiveUpload(_ head: HTTPRequestHead, over channel: WireChannel, peer: String, inbox: URL) async throws {
        guard let size = head.contentLength, size >= 0 else { throw HTTPError.lengthRequired }
        let rawName = head.headers["x-file-name"].flatMap { $0.removingPercentEncoding } ?? "Upload"
        let id = service.beginIncoming(name: FileTransfer.safeName(rawName), from: peer, total: size)
        do {
            let result = try await FileTransfer.receiveBody(size: size, name: rawName, over: channel, into: inbox) { [weak self] bytes, _ in
                Task { @MainActor in self?.service.updateTransfer(id, bytes: bytes) }
            }
            service.finishTransfer(id, result: .success(result))
            let reply = UploadReply(ok: true, name: result.url.lastPathComponent, sha256: result.sha256)
            try await channel.send(HTTPResponse.message(status: 200, reason: "OK", type: "application/json", body: try JSONEncoder().encode(reply)))
        } catch {
            service.finishTransfer(id, result: .failure(error))
            throw error
        }
    }

    // MARK: Helpers

    nonisolated static func readHead(from channel: WireChannel) async throws -> HTTPRequestHead {
        var buffer = Data()
        while true {
            buffer.append(try await channel.receive(atMost: 8192))
            if let parsed = try HTTPRequestHead.parse(buffer) {
                channel.unread(parsed.rest)
                return parsed.head
            }
        }
    }

    nonisolated static func sendFile(_ url: URL, over channel: WireChannel) async throws {
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
              let handle = try? FileHandle(forReadingFrom: url) else {
            try await channel.send(HTTPResponse.message(status: 404, reason: "Not Found", type: "text/plain", body: Data("No such file.\n".utf8)))
            return
        }
        defer { try? handle.close() }
        let encoded = url.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "file"
        try await channel.send(HTTPResponse.head(status: 200, reason: "OK", headers: [
            ("Content-Type", "application/octet-stream"),
            ("Content-Length", "\(size)"),
            ("Content-Disposition", "attachment; filename*=UTF-8''\(encoded)"),
        ]))
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            try await channel.send(chunk)
        }
    }

    nonisolated static func listFiles(in folder: URL) -> [ListedFile] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return nil }
            return ListedFile(
                name: url.lastPathComponent,
                size: Int64(values.fileSize ?? 0),
                modified: (values.contentModificationDate ?? .distantPast).timeIntervalSince1970
            )
        }
        .sorted { $0.modified > $1.modified }
    }

    nonisolated static func describe(_ endpoint: NWEndpoint) -> String {
        if case .hostPort(let host, _) = endpoint {
            var text = "\(host)"
            if let percent = text.firstIndex(of: "%") { text = String(text[..<percent]) }
            return "Browser (\(text))"
        }
        return "Browser"
    }

    /// Six characters that can't be confused when typed (no 0/o, 1/l/i).
    nonisolated static func makeCode() -> String {
        let alphabet = Array("abcdefghjkmnpqrstuvwxyz23456789")
        return String((0..<6).map { _ in alphabet.randomElement()! })
    }

    /// This device's IPv4 address on Wi-Fi (`en0`).
    nonisolated static func wifiAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = entry.pointee
            guard let address = interface.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET),
                  String(cString: interface.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let status = getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            if status == 0 {
                return host.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            }
        }
        return nil
    }
}

struct ListedFile: Codable, Sendable {
    let name: String
    let size: Int64
    let modified: Double
}

struct UploadReply: Codable, Sendable {
    let ok: Bool
    let name: String
    let sha256: String
}
