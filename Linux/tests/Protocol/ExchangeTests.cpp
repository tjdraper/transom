#include "Protocol/ExchangeDevice.h"
#include "Protocol/Fixtures.h"

#include <QDir>
#include <QJsonArray>
#include <QTest>

#include <algorithm>

namespace {

bool isMalformed(const QJsonArray& steps) {
    return std::ranges::any_of(steps, [](const auto& step) { return step.toObject()[u"malformed"].toBool(); });
}

} // namespace

// Plays the runner's side of every exchange that a proper client can have.
class ExchangeTests : public QObject {
    Q_OBJECT

private slots:
    void passesTheSharedFixture_data() {
        QTest::addColumn<QJsonObject>("exchange");
        const QStringList files = QDir(QStringLiteral(FIXTURES "/exchanges")).entryList({QStringLiteral("*.json")});
        QVERIFY(!files.isEmpty());
        for (const QString& file : files) {
            const QJsonObject exchange = fixture(QStringLiteral("exchanges/") + file);
            QVERIFY2(!exchange[u"steps"].toArray().isEmpty(), qPrintable(file));
            if (!isMalformed(exchange[u"steps"].toArray())) {
                QTest::newRow(qPrintable(file)) << exchange;
            }
        }
    }

    void passesTheSharedFixture() {
        QFETCH(QJsonObject, exchange);
        ExchangeNames names;
        std::map<QString, std::unique_ptr<ExchangeDevice>> devices;
        const QJsonObject connections = exchange[u"connections"].toObject();
        for (auto connection = connections.begin(); connection != connections.end(); ++connection) {
            devices[connection.key()] =
                std::make_unique<ExchangeDevice>(connection.key(), connection.value().toObject(), names);
        }
        const QJsonArray steps = exchange[u"steps"].toArray();
        for (qsizetype index = 0; index < steps.size(); ++index) {
            const QJsonObject step = steps[index].toObject();
            if (step.contains(u"disk") || step.contains(u"losesData")) {
                continue;
            }
            const auto device = devices.find(step[u"on"].toString());
            QVERIFY(device != devices.end());
            const Failure failure = device->second->take(step);
            QVERIFY2(
                !failure,
                qPrintable(
                    QStringLiteral("step %1, on %2: %3").arg(index).arg(device->first, failure.value_or(QString()))));
        }
        for (const auto& [name, device] : devices) {
            const Failure failure = device->expectNothing();
            QVERIFY2(!failure, qPrintable(name + u": " + failure.value_or(QString())));
        }
    }
};

QTEST_GUILESS_MAIN(ExchangeTests)
#include "ExchangeTests.moc"
