import AppKit

/// The downloaded wallpaper files, limited to the newest few.
enum ImageFiles {
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("UnsplashWallpaper", isDirectory: true)

    /// The files macOS shows in turn while "Show on all Spaces" is on. Wallpaper settings list images
    /// by path, so reusing two names keeps two valid entries there instead of adding one per photo.
    /// One name is not enough: macOS renders the login screen's picture again only if the path changes.
    static let shared = ["Current Wallpaper.jpg", "Current Wallpaper 2.jpg"].map { directory.appendingPathComponent($0) }

    /// Copies a photo to the shared file that is not on screen and returns that file.
    static func copyToShared(_ file: URL) throws -> URL {
        let target = AllSpacesStore.isShowing(shared[0]) ? shared[1] : shared[0]
        try Data(contentsOf: file).write(to: target, options: .atomic)
        return target
    }

    /// Saves a photo, or reuses its file if it is still there, and marks it as the newest.
    static func save(_ data: Data, photoID: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let file = file(photoID: photoID) {
            try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            return file
        }
        // A new name for each photo: macOS caches an image by its path.
        let file = directory.appendingPathComponent("wallpaper-\(photoID)-\(Int(Date().timeIntervalSince1970)).jpg")
        try data.write(to: file, options: .atomic)
        return file
    }

    /// Deletes all but the newest `limit` files. Files that a screen or Space still uses always
    /// stay and count toward the limit. Call on the main thread.
    static func cleanUp(limit: Int, current: URL? = nil) {
        // Without the list of images in use, deleting could blank another Space's wallpaper.
        guard var inUse = AllSpacesStore.imageNamesInUse() else {
            Log.write("Skipped file cleanup: could not read the macOS wallpaper settings")
            return
        }
        if let current { inUse.insert(current.lastPathComponent) }
        for screen in NSScreen.screens {
            if let url = NSWorkspace.shared.desktopImageURL(for: screen) { inUse.insert(url.lastPathComponent) }
        }

        let removed = surplus(of: newestFirst(), inUse: inUse, limit: limit).filter { url in
            do { try FileManager.default.removeItem(at: url); return true } catch {
                Log.write("Could not delete \(url.lastPathComponent): \(error.localizedDescription)")
                return false
            }
        }
        if !removed.isEmpty { Log.write("Deleted \(removed.count) old wallpaper file(s), limit \(limit)") }
    }

    /// The files to delete, given all files sorted newest first.
    static func surplus(of files: [URL], inUse: Set<String>, limit: Int) -> [URL] {
        let unused = files.filter { !inUse.contains($0.lastPathComponent) }
        return Array(unused.dropFirst(max(0, limit - (files.count - unused.count))))
    }

    /// The image of the photo if its file has not been deleted yet.
    static func data(photoID: String) -> Data? {
        file(photoID: photoID).flatMap { try? Data(contentsOf: $0) }
    }

    private static func file(photoID: String) -> URL? {
        newestFirst().first { $0.lastPathComponent.hasPrefix("wallpaper-\(photoID)-") }
    }

    private static func newestFirst() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix("wallpaper-") && $0.pathExtension == "jpg" }
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
            .map { $0.0 }
    }
}
