#include <stdio.h>
#include <string.h>
#include "tree_sitter/alloc.h"
#include "tree_sitter/parser.h"
#include <wctype.h>

enum TokenType {
  BLOCK_COMMENT_START,
  BLOCK_COMMENT_CONTENT,
  BLOCK_COMMENT_END,

  BLOCK_STRING_START,
  BLOCK_STRING_CONTENT,
  BLOCK_STRING_END,

  DOUBLE_QUOTE_STRING_CONTENT,
  SINGLE_QUOTE_STRING_CONTENT,

  UNTERMINATED_LONG_BRACKET,
};

static inline void consume(TSLexer *lexer) { lexer->advance(lexer, false); }

static inline void skip(TSLexer *lexer) { lexer->advance(lexer, true); }

static inline bool consume_char(char c, TSLexer *lexer) {
  if (lexer->lookahead != c) {
    return false;
  }

  consume(lexer);
  return true;
}

static inline size_t consume_and_count_char(char c, TSLexer *lexer) {
  size_t count = 0;
  while (lexer->lookahead == c) {
    ++count;
    consume(lexer);
  }
  return count;
}

static inline void skip_whitespaces(TSLexer *lexer) {
  while (iswspace(lexer->lookahead)) {
    skip(lexer);
  }
}

typedef struct {
  size_t level_count;
} Scanner;

static inline void reset_state(Scanner *scanner) { scanner->level_count = 0; }

void *tree_sitter_lua_external_scanner_create() {
  Scanner *scanner = ts_calloc(1, sizeof(Scanner));
  return scanner;
}

void tree_sitter_lua_external_scanner_destroy(void *payload) {
  Scanner *scanner = (Scanner *)payload;
  ts_free(scanner);
}

unsigned tree_sitter_lua_external_scanner_serialize(void *payload, char *buffer) {
  Scanner *scanner = (Scanner *)payload;
  memcpy(buffer, &scanner->level_count, sizeof(scanner->level_count));
  return sizeof(scanner->level_count);
}

void tree_sitter_lua_external_scanner_deserialize(void *payload, const char *buffer, unsigned length) {
  Scanner *scanner = (Scanner *)payload;
  reset_state(scanner);
  if (length == sizeof(scanner->level_count)) {
    memcpy(&scanner->level_count, buffer, length);
  }
}

static bool scan_block_start(Scanner *scanner, TSLexer *lexer) {
  if (consume_char('[', lexer)) {
    size_t level = consume_and_count_char('=', lexer);

    if (consume_char('[', lexer)) {
      scanner->level_count = level;
      return true;
    }
  }

  return false;
}

static bool scan_block_end(Scanner *scanner, TSLexer *lexer) {
  if (consume_char(']', lexer)) {
    size_t level = consume_and_count_char('=', lexer);

    if (scanner->level_count == level && consume_char(']', lexer)) {
      return true;
    }
  }

  return false;
}

static bool scan_block_content(Scanner *scanner, TSLexer *lexer) {
  while (!lexer->eof(lexer)) {
    if (lexer->lookahead == ']') {
      lexer->mark_end(lexer);

      if (scan_block_end(scanner, lexer)) {
        return true;
      }
    } else {
      consume(lexer);
    }
  }

  return false;
}

// Content of a long bracket. Outside error recovery an unclosed one becomes a token that no rule takes: returning false
// would rescan to the end of the file from every later opener, which is quadratic. ~keep
static bool scan_long_content(Scanner *scanner, TSLexer *lexer, TSSymbol symbol, bool recovering) {
  if (scan_block_content(scanner, lexer)) {
    lexer->result_symbol = symbol;
    return true;
  }
  if (recovering) {
    return false;
  }
  lexer->mark_end(lexer);
  reset_state(scanner);
  lexer->result_symbol = UNTERMINATED_LONG_BRACKET;
  return true;
}

static bool scan_comment_start(Scanner *scanner, TSLexer *lexer) {
  if (consume_char('-', lexer) && consume_char('-', lexer)) {
    lexer->mark_end(lexer);

    if (scan_block_start(scanner, lexer)) {
      lexer->mark_end(lexer);
      lexer->result_symbol = BLOCK_COMMENT_START;
      return true;
    }
  }

  return false;
}

static bool scan_quote_string_content(char ending_char, TSLexer *lexer) {
  bool has_content = false;

  while (!lexer->eof(lexer) && lexer->lookahead != ending_char && lexer->lookahead != '\\') {
    has_content = true;
    consume(lexer);
  }

  return has_content;
}

bool tree_sitter_lua_external_scanner_scan(void *payload, TSLexer *lexer, const bool *valid_symbols) {
  Scanner *scanner = (Scanner *)payload;

  // Every symbol is valid during error recovery, where quoted content would swallow the code after the error. ~keep
  bool recovering = valid_symbols[DOUBLE_QUOTE_STRING_CONTENT] && valid_symbols[SINGLE_QUOTE_STRING_CONTENT];

  if (!recovering && valid_symbols[DOUBLE_QUOTE_STRING_CONTENT] && scan_quote_string_content('"', lexer)) {
    lexer->result_symbol = DOUBLE_QUOTE_STRING_CONTENT;
    return true;
  }

  if (!recovering && valid_symbols[SINGLE_QUOTE_STRING_CONTENT] && scan_quote_string_content('\'', lexer)) {
    lexer->result_symbol = SINGLE_QUOTE_STRING_CONTENT;
    return true;
  }

  if (valid_symbols[BLOCK_STRING_END] && scan_block_end(scanner, lexer)) {
    reset_state(scanner);
    lexer->result_symbol = BLOCK_STRING_END;
    return true;
  }

  if (valid_symbols[BLOCK_STRING_CONTENT]) {
    return scan_long_content(scanner, lexer, BLOCK_STRING_CONTENT, recovering);
  }

  if (valid_symbols[BLOCK_COMMENT_END] && scan_block_end(scanner, lexer)) {
    reset_state(scanner);
    lexer->result_symbol = BLOCK_COMMENT_END;
    return true;
  }

  if (valid_symbols[BLOCK_COMMENT_CONTENT]) {
    return scan_long_content(scanner, lexer, BLOCK_COMMENT_CONTENT, recovering);
  }

  skip_whitespaces(lexer);

  if (valid_symbols[BLOCK_STRING_START] && lexer->lookahead == '[') {
    // A lone `[` has been consumed when this fails, so nothing else may be matched from here. ~keep
    lexer->result_symbol = BLOCK_STRING_START;
    return scan_block_start(scanner, lexer);
  }

  if (valid_symbols[BLOCK_COMMENT_START]) {
    if (scan_comment_start(scanner, lexer)) {
      return true;
    }
  }

  return false;
}
