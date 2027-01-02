#pragma once

#include <cstdint>
#include <span>
#include <string_view>

struct TSLanguage;

namespace transom {

// A parser, with the queries written for it.
struct GrammarSource {
    std::string_view id;
    const TSLanguage* (*parser)();
    std::string_view highlights;
    std::string_view injections;
    std::string_view folds;
};

struct Pair {
    std::string_view open;
    std::string_view close;
};

// What a language's `module.json` says. `Languages/README.md` describes each part.
struct LanguageInfo {
    std::string_view id;
    std::string_view name;
    std::span<const std::string_view> extensions;
    std::span<const std::string_view> fileNames;
    std::span<const std::string_view> interpreters;
    std::span<const std::string_view> aliases;
    std::string_view lineComment;
    std::string_view statementEnd;
    Pair blockComment;
    std::span<const Pair> brackets;
    std::span<const std::string_view> quotes;
    std::span<const std::string_view> indentAfter;
    std::span<const std::string_view> indentWords;
    std::span<const std::string_view> outdentWords;
    std::span<const std::string_view> blockStarts;
    std::span<const std::string_view> blockEnds;
    // Its place in `grammarSources()`.
    std::int32_t grammar = 0;
    bool hasTags = false;
    bool indentationMatters = false;
};

// Lua's block comments start as the ones that end with the line do, and can have any number of `=` in their marks,
// as in `--[==[ … ]==]`.
bool hasLongComments(const LanguageInfo& info);
bool isLongComment(std::string_view text, const LanguageInfo& info);

std::span<const GrammarSource> grammarSources();
std::span<const LanguageInfo> languageTable();

} // namespace transom
