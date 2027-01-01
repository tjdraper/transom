#include "../../src/Markdown/Elements.h"
#include "../../src/Markdown/PreviewBuilder.h"
#include "../Checks.h"
#include "HtmlWriter.h"
#include "TransomCore/MarkdownPreview.h"

#include <array>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <memory>
#include <random>
#include <string>
#include <string_view>
#include <vector>

namespace transom::checks {

namespace {

struct Example {
    std::string name;
    std::string markdown;
    std::string html;
};

std::string withTabs(std::string text) {
    constexpr std::string_view kArrow = "→";
    for (std::size_t offset = text.find(kArrow); offset != std::string::npos; offset = text.find(kArrow, offset)) {
        text.replace(offset, kArrow.size(), "\t");
    }
    return text;
}

std::string contents(const std::string& name) {
    std::ifstream file(std::filesystem::path(__FILE__).parent_path() / name, std::ios::binary);
    return {std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>()};
}

// Written as in CommonMark's own specification, with an arrow for each tab.
std::vector<Example> examples(const std::string& name) {
    const std::string text = contents(name);
    const std::string fence(32, '`');
    const std::string start = fence + " example ";
    std::vector<Example> found;
    for (std::size_t offset = text.find(start); offset != std::string::npos; offset = text.find(start, offset)) {
        const std::size_t name = offset + start.size();
        const std::size_t markdown = text.find('\n', name) + 1;
        const std::size_t separator = text.find("\n.\n", markdown - 1);
        const std::size_t html = separator + 3;
        const std::size_t end = text.find("\n" + fence + "\n", html - 1);
        found.push_back({.name = text.substr(name, markdown - name - 1),
                         .markdown = withTabs(text.substr(markdown, separator + 1 - markdown)),
                         .html = withTabs(text.substr(html, end + 1 - html))});
        offset = end;
    }
    return found;
}

void compare(const Example& example, bool isGitHub) {
    // GitHub's own word for one that only mustn't crash.
    if (example.html == "<IGNORE>\n") {
        markdown::readMarkdown(example.markdown);
        return;
    }
    const auto extensions = isGitHub ? markdown::Extensions{} : markdown::Extensions::none();
    const std::string html = htmlOf(markdown::readMarkdown(example.markdown, extensions), isGitHub);
    check(html == example.html, "example " + example.name);
    if (html != example.html) {
        std::fprintf(stderr, "--- Markdown\n%s--- expected\n%s--- found\n%s", example.markdown.c_str(),
                     example.html.c_str(), html.c_str());
    }
}

void testExamples() {
    const std::vector<Example> commonMark = examples("commonmark.txt");
    check(commonMark.size() == 652, "every one of CommonMark's examples is there");
    for (const Example& example : commonMark) {
        compare(example, false);
    }
    const std::vector<Example> gitHub = examples("github.txt");
    check(gitHub.size() == 54, "every one of GitHub's examples is there");
    for (const Example& example : gitHub) {
        compare(example, true);
    }
}

// Its blocks and runs, a line for each, without where they're from. Addresses are left out, since the examples have
// them encoded.
std::string described(const MarkdownPreview& preview) {
    constexpr std::array<std::string_view, 19> kKinds = {
        "group", "quote",     "alert",   "list",    "item",        "description", "table",
        "row",   "cell",      "details", "summary", "footnotes",   "footnote",    "written",
        "rule",  "paragraph", "heading", "code",    "front matter"};
    std::string result;
    std::vector<std::int32_t> ends;
    for (std::int32_t index = 0; index < preview.blockCount(); ++index) {
        while (!ends.empty() && ends.back() <= index) {
            ends.pop_back();
        }
        const PreviewBlock& block = preview.blocks()[index];
        const std::string indent(ends.size() * 2, ' ');
        ends.push_back(block.end);
        result += indent + std::string(kKinds.at(static_cast<std::size_t>(block.kind)));
        const auto add = [&](std::string_view name, int value) {
            result += value == 0 ? "" : " " + std::string(name) + "=" + std::to_string(value);
        };
        add("align", static_cast<int>(block.alignment));
        add("spacing", static_cast<int>(block.hasSpacing));
        add("level", block.level);
        add("alert", static_cast<int>(block.alert));
        add("number", block.number);
        add("task", static_cast<int>(block.task));
        add("row", block.row);
        add("column", block.column);
        add("rows", block.rows);
        add("columns", block.columns);
        add("header", static_cast<int>(block.isHeader));
        add("open", static_cast<int>(block.isOpen));
        result += '\n';
        // Those that only differ in where they're from are one here.
        std::string last;
        for (std::int32_t number = block.firstRun; number < block.firstRun + block.runCount; ++number) {
            const PreviewRun& run = preview.runs()[number];
            std::string start =
                indent + "  " + std::to_string(run.styles) + "/" + std::to_string(static_cast<int>(run.code)) +
                (run.link >= 0 ? " link" : "") +
                (run.kind == PreviewRunKind::Image ? " image " + preview.image(run.image).description : "") + ": ";
            const std::string text(preview.text() + run.textStart, static_cast<std::size_t>(run.textLength));
            if (start == last) {
                result.insert(result.size() - 1, text);
            } else {
                result += start + text + "\n";
            }
            last = std::move(start);
        }
    }
    return result;
}

using Preview = std::unique_ptr<MarkdownPreview, void (*)(MarkdownPreview*)>;

Preview previewOf(const std::string& markdown) {
    return {MarkdownPreview::read(Rope::fromText(markdown)), transomReleaseMarkdownPreview};
}

Preview previewOfHtml(const std::string& html) {
    markdown::Tree tree;
    const markdown::NodeId block = tree.add(markdown::NodeKind::HtmlBlock);
    tree[block].content.append(html, 0);
    tree.append(markdown::Tree::kRoot, block);
    return {PreviewBuilder::make(markdown::elementsOf(tree), nullptr), transomReleaseMarkdownPreview};
}

// What Markdown looks like is what its HTML looks like.
void testExamplesLookLikeTheirHtml() {
    for (const Example& example : examples("commonmark.txt")) {
        // Read without GitHub's additions, which these say nothing about.
        const Preview shown{
            PreviewBuilder::make(
                markdown::elementsOf(markdown::readMarkdown(example.markdown, markdown::Extensions::none())), nullptr),
            transomReleaseMarkdownPreview};
        const std::string expected = described(*previewOfHtml(example.html));
        const std::string found = described(*shown);
        check(found == expected, "how example " + example.name + " looks");
        if (found != expected) {
            std::fprintf(stderr, "--- Markdown\n%s--- its HTML's\n%s--- found\n%s", example.markdown.c_str(),
                         expected.c_str(), found.c_str());
        }
    }
}

// `CoreTests markdown <file>` writes what's expected. Read the difference before keeping it.
void testSample() {
    const std::string found = described(*previewOf(contents("sample.md")));
    check(found == contents("sample.expected"), "the sample looks as expected");
}

std::string partText(const MarkdownPreview& preview, std::int32_t part) {
    const std::int32_t block = preview.part(part).block;
    std::string text;
    for (std::int32_t index = block; index < preview.blocks()[block].end; ++index) {
        const PreviewBlock& found = preview.blocks()[index];
        for (std::int32_t run = found.firstRun; run < found.firstRun + found.runCount; ++run) {
            text.append(preview.text() + preview.runs()[run].textStart,
                        static_cast<std::size_t>(preview.runs()[run].textLength));
        }
    }
    return text;
}

void testNames() {
    const Preview preview = previewOf(
        "# Getting *started*!\n\n# Same\n\n# Same\n\n<a name=\"Mark\"></a>\n\ntext <b id=\"in\">x</b>\n\nlast[^n]\n\n"
        "[^n]: Note\n");
    const auto textAt = [&](const std::string& name) {
        const std::int32_t block = preview->blockNamed(name);
        for (std::int32_t part = 0; part < preview->partCount(); ++part) {
            if (preview->part(part).block <= block && block < preview->blocks()[preview->part(part).block].end) {
                return partText(*preview, part);
            }
        }
        return std::string("nothing");
    };
    check(textAt("getting-started") == "Getting started!", "a heading by its name");
    check(textAt("Getting-Started") == "Getting started!", "a name in capitals");
    check(textAt("same") == "Same" && preview->blockNamed("same-1") > preview->blockNamed("same"), "two of one name");
    check(textAt("Mark") == "text x" && textAt("in") == "text x", "names in HTML");
    check(textAt("fnref-n").starts_with("last") && textAt("fn-n").starts_with("Note"), "a footnote and the way back");
    check(preview->blockNamed("none") == -1, "a name that isn't there");
}

void testWhatChanged() {
    const std::string before = "# One\n\ntwo *three*\n\n```json\n{\"a\": 1}\n```\n\n- four\n";
    const Preview earlier = previewOf(before);
    const Preview later{MarkdownPreview::readAfter(earlier.get(), Rope::fromText("New\n\n" + before + "\nfive\n")),
                        transomReleaseMarkdownPreview};
    check(earlier->partCount() == 4 && later->partCount() == 6, "each block that isn't in another is a part");
    for (std::int32_t part = 0; part < earlier->partCount(); ++part) {
        check(earlier->part(part).fingerprint == later->part(part + 1).fingerprint, "a part that only moved");
        check(earlier->part(part).source.start + 5 == later->part(part + 1).source.start, "where it moved to");
    }
    for (const std::string changed : {"# One\n\ntwo *thre*\n", "# One\n\ntwo **three**\n", "# One\n\ntwo  *three*\n"}) {
        check(previewOf(changed)->part(1).fingerprint != earlier->part(1).fingerprint, "a part that changed");
        check(previewOf(changed)->part(0).fingerprint == earlier->part(0).fingerprint, "a part beside it");
    }
    // Something elsewhere can change what a paragraph means.
    check(previewOf("[a]\n\n[a]: /x\n")->part(0).fingerprint != previewOf("[a]\n\n[a]: /y\n")->part(0).fingerprint,
          "a link whose address changed");
}

// Everything is where it says it is in the text, and every block holds what's inside it.
void checkPlaces(const std::string& text, const MarkdownPreview& preview, const std::string& name) {
    const auto size = static_cast<std::int64_t>(text.size());
    const auto isInside = [&](ByteRange range) {
        return range.start.value >= 0 && range.start <= range.end && range.end.value <= size;
    };
    std::int32_t nextRun = 0;
    for (std::int32_t index = 0; index < preview.blockCount(); ++index) {
        const PreviewBlock& block = preview.blocks()[index];
        check(isInside(block.source) && block.end > index && block.end <= preview.blockCount(), "a block in " + name);
        for (std::int32_t inside = index + 1; inside < block.end; inside = preview.blocks()[inside].end) {
            const PreviewBlock& child = preview.blocks()[inside];
            check(child.end <= block.end && child.source.start >= block.source.start &&
                      child.source.end <= block.source.end,
                  "a block inside another in " + name);
        }
        check(block.runCount == 0 || block.firstRun == nextRun, "every run is in one block in " + name);
        nextRun += block.runCount;
        for (std::int32_t number = block.firstRun; number < block.firstRun + block.runCount; ++number) {
            const PreviewRun& run = preview.runs()[number];
            check(isInside(run.source) && run.source.start >= block.source.start && run.source.end <= block.source.end,
                  "a run in " + name);
            if (run.isVerbatim) {
                const std::string_view shown(preview.text() + run.textStart, static_cast<std::size_t>(run.textLength));
                check(isInside(run.source) &&
                          shown == std::string_view(text).substr(static_cast<std::size_t>(run.source.start.value),
                                                                 static_cast<std::size_t>(run.source.length())),
                      "text that's as it is in the file in " + name);
            }
        }
    }
    check(nextRun == preview.runCount(), "no run is in no block in " + name);
}

void testLineEndings() {
    std::string text = contents("sample.md");
    const std::string expected = described(*previewOf(text));
    for (std::size_t offset = text.find('\n'); offset != std::string::npos; offset = text.find('\n', offset + 2)) {
        text.replace(offset, 1, "\r\n");
    }
    checkPlaces(text, *previewOf(text), "the sample with other line endings");
    std::string found = described(*previewOf(text));
    // Front matter and code from HTML keep theirs as they're written.
    std::erase(found, '\r');
    check(found == expected, "the sample looks the same with other line endings");
}

void testPlaces() {
    std::vector<std::string> pieces;
    for (const std::string file : {"commonmark.txt", "github.txt"}) {
        for (const Example& example : examples(file)) {
            pieces.push_back(example.markdown);
            pieces.push_back(example.html);
            checkPlaces(example.markdown, *previewOf(example.markdown), "example " + example.name);
        }
    }
    // Whatever is put together and cut apart, it's read to its end.
    std::mt19937 random(16); // NOLINT(bugprone-random-generator-seed)
    constexpr std::array<std::string_view, 6> kStarts = {"", "", "> ", "- ", "   ", "\t"};
    for (int round = 0; round < 3000; ++round) {
        std::string text;
        for (int count = 0; count < 4; ++count) {
            const std::string& piece = pieces[random() % pieces.size()];
            text += kStarts.at(random() % kStarts.size());
            text += piece.substr(0, characterStart(piece, random() % (piece.size() + 1)));
        }
        checkPlaces(text, *previewOf(text), "round " + std::to_string(round));
    }
}

// The cursor starts where nothing changes how the text is read.
Preview editingOf(const std::string& markdown, std::int64_t cursor = -1) {
    const std::size_t text = std::min(markdown.find_first_not_of("\r\n"), markdown.size());
    const ByteOffset place{cursor >= 0 ? cursor : static_cast<std::int64_t>(std::min(text + 1, markdown.size()))};
    return {MarkdownPreview::readForEditing(nullptr, Rope::fromText(markdown), place, false),
            transomReleaseMarkdownPreview};
}

// Its paragraphs and headings, a line for each, with its marks in brackets. Fences and what images are written with are
// left out, unless they're asked for.
std::string marked(const MarkdownPreview& preview, bool isWithCode = false) {
    std::string result;
    for (std::int32_t index = 0; index < preview.blockCount(); ++index) {
        const PreviewBlock& block = preview.blocks()[index];
        if (block.end != index + 1 || block.kind == PreviewBlockKind::Rule) {
            continue;
        }
        for (std::int32_t number = block.firstRun; number < block.firstRun + block.runCount; ++number) {
            const PreviewRun& run = preview.runs()[number];
            const std::string text(preview.text() + run.textStart, static_cast<std::size_t>(run.textLength));
            const bool isCode = run.kind == PreviewRunKind::Fence || run.kind == PreviewRunKind::ImageCode;
            if (run.kind == PreviewRunKind::Mark || (isCode && isWithCode)) {
                result += "{" + text + "}";
            } else if (!isCode) {
                result += run.kind == PreviewRunKind::Image ? "@" : text;
            }
        }
        result += '/';
    }
    return result;
}

void testWhatEditingShows() {
    struct Case {
        std::string markdown;
        std::string shown;
    };
    const std::vector<Case> cases = {
        {"# One\n\na **b** `c`", "{# }One/a {**}b{**} {`}c{`}/"},
        {"***a** b*", "{*}{**}a{**} b{*}/"},
        {"## a ##  \n", "{## }a{ ##  }/"},
        {"a  b \nc", "a  b c/"},
        {"a \n", "a /"},
        {"> a\n> *b*", "a {*}b{*}/"},
        {"[a](b) \\* &amp;", "{[}a{](b)} {\\}* &/"},
        {"# ", "{# }/"},
        {"- ", "/"},
        {"", "/"},
        {"a\n", "a/"},
        {"a\n\n", "a//"},
        {"a\n\n\n\nb", "a//b/"},
        {"a\n\nb", "a/b/"},
        {"\n\na", "/a/"},
        {"a\n\n  \n", "a/  //"},
        {"a\\\n\n\nb", "a\n/b/"},
        {"a\\\nb", "a\nb/"},
        {"```\n```\n", "/"},
        {"| **a** | |\n|---|---|\n| b   |x|\n", "{**}a{**}//b/x/"},
        {"| a<br> |\n|---|\n", "a\n/"},
        {"a <kbd>b</kbd>", "a {<kbd>}b{</kbd>}/"},
        {"<p><b>a</b></p>", "a/"},
        {"a <!-- b -->", "a {<!-- b -->}/"},
        {"a[^b]*c*\n\n[^b]: d", "a1{[^b]}{*}c{*}/d ↩\xEF\xB8\x8E/"},
        {"a<!-- b --> c\n\n- d</i>", "a{<!-- b -->} c/d{</i>}/"},
        {"d<!-- b -->\ne", "d{<!-- b -->} e/"},
    };
    for (const Case& each : cases) {
        const std::string found = marked(*editingOf(each.markdown));
        check(found == each.shown, "editing shows " + each.markdown + " as " + found);
        std::string windows = each.markdown;
        for (std::size_t at = windows.find('\n'); at != std::string::npos; at = windows.find('\n', at + 2)) {
            windows.replace(at, 1, "\r\n");
        }
        const std::string same = marked(*editingOf(windows));
        check(same == each.shown, "with other line endings, editing shows " + each.markdown + " as " + same);
    }
    const Preview table = editingOf("| a |  |\n|---|---|\n");
    check(table->runs()[1].source.start == ByteOffset{6}, "where text goes in an empty cell");
    const Preview code = editingOf("```\n```\n");
    check(code->runs()[2].source.start == ByteOffset{4}, "where text goes in an empty block of code");
}

void testFencesAndImageCode() {
    const std::vector<std::pair<std::string, std::string>> cases = {
        {"```php\na\n```", "{```php}{\n}a{\n}{```}/"},
        {"```\n```", "{```}{\n}{```}/"},
        {"```\n\n```", "{```}{\n}{\n}{```}/"},
        {"```\n\n\n```", "{```}{\n}\n{\n}{```}/"},
        {"```", "{```}/"},
        {"```\n", "{```}/"},
        {"```\na", "{```}{\n}a/"},
        {"```\n~~~\n``", "{```}{\n}~~~\n``/"},
        {"> ~~~ js x\n> a\n>\n> ~~~~  ", "{~~~ js x}{\n}a\n{\n}{~~~~  }/"},
        {"- ```\n  a\n  ```\n- b", "{```}{\n}a{\n}{```}/b/"},
        {"    ```\n    a", "```\na/"},
        {"<pre>\n```\na\n```\n</pre>", "```\na\n```/"},
        {"a ![b](c.png) d", "a @{![b](c.png)} d/"},
        {"[![b](c)](d)", "{[}@{![b](c)}{](d)}/"},
        {"a <img src=\"b\">", "a @{<img src=\"b\">}/"},
        {"<p><img src=\"b\"></p>", "@/"},
        {"| ![b\\|](c) |\n|---|", "@{![b\\|](c)}/"},
    };
    for (const auto& [text, shown] : cases) {
        const Preview preview = editingOf(text);
        const std::string found = marked(*preview, true);
        std::string name = "with its fences, " + text;
        name += " shows as " + found;
        check(found == shown, name);
        checkPlaces(text, *preview, "with fences " + text);
        std::string windows = text;
        for (std::size_t at = windows.find('\n'); at != std::string::npos; at = windows.find('\n', at + 2)) {
            windows.replace(at, 1, "\r\n");
        }
        const Preview other = editingOf(windows);
        std::string same = marked(*other, true);
        std::erase(same, '\r');
        name = "with other line endings, " + text;
        name += " shows as " + same;
        check(same == shown, name);
        checkPlaces(windows, *other, "with fences and other line endings " + text);
    }
}

// Those a table is written with don't show, and those someone types do.
void testSpacesAtACellsEnd() {
    const std::string text = "| a   | b |\n|---|---|\n";
    check(marked(*editingOf(text, 3)) == "a/b/" && marked(*editingOf(text, 5)) == "a  /b/", "up to the cursor");
}

// Written with ¦ for the cursor, whose line always shows.
void testTheCursorsLineShows() {
    const std::vector<std::pair<std::string, std::string>> cases = {
        {"a\n\n¦", "a//"},
        {"a\n\n¦\n\nb", "a//b/"},
        {"a¦\n\n\n\nb", "a//b/"},
        {"- a\n- ¦", "a//"},
        {"- a\n  - ¦", "a//"},
        {"- a\n\n¦\n- b", "a//b/"},
        {"- [ ] ¦", "/"},
        {"> a\n>\n> ¦", "a//"},
        {"> ¦", "/"},
        {"a\\\n¦", "a\n/"},
        {"```\na\n¦\nb\n```", "a\n\nb/"},
        {"", "/"},
        {"**¦**", "{**}{**}/"},
        {"a *¦* b", "a {*}{*} b/"},
        {"a [¦](b)", "a {[}{](b)}/"},
        {"a *¦*b*", "a *{*}b{*}/"},
        {"a ¦\nb", "a  b/"},
        {"a¦ \nb", "a b/"},
        {"a  ¦\nb", "a  \nb/"},
        {"> a ¦\n> b", "a  b/"},
    };
    for (const auto& [text, shown] : cases) {
        const std::string mark = "¦";
        const std::size_t cursor = std::min(text.find(mark), text.size());
        std::string markdown = text;
        markdown.erase(cursor, mark.size());
        const Preview preview = editingOf(markdown, static_cast<std::int64_t>(cursor));
        const std::string found = marked(*preview);
        std::string name = "with its cursor, " + text;
        name += " shows as " + found;
        check(found == shown, name);
        checkPlaces(markdown, *preview, "with a cursor, " + text);
    }
    const Preview items = editingOf("> - a\n> - [x] b\n12. c\n");
    std::string marks;
    for (std::int32_t index = 0; index < items->blockCount(); ++index) {
        const PreviewBlock& block = items->blocks()[index];
        if (block.markLength > 0) {
            marks += std::string(items->text() + block.markStart, static_cast<std::size_t>(block.markLength)) + "@" +
                     std::to_string(block.mark.start.value) + "-" + std::to_string(block.textStart.value) + " ";
        }
    }
    check(marks == ">@0-2 -@2-4 -@8-14 12.@16-20 ", "what items and quotes start with: " + marks);
}

void testMarksShowByTheCursor() {
    const Preview preview = editingOf("a **b *c*** d");
    const auto shownAt = [&](std::int64_t place) {
        std::string shown;
        for (std::int32_t index = 0; index < preview->runCount(); ++index) {
            const PreviewRun& run = preview->runs()[index];
            if (run.kind == PreviewRunKind::Mark && MarkdownPreview::showsMark(run.span, {place}, {place})) {
                shown.append(preview->text() + run.textStart, static_cast<std::size_t>(run.textLength));
                shown += ' ';
            }
        }
        return shown;
    };
    check(shownAt(0).empty() && shownAt(12).empty(), "no marks show away from the cursor");
    check(shownAt(2) == "** ** " && shownAt(5) == "** ** ", "those of what it's in or beside");
    check(shownAt(8) == "** * * ** ", "those of all that it's in");
}

// Every byte of a paragraph has a place on screen, and what's typed there goes in that place.
void testEditingLeavesNothingOut() {
    std::vector<std::string> pieces;
    for (const std::string file : {"commonmark.txt", "github.txt"}) {
        for (const Example& example : examples(file)) {
            pieces.push_back(example.markdown);
        }
    }
    std::mt19937 random(26); // NOLINT(bugprone-random-generator-seed)
    const auto checkCovered = [&](const std::string& text) {
        const auto cursor = static_cast<std::int64_t>(random() % (text.size() + 1));
        checkPlaces(text, *editingOf(text, cursor), "editing with the cursor at " + std::to_string(cursor) + text);
        const Preview preview = editingOf(text);
        checkPlaces(text, *preview, "editing " + text);
        // Tags can put blocks in the middle of a paragraph.
        if (text.find('<') != std::string::npos) {
            return;
        }
        ByteOffset end{0};
        for (std::int32_t index = 0; index < preview->blockCount(); ++index) {
            const PreviewBlock& block = preview->blocks()[index];
            if (block.runCount == 0) {
                continue;
            }
            check(preview->runs()[block.firstRun].source.start >= end, "blocks in order in " + text);
            const bool isText = block.kind == PreviewBlockKind::Paragraph || block.kind == PreviewBlockKind::Heading;
            for (std::int32_t run = block.firstRun; run < block.firstRun + block.runCount; ++run) {
                // These are from the same place as the one beside them.
                const PreviewRunKind kind = preview->runs()[run].kind;
                if (kind == PreviewRunKind::ImageCode || kind == PreviewRunKind::Reference) {
                    continue;
                }
                check(!isText || run == block.firstRun || preview->runs()[run].source.start == end,
                      "nothing between two runs in " + text);
                end = preview->runs()[run].source.end;
            }
        }
    };
    for (const std::string& piece : pieces) {
        checkCovered(piece);
    }
    constexpr std::array<std::string_view, 7> kStarts = {"", "", "> ", "- ", "   ", "\t", "# "};
    for (int round = 0; round < 3000; ++round) {
        std::string text;
        for (int count = 0; count < 3; ++count) {
            const std::string& piece = pieces[random() % pieces.size()];
            text += kStarts.at(random() % kStarts.size());
            text += piece.substr(0, characterStart(piece, random() % (piece.size() + 1)));
        }
        checkCovered(text);
    }
}

void testDeepNesting() {
    const auto repeated = [](std::string_view piece, int count) {
        std::string text;
        for (int index = 0; index < count; ++index) {
            text += piece;
        }
        return text;
    };
    // Each of these would take forever, or run out of stack, in a reader that takes them one inside another.
    for (const std::string_view piece :
         {">",        "- ",     "[",  "![", "*a **a ", "<b>",   "<div>", "<table><tr><td>", "`",   "<!--", "[a](",
          "[a](b \"", "<a b='", "\\", "&",  "[^a]",    "_a_ ~", "](",    "a@b.c",           "www."}) {
        const std::string text = repeated(piece, 20000);
        checkPlaces(text, *previewOf(text), "many of " + std::string(piece));
        checkPlaces(text, *editingOf(text), "editing many of " + std::string(piece));
    }
    std::string ticks;
    for (int length = 1; length < 600; ++length) {
        ticks += std::string(static_cast<std::size_t>(length), '`') + "a";
    }
    checkPlaces(ticks, *previewOf(ticks), "runs of backticks");
}

} // namespace

std::string describedMarkdown(const std::string& text) {
    return described(*previewOf(text));
}

void testMarkdown() {
    testExamples();
    testSample();
    testNames();
    testWhatChanged();
    testLineEndings();
    testPlaces();
    testWhatEditingShows();
    testFencesAndImageCode();
    testSpacesAtACellsEnd();
    testTheCursorsLineShows();
    testMarksShowByTheCursor();
    testEditingLeavesNothingOut();
    testDeepNesting();
    testExamplesLookLikeTheirHtml();
}

} // namespace transom::checks
