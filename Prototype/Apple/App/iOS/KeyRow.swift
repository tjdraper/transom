#if os(iOS)
import TransomCore
import CxxStdlib
import UIKit

/// The row above the keyboard, with the keys a phone's keyboard hides.
final class KeyRow: UIInputView {
    init(canvas: TouchTextCanvas) {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 44), inputViewStyle: .keyboard)
        let glass = UIVisualEffectView(effect: UIGlassEffect())
        glass.cornerConfiguration = .capsule()
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        let stack = UIStackView()
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        glass.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            glass.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 8),
            glass.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: glass.contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -8),
        ])

        func add(_ title: String, image: String? = nil, action: @escaping (TouchTextCanvas) -> Void) {
            var configuration = UIButton.Configuration.plain()
            configuration.contentInsets = .zero
            if let image {
                configuration.image = UIImage(systemName: image)
            } else {
                configuration.title = title
            }
            let button = UIButton(
                configuration: configuration,
                primaryAction: UIAction { [weak canvas] _ in
                    if let canvas { action(canvas) }
                })
            button.accessibilityLabel = title
            stack.addArrangedSubview(button)
        }
        add("Tab", image: "arrow.right.to.line") { canvas in
            canvas.changeText { canvas.document.insertText(std.string("    ")) }
        }
        add("Left", image: "arrow.left") { $0.move(.Left) }
        add("Right", image: "arrow.right") { $0.move(.Right) }
        for character in ["{", "}", "(", ")", "$", ";"] {
            add(character) { canvas in canvas.changeText { canvas.document.insertText(std.string(character)) } }
        }
        add("Add cursor below", image: "text.append") { $0.addCursorBelow() }
        add("Undo", image: "arrow.uturn.backward") { $0.undoEdit() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used from a nib") }
}
#endif
