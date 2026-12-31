#include "HtmlWriter.h"

#include "../../src/Markdown/Letters.h"

#include <algorithm>
#include <array>
#include <cstdio>
#include <string_view>

namespace transom::checks {

namespace {

// NOLINTBEGIN(modernize-raw-string-literal, performance-inefficient-string-concatenation): it reads as HTML does.

using markdown::Node;
using markdown::NodeId;
using markdown::NodeKind;

std::string escaped(std::string_view text) {
    std::string result;
    for (const char character : text) {
        switch (character) {
        case '&':
            result += "&amp;";
            break;
        case '<':
            result += "&lt;";
            break;
        case '>':
            result += "&gt;";
            break;
        case '"':
            result += "&quot;";
            break;
        default:
            result += character;
        }
    }
    return result;
}

std::string address(std::string_view text) {
    std::string result;
    for (const char character : text) {
        if (markdown::isLetterOrDigit(character) ||
            std::string_view("-_.+!*(),%#@?=;:/,+$~").find(character) != std::string_view::npos) {
            result += character;
        } else if (character == '&') {
            result += "&amp;";
        } else if (character == '\'') {
            result += "&#x27;";
        } else {
            std::array<char, 4> code{};
            std::snprintf(code.data(), code.size(), "%%%02X",
                          static_cast<unsigned>(static_cast<unsigned char>(character)));
            result += code.data();
        }
    }
    return result;
}

// What GitHub's filter leaves out.
std::string filtered(const std::string& html) {
    constexpr std::array<std::string_view, 9> kTags = {"title",   "textarea", "style",  "xmp",      "iframe",
                                                       "noembed", "noframes", "script", "plaintext"};
    std::string result;
    for (std::size_t offset = 0; offset < html.size(); ++offset) {
        bool isFiltered = false;
        if (html[offset] == '<') {
            const std::size_t name = offset + (offset + 1 < html.size() && html[offset + 1] == '/' ? 2 : 1);
            for (const std::string_view tag : kTags) {
                const std::string_view rest = std::string_view(html).substr(std::min(name, html.size()));
                isFiltered = isFiltered || (markdown::startsWithIgnoringCase(rest, tag) && rest.size() > tag.size() &&
                                            (markdown::isSpace(rest[tag.size()]) || rest[tag.size()] == '>'));
            }
        }
        result += isFiltered ? "&lt;" : std::string(1, html[offset]);
    }
    return result;
}

class Writer {
public:
    Writer(const markdown::Tree& tree, bool filtersTags) : tree_(tree), filtersTags_(filtersTags) {}

    std::string write() {
        writeAll(markdown::Tree::kRoot);
        if (!tree_.usedFootnotes.empty()) {
            text_ += "<section class=\"footnotes\" data-footnotes>\n<ol>\n";
            for (const NodeId id : tree_.usedFootnotes) {
                writeFootnote(id);
            }
            text_ += "</ol>\n</section>\n";
        }
        return text_;
    }

private:
    void startLine() {
        if (!text_.empty() && text_.back() != '\n') {
            text_ += '\n';
        }
    }

    void writeAll(NodeId from) {
        tree_.walk(from, [&](NodeId id, bool isEntering) {
            if (imageDepth_ > 0) {
                writeInImage(tree_[id], isEntering);
            } else {
                visit(id, isEntering);
            }
        });
    }

    // Only its text is left, as what describes it.
    void writeInImage(const Node& node, bool isEntering) {
        if (node.kind == NodeKind::Image) {
            imageDepth_ += isEntering ? 1 : -1;
            if (imageDepth_ == 0) {
                text_ += "\"" + title(node) + " />";
            }
        } else if (isEntering && node.kind == NodeKind::Text) {
            text_ += escaped(node.literal);
        } else if (isEntering && node.kind == NodeKind::CodeSpan) {
            text_ += escaped(node.content.text());
        } else if (isEntering && node.kind == NodeKind::SoftBreak) {
            text_ += '\n';
        }
    }

    static std::string title(const Node& node) {
        return node.title.empty() ? "" : " title=\"" + escaped(node.title) + "\"";
    }

    void block(bool isEntering, const std::string& tag, const std::string& attributes = "", bool hasLines = false) {
        if (isEntering) {
            startLine();
            text_ += "<" + tag + attributes + ">" + (hasLines ? "\n" : "");
        } else {
            if (hasLines) {
                startLine();
            }
            text_ += "</" + tag + ">\n";
        }
    }

    void inlined(bool isEntering, const std::string& tag) { text_ += (isEntering ? "<" : "</") + tag + ">"; }

    void visit(NodeId id, bool isEntering) {
        const Node& node = tree_[id];
        switch (node.kind) {
        case NodeKind::BlockQuote:
            block(isEntering, "blockquote", node.alert.empty() ? "" : " class=\"" + node.alert + "\"", true);
            return;
        case NodeKind::List: {
            const bool startsLater = node.marker.isOrdered && node.marker.start != 1;
            block(isEntering, node.marker.isOrdered ? "ol" : "ul",
                  startsLater ? " start=\"" + std::to_string(node.marker.start) + "\"" : "", true);
            return;
        }
        case NodeKind::Item:
            block(isEntering, "li");
            if (isEntering && node.task != markdown::TaskState::None) {
                text_ += node.task == markdown::TaskState::Done
                             ? "<input type=\"checkbox\" checked=\"\" disabled=\"\" /> "
                             : "<input type=\"checkbox\" disabled=\"\" /> ";
            }
            return;
        case NodeKind::Heading:
            block(isEntering, "h" + std::to_string(node.level));
            return;
        case NodeKind::Paragraph:
            writeParagraph(id, isEntering);
            return;
        case NodeKind::Table:
        case NodeKind::TableRow:
        case NodeKind::TableCell:
            writeTable(id, isEntering);
            return;
        case NodeKind::Emphasis:
            inlined(isEntering, "em");
            return;
        case NodeKind::Strong:
            inlined(isEntering, "strong");
            return;
        case NodeKind::Strikethrough:
            inlined(isEntering, "del");
            return;
        case NodeKind::Link:
            text_ += isEntering ? "<a href=\"" + address(node.literal) + "\"" + title(node) + ">" : "</a>";
            return;
        default:
            if (isEntering) {
                writeLeaf(node);
            }
        }
    }

    void writeParagraph(NodeId id, bool isEntering) {
        const Node& node = tree_[id];
        const NodeId list = node.parent == markdown::kNoNode ? node.parent : tree_[node.parent].parent;
        const bool isTight = list != markdown::kNoNode && tree_[list].kind == NodeKind::List && tree_[list].isTight;
        if (!isTight) {
            if (!isEntering && id == lastInFootnote_) {
                text_ += " " + returns_;
                returns_.clear();
            }
            block(isEntering, "p");
        }
    }

    void writeTable(NodeId id, bool isEntering) {
        const Node& node = tree_[id];
        if (node.kind == NodeKind::Table) {
            if (!isEntering && tree_[node.firstChild].next != markdown::kNoNode) {
                block(false, "tbody");
            }
            block(isEntering, "table", "", isEntering);
            return;
        }
        if (node.kind == NodeKind::TableRow) {
            const bool isFirst = node.previous != markdown::kNoNode && tree_[node.previous].isHeader;
            if (isEntering && (node.isHeader || isFirst)) {
                block(true, node.isHeader ? "thead" : "tbody", "", true);
            }
            block(isEntering, "tr", "", isEntering);
            if (!isEntering && node.isHeader) {
                block(false, "thead");
            }
            return;
        }
        constexpr std::array<std::string_view, 4> kAlignments = {"", " align=\"left\"", " align=\"center\"",
                                                                 " align=\"right\""};
        block(isEntering, node.isHeader ? "th" : "td",
              std::string(kAlignments.at(static_cast<std::size_t>(node.alignment))));
    }

    void writeLeaf(const Node& node) {
        switch (node.kind) {
        case NodeKind::Rule:
            startLine();
            text_ += "<hr />\n";
            break;
        case NodeKind::CodeBlock: {
            startLine();
            const std::string language = node.literal.substr(0, node.literal.find_first_of(" \t"));
            text_ += "<pre><code" + (language.empty() ? "" : " class=\"language-" + escaped(language) + "\"") + ">" +
                     escaped(node.content.text()) + "</code></pre>\n";
            break;
        }
        case NodeKind::HtmlBlock:
            startLine();
            text_ += html(node) + "\n";
            break;
        case NodeKind::Text:
            text_ += escaped(node.literal);
            break;
        case NodeKind::SoftBreak:
            text_ += '\n';
            break;
        case NodeKind::HardBreak:
            text_ += "<br />\n";
            break;
        case NodeKind::CodeSpan: {
            std::string code = node.content.text();
            std::ranges::replace(code, '\n', ' ');
            text_ += "<code>" + escaped(code) + "</code>";
            break;
        }
        case NodeKind::Html:
            text_ += html(node);
            break;
        case NodeKind::Image:
            text_ += "<img src=\"" + address(node.literal) + "\" alt=\"";
            imageDepth_ = 1;
            break;
        case NodeKind::FootnoteReference: {
            const std::string label = address(node.label);
            text_ += "<sup class=\"footnote-ref\"><a href=\"#fn-" + label + "\" id=\"fnref-" + label +
                     (node.referenceNumber > 1 ? "-" + std::to_string(node.referenceNumber) : "") +
                     "\" data-footnote-ref>" + std::to_string(node.number) + "</a></sup>";
            break;
        }
        default:
            break;
        }
    }

    [[nodiscard]] std::string html(const Node& node) const {
        return filtersTags_ ? filtered(node.content.text()) : node.content.text();
    }

    void writeFootnote(NodeId id) {
        const Node& node = tree_[id];
        const std::string label = address(node.label);
        const std::string number = std::to_string(node.number);
        text_ += "<li id=\"fn-" + label + "\">\n";
        for (int index = 1; index <= node.referenceNumber; ++index) {
            const std::string suffix = index > 1 ? "-" + std::to_string(index) : "";
            returns_ += (index > 1 ? " " : "") + std::string("<a href=\"#fnref-") + label + suffix +
                        "\" class=\"footnote-backref\" data-footnote-backref data-footnote-backref-idx=\"" + number +
                        suffix + "\" aria-label=\"Back to reference " + number + suffix + "\">↩" +
                        (index > 1 ? "<sup class=\"footnote-ref\">" + std::to_string(index) + "</sup>" : "") + "</a>";
        }
        const NodeId last = node.lastChild;
        lastInFootnote_ =
            last != markdown::kNoNode && tree_[last].kind == NodeKind::Paragraph ? last : markdown::kNoNode;
        for (NodeId child = node.firstChild; child != markdown::kNoNode; child = tree_[child].next) {
            writeAll(child);
        }
        if (!returns_.empty()) {
            text_ += returns_ + "\n";
            returns_.clear();
        }
        lastInFootnote_ = markdown::kNoNode;
        text_ += "</li>\n";
    }

    const markdown::Tree& tree_;
    bool filtersTags_;
    std::string text_;
    int imageDepth_ = 0;
    NodeId lastInFootnote_ = markdown::kNoNode;
    std::string returns_;
};

// NOLINTEND(modernize-raw-string-literal, performance-inefficient-string-concatenation)

} // namespace

std::string htmlOf(const markdown::Tree& tree, bool filtersTags) {
    return Writer(tree, filtersTags).write();
}

} // namespace transom::checks
