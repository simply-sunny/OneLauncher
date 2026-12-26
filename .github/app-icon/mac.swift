import AppKit
let args = CommandLine.arguments
func post(_ type: CGEventType, _ point: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
}
func window() -> CGRect? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.filter { ($0[kCGWindowOwnerName as String] as? String) == "OneClient" && ($0[kCGWindowLayer as String] as? Int) == 0 }
        .compactMap { CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary) }
        .max { $0.width < $1.width }
}
switch args[1] {
case "window":
    guard let w = window() else { exit(1) }
    print(Int(w.minX), Int(w.minY), Int(w.width), Int(w.height))
case "click":
    let p = CGPoint(x: Double(args[2])!, y: Double(args[3])!)
    post(.mouseMoved, p); usleep(200_000); post(.leftMouseDown, p); usleep(80_000); post(.leftMouseUp, p); usleep(300_000)
case "scroll":
    post(.mouseMoved, CGPoint(x: Double(args[2])!, y: Double(args[3])!)); usleep(200_000)
    for _ in 0..<60 { CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -40, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap); usleep(15_000) }
case "comma":
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: 43, keyDown: down); e?.flags = .maskCommand; e?.post(tap: .cghidEventTap); usleep(50_000)
    }
case "icon":
    let icon = NSWorkspace.shared.icon(forFile: args[2])
    let bmp = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bmp)
    icon.draw(in: NSRect(x: 0, y: 0, width: 256, height: 256))
    try! bmp.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
    print(bmp.colorAt(x: 128, y: 48)!.brightnessComponent < 0.5 ? "dark" : "light")
default: exit(2)
}
