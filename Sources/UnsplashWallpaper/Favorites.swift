import AppKit

/// Photos the user wants to return to. Each keeps its own copy of the image, so it survives the
/// file cleanup and still works offline or after the photo leaves Unsplash.
final class Favorites: ObservableObject {
    @Published private(set) var photos: [UnsplashPhoto] = []

    private let directory: URL
    private let defaults: UserDefaults
    private var thumbnails: [String: NSImage] = [:]
    private static let key = "favorites"

    init(directory: URL = ImageFiles.directory.appendingPathComponent("Favorites", isDirectory: true),
         defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key) {
            photos = (try? JSONDecoder().decode([UnsplashPhoto].self, from: data)) ?? []
        }
    }

    func contains(_ photo: UnsplashPhoto) -> Bool { photos.contains { $0.id == photo.id } }

    /// Newest first. Without image data the photo is downloaded again when chosen.
    func add(_ photo: UnsplashPhoto, image: Data?) {
        guard !contains(photo) else { return }
        do {
            if let image {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try image.write(to: file(of: photo), options: .atomic)
            }
        } catch {
            Log.write("Could not save the favorite's image: \(error.localizedDescription)")
        }
        photos.insert(photo, at: 0)
        save()
    }

    func remove(_ photo: UnsplashPhoto) {
        photos.removeAll { $0.id == photo.id }
        thumbnails[photo.id] = nil
        try? FileManager.default.removeItem(at: file(of: photo))
        save()
    }

    func image(of photo: UnsplashPhoto) -> Data? { try? Data(contentsOf: file(of: photo)) }

    /// A small picture for the menu.
    func thumbnail(of photo: UnsplashPhoto) -> NSImage? {
        if let cached = thumbnails[photo.id] { return cached }
        guard let source = CGImageSourceCreateWithURL(file(of: photo) as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 128,
              ] as CFDictionary) else { return nil }
        let thumbnail = NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
        thumbnails[photo.id] = thumbnail
        return thumbnail
    }

    private func save() { defaults.set(try? JSONEncoder().encode(photos), forKey: Self.key) }

    private func file(of photo: UnsplashPhoto) -> URL {
        directory.appendingPathComponent(photo.id.replacingOccurrences(of: "/", with: "_") + ".jpg")
    }
}
