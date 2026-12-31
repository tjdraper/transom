#if os(macOS)
import SwiftUI

/// The fonts for code in the order they're preferred, each with what looks right in it, and the files that can't be
/// used as one.
struct FontSettingsView: View {
    private var fonts: FontSettings {
        Settings.shared.display.fonts
    }

    var body: some View {
        List {
            Section {
                ForEach(Array(fonts.chosen.enumerated()), id: \.element.name) { index, choice in
                    FontRow(choice: choice, isInUse: index == fonts.indexInUse, isHere: isHere(choice)) {
                        change(index, $0)
                    } move: { step in
                        move(from: IndexSet(integer: index), to: step < 0 ? index - 1 : index + 2)
                    } remove: {
                        changeList { $0.remove(at: index) }
                    }
                    .moveDisabled(fonts.chosen.count < 2)
                }
                .onMove(perform: move)
                HStack(spacing: 12) {
                    AddFontButton()
                        .fixedSize()
                    Text(hint)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } header: {
                HStack {
                    Text("Fonts, in the Order You Prefer Them")
                    Spacer()
                    OnlyHereButton(names: [FontSettings.chosenName])
                }
            }
            Section {
                FontRow(choice: fonts.system, isInUse: fonts.indexInUse == nil, isHere: true) { change(nil, $0) }
            } header: {
                HStack {
                    Text("When None of Them Is Here")
                    Spacer()
                    OnlyHereButton(names: [FontSettings.systemName])
                }
            }
            problems
        }
    }

    private var hint: LocalizedStringKey {
        fonts.chosen.isEmpty
            ? "Add the fonts you like to read code in."
            : "The first one that a device has is used. Drag to change the order."
    }

    @ViewBuilder private var problems: some View {
        let problems = FontLibrary.shared.problems
        if !problems.isEmpty {
            Section("Files with Problems") {
                ForEach(problems, id: \.file) { file, problem in
                    ProblemRow(file: file, problem: problem.text)
                }
            }
        }
    }

    private func isHere(_ choice: FontSettings.Choice) -> Bool {
        choice.name.flatMap(FontLibrary.shared.family) != nil
    }

    private func change(_ index: Int?, _ change: (inout FontSettings.Choice) -> Void) {
        // The list can have changed on another device since the row was shown.
        guard index.map(fonts.chosen.indices.contains) != false else {
            return
        }
        SettingsAlert.showIfNeeded(for: .settings) {
            try Settings.shared.changeDisplay { $0.fonts.change(index, change) }
        }
    }

    private func move(from places: IndexSet, to place: Int) {
        changeList { fonts in
            guard places.allSatisfy(fonts.indices.contains), (0 ... fonts.count).contains(place) else {
                return
            }
            fonts.move(fromOffsets: places, toOffset: place)
        }
    }

    private func changeList(_ change: (inout [FontSettings.Choice]) -> Void) {
        SettingsAlert.showIfNeeded(for: .settings) {
            try Settings.shared.changeDisplay { change(&$0.fonts.chosen) }
        }
    }
}

private extension FontLibrary.Problem {
    var text: String {
        switch self {
        case .notAFont: String(localized: "Not a font, or damaged")
        case .notMonospaced: String(localized: "Not monospaced, so it’s only for Markdown previews")
        }
    }
}

private struct FontRow: View {
    let choice: FontSettings.Choice
    let isInUse: Bool
    let isHere: Bool
    let change: ((inout FontSettings.Choice) -> Void) -> Void
    var move: ((Int) -> Void)?
    var remove: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "checkmark")
                    .opacity(isInUse ? 1 : 0)
                    .accessibilityLabel(isInUse ? "In use" : "Not in use")
                Text(verbatim: choice.name ?? String(localized: "System Font (SF Mono)"))
                    .font(sample)
                if !isHere {
                    Text("Not on this Mac")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let remove {
                    Button(action: remove) { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help("Remove from the list")
                        .accessibilityLabel("Remove \(choice.name ?? "") from the list")
                }
            }
            HStack(spacing: 16) {
                Stepper(value: size, in: FontSettings.Choice.sizes, step: 1) {
                    Text("\(Double(choice.size).formatted()) pt")
                        .monospacedDigit()
                }
                .fixedSize()
                .accessibilityLabel("Size")
                Stepper {
                    Text("\(spacing) line spacing")
                        .monospacedDigit()
                } onIncrement: {
                    change { $0.stepLineSpacing(isUp: true) }
                } onDecrement: {
                    change { $0.stepLineSpacing(isUp: false) }
                }
                .fixedSize()
                Toggle("Ligatures", isOn: Binding { choice.hasLigatures } set: { hasLigatures in
                    change { $0.hasLigatures = hasLigatures }
                })
            }
            .padding(.leading, 22)
        }
        .padding(.vertical, 4)
        .contextMenu {
            if let move, let remove {
                Button("Move Up") { move(-1) }
                Button("Move Down") { move(1) }
                Button("Remove from List", action: remove)
            }
        }
    }

    private var sample: Font {
        let family = choice.name == nil ? FontFamily.system : choice.name.flatMap(FontLibrary.shared.family)
        return family?.font(size: 14).map(Font.init) ?? .system(size: 14)
    }

    private var spacing: String {
        Double(choice.lineSpacing).formatted(.number.precision(.fractionLength(1 ... 2)))
    }

    private var size: Binding<CGFloat> {
        Binding { choice.size } set: { size in change { $0.size = size } }
    }
}
#endif
