import SwiftUI

// MARK: - Number keys & extras

struct NumpadSheet: View {
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        VStack(spacing: 14) {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(1...9, id: \.self) { digit($0) }
                TVKey(.channelList, shape: keyShape) { KeyLabel("List", systemImage: "list.bullet") }
                    .frame(height: 54)
                digit(0)
                TVKey(.previousChannel, shape: keyShape) { KeyLabel("Previous", systemImage: "arrow.uturn.left") }
                    .frame(height: 54)
                    .accessibilityLabel("Previous channel")
            }

            HStack(spacing: 10) {
                colorKey(.red, "A", Color(red: 0.85, green: 0.20, blue: 0.20), "Red")
                colorKey(.green, "B", Color(red: 0.20, green: 0.70, blue: 0.30), "Green")
                colorKey(.yellow, "C", Color(red: 0.95, green: 0.80, blue: 0.20), "Yellow")
                colorKey(.blue, "D", Color(red: 0.20, green: 0.45, blue: 0.90), "Blue")
            }
            .frame(height: 36)

            HStack(spacing: 10) {
                TVKey(.guide, shape: Capsule()) { KeyLabel("TV Guide", systemImage: "calendar") }
                TVKey(.tools, shape: Capsule()) { KeyLabel("Tools", systemImage: "slider.horizontal.3") }
            }
            .frame(height: 46)
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var keyShape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    private func digit(_ n: Int) -> some View {
        TVKey(.digit(n), shape: keyShape) {
            Text(verbatim: "\(n)").font(.title2.weight(.semibold))
        }
        .frame(height: 54)
    }

    private func colorKey(_ key: RemoteKey, _ letter: String, _ color: Color, _ name: LocalizedStringKey) -> some View {
        TVKey(key, shape: Capsule(), fill: color) {
            Text(letter).font(.subheadline.weight(.bold)).foregroundStyle(.black.opacity(0.65))
        }
        .accessibilityLabel(name)
    }
}

// MARK: - Keyboard

struct KeyboardSheet: View {
    @Environment(TVRemote.self) private var remote
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                TextField("Text for the TV", text: $text)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(14)
                    .background(Color.key, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Text("First open a text field on the TV, for example the search in YouTube or Netflix. Then type here and tap “Send”.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Spacer()
            }
            .padding(20)
            .navigationTitle("Keyboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send", action: send).disabled(text.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }

    private func send() {
        guard !text.isEmpty else { return }
        remote.sendText(text)
        text = ""
        dismiss()
    }
}

// MARK: - All apps

struct AppsSheet: View {
    @Environment(TVRemote.self) private var remote
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(remote.installedApps) { app in
                Button {
                    Haptics.tap()
                    remote.launch(app)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Circle().fill(app.color == .key ? Color.gray : app.color).frame(width: 10, height: 10)
                        Text(app.name).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "play.fill").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Apps on the TV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Inputs (LG)

struct InputsSheet: View {
    @Environment(TVRemote.self) private var remote
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(remote.inputs) { input in
                Button {
                    Haptics.tap()
                    remote.switchInput(input)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: input.id.uppercased().hasPrefix("HDMI") ? "cable.connector" : "tv")
                            .foregroundStyle(.tint)
                            .frame(width: 24)
                        Text(input.name).foregroundStyle(.primary)
                        Spacer()
                        if !input.isConnected {
                            Text("Nothing connected")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Choose Source")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
