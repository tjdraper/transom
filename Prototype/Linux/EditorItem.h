#pragma once

#include "TransomCore/Document.h"

#include <QColor>
#include <QElapsedTimer>
#include <QFont>
#include <QQuickItem>
#include <QTextLayout>
#include <QTimer>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

#include <memory>
#include <unordered_map>
#include <vector>

struct DocumentRelease {
    void operator()(transom::Document* document) const { transomReleaseDocument(document); }
};

// Draws the visible part of a document with one text node per piece of a line, kept while the
// piece stays the same, so scrolling and typing only shape what's new.
class EditorItem : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool isDark READ isDark WRITE setIsDark NOTIFY themeChanged)
    Q_PROPERTY(QColor backgroundColor READ backgroundColor NOTIFY themeChanged)
    Q_PROPERTY(bool isWrapping READ isWrapping WRITE setWrapping NOTIFY wrappingChanged)
    Q_PROPERTY(qreal verticalSize READ verticalSize NOTIFY scrolled)
    Q_PROPERTY(qreal verticalPosition READ verticalPosition WRITE setVerticalPosition NOTIFY scrolled)
    Q_PROPERTY(qreal horizontalSize READ horizontalSize NOTIFY scrolled)
    Q_PROPERTY(qreal horizontalPosition READ horizontalPosition WRITE setHorizontalPosition NOTIFY scrolled)

public:
    explicit EditorItem(QQuickItem* parent = nullptr);
    ~EditorItem() override = default;
    Q_DISABLE_COPY_MOVE(EditorItem)

    bool openFile(const QString& path);
    // What the menu runs.
    Q_INVOKABLE void openUrl(const QUrl& file);
    Q_INVOKABLE void undo();
    Q_INVOKABLE void redo();
    Q_INVOKABLE void cut();
    Q_INVOKABLE void copy();
    Q_INVOKABLE void paste();
    Q_INVOKABLE void selectAll();
    Q_INVOKABLE void toggleFold();
    // With the samples that were made when it was built.
    Q_INVOKABLE void measure();
    void showText(const std::string& text);
    [[nodiscard]] transom::Document& document() const { return *document_; }
    [[nodiscard]] bool isDark() const { return isDark_; }
    void setIsDark(bool isDark);
    [[nodiscard]] QColor backgroundColor() const;
    void setWrapping(bool isWrapping);
    [[nodiscard]] bool isWrapping() const { return isWrapping_; }

    [[nodiscard]] qreal verticalSize() const;
    [[nodiscard]] qreal verticalPosition() const;
    void setVerticalPosition(qreal position);
    [[nodiscard]] qreal horizontalSize() const;
    [[nodiscard]] qreal horizontalPosition() const;
    void setHorizontalPosition(qreal position);

    void scrollRows(double rows);
    void placeCaret(double fraction);
    [[nodiscard]] double lastLayoutMilliseconds() const { return lastLayoutMilliseconds_; }
    void didEdit();
    void didMoveSelection();

    [[nodiscard]] QRectF caretRect(transom::ByteOffset offset) const;
    [[nodiscard]] std::vector<QRectF> selectionRects(transom::ByteOffset start, transom::ByteOffset end) const;
    [[nodiscard]] transom::ByteOffset offsetAt(QPointF point) const;
    [[nodiscard]] QString string(transom::ByteRange range) const;

    [[nodiscard]] QVariant inputMethodQuery(Qt::InputMethodQuery query) const override;

signals:
    void themeChanged();
    void wrappingChanged();
    void scrolled();

protected:
    QSGNode* updatePaintNode(QSGNode* old, UpdatePaintNodeData* data) override;
    void updatePolish() override;
    void geometryChange(const QRectF& newGeometry, const QRectF& oldGeometry) override;
    void itemChange(ItemChange change, const ItemChangeData& data) override;
    void keyPressEvent(QKeyEvent* event) override;
    void inputMethodEvent(QInputMethodEvent* event) override;
    void mousePressEvent(QMouseEvent* event) override;
    void mouseMoveEvent(QMouseEvent* event) override;
    void mouseDoubleClickEvent(QMouseEvent* event) override;
    void hoverMoveEvent(QHoverEvent* event) override;
    void wheelEvent(QWheelEvent* event) override;
    void focusInEvent(QFocusEvent* event) override;
    void focusOutEvent(QFocusEvent* event) override;

private:
    struct ShapedText {
        std::unique_ptr<QTextLayout> layout;
        std::uint64_t key = 0;
    };
    struct PlacedFragment {
        transom::Fragment info;
        std::int32_t index = 0;
        std::shared_ptr<ShapedText> shaped;
        qreal x = 0;
        qreal top = 0;
    };
    struct Label {
        std::shared_ptr<ShapedText> shaped;
        QPointF position;
    };
    struct FilledRect {
        QRectF rect;
        QColor color;
    };
    enum class DragUnit : std::uint8_t { Character, Word, Line };

    void refresh();
    void reveal(transom::ByteOffset offset);
    void layoutRows();
    void layoutDecorations();
    void updateMetrics();
    void parseInBackgroundIfNeeded();
    bool handleCommand(const QKeyEvent& event);
    bool handleMotion(const QKeyEvent& event);
    void extendSelection(QPointF point);
    void restartBlinking();
    [[nodiscard]] double maximumTopRow() const;
    [[nodiscard]] double maximumScrollX() const;
    [[nodiscard]] QColor color(transom::StyleId style) const;
    [[nodiscard]] QColor pick(QRgb light, QRgb dark) const;
    std::shared_ptr<ShapedText> shape(const transom::Fragment& fragment);
    std::shared_ptr<ShapedText> shapeLabel(const QString& text, const QColor& color, std::uint64_t key);
    [[nodiscard]] qreal xOf(transom::ByteOffset offset, const PlacedFragment& fragment) const;

    std::unique_ptr<transom::Document, DocumentRelease> document_{transom::Document::create()};
    QFont font_;
    qreal cellWidth_ = 8;
    qreal wideWidth_ = 16;
    qreal rowHeight_ = 18;
    qreal gutterWidth_ = 60;
    bool isDark_ = false;
    bool isWrapping_ = false;
    bool isCaretVisible_ = true;

    double lastLayoutMilliseconds_ = 0;
    double topRow_ = 0;
    double scrollX_ = 0;
    std::vector<PlacedFragment> placed_;
    std::vector<Label> labels_;
    std::vector<FilledRect> beneath_;
    std::vector<FilledRect> above_;
    std::unordered_map<std::uint64_t, std::shared_ptr<ShapedText>> shapedTexts_;
    std::unordered_map<std::uint64_t, std::shared_ptr<ShapedText>> previousTexts_;

    QTimer blink_;
    DragUnit dragUnit_ = DragUnit::Character;
    transom::ByteOffset dragStart_;
    QElapsedTimer sinceDoubleClick_;
};
