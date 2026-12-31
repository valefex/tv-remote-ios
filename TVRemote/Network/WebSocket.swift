import Foundation

/// Small WebSocket client on top of URLSession, with callbacks on the main actor.
/// Accepts the self-signed certificates TVs use on the local network (see SocketDelegate).
@MainActor
final class WebSocket {
    var onOpen: (() -> Void)?
    var onText: ((String) -> Void)?
    /// The connection was lost or never came up. Not called after our own `close()`.
    var onClose: (() -> Void)?

    private(set) var isOpen = false
    private var isClosed = false
    private let session: URLSession
    private let task: URLSessionWebSocketTask

    init(url: URL) {
        let delegate = SocketDelegate()
        session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        task = session.webSocketTask(with: url)
        task.maximumMessageSize = 8 * 1024 * 1024
        delegate.onOpen = { [weak self] in
            Task { @MainActor in self?.didOpen() }
        }
    }

    deinit {
        session.invalidateAndCancel()
    }

    /// Starts connecting. If the socket isn't open after `timeout` seconds, it counts as failed.
    func start(timeout: Double) {
        task.resume()
        receive()
        keepAlive()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(timeout))
            guard let self, !self.isOpen else { return }
            self.fail()
        }
    }

    func send(_ text: String) {
        guard !isClosed else { return }
        task.send(.string(text)) { _ in }
    }

    func send(json: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let text = String(data: data, encoding: .utf8) else { return }
        send(text)
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        isOpen = false
        onOpen = nil
        onText = nil
        task.cancel(with: .goingAway, reason: nil)
        session.invalidateAndCancel()
    }

    private func didOpen() {
        guard !isClosed else { return }
        isOpen = true
        onOpen?()
    }

    private func fail() {
        guard !isClosed else { return }
        let handler = onClose
        onClose = nil
        close()
        handler?()
    }

    private func receive() {
        let task = self.task
        Task { [weak self] in
            while true {
                do {
                    let message = try await task.receive()
                    guard let self, !self.isClosed else { return }
                    switch message {
                    case .string(let text): self.onText?(text)
                    case .data(let data): self.onText?(String(decoding: data, as: UTF8.self))
                    @unknown default: break
                    }
                } catch {
                    self?.fail()
                    return
                }
            }
        }
    }

    /// Pings every 15 s so a dead connection is noticed and iOS doesn't silently drop it.
    private func keepAlive() {
        let task = self.task
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(15))
                guard let self, !self.isClosed else { return }
                guard self.isOpen else { continue }
                task.sendPing { error in
                    guard error != nil else { return }
                    Task { @MainActor [weak self] in self?.fail() }
                }
            }
        }
    }
}
