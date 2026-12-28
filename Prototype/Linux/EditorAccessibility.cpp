#include "EditorAccessibility.h"

#include "TransomCore/Characters.h"

#include <algorithm>

using namespace transom;

namespace {
constexpr int kLongestValue = 200000;
}

QAccessibleInterface* EditorAccessibility::create(const QString& className, QObject* object) {
    auto* editor = qobject_cast<EditorItem*>(object);
    return editor != nullptr && className == QLatin1String("EditorItem") ? new EditorAccessibility(editor) : nullptr;
}

QAccessibleInterface* EditorAccessibility::parent() const {
    return QAccessible::queryAccessibleInterface(editor()->window());
}

void* EditorAccessibility::interface_cast(QAccessible::InterfaceType type) {
    return type == QAccessible::TextInterface ? static_cast<QAccessibleTextInterface*>(this) : nullptr;
}

QString EditorAccessibility::text(QAccessible::Text text) const {
    if (text == QAccessible::Name) {
        return QStringLiteral("Editor");
    }
    return text == QAccessible::Value ? this->text(0, kLongestValue) : QString();
}

QAccessible::State EditorAccessibility::state() const {
    QAccessible::State state;
    state.editable = true;
    state.multiLine = true;
    state.focusable = true;
    state.selectableText = true;
    state.focused = editor()->hasActiveFocus();
    return state;
}

QRect EditorAccessibility::rect() const {
    const QRectF scene = editor()->mapRectToScene(editor()->boundingRect());
    return {editor()->window()->mapToGlobal(scene.topLeft().toPoint()), scene.size().toSize()};
}

int EditorAccessibility::selectionCount() const {
    const SelectionSpan primary = document().primarySelection();
    return document().selectionCount() == 1 && primary.anchor == primary.head ? 0 : document().selectionCount();
}

void EditorAccessibility::selection(int index, int* start, int* end) const {
    *start = 0;
    *end = 0;
    if (index >= 0 && index < document().selectionCount()) {
        const SelectionSpan selection = document().selection(index);
        *start = offset(std::min(selection.anchor, selection.head));
        *end = offset(std::max(selection.anchor, selection.head));
    }
}

void EditorAccessibility::addSelection(int start, int end) {
    setSelection(0, start, end);
}

void EditorAccessibility::removeSelection(int /*index*/) {
    setCursorPosition(cursorPosition());
}

void EditorAccessibility::setSelection(int /*index*/, int start, int end) {
    document().setSelection(byte(start), byte(end));
    editor()->didMoveSelection();
}

int EditorAccessibility::cursorPosition() const {
    return offset(document().primarySelection().head);
}

void EditorAccessibility::setCursorPosition(int position) {
    setSelection(0, position, position);
}

QString EditorAccessibility::text(int start, int end) const {
    return editor()->string({.start = byte(start), .end = byte(end < 0 ? characterCount() : end)});
}

ByteRange EditorAccessibility::unitAround(ByteOffset offset, QAccessible::TextBoundaryType boundary) const {
    const Rope& text = document().text();
    switch (boundary) {
    case QAccessible::CharBoundary:
        return {.start = offset, .end = nextCharacterBoundary(text, offset)};
    case QAccessible::WordBoundary: {
        const ByteOffset end = nextWordBoundary(text, offset);
        return {.start = std::min(previousWordBoundary(text, nextCharacterBoundary(text, offset)), offset), .end = end};
    }
    case QAccessible::NoBoundary:
        return {.start = {0}, .end = text.end()};
    default: {
        const LineIndex line = text.line(offset);
        return {.start = text.lineStart(line), .end = text.lineStart(line + 1)};
    }
    }
}

QString EditorAccessibility::report(ByteRange range, int* start, int* end) const {
    *start = offset(range.start);
    *end = offset(range.end);
    return editor()->string(range);
}

QString EditorAccessibility::textAtOffset(int offset, QAccessible::TextBoundaryType boundary, int* start,
                                          int* end) const {
    return report(unitAround(byte(offset), boundary), start, end);
}

QString EditorAccessibility::textBeforeOffset(int offset, QAccessible::TextBoundaryType boundary, int* start,
                                              int* end) const {
    const ByteRange current = unitAround(byte(offset), boundary);
    if (current.start == ByteOffset{0}) {
        *start = *end = 0;
        return {};
    }
    return report(unitAround(previousCharacterBoundary(document().text(), current.start), boundary), start, end);
}

QString EditorAccessibility::textAfterOffset(int offset, QAccessible::TextBoundaryType boundary, int* start,
                                             int* end) const {
    const ByteRange current = unitAround(byte(offset), boundary);
    if (current.end >= document().text().end()) {
        *start = *end = characterCount();
        return {};
    }
    return report(unitAround(current.end, boundary), start, end);
}

int EditorAccessibility::characterCount() const {
    return static_cast<int>(document().utf16Count());
}

QRect EditorAccessibility::characterRect(int offset) const {
    const ByteRange range = unitAround(byte(offset), QAccessible::CharBoundary);
    const std::vector<QRectF> rects = editor()->selectionRects(range.start, range.end);
    const QRectF local = rects.empty() ? editor()->caretRect(range.start) : rects.front();
    const QRectF scene = editor()->mapRectToScene(local);
    return {editor()->window()->mapToGlobal(scene.topLeft().toPoint()), scene.size().toSize()};
}

int EditorAccessibility::offsetAtPoint(const QPoint& point) const {
    return offset(editor()->offsetAt(editor()->mapFromGlobal(QPointF(point))));
}

void EditorAccessibility::scrollToSubstring(int start, int /*end*/) {
    setCursorPosition(start);
}

QString EditorAccessibility::attributes(int /*offset*/, int* start, int* end) const {
    *start = 0;
    *end = characterCount();
    return {};
}
