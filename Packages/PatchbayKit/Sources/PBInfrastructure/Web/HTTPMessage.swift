import Foundation

/// The request line and headers of an HTTP/1.1 request. Just enough HTTP
/// for the browser drop: no chunked bodies, no keep-alive.
public struct HTTPRequestHead: Equatable, Sendable {
    public let method: String
    /// Percent-decoded path, without the query.
    public let path: String
    /// Header names lowercased.
    public let headers: [String: String]

    public var contentLength: Int64? {
        headers["content-length"].flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// Longest head accepted; anything bigger is not a browser we serve.
    public static let maxLength = 16 * 1024
    static let terminator = Data("\r\n\r\n".utf8)

    /// Parses `data` if it holds a complete head. Returns the head and the
    /// bytes after it (the start of the body), `nil` if more data is needed.
    /// Throws if the head is malformed or too long.
    public static func parse(_ data: Data) throws -> (head: HTTPRequestHead, rest: Data)? {
        guard let end = data.range(of: terminator) else {
            if data.count > maxLength { throw HTTPError.headTooLarge }
            return nil
        }
        guard end.lowerBound <= maxLength,
              let text = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else {
            throw HTTPError.malformed
        }
        var lines = text.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: true)
        guard requestLine.count == 3, requestLine[2].hasPrefix("HTTP/1.") else { throw HTTPError.malformed }

        var headers: [String: String] = [:]
        for line in lines where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { throw HTTPError.malformed }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }

        let target = String(requestLine[1])
        let rawPath = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? "/"
        let head = HTTPRequestHead(
            method: String(requestLine[0]).uppercased(),
            path: rawPath.removingPercentEncoding ?? rawPath,
            headers: headers
        )
        return (head, Data(data[end.upperBound...]))
    }
}

public enum HTTPError: Error, LocalizedError, Equatable {
    case headTooLarge, malformed, lengthRequired

    public var errorDescription: String? {
        switch self {
        case .headTooLarge: "Request header too large"
        case .malformed: "Malformed request"
        case .lengthRequired: "Upload without a size"
        }
    }
}

/// Builds the status line and headers of a response.
public enum HTTPResponse {
    public static func head(status: Int, reason: String, headers: [(String, String)]) -> Data {
        var text = "HTTP/1.1 \(status) \(reason)\r\n"
        for (name, value) in headers + [("Connection", "close"), ("Cache-Control", "no-store")] {
            text += "\(name): \(value)\r\n"
        }
        text += "\r\n"
        return Data(text.utf8)
    }

    public static func message(status: Int, reason: String, type: String, body: Data) -> Data {
        head(status: status, reason: reason, headers: [
            ("Content-Type", type),
            ("Content-Length", "\(body.count)"),
        ]) + body
    }
}
