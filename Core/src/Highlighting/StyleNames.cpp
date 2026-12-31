#include "StyleNames.h"

#include <algorithm>
#include <array>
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

} // namespace

std::optional<StyleId> styleNamed(std::string_view name) {
    const auto* const found = std::ranges::find(kStyleNames, name, &std::pair<std::string_view, StyleId>::first);
    return found == kStyleNames.end() ? std::nullopt : std::optional(found->second);
}

} // namespace transom
