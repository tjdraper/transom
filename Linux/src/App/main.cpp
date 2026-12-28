#include <QGuiApplication>
#include <QQmlApplicationEngine>

int main(int argc, char** argv) {
    const QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationName(QStringLiteral("transom-app"));
    QGuiApplication::setApplicationDisplayName(QStringLiteral("Transom"));
    // The desktop entry's name, which is how Wayland finds the window's icon.
    QGuiApplication::setDesktopFileName(QStringLiteral("transom"));

    QQmlApplicationEngine engine;
    engine.loadFromModule("Transom", "Main");
    return engine.rootObjects().isEmpty() ? 1 : QGuiApplication::exec();
}
