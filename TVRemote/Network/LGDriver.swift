import Foundation

/// LG webOS (2014 and later), "SSAP" protocol.
///
/// - Main connection: `wss://<ip>:3001` (older firmware: `ws://<ip>:3000`) for requests such as
///   launching apps, powering off, switching inputs and typing text.
/// - Pointer input socket: a second connection that takes button presses like the physical remote.
@MainActor
final class LGDriver: TVDriver {
    weak var delegate: (any TVDriverDelegate)?

    private let device: TVDevice
    private var socket: WebSocket?
    private var pointer: WebSocket?
    private var isReady = false
    private var requestCounter = 0
    private var callbacks: [String: ([String: Any]?, Bool) -> Void] = [:]

    /// Which port worked last time (per IP, for as long as the app runs).
    private static var prefersLegacyPort: [String: Bool] = [:]

    init(device: TVDevice) {
        self.device = device
    }

    // MARK: - Connection

    func connect() {
        disconnect()
        let legacy = Self.prefersLegacyPort[device.host] ?? false
        open(secure: !legacy, allowFallback: true)
    }

    func disconnect() {
        socket?.close()
        socket = nil
        pointer?.close()
        pointer = nil
        isReady = false
        callbacks = [:]
    }

    /// Tries encrypted first (3001), then unencrypted (3000), or the other way round.
    private func open(secure: Bool, allowFallback: Bool) {
        let address = secure ? "wss://\(device.host):3001/" : "ws://\(device.host):3000/"
        guard let url = URL(string: address) else {
            delegate?.driver(self, didFail: .unreachable)
            return
        }
        let socket = WebSocket(url: url)
        var didOpen = false
        let host = device.host

        socket.onOpen = { [weak self] in
            didOpen = true
            Self.prefersLegacyPort[host] = !secure
            self?.register()
        }
        socket.onText = { [weak self] text in self?.handle(text) }
        socket.onClose = { [weak self] in
            guard let self else { return }
            self.socket = nil
            self.pointer?.close()
            self.pointer = nil
            self.isReady = false
            if !didOpen && allowFallback {
                self.open(secure: !secure, allowFallback: false)
            } else {
                self.delegate?.driver(self, didFail: .unreachable)
            }
        }
        self.socket = socket
        socket.start(timeout: 4)
    }

    private func register() {
        let payload = LGManifest.registration(clientKey: Storage.token(for: device.id))
        socket?.send(json: ["type": "register", "id": "register_0", "payload": payload])
    }

    // MARK: - Commands

    func press(_ key: RemoteKey) {
        guard isReady else { return }
        switch key {
        case .power:
            request("ssap://system/turnOff")
        case .settings:
            // Open the full settings; if that's not allowed, fall back to the quick settings.
            request("ssap://system.launcher/launch", payload: ["id": "com.palm.app.settings"]) { [weak self] _, ok in
                if !ok { self?.button("MENU") }
            }
        default:
            if let name = key.lgButton, pointer?.isOpen == true {
                button(name)
            } else if let uri = key.lgFallbackURI {
                request(uri)
            }
        }
    }

    func sendText(_ text: String) {
        guard isReady else { return }
        request("ssap://com.webos.service.ime/insertText", payload: ["text": text, "replace": 0])
        request("ssap://com.webos.service.ime/sendEnterKey")
    }

    func launch(_ app: TVApp) {
        guard isReady else { return }
        request("ssap://system.launcher/launch", payload: ["id": app.id])
    }

    func switchInput(_ input: TVInput) {
        guard isReady else { return }
        request("ssap://tv/switchInput", payload: ["inputId": input.id])
    }

    /// LG doesn't accept connections in standby, so a working connection means the TV is on.
    func wakeIfNeeded() {}

    private func button(_ name: String) {
        pointer?.send("type:button\nname:\(name)\n\n")
    }

    private func request(
        _ uri: String,
        payload: [String: Any] = [:],
        completion: (([String: Any]?, Bool) -> Void)? = nil
    ) {
        guard let socket else { return }
        requestCounter += 1
        let id = "req_\(requestCounter)"
        if let completion { callbacks[id] = completion }
        socket.send(json: ["id": id, "type": "request", "uri": uri, "payload": payload])
    }

    // MARK: - After pairing

    private func didRegister() {
        isReady = true
        delegate?.driverDidConnect(self)
        requestPointerSocket()

        request("ssap://com.webos.applicationManager/listLaunchPoints") { [weak self] payload, _ in
            guard let self, let list = payload?["launchPoints"] as? [[String: Any]] else { return }
            let apps = list.compactMap { item -> TVApp? in
                guard let id = item["id"] as? String, let title = item["title"] as? String else { return nil }
                return TVApp(id: id, name: title)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            self.delegate?.driver(self, didUpdateApps: apps)
        }

        request("ssap://tv/getExternalInputList") { [weak self] payload, _ in
            guard let self, let list = payload?["devices"] as? [[String: Any]] else { return }
            let inputs = list.compactMap { item -> TVInput? in
                guard let id = item["id"] as? String else { return nil }
                let label = (item["label"] as? String) ?? id
                return TVInput(id: id, name: label, isConnected: (item["connected"] as? Bool) ?? true)
            }
            self.delegate?.driver(self, didUpdateInputs: inputs)
        }

        request("ssap://system/getSystemInfo") { [weak self] payload, _ in
            guard let self, let model = payload?["modelName"] as? String, !model.isEmpty else { return }
            self.delegate?.driver(self) { device in
                device.model = model
                if TVDevice.lgPlaceholderNames.contains(device.name) { device.name = "LG \(model)" }
            }
        }

        request("ssap://com.webos.service.connectionmanager/getinfo") { [weak self] payload, _ in
            guard let self else { return }
            let wired = payload?["wiredInfo"] as? [String: Any]
            let wifi = payload?["wifiInfo"] as? [String: Any]
            // Use the MAC of the interface the TV is reachable on right now.
            let host = self.device.host
            let active = [wired, wifi].compactMap { $0 }.first { ($0["ipAddress"] as? String) == host }
            guard let mac = (active ?? wired ?? wifi)?["macAddress"] as? String else { return }
            self.delegate?.driver(self) { $0.mac = mac }
        }
    }

    private func requestPointerSocket() {
        request("ssap://com.webos.service.networkinput/getPointerInputSocket") { [weak self] payload, _ in
            guard let path = payload?["socketPath"] as? String else { return }
            self?.openPointer(path)
        }
    }

    private func openPointer(_ path: String) {
        guard let url = URL(string: path) else { return }
        pointer?.close()
        let pointer = WebSocket(url: url)
        pointer.onClose = { [weak self] in
            guard let self, self.isReady else { return }
            self.pointer = nil
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.isReady else { return }
                self.requestPointerSocket()
            }
        }
        self.pointer = pointer
        pointer.start(timeout: 5)
    }

    // MARK: - Messages from the TV

    private func handle(_ text: String) {
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return }
        let type = json["type"] as? String
        let id = json["id"] as? String
        let payload = json["payload"] as? [String: Any]

        if id == "register_0" {
            switch type {
            case "registered":
                if let key = payload?["client-key"] as? String {
                    Storage.setToken(key, for: device.id)
                }
                didRegister()
            case "response":
                if (payload?["pairingType"] as? String) == "PROMPT" {
                    delegate?.driverAwaitingApproval(self)
                }
            case "error":
                let message = ((json["error"] as? String) ?? "").lowercased()
                disconnect()
                let timedOut = message.contains("timeout") || message.contains("cancel")
                delegate?.driver(self, didFail: timedOut ? .approvalTimeout : .denied)
            default:
                break
            }
            return
        }

        guard let id, let callback = callbacks.removeValue(forKey: id) else { return }
        let ok = type == "response" && ((payload?["returnValue"] as? Bool) ?? true)
        callback(payload, ok)
    }
}
