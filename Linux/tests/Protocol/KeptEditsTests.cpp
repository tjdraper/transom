#include "Protocol/KeptEdits.h"
#include "Protocol/RunnerSession.h"

#include <QTest>

using namespace protocol;

namespace {

KeptDocument kept(Changes typed, std::optional<WaitingEdit> waiting = std::nullopt) {
    return {.path = QStringLiteral("/home/sam/shop/notes.txt"),
            .shared = {.documentId = QStringLiteral("doc_1"),
                       .version = TextVersion{1},
                       .text = transom::Rope::fromText("ab"),
                       .state = {}},
            .waiting = std::move(waiting),
            .typed = std::move(typed)};
}

} // namespace

class KeptEditsTests : public QObject {
    Q_OBJECT

private slots:
    void readsBackWhatWasWritten() {
        const WaitingEdit waiting{.editId = QStringLiteral("e_1"),
                                  .changes = {{.start = {0}, .end = {0}, .text = "\xEF\xBB\xBF"}}};
        const QByteArray body = keptToJson({kept({{.start = {5}, .end = {5}, .text = "é"}}, waiting)});
        const auto read = keptFromJson(body);
        QVERIFY(read.has_value());
        const auto documents = read.value_or(std::vector<KeptDocument>{});
        QCOMPARE(documents.size(), 1U);
        QCOMPARE(keptToJson(documents), body);
        QCOMPARE(documents.front().text().value_or(transom::Rope()).string(), "\xEF\xBB\xBF"
                                                                              "abé");
    }

    void refusesDamagedOnes_data() {
        QTest::addColumn<QByteArray>("body");
        const QByteArray whole = keptToJson({kept({})});
        QTest::newRow("typing past the end") << keptToJson({kept({{.start = {5}, .end = {6}, .text = {}}})});
        QTest::newRow("a waiting edit past the end") << keptToJson({kept(
            {}, WaitingEdit{.editId = QStringLiteral("e_1"), .changes = {{.start = {0}, .end = {3}, .text = {}}}})});
        QTest::newRow("cut short") << whole.chopped(5);
        QTest::newRow("not a list") << QByteArray("{}");
        QTest::newRow("not a document") << QByteArray("[1]");
        QTest::newRow("a version that isn't a number") << QByteArray(R"([{"shared":{"version":"1"}}])");
        QTest::newRow("typing that isn't a list") << QByteArray(R"([{"typed":{}}])");
    }

    void refusesDamagedOnes() {
        QFETCH(QByteArray, body);
        QVERIFY(!keptFromJson(body).has_value());
    }

    void leavesAloneADocumentItCantRestore() {
        const KeptDocument damaged = kept({{.start = {5}, .end = {6}, .text = "x"}});
        RunnerSession session({.client = {}, .identity = {}, .newId = [] { return QStringLiteral("e_1"); }}, {damaged});
        const auto document = session.document(QStringLiteral("doc_1"));
        QVERIFY(document != nullptr);
        QCOMPARE(document->text().string(), "ab");
        QCOMPARE(document->type({}), TypingResult::NotReady);
        QVERIFY(!document->next(true).has_value());
        QCOMPARE(keptToJson(session.kept()), keptToJson({damaged}));
    }
};

QTEST_GUILESS_MAIN(KeptEditsTests)
#include "KeptEditsTests.moc"
