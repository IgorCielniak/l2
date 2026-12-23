# Each construct l2s takes, its output compared with the program l2c builds
# (tools/l2tests/test_selfhost.sl).
import ../../stdlib/stdlib.sl
import out.sl
import ../tests/out.sl
import out.sl as o

# forward reference and recursion
word fact
    dup 2 < if
        drop 1
    else
        dup 1 - fact *
    end
end

word sq dup * end

word hyp2
    with a b in
        a @ a @ * b @ b @ * +
    end
end

word shadow
    1 2
    with x y in
        x @ putn sp
        10
        with x in
            x @ putn sp y @ putn sp
            x 11 !
            x @ putn sp
        end
        x @ putn cr
    end
end

word early
    with n in
        10 for
            n @ r@ == if
                r@ ret
            end
        end
        -1
    end
end

word loops
    5 for r@ putn end cr
    3 for 2 for r@ putn end sp end cr
    0 begin 1 + dup 5 == if break end again putn cr
    5 for r@ 2 % 0 == if continue end r@ putn end cr
    3 while dup 0 > do dup putn 1 - end drop cr
    10 while dup 0 > do
        1 -
        dup 7 == if continue end
        dup 3 == if break end
        dup putn
    end drop cr
    0 for 99 putn end
    -3 for 99 putn end
    4 for
        r@
        with k in
            k @ 2 == if continue end
            k @ 1 == if break end
            k @ putn
        end
    end cr
end

word lits
    0xff putn sp 0b101 putn sp 0o17 putn sp 1_000_000 putn sp -7 putn sp +7 putn sp
    0xffffffffffffffff putn sp -0x10 putn cr
    'A' putn sp '\n' putn sp '\x41' putn sp '\'' putn sp '\\' putn sp 'é' putn sp '\0' putn sp '"' putn cr
    "tab\there \"q\" back\\slash\n" write_buf
    "multi
line" write_buf cr
    "abc" drop "abc" drop == putn sp "abc" nip putn sp "" nip putn cr
end

const ten 10
const greeting "hi\n"
const plus +

inline word twice 2 * end

inline word clamp0
    with v in
        v @ 0 < if 0 else v @ end
    end
end

# a name the caller binds too: the caller's is hidden here
inline word tally
    with n in
        n @ 1 +
    end
end

preserve word kept 1 end

word plain 2 end noinline

word goto-loop
    0
    label again
    1 +
    dup 3 < if goto again end
    putn cr
end

word consts-and-inline
    ten putn sp greeting write_buf
    3 4 plus putn sp
    21 twice putn sp
    -5 clamp0 putn sp 7 clamp0 putn sp
    100 with n in 5 tally putn sp n @ putn end cr
    4 for r@ twice putn end sp kept plain + putn cr
end

# a redefinition: used everywhere, also by the calls before it; one of a
# lower priority is not
word which 1 end
word use-which which end
word which 2 end
priority -1 word which 3 end

struct Pt
    field x 8
    field y 8
end

cstruct Pair
    cfield a char
    cfield b long
end

word classify
    match
        [0] => 0
        [1 | 2] => 12
        [10..20] => 1020
        ['a'] => 97
        [ten] => 10
        [*] when 100 > => 100
        [_] => -1
    end
end

word greet
    match
        ["hi"] => 1
        ["bye" | "ciao"] => 2
        [_] => 0
    end
end

define FEATURE
ifdef FEATURE
word feature 1 end
elsedef
word feature 0 end
endif
ifndef FEATURE
word feature 9 end
endif

# an else-chain on one line, closed by one end; and with an end each
word chain-one
    dup 0 < if drop 1 else dup 0 == if drop 2 else drop 3 end
end

word chain-split
    dup 0 > if drop 1 else dup 0 == if drop 2 else drop 3 end 10 + end
end

# C functions: a struct returned by value, a callback
cstruct Div cfield quot int cfield rem int end
extern struct Div div(int num, int den)
extern void qsort(void* base, long n, long size, void* cmp)
word by-value @ swap @ swap - end
callback int by-value(const void* a, const void* b)

word c-calls
    17 5 div dup Div.quot.offset + @ 0xffffffff band putn sp
    Div.rem.offset + @ 0xffffffff band putn sp
    { 5 3 9 1 }:4 dup 8 + 4 8 by-value.cb qsort
    8 + 4 for dup @ putn 8 + end drop
    sp 1.5 putn sp -0.1 putn sp 2.5e-3 putn sp 1_0.0e1_0 putn
    o.nl
end

word newer
    c-calls
    use-which putn sp which putn sp
    Pt.size putn sp Pair.size putn sp Pair.b.offset putn sp
    [ 1 2 3 + ] dup @ putn sp dup 8 + @ putn sp 16 + @ putn sp
    { 7 8 }:3 dup @ putn sp dup 16 + @ putn sp 24 + @ putn cr
    0 classify putn sp 2 classify putn sp 15 classify putn sp 'a' classify putn sp
    10 classify putn sp 500 classify putn sp 50 classify putn cr
    "hi" greet putn sp "ciao" greet putn sp "x" greet putn sp feature putn cr
    -4 chain-one putn sp 0 chain-one putn sp 4 chain-one putn sp
    5 chain-split putn sp 0 chain-split putn sp -5 chain-split putn cr
end

# compile-time code: a word the parser runs (data it reserves, a word it
# defines, a value it emits), a macro of code with $( ), compile-time
word reserve-cell
    "ct_cell: dq 41" ct-output-append-data
end
immediate compile-only
reserve-cell
:asm ct-cell {
    lea rax, [rel ct_cell]
    sub r12, 8
    mov [r12], rax
} ;

word mk-getter
    ct-parser-consume ct-parser-consume token-lexeme try-string>int drop
    `word get-$( over token-lexeme ) $( dup 2 * ) end` emit
    drop drop
end
immediate compile-only
mk-getter answer 21

macro times (n)
    $n token-lexeme "0" string-equal? if
        `drop 0` emit
    else
        `$n *` emit
    end
;
macro square-of (n) `$( $n token-lexeme try-string>int drop dup * )` emit ;

word ct-sum
    "3 4 5" " " string-split 0
    with parts total in
        parts @ list-length for
            total parts @ r@ 1 - list-get try-string>int drop total @ + !
        end
        `$( total @ )` emit
    end
end
immediate compile-only

word count-cps
    "héllo" "" source-cursor-new 0
    with c n in
        begin
            c @ source-cursor-eof? if
                break
            end
            c @ source-cursor-read drop drop
            n n @ 1 + !
        again
        `$( n @ )` emit
    end
end
immediate compile-only

word check-ct
    2 3 < static-assert
    "a,b" "," string-split list-length 2 == static-assert
end compile-only
compile-time check-ct

macro sum-of
    match
        [ $( $x:int ),+, \; ] => `0 $( $x + )*` emit
        [ $x:string ] => `$x swap drop` emit
        [ $a, $a ] => `-1` emit
        [ $x ] when $x token-lexeme "big" string-equal? => `1000` emit
        [ * ] => `-2` emit
    end
;

word ct-maps
    map-new "a" 1 map-set 2 "b" map-set "a" 5 map-set
    dup map-length swap "a" map-get drop +
    list-new 3 list-append 1 0 list-insert 1 list-find drop +
    `$( )` emit
end
immediate compile-only

macro twice-m (x) `$x $x +` emit ;
word set-me 1 end
:asm asm-two {
    mov qword [r12 - 8], 2
    sub r12, 8
} ;

word ct-defs
    "twice-m" ct-definition-exists? "no-such-word" ct-definition-exists? 2 * +
    "twice-m" ct-macro-get-by-name drop
    with acc m in
        acc acc @ m @ "parameters" map-get drop list-length + !
        acc acc @ m @ "body" map-get drop syntax-length 10 * + !
        acc acc @ m @ "metadata" map-get drop map-length + !
        "twice-m" map-new "metadata" map-new "k" 700 map-set map-set ct-macro-set-by-name drop
        "twice-m" ct-macro-get-by-name drop "metadata" map-get drop "k" map-get drop
        acc swap acc @ + !
        "twice-m" map-new "body" `\`\$x 3 *\` emit` map-set ct-macro-set-by-name drop
        "asm-two" ct-definition-asm-by-name drop string-length 0 >
        acc swap 1000 * acc @ + !
        "set-me" `40` ct-definition-set-body-by-name drop
        "set-m" ct-definition-list-names-prefix list-length
        acc swap 10000 * acc @ + !
        `$( acc @ )` emit
    end
end
immediate compile-only

# blocks of compile-time code's own: unless (closed by end) and a counted
# loop whose break and continue are its own
word unless
    "unless_end" ct-label-new
    "literal" 0 ct-op-emit "word" "==" ct-op-emit
    dup "branch_zero" swap ct-op-emit
    "unless" ct-control-frame-new
    swap "label" swap ct-control-add-close-op
    ct-control-push
end
immediate compile-only

word ntimes
    "times_loop" ct-label-new "times_end" ct-label-new
    map-new "loop" 3 pick map-set "end" 2 pick map-set
    "for_begin" over ct-op-emit
    "for" ct-control-frame-new
    "end" 3 pick ct-control-set "loop" 4 pick ct-control-set
    "for_end" rot ct-control-add-close-op
    ct-control-push
    drop drop
end
immediate compile-only

word ct-depth ct-control-depth `$( )` emit end
immediate compile-only

word ct-frames
    0 unless 1 putn sp end
    5 unless 2 putn sp end
    0 6 ntimes 1 + dup 4 == unless continue end 10 + dup 40 > unless break end end putn sp
    3 ntimes ct-depth putn end cr
end

# Language packs: a pack's token hook, word and rewrite work only while it
# is active; hooks by priority; metadata; a global token hook
word pk-hook
    dup token-lexeme "pk-ten" string-equal? if
        drop "literal" 10 ct-op-emit 1
    else
        drop 0
    end
end
compile-only

word pk-hook2
    dup token-lexeme "pk-ten" string-equal? if
        drop "literal" 20 ct-op-emit 1
    else
        drop 0
    end
end
compile-only

word pk-word 300 end

word pk-setup
    "pk" ct-lang-create drop
    "pk" "pk-hook" ct-lang-add-token-hook drop
    "pk" "pk-hook2" ct-lang-add-token-hook -5 ct-lang-set-token-hook-priority drop
    "pk" "pk-word" ct-lang-register-word drop
    "pk" "pk-five" list-new "pk-five" list-append list-new "5" list-append
    ct-lang-add-grammar-rewrite-named drop
    "pk" map-new "v" 7 map-set ct-lang-set-meta drop
    "pk" ct-lang-activate drop
end compile-only
compile-time pk-setup

word pk-info
    "pk" ct-lang-status drop
    with st in
        st @ "token_hooks" map-get drop list-length 1000 *
        st @ "words" map-get drop list-length 100 * +
        st @ "grammar_rewrites" map-get drop list-length 10 * +
        st @ "active" map-get drop +
    end
    "pk" ct-lang-get-meta drop "v" map-get drop 10000 * +
    ct-lang-list-active list-length 100000 * +
    "pk" ct-lang-deactivate drop "pk-word" ct-definition-exists? 10000000 * +
    "pk" ct-lang-activate drop "pk-word" ct-definition-exists? 100000000 * +
    "pk" "pk-word" ct-lang-get-resource-priority drop 1000000 * +
    int>string `$( )` emit
end
immediate compile-only

word pk-features
    pk-ten putn sp pk-five putn sp pk-word putn sp pk-info putn cr
end

# (the hooks disabled: the pack stays active)
word pk-quiet
    "pk" ct-lang-status drop "token_hooks" map-get drop
    begin
        dup list-length 0 == if
            drop exit
        end
        list-pop-front drop "handle" map-get drop 0 ct-lang-set-token-hook-enabled drop
    again
end compile-only
compile-time pk-quiet

# Rewrites: a grammar rule with captures and a guard, a reader rule, and
# the rules run on a list of lexemes
word swap-args
    list-new "swapped" list-append "$a:int" list-append "$*rest" list-append "done" list-append
    list-new "$*rest" list-append "$a" list-append
    ct-rewrite-add-grammar drop
    "triple" list-new "thrice" list-append "$x" list-append
    list-new "$x" list-append "3" list-append "*" list-append
    ct-rewrite-add-reader-named
    dup 5 ct-rewrite-rule-set-priority drop
    "small?" ct-rewrite-rule-set-guard drop
end compile-only

word small?
    "captures" map-get drop "x" map-get drop try-string>int drop 100 <
end compile-only

compile-time swap-args

word rw-count
    "grammar" list-new "swapped" list-append "1" list-append "2" list-append "done" list-append
    ct-rewrite-run-on-list list-length swap list-length 10 * +
    "reader" "triple" ct-rewrite-rule-get-priority drop 100 * +
    `$( )` emit
end
immediate compile-only

word ct-parser-remaining-test
    ct-parser-remaining int>string `$( )` emit
end
immediate compile-only

word rw-features
    swapped 1 2 3 done - - putn sp thrice 14 putn sp ct-parser-remaining-test putn sp rw-count putn cr
end


word ct-features2
    ct-defs putn sp twice-m 5 putn sp set-me putn sp asm-two putn cr
end

word ct-features
    sum-of 1 , 2 , 39 ; putn sp sum-of "abc" putn sp sum-of k k putn sp
    sum-of big putn sp sum-of small putn sp ct-maps putn cr
    ct-cell @ putn sp get-answer putn sp 7 times 0 putn sp 7 times 6 putn sp
    square-of 12 putn sp ct-sum putn sp count-cps putn cr
end

word main
    pk-features
    rw-features
    ct-frames
    ct-features2
    ct-features
    newer
    5 fact putn sp 3 4 hyp2 putn sp 9 &sq call putn cr
    shadow
    3 early putn sp 20 early putn cr
    loops
    lits
    argc putn cr
    goto-loop
    consts-and-inline
    1 2 3 drop drop
end
