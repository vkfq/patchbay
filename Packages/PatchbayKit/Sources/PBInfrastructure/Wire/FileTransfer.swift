import CryptoKit
import Foundation

/// Streams files over a `WireChannel`, hashing as it goes.
public enum FileTransfer {
    public typealias Progress = @Sendable (_ bytes: Int64, _ total: Int64) -> Void

    /// Sends the file at `url` and waits for the receiver's checksum.
    /// Returns the verified SHA-256 (hex).
    @discardableResult
    public static func send(
        fileAt url: URL,
        id: String,
        over channel: WireChannel,
        progress: Progress? = nil
    ) async throws -> String {
        let size = Int64(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        try await channel.send(.file(id: id, name: url.lastPathComponent, size: size))

        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        var sent: Int64 = 0
        let throttle = Throttle()
        while sent < size {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: WireProtocol.chunkSize), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
            try await channel.send(chunk)
            sent += Int64(chunk.count)
            if throttle.due(final: sent == size) { progress?(sent, size) }
        }
        let digest = hasher.finalize().hex

        // The receiver greets every connection with a hello, which can
        // arrive before the ack; skip greetings, anything else is an error.
        var ack = try await channel.receiveHeader()
        while ack.kind == .hello {
            ack = try await channel.receiveHeader()
        }
        guard ack.kind == .ack else { throw WireError.unexpected(ack.kind) }
        guard ack.ok == true else { throw WireError.rejected }
        guard ack.sha256 == digest else { throw WireError.checksumMismatch }
        return digest
    }

    /// Receives the bytes announced by `header` into `directory`, then
    /// acknowledges with their SHA-256. Returns the saved file and hash.
    public static func receive(
        _ header: WireHeader,
        over channel: WireChannel,
        into directory: URL,
        progress: Progress? = nil
    ) async throws -> (url: URL, sha256: String) {
        guard header.kind == .file, let id = header.id, let size = header.size, size >= 0 else {
            throw WireError.malformedHeader
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = uniqueURL(in: directory, for: safeName(header.name ?? id))
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)

        var hasher = SHA256()
        var received: Int64 = 0
        let throttle = Throttle()
        do {
            while received < size {
                let wanted = Int(min(Int64(WireProtocol.chunkSize), size - received))
                let chunk = try await channel.receive(atMost: wanted)
                hasher.update(data: chunk)
                try handle.write(contentsOf: chunk)
                received += Int64(chunk.count)
                if throttle.due(final: received == size) { progress?(received, size) }
            }
            try handle.close()
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: destination)
            throw error
        }

        let digest = hasher.finalize().hex
        try await channel.send(.ack(id: id, ok: true, sha256: digest))
        return (destination, digest)
    }

    /// Keeps only the last path component and strips characters that are
    /// unsafe in file names, so a peer can't write outside the inbox.
    static func safeName(_ name: String) -> String {
        let last = (name as NSString).lastPathComponent
        let cleaned = last.components(separatedBy: CharacterSet(charactersIn: "/\\:\0")).joined(separator: "_")
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "." || trimmed == ".." ? "file" : trimmed
    }

    private static func uniqueURL(in directory: URL, for name: String) -> URL {
        var candidate = directory.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent(ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)")
            index += 1
        }
        return candidate
    }
}

/// Limits progress callbacks to about 20 per second.
private final class Throttle {
    private var last = Date.distantPast

    func due(final: Bool) -> Bool {
        let now = Date()
        if final || now.timeIntervalSince(last) >= 0.05 {
            last = now
            return true
        }
        return false
    }
}

extension SHA256.Digest {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}
