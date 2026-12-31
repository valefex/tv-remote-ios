import Foundation
import Observation

/// Central controller: current TV, paired TVs, connection status.
/// The protocol itself is spoken by the brand's driver (Samsung or LG).
@MainActor
@Observable
final class TVRemote: TVDriverDelegate {
    enum Status: Equatable {
        case disconnected
        case connecting
        case awaitingApproval
        case connected
        case failed(String)
    }

    private(set) var device: TVDevice?
    /// Every TV that has been paired at some point.
    private(set) var history: [TVDevice] = []
    private(set) var status: Status = .disconnected
    private(set) var installedApps: [TVApp] = []
    private(set) var inputs: [TVInput] = []
    /// Set when the TV denied the connection or the prompt timed out. No automatic retry then.
    private(set) var blockReason: DriverFailure?
    /// True as soon as the TV opens its on-screen keyboard (Samsung).
    var tvKeyboardOpen = false

    @ObservationIgnored private var driver: (any TVDriver)?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var powerOnPending = false

    init() {
        Storage.migrateIfNeeded()
        history = Storage.history
        if let id = Storage.currentDeviceID {
            device = history.first { $0.id == id }
        }
    }

    // MARK: - Display

    var isBlocked: Bool { blockReason != nil }

    var sortedHistory: [TVDevice] {
        history.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
    }

    var statusText: String {
        switch status {
        case .disconnected: return String(localized: "Not connected")
        case .connecting: return String(localized: "Connecting…")
        case .awaitingApproval: return String(localized: "Confirm on your TV")
        case .connected: return String(localized: "Connected")
        case .failed(let message): return message
        }
    }

    /// The name the TV shows in its "Allow?" prompt.
    private var pairingName: String {
        guard let device else { return SamsungDriver.clientName }
        switch device.kind {
        case .samsung: return SamsungDriver.clientName(for: device)
        case .lg: return LGManifest.appName
        }
    }

    var approvalHint: String {
        String(localized: "Your TV shows a prompt for “\(pairingName)”. Choose “Allow”. You only need to do this once.")
    }

    var failureHint: String {
        switch blockReason {
        case .denied where device?.kind == .samsung:
            return String(localized: "On the TV, go to Settings → General → External Device Manager → Device Connection Manager → Device List, allow “\(pairingName)”, then reconnect.")
        case .denied, .approvalTimeout:
            return String(localized: "Tap “Reconnect” and choose “Allow” on the TV.")
        default:
            return String(localized: "Turn on the TV and make sure your iPhone is on the same Wi-Fi. The app keeps trying automatically.")
        }
    }

    /// Quick-launch apps, filtered to what's actually installed (if the TV tells us).
    var favoriteApps: [TVApp] {
        let defaults = TVApp.favorites(for: device?.kind ?? .samsung)
        guard !installedApps.isEmpty else { return defaults }
        return defaults.compactMap { favorite in
            let installed = installedApps.first { $0.id == favorite.id }
                ?? installedApps.first { $0.name.localizedCaseInsensitiveContains(favorite.name) }
            guard let installed else { return nil }
            // Short name for the button ("Spotify" instead of "Spotify - Music and Podcasts")
            return TVApp(id: installed.id, name: favorite.name, actionType: installed.actionType)
        }
    }

    // MARK: - Choosing, switching and removing TVs

    func select(_ tv: TVDevice) {
        var tv = tv
        if let known = history.first(where: { $0.id == tv.id }) {
            tv.lastUsed = known.lastUsed
            tv.mac = tv.mac ?? known.mac
            tv.model = tv.model ?? known.model
            if tv.kind == .lg { tv.name = known.name }
        }
        if tv.id != device?.id {
            installedApps = []
            inputs = []
        }
        device = tv
        Storage.currentDeviceID = tv.id
        upsertHistory(tv)
        retry()
    }

    func forget(_ tv: TVDevice) {
        history.removeAll { $0.id == tv.id }
        Storage.history = history
        Storage.removeToken(for: tv.id)
        guard tv.id == device?.id else { return }
        retryTask?.cancel()
        driver?.disconnect()
        driver = nil
        device = nil
        installedApps = []
        inputs = []
        status = .disconnected
        Storage.currentDeviceID = nil
    }

    /// After a search: update known TVs that got a new IP address.
    func refresh(with found: [TVDevice]) {
        var changed = false
        for tv in found {
            guard let index = history.firstIndex(where: { $0.id == tv.id }),
                  history[index].host != tv.host else { continue }
            history[index].host = tv.host
            changed = true
            if device?.id == tv.id {
                device?.host = tv.host
                if status != .connected { retry() }
            }
        }
        if changed { Storage.history = history }
    }

    func retry() {
        guard device != nil else { return }
        blockReason = nil
        status = .connecting
        reconnect(after: 0)
    }

    private func upsertHistory(_ tv: TVDevice) {
        if let index = history.firstIndex(where: { $0.id == tv.id }) {
            history[index] = tv
        } else {
            history.append(tv)
        }
        Storage.history = history
    }

    // MARK: - App lifecycle

    func appBecameActive() {
        isActive = true
        if status != .connected { retry() }
    }

    func appWentToBackground() {
        isActive = false
        retryTask?.cancel()
        driver?.disconnect()
        driver = nil
        status = .disconnected
    }

    // MARK: - Commands

    func press(_ key: RemoteKey) {
        guard status == .connected, let driver else {
            if key == .power {
                powerOn()
            } else if driver == nil, !isBlocked {
                retry()
            }
            return
        }
        driver.press(key)
    }

    func sendText(_ text: String) {
        guard status == .connected, !text.isEmpty else { return }
        driver?.sendText(text)
    }

    func launch(_ app: TVApp) {
        guard status == .connected else { return }
        driver?.launch(app)
    }

    func switchInput(_ input: TVInput) {
        guard status == .connected else { return }
        driver?.switchInput(input)
    }

    /// The TV is off or in standby: send Wake-on-LAN and connect.
    private func powerOn() {
        guard let device else { return }
        if let mac = device.mac {
            WakeOnLAN.send(mac: mac, host: device.host)
        }
        powerOnPending = true
        retry()
    }

    // MARK: - Connection

    private var isFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    private func reconnect(after seconds: Double) {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            if seconds > 0 {
                try? await Task.sleep(for: .seconds(seconds))
                if Task.isCancelled { return }
            }
            self?.connect()
        }
    }

    private func connect() {
        guard isActive, !isBlocked, let device else { return }
        driver?.disconnect()
        // While an error is showing, don't flicker on every background attempt.
        if !isFailed { status = .connecting }

        let driver: any TVDriver = switch device.kind {
        case .samsung: SamsungDriver(device: device)
        case .lg: LGDriver(device: device)
        }
        driver.delegate = self
        self.driver = driver
        driver.connect()
    }

    // MARK: - TVDriverDelegate

    func driverDidConnect(_ driver: any TVDriver) {
        guard driver === self.driver else { return }
        status = .connected
        blockReason = nil
        if var tv = device {
            tv.lastUsed = Date()
            device = tv
            upsertHistory(tv)
        }
        if powerOnPending {
            powerOnPending = false
            driver.wakeIfNeeded()
        }
    }

    func driverAwaitingApproval(_ driver: any TVDriver) {
        guard driver === self.driver, status != .connected else { return }
        status = .awaitingApproval
    }

    func driver(_ driver: any TVDriver, didFail failure: DriverFailure) {
        guard driver === self.driver else { return }
        self.driver = nil
        switch failure {
        case .unreachable:
            if !isFailed { status = .failed(String(localized: "TV not reachable. Is it turned on?")) }
            reconnect(after: 3)
        case .denied:
            blockReason = .denied
            status = .failed(String(localized: "The TV declined the connection"))
        case .approvalTimeout:
            blockReason = .approvalTimeout
            status = .failed(String(localized: "Not confirmed on the TV"))
        }
    }

    func driver(_ driver: any TVDriver, didUpdateApps apps: [TVApp]) {
        guard driver === self.driver else { return }
        installedApps = apps
    }

    func driver(_ driver: any TVDriver, didUpdateInputs inputs: [TVInput]) {
        guard driver === self.driver else { return }
        self.inputs = inputs
    }

    func driver(_ driver: any TVDriver, keyboardOpen: Bool) {
        guard driver === self.driver else { return }
        tvKeyboardOpen = keyboardOpen
    }

    func driver(_ driver: any TVDriver, didLearn update: (inout TVDevice) -> Void) {
        guard driver === self.driver, var tv = device else { return }
        update(&tv)
        device = tv
        upsertHistory(tv)
    }
}
