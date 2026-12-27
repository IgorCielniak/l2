; L2 highlights (nvim-treesitter capture names).  Later patterns take
; precedence over earlier ones, so the general word classes come first and
; the definition names last.

; ----------------------------------------------------------------------
; Words by name, wherever they appear (also at the top level, in lists and
; quotations, where the grammar keeps them flat)

((word) @operator
  (#any-of? @operator
    "+" "-" "*" "/" "%" "==" "!=" "<" ">" "<=" ">=" "=" "and" "or" "not"
    "band" "bor" "bxor" "bnot" "shl" "shr" "sar" "neg" "f+" "f-" "f*" "f/"))

((word) @function.builtin
  (#any-of? @function.builtin
    "dup" "drop" "swap" "over" "rot" "-rot" "nip" "tuck" "pick" "2dup" "2drop" "2swap"
    ">r" "r>" "r@" "rdrop" "@" "!" "u8@" "u8!" "c@" "c!" "@64" "!64" "call" "jmp" "depth"
    "emit" "here" "syscall"))

((word) @constant
  (#match? @constant "^[A-Z][A-Z0-9_]*$"))

((word) @constant.builtin
  (#any-of? @constant.builtin "CT" "nil"))

; NAME.cb: the C function pointer of a callback
((word) @function
  (#match? @function "[^.]\\.cb$"))

((word) @keyword.conditional
  (#any-of? @keyword.conditional "if" "else" "elif"))

((word) @keyword.repeat
  (#any-of? @keyword.repeat
    "for" "while" "do" "begin" "again" "break" "continue" "foreach" "foreachwith" "foreach_gen" "da_foreach" "strlist_foreach"
    "upto" "range"))

((word) @keyword.exception
  (#any-of? @keyword.exception "try" "catch" "finally" "throw" "rethrow" "throw_msg"))

((word) @keyword
  (#any-of? @keyword "end" "with" "let" "defer" "arena-scope" "task-group" "task-group-ms" "and-if" "or-if" "in" "match" "when" "=>"))

((word) @keyword.return
  (#any-of? @keyword.return "ret" "exit"))

((word) @keyword.function
  (#any-of? @keyword.function "word" ":asm" "macro" "const" "extern" "callback"))

((word) @keyword.directive
  (#any-of? @keyword.directive
    "label" "goto" "stack-effect" "frontend" "block-opener" "on-event" "emit-event" "static-assert"
    "ifdef" "ifndef" "elsedef" "endif" "define"))

; ----------------------------------------------------------------------
; Keywords

[
  "word"
  ":asm"
  "macro"
  "const"
  "embed"
  "kind"
  "extern"
  "callback"
] @keyword.function

[
  "struct"
  "cstruct"
  "cunion"
  "field"
  "cfield"
  "enum"
  "bits"
  "variant"
  "case"
] @keyword.type

[
  "import"
  "cimport"
  "as"
] @keyword.import

[
  "ifdef"
  "ifndef"
  "define"
  "elsedef"
  "endif"
  "flags"
  "priority"
  "compile-time"
  "static-assert"
] @keyword.directive

(modifier) @keyword.modifier

"private" @keyword.modifier

"template" @keyword.type

"format" @keyword.type
"grammar" @keyword.type

(template_block name: (word) @type)

(format_definition name: (word) @type)
(grammar_definition name: (word) @type)

[
  "if"
  "else"
  "elif"
] @keyword.conditional

[
  "for"
  "while"
  "do"
  "begin"
  "again"
  "break"
  "continue"
  "foreach"
  "foreachwith"
  "foreach_gen"
  "da_foreach"
  "strlist_foreach"
  "upto"
  "range"
] @keyword.repeat

"ret" @keyword.return

[
  "try"
  "catch"
  "finally"
] @keyword.exception

[
  "end"
  "with"
  "let"
  "defer"
  "arena-scope"
  "task-group"
  "task-group-ms" "and-if" "or-if"
  "in"
  "match"
  "when"
] @keyword

"=>" @punctuation.delimiter

; ----------------------------------------------------------------------
; Literals

(comment) @comment @spell

(effect_comment) @comment.documentation

(effect) @type

(string) @string

(escape_sequence) @string.escape

(char) @character

(number) @number

((number) @number.float
  (#match? @number.float "^[+-]?([0-9][0-9_]*)?\\.|^[+-]?[0-9][0-9_]*[eE]"))

(word_pointer) @function

(splice) @variable.parameter

(escaped_backtick) @string.escape

[
  "("
  ")"
  "["
  "]"
  "{"
  "}"
] @punctuation.bracket

[
  ","
  ";"
] @punctuation.delimiter

[
  "`"
  "$("
] @punctuation.special

; ----------------------------------------------------------------------
; Structure

(pattern
  (word) @character.special
  (#any-of? @character.special "_" "*" "|"))

(with_block
  local: (word) @variable)

(let_block
  local: (word) @variable)

(parameters
  (word) @variable.parameter)

(asm_effects
  (word) @attribute)

(asm_operand
  name: (name) @variable.parameter)

(asm_operand
  kind: (kind) @type)

(asm_operand
  register: (register) @variable.builtin)

(import_statement
  path: (path) @string.special.path)

(import_statement
  alias: (word) @module)

(cimport_statement
  alias: (word) @module)

(preprocessor_directive
  name: (word) @constant.macro)

(flags_directive
  (word) @string.special)

(compile_time
  name: (word) @function.call)

(c_parameters
  (word) @type)

(extern_declaration
  (word) @type)

(callback_declaration
  (word) @type)

(field_declaration
  (word) @type)

; ----------------------------------------------------------------------
; Definition names

(word_definition
  name: (word) @function)

(asm_definition
  name: (word) @function)

(macro_definition
  name: (word) @function.macro)

(const_declaration
  name: (word) @constant)

(embed_declaration
  name: (word) @constant)

(kind_declaration
  name: (word) @type)

; VALUE as KIND, import PATH only NAMES
((word) @keyword
  .
  (word) @type
  (#eq? @keyword "as"))

((import_statement)
  .
  (word) @keyword.import
  (#eq? @keyword.import "only"))

(struct_definition
  name: (word) @type.definition)

(field_declaration
  name: (word) @property)

(enum_definition
  name: (word) @type.definition)

(enum_definition
  member: (word) @constant)

(variant_definition
  name: (word) @type.definition)

(variant_case
  name: (word) @constant)

(variant_case
  field: (word) @property)

; extern NAME IN OUT
(extern_declaration
  .
  (word) @function
  .
  (number))

; extern <type> NAME(...), callback <type> NAME(...)
(extern_declaration
  (word) @function
  .
  (c_parameters))

; extern <type> (*NAME)(...)
(extern_declaration
  (word) @type
  .
  (c_parameters
    .
    (word) @function
    .)
  .
  (c_parameters))

(callback_declaration
  (word) @function
  .
  (c_parameters))
