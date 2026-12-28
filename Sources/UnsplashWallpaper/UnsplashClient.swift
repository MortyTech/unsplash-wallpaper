import Foundation

struct UnsplashPhoto: Codable {
    let id: String
    /// Size of the original; nil in photos saved by older versions.
    var width: Int?
    var height: Int?
    let urls: URLs
    let links: Links
    let user: User

    struct URLs: Codable { let raw: String }
    struct Links: Codable { let html: String; let download_location: String }
    struct User: Codable { let name: String }
}

enum UnsplashError: LocalizedError {
    case missingKey
    case badURL
    case http(Int)
    case photoUnavailable

    var errorDescription: String? {
        switch self {
        case .missingKey: return "Unsplash Access Key is not set"
        case .badURL: return "Invalid image URL"
        case .photoUnavailable: return "This photo is no longer on Unsplash"
        case .http(401): return "Invalid Unsplash Access Key"
        case .http(403): return "Unsplash rate limit reached, try later"
        case .http(404): return "No photo found for this category"
        case .http(let code): return "Unsplash error (HTTP \(code))"
        }
    }
}

struct UnsplashClient {
    let accessKey: String

    /// No disk or memory cache: nothing downloaded is kept by URLSession.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    func randomPhoto(query: String?) async throws -> UnsplashPhoto {
        var c = URLComponents(string: "https://api.unsplash.com/photos/random")!
        var items = [
            URLQueryItem(name: "orientation", value: "landscape"),
            URLQueryItem(name: "content_filter", value: "high"),
        ]
        if let query, !query.isEmpty { items.append(URLQueryItem(name: "query", value: query)) }
        c.queryItems = items
        let data = try await apiGet(c.url!)
        return try JSONDecoder().decode(UnsplashPhoto.self, from: data)
    }

    /// A random photo large enough for the screens, or the largest of a few tries.
    func randomPhoto(query: String?, covering screens: [CGSize], tries: Int = 3) async throws -> UnsplashPhoto {
        var best = try await randomPhoto(query: query)
        for _ in 1..<max(1, tries) where PhotoSize.coverage(of: best, screens: screens) < 1 {
            guard let other = try? await randomPhoto(query: query) else { break }
            if PhotoSize.coverage(of: other, screens: screens) > PhotoSize.coverage(of: best, screens: screens) { best = other }
        }
        return best
    }

    /// Required by the Unsplash API guidelines whenever a photo is used.
    func trackDownload(_ photo: UnsplashPhoto) async {
        guard let url = URL(string: photo.links.download_location) else { return }
        _ = try? await apiGet(url)
    }

    func downloadImage(_ photo: UnsplashPhoto, width: Int) async throws -> Data {
        guard var c = URLComponents(string: photo.urls.raw) else { throw UnsplashError.badURL }
        c.queryItems = (c.queryItems ?? []) + [
            URLQueryItem(name: "w", value: String(width)),
            URLQueryItem(name: "q", value: "85"),
            URLQueryItem(name: "fm", value: "jpg"),
            URLQueryItem(name: "fit", value: "max"),
        ]
        guard let url = c.url else { throw UnsplashError.badURL }
        let (data, response) = try await Self.session.data(from: url)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 || code == 410 { throw UnsplashError.photoUnavailable }
        guard (200..<300).contains(code) else { throw UnsplashError.http(code) }
        return data
    }

    private func apiGet(_ url: URL) async throws -> Data {
        guard !accessKey.isEmpty else { throw UnsplashError.missingKey }
        var request = URLRequest(url: url)
        request.setValue("Client-ID \(accessKey)", forHTTPHeaderField: "Authorization")
        request.setValue("v1", forHTTPHeaderField: "Accept-Version")
        let (data, response) = try await Self.session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw UnsplashError.http(code) }
        return data
    }
}
