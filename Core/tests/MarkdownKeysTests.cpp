#include "Checks.h"
#include "Editor.h"
#include "TransomCore/MarkdownPreview.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <functional>
#include <memory>
#include <random>
#include <source_location>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace transom::checks {

namespace {

using Act = std::function<void(const Editor&, PreviewPlace)>;
using Preview = std::unique_ptr<MarkdownPreview, void (*)(MarkdownPreview*)>;

Preview shownIn(const Editor& editor) {
    return {
        MarkdownPreview::readForEditing(nullptr, editor.document->currentText(), editor.view->primarySelection().head),
        transomReleaseMarkdownPreview};
}

// As an app tells it from what's on screen.
PreviewPlace placeOf(const Editor& editor) {
    const Preview preview = shownIn(editor);
    const SelectionSpan selection = editor.view->primarySelection();
    const ByteOffset start = std::min(selection.anchor, selection.head);
    PreviewPlace place = PreviewPlace::Text;
    for (std::int32_t index = 0; index < preview->blockCount(); ++index) {
        const PreviewBlock& block = preview->blocks()[index];
        if (block.source.start > start || block.source.end < start) {
            continue;
        }
        if (block.kind == PreviewBlockKind::Code) {
            place = PreviewPlace::Code;
        } else if (block.kind == PreviewBlockKind::Table) {
            place = PreviewPlace::Cell;
        }
    }
    return place;
}

// Whether the cursor and the selection's start can be there on screen.
bool isOnScreen(const Editor& editor) {
    const Preview preview = shownIn(editor);
    const SelectionSpan selection = editor.view->primarySelection();
    return std::ranges::all_of(std::array{selection.anchor, selection.head}, [&](ByteOffset place) {
        for (std::int32_t index = 0; index < preview->runCount(); ++index) {
            const PreviewRun& run = preview->runs()[index];
            // The end of a line break is where the next line's text starts, which can be further in.
            const bool isEnd =
                run.source.end == place && place.value > 0 &&
                editor.document->string().substr(0, static_cast<std::size_t>(place.value)).back() != '\n';
            if (run.source.start == place || isEnd ||
                (run.isVerbatim && run.source.start < place && place < run.source.end)) {
                return true;
            }
        }
        return false;
    });
}

void types(const Editor& editor, std::string_view typed) {
    for (const char character : typed) {
        editor.view->typeInPreview(std::string(1, character), placeOf(editor));
        editor.parse();
    }
}

// What each key does. ⏎ is Return, ⇧ is ⇧Return, ⌫ is Backspace, ⇥ is Tab, and ⇤ is ⇧Tab. Anything else is typed.
void press(const Editor& editor, std::string_view keys) {
    while (!keys.empty()) {
        const PreviewPlace place = placeOf(editor);
        const auto takes = [&](std::string_view key) {
            if (!keys.starts_with(key)) {
                return false;
            }
            keys.remove_prefix(key.size());
            return true;
        };
        if (takes("⏎")) {
            editor.view->insertParagraph(place);
        } else if (takes("⇧")) {
            editor.view->insertLineBreak(place);
        } else if (takes("⌫")) {
            editor.view->removeInPreview(place);
        } else if (takes("⇥")) {
            place == PreviewPlace::Code ? editor.view->indentCode(false) : editor.view->goToCell(false);
        } else if (takes("⇤")) {
            place == PreviewPlace::Code ? editor.view->indentCode(true) : editor.view->goToCell(true);
        } else {
            types(editor, keys.substr(0, 1));
            keys.remove_prefix(1);
        }
        editor.parse();
    }
}

std::string withWindowsLines(std::string text) {
    for (std::size_t at = text.find('\n'); at != std::string::npos; at = text.find('\n', at + 2)) {
        text.replace(at, 1, "\r\n");
    }
    return text;
}

struct Case {
    std::string before;
    std::string keys;
    std::string after;
};

void checkKeys(const std::vector<Case>& cases) {
    for (const Case& each : cases) {
        expect("markdown", each.before, [&](const Editor& editor) { press(editor, each.keys); }, each.after);
        // The same in a file with other line endings.
        if (each.before.find('\n') != std::string::npos) {
            expect(
                "markdown", withWindowsLines(each.before), [&](const Editor& editor) { press(editor, each.keys); },
                withWindowsLines(each.after));
        }
    }
}

void testTypingInCells() {
    const std::string rule = "\n|---|---|\n";
    checkKeys({
        {"| a¦ | b |" + rule, " c", "| a c¦ | b |" + rule},
        {"|a¦|b|" + rule, " c", "|a c¦|b|" + rule},
        {"| a¦ | b |" + rule, "|", "| a\\|¦ | b |" + rule},
        {"| a¦ | b |" + rule, "\\", "| a\\¦ | b |" + rule},
        {"| a¦ | b |" + rule, "\\|", "| a\\|¦ | b |" + rule},
        {"|a¦|b|" + rule, "\\", "|a\\\\¦|b|" + rule},
        {"|a¦\\|c|b|" + rule, "\\", "|a\\\\¦\\|c|b|" + rule},
        {"| a\\¦| | b |" + rule, "x", "| ax¦\\| | b |" + rule},
        {"| `a¦` | b |" + rule, "|", "| `a\\|¦` | b |" + rule},
        {"| ¦ | b |" + rule, "x", "| x¦ | b |" + rule},
        {"|¦|b|" + rule, "x", "|x¦|b|" + rule},
        {"| ¦     | b |" + rule, "x", "| x¦     | b |" + rule},
        {"| a¦ | b |" + rule, "⇧c", "| a<br>c¦ | b |" + rule},
        {"> | a¦ | b |\n> |---|---|\n", "|", "> | a\\|¦ | b |\n> |---|---|\n"},
        {"- | a¦ | b |\n  |---|---|\n", "|", "- | a\\|¦ | b |\n  |---|---|\n"},
        // A row without a `|` at each end.
        {"a¦ | b\n---|---\n", "⌫", "| ¦ | b\n---|---\n"},
        {"a | b¦\n---|---\n", "⌫", "a | ¦ |\n---|---\n"},
        {"a | b\n---|---\n¦c | d\n", "- ", "a | b\n---|---\n| - ¦c | d\n"},
        // A row with fewer cells than its header.
        {"| a | b |" + rule + "| c |¦\n", "d", "| a | b |" + rule + "| c | d¦ |\n"},
        {"a | b\n---|---\nc¦\n", "⇥d", "a | b\n---|---\nc | d¦ |\n"},
    });
}

void testRemovingInCells() {
    const std::string rule = "\n|---|---|\n";
    checkKeys({
        {"| ab¦ | b |" + rule, "⌫", "| a¦ | b |" + rule},
        {"| a¦ | b |" + rule, "⌫", "| ¦ | b |" + rule},
        {"| a | ¦b |" + rule, "⌫", "| a | ¦b |" + rule},
        {"| ¦a | b |" + rule, "⌫", "| ¦a | b |" + rule},
        {"| a\\|¦ | b |" + rule, "⌫", "| a¦ | b |" + rule},
        {"|a\\|¦|b|" + rule, "⌫", "|a¦|b|" + rule},
        {"|a\\¦||b|" + rule, "⌫", "|a¦|b|" + rule},
        {"|a\\\\¦|b|" + rule, "⌫", "|a¦|b|" + rule},
        {"|\\a¦|b|" + rule, "⌫", "|\\\\¦|b|" + rule},
        {"| a«b | c»d |" + rule, "⌫", "| a«b | c»d |" + rule},
        {"| a«b | c»d |" + rule, "x", "| a«b | c»d |" + rule},
        {"| «ab» | c |" + rule, "⌫", "| ¦ | c |" + rule},
        {"| «ab» | c |" + rule, "|", "| \\|¦ | c |" + rule},
        {"one\n\n| «a | b |\n|---|---|\n| c | d» |\n\ntwo", "⌫", "one\n\n¦\n\ntwo"},
        {"o«ne\n\n| a | b |\n|---|---|\n| c | d |\n\nt»wo", "⌫", "o¦wo"},
        {"o«ne\n\n| a» | b |\n|---|---|\n", "⌫", "o«ne\n\n| a» | b |\n|---|---|\n"},
        // The row that Tab added goes again.
        {"| a | b |" + rule + "| ¦ |  |\n", "⌫", "| a | b¦ |" + rule},
        {"| a | b |" + rule + "| c | d |\n| ¦ |  |\n", "⌫", "| a | b |" + rule + "| c | d¦ |\n"},
        {"| a | b |" + rule + "|  | ¦ |\n", "⌫", "| a | b |" + rule + "|  | ¦ |\n"},
        {"| ¦ |  |" + rule, "⌫", "| ¦ |  |" + rule},
    });
}

void testGoingThroughCells() {
    const std::string rule = "\n|---|---|\n";
    checkKeys({
        {"| a¦ | b |" + rule, "⇥", "| a | «b» |" + rule},
        {"| a | ¦b |" + rule, "⇤", "| «a» | b |" + rule},
        {"| ¦a | b |" + rule, "⇤", "| ¦a | b |" + rule},
        {"| a | b¦ |" + rule + "| c | d |", "⇥", "| a | b |" + rule + "| «c» | d |"},
        {"| a | b |" + rule + "| ¦c | d |", "⇤", "| a | «b» |" + rule + "| c | d |"},
        {"| a | b¦ |" + rule + "| c |  |", "⏎", "| a | b |" + rule + "| c | ¦ |"},
        {"| a¦ | b |" + rule + "| cd | e |", "⏎", "| a | b |" + rule + "| cd¦ | e |"},
        // A new row has the spacing of the others.
        {"| a | bb |" + rule + "| c | d¦ |", "⇥e⇥f", "| a | bb |" + rule + "| c | d |\n| e | f¦ |"},
        {"|a|bb|\n|-|-|\n|c|d¦|\n\ntext", "⇥e", "|a|bb|\n|-|-|\n|c|d|\n|e¦||\n\ntext"},
        {"| a   | b    |\n| --- | ---- |\n| ccc | dddd¦ |\n", "⇥",
         "| a   | b    |\n| --- | ---- |\n| ccc | dddd |\n| ¦    |      |\n"},
        {"| 日本 | b |\n| ---- | - |\n| c    | d¦ |\n", "⇥",
         "| 日本 | b |\n| ---- | - |\n| c    | d |\n| ¦     |  |\n"},
        {"| a | b¦ |" + rule, "⇥", "| a | b |" + rule + "| ¦ |  |\n"},
        {"a | b\n--|--\nc | d¦", "⇥", "a | b\n--|--\nc | d\n| ¦ |  |"},
        {"> | a | b |\n> |---|---|\n> | c | d¦ |\n", "⇥e", "> | a | b |\n> |---|---|\n> | c | d |\n> | e¦ |  |\n"},
        {"- | a | b¦ |\n  |---|---|\n", "⇥e", "- | a | b |\n  |---|---|\n  | e¦ |  |\n"},
        // Out of the table.
        {"| a | b |" + rule + "| c¦ | d |\n", "⏎x", "| a | b |" + rule + "| c | d |\n\nx¦\n"},
        {"> | a |\n> |---|\n> | c¦ |", "⏎x", "> | a |\n> |---|\n> | c |\n>\n> x¦"},
        {"| ¦a | b |" + rule, "⏎", "¦\n\n| a | b |" + rule},
        {"text\n\n| ¦a |\n|---|\n| b |", "⏎", "text\n\n| a |\n|---|\n| b¦ |"},
        // Typing a table's first row makes one.
        {"¦", "| a | bcde |⏎x", "| a | bcde |\n| --- | ---- |\n| x¦ |  |"},
        {"text\n\n¦\n\nmore", "|a|b|⏎x", "text\n\n|a|b|\n|---|---|\n|x¦||\n\nmore"},
        {"> ¦", "| a |⏎x", "> | a |\n> | --- |\n> | x¦ |"},
        {"¦", "a | b⏎", "a | b\n\n¦"},
    });
}

void testTypingInCode() {
    checkKeys({
        {"```\na¦\n```", "b", "```\nab¦\n```"},
        {"```¦\na\n```", "php", "```php¦\na\n```"},
        {"```p¦hp\na\n```", "`", "```p¦hp\na\n```"},
        {"```¦\na\n```", "`", "````¦\na\n````"},
        {"¦```\na\n```", "x", "¦```\na\n```"},
        {"`¦``\na\n```", "x", "`¦``\na\n```"},
        {"```\na\n```¦", "x", "```\na\n```¦"},
        {"```\na\n¦```", "x", "```\na\nx¦\n```"},
        {"```\n¦```\n", "x", "```\nx¦\n```\n"},
        {"> ```\n> ¦```\n", "x", "> ```\n> x¦\n> ```\n"},
        // Typing the first fence brings the last.
        {"¦\n\ntext", "```js⏎a", "```js\na¦\n```\n\ntext"},
        {"- ¦\n- b", "```⏎a", "- ```\n  a¦\n  ```\n- b"},
        {"¦\n\n```\na\n```", "```", "```¦\n```\n\n```\na\n```"},
        {"¦\n\n```php\na\n```", "~~~", "~~~¦\n~~~\n\n```php\na\n```"},
        {"¦", "a ```", "a ```¦"},
        // And typing the last goes over the one that's there.
        {"¦\n\ntext", "```⏎a⏎```⏎b", "```\na\n```\n\nb¦\n\ntext"},
        {"``¦\na\n```", "`", "```¦\na\n```"},
        // Code with a fence in it has longer ones around it.
        {"```\na\n¦\nb\n```", "```", "````\na\n```¦\nb\n````"},
        {"```\na«b\nc»d\n```", "x", "```\nax¦d\n```"},
        {"```\na«b\n```\n\nc»d", "x", "```\na«b\n```\n\nc»d"},
        {"a«b\n\n```\nc\n```\n\nd»e", "x", "ax¦e"},
        {"a«b\n\n```\nc»\n```\n\nde", "x", "ax¦\n\nde"},
    });
}

void testReturnInCode() {
    checkKeys({
        {"```\na¦\n```", "⏎", "```\na\n¦\n```"},
        {"```\n  a¦b\n```", "⏎", "```\n  a\n  ¦b\n```"},
        {"```\n- a¦\n```", "⏎", "```\n- a\n¦\n```"},
        {"> ```\n> > a¦\n> ```", "⏎", "> ```\n> > a\n> ¦\n> ```"},
        {"> ```\n>\n> a¦\n> ```", "⏎⏎b", "> ```\n>\n> a\n> \n> b¦\n> ```"},
        {"- ```\n  a¦\n  ```", "⏎b", "- ```\n  a\n  b¦\n  ```"},
        {"```js¦\na\n```", "⏎", "```js\n¦\na\n```"},
        {"```¦\n```", "⏎a", "```\na¦\n```"},
        {"```\na\n¦```", "⏎", "```\na\n\n¦```"},
        {"```\na\n```¦", "⏎b", "```\na\n```\n\nb¦"},
        {"```\na\n```¦\n\nc", "⏎b", "```\na\n```\n\nb¦\n\nc"},
        {"¦```\na\n```", "⏎", "¦\n\n```\na\n```"},
        {"> a\n>\n> ¦```\n> a\n> ```", "⏎", "> a\n>\n> ¦\n>\n> ```\n> a\n> ```"},
        {"- ```\n  a\n  ```¦\n- b", "⏎c", "- ```\n  a\n  ```\n\n  c¦\n- b"},
        {"```\na\n    ```¦\nb\n```", "⏎", "```\na\n    ```\n    ¦\nb\n```"},
        {"```\na¦```\n```", "⏎", "````\na\n¦```\n````"},
        {"```\na¦\n```", "⇧", "```\na\n¦\n```"},
    });
}

void testBackspaceInCode() {
    checkKeys({
        {"```\nab¦\n```", "⌫", "```\na¦\n```"},
        {"```\na\n¦b\n```", "⌫", "```\na¦b\n```"},
        {"> ```\n> a\n> ¦b\n> ```", "⌫", "> ```\n> a¦b\n> ```"},
        {"```php\n¦a\n```", "⌫", "```php¦\na\n```"},
        {"```php\n¦\na\n```", "⌫", "```php¦\na\n```"},
        {"```\n¦\n```", "⌫", "¦"},
        {"```¦\n```", "⌫", "¦"},
        {"```php¦\na\n```", "⌫", "```ph¦\na\n```"},
        {"text\n\n```¦\na\n```", "⌫", "text\n\n¦a"},
        {"```\na\n```¦", "⌫", "```\na¦\n```"},
        {"```\na\n¦```", "⌫", "```\na¦\n```"},
        {"```\na\n x¦```\n```", "⌫", "````\na\n ¦```\n````"},
        {"```\n        ¦a\n```", "⌫", "```\n    ¦a\n```"},
        {"- ```\n      ¦a\n  ```", "⌫", "- ```\n  ¦a\n  ```"},
        {"```\na\n«b\n»```", "⌫", "```\na\n¦```"},
    });
    const auto joins = [](std::string_view before, ByteRange between, std::string_view after) {
        expect("markdown", before, [&](const Editor& editor) { editor.view->joinInPreview(between); }, after);
    };
    joins("a\n\n¦b", {.start = {1}, .end = {3}}, "a¦b");
    joins("```\na\n```\n\n¦b", {.start = {9}, .end = {11}}, "```\na\n```¦\n\nb");
    joins("```\na\n```\n\n¦\n\nb", {.start = {9}, .end = {11}}, "```\na\n```¦\n\nb");
    joins("a\n\n¦```\nb\n```", {.start = {1}, .end = {3}}, "a¦\n\n```\nb\n```");
    joins("| a |\n|---|\n| c |\n\n¦\n\nb", {.start = {15}, .end = {19}}, "| a |\n|---|\n| c |¦\n\nb");
    joins("| a |\n|---|\n| c |\n\n¦b", {.start = {15}, .end = {19}}, "| a |\n|---|\n| c¦ |\n\nb");
    joins("a\n\n[b]: c\n\n¦d", {.start = {1}, .end = {11}}, "a\n\n[b]: c\n¦d");
    joins("| a |\n|---|\n\n¦b", {.start = {11}, .end = {13}}, "| a |\n|---|¦\n\nb");
}

void testTabInCode() {
    checkKeys({
        {"```\n¦a\n```", "⇥", "```\n    ¦a\n```"},
        {"```\nab¦\n```", "⇥", "```\nab  ¦\n```"},
        {"> ```\n> «a\n> b»\n> ```", "⇥", "> ```\n>     «a\n>     b»\n> ```"},
        {"> ```\n>     «a\n>   b»\n> ```", "⇤", "> ```\n> «a\n> b»\n> ```"},
        {"- ```\n      a¦\n  ```", "⇤⇤", "- ```\n  a¦\n  ```"},
        {"```¦\na\n```", "⇥", "```¦\na\n```"},
        {"```\na\n```¦", "⇥", "```\na\n```¦"},
    });
    const auto goesBelow = [](std::string_view before, std::string_view after) {
        expect("markdown", before, [](const Editor& editor) { editor.view->goBelowCode(); }, after);
    };
    goesBelow("```\na\n```¦\n", "```\na\n```\n¦");
    goesBelow("```\na\n```¦", "```\na\n```¦");
    goesBelow("```\na\n```¦\n\nb", "```\na\n```¦\n\nb");
}

void testLeavingAnImage() {
    checkKeys({
        {"![a¦](b.png)", "⏎c", "![a](b.png)\n\nc¦"},
        {"![a](b.png)¦", "⏎c", "![a](b.png)\n\nc¦"},
        {"- [![a](b¦)](c) d", "⇧", "- [![a](b)\\\n¦](c) d"},
    });
}

// As it's typed, one letter after another.
void testCurlingQuotes() {
    const auto curls = [](std::string_view before, std::string_view typed, std::string_view after,
                          const std::source_location& where = std::source_location::current()) {
        const auto type = [&](const Editor& editor) {
            for (const char character : typed) {
                editor.view->typeInPreview(std::string(1, character), placeOf(editor));
                editor.view->curlTypedQuotes();
                editor.parse();
            }
        };
        expect("markdown", before, type, after, where);
    };
    curls("¦", R"("It's" 'so', he said ("yes").)", "“It’s” ‘so’, he said (“yes”).¦");
    curls("- a\n- ¦", "\"b\"", "- a\n- “b”¦");
    curls("> ¦", "\"'a' b\"", "> “‘a’ b”¦");
    curls("# ¦", "the '90s\" ", "# the ‘90s” ¦");
    curls("a **¦**", "\"b\"", "a **“b”¦**");
    curls("**a**¦", "\"", "**a**”¦");
    curls("one—¦", "\"two\"", "one—“two”¦");
    curls("| ¦ |\n|---|", "\"a\"", "| “a”¦ |\n|---|");
    curls("a «b» c", "\"", "a “«b»” c");
    curls("¦ a ¦", "\"", "“¦ a “¦");
    // These mean something as they are.
    curls("a `b¦`", "\"'", "a `b\"'¦`");
    curls("a `b¦", "\"", "a `b\"¦");
    curls("```\n¦\n```", "\"a'", "```\n\"a'¦\n```");
    curls("    a¦", "\"", "    a\"¦");
    curls("---\ntitle: ¦\n---\n", "\"a\"", "---\ntitle: \"a\"¦\n---\n");
    curls("a <b class=¦", "\"c\"", "a <b class=\"c\"¦");
    curls("a <b title=¦>c</b>", "\"d\"", "a <b title=\"d\"¦>c</b>");
    curls("<div>\n¦\n</div>", "\"", "<div>\n\"¦\"\n</div>");
    curls("[a](b ¦", "\"c\"", "[a](b \"c\"¦");
    curls("[a](b ¦)", "\"c\"", "[a](b \"c\"¦)");
    curls("[a]: b ¦", "\"c\"", "[a]: b \"c\"¦");
    curls("see https://a.b/c¦", "'", "see https://a.b/c'¦");
    curls("a \\¦", "\"", "a \\\"¦");
    curls("[a¦](b)", "'s", "[a’s¦](b)");
    curls("[^1]\n\n[^1]: ¦a", "\"", "[^1]\n\n[^1]: “¦a");
    const Editor editor("markdown", "don¦");
    editor.view->typeText("'");
    editor.view->curlTypedQuotes();
    editor.view->undo();
    check(editor.marked() == "don'¦", "undoing once brings the straight one back");
    const Editor code("php", "<?php $a = ¦;");
    code.view->typeText("\"");
    code.view->curlTypedQuotes();
    check(code.marked() == "<?php $a = \"¦\";", "only in Markdown");
}

void testPasting() {
    const auto pastes = [](std::string_view before, const std::string& text, std::string_view after) {
        expect(
            "markdown", before, [&](const Editor& editor) { editor.view->typeInPreview(text, placeOf(editor)); },
            after);
    };
    pastes("| a¦ |\n|---|", "b\n\nc|d", "| ab c\\|d¦ |\n|---|");
    pastes("| a¦ |\n|---|", "b\\|c\\", "| ab\\|c\\¦ |\n|---|");
    pastes("|a¦|\n|---|", "b\\", "|ab\\\\¦|\n|---|");
    pastes("> ```\n> a¦\n> ```", "b\n  c\nd", "> ```\n> ab\n>   c\n> d¦\n> ```");
    pastes("```\na\n¦\n```", "```php\nb\n```", "````\na\n```php\nb\n```¦\n````");
    pastes("```¦\na\n```", "p\nhp", "```p hp¦\na\n```");
    pastes("```\r\na¦\r\n```", "b\nc", "```\r\nab\r\nc¦\r\n```");
}

std::vector<std::string> cellsOf(const MarkdownPreview& preview, bool isInTables) {
    std::vector<std::string> found;
    for (std::int32_t index = 0; index < preview.blockCount(); ++index) {
        const PreviewBlock& block = preview.blocks()[index];
        const bool isWanted = isInTables ? block.kind == PreviewBlockKind::Cell : block.kind == PreviewBlockKind::Code;
        if (!isWanted) {
            continue;
        }
        std::string text;
        for (std::int32_t inside = index; inside < block.end; ++inside) {
            const PreviewBlock& leaf = preview.blocks()[inside];
            for (std::int32_t run = leaf.firstRun; run < leaf.firstRun + leaf.runCount; ++run) {
                text.append(preview.text() + preview.runs()[run].textStart,
                            static_cast<std::size_t>(preview.runs()[run].textLength));
            }
        }
        found.push_back(isInTables ? std::to_string(block.row) + "," + std::to_string(block.column) + " " + text
                                   : text);
    }
    return found;
}

// Whatever is typed in a cell, only that cell changes. Whatever is done in a block of code, the text around it isn't
// code, and the code isn't text. Undo brings back every byte.
void testKeysAtRandom() {
    static constexpr std::array<std::string_view, 7> kTables = {"| a | b |\n|---|---|\n| c | d |\n| e | f |",
                                                                "|a|b\\|c|\n|-|:-:|\n|`d\\|e`||\n|\\\\|f|",
                                                                "a | b\n---|---\nc | d\ne",
                                                                "| one   | 日本 |\n| ----- | ---- |\n|       | é    |",
                                                                "|a|\n|---|\n|b\\\\|\n||",
                                                                "| **a** | [b](c) |\n| --- | --- |\n| <br> | ![d](e) |",
                                                                "| a |\n|---|"};
    static constexpr std::array<std::string_view, 6> kCode = {
        "```php\n$a = 1;\n\n  b();\n```", "```\n```", "~~~ js x\n```\na\n```\n~~~", "````\n```\n````", "```\n\n```",
        "  ```\n  a\n    b\n  ```"};
    static constexpr std::array<std::string_view, 24> kKeys = {"x",
                                                               " ",
                                                               "|",
                                                               "\\",
                                                               "`",
                                                               "~",
                                                               "*",
                                                               "é",
                                                               "-",
                                                               ">",
                                                               "#",
                                                               "(",
                                                               "⏎",
                                                               "⇧",
                                                               "⌫",
                                                               "⌫",
                                                               "⌫",
                                                               "⇥",
                                                               "⇤",
                                                               "a\nb",
                                                               "```\n",
                                                               "\\|",
                                                               "| a |\n|---|\n",
                                                               "\""};
    std::mt19937 random(44); // NOLINT(bugprone-random-generator-seed)
    int changedCount = 0;
    int count = 0;
    for (int round = 0; round < 3000; ++round) {
        const bool isTable = random() % 2 == 0;
        std::string block(isTable ? kTables.at(random() % kTables.size()) : kCode.at(random() % kCode.size()));
        const std::string_view prefix = std::array<std::string_view, 3>{"", "> ", "  "}.at(random() % 3);
        const std::string first = prefix == "  " ? "- " : std::string(prefix);
        for (std::size_t at = block.find('\n'); at != std::string::npos;
             at = block.find('\n', at + 1 + prefix.size())) {
            block.insert(at + 1, prefix);
        }
        std::string above = random() % 2 == 0 ? "Above\n\n" : "";
        std::string below = random() % 2 == 0 ? "\n\nBelow\n\n```\nlast\n```\n" : "";
        block.insert(0, first);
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
        const std::size_t start = above.size();
        for (int key = 0; key < 4; ++key) {
            const std::string now = editor.document->string();
            const std::size_t length = now.size() - std::min(now.size(), above.size() + below.size());
            const auto somewhere = [&] {
                return byteOffset(characterStart(now, std::min(start + (random() % (length + 1)), now.size())));
            };
            if (key == 0 || random() % 3 == 0) {
                const ByteOffset anchor = somewhere();
                editor.view->setSelection(anchor, random() % 4 == 0 ? somewhere() : anchor);
            }
            const PreviewPlace place = placeOf(editor);
            if (place != (isTable ? PreviewPlace::Cell : PreviewPlace::Code) || !isOnScreen(editor)) {
                break;
            }
            const std::vector<std::string> cells = cellsOf(*shownIn(editor), isTable);
            const std::string_view pressed = kKeys.at(random() % kKeys.size());
            const std::string before = editor.marked();
            const std::string what = std::string(pressed) + " in\n" + before + "\nmade\n";
            const bool isStep = pressed == "⇥" || pressed == "⇤" || pressed == "⏎";
            const bool isEdit = pressed.size() > 1 && pressed != "é" && !isStep && pressed != "⇧" && pressed != "⌫";
            if (isEdit || pressed == "é") {
                editor.view->typeInPreview(std::string(pressed), place);
            } else {
                press(editor, pressed);
            }
            const std::string after = editor.document->string();
            const std::vector<std::string> later = cellsOf(*shownIn(editor), isTable);
            ++count;
            changedCount += after == now ? 0 : 1;
            const std::string made = what + editor.marked();
            check(after.ends_with(now.substr(now.size() - std::min(below.size(), now.size()))),
                  "what's below stays: " + made);
            check(after.starts_with(above) || (pressed == "⌫" && !above.empty()), "what's above stays: " + made);
            if (isTable && after != now) {
                std::size_t same = 0;
                for (const std::string& cell : later) {
                    same += std::ranges::find(cells, cell) == cells.end() ? 0 : 1;
                }
                const bool isWithoutTable = later.empty();
                const bool isRow = isStep || pressed == "⌫";
                const bool isRowGone = later.size() < cells.size();
                check(isWithoutTable || isRowGone ||
                          (isRow ? same + 1 >= std::min(cells.size(), later.size())
                                 : later.size() == cells.size() && same + 1 >= cells.size()),
                      "only one cell changes: " + made);
            }
            if (!isTable) {
                const std::string shown = [&] {
                    std::string all;
                    for (const std::string& code : later) {
                        all += code;
                    }
                    return all;
                }();
                check(shown.find("Below") == std::string::npos && shown.find("Above") == std::string::npos,
                      "what's around it isn't code: " + made);
                check(below.empty() || (!later.empty() && later.back().find("last") != std::string::npos),
                      "the block below is still one: " + made);
            }
            // Several letters or Backspaces in a row are one step.
            const bool isJoined = pressed == "⌫" || (!isStep && !isEdit && pressed != "⇧");
            if (after != now && !isJoined) {
                editor.view->undo();
                check(editor.document->string() == now, "one step to undo: " + what);
                editor.view->redo();
                check(editor.document->string() == after, "and to do again: " + what);
            }
            if (later.size() != cells.size() && !isTable) {
                // It was made text, or isn't there any more.
                break;
            }
        }
        while (editor.document->canUndo()) {
            editor.view->undo();
        }
        check(editor.document->string() == text, "all undone: " + text);
    }
    check(changedCount > count / 3,
          "most keys do something: " + std::to_string(changedCount) + " of " + std::to_string(count));
}

// What the Format menu does in a cell leaves the table its rows and columns, and the other cells their text.
void testFormattingInTables() {
    static constexpr std::array<std::string_view, 5> kTables = {
        "| a | b\\|b |\n|---|---|\n| `c\\|c` | d d |", "|a|*b*|\n|-|:-:|\n|c||", "a | b\n---|---\n[c](d) | **e**\nf",
        "| one   | https://a.b |\n| ----- | ----------- |\n| \\\\    | ![d](e)     |", "> | a |\n> |---|\n> | \\| |"};
    static constexpr std::array<MarkdownFormat, 17> kFormats = {
        MarkdownFormat::Bold,         MarkdownFormat::Italic,       MarkdownFormat::Strikethrough,
        MarkdownFormat::Code,         MarkdownFormat::Link,         MarkdownFormat::Paragraph,
        MarkdownFormat::Heading1,     MarkdownFormat::Heading2,     MarkdownFormat::Heading3,
        MarkdownFormat::Heading4,     MarkdownFormat::Heading5,     MarkdownFormat::Heading6,
        MarkdownFormat::NumberedList, MarkdownFormat::BulletedList, MarkdownFormat::TaskList,
        MarkdownFormat::CheckTask,    MarkdownFormat::CodeBlock};
    const auto cellCount = [](const Editor& editor) { return cellsOf(*shownIn(editor), true).size(); };
    for (const std::string_view table : kTables) {
        for (std::size_t start = 0; start < table.size(); ++start) {
            for (const std::size_t length : {0, 1, 3, 12}) {
                const std::size_t end = std::min(start + length, table.size());
                for (const MarkdownFormat format : kFormats) {
                    const Editor editor("", table);
                    editor.view->setSelection(byteOffset(start), byteOffset(end));
                    const std::size_t before = cellCount(editor);
                    const std::string marked = editor.marked();
                    const bool isAllOfIt =
                        format == MarkdownFormat::CodeBlock && marked.find('\n') < marked.find("»") && length > 0;
                    editor.view->formatMarkdown(format);
                    if (!isAllOfIt) {
                        check(cellCount(editor) == before, "command " + std::to_string(static_cast<int>(format)) +
                                                               " in\n" + marked + "\nmade\n" + editor.marked());
                    }
                }
            }
        }
    }
}

} // namespace

void testMarkdownKeys() {
    testFormattingInTables();
    testTypingInCells();
    testRemovingInCells();
    testGoingThroughCells();
    testTypingInCode();
    testReturnInCode();
    testBackspaceInCode();
    testTabInCode();
    testLeavingAnImage();
    testCurlingQuotes();
    testPasting();
    testKeysAtRandom();
}

} // namespace transom::checks
