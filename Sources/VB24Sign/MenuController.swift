import AppKit
import Network
import ServiceManagement
import VB24SignCore

/// The menu bar item: shows the state, runs setup, and keeps the local server running.
@MainActor
final class MenuController: NSObject, NSMenuDelegate {
    private static let retryDelay = Duration.seconds(5)
    private static let minPasswordLength = 8

    private let settings: Settings
    private let tls: LocalTLS
    private let store = CertificateStore()
    private let menu = NSMenu()
    private let icon: StatusIcon
    private var server: Server?
    private var serverNumber = 0
    private var stoppedReason: String? = "starting"
    private var lastRequest = "none yet"

    init(settings: Settings, tls: LocalTLS) {
        self.settings = settings
        self.tls = tls
        icon = StatusIcon(menu: menu)
        super.init()
        menu.delegate = self
    }

    func start() {
        startServer()
        refresh()
        if !isSetUp { runSetup() }
    }

    // MARK: Server

    private func startServer() {
        let commands = Commands(store: store, settings: settings) { command, code in
            Task { @MainActor in self.record(command, code) }
        }
        do {
            serverNumber += 1
            server = try Server(tls: tls, commands: commands) { [serverNumber] state in
                Task { @MainActor in
                    guard serverNumber == self.serverNumber else { return }  // from a server already replaced
                    self.serverChanged(state)
                }
            }
        } catch {
            serverStopped(error)
        }
    }

    private func serverChanged(_ state: NWListener.State) {
        switch state {
        case .ready:
            stoppedReason = nil
            refresh()
        case .waiting(let error), .failed(let error):
            serverStopped(error)
        default:
            break
        }
    }

    /// Another program may hold the port for a moment, so keep trying.
    private func serverStopped(_ error: Error) {
        stoppedReason = error.localizedDescription
        server?.stop()
        server = nil
        serverNumber += 1
        refresh()
        Task {
            try? await Task.sleep(for: Self.retryDelay)
            startServer()
        }
    }

    private func record(_ command: String, _ code: Int) {
        let time = Date().formatted(date: .omitted, time: .standard)
        let name = command.isEmpty ? "(invalid)" : String(command.prefix(30))
        lastRequest = "\(time) \(name): \(code == 0 ? "OK" : "error \(code)")"
    }

    // MARK: State

    private var isSetUp: Bool { tls.isTrusted && settings.hasPassword && !settings.thumbprints.isEmpty }

    private var state: StatusIcon.State {
        if let stoppedReason { return .stopped(stoppedReason) }
        return isSetUp ? .ready : .needsSetup
    }

    private func refresh() { icon.show(state) }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        menu.removeAllItems()
        addInfo("\(appName): \(state.text)")
        addInfo("Last request: \(lastRequest)")
        settings.thumbprints.map(describe).forEach(addInfo)
        menu.addItem(.separator())
        if !isSetUp { addAction("Finish Setup…", #selector(runSetup)) }
        addAction("Import Certificate (.pfx)…", #selector(importCertificate))
        addAction(
            settings.hasPassword ? "Change Signing Password…" : "Set Signing Password…", #selector(setPassword))
        if !tls.isTrusted { addAction("Trust Local Connection…", #selector(trustConnection)) }
        let openAtLogin = addAction("Open at Login", #selector(toggleOpenAtLogin))
        openAtLogin.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    private func addInfo(_ text: String) {
        menu.addItem(withTitle: text, action: nil, keyEquivalent: "")
    }

    @discardableResult
    private func addAction(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func describe(thumbprint: String) -> String {
        guard let certificate = try? store.find(thumbprint: thumbprint) else {
            return "Missing from keychain: \(thumbprint.prefix(8))…"
        }
        let expiration = certificate.expiration?.formatted(date: .abbreviated, time: .omitted) ?? "?"
        return "\(certificate.name), expires \(expiration)"
    }

    // MARK: Actions

    @objc private func runSetup() {
        if !tls.isTrusted { trustConnection() }
        if settings.thumbprints.isEmpty { importCertificate() }
        if !settings.hasPassword { setPassword() }
    }

    @objc private func trustConnection() {
        let explanation = """
            The bank page talks to this app over HTTPS on this Mac. macOS will ask you to confirm trust for a \
            certificate made here, valid only for \(LocalTLS.host).
            """
        guard Dialogs.confirm("Trust the local connection", explanation) else { return }
        attempt { try tls.trust() }
    }

    @objc private func importCertificate() {
        guard let file = Dialogs.chooseCertificateFile(),
            let password = Dialogs.askSecrets(
                "Password for \(file.lastPathComponent)",
                "The password of the certificate file itself, not your bank login or signing password.",
                fields: ["Password"])?.first
        else { return }
        attempt {
            let certificate = try store.importPFX(try Data(contentsOf: file), password: password)
            try settings.allow(thumbprint: certificate.thumbprint)
            Dialogs.inform(
                "Certificate imported",
                "\(certificate.name) is now in your keychain. Keep the .pfx file somewhere safe and offline.")
        }
    }

    @objc private func setPassword() {
        let explanation = """
            You type this on the bank page each time you sign. It is not your bank login or .pfx password. \
            At least \(Self.minPasswordLength) characters.
            """
        while let answer = Dialogs.askSecrets(
            "Choose a signing password", explanation, fields: ["New password", "Repeat password"])
        {
            if answer[0].count < Self.minPasswordLength {
                Dialogs.show(AgentError("Use at least \(Self.minPasswordLength) characters."))
            } else if answer[0] != answer[1] {
                Dialogs.show(AgentError("The passwords do not match."))
            } else {
                return attempt { try settings.setPassword(answer[0]) }
            }
        }
    }

    @objc private func toggleOpenAtLogin() {
        attempt {
            let service = SMAppService.mainApp
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { Dialogs.show(error) }
        refresh()
    }
}
