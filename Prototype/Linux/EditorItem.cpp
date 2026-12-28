#include "EditorItem.h"

#include <QClipboard>
#include <QFontDatabase>
#include <QFontMetricsF>
#include <QGuiApplication>
#include <QInputMethod>
#include <QPointer>
#include <QQuickWindow>
#include <QSGRectangleNode>
#include <QSGTextNode>
#include <QStyleHints>
#include <QThreadPool>

#include <algorithm>
#include <cmath>

using namespace transom;

namespace {

constexpr int kTabColumns = 4;

// Keeps a piece's shaped text alive for as long as its node draws it.
class FragmentNode : public QSGTransformNode {
public:
    std::shared_ptr<void> shaped;
    bool isUsed = false;

    void moveTo(QPointF position) {
        if (position != position_) {
            position_ = position;
            QMatrix4x4 matrix;
            matrix.translate(static_cast<float>(position.x()), static_cast<float>(position.y()));
            setMatrix(matrix);
        }
    }

private:
    QPointF position_;
};

class EditorNode : public QSGNode {
public:
    QSGNode* beneath = new QSGNode;
    QSGClipNode* clip = new QSGClipNode;
    QSGNode* text = new QSGNode;
    QSGNode* above = new QSGNode;
    QSGNode* gutter = new QSGNode;
    QSGGeometry clipGeometry{QSGGeometry::defaultAttributes_Point2D(), 4};
    std::unordered_map<std::uint64_t, FragmentNode*> fragments;

    EditorNode() {
        clip->setIsRectangular(true);
        clip->setGeometry(&clipGeometry);
        clip->appendChildNode(beneath);
        clip->appendChildNode(text);
        clip->appendChildNode(above);
        appendChildNode(clip);
        appendChildNode(gutter);
    }

    void clipTo(const QRectF& rect) {
        if (clip->clipRect() != rect) {
            clip->setClipRect(rect);
            QSGGeometry::updateRectGeometry(&clipGeometry, rect);
            clip->markDirty(QSGNode::DirtyGeometry);
        }
    }
};

} // namespace

EditorItem::EditorItem(QQuickItem* parent)
    : QQuickItem(parent), font_(QFontDatabase::systemFont(QFontDatabase::FixedFont)) {
    setFlag(ItemHasContents);
    setFlag(ItemAcceptsInputMethod);
    setAcceptedMouseButtons(Qt::LeftButton);
    setAcceptHoverEvents(true);
    setCursor(Qt::IBeamCursor);
    font_.setPixelSize(14);
    font_.setHintingPreference(QFont::PreferNoHinting);
    // A blinking caret redraws the window from here, since Qt Quick has nothing that animates in the
    // compositor. It stops when the editor loses the keyboard.
    blink_.setInterval(530);
    connect(&blink_, &QTimer::timeout, this, [this] {
        isCaretVisible_ = !isCaretVisible_;
        polish();
    });
}

void EditorItem::itemChange(ItemChange change, const ItemChangeData& data) {
    if (change == ItemSceneChange && data.window != nullptr) {
        updateMetrics();
    }
    QQuickItem::itemChange(change, data);
}

bool EditorItem::openFile(const QString& path) {
    const Language language = path.endsWith(".php") ? Language::Php : Language::PlainText;
    if (!document_->openFile(path.toStdString(), language)) {
        return false;
    }
    topRow_ = 0;
    scrollX_ = 0;
    updateMetrics();
    parseInBackgroundIfNeeded();
    refresh();
    return true;
}

void EditorItem::parseInBackgroundIfNeeded() {
    if (!document_->needsBackgroundParse()) {
        return;
    }
    const ParseJobPointer job = document_->startBackgroundParse();
    QThreadPool::globalInstance()->start([job, item = QPointer(this)] {
        job->run();
        QMetaObject::invokeMethod(qApp, [job, item] {
            if (item) {
                item->document_->finishBackgroundParse(job);
                item->refresh();
                item->parseInBackgroundIfNeeded();
            }
        });
    });
}

void EditorItem::updateMetrics() {
    const QFontMetricsF metrics(font_);
    cellWidth_ = metrics.horizontalAdvance(QStringLiteral("0000000000")) / 10;
    wideWidth_ = metrics.horizontalAdvance(QStringLiteral("日"));
    rowHeight_ = std::ceil((metrics.ascent() + metrics.descent()) * 1.25);
    const auto digits = std::max<qsizetype>(QString::number(document_->lines()).size(), 3);
    gutterWidth_ = static_cast<qreal>(digits) * cellWidth_ + 34;
    const qreal wrapWidth = isWrapping_ ? std::max(width() - gutterWidth_ - 24, cellWidth_ * 10) : 0;
    document_->setLayoutMetrics(
        {.cellWidth = cellWidth_, .wideWidth = wideWidth_, .tabColumns = kTabColumns, .wrapWidth = wrapWidth});
}

void EditorItem::geometryChange(const QRectF& newGeometry, const QRectF& oldGeometry) {
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    refresh();
}

void EditorItem::refresh() {
    updateMetrics();
    topRow_ = document_->anchoredTopRow();
    polish();
    emit scrolled();
}

void EditorItem::setWrapping(bool isWrapping) {
    isWrapping_ = isWrapping;
    scrollX_ = 0;
    refresh();
    emit wrappingChanged();
}

void EditorItem::didEdit() {
    updateMetrics();
    topRow_ = document_->anchoredTopRow();
    didMoveSelection();
    parseInBackgroundIfNeeded();
}

void EditorItem::didMoveSelection() {
    reveal(document_->primarySelection().head);
    restartBlinking();
    polish();
    updateInputMethod(Qt::ImQueryInput | Qt::ImCursorRectangle);
    emit scrolled();
}

void EditorItem::restartBlinking() {
    isCaretVisible_ = true;
    if (hasActiveFocus()) {
        blink_.start();
    }
}

void EditorItem::reveal(ByteOffset offset) {
    const RowPosition position = document_->position(offset);
    const double rows = height() / rowHeight_;
    const auto row = static_cast<double>(position.row);
    if (row < topRow_ + 2) {
        topRow_ = std::max(row - 2, 0.0);
    } else if (row + 3 > topRow_ + rows) {
        topRow_ = row + 3 - rows;
    }
    if (!isWrapping_) {
        const qreal visible = width() - gutterWidth_;
        if (position.x < scrollX_ + 20) {
            scrollX_ = std::max(position.x - 80, 0.0);
        } else if (position.x > scrollX_ + visible - 40) {
            scrollX_ = position.x - visible + 120;
        }
    }
}

double EditorItem::maximumTopRow() const {
    return std::max(static_cast<double>(document_->rowCount()) - height() / rowHeight_ / 2, 0.0);
}

double EditorItem::maximumScrollX() const {
    return isWrapping_ ? 0 : std::max(document_->contentWidth() + gutterWidth_ + 40 - width(), 0.0);
}

void EditorItem::scrollRows(double rows) {
    topRow_ = std::clamp(topRow_ + rows, 0.0, maximumTopRow());
    polish();
    emit scrolled();
}

qreal EditorItem::verticalSize() const {
    const double rows = height() / rowHeight_;
    return rows / std::max(maximumTopRow() + rows, 1.0);
}

qreal EditorItem::verticalPosition() const {
    return topRow_ / std::max(maximumTopRow() + height() / rowHeight_, 1.0);
}

void EditorItem::setVerticalPosition(qreal position) {
    topRow_ = std::clamp(position * (maximumTopRow() + height() / rowHeight_), 0.0, maximumTopRow());
    polish();
    emit scrolled();
}

qreal EditorItem::horizontalSize() const {
    return width() / std::max(maximumScrollX() + width(), 1.0);
}

qreal EditorItem::horizontalPosition() const {
    return scrollX_ / std::max(maximumScrollX() + width(), 1.0);
}

void EditorItem::setHorizontalPosition(qreal position) {
    scrollX_ = std::clamp(position * (maximumScrollX() + width()), 0.0, maximumScrollX());
    polish();
    emit scrolled();
}

void EditorItem::wheelEvent(QWheelEvent* event) {
    const QPointF pixels = event->pixelDelta().isNull() ? QPointF(event->angleDelta()) / 120 * rowHeight_ * 3
                                                        : QPointF(event->pixelDelta());
    scrollX_ = std::clamp(scrollX_ - pixels.x(), 0.0, maximumScrollX());
    scrollRows(-pixels.y() / rowHeight_);
    event->accept();
}

QColor EditorItem::pick(QRgb light, QRgb dark) const {
    return QColor::fromRgb(isDark_ ? dark : light);
}

QColor EditorItem::backgroundColor() const {
    return pick(0xFAF9F5, 0x1F1F1E);
}

QColor EditorItem::color(StyleId style) const {
    switch (style) {
    case StyleId::Keyword:
    case StyleId::Tag:
        return pick(0xC96442, 0xD17455);
    case StyleId::String:
        return pick(0x5A7A3F, 0xA8B97F);
    case StyleId::Comment:
        return pick(0x83827D, 0x6B6963);
    case StyleId::Number:
    case StyleId::Constant:
        return pick(0x8A4F70, 0xC49BB8);
    case StyleId::Type:
    case StyleId::Module:
        return pick(0xA66D1F, 0xE0A85C);
    case StyleId::Function:
        return pick(0x3F7A6A, 0x86B5A6);
    case StyleId::Variable:
    case StyleId::Property:
        return pick(0xB05730, 0xE8A08A);
    case StyleId::Plain:
    case StyleId::Operator:
        break;
    }
    return pick(0x3D3929, 0xC9C7BC);
}

void EditorItem::setIsDark(bool isDark) {
    if (isDark_ != isDark) {
        isDark_ = isDark;
        shapedTexts_.clear();
        emit themeChanged();
        polish();
    }
}

std::shared_ptr<EditorItem::ShapedText> EditorItem::shape(const Fragment& fragment) {
    const auto existing = previousTexts_.find(fragment.key);
    if (existing != previousTexts_.end()) {
        shapedTexts_[fragment.key] = existing->second;
        return existing->second;
    }
    auto shaped = std::make_shared<ShapedText>();
    shaped->key = fragment.key;
    shaped->layout = std::make_unique<QTextLayout>(QString::fromUtf16(fragment.text, fragment.textLength), font_);
    QTextOption option;
    option.setWrapMode(QTextOption::NoWrap);
    option.setTabStopDistance(cellWidth_ * kTabColumns);
    shaped->layout->setTextOption(option);
    // Overlapping ranges color only part of a word, so the gaps between spans get ranges of their own.
    QList<QTextLayout::FormatRange> formats;
    int position = 0;
    const auto append = [&](int end, StyleId style) {
        if (end > position) {
            QTextCharFormat format;
            format.setForeground(color(style));
            formats.append({.start = position, .length = end - position, .format = format});
            position = end;
        }
    };
    for (std::int32_t index = 0; index < fragment.spanCount; ++index) {
        const StyleSpan& span = fragment.spans[index];
        append(span.start, StyleId::Plain);
        append(span.start + span.length, span.style);
    }
    append(fragment.textLength, StyleId::Plain);
    shaped->layout->setFormats(formats);
    shaped->layout->beginLayout();
    QTextLine line = shaped->layout->createLine();
    if (line.isValid()) {
        line.setLineWidth(1e6);
        line.setPosition({0, 0});
    }
    shaped->layout->endLayout();
    shapedTexts_[fragment.key] = shaped;
    return shaped;
}

std::shared_ptr<EditorItem::ShapedText> EditorItem::shapeLabel(const QString& text, const QColor& color,
                                                               std::uint64_t key) {
    const auto existing = previousTexts_.find(key);
    if (existing != previousTexts_.end()) {
        shapedTexts_[key] = existing->second;
        return existing->second;
    }
    auto shaped = std::make_shared<ShapedText>();
    shaped->key = key;
    shaped->layout = std::make_unique<QTextLayout>(text, font_);
    QTextCharFormat format;
    format.setForeground(color);
    shaped->layout->setFormats({{.start = 0, .length = static_cast<int>(text.size()), .format = format}});
    shaped->layout->beginLayout();
    shaped->layout->createLine().setLineWidth(1e6);
    shaped->layout->endLayout();
    shapedTexts_[key] = shaped;
    return shaped;
}

void EditorItem::updatePolish() {
    QElapsedTimer timer;
    timer.start();
    layoutRows();
    layoutDecorations();
    lastLayoutMilliseconds_ = static_cast<double>(timer.nsecsElapsed()) / 1e6;
    update();
}

void EditorItem::layoutRows() {
    const qreal left = scrollX_ - 50;
    topRow_ = document_->layoutViewport(topRow_, height() / rowHeight_, left, left + width() + 100);
    previousTexts_ = std::exchange(shapedTexts_, {});
    placed_.clear();
    const qreal scale = window() != nullptr ? window()->effectiveDevicePixelRatio() : 1;
    for (std::int32_t index = 0; index < document_->fragmentCount(); ++index) {
        const Fragment fragment = document_->fragment(index);
        const qreal top = (static_cast<double>(fragment.row) - topRow_) * rowHeight_;
        placed_.push_back({.info = fragment,
                           .index = index,
                           .shaped = shape(fragment),
                           .x = gutterWidth_ + 6 + fragment.x - scrollX_,
                           .top = std::round(top * scale) / scale});
    }
    labels_.clear();
    constexpr std::uint64_t kLabelKeys = 1ULL << 63U;
    const LineIndex currentLine = document_->lineOf(document_->primarySelection().head);
    for (const PlacedFragment& fragment : placed_) {
        if (!fragment.info.startsLine) {
            continue;
        }
        const bool isCurrent = fragment.info.line == currentLine;
        const auto line = static_cast<std::uint64_t>(fragment.info.line.value);
        const QString number = QString::number(line + 1);
        labels_.push_back(
            {.shaped = shapeLabel(number, color(isCurrent ? StyleId::Plain : StyleId::Comment),
                                  kLabelKeys | (line << 2U) | (isCurrent ? 1U : 0U)),
             .position = {gutterWidth_ - 26 - static_cast<qreal>(number.size()) * cellWidth_, fragment.top}});
        if (fragment.info.canFold) {
            const bool isFolded = fragment.info.isFolded;
            labels_.push_back({.shaped = shapeLabel(isFolded ? QStringLiteral("▸") : QStringLiteral("▾"),
                                                    color(StyleId::Comment), kLabelKeys | (isFolded ? 2U : 3U)),
                               .position = {gutterWidth_ - 18, fragment.top}});
        }
    }
    previousTexts_.clear();
}

void EditorItem::layoutDecorations() {
    beneath_.clear();
    above_.clear();
    QColor selectionColor = pick(0xC96442, 0xD17455);
    selectionColor.setAlphaF(0.22F);
    for (std::int32_t index = 0; index < document_->selectionCount(); ++index) {
        const SelectionSpan selection = document_->selection(index);
        const ByteOffset start = std::min(selection.anchor, selection.head);
        const ByteOffset end = std::max(selection.anchor, selection.head);
        for (const QRectF& rect : selectionRects(start, end)) {
            beneath_.push_back({rect, selectionColor});
        }
        const QRectF caret = caretRect(selection.head);
        if (hasActiveFocus() && isCaretVisible_ && !caret.isNull()) {
            above_.push_back({caret, pick(0xC96442, 0xD17455)});
        }
    }
    if (document_->hasMarkedText()) {
        const ByteRange marked = document_->markedRange();
        for (const QRectF& rect : selectionRects(marked.start, marked.end)) {
            above_.push_back({{rect.left(), rect.bottom() - 2, rect.width(), 1}, color(StyleId::Plain)});
        }
    }
    for (const PlacedFragment& fragment : placed_) {
        if (fragment.info.startsLine && fragment.info.mark != ChangeMark::None) {
            const bool isAdded = fragment.info.mark == ChangeMark::Added;
            above_.push_back({{gutterWidth_ - 4, fragment.top, 3, rowHeight_},
                              isAdded ? pick(0x5A7A3F, 0xA8B97F) : pick(0xA66D1F, 0xE0A85C)});
        }
    }
}

QSGNode* EditorItem::updatePaintNode(QSGNode* old, UpdatePaintNodeData* /*data*/) {
    auto* root = old != nullptr ? static_cast<EditorNode*>(old) : new EditorNode;
    root->clipTo({gutterWidth_ - 5, 0, width() - gutterWidth_ + 5, height()});

    // The same text can be on screen more than once, such as a closing brace, so each repeat gets its own node.
    std::unordered_map<std::uint64_t, std::uint64_t> repeats;
    const auto place = [&](const std::shared_ptr<ShapedText>& shaped, QPointF position, QSGNode* parent) {
        const std::uint64_t key = shaped->key + 0x9E3779B97F4A7C15U * repeats[shaped->key]++;
        FragmentNode*& node = root->fragments[key];
        if (node != nullptr && node->shaped != shaped) {
            delete node;
            node = nullptr;
        }
        if (node == nullptr) {
            node = new FragmentNode;
            node->shaped = shaped;
            QSGTextNode* text = window()->createTextNode();
            text->setRenderType(QSGTextNode::NativeRendering);
            text->setColor(color(StyleId::Plain));
            text->addTextLayout({0, 0}, shaped->layout.get());
            text->setFlag(QSGNode::OwnedByParent);
            node->appendChildNode(text);
            parent->appendChildNode(node);
        }
        node->isUsed = true;
        node->moveTo(position);
    };

    // A line with another font's characters is taller, so text is placed by its baseline.
    const QFontMetricsF metrics(font_);
    const qreal baseline = std::round((rowHeight_ - metrics.height()) / 2 + metrics.ascent());
    const auto topOf = [&](const ShapedText& shaped, qreal rowTop) {
        const QTextLine line = shaped.layout->lineAt(0);
        return rowTop + baseline - (line.isValid() ? line.ascent() : 0);
    };
    for (const PlacedFragment& fragment : placed_) {
        place(fragment.shaped, {fragment.x, topOf(*fragment.shaped, fragment.top)}, root->text);
    }
    for (const Label& label : labels_) {
        place(label.shaped, {label.position.x(), topOf(*label.shaped, label.position.y())}, root->gutter);
    }
    for (auto entry = root->fragments.begin(); entry != root->fragments.end();) {
        if (std::exchange(entry->second->isUsed, false)) {
            ++entry;
        } else {
            delete entry->second;
            entry = root->fragments.erase(entry);
        }
    }

    const auto fill = [&](QSGNode* parent, const std::vector<FilledRect>& rects) {
        QSGNode* child = parent->firstChild();
        for (const FilledRect& filled : rects) {
            auto* node = static_cast<QSGRectangleNode*>(child);
            if (node == nullptr) {
                node = window()->createRectangleNode();
                node->setFlag(QSGNode::OwnedByParent);
                parent->appendChildNode(node);
            }
            node->setRect(filled.rect);
            node->setColor(filled.color);
            child = node->nextSibling();
        }
        while (child != nullptr) {
            QSGNode* next = child->nextSibling();
            delete child;
            child = next;
        }
    };
    fill(root->beneath, beneath_);
    fill(root->above, above_);
    return root;
}

qreal EditorItem::xOf(ByteOffset offset, const PlacedFragment& fragment) const {
    const QTextLine line = fragment.shaped->layout->lineAt(0);
    return fragment.x + line.cursorToX(document_->utf16InFragment(fragment.index, offset));
}

QRectF EditorItem::caretRect(ByteOffset offset) const {
    for (const PlacedFragment& fragment : placed_) {
        const bool isInside = fragment.info.start <= offset &&
                              (offset < fragment.info.end || (offset == fragment.info.end && fragment.info.endsLine));
        if (isInside) {
            return {xOf(offset, fragment) - 1, fragment.top, 2, rowHeight_};
        }
    }
    return {};
}

std::vector<QRectF> EditorItem::selectionRects(ByteOffset start, ByteOffset end) const {
    std::vector<QRectF> rects;
    if (start >= end) {
        return rects;
    }
    for (const PlacedFragment& fragment : placed_) {
        if (fragment.info.start >= end || start > fragment.info.end) {
            continue;
        }
        const ByteOffset from = std::max(start, fragment.info.start);
        const bool coversNewline = end > fragment.info.end && fragment.info.endsLine;
        if (from >= fragment.info.end && !coversNewline) {
            continue;
        }
        const qreal left = xOf(from, fragment);
        const qreal right = xOf(std::min(end, fragment.info.end), fragment) + (coversNewline ? cellWidth_ : 0);
        rects.emplace_back(left, fragment.top, right - left, rowHeight_);
    }
    return rects;
}

ByteOffset EditorItem::offsetAt(QPointF point) const {
    if (placed_.empty() || point.y() < placed_.front().top) {
        return placed_.empty() ? ByteOffset{} : placed_.front().info.start;
    }
    const PlacedFragment* found = nullptr;
    for (const PlacedFragment& fragment : placed_) {
        const bool isOnRow = fragment.top <= point.y() && point.y() < fragment.top + rowHeight_;
        if (isOnRow && (found == nullptr || fragment.x <= point.x())) {
            found = &fragment;
        }
    }
    if (found == nullptr) {
        return placed_.back().info.end;
    }
    const int unit = found->shaped->layout->lineAt(0).xToCursor(point.x() - found->x);
    const bool isWrappedEnd = isWrapping_ && !found->info.endsLine && unit >= found->info.textLength;
    return document_->offsetInFragment(found->index, isWrappedEnd ? found->info.textLength - 1 : unit);
}

QString EditorItem::string(ByteRange range) const {
    return QString::fromStdString(document_->text().string(range));
}

void EditorItem::hoverMoveEvent(QHoverEvent* event) {
    setCursor(event->position().x() < gutterWidth_ ? Qt::ArrowCursor : Qt::IBeamCursor);
}

void EditorItem::mousePressEvent(QMouseEvent* event) {
    forceActiveFocus(Qt::MouseFocusReason);
    document_->commitMarkedText();
    const QPointF point = event->position();
    const ByteOffset offset = offsetAt(point);
    if (point.x() < gutterWidth_) {
        document_->toggleFold(document_->lineOf(offset));
        refresh();
        return;
    }
    dragStart_ = offset;
    dragUnit_ = DragUnit::Character;
    const bool isTripleClick = sinceDoubleClick_.isValid() &&
                               sinceDoubleClick_.elapsed() < QGuiApplication::styleHints()->mouseDoubleClickInterval();
    sinceDoubleClick_.invalidate();
    if (isTripleClick) {
        dragUnit_ = DragUnit::Line;
        document_->selectLine(offset);
    } else if (event->modifiers() == (Qt::AltModifier | Qt::ShiftModifier)) {
        document_->addCursor(offset);
    } else if (event->modifiers() == Qt::ShiftModifier) {
        dragStart_ = document_->primarySelection().anchor;
        document_->setSelection(dragStart_, offset);
    } else {
        document_->setSelection(offset, offset);
    }
    didMoveSelection();
}

void EditorItem::mouseDoubleClickEvent(QMouseEvent* event) {
    dragStart_ = offsetAt(event->position());
    dragUnit_ = DragUnit::Word;
    document_->selectWord(dragStart_);
    sinceDoubleClick_.start();
    didMoveSelection();
}

void EditorItem::mouseMoveEvent(QMouseEvent* event) {
    extendSelection(event->position());
}

void EditorItem::extendSelection(QPointF point) {
    const ByteOffset offset = offsetAt(point);
    if (dragUnit_ == DragUnit::Character) {
        document_->setSelection(dragStart_, offset);
        didMoveSelection();
        return;
    }
    const auto unitAt = [&](ByteOffset position) {
        if (dragUnit_ == DragUnit::Word) {
            document_->selectWord(position);
        } else {
            document_->selectLine(position);
        }
        return document_->primarySelection();
    };
    const SelectionSpan start = unitAt(dragStart_);
    const SelectionSpan end = unitAt(offset);
    if (offset < dragStart_) {
        document_->setSelection(start.head, end.anchor);
    } else {
        document_->setSelection(start.anchor, end.head);
    }
    didMoveSelection();
}

void EditorItem::focusInEvent(QFocusEvent* event) {
    QQuickItem::focusInEvent(event);
    restartBlinking();
    polish();
}

void EditorItem::focusOutEvent(QFocusEvent* event) {
    QQuickItem::focusOutEvent(event);
    blink_.stop();
    polish();
}

bool EditorItem::handleMotion(const QKeyEvent& event) {
    const bool isWord = event.modifiers().testFlag(Qt::ControlModifier);
    const bool isExtending = event.modifiers().testFlag(Qt::ShiftModifier);
    const auto page = static_cast<std::int64_t>(std::max(height() / rowHeight_ - 2, 1.0));
    switch (event.key()) {
    case Qt::Key_Left:
        document_->move(isWord ? Motion::WordLeft : Motion::Left, isExtending);
        break;
    case Qt::Key_Right:
        document_->move(isWord ? Motion::WordRight : Motion::Right, isExtending);
        break;
    case Qt::Key_Up:
        document_->move(Motion::Up, isExtending);
        break;
    case Qt::Key_Down:
        document_->move(Motion::Down, isExtending);
        break;
    case Qt::Key_Home:
        document_->move(isWord ? Motion::DocumentStart : Motion::RowStart, isExtending);
        break;
    case Qt::Key_End:
        document_->move(isWord ? Motion::DocumentEnd : Motion::RowEnd, isExtending);
        break;
    case Qt::Key_PageUp:
        document_->moveByRows(-page, isExtending);
        break;
    case Qt::Key_PageDown:
        document_->moveByRows(page, isExtending);
        break;
    case Qt::Key_Escape:
        document_->keepOnlyPrimary();
        break;
    default:
        return false;
    }
    didMoveSelection();
    return true;
}

void EditorItem::openUrl(const QUrl& file) {
    openFile(file.toLocalFile());
}

void EditorItem::showText(const std::string& text) {
    document_->setText(text, Language::PlainText);
    topRow_ = 0;
    refresh();
}

void EditorItem::undo() {
    document_->undo();
    didEdit();
}

void EditorItem::redo() {
    document_->redo();
    didEdit();
}

void EditorItem::copy() {
    QGuiApplication::clipboard()->setText(QString::fromStdString(document_->selectedText()));
}

void EditorItem::cut() {
    copy();
    document_->insertText("");
    didEdit();
}

void EditorItem::paste() {
    document_->insertText(QGuiApplication::clipboard()->text().toStdString());
    didEdit();
}

void EditorItem::selectAll() {
    document_->selectAll();
    polish();
}

void EditorItem::toggleFold() {
    document_->toggleFold(document_->lineOf(document_->primarySelection().head));
    refresh();
}

bool EditorItem::handleCommand(const QKeyEvent& event) {
    if (event.matches(QKeySequence::Undo)) {
        undo();
    } else if (event.matches(QKeySequence::Redo)) {
        redo();
    } else if (event.matches(QKeySequence::Copy)) {
        copy();
    } else if (event.matches(QKeySequence::Cut)) {
        cut();
    } else if (event.matches(QKeySequence::Paste)) {
        paste();
    } else if (event.matches(QKeySequence::SelectAll)) {
        selectAll();
    } else if (event.modifiers() == (Qt::AltModifier | Qt::ShiftModifier) &&
               (event.key() == Qt::Key_Up || event.key() == Qt::Key_Down)) {
        document_->addCursorOnNextRow(event.key() == Qt::Key_Up);
        didMoveSelection();
    } else if (event.modifiers() == Qt::ControlModifier && event.key() == Qt::Key_L) {
        setWrapping(!isWrapping_);
    } else if (event.modifiers() == Qt::ControlModifier && event.key() == Qt::Key_Minus) {
        toggleFold();
    } else {
        return false;
    }
    return true;
}

void EditorItem::keyPressEvent(QKeyEvent* event) {
    if (handleCommand(*event) || handleMotion(*event)) {
        return;
    }
    const bool isWord = event->modifiers().testFlag(Qt::ControlModifier);
    switch (event->key()) {
    case Qt::Key_Backspace:
        document_->removeInDirection(isWord ? Motion::WordLeft : Motion::Left);
        break;
    case Qt::Key_Delete:
        document_->removeInDirection(isWord ? Motion::WordRight : Motion::Right);
        break;
    case Qt::Key_Return:
    case Qt::Key_Enter:
        document_->insertNewline();
        break;
    case Qt::Key_Tab:
        document_->insertText("    ");
        break;
    default:
        if (event->text().isEmpty() || !event->text().front().isPrint() || isWord) {
            event->ignore();
            return;
        }
        document_->insertText(event->text().toStdString());
    }
    didEdit();
}

void EditorItem::inputMethodEvent(QInputMethodEvent* event) {
    if (!event->commitString().isEmpty() || event->replacementLength() > 0) {
        document_->cancelMarkedText();
        if (event->replacementLength() > 0) {
            const std::int64_t head = document_->utf16(document_->primarySelection().head).value;
            const std::int64_t start = head + event->replacementStart();
            document_->setSelection(document_->byte({start}), document_->byte({start + event->replacementLength()}));
        }
        document_->insertText(event->commitString().toStdString());
    }
    if (event->preeditString().isEmpty()) {
        document_->cancelMarkedText();
    } else {
        std::int64_t cursor = event->preeditString().size();
        for (const QInputMethodEvent::Attribute& attribute : event->attributes()) {
            if (attribute.type == QInputMethodEvent::Cursor) {
                cursor = attribute.start;
            }
        }
        document_->setMarkedText(event->preeditString().toStdString(), cursor, cursor);
    }
    didEdit();
    event->accept();
}

QVariant EditorItem::inputMethodQuery(Qt::InputMethodQuery query) const {
    const SelectionSpan selection = document_->primarySelection();
    // Input methods want the text near the caret, without what they're composing themselves.
    const LineIndex line = document_->lineOf(selection.head);
    const ByteOffset lineStart = document_->startOf(line);
    constexpr std::int64_t kContext = 2048;
    const ByteOffset contextStart = std::max(lineStart, document_->byte(document_->utf16(selection.head - kContext)));
    const ByteOffset contextEnd = std::min(document_->endOf(line), selection.head + kContext);
    const auto units = [&](ByteOffset offset) {
        return static_cast<int>(document_->utf16(offset).value - document_->utf16(contextStart).value);
    };
    switch (query) {
    case Qt::ImEnabled:
        return true;
    case Qt::ImCursorRectangle:
        return caretRect(document_->hasMarkedText() ? document_->markedRange().start : selection.head);
    case Qt::ImFont:
        return font_;
    case Qt::ImCursorPosition:
        return units(selection.head);
    case Qt::ImAnchorPosition:
        return units(std::clamp(selection.anchor, contextStart, std::max(contextEnd, contextStart)));
    case Qt::ImSurroundingText:
        return string({.start = contextStart, .end = contextEnd});
    case Qt::ImCurrentSelection:
        return string(
            {.start = std::min(selection.anchor, selection.head), .end = std::max(selection.anchor, selection.head)});
    case Qt::ImHints:
        return static_cast<int>(Qt::ImhNoPredictiveText | Qt::ImhNoAutoUppercase | Qt::ImhMultiLine);
    default:
        return QQuickItem::inputMethodQuery(query);
    }
}

void EditorItem::placeCaret(double fraction) {
    const LineIndex line{static_cast<std::int64_t>(static_cast<double>(document_->lines()) * fraction)};
    const ByteOffset middle{(document_->startOf(line).value + document_->endOf(line).value) / 2};
    document_->setSelection(middle, middle);
    didMoveSelection();
}
