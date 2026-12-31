#include "../src/Markdown/BlockReader.h"
#include "../src/Markdown/Letters.h"
#include "../src/Markdown/Tree.h"
#include "Checks.h"
#include "Editor.h"
#include "TransomCore/MarkdownPreview.h"

#include <algorithm>
#include <array>
#include <random>
#include <source_location>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace transom::checks {

namespace {

using Format = MarkdownFormat;

// Does a command, and checks that it's one step to undo. A command that can't be done leaves everything as it was.
void formats(Format format, std::string_view before, std::string_view after,
             const std::source_location& where = std::source_location::current()) {
    const auto act = [&](const Editor& editor) {
        const std::string original = editor.marked();
        const bool isDone = editor.view->formatMarkdown(format);
        check(isDone || editor.marked() == original, "nothing changes when it can't be done", where);
        if (editor.document->canUndo()) {
            editor.view->undo();
            check(editor.marked() == original && !editor.document->canUndo(), "one step to undo", where);
            editor.view->redo();
        }
    };
    expect("markdown", before, act, after, where);
}

void refuses(Format format, std::string_view text,
             const std::source_location& where = std::source_location::current()) {
    const Editor editor("markdown", text);
    check(!editor.view->formatMarkdown(format), "can't be done in " + std::string(text), where);
    check(editor.marked() == text && !editor.document->canUndo(), "left alone: " + std::string(text), where);
}

// There and back.
void toggles(Format format, std::string_view plain, std::string_view marked,
             const std::source_location& where = std::source_location::current()) {
    formats(format, plain, marked, where);
    formats(format, marked, plain, where);
}

void testMarking() {
    toggles(Format::Bold, "a «b» c", "a **«b»** c");
    toggles(Format::Bold, "a ‹b› c", "a **‹b›** c");
    toggles(Format::Italic, "a «b c» d", "a *«b c»* d");
    toggles(Format::Strikethrough, "a «b» c", "a ~~«b»~~ c");
    toggles(Format::Code, "a «b» c", "a `«b»` c");
    toggles(Format::Bold, "one w¦ord", "one **w¦ord**");
    toggles(Format::Bold, "日本«語»です", "日本**«語»**です");
    toggles(Format::Bold, "# «One»", "# **«One»**");
    toggles(Format::Bold, "| a | «b» |\n|---|---|", "| a | **«b»** |\n|---|---|");
    toggles(Format::Code, "| «a\\|b» |\n|---|", "| `«a\\|b»` |\n|---|");
    refuses(Format::Bold, "| a\\¦|b |\n|---|");
    toggles(Format::Bold, "- «one\n- two»", "- **«one**\n- **two»**");
    toggles(Format::Bold, "«a» and «b»", "**«a»** and **«b»**");
    toggles(Format::Bold, "[^1]\n\n[^1]: a «b»", "[^1]\n\n[^1]: a **«b»**");
    toggles(Format::Bold, "> «one\n> two»", "> **«one\n> two»**");
    // Its spaces stay outside.
    formats(Format::Bold, "a« b »c", "a« **b** »c");
    // The marks are the file's own, and those that aren't about it don't change.
    formats(Format::Bold, "__one «two» three__ __x__ *y*", "__one__ «two» __three__ __x__ *y*");
    formats(Format::Bold, "**one** «two» __x__", "**one «two» x**");
    formats(Format::Bold, "**a** b «c» **d**", "**a** b **«c» d**");
    formats(Format::Bold, "**one t¦wo three**", "one t¦wo three");
    formats(Format::Bold, "«**one**»", "«one»");
    formats(Format::Bold, "«a **b** c»", "**«a b c»**");
}

void testMarkingAroundOtherMarks() {
    toggles(Format::Italic, "**«a»**", "***«a»***");
    toggles(Format::Italic, "**a «b» c**", "**a *«b»* c**");
    toggles(Format::Bold, "*a «b»*", "*a **«b»***");
    toggles(Format::Bold, "a [«b c»](d)", "a **[«b c»](d)**");
    toggles(Format::Bold, "a [b «c»](d)", "a [b **«c»**](d)");
    toggles(Format::Bold, "a `«b»`", "a **`«b»`**");
    formats(Format::Bold, "«a *b» c* d", "**«a** ***b»** c* d");
    formats(Format::Italic, "a **b «c** d»", "a **b *«c*** *d»*");
    formats(Format::Bold, "x **a *b «c* d»**", "x **a** ***b** «c* d»");
    // Bold can't start between a letter and a quotation mark.
    formats(Format::Bold, "foo«\"bar\"»baz", "foo«\"**bar**\"»baz");
    // What's inside shows as it did.
    formats(Format::Code, "«a **b** c»", "`«a` **`b`** `c»`");
    formats(Format::Code, "«a \\* &amp; b»", "`«a * & b»`");
    formats(Format::Code, "«a`b»", "``«a`b»``");
    formats(Format::Code, "see «https://a.b/c»", "see `«https://a.b/c»`");
    formats(Format::Code, "``«a`b»``", "«a`b»");
    formats(Format::Code, "`«a*b*»`", "«a\\*b\\*»");
    formats(Format::Code, "`«- a»`", "\\«- a»");
    formats(Format::Code, "`a «b» c`", "`a` «b» `c`");
    refuses(Format::Bold, "```\n«a»\n```");
    refuses(Format::Bold, "    «a»");
    refuses(Format::Bold, "<div>«a»</div>");
    refuses(Format::Bold, "---\na: «b»\n---\n");
    refuses(Format::Bold, "a« »b");
}

void testMarkingAtACursor() {
    toggles(Format::Bold, "a ¦", "a **¦**");
    toggles(Format::Bold, "¦", "**¦**");
    toggles(Format::Italic, "- ¦", "- *¦*");
    toggles(Format::Italic, "a **¦** b", "a ***¦*** b");
    toggles(Format::Code, "¦ a", "`¦` a");
    toggles(Format::Strikethrough, "a¦ b", "a~~¦~~ b");
    formats(Format::Bold, "¦ a ¦", "**¦** a **¦**");
    // On, typed, and off again.
    toggles(Format::Bold, "a **b¦** c", "a **b**¦ c");
    formats(Format::Bold, "a **b ¦**", "a **b** ¦");
    formats(Format::Code, "a `b ¦`", "a `b `¦");
    formats(Format::Bold, "a **¦b c** d", "a ¦b c d");
    refuses(Format::Bold, "a `b ¦ c`");
    refuses(Format::Bold, "see https:/¦/a.b");
    refuses(Format::Bold, "¦- a");
    refuses(Format::Bold, "| a |\n|---|¦");
}

void testLinks() {
    formats(Format::Link, "a «b» c", "a [b](¦) c");
    formats(Format::Link, "one w¦ord", "one [word](¦)");
    formats(Format::Link, "a ¦", "a [¦]()");
    formats(Format::Link, "¦", "[¦]()");
    formats(Format::Link, "see «https://a.b»", "see [¦](https://a.b)");
    formats(Format::Link, "see www.a¦.b", "see [¦](http://www.a.b)");
    formats(Format::Link, "see <https://a¦.b>", "see [¦](https://a.b)");
    formats(Format::Link, "«a@b.c»", "[¦](mailto:a@b.c)");
    formats(Format::Link, "[o¦ne](two.md)", "[one](«two.md»)");
    formats(Format::Link, "[one](¦)", "[one](¦)");
    formats(Format::Link, "![o¦ne](<two three.png> \"title\")", "![one](<«two three.png»> \"title\")");
    formats(Format::Link, "a **b «c** d»", "a [**b c** d](¦)");
    formats(Format::Link, "**a «b» c**", "**a [b](¦) c**");
    formats(Format::Link, "«a] b»", "[a\\] b](¦)");
    formats(Format::Link, "«a» «b»", "[a](¦) [b](¦)");
    refuses(Format::Link, "«a\n\nb»");
    refuses(Format::Link, "```\n¦\n```");
}

void testHeadings() {
    formats(Format::Heading1, "one¦", "# one¦");
    formats(Format::Heading3, "# o¦ne", "### o¦ne");
    formats(Format::Heading3, "### o¦ne", "### o¦ne");
    formats(Format::Paragraph, "## o¦ne ##", "o¦ne");
    formats(Format::Paragraph, "o¦ne", "o¦ne");
    formats(Format::Heading2, "¦", "## ¦");
    formats(Format::Paragraph, "## ¦", "¦");
    formats(Format::Heading1, "a\\\nb  \nc¦", "# a b c¦");
    formats(Format::Heading1, "> a\n> b¦\n\nc", "> # a b¦\n\nc");
    formats(Format::Heading1, "«a\n\n## b\n\n- c»", "# «a\n\n# b\n\n- # c»");
    formats(Format::Heading1, "C #¦", "# C \\#¦");
    formats(Format::Heading2, "o¦ne\n===\n\ntwo", "o¦ne\n---\n\ntwo");
    formats(Format::Heading3, "o¦ne\ntwo\n===\n\nthree", "### o¦ne two\n\nthree");
    formats(Format::Paragraph, "o¦ne\n===\ntwo", "o¦ne\n\ntwo");
    formats(Format::Paragraph, "zero\n# o¦ne\ntwo", "zero\n\no¦ne\n\ntwo");
    formats(Format::Paragraph, "> # o¦ne\n> two", "> o¦ne\n>\n> two");
    formats(Format::Paragraph, "# - o¦ne", "\\- o¦ne");
    formats(Format::Paragraph, "# 1. o¦ne", "1\\. o¦ne");
    formats(Format::Paragraph, "# o¦ne\n- two", "o¦ne\n- two");
    formats(Format::Heading1, "o¦ne\r\ntwo\r\n", "# o¦ne two\r\n");
    formats(Format::Heading1, "one\n¦\ntwo", "one\n\n# ¦\n\ntwo");
    // Then a list, a quote, or code, one at a time.
    formats(Format::Paragraph, "> - # a¦", "> - a¦");
    formats(Format::Paragraph, "> - a¦", "> a¦");
    formats(Format::Paragraph, "> a¦", "a¦");
    formats(Format::Paragraph, "```\na¦\n```", "a¦");
    refuses(Format::Heading1, "- [ ] a¦");
    refuses(Format::Heading1, "```\na¦\n```");
    refuses(Format::Heading1, "| a¦ |\n|---|");
}

void testLists() {
    toggles(Format::BulletedList, "one¦", "- one¦");
    toggles(Format::NumberedList, "one¦", "1. one¦");
    toggles(Format::TaskList, "one¦", "- [ ] one¦");
    toggles(Format::BulletedList, "¦", "- ¦");
    toggles(Format::TaskList, "¦", "- [ ] ¦");
    toggles(Format::BulletedList, "> one¦", "> - one¦");
    toggles(Format::BulletedList, "«one\n\ntwo»", "- «one\n\n- two»");
    toggles(Format::NumberedList, "«one\n\ntwo»", "1. «one\n\n2. two»");
    formats(Format::BulletedList, "«one\ntwo\nthree»\nfour", "- «one\n- two\n- three»\n\nfour");
    formats(Format::NumberedList, "zero\n«one\\\ntwo\n»three", "zero\n1. «one\n2. two\n»\nthree");
    formats(Format::BulletedList, "one¦\ntwo", "- one¦\n  two");
    formats(Format::TaskList, "[x] one¦", "- [x] one¦");
    // One kind to another.
    formats(Format::NumberedList, "- a\n- b¦\n  c\n- d", "- a\n1. b¦\n   c\n- d");
    formats(Format::NumberedList, "«- a\n  - b\n    c\n- d»", "«1. a\n   1. b\n      c\n2. d»");
    formats(Format::BulletedList, "«1. a\n   ```\n   b\n   ```\n2. c»", "«- a\n  ```\n  b\n  ```\n- c»");
    formats(Format::TaskList, "- a¦\n- b", "- [ ] a¦\n- b");
    formats(Format::BulletedList, "- [x] a¦\n- b", "- a¦\n- b");
    formats(Format::NumberedList, "- [x] a¦", "1. a¦");
    formats(Format::TaskList, "3. a¦", "3. [ ] a¦");
    formats(Format::BulletedList, "«- a\n\nb»", "«- a\n\n- b»");
    // It goes on with the list above, and has the file's own bullet.
    formats(Format::NumberedList, "3) a\n\nb¦", "3) a\n\n4) b¦");
    formats(Format::BulletedList, "* a\n\ntext\n\nb¦", "* a\n\ntext\n\n* b¦");
    formats(Format::BulletedList, "- a\n¦", "- a\n- ¦");
    formats(Format::BulletedList, "a\n¦\nb", "a\n\n- ¦\n\nb");
    // Off, with what's inside it, and nothing joined to it.
    formats(Format::BulletedList, "- a\n- b¦\n\n  c\n- d", "- a\n\nb¦\n\nc\n- d");
    formats(Format::NumberedList, "1. a\n2. b¦\n3. c", "1. a\n\nb¦\n\n3. c");
    formats(Format::BulletedList, "- a\n  - b¦", "- a\n\n  b¦");
    formats(Format::BulletedList, "- a¦\n  - b", "a¦\n- b");
    // A quote in an item, whose own marks go along.
    formats(Format::NumberedList, "- a¦\n  > b\n  > c", "1. a¦\n   > b\n   > c");
    formats(Format::BulletedList, "- > a¦", "- > - a¦");
    refuses(Format::BulletedList, "```\na¦\n```");
    refuses(Format::BulletedList, "| a¦ |\n|---|");
    // A task's text can't be a heading.
    formats(Format::TaskList, "# a¦", "- [ ] a¦");
    formats(Format::TaskList, "- ## a¦ ##\n- b", "- [ ] a¦\n- b");
    formats(Format::TaskList, "a¦\n===\n", "- [ ] a¦\n");
    formats(Format::BulletedList, "a¦\n===\n", "- a¦\n  ===\n");
}

void testCheckingTasks() {
    toggles(Format::CheckTask, "- [ ] a¦", "- [x] a¦");
    formats(Format::CheckTask, "- [X] a¦", "- [ ] a¦");
    formats(Format::CheckTask, "«- [ ] a\n- [x] b\n- c»", "«- [x] a\n- [x] b\n- c»");
    formats(Format::CheckTask, "«- [x] a\n- [x] b»", "«- [ ] a\n- [ ] b»");
    formats(Format::CheckTask, "- [ ] a\n\n  b¦", "- [x] a\n\n  b¦");
    refuses(Format::CheckTask, "- a¦");
    refuses(Format::CheckTask, "a¦");
}

void testQuotes() {
    toggles(Format::Quote, "one¦", "> one¦");
    toggles(Format::Quote, "¦", "> ¦");
    toggles(Format::Quote, "«one\n\n- two\n  three»", "> «one\n>\n> - two\n>   three»");
    toggles(Format::Quote, "- a¦\n  b\n- c", "- > a¦\n  > b\n- c");
    toggles(Format::Quote, "«- a\n- b»\n- c", "> «- a\n> - b»\n- c");
    toggles(Format::Quote, "```\na¦\n```", "> ```\n> a¦\n> ```");
    formats(Format::Quote, "> a\n>\n> b¦\n>\n> c", "> a\n>\nb¦\n>\n> c");
    formats(Format::Quote, "> > a¦", "> a¦");
    formats(Format::Quote, "> a¦\nb", "a¦\nb");
    formats(Format::Quote, "text\n> a¦", "text\n\na¦");
    formats(Format::Quote, "one¦\r\ntwo\r\n", "> one¦\r\n> two\r\n");
    formats(Format::Quote, "a\n¦", "a\n\n> ¦");
    refuses(Format::Quote, "---\na: ¦b\n---\n");
}

void testCodeBlocks() {
    toggles(Format::CodeBlock, "one¦", "```\none¦\n```");
    toggles(Format::CodeBlock, "¦", "```\n¦\n```");
    toggles(Format::CodeBlock, "«one\n\n- two»", "```\n«one\n\n- two»\n```");
    toggles(Format::CodeBlock, "- a¦\n  b\n- c", "- ```\n  a¦\n  b\n  ```\n- c");
    toggles(Format::CodeBlock, "> a¦\n> b", "> ```\n> a¦\n> b\n> ```");
    formats(Format::CodeBlock, "«a\n\n```\nb\n```»", "````\n«a\n\n```\nb\n```»\n````");
    formats(Format::CodeBlock, "> a\nb¦", "> ```\n> a\n> b¦\n> ```");
    formats(Format::CodeBlock, "text\n```php\na¦\n```\nmore", "text\n\na¦\n\nmore");
    formats(Format::CodeBlock, "    a¦\n\n      b", "a¦\n\n  b");
    refuses(Format::CodeBlock, "| a¦ |\n|---|");
    toggles(Format::CodeBlock, "«| a |\n|---|»", "```\n«| a |\n|---|»\n```");
    formats(Format::CodeBlock, "one¦\r\ntwo\r\n", "```\r\none¦\r\ntwo\r\n```\r\n");
}

// All that a file says, without spaces. As it's written in each block, or as it's shown.
std::string wordsOf(const std::string& text, bool isShown) {
    std::string found;
    const auto read = [&](const markdown::Tree& tree, markdown::NodeId from) {
        tree.walk(from, [&](markdown::NodeId id, bool isEntering) {
            const markdown::Node& node = tree[id];
            if (isEntering) {
                found += isShown && node.kind == markdown::NodeKind::Text ? node.literal : node.content.text();
            }
        });
    };
    const markdown::Tree tree = isShown ? markdown::readMarkdown(text) : markdown::BlockReader(text, {}).read();
    read(tree, markdown::Tree::kRoot);
    for (const auto& [label, footnote] : tree.footnotes) {
        read(tree, footnote);
    }
    std::erase_if(found, [](char character) { return markdown::isSpace(character) || character == '\\'; });
    // An address keeps `&amp;` as it's written, and a break in the line can be all that ended it.
    for (std::size_t entity = found.find("&amp;"); entity != std::string::npos; entity = found.find("&amp;")) {
        found.erase(entity + 1, 4);
    }
    // Text such as `[ ] one` is a task once it's in a list.
    for (std::size_t box = found.find("[]"); box != std::string::npos; box = found.find("[]")) {
        found.erase(box, 2);
    }
    return found;
}

// What's bold or a list or a quote changes, and never what the text says. Undo brings back every byte.
void testFormattingAtRandom() {
    static constexpr std::array<const char*, 40> kPieces = {
        "one ",  "two",  " three ",     "日本",    "é",      "\"",     ".",
        "**",    "*",    "_",           "~~",      "`",      "``",     "[a](",
        "b)",    "[",    "]",           "\\",      "&amp;",  "<br>",   "\n",
        "\n",    "\n",   "\n\n",        "\n\n",    "\n- ",   "\n  - ", "\n1. ",
        "\n2. ", "\n> ", "\n# ",        "\n```\n", "\n    ", "[ ] ",   "\n| a | b |\n|---|---|\n",
        "\r\n",  "\t",   "https://a.b", "\n---\n", "\n  "};
    static constexpr std::array<Format, 18> kFormats = {
        Format::Bold,      Format::Italic,   Format::Strikethrough, Format::Code,         Format::Link,
        Format::Paragraph, Format::Heading1, Format::Heading2,      Format::Heading3,     Format::Heading4,
        Format::Heading5,  Format::Heading6, Format::NumberedList,  Format::BulletedList, Format::TaskList,
        Format::CheckTask, Format::Quote,    Format::CodeBlock};
    std::mt19937 random(43); // NOLINT(bugprone-random-generator-seed)
    int doneCount = 0;
    int count = 0;
    for (int step = 0; step < 6000; ++step) {
        std::string text;
        for (unsigned piece = 0; piece < 4 + (random() % 24); ++piece) {
            text += kPieces.at(random() % kPieces.size());
        }
        const Editor editor("", text);
        editor.document->highlight(Language::withId("markdown"));
        const auto place = [&] { return byteOffset(characterStart(text, random() % (text.size() + 1))); };
        const ByteOffset anchor = place();
        editor.view->setSelection(anchor, random() % 3 == 0 ? anchor : place());
        if (random() % 5 == 0) {
            editor.view->addCursor(place());
        }
        const Format format = kFormats.at(random() % kFormats.size());
        const bool isEmptyLine = MarkdownPreview::isEmptyPlace(editor.document->currentText(), anchor);
        const std::string before = editor.marked();
        const std::string what = "command " + std::to_string(static_cast<int>(format)) + " in\n" + before + "\nmade\n";
        const bool isDone = editor.view->formatMarkdown(format);
        const std::string after = editor.document->string();
        ++count;
        doneCount += isDone ? 1 : 0;
        check(isDone || (after == text && editor.marked() == before), "nothing changes unless it's done: " + what);
        // Marks for what's typed next are text until then.
        bool isAtCursorOnly = true;
        for (std::int32_t index = 0; index < editor.view->selectionCount(); ++index) {
            isAtCursorOnly =
                isAtCursorOnly && editor.view->selection(index).anchor == editor.view->selection(index).head;
        }
        const std::int32_t cursors = editor.view->selectionCount();
        const bool isMadeOfMarks = isAtCursorOnly && format <= Format::Code;
        const bool isAboutMore = format == Format::Link || format == Format::CodeBlock || format == Format::Paragraph ||
                                 format == Format::CheckTask;
        if (!isMadeOfMarks && !isAboutMore) {
            // Something is there to be read once the first letter is typed.
            const auto words = [&](const std::string& from) { return wordsOf(from, format <= Format::Code); };
            const auto typed = [&](std::string into, ByteOffset place) {
                return into.insert(static_cast<std::size_t>(place.value), "x");
            };
            const bool isTyping = isEmptyLine && isAtCursorOnly && cursors == 1;
            const std::string now = isTyping ? typed(after, editor.view->primarySelection().head) : after;
            std::string withoutTyped = words(now);
            withoutTyped.erase(std::min(withoutTyped.find('x'), withoutTyped.size()), isTyping ? 1 : 0);
            check(withoutTyped == words(text) || (isTyping && words(now) == words(typed(text, anchor))),
                  "the text says the same: " + what + editor.marked());
        }
        for (std::int32_t index = 0; index < editor.view->selectionCount(); ++index) {
            const SelectionSpan span = editor.view->selection(index);
            for (const ByteOffset offset : {span.anchor, span.head}) {
                const auto byte = static_cast<std::size_t>(offset.value);
                check(byte <= after.size() && characterStart(after, byte) == byte, "cursors stay in the text: " + what);
            }
        }
        const bool isChanged = editor.document->canUndo();
        if (isChanged) {
            editor.view->undo();
        }
        check((isChanged ? editor.marked() == before : after == text) && !editor.document->canUndo(),
              "undone in one step: " + what);
    }
    check(doneCount > count / 2, "most can be done: " + std::to_string(doneCount) + " of " + std::to_string(count));
}

} // namespace

void testMarkdownFormats() {
    testMarking();
    testMarkingAroundOtherMarks();
    testMarkingAtACursor();
    testLinks();
    testHeadings();
    testLists();
    testCheckingTasks();
    testQuotes();
    testCodeBlocks();
    testFormattingAtRandom();
}

} // namespace transom::checks
