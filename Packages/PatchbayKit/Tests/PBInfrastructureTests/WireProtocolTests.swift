import Foundation
import Testing
@testable import PBInfrastructure

@Suite("Wire protocol")
struct WireProtocolTests {
    @Test("frame is a big-endian length followed by JSON")
    func framing() throws {
        let frame = try WireCodec.frame(.file(id: "a1", name: "x.bin", size: 1024))
        let length = try WireCodec.length(of: frame.prefix(4))
        #expect(length == frame.count - 4)
        let header = try WireCodec.decode(frame.dropFirst(4))
        #expect(header == .file(id: "a1", name: "x.bin", size: 1024))
    }

    @Test("decodes headers written by the desktop peer")
    func decodesPython() throws {
        let json = #"{"id": "7", "kind": "ack", "ok": true, "sha256": "abc"}"#
        let header = try WireCodec.decode(Data(json.utf8))
        #expect(header == .ack(id: "7", ok: true, sha256: "abc"))
    }

    @Test("rejects empty and oversized headers")
    func limits() {
        #expect(throws: WireError.malformedHeader) { try WireCodec.length(of: Data([0, 0, 0, 0])) }
        #expect(throws: WireError.headerTooLarge(0x0100_0000)) { try WireCodec.length(of: Data([1, 0, 0, 0])) }
        #expect(throws: WireError.malformedHeader) { try WireCodec.decode(Data("nope".utf8)) }
    }

    @Test("incoming names can't escape the inbox")
    func safeNames() {
        #expect(FileTransfer.safeName("../../etc/passwd") == "passwd")
        #expect(FileTransfer.safeName("photo.jpg") == "photo.jpg")
        #expect(FileTransfer.safeName("..") == "file")
        #expect(FileTransfer.safeName(#"a:b\c"#) == "a_b_c")
    }
}
