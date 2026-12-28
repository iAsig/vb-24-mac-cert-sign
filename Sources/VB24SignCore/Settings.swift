import CommonCrypto
import Foundation
import Synchronization

/// The signing password (hashed) and the certificates the bank page may use.
public final class Settings: Sendable {
    enum PasswordCheck { case correct, wrong, blocked }

    private struct Stored: Codable {
        var password: PasswordHash?
        var thumbprints: [String] = []
    }

    private struct State {
        var stored: Stored
        var wrongPasswords: Set<String> = []
        var blockedUntil = Date.distantPast
    }

    private static let allowedMistakes = 5
    private static let blockDuration: TimeInterval = 30

    public let directory: URL
    private let file: URL
    private let state: Mutex<State>

    public static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "VB24 Sign")
    }

    public init(directory: URL = Settings.defaultDirectory) throws {
        self.directory = directory
        file = directory.appending(path: "settings.json")
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let exists = FileManager.default.fileExists(atPath: file.path)
        let stored = exists ? try JSONDecoder().decode(Stored.self, from: Data(contentsOf: file)) : Stored()
        state = Mutex(State(stored: stored))
    }

    public var hasPassword: Bool { state.withLock { $0.stored.password != nil } }
    public var thumbprints: [String] { state.withLock { $0.stored.thumbprints } }

    public func setPassword(_ password: String) throws {
        let hash = try PasswordHash(password)
        try state.withLock {
            $0.stored.password = hash
            $0.wrongPasswords = []
            $0.blockedUntil = .distantPast
            try save($0.stored)
        }
    }

    public func allow(thumbprint: String) throws {
        try state.withLock {
            guard !$0.stored.thumbprints.contains(thumbprint) else { return }
            $0.stored.thumbprints.append(thumbprint)
            try save($0.stored)
        }
    }

    /// Several different wrong passwords block signing for a while. Repeating the same wrong one counts
    /// once, because the bank page sends the password again for every document in a batch.
    func check(password: String) -> PasswordCheck {
        state.withLock {
            guard Date() >= $0.blockedUntil else { return .blocked }
            if $0.stored.password?.matches(password) == true {
                $0.wrongPasswords = []
                return .correct
            }
            $0.wrongPasswords.insert(password)
            if $0.wrongPasswords.count >= Self.allowedMistakes {
                $0.wrongPasswords = []
                $0.blockedUntil = Date().addingTimeInterval(Self.blockDuration)
            }
            return .wrong
        }
    }

    private func save(_ stored: Stored) throws {
        try JSONEncoder().encode(stored).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

/// Salted PBKDF2-HMAC-SHA256.
struct PasswordHash: Codable {
    private let salt: Data
    private let rounds: UInt32
    private let hash: Data

    init(_ password: String) throws {
        salt = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) })
        rounds = 600_000
        hash = try Self.derive(password, salt, rounds)
    }

    func matches(_ password: String) -> Bool {
        guard let other = try? Self.derive(password, salt, rounds), other.count == hash.count else { return false }
        return zip(hash, other).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0  // constant time
    }

    private static func derive(_ password: String, _ salt: Data, _ rounds: UInt32) throws -> Data {
        var output = [UInt8](repeating: 0, count: 32)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, [UInt8](salt), salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &output, output.count)
        guard status == kCCSuccess else { throw AgentError("Cannot hash the password", status) }
        return Data(output)
    }
}
