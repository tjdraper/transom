#pragma once

#include "Editor.h"
#include "TransomCore/MarkdownPreview.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <functional>
#include <memory>
#include <source_location>
#include <string>
#include <string_view>
#include <vector>

namespace transom::checks {

// Presses keys in a Markdown file's preview, as an app does.

using Preview = std::unique_ptr<MarkdownPreview, void (*)(MarkdownPreview*)>;

inline Preview shownIn(const Editor& editor) {
    return {MarkdownPreview::readForEditing(nullptr, editor.document->currentText(),
                                            editor.view->primarySelection().head, false),
            transomReleaseMarkdownPreview};
}

// As an app tells it from what's on screen.
inline PreviewPlace placeOf(const Editor& editor, std::int32_t cursor) {
    const SelectionSpan selection = editor.view->selection(cursor);
    const Preview preview{
        MarkdownPreview::readForEditing(nullptr, editor.document->currentText(), selection.head, false),
        transomReleaseMarkdownPreview};
    const ByteOffset start = std::min(selection.anchor, selection.head);
    PreviewPlace place = PreviewPlace::Text;
    for (std::int32_t index = 0; index < preview->blockCount(); ++index) {
        const PreviewBlock& block = preview->blocks()[index];
        if (block.source.start > start || block.source.end < start) {
            continue;
        }
        if (block.kind == PreviewBlockKind::Written || block.kind == PreviewBlockKind::FrontMatter) {
            return PreviewPlace::Written;
        }
        if (block.kind == PreviewBlockKind::Code) {
            place = PreviewPlace::Code;
        } else if (block.kind == PreviewBlockKind::Table) {
            place = PreviewPlace::Cell;
        }
    }
    return place;
}

inline PreviewPlace placeOf(const Editor& editor) {
    return placeOf(editor, 0);
}

inline void types(const Editor& editor, std::string_view typed) {
    for (const char character : typed) {
        editor.view->typeInPreview(std::string(1, character), placeOf(editor));
        editor.parse();
    }
}

// What each key does. ⏎ is Return, ⇧ is ⇧Return, ⌫ is Backspace, ⇥ is Tab, and ⇤ is ⇧Tab. Anything else is typed.
inline void press(const Editor& editor, std::string_view keys) {
    while (!keys.empty()) {
        const PreviewPlace place = placeOf(editor);
        const auto takes = [&](std::string_view key) {
            if (!keys.starts_with(key)) {
                return false;
            }
            keys.remove_prefix(key.size());
            return true;
        };
        if (takes("⏎")) {
            editor.view->insertParagraph(place);
        } else if (takes("⇧")) {
            editor.view->insertLineBreak(place);
        } else if (takes("⌫")) {
            editor.view->removeInPreview(place);
        } else if (takes("⇥")) {
            place == PreviewPlace::Cell ? editor.view->goToCell(false) : editor.view->indentCode(false, place);
        } else if (takes("⇤")) {
            place == PreviewPlace::Cell ? editor.view->goToCell(true) : editor.view->indentCode(true, place);
        } else {
            types(editor, keys.substr(0, 1));
            keys.remove_prefix(1);
        }
        editor.parse();
    }
}

// Whether a cursor and its selection's start can be there on screen. One that's arriving has to be where something
// shows without it.
inline bool isOnScreen(const Editor& editor, std::int32_t cursor = 0, bool isArriving = false) {
    const SelectionSpan selection = editor.view->selection(cursor);
    const Preview preview{MarkdownPreview::readForEditing(nullptr, editor.document->currentText(),
                                                          isArriving ? ByteOffset{0} : selection.head, false),
                          transomReleaseMarkdownPreview};
    return std::ranges::all_of(std::array{selection.anchor, selection.head}, [&](ByteOffset place) {
        for (std::int32_t index = 0; index < preview->runCount(); ++index) {
            const PreviewRun& run = preview->runs()[index];
            // The end of a line break is where the next line's text starts, which can be further in.
            const bool isEnd =
                run.source.end == place && place.value > 0 &&
                editor.document->string().substr(0, static_cast<std::size_t>(place.value)).back() != '\n';
            if (run.source.start == place || isEnd ||
                (run.isVerbatim && run.source.start < place && place < run.source.end)) {
                return true;
            }
        }
        return false;
    });
}

inline std::string withWindowsLines(std::string text) {
    for (std::size_t at = text.find('\n'); at != std::string::npos; at = text.find('\n', at + 2)) {
        text.replace(at, 1, "\r\n");
    }
    return text;
}

struct KeyCase {
    std::string before;
    std::string keys;
    std::string after;
};

// Also in a file with other line endings.
inline void checkKeys(const std::vector<KeyCase>& cases,
                      const std::function<void(const Editor&, std::string_view)>& act,
                      const std::source_location& where = std::source_location::current()) {
    for (const KeyCase& each : cases) {
        const auto pressed = [&](const Editor& editor) { act(editor, each.keys); };
        expect("markdown", each.before, pressed, each.after, where);
        if (each.before.find('\n') != std::string::npos) {
            expect("markdown", withWindowsLines(each.before), pressed, withWindowsLines(each.after), where);
        }
    }
}

} // namespace transom::checks
