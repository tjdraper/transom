#include "TransomCore/NameQuery.h"

#include "TransomCore/Characters.h"

#include <algorithm>
#include <cstddef>
#include <optional>
#include <string>
#include <vector>

namespace transom {

namespace {

// Letters that start a word, or follow the one before, say more than ones scattered about. These are the
// values in the runner's `finding` package.
constexpr std::int64_t kForLetter = 16;
constexpr std::int64_t kForFollowing = 8;
constexpr std::int64_t kForNameStart = 10;
constexpr std::int64_t kForWordStart = 8;
constexpr std::int64_t kForCamelStart = 7;
constexpr std::int64_t kFirstCounts = 2;
constexpr std::int64_t kGapStarts = 4;
constexpr std::int64_t kGapGrows = 1;
// More than anything a caller adds for having been used lately.
constexpr std::int64_t kForWholeName = 40;
// Low enough to stay below zero whatever is added to it.
constexpr std::int64_t kImpossible = -1'000'000;

struct Letter {
    char32_t character = 0;
    std::int64_t start = 0;
    std::int64_t end = 0;
    std::int64_t bonus = 0;
};

bool isDigit(char32_t character) {
    return character >= U'0' && character <= U'9';
}

std::int64_t bonusAfter(std::optional<char32_t> before, char32_t now) {
    if (!before) {
        return kForNameStart;
    }
    if (classify(now) != CharacterClass::Word) {
        return 0;
    }
    if (classify(*before) != CharacterClass::Word) {
        return kForWordStart;
    }
    const bool startsCamel =
        (lowercase(now) != now && lowercase(*before) == *before) || (isDigit(now) && !isDigit(*before));
    return startsCamel ? kForCamelStart : 0;
}

std::vector<Letter> lettersOf(const std::string& text) {
    std::vector<Letter> letters;
    std::optional<char32_t> before;
    for (std::size_t at = 0; at < text.size();) {
        const DecodedCharacter decoded = decodeUtf8(text.data() + at, static_cast<std::int64_t>(text.size() - at));
        const auto start = static_cast<std::int64_t>(at);
        letters.push_back({.character = lowercase(decoded.character),
                           .start = start,
                           .end = start + decoded.bytes,
                           .bonus = bonusAfter(before, decoded.character)});
        before = decoded.character;
        at += static_cast<std::size_t>(decoded.bytes);
    }
    return letters;
}

// The best score with a word's last letter at each place in a name, and where the letter before it then is.
struct Row {
    std::vector<std::int64_t> ending;
    std::vector<std::size_t> from;
};

Row firstRow(char32_t character, const std::vector<Letter>& name) {
    Row row{.ending = std::vector<std::int64_t>(name.size(), kImpossible),
            .from = std::vector<std::size_t>(name.size())};
    for (std::size_t at = 0; at < name.size(); ++at) {
        if (name[at].character == character) {
            row.ending[at] = kForLetter + (kFirstCounts * name[at].bonus);
        }
    }
    return row;
}

Row nextRow(char32_t character, const std::vector<Letter>& name, const Row& above) {
    Row row{.ending = std::vector<std::int64_t>(name.size(), kImpossible),
            .from = std::vector<std::size_t>(name.size())};
    // The best that ended before the last place, with what the gap since has cost.
    std::int64_t open = kImpossible;
    std::size_t openFrom = 0;
    for (std::size_t at = 1; at < name.size(); ++at) {
        const std::int64_t together = above.ending[at - 1] + std::max(name[at].bonus, kForFollowing);
        const std::int64_t apart = open + name[at].bonus;
        if (name[at].character == character && std::max(together, apart) > 0) {
            row.ending[at] = kForLetter + std::max(together, apart);
            row.from[at] = together >= apart ? at - 1 : openFrom;
        }
        open -= kGapGrows;
        if (above.ending[at - 1] - kGapStarts > open) {
            open = above.ending[at - 1] - kGapStarts;
            openFrom = at - 1;
        }
    }
    return row;
}

// Adds the places of a word's letters, and gives its score, or nothing when they aren't all there in order.
std::optional<std::int64_t> find(const std::u32string& word, const std::vector<Letter>& name,
                                 std::vector<bool>& isFound) {
    std::vector<Row> rows;
    rows.reserve(word.size());
    for (const char32_t character : word) {
        rows.push_back(rows.empty() ? firstRow(character, name) : nextRow(character, name, rows.back()));
    }
    const std::vector<std::int64_t>& last = rows.back().ending;
    const auto best = std::ranges::max_element(last);
    if (best == last.end() || *best <= 0) {
        return std::nullopt;
    }
    auto place = static_cast<std::size_t>(best - last.begin());
    for (std::size_t row = rows.size(); row > 0; --row) {
        isFound[place] = true;
        place = rows[row - 1].from[place];
    }
    return *best;
}

std::u32string lowercased(const std::string& text) {
    std::u32string found;
    for (const Letter& letter : lettersOf(text)) {
        found.push_back(letter.character);
    }
    return found;
}

} // namespace

NameQuery::NameQuery(const std::string& typed) {
    std::u32string word;
    for (const char32_t character : lowercased(typed) + U' ') {
        if (classify(character) != CharacterClass::Space && classify(character) != CharacterClass::Newline) {
            word.push_back(character);
        } else if (!word.empty()) {
            whole_ += (whole_.empty() ? U"" : U" ") + word;
            words_.push_back(word);
            word.clear();
        }
    }
}

NameMatch NameQuery::match(const std::string& name) const {
    NameMatch match;
    const std::vector<Letter> letters = lettersOf(name);
    std::vector<bool> isFound(letters.size());
    for (const std::u32string& word : words_) {
        const std::optional<std::int64_t> score = find(word, letters, isFound);
        if (!score) {
            return {};
        }
        match.score_ += *score;
    }
    match.isMatch_ = true;
    if (!words_.empty() && lowercased(name) == whole_) {
        match.score_ += kForWholeName;
    }
    for (std::size_t at = 0; at < letters.size(); ++at) {
        if (!isFound[at]) {
            continue;
        }
        if (at > 0 && isFound[at - 1]) {
            match.parts_.back().end = ByteOffset{letters[at].end};
        } else {
            match.parts_.push_back({.start = ByteOffset{letters[at].start}, .end = ByteOffset{letters[at].end}});
        }
    }
    return match;
}

} // namespace transom
