import Foundation

/// Turns on "Show on all Spaces" in Wallpaper settings.
///
/// macOS has no public API for that switch, and `setDesktopImageURL` turns it off by saving a
/// separate record per Space and display. This moves the record macOS just saved to the shared
/// "all Spaces and displays" slot and restarts WallpaperAgent, which reads the file only at launch.
/// The file format is undocumented, so anything unexpected is an error and leaves the file alone.
enum AllSpacesStore {
    enum StoreError: LocalizedError {
        case unreadable, imageNotFound, restartFailed(Int32), notApplied

        var errorDescription: String? {
            switch self {
            case .unreadable: return "macOS wallpaper settings have an unknown format"
            case .imageNotFound: return "macOS did not save the new wallpaper"
            case .restartFailed(let code): return "WallpaperAgent did not restart (exit \(code))"
            case .notApplied: return "macOS did not keep Show on all Spaces"
            }
        }
    }

    typealias Index = [String: Any]

    static let indexURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("com.apple.wallpaper/Store/Index.plist")
    private static let queue = DispatchQueue(label: "all-spaces-store", qos: .utility)

    /// Whether "Show on all Spaces" is on and shows `file`.
    static func isShowing(_ file: URL) -> Bool {
        (try? read()).map { isEnabled($0, imageName: file.lastPathComponent) } ?? false
    }

    /// Makes `file`, already set through NSWorkspace, the wallpaper of all Spaces and displays.
    /// Calls `completion` on the main thread.
    static func show(_ file: URL, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async {
            var result = Result { try showNow(file) }
            // macOS may still have been saving its own records during the restart, so try again.
            for _ in 0..<2 {
                guard case .failure(StoreError.notApplied) = result else { break }
                result = Result { try showNow(file) }
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func showNow(_ file: URL) throws {
        let name = file.lastPathComponent
        // The agent saves asynchronously, so wait for the image to show up.
        guard poll(seconds: 8, until: { (try? read()).map { desktopRecord(in: $0, imageName: name) != nil } ?? false })
        else { throw StoreError.imageNotFound }
        let index = try read()
        if isEnabled(index, imageName: name) { return }
        try PropertyListSerialization.data(fromPropertyList: try unified(index, imageName: name), format: .binary, options: 0)
            .write(to: indexURL, options: .atomic)
        try restartAgent()

        // Give the new agent time to load, and possibly rewrite, the file before checking it.
        Thread.sleep(forTimeInterval: 3)
        guard isEnabled(try read(), imageName: name) else { throw StoreError.notApplied }
    }

    // MARK: Index contents

    static func isEnabled(_ index: Index, imageName: String) -> Bool {
        guard let shared = index["AllSpacesAndDisplays"] as? Index,
              let desktop = shared["Desktop"] as? Index, shows(desktop, imageName) else { return false }
        return (index["Spaces"] as? Index ?? [:]).isEmpty && (index["Displays"] as? Index ?? [:]).isEmpty
    }

    /// The same index with `imageName` as the one wallpaper for all Spaces and displays.
    static func unified(_ index: Index, imageName: String) throws -> Index {
        guard var shared = index["AllSpacesAndDisplays"] as? Index else { throw StoreError.unreadable }
        guard let desktop = desktopRecord(in: index, imageName: imageName) else { throw StoreError.imageNotFound }
        shared["Desktop"] = desktop
        // "individual": the screen saver ("Idle") stays separate from the wallpaper.
        shared["Type"] = "individual"
        var result = index
        result["AllSpacesAndDisplays"] = shared
        result["Spaces"] = Index()
        result["Displays"] = Index()
        return result
    }

    /// Searches every level of the index for a desktop record that shows `imageName`.
    static func desktopRecord(in node: Index, imageName: String) -> Index? {
        if let desktop = node["Desktop"] as? Index, shows(desktop, imageName) { return desktop }
        // "SystemDefault" can still name this file from an earlier change.
        for (key, value) in node where key != "SystemDefault" {
            if let child = value as? Index, let found = desktopRecord(in: child, imageName: imageName) { return found }
        }
        return nil
    }

    /// File names of every wallpaper image saved for any Space or display; nil if unreadable.
    static func imageNamesInUse() -> Set<String>? {
        guard let index = try? read() else { return nil }
        return imageNames(in: index)
    }

    static func imageNames(in node: Index) -> Set<String> {
        var names = Set<String>()
        if let desktop = node["Desktop"] as? Index, let name = imageName(of: desktop) { names.insert(name) }
        for case let child as Index in node.values { names.formUnion(imageNames(in: child)) }
        return names
    }

    private static func shows(_ desktop: Index, _ name: String) -> Bool { imageName(of: desktop) == name }

    private static func imageName(of desktop: Index) -> String? {
        guard let url = (configuration(of: desktop)?["url"] as? Index)?["relative"] as? String else { return nil }
        return URL(string: url)?.lastPathComponent
    }

    private static func configuration(of desktop: Index) -> Index? {
        guard let choices = (desktop["Content"] as? Index)?["Choices"] as? [Index],
              let data = choices.first?["Configuration"] as? Data else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? Index
    }

    // MARK: System

    private static func read() throws -> Index {
        let data = try Data(contentsOf: indexURL)
        guard let index = try PropertyListSerialization.propertyList(from: data, format: nil) as? Index
        else { throw StoreError.unreadable }
        return index
    }

    private static func restartAgent() throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        task.arguments = ["-u", NSUserName(), "WallpaperAgent"]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw StoreError.restartFailed(task.terminationStatus) }
    }

    private static func poll(seconds: Double, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > deadline { return false }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return true
    }
}
