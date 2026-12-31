#pragma once

#include "TransomCore/Styles.h"

#include <array>
#include <cstddef>
#include <cstdint>
#include <map>
#include <optional>
#include <string>

namespace transom {

// What a theme colors besides the code itself. A theme's file names one as it's named here, with its first
// letter in lowercase.
enum class ThemeRole : std::uint8_t {
    Background,
    Text,
    Cursor,
    Selection,
    // The pair of brackets by the cursor, and what stands in for folded lines.
    Bracket,
    CurrentLine,
    Guide,
    // Tabs, spaces, and returns.
    Invisible,
    Match,
    // The part of the text that's searched, when it isn't all of it.
    Searched,
    Gutter,
    LineNumber,
    Added,
    Modified,
    Removed,
    // Stands in for text that's still to come.
    Missing,
    Error,
    Warning,
    Information,
};

struct ThemeColor {
    std::uint8_t red = 0;
    std::uint8_t green = 0;
    std::uint8_t blue = 0;
    // How much of it covers what's behind, from 0 to 1.
    double opacity = 1;
    bool isBold = false;
    bool isItalic = false;
    friend bool operator==(const ThemeColor&, const ThemeColor&) = default;
};

// Which color everything in the editor has. An app reads a theme's file, as `Themes/README.md` describes it, and
// gives its values here. One that says less than all of it starts from a copy of Transom's own theme.
class Theme {
public:
    // Sets one value of the file, from its `palette`, `editor`, or `syntax`. The palette's go first, since the
    // others name them. False when the value isn't a color, and then the color stays what it was. A name that
    // isn't known is ignored, since a later version of Transom may know it.
    bool set(const std::string& section, const std::string& name, const std::string& value);

    [[nodiscard]] ThemeColor color(ThemeRole role) const;
    [[nodiscard]] ThemeColor styleColor(StyleId style) const;
    // Whether the file gave everything a color.
    [[nodiscard]] bool isComplete() const;

private:
    // Kept by the name of its color, so changing the palette changes everything that uses it.
    struct Value {
        std::string paletteName;
        ThemeColor color;
    };
    static constexpr std::size_t kRoleCount = static_cast<std::size_t>(ThemeRole::Information) + 1;
    static constexpr std::size_t kStyleCount = static_cast<std::size_t>(StyleId::Code) + 1;

    [[nodiscard]] std::optional<Value> read(const std::string& text) const;
    [[nodiscard]] ThemeColor resolve(const Value& value) const;

    std::map<std::string, ThemeColor> palette_;
    std::array<std::optional<Value>, kRoleCount> roles_;
    std::array<std::optional<Value>, kStyleCount> styles_;
};

} // namespace transom
