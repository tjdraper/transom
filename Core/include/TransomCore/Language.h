#pragma once

#include <cstdint>
#include <optional>
#include <string>
#include <string_view>

namespace transom {

struct LanguageInfo;

// One of the languages in `Languages/`, or plain text.
class Language {
public:
    Language() = default;

    // Goes by the file's name, and for one that says nothing, by the program its first line names.
    static Language ofFile(const std::string& name, const std::string& firstLine);
    static std::int32_t count();
    // In the order of their folders' names.
    static Language at(std::int32_t index);
    // Plain text when there's none.
    static Language withId(const std::string& id);
    // Plain text for a parser that only reads parts of other languages.
    static Language withGrammar(std::int32_t grammar);

    [[nodiscard]] bool isPlainText() const { return index_ < 0; }
    // As people see it, and empty for plain text.
    [[nodiscard]] std::string name() const;
    // Its folder's name, for remembering which it is.
    [[nodiscard]] std::string id() const;
    [[nodiscard]] const LanguageInfo* info() const;

    friend bool operator==(const Language& left, const Language& right) { return left.index_ == right.index_; }

private:
    explicit Language(std::int32_t index) : index_(index) {}
    std::int32_t index_ = -1;
};

// The parser for a language named in another's text, as in a Markdown code block or a comment such as
// `@lang SQL`.
std::optional<std::int32_t> grammarNamed(std::string_view text);

} // namespace transom
