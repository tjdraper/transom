#include "Checks.h"
#include "TransomCore/Document.h"
#include "TransomCore/DocumentView.h"
#include "TransomCore/Language.h"

#include <algorithm>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace transom::checks {

namespace {

struct Release {
    void operator()(Document* document) const { transomReleaseDocument(document); }
    void operator()(DocumentView* view) const { transomReleaseDocumentView(view); }
    void operator()(ParseJob* job) const { transomReleaseParseJob(job); }
};
using OwnedDocument = std::unique_ptr<Document, Release>;
using OwnedView = std::unique_ptr<DocumentView, Release>;
using OwnedJob = std::unique_ptr<ParseJob, Release>;

struct Opened {
    OwnedDocument document;
    OwnedView view;
};

void layOut(Opened& opened) {
    opened.view->layoutViewport(0, 50, 0, 1000);
}

void parse(Opened& opened) {
    layOut(opened);
    while (opened.document->needsParseJob()) {
        const OwnedJob job(opened.document->startParseJob());
        job->run();
        opened.document->finishParseJob(job.get());
        layOut(opened);
    }
}

Opened open(const std::string& name, std::string text) {
    Opened opened{.document = OwnedDocument(Document::create()), .view = {}};
    opened.view.reset(DocumentView::create(opened.document.get()));
    opened.document->setText(std::move(text));
    opened.document->readFormat();
    opened.document->highlight(Language::ofFile(name, opened.document->firstLine()));
    parse(opened);
    return opened;
}

// The style of the first place `text` is found.
StyleId styleOf(Document& document, std::string_view text) {
    const std::size_t found = document.string().find(text);
    if (found == std::string::npos) {
        return StyleId::Plain;
    }
    const ByteOffset offset = byteOffset(found);
    const LineIndex line = document.lineOf(offset);
    const std::int64_t inLine = offset - document.startOf(line);
    for (const StyleSpan& span : document.styles(line)) {
        if (span.start <= inLine && inLine < span.start + span.length) {
            return span.style;
        }
    }
    return StyleId::Plain;
}

bool hasStyles(const DocumentView& view) {
    for (std::int32_t index = 0; index < view.fragmentCount(); ++index) {
        if (view.fragment(index).styleCount > 0) {
            return true;
        }
    }
    return false;
}

void testFilesTellTheirLanguage() {
    const auto name = [](const std::string& file, const std::string& line = "") {
        return Language::ofFile(file, line).name();
    };
    check(name("a.php") == "PHP", "a file's extension");
    check(name("A.PHP") == "PHP", "an extension in capitals");
    check(name("view.html.php") == "PHP", "the last of two extensions");
    check(name("header.inc") == "PHP", "PHP that's included");
    check(name("phpunit.xml.dist") == "XML" && name("config.php.example") == "PHP", "a file to copy");
    check(name("composer.lock.dist") == "JSON" && name("default.template").empty(), "a file to copy, by its name");
    check(name("Package.resolved") == "JSON", "a whole name");
    check(name("notes").empty(), "a file that says nothing");
    check(name("a.unknown", "#!/usr/bin/php") == "PHP", "an extension nobody knows");
    check(name("build", "#!/usr/bin/env node") == "JavaScript", "a program found by env");
    check(name("build", "#!/usr/bin/env -S LEVEL=1 php8.4 -d x") == "PHP", "a program with settings and a version");
    check(name("build", "#!/usr/bin/env luajit") == "Lua" && name("build", "#!/usr/bin/lua5.4") == "Lua",
          "a program that runs Lua");
    check(name("build", "#!/opt/bin/node\r") == "JavaScript", "a program in a file with Windows line endings");
    check(name("build", "#!").empty(), "a first line with no program");
    check(name("a.ts", "#!/usr/bin/env php") == "TypeScript", "a name counts before a program");
    check(Language::withId("tsx").name() == "TSX", "a language by its folder's name");
    check(Language::withId("").isPlainText(), "plain text by its name");
}

void testLanguagesInsideOthers() {
    Opened opened = open("a.php", "<p class='x'><?php\n$a = 1; ?></p>\n<script>\nconst b = 'c';\n</script>\n"
                                  "<?php $sql = <<<SQL\n    SELECT id FROM orders\n    SQL;\n");
    Document& document = *opened.document;
    check(styleOf(document, "p class") == StyleId::Tag, "HTML around PHP");
    check(styleOf(document, "$a") == StyleId::Variable, "PHP");
    check(styleOf(document, "const") == StyleId::Keyword, "JavaScript in the HTML around PHP");
    check(styleOf(document, "SELECT") == StyleId::Keyword, "SQL in a heredoc");

    // Each edit is in a language of its own, and has to be seen by the ones inside it and around it.
    const auto edit = [&](std::string_view old, const std::string& replacement) {
        const ByteOffset start = byteOffset(document.string().find(old));
        opened.view->replace({.start = start, .end = start + std::ssize(old)}, replacement);
        parse(opened);
    };
    edit("<script>", "<style>");
    edit("</script>", "</style>");
    check(styleOf(document, "const") != StyleId::Keyword, "a script that became a style sheet");
    opened.view->undo();
    opened.view->undo();
    parse(opened);
    check(styleOf(document, "const") == StyleId::Keyword, "a script that was a style sheet for a moment");
    edit("<<<SQL", "<<<TXT");
    edit("    SQL;", "    TXT;");
    check(styleOf(document, "SELECT") == StyleId::String, "a heredoc that's no longer SQL");
}

void testAMarkBeforeAStringCounts() {
    Opened opened = open("a.php", "<?php\nf(/** @lang SQL */ 'SELECT 1');\n");
    check(styleOf(*opened.document, "SELECT") == StyleId::Keyword, "a string marked as SQL");
    const ByteOffset mark = byteOffset(opened.document->string().find("@lang"));
    opened.view->replace({.start = mark, .end = mark + 5}, "nothing");
    parse(opened);
    check(styleOf(*opened.document, "SELECT") == StyleId::String, "a string that's no longer marked");

    const Opened shell = open("a.bash", "mysql <<'SQL'\nSELECT 1;\nSQL\n");
    check(styleOf(*shell.document, "SELECT") == StyleId::Keyword, "a heredoc whose marker is in quotes");
}

void testLua() {
    const Opened markdown = open("a.md", "one\n\n```lua\nlocal a = 'b'\n```\n");
    check(styleOf(*markdown.document, "local") == StyleId::Keyword, "Lua in a Markdown code block");

    const Opened quoted = open("a.lua", "local a = '--[[ b'\nlocal c = 1\n");
    check(styleOf(*quoted.document, "--[[") == StyleId::String, "a comment's marks at the start of a string");
    check(styleOf(*quoted.document, "1") == StyleId::Number, "what comes after them");
}

void testStylesReachEveryView() {
    Opened opened = open("a.php", "<?php\n// 日本 👩‍👩‍👧\n$name = 'x'; // */\n");
    const OwnedView other(DocumentView::create(opened.document.get()));
    other->layoutViewport(0, 50, 0, 1000);
    const Fragment comment = other->fragment(1);
    check(comment.styleCount == 1 && comment.styles[0].style == StyleId::Comment &&
              comment.styles[0].length == comment.textLength,
          "a span counts in UTF-16 units");

    const std::uint64_t before = other->fragment(2).key;
    opened.view->setSelection({6}, {6});
    opened.view->insertText("/* ");
    parse(opened);
    other->layoutViewport(0, 50, 0, 1000);
    check(other->fragment(2).styleCount == 1 && other->fragment(2).styles[0].style == StyleId::Comment,
          "a comment that was opened above");
    check(other->fragment(2).key != before, "the same text in other colors isn't drawn the same");
}

void testEditsDuringAJobAreKept() {
    std::string text = "<?php\n";
    for (int line = 0; line < 20000; ++line) {
        text += "$name = array_map(fn (int $n): int => $n ** 2, [1, 2, 3]); // comment\n";
    }
    Opened opened{.document = OwnedDocument(Document::create()), .view = {}};
    opened.view.reset(DocumentView::create(opened.document.get()));
    opened.document->setText(text);
    opened.document->highlight(Language::ofFile("a.php", ""));
    layOut(opened);
    check(opened.document->needsParseJob(), "a large file is parsed in the background");
    const OwnedJob job(opened.document->startParseJob());
    check(!opened.document->needsParseJob(), "one job at a time");
    opened.view->replace({.start = {6}, .end = {6}}, "\n/* one\n*/ ");
    layOut(opened);
    job->run();
    opened.document->finishParseJob(job.get());
    parse(opened);
    check(styleOf(*opened.document, "/* one") == StyleId::Comment, "what was typed during a job");
    check(styleOf(*opened.document, "$name") == StyleId::Variable, "what comes after it");

    opened.document->setText("<?php $b;");
    opened.document->finishParseJob(job.get());
    opened.document->highlight(Language::ofFile("a.php", ""));
    parse(opened);
    check(styleOf(*opened.document, "$b") == StyleId::Variable, "a job for a text that's gone");
}

void testFilesTooLargeAreLeftPlain() {
    const std::string line = "<?php $a = 1; ";
    std::string minified;
    while (minified.size() < 40000) {
        minified += "$a = 1; ";
    }
    const Opened tooLong = open("a.php", line + minified);
    check(!hasStyles(*tooLong.view), "a file with a very long line");

    Opened opened = open("a.php", line);
    check(hasStyles(*opened.view), "a short file");
    opened.view->setSelection({14}, {14});
    opened.view->paste(minified, false);
    parse(opened);
    check(!hasStyles(*opened.view), "a very long line that was pasted");
    opened.view->undo();
    parse(opened);
    check(hasStyles(*opened.view), "and taken out again");
}

} // namespace

void testHighlighting() {
    testFilesTellTheirLanguage();
    testLanguagesInsideOthers();
    testAMarkBeforeAStringCounts();
    testLua();
    testStylesReachEveryView();
    testEditsDuringAJobAreKept();
    testFilesTooLargeAreLeftPlain();
}

} // namespace transom::checks
