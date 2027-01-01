# lang/quot - quotations: code with the values it captured, called later
#
#   import quot.sl
#
#   q( 1 + )                        # [* | q]: a quotation of no cells
#   5 over qcall                    # 6
#   10 swap curry                   # [* | q']: pushes 10, then runs q
#   qcall                           # 11
#
#   word adder                      # [* | n:int] -> [* | q:any]
#       let n in q( n | n + ) end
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
#                      are now (as `a b q( let a b in BODY end ) curry
#                      curry` has them, in one block that qfree frees):
#                      changing a later does not change the quotation, and
#                      a store in the copy (`V a!`) lasts for this call only
#                      (one that nothing in BODY reads is a warning).
#                      A for loop's index and
#                      a global are captured by their value too (g in BODY
#                      is what the global g held), and a str's copy is a str.
#   q( &a b | BODY )   BODY run with the local a itself: what it stores in a
#                      (`a x da_push a!`) is a's value outside, and a
#                      change outside is seen in BODY.  Only while a's block
#                      is open: keep a value that must live longer in a box
#                      (box_new).
#   curry   [*, any | q:Quot] -> [* | q:Quot]    q' pushes x, then runs q
#   compose [*, q1:Quot | q2:Quot] -> [* | q:Quot]  q' runs q1, then q2
#   quot    [* | word_ptr:ptr(... -> ...)] -> [* | q:Quot] a quotation of a word (&name)
#   qcall   [*, ... | q:any] -> [*, ...]  runs q; its effect is q's
#   qfree   [* | q:Quot] -> [*]            frees a quotation curry, compose or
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

import ../stdlib.sl
import ../hma.sl
import gvars.sl
import short_circuit.sl

struct Quot
    field code ptr          # what qcall runs, a word's address
    field count int         # how many cells it holds
    field heap int          # 1: qfree frees it (0: a q( ... )'s block)
end                         # (then the cells)

# Pushes q's cells, the first deepest, and runs its code (the code's ret
# returns to qcall's caller).
[*, ... | q:Quot] -> [*, ...]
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
; throws

# The static block of a q( ... ): its code set (its count and kind are 0).
[*, code:ptr(... -> ...) | block:ptr] -> [* | q:Quot]
word _quot_static tuck swap ! end

# A heap quotation of the code and n cells (not set).
[*, code:ptr(... -> ...) | n:int] -> [* | q:Quot]
word __quot_new
    dup 8 * 24 + halloc
    tuck 8 + swap !
    tuck swap !
    dup 16 + 1 !
end

# A quotation running the word.
[* | word_ptr:ptr(... -> ...)] -> [* | own q:Quot]
word quot 0 __quot_new end

# A quotation pushing x, then running q (q's code, with x before q's cells).
[*, x:any | q:Quot] -> [* | own q:Quot]
word curry
    dup @ over 8 + @ 1 + __quot_new
    let x q r in
        r 24 + x !
        q 8 + @ for
            r 24 + r@ 8 * + q 16 + r@ 8 * + @ !
        end
        r
    end
end

# A quotation of q's code with n cells, to be set by _quot_put.
[*, q:Quot | n:int] -> [* | q:Quot]
word _quot_room swap @ swap __quot_new end

# Sets cell i.
[*, any, q:Quot | i:int] -> [* | q:Quot]
inline word _quot_put 8 * 24 + over + rot ! end

# A composed quotation's code: q1, then q2.
[*, ..., q1:Quot | q2:Quot] -> [*, ...]
word __compose_run >r qcall r> qcall end

# A quotation running q1, then q2.
[*, q1:Quot | q2:Quot] -> [* | own q:Quot]
word compose
    &__compose_run 2 __quot_new
    let a b r in
        r 24 + a !
        r 32 + b !
        r
    end
end

# Frees a quotation made by curry, compose or quot (a static one is kept).
[* | q:Quot] -> [*]
word qfree
    dup 16 + @ 1 == if hfree else drop end
end

# How many cells the quotation holds.
[* | q:Quot] -> [* | n:int]
word qlen 8 + @ end

# A cell on the heap holding x: quotations given the box share it.
[* | x:any] -> [* | own box:ptr]
word box_new 8 halloc tuck swap ! end
must-use

[* | box:ptr] -> [* | any]
word box@ @ end

[*, box:ptr | any] -> [*]
word box! ! end

[* | own box:ptr] -> [*]
word box_free hfree end

# Compile time: the tokens up to the `)` matching the `(` just read.
[*] -> [* | tokens:any]
word __q-body
    "(" ")" ct-parser-collect-balanced
    dup 0 == if drop drop "unterminated quotation: missing ')'" ct-parser-error end
    drop
end
compile-only

# Compile time: the code of a quotation of the body, `&NAME NAME_qb
# _quot_static` in the place of its q: a word made of its tokens and the
# quotation's static block, both defined at the end of the input
# (`sized_global NAME_qb 24`, `word NAME BODY end`).
[*, body:any | template:any] -> [*]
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
    "ct-parser-inject-end" ct-def-exists? if ct-parser-inject-end
    else
        ct-parser-get-pos ct-parser-remaining + ct-parser-set-pos
        >r ct-parser-inject r> ct-parser-set-pos drop
    end
end
compile-only

# Compile time: a token of the lexeme appended to out.
[*, out:a, template:any | lexeme:any] -> [* | out:a]
word __q-tok token-with-lexeme list-append end
compile-only

# Compile time: the names before a quotation's first `|` outside the
# parentheses and brackets (a match clause's `[1 | 2]`) inside it, and the
# tokens after it (no `|`: no names).
[* | body:any] -> [*, names:any | body:any]
word __q-split
    0 0 -1
    let body i depth at in
        while i body list-length < do
            body i list-get token-lexeme
            dup "(" string-equal? over "[" string-equal? or if 1 depth+! end
            dup ")" string-equal? over "]" string-equal? or if -1 depth+! end
            "|" string-equal? if depth 0 == if i at! break end end
            1 i+!
        end
        at 0 < if
            list-new body
        else
            body 0 at list-slice
            body at 1 + body list-length list-slice
        end
    end
end
compile-only

# Compile time: the let locals of a quotation that hold the two cells of a
# str it captures.
[*, name:any | tmpl:any] -> [* | names:any]
word __q-str-names
    swap token-lexeme "__q_" swap string-append gensym
    let tmpl g in
        list-new
        tmpl g "_ptr" string-append token-with-lexeme list-append
        tmpl g "_len" string-append token-with-lexeme list-append
    end
end
compile-only

# Compile time: a warning at a captured name that is no local, nor anything
# defined so far.
[* | name:any] -> [*]
word __q-known
    let name in
        name token-lexeme ct-def-exists? if ret end
        "warning" "quotation-capture" "ct_diagnostic" nil
        "'" name token-lexeme string-append "' is no local here: q( NAMES | BODY ) keeps copies of locals; to name what the quotation takes from the stack, write q( let " string-append
        name token-lexeme string-append " in ... end )" string-append
        name token-origin list-new diagnostic-new ct-diagnostic-warning
    end
end
compile-only

# Compile time: the text is the name, or the name with a kind (NAME:KIND).
[*, text:any | name:any] -> [* | bool]
word __q-names?
    let t name in t name string-equal? t name ":" string-append string-starts-with? or end
end
compile-only

# Compile time: a block in the body gives the name anew: it is in a list of
# names before an `in` (`let a b:int in`), or in the pattern of a match clause.
[*, body:any | name:any] -> [* | bool]
word __q-rebinds?
    let body name in
        0 body list-length for i in                     # in the names from here to an in
            body i list-get token-lexeme let t in
                t "=>" string-equal? if
                    # (back over the guard, `[PATTERN] when GUARD =>`)
                    i 1 - dup 0 > and-if body over list-get token-lexeme "]" string-equal? not end if
                        begin 1 - dup 1 < if break end body over list-get token-lexeme "when" string-equal? if break end again
                    end
                    begin
                        1 - dup 0 < if break end
                        body over list-get token-lexeme let p in
                            p "[" string-equal? if break end
                            p name __q-names? if 2drop 1 ret end
                        end
                    again drop
                end
                t "in" string-equal? if if 1 ret end 0
                elif t "let" string-equal? t "for" string-equal? or if drop 0
                elif t identifier? t ":" string-contains? or not if drop 0
                elif t name __q-names? if drop 1 end
            end
        end
        drop 0
    end
end
compile-only

# Compile time: whether something in the body may run more than once: a
# loop, a block this does not know (there are more ends then), or what is given
# to a macro or another quotation.
[* | body:any] -> [* | bool]
word __q-may-loop?
    let body in
        0 body list-length for i in
            " " body i list-get token-lexeme string-append " " string-append let t in
                " while for begin again range label goto ( ` " t string-contains? if drop 1 ret end
                " if let match try defer " t string-contains? if 1 + end
                " end elif " t string-contains? if 1 - end
            end
        end
        0 !=
    end
end
compile-only

# Compile time: token i stores in the copy: `NAME!`.
[*, body:any, i:int | name:any] -> [* | bool]
word __q-store?
    let body i name in body i list-get token-lexeme name "!" string-append string-equal? end
end
compile-only

# Compile time: the text is the local, or a field of it.
[*, text:any | name:any] -> [* | bool]
word __q-uses?
    let t name in t name string-equal? t name "." string-append string-starts-with? or end
end
compile-only

# Compile time: the last store in a captured name's copy that nothing in the
# body can read, on any way to its end (-1: there is none).  In doubt it is
# read: anywhere when something in the body may loop, or its address is taken.
[*, body:any | name:any] -> [* | i:int]
word __q-lost-store
    -1 let body name at in
        0 body list-length for i in
            body i list-get token-lexeme let t in
                t "(" string-equal? if 1 + end
                t ")" string-equal? if 1 - end
                body i name __q-store? if dup 0 == if i at! end
                elif t "&" name string-append string-equal? if drop -1 ret end
            end
        end
        drop
        at 0 < if -1 ret end
        body name __q-rebinds? if -1 ret end
        body __q-may-loop? if 0 else at 1 + end
        while dup body list-length < do
            body over name __q-store? not
            and-if body over list-get token-lexeme name __q-uses? end if drop -1 ret end
            1 +
        end
        drop at
    end
end
compile-only

# Compile time: a warning at a store in a copy that is lost: every call of a
# quotation starts with the values it took.
[*, body:any, name:any | kind:any] -> [*]
word __q-check-stores
    let body name kind in
        body name token-lexeme __q-lost-store let at in
            at 0 < if ret end
            name token-lexeme let n in
                "warning" "quotation-capture-store" "ct_diagnostic" nil
                "'" n string-append "!'" string-append
                " changes this call's copy only; the word's '" string-append n string-append "' stays" string-append
                kind "let" string-equal? if
                    ". To change it, write &" string-append n string-append " before the |" string-append
                elif kind "global" string-equal? if
                    ". Leave it out of the names to set the global" string-append
                else ". Capture a box that holds it (box_new)" string-append end
                body at list-get token-origin list-new diagnostic-new ct-diagnostic-warning
            end
        end
    end
end
compile-only

# Compile time: the name with its type (`p` as `p:Point`; the name alone when
# the type is not known, or one of plain cells).
[*, name:any | type:any] -> [* | text:any]
word __q-typed
    let n t in
        t nil? if n ret end
        " any int ptr " " " t string-append " " string-append string-contains? if n ret end
        n ":" string-append t string-append
    end
end
compile-only

# Compile time: where the parenthesis at place i closes.
[*, body:any | i:int] -> [* | i:int]
word __q-close
    0 let body i depth in
        while i body list-length < do
            body i list-get token-lexeme let t in
                t "(" string-equal? if 1 depth+! end
                t ")" string-equal? if -1 depth+! depth 0 == if i ret end end
            end
            1 i+!
        end
        i 1 -
    end
end
compile-only

# Compile time: the names hold the text.
[*, names:any | text:any] -> [* | bool]
word __q-named?
    let l t in l list-length for i in l i list-get token-lexeme t string-equal? if 1 ret end end 0 end
end
compile-only

# Compile time: the body with a captured `&NAME` as the local itself: at is the name of
# the cell its address is in, type its type or nil.
[*, body:any, name:any, at:any | type:any] -> [* | body:any]
word __q-through
    list-new let body n at type out in
        0 let i in
            while i body list-length < do
                body i list-get let tok in tok token-lexeme let t in
                    # (a quotation in the body: with a copy of it, with itself, or without it)
                    t "_q-open" string-equal? t "q" string-equal? or and-if i 1 + body list-length < end and-if body i 1 + list-get token-lexeme "(" string-equal? end if
                        body i 1 + __q-close let e in
                            body i 2 + e list-slice __q-split drop let names in
                                names n __q-named? names "&" n string-append __q-named? not names list-length 0 != and or if
                                    names n __q-named? let copy in
                                        copy if
                                            out tok at __q-tok tok "@" __q-tok tok "let" __q-tok tok n type __q-typed __q-tok tok "in" __q-tok drop
                                        end
                                        out body i e 1 + list-slice list-extend drop
                                        copy if out tok "end" __q-tok drop end
                                    end
                                    e 1 + i! continue
                                end
                            end
                        end
                    end
                    t n string-equal? if
                        out tok at __q-tok tok "@" __q-tok drop
                        n type __q-typed n string-equal? not if out tok "as" __q-tok tok type __q-tok drop end
                    elif t n "!" string-append string-equal? if
                        out tok at __q-tok tok "swap" __q-tok tok "!" __q-tok drop
                    elif t n "+!" string-append string-equal? if
                        out tok at __q-tok tok "swap" __q-tok tok "+!" __q-tok drop
                    elif t n "-!" string-append string-equal? if
                        out tok "neg" __q-tok tok at __q-tok tok "swap" __q-tok tok "+!" __q-tok drop
                    elif t "&" n string-append string-equal? if
                        out tok at __q-tok drop
                    elif t n "." string-append string-starts-with? if
                        out tok at __q-tok tok "@" __q-tok tok "let" __q-tok tok n type __q-typed __q-tok tok "in" __q-tok
                        tok list-append tok "end" __q-tok drop
                    else
                        out tok list-append drop
                    end
                end end
                1 i+!
            end
        end
        out
    end
end
compile-only

# Compile time: a captured `&NAME`: its address read into a cell of its own, and the body with
# the local itself.
[*, name:any, body:any, out:any | cells:any] -> [* | body:any]
word __q-capture-itself
    let name body out cells in
        name token-lexeme dup 1 swap string-length string-slice let n in
            n ct-parser-local-kind dup nil? if drop "" end "let" string-equal? not if
                "'&" n string-append "': only a name of a let block (not a str) can be captured itself; keep the value in a box (box_new)" string-append ct-parser-error
            end
            body n __q-rebinds? if
                "'&" n string-append "': the quotation gives '" string-append n string-append "' to something else; name that otherwise" string-append ct-parser-error
            end
            "__q_" n string-append gensym let at in
                out name list-append drop
                cells name at token-with-lexeme list-append drop
                body n at n ct-parser-local-type __q-through
            end
        end
    end
end
compile-only

# Compile time: the name, as itself (`&NAME`) or a copy, is among the names.
[*, names:any | name:any] -> [* | bool]
word __q-taken?
    token-lexeme dup "&" string-starts-with? if 1 over string-length string-slice end
    let names n in names n __q-named? names "&" n string-append __q-named? or end
end
compile-only

# Compile time: `q( BODY )` and `q( NAMES | BODY )` (see the top of the file),
# after its q.
[*] -> [*]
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
    # (read again as `a q( let a in BODY end ) curry` or, in one block,
    # `a b q( let a b in BODY end ) 2 _quot_room 1 _quot_put 0 _quot_put`,
    # a str s's cells named and `let s:str in BODY end` around BODY)
    list-new list-new list-new
    let tmpl names body out cells strs in
        names list-length 0 begin
            2dup > not if 2drop break end
            names over list-get
            let name in
                names 0 2 pick list-slice name __q-taken? if
                    "'" name token-lexeme string-append "' stands twice before the quotation's |" string-append
                    name token-line name token-column ct-parser-error-at
                end
                name token-lexeme "&" string-starts-with? if name body out cells __q-capture-itself body! 1 + continue end
                name token-lexeme ct-parser-local-kind
                # (a global: its value)
                dup nil? if name __q-known drop "global" end
                let kind in
                    body name kind __q-check-stores
                    out name list-append
                    kind "global" string-equal? if tmpl "@" __q-tok end
                    drop
                    kind "let-str" string-equal? if
                        name tmpl __q-str-names
                        dup cells swap list-extend drop
                        strs swap name list-append list-append drop
                    else
                        cells name name token-lexeme dup ct-parser-local-type __q-typed token-with-lexeme list-append drop
                    end
                end
            end
            1 +
        again
        out tmpl "_q-open" __q-tok tmpl "(" __q-tok tmpl "let" __q-tok
        cells list-extend
        tmpl "in" __q-tok
        strs list-length 0 begin
            2dup > not if 2drop break end
            strs over list-get
            let str in
                rot
                str 0 list-get list-append
                str 1 list-get list-append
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

# Compile time: `q( BODY )`, a quotation (see the top of the file).  Written
# `q(`, the q right before its parenthesis, it is the quotation whatever
# else q names (a program's own word q, say): l2s reads it as `_q-open (`.
[*] -> [*]
word q __q-read end
immediate
compile-only

# Compile time: q, under a name of its own (what `q(` reads as).
[*] -> [*]
word _q-open __q-read end
immediate
compile-only
