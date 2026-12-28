import AppKit

/// How wide to download a photo so that it covers whole screens without being enlarged.
enum PhotoSize {
    static let maxWidth = 6000.0

    static func screens() -> [CGSize] {
        NSScreen.screens.map {
            CGSize(width: $0.frame.width * $0.backingScaleFactor, height: $0.frame.height * $0.backingScaleFactor)
        }
    }

    static func width(for photo: UnsplashPhoto, screens: [CGSize]) -> Int {
        Int(min(neededWidth(for: photo, screens: screens), maxWidth).rounded(.up))
    }

    /// 1 or more when the download can cover every screen without being enlarged.
    static func coverage(of photo: UnsplashPhoto, screens: [CGSize]) -> Double {
        guard let width = photo.width, width > 0 else { return 1 }
        return min(Double(width), maxWidth) / neededWidth(for: photo, screens: screens)
    }

    private static func neededWidth(for photo: UnsplashPhoto, screens: [CGSize]) -> Double {
        // Photos saved by older versions have no size; then only the screen's width counts.
        let ratio = photo.width.flatMap { w in photo.height.flatMap { h in w > 0 && h > 0 ? Double(w) / Double(h) : nil } } ?? 0
        return screens.map { max($0.width, $0.height * ratio) }.max() ?? 2560
    }
}
