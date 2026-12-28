#include "EditorAccessibility.h"
#include "EditorBenchmark.h"
#include "EditorItem.h"

#include <QAccessible>
#include <QCommandLineParser>
#include <QFile>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickWindow>

#include <cmath>
#include <cstdio>
#include <unistd.h>

namespace {

// Milliseconds since the system started this process, which includes loading its libraries.
long long processAge() {
    QFile status(QStringLiteral("/proc/self/stat"));
    QFile uptime(QStringLiteral("/proc/uptime"));
    if (!status.open(QIODevice::ReadOnly) || !uptime.open(QIODevice::ReadOnly)) {
        return -1;
    }
    const double startTicks = status.readAll().split(' ').value(21).toDouble();
    const double seconds = uptime.readAll().split(' ').value(0).toDouble();
    return std::llround((seconds - startTicks / static_cast<double>(sysconf(_SC_CLK_TCK))) * 1000);
}

} // namespace

int main(int argc, char** argv) {
    const QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationName(QStringLiteral("transom-prototype"));
    QCommandLineParser parser;
    parser.addPositionalArgument(QStringLiteral("file"), QStringLiteral("The file to open."));
    parser.addOption({QStringLiteral("benchmark"), QStringLiteral("Measure with the samples in <folder>."),
                      QStringLiteral("folder")});
    parser.addOption(
        {QStringLiteral("output"), QStringLiteral("Write the results to <file>."), QStringLiteral("file")});
    parser.addOption({QStringLiteral("measure-launch"), QStringLiteral("Print how long the first frame took.")});
    parser.addHelpOption();
    parser.process(app);

    QAccessible::installFactory(EditorAccessibility::create);
    QQmlApplicationEngine engine;
    engine.loadFromModule("Transom.Prototype", "Main");
    if (engine.rootObjects().isEmpty()) {
        return 1;
    }
    auto* window = qobject_cast<QQuickWindow*>(engine.rootObjects().constFirst());
    auto* editor = window->findChild<EditorItem*>(QStringLiteral("editor"));
    if (parser.isSet(QStringLiteral("benchmark"))) {
        auto* benchmark = new EditorBenchmark(editor, parser.value(QStringLiteral("benchmark")),
                                              parser.value(QStringLiteral("output")));
        QObject::connect(benchmark, &EditorBenchmark::finished, &app, &QCoreApplication::quit, Qt::QueuedConnection);
        QMetaObject::invokeMethod(benchmark, &EditorBenchmark::start, Qt::QueuedConnection);
    } else if (!parser.positionalArguments().isEmpty()) {
        editor->openFile(parser.positionalArguments().constFirst());
    }
    if (parser.isSet(QStringLiteral("measure-launch"))) {
        QObject::connect(window, &QQuickWindow::frameSwapped, window, [] {
            std::printf("Launched to a drawn window in %lld ms\n", processAge());
            QCoreApplication::quit();
        });
    }
    return QGuiApplication::exec();
}
