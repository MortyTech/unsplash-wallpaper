import AppKit

/// Fades a new wallpaper in on a layer just above the real one, below the desktop icons and all
/// windows. The layer stays while macOS changes the wallpaper underneath, which hides the black
/// screen shown while WallpaperAgent restarts. Use on the main thread.
final class WallpaperTransition {
    static let shared = WallpaperTransition()

    private static let fadeIn: TimeInterval = 1.2
    private static let fadeOut: TimeInterval = 0.5
    private var windows: [NSWindow] = []
    private var generation = 0

    /// Fades the image in on every screen, then runs `covered`. If the image cannot be shown,
    /// `covered` runs right away. Pass the returned token to `end`.
    func begin(_ file: URL, covered: @escaping (Int) -> Void) {
        generation += 1
        let token = generation
        let old = windows
        windows = NSScreen.screens.compactMap { Self.window(for: $0, file: file) }
        guard !windows.isEmpty else {
            old.forEach { $0.orderOut(nil) }
            covered(token)
            return
        }
        windows.forEach { $0.orderFrontRegardless() }
        animate(windows, to: 1, duration: Self.fadeIn) {
            old.forEach { $0.orderOut(nil) }
            covered(token)
        }
    }

    /// Removes the layer, unless a newer transition has replaced it.
    func end(_ token: Int) {
        guard token == generation else { return }
        let finished = windows
        windows = []
        animate(finished, to: 0, duration: Self.fadeOut) { finished.forEach { $0.orderOut(nil) } }
    }

    private func animate(_ windows: [NSWindow], to alpha: CGFloat, duration: TimeInterval, done: @escaping () -> Void) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            windows.forEach { $0.animator().alphaValue = alpha }
        }, completionHandler: done)
    }

    private static func window(for screen: NSScreen, file: URL) -> NSWindow? {
        let pixels = max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor
        guard let image = decode(file, covering: pixels) else { return nil }
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.animationBehavior = .none
        window.alphaValue = 0

        let layer = CALayer()
        layer.contents = image
        layer.contentsGravity = .resizeAspectFill  // same as the wallpaper's "Fill Screen"
        layer.masksToBounds = true
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.layer = layer
        view.wantsLayer = true
        window.contentView = view
        window.setFrame(screen.frame, display: true)
        return window
    }

    /// Decodes now, so the fade does not stutter on its first frame.
    private static func decode(_ file: URL, covering pixels: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels * 1.5,  // spare pixels for the cropped side
        ] as CFDictionary)
    }
}
