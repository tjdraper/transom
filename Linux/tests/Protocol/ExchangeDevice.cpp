#include "Protocol/ExchangeDevice.h"

#include <QJsonArray>
#include <QJsonDocument>

using namespace protocol;

namespace {

Changes changesFrom(const QJsonValue& list) {
    Changes changes;
    const QJsonArray array = list.toArray();
    for (const auto& item : array) {
        changes.push_back(decoded<Change>(item).value_or(Change{}));
    }
    return changes;
}

QString written(const QJsonValue& value) {
    return QString::fromUtf8(QJsonDocument(value.toObject()).toJson(QJsonDocument::Compact));
}

} // namespace

ExchangeDevice::ExchangeDevice(const QString& name, const QJsonObject& connection, ExchangeNames& names)
    : names_(names) {
    const QJsonObject client = connection[u"client"].toObject();
    options_.client = {.kind = client[u"kind"].toString(),
                       .version = client[u"version"].toString(),
                       .platform = client[u"platform"].toString()};
    options_.interactive = connection[u"interactive"].toBool();
    options_.newId = [name, made = std::make_shared<int>(0)] { return QStringLiteral("%1-%2").arg(name).arg(++*made); };
    if (connection[u"transport"].toString() == u"tls") {
        options_.identity = std::make_shared<Identity>(Identity{
            .deviceId = connection[u"deviceId"].toString(),
            .keyHash = connection[u"keyHash"].toString(),
            .sign = [](const QByteArray& text) { return QStringLiteral("signed ") + QString::fromUtf8(text); }});
    }
    session_ = std::make_unique<RunnerSession>(options_);
    session_->connected();
}

std::shared_ptr<OpenDocument> ExchangeDevice::document(const QJsonValue& id) {
    return session_->document(id.toString());
}

Failure ExchangeDevice::take(const QJsonObject& step) {
    if (step.contains(u"client")) {
        isHeld_ = false;
        return expect(step[u"client"].toObject());
    }
    if (step.contains(u"runner")) {
        if (Failure failure = expectNothing()) {
            return failure;
        }
        return receive(names_.filled(step[u"runner"]).toObject());
    }
    if (step.contains(u"types")) {
        isHeld_ = true;
        const auto typed = document(step[u"types"][u"documentId"]);
        if (!typed || typed->type(changesFrom(step[u"types"][u"changes"])) != TypingResult::Made) {
            return QStringLiteral("couldn't type");
        }
    } else if (step.contains(u"saves")) {
        isHeld_ = true;
        std::vector<std::shared_ptr<OpenDocument>> documents;
        const QJsonArray ids = step[u"saves"][u"documentIds"].toArray();
        for (const auto& id : ids) {
            const auto saved = document(id);
            if (!saved) {
                return QStringLiteral("hasn't opened %1").arg(id.toString());
            }
            documents.push_back(saved);
        }
        session_->save(documents);
    } else if (step.contains(u"resolves")) {
        isHeld_ = true;
        const QJsonValue resolves = step[u"resolves"];
        const auto resolved = document(resolves[u"documentId"]);
        if (!resolved || !resolved->resolve(resolves[u"conflictIds"].toVariant().toStringList(),
                                            changesFrom(resolves[u"changes"]))) {
            return QStringLiteral("couldn't resolve");
        }
    } else if (step.contains(u"reverts")) {
        isHeld_ = true;
        const auto reverted = document(step[u"reverts"][u"documentId"]);
        if (!reverted || !reverted->revert()) {
            return QStringLiteral("couldn't revert");
        }
    } else if (step.contains(u"scrolls")) {
        const auto scrolled = document(step[u"scrolls"][u"documentId"]);
        if (!scrolled) {
            return QStringLiteral("hasn't opened what it scrolls in");
        }
        scrolled->want({step[u"scrolls"][u"line"].toInteger()});
    } else if (step[u"drops"].toBool()) {
        session_->disconnected();
        ids_.clear();
    } else if (step[u"connects"].toBool()) {
        session_->connected();
    } else if (step[u"relaunches"].toBool()) {
        return relaunch();
    } else if (step.contains(u"shows")) {
        return shows(step[u"shows"].toObject());
    } else {
        return QStringLiteral("the step does nothing");
    }
    return std::nullopt;
}

Failure ExchangeDevice::relaunch() {
    const auto kept = keptFromJson(keptToJson(session_->kept()));
    if (!kept) {
        return QStringLiteral("the kept edits couldn't be read back");
    }
    session_ = std::make_unique<RunnerSession>(options_, *kept);
    ids_.clear();
    return std::nullopt;
}

Failure ExchangeDevice::expectNothing() {
    if (isHeld_) {
        return std::nullopt;
    }
    const Outgoing outgoing = session_->next();
    if (outgoing.problem) {
        return outgoing.problem;
    }
    if (outgoing.message) {
        return QStringLiteral("sent %1, which the exchange doesn't have")
            .arg(QString::fromUtf8(outgoing.message->toJson()));
    }
    return std::nullopt;
}

Failure ExchangeDevice::expect(const QJsonObject& message) {
    const QString method = message[u"method"].toString();
    Outgoing outgoing = session_->next();
    if (!outgoing.message && !outgoing.problem) {
        if (Failure failure = ask(method, names_.filled(message[u"params"]).toObject())) {
            return failure;
        }
        outgoing = session_->next();
    }
    if (outgoing.problem) {
        return outgoing.problem;
    }
    if (!outgoing.message) {
        return QStringLiteral("has nothing to send, not %1").arg(method);
    }
    // Read back from the bytes, as the runner would.
    const std::optional<MessageEnvelope> got = MessageEnvelope::decode(outgoing.message->toJson());
    if (!got) {
        return QStringLiteral("sent a message that can't be read");
    }
    if (got->method != method) {
        return QStringLiteral("sent %1, not %2").arg(QString::fromUtf8(outgoing.message->toJson()), method);
    }
    if (got->id) {
        ids_[message[u"id"].toInteger()] = *got->id;
    }

    QJsonObject wantParams = message[u"params"].toObject();
    QJsonObject gotParams = got->params.toObject();
    if (method == u"document/edit") {
        const auto edited = document(wantParams[u"documentId"]);
        if (!edited) {
            return QStringLiteral("hasn't opened the document it edits");
        }
        const auto sent = applied(edited->sharedText(), changesFrom(gotParams[u"changes"]));
        const auto wanted = applied(edited->sharedText(), changesFrom(wantParams[u"changes"]));
        // Two ways of writing the same edit are both right.
        if (!sent || !wanted || sent->string() != wanted->string()) {
            return QStringLiteral("sent the changes of %1, not of %2").arg(written(gotParams), written(wantParams));
        }
        wantParams.remove(u"changes");
        gotParams.remove(u"changes");
    }
    if (method != u"cancel" && !names_.matches(wantParams, gotParams)) {
        return QStringLiteral("sent %1 %2, not %3").arg(method, written(gotParams), written(wantParams));
    }
    return std::nullopt;
}

// Asks for what a session never asks for by itself.
Failure ExchangeDevice::ask(const QString& method, const QJsonObject& params) {
    if (method == u"document/open") {
        session_->open(params[u"path"].toString(), params[u"largest"].toInteger());
    } else if (method == u"document/close") {
        const auto closed = document(params[u"documentId"]);
        if (!closed) {
            return QStringLiteral("hasn't opened the document it closes");
        }
        closed->close();
    } else if (method == u"document/setEncoding") {
        const auto encoded = document(params[u"documentId"]);
        if (!encoded || !encoded->setEncoding(params[u"encoding"].toString(), params[u"reread"].toBool())) {
            return QStringLiteral("couldn't set the encoding");
        }
    } else if (method == u"cancel") {
        session_->cancel(ids_[params[u"id"].toInteger()]);
    } else if (method == u"hello" || method == u"auth/signIn" || method == u"document/edit" ||
               method == u"document/upload" || method == u"document/read") {
        return QStringLiteral("should have sent %1 by itself").arg(method);
    } else {
        session_->request(method, params);
    }
    return std::nullopt;
}

Failure ExchangeDevice::receive(const QJsonObject& message) {
    QJsonObject numbered = message;
    if (message.contains(u"id")) {
        const auto found = ids_.find(message[u"id"].toInteger());
        if (found == ids_.end()) {
            return QStringLiteral("didn't send the request that's answered");
        }
        numbered[u"id"] = found->second;
    }
    const auto envelope = MessageEnvelope::decode(QJsonDocument(numbered).toJson(QJsonDocument::Compact));
    if (!envelope) {
        return QStringLiteral("the runner's message can't be read");
    }
    // A refused sign-in ends the conversation, which the exchange shows as the connection dropping.
    const Problem problem = session_->receive(*envelope);
    return envelope->error ? std::nullopt : problem;
}

Failure ExchangeDevice::shows(const QJsonObject& want) {
    if (want.contains(u"agreement")) {
        const auto agreement = session_->agreement();
        const QString wanted = want[u"agreement"].toString();
        const bool isSame = (agreement == ProtocolAgreement::Compatible && wanted == u"compatible") ||
                            (agreement == ProtocolAgreement::UpdateApp && wanted == u"updateApp") ||
                            (agreement == ProtocolAgreement::UpdateRunner && wanted == u"updateRunner");
        return isSame ? std::nullopt : Failure(QStringLiteral("doesn't say %1").arg(wanted));
    }
    const auto shown = document(want[u"documentId"]);
    if (!shown) {
        return QStringLiteral("hasn't opened the document it shows");
    }
    // Up to the first part that hasn't arrived.
    const transom::MissingText gap = shown->text().nextMissing({0});
    const transom::ByteOffset end = gap.isFound ? gap.range.start : shown->text().endOffset();
    const QString text = stringFromUtf8(shown->text().string({.start = {0}, .end = end}));
    if (text != want[u"text"].toString()) {
        return QStringLiteral("shows \"%1\", not \"%2\"").arg(text, want[u"text"].toString());
    }
    if (shown->state().unsaved != want[u"unsaved"].toBool()) {
        return QStringLiteral("has unsaved wrong");
    }
    QStringList others;
    for (const Conflict& conflict : shown->state().conflicts) {
        if (!conflict.other.text) {
            return QStringLiteral("has a conflict with no other text");
        }
        others.append(stringFromUtf8(*conflict.other.text));
    }
    if (others != want[u"conflicts"].toVariant().toStringList()) {
        return QStringLiteral("has the conflicts %1").arg(others.join(u", "));
    }
    return std::nullopt;
}
