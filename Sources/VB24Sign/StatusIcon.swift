import AppKit

/// Menu bar icon with a coloured dot.
@MainActor
final class StatusIcon {
    enum State {
        case ready, needsSetup
        case stopped(String)

        var text: String {
            switch self {
            case .ready: return "Ready to sign"
            case .needsSetup: return "Running, setup not finished"
            case .stopped(let reason): return "Not running: \(reason)"
            }
        }

        var color: NSColor {
            switch self {
            case .ready: return .systemGreen
            case .needsSetup: return .systemOrange
            case .stopped: return .systemRed
            }
        }
    }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let dot = NSView(frame: NSRect(x: 0, y: 0, width: 7, height: 7))

    init(menu: NSMenu) {
        item.menu = menu
        let icon =
            Bundle.main.image(forResource: "MenuBar")
            ?? NSImage(systemSymbolName: "signature", accessibilityDescription: nil)
        icon?.size = NSSize(width: 18, height: 18)
        icon?.isTemplate = true  // macOS colours it for light and dark menu bars
        item.button?.image = icon
        dot.wantsLayer = true
        dot.layer?.cornerRadius = dot.frame.width / 2
        item.button?.addSubview(dot)
    }

    func show(_ state: State) {
        guard let button = item.button else { return }
        dot.layer?.backgroundColor = state.color.cgColor
        dot.setFrameOrigin(NSPoint(x: button.bounds.maxX - 9, y: button.isFlipped ? button.bounds.maxY - 10 : 3))
        button.toolTip = "\(appName): \(state.text)"
        button.setAccessibilityLabel(button.toolTip)
    }
}
