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

add_library(TransomCore STATIC
    src/Characters.cpp
    src/Document.cpp
    src/DocumentViewEditing.cpp
    src/DocumentViewLayout.cpp
    src/DocumentViewSelections.cpp
    src/LineTable.cpp
    src/Rope.cpp
    src/RowLayout.cpp
)
target_include_directories(TransomCore PUBLIC include)
target_link_libraries(TransomCore PUBLIC Threads::Threads)
transom_strict(TransomCore)

enable_testing()
add_executable(CoreTests tests/Checks.cpp tests/CoreTests.cpp tests/DocumentTests.cpp)
target_link_libraries(CoreTests PRIVATE TransomCore)
transom_strict(CoreTests)
add_test(NAME CoreTests COMMAND CoreTests)
