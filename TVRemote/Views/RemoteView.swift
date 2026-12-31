import SwiftUI

/// The remote control.
struct RemoteView: View {
    @Environment(TVRemote.self) private var remote
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("touchpadMode") private var touchpadMode = false
    @AppStorage("hardwareVolume") private var hardwareVolume = true

    @State private var showNumpad = false
    @State private var showKeyboard = false
    @State private var showDevices = false
    @State private var showApps = false
    @State private var showInputs = false

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - 40
            let padSize = min(width * 0.78, geo.size.height * 0.34)
            let rocker = min(172, geo.size.height * 0.22)

            VStack(spacing: 0) {
                header
                Spacer(minLength: 8)
                menuRow(width: width).frame(height: 48)
                Spacer(minLength: 8)
                navigationArea(width: width, size: padSize)
                Spacer(minLength: 8)
                navigationRow.frame(height: 50)
                Spacer(minLength: 8)
                volumeChannelRow(height: rocker)
                Spacer(minLength: 8)
                mediaRow.frame(height: 44)
                Spacer(minLength: 8)
                appsRow.frame(height: 44)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
        }
        .background(Color.remoteBackground.ignoresSafeArea())
        .background(alignment: .topLeading) {
            HiddenVolumeView()
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) { statusBanner }
        .animation(.spring(duration: 0.35), value: remote.status)
        .sheet(isPresented: $showNumpad) {
            NumpadSheet()
                .environment(remote)
                .presentationDetents([.height(470)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showKeyboard) {
            KeyboardSheet().environment(remote)
        }
        .sheet(isPresented: $showDevices) {
            NavigationStack { SetupView(isInitialSetup: false) }
                .environment(remote)
        }
        .sheet(isPresented: $showApps) {
            AppsSheet().environment(remote)
        }
        .sheet(isPresented: $showInputs) {
            InputsSheet()
                .environment(remote)
                .presentationDetents([.medium])
        }
        .onChange(of: remote.tvKeyboardOpen) { _, isOpen in
            if isOpen && !showNumpad && !showDevices && !showApps && !showInputs { showKeyboard = true }
        }
        .onChange(of: hardwareVolume, initial: true) { updateVolumeButtons() }
        .onChange(of: remote.status) { updateVolumeButtons() }
        .onChange(of: scenePhase) { updateVolumeButtons() }
        .onDisappear { VolumeButtons.shared.stop() }
    }

    /// Only take over the iPhone volume buttons when enabled, in the foreground and connected.
    private func updateVolumeButtons() {
        let buttons = VolumeButtons.shared
        buttons.onPress = { up in
            Haptics.tick()
            remote.press(up ? .volumeUp : .volumeDown)
        }
        if hardwareVolume && scenePhase == .active && remote.status == .connected {
            buttons.start()
        } else {
            buttons.stop()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Button { showDevices = true } label: {
                HStack(spacing: 10) {
                    StatusDot(status: remote.status)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(remote.device?.displayName ?? String(localized: "TV"))
                                .font(.headline)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                        Text(remote.statusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Switch TV or reconnect")

            Spacer()

            TVKey(.power, shape: Circle(), fill: .powerKey) {
                Image(systemName: "power").font(.title3.weight(.bold))
            }
            .frame(width: 50, height: 50)
            .accessibilityLabel("Power")
        }
        .frame(height: 58)
    }

    // MARK: - Key rows

    private func menuRow(width: CGFloat) -> some View {
        HStack(spacing: 10) {
            Button {
                Haptics.tap()
                // LG: our own list of inputs. Samsung: the TV's source menu.
                if remote.device?.kind == .lg && !remote.inputs.isEmpty {
                    showInputs = true
                } else {
                    remote.press(.source)
                }
            } label: {
                KeyLabel("Source", systemImage: "cable.connector")
            }
            .buttonStyle(KeyStyle(shape: Capsule()))
            .frame(width: width * 0.27)

            TVKey(.settings, shape: Capsule(), fill: .settingsKey) {
                KeyLabel("Settings", systemImage: "gearshape.fill")
            }

            TVKey(.info, shape: Capsule()) { KeyLabel("Info", systemImage: "info.circle") }
                .frame(width: width * 0.24)
        }
    }

    /// Direction pad or swipe pad, switchable with the small button at the top right.
    private func navigationArea(width: CGFloat, size: CGFloat) -> some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if touchpadMode {
                    TouchpadView()
                        .frame(width: width, height: size)
                } else {
                    DPadView(size: size)
                }
            }
            .frame(maxWidth: .infinity)
            .transition(.opacity.combined(with: .scale(scale: 0.97)))

            Button {
                Haptics.tap()
                withAnimation(.snappy(duration: 0.25)) { touchpadMode.toggle() }
            } label: {
                Image(systemName: touchpadMode ? "dpad.fill" : "hand.draw.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(KeyStyle(shape: Circle(), fill: Color(white: 0.2)))
            .frame(width: 38, height: 38)
            .padding(touchpadMode ? 10 : 0)
            .accessibilityLabel(touchpadMode ? Text("Show direction pad") : Text("Show swipe pad"))
        }
        .frame(height: size)
    }

    private var navigationRow: some View {
        HStack(spacing: 10) {
            TVKey(.back, shape: Capsule()) { KeyLabel("Back", systemImage: "arrow.uturn.backward") }
            TVKey(.home, shape: Capsule()) { KeyLabel("Home", systemImage: "house.fill") }
            TVKey(.exit, shape: Capsule()) { KeyLabel("Exit", systemImage: "xmark") }
        }
    }

    @ViewBuilder
    private func volumeChannelRow(height: CGFloat) -> some View {
        let small = min(56, (height - 16) / 3)
        HStack {
            RockerView(
                label: "VOL",
                up: (.volumeUp, "plus", "Volume up"),
                down: (.volumeDown, "minus", "Volume down")
            )
            .frame(width: 80)

            Spacer()

            VStack(spacing: 8) {
                TVKey(.mute, shape: Circle()) {
                    Image(systemName: "speaker.slash.fill").font(.body.weight(.semibold))
                }
                .accessibilityLabel("Mute")

                Button { showNumpad = true } label: {
                    Text(verbatim: "123").font(.subheadline.weight(.bold))
                }
                .buttonStyle(KeyStyle(shape: Circle()))
                .accessibilityLabel("Number keys and more")

                Button { showKeyboard = true } label: {
                    Image(systemName: "keyboard").font(.body.weight(.semibold))
                }
                .buttonStyle(KeyStyle(shape: Circle()))
                .accessibilityLabel("Keyboard")
            }
            .frame(width: small)
            .frame(maxHeight: .infinity)

            Spacer()

            RockerView(
                label: "CH",
                up: (.channelUp, "chevron.up", "Channel up"),
                down: (.channelDown, "chevron.down", "Channel down")
            )
            .frame(width: 80)
        }
        .frame(height: height)
    }

    private var mediaRow: some View {
        HStack(spacing: 8) {
            mediaKey(.rewind, "backward.fill", "Rewind")
            mediaKey(.play, "play.fill", "Play")
            mediaKey(.pause, "pause.fill", "Pause")
            mediaKey(.stop, "stop.fill", "Stop")
            mediaKey(.fastForward, "forward.fill", "Fast forward")
        }
    }

    private func mediaKey(_ key: RemoteKey, _ icon: String, _ name: LocalizedStringKey) -> some View {
        TVKey(key, shape: Capsule()) {
            Image(systemName: icon).font(.body.weight(.semibold))
        }
        .accessibilityLabel(name)
    }

    private var appsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(remote.favoriteApps) { app in
                    Button {
                        Haptics.tap()
                        remote.launch(app)
                    } label: {
                        Text(app.name)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                    }
                    .buttonStyle(KeyStyle(shape: Capsule(), fill: app.color))
                }
                if !remote.installedApps.isEmpty {
                    Button { showApps = true } label: {
                        KeyLabel("All Apps", systemImage: "square.grid.2x2.fill")
                            .padding(.horizontal, 16)
                    }
                    .buttonStyle(KeyStyle(shape: Capsule()))
                }
            }
        }
        .scrollClipDisabled()
    }

    // MARK: - Status banners

    @ViewBuilder
    private var statusBanner: some View {
        switch remote.status {
        case .awaitingApproval:
            StatusBanner(
                icon: "tv.badge.wifi",
                title: String(localized: "Confirm on your TV"),
                message: remote.approvalHint
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))

        case .failed(let message):
            StatusBanner(
                icon: remote.isBlocked ? "hand.raised.fill" : "wifi.exclamationmark",
                title: message,
                message: remote.failureHint,
                primary: ("Reconnect", { remote.retry() }),
                secondary: ("Switch TV", { showDevices = true })
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))

        default:
            EmptyView()
        }
    }
}
