// External scanner for the L2 grammar: the column-0 `end` the compiler
// decides by line, and an elif's `if`.
//
//   _definition_end  an `end` in column 0, where a definition can end
//   _implicit_end    zero width, before an `end` (or `;`) in column 0 while
//                    blocks are still open: closes them one at a time, so
//                    the definition ends at that `end` whatever came before
//   _chain_if        the first `if` after an `elif` in its block (where
//                    the grammar allows one): it continues the chain, one
//                    `end` closes all
//
// The scanner keeps no state: everything it needs is at the token.

#include "tree_sitter/parser.h"

#include <stdbool.h>
#include <stdint.h>
#include <string.h>

enum TokenType {
  DEFINITION_END,
  IMPLICIT_END,
  CHAIN_IF,
  ERROR_SENTINEL,
};

void *tree_sitter_l2_external_scanner_create(void) { return NULL; }

void tree_sitter_l2_external_scanner_destroy(void *payload) { (void)payload; }

unsigned tree_sitter_l2_external_scanner_serialize(void *payload, char *buffer) {
  (void)payload;
  (void)buffer;
  return 0;
}

void tree_sitter_l2_external_scanner_deserialize(void *payload, const char *buffer, unsigned length) {
  (void)payload;
  (void)buffer;
  (void)length;
}

static bool is_space(int32_t c) {
  return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == '\v';
}

// Characters that end a word: whitespace, comments, quotes, separators.
static bool is_delimiter(int32_t c) {
  return c == 0 || is_space(c) || (c < 128 && strchr("#\"'`()[]{};,", (int)c) != NULL);
}

#define WORD_MAX 16

// Reads the word at the lexer's position into buf (truncated, NUL
// terminated; longer words come back as "" since no keyword is that long).
static void read_word(TSLexer *lexer, char *buf) {
  unsigned len = 0;
  bool too_long = false;
  while (!lexer->eof(lexer) && !is_delimiter(lexer->lookahead)) {
    if (len < WORD_MAX - 1 && lexer->lookahead < 128) {
      buf[len++] = (char)lexer->lookahead;
    } else {
      too_long = true;
    }
    lexer->advance(lexer, false);
  }
  buf[too_long ? 0 : len] = '\0';
}

bool tree_sitter_l2_external_scanner_scan(void *payload, TSLexer *lexer, const bool *valid_symbols) {
  (void)payload;
  // Error recovery marks every token valid: leave it to the internal lexer.
  if (valid_symbols[ERROR_SENTINEL]) {
    return false;
  }
  bool want_end = valid_symbols[DEFINITION_END] || valid_symbols[IMPLICIT_END];
  if (!want_end && !valid_symbols[CHAIN_IF]) {
    return false;
  }

  while (is_space(lexer->lookahead)) {
    lexer->advance(lexer, true);
  }
  if (lexer->eof(lexer)) {
    return false;
  }
  bool column_zero = lexer->get_column(lexer) == 0;
  // A zero-width token ends here; a longer one marks its end again.
  lexer->mark_end(lexer);

  if (valid_symbols[IMPLICIT_END] && column_zero && lexer->lookahead == ';') {
    lexer->result_symbol = IMPLICIT_END;
    return true;
  }

  char word[WORD_MAX];
  read_word(lexer, word);

  if (want_end && column_zero && strcmp(word, "end") == 0) {
    if (valid_symbols[DEFINITION_END]) {
      lexer->mark_end(lexer);
      lexer->result_symbol = DEFINITION_END;
    } else {
      lexer->result_symbol = IMPLICIT_END;
    }
    return true;
  }
  if (valid_symbols[CHAIN_IF] && strcmp(word, "if") == 0) {
    lexer->mark_end(lexer);
    lexer->result_symbol = CHAIN_IF;
    return true;
  }
  return false;
}
