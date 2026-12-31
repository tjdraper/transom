#include "TransomCore/Theme.h"

#include "../Highlighting/StyleNames.h"

#include <algorithm>
#include <charconv>
#include <string_view>
#include <system_error>
#include <utility>
#include <vector>

namespace transom {

namespace {

constexpr std::array<std::pair<std::string_view, ThemeRole>, 19> kRoleNames{{
    {"background", ThemeRole::Background},
    {"text", ThemeRole::Text},
    {"cursor", ThemeRole::Cursor},
    {"selection", ThemeRole::Selection},
    {"bracket", ThemeRole::Bracket},
    {"currentLine", ThemeRole::CurrentLine},
    {"guide", ThemeRole::Guide},
    {"invisible", ThemeRole::Invisible},
    {"match", ThemeRole::Match},
    {"searched", ThemeRole::Searched},
    {"gutter", ThemeRole::Gutter},
    {"lineNumber", ThemeRole::LineNumber},
    {"added", ThemeRole::Added},
    {"modified", ThemeRole::Modified},
    {"removed", ThemeRole::Removed},
    {"missing", ThemeRole::Missing},
    {"error", ThemeRole::Error},
    {"warning", ThemeRole::Warning},
    {"information", ThemeRole::Information},
}};

std::optional<ThemeRole> roleNamed(std::string_view name) {
    const auto* const found = std::ranges::find(kRoleNames, name, &std::pair<std::string_view, ThemeRole>::first);
    return found == kRoleNames.end() ? std::nullopt : std::optional(found->second);
}

std::optional<std::uint32_t> number(std::string_view text, int base) {
    const std::string digits(text);
    std::uint32_t value = 0;
    const char* const end = digits.data() + digits.size();
    const auto [stopped, error] = std::from_chars(digits.data(), end, value, base);
    return !digits.empty() && error == std::errc() && stopped == end ? std::optional(value) : std::nullopt;
}

// `#RRGGBB`
std::optional<ThemeColor> hexColor(std::string_view text) {
    if (text.size() != 7 || text.front() != '#') {
        return std::nullopt;
    }
    const std::optional<std::uint32_t> value = number(text.substr(1), 16);
    if (!value) {
        return std::nullopt;
    }
    return ThemeColor{.red = static_cast<std::uint8_t>(*value >> 16U),
                      .green = static_cast<std::uint8_t>(*value >> 8U & 0xFFU),
                      .blue = static_cast<std::uint8_t>(*value & 0xFFU)};
}

// `22%`
std::optional<double> opacity(std::string_view text) {
    if (!text.ends_with('%')) {
        return std::nullopt;
    }
    const std::optional<std::uint32_t> percent = number(text.substr(0, text.size() - 1), 10);
    return percent && *percent <= 100 ? std::optional(*percent / 100.0) : std::nullopt;
}

std::vector<std::string_view> words(std::string_view text) {
    std::vector<std::string_view> found;
    while (true) {
        const std::size_t start = text.find_first_not_of(' ');
        if (start == std::string_view::npos) {
            return found;
        }
        text.remove_prefix(start);
        const std::size_t length = std::min(text.find(' '), text.size());
        found.push_back(text.substr(0, length));
        text.remove_prefix(length);
    }
}

} // namespace

std::optional<Theme::Value> Theme::read(const std::string& text) const {
    const std::vector<std::string_view> parts = words(text);
    if (parts.empty()) {
        return std::nullopt;
    }
    Value value;
    if (const std::optional<ThemeColor> color = hexColor(parts.front())) {
        value.color = *color;
    } else {
        value.paletteName = std::string(parts.front());
        if (!palette_.contains(value.paletteName)) {
            return std::nullopt;
        }
    }
    for (std::size_t index = 1; index < parts.size(); ++index) {
        if (parts[index] == "bold") {
            value.color.isBold = true;
        } else if (parts[index] == "italic") {
            value.color.isItalic = true;
        } else if (const std::optional<double> covered = opacity(parts[index])) {
            value.color.opacity = *covered;
        } else {
            return std::nullopt;
        }
    }
    return value;
}

bool Theme::set(const std::string& section, const std::string& name, const std::string& value) {
    if (section == "palette") {
        const std::optional<ThemeColor> color = hexColor(value);
        if (color) {
            palette_[name] = *color;
        }
        return color.has_value();
    }
    std::optional<Value>* place = nullptr;
    if (section == "editor") {
        if (const std::optional<ThemeRole> role = roleNamed(name)) {
            place = &roles_[static_cast<std::size_t>(*role)];
        }
    } else if (section == "syntax") {
        if (const std::optional<StyleId> style = styleNamed(name)) {
            place = &styles_[static_cast<std::size_t>(*style)];
        }
    }
    if (place == nullptr) {
        return true;
    }
    std::optional<Value> color = read(value);
    if (!color) {
        return false;
    }
    *place = std::move(color);
    return true;
}

ThemeColor Theme::resolve(const Value& value) const {
    ThemeColor color = value.color;
    if (const auto named = palette_.find(value.paletteName); named != palette_.end()) {
        color.red = named->second.red;
        color.green = named->second.green;
        color.blue = named->second.blue;
    }
    return color;
}

ThemeColor Theme::color(ThemeRole role) const {
    const std::optional<Value>& value = roles_[static_cast<std::size_t>(role)];
    return value ? resolve(*value) : ThemeColor();
}

ThemeColor Theme::styleColor(StyleId style) const {
    const std::optional<Value>& value = styles_[static_cast<std::size_t>(style)];
    return value ? resolve(*value) : color(ThemeRole::Text);
}

bool Theme::isComplete() const {
    const auto hasColor = [](const std::optional<Value>& value) { return value.has_value(); };
    return std::ranges::all_of(roles_, hasColor) && std::ranges::all_of(styles_, hasColor);
}

} // namespace transom
