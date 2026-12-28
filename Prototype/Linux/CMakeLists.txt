find_package(Qt6 6.8 REQUIRED COMPONENTS Quick QuickControls2)
qt_standard_project_setup(REQUIRES 6.8)

qt_add_executable(transom-prototype main.cpp)
qt_add_qml_module(transom-prototype
    URI Transom.Prototype
    QML_FILES Main.qml
    SOURCES
        EditorItem.cpp EditorItem.h
        EditorAccessibility.cpp EditorAccessibility.h
        EditorBenchmark.cpp EditorBenchmark.h)
target_link_libraries(transom-prototype PRIVATE TransomCore Qt6::Quick Qt6::QuickControls2)
target_compile_options(transom-prototype PRIVATE -O2 -Wall -Wextra -Wpedantic -Werror -Wno-missing-field-initializers)

qt_add_executable(input-method-check InputMethodCheck.cpp EditorItem.cpp EditorItem.h EditorBenchmark.cpp EditorBenchmark.h)
target_link_libraries(input-method-check PRIVATE TransomCore Qt6::Quick)
target_compile_options(input-method-check PRIVATE -O2 -Wall -Wextra -Wpedantic -Werror -Wno-missing-field-initializers)
