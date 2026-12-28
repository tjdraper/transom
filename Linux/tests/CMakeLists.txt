function(transom_test name)
    cmake_parse_arguments(TEST "" "" "SOURCES;LIBRARIES" ${ARGN})
    qt_add_executable(${name} ${TEST_SOURCES})
    target_compile_definitions(${name} PRIVATE FIXTURES="${PROJECT_SOURCE_DIR}/../Protocol/fixtures")
    target_include_directories(${name} PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(${name} PRIVATE Qt6::Test ${TEST_LIBRARIES})
    transom_strict(${name})
    add_test(NAME ${name} COMMAND ${name})
    set_tests_properties(${name} PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endfunction()

transom_test(KeptEditsTests SOURCES Protocol/KeptEditsTests.cpp LIBRARIES TransomProtocol)
transom_test(MessageFramingTests SOURCES Protocol/MessageFramingTests.cpp LIBRARIES TransomProtocol)
transom_test(PairingCodeTests SOURCES Protocol/PairingCodeTests.cpp LIBRARIES TransomProtocol)
transom_test(ProtocolVersionsTests SOURCES Protocol/ProtocolVersionsTests.cpp LIBRARIES TransomProtocol)
transom_test(RunnerSessionTests SOURCES Protocol/RunnerSessionTests.cpp LIBRARIES TransomProtocol)
transom_test(SignInProofTests SOURCES Protocol/SignInProofTests.cpp LIBRARIES TransomProtocol)
transom_test(TextChangesTests SOURCES Protocol/TextChangesTests.cpp LIBRARIES TransomProtocol)
transom_test(UploadTests SOURCES Protocol/UploadTests.cpp LIBRARIES TransomProtocol)
transom_test(ExchangeTests
    SOURCES Protocol/ExchangeTests.cpp Protocol/ExchangeDevice.cpp Protocol/ExchangeDevice.h Protocol/ExchangeNames.cpp
        Protocol/ExchangeNames.h
    LIBRARIES TransomProtocol
)
transom_test(WindowTests SOURCES App/WindowTests.cpp LIBRARIES TransomApp TransomAppplugin)
