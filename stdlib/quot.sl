# quot - quotations: code with the values it captured, called later
#
#   import quot.sl
#
#   q( 1 + )                        # [* | q]: a quotation of no cells
#   5 over qcall                    # 6
#   10 swap curry                   # [* | q']: pushes 10, then runs q
#   qcall                           # 11
#
#   word adder                      # [* | n] -> [* | q]
#       with n in q( n | n @ + ) end
#   end
#   3 adder 4 over qcall puti cr qfree    # 7
#
# A quotation is a pointer to a block: the code's address, how many
# cells it holds, its kind (0 static, 1 on the heap), then the cells.
# qcall pushes the cells (the first deepest) and runs the code, so a
# quotation of cells c1 ... cn runs as `c1 ... cn CODE`.
#
#   q( BODY )          a quotation of BODY (a word made of the tokens, as
#                      lambda.sl's lambda), no cells; its block is static:
#                      nothing to free, the same block every time
#   q( a b | BODY )    BODY run with copies of the with locals a and b as
#                      they are now (sugar for `a @ b @ q( with a b in BODY
#                      end ) curry curry`): changing a later does not change
#                      the quotation.  A box (box_new) is shared instead.
#   curry   [*, x | q] -> [* | q']    q' pushes x, then runs q
#   compose [*, q1 | q2] -> [* | q']  q' runs q1, then q2
#   quot    [* | word_ptr] -> [* | q] a quotation of a word (&name)
#   qcall   [*, ... | q] -> [*, ...]  runs q; its effect is q's
#   qfree   [* | q] -> [*]            frees a quotation curry, compose or
#                                     quot made (a static one: nothing);
#                                     not the quotations inside it
#
# curry, compose and quot allocate with hma.sl's halloc (which locks once
# threads run): free what is made for a while with qfree, keep what lives
# as long as the program.

import stdlib.sl
import hma.sl
import gvars.sl
import lambda.sl

#qcall [*, ... | q] -> [*, ...]
# Pushes q's cells, the first deepest, and runs its code (the code's ret
# returns to qcall's caller).
:asm qcall {
    mov rax, [r12]
    add r12, 8
    mov rcx, [rax + 8]
    lea rsi, [rax + 24]
.push:
    test rcx, rcx
    jz .run
    mov rdx, [rsi]
    sub r12, 8
    mov [r12], rdx
    add rsi, 8
    dec rcx
    jmp .push
.run:
    jmp [rax]
}
;

#_quot_static [*, code | block] -> [* | q]
# The static block of a q( ... ): its code set (its count and kind are 0).
word _quot_static tuck swap ! end

#__quot_new [*, code | n] -> [* | q]
# A heap quotation of the code and n cells (not set).
word __quot_new
    dup 8 * 24 + halloc
    tuck 8 + swap !
    tuck swap !
    dup 16 + 1 !
end

#quot [* | word_ptr] -> [* | q]
# A quotation running the word.
word quot 0 __quot_new end

#curry [*, x | q] -> [* | q']
# A quotation pushing x, then running q (q's code, with x before q's cells).
word curry
    dup @ over 8 + @ 1 + __quot_new
    with x q r in
        r @ 24 + x @ !
        q @ 8 + @ for
            r @ 24 + r@ 8 * + q @ 16 + r@ 8 * + @ !
        end
        r @
    end
end

#__compose_run [*, ..., q1 | q2] -> [*, ...]
# A composed quotation's code: q1, then q2.
word __compose_run >r qcall r> qcall end

#compose [*, q1 | q2] -> [* | q']
# A quotation running q1, then q2.
word compose
    &__compose_run 2 __quot_new
    with a b r in
        r @ 24 + a @ !
        r @ 32 + b @ !
        r @
    end
end

#qfree [* | q] -> [*]
# Frees a quotation made by curry, compose or quot (a static one is kept).
word qfree
    dup 16 + @ 1 == if hfree else drop end
end

#qlen [* | q] -> [* | n]
# How many cells the quotation holds.
word qlen 8 + @ end

#box_new [* | x] -> [* | box]
# A cell on the heap holding x: quotations given the box share it.
word box_new 8 halloc tuck swap ! end

#box@ [* | box] -> [* | x]
word box@ @ end

#box! [*, box | x] -> [*]
word box! ! end

#box_free [* | box] -> [*]
word box_free hfree end

#__q-body [*] -> [* | tokens]
# Compile time: the tokens up to the `)` matching the `(` just read.
word __q-body
    "(" ")" ct-parser-collect-balanced
    dup 0 == if drop drop "unterminated quotation: missing ')'" ct-parser-error end
    drop
end
compile-only

#__q-define [*, body | template] -> [*]
# Compile time: emits the code of a quotation of the body: a word made of
# its tokens and the quotation's static block, both defined at the end of
# the input (`sized_global NAME_qb 24`, `word NAME BODY end`).
word __q-define
    "__quot" gensym                                 # body tmpl name
    dup "word_ptr" swap ct-op-emit
    dup "_qb" string-append                         # body tmpl name blk
    dup "word" swap ct-op-emit
    "word" "_quot_static" ct-op-emit
    list-new                                        # body tmpl name blk out
    3 pick "sized_global" token-with-lexeme list-append
    3 pick 2 pick token-with-lexeme list-append
    3 pick "24" token-with-lexeme list-append
    3 pick "word" token-with-lexeme list-append
    3 pick 3 pick token-with-lexeme list-append
    4 pick list-extend
    3 pick "end" token-with-lexeme list-append
    nip nip nip nip
    ct-parser-get-pos ct-parser-remaining + ct-parser-set-pos
    >r ct-parser-inject r> ct-parser-set-pos drop
end
compile-only

#__q-tok [*, out, template | lexeme] -> [* | out]
# Compile time: a token of the lexeme appended to out.
word __q-tok token-with-lexeme list-append end
compile-only

#__q-split [* | body] -> [*, names | body']
# Compile time: the names before a quotation's first `|` outside the
# parentheses inside it, and the tokens after it (no `|`: no names).
word __q-split
    0 0 -1
    with body i depth at in
        while i @ body @ list-length < do
            body @ i @ list-get token-lexeme
            dup "(" string-equal? if depth depth @ 1 + ! end
            dup ")" string-equal? if depth depth @ 1 - ! end
            "|" string-equal? if depth @ 0 == if at i @ ! break end end
            i i @ 1 + !
        end
        at @ 0 < if
            list-new body @
        else
            body @ 0 at @ list-slice
            body @ at @ 1 + body @ list-length list-slice
        end
    end
end
compile-only

#__q-read [*] -> [*]
# Compile time: `q( BODY )` and `q( NAMES | BODY )` (see the top of the file),
# after its q.
word __q-read
    ct-parser-current                               # tmpl
    ct-parser-eof? if drop "q expects '(' after it" ct-parser-error end
    ct-parser-consume token-lexeme "(" string-equal? not if
        drop "q expects '(' after it" ct-parser-error
    end
    __q-body __q-split                              # tmpl names body
    over list-length 0 == if
        nip swap __q-define exit
    end
    # (read again as `a @ b @ q( with a b in BODY end ) curry curry`)
    list-new                                        # tmpl names body out
    2 pick list-length for
        2 pick dup list-length r@ - list-get list-append
        3 pick "@" __q-tok
    end
    3 pick "_q-open" __q-tok
    3 pick "(" __q-tok
    3 pick "with" __q-tok
    2 pick list-extend
    3 pick "in" __q-tok
    over list-extend
    3 pick "end" __q-tok
    3 pick ")" __q-tok
    2 pick list-length for 3 pick "curry" __q-tok end
    nip nip nip
    ct-parser-inject
end
compile-only

#q [*] -> [*]
# Compile time: `q( BODY )`, a quotation (see the top of the file).  Written
# `q(`, the q right before its parenthesis, it is the quotation whatever
# else q names (a program's own word q, say): l2s reads it as `_q-open (`.
word q __q-read end
immediate
compile-only

#_q-open [*] -> [*]
# Compile time: q, under a name of its own (what `q(` reads as).
word _q-open __q-read end
immediate
compile-only
