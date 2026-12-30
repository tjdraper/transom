# RE2, for the core. Package.swift builds it for the Apple app.
find_package(Threads REQUIRED)

file(GLOB RE2_SOURCES CONFIGURE_DEPENDS re2/*.cc util/*.cc)
add_library(TransomRE2 STATIC ${RE2_SOURCES})
target_include_directories(TransomRE2 SYSTEM PUBLIC .)
target_link_libraries(TransomRE2 PUBLIC Threads::Threads)
target_compile_definitions(TransomRE2 PRIVATE NDEBUG)
# Fast in Debug builds too. Its warnings are for its own authors.
target_compile_options(TransomRE2 PRIVATE -O2 -w)
