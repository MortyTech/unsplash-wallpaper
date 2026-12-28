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

/// "Launch at login" state. An observable object rather than `@State`, which in the macOS 27 SDK is
/// a macro that the Command Line Tools cannot expand.
final class LoginItem: ObservableObject {
    @Published private(set) var enabled = SMAppService.mainApp.status == .enabled
    @Published private(set) var error: String?

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = "Could not change login item: \(error.localizedDescription)"
        }
        enabled = SMAppService.mainApp.status == .enabled
    }
}

/// The key being typed. Nothing reaches the preferences until the user saves.
final class AccessKeyEditor: ObservableObject {
    @Published var draft = ""
    @Published private(set) var isEditing = false

    var cleaned: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    func begin(with key: String) {
        draft = key
        isEditing = true
    }

    func save(to prefs: Preferences) {
        guard !cleaned.isEmpty else { return }
        prefs.accessKey = cleaned
        cancel()
    }

    func cancel() {
        draft = ""
        isEditing = false
    }
}

/// Shows the saved key locked and mostly hidden; the pencil unlocks it, so it cannot change by accident.
struct AccessKeyRow: View {
    @ObservedObject var prefs: Preferences
    @StateObject private var editor = AccessKeyEditor()

    var body: some View {
        if editor.isEditing || prefs.accessKey.isEmpty {
            HStack {
                TextField("Access Key", text: $editor.draft)
                    .onSubmit { editor.save(to: prefs) }
                if editor.isEditing {
                    Button("Cancel") { editor.cancel() }.keyboardShortcut(.cancelAction)
                }
                Button("Save") { editor.save(to: prefs) }.disabled(editor.cleaned.isEmpty)
            }
            .onDisappear { editor.cancel() }
        } else {
            LabeledContent("Access Key") {
                HStack {
                    Text("••••••••" + prefs.accessKey.suffix(4)).foregroundStyle(.secondary)
                    Button { editor.begin(with: prefs.accessKey) } label: { Image(systemName: "pencil") }
                        .buttonStyle(.borderless)
                        .help("Edit Access Key")
                        .accessibilityLabel("Edit Access Key")
                }
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var manager: WallpaperManager
    @StateObject private var login = LoginItem()

    private let columns = [GridItem(.flexible(), alignment: .leading),
                           GridItem(.flexible(), alignment: .leading),
                           GridItem(.flexible(), alignment: .leading)]

    var body: some View {
        Form {
            Section("Unsplash") {
                AccessKeyRow(prefs: prefs)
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
                Picker("Wallpaper files to keep", selection: $prefs.filesToKeep) {
                    ForEach(Preferences.filesToKeepOptions, id: \.self) {
                        Text($0 == 1 ? "Only the current one" : "Last \($0)").tag($0)
                    }
                }
                Toggle("Launch at login", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
                if let loginError = login.error { Text(loginError).font(.caption).foregroundStyle(.red) }
                Toggle("Show on All Spaces", isOn: $prefs.showOnAllSpaces)
                if let error = manager.allSpacesError { Text(error).font(.caption).foregroundStyle(.red) }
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
}
