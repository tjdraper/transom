#if os(iOS)
import TransomCore
import UIKit
import UniformTypeIdentifiers

@main
final class TouchAppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = TouchSceneDelegate.self
        return configuration
    }
}

final class TouchSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UINavigationController(rootViewController: SampleListController())
        window.makeKeyAndVisible()
        self.window = window
    }
}

/// Lists the files copied into the app's Documents folder.
final class SampleListController: UITableViewController {
    private var files: [URL] = []
    private var benchmark: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Transom Prototype"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Measure", menu: UIMenu(children: [
                UIAction(title: "Transom") { [weak self] _ in self?.measure(usesTextKit: false, output: nil) },
                UIAction(title: "UITextView") { [weak self] _ in self?.measure(usesTextKit: true, output: nil) },
            ]))
        files = (try? FileManager.default.contentsOfDirectory(at: .documentsDirectory, includingPropertiesForKeys: nil)) ?? []
        files = files.filter { $0.pathExtension != "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let options = LaunchOptions(arguments: CommandLine.arguments)
        guard benchmark == nil, presentedViewController == nil else { return }
        if options.benchmarkFolder != nil {
            measure(usesTextKit: options.usesTextKit, output: options.output)
        } else if let name = options.files.first, let file = files.first(where: { $0.lastPathComponent == name }) {
            open(file)
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { files.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.text = files[indexPath.row].lastPathComponent
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { open(files[indexPath.row]) }

    private func open(_ file: URL) {
        let model = EditorModel()
        guard model.open(path: file.path) else { return }
        navigationController?.pushViewController(EditorController(model: model, title: file.lastPathComponent), animated: false)
    }

    private func measure(usesTextKit: Bool, output: String?) {
        benchmark = Task {
            let controller = BenchmarkController(usesTextKit: usesTextKit, output: output ?? "results.json")
            controller.modalPresentationStyle = .fullScreen
            present(controller, animated: false)
            await controller.run()
        }
    }
}

final class EditorController: UIViewController {
    private let editor: TouchEditorView

    init(model: EditorModel, title: String) {
        editor = TouchEditorView(model: model)
        super.init(nibName: nil, bundle: nil)
        self.title = title
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "text.word.spacing"), primaryAction: UIAction { [weak self] _ in
                self?.editor.isWrapping.toggle()
            })
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used from a nib") }

    override func loadView() { view = editor }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        editor.canvas.becomeFirstResponder()
    }
}
#endif
