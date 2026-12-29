#include "Grammar.h"

#include "../Languages/LanguageTable.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <memory>
#include <mutex>
#include <span>
#include <utility>

namespace transom {

namespace {

constexpr std::array<std::pair<std::string_view, StyleId>, 23> kStyleNames{{
    {"plain", StyleId::Plain},
    {"keyword", StyleId::Keyword},
    {"string", StyleId::String},
    {"escape", StyleId::Escape},
    {"comment", StyleId::Comment},
    {"number", StyleId::Number},
    {"constant", StyleId::Constant},
    {"type", StyleId::Type},
    {"function", StyleId::Function},
    {"variable", StyleId::Variable},
    {"parameter", StyleId::Parameter},
    {"property", StyleId::Property},
    {"operator", StyleId::Operator},
    {"punctuation", StyleId::Punctuation},
    {"tag", StyleId::Tag},
    {"attribute", StyleId::Attribute},
    {"namespace", StyleId::Namespace},
    {"annotation", StyleId::Annotation},
    {"heading", StyleId::Heading},
    {"link", StyleId::Link},
    {"emphasis", StyleId::Emphasis},
    {"strong", StyleId::Strong},
    {"code", StyleId::Code},
}};

struct Slot {
    std::once_flag once;
    std::unique_ptr<const Grammar> grammar;
    std::atomic<const Grammar*> ready = nullptr;
};

Slot& slot(std::int32_t index) {
    static std::vector<Slot> slots(grammarSources().size());
    return slots[static_cast<std::size_t>(index)];
}

} // namespace

const Grammar& Grammar::get(std::int32_t index) {
    Slot& found = slot(index);
    std::call_once(found.once, [&] {
        found.grammar = std::make_unique<const Grammar>(grammarSources()[static_cast<std::size_t>(index)]);
        found.ready = found.grammar.get();
    });
    return *found.grammar;
}

const Grammar* Grammar::ready(std::int32_t index) {
    return slot(index).ready;
}

Grammar::Grammar(const GrammarSource& source)
    : parser(source.parser()), id(source.id), highlights(parser, source.highlights),
      injections{.query = Query(parser, source.injections), .content = {}, .language = {}}, foldsSource_(source.folds) {
    injections.content = injections.query.capture("injection.content");
    injections.language = injections.query.capture("injection.language");
    for (const std::string& name : highlights.captureNames()) {
        const auto* const found =
            std::ranges::find(kStyleNames, std::string_view(name), &std::pair<std::string_view, StyleId>::first);
        styles.push_back(found == kStyleNames.end() ? std::nullopt : std::optional(found->second));
    }
}

const Query& Grammar::folds() const {
    std::call_once(foldsOnce_, [&] { folds_ = std::make_unique<const Query>(parser, foldsSource_); });
    return *folds_;
}

std::vector<std::string> Grammar::problems() const {
    std::vector<std::string> found;
    for (const auto& [query, file] : {std::pair(&highlights, "highlights"), std::pair(&injections.query, "injections"),
                                      std::pair(&folds(), "folds")}) {
        if (!query->problem().empty()) {
            found.push_back(std::string(file) + ": " + query->problem());
        }
    }
    const std::vector<std::string> names = highlights.captureNames();
    for (std::size_t index = 0; index < names.size(); ++index) {
        if (!styles[index] && !names[index].starts_with('_')) {
            found.push_back("highlights: no style is named " + names[index]);
        }
    }
    if (ts_language_abi_version(parser) < TREE_SITTER_MIN_COMPATIBLE_LANGUAGE_VERSION ||
        ts_language_abi_version(parser) > TREE_SITTER_LANGUAGE_VERSION) {
        found.emplace_back("Tree-sitter can't read its parser's version");
    }
    return found;
}

} // namespace transom
