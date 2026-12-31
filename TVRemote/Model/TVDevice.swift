import Foundation

enum TVBrand: String, Codable, Sendable {
    case samsung
    case lg

    var displayName: String {
        switch self {
        case .samsung: return "Samsung"
        case .lg: return "LG"
        }
    }
}

/// A TV on the local network.
struct TVDevice: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var host: String
    var model: String?
    var mac: String?
    /// Samsung: newer models (roughly 2018 and later) require TLS and a token on port 8002.
    var tokenAuth: Bool
    /// Missing in entries saved by the first app version, which only supported Samsung.
    var brand: TVBrand? = nil
    var lastUsed: Date? = nil

    var kind: TVBrand { brand ?? .samsung }

    var displayName: String {
        name.replacingOccurrences(of: "[TV] ", with: "")
            .replacingOccurrences(of: "[LG] ", with: "")
    }
}

extension TVDevice {
    /// Names an LG TV has until it reports its model (the second one is from an earlier app version).
    static let lgPlaceholderNames: Set<String> = ["LG TV", "LG-Fernseher"]

    /// Samsung: parses the response of `http://<ip>:8001/api/v2/`.
    init?(host: String, json: [String: Any]) {
        guard let device = json["device"] as? [String: Any] else { return nil }
        self.init(
            id: (device["id"] as? String) ?? (json["id"] as? String) ?? host,
            name: (device["name"] as? String) ?? (json["name"] as? String) ?? "Samsung TV",
            host: host,
            model: device["modelName"] as? String,
            mac: device["wifiMac"] as? String,
            tokenAuth: (device["TokenAuthSupport"] as? String) == "true",
            brand: .samsung
        )
    }

    /// LG webOS: name and model are only known after pairing.
    init(lgHost host: String, uuid: String?) {
        self.init(
            id: "lg-" + (uuid?.isEmpty == false ? uuid! : host),
            name: "LG TV",
            host: host,
            tokenAuth: false,
            brand: .lg
        )
    }
}
