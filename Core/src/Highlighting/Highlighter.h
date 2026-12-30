#pragma once

#include "SyntaxTree.h"
#include "TransomCore/ParseJob.h"
#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"
#include "TransomCore/Styles.h"

#include <cstdint>
#include <span>
#include <vector>

namespace transom {

using LineStyles = std::vector<StyleSpan>;

// A document's highlighting. It keeps the styles of the lines on screen, and works out again only those an
// edit changed.
class Highlighter {
public:
    explicit Highlighter(std::int32_t grammar) : tree_(grammar) {}

    void edit(const Rope& before, const Rope& after, const TextEdit& edit);
    // Reads the lines' styles, first parsing what was edited when that's quick. When it isn't, their old
    // styles stay until a job has run. The ranges are in order, with more than one when lines are folded.
    void prepare(const Rope& text, std::span<const LineRange> shown);
    // The spans of a prepared line, in bytes from its start.
    [[nodiscard]] const LineStyles& line(LineIndex line) const;
    // Whether something that can be folded starts in a prepared line.
    [[nodiscard]] bool startsFold(LineIndex line) const;

    [[nodiscard]] bool needsJob() const { return needsJob_ && !isJobRunning_; }
    ParseJob* startJob(const Rope& text);
    void finishJob(ParseJob& job);

    // Nothing until all that was edited has been parsed, since a tree from before says nothing sure.
    [[nodiscard]] const SyntaxTree* currentTree() const { return tree_.isCurrent() ? &tree_ : nullptr; }
    // Also when it isn't current. Then it's right about everything but what was just edited.
    [[nodiscard]] const SyntaxTree& tree() const { return tree_; }

    [[nodiscard]] std::vector<Fold> folds(const Rope& text, LineIndex first, LineIndex end) const;
    // Straight from the tree, for tests to compare with what was kept.
    [[nodiscard]] std::vector<LineStyles> read(const Rope& text, LineIndex first, LineIndex end) const;

private:
    static std::uint64_t nextId();
    void forgetChanged(const Rope& text);
    struct KeptLine {
        LineIndex line;
        LineStyles styles;
        bool startsFold = false;
    };
    [[nodiscard]] const KeptLine* kept(LineIndex line) const;

    // Tells its own jobs from those of a highlighter that's gone.
    std::uint64_t id_ = nextId();
    SyntaxTree tree_;
    bool hasStyles_ = false;
    bool needsJob_ = false;
    bool isJobRunning_ = false;
    struct Edited {
        Rope before;
        Rope after;
        TextEdit edit;
    };
    // Since the running job took its copy.
    std::vector<Edited> editsDuringJob_;

    // By line, which needn't be next to each other.
    std::vector<KeptLine> kept_;
};

} // namespace transom
