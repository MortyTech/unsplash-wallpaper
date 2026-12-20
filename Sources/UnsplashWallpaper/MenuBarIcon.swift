import AppKit

/// Minimal monochrome version of the app icon (two peaks and the sun) for the menu bar.
/// A template image, so macOS tints it for light and dark menu bars.
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { _ in
            NSColor.black.setFill()

            NSBezierPath(ovalIn: NSRect(x: 13.9, y: 10.3, width: 4.6, height: 4.6)).fill()

            let mountains = NSBezierPath()
            mountains.move(to: NSPoint(x: 0.5, y: 1))
            mountains.line(to: NSPoint(x: 6, y: 10))
            mountains.line(to: NSPoint(x: 9, y: 6.8))
            mountains.line(to: NSPoint(x: 12.5, y: 12))
            mountains.line(to: NSPoint(x: 19.5, y: 1))
            mountains.close()
            mountains.lineJoinStyle = .round
            mountains.fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
