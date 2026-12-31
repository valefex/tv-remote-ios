import SwiftUI

/// Round direction pad with OK in the middle.
/// The direction comes from the angle of the touch, so each quarter is fully tappable.
/// Holding repeats the key (handy in long menus).
struct DPadView: View {
    @Environment(TVRemote.self) private var remote
    let size: CGFloat

    @State private var active: RemoteKey?
    @State private var repeater: Task<Void, Never>?

    private var okRadius: CGFloat { size * 0.2 }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.key)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.05), lineWidth: 1))

            if let active, active != .enter {
                Wedge(direction: active, innerRatio: okRadius / (size / 2))
                    .fill(Color.white.opacity(0.13))
            }

            arrow("chevron.up").offset(y: -size * 0.36)
            arrow("chevron.down").offset(y: size * 0.36)
            arrow("chevron.left").offset(x: -size * 0.36)
            arrow("chevron.right").offset(x: size * 0.36)

            Circle()
                .fill(Color(white: active == .enter ? 0.36 : 0.25))
                .frame(width: okRadius * 2, height: okRadius * 2)
                .overlay(
                    Text(verbatim: "OK")
                        .font(.system(size: size * 0.075, weight: .bold))
                        .foregroundStyle(.white)
                )
                .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                .scaleEffect(active == .enter ? 0.95 : 1)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard active == nil, let key = key(at: value.startLocation) else { return }
                    begin(key)
                }
                .onEnded { _ in end() }
        )
        .onDisappear { end() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Direction pad")
        .accessibilityAction(named: "OK") { remote.press(.enter) }
        .accessibilityAction(named: "Up") { remote.press(.up) }
        .accessibilityAction(named: "Down") { remote.press(.down) }
        .accessibilityAction(named: "Left") { remote.press(.left) }
        .accessibilityAction(named: "Right") { remote.press(.right) }
    }

    private func arrow(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: size * 0.085, weight: .bold))
            .foregroundStyle(.white.opacity(0.85))
            .allowsHitTesting(false)
    }

    private func key(at point: CGPoint) -> RemoteKey? {
        let dx = point.x - size / 2
        let dy = point.y - size / 2
        let distance = hypot(dx, dy)
        if distance > size / 2 { return nil }
        if distance < okRadius { return .enter }
        if abs(dx) > abs(dy) { return dx > 0 ? .right : .left }
        return dy > 0 ? .down : .up
    }

    private func begin(_ key: RemoteKey) {
        active = key
        fire(key)
        guard key != .enter else { return }
        repeater = Task {
            try? await Task.sleep(for: .milliseconds(450))
            while !Task.isCancelled {
                fire(key)
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
    }

    private func end() {
        repeater?.cancel()
        repeater = nil
        withAnimation(.easeOut(duration: 0.15)) { active = nil }
    }

    private func fire(_ key: RemoteKey) {
        key == .enter ? Haptics.tap() : Haptics.tick()
        remote.press(key)
    }
}

/// Quarter ring that highlights the pressed direction.
private struct Wedge: Shape {
    let direction: RemoteKey
    let innerRatio: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * innerRatio

        // y points down: 0 = right, π/2 = down
        let middle: Double
        switch direction {
        case .right: middle = 0
        case .down: middle = .pi / 2
        case .left: middle = .pi
        default: middle = -.pi / 2
        }
        let start = middle - .pi / 4
        let end = middle + .pi / 4
        let steps = 32

        func point(_ radius: CGFloat, _ step: Int) -> CGPoint {
            let angle = start + (end - start) * Double(step) / Double(steps)
            return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }

        var path = Path()
        path.move(to: point(outer, 0))
        for step in 1...steps { path.addLine(to: point(outer, step)) }
        for step in stride(from: steps, through: 0, by: -1) { path.addLine(to: point(inner, step)) }
        path.closeSubpath()
        return path
    }
}
