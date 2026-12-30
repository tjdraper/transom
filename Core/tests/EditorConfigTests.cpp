#include "Checks.h"
#include "TransomCore/EditorConfig.h"

#include <string>

namespace transom::checks {

namespace {

void testPatterns() {
    const auto covers = [](const std::string& pattern, const std::string& path) {
        check(editorConfigMatches(pattern, path), pattern + " covers " + path);
    };
    const auto leaves = [](const std::string& pattern, const std::string& path) {
        check(!editorConfigMatches(pattern, path), pattern + " leaves out " + path);
    };
    covers("*", "a.php");
    covers("*", "b/.env");
    covers("*.php", "a/b/c.php");
    leaves("*.php", "a.phpt");
    covers("*.{js,ts}", "a/b.ts");
    leaves("*.{js,ts}", "b.tsx");
    covers("{package,composer}.json", "a/composer.json");
    covers("*.{y{a,}ml,json}", "a.yml");
    covers("*.{y{a,}ml,json}", "a.yaml");
    covers("{one}.txt", "{one}.txt");
    leaves("{one}.txt", "one.txt");
    covers("{a,b.txt", "{a,b.txt");
    covers("a/*.txt", "a/b.txt");
    leaves("a/*.txt", "a/b/c.txt");
    leaves("a/*.txt", "b/a/c.txt");
    covers("/a.txt", "a.txt");
    leaves("/a.txt", "b/a.txt");
    covers("a/**.txt", "a/b/c.txt");
    covers("a/**/c.txt", "a/c.txt");
    covers("a/**/c.txt", "a/b/b/c.txt");
    leaves("a/**/c.txt", "a/bc.txt");
    covers("**/a/*.txt", "b/a/c.txt");
    covers("a?.txt", "aé.txt");
    leaves("a?.txt", "a.txt");
    covers("[ab].txt", "b.txt");
    covers("[a-c]é.txt", "bé.txt");
    leaves("[!ab].txt", "b.txt");
    covers("[!ab].txt", "c.txt");
    covers("[ab.txt", "[ab.txt");
    covers("a{1..12}.txt", "a7.txt");
    covers("a{-3..3}.txt", "a-2.txt");
    leaves("a{1..12}.txt", "a13.txt");
    leaves("a{1..12}.txt", "ab.txt");
    covers("a\\*.txt", "a*.txt");
    leaves("a\\*.txt", "ab.txt");
    // Made to be slow. It only has to come back.
    static_cast<void>(editorConfigMatches(std::string(40, '*') + "{a*,*b*}{c*,*d*}{*e,*f*}*x", std::string(200, 'a')));
}

void testSettings() {
    EditorConfig config;
    config.addFile("/home/sam/shop/web/.editorconfig", "[*.js]\nindent_size = 2\n\n[*.min.js]\nindent_size = unset\n");
    config.addFile("/home/sam/shop/.editorconfig",
                   "\xEF\xBB\xBF; ours\nroot = TRUE\r\n[*]\r\nIndent_Style = space\r\n"
                   "indent_size = 4\r\nend_of_line = crlf\r\ncharset = latin1\r\n"
                   "trim_trailing_whitespace = true\r\ninsert_final_newline = true # always\r\n"
                   "[*.md]\r\ntrim_trailing_whitespace = false\r\n[Makefile]\r\nindent_style = tab\r\n"
                   "tab_width = 8\r\nindent_size = tab\r\n[*.go]\r\nindent_style = tab\r\n");
    config.addFile("/home/sam/.editorconfig", "[*]\nindent_size = 7\nmax_line_length = 80\n");

    const Indentation found{.usesTabs = true, .columns = 3, .tabColumns = 3};
    const EditorConfigSettings php = config.settings("/home/sam/shop/a.php");
    check(php.indentation(found) == Indentation{.usesTabs = false, .columns = 4, .tabColumns = 4}, "four spaces");
    check(php.hasLineEnding() && php.lineEnding(LineEnding::Lf) == LineEnding::CrLf, "Windows line endings");
    check(php.encoding() == "latin-1", "the encoding as the protocol has it");
    const SaveRules rules = php.saveRules();
    check(rules.trimsLineEnds && rules.endsWithNewline && rules.convertsLineEndings, "what saving does");
    check(config.settings("/home/sam/shop/web/a.js").indentation(found).columns == 2, "the nearest file wins");
    check(config.settings("/home/sam/shop/web/a.min.js").indentation(found).columns == 3,
          "unset leaves what was found");
    check(!config.settings("/home/sam/shop/a.md").saveRules().trimsLineEnds, "a later section wins");
    check(config.settings("/home/sam/shop/Makefile").indentation(found) ==
              Indentation{.usesTabs = true, .columns = 8, .tabColumns = 8},
          "tabs, and how wide they are");
    check(config.settings("/home/sam/shop/a.go").indentation(found) ==
              Indentation{.usesTabs = true, .columns = 4, .tabColumns = 4},
          "tabs as wide as the size that every file has");

    check(php.maxLineLength(120) == 120, "a file above the root one doesn't count");
    EditorConfig lengths;
    lengths.addFile("/a/.editorconfig", "[*]\nmax_line_length = 80\n[*.md]\nmax_line_length = off\n"
                                        "[*.x]\nmax_line_length = wide\n");
    check(lengths.settings("/a/b.php").maxLineLength(120) == 80, "how long a line should be");
    check(lengths.settings("/a/b.md").maxLineLength(120) == 0, "as long as it likes");
    check(lengths.settings("/a/b.x").maxLineLength(120) == 120, "a length that isn't one");

    const auto encoded = [&](const std::string& text, const std::string& current) {
        Document* document = Document::create();
        document->setText(text);
        const std::string encoding = php.encodingToSaveIn(document->text(), current);
        transomReleaseDocument(document);
        return encoding;
    };
    check(encoded("é", "utf-8") == "latin-1", "a file is saved in the encoding it should have");
    check(encoded("日本", "utf-8").empty(), "unless that can't hold its text");
    check(encoded("e", "utf-8").empty() && encoded("e", "utf-8-bom") == "latin-1", "or it's the same either way");

    const EditorConfigSettings none = EditorConfig().settings("/home/sam/a.php");
    check(none.indentation(found) == found && !none.hasLineEnding() && none.encoding().empty(), "without any files");
    EditorConfig wrong;
    wrong.addFile(
        "/a/.editorconfig",
        "[*]\nindent_size = 0\ntab_width = 9999999999999999999\nindent_style = both\n[*.x\nend_of_line = cr\n");
    check(wrong.settings("/a/b.x").indentation(found) == found && !wrong.settings("/a/b.x").hasLineEnding(),
          "values that aren't ones");
}

} // namespace

void testEditorConfig() {
    testPatterns();
    testSettings();
}

} // namespace transom::checks
