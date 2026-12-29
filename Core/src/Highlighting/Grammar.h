#pragma once

#include "Query.h"
#include "TransomCore/Styles.h"

#include <cstdint>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

struct GrammarSource;

// A parser and its compiled queries, shared by every document.
class Grammar {
public:
    // Compiles it the first time, which can take longer than a frame.
    static const Grammar& get(std::int32_t index);
    // Nothing until some thread has compiled it.
    static const Grammar* ready(std::int32_t index);

    explicit Grammar(const GrammarSource& source);

    // What's wrong with its queries, for the tests.
    [[nodiscard]] std::vector<std::string> problems() const;

    struct Injections {
        Query query;
        std::optional<std::uint32_t> content;
        std::optional<std::uint32_t> language;
    };

    const TSLanguage* parser;
    std::string_view id;
    Query highlights;
    // The style of each of its captures. One that starts with an underscore is only for predicates.
    std::vector<std::optional<StyleId>> styles;
    Injections injections;
    // Compiled when it's first asked for, since few files are ever folded.
    [[nodiscard]] const Query& folds() const;

private:
    std::string_view foldsSource_;
    mutable std::once_flag foldsOnce_;
    mutable std::unique_ptr<const Query> folds_;
};

} // namespace transom
