import Foundation
import Security

@testable import VB24SignCore

/// A throwaway certificate, keychain, settings folder and running server.
/// Unchecked because Security framework types are not marked Sendable; nothing here changes after `init`.
final class Fixture: @unchecked Sendable {
    static let password = "correct horse"

    let directory: URL
    let settings: Settings
    let store: CertificateStore
    let certificate: SigningCertificate
    private let keychain: SecKeychain
    private let server: Server
    private let client: Client

    init(port: UInt16) async throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        settings = try Settings(directory: directory)
        try Self.makeCertificate(in: directory)
        keychain = try Self.makeKeychain(in: directory)
        store = CertificateStore(keychain: keychain)
        certificate = try store.importPFX(
            Data(contentsOf: directory.appending(path: "3des.pfx")), password: "pw")
        let tls = try LocalTLS(directory: directory)
        client = Client(port: port, trusting: tls.certificate)
        let (states, continuation) = AsyncStream.makeStream(of: Bool.self)
        server = try Server(port: port, tls: tls, commands: Commands(store: store, settings: settings)) { state in
            switch state {
            case .ready: continuation.yield(true)
            case .failed, .waiting: continuation.yield(false)
            default: break
            }
        }
        guard await states.first(where: { _ in true }) == true else { throw AgentError("Test server did not start") }
    }

    deinit {
        server.stop()
        SecKeychainDelete(keychain)
        try? FileManager.default.removeItem(at: directory)
    }

    func file(_ name: String) -> URL { directory.appending(path: name) }

    func call(
        _ fields: [String: String], method: String = "POST", origin: String? = "https://business.vb24.md"
    ) async throws -> Reply {
        try await client.call(fields, method: method, origin: origin)
    }

    private static func makeCertificate(in directory: URL) throws {
        let export = "pkcs12 -export -inkey key.pem -in cert.pem -passout pass:pw"
        let commands = [
            "req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=TestUser -keyout key.pem -out cert.pem",
            "rsa -in key.pem -pubout -out public.pem",
            // The two formats the Windows export wizard offers.
            "\(export) -out 3des.pfx -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES",
            "\(export) -out aes.pfx -keypbe AES-256-CBC -certpbe AES-256-CBC -macalg sha256",
        ]
        for command in commands { try LocalTLS.openssl(command, in: directory) }
    }

    /// `SecKeychain` is deprecated, but it is the only way to test without touching the login keychain.
    private static func makeKeychain(in directory: URL) throws -> SecKeychain {
        var keychain: SecKeychain?
        let path = directory.appending(path: "test.keychain").path
        guard SecKeychainCreate(path, 4, "test", false, nil, &keychain) == errSecSuccess, let keychain else {
            throw AgentError("Cannot create test keychain")
        }
        return keychain
    }
}
