#if os(macOS)
import AppKit
import SwiftUI
import TransomKit

final class RunnersWindow {
    private let runners: Runners
    private var window: NSWindow?

    init(runners: Runners) {
        self.runners = runners
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: RunnersView(runners: runners)))
        window.title = String(localized: "Runners")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.setContentSize(NSSize(width: 640, height: 400))
        window.center()
        return window
    }
}

private struct RunnersView: View {
    let runners: Runners

    @State private var selected: String? = Runner.thisMacID
    @State private var isAdding = false

    var body: some View {
        NavigationSplitView {
            List(runners.all, selection: $selected) { runner in
                Label {
                    Text(verbatim: runner.name)
                } icon: {
                    Image(systemName: runner.isThisMac ? "laptopcomputer" : "desktopcomputer")
                }
                .badge(runner.isConnected ? nil : Text(Image(systemName: "bolt.horizontal.circle")))
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 200)
            .toolbar {
                Button("Add Runner…", systemImage: "plus") { isAdding = true }
            }
        } detail: {
            if let runner = selected.flatMap(runners.runner(withID:)) {
                RunnerDetail(runners: runners, runner: runner)
                    .id(runner.id)
            } else {
                ContentUnavailableView("No Runner Selected", systemImage: "desktopcomputer")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let failure = runners.failure {
                Text(verbatim: failure)
                    .foregroundStyle(.red)
                    .padding(8)
            }
        }
        .sheet(isPresented: $isAdding) {
            AddRunnerSheet(runners: runners) { selected = $0.id }
        }
        .frame(minWidth: 520, minHeight: 300)
    }
}

private struct RunnerDetail: View {
    let runners: Runners
    let runner: Runner

    @State private var name = ""
    @State private var isForgetting = false
    @State private var failure: String?

    var body: some View {
        Form {
            Section {
                if !runner.isThisMac {
                    TextField("Name", text: $name)
                        .onSubmit { runners.rename(runner, to: name) }
                }
                LabeledContent("Status") {
                    Text(verbatim: status)
                }
                if case let .connected(info) = runner.state {
                    LabeledContent("Computer") { Text(verbatim: info.name) }
                    LabeledContent("Version") { Text(verbatim: info.version) }
                }
                if let addresses = runner.paired?.addresses {
                    LabeledContent("Addresses") { Text(verbatim: addresses.joined(separator: "\n")) }
                }
            }
            if runner.isThisMac {
                Section {
                    RunnerOnThisMacView()
                        .frame(maxWidth: .infinity)
                    Button("Addresses and Paired Devices…") {
                        (NSApp.delegate as? AppDelegate)?.showSettings(at: .runner)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                Section {
                    HStack {
                        Button("Try Again") { runner.retry() }
                            .disabled(runner.isConnected)
                        Spacer()
                        Button("Remove…", role: .destructive) { isForgetting = true }
                    }
                }
            }
            if let failure {
                Text(verbatim: failure)
                    .foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
        .onAppear { name = runner.name }
        .onDisappear { runners.rename(runner, to: name) }
        .confirmationDialog("Remove “\(runner.name)”?", isPresented: $isForgetting) {
            Button("Remove", role: .destructive, action: forget)
        } message: {
            Text("""
            Its projects stay as they are. To use it again, pair with it again. \
            Edits it hasn’t received yet stay on this Mac until then.
            """)
        }
    }

    private var status: String {
        switch runner.state {
        case .connecting: String(localized: "Connecting…")
        case .connected: String(localized: "Connected")
        case .offline: String(localized: "Can’t be reached")
        case let .refused(refusal): FailureText.text(for: refusal)
        }
    }

    private func forget() {
        do {
            try runners.forget(runner)
        } catch {
            failure = FailureText.text(for: error)
        }
    }
}
#endif
