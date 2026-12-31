#if os(macOS)
import SwiftUI
import TransomKit

/// This Mac's runner: whether it's on, the addresses it listens on, and the devices paired with it.
struct RunnerSettingsView: View {
    let runner: Runner

    @State private var devices: [PairedDevice] = []
    @State private var isAddingAddress = false
    @State private var isPairing = false
    @State private var isChanging = false
    @State private var revoking: PairedDevice?
    @State private var failure: String?

    private var listeners: [Listener] {
        runner.setup?.listeners ?? []
    }

    var body: some View {
        Form {
            Section {
                RunnerOnThisMacView()
                    .frame(maxWidth: .infinity)
                if let failure {
                    Text(verbatim: failure)
                        .foregroundStyle(.red)
                }
            }
            if runner.isConnected {
                addresses
                pairedDevices
            }
        }
        .formStyle(.grouped)
        .task(id: runner.isConnected) { await refresh() }
        .onChange(of: runner.lastPairing) { Task { await refresh() } }
        // The runner doesn't say when a device was last seen, or when an address that had failed works.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task { await refresh() }
        }
        .sheet(isPresented: $isAddingAddress) {
            AddAddressSheet(listening: listeners.map(\.address)) { address in
                listen(on: listeners.map(\.address) + [address.text])
            }
        }
        .sheet(isPresented: $isPairing) { PairingSheet(runner: runner) }
        .confirmationDialog(
            "Take away the access of “\(revoking?.name ?? "")”?", isPresented: isRevoking, presenting: revoking
        ) { device in
            Button("Take Away Access", role: .destructive) { revoke(device) }
        } message: { _ in
            Text("It’s disconnected right away. To use this Mac’s runner again, it has to be paired again.")
        }
    }

    private var addresses: some View {
        Section {
            ForEach(listeners, id: \.address) { listener in
                HStack {
                    Image(systemName: listener.isListening ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(listener.isListening ? .green : .orange)
                        .accessibilityLabel(listener.isListening ? "Listening" : "Not listening")
                    VStack(alignment: .leading) {
                        Text(verbatim: listener.address)
                            .textSelection(.enabled)
                        if let reason = listener.reason {
                            Text(verbatim: reason)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button { listen(on: listeners.map(\.address).filter { $0 != listener.address }) } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Stop listening there")
                    .accessibilityLabel("Stop listening on \(listener.address)")
                }
            }
            if listeners.isEmpty {
                Text("Only this Mac can reach its runner.")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Add Address…") { isAddingAddress = true }
            }
        } header: {
            Text("Addresses It Listens On")
        }
        .disabled(isChanging)
    }

    private var pairedDevices: some View {
        Section {
            ForEach(devices) { device in
                HStack {
                    VStack(alignment: .leading) {
                        Text(verbatim: device.name)
                        Text(details(of: device))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Revoke…") { revoking = device }
                        .accessibilityLabel("Revoke \(device.name)")
                }
            }
            if devices.isEmpty {
                Text("No device is paired.")
                    .foregroundStyle(.secondary)
            }
            HStack {
                if !listeners.contains(where: \.isListening) {
                    Text("Add an address first, so a device can reach this Mac.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Pair a Device…") { isPairing = true }
                    .disabled(!listeners.contains(where: \.isListening))
            }
        } header: {
            Text("Paired Devices")
        } footer: {
            Text("A paired device can edit files that later run, so pairing one is like giving it a login.")
                .foregroundStyle(.secondary)
        }
    }

    private func details(of device: PairedDevice) -> String {
        guard let seen = try? Date(fromRunner: device.lastSeenAt) else {
            return device.platform
        }
        let time = seen.formatted(date: .abbreviated, time: .shortened)
        return String(localized: "\(device.platform), last seen \(time)")
    }

    private var isRevoking: Binding<Bool> {
        Binding { revoking != nil } set: { isShown in
            if !isShown {
                revoking = nil
            }
        }
    }

    // MARK: Asking the runner

    private func refresh() async {
        guard runner.isConnected else {
            return
        }
        do {
            try await runner.readSetup()
            let list: PairedDeviceList = try await runner.client.request("devices/list", Nothing())
            devices = list.devices
        } catch is NotConnected {
            // It's asked again with the next connection.
            return
        } catch {
            failure = FailureText.text(for: error, on: runner)
        }
    }

    private func listen(on addresses: [String]) {
        ask {
            let _: Nothing = try await runner.client.request(
                "runner/setListeners", SetListeners(addresses: addresses, byPerson: true)
            )
        }
    }

    private func revoke(_ device: PairedDevice) {
        ask {
            let _: Nothing = try await runner.client.request("devices/revoke", RevokeDevice(deviceId: device.id))
        }
    }

    private func ask(_ request: @escaping () async throws -> Void) {
        isChanging = true
        failure = nil
        Task {
            do {
                try await request()
            } catch {
                failure = FailureText.text(for: error, on: runner)
            }
            await refresh()
            isChanging = false
        }
    }
}
#endif
