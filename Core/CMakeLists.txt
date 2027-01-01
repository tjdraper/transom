cmake_minimum_required(VERSION 3.28)
project(TransomCore LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
# Nothing here uses C++ modules, and GCC's flags for finding them make clang-tidy fail.
set(CMAKE_CXX_SCAN_FOR_MODULES OFF)

include(cmake/Strict.cmake)
find_package(Threads REQUIRED)

add_subdirectory(../Grammars Grammars)
add_subdirectory(../RE2 RE2)

add_library(TransomCore STATIC
    src/ArrivingText.cpp
    src/Characters.cpp
    src/Comparing/ConflictComparison.cpp
    src/Comparing/LineChanges.cpp
    src/Comparing/LineComparison.cpp
    src/Document.cpp
    src/DocumentViewComments.cpp
    src/DocumentViewComparing.cpp
    src/DocumentViewEditing.cpp
    src/DocumentViewFinding.cpp
    src/DocumentViewFolding.cpp
    src/DocumentViewLayout.cpp
    src/DocumentViewLines.cpp
    src/DocumentViewMarkdown.cpp
    src/DocumentViewOccurrences.cpp
    src/DocumentViewSelections.cpp
    src/DocumentViewTyping.cpp
    src/EditorConfig.cpp
    src/Editing/Indenter.cpp
    src/Editing/MarkdownBlockFormat.cpp
    src/Editing/MarkdownBlockFormatLists.cpp
    src/Editing/MarkdownBlockFormatQuotes.cpp
    src/Editing/MarkdownBlocks.cpp
    src/Editing/MarkdownCode.cpp
    src/Editing/MarkdownEdits.cpp
    src/Editing/MarkdownQuotes.cpp
    src/Editing/MarkdownShapes.cpp
    src/Editing/MarkdownSpans.cpp
    src/Editing/MarkdownSpansLinks.cpp
    src/Editing/MarkdownTables.cpp
    src/Editing/MarkdownText.cpp
    src/Editing/MarkdownWritten.cpp
    src/Editing/Surroundings.cpp
    src/Editing/YamlLists.cpp
    src/Finding/MatchList.cpp
    src/Finding/NameQuery.cpp
    src/Finding/SearchPattern.cpp
    src/Folding/FoldedLines.cpp
    src/Highlighting/Grammar.cpp
    src/Highlighting/Highlighter.cpp
    src/Highlighting/ParseJob.cpp
    src/Highlighting/Query.cpp
    src/Highlighting/StyleNames.cpp
    src/Highlighting/SyntaxTree.cpp
    src/Languages/Language.cpp
    src/Languages/LanguageTable.cpp
    src/LineTable.cpp
    src/Markdown/BlockReader.cpp
    src/Markdown/ContainerPlace.cpp
    src/Markdown/Elements.cpp
    src/Markdown/Entities.cpp
    src/Markdown/HtmlTags.cpp
    src/Markdown/InlineReader.cpp
    src/Markdown/Letters.cpp
    src/Markdown/Links.cpp
    src/Markdown/MappedText.cpp
    src/Markdown/MarkdownPreview.cpp
    src/Markdown/PreviewBuilder.cpp
    src/Markdown/PreviewCovering.cpp
    src/Markdown/TableRow.cpp
    src/Markdown/Tree.cpp
    src/Markdown/TypingPlace.cpp
    src/Markdown/WrittenBlocks.cpp
    src/Rope.cpp
    src/RopeArriving.cpp
    src/RopeComparing.cpp
    src/RowLayout.cpp
    src/Themes/Theme.cpp
)
target_include_directories(TransomCore PUBLIC include)
target_link_libraries(TransomCore PUBLIC Threads::Threads PRIVATE TransomGrammars TransomRE2)
target_include_directories(TransomCore PRIVATE src)
transom_strict(TransomCore)

enable_testing()
add_executable(CoreTests tests/ArrivingTests.cpp tests/Checks.cpp tests/ComparingTests.cpp tests/ConflictTests.cpp tests/CoreTests.cpp tests/DocumentTests.cpp tests/EditingTests.cpp tests/EditorConfigTests.cpp tests/FindingTests.cpp tests/FoldingTests.cpp tests/HighlightingTests.cpp tests/Markdown/HtmlWriter.cpp tests/Markdown/MarkdownTests.cpp tests/MarkdownCursorsTests.cpp tests/MarkdownFormatTests.cpp tests/MarkdownKeysTests.cpp tests/MarkdownWrittenTests.cpp tests/NameQueryTests.cpp tests/Samples/SampleChecks.cpp tests/ThemeTests.cpp)
target_include_directories(CoreTests PRIVATE tests/Samples/include)
target_link_libraries(CoreTests PRIVATE TransomCore TransomGrammars)
transom_strict(CoreTests)
add_test(NAME CoreTests COMMAND CoreTests)

add_executable(Speed tests/Speed/Speed.cpp)
target_link_libraries(Speed PRIVATE TransomCore)
transom_strict(Speed)
