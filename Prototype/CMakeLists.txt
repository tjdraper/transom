cmake_minimum_required(VERSION 3.25)
project(TransomPrototype LANGUAGES C CXX)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
add_compile_definitions(_GNU_SOURCE)

add_library(TreeSitter STATIC
    ThirdParty/tree-sitter/lib/src/lib.c
    ThirdParty/tree-sitter-php/php/src/parser.c
    ThirdParty/tree-sitter-php/php/src/scanner.c)
target_include_directories(TreeSitter SYSTEM PUBLIC ThirdParty/tree-sitter/lib/include)
target_include_directories(TreeSitter PRIVATE ThirdParty/tree-sitter/lib/src ThirdParty/tree-sitter-php/php/src)
target_compile_options(TreeSitter PRIVATE -O2 -w)

find_package(Threads REQUIRED)
add_library(TransomCore STATIC
    Core/src/Characters.cpp
    Core/src/Document.cpp
    Core/src/LineTable.cpp
    Core/src/PhpHighlighter.cpp
    Core/src/Rope.cpp
    Core/src/RowLayout.cpp)
target_include_directories(TransomCore PUBLIC Core/include)
target_include_directories(TransomCore SYSTEM PRIVATE ThirdParty)
target_link_libraries(TransomCore PUBLIC TreeSitter Threads::Threads)
target_compile_options(TransomCore PRIVATE -O2 -Wall -Wextra -Wpedantic -Werror -Wno-missing-field-initializers)

add_executable(CoreTests Core/tests/CoreTests.cpp)
target_link_libraries(CoreTests PRIVATE TransomCore)

add_subdirectory(Linux)
