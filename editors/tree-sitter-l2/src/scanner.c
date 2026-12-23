// External scanner for the L2 grammar: the two rules the compiler decides
// by line.
//
//   _definition_end  an `end` in column 0, where a definition can end
//   _implicit_end    zero width, before an `end` (or `;`) in column 0 while
//                    blocks are still open: closes them one at a time, so
//                    the definition ends at that `end` whatever came before
//   _else_chain      an `else` with an `if` later on its line, in the
//                    else's own block (`else <condition> if`)
//   _chain_if        that `if`, or the first `if` after an `elif` in its
//                    block (where the grammar allows one): it continues
//                    the chain, one `end` closes all
//
// The scanner keeps no state: everything it needs is on the current line.

#include "tree_sitter/parser.h"

#include <stdbool.h>
#include <stdint.h>
#include <string.h>

enum TokenType {
  DEFINITION_END,
  IMPLICIT_END,
  ELSE_CHAIN,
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

static bool is_line_break(int32_t c) { return c == '\n' || c == '\r'; }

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

static bool is_opener(const char *word) {
  static const char *const openers[] = {
      "if", "for", "while", "begin", "with", "match", "foreach", "foreachwith", "foreach_gen", "da_foreach", "strlist_foreach",
      "upto", "range", NULL,
  };
  for (const char *const *op = openers; *op != NULL; op++) {
    if (strcmp(word, *op) == 0) {
      return true;
    }
  }
  return false;
}

// Skips a string, character literal or quotation that the lexer is at.
// False when it runs past the end of the line (what follows is on another
// line).
static bool skip_quoted(TSLexer *lexer) {
  int32_t quote = lexer->lookahead;
  lexer->advance(lexer, false);
  while (!lexer->eof(lexer) && lexer->lookahead != quote) {
    if (is_line_break(lexer->lookahead)) {
      return false;
    }
    if (lexer->lookahead == '\\') {
      lexer->advance(lexer, false);
      if (lexer->eof(lexer) || is_line_break(lexer->lookahead)) {
        return false;
      }
    }
    lexer->advance(lexer, false);
  }
  if (!lexer->eof(lexer)) {
    lexer->advance(lexer, false);
  }
  return true;
}

// After an `else`: whether an `if` follows on the same line before the
// else's block closes (blocks opened and closed on the way are skipped).
static bool else_chain_follows(TSLexer *lexer) {
  unsigned depth = 0;
  char word[WORD_MAX];
  while (!lexer->eof(lexer)) {
    int32_t c = lexer->lookahead;
    if (is_line_break(c) || c == '#') {
      return false;
    }
    if (is_space(c)) {
      lexer->advance(lexer, false);
      continue;
    }
    if (c == '"' || c == '\'' || c == '`') {
      if (!skip_quoted(lexer)) {
        return false;
      }
      continue;
    }
    if (c == '[') {
      depth++;
      lexer->advance(lexer, false);
      continue;
    }
    if (c == ']') {
      if (depth == 0) {
        return false;
      }
      depth--;
      lexer->advance(lexer, false);
      continue;
    }
    if (c < 128 && strchr("(){};,", (int)c) != NULL) {
      lexer->advance(lexer, false);
      continue;
    }
    read_word(lexer, word);
    if (depth == 0 && strcmp(word, "if") == 0) {
      return true;
    }
    if (is_opener(word)) {
      depth++;
    } else if (strcmp(word, "end") == 0 || strcmp(word, "again") == 0) {
      if (depth == 0) {
        return false;
      }
      depth--;
    } else if (depth == 0 && (strcmp(word, "else") == 0 || strcmp(word, "elif") == 0)) {
      return false;
    }
  }
  return false;
}

bool tree_sitter_l2_external_scanner_scan(void *payload, TSLexer *lexer, const bool *valid_symbols) {
  (void)payload;
  // Error recovery marks every token valid: leave it to the internal lexer.
  if (valid_symbols[ERROR_SENTINEL]) {
    return false;
  }
  bool want_end = valid_symbols[DEFINITION_END] || valid_symbols[IMPLICIT_END];
  if (!want_end && !valid_symbols[ELSE_CHAIN] && !valid_symbols[CHAIN_IF]) {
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
  if (valid_symbols[ELSE_CHAIN] && strcmp(word, "else") == 0) {
    lexer->mark_end(lexer);
    if (else_chain_follows(lexer)) {
      lexer->result_symbol = ELSE_CHAIN;
      return true;
    }
    return false;
  }
  if (valid_symbols[CHAIN_IF] && strcmp(word, "if") == 0) {
    lexer->mark_end(lexer);
    lexer->result_symbol = CHAIN_IF;
    return true;
  }
  return false;
}
