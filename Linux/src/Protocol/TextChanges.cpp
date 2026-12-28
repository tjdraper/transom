#include "Protocol/TextChanges.h"

#include "Protocol/StrictJson.h"

#include <algorithm>
#include <ranges>

namespace protocol {

namespace {

Changes composedOne(const Changes& changes, const Change& next) {
    Changes before;
    Changes after;
    Change merged = next;
    std::int64_t shift = 0;
    bool isTouched = false;
    for (const Change& change : changes) {
        const transom::ByteOffset start = change.start + shift;
        const transom::ByteOffset end = start + change.text.size();
        const std::int64_t grown = shift + change.text.size() - (change.end - change.start);
        if (end < next.start) {
            before.push_back(change);
        } else if (start > next.end) {
            after.push_back(change);
            continue;
        } else {
            if (!isTouched) {
                isTouched = true;
                merged.start = std::min(next.start - shift, change.start);
                if (next.start > start) {
                    merged.text = change.text.mid(0, next.start - start) + merged.text;
                }
            }
            if (next.end < end) {
                merged.text += change.text.mid(next.end - start);
            }
            // Counted in the first text, with what `next` covers past the end of this change.
            merged.end = change.end + std::max<std::int64_t>(0, next.end - end);
        }
        shift = grown;
    }
    if (!isTouched) {
        merged.start = merged.start - shift;
        merged.end = merged.end - shift;
    }
    if (merged.start != merged.end || !merged.text.isEmpty()) {
        before.push_back(std::move(merged));
    }
    before.insert(before.end(), after.begin(), after.end());
    return before;
}

} // namespace

Change Change::read(JsonFields& fields) {
    fields.require({u"start", u"end", u"text"});
    return {
        .start = {fields.integer(u"start")}, .end = {fields.integer(u"end")}, .text = fields.string(u"text").toUtf8()};
}

QJsonObject Change::toJson() const {
    return {{QStringLiteral("start"), qint64{start.value}},
            {QStringLiteral("end"), qint64{end.value}},
            {QStringLiteral("text"), stringFromUtf8(text)}};
}

bool isBoundary(const transom::Rope& text, transom::ByteOffset offset) {
    if (offset == text.endOffset()) {
        return true;
    }
    const transom::Rope::Chunk chunk = text.chunk(offset);
    const auto position = static_cast<std::size_t>(offset - chunk.start);
    return position < chunk.text.size() && (static_cast<unsigned char>(chunk.text[position]) & 0xC0U) != 0x80U;
}

std::optional<transom::Rope> applied(const transom::Rope& text, const Changes& changes) {
    transom::ByteOffset position{0};
    for (const Change& change : changes) {
        if (change.start < position || change.end < change.start || change.end > text.endOffset() ||
            !isBoundary(text, change.start) || !isBoundary(text, change.end) || !change.text.isValidUtf8()) {
            return std::nullopt;
        }
        position = change.end;
    }
    transom::Rope result = text;
    // From the last, so the offsets of the ones still to come stay right.
    for (const Change& change : std::views::reverse(changes)) {
        result = result.replacing({.start = change.start, .end = change.end},
                                  transom::Rope::fromText(change.text.toStdString()));
    }
    return result;
}

Changes composed(Changes first, const Changes& next) {
    for (const Change& change : std::views::reverse(next)) {
        first = composedOne(first, change);
    }
    return first;
}

} // namespace protocol
