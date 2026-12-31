import SwiftUI

/// Paired TVs, searching for new ones, entering an IP, control settings.
struct SetupView: View {
    @Environment(TVRemote.self) private var remote
    @Environment(\.dismiss) private var dismiss
    @AppStorage("touchpadMode") private var touchpadMode = false
    @AppStorage("hardwareVolume") private var hardwareVolume = true
    let isInitialSetup: Bool

    @State private var found: [TVDevice] = []
    /// TVs that announce themselves but sit on a different subnet (e.g. an old static IP).
    @State private var wrongSubnet: [AnnouncedTV] = []
    @State private var isScanning = false
    @State private var hasScanned = false
    @State private var manualIP = ""
    @State private var manualError: String?
    @State private var isCheckingIP = false

    /// Found TVs that aren't paired yet.
    private var newDevices: [TVDevice] {
        found.filter { tv in !remote.history.contains { $0.id == tv.id } }
    }

    var body: some View {
        List {
            if isInitialSetup && remote.history.isEmpty {
                introSection
            }

            if !wrongSubnet.isEmpty {
                wrongSubnetSection
            }

            if !remote.history.isEmpty {
                pairedSection
            }

            searchSection
            manualSection
            controlsSection
        }
        .navigationTitle(isInitialSetup ? Text("Setup") : Text("TVs"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isInitialSetup {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task {
            await scan()
            // On the very first launch, the iOS local network prompt can make the first scan come up empty.
            if found.isEmpty {
                try? await Task.sleep(for: .seconds(2))
                await scan()
            }
        }
    }

    // MARK: - Sections

    private var introSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "tv")
                    .font(.system(size: 38))
                    .foregroundStyle(.tint)
                Text("Connect your TV")
                    .font(.title2.bold())
                Text("Works with Samsung and LG smart TVs. Turn on the TV and keep your iPhone on the same Wi-Fi. The first time you connect, the TV asks whether to allow the remote. Choose “Allow” there.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        }
    }

    private var wrongSubnetSection: some View {
        Section {
            ForEach(wrongSubnet) { tv in
                VStack(alignment: .leading, spacing: 8) {
                    Label("“\(tv.name)” is on a different network", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(.orange)
                    Text("The TV has the address \(tv.host), but your iPhone is on the network \(TVDiscovery.ownSubnetText ?? "–"). That way they can’t reach each other. Usually the TV still has a static IP from an earlier router.")
                        .font(.subheadline)
                    Text("To fix it on the TV: Settings → General → Network → Network Status → IP Settings → set “IP Setting” and “DNS Setting” to “Obtain automatically” → OK. Then tap “Search Again” here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var pairedSection: some View {
        Section {
            ForEach(remote.sortedHistory) { tv in
                Button { choose(tv) } label: {
                    TVRow(tv: tv, subtitle: subtitle(for: tv), isCurrent: tv.id == remote.device?.id)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { remote.forget(tv) } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button(role: .destructive) { remote.forget(tv) } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
            }
            if remote.device != nil && remote.status != .connected {
                Button {
                    remote.retry()
                    if !isInitialSetup { dismiss() }
                } label: {
                    Label("Reconnect", systemImage: "arrow.triangle.2.circlepath")
                }
            }
        } header: {
            Text("Paired TVs")
        } footer: {
            Text("Tap to switch, swipe left to remove. Paired TVs don’t ask to “Allow” again.")
        }
    }

    private var searchSection: some View {
        Section {
            ForEach(newDevices) { tv in
                Button { choose(tv) } label: {
                    TVRow(tv: tv, subtitle: [tv.model, tv.host].compactMap { $0 }.joined(separator: " · "), isCurrent: false)
                }
                .buttonStyle(.plain)
            }

            if isScanning {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Searching your Wi-Fi…").foregroundStyle(.secondary)
                }
            } else if hasScanned && newDevices.isEmpty {
                (remote.history.isEmpty ? Text("No TV found.") : Text("No other TVs found."))
                    .foregroundStyle(.secondary)
            }

            Button {
                Task { await scan() }
            } label: {
                Label("Search Again", systemImage: "arrow.clockwise")
            }
            .disabled(isScanning)
        } header: {
            remote.history.isEmpty ? Text("TVs on your Wi-Fi") : Text("New TVs on your Wi-Fi")
        } footer: {
            Text("If iOS asks for access to the local network, tap “Allow” and search again.")
        }
    }

    private var manualSection: some View {
        Section {
            HStack {
                TextField("e.g. 192.168.1.40", text: $manualIP)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { Task { await connectManually() } }
                if isCheckingIP {
                    ProgressView()
                } else {
                    Button("Connect") { Task { await connectManually() } }
                        .disabled(manualIP.isEmpty)
                }
            }
            if let manualError {
                Text(manualError).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            Text("Or enter the IP address")
        } footer: {
            Text("Samsung: Settings → General → Network → Network Status → IP Settings. LG: Settings → General → Network → Wired or Wi-Fi Connection.")
        }
    }

    private var controlsSection: some View {
        Section {
            Toggle(isOn: $touchpadMode) {
                Label("Swipe pad instead of direction pad", systemImage: "hand.draw")
            }
            Toggle(isOn: $hardwareVolume) {
                Label("iPhone volume buttons control the TV", systemImage: "speaker.wave.2")
            }
        } header: {
            Text("Controls")
        } footer: {
            Text("You can also switch to the swipe pad right on the remote (small button at the top right). The volume buttons only work while the app is open and connected.")
        }
    }

    // MARK: - Actions

    private func subtitle(for tv: TVDevice) -> String {
        var parts: [String] = []
        if tv.id == remote.device?.id {
            parts.append(remote.statusText)
        } else if let lastUsed = tv.lastUsed {
            let relative = lastUsed.formatted(.relative(presentation: .named))
            parts.append(String(localized: "Last used \(relative)"))
        }
        if let model = tv.model, tv.id != remote.device?.id, !tv.displayName.contains(model) { parts.append(model) }
        parts.append(tv.host)
        return parts.joined(separator: " · ")
    }

    private func choose(_ tv: TVDevice) {
        if tv.id != remote.device?.id || remote.status != .connected {
            remote.select(tv)
        }
        if !isInitialSetup { dismiss() }
    }

    private func scan() async {
        guard !isScanning else { return }
        isScanning = true

        // Both ways in parallel: probe every address and listen for Bonjour announcements.
        async let subnetScan: Void = TVDiscovery.scan { tv in add(tv) }
        let announced = await TVDiscovery.browse(seconds: 4)

        var unreachable: [AnnouncedTV] = []
        for tv in announced where !found.contains(where: { $0.host == tv.host }) {
            if let device = await TVDiscovery.fetchDevice(host: tv.host, timeout: 2) {
                add(device)
            } else if !TVDiscovery.isInOwnSubnet(tv.host) {
                unreachable.append(tv)
            }
        }
        await subnetScan

        wrongSubnet = unreachable.filter { tv in !found.contains { $0.host == tv.host } }
        remote.refresh(with: found)
        isScanning = false
        hasScanned = true
    }

    private func add(_ tv: TVDevice) {
        if let index = found.firstIndex(where: { $0.id == tv.id }) {
            found[index] = tv
        } else {
            found.append(tv)
        }
    }

    private func connectManually() async {
        let ip = manualIP
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        manualError = nil
        guard TVDiscovery.isValidIPv4(ip) else {
            manualError = String(localized: "That’s not a valid IP address.")
            return
        }
        isCheckingIP = true
        var tv = await TVDiscovery.fetchDevice(host: ip, timeout: 3)
        if tv == nil {
            tv = await TVDiscovery.probeLG(host: ip, timeout: 2, requireHello: false)
        }
        isCheckingIP = false

        if let tv {
            choose(tv)
        } else if !TVDiscovery.isInOwnSubnet(ip) {
            let subnet = TVDiscovery.ownSubnetText ?? "–"
            manualError = String(localized: "\(ip) isn’t on your iPhone’s network (\(subnet)). On the TV, set the IP setting to “Obtain automatically”.")
        } else {
            manualError = String(localized: "No Samsung or LG TV answers at \(ip). Is it turned on?")
        }
    }
}

// MARK: - Row for one TV

private struct TVRow: View {
    let tv: TVDevice
    let subtitle: String
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 12) {
            BrandBadge(brand: tv.kind)
            VStack(alignment: .leading, spacing: 2) {
                Text(tv.displayName)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if isCurrent {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.tint)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

private struct BrandBadge: View {
    let brand: TVBrand

    var body: some View {
        Text(verbatim: brand == .lg ? "LG" : "SAMSUNG")
            .font(.system(size: brand == .lg ? 13 : 8, weight: .heavy))
            .tracking(brand == .lg ? 0.5 : 0.4)
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: 54, height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(white: 0.2))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08))
            )
            .accessibilityLabel(Text(verbatim: brand.displayName))
    }
}
