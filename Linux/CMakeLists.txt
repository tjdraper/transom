cmake_minimum_required(VERSION 3.28)
project(TransomLinux VERSION 0.1 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
# Nothing here uses C++ modules, and GCC's flags for finding them make clang-tidy fail.
set(CMAKE_CXX_SCAN_FOR_MODULES OFF)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Qml Quick Test)
qt_standard_project_setup(REQUIRES 6.8)

enable_testing()
include(../Core/cmake/Strict.cmake)
add_subdirectory(../Core Core)
add_subdirectory(src)
add_subdirectory(tests)
