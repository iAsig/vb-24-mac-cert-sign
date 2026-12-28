import Foundation
import Network
import Security

/// Minimal HTTPS server, on 127.0.0.1 only, that answers only the bank's pages.
public final class Server: Sendable {
    public static let defaultPort: UInt16 = 48443
    static let bankOrigins: Set<String> = ["https://business.vb24.md", "https://vb035.victoriabank.md"]

    private static let maxBodySize = 32 * 1024 * 1024
    private static let connectionTimeout: TimeInterval = 120

    private let listener: NWListener
    private let commands: Commands
    private let queue = DispatchQueue(label: "vb24sign.server", attributes: .concurrent)

    public init(
        port: UInt16 = Server.defaultPort, tls: LocalTLS, commands: Commands,
        onState: @escaping @Sendable (NWListener.State) -> Void
    ) throws {
        self.commands = commands
        let options = NWProtocolTLS.Options()
        guard let identity = sec_identity_create(tls.identity), let port = NWEndpoint.Port(rawValue: port) else {
            throw AgentError("Cannot set up the local server")
        }
        sec_protocol_options_set_local_identity(options.securityProtocolOptions, identity)
        sec_protocol_options_set_min_tls_protocol_version(options.securityProtocolOptions, .TLSv12)
        let parameters = NWParameters(tls: options)
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
        listener = try NWListener(using: parameters)
        listener.stateUpdateHandler = onState
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener.start(queue: queue)
    }

    public func stop() { listener.cancel() }

    private func accept(_ connection: NWConnection) {
        let connectionQueue = DispatchQueue(label: "vb24sign.connection", target: queue)
        connection.start(queue: connectionQueue)
        connectionQueue.asyncAfter(deadline: .now() + Self.connectionTimeout) { connection.cancel() }
        receive(connection, Data(), head: nil)
    }

    private func receive(_ connection: NWConnection, _ received: Data, head: HTTPRequestHead?) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isDone, error in
            guard let self, let data, error == nil else { return connection.cancel() }
            let received = received + data
            var head = head
            if head == nil {
                switch HTTPRequestHead.parse(received) {
                case .complete(let parsed): head = parsed
                case .invalid: return send(Self.response("400 Bad Request"), on: connection)
                case .incomplete: break
                }
            }
            if let head {
                guard head.bodySize <= Self.maxBodySize else {
                    return send(Self.response("413 Content Too Large"), on: connection)
                }
                let body = received.dropFirst(head.size)
                if body.count >= head.bodySize {
                    return send(answer(head, Data(body.prefix(head.bodySize))), on: connection)
                }
            }
            if isDone { connection.cancel() } else { receive(connection, received, head: head) }
        }
    }

    private func send(_ data: Data, on connection: NWConnection) {
        connection.send(
            content: data, contentContext: .finalMessage,
            completion: .contentProcessed { _ in connection.cancel() })
    }

    private func answer(_ head: HTTPRequestHead, _ body: Data) -> Data {
        // Only the bank may use the certificate; every other website is refused.
        guard let origin = head.headers["origin"]?.lowercased(), Self.bankOrigins.contains(origin) else {
            return Self.response("403 Forbidden")
        }
        switch head.method {
        case "OPTIONS": return Self.response("204 No Content", origin: origin)
        case "POST": return Self.response("200 OK", origin: origin, json: commands.handle(body))
        default: return Self.response("405 Method Not Allowed", origin: origin)
        }
    }

    private static func response(_ status: String, origin: String? = nil, json: Data? = nil) -> Data {
        var lines = [
            "HTTP/1.1 \(status)", "Content-Length: \(json?.count ?? 0)", "Connection: close", "Cache-Control: no-store",
        ]
        if json != nil { lines.append("Content-Type: application/json; charset=utf-8") }
        if let origin {
            lines += [
                "Access-Control-Allow-Origin: \(origin)", "Vary: Origin",
                "Access-Control-Allow-Methods: POST, OPTIONS", "Access-Control-Allow-Headers: Content-Type",
                "Access-Control-Allow-Private-Network: true",  // Chrome's local network preflight
            ]
        }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + (json ?? Data())
    }
}
