import SwiftUI

/// Swipe pad instead of the direction pad: swipe = arrow keys, tap = OK.
/// The further you swipe, the more steps, like scrolling through a menu.
struct TouchpadView: View {
    @Environment(TVRemote.self) private var remote

    /// How far (in points) one step is.
    private let step: CGFloat = 42

    @State private var anchor: CGPoint?
    @State private var touch: CGPoint?
    @State private var didStep = false
    @State private var flash: RemoteKey?
    @State private var flashID = 0

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color.key)
                .overlay(
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
                )

            VStack(spacing: 8) {
                Image(systemName: "hand.draw")
                    .font(.system(size: 26, weight: .regular))
                Text("Swipe to navigate\nTap for OK")
                    .font(.footnote.weight(.medium))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white.opacity(touch == nil ? 0.32 : 0.1))
            .allowsHitTesting(false)

            if let flash {
                Group {
                    if flash == .enter {
                        Text(verbatim: "OK").font(.system(size: 34, weight: .bold))
                    } else {
                        Image(systemName: symbol(for: flash)).font(.system(size: 40, weight: .bold))
                    }
                }
                .foregroundStyle(.white.opacity(0.55))
                .transition(.opacity)
                .allowsHitTesting(false)
            }

            if let touch {
                Circle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 58, height: 58)
                    .position(touch)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged(changed)
                .onEnded(ended)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Swipe pad")
        .accessibilityAction(named: "OK") { remote.press(.enter) }
        .accessibilityAction(named: "Up") { remote.press(.up) }
        .accessibilityAction(named: "Down") { remote.press(.down) }
        .accessibilityAction(named: "Left") { remote.press(.left) }
        .accessibilityAction(named: "Right") { remote.press(.right) }
    }

    private func changed(_ value: DragGesture.Value) {
        touch = value.location
        if anchor == nil {
            anchor = value.startLocation
            didStep = false
        }
        guard var anchor else { return }
        let dx = value.location.x - anchor.x
        let dy = value.location.y - anchor.y

        if abs(dx) >= step && abs(dx) >= abs(dy) {
            fire(dx > 0 ? .right : .left)
            anchor.x += dx > 0 ? step : -step
            anchor.y = value.location.y
        } else if abs(dy) >= step && abs(dy) > abs(dx) {
            fire(dy > 0 ? .down : .up)
            anchor.y += dy > 0 ? step : -step
            anchor.x = value.location.x
        } else {
            return
        }
        didStep = true
        self.anchor = anchor
    }

    private func ended(_ value: DragGesture.Value) {
        defer {
            anchor = nil
            withAnimation(.easeOut(duration: 0.2)) { touch = nil }
        }
        guard !didStep else { return }
        let dx = value.translation.width
        let dy = value.translation.height
        let distance = hypot(dx, dy)
        if distance < 12 {
            fire(.enter)
        } else if distance >= 20 {
            // A short flick that didn't make a full step still counts as one step.
            fire(abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up))
        }
    }

    private func fire(_ key: RemoteKey) {
        if key == .enter { Haptics.tap() } else { Haptics.tick() }
        remote.press(key)
        flashID += 1
        let id = flashID
        withAnimation(.easeOut(duration: 0.08)) { flash = key }
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            guard id == flashID else { return }
            withAnimation(.easeOut(duration: 0.25)) { flash = nil }
        }
    }

    private func symbol(for key: RemoteKey) -> String {
        switch key {
        case .up: return "chevron.up"
        case .down: return "chevron.down"
        case .left: return "chevron.left"
        case .right: return "chevron.right"
        default: return "circle"
        }
    }
}
