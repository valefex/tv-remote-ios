import Foundation

/// Samsung Tizen (2016 and later).
/// Newer models: `wss://<ip>:8002` with a token. Older ones: `ws://<ip>:8001`.
@MainActor
final class SamsungDriver: TVDriver {
    weak var delegate: (any TVDriverDelegate)?

    /// Name shown in the TV's "Allow?" prompt.
    /// (Its length is a multiple of 3, so the Base64 has no "=" padding, which keeps the URL clean.)
    static let clientName = "TV Remote"
    /// Name used by the first app version. TVs paired back then keep getting it so they don't ask again.
    static let legacyClientName = "Fernbedienungs-App"

    /// The name to pair with this TV.
    static func clientName(for device: TVDevice) -> String {
        if let stored = Storage.clientName(for: device.id) { return stored }
        if Storage.token(for: device.id) != nil { return legacyClientName }
        return clientName
    }

    private let device: TVDevice
    private let name: String
    private var socket: WebSocket?
    private var isReady = false

    init(device: TVDevice) {
        self.device = device
        self.name = Self.clientName(for: device)
    }

    // MARK: - Connection

    func connect() {
        disconnect()
        guard let url = socketURL() else {
            delegate?.driver(self, didFail: .unreachable)
            return
        }
        let socket = WebSocket(url: url)
        socket.onOpen = { [weak self] in self?.opened() }
        socket.onText = { [weak self] text in self?.handle(text) }
        socket.onClose = { [weak self] in self?.closed() }
        self.socket = socket
        socket.start(timeout: 6)
    }

    func disconnect() {
        socket?.close()
        socket = nil
        isReady = false
    }

    private func socketURL() -> URL? {
        var components = URLComponents()
        components.scheme = device.tokenAuth ? "wss" : "ws"
        components.host = device.host
        components.port = device.tokenAuth ? 8002 : 8001
        components.path = "/api/v2/channels/samsung.remote.control"
        var query = [URLQueryItem(name: "name", value: Data(name.utf8).base64EncodedString())]
        if device.tokenAuth, let token = Storage.token(for: device.id) {
            query.append(URLQueryItem(name: "token", value: token))
        }
        components.queryItems = query
        return components.url
    }

    private func opened() {
        // With a valid token the confirmation arrives right away.
        // Otherwise the TV shows its "Allow?" prompt and we wait.
        let current = socket
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard let self, self.socket === current, !self.isReady else { return }
            self.delegate?.driverAwaitingApproval(self)
        }
    }

    private func closed() {
        socket = nil
        isReady = false
        delegate?.driver(self, didFail: .unreachable)
    }

    // MARK: - Commands

    func press(_ key: RemoteKey) {
        guard let code = key.samsungCode else { return }
        send([
            "method": "ms.remote.control",
            "params": ["Cmd": "Click", "DataOfCmd": code, "Option": "false", "TypeOfRemote": "SendRemoteKey"],
        ])
    }

    func sendText(_ text: String) {
        send([
            "method": "ms.remote.control",
            "params": [
                "Cmd": Data(text.utf8).base64EncodedString(),
                "DataOfCmd": "base64",
                "TypeOfRemote": "SendInputString",
            ],
        ])
        send(["method": "ms.remote.control", "params": ["TypeOfRemote": "SendInputEnd"]])
    }

    func launch(_ app: TVApp) {
        send([
            "method": "ms.channel.emit",
            "params": [
                "event": "ed.apps.launch",
                "to": "host",
                "data": ["appId": app.id, "action_type": app.actionType],
            ],
        ])
    }

    /// Samsung has its own source menu for this (KEY_SOURCE).
    func switchInput(_ input: TVInput) {}

    func wakeIfNeeded() {
        let host = device.host
        Task { [weak self] in
            guard await TVDiscovery.powerState(host: host) == "standby" else { return }
            self?.press(.power)
        }
    }

    private func send(_ payload: [String: Any]) {
        guard isReady else { return }
        socket?.send(json: payload)
    }

    // MARK: - Messages from the TV

    private func handle(_ text: String) {
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let event = json["event"] as? String else { return }
        let data = json["data"] as? [String: Any]

        switch event {
        case "ms.channel.connect":
            let token = (data?["token"] as? String) ?? (data?["token"] as? NSNumber)?.stringValue
            if let token { Storage.setToken(token, for: device.id) }
            Storage.setClientName(name, for: device.id)
            isReady = true
            delegate?.driverDidConnect(self)
            send(["method": "ms.channel.emit", "params": ["event": "ed.installedApp.get", "to": "host"]])

        case "ms.channel.unauthorized":
            disconnect()
            delegate?.driver(self, didFail: .denied)

        case "ms.channel.timeOut":
            disconnect()
            delegate?.driver(self, didFail: .approvalTimeout)

        case "ed.installedApp.get":
            guard let list = data?["data"] as? [[String: Any]] else { return }
            let apps = list.compactMap(TVApp.init(samsungJSON:))
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            delegate?.driver(self, didUpdateApps: apps)

        case "ms.remote.imeStart":
            delegate?.driver(self, keyboardOpen: true)

        case "ms.remote.imeEnd", "ms.remote.imeDone":
            delegate?.driver(self, keyboardOpen: false)

        default:
            break
        }
    }
}
