import Foundation
import Testing
@testable import PBInfrastructure

@Suite struct HTTPMessageTests {
    @Test func waitsForTheWholeHead() throws {
        #expect(try HTTPRequestHead.parse(Data("GET / HTTP/1.1\r\nHost: x\r\n".utf8)) == nil)
    }

    @Test func parsesHeadAndKeepsTheBodyStart() throws {
        let raw = Data("POST /k7m2qp/upload?x=1 HTTP/1.1\r\nHost: 192.168.1.2:8080\r\nContent-Length: 11\r\nX-File-Name: na%C3%AFve%20file.txt\r\n\r\nhello".utf8)
        let parsed = try #require(try HTTPRequestHead.parse(raw))
        #expect(parsed.head.method == "POST")
        #expect(parsed.head.path == "/k7m2qp/upload")
        #expect(parsed.head.contentLength == 11)
        #expect(parsed.head.headers["x-file-name"]?.removingPercentEncoding == "naïve file.txt")
        #expect(parsed.rest == Data("hello".utf8))
    }

    @Test func decodesThePath() throws {
        let parsed = try #require(try HTTPRequestHead.parse(Data("GET /abc/files/My%20Photo.jpg HTTP/1.1\r\n\r\n".utf8)))
        #expect(parsed.head.path == "/abc/files/My Photo.jpg")
    }

    @Test func rejectsGarbage() {
        #expect(throws: HTTPError.malformed) {
            _ = try HTTPRequestHead.parse(Data("hello there\r\n\r\n".utf8))
        }
    }

    @Test func rejectsHugeHeads() {
        let raw = Data(("GET / HTTP/1.1\r\nX: " + String(repeating: "a", count: HTTPRequestHead.maxLength + 10)).utf8)
        #expect(throws: HTTPError.headTooLarge) {
            _ = try HTTPRequestHead.parse(raw)
        }
    }

    @Test func responseHeadEndsWithABlankLine() {
        let text = String(decoding: HTTPResponse.head(status: 200, reason: "OK", headers: [("Content-Length", "0")]), as: UTF8.self)
        #expect(text.hasPrefix("HTTP/1.1 200 OK\r\n"))
        #expect(text.hasSuffix("\r\n\r\n"))
        #expect(text.contains("Connection: close\r\n"))
    }

    @Test func codesAreReadable() {
        for _ in 0..<50 {
            let code = WebDropServer.makeCode()
            #expect(code.count == 6)
            #expect(!code.contains { "01ilo".contains($0) })
        }
    }
}
