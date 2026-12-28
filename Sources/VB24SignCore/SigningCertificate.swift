import CryptoKit
import Foundation
import Security

/// A certificate together with its private key.
public struct SigningCertificate {
    let identity: SecIdentity
    let certificate: SecCertificate

    init(identity: SecIdentity) throws {
        var certificate: SecCertificate?
        let status = SecIdentityCopyCertificate(identity, &certificate)
        guard status == errSecSuccess, let certificate else { throw AgentError("Cannot read certificate", status) }
        self.identity = identity
        self.certificate = certificate
    }

    /// Same format as .NET's `X509Certificate2.Thumbprint`: SHA-1 of the DER, in upper-case hex.
    public var thumbprint: String {
        Insecure.SHA1.hash(data: SecCertificateCopyData(certificate) as Data)
            .map { String(format: "%02X", $0) }
            .joined()
    }

    public var name: String { SecCertificateCopySubjectSummary(certificate) as String? ?? "" }

    public var expiration: Date? {
        (value(of: kSecOIDX509V1ValidityNotAfter) as? NSNumber)
            .map { Date(timeIntervalSinceReferenceDate: $0.doubleValue) }
    }

    var issuer: String {
        let parts = value(of: kSecOIDX509V1IssuerName) as? [[CFString: Any]] ?? []
        return parts.compactMap { $0[kSecPropertyKeyValue] as? String }.joined(separator: ", ")
    }

    var email: String {
        var emails: CFArray?
        SecCertificateCopyEmailAddresses(certificate, &emails)
        return (emails as? [String])?.first ?? ""
    }

    /// PKCS#1, which is what .NET's `X509Certificate2.GetPublicKey()` returns for RSA.
    func publicKeyData() throws -> Data {
        guard let key = SecCertificateCopyKey(certificate),
            let data = SecKeyCopyExternalRepresentation(key, nil) as Data?
        else { throw AgentError("Cannot read public key") }
        return data
    }

    /// RSA PKCS#1 v1.5 with SHA-1. Windows QAgent always uses SHA-1, because .NET's
    /// `RSACryptoServiceProvider.SignatureAlgorithm` is hard-coded to `rsa-sha1`.
    func sign(_ data: Data) throws -> Data {
        var key: SecKey?
        let status = SecIdentityCopyPrivateKey(identity, &key)
        guard status == errSecSuccess, let key else { throw AgentError("Cannot access private key", status) }
        var error: Unmanaged<CFError>?
        guard
            let signature = SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA1, data as CFData, &error)
        else {
            throw AgentError(error?.takeRetainedValue().localizedDescription ?? "Signing failed")
        }
        return signature as Data
    }

    private func value(of oid: CFString) -> Any? {
        let values = SecCertificateCopyValues(certificate, [oid] as CFArray, nil) as? [CFString: [CFString: Any]]
        return values?[oid]?[kSecPropertyKeyValue]
    }
}
