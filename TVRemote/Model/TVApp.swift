/// An app on the TV (Netflix, YouTube, …).
struct TVApp: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// Samsung only: how the app is launched.
    var actionType: String = "DEEP_LINK"

    /// Quick-launch apps with their usual IDs. When the TV reports its installed apps,
    /// the IDs are taken from there instead (matched by name).
    static func favorites(for brand: TVBrand) -> [TVApp] {
        switch brand {
        case .samsung: return samsungFavorites
        case .lg: return lgFavorites
        }
    }

    private static let samsungFavorites: [TVApp] = [
        TVApp(id: "3201907018807", name: "Netflix"),
        TVApp(id: "111299001912", name: "YouTube"),
        TVApp(id: "3201910019365", name: "Prime Video"),
        TVApp(id: "3201901017640", name: "Disney+"),
        TVApp(id: "3201807016597", name: "Apple TV"),
        TVApp(id: "3201606009684", name: "Spotify"),
    ]

    private static let lgFavorites: [TVApp] = [
        TVApp(id: "netflix", name: "Netflix"),
        TVApp(id: "youtube.leanback.v4", name: "YouTube"),
        TVApp(id: "amazon", name: "Prime Video"),
        TVApp(id: "com.disney.disneyplus-prod", name: "Disney+"),
        TVApp(id: "com.apple.appletv", name: "Apple TV"),
        TVApp(id: "spotify-beehive", name: "Spotify"),
    ]
}

extension TVApp {
    /// Samsung: one entry of the `ed.installedApp.get` response.
    init?(samsungJSON json: [String: Any]) {
        guard let id = json["appId"] as? String, let name = json["name"] as? String else { return nil }
        let type = (json["app_type"] as? Int) ?? 2
        self.init(id: id, name: name, actionType: type == 4 ? "NATIVE_LAUNCH" : "DEEP_LINK")
    }
}

/// An input on the TV (HDMI 1, HDMI 2, …).
struct TVInput: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    var isConnected: Bool = true
}
