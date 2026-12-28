// Composes Japanese the way an input method does, without needing one set up on the desktop.
#include "EditorItem.h"

#include <QGuiApplication>
#include <QInputMethodEvent>
#include <QQuickWindow>

#include <cstdio>

int main(int argc, char** argv) {
    const QGuiApplication app(argc, argv);
    QQuickWindow window;
    EditorItem editor(window.contentItem());
    editor.setSize({800, 600});
    editor.document().setText("one\ntwo\n", transom::Language::PlainText);
    editor.document().setSelection({3}, {3});

    int failures = 0;
    const auto expect = [&](const char* what, bool isTrue) {
        std::printf("%s: %s\n", isTrue ? "ok" : "FAILED", what);
        failures += isTrue ? 0 : 1;
    };
    const auto text = [&] { return editor.document().string(); };
    const auto compose = [&](const QString& preedit, const QString& commit) {
        QInputMethodEvent event(preedit, {{QInputMethodEvent::Cursor, static_cast<int>(preedit.size()), 1, {}}});
        event.setCommitString(commit);
        QCoreApplication::sendEvent(&editor, &event);
    };

    compose(QStringLiteral("に"), {});
    compose(QStringLiteral("にほんご"), {});
    expect("composing shows in place", text() == "oneにほんご\ntwo\n" && editor.document().hasMarkedText());
    compose(QStringLiteral("日本語"), {});
    expect("choosing a candidate replaces it", text() == "one日本語\ntwo\n");
    compose({}, QStringLiteral("日本語"));
    expect("committing leaves the text", text() == "one日本語\ntwo\n" && !editor.document().hasMarkedText());
    editor.document().undo();
    expect("undo removes it in one step", text() == "one\ntwo\n");
    compose(QStringLiteral("か"), {});
    compose({}, {});
    expect("canceling leaves nothing behind", text() == "one\ntwo\n" && !editor.document().canUndo());

    editor.document().addCursor({7});
    compose(QStringLiteral("か"), {});
    compose({}, QStringLiteral("化"));
    expect("committing types at every cursor", text() == "one化\ntwo化\n");
    return failures == 0 ? 0 : 1;
}
