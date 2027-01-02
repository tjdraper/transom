#include "TransomCore/Language.h"

#include "LanguageTable.h"

#include <algorithm>
#include <span>

namespace transom {

namespace {

std::string lowercase(std::string_view text) {
    std::string result(text);
    std::ranges::transform(result, result.begin(), [](char character) {
        return character >= 'A' && character <= 'Z' ? static_cast<char>(character - 'A' + 'a') : character;
    });
    return result;
}

bool contains(std::span<const std::string_view> names, std::string_view name) {
    return std::ranges::find(names, name) != names.end();
}

template <typename Test> std::int32_t firstLanguage(Test test) {
    const std::span<const LanguageInfo> languages = languageTable();
    const auto found = std::ranges::find_if(languages, test);
    return found == languages.end() ? -1 : static_cast<std::int32_t>(std::distance(languages.begin(), found));
}

std::int32_t languageWithName(std::string_view name) {
    return firstLanguage([&](const LanguageInfo& language) {
        return std::ranges::any_of(language.fileNames,
                                   [&](std::string_view known) { return lowercase(known) == name; });
    });
}

std::int32_t languageWithExtension(std::string_view name) {
    // The longest first, so `d.ts` could be told from `ts`.
    for (std::size_t dot = name.find('.'); dot != std::string_view::npos; dot = name.find('.', dot + 1)) {
        const std::string_view extension = name.substr(dot + 1);
        const std::int32_t found =
            firstLanguage([&](const LanguageInfo& language) { return contains(language.extensions, extension); });
        if (found >= 0) {
            return found;
        }
    }
    return -1;
}

// As in `Dockerfile.dev` and `.env.local`.
std::int32_t languageWithStart(std::string_view name) {
    return firstLanguage([&](const LanguageInfo& language) {
        return std::ranges::any_of(language.fileNames,
                                   [&](std::string_view known) { return name.starts_with(lowercase(known) + "."); });
    });
}

std::int32_t languageOf(std::string_view name) {
    for (const auto& find : {languageWithName, languageWithExtension, languageWithStart}) {
        const std::int32_t found = find(name);
        if (found >= 0) {
            return found;
        }
    }
    return -1;
}

// Without the end of a file that's there to be copied, as in `phpunit.xml.dist`.
std::string_view withoutCopyEnding(std::string_view name) {
    for (const std::string_view ending : {".dist", ".example", ".sample", ".template"}) {
        if (name.ends_with(ending)) {
            return name.substr(0, name.size() - ending.size());
        }
    }
    return name;
}

// The `python` of `#!/usr/bin/env -S python3.12 -u`.
std::string_view interpreterIn(std::string_view line) {
    if (!line.starts_with("#!")) {
        return {};
    }
    line.remove_prefix(2);
    while (!line.empty()) {
        const std::size_t start = line.find_first_not_of(" \t\r");
        if (start == std::string_view::npos) {
            return {};
        }
        line.remove_prefix(start);
        const std::size_t end = std::min(line.find_first_of(" \t\r"), line.size());
        std::string_view word = line.substr(0, end);
        line.remove_prefix(end);
        word.remove_prefix(word.rfind('/') + 1);
        const bool isSetting = word.starts_with('-') || word.find('=') != std::string_view::npos;
        if (word != "env" && !isSetting) {
            return word.substr(0, word.find_last_not_of("0123456789.") + 1);
        }
    }
    return {};
}

std::int32_t languageWithInterpreter(std::string_view interpreter) {
    if (interpreter.empty()) {
        return -1;
    }
    return firstLanguage([&](const LanguageInfo& language) { return contains(language.interpreters, interpreter); });
}

// The `SQL` of `/** @lang SQL */`, `// language=SQL`, and a heredoc's `'SQL'`, or all of the text.
std::string_view languageMarkedIn(std::string_view text) {
    constexpr std::string_view kSkipped = " \t\r\n'\"\\";
    for (const std::string_view mark : {std::string_view("@lang "), std::string_view("language=")}) {
        const std::size_t found = text.find(mark);
        if (found != std::string_view::npos) {
            text.remove_prefix(found + mark.size());
            break;
        }
    }
    const std::size_t start = text.find_first_not_of(kSkipped);
    if (start == std::string_view::npos) {
        return {};
    }
    text.remove_prefix(start);
    return text.substr(0, text.find_first_of(" \t\r\n,{*'\""));
}

} // namespace

bool hasLongComments(const LanguageInfo& info) {
    return info.blockComment.close == "]]";
}

bool isLongComment(std::string_view text, const LanguageInfo& info) {
    if (!hasLongComments(info) || !text.starts_with(info.lineComment)) {
        return false;
    }
    text.remove_prefix(info.lineComment.size());
    const std::size_t second = text.starts_with('[') ? text.find_first_not_of('=', 1) : std::string_view::npos;
    return second != std::string_view::npos && text[second] == '[';
}

Language Language::ofFile(const std::string& name, const std::string& firstLine) {
    const std::string lower = lowercase(name);
    for (const std::string_view known : {std::string_view(lower), withoutCopyEnding(lower)}) {
        const std::int32_t found = languageOf(known);
        if (found >= 0) {
            return Language(found);
        }
    }
    return Language(languageWithInterpreter(interpreterIn(firstLine)));
}

std::int32_t Language::count() {
    return static_cast<std::int32_t>(languageTable().size());
}

Language Language::at(std::int32_t index) {
    return index >= 0 && index < count() ? Language(index) : Language();
}

Language Language::withId(const std::string& id) {
    return Language(firstLanguage([&](const LanguageInfo& language) { return language.id == id; }));
}

Language Language::withGrammar(std::int32_t grammar) {
    return Language(firstLanguage([&](const LanguageInfo& language) { return language.grammar == grammar; }));
}

const LanguageInfo* Language::info() const {
    return isPlainText() ? nullptr : &languageTable()[static_cast<std::size_t>(index_)];
}

std::string Language::id() const {
    return isPlainText() ? std::string() : std::string(info()->id);
}

std::string Language::name() const {
    return isPlainText() ? std::string() : std::string(info()->name);
}

std::optional<std::int32_t> grammarNamed(std::string_view text) {
    const std::string name = lowercase(languageMarkedIn(text));
    if (name.empty()) {
        return std::nullopt;
    }
    const std::span<const GrammarSource> grammars = grammarSources();
    const auto exact = std::ranges::find(grammars, std::string_view(name), &GrammarSource::id);
    if (exact != grammars.end()) {
        return static_cast<std::int32_t>(std::distance(grammars.begin(), exact));
    }
    const std::int32_t found = firstLanguage([&](const LanguageInfo& language) {
        return lowercase(language.name) == name || contains(language.aliases, name) ||
               contains(language.extensions, name) || contains(language.interpreters, name);
    });
    return found < 0 ? std::nullopt : std::optional(languageTable()[static_cast<std::size_t>(found)].grammar);
}

} // namespace transom
