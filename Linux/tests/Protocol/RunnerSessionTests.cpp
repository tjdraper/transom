#include "Protocol/RunnerSession.h"

#include <QJsonArray>
#include <QJsonObject>
#include <QTest>

using namespace protocol;

namespace {

SessionOptions options() {
    return {.client = {}, .identity = {}, .newId = [] { return QStringLiteral("e_1"); }};
}

// Sends the next message, and takes the answer to it, which has a result or an error.
Problem answer(RunnerSession& session, const QString& member, const QJsonObject& value) {
    const Outgoing outgoing = session.next();
    if (!outgoing.message) {
        return QStringLiteral("nothing was sent");
    }
    MessageEnvelope envelope{.id = outgoing.message->id};
    if (member == u"error") {
        envelope.error = decoded<ProtocolError>(value);
    } else {
        envelope.result = value;
    }
    return session.receive(envelope);
}

void greet(RunnerSession& session) {
    session.connected();
    const QJsonObject version{{QStringLiteral("version"), 1}, {QStringLiteral("oldest"), 1}};
    answer(session, QStringLiteral("result"),
           {{QStringLiteral("protocol"), version}, {QStringLiteral("signedIn"), true}});
}

QJsonObject opened() {
    const DocumentState state{.path = QStringLiteral("/good"), .file = QStringLiteral("present"), .conflicts = {}};
    return {{QStringLiteral("documentId"), QStringLiteral("doc_1")},
            {QStringLiteral("version"), 1},
            {QStringLiteral("size"), 1},
            {QStringLiteral("lines"), 1},
            {QStringLiteral("text"), QStringLiteral("a")},
            {QStringLiteral("state"), state.toJson()}};
}

QJsonObject refusal() {
    return {{QStringLiteral("code"), 1020}, {QStringLiteral("message"), QStringLiteral("no")}};
}

qsizetype savedCount(const Outgoing& outgoing) {
    const MessageEnvelope message = outgoing.message.value_or(MessageEnvelope{});
    return message.method == u"documents/save" ? message.params.toObject()[u"documents"].toArray().size() : 0;
}

QString nextMethod(RunnerSession& session) {
    return session.next().message.value_or(MessageEnvelope{}).method;
}

} // namespace

class RunnerSessionTests : public QObject {
    Q_OBJECT

private slots:
    void aDocumentThatCantBeOpenedAndIsClosedIsLetGo() {
        RunnerSession session(options());
        greet(session);
        std::weak_ptr<OpenDocument> released;
        {
            const auto refused = session.open(QStringLiteral("/refused"));
            const auto good = session.open(QStringLiteral("/good"));
            QVERIFY(!answer(session, QStringLiteral("error"), refusal()));
            QVERIFY(!answer(session, QStringLiteral("result"), opened()));
            session.save({refused, good});
            refused->close();
            released = refused;
        }
        QCOMPARE(savedCount(session.next()), 1);
        QVERIFY(released.expired());
    }

    void aStoppedDocumentBlocksNoSave() {
        RunnerSession session(options());
        greet(session);
        const auto refused = session.open(QStringLiteral("/refused"));
        const auto good = session.open(QStringLiteral("/good"));
        QVERIFY(!answer(session, QStringLiteral("error"), refusal()));
        QVERIFY(!answer(session, QStringLiteral("result"), opened()));
        session.save({refused, good});
        QCOMPARE(savedCount(session.next()), 1);
    }

    void aRefusedDocumentIsTriedAgain() {
        RunnerSession session(options());
        greet(session);
        const auto refused = session.open(QStringLiteral("/refused"));
        QVERIFY(!answer(session, QStringLiteral("error"), refusal()));

        QCOMPARE(session.open(QStringLiteral("/refused")), refused);

        QVERIFY(!refused->refusal());
        QCOMPARE(nextMethod(session), QStringLiteral("document/open"));
    }

    void aClosedDocumentStaysClosedWhenTheConnectionDrops() {
        RunnerSession session(options());
        greet(session);
        std::weak_ptr<OpenDocument> released;
        {
            const auto good = session.open(QStringLiteral("/good"));
            QVERIFY(!answer(session, QStringLiteral("result"), opened()));
            good->close();
            released = good;
        }
        QCOMPARE(nextMethod(session), QStringLiteral("document/close"));

        session.disconnected();

        QVERIFY(released.expired());
    }

    void aFileIsntClosedWhileAnotherIsOpening() {
        RunnerSession session(options());
        greet(session);
        const auto good = session.open(QStringLiteral("/good"));
        QVERIFY(!answer(session, QStringLiteral("result"), opened()));
        session.open(QStringLiteral("/link"));
        QCOMPARE(nextMethod(session), QStringLiteral("document/open"));

        good->close();

        QCOMPARE(nextMethod(session), QString());
    }

    void anAnswerThatLeavesOutWhatItMustSayEndsTheConversation_data() {
        QTest::addColumn<QJsonObject>("result");
        QTest::newRow("nothing") << QJsonObject();
        QTest::newRow("no state") << QJsonObject{{QStringLiteral("version"), 2}};
        QTest::newRow("an empty state") << QJsonObject{{QStringLiteral("version"), 2},
                                                       {QStringLiteral("state"), QJsonObject()}};
    }

    void anAnswerThatLeavesOutWhatItMustSayEndsTheConversation() {
        QFETCH(QJsonObject, result);
        RunnerSession session(options());
        greet(session);
        const auto document = session.open(QStringLiteral("/good"));
        QVERIFY(!answer(session, QStringLiteral("result"), opened()));
        QCOMPARE(document->type({{.start = {1}, .end = {1}, .text = "b"}}), TypingResult::Made);

        QVERIFY(answer(session, QStringLiteral("result"), result).has_value());

        QCOMPARE(document->text().string(), "ab");
        QCOMPARE(document->sharedText().string(), "a");
        const std::vector<KeptDocument> after = session.kept();
        QCOMPARE(after.size(), 1U);
        QVERIFY(after.front().waiting.has_value());
    }

    void anOpeningAnswerWithNothingIsRefused() {
        RunnerSession session(options());
        greet(session);
        const auto document = session.open(QStringLiteral("/good"));
        QVERIFY(answer(session, QStringLiteral("result"), {}).has_value());
        QVERIFY(!document->isLoaded());
    }
};

QTEST_GUILESS_MAIN(RunnerSessionTests)
#include "RunnerSessionTests.moc"
