#pragma once

#include "EditorItem.h"

#include <QAccessibleObject>
#include <QQuickWindow>

// What Orca reads. It asks for the text around a position, so a long file is never handed over whole.
class EditorAccessibility : public QAccessibleObject, public QAccessibleTextInterface {
public:
    explicit EditorAccessibility(EditorItem* editor) : QAccessibleObject(editor) {}
    static QAccessibleInterface* create(const QString& className, QObject* object);

    [[nodiscard]] QAccessibleInterface* parent() const override;
    [[nodiscard]] QAccessibleInterface* child(int /*index*/) const override { return nullptr; }
    [[nodiscard]] int childCount() const override { return 0; }
    [[nodiscard]] int indexOfChild(const QAccessibleInterface* /*child*/) const override { return -1; }
    [[nodiscard]] QString text(QAccessible::Text text) const override;
    [[nodiscard]] QAccessible::Role role() const override { return QAccessible::EditableText; }
    [[nodiscard]] QAccessible::State state() const override;
    [[nodiscard]] QRect rect() const override;
    [[nodiscard]] QWindow* window() const override { return editor()->window(); }
    void* interface_cast(QAccessible::InterfaceType type) override;

    void selection(int index, int* start, int* end) const override;
    [[nodiscard]] int selectionCount() const override;
    void addSelection(int start, int end) override;
    void removeSelection(int index) override;
    void setSelection(int index, int start, int end) override;
    [[nodiscard]] int cursorPosition() const override;
    void setCursorPosition(int position) override;
    [[nodiscard]] QString text(int start, int end) const override;
    QString textBeforeOffset(int offset, QAccessible::TextBoundaryType boundary, int* start, int* end) const override;
    QString textAfterOffset(int offset, QAccessible::TextBoundaryType boundary, int* start, int* end) const override;
    QString textAtOffset(int offset, QAccessible::TextBoundaryType boundary, int* start, int* end) const override;
    [[nodiscard]] int characterCount() const override;
    [[nodiscard]] QRect characterRect(int offset) const override;
    [[nodiscard]] int offsetAtPoint(const QPoint& point) const override;
    void scrollToSubstring(int start, int end) override;
    QString attributes(int offset, int* start, int* end) const override;

private:
    [[nodiscard]] EditorItem* editor() const { return static_cast<EditorItem*>(object()); }
    [[nodiscard]] transom::Document& document() const { return editor()->document(); }
    [[nodiscard]] transom::ByteOffset byte(int offset) const { return document().byte({offset}); }
    [[nodiscard]] int offset(transom::ByteOffset byte) const { return static_cast<int>(document().utf16(byte).value); }
    [[nodiscard]] transom::ByteRange unitAround(transom::ByteOffset offset,
                                                QAccessible::TextBoundaryType boundary) const;
    QString report(transom::ByteRange range, int* start, int* end) const;
};
