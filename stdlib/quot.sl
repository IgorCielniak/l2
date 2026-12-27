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
#   q( a b | BODY )    BODY run with copies of the locals a and b as they
#                      are now (as `a @ b @ q( with a b in BODY end ) curry
#                      curry` has them, in one block that qfree frees):
#                      changing a later does not change the quotation, and
#                      a store in the copy lasts for this call only (one that
#                      nothing in BODY reads is a warning): to change a,
#                      capture its address, or a box (box_new).  A let local
#                      or a for loop's index is captured by its value
#                      (`a`, not `a @`); in BODY the copy is a with local
#                      whatever it was (`a @` reads it), but a str (`let
#                      s:str`), two cells, is a str let local there too.
#   curry   [*, x | q] -> [* | q']    q' pushes x, then runs q
#   compose [*, q1 | q2] -> [* | q']  q' runs q1, then q2
#   quot    [* | word_ptr] -> [* | q] a quotation of a word (&name)
#   qcall   [*, ... | q] -> [*, ...]  runs q; its effect is q's
#   qfree   [* | q] -> [*]            frees a quotation curry, compose or
#                                     quot made (a static one: nothing);
#                                     not the quotations inside it
#
# A quotation's kind is Quot, a struct's (a `ptr` and a value of no known
# kind fit it): a word that takes one says so, `q:Quot`, and a word's
# address or a number given there is a kind warning.  A word that calls a
# word by its address (call, thread_spawn, ...) takes a WordAddr, which
# a Quot does not fit.
#
# curry, compose and quot allocate with hma.sl's halloc (which locks once
# threads run): free what is made for a while with qfree, keep what lives
# as long as the program.

import stdlib.sl
import hma.sl
import gvars.sl

struct Quot
    field code ptr          # what qcall runs, a word's address
    field count int         # how many cells it holds
    field heap int          # 1: qfree frees it (0: a q( ... )'s block)
end                         # (then the cells)

#qcall [*, ... | q:Quot] -> [*, ...]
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

#_quot_static [*, code:WordAddr | block:ptr] -> [* | q:Quot]
# The static block of a q( ... ): its code set (its count and kind are 0).
word _quot_static tuck swap ! end

#__quot_new [*, code:WordAddr | n:int] -> [* | q:Quot]
# A heap quotation of the code and n cells (not set).
word __quot_new
    dup 8 * 24 + halloc
    tuck 8 + swap !
    tuck swap !
    dup 16 + 1 !
end

#quot [* | word_ptr:WordAddr] -> [* | own q:Quot]
# A quotation running the word.
word quot 0 __quot_new end

#curry [*, x | q:Quot] -> [* | own q':Quot]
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

#_quot_room [*, q:Quot | n:int] -> [* | q':Quot]
# A quotation of q's code with n cells, to be set by _quot_put.
word _quot_room swap @ swap __quot_new end

#_quot_put [*, x, q:Quot | i:int] -> [* | q:Quot]
# Sets cell i.
inline word _quot_put 8 * 24 + over + rot ! end

#__compose_run [*, ..., q1:Quot | q2:Quot] -> [*, ...]
# A composed quotation's code: q1, then q2.
word __compose_run >r qcall r> qcall end

#compose [*, q1:Quot | q2:Quot] -> [* | own q':Quot]
# A quotation running q1, then q2.
word compose
    &__compose_run 2 __quot_new
    with a b r in
        r @ 24 + a @ !
        r @ 32 + b @ !
        r @
    end
end

#qfree [* | q:Quot] -> [*]
# Frees a quotation made by curry, compose or quot (a static one is kept).
word qfree
    dup 16 + @ 1 == if hfree else drop end
end

#qlen [* | q:Quot] -> [* | n:int]
# How many cells the quotation holds.
word qlen 8 + @ end

#box_new [* | x] -> [* | own box:ptr]
# A cell on the heap holding x: quotations given the box share it.
word box_new 8 halloc tuck swap ! end
must-use

#box@ [* | box:ptr] -> [* | x]
word box@ @ end

#box! [*, box:ptr | x] -> [*]
word box! ! end

#box_free [* | box:ptr] -> [*]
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
# Compile time: the code of a quotation of the body, `&NAME NAME_qb
# _quot_static` in the place of its q: a word made of its tokens and the
# quotation's static block, both defined at the end of the input
# (`sized_global NAME_qb 24`, `word NAME BODY end`).
word __q-define
    "__quot" gensym                                 # body tmpl name
    dup "_qb" string-append                         # body tmpl name blk
    list-new                                        # body tmpl name blk out
    3 pick "sized_global" token-with-lexeme list-append
    3 pick 2 pick token-with-lexeme list-append
    3 pick "24" token-with-lexeme list-append
    3 pick "word" token-with-lexeme list-append
    3 pick 3 pick token-with-lexeme list-append
    4 pick list-extend
    3 pick "end" token-with-lexeme list-append
    list-new                                        # body tmpl name blk out code
    4 pick "&" 5 pick string-append token-with-lexeme list-append
    4 pick 3 pick token-with-lexeme list-append
    4 pick "_quot_static" token-with-lexeme list-append
    >r nip nip nip nip r>                           # out code
    # (first: at the text's end, as in an eval, what is injected after the
    # end's tokens is read after them)
    ct-parser-inject
    # (the seed, until it is made again, does not have the word: there by hand)
    "ct-parser-inject-end" ct-definition-exists? if ct-parser-inject-end
    else
        ct-parser-get-pos ct-parser-remaining + ct-parser-set-pos
        >r ct-parser-inject r> ct-parser-set-pos drop
    end
end
compile-only

#__q-tok [*, out, template | lexeme] -> [* | out]
# Compile time: a token of the lexeme appended to out.
word __q-tok token-with-lexeme list-append end
compile-only

#__q-split [* | body] -> [*, names | body']
# Compile time: the names before a quotation's first `|` outside the
# parentheses and brackets (a match clause's `[1 | 2]`) inside it, and the
# tokens after it (no `|`: no names).
word __q-split
    0 0 -1
    with body i depth at in
        while i @ body @ list-length < do
            body @ i @ list-get token-lexeme
            dup "(" string-equal? over "[" string-equal? or if depth depth @ 1 + ! end
            dup ")" string-equal? over "]" string-equal? or if depth depth @ 1 - ! end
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

#__q-str-names [*, name | tmpl] -> [* | names]
# Compile time: the with locals of a quotation that hold the two cells of a
# str it captures.
word __q-str-names
    swap token-lexeme "__q_" swap string-append gensym
    let tmpl g in
        list-new
        tmpl g "_ptr" string-append token-with-lexeme list-append
        tmpl g "_len" string-append token-with-lexeme list-append
    end
end
compile-only

#__q-known [* | name] -> [*]
# Compile time: a warning at a captured name that is no local, nor anything
# defined so far.
word __q-known
    let name in
        name token-lexeme ct-definition-exists? if ret end
        "warning" "quotation-capture" "ct_diagnostic" nil
        "'" name token-lexeme string-append "' is no local here: q( NAMES | BODY ) keeps copies of locals; to name what the quotation takes from the stack, write q( let " string-append
        name token-lexeme string-append " in ... end )" string-append
        name token-origin list-new diagnostic-new ct-diagnostic-warning
    end
end
compile-only

#__q-names? [*, text | name] -> [* | flag:flag]
# Compile time: the text is the name, or the name with a kind (NAME:KIND).
word __q-names?
    let t name in t name string-equal? t name ":" string-append string-starts-with? or end
end
compile-only

#__q-rebinds? [*, body | name] -> [* | flag:flag]
# Compile time: a block in the body gives the name anew: it is in a list of
# names before an `in` (`let a b:int in`), or a match clause may have it.
word __q-rebinds?
    let body name in
        0 body list-length for i in                     # in the names from here to an in
            body i list-get token-lexeme let t in
                t "=>" string-equal? if drop 1 ret end
                t "in" string-equal? if if 1 ret end 0
                elif t "let" string-equal? t "with" string-equal? or t "for" string-equal? or if drop 0
                elif t identifier? t ":" string-contains? or not if drop 0
                elif t name __q-names? if drop 1 end
            end
        end
        drop 0
    end
end
compile-only

#__q-may-loop? [* | body] -> [* | flag:flag]
# Compile time: whether something in the body may run more than once: a
# loop, a block this does not know (there are more ends then), or what is given
# to a macro or another quotation.
word __q-may-loop?
    let body in
        0 body list-length for i in
            " " body i list-get token-lexeme string-append " " string-append let t in
                " while for begin again upto range label goto ( ` " t string-contains? if drop 1 ret end
                " if let with match try defer " t string-contains? if 1 + end
                " end elif " t string-contains? if 1 - end
            end
        end
        0 !=
    end
end
compile-only

#__q-store? [*, body, i, name | value:flag] -> [* | flag:flag]
# Compile time: token i stores in the copy and does nothing else with it: `NAME!`
# (value: its name is its value), `NAME swap !` (its address).
word __q-store?
    let body i name value in
        body i list-get token-lexeme
        value if name "!" string-append string-equal? ret end
        name string-equal? not i 2 + body list-length >= or if 0 ret end
        body i 1 + list-get token-lexeme "swap" string-equal?
        body i 2 + list-get token-lexeme "!" string-equal? and
    end
end
compile-only

#__q-uses? [*, text | name] -> [* | flag:flag]
# Compile time: the text is the local, or a field of it.
word __q-uses?
    let t name in t name string-equal? t name "." string-append string-starts-with? or end
end
compile-only

#__q-lost-store [*, body, name | value] -> [* | i]
# Compile time: the last store in a captured name's copy that nothing in the
# body can read, on any way to its end (-1: there is none).  In doubt it is
# read: anywhere when something in the body may loop, or its address is taken.
word __q-lost-store
    -1 let body name value at in
        0 body list-length for i in
            body i list-get token-lexeme let t in
                t "(" string-equal? if 1 + end
                t ")" string-equal? if 1 - end
                body i name value __q-store? if dup 0 == if i at! end
                elif t "&" name string-append string-equal? if drop -1 ret end
            end
        end
        drop
        at 0 < if -1 ret end
        body name __q-rebinds? if -1 ret end
        body __q-may-loop? if 0 else at 1 + end
        while dup body list-length < do
            body over name value __q-store? not
            if body over list-get token-lexeme name __q-uses? else 0 end if drop -1 ret end
            1 +
        end
        drop at
    end
end
compile-only

#__q-check-stores [*, body, name, kind | value:flag] -> [*]
# Compile time: a warning at a store in a copy that is lost: every call of a
# quotation starts with the values it took.
word __q-check-stores
    let body name kind value in
        body name token-lexeme value __q-lost-store let at in
            at 0 < if ret end
            name token-lexeme let n in
                "warning" "quotation-capture-store" "ct_diagnostic" nil
                "'" n string-append value if "!'" else " swap !'" end string-append
                " changes this call's copy only; the word's '" string-append n string-append "' stays" string-append
                kind "with" string-equal? kind "let" string-equal? or if
                    ". Capture its address: &" string-append n string-append
                else ". Capture a box that holds it (box_new)" string-append end
                body at list-get token-origin list-new diagnostic-new ct-diagnostic-warning
            end
        end
    end
end
compile-only

ifdef L2_QUOT_LET
#__q-as-cell [*, body | names] -> [*]
# Compile time: an error at `NAME @` of a captured name: the copy was a
# with local once, whose name pushed its address.
word __q-as-cell
    let body names in
        body list-length 1 - 0 max for i in
            body i list-get let tok in
                body i 1 + list-get token-lexeme "@" string-equal? if
                    names list-length for k in
                        names k list-get token-lexeme let name in
                            tok token-lexeme name string-equal? if body name __q-rebinds? not else 0 end if
                                "error" "quotation-capture-cell" "ct_diagnostic" nil
                                "captures are let locals now: write '" name string-append "' for its value, '" string-append
                                name string-append "!' to set it (to read what a pointer in it points to: '&" string-append
                                name string-append " @ @')" string-append
                                tok token-origin list-new diagnostic-new ct-diagnostic-raise
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only
endif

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
    # (read again as `a @ q( with a in BODY end ) curry` or, in one block,
    # `a @ b @ q( with a b in BODY end ) 2 _quot_room 1 _quot_put 0 _quot_put`,
    # a str s's cells named and `let s:str in BODY end` around BODY)
    list-new list-new list-new
    let tmpl names body out cells strs in
        names list-length 0 begin
            2dup > not if 2drop break end
            names over list-get
            let name in
                name token-lexeme ct-parser-local-kind
                # (a global is captured like a with local)
                dup nil? if name __q-known drop "with" end
                let kind in
                    ifdef L2_QUOT_LET
                    body name kind 1 __q-check-stores
                    elsedef
                    body name kind kind "let-str" string-equal? __q-check-stores
                    endif
                    out name list-append
                    kind "with" string-equal? if tmpl "@" __q-tok end
                    drop
                    kind "let-str" string-equal? if
                        name tmpl __q-str-names
                        dup cells swap list-extend drop
                        strs swap name list-append list-append drop
                    else
                        cells name list-append drop
                    end
                end
            end
            1 +
        again
        ifdef L2_QUOT_LET
        body cells __q-as-cell
        out tmpl "_q-open" __q-tok tmpl "(" __q-tok tmpl "let" __q-tok
        elsedef
        out tmpl "_q-open" __q-tok tmpl "(" __q-tok tmpl "with" __q-tok
        endif
        cells list-extend
        tmpl "in" __q-tok
        strs list-length 0 begin
            2dup > not if 2drop break end
            strs over list-get
            let str in
                rot
                ifdef L2_QUOT_LET
                str 0 list-get list-append
                str 1 list-get list-append
                elsedef
                str 0 list-get list-append tmpl "@" __q-tok
                str 1 list-get list-append tmpl "@" __q-tok
                endif
                tmpl "let" __q-tok
                tmpl str 2 list-get token-lexeme ":str" string-append __q-tok
                tmpl "in" __q-tok
                -rot
            end
            1 +
        again
        body list-extend
        strs list-length for tmpl "end" __q-tok end
        tmpl "end" __q-tok tmpl ")" __q-tok
        cells list-length 1 == if tmpl "curry" __q-tok
        else
            tmpl cells list-length int>string __q-tok tmpl "_quot_room" __q-tok
            cells list-length for i in
                tmpl cells list-length 1 - i - int>string __q-tok tmpl "_quot_put" __q-tok
            end
        end
        ct-parser-inject
    end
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
