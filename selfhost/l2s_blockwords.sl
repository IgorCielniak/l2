# The words that open, go on with and close blocks (if, else, elif, for, while, do, begin,
# again), as a library defines them (stdlib/core/blocks.sl): ct-block-define reads
#
#   NAME [after TYPE] [as TYPE] [loop CONTINUE BREAK] [with LABEL...] [then WORD]
#        OP... [=> OP...] ;
#
#   after TYPE     goes on with the innermost block, which must be of that type (another
#                  definition of the name is taken when it is not, one without `after`)
#   as TYPE        the type of the block it opens (else NAME)
#   loop           a loop: where continue and break go; a scope for defer
#   with LABEL     a label made with the block's, for the word that goes on with it
#   then WORD      `end` does not close the block: WORD goes on with it
#   names          the names after it, to `in`, are locals in the block, for the values on top
#   scope          the block is one a `defer` belongs to (a loop's is by itself)
#   leave WORD     WORD is called at every way out of the block, a throw too (a scope)
#   later          its text, to `end`, is not run here but where the scope it is in is left
#   clauses        its block is `[PATTERN] => BODY` clauses, for the value on top
#   OP             label L, jump L, branch_zero L, for_begin L END, for_end L END, word NAME
#                  (a call): placed where the word is, and after => at the block's end
#
# A label is one of the block: a word that goes on with it has the block's of that name; a
# name not there, or one the word places that is placed already, is a new label.  Each is run
# here, in the program's code and in code that runs in the compiler (ct-target), so that a
# block costs what the same built into the compiler would.

const BW_LABELS 8           # the most labels of a word
const BW_OPS 12             # and operations

const BO_LABEL 0
const BO_JUMP 1
const BO_BRANCH 2
const BO_FOR 3
const BO_FOREND 4
const BO_WORD 5

global bw-word:StrRec       # "word", as emit-op takes it

global bw-tab:BlockWord     # the definitions
global bw-n
global bw-cap
global bw-bit               # by a name's first letter and length: whether one may be of it
global bw-names:Text        # the labels' names; a label's id is its place there
global bw-names-n
global bw-names-cap
global bw-later             # the program has a `later` word of its own: a defer by another name
global bw-own               # how many of them are the language's (blocks.sl's)
global bw-part              # the operations being read are those of the end
sized_global bw-new 64      # the labels of the word being run
sized_global bw-shown 64    # their numbers in what --preview shows (compile-time code's)

# The bit of a name in bw-bit.
[*, addr:ptr | n:int] -> [* | bit:int]
inline word bw-bit-of swap u8@ 5 * + 63 band 1 swap shl end

# The innermost block when a block word opened it (0: none, or another's).
[*] -> [* | frame:WordFrame|0]
word bw-top
    ct-target @ if
        cgf-n @ cgf-floor @ > not if 0 ret end
        # (one of the compiler's own is inside it)
        cgf cgf-n @ 1 - CtFrame.[] let f:CtFrame in
            f.w.addr WordFrame.def@ 0 != ctb-n @ f.blocks@ <= and if f.w.addr else 0 end
        end
        ret
    end
    ctl-n @ ctl-base @ > not if 0 ret end
    ctl-fr ctl-n @ 1 - BlockFrame.[] BlockFrame.w.addr dup WordFrame.def@ if else drop 0 end
end

# The type of the innermost block compile-time code or a block word opened ("": neither).
[*] -> [*, addr:ptr | n:int]
word bw-top-type
    bw-top dup if WordFrame.def@ BlockWord.type@ str-text ret end drop
    ct-target @ if
        cgf-n @ cgf-floor @ > and-if ctb-n @ cgf cgf-n @ 1 - CtFrame.[] CtFrame.blocks@ <= end if
            cgf cgf-n @ 1 - CtFrame.[] CtFrame.map@ frame-type ret
        end
    else
        ctl-top-frame dup if frame-type ret end drop
    end
    ""
end

# The definition of the name for a block of that type innermost (0: none): the latest.
[*, addr:ptr, n:int, type:ptr | type-n:int] -> [* | word:BlockWord|0]
word bw-find
    0 let a n ta tn best:BlockWord in
        bw-n @ for
            bw-tab@ r@ 1 - BlockWord.[] let d:BlockWord in
                d.name@ str-text a n s= if
                    d.after@ if
                        d.after@ str-text ta tn s= if d ret end
                    else
                        best 0 == if d best! end
                    end
                end
            end
        end
        best
    end
end

# The word that opens a block of that type (the type, when none does).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word bw-opener
    let a n in
        bw-n @ for i in
            bw-tab@ i BlockWord.[] let d:BlockWord in d.type@ str-text a n s= if d.name@ str-text ret end end
        end
        a n
    end
end

# A label of that name made: for the program or for the code being compiled.
[* | id:int] -> [*, label:int | shown:int]
word bw-label-new
    let id in
        ct-target @ if
            cg-labs cg-nlab @ CgLabel.[] let l:CgLabel in "" ct-str l.name! -1 l.at! end
            cg-nlab @ cg-nlab cg-nlab @ 1 + ! pv-c? if pv-clab else -1 end ret
        end
        new-label -1
    end
end

# The kind the compiler has for labels of that name (pv-prefix; 0: none).
[* | id:int] -> [* | kind:int]
word bw-kind
    bw-names@ swap Text.[] dup Text.at@ swap Text.len@ let a n in
        11 for i in i 1 + pv-prefix a n s= if i 1 + ret end end
        0
    end
end

# A word the block word calls where it opens its block may throw.
[* | d:BlockWord] -> [* | bool]
word dfr-block-throws?
    let d:BlockWord in
        d.nstart@ d.nend@ + for i in
            d.ops.addr i BlockOp.[] let o:BlockOp in
                o.op@ BO_WORD == and-if o.a@ as StrRec str-text find-name dup if dfr-entry-throws? end end if 1 ret end
            end
        end
        0
    end
end

# The operation with its labels placed in the program.
[*, op:BlockOp | d:BlockWord] -> [*]
word bw-op-asm
    let o:BlockOp d:BlockWord in
        o.op@ BO_WORD == if bw-word@ 1 o.a@ emit-op ret end
        bw-new o.a@ 8 * + @ let l in
            o.op@ BO_LABEL == if 6 l lg-lab l def-label ret end
            o.op@ BO_JUMP == if 5 l lg-lab l jump ret end
            o.op@ BO_BRANCH == if 4 l lg-lab l branch ret end
            bw-new o.b@ 8 * + @ let done in
                o.op@ BO_FOR == if l done bw-for-asm else l done d bw-forend-asm end
            end
        end
    end
end

# A counted loop's start: its count taken, its counter made.
[*, loop:int | done:int] -> [*]
word bw-for-asm
    let top done in
        7 top lg-lab
        rc-st? if
            11 top done rc-put
            li-rd li-rd @ 1 + ! top for-name-taken li-push ret
        end
        pop-rax
        "    cmp rax, 0" say
        "    jle " put done put-label nl
        done li-goto
        li-rd li-rd @ 1 + !
        # (as ops in a definition's code: a loop whose index is read
        # keeps N beside its counter)
        rc? if
            30 top 0 rc-put
            top
        else
            "    sub r13, 8" say
            "    mov [r13], rax" say
            -1
        end
        for-name-taken li-push
        li-n @ 1 - li-rec dw-loop-named
        opt-align @ if "    align 16" say end
        top def-label
    end
end

# Its end: where a continue and a break go placed with it, when one does.
[*, loop:int, done:int | d:BlockWord] -> [*]
word bw-forend-asm
    bw-used @ let top done d:BlockWord used in
        bw-new d.cont@ 8 * + @ bw-new d.brk@ 8 * + @ let next out in
            used 1 band if 6 next lg-lab end
            rc-st? if
                used 1 band if next def-label end
                8 top lg-lab
                li-close
                12 top done rc-put
                used 2 band if 6 out lg-lab out def-label end
                ret
            end
            8 top lg-lab
            used 2 band if 6 out lg-lab end
            next def-label
            "    dec qword [r13]" say
            "    jg " put top put-label nl
            out def-label
            li-close
            rc? if 31 top 0 rc-put else "    add r13, 8" say end
            done def-label
        end
    end
end

# The operation in compile-time code being compiled.
[*, op:BlockOp | d:BlockWord] -> [*]
word bw-op-ct
    let o:BlockOp d:BlockWord in
        o.op@ BO_WORD == if bw-word@ 1 o.a@ emit-op ret end
        bw-new o.a@ 8 * + @ bw-shown o.a@ 8 * + @ let l n in
            pv-c? and-if o.op@ BO_FOR < end if
                o.op@ match [0] => "label" [1] => "jump" [_] => "branch_zero" end
                d.names.addr o.a@ 8 * + @ bw-kind n pv-cop-lab
            end
            o.op@ BO_LABEL == if l cg-label-here ret end
            o.op@ BO_JUMP == if 5 l cg-jump-to ret end
            o.op@ BO_BRANCH == if 6 l cg-jump-to ret end
            bw-new o.b@ 8 * + @ let done in
                o.op@ BO_FOR == if
                    for-name-taken ct-li-push
                    "for_begin" n pv-cop-for
                    16 done cg-jump-to
                    l cg-label-here
                    ret
                end
                cli-n @ cli-floor @ > if cli-n cli-n @ 1 - ! end
                bw-new d.cont@ 8 * + @ bw-new d.brk@ 8 * + @ let next out in
                    next 0 >= if "label" 11 bw-shown d.cont@ 8 * + @ pv-cop-lab next cg-label-here end
                    "for_end" n pv-cop-for
                    17 l cg-jump-to
                    done cg-label-here
                    out 0 >= if "label" 10 bw-shown d.brk@ 8 * + @ pv-cop-lab out cg-label-here end
                end
            end
        end
    end
end

# The operations from that one on.
[*, word:BlockWord, from:int | n:int] -> [*]
word bw-ops
    let d:BlockWord from n in
        n for i in
            d.ops.addr from i + BlockOp.[] d ct-target @ if bw-op-ct else bw-op-asm end
        end
    end
end

# Its labels made: those of the block it goes on with that have their name, else new ones,
# in the order the compiler numbers them.
[*, word:BlockWord | from:WordFrame|0] -> [*]
word bw-labels
    let d:BlockWord w:WordFrame in
        d.nlabs@ for i in
            -1 -1 let l n in
                w if
                    w.def@ let o:BlockWord in
                        o.nlabs@ for j in
                            o.names.addr j 8 * + @ d.names.addr i 8 * + @ == and-if
                                w.placed@ j shr d.places@ i shr band 1 band not
                            end if
                                w.labs.addr j 8 * + @ l! w.shown.addr j 8 * + @ n!
                            end
                        end
                    end
                end
                bw-new i 8 * + l ! bw-shown i 8 * + n !
            end
        end
        d.nlabs@ for k in
            d.order.addr k 8 * + @ let i in
                # (a for loop's in compile-time code: when a break or a continue is there)
                bw-new i 8 * + @ -1 == and-if ct-target @ d.isfor@ and i d.cont@ == i d.brk@ == or and not end if
                    d.names.addr i 8 * + @ let id in
                        id bw-label-new bw-shown i 8 * + swap ! bw-new i 8 * + swap !
                        ct-target @ not if
                            bw-new i 8 * + @ id bw-kind let l kd in
                                d.isfor@ if
                                    # (its end's number is the one after its own)
                                    i d.ops.addr BlockOp.a@ == if l kd pv-name -1 4 pv-name
                                    elif i d.ops.addr BlockOp.b@ == if l kd rc-name-label end
                                elif kd if l kd pv-name end
                            end
                        end
                    end
                end
            end
        end
    end
end

global bw-used              # the used cell of the block being closed or gone on with

# The block taken off (its frame's cells stay as they are until another is opened).
[* | w:WordFrame] -> [*]
word bw-take
    let w:WordFrame in
        w.def@ let d:BlockWord in
            ct-target @ if
                cgf-n cgf-n @ 1 - !
                d.binds@ if
                    cgf cgf-n @ CtFrame.[] let f:CtFrame in f.nloc@ f.slot@ f.nst@ ct-let-leave end
                end
                ret
            end
            d.loop@ d.scoped@ or if 0 dfr-scope-close drop end
            ctl-n ctl-n @ 1 - !
            ctl-fr ctl-n @ BlockFrame.[] end-note
            w.used@ bw-used!
            d.binds@ if frame-leave nlocals w.first@ ! w.nst@ let-nst! end
        end
    end
end

global bw-first             # the locals, the slot and let-nst before the names read last,
global bw-slot0
global bw-nst
global bw-cells             # and their cells
global let-names             # those names' tokens, an address and a length each (let-names-cap)
global let-names-cap

# The token noted as name i.
[* | i:int] -> [*]
word bw-note-name
    let i in
        i let-names-cap @ >= if
            let-names-cap @ 2 * 64 max let-names-cap!
            let-names @ dup if let-names-cap @ 16 * hrealloc else drop let-names-cap @ 16 * halloc end let-names!
        end
        let-names @ i 16 * + let at in at tok @ ! at 8 + tok-len @ ! end
    end
end

# The names after the word, to `in`: locals for the values on top, in a frame entered here.
# (0: a struct's fields were among them, and the library put the block's text anew.)
[* | word:BlockWord] -> [* | bound:bool]
word bw-bind
    let-nst @ bw-nst! cg-slot @ bw-slot0!
    ct-target @ if cg-nloc @ else "swap" call-add "!" call-add "@" call-add nlocals @ end bw-first!
    0 0 let d:BlockWord n cells in
        begin
            token
            tok-len @ 0 == if d "' without 'in': write '" bw-bind-error fail end
            "in" tok= if break end
            "{" tok= if
                ct-target @ if cg-nloc bw-first @ ! cg-slot bw-slot0 @ ! else nlocals bw-first @ ! end
                bw-nst @ let-nst!
                d.name@ n type-let
                0 ret
            end
            n bw-note-name
            cells bw-first @ ct-target @ if ct-let-name else let-name end cells+!
            1 n+!
        again
        n 0 == if d "' without names: write '" bw-bind-error fail-tok end
        cells bw-cells!
        ct-target @ if bw-first @ bw-slot0 @ cells ct-let-enter else cells frame-enter bw-first @ let-kind-notes end
        1
    end
end

[*, word:BlockWord, what:ptr | what-n:int] -> [*, msg:ptr | n:int]
word bw-bind-error
    ct-tb-n @ let d:BlockWord a n s in
        "[parser-let-invalid] '" tb-append d.name@ str-text tb-append a n tb-append d.name@ str-text tb-append " a b in ... end'" tb-append
        s tb-take str-text
    end
end

# The block is left through a word called at each way out: a place where that can be.
[* | word:BlockWord] -> [*]
word bw-leave-check
    let d:BlockWord in
        ct-target @ if
            ct-tb-n @ let s in
                "[parser-defer-invalid] '" tb-append d.name@ str-text tb-append "' in compile-time code: write the cleanup out where the code leaves" tb-append
                s tb-take str-text fail-here
            end
        end
        d.later@ not if d.name@ str-text dfr-place-check end
    end
end

# The block it opens, innermost.
[* | word:BlockWord] -> [*]
word bw-push
    let d:BlockWord in
        ct-target @ if
            cgf cgf-n @ CtFrame.[] let f:CtFrame in
                0 f.map! cg-mdepth @ f.matches! ctb-n @ f.blocks! cg-wdepth @ f.lets! 0 f.cells!
                d.binds@ if bw-first @ f.nloc! bw-slot0 @ f.slot! bw-nst @ f.nst! bw-cells @ f.cells! end
                tok-at f.col! f.line!
                d f.w.addr bw-fill
            end
            0 bw-popped!
            cgf-n cgf-n @ 1 + !
            ret
        end
        ctl ctl-n @ Block.[] let b:Block in d.kind@ b.kind! end
        ctl-fr ctl-n @ BlockFrame.[] let f:BlockFrame in
            0 f.frame! 0 f.type! tok-line @ f.given! wdepth @ f.withs!
            tok-at f.col! f.line!
            d f.w.addr bw-fill
            d.binds@ if f.w.addr bw-first @ WordFrame.first! f.w.addr bw-nst @ WordFrame.nst! end
        end
        popped-n 0 !
        ctl-n ctl-n @ 1 + !
        d.leave@ if 1 dfr-force! end
        d.loop@ if 2 dfr-scope-open elif d.scoped@ if 1 dfr-scope-open end
    end
end

[*, word:BlockWord | w:WordFrame] -> [*]
word bw-fill
    let d:BlockWord w:WordFrame in
        d w.def! 0 w.used! d.placed@ w.placed! mdepth @ w.depth!
        bw-new w.labs.addr BW_LABELS 8 * copy-bytes
        bw-shown w.shown.addr BW_LABELS 8 * copy-bytes
    end
end

# The token, a word that goes on with the innermost block after a condition (an elif's `if`),
# opens a block of its own: it is out of an expansion in that condition that has its `end` too
# (`elif path file_size ?ret 0 > if`).
[*] -> [* | bool]
word bw-own?
    bw-top let w:WordFrame in
        w 0 == if 0 ret end
        w.def@ BlockWord.then@ 0 == mdepth @ w.depth@ <= or if 0 ret end
    end
    bw-tok 0 == if 0 ret end
    mdepth @ 1 0 0 lex-keep let depth blocks chained own st in
        while blocks 0 > do
            token
            tok-len @ 0 == mdepth @ depth < or if break end
            tok-role match
                [ROLE_CLOSES] => -1 blocks+! blocks 0 == own!
                [ROLE_CHAIN] => 1 chained!
                [ROLE_CHAINIF] => chained if 0 chained! else 1 blocks+! end
                [ROLE_OPENS] => 1 blocks+!
                [_] =>
            end
        end
        st lex-back
        own
    end
end

# The token is a block word: run (1), else nothing (0).
[*] -> [* | bool]
word block-word?
    bw-bit @ tok @ tok-len @ bw-bit-of band 0 == if 0 ret end
    tok @ tok-len @ bw-top-type bw-find dup 0 == if
        drop
        tok @ tok-len @ bw-named not if 0 ret end
        bw-wrong
    end
    dup BlockWord.after@ and-if bw-own? end if drop bw-tok end
    let d:BlockWord in
        # (its clauses: see clause-word?)
        d.clauses@ if 0 ret end
        d.after@ if d.after@ str-text bw-opener in-list-check end
        # (its line, for a debugger and the coverage: a word going on with a block has none
        # of its own but for the coverage of an if's branches)
        d.after@ 0 != d.isif@ not and if opt-cov @ and-if d.after@ str-text "if" s= end else opt-annot @ opt-debug @ or opt-cov @ or end if
            annotate-here
        end
        cd-on @ and-if d.after@ 0 == d.isif@ or end if ct-target @ if cd-point else cd-token end end
        d.later@ d.leave@ or if d bw-leave-check end
        d.later@ if d.name@ str-text dfr-site 1 ret end
        # (an if on an else's line: a block of its own, which the error of
        # an end too few names)
        d.isif@ and-if ct-target @ not ctl-n @ ctl-base @ > and end and-if
            ctl-fr ctl-n @ 1 - BlockFrame.[] let f:BlockFrame in
                f.w.addr WordFrame.def@ dup if BlockWord.iselse@ end f.given@ tok-line @ == and elif-hint @ 0 == and
            end
        end if
            elif-hint tok-line @ ! elif-hint-col tok-column !
        end
        d.isfor@ if for-name fnm-n! fnm-at! end
        # (its defers' code has blocks of its own: before the labels)
        d.after@ if bw-top else 0 end let w:WordFrame in
            w if w bw-take end
            d w bw-labels
        end
        d.binds@ if d bw-bind not if 1 ret end end
        d.leave@ if d bw-push d 0 d.nstart@ bw-ops d.leave@ dfr-leave-add 1 ret end
        d 0 d.nstart@ bw-ops
        d.opens@ if d bw-push end
        1
    end
end

# The name is a block word's.
[*, addr:ptr | n:int] -> [* | bool]
word block-word-name? 2dup bw-bit-of bw-bit @ band if bw-named else 2drop 0 end end

# Whether a definition has the name.
[*, addr:ptr | n:int] -> [* | bool]
word bw-named
    let a n in
        bw-n @ for i in bw-tab@ i BlockWord.[] BlockWord.name@ str-text a n s= if 1 ret end end
        0
    end
end

# The definition of the token's word that opens a block or is for later (0: none).
[*] -> [* | word:BlockWord|0]
word bw-tok
    bw-bit @ tok @ tok-len @ bw-bit-of band 0 == if 0 ret end
    bw-n @ for i in
        bw-tab@ bw-n @ i - 1 - BlockWord.[] let d:BlockWord in
            d.after@ 0 == and-if d.name@ str-text tok @ tok-len @ s= end if d ret end
        end
    end
    0
end

# The token opens a block of clauses (`match`).
[*] -> [* | bool]
word clause-word? bw-tok dup if BlockWord.clauses@ end end

# What the token does with blocks (ROLE_OPENS, ...).
[*] -> [* | role:int]
word tok-role tok @ tok-len @ role-of end

# The same of the text.
[*, addr:ptr | n:int] -> [* | role:int]
word role-of
    dup 0 == if 2drop ROLE_NONE ret end
    2dup bw-bit-of bw-bit @ band if 2dup bw-role-of dup if nip nip ret end drop end
    let a n in
        a n "end" s= if ROLE_CLOSES ret end
        # (one a library registered: ct-parser-register-block-opener)
        a n bo-bit bo-mask @ band if a n bo-find 0 >= else 0 end
    end
end

# The block words' part of it.
[*, addr:ptr | n:int] -> [* | role:int]
word bw-role-of
    ROLE_NONE let a n role in
        bw-n @ for i in
            bw-tab@ i BlockWord.[] let d:BlockWord in
                d.name@ str-text a n s= if
                    d.after@ 0 == if role ROLE_NONE == if ROLE_OPENS role! end
                    elif d.then@ 0 != if ROLE_CHAIN role!
                    elif d.opens@ 0 == if ROLE_CLOSES role!
                    elif role ROLE_NONE == if ROLE_GOES_ON role! end
                elif d.after@ 0 != and-if d.then@ dup if str-text a n s= end end if ROLE_CHAINIF role! end
            end
        end
        role
    end
end

# The word whose block the name closes (`begin` for `again`).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word bw-of-closer
    let a n in
        bw-n @ for i in
            bw-tab@ i BlockWord.[] let d:BlockWord in
                d.name@ str-text a n s= and-if d.after@ end if d.after@ str-text bw-opener ret end
            end
        end
        a n
    end
end

# The name is the word some block waits for before it is whole: `do` (not `else`, nor an
# `elif`'s `if`).
[*, addr:ptr | n:int] -> [* | bool]
word bw-awaited?
    let a n in
        bw-n @ for i in
            bw-tab@ i BlockWord.[] let d:BlockWord in
                d.after@ 0 == and-if d.then@ dup if str-text a n s= end end if 1 ret end
            end
        end
        0
    end
end

# The language has the word (not the program).
[*, addr:ptr | n:int] -> [* | bool]
word bw-language?
    2dup bw-bit-of bw-bit @ band 0 == if 2drop 0 ret end
    let a n in
        bw-n @ bw-own @ min for i in bw-tab@ i BlockWord.[] BlockWord.name@ str-text a n s= if 1 ret end end
        0
    end
end

# LINE:COLUMN of the innermost block, a block word's.
[*] -> [*, line:int | col:int]
word bw-place
    ct-target @ if cgf cgf-n @ 1 - CtFrame.[] let f:CtFrame in f.line@ f.col@ end
    else ctl-fr ctl-n @ 1 - BlockFrame.[] let f:BlockFrame in f.line@ f.col@ end end
end

# What is told when a block's keyword comes after an elif without its if.
[*] -> [*, addr:ptr | n:int]
word elif-frame-error
    ct-tb-n @ bw-place let s l c in
        "[parser-control-mismatch] 'elif' at " tb-append l tb-dec ":" tb-append c tb-dec
        " has no 'if' before this '" tb-append tok @ tok-len @ tb-append "': write 'elif <condition> if <body>'" tb-append
        s tb-take str-text
    end
end

# A break or a continue of a loop block word's, the i-th open block's, in the program.
[*, i:int | break?:bool] -> [*]
word bw-leave-asm
    let i b in
        ctl-fr i BlockFrame.[] let f:BlockFrame in
            f.w.addr let w:WordFrame in
                w.def@ let d:BlockWord in
                    w.labs.addr b if d.brk@ else d.cont@ end 8 * + @ let l in
                        i dsc-over b if 4 else 5 end dfr-leave
                        wdepth @ f.withs@ - lg-leaves
                        d.isfor@ if
                            w.used@ b if 2 else 1 end band 0 == if l b if 10 else 11 end pv-name end
                            w.used@ b if 2 else 1 end bor w.used!
                            b if 15 lg-op0 end
                        end
                        5 l lg-lab
                        wdepth @ f.withs@ - unwind
                        # (out of a for loop: its counter dropped, then the jump past its end)
                        d.isfor@ b and rc-st? and if 13 0 0 rc-put li-rd li-rd @ 1 - ! end
                        l jump
                    end
                end
            end
        end
    end
end

# The same in compile-time code.
[*, i:int | break?:bool] -> [*]
word bw-leave-ct
    let i b in
        cgf i CtFrame.[] let f:CtFrame in
            f.w.addr let w:WordFrame in
                w.def@ let d:BlockWord in
                    b if d.brk@ else d.cont@ end 8 * let at in
                        w.labs.addr at + @ -1 == if
                            d.names.addr at + @ bw-label-new w.shown.addr at + swap ! w.labs.addr at + swap !
                        end
                        d.isfor@ b and if 15 ct-builtin-op end
                        "jump" d.names.addr at + @ bw-kind w.shown.addr at + @ pv-cop-lab
                        5 w.labs.addr at + @ cg-jump-to
                    end
                end
            end
        end
    end
end

global bw-popped            # the blocks of block words compile-time code took off compile-time code's

# The innermost block, a block word's, as compile-time code sees it.
[*] -> [* | map:CtMap]
word bw-map
    ct-target @ not if ctl-n @ 1 - builtin-frame ret end
    map-make bw-place let m l c in
        m "type" 1 bw-top-type ct-str map-sput
        m "line" 0 l map-sput
        m "column" 0 c map-sput
        m
    end
end

# (fails) the token goes on with a block that is not the innermost.
[*] -> [*]
word bw-wrong
    ct-tb-n @ let s in
        bw-n @ for i in
            bw-tab@ i BlockWord.[] let d:BlockWord in
                d.name@ str-text tok= if
                    d.after@ str-text bw-opener in-list-check
                    "'" tb-append d.after@ str-text bw-opener tb-append "'" tb-append
                    s tb-take str-text let wa wn in
                        bw-top-type "elif" s= if elif-frame-error
                        elif ct-target @ if wa wn ctb-control-error-text else wa wn control-error-text end
                        ct-target @ if fail-here else fail-tok end
                    end
                end
            end
        end
    end
end noreturn

# The `end` read closes the innermost block, a block word's: done (1), or it is not one (0).
[*] -> [* | bool]
word bw-end?
    bw-top let w:WordFrame in
        w 0 == if 0 ret end
        w.def@ let d:BlockWord in
            d.then@ if d bw-unfinished end
            w bw-take
            w.labs.addr bw-new BW_LABELS 8 * copy-bytes
            w.shown.addr bw-shown BW_LABELS 8 * copy-bytes
            d d.nstart@ d.nend@ bw-ops
            # (coverage: an if's end after its label, which a jump reaches)
            d.kind@ 1 == ct-target @ not and if cov-here end
        end
        1
    end
end

# (fails) an `end` where the block wants another word first.
[* | word:BlockWord] -> [*]
word bw-unfinished
    # (a word that ends a block elsewhere, `repeat`: that is the error)
    ct-target @ not if hab-end-fail end
    ct-tb-n @ let d:BlockWord s in
        ct-target @ if ctb-note end
        d.type@ str-text let a n in
            a n "while_open" s= if
                "[parser-control-mismatch] 'while' loop has no 'do': write 'while <condition> do <body> end'"
            elif a n "begin" s= if "[parser-control-mismatch] 'begin' loops close with 'again', not 'end'"
            elif a n "elif" s= if elif-frame-error
            else
                "[parser-control-mismatch] '" tb-append d.name@ str-text tb-append "' without its '" tb-append
                d.then@ str-text tb-append "' before this 'end'" tb-append s tb-take str-text
            end
        end
        ct-target @ if fail-here else fail-tok end
    end
end noreturn

# (fails) an error in a block word's definition, at its token.
[*, msg:ptr | msg-n:int] -> [*]
word bw-fail
    ct-tb-n @ let a n s in
        "[ct-argument-invalid] ct-block-define: " tb-append a n tb-append s tb-take str-text
    end
    tok-at dg-col swap ! dg-line swap ! dg-len tok @ tok-len @ cp-count !
    0 0 file@ tok-line @ fail-at
end noreturn

# A label of the name in the definition (made when it has none); its place.
[*, word:BlockWord, addr:ptr | n:int] -> [* | i:int]
word bw-slot
    -1 let d:BlockWord a n id in
        bw-names-n @ for i in
            bw-names@ i Text.[] let t:Text in t.at@ t.len@ a n s= if i id! end end
        end
        id -1 == if
            bw-names-n @ bw-names-cap @ >= if
                bw-names-cap @ 2 * 32 max bw-names-cap!
                bw-names@ if bw-names@ bw-names-cap @ Text.size * hrealloc else bw-names-cap @ Text.size * halloc end bw-names!
            end
            n halloc let p in
                a p n copy-bytes
                bw-names@ bw-names-n @ Text.[] let t:Text in p t.at! n t.len! end
            end
            bw-names-n @ id! 1 bw-names-n+!
        end
        d.nlabs@ for i in d.names.addr i 8 * + @ id == if i ret end end
        d.nlabs@ BW_LABELS >= if "more than 8 labels" bw-fail end
        id d.names.addr d.nlabs@ 8 * + swap !
        d.nlabs@ 1 d.nlabs+!
    end
end

# The next token, a part of a definition.
[*] -> [*]
word bw-token
    token
    tok-len @ 0 == if "a block word's definition has no closing ';'" bw-fail end
end

[* | word:BlockWord] -> [* | i:int]
word bw-label-tok bw-token tok @ tok-len @ bw-slot end

# The operation the token starts read, as the definition's next.
[* | word:BlockWord] -> [*]
word bw-op-tok
    let d:BlockWord in
        "label" tok= if BO_LABEL elif "jump" tok= if BO_JUMP elif "branch_zero" tok= if BO_BRANCH
        elif "for_begin" tok= if BO_FOR elif "for_end" tok= if BO_FOREND
        elif "word" tok= if BO_WORD
        else
            ct-tb-n @ let m in
                "'" tb-append tok @ tok-len @ tb-append "' is no operation (label, jump, branch_zero, for_begin, for_end, word): is a ';' missing before it?" tb-append
                m tb-take str-text bw-fail
            end
        end
        let op in
            d.nstart@ d.nend@ + BW_OPS >= if "more than 12 operations" bw-fail end
            d.ops.addr d.nstart@ d.nend@ + BlockOp.[] let o:BlockOp in
                op o.op! 0 o.b!
                op BO_WORD == if
                    bw-token tok @ tok-len @ ct-str as int o.a! ret
                end
                d bw-label-tok o.a!
                op BO_FOR >= if d bw-label-tok o.b! end
                op BO_LABEL == if
                    1 o.a@ shl d.places@ bor d.places!
                    bw-part @ 0 == if 1 o.a@ shl d.placed@ bor d.placed! end
                end
            end
            op BO_FOR == if 1 d.isfor! end
        end
    end
end

# A BlockWord of another definition's place or a new one.
[*] -> [* | word:BlockWord]
word bw-new-word
    bw-n @ bw-cap @ >= if
        bw-cap @ 2 * 16 max let cap in
            # (the frames open point at their definitions: these stay)
            cap BlockWord.size * halloc let p in
                bw-tab@ if bw-tab@ p bw-n @ BlockWord.size * copy-bytes end
                p bw-tab!
            end
            cap bw-cap!
        end
    end
    bw-tab@ bw-n @ BlockWord.[] dup BlockWord.size 0 fill-bytes
end

# ct-block-define: the definition after it in the text, to its `;`.
[*] -> [*]
word b-block-define
    bw-new-word 0 let d:BlockWord part in
        0 bw-part! bw-token tok @ tok-len @ ct-str d.name! d.name@ d.type! -1 d.cont! -1 d.brk!
        begin
            bw-token
            ";" tok= if break end
            "=>" tok= if 1 part! 1 bw-part! 1 d.opens! continue end
            part 0 == d.nstart@ 0 == and if
                "after" tok= if bw-token tok @ tok-len @ ct-str d.after! continue end
                "as" tok= if bw-token tok @ tok-len @ ct-str d.type! continue end
                "then" tok= if bw-token tok @ tok-len @ ct-str d.then! 1 d.opens! continue end
                "with" tok= if d bw-label-tok drop continue end
                "names" tok= if 1 d.binds! 1 d.opens! continue end
                "scope" tok= if 1 d.scoped! 1 d.opens! continue end
                "leave" tok= if bw-token tok @ tok-len @ ct-str d.leave! 1 d.scoped! 1 d.opens! continue end
                "later" tok= if 1 d.later! continue end
                "clauses" tok= if 1 d.clauses! 1 d.opens! continue end
                "loop" tok= if 1 d.loop! d bw-label-tok d.cont! d bw-label-tok d.brk! continue end
            end
            d bw-op-tok
            part if 1 d.nend+! else 1 d.nstart+! end
        again
        # (a defer in the block it opens is that block's, or in the one that goes on with it)
        d.loop@ d.scoped@ or if
            1 d.scope_in!
            d.after@ if bw-n @ for i in bw-tab@ i BlockWord.[] let o:BlockWord in o.type@ str-text d.after@ str-text s= if 1 o.scope_in! end end end end
        end
        d.type@ str-text "begin" s= if 3 elif d.loop@ d.then@ 0 != or if 2 else 1 end d.kind!
        d.name@ str-text "if" s= d.isif! d.name@ str-text "else" s= d.iselse!
        d bw-order
        d.later@ bw-n @ bw-own @ >= and if 1 bw-later! end
        # (the scans ahead for an `end` count its blocks)
        bw-n @ bw-own @ >= if
            d.after@ 0 == if d.opens@ d.later@ or if d.name@ str-text bo-add end
            elif d.then@ 0 != d.opens@ 0 == or if d.name@ str-text bo-bit bo-mask @ bor bo-mask! end
        end
        1 bw-n+!
        bw-bit @ d.name@ str-text bw-bit-of bor bw-bit!
    end
end

# The order its labels are numbered in: the first operation's first, a loop's, the others.
[* | word:BlockWord] -> [*]
word bw-order
    let d:BlockWord in
        0 0 let first n in
            d.nstart@ for i in
                d.ops.addr i BlockOp.[] let o:BlockOp in o.op@ BO_WORD != if o.a@ first! break end end
            end
            3 for part in
                d.nlabs@ for i in
                    i first == if 0 elif i d.cont@ == i d.brk@ == or if 1 else 2 end part == if
                        d.order.addr n 8 * + i ! 1 n+!
                    end
                end
            end
        end
    end
end

embed BLOCKS "../stdlib/core/blocks.sl"
embed MODIFIERS "core/marks.sl"

global bw-loading           # the language's own are being read

# The language's own read from the library's text, before a program is.
[*] -> [*]
word bw-load
    bw-n @ if ret end
    # (made here: in a failed eval's memory it would go with that)
    "word" ct-str bw-word!
    1000 bw-own! 1 bw-loading!
    BLOCKS bw-read MODIFIERS bw-read
    bw-n @ bw-own! 0 bw-loading!
end

# The block words and modifiers a text defines.
[*, a:ptr | n:int] -> [*]
word bw-read
    lex-keep let a n st in
        cur a ! src-end a n + ! lineno 1 ! mfloor mdepth @ !
        begin
            token
            tok-len @ 0 == if break end
            "block-word" tok= if b-block-define elif "modifier-word" tok= if b-modifier-word end
        again
        st lex-back
    end
end
