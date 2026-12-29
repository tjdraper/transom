#include "tree_sitter/parser.h"

#include <wctype.h>

enum TokenType {
    DESCENDANT_OP,
    PSEUDO_CLASS_SELECTOR_COLON,
    ERROR_RECOVERY,
    DECLARATION_COLON,
};

static inline void advance(TSLexer *lexer) { lexer->advance(lexer, false); }

static inline void skip(TSLexer *lexer) { lexer->advance(lexer, true); }

// Whether the value after a declaration's `:` is itself a block, as in `--mixin: { a: b }`. No selector has `:{`.
static bool starts_block(TSLexer *lexer) {
    while (iswspace(lexer->lookahead)) {
        advance(lexer);
    }
    return lexer->lookahead == '{';
}

// Whether a `{` comes before the next `;`, `}` or end of file. Those characters do not count inside a string, a comment
// or an escape. A string ends at a newline, so an unclosed quote cannot swallow the rest of the file.
static bool opens_block(TSLexer *lexer) {
    int32_t quote = 0;
    bool in_comment = false;
    while (!lexer->eof(lexer)) {
        int32_t c = lexer->lookahead;
        if (in_comment) {
            advance(lexer);
            if (c == '*' && lexer->lookahead == '/') {
                advance(lexer);
                in_comment = false;
            }
            continue;
        }
        if (c == '\\') {
            advance(lexer);
            if (!lexer->eof(lexer)) {
                advance(lexer);
            }
            continue;
        }
        if (quote) {
            if (c == quote || c == '\n') {
                quote = 0;
            }
            advance(lexer);
            continue;
        }
        if (c == '{') {
            return true;
        }
        if (c == ';' || c == '}') {
            return false;
        }
        advance(lexer);
        if (c == '"' || c == '\'') {
            quote = c;
        } else if (c == '/' && lexer->lookahead == '*') {
            advance(lexer);
            in_comment = true;
        }
    }
    return false;
}

void *tree_sitter_css_external_scanner_create() { return NULL; }

void tree_sitter_css_external_scanner_destroy(void *payload) {}

unsigned tree_sitter_css_external_scanner_serialize(void *payload, char *buffer) { return 0; }

void tree_sitter_css_external_scanner_deserialize(void *payload, const char *buffer, unsigned length) {}

bool tree_sitter_css_external_scanner_scan(void *payload, TSLexer *lexer, const bool *valid_symbols) {
    if (valid_symbols[ERROR_RECOVERY]) {
        return false;
    }

    if (iswspace(lexer->lookahead) && valid_symbols[DESCENDANT_OP]) {
        lexer->result_symbol = DESCENDANT_OP;

        skip(lexer);
        while (iswspace(lexer->lookahead)) {
            skip(lexer);
        }
        lexer->mark_end(lexer);

        if (lexer->lookahead == '#' || lexer->lookahead == '.' || lexer->lookahead == '[' || lexer->lookahead == '-' ||
            lexer->lookahead == '*' || lexer->lookahead == '&' ||
            lexer->lookahead == '_' || lexer->lookahead == '\\' || lexer->lookahead >= 0xA0 ||
            iswalnum(lexer->lookahead)) {
            return true;
        }

        if (lexer->lookahead == ':') {
            advance(lexer);
            if (iswspace(lexer->lookahead)) {
                return false;
            }
            if (!valid_symbols[DECLARATION_COLON]) {
                return true;
            }
            return !starts_block(lexer) && opens_block(lexer);
        }
    }

    if (valid_symbols[PSEUDO_CLASS_SELECTOR_COLON]) {
        while (iswspace(lexer->lookahead)) {
            skip(lexer);
        }
        if (lexer->lookahead == ':') {
            advance(lexer);
            if (lexer->lookahead == ':') {
                return false;
            }
            lexer->mark_end(lexer);
            lexer->result_symbol = PSEUDO_CLASS_SELECTOR_COLON;

            // Selector-only contexts, such as @custom-variant, can end with `;`.
            // Only look ahead for a block when a declaration is also possible.
            if (!valid_symbols[DECLARATION_COLON]) {
                return true;
            }
            // A `{` indicates a pseudo class selector, a `;` or `}` indicates a property.
            return !starts_block(lexer) && opens_block(lexer);
        }
    }

    return false;
}
