import Foundation
import Testing

@testable import VB24SignCore

/// End to end: HTTPS request in, signature out. Serialized because the tests share a port.
@Suite(.serialized)
struct SigningTests {
    private let fixture: Fixture

    init() async throws { fixture = try await Fixture(port: 48_999) }

    private func signRequest(
        _ text: String = "text", password: String = Fixture.password, thumbprint: String? = nil
    ) -> [String: String] {
        [
            "command": "SingDocument", "password": password, "SignObject": text,
            "Thumbprint": thumbprint ?? fixture.certificate.thumbprint,
        ]
    }

    private func finishSetup() throws {
        try fixture.settings.setPassword(Fixture.password)
        try fixture.settings.allow(thumbprint: fixture.certificate.thumbprint)
    }

    @Test func answersTheBankPage() async throws {
        let reply = try await fixture.call(["command": "CheckAgent", "lang": "ro-ro"])
        #expect(reply.code == 0)
        #expect(reply.message == "Ok")
        #expect(reply.headers["Access-Control-Allow-Origin"] as? String == "https://business.vb24.md")
        #expect(try await fixture.call([:], method: "OPTIONS").status == 204)
    }

    @Test(arguments: ["https://evil.example", "https://business.vb24.md.evil.example", nil])
    func refusesEveryoneElse(origin: String?) async throws {
        #expect(try await fixture.call(["command": "CheckAgent"], origin: origin).status == 403)
    }

    @Test func signatureIsValidForOpenSSL() async throws {
        try finishSetup()
        let text = "Plată №1 către «Ștefan»\r\nSumă: 100,00 MDL 😀 " + String(repeating: "x", count: 3_000_000)
        // Thumbprints copied from Windows can start with an invisible character.
        let thumbprint = "\u{200E}" + fixture.certificate.thumbprint.lowercased()
        let reply = try await fixture.call(signRequest(text, thumbprint: thumbprint))
        #expect(reply.code == 0)
        let result = try JSONDecoder().decode([String: String].self, from: Data(reply.response.utf8))
        let signature = try #require(result["SignData"].flatMap { Data(base64Encoded: $0) })
        let verify = "dgst -sha1 -verify public.pem -signature signature text"
        try signature.write(to: fixture.file("signature"))
        try #require(text.data(using: .utf16LittleEndian)).write(to: fixture.file("text"))
        #expect(throws: Never.self) {
            try LocalTLS.openssl(verify, in: fixture.directory)
        }
        try Data("another text".utf8).write(to: fixture.file("text"))
        #expect(throws: AgentError.self) { try LocalTLS.openssl(verify, in: fixture.directory) }
    }

    @Test func refusesToSignUntilSetUp() async throws {
        #expect(try await fixture.call(signRequest()).code == 400)
        try fixture.settings.setPassword(Fixture.password)
        #expect(try await fixture.call(signRequest()).code == 405)
        #expect(try await fixture.call(signRequest(password: "")).code == 400)
    }

    @Test func listsCertificatesAndPublicKey() async throws {
        try finishSetup()
        let list = try await fixture.call(["command": "GetCertificates", "password": Fixture.password])
        #expect(list.response.contains(fixture.certificate.thumbprint))
        #expect(list.response.contains("TestUser"))
        var request = signRequest()
        request["command"] = "GetPublicKey"
        #expect(try await fixture.call(request).code == 0)
        request["command"] = "Unknown"
        #expect(try await fixture.call(request).code == 402)
    }

    @Test func repeatingOneWrongPasswordDoesNotBlock() async throws {
        try finishSetup()
        for _ in 1...6 { #expect(try await fixture.call(signRequest(password: "wrong")).code == 401) }
        #expect(try await fixture.call(signRequest()).code == 0)
    }

    @Test func differentWrongPasswordsBlock() async throws {
        try finishSetup()
        for number in 1...5 { _ = try await fixture.call(signRequest(password: "wrong \(number)")) }
        let blocked = try await fixture.call(signRequest())
        #expect(blocked.code == 401)
        #expect(blocked.message?.contains("Wait 30 seconds") == true)
        try fixture.settings.setPassword(Fixture.password)
        #expect(try await fixture.call(signRequest()).code == 0)
    }

    @Test func importsPFX() throws {
        let file = try Data(contentsOf: fixture.file("3des.pfx"))
        let again = try fixture.store.importPFX(file, password: "pw")
        #expect(again.thumbprint == fixture.certificate.thumbprint)
        #expect(throws: AgentError.self) { try fixture.store.importPFX(file, password: "wrong") }
    }

    @Test func explainsThatAESFilesCannotBeImported() throws {
        let file = try Data(contentsOf: fixture.file("aes.pfx"))
        let error = #expect(throws: AgentError.self) { try fixture.store.importPFX(file, password: "pw") }
        #expect(error?.localizedDescription.contains("TripleDES-SHA1") == true)
    }

    @Test func keepsSettingsAndTLSCertificate() throws {
        try finishSetup()
        let reloaded = try Settings(directory: fixture.directory)
        #expect(reloaded.check(password: Fixture.password) == .correct)
        #expect(reloaded.thumbprints == [fixture.certificate.thumbprint])
        let first = try LocalTLS(directory: fixture.directory).certificate
        let second = try LocalTLS(directory: fixture.directory).certificate
        #expect(SecCertificateCopyData(first) == SecCertificateCopyData(second))
    }
}
