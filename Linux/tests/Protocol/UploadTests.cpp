#include "Protocol/RunnerSession.h"

#include <QJsonObject>
#include <QTest>

using namespace protocol;

namespace {

// Sends the next message, and answers it with a result.
QJsonObject answer(RunnerSession& session, const QJsonObject& result) {
    const Outgoing outgoing = session.next();
    if (!outgoing.message) {
        return {};
    }
    const Problem problem = session.receive({.id = outgoing.message->id, .result = result});
    return problem ? QJsonObject() : outgoing.message->params.toObject();
}

} // namespace

class UploadTests : public QObject {
    Q_OBJECT

private slots:
    void uploadsInPiecesThatKeepCodePointsWhole() {
        // The last letter of the first piece would be cut in half.
        const QByteArray text = QByteArray(kPieceSize - 1, 'a') + "é" + QByteArray(10, 'b');
        const KeptDocument kept{.path = QStringLiteral("/home/sam/shop/notes.txt"),
                                .shared = {.documentId = QStringLiteral("doc_1"),
                                           .version = TextVersion{1},
                                           .text = transom::Rope::fromText(text.toStdString()),
                                           .state = {}},
                                .waiting = std::nullopt,
                                .typed = {{.start = {0}, .end = {0}, .text = "x"}}};
        RunnerSession session({.client = {}, .identity = {}, .newId = [] { return QStringLiteral("e_1"); }}, {kept});
        session.connected();
        const QJsonObject version{{QStringLiteral("version"), 1}, {QStringLiteral("oldest"), 1}};
        answer(session, {{QStringLiteral("protocol"), version}, {QStringLiteral("signedIn"), true}});
        const DocumentState state{.path = kept.path, .file = QStringLiteral("present"), .conflicts = {}};
        answer(session, {{QStringLiteral("documentId"), QStringLiteral("doc_2")},
                         {QStringLiteral("version"), 1},
                         {QStringLiteral("size"), 0},
                         {QStringLiteral("lines"), 1},
                         {QStringLiteral("text"), QString()},
                         {QStringLiteral("state"), state.toJson()}});

        const QJsonObject first = answer(session, {{QStringLiteral("uploadId"), QStringLiteral("u_1")}});
        const Outgoing last = session.next();
        QVERIFY(last.message.has_value());
        const QJsonObject second = last.message.value_or(MessageEnvelope{}).params.toObject();

        const QByteArray firstText = first[u"text"].toString().toUtf8();
        QCOMPARE(firstText.size(), kPieceSize - 1);
        QVERIFY(!first.contains(u"done"));
        QCOMPARE(firstText + second[u"text"].toString().toUtf8(), text);
        QVERIFY(second[u"done"].toBool());
        QCOMPARE(second[u"uploadId"].toString(), QStringLiteral("u_1"));
    }
};

QTEST_GUILESS_MAIN(UploadTests)
#include "UploadTests.moc"
