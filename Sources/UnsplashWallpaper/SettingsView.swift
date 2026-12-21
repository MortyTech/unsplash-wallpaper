import SwiftUI
import ServiceManagement

enum SettingsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(prefs: .shared, manager: .shared))
            let w = NSWindow(contentViewController: host)
            w.title = "Unsplash Wallpaper Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var manager: WallpaperManager
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    private let columns = [GridItem(.flexible(), alignment: .leading),
                           GridItem(.flexible(), alignment: .leading),
                           GridItem(.flexible(), alignment: .leading)]

    var body: some View {
        Form {
            Section("Unsplash") {
                TextField("Access Key", text: $prefs.accessKey)
                Link("Get a free Access Key at unsplash.com/developers",
                     destination: URL(string: "https://unsplash.com/oauth/applications")!)
                    .font(.caption)
            }

            Section("Categories (one is picked at random each time)") {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                    ForEach(Catalog.categories) { category in
                        Toggle(category.name, isOn: binding(for: category))
                            .toggleStyle(.checkbox)
                    }
                }
                TextField("Custom keywords, comma separated", text: $prefs.customQuery,
                          prompt: Text("e.g. iceland, sunset, tokyo"))
            }

            Section("Schedule") {
                Picker("On power adapter", selection: $prefs.acInterval) {
                    ForEach(RefreshInterval.allCases) { Text($0.label).tag($0) }
                }
                Picker("On battery", selection: $prefs.batteryInterval) {
                    ForEach(RefreshInterval.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Pause in Low Power Mode", isOn: $prefs.pauseInLowPowerMode)
            }

            Section("General") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { enabled in setLaunchAtLogin(enabled) }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
                Toggle("Show on All Spaces", isOn: $prefs.showOnAllSpaces)
                Text("Runs the shortcut \"\(WallpaperManager.allSpacesShortcut)\" after each change. Create it in Shortcuts with the action \"Set Show wallpaper on all Spaces\" turned on.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text(manager.statusText).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Change Wallpaper Now") { manager.refreshNow() }
                        .disabled(manager.isLoading || prefs.accessKey.isEmpty)
                }
                LabeledContent("Version", value: appVersion)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func binding(for category: WallpaperCategory) -> Binding<Bool> {
        Binding(
            get: { prefs.selectedCategories.contains(category.id) },
            set: { on in
                if on { prefs.selectedCategories.insert(category.id) }
                else { prefs.selectedCategories.remove(category.id) }
            }
        )
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Could not change login item: \(error.localizedDescription)"
        }
    }
}
