import AppKit

/// The downloaded wallpaper files, limited to the newest few.
enum ImageFiles {
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("UnsplashWallpaper", isDirectory: true)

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
        newestFirst().first { $0.lastPathComponent.hasPrefix("wallpaper-\(photoID)-") }
            .flatMap { try? Data(contentsOf: $0) }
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
