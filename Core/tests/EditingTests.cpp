#include "Checks.h"
#include "TransomCore/Document.h"
#include "TransomCore/DocumentView.h"
#include "TransomCore/Language.h"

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

// Texts are written with ¦ for a cursor, and « and » around a selection. ‹ and › are around one whose cursor is
// at its start.
struct Editor {
    struct Release {
        void operator()(Document* document) const { transomReleaseDocument(document); }
        void operator()(DocumentView* view) const { transomReleaseDocumentView(view); }
    };
    std::unique_ptr<Document, Release> document;
    std::unique_ptr<DocumentView, Release> view;

    Editor(const std::string& language, std::string_view marked) {
        std::string text;
        std::vector<ByteOffset> places;
        std::vector<bool> reversed;
        for (std::size_t index = 0; index < marked.size();) {
            const std::string_view rest = marked.substr(index);
            const ByteOffset here{static_cast<std::int64_t>(text.size())};
            if (rest.starts_with("¦")) {
                places.push_back(here);
                places.push_back(here);
                reversed.push_back(false);
                index += std::string_view("¦").size();
            } else if (rest.starts_with("«") || rest.starts_with("»")) {
                places.push_back(here);
                if (rest.starts_with("»")) {
                    reversed.push_back(false);
                }
                index += std::string_view("«").size();
            } else if (rest.starts_with("‹") || rest.starts_with("›")) {
                places.push_back(here);
                if (rest.starts_with("›")) {
                    reversed.push_back(true);
                }
                index += std::string_view("‹").size();
            } else {
                text.push_back(marked[index]);
                ++index;
            }
        }
        document.reset(Document::create());
        view.reset(DocumentView::create(document.get()));
        document->setText(text);
        document->readFormat();
        document->setIndentation({});
        document->highlight(Language::withId(language));
        parse();
        view->selectSpans(spans(places, reversed));
    }

    static std::vector<SelectionSpan> spans(const std::vector<ByteOffset>& places, const std::vector<bool>& reversed) {
        std::vector<SelectionSpan> found;
        for (std::size_t index = 0; index < reversed.size(); ++index) {
            const ByteOffset start = places[index * 2];
            const ByteOffset end = places[(index * 2) + 1];
            found.push_back(reversed[index] ? SelectionSpan{.anchor = end, .head = start}
                                            : SelectionSpan{.anchor = start, .head = end});
        }
        return found;
    }

    void parse() const {
        view->layoutViewport(0, 50, 0, 1000);
        while (document->needsParseJob()) {
            ParseJob* job = document->startParseJob();
            job->run();
            document->finishParseJob(job);
            transomReleaseParseJob(job);
            view->layoutViewport(0, 50, 0, 1000);
        }
    }

    // As someone types it, with each key shown before the next.
    void type(std::string_view text) const {
        for (const char character : text) {
            if (character == '\n') {
                view->insertNewline();
            } else if (character == '\b') {
                view->removeBackward();
            } else {
                view->typeText(std::string(1, character));
            }
            parse();
        }
    }

    [[nodiscard]] std::string marked() const {
        std::string text = document->string();
        for (std::int32_t index = view->selectionCount(); index-- > 0;) {
            const SelectionSpan span = view->selection(index);
            const auto start = static_cast<std::size_t>(std::min(span.anchor, span.head).value);
            const auto end = static_cast<std::size_t>(std::max(span.anchor, span.head).value);
            if (start == end) {
                text.insert(start, "¦");
            } else {
                const bool isReversed = span.head < span.anchor;
                text.insert(end, isReversed ? "›" : "»");
                text.insert(start, isReversed ? "‹" : "«");
            }
        }
        return text;
    }
};

void expect(const std::string& language, std::string_view before, const std::function<void(const Editor&)>& act,
            std::string_view after, const std::source_location& where = std::source_location::current()) {
    const Editor editor(language, before);
    const std::string original = editor.document->string();
    act(editor);
    const std::string found = editor.marked();
    check(found == after, "expected:\n" + std::string(after) + "\nfound:\n" + found, where);
    const std::string edited = editor.document->string();
    while (editor.document->canUndo()) {
        editor.view->undo();
    }
    check(editor.document->string() == original, "undone", where);
    while (editor.document->canRedo()) {
        editor.view->redo();
    }
    check(editor.document->string() == edited, "redone", where);
}

void types(const std::string& language, std::string_view before, std::string_view typed, std::string_view after,
           const std::source_location& where = std::source_location::current()) {
    expect(language, before, [&](const Editor& editor) { editor.type(typed); }, after, where);
}

void testTypingPairs() {
    types("php", "<?php\nfoo¦;\n", "(", "<?php\nfoo(¦);\n");
    types("php", "<?php\nfoo¦;\n", "($a)", "<?php\nfoo($a)¦;\n");
    types("php", "<?php\nfoo¦$a;\n", "(", "<?php\nfoo(¦$a;\n");
    types("php", "<?php\nfoo¦);\n", "(", "<?php\nfoo(¦);\n");
    types("php", "<?php\nfoo¦;\n", "(\b", "<?php\nfoo¦;\n");
    types("php", "<?php\n$a = ¦;\n", "['b'", "<?php\n$a = ['b'¦];\n");
    types("php", "<?php\n$a = ¦;\n", "'\b", "<?php\n$a = ¦;\n");
    types("php", "<?php\n$a = 'it¦';\n", "(", "<?php\n$a = 'it(¦';\n");
    types("php", "<?php\n$a = 'it¦';\n", "'", "<?php\n$a = 'it'¦;\n");
    types("php", "<?php\n$a = 'it¦';\n", "\\'", "<?php\n$a = 'it\\'¦';\n");
    types("php", "<?php\n// don¦\n", "'t (", "<?php\n// don't (¦\n");
    types("php", "<?php\n$a = ¦b;\n", "'", "<?php\n$a = '¦b;\n");
    types("python", "x = ¦\n", "f\"", "x = f\"¦\"\n");
    types("python", "x = ¦\n", R"(""")", "x = \"\"\"¦\"\"\"\n");
    types("javascript", "const a = `¦`;\n", "${b", "const a = `${b¦}`;\n");
    types("twig", "¦\n", "{{ a }}", "{{ a }}¦\n");
    types("twig", "¦\n", "{% if a %}", "{% if a %}¦\n");
    types("html", "<p>¦</p>\n", "don't", "<p>don't¦</p>\n");
    types("", "¦\n", "(don't", "(don't¦\n");
    types("json", "{\"a\": ¦}\n", "[1", "{\"a\": [1¦]}\n");
}

void testClosingTags() {
    types("html", "<div¦\n", ">", "<div>¦</div>\n");
    types("html", "<br¦\n", ">", "<br>¦\n");
    types("html", "<div¦</div>\n", ">", "<div>¦</div>\n");
    types("html", "<div /¦\n", ">", "<div />¦\n");
    types("html", "<div¦\n    <p></p>\n</div>\n", ">", "<div>¦\n    <p></p>\n</div>\n");
    types("html", "<div\n    class=\"a\"¦\n", ">", "<div\n    class=\"a\">¦</div>\n");
    types("html", "<ul><li>a¦\n", "</", "<ul><li>a</li>¦\n");
    types("html", "<div>\n    ¦\n</div>\n", "</", "<div>\n</¦\n</div>\n");
    types("twig", "<div class=\"{{ a }}\"¦\n", ">", "<div class=\"{{ a }}\">¦</div>\n");
    types("tsx", "const a = (\n    <A.B¦\n);\n", ">", "const a = (\n    <A.B>¦</A.B>\n);\n");
    types("tsx", "const a = b<string¦;\n", ">", "const a = b<string>¦;\n");
    types("php", "<?php\n$a¦;\n", "->b > 1", "<?php\n$a->b > 1¦;\n");
}

void testTypingAtSeveralCursors() {
    types("javascript", "a¦;\nb¦;\nc¦;\n", "(1)", "a(1)¦;\nb(1)¦;\nc(1)¦;\n");
    types("javascript", "a¦;\nb¦;\n", "(\b", "a¦;\nb¦;\n");
    types("javascript", "f(«a», «b»);\n", "'", "f('«a»', '«b»');\n");
}

void testSurrounding() {
    types("php", "<?php\n$a = «b»;\n", "(", "<?php\n$a = («b»);\n");
    types("php", "<?php\n$a = ‹b›;\n", "[", "<?php\n$a = [‹b›];\n");
    types("php", "<?php\n$a = «'b'»;\n", "\"", "<?php\n$a = \"«b»\";\n");
    types("php", "<?php\n$a = «(b)»;\n", "[", "<?php\n$a = [«b»];\n");
    types("php", "<?php\n$a = «b»;\n", "c", "<?php\n$a = c¦;\n");
    types("php", "<?php\n$a «>=» 1;\n", "<", "<?php\n$a <¦ 1;\n");
}

void testNewlines() {
    types("php", "<?php\nfunction a()\n{¦}\n", "\n", "<?php\nfunction a()\n{\n    ¦\n}\n");
    types("php", "<?php\nif ($a) {¦\n", "\n", "<?php\nif ($a) {\n    ¦\n}\n");
    types("php", "<?php\nif ($a) {¦\n    b();\n}\n", "\n", "<?php\nif ($a) {\n    ¦\n    b();\n}\n");
    types("php", "<?php\nfoo(¦);\n", "\n", "<?php\nfoo(\n    ¦\n);\n");
    types("php", "<?php\nfoo($a, ¦$b);\n", "\n", "<?php\nfoo($a, \n    ¦$b);\n");
    types("php", "<?php\nfoo(\n    $a¦);\n", "\n", "<?php\nfoo(\n    $a\n¦);\n");
    types("php", "<?php\n    foo(\n        $a\n    );¦\n", "\n", "<?php\n    foo(\n        $a\n    );\n    ¦\n");
    types("php", "<?php\n    foo(\n        $a);¦\n", "\n", "<?php\n    foo(\n        $a);\n    ¦\n");
    types("php", "<?php\n    $a\n        ->b()\n        ->c();¦\n", "\n",
          "<?php\n    $a\n        ->b()\n        ->c();\n    ¦\n");
    types("php", "<?php\nswitch ($a) {\n    case 1:¦\n}\n", "\nb();\nbreak;\ncase 2:\n",
          "<?php\nswitch ($a) {\n    case 1:\n        b();\n        break;\n    case 2:\n        ¦\n}\n");
    types("php", "<?php\n    /**¦\n    function a() {}\n", "\n",
          "<?php\n    /**\n     * ¦\n     */\n    function a() {}\n");
    types("php", "<?php\n    /**\n     * One¦\n     */\n", "\ntwo",
          "<?php\n    /**\n     * One\n     * two¦\n     */\n");
    types("php", "<?php\n    /**\n     * One\n     */¦\n", "\n", "<?php\n    /**\n     * One\n     */\n    ¦\n");
    types("php", "<?php\n    // one ¦two\n", "\n", "<?php\n    // one \n    // ¦two\n");
    types("php", "<?php\n    // one¦\n", "\n", "<?php\n    // one\n    ¦\n");
    types("php", "<?php\nfoo(); // {¦\n", "\n", "<?php\nfoo(); // {\n¦\n");
    types("python", "if a:¦\n", "\nb\n", "if a:\n    b\n    ¦\n");
    types("bash", "if a; then¦\n", "\nb\nelse\nc\nfi\n", "if a; then\n    b\nelse\n    c\nfi\n¦\n");
    types("fish", "¦\n", "if a\nb\nelse\nc\nend\n", "if a\n    b\nelse\n    c\nend\n¦\n");
    types("cmake", "¦\n", "if(a)\nb()\nendif()\n", "if(a)\n    b()\nendif()\n¦\n");
    types("yaml", "a:¦\n", "\nb: 1\nc:\n", "a:\n    b: 1\n    c:\n        ¦\n");
    types("yaml", "- a: 1¦\n", "\nb", "- a: 1\n  b¦\n");
    types("html", "<div>¦</div>\n", "\n", "<div>\n    ¦\n</div>\n");
    types("html", "<div>\n    <br>¦\n</div>\n", "\n", "<div>\n    <br>\n    ¦\n</div>\n");
    types("html", "<div>\n    <p>a</p>¦\n</div>\n", "\n", "<div>\n    <p>a</p>\n    ¦\n</div>\n");
    types("twig", "{% if a %}¦\n", "\nb\n{% endif %}\n", "{% if a %}\n    b\n{% endif %}\n¦\n");
    types("tsx", "const a = (\n    <div>¦</div>\n);\n", "\n", "const a = (\n    <div>\n        ¦\n    </div>\n);\n");
    types("javascript", "const a = () =>¦\n", "\n", "const a = () =>\n    ¦\n");
    types("javascript", "a({\n    default: 1,¦\n});\n", "\ndefault", "a({\n    default: 1,\n    default¦\n});\n");
    types("", "  one¦\n", "\n", "  one\n  ¦\n");
    // As PHPStorm does each of these.
    for (const std::string line :
         {"$a = $b", "if ($a)", "function a()", "return $a", "$a = 1 +", "foo()", "foreach ($a as $b)"}) {
        types("php", "<?php\n" + line + "¦\n", "\n", "<?php\n" + line + "\n    ¦\n");
    }
    for (const std::string line : {"class A", "return", "public function a(): int", "final class A extends B", "#[A]",
                                   "$a = 1;", "// one", "?>"}) {
        types("php", "<?php\n" + line + "¦\n", "\n", "<?php\n" + line + "\n¦\n");
    }
    types("php", "<?php¦\n", "\n", "<?php\n¦\n");
    types("php", "<?php\n$a = [\n    'a'¦\n];\n", "\n", "<?php\n$a = [\n    'a'\n    ¦\n];\n");
    types("php", "<?php\nfunction a()¦\n", "\n{\nif ($a)\nb();\nc();",
          "<?php\nfunction a()\n{\n    if ($a)\n        b();\n    c();¦\n}\n");
    types("php", "<?php\n$a = $b¦\n", "\n->c()\n->d();\n", "<?php\n$a = $b\n    ->c()\n    ->d();\n¦\n");
    types("javascript", "const a = b¦\n", "\n", "const a = b\n¦\n");
    types("javascript", "const a =¦\n", "\n", "const a =\n    ¦\n");
    types("javascript", "if (a)¦\n", "\n", "if (a)\n    ¦\n");
    types("javascript", "foo¦\n", "\n.bar()", "foo\n    .bar()¦\n");
    types("scss", "a: b;¦\n", "\n.c", "a: b;\n.c¦\n");
    types("markdown", "- one¦\n", "\ntwo", "- one\n- two¦\n");
    types("markdown", "9. one¦\n", "\n", "9. one\n10. ¦\n");
    types("markdown", "- [x] one¦\n", "\n", "- [x] one\n- [ ] ¦\n");
    types("markdown", "- one\n- ¦\n", "\n", "- one\n¦\n");
    types("twig", "{% if a %}¦{% endif %}\n", "\n", "{% if a %}\n¦{% endif %}\n");
    types("php", "<?php\nif ($a) {\n    b();\n    ¦\n", "}", "<?php\nif ($a) {\n    b();\n}¦\n");
    expect(
        "php", "<?php\r\nif ($a) {¦}\r\n", [](const Editor& editor) { editor.type("\n"); },
        "<?php\r\nif ($a) {\r\n    ¦\r\n}\r\n");
    expect(
        "php", "<?php\n    fo¦o();\n", [](const Editor& editor) { editor.view->startNewLine(false); },
        "<?php\n    foo();\n    ¦\n");
    expect(
        "php", "<?php\n    fo¦o();\n", [](const Editor& editor) { editor.view->startNewLine(true); },
        "<?php\n    ¦\n    foo();\n");
    expect(
        "php", "<?php\n    foo(¦);\n", [](const Editor& editor) { editor.view->splitLine(); },
        "<?php\n    foo(¦\n        \n    );\n");
}

void testMarkdownPreviewKeys() {
    struct Case {
        std::string before;
        std::string paragraph;
        std::string line;
    };
    const std::vector<Case> cases = {
        {"one¦two", "one\n\n¦two", "one\\\n¦two"},
        {"# one¦", "# one\n\n¦", "# one\n\n¦"},
        {"one\n\n¦\n\ntwo", "one\n\n\n¦\n\ntwo", "one\n\n\n¦\n\ntwo"},
        {"> one¦", "> one\n>\n> ¦", "> one\\\n> ¦"},
        {"- one¦", "- one\n- ¦", "- one\\\n¦"},
        {"9. one\n10. ¦", "9. one\n\n¦", "9. one\n10. \\\n¦"},
        {"- one\n\n  two¦", "- one\n\n  two\n\n  ¦", "- one\n\n  two\\\n  ¦"},
        {"o«ne»", "o\n\n¦", "o\\\n¦"},
        {"¦one", "\n\n¦one", "\n\n¦one"},
        {"- ¦one", "- \n- ¦one", "- \\\n¦one"},
        {"- o«n»e", "- o\n- ¦e", "- o\\\n¦e"},
        {"-   [x] one¦", "-   [x] one\n-   [ ] ¦", "-   [x] one\\\n¦"},
        {"- [ ] one\n- [ ] ¦", "- [ ] one\n\n¦", "- [ ] one\n- [ ] \\\n¦"},
        {"- one\n  - ¦", "- one\n- ¦", "- one\n  - \\\n  ¦"},
        {"- one\n\n- two¦", "- one\n\n- two\n\n- ¦", "- one\n\n- two\\\n¦"},
        {"> - one¦", "> - one\n> - ¦", "> - one\\\n> ¦"},
        {"> one\n>\n> ¦", "> one\n\n¦", "> one\n\n¦"},
        {"- - one¦", "- - one\n  - ¦", "- - one\\\n¦"},
    };
    for (const Case& each : cases) {
        expect("markdown", each.before, [](const Editor& editor) { editor.view->insertParagraph(); }, each.paragraph);
        expect("markdown", each.before, [](const Editor& editor) { editor.view->insertLineBreak(); }, each.line);
    }
}

void testMarkdownItems() {
    struct Case {
        std::string before;
        std::string in;
        std::string out;
    };
    // The same as before when there's nowhere to go.
    const std::vector<Case> cases = {
        {"- a\n- b¦", "- a\n  - b¦", "- a\n- b¦"},
        {"- a¦\n- b", "- a¦\n- b", "- a¦\n- b"},
        {"1. a\n2. ¦b\n3. c", "1. a\n   1. ¦b\n3. c", "1. a\n2. ¦b\n3. c"},
        {"- a\n  - b\n- c¦", "- a\n  - b\n  - c¦", "- a\n  - b\n- c¦"},
        {"- a\n    - b\n- c¦", "- a\n    - b\n    - c¦", "- a\n    - b\n- c¦"},
        {"* a\n  - b¦\n    - c\n\n    d\n* e", "* a\n  - b¦\n    - c\n\n    d\n* e", "* a\n* b¦\n  - c\n\n  d\n* e"},
        {"9. a\n   - b\n   1. c¦\n      d", "9. a\n   - b\n   1. c¦\n      d", "9. a\n   - b\n10. c¦\n    d"},
        {"- a\n- «b\n- c»\n- d", "- a\n  - «b\n  - c»\n- d", "- a\n- «b\n- c»\n- d"},
        {"> - a\n> - b¦", "> - a\n>   - b¦", "> - a\n> - b¦"},
        {"> - a\n>   - b¦", "> - a\n>   - b¦", "> - a\n> - b¦"},
        {"- a\n\t- b¦", "- a\n\t- b¦", "- a\n- b¦"},
        {"text¦", "text¦", "text¦"},
        {"- a\n- b\n  ```\n  code\n  ```¦", "- a\n  - b\n    ```\n    code\n    ```¦",
         "- a\n- b\n  ```\n  code\n  ```¦"},
    };
    for (const Case& each : cases) {
        expect("markdown", each.before, [](const Editor& editor) { editor.view->indentItems(); }, each.in);
        expect("markdown", each.before, [](const Editor& editor) { editor.view->outdentItems(); }, each.out);
    }
}

void testTypingTasks() {
    const std::vector<std::array<std::string, 3>> cases = {
        {"¦", "- [ ", "- [ ] ¦"},           {"¦", "- [ a", "- [ ] a¦"},
        {"¦", "- [ ] a", "- [ ] a¦"},       {"¦", "- [x] a", "- [x] a¦"},
        {"¦", "2. [ ] a b", "2. [ ] a b¦"}, {"> ¦", "- [ ] a", "> - [ ] a¦"},
        {"- [¦] ", " a", "- [ ] a¦"},       {"- [¦] text", " a", "- [ ] a¦text"},
        {"- [ ]¦", "a", "- [ ] a¦"},        {"- ¦", "[a] b", "- [a] b¦"},
        {"¦", "[ ] a", "[ ] a¦"},           {"- text ¦", "[ ] a", "- text [ ] a¦"},
        {"- [ ] a¦", "] ", "- [ ] a] ¦"},
    };
    for (const auto& [before, typed, after] : cases) {
        const auto type = [&](const Editor& editor) {
            for (const char character : typed) {
                editor.view->typeInPreview(std::string(1, character));
                editor.parse();
            }
        };
        expect("markdown", before, type, after);
    }
}

void testTakingMarksOff() {
    const std::vector<std::pair<std::string, std::string>> cases = {
        {"- ¦a", "¦a"},
        {"- one\n- ¦two\n- three", "- one\n\n¦two\n- three"},
        {"1. one\n2. ¦two\n3. three", "1. one\n\n¦two\n\n3. three"},
        {"- one\n  - ¦two", "- one\n- ¦two"},
        {"- [x] ¦a", "- ¦a"},
        {"- ¦a\n\n  b", "¦a\n\nb"},
        {"text\n> ¦a\n> b\n>\n> c", "text\n\n¦a\nb\n>\n> c"},
        {"> > ¦a", "> ¦a"},
        {"> - ¦a", "> ¦a"},
        {"> one\n> - ¦a", "> one\n>\n> ¦a"},
        {"- one\n- ¦", "- one\n\n¦"},
        {"te¦xt", "te¦xt"},
        {"- a\n\n  ¦b", "- a\n\n  ¦b"},
    };
    for (const auto& [before, after] : cases) {
        expect(
            "markdown", before,
            [](const Editor& editor) { editor.view->removeBlockMark(editor.view->primarySelection().head); }, after);
    }
    expect("markdown", "- [ ] a¦", [](const Editor& editor) { editor.view->toggleTask({2}); }, "- [x] a¦");
    expect("markdown", "- [X] a¦", [](const Editor& editor) { editor.view->toggleTask({2}); }, "- [ ] a¦");
    expect("markdown", "- (x) a¦", [](const Editor& editor) { editor.view->toggleTask({2}); }, "- (x) a¦");
}

void testRemovingBackward() {
    types("php", "<?php\nif ($a) {\n    ¦\n}\n", "\b", "<?php\nif ($a) {¦\n}\n");
    types("php", "<?php\nif ($a) {\n            ¦b();\n}\n", "\b", "<?php\nif ($a) {\n    ¦b();\n}\n");
    types("php", "<?php\n\n    ¦a();\n", "\b", "<?php\n\n¦a();\n");
    types("python", "if a:\n        ¦b\n", "\b", "if a:\n    ¦b\n");
    types("", "a\n    ¦\n", "\b", "a\n   ¦\n");
    types("php", "<?php\n$a = '¦';\n", "\b", "<?php\n$a = ¦;\n");
}

void testLines() {
    const auto duplicate = [](const Editor& editor) { editor.view->duplicate(); };
    expect("", "one\nt¦wo\nthree", duplicate, "one\ntwo\nt¦wo\nthree");
    expect("", "one\nthr¦ee", duplicate, "one\nthree\nthr¦ee");
    expect("", "a «b» c\n", duplicate, "a b«b» c\n");
    expect("", "o¦n¦e\ntwo\n", duplicate, "one\no¦n¦e\ntwo\n");
    expect("", "o¦ne\r\nt¦wo\r\n", duplicate, "one\r\no¦ne\r\ntwo\r\nt¦wo\r\n");

    const auto remove = [](const Editor& editor) { editor.view->removeLines(); };
    expect("", "one\ntw¦o\nthree\n", remove, "one\nth¦ree\n");
    expect("", "one\nthr¦ee", remove, "one¦");
    expect("", "one\n«two\n»three\n", remove, "one\n¦three\n");
    expect("", "o«ne\ntw»o\nthree\n", remove, "th¦ree\n");
    expect("", "on¦e", remove, "¦");
    expect("", "one\r\ntw¦o", remove, "on¦e");

    const auto moveUp = [](const Editor& editor) { editor.view->moveLines(true); };
    const auto moveDown = [](const Editor& editor) { editor.view->moveLines(false); };
    expect("", "one\nt¦wo\nthree", moveUp, "t¦wo\none\nthree");
    expect("", "one\ntwo\nt¦hree", moveUp, "one\nt¦hree\ntwo");
    expect("", "one\nt¦wo\nthree", moveDown, "one\nthree\nt¦wo");
    expect("", "o¦ne\ntwo", moveUp, "o¦ne\ntwo");
    expect("", "one\ntw¦o", moveDown, "one\ntw¦o");
    expect("", "one\n«two\nthree\n»four\n", moveUp, "«two\nthree\n»one\nfour\n");
    expect("", "«one\ntwo\n»three", moveDown, "three\n«one\ntwo»");
    expect("", "a\r\n¦b\r\nc", moveDown, "a\r\nc\r\n¦b");
    expect("php", "<?php\nif ($a) {\n    b();\n}\nc¦();\n", moveUp, "<?php\nif ($a) {\n    b();\nc¦();\n}\n");
    expect("php", "<?php\nif ($a) {\n    b¦();\n}\n", moveUp, "<?php\n    b¦();\nif ($a) {\n}\n");

    const auto join = [](const Editor& editor) { editor.view->joinLines(); };
    expect("", "o¦ne  \n    two\n", join, "one¦ two\n");
    expect("php", "<?php\nfoo(¦\n    $a,\n);\n", join, "<?php\nfoo(¦$a,\n);\n");
    expect("php", "<?php\n// o¦ne\n// two\n", join, "<?php\n// one¦ two\n");
    expect("", "«one\ntwo\nthr»ee\nfour\n", join, "«one two thr»ee\nfour\n");
    expect("", "one¦", join, "one¦");
}

void testIndenting() {
    const auto indent = [](const Editor& editor) { editor.view->insertIndent(); };
    const auto outdent = [](const Editor& editor) { editor.view->outdentLines(); };
    expect("", "«one\n\ntwo»\n", indent, "«    one\n\n    two»\n");
    expect("", "o«ne\ntw»o\n", indent, "    o«ne\n    tw»o\n");
    expect("", "  o¦ne\n", indent, "  o ¦ne\n");
    expect("", "«one\n»two\n", indent, "«    one\n»two\n");
    expect("", "      o¦ne\n", outdent, "  o¦ne\n");
    expect("", "«    one\n  two»\n", outdent, "«one\ntwo»\n");
    const auto automatic = [](const Editor& editor) { editor.view->autoIndentLines(); };
    expect("php", "<?php\n«if ($a) {\nfoo(\n$b\n);\n} else {\nc();\n}»\n", automatic,
           "<?php\n«if ($a) {\n    foo(\n        $b\n    );\n} else {\n    c();\n}»\n");
    expect("javascript", "«switch (a) {\ncase 1:\nb();\nbreak;\ndefault:\nc();\n}»\n", automatic,
           "«switch (a) {\n    case 1:\n        b();\n        break;\n    default:\n        c();\n}»\n");
    expect("python", "«if a:\nb»\n", automatic, "«if a:\nb»\n");
    expect("php", "<?php\n«/**\n* A\n*/\nclass A\n{\nfunction b()\n{\n}\n}»\n", automatic,
           "<?php\n«/**\n * A\n */\nclass A\n{\n    function b()\n    {\n    }\n}»\n");
    const auto tabbed = [](const Editor& editor) {
        editor.document->setIndentation({.usesTabs = true, .columns = 4, .tabColumns = 4});
        editor.view->indentLines();
    };
    expect("", "    o¦ne\n", tabbed, "\t\to¦ne\n");
}

void testComments() {
    const auto line = [](const Editor& editor) { editor.view->toggleLineComment(); };
    const auto block = [](const Editor& editor) { editor.view->toggleBlockComment(); };
    expect("php", "<?php\n    fo¦o();\n    bar();\n", line, "<?php\n    // foo();\n    bar()¦;\n");
    expect("php", "<?php\n    // fo¦o();\n    bar();\n", line, "<?php\n    foo();\n    ba¦r();\n");
    expect("php", "<?php\n    //foo();¦", line, "<?php\n    foo();¦");
    expect("php", "<?php\n    ¦\n", line, "<?php\n    // ¦\n");
    expect("php", "<?php\n«if ($a) {\n\n    b();\n}\n»c();\n", line,
           "<?php\n«// if ($a) {\n//\n//     b();\n// }\n»c();\n");
    expect("php", "<?php\n«// if ($a) {\n\n//     b();\n// }\n»c();\n", line,
           "<?php\n«if ($a) {\n\n    b();\n}\n»c();\n");
    expect("css", "a¦ {\n}\n", line, "/* a { */\n}¦\n");
    expect("css", "«/* a { */»\n", line, "«a {»\n");
    expect("html", "<p>¦</p>\n<b></b>\n", line, "<!-- <p></p> -->\n<b></b>¦\n");
    expect("html", "<script>\nlet¦ a;\n</script>\n", line, "<script>\n// let a;\n</scri¦pt>\n");
    expect("twig", "<p>¦</p>\n", line, "{# <p></p> #}\n¦");
    expect("tsx", "const a = (\n    <div>\n        <b¦ />\n    </div>\n);\n", line,
           "const a = (\n    <div>\n        {/* <b /> */}\n    </div>¦\n);\n");
    expect("tsx", "const a = (\n    <div>\n        {/* <b¦ /> */}\n    </div>\n);\n", line,
           "const a = (\n    <div>\n        <b />\n    </div>¦\n);\n");
    expect("", "o¦ne\n", line, "o¦ne\n");
    expect("php", "<?php\nfoo(«$a»);\n", block, "<?php\nfoo(«/* $a */»);\n");
    expect("php", "<?php\nfoo(/* «$a» */);\n", block, "<?php\nfoo(«$a»);\n");
    expect("php", "<?php\nfoo(«/* $a */»);\n", block, "<?php\nfoo(«$a»);\n");
    expect("php", "<?php\nfoo(/* $¦a */);\n", block, "<?php\nfoo($¦a);\n");
    expect("php", "<?php\nfoo(¦);\n", block, "<?php\nfoo(/* ¦ */);\n");
    expect("php", "<?php\n«foo();\n»", block, "<?php\n«/* foo(); */\n»");
    expect("html", "<div>\n    ¦\n</div>\n", line, "<div>\n    <!-- ¦ -->\n</div>\n");
    expect("html", "<!--<p>¦</p>-->\n", line, "<p></p>\n¦");
    // A selection over several lines takes in all of their code.
    const std::string function = "    public function asdf(): string\n    {\n        return 'asdf';\n    }";
    expect("php", "<?php\n    public fun«ction asdf(): string\n    {\n        return 'asdf';\n  »  }\n", block,
           "<?php\n    «/* public function asdf(): string\n    {\n        return 'asdf';\n    } */»\n");
    expect("php", "<?php\n«" + function + "\n»", block,
           "<?php\n«    /* public function asdf(): string\n    {\n        return 'asdf';\n    } */\n»");
    expect("php", "<?php\n«    /* public function asdf(): string\n    {\n        return 'asdf';\n    } */\n»", block,
           "<?php\n«" + function + "\n»");
    expect("php", "<?php\n«\n    a();  \n    b();  \n\n»c();\n", block,
           "<?php\n«\n    /* a();  \n    b(); */  \n\n»c();\n");
    expect("php", "<?php\n«    foo();\n»", block, "<?php\n«    /* foo(); */\n»");
    expect("php", "<?php\nfoo(/* ¦ */);\n", block, "<?php\nfoo(¦);\n");
    expect("php", "<?php\nfoo(/* ¦*/);\n", block, "<?php\nfoo(¦);\n");
    expect("php", "<?php\nfoo(/*$¦a*/);\n", block, "<?php\nfoo($¦a);\n");
    expect("html", "  <p>«a\n  </p»>\n", block, "  «<!-- <p>a\n  </p> -->»\n");
    expect("twig", "{{ ¦ }}\n", block, "{{ {# ¦ #} }}\n");
    // The HTML in a template gets the template's marks, and one of its own can still be taken off.
    expect("twig", "«<p>\n    {{ a }}\n</p>»\n", block, "«{# <p>\n    {{ a }}\n</p> #}»\n");
    expect("twig", "«{# <p>\n    {{ a }}\n</p> #}»\n", block, "«<p>\n    {{ a }}\n</p>»\n");
    expect("twig", "<p>¦</p>\n", block, "<p>{# ¦ #}</p>\n");
    expect("twig", "<!-- <p>¦</p> -->\n", block, "<p>¦</p>\n");
    expect("css", "«a {\n}\n»", block, "«/* a {\n} */\n»");
    expect("tsx", "const a = (\n    <div>\n        «<b />\n        <i />»\n    </div>\n);\n", block,
           "const a = (\n    <div>\n        «{/* <b />\n        <i /> */}»\n    </div>\n);\n");
    expect("tsx", "const a = <p>o«ne\n    two»</p>;\n", block, "«/* const a = <p>one\n    two</p>; */»\n");
}

void testCase() {
    const auto toggle = [](const Editor& editor) { editor.view->toggleCase(); };
    expect("", "«one Two»\n", toggle, "«ONE TWO»\n");
    expect("", "«ONE TWO»\n", toggle, "«one two»\n");
    expect("", "o¦ne two\n", toggle, "«ONE» two\n");
    expect("", "«é ñ ß я σ ş»\n", toggle, "«É Ñ ß Я Σ Ş»\n");
    expect("", "«a\\nb»\n", toggle, "«A\\nB»\n");
}

void testOccurrences() {
    const auto add = [](int times) {
        return [times](const Editor& editor) {
            for (int time = 0; time < times; ++time) {
                editor.view->addNextOccurrence();
            }
        };
    };
    expect("", "one o¦ne ones one\n", add(1), "one «one» ones one\n");
    expect("", "one o¦ne ones one\n", add(2), "one «one» ones «one»\n");
    expect("", "one o¦ne ones one\n", add(5), "«one» «one» ones «one»\n");
    expect("", "one «one» ones one\n", add(1), "one «one» «one»s one\n");
    expect("", "«aa»aaa\n", add(9), "«aa»«aa»a\n");
    const auto addAndRemove = [&](const Editor& editor) {
        add(3)(editor);
        editor.view->removeLastOccurrence();
    };
    expect("", "one o¦ne one\n", addAndRemove, "one «one» «one»\n");
    expect(
        "", "one o¦ne ones one\n", [](const Editor& editor) { editor.view->selectAllOccurrences(); },
        "«one» «one» ones «one»\n");
}

void testCursors() {
    expect(
        "", "«one\ntwo\n»three\n", [](const Editor& editor) { editor.view->addCursorsToLineEnds(); },
        "one¦\ntwo¦\nthree\n");
    const auto rows = [](const std::string& directions) {
        return [directions](const Editor& editor) {
            for (const char direction : directions) {
                editor.view->addCursorOnNextRow(direction == 'u');
            }
        };
    };
    expect("", "one\ntw¦o\nthree\n", rows("dd"), "one\ntw¦o\nth¦ree\n¦");
    expect("", "one\ntw¦o\nthree\n", rows("dud"), "one\ntw¦o\nth¦ree\n");
    expect("", "one\ntw¦o\nthree\n", rows("du"), "one\ntw¦o\nthree\n");
    expect("", "one\nt«w»o\nthree\n", rows("d"), "one\nt«w»o\nt«h»ree\n");
    const auto columns = [](RowPosition from, RowPosition until) {
        return [from, until](const Editor& editor) { editor.view->selectColumns(from, until); };
    };
    expect("", "¦abcd\na\nabcd\n", columns({.row = 0, .x = 8}, {.row = 2, .x = 24}), "a«bc»d\na\na«bc»d\n");
    expect("", "¦abcd\na\nabcd\n", columns({.row = 2, .x = 24}, {.row = 0, .x = 8}), "a‹bc›d\na\na‹bc›d\n");
    expect("", "¦abcd\na\nabcd\n", columns({.row = 0, .x = 16}, {.row = 2, .x = 16}), "ab¦cd\na¦\nab¦cd\n");
    const auto withKeys = [](const Editor& editor) {
        editor.view->setSelectsColumns(true);
        editor.view->move(Motion::Down, true);
        editor.view->move(Motion::Right, true);
        editor.view->move(Motion::Down, true);
    };
    expect("", "a¦bcd\na\nabcd\n", withKeys, "a«b»cd\na\na«b»cd\n");
}

void testBrackets() {
    const auto jump = [](const Editor& editor) { editor.view->moveToMatchingBracket(false); };
    expect("php", "<?php\nfoo¦(')', $a);\n", jump, "<?php\nfoo(')', $a)¦;\n");
    expect("php", "<?php\nfoo(')', $a)¦;\n", jump, "<?php\nfoo¦(')', $a);\n");
    expect("php", "<?php\nfo¦o();\n", jump, "<?php\nfo¦o();\n");
    const Editor editor("php", "<?php\nif ($a) {¦\n    b('}');\n}\n");
    const BracketPair pair = editor.view->bracketsAtCursor();
    check(pair.isFound && pair.second == ByteOffset{28}, "the bracket that closes a block");
}

void testPasting() {
    const auto paste = [](const std::string& text, bool isWholeLines) {
        return [text, isWholeLines](const Editor& editor) { editor.view->paste(text, isWholeLines); };
    };
    expect("php", "<?php\nif ($a) {\n    ¦\n}\n", paste("        b();\n        c();", false),
           "<?php\nif ($a) {\n    b();\n    c();¦\n}\n");
    expect("php", "<?php\nif ($a) {\n¦\n}\n", paste("b([\n            1,\n        ]);", false),
           "<?php\nif ($a) {\n    b([\n        1,\n    ]);¦\n}\n");
    expect("", "    ¦\n", paste("a\nb", false), "    a\nb¦\n");
    expect("php", "<?php\n    fo¦o();\n", paste("    bar();\n", true), "<?php\n    bar();\n¦    foo();\n");
    expect(
        "", "one\ntw¦o\n",
        [](const Editor& editor) {
            const std::string text = editor.view->copiedText();
            check(text == "two\n" && editor.view->copiesWholeLines(), "a line is copied when nothing is selected");
            editor.view->cut();
            editor.view->paste(text, true);
        },
        "one\ntwo\n¦");
    expect("", "«a» «b»\n", [](const Editor& editor) { editor.view->paste("1\n2", false); }, "1¦ 2¦\n");
}

void testAccents() {
    expect(
        "", "e¦ x e¦\n", [](const Editor& editor) { editor.view->replaceTyped({.start = {4}, .end = {5}}, "é"); },
        "é¦ x é¦\n");
}

void testUndoGroups() {
    const Editor editor("javascript", "¦\n");
    editor.type("foo('a').b");
    editor.view->undo();
    check(editor.marked() == "¦\n", "a run of typing is one step, with the brackets it brought along");
    editor.view->redo();
    check(editor.marked() == "foo('a').b¦\n", "and redone as one");
    editor.type("\nc");
    editor.view->undo();
    check(editor.document->string() == "foo('a').b\n\n", "a new line starts another");
    editor.view->undo();
    editor.type("\b\b");
    editor.view->undo();
    check(editor.marked() == "foo('a').b¦\n", "deleting is a step of its own");
}

void testSaving() {
    const auto save = [](const SaveRules& rules) {
        return [rules](const Editor& editor) { editor.document->prepareToSave(rules); };
    };
    expect("", "one  ¦\n\t\ntwo\t ", save({.trimsLineEnds = true, .endsWithNewline = true}), "one¦\n\ntwo\n");
    expect("", "one \r\n¦", save({.trimsLineEnds = true, .endsWithNewline = true}), "one\r\n¦");
    expect("", "¦", save({.trimsLineEnds = true, .endsWithNewline = true}), "¦");
    expect("", "a\r\nb¦\n", save({.convertsLineEndings = true, .lineEnding = LineEnding::Lf}), "a\nb¦\n");
    expect("php", "<?php\n$a = 'one \ntwo'; ¦\n", save({.trimsLineEnds = true}), "<?php\n$a = 'one \ntwo';¦\n");
    const Editor scanned("", "one  \r\ntwo ¦\n");
    const SaveRules rules{.trimsLineEnds = true, .convertsLineEndings = true};
    const SaveScan scan = SaveScan::of(scanned.document->text(), rules);
    scanned.type("!");
    check(!scanned.document->prepareToSave(scan) && scanned.marked() == "one  \r\ntwo !¦\n",
          "an old scan does nothing");
    check(scanned.document->prepareToSave(SaveScan::of(scanned.document->text(), rules)) &&
              scanned.marked() == "one\ntwo !¦\n",
          "a new one does all of it");
    const Editor editor("", "one¦\n");
    editor.type("  ");
    editor.document->prepareToSave({.trimsLineEnds = true});
    check(editor.document->string() == "one\n", "spaces are trimmed");
    editor.type("!");
    editor.view->undo();
    check(editor.document->string() == "one\n", "typing after a save is a step of its own");
    editor.view->undo();
    check(editor.marked() == "one¦\n" && !editor.document->canUndo(), "what saving did goes with the edit before it");
}

// Every command, at random, on code that's often broken. Whatever they do, what's sent on makes the same text, and
// undo brings back every byte.
void testCommandsAtRandom() {
    static constexpr std::array<const char*, 30> kPieces = {"{",      "}",
                                                            "(",      ")",
                                                            "[",      "]",
                                                            "\n",     "\n",
                                                            "    ",   "\t",
                                                            "'",      "\"",
                                                            "`",      "// ",
                                                            "/* ",    " */",
                                                            "if ",    "case 1:",
                                                            "else",   "$a",
                                                            "日本",   "<div>",
                                                            "</div>", ";",
                                                            "\r\n",   "👩‍👩‍👧",
                                                            "->",     "<a",
                                                            "- ",     "="};
    static constexpr std::array<const char*, 9> kLanguages = {"markdown", "php",  "javascript", "python", "html",
                                                              "tsx",      "twig", "bash",       ""};
    const std::vector<std::function<void(DocumentView&)>> commands = {
        [](DocumentView& view) { view.typeText("("); },
        [](DocumentView& view) { view.typeText("}"); },
        [](DocumentView& view) { view.typeText("'"); },
        [](DocumentView& view) { view.typeText("e"); },
        [](DocumentView& view) { view.typeText(">"); },
        [](DocumentView& view) { view.typeText("/"); },
        [](DocumentView& view) { view.insertNewline(); },
        [](DocumentView& view) { view.insertParagraph(); },
        [](DocumentView& view) { view.insertLineBreak(); },
        [](DocumentView& view) { view.indentItems(); },
        [](DocumentView& view) { view.outdentItems(); },
        [](DocumentView& view) { view.removeBlockMark(view.primarySelection().head); },
        [](DocumentView& view) { view.splitLine(); },
        [](DocumentView& view) { view.startNewLine(true); },
        [](DocumentView& view) { view.removeBackward(); },
        [](DocumentView& view) { view.duplicate(); },
        [](DocumentView& view) { view.removeLines(); },
        [](DocumentView& view) { view.moveLines(true); },
        [](DocumentView& view) { view.moveLines(false); },
        [](DocumentView& view) { view.joinLines(); },
        [](DocumentView& view) { view.insertIndent(); },
        [](DocumentView& view) { view.outdentLines(); },
        [](DocumentView& view) { view.autoIndentLines(); },
        [](DocumentView& view) { view.toggleLineComment(); },
        [](DocumentView& view) { view.toggleBlockComment(); },
        [](DocumentView& view) { view.toggleCase(); },
        [](DocumentView& view) { view.addNextOccurrence(); },
        [](DocumentView& view) { view.addCursorOnNextRow(false); },
        [](DocumentView& view) { view.moveToMatchingBracket(true); },
        [](DocumentView& view) { view.paste("a {\n  b\n}", false); },
        [](DocumentView& view) { view.paste(view.copiedText(), view.copiesWholeLines()); },
    };
    for (unsigned seed = 0; seed < 120; ++seed) {
        std::mt19937 random(seed);
        std::string text;
        for (unsigned piece = 0; piece < 60; ++piece) {
            text += kPieces.at(random() % kPieces.size());
        }
        const Editor editor(kLanguages.at(seed % kLanguages.size()), text);
        std::string shared = text;
        for (int step = 0; step < 40; ++step) {
            const auto length = static_cast<unsigned>(editor.document->string().size());
            const auto place = [&] {
                const std::string current = editor.document->string();
                return byteOffset(characterStart(current, random() % (length + 1)));
            };
            if (step % 3 == 0) {
                const ByteOffset anchor = place();
                editor.view->setSelection(anchor, random() % 2 == 0 ? anchor : place());
            }
            if (step % 5 == 0) {
                editor.view->addCursor(place());
            }
            const std::size_t command = random() % commands.size();
            const std::string before = editor.marked();
            commands.at(command)(*editor.view);
            if (step % 11 == 10) {
                editor.document->prepareToSave({.trimsLineEnds = true, .endsWithNewline = true});
            }
            for (std::int32_t index = 0; index < editor.document->pendingChangeCount(); ++index) {
                const TextChange change = editor.document->pendingChange(index);
                shared.replace(static_cast<std::size_t>(change.range.start.value),
                               static_cast<std::size_t>(change.range.length()), change.text);
            }
            editor.document->clearPendingChanges();
            const std::string current = editor.document->string();
            check(shared == current, "what's sent on makes the same text");
            for (std::int32_t index = 0; index < editor.view->selectionCount(); ++index) {
                const SelectionSpan span = editor.view->selection(index);
                for (const ByteOffset offset : {span.anchor, span.head}) {
                    const auto byte = static_cast<std::size_t>(offset.value);
                    check(offset >= ByteOffset{0} && byte <= current.size() && characterStart(current, byte) == byte,
                          "cursors stay between characters after command " + std::to_string(command) + " in\n" +
                              before);
                }
            }
        }
        const std::string edited = editor.document->string();
        while (editor.document->canUndo()) {
            editor.view->undo();
        }
        check(editor.document->string() == text, "undone to the last byte");
        while (editor.document->canRedo()) {
            editor.view->redo();
        }
        check(editor.document->string() == edited, "and redone");
    }
}

} // namespace

void testEditing() {
    testTypingPairs();
    testClosingTags();
    testTypingAtSeveralCursors();
    testSurrounding();
    testNewlines();
    testMarkdownPreviewKeys();
    testMarkdownItems();
    testTypingTasks();
    testTakingMarksOff();
    testRemovingBackward();
    testLines();
    testIndenting();
    testComments();
    testCase();
    testOccurrences();
    testCursors();
    testBrackets();
    testPasting();
    testAccents();
    testUndoGroups();
    testSaving();
    testCommandsAtRandom();
}

} // namespace transom::checks
