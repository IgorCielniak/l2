; Scopes: a definition, a `with` or `let` block (its locals), a macro (its parameters).

[
  (word_definition)
  (macro_definition)
  (with_block)
  (let_block)
] @local.scope

(with_block
  local: (word) @local.definition.var)

(let_block
  local: (word) @local.definition.var)

(parameters
  (word) @local.definition.parameter)

(word) @local.reference
