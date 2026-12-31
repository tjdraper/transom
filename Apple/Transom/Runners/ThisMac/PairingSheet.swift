#if os(macOS)
import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import TransomKit

/// Shows a code for a new device to pair with this Mac's runner, once someone has proved they're at this Mac.
struct PairingSheet: View {
    private enum Step {
        case confirming
        case showing(OpenPairingResult, qrCode: CGImage?, expires: Date)
        case paired(String)
        case failed(String)
    }

    let runner: Runner

    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.confirming
    @State private var attempt = 0
    @State private var hasCopied = false

    var body: some View {
        VStack(spacing: 14) {
            Text("Pair a Device")
                .font(.headline)
            content
            HStack {
                if case .failed = step {
                    Button("Try Again") { attempt += 1 }
                }
                Spacer()
                Button(isPaired ? "Done" : "Cancel") { dismiss() }
                    .keyboardShortcut(isPaired ? .defaultAction : .cancelAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .task(id: attempt) { await open() }
        .onChange(of: runner.lastPairing) { _, pairing in
            if case let .showing(opened, _, _) = step, let pairing, pairing.pairingId == opened.pairingId {
                step = .paired(pairing.device.name)
            }
        }
        .onChange(of: runner.isConnected) { _, isConnected in
            if !isConnected, !isPaired {
                step = .failed(FailureText.text(for: NotConnected()))
            }
        }
        .onDisappear(perform: close)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .confirming:
            ProgressView()
            Text("Confirm it’s you, in the window that macOS shows.")
                .foregroundStyle(.secondary)
        case let .showing(opened, qrCode, expires):
            Text("Scan this in Transom on the new device, or copy the code and paste it there under Add Runner….")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let qrCode {
                Image(decorative: qrCode, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 260, height: 260)
                    // Some cameras don't read a light code on a dark background, whatever the appearance.
                    .padding(12)
                    .background(.white, in: .rect(cornerRadius: 8))
            }
            Button(hasCopied ? "Copied" : "Copy Code") { copy(opened.code) }
            Text("It works once, until \(expires.formatted(date: .omitted, time: .shortened)).")
                .foregroundStyle(.secondary)
        case let .paired(name):
            Image(systemName: "checkmark.circle.fill")
                .font(.largeTitle)
                .foregroundStyle(.green)
            Text("“\(name)” is paired.")
        case let .failed(failure):
            Text(verbatim: failure)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var isPaired: Bool {
        if case .paired = step {
            return true
        }
        return false
    }

    /// Goes on until the code expires, or the sheet closes, which also takes macOS's question away.
    private func open() async {
        step = .confirming
        hasCopied = false
        do {
            let presence = Presence(kind: runner.setup?.presence ?? "system")
            let opened: OpenPairingResult = try await runner.client.request(
                "pairing/open", OpenPairing(presence: presence, byPerson: true)
            )
            let expires = try Date(fromRunner: opened.expiresAt)
            step = .showing(opened, qrCode: Self.qrCode(of: opened.code), expires: expires)
            try await Task.sleep(for: .seconds(max(expires.timeIntervalSinceNow, 0)))
            if !isPaired {
                step = .failed(String(localized: "The code expired before a device used it."))
            }
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled {
                step = .failed(FailureText.text(for: error, on: runner))
            }
        }
    }

    /// The runner would take the code until it expires otherwise.
    private func close() {
        guard case let .showing(opened, _, _) = step else {
            return
        }
        Task {
            let _: Nothing? = try? await runner.client.request(
                "pairing/close", ClosePairing(pairingId: opened.pairingId)
            )
        }
    }

    private func copy(_ code: String) {
        let item = NSPasteboardItem()
        item.setString(code, forType: .string)
        // Clipboard managers leave out what's marked with this: https://nspasteboard.org
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        NSPasteboard.general.clearContents()
        hasCopied = NSPasteboard.general.writeObjects([item])
    }

    private static func qrCode(of text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        // A screen isn't torn or stained, so the least error correction does, and keeps the code simple.
        filter.correctionLevel = "L"
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}
#endif
