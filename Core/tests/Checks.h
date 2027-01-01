#pragma once

#include "TransomCore/Positions.h"

#include <cstddef>
#include <random>
#include <source_location>
#include <string>
#include <string_view>

namespace transom::checks {

void check(bool condition, std::string_view what, const std::source_location& where = std::source_location::current());
int failureCount();

std::string randomText(std::mt19937& random, unsigned maximumPieces);
std::size_t characterStart(std::string_view text, std::size_t offset);
ByteOffset byteOffset(std::size_t offset);
// A range between whole characters, at most about `longest` bytes long.
ByteRange randomRange(std::mt19937& random, std::string_view text, unsigned longest);

void testArriving();
void testLineChanges();
void testConflicts();
void testDocuments();
void testEditing();
void testEditorConfig();
void testFinding();
void testFolding();
void testHighlighting();
void testMarkdown();
void testMarkdownFormats();
void testMarkdownCursors();
void testMarkdownKeys();
void testMarkdownWritten();
// What a Markdown text looks like, for reading.
std::string describedMarkdown(const std::string& text);
void testNameQueries();
void testThemes();

} // namespace transom::checks
