import Foundation
import Network

/// A TV announcing itself via Bonjour (name and IP from its announcement).
struct AnnouncedTV: Identifiable, Hashable, Sendable {
    let host: String
    let name: String
    var id: String { host }
}

/// Finds TVs on the local network:
/// 1. Bonjour: Samsung TVs announce themselves as `_samsungmsf._tcp`, including their IP.
/// 2. Probing every address in the own subnet (x.x.x.1–254):
///    Samsung answers on `http://<ip>:8001/api/v2/`, LG webOS answers "hello" on port 3001/3000.
enum TVDiscovery {
    private static let probeQueue = DispatchQueue(label: "tv.probe", attributes: .concurrent)

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 4
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    // MARK: - Single device

    static func fetchDevice(host: String, timeout: TimeInterval = 1.5) async -> TVDevice? {
        guard let json = await info(host: host, timeout: timeout) else { return nil }
        return TVDevice(host: host, json: json)
    }

    /// "on" or "standby" (not every model reports this).
    static func powerState(host: String) async -> String? {
        let device = await info(host: host, timeout: 2)?["device"] as? [String: Any]
        return device?["PowerState"] as? String
    }

    private static func info(host: String, timeout: TimeInterval) async -> [String: Any]? {
        guard let url = URL(string: "http://\(host):8001/api/v2/") else { return nil }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        guard let result = try? await session.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: result.0) as? [String: Any]
    }

    // MARK: - Subnet scan

    static func scan(onFound: @escaping @MainActor (TVDevice) -> Void) async {
        guard let ownIP = localIPv4() else { return }
        let prefix = ownIP.split(separator: ".").prefix(3).joined(separator: ".")
        let hosts = (1...254).map { "\(prefix).\($0)" }
        let parallel = 64

        await withTaskGroup(of: TVDevice?.self) { group in
            for host in hosts.prefix(parallel) {
                group.addTask { await probe(host: host) }
            }
            var next = min(parallel, hosts.count)
            while let result = await group.next() {
                if let device = result { await onFound(device) }
                if next < hosts.count {
                    let host = hosts[next]
                    next += 1
                    group.addTask { await probe(host: host) }
                }
            }
        }
    }

    /// Is there a Samsung or LG TV at this address?
    static func probe(host: String) async -> TVDevice? {
        async let samsung = fetchDevice(host: host, timeout: 1.2)
        async let lg = probeLG(host: host, timeout: 1.2)
        if let tv = await samsung { return tv }
        return await lg
    }

    // MARK: - LG webOS

    /// Detects an LG TV: port 3001 (TLS) or 3000 is open and answers "hello".
    /// For a manually entered IP an open port is enough (`requireHello: false`).
    static func probeLG(host: String, timeout: Double, requireHello: Bool = true) async -> TVDevice? {
        for (port, secure) in [(UInt16(3001), true), (UInt16(3000), false)] {
            guard await isPortOpen(host: host, port: port, timeout: timeout) else { continue }
            if let uuid = await lgHello(host: host, port: port, secure: secure, timeout: 1.5) {
                return TVDevice(lgHost: host, uuid: uuid)
            }
            if !requireHello { return TVDevice(lgHost: host, uuid: nil) }
        }
        return nil
    }

    /// Sends LG's "hello" and returns the device UUID (empty if none is sent), or nil.
    @MainActor
    private static func lgHello(host: String, port: UInt16, secure: Bool, timeout: Double) async -> String? {
        guard let url = URL(string: "\(secure ? "wss" : "ws")://\(host):\(port)/") else { return nil }
        let socket = WebSocket(url: url)
        return await withCheckedContinuation { continuation in
            var done = false
            let finish: @MainActor (String?) -> Void = { value in
                guard !done else { return }
                done = true
                socket.onClose = nil
                socket.close()
                continuation.resume(returning: value)
            }
            socket.onOpen = {
                socket.send(json: ["id": "hello", "type": "hello", "payload": [String: Any]()])
            }
            socket.onText = { text in
                guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                      (json["type"] as? String) == "hello" else { return }
                let payload = json["payload"] as? [String: Any]
                finish((payload?["deviceUUID"] as? String) ?? "")
            }
            socket.onClose = { finish(nil) }
            socket.start(timeout: timeout)
            Task {
                try? await Task.sleep(for: .seconds(timeout + 1))
                finish(nil)
            }
        }
    }

    /// Quick TCP check whether a port is open.
    static func isPortOpen(host: String, port: UInt16, timeout: Double) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return false }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let once = Once()
        return await withCheckedContinuation { continuation in
            let finish: @Sendable (Bool) -> Void = { open in
                guard once.claim() else { return }
                connection.stateUpdateHandler = nil
                connection.cancel()
                continuation.resume(returning: open)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .waiting, .cancelled: finish(false)
                default: break
                }
            }
            connection.start(queue: probeQueue)
            probeQueue.asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }

    /// Fires exactly once, no matter from which thread.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }
    }

    /// Listens for a few seconds for Samsung TVs announcing themselves via Bonjour.
    @MainActor
    static func browse(seconds: Double) async -> [AnnouncedTV] {
        final class Box { var items: [AnnouncedTV] = [] }
        let box = Box()
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_samsungmsf._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { results, _ in
            box.items = results.compactMap { result in
                // TXT record, e.g.: se=http://192.168.1.40:8001/api/v2/  fn=[TV] Samsung 7 Series (55)
                guard case .bonjour(let txt) = result.metadata,
                      let service = txt["se"],
                      let host = URL(string: service)?.host,
                      isValidIPv4(host) else { return nil }
                let name = (txt["fn"] ?? "Samsung TV").replacingOccurrences(of: "[TV] ", with: "")
                return AnnouncedTV(host: host, name: name)
            }
        }
        browser.start(queue: .main)
        try? await Task.sleep(for: .seconds(seconds))
        browser.cancel()
        return box.items
    }

    /// Is the address in the same subnet (x.x.x.*) as the iPhone?
    static func isInOwnSubnet(_ host: String) -> Bool {
        guard let own = localIPv4() else { return true }
        return own.split(separator: ".").prefix(3) == host.split(separator: ".").prefix(3)
    }

    /// Own subnet for display, e.g. "192.168.1.x".
    static var ownSubnetText: String? {
        localIPv4().map { $0.split(separator: ".").prefix(3).joined(separator: ".") + ".x" }
    }

    /// The iPhone's own IPv4 address on Wi-Fi.
    static func localIPv4() -> String? {
        var addresses: [String: String] = [:]
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer, socklen_t(buffer.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            addresses[String(cString: interface.ifa_name)] = ip
        }

        if let wifi = addresses["en0"], isPrivateIPv4(wifi) { return wifi }
        return addresses
            .filter { $0.key.hasPrefix("en") && isPrivateIPv4($0.value) }
            .sorted { $0.key < $1.key }
            .first?.value
    }

    // MARK: - Helpers

    static func isValidIPv4(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { !$0.isEmpty && UInt8($0) != nil }
    }

    static func isPrivateIPv4(_ text: String) -> Bool {
        guard isValidIPv4(text) else { return false }
        let p = text.split(separator: ".").compactMap { Int($0) }
        return p[0] == 10
            || (p[0] == 172 && (16...31).contains(p[1]))
            || (p[0] == 192 && p[1] == 168)
    }
}
