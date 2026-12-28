import AppKit
import VB24SignCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: MenuController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        addEditMenu()
        do {
            let settings = try Settings()
            controller = MenuController(settings: settings, tls: try LocalTLS(directory: settings.directory))
            controller?.start()
        } catch {
            Dialogs.show(error)
            NSApp.terminate(nil)
        }
    }

    /// Menu bar apps have no Edit menu, and without one Cmd+V does not work in the password fields.
    private func addEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let holder = NSMenuItem()
        holder.submenu = edit
        let main = NSMenu()
        main.addItem(holder)
        NSApp.mainMenu = main
    }
}
