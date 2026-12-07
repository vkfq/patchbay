import Foundation
import Network
import Observation

/// A PATCHBAY device seen on the local network.
public struct DiscoveredPeer: Identifiable, Hashable, @unchecked Sendable {
    public let name: String
    public let platform: String?
    public let endpoint: NWEndpoint
    public var id: String { name }
}

/// Whether iOS lets the app use the local network (user permission).
public enum LocalNetworkPermission: Sendable {
    case unknown, granted, denied
}

/// One file going in or out.
public struct TransferRecord: Identifiable, Sendable {
    public enum Direction: Sendable { case incoming, outgoing }
    public enum Status: Sendable, Equatable {
        case active
        case verified(sha256: String)
        case failed(String)
    }

    public let id: String
    public let name: String
    public let peer: String
    public let direction: Direction
    public var bytes: Int64 = 0
    public var total: Int64
    public var status: Status = .active
    public let started: Date
    public var finished: Date?
    /// The file on this device: the saved copy for incoming files, the
    /// source for outgoing ones.
    public var fileURL: URL?

    public var fraction: Double { total > 0 ? Double(bytes) / Double(total) : 0 }

    /// Average speed in bytes per second.
    public var throughput: Double {
        let end = finished ?? Date()
        let seconds = end.timeIntervalSince(started)
        return seconds > 0 ? Double(bytes) / seconds : 0
    }
}

public struct NetworkEvent: Identifiable, Sendable {
    public let id = UUID()
    public let time = Date()
    public let text: String
}

/// Network spike (M1.5): advertises this device over Bonjour, browses for
/// other PATCHBAY devices, accepts incoming files into `inbox` and sends
/// files to peers. Plain TCP; see `WireProtocol`.
@MainActor
@Observable
public final class LocalPeerService {
    public private(set) var peers: [DiscoveredPeer] = []
    public private(set) var permission: LocalNetworkPermission = .unknown
    public private(set) var transfers: [TransferRecord] = []
    public private(set) var events: [NetworkEvent] = []
    public private(set) var isRunning = false
    public private(set) var advertisedName: String

    public let inbox: URL
    private let platform = "ios"

    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var browser: NWBrowser?

    public init(name: String, inbox: URL) {
        self.advertisedName = name
        self.inbox = inbox
    }

    // MARK: Lifecycle

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        startListener()
        startBrowser()
        log("Service started as “\(advertisedName)”")
    }

    public func stop() {
        listener?.cancel()
        browser?.cancel()
        listener = nil
        browser = nil
        peers = []
        isRunning = false
        log("Service stopped")
    }

    /// Re-creates the listener and browser. iOS tears down Bonjour
    /// advertising while the app is suspended and doesn't bring it back, so
    /// call this when the app returns to the foreground.
    public func resume() {
        guard isRunning else { return }
        listener?.cancel()
        browser?.cancel()
        listener = nil
        browser = nil
        peers = []
        startListener()
        startBrowser()
        log("Advertising restarted")
    }

    public func log(_ text: String) {
        events.append(NetworkEvent(text: text))
        if events.count > 200 { events.removeFirst(events.count - 200) }
    }

    // MARK: Advertising and accepting

    private func startListener() {
        do {
            let parameters = NWParameters.tcp
            parameters.includePeerToPeer = true
            let listener = try NWListener(using: parameters)
            listener.service = NWListener.Service(
                name: advertisedName,
                type: WireProtocol.serviceType,
                txtRecord: NWTXTRecord(["platform": platform, "v": "\(WireProtocol.version)"])
            )
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                let text: String? = switch state {
                case .ready: "Listening on port \(listener?.port.map { "\($0.rawValue)" } ?? "?")"
                case .failed(let error): "Listener failed: \(error)"
                case .waiting(let error): "Listener waiting: \(error)"
                default: nil
                }
                guard let text else { return }
                let failed = if case .failed = state { true } else { false }
                Task { @MainActor in
                    guard let self else { return }
                    self.log(text)
                    // A failed listener stays dead; start a fresh one.
                    if failed, self.isRunning, self.listener === listener {
                        try? await Task.sleep(for: .seconds(1))
                        guard self.isRunning, self.listener === listener else { return }
                        self.listener?.cancel()
                        self.startListener()
                        self.log("Listener restarted")
                    }
                }
            }
            listener.serviceRegistrationUpdateHandler = { [weak self] change in
                guard case .add(let endpoint) = change, case .service(let name, _, _, _) = endpoint else { return }
                Task { @MainActor in
                    self?.advertisedName = name
                    self?.log("Advertised as “\(name)”")
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                let channel = WireChannel(connection: connection)
                Task { @MainActor in self?.accept(channel) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            log("Could not listen: \(error.localizedDescription)")
        }
    }

    private func accept(_ channel: WireChannel) {
        let remote = "\(channel.connection.endpoint)"
        log("Incoming connection from \(remote)")
        Task {
            do {
                try await channel.open()
                try await channel.send(.hello(name: advertisedName, platform: platform))
                var peerName = remote
                while true {
                    let header = try await channel.receiveHeader()
                    switch header.kind {
                    case .hello:
                        peerName = header.name ?? remote
                        log("Hello from \(peerName) (\(header.platform ?? "?"))")
                    case .file:
                        try await receive(header, from: peerName, over: channel)
                    case .ack:
                        throw WireError.unexpected(.ack)
                    }
                }
            } catch WireError.closed {
                log("Connection from \(remote) closed")
            } catch {
                log("Connection from \(remote) ended: \(error.localizedDescription)")
            }
            channel.close()
        }
    }

    private func receive(_ header: WireHeader, from peer: String, over channel: WireChannel) async throws {
        let id = header.id ?? UUID().uuidString
        let record = TransferRecord(
            id: id, name: header.name ?? "file", peer: peer,
            direction: .incoming, total: header.size ?? 0, started: Date()
        )
        transfers.insert(record, at: 0)
        log("Receiving \(record.name) (\(Self.format(bytes: record.total))) from \(peer)")
        do {
            let result = try await FileTransfer.receive(header, over: channel, into: inbox) { [weak self] bytes, _ in
                Task { @MainActor in self?.update(id) { $0.bytes = bytes } }
            }
            update(id) {
                $0.status = .verified(sha256: result.sha256)
                $0.finished = Date()
                $0.fileURL = result.url
            }
            log("Saved \(result.url.lastPathComponent) · sha256 \(result.sha256.prefix(12))…")
        } catch {
            update(id) {
                $0.status = .failed(error.localizedDescription)
                $0.finished = Date()
            }
            throw error
        }
    }

    // MARK: Browsing and sending

    private func startBrowser() {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: WireProtocol.serviceType, domain: nil), using: parameters)
        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in self?.browserChanged(state) }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found: [DiscoveredPeer] = results.compactMap { result in
                guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                var platform: String?
                if case .bonjour(let txt) = result.metadata { platform = txt["platform"] }
                return DiscoveredPeer(name: name, platform: platform, endpoint: result.endpoint)
            }
            Task { @MainActor in self?.peersChanged(found) }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    private func browserChanged(_ state: NWBrowser.State) {
        switch state {
        case .ready:
            if permission == .unknown { permission = .granted }
            log("Browsing for \(WireProtocol.serviceType)")
        case .waiting(let error), .failed(let error):
            // kDNSServiceErr_PolicyDenied: the user declined local network access.
            if case .dns(let code) = error, code == -65570 {
                permission = .denied
                log("Local network access denied (Settings › Privacy › Local Network)")
            } else {
                log("Browser: \(error)")
            }
        default:
            break
        }
    }

    private func peersChanged(_ found: [DiscoveredPeer]) {
        let others = found.filter { $0.name != advertisedName }.sorted { $0.name < $1.name }
        let before = Set(peers.map(\.name))
        let after = Set(others.map(\.name))
        for name in after.subtracting(before) { log("Found \(name)") }
        for name in before.subtracting(after) { log("Lost \(name)") }
        if !others.isEmpty { permission = .granted }
        peers = others
    }

    /// Sends the file at `url` to `peer`. Progress shows in `transfers`.
    public func send(_ url: URL, to peer: DiscoveredPeer) {
        let id = UUID().uuidString
        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        var record = TransferRecord(
            id: id, name: url.lastPathComponent, peer: peer.name,
            direction: .outgoing, total: size, started: Date()
        )
        record.fileURL = url
        transfers.insert(record, at: 0)
        log("Sending \(url.lastPathComponent) (\(Self.format(bytes: size))) to \(peer.name)")

        let channel = WireChannel(endpoint: peer.endpoint)
        let name = advertisedName
        let platform = self.platform
        let peerName = peer.name
        Task {
            do {
                try await channel.open { [weak self] step in
                    Task { @MainActor in self?.log("\(peerName): \(step)") }
                }
                try await channel.send(.hello(name: name, platform: platform))
                let sha = try await FileTransfer.send(fileAt: url, id: id, over: channel) { [weak self] bytes, _ in
                    Task { @MainActor in self?.update(id) { $0.bytes = bytes } }
                }
                update(id) {
                    $0.bytes = $0.total
                    $0.status = .verified(sha256: sha)
                    $0.finished = Date()
                }
                log("Delivered \(url.lastPathComponent) · checksum verified by \(peer.name)")
            } catch {
                update(id) {
                    $0.status = .failed(error.localizedDescription)
                    $0.finished = Date()
                }
                log("Send failed: \(error.localizedDescription)")
            }
            channel.close()
        }
    }

    // MARK: Other transports

    /// Adds a transfer that arrives some other way (the browser drop), so it
    /// shows and animates like any other. Returns its id.
    public func beginIncoming(name: String, from peer: String, total: Int64) -> String {
        let id = UUID().uuidString
        transfers.insert(TransferRecord(
            id: id, name: name, peer: peer,
            direction: .incoming, total: total, started: Date()
        ), at: 0)
        log("Receiving \(name) (\(Self.format(bytes: total))) from \(peer)")
        return id
    }

    public func updateTransfer(_ id: String, bytes: Int64) {
        update(id) { $0.bytes = bytes }
    }

    public func finishTransfer(_ id: String, result: Result<(url: URL, sha256: String), Error>) {
        update(id) { record in
            record.finished = Date()
            switch result {
            case .success(let file):
                record.bytes = record.total
                record.status = .verified(sha256: file.sha256)
                record.fileURL = file.url
            case .failure(let error):
                record.status = .failed(error.localizedDescription)
            }
        }
        switch result {
        case .success(let file): log("Saved \(file.url.lastPathComponent) · sha256 \(file.sha256.prefix(12))…")
        case .failure(let error): log("Receive failed: \(error.localizedDescription)")
        }
    }

    /// Forgets finished transfers; running ones stay.
    public func clearFinished() {
        transfers.removeAll { $0.status != .active }
    }

    private func update(_ id: String, _ change: (inout TransferRecord) -> Void) {
        guard let index = transfers.firstIndex(where: { $0.id == id }) else { return }
        change(&transfers[index])
    }

    public static func format(bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
