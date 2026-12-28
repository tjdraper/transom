#include "Protocol/ProtocolVersions.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTest>

namespace {

ProtocolVersions versions(const QJsonValue& value) {
    return {.version = value[u"version"].toInt(), .oldest = value[u"oldest"].toInt()};
}

QString name(ProtocolAgreement agreement) {
    switch (agreement) {
    case ProtocolAgreement::Compatible:
        return QStringLiteral("compatible");
    case ProtocolAgreement::UpdateApp:
        return QStringLiteral("updateApp");
    case ProtocolAgreement::UpdateRunner:
        return QStringLiteral("updateRunner");
    }
    return {};
}

} // namespace

class ProtocolVersionsTests : public QObject {
    Q_OBJECT

private slots:
    void passesTheSharedFixture() {
        QFile file(QStringLiteral(FIXTURES "/versions.json"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const QJsonObject fixture = QJsonDocument::fromJson(file.readAll()).object();
        const QJsonArray cases = fixture[u"cases"].toArray();

        QCOMPARE(ProtocolVersions::current(), versions(fixture[u"current"]));
        QVERIFY(!cases.isEmpty());
        for (const auto& test : cases) {
            const auto agreement = ProtocolVersions::agreement(versions(test[u"app"]), versions(test[u"runner"]));
            QVERIFY2(name(agreement) == test[u"agreement"].toString(), qPrintable(test[u"name"].toString()));
        }
    }
};

QTEST_GUILESS_MAIN(ProtocolVersionsTests)
#include "ProtocolVersionsTests.moc"
