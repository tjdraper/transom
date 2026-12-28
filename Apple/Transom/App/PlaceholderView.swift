import SwiftUI
import TransomCore
import TransomKit

/// Stands in for the editor until there is one, and shows that the app has its core and its protocol.
struct PlaceholderView: View {
    private let message = transom.Rope.fromText("Transom is still being built.\nThere's nothing to open yet.")

    var body: some View {
        VStack(spacing: 8) {
            Text(verbatim: "Transom")
                .font(.largeTitle)
            Text(verbatim: String(message.string()))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Text("Protocol \(ProtocolVersions.current.version)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            #if os(macOS)
            RunnerOnThisMacView()
                .padding(.top, 16)
            #endif
        }
        .padding(40)
        .frame(minWidth: 320, minHeight: 240)
    }
}
