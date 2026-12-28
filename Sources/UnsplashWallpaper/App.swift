import SwiftUI

@main
struct UnsplashWallpaperApp: App {
    @ObservedObject private var manager = WallpaperManager.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent(manager: manager, power: manager.power, prefs: manager.prefs)
        } label: {
            Image(nsImage: MenuBarIcon.image)
        }
    }
}

struct MenuContent: View {
    @ObservedObject var manager: WallpaperManager
    @ObservedObject var power: PowerMonitor
    @ObservedObject var prefs: Preferences

    var body: some View {
        if let photo = manager.currentPhoto {
            Button("Photo by \(photo.user.name) on Unsplash") {
                let utm = "?utm_source=unsplash_wallpaper_mac&utm_medium=referral"
                if let url = URL(string: photo.links.html + utm) { NSWorkspace.shared.open(url) }
            }
        }
        Text(manager.statusText)
        Divider()
        Button(manager.isLoading ? "Loading…" : "Next Wallpaper") { manager.refreshNow() }
            .keyboardShortcut("n")
            .disabled(manager.isLoading || prefs.accessKey.isEmpty)
        Button("Previous Wallpaper") { manager.showPrevious() }
            .keyboardShortcut("b")
            .disabled(manager.isLoading || manager.previousPhoto == nil)
        if let photo = manager.currentPhoto {
            Button(manager.favorites.contains(photo) ? "Remove from Favorites" : "Add to Favorites") {
                manager.toggleFavorite()
            }
            .keyboardShortcut("d")
            .disabled(manager.isLoading)
        }
        if !manager.favorites.photos.isEmpty {
            Menu("Favorites") {
                ForEach(manager.favorites.photos, id: \.id) { photo in
                    Button { manager.show(photo) } label: {
                        if let image = manager.favorites.thumbnail(of: photo) { Image(nsImage: image) }
                        Text("Photo by \(photo.user.name)")
                    }
                }
            }
            .disabled(manager.isLoading)
        }
        if manager.isPausedByUser {
            Button("Resume") { manager.resume() }.keyboardShortcut("p")
        } else {
            Button("Pause") { manager.pause() }.keyboardShortcut("p")
        }
        Text(power.onBattery
             ? "On battery · \(prefs.batteryInterval.label)"
             : "On power adapter · \(prefs.acInterval.label)")
        Toggle("Show on All Spaces", isOn: $prefs.showOnAllSpaces)
        if let error = manager.allSpacesError { Text("Show on All Spaces: \(error)") }
        Divider()
        Button("Settings…") { SettingsWindow.show() }.keyboardShortcut(",")
        Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
        Divider()
        Text("Version \(appVersion)")
    }
}

let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
