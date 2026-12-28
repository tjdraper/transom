#include <QQmlApplicationEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTest>

class WindowTests : public QObject {
    Q_OBJECT

private slots:
    void showsTheMessageFromTheCore() {
        QQmlApplicationEngine engine;
        engine.loadFromModule("Transom", "Main");
        QCOMPARE(engine.rootObjects().size(), 1);

        const auto* window = qobject_cast<QQuickWindow*>(engine.rootObjects().constFirst());
        QVERIFY(window != nullptr);
        const auto* message = window->findChild<QQuickItem*>(QStringLiteral("message"));
        QVERIFY(message != nullptr);
        QCOMPARE(message->property("text").toString(),
                 QStringLiteral("Transom is still being built.\nThere's nothing to open yet."));
    }
};

QTEST_MAIN(WindowTests)
#include "WindowTests.moc"
