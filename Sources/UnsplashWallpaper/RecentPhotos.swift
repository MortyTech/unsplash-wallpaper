import Foundation

/// The "Your Photos" list in Wallpaper settings. Each new file adds an entry and a cached copy;
/// this drops the app's older entries, whose files get deleted and would show as missing.
enum RecentPhotos {
    private static let domain = (NSHomeDirectory() + "/Library/Containers/com.apple.wallpaper.extension.image"
        + "/Data/Library/Preferences/com.apple.wallpaper.extension.image") as CFString
    private static let key = "ChoiceRequests.ImageFiles" as CFString

    static func prune(keeping imageName: String) {
        // macOS allows this only with Full Disk Access; the preferences API does not say why it fails.
        do { _ = try Data(contentsOf: URL(fileURLWithPath: (domain as String) + ".plist")) } catch {
            Log.write("No access to the Your Photos list: \(error.localizedDescription)")
            return
        }
        CFPreferencesAppSynchronize(domain)
        guard let items = CFPreferencesCopyAppValue(key, domain) as? [Data] else {
            let keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
            Log.write("The Your Photos list is not in the expected format, keys: \(keys ?? [])")
            return
        }
        let (kept, copies) = split(items, keeping: imageName)
        guard kept.count != items.count else { return }
        CFPreferencesSetAppValue(key, kept as CFArray, domain)
        guard CFPreferencesAppSynchronize(domain) else {
            Log.write("Could not save the Your Photos list")
            return
        }
        copies.forEach { try? FileManager.default.removeItem(at: $0) }
        Log.write("Removed \(items.count - kept.count) old entries from Your Photos, \(kept.count) left")
    }

    /// The entries to keep, and the cached copies of the others. Keeps one entry for `imageName`
    /// and everything this app did not add.
    static func split(_ items: [Data], keeping imageName: String) -> (kept: [Data], copies: [URL]) {
        var kept: [Data] = [], copies: [URL] = [], keptCopies = Set<URL>(), hasCurrent = false
        for item in items {
            let entry = try? PropertyListSerialization.propertyList(from: item, format: nil) as? [String: Any]
            let copy = url(entry?["copyURL"])
            guard let original = url(entry?["originalURL"]), original.path.contains("/UnsplashWallpaper/") else {
                kept.append(item)
                continue
            }
            if original.lastPathComponent == imageName, !hasCurrent {
                hasCurrent = true
                kept.append(item)
                if let copy { keptCopies.insert(copy) }
            } else if let copy {
                copies.append(copy)
            }
        }
        return (kept, copies.filter { !keptCopies.contains($0) })
    }

    private static func url(_ value: Any?) -> URL? {
        ((value as? [String: Any])?["relative"] as? String).flatMap { URL(string: $0) }
    }
}
