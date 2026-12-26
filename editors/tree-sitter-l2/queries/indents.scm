; nvim-treesitter indentation: four spaces per block, as `l2 fmt` writes;
; `else`, `elif`, a `do` that starts a line and the closing `end` /
; `again` / `;` sit at the level of the block's first line.

[
  (word_definition)
  (macro_definition)
  (struct_definition)
  (static_assert)
  (private_block)
  (template_block)
  (format_definition)
  (grammar_definition)
  (enum_definition)
  (variant_definition)
  (if_block)
  (for_block)
  (while_block)
  (begin_block)
  (with_block)
  (let_block)
  (defer_block)
  (arena_scope_block)
  (task_group_block)
  (match_block)
  (loop_block)
  (try_block)
] @indent.begin

[
  "end"
  "again"
] @indent.branch @indent.end

[
  "else"
  "elif"
  "do"
  "catch"
  "finally"
] @indent.branch

(macro_definition
  ";" @indent.branch @indent.end)

(asm_body) @indent.auto
