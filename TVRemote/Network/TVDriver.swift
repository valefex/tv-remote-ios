/// Why a connection didn't work out.
enum DriverFailure: Sendable {
    /// The TV doesn't answer (off, wrong IP, different network). Retried automatically.
    case unreachable
    /// "Deny" was chosen on the TV.
    case denied
    /// The "Allow?" prompt on the TV timed out.
    case approvalTimeout
}

/// Events a driver reports back to `TVRemote`.
@MainActor
protocol TVDriverDelegate: AnyObject {
    func driverDidConnect(_ driver: any TVDriver)
    func driverAwaitingApproval(_ driver: any TVDriver)
    func driver(_ driver: any TVDriver, didFail failure: DriverFailure)
    func driver(_ driver: any TVDriver, didUpdateApps apps: [TVApp])
    func driver(_ driver: any TVDriver, didUpdateInputs inputs: [TVInput])
    func driver(_ driver: any TVDriver, keyboardOpen: Bool)
    /// The driver learned something about the device (model, MAC address, …).
    func driver(_ driver: any TVDriver, didLearn update: (inout TVDevice) -> Void)
}

/// Speaks one brand's protocol. One driver instance = one connection attempt.
@MainActor
protocol TVDriver: AnyObject {
    var delegate: (any TVDriverDelegate)? { get set }
    func connect()
    func disconnect()
    func press(_ key: RemoteKey)
    func sendText(_ text: String)
    func launch(_ app: TVApp)
    func switchInput(_ input: TVInput)
    /// Connected after "power on": wake the TV from network standby if needed.
    func wakeIfNeeded()
}
