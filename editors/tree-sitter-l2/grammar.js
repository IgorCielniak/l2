/**
 * @file Tree-sitter grammar for L2, the stack language compiled to x86-64
 * @license Apache-2.0
 *
 * The tokens follow the compiler's reader: a word is a run of characters
 * other than whitespace, the quote characters, `#` and the separators
 * ( ) [ ] { } ; , -- so `foo#bar` is the word foo and a comment, and `1+`
 * or `2dup` are words, not numbers.
 *
 * Definitions and control structures nest.  Two things a context-free
 * grammar cannot see come from the external scanner (src/scanner.c):
 *   - an `end` in column 0 always closes the definition it is in: blocks
 *     still open there (a block opener the grammar does not know, a missing
 *     `end`) are closed with it, so one mistake never spills into the next
 *     definition;
 *   - in `elif <condition> if`, which continues an else-if chain that a
 *     single `end` closes, the `if` is the first of the elif's block (the
 *     scanner's `_chain_if`, where the grammar allows one), not one that
 *     opens a block of its own.  An `if` after an `else` nests.
 * L2 code can define its own syntax (macros, token hooks, block openers);
 * the grammar knows the built-in forms and the stdlib's loop macros, and
 * anything else is a plain word.
 */

/// <reference types="tree-sitter-cli/dsl" />
// @ts-check

// A word ends at the compiler's separators, quotes and comments; a [] right
// after it is a part of it (S.tags[], an element of an array).
const WORD_BODY = /[^\s#"'`()\[\]{};,]+(\[\])?/;

// [*, a | b] -> [* | c] || [*]
const EFFECT_SIDES = /\[\s*\*[^\]]*\]\s*->\s*\[\s*\*[^\]]*\](\s*\|\|\s*\[\s*\*[^\]]*\])*/;

module.exports = grammar({
  name: 'l2',

  word: $ => $.word,

  extras: $ => [/\s/, $.effect_comment, $.comment],

  externals: $ => [
    $._definition_end,
    $._implicit_end,
    $._chain_if,
    $._error_sentinel,
  ],

  rules: {
    source_file: $ => repeat($._top_level_item),

    _top_level_item: $ => choice(
      $.word_definition,
      $.asm_definition,
      $.macro_definition,
      $.struct_definition,
      $.enum_definition,
      $.variant_definition,
      $.const_declaration,
      $.embed_declaration,
      $.kind_declaration,
      $.import_statement,
      $.cimport_statement,
      $.extern_declaration,
      $.callback_declaration,
      $.preprocessor_directive,
      $.flags_directive,
      $.priority_directive,
      $.compile_time,
      $.static_assert,
      $.private_block,
      $.template_block,
      $.format_definition,
      $.grammar_definition,
      $.modifier,
      $.effect,
      $._atom,
      ']',
      ';',
    ),

    // ----------------------------------------------------------------
    // Definitions

    // [*, a:int | int] -> [* | int], R: [*] -> [* | int] behind it: a word's
    // stack effect, on the lines above it
    effect: _ => token(prec(2, seq(
      EFFECT_SIDES,
      optional(seq(/\s*R:\s*/, choice(EFFECT_SIDES, '?'))),
    ))),

    // word NAME ... end
    word_definition: $ => seq(
      'word',
      field('name', $.word),
      repeat($._item),
      $._closing_end,
    ),

    // :asm NAME [declaration] [( effects ... )] { raw assembly } ;
    asm_definition: $ => seq(
      ':asm',
      field('name', $.word),
      optional(field('operands', $.asm_operands)),
      optional(field('effects', $.asm_effects)),
      '{',
      optional(field('body', $.asm_body)),
      '}',
      ';',
    ),

    // [*, a:rax | b:float:xmm0] -> [* | c:rax]: the operands, their kinds
    // and registers
    asm_operands: $ => seq($.asm_side, '->', $.asm_side),

    asm_side: $ => seq('[', repeat(choice($.asm_operand, '*', '|', ',')), ']'),

    asm_operand: $ => seq(
      field('name', alias(/[^\s\[\]{}|,:*][^\s\[\]{}|,:]*/, $.name)),
      optional(field('kind', alias(token.immediate(/:[^\s\[\]{}|,:]+/), $.kind))),
      optional(field('register', alias(token.immediate(prec(1, /:(r[a-ds][xip]|r[0-9]+|xmm[0-9]+)/)), $.register))),
    ),

    asm_effects: $ => seq('(', repeat($.word), ')'),

    // The body is raw NASM: a `}` inside a `;` comment or a quoted string
    // does not close it.
    asm_body: _ => token(repeat1(choice(
      /[^}"'`;]/,
      /;[^\n]*/,
      /"[^"\n]*"?/,
      /'[^'\n]*'?/,
      /`[^`\n]*`?/,
    ))),

    // macro NAME [(params)] body ;
    // A `;` in the body (an argument to a macro that reads up to one)
    // would be an item elsewhere; here it ends the definition.
    macro_definition: $ => prec(1, seq(
      'macro',
      field('name', $.word),
      optional(field('parameters', $.parameters)),
      repeat($._item),
      ';',
    )),

    // `(` right after a macro's name opens its parameter list, never a
    // `(` word of the body.
    parameters: $ => prec(1, seq('(', repeat($.word), ')')),

    // struct NAME field x 8 field p Point* field tags u32 16 ... end, cstruct / cunion NAME cfield x i64 ... end
    struct_definition: $ => seq(
      field('kind', choice('struct', 'cstruct', 'cunion')),
      field('name', $.word),
      repeat($.field_declaration),
      $._closing_end,
    ),

    field_declaration: $ => seq(
      choice('field', 'cfield'),
      field('name', $.word),
      repeat(choice($.word, $.number)),
    ),

    // enum NAME a b 5 c end, bits NAME a b 8 c end (enum.sl)
    enum_definition: $ => seq(
      field('kind', choice('enum', 'bits')),
      field('name', $.word),
      repeat(choice(field('member', $.word), field('value', $.number))),
      $._closing_end,
    ),

    // variant NAME case c x:int case d ... end (enum.sl)
    variant_definition: $ => seq(
      'variant',
      field('name', $.word),
      repeat($.variant_case),
      $._closing_end,
    ),

    variant_case: $ => seq(
      'case',
      field('name', $.word),
      repeat(field('field', $.word)),
    ),

    // const NAME VALUE
    const_declaration: $ => seq(
      'const',
      field('name', $.word),
      field('value', choice($.number, $.string, $.char, $.word, $.word_pointer)),
    ),

    // kind NAME BASE, kind NAME (K1 K2 ...)
    kind_declaration: $ => seq(
      'kind',
      field('name', $.word),
      field('base', choice($.word, seq('(', repeat1($.word), ')'))),
    ),

    // embed NAME "path"
    embed_declaration: $ => seq(
      'embed',
      field('name', $.word),
      field('path', $.string),
    ),

    // import path/to/file.sl [as alias]
    import_statement: $ => seq(
      'import',
      field('path', choice(alias($.word, $.path), $.string)),
      optional(seq('as', field('alias', $.word))),
    ),

    // cimport "header.h" [as alias]
    cimport_statement: $ => seq(
      'cimport',
      field('path', $.string),
      optional(seq('as', field('alias', $.word))),
    ),

    // extern NAME [IN OUT]   or   extern <C return type> NAME(<params>),
    // extern <C return type> (*NAME)(<params>)
    extern_declaration: $ => prec.right(seq(
      'extern',
      repeat1(choice($.word, $.number)),
      repeat($.c_parameters),
    )),

    // callback <C return type> NAME(<params>): NAME.cb is a C function pointer
    callback_declaration: $ => seq(
      'callback',
      repeat1($.word),
      $.c_parameters,
    ),

    c_parameters: $ => seq('(', repeat(choice($.word, $.number, ',')), ')'),

    // Line-based directives the compiler handles before parsing.
    preprocessor_directive: $ => choice(
      seq(choice('ifdef', 'ifndef', 'define'), field('name', $.word)),
      'elsedef',
      'endif',
    ),

    flags_directive: $ => seq('flags', choice($.string, $.word)),

    priority_directive: $ => seq('priority', choice($.number, $.word)),

    compile_time: $ => seq('compile-time', field('name', $.word)),

    // static-assert CODE "message" end, at the top level (in compile-time
    // code, after a condition, it is a word)
    static_assert: $ => seq('static-assert', repeat($._item), $._closing_end),

    // private ... end: definitions of the file's own
    private_block: $ => seq('private', repeat($._top_level_item), $._closing_end),

    // grammar NAME rule a = "x" { ... } ... end (peg.sl)
    grammar_definition: $ => seq(
      'grammar',
      field('name', $.word),
      repeat($._item),
      $._closing_end,
    ),

    // format NAME [big] field x u8 ... end (format.sl)
    format_definition: $ => seq(
      'format',
      field('name', $.word),
      repeat($._item),
      $._closing_end,
    ),

    // template NAME(T) needs T.eq ... end (template.sl)
    template_block: $ => seq(
      'template',
      field('name', $.word),
      repeat($._top_level_item),
      $._closing_end,
    ),

    // Written after a definition (`immediate`, `compile-only`, ...) or
    // before one (`inline word`, `preserve word`).
    modifier: _ => choice(
      'immediate',
      'compile-only',
      'runtime',
      'runtime-only',
      'inline',
      'preserve',
      'noinline',
      'noreturn',
      'returns-twice',
      'must-use',
      'pure',
      'wrapping',
      'takes-format',
    ),

    // ----------------------------------------------------------------
    // Code

    _item: $ => choice(
      $._atom,
      $.if_block,
      $.for_block,
      $.while_block,
      $.begin_block,
      $.with_block,
      $.let_block,
      $.defer_block,
      $.arena_scope_block,
      $.task_group_block,
      $.short_circuit_block,
      $.match_block,
      $.loop_block,
      $.try_block,
      $.compile_time,
      'break',
      'continue',
      'ret',
      ']',
      ';',
    ),

    _atom: $ => choice(
      $.word,
      $.number,
      $.string,
      $.char,
      $.word_pointer,
      $.splice,
      $.quotation,
      $.list,
      '$(',
      '(',
      ')',
      '{',
      '}',
      ',',
    ),

    // The `end` of a definition; one in column 0 comes from the scanner.
    _closing_end: $ => choice('end', alias($._definition_end, 'end')),

    // The `end` of a block; before a column-0 `end` the scanner closes the
    // blocks still open without consuming anything.
    _end: $ => choice('end', $._implicit_end),

    if_block: $ => seq(
      'if',
      repeat($._item),
      repeat($.elif_clause),
      optional($.else_clause),
      $._end,
    ),

    else_clause: $ => seq('else', repeat($._item)),

    // elif <condition> if <body>: the first `if` of the clause's level (the
    // condition's blocks have their own)
    elif_clause: $ => seq(
      'elif',
      repeat($._item),
      alias($._chain_if, 'if'),
      repeat($._item),
    ),

    for_block: $ => seq('for', repeat($._item), $._end),

    while_block: $ => seq(
      'while',
      repeat($._item),
      optional(seq('do', repeat($._item))),
      $._end,
    ),

    begin_block: $ => seq('begin', repeat($._item), choice('again', $._implicit_end)),

    // with a b c in ... end: locals
    with_block: $ => seq(
      'with',
      repeat(field('local', $.word)),
      'in',
      repeat($._item),
      $._end,
    ),

    // let a n:int in ... end: names that push their values
    let_block: $ => seq(
      'let',
      repeat(field('local', $.word)),
      'in',
      repeat($._item),
      $._end,
    ),

    // defer ... end: code run where the scope it is in is left
    defer_block: $ => seq('defer', repeat($._item), $._end),

    // arena-scope ... end: a block with an arena of its own (arena.sl)
    arena_scope_block: $ => seq('arena-scope', repeat($._item), $._end),

    // task-group ... end: tasks that all have ended at its end (taskgroup.sl)
    task_group_block: $ => seq(choice('task-group', 'task-group-ms'), repeat($._item), $._end),

    // and-if ... end, or-if ... end: the second half of a condition (short_circuit.sl)
    short_circuit_block: $ => seq(choice('and-if', 'or-if'), repeat($._item), $._end),

    // match [pattern] [when guard] => body ... end
    match_block: $ => seq(
      'match',
      repeat(choice($.match_arm, $._item)),
      $._end,
    ),

    match_arm: $ => seq(
      field('pattern', alias($.list, $.pattern)),
      optional($.guard),
      '=>',
    ),

    guard: $ => seq('when', repeat($._item)),

    // The stdlib's loop macros (arr.sl, gen.sl), closed by `end`.
    loop_block: $ => seq(
      choice('foreach', 'foreachwith', 'foreach_gen', 'da_foreach', 'strlist_foreach', 'upto', 'range'),
      repeat($._item),
      $._end,
    ),

    // except.sl's try ... catch ... end and try ... finally ... end
    try_block: $ => seq(
      'try',
      repeat($._item),
      optional(choice($.catch_clause, $.finally_clause)),
      $._end,
    ),

    catch_clause: $ => seq('catch', repeat($._item)),

    finally_clause: $ => seq('finally', repeat($._item)),

    // [ ... ]: a list literal, a match pattern, a BSS list
    list: $ => seq('[', repeat(choice($._atom, ';')), ']'),

    // `...`: tokens quoted as a compile-time Syntax value
    quotation: $ => seq('`', repeat($._quoted_item), '`'),

    _quoted_item: $ => choice(
      $.word,
      $.number,
      $.string,
      $.char,
      $.word_pointer,
      $.splice,
      $.escaped_backtick,
      // a quote in an assembler comment of a quoted :asm body
      '\'',
      '$(',
      '(',
      ')',
      '[',
      ']',
      '{',
      '}',
      ';',
      ',',
    ),

    escaped_backtick: _ => '\\`',

    // ----------------------------------------------------------------
    // Tokens

    string: $ => seq(
      '"',
      repeat(choice($._string_content, $.escape_sequence)),
      '"',
    ),

    _string_content: _ => token.immediate(prec(1, /[^"\\]+/)),

    escape_sequence: _ => token.immediate(seq('\\', /(x[0-9a-fA-F]{2}|u\{[0-9a-fA-F]{1,6}\}|.|\r?\n)/)),

    char: _ => token(seq(
      '\'',
      choice(/[^'\\\r\n]/, /\\x[0-9a-fA-F]{2}/, /\\u\{[0-9a-fA-F]{1,6}\}/, /\\[^\r\n]/),
      '\'',
    )),

    // Decimal, 0x, 0b, 0o (with _ separators), floats; a sign is part of it.
    number: _ => /[+-]?(0[xX][0-9a-fA-F_]+|0[bB][01_]+|0[oO][0-7_]+|[0-9][0-9_]*(\.[0-9_]*)?([eE][+-]?[0-9]+)?|\.[0-9][0-9_]*([eE][+-]?[0-9]+)?)/,

    // $name, $name:kind -- a macro parameter or match binding
    splice: _ => /\$[^\s#"'`()\[\]{};,]+/,

    // &name -- a word pointer
    word_pointer: _ => /&[^\s#"'`()\[\]{};,]+/,

    // #name [inputs] -> [outputs]: a word's stack effect
    effect_comment: _ => token(prec(1, /#[^\s#\[]+[ \t]+\[[^\n\r]*/)),

    comment: _ => token(/#[^\n\r]*/),

    // Anything else: a call, a local, a name.  Last, so that a number, a
    // splice and a word pointer take precedence over it.
    word: _ => WORD_BODY,
  },
});
