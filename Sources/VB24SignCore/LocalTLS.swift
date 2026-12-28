import Foundation
import Security

/// Self-signed certificate for the hostname the bank page calls, which resolves to 127.0.0.1.
/// It is made on this Mac, is not a CA, and is valid for that one name only.
public struct LocalTLS {
    public static let host = "web.qagent.qsystemsglobal.com"

    private static let daysValid = 820  // macOS rejects more than 825
    private static let renewBefore: TimeInterval = 7 * 24 * 60 * 60
    /// The file is protected by its permissions; the PKCS#12 format just needs a passphrase.
    private static let passphrase = "local"

    let identity: SecIdentity
    let certificate: SecCertificate

    /// Loads the certificate from `directory`, making a new one if it is missing or about to expire.
    public init(directory: URL) throws {
        let file = directory.appending(path: "local-tls.p12")
        var loaded = try? Self.load(file)
        if (loaded?.expiration ?? .distantPast) < Date().addingTimeInterval(Self.renewBefore) {
            try Self.generate(file, in: directory)
            loaded = try Self.load(file)
        }
        guard let loaded else { throw AgentError("Cannot load the local TLS certificate") }
        identity = loaded.identity
        certificate = loaded.certificate
    }

    public var isTrusted: Bool {
        var trust: SecTrust?
        SecTrustCreateWithCertificates(certificate, SecPolicyCreateSSL(true, Self.host as CFString), &trust)
        guard let trust else { return false }
        SecTrustSetNetworkFetchAllowed(trust, false)
        return SecTrustEvaluateWithError(trust, nil)
    }

    /// Trusts the certificate for SSL, for the current user only. macOS asks the user to confirm.
    public func trust() throws {
        let added = SecItemAdd([kSecClass: kSecClassCertificate, kSecValueRef: certificate] as CFDictionary, nil)
        guard added == errSecSuccess || added == errSecDuplicateItem else {
            throw AgentError("Cannot add certificate", added)
        }
        let trustForSSL: [String: Any] = [
            kSecTrustSettingsPolicy: SecPolicyCreateSSL(true, nil),
            kSecTrustSettingsResult: SecTrustSettingsResult.trustRoot.rawValue,
        ]
        let status = SecTrustSettingsSetTrustSettings(certificate, .user, trustForSSL as CFDictionary)
        guard status == errSecSuccess else { throw AgentError("Certificate was not trusted", status) }
    }

    private static func load(_ file: URL) throws -> SigningCertificate {
        let options: [CFString: Any] = [kSecImportExportPassphrase: passphrase, kSecImportToMemoryOnly: true]
        var items: CFArray?
        let status = SecPKCS12Import(try Data(contentsOf: file) as CFData, options as CFDictionary, &items)
        guard status == errSecSuccess, let identity = CertificateStore.identity(in: items) else {
            throw AgentError("Cannot load the local TLS certificate", status)
        }
        return try SigningCertificate(identity: identity)
    }

    private static func generate(_ file: URL, in directory: URL) throws {
        let work = directory.appending(path: "tls-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: work) }
        let config = """
            [req]
            distinguished_name = name
            x509_extensions = extensions
            prompt = no
            [name]
            CN = \(host)
            O = VB24 Sign (this Mac only)
            [extensions]
            subjectAltName = DNS:\(host)
            basicConstraints = critical,CA:FALSE
            keyUsage = critical,digitalSignature,keyEncipherment
            extendedKeyUsage = serverAuth
            """
        try Data(config.utf8).write(to: work.appending(path: "tls.cnf"))
        try openssl(
            "req -x509 -newkey rsa:2048 -nodes -sha256 -days \(daysValid) -config tls.cnf -keyout key.pem -out cert.pem",
            in: work)
        try openssl(
            "pkcs12 -export -inkey key.pem -in cert.pem -out tls.p12 -passout pass:\(passphrase)", in: work)
        let made = work.appending(path: "tls.p12")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: made.path)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: made, to: file)
    }

    static func openssl(_ arguments: String, in directory: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/openssl")
        process.arguments = arguments.components(separatedBy: " ")
        process.currentDirectoryURL = directory
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw AgentError("openssl \(arguments.prefix { $0 != " " }) failed")
        }
    }
}
