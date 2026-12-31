#if os(macOS)
import SwiftUI
import TransomKit

/// Pairs this Mac with another computer's runner, using the code that computer shows.
struct AddRunnerSheet: View {
    let runners: Runners
    let added: (Runner) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var failure: String?
    @State private var pairing: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a Runner")
                .font(.headline)
            Text("""
            On the other computer, open the runner’s part of Transom’s settings. Add an address this Mac can \
            reach, and then choose Pair a Device…. Without the app there, run “transom listen” with the address, and \
            then “transom pair”. Paste the code it shows here within 5 minutes.
            """)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            TextField("Pairing code", text: $text, axis: .vertical)
                .lineLimit(4 ... 6)
                .font(.system(.body, design: .monospaced))
                .disabled(pairing != nil)
            if let code {
                Text("This is the code for “\(code.name)”.")
                    .foregroundStyle(.secondary)
            }
            if let failure {
                Text(verbatim: failure)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if pairing != nil {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
                Button("Cancel", role: .cancel) {
                    pairing?.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("Pair", action: pair)
                    .keyboardShortcut(.defaultAction)
                    .disabled(code == nil || pairing != nil)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private var code: PairingCode? {
        try? PairingCode(text: text)
    }

    private func pair() {
        guard let code else {
            return
        }
        failure = nil
        pairing = Task {
            defer { pairing = nil }
            do {
                let runner = try await runners.pair(with: code)
                added(runner)
                dismiss()
            } catch is CancellationError {
                return
            } catch {
                failure = FailureText.text(for: error)
            }
        }
    }
}
#endif
