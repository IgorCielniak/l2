import stdlib/stdlib.sl
import lang/fn.sl

# stdlib/lang/fn.sl's words that extra_tests/fn_dsl_test.sl does not call, checked
# at compile time (static-assert) and through the code they make:
# fn-op-prec and fn-operator? (+ and - bind at 1, * / % at 2, others 0),
# fn-valid-type? (int, number, float), fn-stmt-decl? (`let TYPE NAME =
# ...`) and fn-stmt-assign? (`NAME = ...`); fn-dsl-lang-status after
# fn-dsl-lang-ensure (the pack there and active); fn-dsl-enable called itself (|>, <|, &&, ||
# rewritten), fn-dsl-register-macros, fn-dsl-install-operators and
# fn-dsl-install-pattern-macros again (no rule doubled),
# fn-dsl-assert-ct-surface; fn-dsl-enable-calls (call syntax, through
# call-syntax-rewrite and call-syntax-emit: a word's arguments put before
# it, a macro's after it, quoted when an argument has several tokens);
# fn-dsl-disable (the pack inactive).

# The words of the text (split at spaces) as a list of strings.
[* | text:any] -> [* | list:any]
word strs
    list-new swap " " string-split
    begin
        dup list-empty? if drop exit end
        list-pop-front drop rot swap list-append swap
    again
end
compile-only

word static_checks
    "+" fn-op-prec 1 == static-assert
    "-" fn-op-prec 1 == static-assert
    "*" fn-op-prec 2 == static-assert
    "/" fn-op-prec 2 == static-assert
    "%" fn-op-prec 2 == static-assert
    "x" fn-op-prec 0 == static-assert
    "(" fn-op-prec 0 == static-assert
    "-" fn-operator? static-assert
    "|>" fn-operator? 0 == static-assert
    "int" fn-valid-type? static-assert
    "number" fn-valid-type? static-assert
    "float" fn-valid-type? static-assert
    "string" fn-valid-type? 0 == static-assert
    "let int x = 5" strs fn-stmt-decl? static-assert
    "let int x = a + 1" strs fn-stmt-decl? static-assert
    "let int x =" strs fn-stmt-decl? 0 == static-assert
    "var int x = 5" strs fn-stmt-decl? 0 == static-assert
    "let 1 x = 5" strs fn-stmt-decl? 0 == static-assert
    "let int x : 5" strs fn-stmt-decl? 0 == static-assert
    "x = 1" strs fn-stmt-assign? static-assert
    "x = y + 1" strs fn-stmt-assign? static-assert
    "1 = 2" strs fn-stmt-assign? 0 == static-assert
    "x + 1" strs fn-stmt-assign? 0 == static-assert
    "x =" strs fn-stmt-assign? 0 == static-assert
    # the pack made (if it was not) and active
    fn-dsl-lang-ensure
    fn-dsl-lang-status static-assert
    dup "name" map-get drop "fn.dsl" string-equal? static-assert
    "active" map-get drop static-assert
end compile-only
compile-time static_checks

fn-dsl-enable

# The number of the pack's grammar rewrites.
[*] -> [* | n:int]
word rules
    fn-dsl-lang-status drop "grammar_rewrites" map-get drop list-length
end
compile-only

word enabled_checks
    fn-dsl-active? static-assert
    "pipe" ct-macro-get-by-name nip static-assert
    "fn_simplify" ct-macro-get-by-name nip static-assert
    rules
    fn-dsl-install-operators fn-dsl-install-pattern-macros fn-dsl-register-macros
    rules == static-assert
    fn-dsl-assert-ct-surface
end compile-only
compile-time enabled_checks

word plus1 1 + end
word add3 + + end

word operators
    7 |> plus1 puti cr
    plus1 <| 9 puti cr
    1 && 5 puti cr
    0 && 5 puti cr
    0 || 7 puti cr
    3 || 7 puti cr
end

fn-dsl-enable-calls

word calls
    add3(1, 2, 3) puti cr
    add3(1, 2 3 +, 4 plus1) puti cr
    plus1(plus1(40)) puti cr
    tap2(6, puti 32 putc, puti cr) drop
end

fn-dsl-disable

word disabled_checks
    fn-dsl-active? 0 == static-assert
    fn-dsl-lang-status static-assert "active" map-get drop 0 == static-assert
end compile-only
compile-time disabled_checks

word main operators calls 0 end
