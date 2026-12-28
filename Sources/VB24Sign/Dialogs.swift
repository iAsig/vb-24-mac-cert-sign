import AppKit
import UniformTypeIdentifiers

let appName = "VB24 Sign"

@MainActor
enum Dialogs {
    static func confirm(_ title: String, _ text: String) -> Bool {
        run(alert(title, text, buttons: ["Continue", "Cancel"]))
    }

    static func inform(_ title: String, _ text: String) {
        _ = run(alert(title, text, buttons: ["OK"]))
    }

    static func show(_ error: Error) {
        let alert = alert(appName, error.localizedDescription, buttons: ["OK"])
        alert.alertStyle = .warning
        _ = run(alert)
    }

    /// Asks for one or more secret values. Returns nil if cancelled.
    static func askSecrets(_ title: String, _ text: String, fields names: [String]) -> [String]? {
        let alert = alert(title, text, buttons: ["OK", "Cancel"])
        let rowHeight = 32
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: names.count * rowHeight))
        let fields = names.enumerated().map { index, name in
            let y = (names.count - 1 - index) * rowHeight
            let field = NSSecureTextField(frame: NSRect(x: 0, y: y, width: 260, height: 24))
            field.placeholderString = name
            box.addSubview(field)
            return field
        }
        for (field, next) in zip(fields, fields.dropFirst()) { field.nextKeyView = next }
        alert.accessoryView = box
        alert.window.initialFirstResponder = fields.first
        return run(alert) ? fields.map(\.stringValue) : nil
    }

    static func chooseCertificateFile() -> URL? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.message = "Choose the .pfx file with your bank certificate"
        panel.allowedContentTypes = [.pkcs12] + ["pfx", "p12"].compactMap { UTType(filenameExtension: $0) }
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func alert(_ title: String, _ text: String, buttons: [String]) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        for button in buttons { alert.addButton(withTitle: button) }
        return alert
    }

    /// True if the first button was pressed.
    private static func run(_ alert: NSAlert) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
