import AppKit
import Combine

final class WallpaperManager: ObservableObject {
    static let shared = WallpaperManager()

    let prefs = Preferences.shared
    let power = PowerMonitor()

    @Published private(set) var currentPhoto: UnsplashPhoto?
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastChange: Date?

    private var retryAfter: Date?
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private let defaults = UserDefaults.standard

    private init() {
        lastChange = defaults.object(forKey: "lastChange") as? Date
        if let data = defaults.data(forKey: "currentPhoto") {
            currentPhoto = try? JSONDecoder().decode(UnsplashPhoto.self, from: data)
        }

        // Check once a minute whether a change is due; this also copes with sleep and power changes.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.tick() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.tick() }
        // macOS sets a wallpaper only on the Space each screen shows, so apply it to other
        // Spaces when they become active.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.applyToActiveSpace() }
        power.$onBattery.dropFirst().removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.tick() }
            .store(in: &cancellables)

        // Relay nested objects' changes so the menu redraws.
        power.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        prefs.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)

        DispatchQueue.main.async { [weak self] in self?.tick() }
    }

    var activeInterval: RefreshInterval { power.onBattery ? prefs.batteryInterval : prefs.acInterval }

    var isPaused: Bool {
        activeInterval == .paused || (prefs.pauseInLowPowerMode && power.lowPowerMode)
    }

    var statusText: String {
        if prefs.accessKey.isEmpty { return "Set your Unsplash Access Key in Settings" }
        if let lastError { return "Error: \(lastError)" }
        if isPaused { return power.lowPowerMode && prefs.pauseInLowPowerMode ? "Paused (Low Power Mode)" : "Paused" }
        guard let lastChange else { return "No wallpaper yet" }
        let next = lastChange.addingTimeInterval(Double(activeInterval.rawValue * 60))
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = Calendar.current.isDateInToday(next) ? .none : .short
        return "Next change: \(f.string(from: max(next, Date())))"
    }

    func tick() {
        guard !isLoading, !isPaused, !prefs.accessKey.isEmpty else { return }
        if let retryAfter, retryAfter > Date() { return }
        let due = lastChange.map { Date().timeIntervalSince($0) >= Double(activeInterval.rawValue * 60) } ?? true
        if due { refreshNow() }
    }

    func refreshNow() {
        guard !isLoading else { return }
        isLoading = true
        lastError = nil
        let client = UnsplashClient(accessKey: prefs.accessKey)
        let query = prefs.queries.randomElement()
        let width = Self.targetWidth()

        Task {
            do {
                let photo = try await client.randomPhoto(query: query)
                let data = try await client.downloadImage(photo, width: width)
                await client.trackDownload(photo)
                try await MainActor.run { try self.apply(photo: photo, data: data) }
            } catch {
                await MainActor.run {
                    self.lastError = error.localizedDescription
                    self.retryAfter = Date().addingTimeInterval(5 * 60)
                    self.isLoading = false
                }
            }
        }
    }

    // Runs on the main thread.
    private func apply(photo: UnsplashPhoto, data: Data) throws {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("UnsplashWallpaper", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // A new file name each time: macOS caches the rendered wallpaper by path, so a reused
        // path keeps showing the old image.
        let file = dir.appendingPathComponent("wallpaper-\(photo.id)-\(Int(Date().timeIntervalSince1970)).jpg")
        try data.write(to: file, options: .atomic)

        try setWallpaper(file)
        defaults.set(file.path, forKey: "currentFile")
        Self.pruneRecents(keeping: file)

        // Remove downloaded wallpapers older than one day, never the current one.
        let cutoff = Date().addingTimeInterval(-24 * 60 * 60)
        let old = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for url in old where url.lastPathComponent != file.lastPathComponent {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified < cutoff {
                try? FileManager.default.removeItem(at: url)
            }
        }

        currentPhoto = photo
        lastChange = Date()
        retryAfter = nil
        isLoading = false
        defaults.set(lastChange, forKey: "lastChange")
        defaults.set(try? JSONEncoder().encode(photo), forKey: "currentPhoto")
    }

    private func setWallpaper(_ file: URL, onlyIfDifferent: Bool = false) throws {
        for screen in NSScreen.screens {
            if onlyIfDifferent, NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL == file.standardizedFileURL {
                continue
            }
            try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: true,
            ])
        }
    }

    private func applyToActiveSpace() {
        guard let path = defaults.string(forKey: "currentFile"),
              FileManager.default.fileExists(atPath: path) else { return }
        try? setWallpaper(URL(fileURLWithPath: path), onlyIfDifferent: true)
    }

    // Each new file adds an entry (and a cached copy) to the recents list in Wallpaper settings.
    // Drop this app's older entries so the list does not grow.
    private static func pruneRecents(keeping file: URL) {
        let domain = (NSHomeDirectory() + "/Library/Containers/com.apple.wallpaper.extension.image"
            + "/Data/Library/Preferences/com.apple.wallpaper.extension.image") as CFString
        let key = "ChoiceRequests.ImageFiles" as CFString
        guard let items = CFPreferencesCopyAppValue(key, domain) as? [Data] else { return }
        var kept: [Data] = []
        for item in items {
            guard let entry = try? PropertyListSerialization.propertyList(from: item, format: nil) as? [String: Any],
                  let original = (entry["originalURL"] as? [String: Any])?["relative"] as? String,
                  original.contains("/UnsplashWallpaper/"),
                  !original.hasSuffix(file.lastPathComponent)
            else { kept.append(item); continue }
            if let copy = (entry["copyURL"] as? [String: Any])?["relative"] as? String, let url = URL(string: copy) {
                try? FileManager.default.removeItem(at: url)
            }
        }
        guard kept.count != items.count else { return }
        CFPreferencesSetAppValue(key, kept as CFArray, domain)
        CFPreferencesAppSynchronize(domain)
    }

    private static func targetWidth() -> Int {
        let widest = NSScreen.screens.map { $0.frame.width * $0.backingScaleFactor }.max() ?? 2560
        return min(Int(widest), 6000)
    }
}
