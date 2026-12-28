#include "Protocol/ChangeSplitting.h"

#include <algorithm>

namespace protocol {

SplitChanges splitChanges(const Changes& changes, qsizetype limit) {
    SplitChanges split;
    qsizetype room = limit;
    std::int64_t shift = 0;
    for (std::size_t index = 0; index < changes.size(); ++index) {
        const Change& change = changes[index];
        const qsizetype fits = (room - kChangeWeight) / kByteWeight;
        if (change.text.size() <= fits) {
            split.first.push_back(change);
            room -= kChangeWeight + change.text.size() * kByteWeight;
            shift += change.text.size() - (change.end - change.start);
            continue;
        }
        qsizetype end = std::max<qsizetype>(fits, 0);
        while (end > 0 && (static_cast<unsigned char>(change.text[end]) & 0xC0U) == 0x80U) {
            --end;
        }
        std::size_t later = index;
        if (end > 0) {
            split.first.push_back({.start = change.start, .end = change.end, .text = change.text.first(end)});
            const transom::ByteOffset start = change.start + shift + end;
            split.rest.push_back({.start = start, .end = start, .text = change.text.sliced(end)});
            shift += end - (change.end - change.start);
            ++later;
        }
        for (; later < changes.size(); ++later) {
            const Change& moved = changes[later];
            split.rest.push_back({.start = moved.start + shift, .end = moved.end + shift, .text = moved.text});
        }
        break;
    }
    return split;
}

} // namespace protocol
