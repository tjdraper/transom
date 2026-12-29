#include "SampleChecks.h"

#include "../../src/Highlighting/Grammar.h"
#include "../../src/Highlighting/SyntaxTree.h"
#include "../../src/Languages/LanguageTable.h"
#include "TransomCore/Characters.h"
#include "TransomCore/Document.h"
#include "TransomCore/DocumentView.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <future>
#include <iterator>
#include <memory>
#include <random>
#include <span>
#include <string_view>
#include <vector>

namespace transom::samples {

namespace {

// One for each style, in order. `Languages/README.md` lists them.
constexpr std::string_view kLetters = " ksecnCTfvpmo.<aN@HLib`";

struct Release {
    void operator()(Document* document) const { transomReleaseDocument(document); }
    void operator()(DocumentView* view) const { transomReleaseDocumentView(view); }
    void operator()(ParseJob* job) const { transomReleaseParseJob(job); }
};
using OwnedDocument = std::unique_ptr<Document, Release>;
using OwnedView = std::unique_ptr<DocumentView, Release>;

std::filesystem::path languagesFolder() {
    return std::filesystem::path(__FILE__).parent_path() / "../../../Languages";
}

std::string contents(const std::filesystem::path& path) {
    std::ifstream file(path, std::ios::binary);
    return {std::istreambuf_iterator<char>(file), {}};
}

// The one file named `sample` that isn't what's expected of it.
std::filesystem::path sampleIn(const std::filesystem::path& folder) {
    for (const auto& entry : std::filesystem::directory_iterator(folder)) {
        const std::string name = entry.path().filename().string();
        if (name.starts_with("sample") && name != "sample.expected") {
            return entry.path();
        }
    }
    return {};
}

void finishParsing(Document& document) {
    static_cast<void>(document.styles({0}));
    while (document.needsParseJob()) {
        const std::unique_ptr<ParseJob, Release> job(document.startParseJob());
        job->run();
        document.finishParseJob(job.get());
        static_cast<void>(document.styles({0}));
    }
}

std::string description(Document& document) {
    finishParsing(document);
    std::string result;
    std::string folds;
    for (LineIndex line; line.value < document.lines(); line = line + 1) {
        const std::string text = document.text().string({.start = document.startOf(line), .end = document.endOf(line)});
        const std::vector<StyleSpan> spans = document.styles(line);
        std::string marks;
        auto span = spans.begin();
        for (std::int64_t byte = 0; byte < std::ssize(text);) {
            while (span != spans.end() && span->start + span->length <= byte) {
                ++span;
            }
            const bool isStyled = span != spans.end() && span->start <= byte;
            const bool isTab = text[static_cast<std::size_t>(byte)] == '\t';
            marks += isTab ? '\t' : kLetters[isStyled ? static_cast<std::size_t>(span->style) : 0];
            byte += decodeUtf8(text.data() + byte, std::ssize(text) - byte).bytes;
        }
        marks.erase(marks.find_last_not_of(" \t") + 1);
        result += (text.empty() ? "|" : "| " + text) + "\n" + (marks.empty() ? "" : "  " + marks + "\n");
        if (const std::optional<LineIndex> end = document.foldEnd(line)) {
            folds += " " + std::to_string(line.value + 1) + "-" + std::to_string(end->value + 1);
        }
    }
    result += "Folds:" + folds + "\n";
    if (const LanguageInfo* info = document.language().info()) {
        SyntaxTree tree(info->grammar);
        while (!tree.update(document.text(), std::nullopt)) {
        }
        for (const std::string& grammar : tree.grammarsWithErrors()) {
            result += "Not all of it could be read as " + grammar + "\n";
        }
    }
    return result;
}

struct Opened {
    OwnedDocument document;
    OwnedView view;
};

Opened open(const std::filesystem::path& path) {
    OwnedDocument document(Document::create());
    OwnedView view(DocumentView::create(document.get()));
    document->setText(contents(path));
    document->readFormat();
    document->highlight(Language::ofFile(path.filename().string(), document->firstLine()));
    return {.document = std::move(document), .view = std::move(view)};
}

struct Sample {
    std::string language;
    std::filesystem::path file;
    std::filesystem::path expected;
};

std::vector<Sample> samples(const std::string& only) {
    std::vector<Sample> found;
    for (const LanguageInfo& language : languageTable()) {
        if (only.empty() || only == language.id) {
            const std::filesystem::path folder = languagesFolder() / language.id;
            found.push_back({.language = std::string(language.id),
                             .file = sampleIn(folder),
                             .expected = folder / "sample.expected"});
        }
    }
    return found;
}

int fail(const std::string& language, const std::string& what) {
    std::fprintf(stderr, "FAILED %s: %s\n", language.c_str(), what.c_str());
    return 1;
}

int compare(const Sample& sample, Document& document, const std::string& when) {
    const std::string expected = contents(sample.expected);
    const std::string actual = description(document);
    if (actual == expected) {
        return 0;
    }
    const auto [left, right] = std::ranges::mismatch(expected, actual);
    const auto line = std::count(expected.begin(), left, '\n');
    const std::filesystem::path written =
        std::filesystem::temp_directory_path() / ("transom-" + sample.language + ".actual");
    std::ofstream(written, std::ios::binary) << actual;
    return fail(sample.language, "line " + std::to_string(line + 1) + " of " + sample.expected.string() +
                                     " isn't what it was highlighted as " + when + ", in " + written.string());
}

int checkEditsOf(const Sample& sample) {
    constexpr int kRounds = 12;
    constexpr int kEditsEachRound = 8;
    constexpr std::array<std::string_view, 12> kTyped = {"a", " ", "\n", "(", ")", "{", "}", "\"", "'", "/*", "<", "é"};
    if (sample.file.empty()) {
        return 0;
    }
    int failures = 0;
    const Opened opened = open(sample.file);
    Document& document = *opened.document;
    DocumentView& view = *opened.view;
    finishParsing(document);
    const std::string original = document.string();
    // The same edits on every run, so a failure can be found again.
    std::mt19937 random(1); // NOLINT(bugprone-random-generator-seed)
    for (int round = 0; round < kRounds; ++round) {
        for (int step = 0; step < kEditsEachRound; ++step) {
            const auto length = static_cast<unsigned>(document.text().byteCount());
            ByteOffset start{static_cast<std::int64_t>(random() % (length + 1))};
            ByteOffset end{std::min<std::int64_t>(start.value + (random() % 12), length)};
            start = previousCharacterBoundary(document.text(), start);
            end = std::max(start, previousCharacterBoundary(document.text(), end));
            view.replace({.start = start, .end = end}, std::string(kTyped.at(random() % kTyped.size())));
            const auto line = static_cast<double>(document.lineOf(start).value);
            view.layoutViewport(line, 40, 0, 1000);
            finishParsing(document);
            view.layoutViewport(line, 40, 0, 1000);
        }
        while (document.canUndo()) {
            view.undo();
            view.layoutViewport(0, 40, 0, 1000);
        }
    }
    if (document.string() != original) {
        failures += fail(sample.language, "undoing every edit didn't bring its text back");
    }
    failures += compare(sample, document, "after edits that were undone");
    return failures;
}

} // namespace

int check(const std::string& only) {
    int failures = 0;
    std::int32_t index = 0;
    for (const GrammarSource& source : grammarSources()) {
        for (const std::string& problem : Grammar::get(index).problems()) {
            failures += fail(std::string(source.id), problem);
        }
        ++index;
    }
    for (const Sample& sample : samples(only)) {
        if (sample.file.empty()) {
            failures += fail(sample.language, "it has no sample file");
            continue;
        }
        const Opened opened = open(sample.file);
        const LanguageInfo* info = opened.document->language().info();
        if (info == nullptr || info->id != sample.language) {
            failures += fail(sample.language, "its sample file is taken for another language");
        }
        failures += compare(sample, *opened.document, "when opened");
    }
    return failures;
}

int checkEdits(const std::string& only) {
    std::vector<std::future<int>> checks;
    for (const Sample& sample : samples(only)) {
        checks.push_back(std::async(std::launch::async, checkEditsOf, sample));
    }
    int failures = 0;
    for (std::future<int>& check : checks) {
        failures += check.get();
    }
    return failures;
}

void update(const std::string& only) {
    for (const Sample& sample : samples(only)) {
        if (!sample.file.empty()) {
            std::ofstream(sample.expected, std::ios::binary) << description(*open(sample.file).document);
        }
    }
}

std::string described(const std::string& path) {
    return description(*open(path).document);
}

} // namespace transom::samples
