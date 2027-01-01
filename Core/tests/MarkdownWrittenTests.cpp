#include "Checks.h"
#include "Editor.h"
#include "MarkdownPress.h"
#include "TransomCore/MarkdownPreview.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <random>
#include <source_location>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

// What's edited as its code in the preview: HTML, what doesn't show, and a file's settings. And footnotes, which are
// edited where they're written.

namespace transom::checks {

namespace {

std::string textOf(const MarkdownPreview& preview, const PreviewBlock& block) {
    std::string text;
    for (std::int32_t run = block.firstRun; run < block.firstRun + block.runCount; ++run) {
        text.append(preview.text() + preview.runs()[run].textStart,
                    static_cast<std::size_t>(preview.runs()[run].textLength));
    }
    return text;
}

// The code of each block that's edited as that, in brackets, with what there's nothing to see of in front of it. Every
// other paragraph is between slashes.
std::string written(const std::string& markdown, std::int64_t cursor, bool isBlockAsCode = false) {
    const Preview preview{MarkdownPreview::readForEditing(nullptr, Rope::fromText(markdown), {cursor}, isBlockAsCode),
                          transomReleaseMarkdownPreview};
    constexpr std::array<std::string_view, 6> kHidden = {"", "links ", "comment ", "footnote ", "html ", "several "};
    std::string result;
    for (std::int32_t index = 0; index < preview->blockCount(); ++index) {
        const PreviewBlock& block = preview->blocks()[index];
        if (block.kind == PreviewBlockKind::Written) {
            const bool isHidden = block.hidden != PreviewHidden::None;
            result += isHidden ? std::string(kHidden.at(static_cast<std::size_t>(block.hidden))) +
                                     std::to_string(block.hiddenCount) + " "
                               : "";
            result += "[" + textOf(*preview, block) + "]";
            index = block.end - 1;
        } else if (block.runCount > 0) {
            result += "/" + textOf(*preview, block) + "/";
        }
    }
    return result;
}

void testWhatIsWritten() {
    const std::vector<std::pair<std::string, std::string>> cases = {
        {"a\n\n<div>\nb\n</div>\n\nc", "/a/[<div>\nb\n</div>]/c/"},
        {"<div>\n\n**b**\n\n</div>\n\nc", "[<div>\n\n**b**\n\n</div>]/c/"},
        {"<div>\n\n<div>\n\nb\n\n</div>\n\n</div>\n\nc", "[<div>\n\n<div>\n\nb\n\n</div>\n\n</div>]/c/"},
        {"<p>a</p>\n\n<p>b</p>", "[<p>a</p>][<p>b</p>]"},
        // One that never ends is only itself, and so is a comment.
        {"<div>\n\nb\n\nc", "html 1 [<div>]/b//c/"},
        {"<div>\n\n<b>\n\n</div>\n\nc", "html 1 [<div>\n\n<b>\n\n</div>]/c/"},
        {"<!-- a\n\nb", "[<!-- a]/b/"},
        {"<pre\n\nb", "[<pre]/b/"},
        {"<!-- a\n\nb -->\n\nc", "comment 1 [<!-- a\n\nb -->]/c/"},
        {"</div>\n\na", "html 1 [</div>]/a/"},
        {"<a name=\"b\"></a>\n\na", "html 1 [<a name=\"b\"></a>]/a/"},
        {"<br>\n\na", "[<br>]/a/"},
        {"<img src=\"a\">", "[<img src=\"a\">]"},
        {"> <div>\n> a\n>\n> b\n> </div>", "[<div>\na\n\nb\n</div>]"},
        {"- a\n\n  <div>\n  b\n  </div>", "/a/[<div>\nb\n</div>]"},
        {"a <b>b</b>", "/a <b>b</b>/"},
        // What doesn't show.
        {"[a]: b\n[c]: d\n\ne", "links 2 [[a]: b\n[c]: d]/e/"},
        {"[a]: b\nc", "links 1 [[a]: b]/c/"},
        {"a\n\n<!-- b -->\n\n[c]: d\n\n\n[e]: f", "/a/several 3 [<!-- b -->\n\n[c]: d\n\n\n[e]: f]"},
        {"> [a]: b\n> c", "links 1 [[a]: b]/c/"},
        {"- a\n- <!-- b -->\n- c", "/a/comment 1 [<!-- b -->]/c/"},
        {"a\n\n[^b]: c\n    d\n\ne", "/a/footnote 1 [[^b]: c\n    d]/e/"},
        // One that something refers to is where it's written.
        {"a[^b]\n\n[^b]: c\n\nd", "/a1[^b]//c ↩\xEF\xB8\x8E//d/"},
        {"a[^b]\n\n[^b]:\n\nd", "/a1[^b]//↩\xEF\xB8\x8E//d/"},
        {"[^b]: c\n\n    d\n\na[^b]\n\n[e]: f", "/c//d ↩\xEF\xB8\x8E//a1[^b]/links 1 [[e]: f]"},
        // After something else than text, there's no way back.
        {"a[^b]\n\n[^b]: c\n\n    - d", "/a1[^b]//c//d/"},
        {"> a[^b]\n>\n> [^b]: c\n\nd", "/a1[^b]//c ↩\xEF\xB8\x8E//d/"},
        {"<div>\n\n[^b]: c\n\n</div>\n\na[^b]", "[<div>\n\n[^b]: c\n\n</div>]/a1[^b]/"},
    };
    for (const auto& [text, shown] : cases) {
        const auto cursor = static_cast<std::int64_t>(text.size());
        const std::string found = written(text, cursor);
        std::string name = "edited as its code, " + text;
        name += "\nis\n" + found;
        check(found == shown, name);
        std::string windows = written(withWindowsLines(text), 0);
        std::erase(windows, '\r');
        name = "with other line endings, " + text;
        name += "\nis\n" + windows;
        check(windows == shown, name);
    }
    check(written("<picture>\n\n\n</picture>\n\na", 10) == "html 1 [<picture>\n\n\n</picture>]/a/",
          "an empty line in HTML doesn't end it");
}

void testABlockAsCode() {
    const std::string text = "a *b*\n\n- c\n  - d\n\n| e |\n|---|\n\nf[^g]\n\n[^g]: h";
    const auto shows = [&](std::string_view place, const std::string& part) {
        const std::string found = written(text, static_cast<std::int64_t>(text.find(place)), true);
        check(found.find(part) != std::string::npos, "as its code from " + std::string(place) + ": " + found);
    };
    shows("b*", "[a *b*]");
    shows("d\n", "[- c\n  - d]");
    shows("---|", "[| e |\n|---|]");
    shows("h", "[[^g]: h]");
    check(written("```\na\n```", 5, true) == "/```\na\n```/", "a block of code shows its own code");
    check(written("> <b>\n> c\n\nd", 3, true) == "[> <b>\n> c]/d/", "with the HTML in it");
}

void testKeysInHtml() {
    checkKeys(
        {
            {"<div>\na¦\n</div>", "⏎b", "<div>\na\nb¦\n</div>"},
            {"<div>\na\n</div>¦\n", "⏎b", "<div>\na\n</div>\n\nb¦\n"},
            {"<div>\n\na\n\n</div>¦", "⏎", "<div>\n\na\n\n</div>\n\n¦"},
            {"a\n\n¦<div></div>", "⏎", "a\n\n¦\n\n<div></div>"},
            {"<div>¦\n\na", "⏎b", "<div>\n    b¦\n\na"},
            {"<div>\n¦a\n</div>", "⌫", "<div>¦a\n</div>"},
            {"a\n\n¦<div></div>", "⌫", "a\n\n¦<div></div>"},
            {"<div>\n«a\nb»\n</div>", "c", "<div>\nc¦\n</div>"},
            {"<div>\n«a\nb»\n</div>", "⌫", "<div>\n¦\n</div>"},
            {"<table>\n<tr><td>¦a</td></tr>\n</table>", "⇥", "<table>\n<tr><td>    ¦a</td></tr>\n</table>"},
            {"<table>\n    <tr>¦</tr>\n</table>", "⇤", "<table>\n<tr>¦</tr>\n</table>"},
            {"> <div>\n> a¦\n> </div>", "⏎b", "> <div>\n> a\n> b¦\n> </div>"},
            {"> <div>\n> ¦a\n> </div>", "⌫", "> <div>¦a\n> </div>"},
            {"> <div>\n> a</div>¦", "⏎b", "> <div>\n> a</div>\n>\n> b¦"},
            {"- <p>¦</p>", "⏎b", "- <p>\n  b¦</p>"},
            {"- <p>b</p>¦", "⏎c", "- <p>b</p>\n\n  c¦"},
            // Out of it, and into other HTML.
            {"<p>a«b</p>\n\nc»d", "⌫", "<p>a¦d"},
            {"<p>a«b</p>\n\nc»d", "x", "<p>ax¦d"},
            {"a«b\n\n<!-- c --»>\n\n<!-- d -->", "⌫", "a¦>\n\n<!-- d -->"},
            {"<!-- a «b -->\n\nc»\n\n<!-- d -->", "⌫", "<!-- a «b -->\n\nc»\n\n<!-- d -->"},
            // Out of the first of two that are one block.
            {"<!-- a -->¦\n\n<!-- b -->", "⏎c", "<!-- a -->\n\nc¦\n\n<!-- b -->"},
            // A comment that's started has an end.
            {"¦\n\na\n\n<!-- b -->", "<!-- c -->", "<!-- c -->¦\n\na\n\n<!-- b -->"},
            {"<!--¦-->", "-->⏎a", "<!---->\n\na¦"},
            {"a <!¦", "--", "a <!--¦"},
            {"[a]: b¦\n\nc", "⏎[d]: e", "[a]: b\n[d]: e¦\n\nc"},
        },
        press);
}

void testPastingInHtml() {
    const auto pastes = [](std::string_view before, const std::string& text, std::string_view after,
                           const std::source_location& where = std::source_location::current()) {
        const auto act = [&](const Editor& editor) { editor.view->typeInPreview(text, placeOf(editor)); };
        expect("markdown", before, act, after, where);
    };
    // Indented as in the code.
    pastes("<div>\n¦\n</div>", "a\n\nb", "<div>\n    a\n\n    b¦\n</div>");
    pastes("> <div>\n> ¦\n> </div>", "a\nb", "> <div>\n> a\n> b¦\n> </div>");
    pastes("- <div>\n  «c»\n  </div>", "a\nb", "- <div>\n  a\n  b¦\n  </div>");
}

void testKeysInSettings() {
    checkKeys(
        {
            {"---\na: 1¦\n---\n\nb", "⏎c: 2", "---\na: 1\nc: 2¦\n---\n\nb"},
            {"---\na: 1\n---¦\n\nb", "⏎c", "---\na: 1\n---\n\nc¦\n\nb"},
            {"---¦\na: 1\n---", "⏎", "---\n¦\na: 1\n---"},
            {"---¦\na: 1\n---", "x", "---¦\na: 1\n---"},
            {"---\na: 1\n-¦--", "⌫", "---\na: 1\n-¦--"},
            {"---\na: 1\n¦---", "⌫", "---\na: 1¦\n---"},
            {"---\n¦a: 1\n---", "⌫", "---¦\na: 1\n---"},
            {"---\na: «1\n---\n\nb»c", "⌫", "---\na: «1\n---\n\nb»c"},
            {"«---\na: 1\n---»\n\nb", "⌫", "¦\n\nb"},
            {"---\na: 1¦\nb: 2\n---", "⌫⌫⌫⌫c: 3", "---\nc: 3¦\nb: 2\n---"},
        },
        press);
}

void testFootnotes() {
    checkKeys(
        {
            {"a[^b]\n\n[^b]: c¦\n\nd", "e", "a[^b]\n\n[^b]: ce¦\n\nd"},
            {"a[^b]\n\n[^b]: c¦\n\nd", "⏎e", "a[^b]\n\n[^b]: c\n\n    e¦\n\nd"},
            {"a[^b]\n\n[^b]: c\n\n    d¦\n\ne", "⏎f", "a[^b]\n\n[^b]: c\n\n    d\n\n    f¦\n\ne"},
            {"a[^b]\n\n[^b]: c¦\n\nd", "⏎⏎e", "a[^b]\n\n[^b]: c\n\ne¦\n\nd"},
            {"a[^b]\n\n[^b]: c¦\n\nd", "⇧e", "a[^b]\n\n[^b]: c\\\n    e¦\n\nd"},
            {"a[^b]\n\n[^b]: - c¦\n\nd", "⏎e", "a[^b]\n\n[^b]: - c\n    - e¦\n\nd"},
        },
        press);
    const auto removes = [](std::string_view before, std::string_view after,
                            const std::source_location& where = std::source_location::current()) {
        const auto act = [](const Editor& editor) {
            editor.view->removeEmptyFootnote(editor.view->primarySelection().head);
        };
        expect("markdown", before, act, after, where);
    };
    removes("a[^b] c\n\n[^b]: ¦\n\nd", "a[^b] c¦\n\nd");
    removes("[^b]: ¦\n\nd [^b]", "¦\n\nd [^b]");
    removes("a[^b]\n\n[^b]: ¦", "a[^b]¦");
    removes("a[^b]\n\n[^b]: ¦c", "a[^b]\n\n[^b]: ¦c");
}

// Whatever is done in something that's edited as its code, what's around it stays.
void testWrittenKeysAtRandom() {
    static constexpr std::array<std::string_view, 10> kBlocks = {
        "<div>\n  <b>a</b>\n</div>",
        "<div align=\"center\">\n\n**a** [b](c)\n\n- d\n\n</div>",
        "<table>\n<tr><td>a</td><td>\n\nb | c\n\n</td></tr>\n</table>",
        "<!-- a\n\nb -->",
        "[a]: b\n[c]: <d> \"e\"",
        "<details>\n<summary>a</summary>\n\n```\nb\n```\n\n</details>",
        "<img src=\"a\">",
        "[^a]: b\n\n    c",
        "<a name=\"日本\"></a>",
        "<p>\n\na"};
    static constexpr std::array<std::string_view, 20> kKeys = {"x", " ", "<", ">", "-", "!", "/", "`", "\"", "é",
                                                               "⏎", "⏎", "⇧", "⌫", "⌫", "⌫", "⇥", "⇤", "|",  "*"};
    std::mt19937 random(27); // NOLINT(bugprone-random-generator-seed)
    int changedCount = 0;
    int count = 0;
    for (int round = 0; round < 2500; ++round) {
        std::string block(kBlocks.at(random() % kBlocks.size()));
        const std::string_view prefix = std::array<std::string_view, 4>{"", "", "> ", "  "}.at(random() % 4);
        for (std::size_t at = block.find('\n'); at != std::string::npos;
             at = block.find('\n', at + 1 + prefix.size())) {
            block.insert(at + 1, prefix);
        }
        block.insert(0, prefix == "  " ? "- " : prefix);
        std::string above = random() % 2 == 0 ? "Above\n\n" : "";
        std::string below = "\n\n| a | b |\n|---|---|\n\n<!-- last -->\n";
        if (random() % 4 == 0) {
            above = withWindowsLines(above);
            below = withWindowsLines(below);
            block = withWindowsLines(block);
        }
        std::string text = above;
        text += block;
        text += below;
        const Editor editor("", text);
        editor.document->highlight(Language::withId("markdown"));
        for (int key = 0; key < 5; ++key) {
            const std::string now = editor.document->string();
            const std::size_t length = now.size() - std::min(now.size(), above.size() + below.size());
            const auto somewhere = [&] {
                return byteOffset(characterStart(now, std::min(above.size() + (random() % (length + 1)), now.size())));
            };
            if (key == 0 || random() % 3 == 0) {
                const ByteOffset anchor = somewhere();
                editor.view->setSelection(anchor, random() % 4 == 0 ? somewhere() : anchor);
            }
            if (placeOf(editor) != PreviewPlace::Written) {
                break;
            }
            const std::string_view pressed = kKeys.at(random() % kKeys.size());
            const std::string what = std::string(pressed) + " in\n" + editor.marked() + "\nmade\n";
            if (pressed == "é") {
                editor.view->typeInPreview("é", PreviewPlace::Written);
            } else {
                press(editor, pressed);
            }
            const std::string after = editor.document->string();
            ++count;
            changedCount += after == now ? 0 : 1;
            check(after.starts_with(above) && after.ends_with(below),
                  "what's around it stays: " + what + editor.marked());
            const Preview preview = shownIn(editor);
            const PreviewBlock* last = nullptr;
            // Without one of its fences, code takes in all that's below it, as it does in the file.
            bool isCodeWhole = block.find("```") == std::string::npos;
            for (std::int32_t index = 0; index < preview->blockCount(); ++index) {
                const PreviewBlock& found = preview->blocks()[index];
                isCodeWhole = isCodeWhole || (found.kind == PreviewBlockKind::Table && found.columns == 2 &&
                                              found.source.end.value + 20 > static_cast<std::int64_t>(after.size()));
                last = found.kind == PreviewBlockKind::Written ? &found : last;
            }
            if (!isCodeWhole) {
                break;
            }
            check(last != nullptr && textOf(*preview, *last).ends_with("<!-- last -->"),
                  "the comment below is still one: " + what + editor.marked());
        }
        while (editor.document->canUndo()) {
            editor.view->undo();
        }
        check(editor.document->string() == text, "all undone: " + text);
    }
    check(changedCount > count / 3,
          "most keys do something: " + std::to_string(changedCount) + " of " + std::to_string(count));
}

} // namespace

void testMarkdownWritten() {
    testWhatIsWritten();
    testABlockAsCode();
    testKeysInHtml();
    testPastingInHtml();
    testKeysInSettings();
    testFootnotes();
    testWrittenKeysAtRandom();
}

} // namespace transom::checks
