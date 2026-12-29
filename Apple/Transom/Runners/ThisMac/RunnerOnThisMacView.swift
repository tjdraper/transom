#if os(macOS)
import SwiftUI

/// Turns this Mac's runner on and off.
struct RunnerOnThisMacView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var registration = RunnerRegistration()

    var body: some View {
        VStack(spacing: 8) {
            Text(summary)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            switch registration.state {
            case .disabled:
                Button("Turn On the Runner", action: registration.turnOn)
            case .waitingForApproval:
                Button("Open Login Items…", action: registration.openLoginItems)
            case .enabled:
                Button("Turn Off the Runner") {
                    Task { await registration.turnOff() }
                }
            case .missingFromApp, .debugBuild:
                EmptyView()
            }
            if let failure = registration.failure {
                Text(verbatim: failure)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: 360)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { registration.refresh() }
        }
    }

    private var summary: LocalizedStringKey {
        switch registration.state {
        case .disabled: "This Mac’s runner is off."
        case .waitingForApproval: "Allow Transom in the background, under Login Items in System Settings."
        case .enabled: "This Mac’s runner is on, and starts when you log in."
        case .missingFromApp: "This copy of Transom is missing its runner."
        case .debugBuild: "A Debug build can’t turn on the runner. Install Transom to do that."
        }
    }
}
#endif
