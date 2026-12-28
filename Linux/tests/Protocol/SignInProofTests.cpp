#include "Protocol/Fixtures.h"
#include "Protocol/SignInProof.h"

#include <QJsonArray>
#include <QTest>

// Only the runner verifies signatures, so only what's signed is checked here.
class SignInProofTests : public QObject {
    Q_OBJECT

private slots:
    void passesTheSharedFixture() {
        const QJsonObject table = fixture(QStringLiteral("signing.json"));
        const QByteArray publicKey = QByteArray::fromBase64(table[u"publicKey"].toString().toLatin1());
        QCOMPARE(protocol::keyHash(publicKey), table[u"publicKeyHash"].toString());
        const QJsonArray cases = table[u"cases"].toArray();
        QVERIFY(!cases.isEmpty());
        for (const auto& test : cases) {
            if (!test[u"accepted"].toBool()) {
                continue;
            }
            const QByteArray text = protocol::signInText(test[u"keyHash"].toString(), test[u"deviceId"].toString(),
                                                         test[u"nonce"].toString());
            QCOMPARE(text, table[u"signed"].toString().toUtf8());
        }
    }
};

QTEST_GUILESS_MAIN(SignInProofTests)
#include "SignInProofTests.moc"
