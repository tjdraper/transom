#include "EditorBenchmark.h"

#include <QFile>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QKeyEvent>
#include <QScreen>
#include <QTimer>

#include <algorithm>
#include <cstdio>
#include <utility>

namespace {

constexpr int kFrames = 120;

double residentMegabytes() {
    QFile status(QStringLiteral("/proc/self/statm"));
    if (!status.open(QIODevice::ReadOnly)) {
        return 0;
    }
    return status.readAll().split(' ').value(1).toDouble() * 4096 / 1048576;
}

} // namespace

void EditorItem::measure() {
    if (findChild<EditorBenchmark*>() != nullptr) {
        return;
    }
    auto* benchmark = new EditorBenchmark(this, QCoreApplication::applicationDirPath() + "/../../samples", {});
    connect(benchmark, &EditorBenchmark::finished, this, [this, benchmark] {
        setWrapping(false);
        showText(benchmark->report().toStdString());
        benchmark->deleteLater();
    });
    benchmark->start();
}

EditorBenchmark::EditorBenchmark(EditorItem* editor, QString folder, QString output)
    : QObject(editor), editor_(editor), window_(editor->window()), folder_(std::move(folder)),
      output_(std::move(output)) {
    for (const char* file : {"functions-9k.php", "tcpdf-25k.php", "minified-1mb.js", "log-100mb.log"}) {
        cases_.push_back({.file = QString::fromLatin1(file), .isWrapping = false});
        cases_.push_back({.file = QString::fromLatin1(file), .isWrapping = true});
    }
    static const QString kTyped = QStringLiteral("$value = call(12, 'text'); ");
    phases_ = {
        {"keystroke", [this] { editor_->placeCaret(0.5); },
         [this](int index) {
             const QString character(kTyped.at(index % kTyped.size()));
             QKeyEvent press(QEvent::KeyPress, 0, Qt::NoModifier, character);
             QCoreApplication::sendEvent(window_, &press);
         }},
        {"slowScroll", [this] { editor_->scrollRows(-1e12); }, [this](int) { editor_->scrollRows(0.7); }},
        {"fastScroll", [] {}, [this](int) { editor_->scrollRows(23.3); }},
    };
    connect(
        window_, &QQuickWindow::beforeSynchronizing, this, [this] { syncStart_ = clock_.nsecsElapsed(); },
        Qt::DirectConnection);
    connect(
        window_, &QQuickWindow::afterRendering, this,
        [this] { drawMilliseconds_ = static_cast<double>(clock_.nsecsElapsed() - syncStart_) / 1e6; },
        Qt::DirectConnection);
    connect(window_, &QQuickWindow::frameSwapped, this, &EditorBenchmark::finishFrame, Qt::QueuedConnection);
}

void EditorBenchmark::start() {
    clock_.start();
    startCase();
}

void EditorBenchmark::startCase() {
    if (case_ == cases_.size()) {
        emit finished();
        return;
    }
    const Case& current = cases_[case_];
    editor_->setWrapping(current.isWrapping);
    const qint64 start = clock_.nsecsElapsed();
    editor_->openFile(folder_ + "/" + current.file);
    window_->grabWindow();
    result_ = {{"editor", "Qt Quick"},
               {"file", current.file},
               {"isWrapping", current.isWrapping},
               {"openMilliseconds", static_cast<double>(clock_.nsecsElapsed() - start) / 1e6}};
    phase_ = 0;
    QTimer::singleShot(300, this, &EditorBenchmark::startPhase);
}

void EditorBenchmark::startPhase() {
    phases_[phase_].prepare();
    durations_.clear();
    missed_ = 0;
    frame_ = -5;
    window_->update();
}

void EditorBenchmark::beginFrame() {
    const qint64 start = clock_.nsecsElapsed();
    phases_[phase_].work(frame_);
    workMilliseconds_ = static_cast<double>(clock_.nsecsElapsed() - start) / 1e6;
    window_->update();
}

void EditorBenchmark::finishFrame() {
    if (phase_ >= phases_.size() || frame_ < -5 || result_.isEmpty()) {
        return;
    }
    const qint64 now = clock_.nsecsElapsed();
    if (frame_ > 0) {
        durations_.push_back(workMilliseconds_ + editor_->lastLayoutMilliseconds() + drawMilliseconds_);
        const double interval = 1e9 / window_->screen()->refreshRate();
        missed_ += std::max(static_cast<int>(static_cast<double>(now - lastSwap_) / interval + 0.5) - 1, 0);
    }
    if (frame_ == 0) {
        firstSwap_ = now;
    }
    lastSwap_ = now;
    ++frame_;
    if (frame_ > kFrames) {
        finishPhase();
        return;
    }
    if (frame_ > 0) {
        beginFrame();
    } else {
        window_->update();
    }
}

void EditorBenchmark::finishPhase() {
    std::ranges::sort(durations_);
    const auto over = std::ranges::count_if(durations_, [](double duration) { return duration > 1000.0 / 120; });
    result_[phases_[phase_].name] = QJsonObject{
        {"median", durations_[durations_.size() / 2]},
        {"p99", durations_[durations_.size() * 99 / 100]},
        {"worst", durations_.back()},
        {"framesOverBudget", static_cast<int>(over)},
        {"framesMissed", missed_},
        {"frames", static_cast<int>(durations_.size())},
        {"framesPerSecond", kFrames * 1e9 / static_cast<double>(lastSwap_ - firstSwap_)},
    };
    frame_ = -100;
    ++phase_;
    if (phase_ < phases_.size()) {
        startPhase();
        return;
    }
    result_["memoryMegabytes"] = residentMegabytes();
    results_.append(result_);
    result_ = {};
    save();
    ++case_;
    QTimer::singleShot(0, this, &EditorBenchmark::startCase);
}

QString EditorBenchmark::report() const {
    const QScreen* screen = window_->screen();
    QString text = QStringLiteral("Display %1 Hz, scale %2, Qt %3\nEach line is median / 99th percentile / worst.\n")
                       .arg(screen->refreshRate(), 0, 'f', 0)
                       .arg(window_->effectiveDevicePixelRatio())
                       .arg(QString::fromLatin1(qVersion()));
    for (const QJsonValue& value : results_) {
        const QJsonObject result = value.toObject();
        text += QStringLiteral("\n%1  %2  %3\n  open %4 ms, memory %5 MB\n")
                    .arg(result["editor"].toString(), result["file"].toString(),
                         result["isWrapping"].toBool() ? "wrapped" : "unwrapped")
                    .arg(result["openMilliseconds"].toDouble(), 0, 'f', 1)
                    .arg(result["memoryMegabytes"].toDouble(), 0, 'f', 0);
        for (const auto& [name, key] :
             {std::pair{"key", "keystroke"}, {"scroll", "slowScroll"}, {"fling", "fastScroll"}}) {
            const QJsonObject timing = result[key].toObject();
            text += QStringLiteral("  %1 %2 / %3 / %4 ms, %5 over 8.3, %6 missed of %7, at %8 Hz\n")
                        .arg(name)
                        .arg(timing["median"].toDouble(), 0, 'f', 2)
                        .arg(timing["p99"].toDouble(), 0, 'f', 2)
                        .arg(timing["worst"].toDouble(), 0, 'f', 2)
                        .arg(timing["framesOverBudget"].toInt())
                        .arg(timing["framesMissed"].toInt())
                        .arg(timing["frames"].toInt())
                        .arg(timing["framesPerSecond"].toDouble(), 0, 'f', 0);
        }
    }
    return text;
}

void EditorBenchmark::save() const {
    if (output_.isEmpty()) {
        return;
    }
    QFile file(output_);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(results_).toJson());
    }
}
