import Foundation

/// Remembers all paired TVs, the current one and their access keys,
/// so a TV doesn't ask "Allow?" every time the app starts.
enum Storage {
    private static var defaults: UserDefaults { .standard }

    static var history: [TVDevice] {
        get {
            guard let data = defaults.data(forKey: "history") else { return [] }
            return (try? JSONDecoder().decode([TVDevice].self, from: data)) ?? []
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "history")
        }
    }

    static var currentDeviceID: String? {
        get { defaults.string(forKey: "currentDeviceID") }
        set {
            if let newValue {
                defaults.set(newValue, forKey: "currentDeviceID")
            } else {
                defaults.removeObject(forKey: "currentDeviceID")
            }
        }
    }

    /// The first app version stored a single TV under "device".
    static func migrateIfNeeded() {
        guard let data = defaults.data(forKey: "device") else { return }
        if let old = try? JSONDecoder().decode(TVDevice.self, from: data) {
            var list = history
            if !list.contains(where: { $0.id == old.id }) { list.append(old) }
            history = list
            if currentDeviceID == nil { currentDeviceID = old.id }
        }
        defaults.removeObject(forKey: "device")
    }

    // MARK: - Access keys (Samsung token, LG client key)

    static func token(for deviceID: String) -> String? {
        defaults.string(forKey: "token." + deviceID)
    }

    static func setToken(_ token: String, for deviceID: String) {
        defaults.set(token, forKey: "token." + deviceID)
    }

    static func removeToken(for deviceID: String) {
        defaults.removeObject(forKey: "token." + deviceID)
        defaults.removeObject(forKey: "clientName." + deviceID)
    }

    // MARK: - Samsung: name the app paired with

    static func clientName(for deviceID: String) -> String? {
        defaults.string(forKey: "clientName." + deviceID)
    }

    static func setClientName(_ name: String, for deviceID: String) {
        defaults.set(name, forKey: "clientName." + deviceID)
    }
}
