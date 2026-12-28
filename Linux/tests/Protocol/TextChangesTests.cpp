#include "Protocol/ChangeSplitting.h"
#include "Protocol/Fixtures.h"
#include "Protocol/TextChanges.h"

#include <QJsonArray>
#include <QTest>

#include <algorithm>
#include <array>
#include <random>

using namespace protocol;

namespace {

Changes changesFrom(const QJsonValue& list) {
    Changes changes;
    const QJsonArray array = list.toArray();
    for (const auto& item : array) {
        changes.push_back(decoded<Change>(item).value_or(Change{}));
    }
    return changes;
}

class RandomEdits {
public:
    std::size_t below(std::size_t limit) { return std::uniform_int_distribution<std::size_t>(0, limit - 1)(random_); }

    QByteArray text(std::size_t length) {
        static const std::array<QByteArray, 5> letters{"a", "é", "😀", "\n", ""};
        QByteArray text;
        for (std::size_t index = 0; index < length; ++index) {
            text += letters.at(below(letters.size()));
        }
        return text;
    }

    Changes changes(const transom::Rope& original) {
        std::vector<transom::ByteOffset> boundaries;
        for (transom::ByteOffset offset{0}; offset <= original.endOffset(); offset = offset + 1) {
            if (isBoundary(original, offset)) {
                boundaries.push_back(offset);
            }
        }
        Changes changes;
        std::size_t position = below(boundaries.size());
        while (position < boundaries.size()) {
            const std::size_t end = std::min(position + below(3), boundaries.size() - 1);
            changes.push_back({.start = boundaries[position], .end = boundaries[end], .text = text(below(4))});
            position = end;
            if (below(2) == 0) {
                break;
            }
            position += below(4);
        }
        return changes;
    }

private:
    // The same texts every time.
    std::mt19937 random_{1}; // NOLINT(bugprone-random-generator-seed): a failure has to happen again.
};

} // namespace

class TextChangesTests : public QObject {
    Q_OBJECT

private slots:
    void passesTheSharedFixture_data() {
        QTest::addColumn<QJsonObject>("test");
        const QJsonArray cases = fixture(QStringLiteral("changes.json"))[u"cases"].toArray();
        QVERIFY(!cases.isEmpty());
        for (const auto& test : cases) {
            QTest::newRow(qPrintable(test[u"name"].toString())) << test.toObject();
        }
    }

    void passesTheSharedFixture() {
        QFETCH(QJsonObject, test);
        const transom::Rope original = transom::Rope::fromText(test[u"text"].toString().toStdString());
        transom::Rope text = original;
        Changes joined;
        bool isRefused = false;
        const QJsonArray steps = test[u"steps"].toArray();
        for (const auto& step : steps) {
            const Changes changes = changesFrom(step);
            const std::optional<transom::Rope> next = applied(text, changes);
            if (!next) {
                isRefused = true;
                break;
            }
            text = *next;
            joined = composed(std::move(joined), changes);
        }
        QCOMPARE(isRefused, test[u"refused"].toBool());
        if (isRefused) {
            return;
        }
        const std::string result = test[u"result"].toString().toStdString();
        QCOMPARE(text.string(), result);
        const std::optional<transom::Rope> once = applied(original, joined);
        QVERIFY(once.has_value());
        QCOMPARE(once.value_or(transom::Rope()).string(), result);
    }

    void composingAndSplittingKeepTheText() {
        RandomEdits random;
        for (int round = 0; round < 50'000; ++round) {
            const transom::Rope text = transom::Rope::fromText(random.text(12).toStdString());
            const Changes first = random.changes(text);
            const std::optional<transom::Rope> middle = applied(text, first);
            QVERIFY(middle.has_value());
            const Changes next = random.changes(middle.value_or(transom::Rope()));
            const std::optional<transom::Rope> want = applied(middle.value_or(transom::Rope()), next);
            QVERIFY(want.has_value());

            const Changes joined = composed(first, next);
            const std::optional<transom::Rope> got = applied(text, joined);
            QVERIFY(got.has_value());
            QCOMPARE(got.value_or(transom::Rope()).string(), want.value_or(transom::Rope()).string());

            transom::Rope pieced = text;
            Changes rest = joined;
            while (!rest.empty()) {
                const auto limit = kChangeWeight + kByteWeight * static_cast<qsizetype>(4 + random.below(8));
                SplitChanges split = splitChanges(rest, limit);
                const std::optional<transom::Rope> cut = applied(pieced, split.first);
                QVERIFY(cut.has_value());
                pieced = cut.value_or(transom::Rope());
                rest = std::move(split.rest);
            }
            QCOMPARE(pieced.string(), want.value_or(transom::Rope()).string());
        }
    }
};

QTEST_GUILESS_MAIN(TextChangesTests)
#include "TextChangesTests.moc"
