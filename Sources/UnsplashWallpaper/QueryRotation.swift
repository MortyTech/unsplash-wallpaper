import Foundation

/// Goes through the selected categories in random order, each once per round, so none repeats
/// until all have had a turn. Saved, so a relaunch does not start over.
struct QueryRotation: Codable, Equatable {
    private var round: Set<String> = []
    private var remaining: [String] = []
    private var last: String?

    mutating func next(from queries: [String]) -> String? {
        let selected = Set(queries)
        guard !selected.isEmpty else { return nil }
        if remaining.isEmpty || round != selected {
            round = selected
            remaining = selected.shuffled()
            // Not the same category twice in a row across two rounds.
            if remaining.count > 1, remaining.first == last { remaining.append(remaining.removeFirst()) }
        }
        last = remaining.removeFirst()
        return last
    }

    private static let key = "queryRotation"

    static func nextSaved(from queries: [String], defaults: UserDefaults = .standard) -> String? {
        var rotation = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
        let query = rotation.next(from: queries)
        defaults.set(try? JSONEncoder().encode(rotation), forKey: key)
        return query
    }
}
