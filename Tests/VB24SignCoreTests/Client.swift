import Foundation
import Security

@testable import VB24SignCore

struct Reply {
    let status: Int
    let headers: [AnyHashable: Any]
    let body: Data

    private var fields: [String: Any] {
        (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
    }
    var code: Int? { fields["ResponseCode"] as? Int }
    var message: String? { fields["ResponseMessage"] as? String }
    var response: String { fields["Response"] as? String ?? "" }
}

/// Calls the local server the way the bank page does.
final class Client: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let port: UInt16
    private let certificate: SecCertificate

    init(port: UInt16, trusting certificate: SecCertificate) {
        self.port = port
        self.certificate = certificate
    }

    func call(_ fields: [String: String], method: String, origin: String?) async throws -> Reply {
        guard let url = URL(string: "https://\(LocalTLS.host):\(port)/") else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = method
        // jQuery's $.post labels the JSON text like this.
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        if method == "POST" { request.httpBody = try JSONSerialization.data(withJSONObject: fields) }
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (body, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return Reply(status: http.statusCode, headers: http.allHeaderFields, body: body)
    }

    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard let trust = challenge.protectionSpace.serverTrust else { return (.cancelAuthenticationChallenge, nil) }
        SecTrustSetAnchorCertificates(trust, [certificate] as CFArray)
        return SecTrustEvaluateWithError(trust, nil)
            ? (.useCredential, URLCredential(trust: trust)) : (.cancelAuthenticationChallenge, nil)
    }
}
