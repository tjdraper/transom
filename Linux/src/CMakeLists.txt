# The protocol's client. A library of its own, since the tests use it without the app.
qt_add_library(TransomProtocol STATIC
    Protocol/ChangeSplitting.cpp Protocol/ChangeSplitting.h
    Protocol/ConnectionMessages.cpp Protocol/ConnectionMessages.h
    Protocol/DocumentMessages.cpp Protocol/DocumentMessages.h
    Protocol/DocumentState.cpp Protocol/DocumentState.h
    Protocol/JsonFields.cpp Protocol/JsonFields.h
    Protocol/KeptEdits.cpp Protocol/KeptEdits.h
    Protocol/MessageEnvelope.cpp Protocol/MessageEnvelope.h
    Protocol/MessageFraming.cpp Protocol/MessageFraming.h
    Protocol/OpenDocument.cpp Protocol/OpenDocument.h
    Protocol/PairingCode.cpp Protocol/PairingCode.h
    Protocol/ProtocolError.cpp Protocol/ProtocolError.h
    Protocol/ProtocolVersions.cpp Protocol/ProtocolVersions.h
    Protocol/RunnerSession.cpp Protocol/RunnerSession.h
    Protocol/SignInProof.cpp Protocol/SignInProof.h
    Protocol/StrictJson.cpp Protocol/StrictJson.h
    Protocol/TextChanges.cpp Protocol/TextChanges.h
)
target_include_directories(TransomProtocol PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(TransomProtocol PUBLIC TransomCore Qt6::Core)
transom_strict(TransomProtocol)

qt_add_library(TransomApp STATIC)
qt_add_qml_module(TransomApp
    URI Transom
    # qmllint finds a module only in a folder with its name.
    OUTPUT_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}/Transom
    QML_FILES App/Main.qml
    SOURCES App/Placeholder.cpp App/Placeholder.h
)
# Qt's generated registration code includes headers by their bare names.
target_include_directories(TransomApp PRIVATE App)
target_link_libraries(TransomApp PUBLIC TransomCore TransomProtocol Qt6::Gui Qt6::Qml Qt6::Quick)
transom_strict(TransomApp)

# The runner's command is already `transom`, so the app's binary takes another name.
qt_add_executable(transom-app App/main.cpp)
target_link_libraries(transom-app PRIVATE TransomApp TransomAppplugin)
transom_strict(transom-app)
