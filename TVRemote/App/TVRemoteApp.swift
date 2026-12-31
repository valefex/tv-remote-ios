import SwiftUI

@main
struct TVRemoteApp: App {
    @State private var remote = TVRemote()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(remote)
                .preferredColorScheme(.dark)
        }
    }
}

/// Setup until a TV is chosen, then the remote.
struct RootView: View {
    @Environment(TVRemote.self) private var remote
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if remote.device == nil {
                NavigationStack {
                    SetupView(isInitialSetup: true)
                }
            } else {
                RemoteView()
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: remote.appBecameActive()
            case .background: remote.appWentToBackground()
            default: break
            }
        }
    }
}
