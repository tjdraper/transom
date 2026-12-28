#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QJsonValue>
#include <QString>
#include <QStringView>

#include <initializer_list>
#include <optional>
#include <vector>

namespace protocol {

// A number that's a whole one, as it was written.
std::optional<qint64> exactInteger(const QJsonValue& value);

// Reads an object the way the runner does: a field left out or null reads as empty, and one of
// the wrong type spoils the whole object, as a required one that is missing does.
class JsonFields {
public:
    explicit JsonFields(QJsonObject object) : object_(std::move(object)) {}

    [[nodiscard]] bool isGood() const { return isGood_; }
    void spoil() { isGood_ = false; }
    [[nodiscard]] QJsonValue value(QStringView key) const { return object_.value(key); }
    [[nodiscard]] bool has(QStringView key) const;
    // Spoils the object unless each is there and isn't null. Without this, an answer that says
    // nothing would read as version 0 of an empty document.
    void require(std::initializer_list<QStringView> keys);
    // The same for a field whose null means something.
    void requireKey(QStringView key);

    QString string(QStringView key);
    qint64 integer(QStringView key);
    bool boolean(QStringView key);
    QJsonArray array(QStringView key);

private:
    QJsonObject object_;
    bool isGood_ = true;
};

// Reads an object with T::read. Nothing when there's none, or it doesn't have T's shape.
template <class T> std::optional<T> decoded(const QJsonValue& value) {
    if (!value.isObject() && !value.isNull()) {
        return std::nullopt;
    }
    JsonFields fields(value.toObject());
    T result = T::read(fields);
    if (!fields.isGood()) {
        return std::nullopt;
    }
    return result;
}

template <class T> std::optional<T> optionalField(JsonFields& fields, QStringView key) {
    if (!fields.has(key)) {
        return std::nullopt;
    }
    std::optional<T> result = decoded<T>(fields.value(key));
    if (!result) {
        fields.spoil();
    }
    return result;
}

template <class T> T field(JsonFields& fields, QStringView key) {
    return optionalField<T>(fields, key).value_or(T{});
}

template <class T> std::vector<T> listField(JsonFields& fields, QStringView key) {
    std::vector<T> list;
    const QJsonArray array = fields.array(key);
    for (const auto& item : array) {
        std::optional<T> element = decoded<T>(item);
        if (!element) {
            fields.spoil();
            return {};
        }
        list.push_back(std::move(*element));
    }
    return list;
}

template <class T> QJsonArray jsonList(const std::vector<T>& list) {
    QJsonArray array;
    for (const T& element : list) {
        array.append(element.toJson());
    }
    return array;
}

} // namespace protocol
