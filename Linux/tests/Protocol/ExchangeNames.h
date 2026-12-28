#pragma once

#include <QJsonValue>
#include <QString>

#include <map>

// What each made-up value in an exchange stands for, such as {"$": "edit1"}.
class ExchangeNames {
public:
    // Puts values in place of names. A name it hasn't met gets a value of its own.
    QJsonValue filled(const QJsonValue& value);
    // Whether got is what's wanted, learning the names met for the first time.
    bool matches(const QJsonValue& want, const QJsonValue& got);

private:
    std::map<QString, QJsonValue> values_;
};
