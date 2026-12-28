import Foundation

/// The start of an HTTP/1.1 request: everything before the body.
struct HTTPRequestHead {
    enum ParseResult {
        case complete(HTTPRequestHead)
        case incomplete, invalid
    }

    private static let maxSize = 64 * 1024

    let method: String
    let headers: [String: String]
    let size: Int
    let bodySize: Int

    static func parse(_ data: Data) -> ParseResult {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > maxSize ? .invalid : .incomplete
        }
        let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let requestLine = lines[0].split(separator: " ")
        guard requestLine.count == 3 else { return .invalid }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { return .invalid }
            headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil,
            let bodySize = Int(headers["content-length"] ?? "0"), bodySize >= 0
        else { return .invalid }
        let size = data.distance(from: data.startIndex, to: end.upperBound)
        return .complete(
            HTTPRequestHead(method: String(requestLine[0]), headers: headers, size: size, bodySize: bodySize))
    }
}
