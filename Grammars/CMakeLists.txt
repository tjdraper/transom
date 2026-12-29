# Tree-sitter and its parsers, for the core. Package.swift builds them for the Apple app.
enable_language(C)
set(CMAKE_C_STANDARD 11)

file(GLOB_RECURSE PARSER_SOURCES CONFIGURE_DEPENDS Parsers/*.c)
# TreeSitter/src/lib.c includes all the others.
add_library(TransomGrammars STATIC TreeSitter/src/lib.c ${PARSER_SOURCES})
target_include_directories(TransomGrammars SYSTEM PUBLIC TreeSitter/include Parsers/include)
# For the few parsers that don't include their own header by where it is. Fish comes first, since only it
# needs the version it was made with.
target_include_directories(TransomGrammars PRIVATE TreeSitter/src Parsers/fish/src Parsers/xml/xml/src)
target_compile_definitions(TransomGrammars PRIVATE NDEBUG _GNU_SOURCE)
# Fast in Debug builds too. Its warnings are for the parsers' own authors.
target_compile_options(TransomGrammars PRIVATE -O2 -w)
