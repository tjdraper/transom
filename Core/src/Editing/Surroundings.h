#pragma once

#include "TransomCore/Document.h"
#include "TransomCore/Positions.h"

#include "Languages/LanguageTable.h"

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

enum class TextKind : std::uint8_t { Code, String, Comment };

// A line without its ending, and what each of its bytes is part of.
struct SurroundingLine {
    LineIndex index;
    ByteOffset start;
    std::string text;
    std::vector<TextKind> kinds;

    [[nodiscard]] ByteOffset end() const { return start + static_cast<std::int64_t>(text.size()); }
    // How many bytes of spaces and tabs it starts with.
    [[nodiscard]] std::size_t indent() const;
    [[nodiscard]] bool isBlank() const { return indent() == text.size(); }
    [[nodiscard]] std::string_view trimmed() const;
    // Its end, for an offset between the two characters of a Windows line ending.
    [[nodiscard]] std::size_t column(ByteOffset offset) const {
        return std::min(static_cast<std::size_t>(offset - start), text.size());
    }
};

bool isWordCharacter(char character);
// What goes between two lines that become one: a space, unless it would only be in the way.
std::string_view spaceBetween(std::string_view left, std::string_view right);

// What's around a cursor, for deciding what typing there does. It reads the text as it is, so it's made
// again after a change.
class Surroundings {
public:
    explicit Surroundings(Document& document) : document_(document) {}

    [[nodiscard]] const SurroundingLine& line(LineIndex index);
    [[nodiscard]] const SurroundingLine& lineOf(ByteOffset offset) { return line(document_.lineOf(offset)); }
    [[nodiscard]] std::int64_t lineCount() const { return document_.lines(); }
    // A minified line is only text, since looking through it would take too long.
    [[nodiscard]] bool isTooLong(LineIndex index) const;

    // What a cursor at `offset` is inside of.
    [[nodiscard]] TextKind kindAt(ByteOffset offset);
    [[nodiscard]] const LanguageInfo* language(ByteOffset offset);
    // The bracket that belongs with the one at `offset`, also when the text around it hasn't been parsed.
    [[nodiscard]] std::optional<ByteOffset> matchingBracket(ByteOffset offset);

    // In columns, with tabs as wide as the file has them.
    [[nodiscard]] int indentColumns(const SurroundingLine& line) const;
    // From now on, takes a line to be indented this far, for working out several before changing any.
    void assumeIndent(LineIndex index, int columns) { assumed_[index.value] = columns; }
    [[nodiscard]] int width(std::string_view spaces) const;
    [[nodiscard]] std::string indentText(int columns) const;

private:
    [[nodiscard]] std::optional<ByteOffset> searchForBracket(ByteOffset offset);

    Document& document_;
    std::map<std::int64_t, SurroundingLine> lines_;
    std::map<std::int64_t, int> assumed_;
};

} // namespace transom
