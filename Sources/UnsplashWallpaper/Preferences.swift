import Foundation

struct WallpaperCategory: Identifiable, Hashable {
    let id: String   // search query sent to Unsplash
    let name: String
}

enum Catalog {
    static let categories: [WallpaperCategory] = [
        ("nature", "Nature"), ("landscape", "Landscape"), ("mountains", "Mountains"),
        ("ocean", "Ocean"), ("forest", "Forest"), ("desert", "Desert"),
        ("winter", "Winter"), ("flowers", "Flowers"), ("animals", "Animals"),
        ("space", "Space"), ("night sky", "Night Sky"), ("city", "City"),
        ("architecture", "Architecture"), ("travel", "Travel"), ("cars", "Cars"),
        ("minimal", "Minimal"), ("abstract", "Abstract"), ("texture", "Textures"),
    ].map { WallpaperCategory(id: $0.0, name: $0.1) }
}

enum RefreshInterval: Int, CaseIterable, Identifiable {
    case paused = 0, m15 = 15, m30 = 30, h1 = 60, h3 = 180, h6 = 360, h12 = 720, daily = 1440

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .paused: return "Paused"
        case .m15: return "Every 15 minutes"
        case .m30: return "Every 30 minutes"
        case .h1: return "Every hour"
        case .h3: return "Every 3 hours"
        case .h6: return "Every 6 hours"
        case .h12: return "Every 12 hours"
        case .daily: return "Once a day"
        }
    }
}

final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let d = UserDefaults.standard

    @Published var accessKey: String { didSet { d.set(accessKey, forKey: "accessKey") } }
    @Published var selectedCategories: Set<String> { didSet { d.set(Array(selectedCategories), forKey: "categories") } }
    @Published var customQuery: String { didSet { d.set(customQuery, forKey: "customQuery") } }
    @Published var acInterval: RefreshInterval { didSet { d.set(acInterval.rawValue, forKey: "acInterval") } }
    @Published var batteryInterval: RefreshInterval { didSet { d.set(batteryInterval.rawValue, forKey: "batteryInterval") } }
    @Published var pauseInLowPowerMode: Bool { didSet { d.set(pauseInLowPowerMode, forKey: "pauseInLowPowerMode") } }
    /// How many downloaded wallpaper files stay on disk, including the current one.
    @Published var filesToKeep: Int { didSet { d.set(filesToKeep, forKey: "filesToKeep") } }
    static let filesToKeepOptions = [1, 3, 5, 10, 20, 50]
    @Published var paused: Bool { didSet { d.set(paused, forKey: "paused") } }
    @Published var showOnAllSpaces: Bool { didSet { d.set(showOnAllSpaces, forKey: "showOnAllSpaces") } }

    private init() {
        accessKey = d.string(forKey: "accessKey") ?? ""
        selectedCategories = Set(d.stringArray(forKey: "categories") ?? ["nature"])
        customQuery = d.string(forKey: "customQuery") ?? ""
        acInterval = RefreshInterval(rawValue: d.object(forKey: "acInterval") as? Int ?? 60) ?? .h1
        batteryInterval = RefreshInterval(rawValue: d.object(forKey: "batteryInterval") as? Int ?? 360) ?? .h6
        pauseInLowPowerMode = d.object(forKey: "pauseInLowPowerMode") as? Bool ?? true
        let keep = d.integer(forKey: "filesToKeep")
        filesToKeep = Self.filesToKeepOptions.contains(keep) ? keep : 10
        paused = d.bool(forKey: "paused")
        showOnAllSpaces = d.object(forKey: "showOnAllSpaces") as? Bool ?? true
    }

    /// All search queries to pick from: checked categories plus comma-separated custom keywords.
    var queries: [String] {
        let custom = customQuery.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return Array(selectedCategories) + custom
    }
}
