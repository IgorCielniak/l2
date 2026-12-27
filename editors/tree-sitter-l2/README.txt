tree-sitter-l2
==============

A tree-sitter grammar for L2 (.sl files), with queries for highlighting,
injections (NASM in :asm bodies), locals, folds, indents and tags.

Files
  grammar.js            the grammar
  src/scanner.c         external scanner: a column-0 `end` and an elif's
                        `if` (see below)
  queries/*.scm         highlights, injections, locals, folds, indents, tags
                        (nvim-treesitter capture names)
  test/corpus/*.txt     corpus tests for `tree-sitter test`
  tree-sitter.json      CLI configuration

The generated parser (src/parser.c, src/grammar.json, src/node-types.json,
src/tree_sitter/) is not checked in.  Generate it with the tree-sitter CLI
(0.25 or later):

    cd editors/tree-sitter-l2
    tree-sitter generate
    tree-sitter test
    tree-sitter parse ../../examples/snake.sl

`tools/l2tests/test_editors.sl` checks the grammar and queries (with node) without the
CLI and runs generate, the corpus and a parse of every .sl file in the
repository when `tree-sitter` is on the PATH.

What the tree looks like
  Definitions: effect ([*, int | int] -> [* | int] above a word),
  word_definition (name, body, end), asm_definition (name,
  effects, body: asm_body), macro_definition (name, parameters, body ;),
  struct_definition (struct / cstruct / cunion with field_declaration),
  enum_definition (enum / bits: name, member, value), variant_definition
  (variant_case with name and field),
  const_declaration, embed_declaration, kind_declaration, import_statement, cimport_statement,
  extern_declaration, callback_declaration (c_parameters),
  preprocessor_directive (ifdef ifndef elsedef endif define), private_block,
  template_block, format_definition (name),
  grammar_definition (name),
  flags_directive, priority_directive, compile_time, modifier (immediate,
  compile-only, inline, preserve, noinline, noreturn, returns-twice,
  must-use, pure, wrapping, takes-format, runtime, runtime-only).
  Code: if_block (elif_clause, else_clause), for_block,
  while_block, begin_block, with_block (local names), match_block
  (match_arm with a pattern and an optional guard), loop_block (the
  stdlib's foreach, foreachwith, foreach_gen, da_foreach, strlist_foreach, upto, range), try_block
  (except.sl's: catch_clause, finally_clause), list, quotation, string
  (escape_sequence), char, number, splice ($name), word_pointer (&name),
  comment, effect_comment (#name [..] -> [..]).  Everything else is a
  word.

  An `end` in column 0 always ends the definition it is in, closing any
  blocks still open (a block opener the grammar does not know, a missing
  `end`), so a mistake stays inside one definition.  `elif <condition> if`
  continues an else-if chain that one `end` closes, as the compiler does:
  the `if` is the first of the elif's block (an `if` in a block of the
  condition is that block's own); an `if` after an `else` nests.  Both the
  column-0 `end` and the elif's `if` come from the external scanner.

  L2 can define new syntax (macros, token hooks, block openers); the
  grammar knows the built-in forms, and other words are plain words.  At
  the top level, in lists and in quotations, keywords are plain words too
  (the queries still highlight them by name).

Neovim (nvim-treesitter, master branch)

    local parsers = require("nvim-treesitter.parsers").get_parser_configs()
    parsers.l2 = {
      install_info = {
        url = "/path/to/l2/editors/tree-sitter-l2",
        files = { "src/parser.c", "src/scanner.c" },
        requires_generate_from_grammar = true,
      },
      filetype = "l2",
    }
    vim.filetype.add({ extension = { sl = "l2" } })

  then :TSInstall l2, and copy (or link) queries/ to
  ~/.config/nvim/queries/l2/.  The nasm injection needs the nasm parser
  (:TSInstall nasm).

Helix (languages.toml)

    [[language]]
    name = "l2"
    scope = "source.l2"
    file-types = ["sl"]
    comment-token = "#"
    indent = { tab-width = 4, unit = "    " }
    language-servers = ["l2-lsp"]
    formatter = { command = "l2", args = ["fmt", "-"] }

    [language-server.l2-lsp]
    command = "l2"
    args = ["lsp"]

    [[grammar]]
    name = "l2"
    source = { path = "/path/to/l2/editors/tree-sitter-l2" }

  then `hx --grammar build` and copy queries/ to
  ~/.config/helix/runtime/queries/l2/.
