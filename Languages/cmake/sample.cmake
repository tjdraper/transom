# A sample of CMake, for the tests.
cmake_minimum_required(VERSION 3.28...3.30)

#[[
  Builds a made-up shapes library.
]]
project(Shapes VERSION 1.2.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(SHAPE_SOURCES
    src/circle.cpp
    src/square.cpp
)
set(CACHE{GREETING} TYPE STRING VALUE "hello")
option(SHAPES_TESTS "Build the tests" OFF)

include(GNUInstallDirs)
find_package(Threads REQUIRED)

add_library(shapes STATIC ${SHAPE_SOURCES})
target_include_directories(shapes PUBLIC $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>)
target_link_libraries(shapes PRIVATE Threads::Threads)
target_compile_options(shapes INTERFACE -Wall -Wextra)

list(APPEND SHAPE_SOURCES src/triangle.cpp)

function(add_shape_test name)
    cmake_parse_arguments(ARG "QUIET" "LABEL" "SOURCES;LIBS" ${ARGN})
    add_executable(${name} ${ARG_SOURCES})
    add_test(NAME "shapes.${name}" COMMAND ${name})
    return()
endfunction()

macro(note text)
    message(STATUS "Note: ${text} in $ENV{HOME}, \"quoted\"\n and $CACHE{GREETING}")
endmacro()

if(SHAPES_TESTS AND NOT WIN32 OR DEFINED ENV{CI})
    enable_testing()
    add_shape_test(circle SOURCES tests/circle.cpp)
elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND (${PROJECT_VERSION_MAJOR} GREATER 0))
    note([=[a bracket
argument, ${not_expanded}]=])
else()
    message(WARNING "skipped") # nothing to do
endif()

foreach(shape IN ITEMS circle square)
    if(shape MATCHES "^c.*\\.$")
        continue()
    endif()
endforeach()

set(count 0)
while(count LESS 3)
    math(EXPR count "${count} + 1")
    break()
endwhile()

block(SCOPE_FOR VARIABLES)
    set(inner_${count}_name TRUE PARENT_SCOPE)
endblock()
