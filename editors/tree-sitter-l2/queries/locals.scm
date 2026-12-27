; Scopes: a definition, a `let` block (its locals), a macro (its parameters).

[
  (word_definition)
  (macro_definition)
  (let_block)
] @local.scope

(let_block
  local: (word) @local.definition.var)

(parameters
  (word) @local.definition.parameter)

(word) @local.reference
