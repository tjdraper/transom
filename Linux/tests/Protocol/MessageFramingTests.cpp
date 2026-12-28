#include "Protocol/Fixtures.h"
#include "Protocol/MessageEnvelope.h"
#include "Protocol/MessageFraming.h"
#include "Protocol/TextChanges.h"

#include <QJsonArray>
#include <QTest>

using namespace protocol;

class MessageFramingTests : public QObject {
    Q_OBJECT

private slots:
    void passesTheSharedFixture_data() {
        QTest::addColumn<QJsonObject>("test");
        QTest::addColumn<qsizetype>("limit");
        const QJsonObject table = fixture(QStringLiteral("framing.json"));
        const QJsonArray cases = table[u"cases"].toArray();
        QVERIFY(!cases.isEmpty());
        for (const auto& test : cases) {
            QTest::newRow(qPrintable(test[u"name"].toString()))
                << test.toObject() << static_cast<qsizetype>(table[u"limit"].toInteger());
        }
    }

    void passesTheSharedFixture() {
        QFETCH(QJsonObject, test);
        QFETCH(qsizetype, limit);
        FrameReader reader(limit);
        QStringList messages;
        bool isRefused = false;
        const QJsonArray pieces = test[u"pieces"].toArray();
        for (const auto& piece : pieces) {
            reader.append(QByteArray::fromBase64(piece.toString().toLatin1()));
            while (!isRefused) {
                const std::optional<QByteArray> body = reader.next();
                if (!body) {
                    break;
                }
                if (MessageEnvelope::decode(*body)) {
                    messages.append(QString::fromUtf8(*body));
                } else {
                    isRefused = true;
                }
            }
        }
        QCOMPARE(messages, test[u"messages"].toVariant().toStringList());
        QCOMPARE(isRefused || reader.isRefused(), test[u"refused"].toBool());
    }

    void takesALimitThatChanges() {
        const QByteArray body(kMaxUnauthenticatedMessageSize + 1, 'a');
        const std::optional<QByteArray> message = framed(body);
        QVERIFY(message.has_value());
        FrameReader reader(kMaxUnauthenticatedMessageSize);
        reader.setLimit(kMaxMessageSize);
        reader.append(message.value_or(QByteArray()));
        QCOMPARE(reader.next(), std::optional<QByteArray>(body));
    }

    void writesNothingTheOtherSideWouldRefuse() {
        QVERIFY(!framed({}).has_value());
        QVERIFY(!framed(QByteArray(kMaxMessageSize + 1, 'a')).has_value());
        QVERIFY(framed(QByteArray(kMaxMessageSize, 'a')).has_value());
    }

    void refusesWhatQtWouldAccept_data() {
        QTest::addColumn<QByteArray>("body");
        QTest::newRow("a raw newline in a string") << QByteArray("{\"a\":\"\n\"}");
        QTest::newRow("an unknown escape") << QByteArray(R"({"a":"\q"})");
        QTest::newRow("a number ending in a point") << QByteArray(R"({"a":1.})");
        QTest::newRow("a leading zero") << QByteArray(R"({"a":01})");
        QTest::newRow("a byte order mark first") << QByteArray("\xEF\xBB\xBF{}");
        QTest::newRow("an ID that isn't whole") << QByteArray(R"({"id":1.5})");
        QTest::newRow("a method that isn't text") << QByteArray(R"({"method":1})");
    }

    void refusesWhatQtWouldAccept() {
        QFETCH(QByteArray, body);
        QVERIFY(!MessageEnvelope::decode(body).has_value());
    }

    void keepsByteOrderMarksAndLargeNumbers() {
        const Change change{
            .start = {9007199254740993}, .end = {9007199254740993}, .text = "\xEF\xBB\xBF\xEF\xBB\xBFx"};
        const MessageEnvelope sent{.id = 9007199254740993, .params = change.toJson()};
        const std::optional<MessageEnvelope> read = MessageEnvelope::decode(sent.toJson());
        QVERIFY(read.has_value());
        const MessageEnvelope envelope = read.value_or(MessageEnvelope{});
        QCOMPARE(envelope.id, sent.id);
        QVERIFY(decoded<Change>(envelope.params) == std::optional<Change>(change));
    }
};

QTEST_GUILESS_MAIN(MessageFramingTests)
#include "MessageFramingTests.moc"
