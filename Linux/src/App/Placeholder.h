#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QString>

// Stands in for the editor until there is one, and shows that the app has its core and its protocol.
class Placeholder : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString message READ message CONSTANT)
    Q_PROPERTY(int protocolVersion READ protocolVersion CONSTANT)

public:
    using QObject::QObject;

    [[nodiscard]] QString message() const;
    [[nodiscard]] int protocolVersion() const;
};
