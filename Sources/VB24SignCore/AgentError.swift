import Foundation
import Security

public struct AgentError: LocalizedError {
    public let errorDescription: String?

    public init(_ message: String) { errorDescription = message }

    init(_ action: String, _ status: OSStatus) {
        let reason = SecCopyErrorMessageString(status, nil) as String? ?? "unknown error"
        errorDescription = "\(action): \(reason) (\(status))"
    }
}
