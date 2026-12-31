import SwiftUI
import UIKit

// MARK: - Colors & haptics

extension Color {
    static let remoteBackground = Color(red: 0.035, green: 0.04, blue: 0.045)
    static let key = Color(white: 0.155)
    static let settingsKey = Color(red: 0.15, green: 0.36, blue: 0.78)
    static let powerKey = Color(red: 0.80, green: 0.17, blue: 0.17)
}

enum Haptics {
    @MainActor static func tap() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.7)
    }

    @MainActor static func tick() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.5)
    }
}

extension TVApp {
    var color: Color {
        let name = name.lowercased()
        if name.contains("netflix") { return Color(red: 0.70, green: 0.04, blue: 0.08) }
        if name.contains("youtube") { return Color(red: 0.80, green: 0.10, blue: 0.10) }
        if name.contains("prime") { return Color(red: 0.00, green: 0.45, blue: 0.75) }
        if name.contains("disney") { return Color(red: 0.08, green: 0.20, blue: 0.52) }
        if name.contains("spotify") { return Color(red: 0.08, green: 0.58, blue: 0.28) }
        return .key
    }
}

// MARK: - Keys

/// Look of all keys: a filled shape that gives way when pressed.
struct KeyStyle<S: Shape>: ButtonStyle {
    var shape: S
    var fill: Color = .key

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(shape.fill(fill).brightness(configuration.isPressed ? 0.12 : 0))
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// A key that sends a key code to the TV.
struct TVKey<S: Shape, Label: View>: View {
    @Environment(TVRemote.self) private var remote
    private let key: RemoteKey
    private let shape: S
    private let fill: Color
    private let label: Label

    init(_ key: RemoteKey, shape: S, fill: Color = .key, @ViewBuilder label: () -> Label) {
        self.key = key
        self.shape = shape
        self.fill = fill
        self.label = label()
    }

    var body: some View {
        Button {
            Haptics.tap()
            remote.press(key)
        } label: {
            label
        }
        .buttonStyle(KeyStyle(shape: shape, fill: fill))
    }
}

/// Symbol and text for a key.
struct KeyLabel: View {
    private let title: LocalizedStringKey?
    private let systemImage: String?

    init(_ title: LocalizedStringKey? = nil, systemImage: String? = nil) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            if let title {
                Text(title).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .font(.subheadline.weight(.semibold))
    }
}

/// A key that repeats while held (arrows, volume, channel).
struct RepeatingKey<Label: View>: View {
    @Environment(TVRemote.self) private var remote
    private let key: RemoteKey
    private let name: LocalizedStringKey
    private let label: Label
    @State private var isPressed = false
    @State private var repeater: Task<Void, Never>?

    init(_ key: RemoteKey, name: LocalizedStringKey, @ViewBuilder label: () -> Label) {
        self.key = key
        self.name = name
        self.label = label()
    }

    var body: some View {
        label
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(isPressed ? 0.13 : 0))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !isPressed { start() } }
                    .onEnded { _ in stop() }
            )
            .onDisappear { stop() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { remote.press(key) }
    }

    private func start() {
        isPressed = true
        fire()
        repeater = Task {
            try? await Task.sleep(for: .milliseconds(450))
            while !Task.isCancelled {
                fire()
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
    }

    private func stop() {
        isPressed = false
        repeater?.cancel()
        repeater = nil
    }

    private func fire() {
        Haptics.tick()
        remote.press(key)
    }
}

/// Vertical rocker like VOL / CH.
struct RockerView: View {
    let label: String
    let up: (key: RemoteKey, icon: String, name: LocalizedStringKey)
    let down: (key: RemoteKey, icon: String, name: LocalizedStringKey)

    var body: some View {
        VStack(spacing: 0) {
            RepeatingKey(up.key, name: up.name) {
                Image(systemName: up.icon).font(.title2.weight(.semibold))
            }
            Text(label)
                .font(.caption.weight(.heavy))
                .foregroundStyle(.secondary)
                .padding(.vertical, 2)
            RepeatingKey(down.key, name: down.name) {
                Image(systemName: down.icon).font(.title2.weight(.semibold))
            }
        }
        .background(Color.key)
        .clipShape(Capsule())
    }
}

// MARK: - Status

struct StatusDot: View {
    let status: TVRemote.Status

    private var color: Color {
        switch status {
        case .connected: return .green
        case .connecting, .awaitingApproval: return .orange
        case .disconnected: return .gray
        case .failed: return .red
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 9, height: 9)
            .shadow(color: color.opacity(0.7), radius: 4)
    }
}

/// Card at the bottom (connection problems, "Allow" on the TV).
/// Title and message are already localized; button titles are localization keys.
struct StatusBanner: View {
    let icon: String
    let title: String
    let message: String
    var primary: (title: LocalizedStringKey, action: () -> Void)?
    var secondary: (title: LocalizedStringKey, action: () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(.orange)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if primary != nil || secondary != nil {
                HStack(spacing: 10) {
                    if let secondary {
                        Button(secondary.title, action: secondary.action)
                            .buttonStyle(.bordered)
                    }
                    if let primary {
                        Button(primary.title, action: primary.action)
                            .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08))
        )
        .shadow(color: .black.opacity(0.5), radius: 20, y: 6)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }
}
