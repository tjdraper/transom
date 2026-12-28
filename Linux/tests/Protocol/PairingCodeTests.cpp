#include "Protocol/Fixtures.h"
#include "Protocol/PairingCode.h"

#include <QJsonArray>
#include <QTest>

class PairingCodeTests : public QObject {
    Q_OBJECT

private slots:
    void passesTheSharedFixture_data() {
        QTest::addColumn<QJsonObject>("test");
        const QJsonArray cases = fixture(QStringLiteral("pairing-code.json"))[u"cases"].toArray();
        QVERIFY(!cases.isEmpty());
        for (const auto& test : cases) {
            QTest::newRow(qPrintable(test[u"name"].toString())) << test.toObject();
        }
    }

    void passesTheSharedFixture() {
        QFETCH(QJsonObject, test);
        const auto code = protocol::PairingCode::decode(test[u"code"].toString());
        QCOMPARE(!code.has_value(), test[u"refused"].toBool());
        if (!code) {
            return;
        }
        const QJsonObject holds = test[u"holds"].toObject();
        QCOMPARE(code->name, holds[u"name"].toString());
        QCOMPARE(code->addresses, holds[u"addresses"].toVariant().toStringList());
        QCOMPARE(code->keyHash, holds[u"keyHash"].toString());
        QCOMPARE(code->token, holds[u"token"].toString());
        QCOMPARE(code->expiresAt, QDateTime::fromString(holds[u"expiresAt"].toString(), Qt::ISODate));
    }
};

QTEST_GUILESS_MAIN(PairingCodeTests)
#include "PairingCodeTests.moc"
