import Foundation
import Network

/// Wakes the TV via Wake-on-LAN.
///
/// Doesn't work with every model: without a special entitlement iOS doesn't allow broadcasts,
/// so the packet goes straight to the TV's IP. On Samsung TVs, turn on
/// "General → Network → Expert Settings → Power On with Mobile".
enum WakeOnLAN {
    static func send(mac: String, host: String) {
        let bytes = mac
            .split(whereSeparator: { $0 == ":" || $0 == "-" })
            .compactMap { UInt8($0, radix: 16) }
        guard bytes.count == 6, let port = NWEndpoint.Port(rawValue: 9) else { return }

        var packet = Data(repeating: 0xFF, count: 6)
        for _ in 0..<16 { packet.append(contentsOf: bytes) }

        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .udp)
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                connection.send(content: packet, completion: .contentProcessed { _ in connection.cancel() })
            case .failed:
                connection.cancel()
            default:
                break
            }
        }
        connection.start(queue: .global(qos: .userInitiated))
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { connection.cancel() }
    }
}
