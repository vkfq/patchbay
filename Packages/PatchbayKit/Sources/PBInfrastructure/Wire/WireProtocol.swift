import Foundation

/// PATCHBAY wire protocol, version 1 (M1.5 network spike).
///
/// Every message is a frame: a 4-byte big-endian length, then that many
/// bytes of UTF-8 JSON (the header). A `file` header is followed by exactly
/// `size` raw bytes. The receiver hashes the bytes as they arrive and
/// answers with an `ack` carrying the SHA-256, which the sender compares
/// with its own. The desktop peer (tools/desktop-peer) speaks the same.
///
/// Spike scope: plain TCP on the local network. Encryption and pairing
/// come with the security work in M3.
public enum WireProtocol {
    public static let version = 1
    /// Bonjour service type.
    public static let serviceType = "_patchbay._tcp"
    /// Largest header accepted, to reject garbage early.
    public static let maxHeaderLength = 64 * 1024
    /// File bytes are read and sent in chunks of this size.
    public static let chunkSize = 256 * 1024
}

/// A message header. Fields beyond `kind` depend on the kind.
public struct WireHeader: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        /// First message on a connection: who is talking.
        case hello
        /// A file follows: `id`, `name`, `size`.
        case file
        /// Receipt for a file: `id`, `ok`, `sha256`.
        case ack
    }

    public var kind: Kind
    public var version: Int?
    public var name: String?
    public var platform: String?
    public var id: String?
    public var size: Int64?
    public var sha256: String?
    public var ok: Bool?

    public init(
        kind: Kind,
        version: Int? = nil,
        name: String? = nil,
        platform: String? = nil,
        id: String? = nil,
        size: Int64? = nil,
        sha256: String? = nil,
        ok: Bool? = nil
    ) {
        self.kind = kind
        self.version = version
        self.name = name
        self.platform = platform
        self.id = id
        self.size = size
        self.sha256 = sha256
        self.ok = ok
    }

    public static func hello(name: String, platform: String) -> WireHeader {
        WireHeader(kind: .hello, version: WireProtocol.version, name: name, platform: platform)
    }

    public static func file(id: String, name: String, size: Int64) -> WireHeader {
        WireHeader(kind: .file, name: name, id: id, size: size)
    }

    public static func ack(id: String, ok: Bool, sha256: String) -> WireHeader {
        WireHeader(kind: .ack, id: id, sha256: sha256, ok: ok)
    }
}

public enum WireError: Error, Equatable, LocalizedError {
    case closed
    case timedOut
    case headerTooLarge(Int)
    case malformedHeader
    case unexpected(WireHeader.Kind)
    case checksumMismatch
    case rejected

    public var errorDescription: String? {
        switch self {
        case .closed: "Connection closed"
        case .timedOut: "The other device didn't answer. Is it still running and on the same Wi-Fi?"
        case .headerTooLarge(let length): "Header too large (\(length) bytes)"
        case .malformedHeader: "Malformed header"
        case .unexpected(let kind): "Unexpected \(kind.rawValue) message"
        case .checksumMismatch: "Checksum mismatch"
        case .rejected: "Peer rejected the file"
        }
    }
}

/// Frame encoding, independent of any socket (unit-tested).
public enum WireCodec {
    public static func frame(_ header: WireHeader) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let body = try encoder.encode(header)
        var length = UInt32(body.count).bigEndian
        var data = Data(bytes: &length, count: 4)
        data.append(body)
        return data
    }

    /// Length announced by a 4-byte prefix.
    public static func length(of prefix: Data) throws -> Int {
        guard prefix.count == 4 else { throw WireError.malformedHeader }
        let value = prefix.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let length = Int(value)
        guard length > 0 else { throw WireError.malformedHeader }
        guard length <= WireProtocol.maxHeaderLength else { throw WireError.headerTooLarge(length) }
        return length
    }

    public static func decode(_ body: Data) throws -> WireHeader {
        do {
            return try JSONDecoder().decode(WireHeader.self, from: body)
        } catch {
            throw WireError.malformedHeader
        }
    }
}
