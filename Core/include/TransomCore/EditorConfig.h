#pragma once

#include "TransomCore/Document.h"

#include <cstdint>
#include <map>
#include <memory>
#include <optional>
#include <string>
#include <vector>

namespace transom {

// What `.editorconfig` files say about one file, as https://spec.editorconfig.org describes. Anything they
// leave out, or give a value that isn't one, stays as it was found in the file.
class EditorConfigSettings {
public:
    explicit EditorConfigSettings(std::map<std::string, std::string> values);
    EditorConfigSettings() = default;

    [[nodiscard]] Indentation indentation(Indentation found) const;
    // Classic Mac OS's `cr` isn't one that Transom writes.
    [[nodiscard]] bool hasLineEnding() const { return lineEnding_.has_value(); }
    [[nodiscard]] LineEnding lineEnding(LineEnding found) const { return lineEnding_.value_or(found); }
    // The column its lines should end by, or 0 for `off`.
    [[nodiscard]] std::int32_t maxLineLength(std::int32_t found) const;
    // As the protocol names it, or empty.
    [[nodiscard]] std::string encoding() const { return encoding_; }
    [[nodiscard]] SaveRules saveRules() const;
    // The encoding to change a file to when it's saved, or empty to leave it, as when it can't hold the text.
    [[nodiscard]] std::string encodingToSaveIn(const Rope& text, const std::string& current) const;

private:
    [[nodiscard]] std::optional<int> number(const std::string& name) const;
    [[nodiscard]] std::string word(const std::string& name) const;

    std::map<std::string, std::string> values_;
    std::optional<LineEnding> lineEnding_;
    std::string encoding_;
};

class EditorConfig {
public:
    // The nearest to the file first. Those after one that says `root = true` don't count.
    void addFile(const std::string& path, const std::string& text);
    [[nodiscard]] EditorConfigSettings settings(const std::string& path) const;

private:
    struct Section {
        std::string pattern;
        std::vector<std::pair<std::string, std::string>> values;
    };
    struct File {
        std::string folder;
        std::vector<Section> sections;
    };
    bool isComplete_ = false;
    std::vector<File> files_;
};

// Whether a section's name, such as `*.{js,ts}`, covers a path that's relative to the folder of its file.
bool editorConfigMatches(const std::string& pattern, const std::string& path);

} // namespace transom
