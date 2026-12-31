#include "Grammar.h"

#include "../Languages/LanguageTable.h"
#include "StyleNames.h"

#include <atomic>
#include <memory>
#include <mutex>
#include <span>
#include <utility>

namespace transom {

namespace {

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
        styles.push_back(styleNamed(name));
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
