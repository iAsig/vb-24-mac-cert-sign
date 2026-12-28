import Foundation
import Security

/// Certificates in the macOS keychain.
/// Unchecked because `SecKeychain` is not marked Sendable; the Security framework is thread-safe.
public struct CertificateStore: @unchecked Sendable {
    private static let exportHint =
        "If the password is right, export again on Windows and choose TripleDES-SHA1."

    private let keychain: SecKeychain?

    /// Uses the login keychain unless given another one.
    public init(keychain: SecKeychain? = nil) { self.keychain = keychain }

    /// Imports a .pfx into the keychain. macOS gives this app access to the key.
    public func importPFX(_ data: Data, password: String) throws -> SigningCertificate {
        var options: [CFString: Any] = [kSecImportExportPassphrase: password]
        options[kSecImportExportKeychain] = keychain
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, options as CFDictionary, &items)
        switch status {
        case errSecSuccess, errSecDuplicateItem:
            break
        case errSecAuthFailed, errSecPkcs12VerifyFailure:
            throw AgentError(
                "Wrong password, or the file uses AES encryption, which macOS cannot import. \(Self.exportHint)")
        case errSecDecode, errSecUnknownFormat:
            throw AgentError("macOS cannot read this file. \(Self.exportHint)")
        default:
            throw AgentError("Import failed", status)
        }
        guard let identity = Self.identity(in: items) else {
            throw AgentError("This file has no private key. Export it again with the private key included.")
        }
        let imported = try SigningCertificate(identity: identity)
        guard try find(thumbprint: imported.thumbprint) != nil else {
            throw AgentError("The certificate was read, but is not in the keychain.")
        }
        return imported
    }

    public func find(thumbprint: String) throws -> SigningCertificate? {
        // Thumbprints copied from Windows often contain invisible characters.
        let wanted = thumbprint.uppercased().filter { $0.isASCII && $0.isHexDigit }
        var query: [CFString: Any] = [
            kSecClass: kSecClassIdentity, kSecMatchLimit: kSecMatchLimitAll, kSecReturnRef: true,
        ]
        query[kSecMatchSearchList] = keychain.map { [$0] }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw AgentError("Keychain lookup failed", status) }
        return (result as? [SecIdentity] ?? [])
            .compactMap { try? SigningCertificate(identity: $0) }
            .first { $0.thumbprint == wanted }
    }

    /// The first certificate with a private key in the result of `SecPKCS12Import`.
    static func identity(in items: CFArray?) -> SecIdentity? {
        (items as? [[String: Any]])?
            .compactMap { $0[kSecImportItemIdentity as String] }
            .first
            .map { $0 as! SecIdentity }  // CoreFoundation types cannot be cast conditionally
    }
}
