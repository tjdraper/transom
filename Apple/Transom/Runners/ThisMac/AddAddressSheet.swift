#if os(macOS)
import SwiftUI

/// Chooses another address for this Mac's runner to listen on.
struct AddAddressSheet: View {
    private enum Choice: Hashable {
        case address(String)
        case typed
    }

    /// Those it listens on already.
    let listening: [String]
    let add: (ListeningAddress) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var here = MacAddress.all()
    @State private var choice = Choice.typed
    @State private var typed = ""
    @State private var port = ListeningAddress.ordinaryPort

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add an Address")
                .font(.headline)
            Text("""
            Devices reach this Mac’s runner at the addresses it listens on. Only devices you’ve paired can use it, and \
            everything is encrypted.
            """)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Form {
                Picker("Address", selection: $choice) {
                    ForEach(here) { address in
                        Text(verbatim: "\(address.address) (\(address.network))").tag(Choice.address(address.address))
                    }
                    Divider()
                    Text("Another…").tag(Choice.typed)
                }
                if choice == .typed {
                    TextField("IP address", text: $typed, prompt: Text(verbatim: "100.64.0.2"))
                        .autocorrectionDisabled()
                }
                TextField("Port", value: $port, format: .number.grouping(.never))
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    if let address {
                        add(address)
                        dismiss()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(address.map { listening.contains($0.text) } ?? true)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            let unused = here.first { address in
                ListeningAddress(address.address).map { !listening.contains($0.text) } ?? false
            }
            choice = unused.map { .address($0.address) } ?? .typed
        }
    }

    private var address: ListeningAddress? {
        switch choice {
        case let .address(address): ListeningAddress(address, port: port)
        case .typed: ListeningAddress(typed, port: port)
        }
    }
}
#endif
