#pragma once

#include "EditorItem.h"

#include <QElapsedTimer>
#include <QJsonArray>
#include <QJsonObject>
#include <QObject>
#include <QQuickWindow>

#include <atomic>
#include <functional>
#include <vector>

// Types and scrolls once in each frame, and times the frame's work on the main and render threads.
class EditorBenchmark : public QObject {
    Q_OBJECT

public:
    EditorBenchmark(EditorItem* editor, QString folder, QString output);
    void start();
    [[nodiscard]] QString report() const;

signals:
    void finished();

private:
    struct Case {
        QString file;
        bool isWrapping = false;
    };
    struct Phase {
        const char* name;
        std::function<void()> prepare;
        std::function<void(int)> work;
    };

    void startCase();
    void startPhase();
    void beginFrame();
    void finishFrame();
    void finishPhase();
    void save() const;

    EditorItem* editor_;
    QQuickWindow* window_;
    QString folder_;
    QString output_;
    std::vector<Case> cases_;
    std::vector<Phase> phases_;
    std::size_t case_ = 0;
    std::size_t phase_ = 0;
    int frame_ = -1;
    double workMilliseconds_ = 0;
    // Both are the render thread's: when it starts on a frame, and how long until it handed it over.
    // That leaves out waiting for the display.
    qint64 syncStart_ = 0;
    std::atomic<double> drawMilliseconds_ = 0;
    qint64 lastSwap_ = 0;
    qint64 firstSwap_ = 0;
    int missed_ = 0;
    std::vector<double> durations_;
    QElapsedTimer clock_;
    QJsonObject result_;
    QJsonArray results_;
};
