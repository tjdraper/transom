#include "Checks.h"
#include "Editor.h"
#include "MarkdownPress.h"
#include "TransomCore/MarkdownPreview.h"

#include <array>
#include <cstdint>
#include <random>
#include <string>
#include <string_view>
#include <vector>

// Keys at several cursors in the preview, each of which does what it does where that cursor is.

namespace transom::checks {

namespace {

PreviewPlaces placesOf(const Editor& editor) {
    PreviewPlaces places;
    for (std::int32_t index = 0; index < editor.view->selectionCount(); ++index) {
        places.push_back(placeOf(editor, index));
    }
    return places;
}

// As an app does it.
void pressAtEach(const Editor& editor, std::string_view keys) {
    while (!keys.empty()) {
        const PreviewPlaces places = placesOf(editor);
        const auto atEach = [&](const auto& act) {
            editor.view->startEachCursor();
            for (std::size_t index = places.size(); index-- > 0;) {
                editor.view->goToCursor(static_cast<std::int32_t>(index));
                act(places[index]);
            }
            editor.view->finishEachCursor();
        };
        const auto takes = [&](std::string_view key) {
            if (!keys.starts_with(key)) {
                return false;
            }
            keys.remove_prefix(key.size());
            return true;
        };
        if (takes("⏎")) {
            atEach([&](PreviewPlace place) { editor.view->insertParagraph(place); });
        } else if (takes("⇧")) {
            atEach([&](PreviewPlace place) { editor.view->insertLineBreak(place); });
        } else if (takes("⌫")) {
            atEach([&](PreviewPlace place) { editor.view->removeInPreview(place); });
        } else if (takes("⇥")) {
            atEach([&](PreviewPlace place) {
                if (place == PreviewPlace::Cell) {
                    editor.view->goToCell(false);
                } else if (place == PreviewPlace::Text) {
                    editor.view->indentItems();
                } else {
                    editor.view->indentCode(false, place);
                }
            });
        } else {
            editor.view->typeAtEachCursor(std::string(keys.substr(0, 1)), places);
            keys.remove_prefix(1);
        }
        editor.parse();
    }
}

void testKeysAtEachCursor() {
    checkKeys(
        {
            {"a¦\n\nb¦", "cd", "acd¦\n\nbcd¦"},
            {"a¦\n\nb¦", "⌫c", "c¦\n\nc¦"},
            {"¦a\n\nb¦", "c", "c¦a\n\nbc¦"},
            {"a¦\n\nb¦", "⏎c", "a\n\nc¦\n\nb\n\nc¦"},
            {"- a¦\n- b¦", "⏎c", "- a\n- c¦\n- b\n- c¦"},
            {"1. a¦\n\nb¦", "⇧c", "1. a\\\nc¦\n\nb\\\nc¦"},
            {"«a» b «c»", "x", "x¦ b x¦"},
            {"«a» b «c»", "\"", "\"«a»\" b \"«c»\""},
            {"«a» b «c»", "⌫", "¦ b ¦"},
            // Each in its own way.
            {"a¦ \n\n| b¦ | c |\n|---|---|\n\n```\nd¦\n```", "|", "a|¦ \n\n| b\\|¦ | c |\n|---|---|\n\n```\nd|¦\n```"},
            {"| a¦ | b¦ |\n|---|---|\n| c¦ | d |", "|", "| a\\|¦ | b\\|¦ |\n|---|---|\n| c\\|¦ | d |"},
            {"| a¦ | b¦ |\n|---|---|\n| c¦ | d |", "e", "| ae¦ | be¦ |\n|---|---|\n| ce¦ | d |"},
            {"| a¦ | b¦ |\n|---|---|", "⌫⌫", "| ¦ | ¦ |\n|---|---|"},
            {"a¦\n\n<b>\nc¦\n</b>", "⏎d", "a\n\nd¦\n\n<b>\nc\nd¦\n</b>"},
            {"```\na¦\nb¦\n```", "⏎", "```\na\n¦\nb\n¦\n```"},
            // Each starts a block of code of its own.
            {"¦\n\na\n\n¦", "```", "```¦\n```\n\na\n\n```¦\n```"},
            {"- ¦\n- ¦", "[ a", "- [ ] a¦\n- [ ] a¦"},
            // Two that come together are one.
            {"ab¦c¦", "⌫⌫⌫", "¦"},
            {"a¦\n\n| b | c¦ |\n|---|---|", "⇥", "a¦\n\n| b | c |\n|---|---|\n| ¦ |  |"},
        },
        pressAtEach);
}

void testPastingAtEachCursor() {
    const auto pastes = [](std::string_view before, const std::string& text, std::string_view after) {
        expect(
            "markdown", before, [&](const Editor& editor) { editor.view->typeAtEachCursor(text, placesOf(editor)); },
            after);
    };
    pastes("a¦\n\nb¦", "c d", "ac d¦\n\nbc d¦");
    pastes("a¦\n\nb¦", "c\nd", "ac¦\n\nbd¦");
    pastes("| a¦ | b¦ |\n|---|---|", "c|\nd\ne", "| ac\\| d e¦ | bc\\| d e¦ |\n|---|---|");
    pastes("| a¦ | b¦ |\n|---|---|", "c|\nd", "| ac\\|¦ | bd¦ |\n|---|---|");
}

// Like other typing, several letters in a row are one step, whichever way they were typed.
void testUndoingAtEachCursor() {
    const Editor editor("markdown", "a¦\n\n| b¦ |\n|---|");
    pressAtEach(editor, "cd");
    editor.view->undo();
    check(editor.marked() == "a¦\n\n| b¦ |\n|---|", "one step for letters: " + editor.marked());
    pressAtEach(editor, "⏎");
    pressAtEach(editor, "|");
    editor.view->undo();
    check(editor.marked() == "a\n\n¦\n\n| b |\n|---|\n\n¦", "one step for each key: " + editor.marked());
}

// The Format menu at several cursors, some of them in tables and in code.
void testFormattingAtEachCursor() {
    const auto formats = [](MarkdownFormat format, std::string_view before, std::string_view after) {
        expect("markdown", before, [&](const Editor& editor) { editor.view->formatMarkdown(format); }, after);
    };
    formats(MarkdownFormat::Bold, "«a»\n\n| «b» | c |\n|---|---|", "**«a»**\n\n| **«b»** | c |\n|---|---|");
    formats(MarkdownFormat::Code, "| «a» | «b» |\n|---|---|", "| `«a»` | `«b»` |\n|---|---|");
    formats(MarkdownFormat::Heading2, "¦a\n\nb¦", "## ¦a\n\n## b¦");
}

// A table's rows and columns, and how many blocks of code there are.
struct Shapes {
    std::vector<std::string> tables;
    int codeCount = 0;
};

Shapes shapesOf(const Editor& editor) {
    Shapes shapes;
    const Preview preview = shownIn(editor);
    for (std::int32_t index = 0; index < preview->blockCount(); ++index) {
        const PreviewBlock& block = preview->blocks()[index];
        if (block.kind == PreviewBlockKind::Table) {
            shapes.tables.push_back(std::to_string(block.rows) + "x" + std::to_string(block.columns));
        }
        shapes.codeCount += block.kind == PreviewBlockKind::Code ? 1 : 0;
        index = block.kind == PreviewBlockKind::Written ? block.end - 1 : index;
    }
    return shapes;
}

// Whatever is typed at several cursors, each table keeps its rows and columns, and each block of code stays one. One
// step undoes it, with every cursor back where it was.
void testKeysAtRandomCursors() {
    static constexpr std::array<std::string_view, 10> kBlocks = {"Some *text* in\na paragraph.",
                                                                 "# Heading",
                                                                 "- one\n- two\n  - three",
                                                                 "- [ ] task",
                                                                 "> quoted\n> text",
                                                                 "| a | b |\n|---|---|\n| c | d |",
                                                                 "|a|\n|-|\n|`b`|\n||",
                                                                 "```\ncode\n\nmore\n```",
                                                                 "<div>\n<b>html</b>\n</div>",
                                                                 "1. 日本 é"};
    static constexpr std::array<std::string_view, 16> kKeys = {"x", "1", " ", "|", "\\", "`", "*", "-",
                                                               "#", ">", "⏎", "⇧", "⌫",  "⌫", "⇥", "a\nb|"};
    std::mt19937 random(28); // NOLINT(bugprone-random-generator-seed)
    int changedCount = 0;
    int count = 0;
    for (int round = 0; round < 2000; ++round) {
        std::string text;
        for (int block = 0; block < 4; ++block) {
            text += block == 0 ? "" : "\n\n";
            text += kBlocks.at(random() % kBlocks.size());
        }
        text += random() % 2 == 0 ? "\n" : "";
        text = random() % 4 == 0 ? withWindowsLines(text) : text;
        const Editor editor("", text);
        editor.document->highlight(Language::withId("markdown"));
        for (int key = 0; key < 3; ++key) {
            const std::string now = editor.document->string();
            if (key == 0) {
                SelectionSpans spans;
                const unsigned cursors = 2 + (random() % 3);
                for (unsigned cursor = 0; cursor < cursors; ++cursor) {
                    const ByteOffset place = byteOffset(characterStart(now, random() % (now.size() + 1)));
                    spans.push_back({.anchor = place, .head = place});
                }
                editor.view->selectSpans(spans);
            }
            bool isShown = true;
            for (std::int32_t index = 0; index < editor.view->selectionCount(); ++index) {
                isShown = isShown && isOnScreen(editor, index, key == 0);
            }
            if (!isShown) {
                break;
            }
            const std::string before = editor.marked();
            const Shapes was = shapesOf(editor);
            const std::string_view pressed = kKeys.at(random() % kKeys.size());
            if (pressed.size() == 4) {
                editor.view->typeAtEachCursor(std::string(pressed), placesOf(editor));
            } else {
                pressAtEach(editor, pressed);
            }
            const std::string after = editor.document->string();
            const std::string what = std::string(pressed) + " in\n" + before + "\nmade\n" + editor.marked();
            const Shapes now2 = shapesOf(editor);
            ++count;
            changedCount += after == now ? 0 : 1;
            // A tag that's broken can take in what's below it, as it does in the file.
            const bool hasHtml = now.find("<b>") != std::string::npos;
            // Tab adds rows, Backspace takes empty ones away, and a fence can come or go.
            if (!hasHtml && pressed != "⇥" && pressed != "⌫") {
                check(now2.tables == was.tables, "tables stay as large: " + what);
            }
            if (!hasHtml && pressed != "`" && pressed != "⌫") {
                check(now2.codeCount == was.codeCount, "code stays code: " + what);
            }
            if (after != now) {
                const std::string made = editor.marked();
                editor.view->undo();
                // What's typed right after something else is one step with it.
                const bool isJoined = key > 0;
                check(isJoined || editor.marked() == before, "one step to undo: " + what + "\nand\n" + editor.marked());
                editor.view->redo();
                check(editor.marked() == made, "and to do again: " + what);
            }
        }
        while (editor.document->canUndo()) {
            editor.view->undo();
        }
        check(editor.document->string() == text, "all undone: " + text);
    }
    check(changedCount > count / 2,
          "most keys do something: " + std::to_string(changedCount) + " of " + std::to_string(count));
}

} // namespace

void testMarkdownCursors() {
    testKeysAtEachCursor();
    testPastingAtEachCursor();
    testUndoingAtEachCursor();
    testFormattingAtEachCursor();
    testKeysAtRandomCursors();
}

} // namespace transom::checks
