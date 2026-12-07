import Foundation
import Network

/// One TCP connection speaking the wire protocol, with async send/receive
/// over `NWConnection`.
public final class WireChannel: @unchecked Sendable {
    public let connection: NWConnection
    private let queue = DispatchQueue(label: "dev.patchbay.wire", qos: .userInitiated)
    private let pushbackLock = NSLock()
    private var pushback = Data()

    public init(connection: NWConnection) {
        self.connection = connection
    }

    public convenience init(endpoint: NWEndpoint) {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        self.init(connection: NWConnection(to: endpoint, using: parameters))
    }

    /// Starts the connection and waits until it is ready, giving up after
    /// `timeout`. `onState` describes each step, for diagnostics.
    public func open(
        timeout: TimeInterval = 10,
        onState: (@Sendable (String) -> Void)? = nil
    ) async throws {
        let once = Once()
        let connection = self.connection
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .preparing:
                    onState?("Resolving and connecting…")
                case .ready:
                    let remote = connection.currentPath?.remoteEndpoint.map { "\($0)" } ?? "?"
                    onState?("Connected to \(remote)")
                    if once.claim() { continuation.resume() }
                case .waiting(let error):
                    // Network.framework keeps retrying while waiting; report
                    // it and let the timeout decide.
                    onState?("Waiting: \(error.localizedDescription)")
                case .failed(let error):
                    onState?("Failed: \(error.localizedDescription)")
                    if once.claim() { continuation.resume(throwing: error) }
                case .cancelled:
                    if once.claim() { continuation.resume(throwing: WireError.closed) }
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                guard once.claim() else { return }
                onState?("No answer after \(Int(timeout)) s")
                connection.cancel()
                continuation.resume(throwing: WireError.timedOut)
            }
        }
    }

    public func close() {
        connection.cancel()
    }

    public func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    public func send(_ header: WireHeader) async throws {
        try await send(WireCodec.frame(header))
    }

    /// Reads exactly `count` bytes.
    public func receive(exactly count: Int) async throws -> Data {
        var buffer = Data()
        buffer.reserveCapacity(count)
        while buffer.count < count {
            buffer.append(try await receive(atMost: count - buffer.count))
        }
        return buffer
    }

    /// Reads between 1 and `maximum` bytes.
    public func receive(atMost maximum: Int) async throws -> Data {
        try await receive(atLeast: 1, atMost: maximum)
    }

    /// Reads between `minimum` and `maximum` bytes (fewer only if the peer
    /// closes). A larger minimum means fewer, bigger reads for bulk data.
    public func receive(atLeast minimum: Int, atMost maximum: Int) async throws -> Data {
        if let buffered = takePushback(atMost: maximum) { return buffered }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            connection.receive(minimumIncompleteLength: max(1, min(minimum, maximum)), maximumLength: maximum) { data, _, isComplete, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if isComplete {
                    continuation.resume(throwing: WireError.closed)
                } else {
                    continuation.resume(returning: Data())
                }
            }
        }
    }

    /// Puts bytes back in front of the stream: the next receives return
    /// them first. For parsers that read past the end of what they needed
    /// (an HTTP head followed by the start of its body).
    public func unread(_ data: Data) {
        guard !data.isEmpty else { return }
        pushbackLock.lock()
        pushback = data + pushback
        pushbackLock.unlock()
    }

    private func takePushback(atMost maximum: Int) -> Data? {
        pushbackLock.lock()
        defer { pushbackLock.unlock() }
        guard !pushback.isEmpty else { return nil }
        let count = min(maximum, pushback.count)
        let head = Data(pushback.prefix(count))
        pushback = Data(pushback.dropFirst(count))
        return head
    }

    public func receiveHeader() async throws -> WireHeader {
        let length = try WireCodec.length(of: try await receive(exactly: 4))
        return try WireCodec.decode(try await receive(exactly: length))
    }
}

/// Lets exactly one caller through; guards continuations against being
/// resumed twice by repeated state callbacks.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
