# Every compile-time word the compiler's VM implements behaves as recorded.
# Each snippet runs in the VM of the target's eval library (eval_program,
# which runs `main` at compile time, called by a host program built with
# the compiler under test and linked with lib-so) and its printed output
# must be the one recorded in tools/goldens/test_c_vm_parity.json, l2c's
# output from when it agreed with the Python compiler's VM (since removed).
# After a deliberate change, record it again and review the diff:
#
#   L2_UPDATE_GOLDENS=1 build/l2tests/test_c_vm_parity
#   git diff tools/goldens
#
# Snippets are grouped per word; a snippet is (name, prelude, body): the
# prelude holds helper definitions (immediate words for the parser words),
# the body prints its results with puti/puts/cr.  Also: main.c's list of
# compile-time-only built-ins, a running program refused them, cimport's
# declarations of a header, and an empty stack is an error.
#
#   build/l2c tools/l2tests/test_c_vm_parity.sl -o build/l2tests/test_c_vm_parity
#   build/l2tests/test_c_vm_parity

import ./support.sl

global __vm_names
global __vm_pres
global __vm_bodies

#snip [*, name, name_len, prelude, prelude_len, body | body_len] -> [*]
# Adds a snippet to the table.
word snip
    with n nn p pn b bn in
        __vm_names @ n @ nn @ strlist_push __vm_names swap !
        __vm_pres @ p @ pn @ strlist_push __vm_pres swap !
        __vm_bodies @ b @ bn @ strlist_push __vm_bodies swap !
    end
end

#parser-prelude [*] -> [*, addr | len]
# An immediate word printing the lexeme of the token after it
# (consume-print).
word parser-prelude
    "
word consume-print ct-parser-consume token-lexeme puts cr end
immediate compile-only
"
end

#frame-prelude [*] -> [*, addr | len]
# Immediate words printing the expansion frames of the token after them.
word frame-prelude
    "
word inspect_next
  0 ct-parser-peek token-expansion-chain
  dup list-length puti cr
  list-last dup expansion-frame-kind puts cr expansion-frame-name puts cr
end
immediate compile-only
word inspect_site
  0 ct-parser-peek token-expansion-chain list-last expansion-frame-call-site
  dup source-origin-end swap source-origin-start - puti cr
end
immediate compile-only
word inspect_definition
  0 ct-parser-peek token-expansion-chain list-last expansion-frame-definition-origin nil? puti cr
end
immediate compile-only
word frame_target 0 end
"
end

# ---------------------------------------------------------------------------
#  The snippets
# ---------------------------------------------------------------------------

#snippets-1 [*] -> [*]
# Adds the snippets of: stack and return stack.
word snippets-1
    "dup" "" "3 dup + puti cr" snip
    "drop" "" "1 2 drop puti cr" snip
    "swap" "" "1 2 swap - puti cr" snip
    "over" "" "1 2 over + + puti cr" snip
    "rot" "" "1 2 3 rot puti cr puti cr puti cr" snip
    "pick" "" "10 20 30 2 pick puti cr drop drop drop" snip
    "rpick" "" "5 >r 6 >r 1 rpick puti cr rdrop rdrop" snip
    ">r" "" "7 >r r> puti cr" snip
    "r>" "" "8 >r 9 >r r> r> - puti cr" snip
    "rdrop" "" "1 >r 2 >r rdrop r> puti cr" snip
    "rswap" "" "1 >r 2 >r rswap r> puti cr r> puti cr" snip
end

#snippets-2 [*] -> [*]
# Adds the snippets of: arithmetic and comparisons (edges included).
word snippets-2
    "+" "" "9223372036854775807 1 + puti cr 2 3 + puti cr" snip
    "-" "" "5 7 - puti cr" snip
    "*" "" "-6 7 * puti cr 4294967296 4294967296 * puti cr" snip
    "/" "" "-7 2 / puti cr 7 -2 / puti cr" snip
    "%" "" "-7 2 % puti cr 7 -2 % puti cr" snip
    "==" "" "3 3 == puti cr 3 4 == puti cr" snip
    "!=" "" "3 3 != puti cr 3 4 != puti cr" snip
    ">" "" "3 4 > puti cr 4 3 > puti cr" snip
    "<" "" "-1 0 < puti cr 0 -1 < puti cr" snip
    ">=" "" "3 3 >= puti cr 2 3 >= puti cr" snip
    "<=" "" "3 3 <= puti cr 4 3 <= puti cr" snip
    "not" "" "0 not puti cr 5 not puti cr" snip
end

#snippets-3 [*] -> [*]
# Adds the snippets of: nil.
word snippets-3
    "nil" "" "nil nil? puti cr" snip
    "nil?" "" "nil nil? puti cr 0 nil? puti cr" snip
end

#snippets-4 [*] -> [*]
# Adds the snippets of: strings.
word snippets-4
    "string-equal?" "" "\"ab\" \"ab\" string-equal? puti cr \"ab\" \"ac\" string-equal? puti cr" snip
    "string-length" "" "\"größe\" string-length puti cr \"\" string-length puti cr" snip
    "string-append" "" "\"ab\" \"cd\" string-append puts cr" snip
    "try-string>int" "" "\"42\" try-string>int puti cr puti cr \"x\" try-string>int puti cr drop" snip
    "string-contains?" "" "\"hello\" \"ell\" string-contains? puti cr \"hello\" \"z\" string-contains? puti cr" snip
    "string-starts-with?" "" "\"hello\" \"he\" string-starts-with? puti cr \"hello\" \"lo\" string-starts-with? puti "
        "cr" str_cat snip
    "string-ends-with?" "" "\"hello\" \"lo\" string-ends-with? puti cr \"hello\" \"he\" string-ends-with? puti cr" snip
    "int>string" "" "-15 int>string puts cr" snip
    "identifier?" "" "\"a_b\" identifier? puti cr \"1a\" identifier? puti cr \"größe\" identifier? puti cr" snip
end

#snippets-5 [*] -> [*]
# Adds the snippets of: lists.
word snippets-5
    "list-new" "" "list-new list-length puti cr" snip
    "list-append" "" "list-new 1 list-append 2 list-append list-length puti cr" snip
    "list-pop" "" "list-new 4 list-append list-pop puti cr puti cr list-length puti cr" snip
    "list-pop-front" "" "list-new 4 list-append 5 list-append list-pop-front puti cr puti cr list-length "
        "puti cr" str_cat snip
    "list-peek-front" "" "list-new 9 list-append list-peek-front puti cr" snip
    "list-push-front" "" "list-new 1 list-append 0 list-push-front 0 list-get puti cr" snip
    "list-reverse" "" "list-new 1 list-append 2 list-append list-reverse 0 list-get puti cr" snip
    "list-clear" "" "list-new 1 list-append list-clear list-length puti cr" snip
    "list-length" "" "list-new 1 list-append 1 list-append list-length puti cr" snip
    "list-empty?" "" "list-new list-empty? puti cr list-new 1 list-append list-empty? puti cr" snip
    "list-get" "" "list-new 1 list-append 2 list-append -1 list-get puti cr" snip
    "list-set" "" "list-new 1 list-append 0 7 list-set 0 list-get puti cr" snip
    "list-extend" "" "list-new 1 list-append list-new 2 list-append list-extend list-length puti cr" snip
    "list-last" "" "list-new 1 list-append 2 list-append list-last puti cr" snip
    "list-clone" "" "list-new 5 list-append list-clone list-length puti cr" snip
end

#snippets-6 [*] -> [*]
# Adds the snippets of: maps.
word snippets-6
    "map-new" "" "map-new map-length puti cr" snip
    "map-set" "" "map-new \"a\" 1 map-set \"a\" 2 map-set map-length puti cr" snip
    "map-get" "" "map-new \"a\" 10 map-set \"a\" map-get puti cr puti cr map-new \"z\" map-get puti cr "
        "nil? puti cr" str_cat snip
    "map-has?" "" "map-new \"k\" 0 map-set \"k\" map-has? puti cr map-new \"k\" map-has? puti cr" snip
    "map-length" "" "map-new \"a\" 1 map-set \"b\" 2 map-set map-length puti cr" snip
    "map-empty?" "" "map-new map-empty? puti cr" snip
    "map-clear" "" "map-new \"a\" 1 map-set map-clear map-length puti cr" snip
    "map-keys" "" "map-new \"b\" 1 map-set \"a\" 2 map-set map-keys 0 list-get puts cr" snip
    "map-values" "" "map-new \"b\" 1 map-set \"a\" 2 map-set map-values 1 list-get puti cr" snip
end

#snippets-7 [*] -> [*]
# Adds the snippets of: tokens and the parser.
word snippets-7
    "token-lexeme" parser-prelude "consume-print word-x" snip
    "token-with-lexeme" parser-prelude "
word retoken ct-parser-consume \"renamed\" token-with-lexeme token-lexeme puts cr end
immediate compile-only
" str_cat "retoken x" snip
    "token-line" parser-prelude "
word line-of ct-parser-consume token-line 0 > puti cr end
immediate compile-only
" str_cat "line-of x" snip
    "token-column" parser-prelude "
word col-of ct-parser-consume token-column 0 > puti cr end
immediate compile-only
" str_cat "col-of x" snip
    "ct-parser-consume" parser-prelude "consume-print a consume-print b" snip
    "ct-parser-peek" "
word peek0 0 ct-parser-peek token-lexeme puts cr end
immediate compile-only
" "peek0 drop-me drop" snip
    "ct-parser-eof?" "
word at-end ct-parser-eof? puti cr end
immediate compile-only
" "at-end" snip
    "ct-parser-inject" "
word inject-2 list-new ct-parser-current \"2\" token-with-lexeme list-append ct-parser-inject end
immediate compile-only
" "inject-2 puti cr" snip
    "ct-parser-current" "
word current ct-parser-current token-lexeme puts cr end
immediate compile-only
" "current" snip
    "ct-parser-error" "
word fail \"boom\" ct-parser-error end
immediate compile-only
" "fail" snip
end

#snippets-8 [*] -> [*]
# Adds the snippets of: output buffers: only their stack effects are visible here.
word snippets-8
    "ct-output-append-data" "" "\"x: dq 1\" ct-output-append-data 1 puti cr" snip
    "ct-output-clear-data" "" "ct-output-clear-data 1 puti cr" snip
    "ct-output-set-data" "" "list-new \"x: dq 1\" list-append ct-output-set-data 1 puti cr" snip
    "ct-output-append-text-preamble" "" "\"; nothing\" ct-output-append-text-preamble 1 puti cr" snip
    "ct-output-clear-text-preamble" "" "ct-output-clear-text-preamble 1 puti cr" snip
    "ct-output-set-text-preamble" "" "list-new ct-output-set-text-preamble 1 puti cr" snip
    "ct-output-append-bss" "" "\"y: resq 1\" ct-output-append-bss 1 puti cr" snip
    "ct-output-clear-bss" "" "ct-output-clear-bss 1 puti cr" snip
    "ct-output-set-bss" "" "list-new \"y: resq 1\" list-append ct-output-set-bss 1 puti cr" snip
end

#snippets-9 [*] -> [*]
# Adds the snippets of: token hook.
word snippets-9
    "ct-parser-set-token-hook" "
word hook token-lexeme \"skipme\" string-equal? end
compile-only
word install \"hook\" ct-parser-set-token-hook end
immediate compile-only
word remove ct-parser-clear-token-hook end
immediate compile-only
" "install skipme 5 remove puti cr" snip
    "ct-parser-clear-token-hook" "
word hook token-lexeme \"skipme\" string-equal? end
compile-only
word install \"hook\" ct-parser-set-token-hook end
immediate compile-only
word remove ct-parser-clear-token-hook end
immediate compile-only
" "install remove 6 puti cr" snip
end

#snippets-10 [*] -> [*]
# Adds the snippets of: quotations and Syntax values.
word snippets-10
    "emit" "
word put-7 `7` emit end
immediate compile-only
" "put-7 puti cr" snip
    "list>syntax" "" "`a b` syntax>list list>syntax syntax-length puti cr" snip
    "syntax>list" "" "`a b c` syntax>list list-length puti cr" snip
    "syntax-length" "" "`a b` syntax-length puti cr" snip
end

#snippets-11 [*] -> [*]
# Adds the snippets of: macro forms.
word snippets-11
    "macro: quotation with parameters" "macro add3 (a b c) `$a $b + $c +` emit ;" "add3 1 2 39 puti cr" snip
    "macro: general body" "macro pick-one (x) $x token-lexeme \"0\" string-equal? if `100` emit else `$x 1 +` emit end ;" "pick-one 0 puti cr pick-one 6 puti cr" snip
    "macro: quotation argument" "macro twice (code) `$code $code` emit ;" "twice `3 4 +` + puti cr" snip
    "macro: unquote and pasting" "macro getter (n) `word get-$( $n token-lexeme ) $( 6 7 * ) end` emit ;
getter x" "get-x puti cr" snip
    "macro: called from a macro" "macro one `1` emit ;
macro one-plus (x) one `$x +` emit ;" "one-plus 41 puti cr" snip
    "macro: const" "const ANSWER 42" "ANSWER puti cr" snip
    "float literals are IEEE bits" "import float.sl" "1.5 2.25 f+ float>int puti cr 0.1 0.2 f< puti cr" snip
    "ct-definition-prefer-l2-by-name" "
word twice dup + end
" "\"twice\" ct-definition-prefer-l2-by-name puti cr" snip
end

#snippets-12 [*] -> [*]
# Adds the snippets of: more stack words.
word snippets-12
    "nip" "" "1 2 nip puti cr" snip
    "tuck" "" "1 2 tuck puti cr puti cr puti cr" snip
    "-rot" "" "1 2 3 -rot puti cr puti cr puti cr" snip
    "2dup" "" "1 2 2dup + puti cr + puti cr" snip
    "2drop" "" "1 2 3 2drop puti cr" snip
    "r@" "" "5 >r r@ puti cr r> puti cr" snip
end

#snippets-13 [*] -> [*]
# Adds the snippets of: strings, names and Syntax values.
word snippets-13
    "string-replace" "" "\"a-b-c\" \"-\" \"+\" string-replace puts cr \"aaa\" \"a\" \"bb\" string-replace puts cr" snip
    "string-join" "" "list-new \"x\" list-append \"y\" list-append \", \" string-join puts cr" snip
    "string-split" "" "\"a,b,,c\" \",\" string-split repr puts cr \"abc\" \",\" string-split list-length puti "
        "cr" str_cat snip
    "string-strip" "" "\"  hi there \\t\\n\" string-strip repr puts cr" snip
    "string-lower" "" "\"MiXeD Größe\" string-lower puts cr" snip
    "string-upper" "" "\"MiXeD Größe\" string-upper puts cr" snip
    "string-utf8-length" "" "\"größe\" string-utf8-length puti cr \"\" string-utf8-length puti cr" snip
    "static-assert" "" "1 static-assert 5 static-assert \"ok\" puts cr" snip
    "repr" "" "map-new \"k\" list-new 1 list-append nil list-append \"q\\\"\\n\" list-append map-set 2 "
        "\"two\" map-set nil 5 map-set \"é😀\" 1 map-set repr puts cr `a b` repr puts cr" str_cat snip
    "token?" "" "\"zz\" token? puti cr 1 token? puti cr" snip
    "ct-definition-exists?" "word my-word 1 end" "\"my-word\" ct-definition-exists? puti cr \"no-such-word-xyz\" ct-definition-exists? "
        "puti cr" str_cat snip
    "ct-definition-list-names" "" "ct-definition-list-names dup list-length 100 > puti cr \"list-new\" list-contains? "
        "puti cr" str_cat snip
    "ct-definition-list-names-prefix" "" "\"string-sp\" ct-definition-list-names-prefix repr puts cr" snip
end

#snippets-14 [*] -> [*]
# Adds the snippets of: lists and maps.
word snippets-14
    "list-contains?" "" "list-new 1 list-append list-new 2 list-append list-append dup list-new 2 "
        "list-append list-contains? puti cr \"a\" list-contains? puti cr" str_cat snip
    "list-find" "" "list-new 5 list-append 7 list-append dup 7 list-find puti cr puti cr 9 list-find "
        "puti cr puti cr" str_cat snip
    "list-insert" "" "list-new 1 list-append 3 list-append 1 2 list-insert 3 4 list-insert -1 0 "
        "list-insert repr puts cr" str_cat snip
    "list-remove" "" "list-new 1 list-append 2 list-append 3 list-append -1 list-remove puti cr 0 "
        "list-remove puti cr repr puts cr" str_cat snip
    "list-slice" "" "list-new 1 list-append 2 list-append 3 list-append dup 1 -1 list-slice repr puts "
        "cr dup -10 2 list-slice repr puts cr 3 1 list-slice repr puts cr" str_cat snip
    "list-deep-clone" "" "list-new list-new 1 list-append list-append dup list-deep-clone dup 0 list-get 9 "
        "list-append drop repr puts cr repr puts cr" str_cat snip
    "map-clone" "" "map-new \"a\" 1 map-set dup map-clone \"b\" 2 map-set map-length puti cr map-length "
        "puti cr" str_cat snip
    "map-delete" "" "map-new \"a\" 1 map-set \"b\" 2 map-set \"c\" 3 map-set \"b\" map-delete puti cr \"zz\" "
        "map-delete puti cr map-keys repr puts cr" str_cat snip
    "map-merge" "" "map-new \"a\" 1 map-set \"b\" 2 map-set map-new \"b\" 9 map-set \"c\" 3 map-set "
        "map-merge repr puts cr" str_cat snip
end

#snippets-15 [*] -> [*]
# Adds the snippets of: tokens, the token stream, and macro records.
word snippets-15
    "lexeme" "" "\"abc\" lexeme puts cr `xy` syntax>list 0 list-get lexeme puts cr" snip
    "token-slice" "" "`größe` syntax>list 0 list-get 1 4 token-slice token-lexeme puts cr" snip
    "ct-parser-tail" "
word tail-count ct-parser-tail list-length 0 > puti cr ct-parser-tail 0 list-get token-lexeme puts cr end
immediate compile-only
" "tail-count 5 drop" snip
    "ct-parser-slice" "
word grab ct-parser-get-pos dup 2 + ct-parser-slice dup list-length puti cr 1 list-get token-lexeme puts cr end
immediate compile-only
" "grab 5 6 2drop" snip
    "ct-parser-expected" "
word exp \"5\" ct-parser-expected puti cr token-lexeme puts cr
  list-new \"x\" list-append \"y\" list-append ct-parser-expected puti cr nil? puti cr end
immediate compile-only
" "exp 5 drop" snip
    "ct-parser-error-at" "" "\"boom\" 1 1 ct-parser-error-at" snip
    "ct-macro-get-by-name" "macro pm (a b) `$a $b +` emit ;" "\"pm\" ct-macro-get-by-name puti cr dup \"parameters\" map-get drop repr puts cr dup "
        "\"body\" map-get drop syntax-length puti cr \"metadata\" map-get drop repr puts cr " str_cat
        "\"nope\" ct-macro-get-by-name puti cr nil? puti cr" str_cat snip
    "ct-macro-set-by-name" "macro pm (a b) `$a $b +` emit ;" "\"pm\" map-new \"metadata\" map-new \"doc\" \"adds\" map-set map-set "
        "ct-macro-set-by-name puti cr \"pm\" ct-macro-get-by-name drop \"metadata\" map-get " str_cat
        "drop \"doc\" map-get drop puts cr \"pm\" map-new \"body\" `\\` \\$a \\$b * \\` emit` " str_cat
        "map-set ct-macro-set-by-name puti cr \"pm\" ct-macro-get-by-name drop \"body\" " str_cat
        "map-get drop syntax-length puti cr \"nope\" map-new ct-macro-set-by-name puti cr" str_cat snip
    "ct-macro-set-by-name: the new body expands" "
macro pm (a b) `$a $b +` emit ;
word fix \"pm\" map-new \"body\" `\\` \\$a \\$b * \\` emit` map-set ct-macro-set-by-name drop end
immediate compile-only
" "fix pm 3 4 puti cr" snip
end

#snippets-16 [*] -> [*]
# Adds the snippets of: match over the input (macro bodies).
word snippets-16
    "match: literals, captures, default" "
macro simp
    match
        [$x:int, +, 0] => `$x` emit
        [0, +, $x:int] => `$x` emit
        [$x:int, \\*, 1] => `$x` emit
        [_] =>
    end
;" "simp 5 + 0 puti cr simp 0 + 6 puti cr simp 7 * 1 puti cr simp 8 puti cr" snip
    "match: constraints and wildcard" "
macro kind
    match
        [$x:int] => `1` emit
        [$x:float] => `2` emit
        [$x:string] => `3` emit
        [$x:ident] => `4` emit
        [*] => `5` emit
    end
;" "kind 12 puti cr kind 1.5 puti cr kind \"s\" puti cr kind foo puti cr kind ; puti "
        "cr" str_cat snip
    "match: a repeated name must match the same value" "
macro same
    match
        [$a, $a] => `1` emit
        [$a, $b] => `0` emit
    end
;" "same x x puti cr same x y puti cr" snip
    "match: a quotation is one syntax value" "
macro twice-q
    match
        [$s:syntax] => `$s $s +` emit
    end
;" "twice-q `20` puti cr" snip
    "match: no clause fits" "
macro only-int
    match
        [$x:int] => `$x` emit
    end
;" "only-int foo" snip
    "match: repetition groups" "
macro sum-all
    match
        [$( $x:int )*, \\;] => `0 $( $x + )*` emit
    end
;" "sum-all 1 2 3 4 ; puti cr sum-all ; puti cr" snip
    "match: repetition with a separator" "
macro listsum
    match
        [$( $x:int ),+, end] => `0 $( $x + )*` emit
    end
;" "listsum 5 , 6 , 7 end puti cr" snip
    "match: repetition defining words" "
macro pairs
    match
        [ $( $k, =, $v:int ),+, end ] => `$( word $k $v end )*` emit
    end
;
pairs aa = 1 , bb = 2 end" "aa bb + puti cr" snip
    "match: repetition gives back for the rest" "
macro last-is-7
    match
        [$( $x:int )*, 7, \\;] => `1` emit
        [_] => `0` emit
    end
;" "last-is-7 1 2 7 ; puti cr" snip
    "match: a repeated name needs its group" "
macro bad-splice
    match
        [$( $x:int )*, \\;] => `$x` emit
    end
;" "bad-splice 1 2 ;" snip
    "match: + needs one" "
macro one-plus
    match
        [$( $x:int )+, \\;] => `1` emit
        [\\;] => `0` emit
    end
;" "one-plus ; puti cr one-plus 4 ; puti cr" snip
end

#snippets-17 [*] -> [*]
# Adds the snippets of: random numbers (the same stream as Python's random.Random), diagnostics, event objects.
word snippets-17
    "ct-rng-seed" "" "12345 ct-rng-seed 100 ct-rng-int puti cr 12345 ct-rng-seed 100 ct-rng-int puti cr" snip
    "ct-rng-int" "" "7 ct-rng-seed 10 ct-rng-int puti cr 1000000 ct-rng-int puti cr 1000000000000 "
        "ct-rng-int puti cr 1 ct-rng-int puti cr" str_cat snip
    "ct-rng-int: a large seed" "" "-5 ct-rng-seed 1000 ct-rng-int puti cr 18446744073 ct-rng-seed "
        "9223372036854775807 ct-rng-int puti cr" str_cat snip
    "ct-rng-range" "" "99 ct-rng-seed 5 9 ct-rng-range puti cr -10 -3 ct-rng-range puti cr 4 4 "
        "ct-rng-range puti cr" str_cat snip
    "ct-rng-range: lo above hi" "" "9 5 ct-rng-range puti cr" snip
    "ct-diagnostic-warning" "" "\"careful\" ct-diagnostic-warning 1 puti cr" snip
    "ct-diagnostic-note" "" "\"fyi\" ct-diagnostic-note 2 puti cr" snip
    "ct-diagnostic-error" "" "\"stop\" ct-diagnostic-error 3 puti cr" snip
    "ct-diagnostic-error-at" "" "\"stop\" 1 1 ct-diagnostic-error-at" snip
    "event-new" "" "\"my.event\" event-new repr puts cr" snip
    "event-name" "" "\"my.event\" event-new event-name puts cr" snip
    "event-payload" "" "\"e\" event-new \"k\" 5 event-payload-set event-payload repr puts cr" snip
    "event-payload-get" "" "\"e\" event-new \"k\" 5 event-payload-set dup \"k\" event-payload-get puti cr puti cr "
        "\"z\" event-payload-get puti cr nil? puti cr" str_cat snip
    "event-payload-set" "" "\"e\" event-new \"a\" 1 event-payload-set \"b\" \"x\" event-payload-set repr puts cr" snip
    "event-timestamp" "" "\"e\" event-new event-timestamp puti cr nil? puti cr map-new \"event\" \"x\" map-set "
        "\"payload\" map-new map-set \"timestamp_ns\" 42 map-set event-timestamp puti cr puti " str_cat
        "cr" str_cat snip
end

#snippets-18 [*] -> [*]
# Adds the snippets of: tokenizer configuration, token origins.
word snippets-18
    "ct-tokenizer-get-config" "" "ct-tokenizer-get-config repr puts cr" snip
    "ct-tokenizer-set-config" "" "ct-tokenizer-get-config map-new \"separators\" list-new \"+\" list-append \"->\" "
        "list-append map-set ct-tokenizer-set-config ct-tokenizer-get-config repr puts cr " str_cat
        "\"a->b+c\" \"<t>\" ct-tokenizer-run dup list-length puti cr 1 list-get token-lexeme " str_cat
        "puts cr ct-tokenizer-set-config" str_cat snip
    "ct-tokenizer-run" "" "\"ab cd\\n  éf\" \"<x>\" ct-tokenizer-run dup list-length puti cr 2 list-get "
        "token-lexeme puts cr" str_cat snip
    "token-origin" "" "\"ab cd\\n  éf\" \"<x>\" ct-tokenizer-run 2 list-get token-origin dup "
        "source-origin-path puts cr dup source-origin-start puti cr dup source-origin-end " str_cat
        "puti cr dup source-origin-start-line puti cr dup source-origin-start-column puti " str_cat
        "cr dup source-origin-end-line puti cr source-origin-end-column puti cr" str_cat snip
    "source-origin-path" "" "\"x y\" \"<p>\" ct-tokenizer-run 1 list-get token-origin source-origin-path puts cr" snip
    "source-origin-start" "" "\"x yz\" \"<p>\" ct-tokenizer-run 1 list-get token-origin source-origin-start puti "
        "cr" str_cat snip
    "source-origin-end" "" "\"x yz\" \"<p>\" ct-tokenizer-run 1 list-get token-origin source-origin-end puti cr" snip
    "source-origin-start-line" "" "\"x\\ny\" \"<p>\" ct-tokenizer-run 1 list-get token-origin source-origin-start-line "
        "puti cr" str_cat snip
    "source-origin-start-column" "" "\"x\\n  y\" \"<p>\" ct-tokenizer-run 1 list-get token-origin "
        "source-origin-start-column puti cr" str_cat snip
    "source-origin-end-line" "" "\"x\\ny\" \"<p>\" ct-tokenizer-run 1 list-get token-origin source-origin-end-line "
        "puti cr" str_cat snip
    "source-origin-end-column" "" "\"x\\n  yz\" \"<p>\" ct-tokenizer-run 1 list-get token-origin "
        "source-origin-end-column puti cr" str_cat snip
end

#snippets-19 [*] -> [*]
# Adds the snippets of: expansion frames: what made a token (macro, rewrite, token hook).
word snippets-19
    "token-from-origin" "" "\"x yz\" \"<p>\" ct-tokenizer-run 1 list-get token-origin \"abc\" swap "
        "token-from-origin dup token-lexeme puts cr dup token-column puti cr dup " str_cat
        "token-expansion-chain list-length puti cr token-origin source-origin-end puti cr" str_cat snip
    "token-from-origin: empty lexeme" "" "\"x\" \"<p>\" ct-tokenizer-run 0 list-get token-origin \"\" swap token-from-origin" snip
    "token-expansion-chain" frame-prelude "
macro probe_macro `inspect_next frame_target` emit ;
" str_cat "probe_macro drop" snip
    "token-expansion-chain: plain token" "" "\"x\" \"<p>\" ct-tokenizer-run 0 list-get token-expansion-chain list-length puti cr" snip
    "expansion-frame-kind" frame-prelude "
word frame_setup
  \"frame_rule\" list-new \"frame_trigger\" list-append
  list-new \"inspect_next\" list-append \"frame_target\" list-append
  ct-rewrite-add-grammar-named drop
end
compile-time frame_setup
" str_cat "frame_trigger drop" snip
    "expansion-frame-name" frame-prelude "
word hook_probe
  dup token-lexeme \"hook_trigger\" string-equal? if
    list-new over \"inspect_next\" token-with-lexeme list-append over \"frame_target\" token-with-lexeme list-append
    ct-parser-inject drop 1
  else drop 0 end
end
compile-only
word install_hook \"hook_probe\" ct-parser-set-token-hook end
compile-time install_hook
" str_cat "hook_trigger drop ct-parser-clear-token-hook" snip
    "expansion-frame-call-site" frame-prelude "
macro site_macro `inspect_site frame_target` emit ;
" str_cat "site_macro drop" snip
    "expansion-frame-definition-origin" frame-prelude "
macro def_macro `inspect_definition frame_target` emit ;
" str_cat "def_macro drop" snip
    "expansion-frame-kind: not a frame" "" "1 expansion-frame-kind" snip
    "ct-macro-context" "
word ctx_name ct-macro-context \"macro\" map-get drop end compile-only
macro inner
  ct-macro-context dup \"macro\" map-get drop puts cr
  dup \"expansion-trace\" map-get drop list-length puti cr
  dup \"call-site\" map-get drop nil? puti cr
  \"definition-origin\" map-get drop nil? puti cr
;
macro outer ctx_name puts cr inner ;
" "outer" snip
    "ct-macro-context: outside a macro" "" "ct-macro-context drop" snip
    "ct-parser-collect-until" "
word grab \"stop\" ct-parser-collect-until puti cr list-length puti cr end
immediate compile-only
" "grab a b c stop 7 puti cr" snip
end

#snippets-20 [*] -> [*]
# Adds the snippets of: language packs and their token hooks (handles are compared by use, not printed).
word snippets-20
    "ct-lang-create" "" "\"p1\" ct-lang-create puti cr \"p1\" ct-lang-create puti cr" snip
    "ct-lang-exists?" "" "\"p2\" ct-lang-exists? puti cr \"p2\" ct-lang-create drop \"p2\" ct-lang-exists? puti "
        "cr" str_cat snip
    "ct-lang-activate" "" "\"p3\" ct-lang-create drop \"p3\" ct-lang-activate puti cr \"p3\" ct-lang-activate "
        "puti cr" str_cat snip
    "ct-lang-deactivate" "" "\"p4\" ct-lang-create drop \"p4\" ct-lang-deactivate puti cr \"p4\" ct-lang-activate "
        "drop \"p4\" ct-lang-deactivate puti cr" str_cat snip
    "ct-lang-status" "" "\"p5\" ct-lang-create drop \"p5\" ct-lang-status puti cr dup \"name\" map-get drop "
        "puts cr dup \"active\" map-get drop puti cr \"token_hooks\" map-get drop list-length " str_cat
        "puti cr \"nope\" ct-lang-status puti cr nil? puti cr" str_cat snip
    "ct-lang-add-token-hook" "
word shout dup token-lexeme \"yell\" string-equal? if drop `99` syntax>list ct-parser-inject 1 else drop 0 end end
compile-only
word hook-on \"p6\" ct-lang-create drop \"p6\" \"shout\" ct-lang-add-token-hook drop \"p6\" ct-lang-activate drop end
immediate compile-only
" "hook-on yell puti cr" snip
    "ct-lang-remove-token-hook" "
word shout2 dup token-lexeme \"yell\" string-equal? if drop `7` syntax>list ct-parser-inject 1 else drop 0 end end
compile-only
word hooks-off \"p7\" ct-lang-create drop \"p7\" ct-lang-activate drop
  \"p7\" \"shout2\" ct-lang-add-token-hook dup ct-lang-remove-token-hook puti cr ct-lang-remove-token-hook puti cr end
immediate compile-only
" "hooks-off 5 puti cr" snip
    "ct-lang-register-macro" "
macro m8 `8` emit ;
word own \"p8\" ct-lang-create drop \"p8\" \"m8\" ct-lang-register-macro puti cr \"p8\" \"nope\" ct-lang-register-macro puti cr end
immediate compile-only
" "own" snip
    "ct-lang-register-word" "
word w9 9 end
word own9 \"p9\" ct-lang-create drop \"p9\" ct-lang-activate drop \"p9\" \"w9\" ct-lang-register-word puti cr end
immediate compile-only
" "own9 w9 puti cr" snip
    "ct-definition-set-effect" "word two 1 2 end" "\"two\" 0 2 ct-definition-set-effect puti cr \"nope\" 1 1 ct-definition-set-effect "
        "puti cr" str_cat snip
    "ct-definition-effect" "word three 1 2 3 end" "\"three\" 0 3 ct-definition-set-effect drop \"three\" ct-definition-effect puti cr "
        "puti cr puti cr \"nope\" ct-definition-effect puti cr nil? puti cr nil? puti cr" str_cat snip
    "ct-definition-set-rstack-effect" "word push1 >r end" "\"push1\" 0 1 ct-definition-set-rstack-effect puti cr "
        "\"nope\" 1 1 ct-definition-set-rstack-effect puti cr \"push1\" nil 1 ct-definition-set-rstack-effect puti cr" str_cat snip
end

#snippets-21 [*] -> [*]
# Adds the snippets of: the rewrite engine (handles are compared by use, not printed).
word snippets-21
    "ct-rewrite-add-reader" "
word setup list-new \"sq\" list-append list-new \"dup\" list-append \"*\" list-append ct-rewrite-add-reader drop end
immediate compile-only
" "setup 7 sq puti cr" snip
    "ct-rewrite-add-reader-named" "
word setup \"dbl\" list-new \"dbl\" list-append list-new \"2\" list-append \"*\" list-append ct-rewrite-add-reader-named drop end
immediate compile-only
" "setup 21 dbl puti cr" snip
    "ct-rewrite-add-grammar" "
word setup list-new \"$a\" list-append \"plus\" list-append \"$b\" list-append
  list-new \"$a\" list-append \"$b\" list-append \"+\" list-append ct-rewrite-add-grammar drop end
immediate compile-only
" "setup 2 plus 3 puti cr" snip
    "ct-rewrite-add-grammar-named" "
word setup \"swapper\" list-new \"$*xs\" list-append \"rev!\" list-append list-new \"$*xs\" list-append \"swap\" list-append
  ct-rewrite-add-grammar-named drop end
immediate compile-only
" "setup 1 2 rev! - puti cr" snip
    "ct-rewrite-run-on-list" "" "\"grammar\" list-new \"$x:int\" list-append \"inc\" list-append list-new \"$x\" "
        "list-append \"1\" list-append \"+\" list-append ct-rewrite-add-grammar drop " str_cat
        "\"grammar\" list-new \"5\" list-append \"inc\" list-append \"a\" list-append " str_cat
        "ct-rewrite-run-on-list list-length puti cr repr puts cr" str_cat snip
    "ct-rewrite-dry-run" "" "\"reader\" list-new \"x\" list-append list-new \"y\" list-append "
        "ct-rewrite-add-reader-named drop \"reader\" list-new \"x\" list-append \"x\" " str_cat
        "list-append 1 ct-rewrite-dry-run 0 list-get dup \"rule\" map-get drop puts cr " str_cat
        "\"after\" map-get drop repr puts cr repr puts cr" str_cat snip
    "ct-rewrite-remove" "" "list-new \"q\" list-append list-new \"r\" list-append ct-rewrite-add-reader dup "
        "ct-rewrite-remove puti cr ct-rewrite-remove puti cr" str_cat snip
    "ct-rewrite-clear-reader" "" "list-new \"q\" list-append list-new \"r\" list-append ct-rewrite-add-reader drop "
        "ct-rewrite-clear-reader puti cr ct-rewrite-clear-reader puti cr" str_cat snip
    "ct-rewrite-clear-grammar" "" "list-new \"q\" list-append list-new \"r\" list-append ct-rewrite-add-grammar drop "
        "ct-rewrite-clear-grammar puti cr" str_cat snip
    "ct-rewrite-list-reader" "" "\"n1\" list-new \"q\" list-append list-new \"r\" list-append "
        "ct-rewrite-add-reader-named drop ct-rewrite-list-reader dup list-length puti cr " str_cat
        "0 list-get \"name\" map-get drop puts cr" str_cat snip
    "ct-rewrite-list-grammar" "" "ct-rewrite-list-grammar list-length puti cr" snip
    "ct-rewrite-set-loop-detection" "" "0 ct-rewrite-set-loop-detection ct-rewrite-loop-detection? puti cr 1 "
        "ct-rewrite-set-loop-detection ct-rewrite-loop-detection? puti cr" str_cat snip
    "ct-rewrite-loop-detection?" "" "ct-rewrite-loop-detection? puti cr" snip
    "ct-rewrite-get-loop-reports" "" "ct-rewrite-get-loop-reports list-length puti cr" snip
    "ct-rewrite-clear-loop-reports" "" "ct-rewrite-clear-loop-reports puti cr" snip
    "ct-rewrite-set-max-steps" "" "77 ct-rewrite-set-max-steps ct-rewrite-get-max-steps puti cr" snip
    "ct-rewrite-get-max-steps" "" "ct-rewrite-get-max-steps puti cr" snip
    "ct-rewrite-set-pipeline-active" "" "\"grammar\" \"extra\" 1 ct-rewrite-set-pipeline-active \"grammar\" "
        "ct-rewrite-list-active-pipelines repr puts cr \"grammar\" \"extra\" 0 " str_cat
        "ct-rewrite-set-pipeline-active \"grammar\" ct-rewrite-list-active-pipelines repr " str_cat
        "puts cr" str_cat snip
    "ct-rewrite-list-active-pipelines" "" "\"reader\" ct-rewrite-list-active-pipelines repr puts cr" snip
    "ct-rewrite-scope-push" "" "ct-rewrite-scope-push puti cr \"reader\" \"p\" 1 ct-rewrite-set-pipeline-active "
        "ct-rewrite-scope-pop puti cr \"reader\" ct-rewrite-list-active-pipelines repr puts " str_cat
        "cr" str_cat snip
    "ct-rewrite-scope-pop" "" "ct-rewrite-scope-pop puti cr" snip
    "ct-rewrite-rule-set-priority" "" "list-new \"q\" list-append list-new \"r\" list-append ct-rewrite-add-reader dup 5 "
        "ct-rewrite-rule-set-priority puti cr ct-rewrite-rule-get-priority puti cr puti " str_cat
        "cr" str_cat snip
    "ct-rewrite-rule-get-priority" "" "\"reader\" \"nope\" ct-rewrite-rule-get-priority puti cr nil? puti cr" snip
    "ct-rewrite-rule-set-enabled" "" "list-new \"q\" list-append list-new \"r\" list-append ct-rewrite-add-reader dup 0 "
        "ct-rewrite-rule-set-enabled puti cr ct-rewrite-rule-get-enabled puti cr puti cr" str_cat snip
    "ct-rewrite-rule-get-enabled" "" "\"r1\" list-new \"q\" list-append list-new \"r\" list-append "
        "ct-rewrite-add-reader-named drop \"reader\" \"r1\" ct-rewrite-rule-get-enabled puti " str_cat
        "cr puti cr" str_cat snip
    "ct-rewrite-rule-set-pipeline" "" "list-new \"q\" list-append list-new \"r\" list-append ct-rewrite-add-reader dup "
        "\"side\" ct-rewrite-rule-set-pipeline puti cr ct-rewrite-rule-get-pipeline puti cr " str_cat
        "puts cr" str_cat snip
    "ct-rewrite-rule-get-pipeline" "" "\"r2\" list-new \"q\" list-append list-new \"r\" list-append "
        "ct-rewrite-add-reader-named drop \"reader\" \"r2\" ct-rewrite-rule-get-pipeline puti " str_cat
        "cr puts cr" str_cat snip
    "ct-rewrite-rule-set-guard" "
word never drop 0 end
compile-only
word setup list-new \"sq\" list-append list-new \"dup\" list-append \"*\" list-append ct-rewrite-add-reader
  \"never\" ct-rewrite-rule-set-guard drop
  list-new \"sq\" list-append list-new \"1\" list-append \"+\" list-append ct-rewrite-add-reader drop end
immediate compile-only
" "setup 7 sq puti cr" snip
    "ct-rewrite-rule-get-guard" "" "list-new \"q\" list-append list-new \"r\" list-append ct-rewrite-add-reader dup \"g\" "
        "ct-rewrite-rule-set-guard drop ct-rewrite-rule-get-guard puti cr puts cr" str_cat snip
    "rewrites: a loop is detected" "
word setup list-new \"a\" list-append list-new \"b\" list-append ct-rewrite-add-grammar drop
  list-new \"b\" list-append list-new \"a\" list-append ct-rewrite-add-grammar drop end
immediate compile-only
" "setup a" snip
    "rewrites: the step budget" "
word setup 3 ct-rewrite-set-max-steps 0 ct-rewrite-set-loop-detection
  list-new \"grow\" list-append list-new \"grow\" list-append \"x\" list-append ct-rewrite-add-reader drop end
immediate compile-only
" "setup grow" snip
    "ct-lang-add-grammar-rewrite-named" "
word setup \"pk\" ct-lang-create drop \"pk\" \"twice\" list-new \"$v\" list-append \"twice\" list-append
  list-new \"$v\" list-append \"2\" list-append \"*\" list-append ct-lang-add-grammar-rewrite-named drop end
immediate compile-only
word on \"pk\" ct-lang-activate drop end
immediate compile-only
" "setup on 4 twice puti cr" snip
    "ct-lang-add-reader-rewrite-named" "
word setup \"pk2\" ct-lang-create drop \"pk2\" \"seven\" list-new \"seven\" list-append list-new \"7\" list-append
  ct-lang-add-reader-rewrite-named drop \"pk2\" ct-lang-status drop \"reader_rewrites\" map-get drop list-length puti cr end
immediate compile-only
" "setup" snip
    "ct-lang-active?" "" "\"pa\" ct-lang-create drop \"pa\" ct-lang-active? puti cr \"pa\" ct-lang-activate drop "
        "\"pa\" ct-lang-active? puti cr" str_cat snip
    "ct-parser-session-begin" "
word peek-then-undo ct-parser-session-begin ct-parser-consume token-lexeme puts cr ct-parser-session-rollback puti cr end
immediate compile-only
" "peek-then-undo 9 puti cr" snip
    "ct-parser-session-commit" "
word take ct-parser-session-begin ct-parser-consume drop ct-parser-session-commit puti cr end
immediate compile-only
" "take 1 5 puti cr" snip
    "ct-parser-session-rollback" "
word nested ct-parser-session-begin ct-parser-session-begin swap ct-parser-session-rollback puti cr
  ct-parser-session-rollback puti cr end
immediate compile-only
" "nested" snip
    "ct-parser-checkpoint" "
word back ct-parser-checkpoint ct-parser-consume drop ct-parser-restore puti cr end
immediate compile-only
" "back 3 puti cr" snip
    "ct-parser-restore" "" "map-new ct-parser-restore" snip
end

#snippets-22 [*] -> [*]
# Adds the snippets of: more language-pack words.
word snippets-22
    "ct-lang-list" "" "\"zb\" ct-lang-create drop \"za\" ct-lang-create drop ct-lang-list repr puts cr" snip
    "ct-lang-list-active" "" "\"zc\" ct-lang-create drop \"zd\" ct-lang-create drop \"zd\" ct-lang-activate drop "
        "ct-lang-list-active repr puts cr" str_cat snip
    "ct-lang-set-meta" "" "\"m1\" ct-lang-create drop \"m1\" map-new \"v\" 3 map-set ct-lang-set-meta puti cr "
        "\"m1\" ct-lang-get-meta puti cr repr puts cr" str_cat snip
    "ct-lang-get-meta" "" "\"nope\" ct-lang-get-meta puti cr nil? puti cr" snip
    "ct-lang-set-token-hook-priority" "
word h-a drop 0 end
compile-only
word setup \"hp\" ct-lang-create drop \"hp\" \"h-a\" ct-lang-add-token-hook dup 7 ct-lang-set-token-hook-priority puti cr
  drop \"hp\" ct-lang-status drop \"token_hooks\" map-get drop 0 list-get \"priority\" map-get drop puti cr end
immediate compile-only
" "setup" snip
    "ct-lang-set-token-hook-enabled" "
word h-b drop 0 end
compile-only
word setup \"he\" ct-lang-create drop \"he\" \"h-b\" ct-lang-add-token-hook 0 ct-lang-set-token-hook-enabled puti cr
  \"he\" ct-lang-status drop \"token_hooks\" map-get drop 0 list-get \"enabled?\" map-get drop puti cr end
immediate compile-only
" "setup" snip
    "ct-lang-set-resource-priority" "
word rw 1 end
word setup \"rp\" ct-lang-create drop \"rp\" \"rw\" ct-lang-register-word drop \"rp\" \"rw\" 4 ct-lang-set-resource-priority
  puti cr \"rp\" \"rw\" ct-lang-get-resource-priority puti cr puti cr end
immediate compile-only
" "setup" snip
    "ct-lang-get-resource-priority" "" "\"rq\" ct-lang-create drop \"rq\" \"none\" ct-lang-get-resource-priority puti cr nil? "
        "puti cr" str_cat snip
    "ct-lang-unregister-resource" "
word gone 1 end
word setup \"ur\" ct-lang-create drop \"ur\" ct-lang-activate drop \"ur\" \"gone\" ct-lang-register-word drop
  \"ur\" \"gone\" ct-lang-unregister-resource puti cr \"gone\" ct-definition-exists? puti cr end
immediate compile-only
" "setup" snip
    "ct-lang-remove" "" "\"rm\" ct-lang-create drop \"rm\" ct-lang-remove puti cr \"rm\" ct-lang-remove puti cr "
        "\"rm\" ct-lang-exists? puti cr" str_cat snip
end

#snippets-23 [*] -> [*]
# Adds the snippets of: syntax values.
word snippets-23
    "syntax-get" "" "`a b c` 1 syntax-get token-lexeme puts cr `a b c` -1 syntax-get token-lexeme "
        "puts cr" str_cat snip
    "syntax-slice" "" "`a b c d` 1 3 syntax-slice repr puts cr `a b c d` -2 10 syntax-slice "
        "syntax-length puti cr" str_cat snip
end

#snippets-24 [*] -> [*]
# Adds the snippets of: source cursors.
word snippets-24
    "source-cursor-new" "" "\"ab\\nc\" \"<s>\" source-cursor-new source-cursor-pos puti cr" snip
    "source-cursor-read" "" "\"héllo\" \"<s>\" source-cursor-new source-cursor-read puti cr source-cursor-read "
        "puti cr source-cursor-pos puti cr" str_cat snip
    "source-cursor-peek" "" "\"xy\" \"<s>\" source-cursor-new dup source-cursor-peek puti cr source-cursor-pos "
        "puti cr" str_cat snip
    "source-cursor-eof?" "" "\"x\" \"<s>\" source-cursor-new dup source-cursor-eof? puti cr source-cursor-read "
        "drop source-cursor-eof? puti cr" str_cat snip
    "source-cursor-pos" "" "\"xyz\" \"<s>\" source-cursor-new 2 source-cursor-set-pos source-cursor-pos puti cr" snip
    "source-cursor-set-pos" "" "\"xyz\" \"<s>\" source-cursor-new 9 source-cursor-set-pos" snip
    "source-cursor-slice" "" "\"héllo world\" \"<s>\" source-cursor-new 1 5 source-cursor-slice puts cr" snip
    "source-cursor-span" "" "\"ab\\ncd\" \"<s>\" source-cursor-new 3 5 source-cursor-span dup "
        "source-origin-start-line puti cr dup source-origin-start-column puti cr " str_cat
        "source-origin-end puti cr" str_cat snip
end

#snippets-25 [*] -> [*]
# Adds the snippets of: diagnostic objects.
word snippets-25
    "diagnostic-new" "" "\"warning\" \"my-code\" nil \"my-phase\" \"careful\" \"x\" \"<p>\" ct-tokenizer-run 0 "
        "list-get token-origin list-new diagnostic-new diagnostic-message puts cr" str_cat snip
    "diagnostic-severity" "" "\"note\" \"c\" nil nil \"m\" \"x\" \"<p>\" ct-tokenizer-run 0 list-get token-origin "
        "list-new diagnostic-new diagnostic-severity puts cr" str_cat snip
    "diagnostic-code" "" "\"note\" \"c1\" nil nil \"m\" \"x\" \"<p>\" ct-tokenizer-run 0 list-get token-origin "
        "list-new diagnostic-new diagnostic-code puts cr" str_cat snip
    "diagnostic-category" "" "\"error\" \"c\" \"my_cat\" nil \"m\" \"x\" \"<p>\" ct-tokenizer-run 0 list-get token-origin "
        "list-new diagnostic-new diagnostic-category puts cr" str_cat snip
    "diagnostic-phase" "" "\"note\" \"c\" nil \"ph\" \"m\" \"x\" \"<p>\" ct-tokenizer-run 0 list-get token-origin "
        "list-new diagnostic-new diagnostic-phase puts cr" str_cat snip
    "diagnostic-message" "" "\"note\" \"c\" nil nil \"hello\" \"x\" \"<p>\" ct-tokenizer-run 0 list-get token-origin "
        "list-new diagnostic-new diagnostic-message puts cr" str_cat snip
    "diagnostic-primary" "" "\"note\" \"c\" nil nil \"m\" \"x yz\" \"<p>\" ct-tokenizer-run 1 list-get token-origin "
        "list-new diagnostic-new diagnostic-primary source-origin-start puti cr" str_cat snip
    "diagnostic-related" "" "\"note\" \"c\" nil nil \"m\" \"x\" \"<p>\" ct-tokenizer-run 0 list-get token-origin "
        "list-new map-new \"kind\" \"see\" map-set \"origin\" \"q\" \"<r>\" ct-tokenizer-run 0 " str_cat
        "list-get token-origin map-set list-append diagnostic-new diagnostic-related dup " str_cat
        "list-length puti cr 0 list-get \"kind\" map-get drop puts cr" str_cat snip
    "diagnostic-new: an error needs a category" "" "\"error\" \"c\" nil nil \"m\" \"x\" \"<p>\" ct-tokenizer-run 0 list-get token-origin "
        "list-new diagnostic-new" str_cat snip
end

#snippets-26 [*] -> [*]
# Adds the snippets of: error recovery (outside a dispatch: the limit, the restore points).
word snippets-26
    "ct-recovery-get-retry-limit" "" "ct-recovery-get-retry-limit puti cr" snip
    "ct-recovery-set-retry-limit" "" "3 ct-recovery-set-retry-limit puti cr ct-recovery-get-retry-limit puti cr 8 "
        "ct-recovery-set-retry-limit drop" str_cat snip
    "ct-recovery-set-retry-limit: not positive" "" "0 ct-recovery-set-retry-limit" snip
    "ct-recovery-list-restore-points" "" "ct-recovery-list-restore-points list-length 0 > puti cr" snip
    "ct-recovery-get-restore-point" "" "ct-recovery-list-restore-points 0 list-get \"id\" map-get drop "
        "ct-recovery-get-restore-point \"stage\" map-get drop puts cr" str_cat snip
    "ct-recovery-get-restore-point: unknown" "" "-5 ct-recovery-get-restore-point" snip
    "ct-recovery-jump" "" "1 ct-recovery-jump" snip
    "ct-recovery-resume" "" "ct-recovery-resume" snip
    "ct-diagnostic-raise" "" "\"error\" \"c\" \"cat\" nil \"boom\" \"x\" \"<p>\" ct-tokenizer-run 0 list-get token-origin "
        "list-new diagnostic-new ct-diagnostic-raise" str_cat snip
    "ct-diagnostic-list" "" "ct-diagnostic-list list-length \"w1\" ct-diagnostic-warning ct-diagnostic-list "
        "list-length swap - puti cr ct-diagnostic-list -1 list-get dup \"severity\" map-get " str_cat
        "drop puts cr \"message\" map-get drop puts cr" str_cat snip
end

#snippets-27 [*] -> [*]
# Adds the snippets of: user events.
word snippets-27
    "ct-event-subscribe" "
word on-ping \"payload\" map-get drop \"n\" map-get drop puti cr end
compile-only
" "\"user.ping\" \"on-ping\" nil ct-event-subscribe drop \"user.ping\" map-new \"n\" 5 "
        "map-set ct-event-emit puti cr" str_cat snip
    "ct-event-unsubscribe" "
word on-pong drop 99 puti cr end
compile-only
" "\"user.pong\" \"on-pong\" nil ct-event-subscribe dup ct-event-unsubscribe puti cr "
        "ct-event-unsubscribe puti cr \"user.pong\" nil ct-event-emit puti cr" str_cat snip
    "ct-event-emit" "
word on-any \"event\" map-get drop puts cr end
compile-only
" "\"app.*\" \"on-any\" nil ct-event-subscribe drop \"app.start\" nil ct-event-emit drop "
        "\"other\" nil ct-event-emit puti cr" str_cat snip
    "ct-event-emit-object" "
word on-obj dup \"timestamp_ns\" map-get drop 123 != puti cr \"payload\" map-get drop \"k\" map-get drop puti cr end
compile-only
" "\"obj.e\" \"on-obj\" nil ct-event-subscribe drop \"obj.e\" event-new \"k\" 8 "
        "event-payload-set \"timestamp_ns\" 123 map-set ct-event-emit-object puti cr" str_cat snip
    "ct-event-enabled?" "" "ct-event-enabled? puti cr" snip
    "ct-event-set-enabled" "" "0 ct-event-set-enabled puti cr ct-event-enabled? puti cr 1 ct-event-set-enabled "
        "puti cr" str_cat snip
    "ct-event-stream-enabled?" "" "ct-event-stream-enabled? puti cr" snip
    "ct-event-stream-set-enabled" "" "0 ct-event-stream-set-enabled puti cr" snip
end

#snippets-28 [*] -> [*]
# Adds the snippets of: definitions: records, bodies and changes (handles compared by use).
word snippets-28
    "ct-definition-get-by-name" "word dw 1 2 + end" "\"dw\" ct-definition-get-by-name puti cr dup \"name\" map-get drop puts cr dup "
        "\"kind\" map-get drop puts cr dup \"priority\" map-get drop puti cr \"compile-only?\" " str_cat
        "map-get drop puti cr \"nope\" ct-definition-get-by-name puti cr nil? puti cr" str_cat snip
    "ct-definition-get" "word dg 1 end" "\"dg\" ct-definition-get-by-name drop \"handle\" map-get drop ct-definition-get puti "
        "cr \"name\" map-get drop puts cr" str_cat snip
    "ct-definition-candidates" "word dc 1 end" "\"dc\" ct-definition-candidates dup list-length puti cr 0 list-get \"name\" map-get "
        "drop puts cr \"zzz\" ct-definition-candidates list-length puti cr" str_cat snip
    "ct-definition-body-by-name" "word db 5 dup + end" "\"db\" ct-definition-body-by-name puti cr dup list-length puti cr 0 list-get dup "
        "\"op\" map-get drop puts cr \"data\" map-get drop puti cr" str_cat snip
    "ct-definition-body" "word db2 7 end" "\"db2\" ct-definition-get-by-name drop \"handle\" map-get drop ct-definition-body "
        "puti cr 0 list-get \"data\" map-get drop puti cr" str_cat snip
    "ct-definition-asm-by-name" ":asm da { nop } ;" "\"da\" ct-definition-asm-by-name puti cr string-strip puts cr \"dup\" "
        "ct-definition-asm-by-name puti cr drop" str_cat snip
    "ct-definition-asm" ":asm da2 { nop } ;" "\"da2\" ct-definition-get-by-name drop \"handle\" map-get drop ct-definition-asm "
        "puti cr string-strip puts cr" str_cat snip
    "ct-definition-source-by-name" "word ds 1 2 + end" "\"ds\" ct-definition-source-by-name puti cr puts cr" snip
    "ct-definition-source" "word ds2 3 end" "\"ds2\" ct-definition-get-by-name drop \"handle\" map-get drop ct-definition-source "
        "puti cr puts cr" str_cat snip
    "ct-definition-set-priority-by-name" "word dp 1 end" "\"dp\" 9 ct-definition-set-priority-by-name puti cr \"dp\" ct-definition-get-by-name "
        "drop \"priority\" map-get drop puti cr" str_cat snip
    "ct-definition-set-priority" "word dp2 1 end" "\"dp2\" ct-definition-get-by-name drop \"handle\" map-get drop 4 "
        "ct-definition-set-priority puti cr \"nope\" 1 ct-definition-set-priority-by-name " str_cat
        "puti cr" str_cat snip
    "ct-definition-set-flags-by-name" "word df 1 end" "\"df\" map-new \"inline\" 1 map-set ct-definition-set-flags-by-name puti cr \"df\" "
        "ct-definition-get-by-name drop \"inline?\" map-get drop puti cr" str_cat snip
    "ct-definition-set-flags" "word df2 1 end" "\"df2\" ct-definition-get-by-name drop \"handle\" map-get drop map-new \"bogus\" 1 "
        "map-set ct-definition-set-flags" str_cat snip
    "ct-definition-set-asm-by-name" ":asm sa { nop } ;" "\"sa\" \"mov rax, rax\" ct-definition-set-asm-by-name puti cr \"sa\" "
        "ct-definition-asm-by-name drop puts cr" str_cat snip
    "ct-definition-set-asm" "word notasm 1 end" "\"notasm\" ct-definition-get-by-name drop \"handle\" map-get drop \"nop\" "
        "ct-definition-set-asm" str_cat snip
    "ct-definition-set-body-by-name" "
word target 1 end
word fix \"target\" `40 2 +` ct-definition-set-body-by-name drop end
immediate compile-only
" "fix target puti cr" snip
    "ct-definition-set-body" "
word target2 1 end
word fix2 \"target2\" ct-definition-get-by-name drop \"handle\" map-get drop `3 4 *` ct-definition-set-body puti cr end
immediate compile-only
" "fix2 target2 puti cr" snip
    "ct-definition-rename-by-name" "
word old-name 5 end
word ren \"old-name\" \"new-name\" ct-definition-rename-by-name drop end
immediate compile-only
" "\"old-name\" ct-definition-exists? puti cr ren new-name puti cr" snip
    "ct-definition-rename" "word r1 1 end" "\"r1\" ct-definition-get-by-name drop \"handle\" map-get drop \"r2\" "
        "ct-definition-rename puti cr \"r2\" ct-definition-exists? puti cr" str_cat snip
    "ct-definition-clone-by-name" "
word orig 6 end
word cl \"orig\" \"copy\" ct-definition-clone-by-name puti cr drop end
immediate compile-only
" "cl copy orig + puti cr" snip
    "ct-definition-clone" "word c1 1 end" "\"c1\" ct-definition-get-by-name drop \"handle\" map-get drop \"c2\" "
        "ct-definition-clone puti cr drop \"c2\" ct-definition-exists? puti cr" str_cat snip
    "ct-definition-unregister-by-name" "word u1 1 end" "\"u1\" ct-definition-unregister-by-name puti cr \"u1\" ct-definition-exists? puti cr "
        "\"u1\" ct-definition-unregister-by-name puti cr" str_cat snip
    "ct-definition-unregister" "word u2 1 end" "\"u2\" ct-definition-get-by-name drop \"handle\" map-get drop "
        "ct-definition-unregister puti cr \"u2\" ct-definition-exists? puti cr" str_cat snip
    "ct-definition-prefer-l2" "word pl 1 end" "\"pl\" ct-definition-get-by-name drop \"handle\" map-get drop "
        "ct-definition-prefer-l2 puti cr \"pl\" ct-definition-get-by-name drop \"prefer-l2?\" " str_cat
        "map-get drop puti cr" str_cat snip
    "ct-definition-register-source" "
word reg \"word made 77 end\" ct-definition-register-source list-length puti cr end
immediate compile-only
" "reg made puti cr" snip
    "ct-definition-predeclare-all" "" "ct-definition-predeclare-all 1 puti cr" snip
    "i" "
word loop-i 3 for i puti cr end end
compile-only
" "loop-i" snip
    "ct-expansion-set-depth-limit" "" "40 ct-expansion-set-depth-limit ct-expansion-get-depth-limit puti cr" snip
    "ct-expansion-get-depth-limit" "" "0 ct-expansion-set-depth-limit" snip
    "ct-parser-unregister-block-opener" "" "\"blk\" ct-parser-register-block-opener \"blk\" ct-parser-unregister-block-opener 1 "
        "puti cr" str_cat snip
    "ct-macro-get" "macro mg (a) `$a` emit ;" "\"mg\" ct-definition-get-by-name drop \"handle\" map-get drop ct-macro-get puti cr "
        "\"parameters\" map-get drop repr puts cr" str_cat snip
    "ct-macro-set" "macro ms (a) `$a` emit ;" "\"ms\" ct-definition-get-by-name drop \"handle\" map-get drop map-new \"metadata\" "
        "map-new \"k\" 1 map-set map-set ct-macro-set puti cr \"ms\" ct-macro-get-by-name " str_cat
        "drop \"metadata\" map-get drop repr puts cr" str_cat snip
    "gensym" "" "\"my-x\" gensym dup \"my_x_\" string-starts-with? puti cr \"my-x\" gensym "
        "string-equal? puti cr" str_cat snip
    "ct-label-new" "" "\"L\" ct-label-new \"L\" ct-label-new string-equal? puti cr" snip
    "syntax-concat" "" "`a b` `c` syntax-concat syntax-length puti cr" snip
end

#snippets-29 [*] -> [*]
# Adds the snippets of: control frames and the control stack.
word snippets-29
    "ct-control-frame-new" "" "\"if\" ct-control-frame-new \"type\" ct-control-get? puts cr" snip
    "ct-control-set" "" "\"if\" ct-control-frame-new \"k\" 5 ct-control-set \"k\" ct-control-get? puti cr" snip
    "ct-control-get" "" "\"if\" ct-control-frame-new \"k\" 5 ct-control-set dup \"k\" ct-control-get puti cr "
        "puti cr \"z\" ct-control-get puti cr nil? puti cr" str_cat snip
    "ct-control-get?" "" "\"if\" ct-control-frame-new \"z\" ct-control-get? nil? puti cr" snip
    "ct-control-add-close-op" "" "\"x\" ct-control-frame-new \"literal\" 5 ct-control-add-close-op \"close_ops\" "
        "ct-control-get? list-length puti cr" str_cat snip
    "ct-control-push" "" "ct-control-depth \"x\" ct-control-frame-new ct-control-push ct-control-depth swap "
        "- puti cr ct-control-pop drop" str_cat snip
    "ct-control-pop" "" "\"x\" ct-control-frame-new ct-control-push ct-control-pop \"type\" ct-control-get? "
        "puts cr" str_cat snip
    "ct-control-peek" "" "\"x\" ct-control-frame-new ct-control-push ct-control-peek \"type\" ct-control-get? "
        "puts cr ct-control-pop drop" str_cat snip
    "ct-control-depth" "" "ct-control-depth \"x\" ct-control-frame-new ct-control-push ct-control-pop drop "
        "ct-control-depth - puti cr" str_cat snip
    "ct-control-register-override" "" "\"for\" ct-control-register-override \"for\" ct-control-unregister-override 1 puti "
        "cr" str_cat snip
    "ct-control-unregister-override" "" "\"for\" ct-control-unregister-override 2 puti cr" snip
end

#snippets-30 [*] -> [*]
# Adds the snippets of: emitting ops and moving through the token stream.
word snippets-30
    "ct-op-emit" "
word put-9 \"literal\" 9 ct-op-emit end
immediate compile-only
" "put-9 puti cr" snip
    "ct-parser-last-line" "
word last-line ct-parser-last-line 0 > puti cr end
immediate compile-only
" "last-line" snip
    "ct-parser-register-block-opener" "" "\"myblock\" ct-parser-register-block-opener 1 puti cr" snip
    "ct-parser-get-pos" "
word step ct-parser-get-pos ct-parser-consume drop ct-parser-get-pos swap - puti cr end
immediate compile-only
" "step x" snip
    "ct-parser-set-pos" "
word rewind ct-parser-get-pos ct-parser-consume drop ct-parser-set-pos ct-parser-get-pos - puti cr end
immediate compile-only
" "rewind 7 puti cr" snip
    "ct-parser-remaining" "
word rem ct-parser-remaining 0 > puti cr end
immediate compile-only
" "rem" snip
    "ct-parser-collect-balanced" "
word coll \"(\" \")\" ct-parser-collect-balanced puti cr list-length puti cr end
immediate compile-only
" "coll a ( b ) c )" snip
end

#snippets [*] -> [*]
# Fills the table: every snippet, in order.
word snippets
    snippets-1 snippets-2 snippets-3 snippets-4 snippets-5 snippets-6 snippets-7 snippets-8 snippets-9 snippets-10 snippets-11 snippets-12 snippets-13 snippets-14 snippets-15 snippets-16 snippets-17 snippets-18 snippets-19 snippets-20 snippets-21 snippets-22 snippets-23 snippets-24 snippets-25 snippets-26 snippets-27 snippets-28 snippets-29 snippets-30
end

#table [*] -> [*, names, preludes | bodies]
# The snippets as three lists of the same length (filled once).
word table
    __vm_names @ 0 == if
        strlist_new __vm_names swap !
        strlist_new __vm_pres swap !
        strlist_new __vm_bodies swap !
        snippets
    end
    __vm_names @ __vm_pres @ __vm_bodies @
end

#not-compared [*] -> [* | sl]
# Words main.c implements that are not CT API words of their own here.
# __meta-runtime-source is internal (behind stdlib meta-runtime-get-source;
# test_c_ct_scenarios covers it).
word not-compared
    strlist_new "eval_program" strlist_push "__meta-runtime-source" strlist_push
end

# ---------------------------------------------------------------------------
#  main.c's built-ins
# ---------------------------------------------------------------------------

#main-c [*] -> [*, addr | len]
# main.c's text.
word main-c "main.c" root-path file_read drop end

#c-words [*] -> [* | sl]
# The words main.c registers as compile-time intrinsics
# (register_ct_intrinsic(dict, "NAME", ...)), in its order.
word c-words
    main-c strlist_new 0
    with t tn sl at in
        begin
            t @ tn @ "register_ct_intrinsic(dict, \"" at @ index_of_from
            dup 0 < if drop break end
            29 + at swap !
            t @ tn @ "\"" at @ index_of_from
            dup 0 < if drop break end
            dup at @ > if
                sl @ t @ at @ + 2 pick at @ - strlist_push sl swap !
            end
            1 + at swap !
        again
        sl @
    end
end

#ct-only-listed [*] -> [* | sl]
# The string literals of main.c's l2_ct_only_words (up to its NULL): its
# built-ins a running program cannot call (the ones the Python compiler
# marked compile-only), escapes as they are written.
word ct-only-listed
    main-c strlist_new
    with t tn sl in
        t @ tn @ "l2_ct_only_words[] = {" index_of
        dup 0 < if drop "no l2_ct_only_words in main.c" fail-test 0 end
        t @ tn @ "NULL" 4 pick index_of_from
        dup 0 < if drop "no NULL after l2_ct_only_words" fail-test 0 end
        with from to in
            from @
            while dup to @ < do
                dup t @ + c@ 34 == if
                    # [start j]: the string from start up to its closing quote
                    1 + dup
                    while dup to @ < if dup t @ + c@ 34 != else 0 end do
                        dup t @ + c@ 92 == if 2 + else 1 + end
                    end
                    # (an unterminated string at the table's end is no item)
                    dup to @ < if
                        sl @ t @ 3 pick + 2 pick 4 pick - strlist_push sl swap !
                    end
                    nip 1 +
                else 1 + end
            end
            drop
        end
        sl @
    end
end

#uniq [* | sl] -> [* | sl]
# A new list of the list's strings, sorted, each once.
word uniq
    strlist_sort strlist_new
    with sl out in
        sl @ strlist_len upto
            with i in
                sl @ i @ strlist_get
                i @ 0 > if
                    2dup sl @ i @ 1 - strlist_get streq if 2drop else out @ -rot strlist_push out swap ! end
                else out @ -rot strlist_push out swap ! end
            end
        end
        out @
    end
end

#minus [*, a | b] -> [* | sl]
# The strings of list A that list B does not hold, sorted, each once.
word minus
    with a b in
        strlist_new
        a @ strlist_len upto
            a @ swap strlist_get
            2dup b @ -rot strlist_has? if 2drop else strlist_push end
        end
        uniq
    end
end

#show [* | sl] -> [*, addr | len]
# The list's strings, a line each (a new string).
word show
    with sl in
        "" sl @ strlist_len upto sl @ swap strlist_get str_cat "\n" str_cat end
    end
end

test "the compile-time-only built-ins"
    ct-only-listed
    with listed in
        # (listed but not a built-in)
        listed @ c-words minus show "" assert-str=
        "test_c_vm_parity" "compile-only built-ins" listed @ uniq show golden
    end
end

test "every built-in has a snippet"
    c-words table 2drop minus not-compared minus show "" assert-str=
end

# ---------------------------------------------------------------------------
#  Host programs
# ---------------------------------------------------------------------------

#host-program [*, source, source_len, exe, exe_len, lib | lib_len] -> [*]
# Builds a program calling the eval library (host.sl in the scratch
# directory) with the compiler under test, linked with LIB (and libc when
# it is static).
word host-program
    with s sn e en lib libn in
        "host.sl" s @ sn @ write-scratch
        with h hn in
            l2c h @ hn @ cmd_arg "-o" cmd_arg e @ en @ cmd_arg
            "--temp-dir" cmd_arg scratch cmd_arg "-l" cmd_arg lib @ libn @ cmd_arg
            lib @ libn @ ".a" ends_with? if "-l" cmd_arg "c" cmd_arg end
            run
            code 0 != if "the host program did not build:\n" out+err str_cat fail-test end
        end
    end
end

#l2-string [*, text | text_len] -> [*, addr | len]
# The text as an L2 string literal (\ " and newlines escaped).
word l2-string
    "\\" "\\\\" replace "\"" "\\\"" replace "\n" "\\n" replace
    "\"" 2swap str_cat "\"" str_cat
end

global __vm_keys
global __vm_texts

#keep-text [* | sb] -> [*]
# Adds the buffer's text to the outputs (the buffer is freed).
word keep-text
    strbuf_detach __vm_texts @ -rot strlist_push __vm_texts swap !
end

#c-outputs [*, names, preludes | bodies] -> [*]
# Runs each snippet through eval_program, in one host program built in the
# scratch directory (linked with the target's shared library): what each
# printed is kept for output-of ("@@NAME" lines separate them; "<error>"
# when eval_program failed).
word c-outputs
    with names pres bodies in
        lib-so 2dup "the target's eval library (tools/build_l2_lib.sh)" require
        with lib libn in
            1024 strbuf_new "extern eval_program 2 1\nimport stdlib.sl\nword main\n" strbuf_append
            names @ strlist_len upto
                with sb i in
                    "import stdlib.sl\n" pres @ i @ strlist_get str_cat "\nword main " str_cat
                    bodies @ i @ strlist_get str_cat " end\n" str_cat
                    with src srcn in
                        sb @ "  \"@@" strbuf_append names @ i @ strlist_get strbuf_append
                        "\" puts\n  " strbuf_append src @ srcn @ l2-string strbuf_append
                        " eval_program 0 != if \"<error>\" puts end\n" strbuf_append
                    end
                end
            end
            "  \"@@end\" puts\n  0\nend\n" strbuf_append strbuf_str
            "host" scratch-path lib @ libn @ host-program
            "host" scratch-path cmd_new root cmd_cwd "LD_LIBRARY_PATH" lib @ libn @ path_dir cmd_env
            600000 cmd_timeout run
        end
    end
    # (the lines after an "@@NAME" line, each with its newline, are NAME's)
    strlist_new __vm_keys swap ! strlist_new __vm_texts swap !
    out lines 0
    with sl cur in
        sl @ strlist_len upto
            sl @ swap strlist_get
            2dup "@@" starts_with? if
                cur @ if cur @ keep-text end
                2 - swap 2 + swap __vm_keys @ -rot strlist_push __vm_keys swap !
                64 strbuf_new cur swap !
            else
                cur @ if
                    cur @ -rot strbuf_append 10 strbuf_append_char drop
                else 2drop end
            end
        end
        cur @ if cur @ keep-text end
    end
end

#output-of [*, name | name_len] -> [*, addr, len | found]
# What the snippet printed (the last part under its name).
word output-of
    with n nn in
        __vm_keys @ strlist_len
        while dup 0 > do
            1 -
            __vm_keys @ over strlist_get n @ nn @ streq if
                __vm_texts @ swap strlist_get 1 ret
            end
        end
        drop "" 0
    end
end

#prune-goldens [*] -> [*]
# Under L2_UPDATE_GOLDENS=1: drops the keys of tools/goldens/
# test_c_vm_parity.json no test of this suite asks for (snippets gone
# since), under golden-record's lock, written as golden-record writes it.
word prune-goldens
    "L2_UPDATE_GOLDENS" env-set? not if ret end
    strlist_new "compile-only built-ins" strlist_push
    "cimport tests/general/cimport_structs.h" strlist_push table 2drop strlist_extend
    with keep in
        "build/l2tests/goldens-test_c_vm_parity.lock" root-path drop 0x80241 420 syscall.open
        with fd in
            fd @ 0 >= if fd @ 2 syscall.flock drop end
            "test_c_vm_parity" golden-path file_read if json_parse else 2drop 0 end
            dup 0 != if
                0 0
                with doc i gone in
                    while i @ doc @ json_len < do
                        doc @ i @ json_key_at keep @ -rot strlist_has? if
                            i @ 1 + i swap !
                        else
                            doc @ doc @ i @ json_key_at json_remove 2drop 1 gone swap !
                        end
                    end
                    gone @ if
                        doc @ json-sort drop
                        4096 strbuf_new doc @ 1 json_emit_pretty 10 strbuf_append_char strbuf_str
                        "test_c_vm_parity" golden-path 2swap file_write drop
                    end
                end
            else drop end
            fd @ 0 >= if fd @ syscall.close drop end
        end
    end
end

@timeout 900000
test "every snippet prints what is recorded"
    table c-outputs
    "end" output-of nip nip assert-true
    table drop drop
    with names in
        strlist_new
        names @ strlist_len upto
            names @ swap strlist_get
            with n nn in
                n @ nn @ output-of if
                    "test_c_vm_parity" 2swap n @ nn @ 2swap golden
                else 2drop n @ nn @ strlist_push end
            end
        end
        # (the snippets that printed nothing)
        show "" assert-str=
    end
    prune-goldens
end

@timeout 300000
test "an empty stack is an error"
    # An empty-stack pop fails before anything is printed (the C VM used
    # to pop nil, so `drop` passed).
    strlist_new "puti on empty" strlist_push "+ on empty" strlist_push "+ on one" strlist_push
    "drop on empty" strlist_push "dup on empty" strlist_push "valid" strlist_push
    strlist_new "" strlist_push "" strlist_push "" strlist_push "" strlist_push "" strlist_push "" strlist_push
    strlist_new "puti cr" strlist_push "+ puti cr" strlist_push "5 + puti cr" strlist_push
    "drop 1 puti cr" strlist_push "dup puti cr" strlist_push "2 3 + puti cr" strlist_push
    c-outputs
    "puti on empty" output-of drop "<error>\n" assert-str=
    "+ on empty" output-of drop "<error>\n" assert-str=
    "+ on one" output-of drop "<error>\n" assert-str=
    "drop on empty" output-of drop "<error>\n" assert-str=
    "dup on empty" output-of drop "<error>\n" assert-str=
    "valid" output-of drop "5\n" assert-str=
end

@timeout 300000
test "a running program cannot call compile-time words"
    lib-a 2dup "the target's static eval library (tools/build_l2_lib.sh)" require
    with lib libn in
        "extern eval 2 0
extern l2_eval_last_failed 0 1
import stdlib.sl
word main
  \"word f 3 for i drop end end f\" eval l2_eval_last_failed puti cr
  \"list-new drop\" eval l2_eval_last_failed puti cr
  \"1 2 + drop\" eval l2_eval_last_failed puti cr
  0
end
" "host" scratch-path lib @ libn @ host-program
    end
    "host" scratch-path cmd_new root cmd_cwd 300000 cmd_timeout run
    out "1\n1\n0\n" assert-str=
    err "word 'i' is compile-time only and cannot be used at runtime" assert-contains
    err "word 'list-new' is compile-time only and cannot be used at runtime" assert-contains
end

#declarations [*, harness, harness_len, header | header_len] -> [*, addr | len]
# The harness's declarations for the header: its nonempty output lines,
# each with its newline.
word declarations
    2swap cmd_new -rot cmd_arg 300000 cmd_timeout run
    code 0 assert=
    out lines
    with sl in
        "" sl @ strlist_len upto
            sl @ swap strlist_get dup if str_cat "\n" str_cat else 2drop end
        end
    end
end

@timeout 900000
test "cimport's declarations"
    # cimport turns a header into extern, cstruct, cunion and const lines
    # (main.c's parser built into a small harness with cc): the checkout's
    # header as recorded, the system's (which vary between machines) read
    # without failing.
    "cc" have? not if "needs cc" skip-test end
    "harness.c" "#include \"" "main.c" root-path str_cat "\"
int main(int argc, char **argv) {
    char *d = c_header_declarations(argv[1]);
    fputs(d ? d : \"\", stdout);
    return d ? 0 : 1;
}
" str_cat write-scratch
    with h hn in
        "cc" cmd_new "-w" cmd_arg "-DL2_AS_LIBRARY" cmd_arg h @ hn @ cmd_arg
        "-o" cmd_arg "harness" scratch-path cmd_arg "-ldl" cmd_arg "-lm" cmd_arg 900000 cmd_timeout run
        code 0 != if "the harness did not build:\n" err str_cat fail-test end
    end
    "harness" scratch-path "tests/general/cimport_structs.h" root-path declarations
    with d dn in
        "test_c_vm_parity" "cimport tests/general/cimport_structs.h" d @ dn @ golden
    end
    "math.h string.h stdio.h stdlib.h pthread.h" 32 split_char
    with headers in
        headers @ strlist_len upto
            headers @ swap strlist_get "/usr/include/" 2swap str_cat
            2dup exists? if
                "harness" scratch-path 2swap declarations
                with d dn in
                    d @ dn @ "extern " starts_with? d @ dn @ "cstruct " starts_with? or
                    d @ dn @ "cunion " starts_with? or d @ dn @ "const " starts_with? or
                    assert-true
                end
            else 2drop end
        end
    end
end
