import AppKit
import Combine

final class WallpaperManager: ObservableObject {
    static let shared = WallpaperManager()

    let prefs = Preferences.shared
    let power = PowerMonitor()
    let favorites = Favorites()

    @Published private(set) var currentPhoto: UnsplashPhoto?
    /// Only the details of the one photo before the current one; its file may already be deleted.
    @Published private(set) var previousPhoto: UnsplashPhoto?
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastChange: Date?
    @Published private(set) var allSpacesError: String?

    private var retryAfter: Date?
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private let defaults = UserDefaults.standard

    private init() {
        lastChange = defaults.object(forKey: "lastChange") as? Date
        if let data = defaults.data(forKey: "currentPhoto") {
            currentPhoto = try? JSONDecoder().decode(UnsplashPhoto.self, from: data)
        }
        if let data = defaults.data(forKey: "previousPhoto") {
            previousPhoto = try? JSONDecoder().decode(UnsplashPhoto.self, from: data)
        }

        // Check once a minute whether a change is due; this also copes with sleep and power changes.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.tick() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.tick() }
        power.$onBattery.dropFirst().removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.tick() }
            .store(in: &cancellables)

        prefs.$showOnAllSpaces.dropFirst().removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in self?.showOnAllSpacesChanged(to: on) }
            .store(in: &cancellables)

        prefs.$filesToKeep.dropFirst().removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { ImageFiles.cleanUp(limit: $0) }
            .store(in: &cancellables)

        // Relay nested objects' changes so the menu redraws.
        power.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        favorites.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        prefs.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.tick()
            // A change that has just started turns the switch on itself.
            guard !self.isLoading else { return }
            // Turn the switch back on if it is off for a photo this app set earlier.
            if self.prefs.showOnAllSpaces, !ImageFiles.shared.contains(where: AllSpacesStore.isShowing),
               let file = Self.currentImage(), file.path.contains("/UnsplashWallpaper/") {
                self.enableShowOnAllSpaces(file)
            } else {
                ImageFiles.cleanUp(limit: self.prefs.filesToKeep)
            }
        }
    }

    var activeInterval: RefreshInterval { power.onBattery ? prefs.batteryInterval : prefs.acInterval }

    /// Paused by the user, from the menu or by the schedule; Low Power Mode is not included.
    var isPausedByUser: Bool { prefs.paused || activeInterval == .paused }

    var isPaused: Bool {
        prefs.paused || activeInterval == .paused || (prefs.pauseInLowPowerMode && power.lowPowerMode)
    }

    var statusText: String {
        if prefs.accessKey.isEmpty { return "Set your Unsplash Access Key in Settings" }
        if let lastError { return "Error: \(lastError)" }
        if isPaused { return !isPausedByUser ? "Paused (Low Power Mode)" : "Paused" }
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
        let query = QueryRotation.nextSaved(from: prefs.queries)
        let screens = PhotoSize.screens()

        Task {
            do {
                let photo = try await client.randomPhoto(query: query, covering: screens)
                let data = try await client.downloadImage(
                    photo, width: PhotoSize.width(for: photo, screens: screens))
                await client.trackDownload(photo)
                Log.write("Downloaded \(photo.id) for \"\(query ?? "any")\"")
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

    /// Goes back to the photo before this one. The two swap places, so a second call returns here.
    func showPrevious() {
        if let previousPhoto { show(previousPhoto) }
    }

    /// Shows a photo seen before, from its saved image if there is one.
    func show(_ photo: UnsplashPhoto) {
        guard !isLoading else { return }
        isLoading = true
        lastError = nil
        let client = UnsplashClient(accessKey: prefs.accessKey)
        let width = PhotoSize.width(for: photo, screens: PhotoSize.screens())
        let saved = favorites.image(of: photo) ?? ImageFiles.data(photoID: photo.id)

        Task {
            do {
                let data: Data
                if let saved {
                    data = saved
                } else {
                    data = try await client.downloadImage(photo, width: width)
                    await client.trackDownload(photo)
                }
                try await MainActor.run { try self.apply(photo: photo, data: data) }
            } catch {
                await MainActor.run {
                    self.lastError = error.localizedDescription
                    self.isLoading = false
                }
            }
        }
    }

    func toggleFavorite() {
        guard let photo = currentPhoto else { return }
        if favorites.contains(photo) {
            favorites.remove(photo)
        } else {
            favorites.add(photo, image: ImageFiles.data(photoID: photo.id))
        }
    }

    // Runs on the main thread.
    private func apply(photo: UnsplashPhoto, data: Data) throws {
        let file = try ImageFiles.save(data, photoID: photo.id)
        if prefs.showOnAllSpaces {
            WallpaperTransition.shared.begin(file) { [weak self] token in
                self?.finish(photo: photo, file: file, transition: token)
            }
        } else {
            finish(photo: photo, file: file, transition: nil)
        }
    }

    private func finish(photo: UnsplashPhoto, file: URL, transition: Int?) {
        isLoading = false
        var shown = file
        do {
            if transition != nil { shown = try ImageFiles.copyToShared(file) }
            try setWallpaper(shown)
        } catch {
            lastError = error.localizedDescription
            retryAfter = Date().addingTimeInterval(5 * 60)
            if let transition { WallpaperTransition.shared.end(transition) }
            return
        }
        Log.write("Set wallpaper \(file.lastPathComponent) on \(NSScreen.screens.count) screen(s)")
        if let transition {
            saveForAllSpaces(shown, transition: transition)  // cleans up when done, once no Space uses an older file
        } else {
            ImageFiles.cleanUp(limit: prefs.filesToKeep, current: file)
        }

        if let currentPhoto, currentPhoto.id != photo.id {
            previousPhoto = currentPhoto
            defaults.set(try? JSONEncoder().encode(currentPhoto), forKey: "previousPhoto")
        }
        currentPhoto = photo
        lastChange = Date()
        retryAfter = nil
        defaults.set(lastChange, forKey: "lastChange")
        defaults.set(try? JSONEncoder().encode(photo), forKey: "currentPhoto")
    }

    private func setWallpaper(_ file: URL) throws {
        for screen in NSScreen.screens {
            try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: true,
            ])
        }
    }

    /// The image the main screen shows now, whoever set it.
    private static func currentImage() -> URL? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen), url.isFileURL else { return nil }
        return url
    }

    /// Turns the switch on for the image already on screen.
    private func enableShowOnAllSpaces(_ file: URL) {
        WallpaperTransition.shared.begin(file) { [weak self] token in
            guard let self else { return }
            var target = file
            // One of this app's photos under its own name: switch to a shared file.
            if file.path.hasPrefix(ImageFiles.directory.path), !ImageFiles.shared.contains(where: { $0.lastPathComponent == file.lastPathComponent }) {
                do {
                    target = try ImageFiles.copyToShared(file)
                    try self.setWallpaper(target)
                } catch {
                    Log.write("Could not switch to a shared wallpaper file: \(error.localizedDescription)")
                }
            }
            self.saveForAllSpaces(target, transition: token)
        }
    }

    private func saveForAllSpaces(_ file: URL, transition: Int) {
        AllSpacesStore.show(file) { [weak self] result in
            switch result {
            case .success:
                self?.allSpacesError = nil
                Log.write("Show on all Spaces is on for \(file.lastPathComponent)")
            case .failure(let error):
                self?.allSpacesError = error.localizedDescription
                Log.write("Show on all Spaces failed: \(error.localizedDescription)")
            }
            WallpaperTransition.shared.end(transition)
            if let self { ImageFiles.cleanUp(limit: self.prefs.filesToKeep) }
        }
    }

    private func showOnAllSpacesChanged(to on: Bool) {
        Log.write("Show on All Spaces turned \(on ? "on" : "off")")
        allSpacesError = nil
        guard let file = Self.currentImage() else { return }
        if on {
            enableShowOnAllSpaces(file)
        } else {
            // Setting the image through NSWorkspace gives Spaces their own record, which turns the switch off.
            do { try setWallpaper(file) } catch { Log.write("Set wallpaper failed: \(error.localizedDescription)") }
        }
    }

    func pause() { prefs.paused = true }

    /// Also restarts a schedule that is itself set to "Paused" for the current power source.
    func resume() {
        prefs.paused = false
        if activeInterval == .paused {
            if power.onBattery { prefs.batteryInterval = .h6 } else { prefs.acInterval = .h1 }
        }
        tick()
    }
}
