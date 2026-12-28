// Run from the project root: swift scripts/make-icons.swift
// Cuts the flag and V out of the logo; writes Resources/AppIcon.icns and Resources/MenuBar.png.
import AppKit

let logo = NSImage(contentsOfFile: "Resources/victoriabank-logo.svg")!
let mark = NSSize(width: 62.5, height: 69)  // size of flag + V in SVG units

func drawMark(in box: NSRect) {
    let scale = min(box.width / mark.width, box.height / mark.height)
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: box.midX - mark.width * scale / 2, yBy: box.midY - mark.height * scale / 2)
    t.scale(by: scale)
    t.concat()
    let clip = NSBezierPath(rect: NSRect(x: 0, y: 35, width: 63, height: 34))  // flag
    clip.append(NSBezierPath(rect: NSRect(x: 0, y: 0, width: 47.5, height: 35)))  // V, without the "i"
    clip.addClip()
    logo.draw(in: NSRect(origin: .zero, size: logo.size))
    NSGraphicsContext.restoreGraphicsState()
}

func png(_ size: Int, _ draw: (CGFloat) -> Void) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(CGFloat(size))
    return rep.representation(using: .png, properties: [:])!
}

let set = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let data = png(points * scale) { s in
            let plate = NSRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 0.1, dy: s * 0.1)
            NSColor.white.setFill()
            NSBezierPath(roundedRect: plate, xRadius: s * 0.18, yRadius: s * 0.18).fill()
            drawMark(in: plate.insetBy(dx: s * 0.14, dy: s * 0.14))
        }
        try data.write(to: set.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
let iconutil = try Process.run(
    URL(fileURLWithPath: "/usr/bin/iconutil"),
    arguments: ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"])
iconutil.waitUntilExit()
try png(54) { drawMark(in: NSRect(x: 0, y: 0, width: $0, height: $0)) }
    .write(to: URL(fileURLWithPath: "Resources/MenuBar.png"))
try FileManager.default.copyItem(
    at: set.appendingPathComponent("icon_256x256.png"),
    to: set.deletingPathExtension().appendingPathExtension("png"))
print(set.deletingPathExtension().appendingPathExtension("png").path)
try FileManager.default.removeItem(at: set)
exit(iconutil.terminationStatus)
