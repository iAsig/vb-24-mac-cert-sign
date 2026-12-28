import Foundation

/// The JSON commands of Windows QAgent 1.0.1.22, without the POS-terminal ones.
public struct Commands: Sendable {
    public typealias ResultHandler = @Sendable (_ command: String, _ code: Int) -> Void

    private struct Reply {
        let code: Int
        var message: String?
        var response: String?

        static let certificateNotFound = Reply(
            code: 405, message: "The certificate linked to your bank account is not imported in VB24 Sign.")

        func encoded() -> Data {
            let fields: [String: Any] = [
                "ResponseCode": code, "ResponseMessage": message ?? NSNull(),
                "ExceptionMessage": NSNull(), "Response": response ?? NSNull(),
            ]
            return (try? JSONSerialization.data(withJSONObject: fields)) ?? Data()
        }
    }

    private let store: CertificateStore
    private let settings: Settings
    private let onResult: ResultHandler

    /// `onResult` gets the command name and response code only, never passwords or document text.
    public init(store: CertificateStore, settings: Settings, onResult: @escaping ResultHandler = { _, _ in }) {
        self.store = store
        self.settings = settings
        self.onResult = onResult
    }

    func handle(_ body: Data) -> Data {
        let request = Self.parse(body)
        let command = request["command"] ?? ""
        let reply = execute(command, request)
        onResult(command, reply.code)
        return reply.encoded()
    }

    /// String fields only, with lower-cased names: Windows QAgent matches names case-insensitively.
    private static func parse(_ body: Data) -> [String: String] {
        let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        let fields = (object ?? [:]).compactMap { name, value in
            (value as? String).map { (name.lowercased(), $0) }
        }
        return Dictionary(fields, uniquingKeysWith: { $1 })
    }

    private func execute(_ command: String, _ request: [String: String]) -> Reply {
        if command == "CheckAgent" { return Reply(code: 0, message: "Ok") }
        if let refusal = refusal(password: request["password"] ?? "") { return refusal }
        do {
            switch command {
            case "GetCertificates": return try listCertificates()
            case "GetPublicKey": return try publicKey(request)
            case "SingDocument": return try sign(request)  // the bank's spelling
            default: return Reply(code: 402, message: "Wrong command.")
            }
        } catch {
            return Reply(code: 500, message: error.localizedDescription)
        }
    }

    private func refusal(password: String) -> Reply? {
        guard settings.hasPassword else {
            return Reply(code: 400, message: "Set a signing password in VB24 Sign (menu bar) first.")
        }
        guard !password.isEmpty else { return Reply(code: 400, message: "Enter your signing password.") }
        switch settings.check(password: password) {
        case .correct:
            return nil
        case .wrong:
            return Reply(
                code: 401, message: "Wrong signing password (the one set in VB24 Sign on this Mac). Nothing was signed."
            )
        case .blocked:
            return Reply(code: 401, message: "Too many wrong passwords. Wait 30 seconds, then try again.")
        }
    }

    private func sign(_ request: [String: String]) throws -> Reply {
        guard let certificate = try certificate(request) else { return .certificateNotFound }
        guard let text = request["signobject"] else { return Reply(code: 404, message: "Nothing to sign.") }
        // Like .NET's UnicodeEncoding: UTF-16 little-endian without a byte order mark.
        let data = Data(text.utf16.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8($0 >> 8)] })
        return try json([
            "Alg": "System.Security.Cryptography.Oid",  // what Windows QAgent really sends
            "SignData": certificate.sign(data).base64EncodedString(),
        ])
    }

    private func publicKey(_ request: [String: String]) throws -> Reply {
        guard let certificate = try certificate(request) else { return .certificateNotFound }
        return try json(certificate.publicKeyData().base64EncodedString())
    }

    private func listCertificates() throws -> Reply {
        try json(settings.thumbprints.compactMap { try store.find(thumbprint: $0).map(describe) })
    }

    private func certificate(_ request: [String: String]) throws -> SigningCertificate? {
        let certificate = try store.find(thumbprint: request["thumbprint"] ?? "")
        return certificate.flatMap { settings.thumbprints.contains($0.thumbprint) ? $0 : nil }
    }

    private func describe(_ certificate: SigningCertificate) -> [String: Any] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd.MM.yyyy HH:mm:ss"
        return [
            "Thumbprint": certificate.thumbprint,
            "Issuer": certificate.issuer,
            "FriendlyName": "",
            "ExpirationDate": certificate.expiration.map(formatter.string) ?? "",
            "EmailName": certificate.email,
            "SimpleName": certificate.name,
            "DnsName": certificate.name,
            "HasPrivateKey": true,
        ]
    }

    /// QAgent puts its result in `Response` as JSON text inside the JSON reply.
    private func json(_ value: Any) throws -> Reply {
        let data = try JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)
        return Reply(code: 0, response: String(decoding: data, as: UTF8.self))
    }
}
