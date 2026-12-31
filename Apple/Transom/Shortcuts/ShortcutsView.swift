#if os(macOS)
import SwiftUI

/// The settings for every command's shortcuts.
struct ShortcutsView: View {
    private static let searching = "search"

    /// Shortcuts that were pressed for a command, and that others already have.
    private struct Taken {
        let command: Command
        let shortcut: Shortcut
        let replaced: Shortcut?
        let others: [Command]
    }

    @State private var typed = ""
    @State private var pressed: Shortcut?
    @State private var filter = ShortcutList.Filter.all
    @State private var recording = KeyRecording()
    @State private var taken: Taken?
    @State private var isResettingAll = false

    private var settings: ShortcutSettings {
        Settings.shared.shortcuts
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            list
            Divider()
            footer
        }
        .frame(minWidth: 520, minHeight: 360)
        .onDisappear { recording.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            recording.stop()
        }
        .alert(takenTitle, isPresented: isTaken, presenting: taken) { taken in
            Button("Use It Here") { use(taken) }
            Button("Cancel", role: .cancel) { self.taken = nil }
        } message: { taken in
            Text("“\(taken.command.title)” gets it, and \(names(of: taken.others)) won’t have it any more.")
        }
        .alert("Reset every shortcut?", isPresented: $isResettingAll) {
            Button("Reset All", role: .destructive) {
                change(Command.all.filter(settings.isChanged).map { ($0, nil) })
            }
            Button("Cancel", role: .cancel) { isResettingAll = false }
        } message: {
            Text("They go back to Transom’s own.")
        }
    }

    // MARK: Looking for one

    private var searchBar: some View {
        HStack(spacing: 8) {
            if let pressed {
                Button { self.pressed = nil } label: {
                    Label(pressed.symbols, systemImage: "xmark.circle.fill")
                }
                .help("Show every shortcut")
            } else {
                TextField("Search", text: $typed, prompt: Text("Search by name"))
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
            }
            Button {
                recording.start(for: Self.searching) {
                    pressed = $0
                    typed = ""
                }
            } label: {
                if recording.purpose == Self.searching {
                    Text(verbatim: recording.held.isEmpty ? String(localized: "Press Keys…") : recording.held)
                } else {
                    Label("Search by Keys", systemImage: "keyboard")
                }
            }
            if pressed != nil {
                Spacer()
            }
            Picker("Show", selection: $filter) {
                ForEach(ShortcutList.Filter.allCases, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .padding(12)
    }

    private var list: some View {
        let sections = ShortcutList(settings, typed: typed, pressed: pressed, filter: filter).sections
        return List {
            ForEach(sections) { section in
                Section(section.title) {
                    ForEach(section.commands, id: \.id) { row(for: $0) }
                }
            }
        }
        .overlay {
            if sections.isEmpty {
                Text("No matching shortcuts")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var footer: some View {
        HStack {
            Text("Click a shortcut to change it.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Reset All…") { isResettingAll = true }
                .disabled(settings.changed.isEmpty)
        }
        .padding(12)
    }

    // MARK: A command

    private func row(for command: Command) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: command.nameInMenu)
                .lineLimit(1)
            Spacer(minLength: 12)
            if settings.isChanged(command) {
                Button { change([(command, nil)]) } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.borderless)
                    .help("Reset to \(standard(of: command))")
                    .accessibilityLabel("Reset the shortcut of \(command.title)")
            }
            ForEach(settings.of(command), id: \.self) { chip(for: $0, of: command) }
            addButton(for: command)
            OnlyHereButton(names: [command.id], in: .shortcuts)
        }
        .frame(minHeight: 24)
        .contextMenu {
            if Settings.shared.folder.isShared {
                OnlyHereToggle(names: [command.id], in: .shortcuts)
            }
        }
    }

    private func chip(for shortcut: Shortcut, of command: Command) -> some View {
        let others = settings.conflicts(of: command, over: shortcut)
        let purpose = "\(command.id) \(shortcut.text)"
        return HStack(spacing: 4) {
            if !others.isEmpty {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help("Also the shortcut of \(names(of: others))")
                    .accessibilityLabel("Also the shortcut of \(names(of: others))")
            }
            Button {
                recording.start(for: purpose) { record($0, for: command, replacing: shortcut) }
            } label: {
                Text(verbatim: recording.purpose == purpose ? waiting : shortcut.symbols)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Change \(shortcut.symbols), the shortcut of \(command.title)")
            Button { change([(command, settings.of(command).filter { $0 != shortcut })]) } label: {
                Image(systemName: "xmark")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove")
            .accessibilityLabel("Remove \(shortcut.symbols) from \(command.title)")
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(.fill.tertiary, in: .rect(cornerRadius: 5))
    }

    private func addButton(for command: Command) -> some View {
        Button {
            recording.start(for: command.id) { record($0, for: command, replacing: nil) }
        } label: {
            if recording.purpose == command.id {
                Text(verbatim: waiting)
            } else {
                Image(systemName: "plus")
            }
        }
        .buttonStyle(.borderless)
        .help("Add a shortcut")
        .accessibilityLabel("Add a shortcut for \(command.title)")
    }

    private var waiting: String {
        recording.held.isEmpty ? String(localized: "Press Keys…") : recording.held
    }

    private func standard(of command: Command) -> String {
        command.standardShortcuts.isEmpty
            ? String(localized: "no shortcut") : command.standardShortcuts.map(\.symbols).formatted()
    }

    private func names(of commands: [Command]) -> String {
        commands.map { String(localized: "“\($0.title)”") }.formatted()
    }

    // MARK: Changing one

    private var isTaken: Binding<Bool> {
        Binding { taken != nil } set: { isShown in
            if !isShown {
                taken = nil
            }
        }
    }

    private var takenTitle: String {
        guard let taken else {
            return ""
        }
        return String(localized: "\(taken.shortcut.symbols) is the shortcut of \(names(of: taken.others))")
    }

    private func record(_ shortcut: Shortcut, for command: Command, replacing replaced: Shortcut?) {
        let taken = Taken(
            command: command, shortcut: shortcut, replaced: replaced,
            others: settings.conflicts(of: command, over: shortcut)
        )
        if taken.others.isEmpty {
            use(taken)
        } else {
            self.taken = taken
        }
    }

    private func use(_ taken: Taken) {
        var shortcuts = settings.of(taken.command)
        if let index = taken.replaced.flatMap(shortcuts.firstIndex) {
            shortcuts[index] = taken.shortcut
        } else {
            shortcuts.append(taken.shortcut)
        }
        change([(taken.command, shortcuts)] + taken.others.map { other in
            (other, settings.of(other).filter { $0 != taken.shortcut })
        })
        self.taken = nil
    }

    private func change(_ changes: [(command: Command, shortcuts: [Shortcut]?)]) {
        SettingsAlert.showIfNeeded(for: .shortcuts) {
            try Settings.shared.changeShortcuts(changes)
        }
    }
}

private extension ShortcutList.Filter {
    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .changed: String(localized: "Changed")
        case .conflicts: String(localized: "Conflicts")
        }
    }
}
#endif
