(word_definition
  name: (word) @name) @definition.function

(asm_definition
  name: (word) @name) @definition.function

(macro_definition
  name: (word) @name) @definition.macro

(const_declaration
  name: (word) @name) @definition.constant

(embed_declaration
  name: (word) @name) @definition.constant

(kind_declaration
  name: (word) @name) @definition.type

(struct_definition
  name: (word) @name) @definition.class

(format_definition
  name: (word) @name) @definition.class

(grammar_definition
  name: (word) @name) @definition.class

(enum_definition
  name: (word) @name) @definition.enum

(variant_definition
  name: (word) @name) @definition.enum

(compile_time
  name: (word) @name) @reference.call
