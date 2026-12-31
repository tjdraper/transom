#include "Checks.h"

#include "TransomCore/Theme.h"

#include <string>

namespace transom::checks {

namespace {

Theme smallTheme() {
    Theme theme;
    check(theme.set("palette", "ink", "#102030") && theme.set("palette", "orange", "#c96442"), "a palette's colors");
    check(theme.set("editor", "text", "ink") && theme.set("editor", "selection", "orange 22%"), "colors by name");
    check(theme.set("syntax", "keyword", "orange bold") && theme.set("syntax", "comment", "#010203 50% italic"),
          "a style's colors");
    return theme;
}

void testReadingColors() {
    const Theme theme = smallTheme();
    check(theme.color(ThemeRole::Text) == ThemeColor{.red = 0x10, .green = 0x20, .blue = 0x30}, "a palette's color");
    check(theme.color(ThemeRole::Selection) == ThemeColor{.red = 0xC9, .green = 0x64, .blue = 0x42, .opacity = 0.22},
          "a color that lets some of what's behind it through");
    check(theme.styleColor(StyleId::Keyword) == ThemeColor{.red = 0xC9, .green = 0x64, .blue = 0x42, .isBold = true},
          "bold");
    check(theme.styleColor(StyleId::Comment) ==
              ThemeColor{.red = 1, .green = 2, .blue = 3, .opacity = 0.5, .isItalic = true},
          "a color of its own");
    check(theme.styleColor(StyleId::String) == theme.color(ThemeRole::Text), "a style that isn't there is as text");
    check(!theme.isComplete(), "a theme that says only some of it");
}

void testWhatIsntAColor() {
    Theme theme = smallTheme();
    const ThemeColor before = theme.styleColor(StyleId::Keyword);
    for (const std::string value : {"", " ", "blue", "#12345", "#12345G", "#1234567", "orange 101%", "orange 5",
                                    "orange loud", "#+12345", "orange -1%", "orange %"}) {
        check(!theme.set("syntax", "keyword", value), "not a color: " + value);
    }
    check(!theme.set("palette", "orange", "ink"), "a palette's color can't name another");
    check(theme.styleColor(StyleId::Keyword) == before, "it stays what it was");
    check(theme.set("syntax", "fromLater", "blue") && theme.set("later", "keyword", "blue"), "names from later");
}

void testStartingFromAnother() {
    Theme theme = smallTheme();
    check(theme.set("palette", "orange", "#00FF00"), "another color for a name");
    check(theme.styleColor(StyleId::Keyword) == ThemeColor{.green = 0xFF, .isBold = true} &&
              theme.color(ThemeRole::Selection) == ThemeColor{.green = 0xFF, .opacity = 0.22},
          "changing the palette changes all that uses it");
    check(smallTheme().styleColor(StyleId::Keyword).red == 0xC9, "and nothing in the other theme");
}

} // namespace

void testThemes() {
    testReadingColors();
    testWhatIsntAColor();
    testStartingFromAnother();
}

} // namespace transom::checks
