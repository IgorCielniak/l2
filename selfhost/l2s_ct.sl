# Of l2s.sl, the compiler, which imports this file in its place: compile-time code: its
# values, its machine code, match.

# ---- Compile-time code ------------------------------------------------------
#
# The words marked immediate or compile-only and the macros whose bodies
# are code run in the compiler, in its compile-time VM.  A body is compiled to
# operations the first time it runs (two cells each: the operation and its
# argument, see ct-run), and they are run here.  A value is two cells too, its
# kind and its payload:
#
#   0 an integer
#   1 a string: the address of its record (length, bytes, a NUL)
#   2 a list: length, capacity, the address of its values
#   3 a token: its lexeme's record, its line, its file
#   4 Syntax: the record of its text (emit reads it as the text of a macro
#     expansion is read)
#   5 a source cursor: its text's record, position (in code points), the
#     byte there, its path's record
#   6 the address of a local's value
#   7 nil
#
# A word's place in the source, for code run at compile time, is its
# entry's ct (CtBody).

[*] -> [* | p:ptr:rax]
inline :asm ct-free { lea rax, [rel l2s_vars + 0x238] } ;      # compile-time memory's next byte
[*] -> [* | p:ptr:rax]
inline :asm ct-sp { lea rax, [rel l2s_vars + 0x240] } ;        # the data stack (its next value),
[*] -> [* | p:ptr:rax]
inline :asm ct-floor { lea rax, [rel l2s_vars + 0x248] } ;     # the bottom the code running sees,
[*] -> [* | p:ptr:rax]
inline :asm ct-rp { lea rax, [rel l2s_vars + 0x250] } ;        # the return stack and the locals'
[*] -> [* | p:ptr:rax]
inline :asm ct-lp { lea rax, [rel l2s_vars + 0x258] } ;        # frames
[*] -> [* | p:ptr:rax]
inline :asm cg-base { lea rax, [rel l2s_vars + 0x260] } ;      # the body being compiled: its
[*] -> [* | p:ptr:rax]
inline :asm cg-n { lea rax, [rel l2s_vars + 0x268] } ;         # operations and their number,
[*] -> [* | p:ptr:rax]
inline :asm cg-nloc { lea rax, [rel l2s_vars + 0x270] } ;      # its locals' names and the first of
[*] -> [* | p:ptr:rax]
inline :asm cg-locfloor { lea rax, [rel l2s_vars + 0x278] } ;  # them it sees, the cells of its
[*] -> [* | p:ptr:rax]
inline :asm cg-slots { lea rax, [rel l2s_vars + 0x280] } ;     # frame and the ones taken, a
[*] -> [* | p:ptr:rax]
inline :asm cg-slot { lea rax, [rel l2s_vars + 0x288] } ;      # macro's parameters (0: none),
[*] -> [* | p:ptr:rax]
inline :asm cg-params { lea rax, [rel l2s_vars + 0x290] } ;
[*] -> [* | p:ptr:rax]
inline :asm cg-else { lea rax, [rel l2s_vars + 0x298] } ;      # the line of the else whose block
                                        # is read (-1: none),
[*] -> [* | p:ptr:rax]
inline :asm cg-loop { lea rax, [rel l2s_vars + 0x2a0] } ;      # the innermost loop (0 none, 1
[*] -> [* | p:ptr:rax]
inline :asm cg-cont { lea rax, [rel l2s_vars + 0x2a8] } ;      # while or begin, 2 for), where its
[*] -> [* | p:ptr:rax]
inline :asm cg-nfix { lea rax, [rel l2s_vars + 0x2b0] } ;      # continue goes and its breaks
[*] -> [* | p:ptr:rax]
inline :asm cg-fixfloor { lea rax, [rel l2s_vars + 0x2b8] } ;
[*] -> [* | p:ptr:rax]
inline :asm cg-nsegs { lea rax, [rel l2s_vars + 0x2c0] } ;     # a quotation's parts
[*] -> [* | p:ptr:rax]
inline :asm ct-args { lea rax, [rel l2s_vars + 0x2c8] } ;      # the running macro's arguments
[*] -> [* | p:ptr:rax]
inline :asm ct-eb-n { lea rax, [rel l2s_vars + 0x2d0] } ;      # the text emitted, not read yet,
[*] -> [* | p:ptr:rax]
inline :asm ct-tb-n { lea rax, [rel l2s_vars + 0x2d8] } ;      # text being made, and the lines
[*] -> [* | p:ptr:rax]
inline :asm ct-data-n { lea rax, [rel l2s_vars + 0x2e0] } ;    # for the output's data and bss
[*] -> [* | p:ptr:rax]
inline :asm ct-bss-n { lea rax, [rel l2s_vars + 0x2e8] } ;
[*] -> [* | p:ptr:rax]
inline :asm ct-gensym { lea rax, [rel l2s_vars + 0x2f0] } ;    # gensym's count
[*] -> [* | p:ptr:rax]
inline :asm ct-eb-base { lea rax, [rel l2s_vars + 0x2f8] } ;   # where the running word's emitted
                                        # text starts

[*] -> [* | p:ptr:rax]
inline :asm ct-heap { mov rax, [rel l2s_vars + 0x3118] } ;      # values (256 MiB)
[*] -> [* | p:ptr:rax]
inline :asm ct-stack { mov rax, [rel l2s_vars + 0x3120] } ;
[*] -> [* | p:ptr:rax]
inline :asm ct-rstack { mov rax, [rel l2s_vars + 0x3128] } ;
[*] -> [* | p:ptr:rax]
inline :asm ct-lstack { mov rax, [rel l2s_vars + 0x3130] } ;
[*] -> [* | p:ptr:rax]
inline :asm cg-tmp { mov rax, [rel l2s_vars + 0x3138] } ;       # bodies being compiled
[*] -> [* | p:ptr:rax]
inline :asm cg-locs { mov rax, [rel l2s_vars + 0x3140] } ;      # locals: name, length, cell
[*] -> [* | p:ptr:rax]
inline :asm cg-fixes { mov rax, [rel l2s_vars + 0x3148] } ;     # breaks to patch
[*] -> [* | p:ptr:rax]
inline :asm cg-segs { mov rax, [rel l2s_vars + 0x3150] } ;      # quotations' parts: kind, value
[*] -> [* | p:ptr:rax]
inline :asm ct-eb { mov rax, [rel l2s_vars + 0x3178] } ;
[*] -> [* | p:ptr:rax]
inline :asm ct-tb { mov rax, [rel l2s_vars + 0x3180] } ;
[*] -> [* | p:ptr:rax]
inline :asm ct-data { mov rax, [rel l2s_vars + 0x3188] } ;
[*] -> [* | p:ptr:rax]
inline :asm ct-bss { mov rax, [rel l2s_vars + 0x3190] } ;

[*] -> [*]
word ct-init
    ct-free ct-heap !
    ct-sp ct-stack ! ct-floor ct-stack !
    ct-rp ct-rstack ! ct-lp ct-lstack !
    # (held: the VM runs; see ct-native-stub)
    ctx-lock-cell 1 ! ctx-entry-fn &ctx-enter !
    cg-base cg-tmp !
    cg-else -1 !
end

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
# n bytes of compile-time memory (kept).
[* | n:int] -> [* | addr:ptr]
word ct-alloc
    ct-free @ swap
    7 + -8 band ct-free @ + ct-free swap !
    ct-mend @ if ct-free @ ct-mend @ > if ct-memory-hit end end
end noinline

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
[*, addr:ptr, n:int | byte:int] -> [*]
word fill-bytes
    # (rep stosb, through the stdlib's memset_bytes; no count, no bytes)
    over 0 > if memset_bytes else drop 2drop end
end noinline

# The compile-time memory from addr on free again, zeros as before (records
# made in it later leave out what is 0).
[* | addr:ptr] -> [*]
word ct-give-back
    dup dup ct-free @ swap - 0 fill-bytes
    ct-free swap !
end

# n bytes copied from src to dst (rep movsb, through the stdlib's memmove).
[*, src:ptr, dst:ptr | n:int] -> [*]
word copy-bytes >r swap r> memmove end

# A string's record.
[*, addr:ptr | n:int] -> [* | rec:StrRec]
word ct-str
    let a n in
        n 9 + ct-alloc
        dup n !
        a over StrRec.size + n copy-bytes
        dup StrRec.size + n + 0 u8!
    end
end

[* | rec:StrRec] -> [*, addr:ptr | n:int]
word str-text dup StrRec.size + swap StrRec.len@ end

[* | value:Value] -> [*, kind:int | payload:any]
inline word val@ dup Value.kind@ swap Value.payload@ end

[*, value:Value, kind:int | payload:any] -> [*]
word val-put
    let a:Value k v in
        k a.kind!
        v a.payload!
    end
end

# ---- Compile-time values

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
[*, kind:int | payload:any] -> [*]
word cpush
    ct-sp @ ct-rstack >= if
        "compile-time stack overflow" fail-tok
    end
    ct-sp @ rot rot val-put
    ct-sp ct-sp @ Value.size + !
end noinline

[*] -> [*, kind:int | payload:any]
word cpop
    ct-sp @ 16 -
    dup ct-floor @ < if
        # (in a word native code called: the native stack goes on below)
        1 ct-reach if drop ct-sp @ 16 - else underflow end
    end
    ct-sp over !
    val@
end

[* | any] -> [*]
word cpush-int 0 swap cpush end

# The value popped is not of the kind k (an integer popped, else "WORD expects
# ..., got KIND").
[*, kind:int, payload:any | k:int] -> [*]
word ct-kind-error
    ct-tb-n @
    let gk gv k s in
        k 0 == if
            # (the message has the value's type and repr, by Python's names)
            "[ct-argument-type] expected integer on compile-time stack, got " tb-append gk py-type tb-append
            ": " tb-append gk gv py-repr
        elif k 5 == if
            "[source-cursor-invalid-argument] " tb-append tb-top-frame ": expected a source cursor, got " tb-append
            gk kind-text tb-append
        else
            k 11 == if "[definition-argument-type] " else "[ct-argument-type] " end tb-append
            tb-top-frame " expects " tb-append
            k match
                [1] => "a string" [2] => "a list" [3] => "a token" [4] => "Syntax" [5] => "a source cursor"
                [8] => "a map" [9] => "a RewriteHandle" [10] => "a TokenHookHandle"
                [11] => "a DefinitionHandle"
                [_] => "another kind of value"
            end
            tb-append ", got " tb-append gk kind-text tb-append
        end
        s tb-take str-text fail
    end
end

# The top value, of kind k.
[* | k:int] -> [* | payload:any]
word cpop-kind
    let k in
        cpop
        let gk gv in
            gk k != if
                gk gv k ct-kind-error
            end
            gv
        end
    end
end

[*] -> [* | any]
word cpop-int 0 cpop-kind end

# An integer popped; another value an error: the text, then ", got "
# and the value's kind (repr: the value as Python's repr shows it).
[*, text-addr:ptr, text-n:int | repr:int] -> [* | value:any]
word cpop-int-as
    let ta tn rp in
        cpop
        let k v in
            k 0 != if
                k v ta tn rp type-fail
            end
            v
        end
    end
end

# The error of a value of the wrong kind: the text, then ", got " and the
# value's kind (repr: the value as Python's repr shows it).
[*, kind:int, payload:any, text-addr:ptr, text-n:int | repr:int] -> [*]
word type-fail
    ct-tb-n @
    let k v ta tn rp s in
        ta tn tb-append ", got " tb-append
        rp if k v py-repr else k kind-text tb-append end
        s tb-take str-text fail-tok
    end
end

# A string popped; another value an error: the text, then ", got " and
# its kind.
[*, text-addr:ptr | text-n:int] -> [* | str:any]
word cpop-str-as
    let ta tn in
        cpop
        let k v in
            k 1 != if
                k v ta tn 0 type-fail
            end
            v
        end
    end
end

# The top value as a condition (nil false, other values true).
[*] -> [* | bool]
word cpop-flag
    cpop swap
    let v k in
        k 0 == if
            v 0 != ret
        end
        k 7 !=
    end
end

# The top value as a branch's condition: an integer (another value an error,
# at the branch's place: loc, 0 none).
[* | loc:int] -> [* | bool]
word cpop-cond
    cpop swap
    let loc v k in
        k 0 != if
            loc if ct-op-loc loc ! end
            "[ct-control-flow-invalid] branch expects integer or boolean condition" fail
        end
        v 0 !=
    end
end

# The value i places below the top (0: the top).
[* | i:int] -> [* | addr:ptr]
word cslot
    dup 1 + Value.size * ct-sp @ swap -
    dup ct-floor @ < if
        # (in a word native code called: the native stack goes on below)
        over 1 + ct-reach if drop 1 + Value.size * ct-sp @ swap - ret end
        underflow
    end
    nip
end

# Compile-time code popped more than the stack holds (the message: a stack
# built-in's or an :asm word's need, else the compile-time stack's underflow).
[*] -> [*]
word underflow
    ct-tb-n @
    let s in
        "stack underflow in '" tb-append tb-top-frame "': " tb-append
        cs-n @ 0 > and-if cs-n @ 1 - 8 * ct-cstack + @ 0x4000000000000000 band end if
            cs-n @ 1 - 8 * ct-cstack + @ 0x3fffffffffffffff band ct-locs swap CtPlace.[] dup CtPlace.tok@ swap CtPlace.tok_len@
            let a n in
                a n stack-need
                # (a word the stdlib gives as :asm: the cells its body reads,
                # checked before it runs)
                dup 0 < if
                    drop a n find-name
                    dup if dup Entry.asmtext@ if asm-need else drop 0 end end
                    dup bi-depth @ <= if drop -1 end
                end
                dup 0 >= if
                    "needs " tb-append tb-dec " value(s), has " tb-append bi-depth @ tb-dec
                    s tb-take str-text fail
                end
                drop
            end
        end
        ct-tb-n s !
        "[ct-stack-underflow] compile-time stack underflow" fail
    end
end

# The values a stack built-in takes (-1: not one).
[*, addr:ptr | n:int] -> [* | in:int]
word stack-need
    let a n in
        a n "dup" s= a n "drop" s= or a n "not" s= or a n "neg" s= or
        a n "@" s= or a n "@8" s= or a n "@16" s= or a n "@32" s= or if
            1 ret
        end
        a n "rot" s= a n "-rot" s= or if
            3 ret
        end
        a n "swap" s= a n "over" s= or a n "nip" s= or a n "tuck" s= or
        a n "2dup" s= or a n "2drop" s= or
        a n "+" s= or a n "-" s= or a n "*" s= or a n "/" s= or a n "mod" s= or
        a n "=" s= or a n "!=" s= or a n "<" s= or a n ">" s= or a n "<=" s= or
        a n ">=" s= or a n "and" s= or a n "or" s= or a n "xor" s= or a n "shl" s= or
        a n "shr" s= or a n "!" s= or a n "!8" s= or a n "!16" s= or a n "!32" s= or if
            2 ret
        end
        -1
    end
end

# The value as Python's repr shows it (for messages).
[*, kind:int | payload:any] -> [*]
word py-repr
    let k v in
        k 7 == if "None" tb-append ret end
        k 0 == if v tb-dec ret end
        k 1 == if
            v str-text tb-py-str ret
        end
        k 2 == if
            "[" tb-append
            0
            let i in
                while i v @ < do
                    i 0 > if ", " tb-append end
                    v CtList.items@ i Value.[] val@ py-repr
                    1 i+!
                end
            end
            "]" tb-append ret
        end
        k 3 == if
            "Token(" tb-append v TokenValue.text@ str-text tb-py-str '@' tb-byte v TokenValue.line@ tb-dec
            ':' tb-byte v TokenValue.col@ 1 - tb-dec ')' tb-byte ret
        end
        k 4 == if
            '`' tb-byte
            v syntax-tokens 0
            let l i in
                while i l @ < do
                    i 0 > if 32 tb-byte end
                    l i list-at val@ lexeme-of tb-append
                    1 i+!
                end
            end
            '`' tb-byte ret
        end
        k 9 == if "<RewriteHandle " tb-append v tb-dec '>' tb-byte ret end
        k 10 == if "<TokenHookHandle " tb-append v tb-dec '>' tb-byte ret end
        k 11 == if "<DefinitionHandle " tb-append v def-handle-id tb-dec '>' tb-byte ret end
        k 8 == if
            "{" tb-append
            0
            let i in
                while i v @ @ < do
                    i 0 > if ", " tb-append end
                    v @ i list-at val@ py-repr ": " tb-append
                    v CtMap.vals@ i list-at val@ py-repr
                    1 i+!
                end
            end
            "}" tb-append ret
        end
        k kind-text tb-append
    end
end

# The kind's Python type name (type(value).__name__), which messages use.
[* | kind:int] -> [*, addr:ptr | n:int]
word py-type
    match
        [0] => "int" [1] => "str" [2] => "list" [3] => "Token" [4] => "Syntax" [7] => "NoneType"
        [8] => "dict" [9] => "RewriteHandle" [10] => "TokenHookHandle" [11] => "DefinitionHandle"
        [_] => "object"
    end
end

# The name of the innermost word or built-in running at compile time.
[*] -> [*]
word tb-top-frame
    cs-n @ 0 == if
        "?" tb-append ret
    end
    cs-n @ 1 - 8 * ct-cstack + @
    dup 0x4000000000000000 band if
        0x3fffffffffffffff band dup if
            ct-locs swap CtPlace.[] dup CtPlace.tok@ swap CtPlace.tok_len@ tb-append
        else
            drop "?" tb-append
        end
    else
        dup Entry.name@ swap Entry.name_len@ tb-append
    end
end

[*, kind:int | payload:any] -> [*]
word rpush
    ct-rp @ rot rot val-put
    ct-rp @ for-count 0 !
    ct-rp ct-rp @ Value.size + !
end

# Beside the return stack's cell at addr: the count a compile-time for began
# with (plus 1; 0: another cell).  1 MiB above the stack, a cell for each two
# of its: every context has its own.
[* | addr:ptr] -> [* | addr:ptr]
word for-count
    ct-rstack - 2 /
    dup 0x50000 >= if
        "the compile-time return stack is too deep" fail-tok
    end
    ct-rstack + 0x100000 +
end

# (fails) the return stack is empty: the word would take a cell from
# under it (the error names the return stack pointer past its top).
[*, word-addr:ptr | word-n:int] -> [*]
word rstack-need
    ct-rp @ ct-rstack <= if
        ct-tb-n @
        let wa wn s in
            "[ct-asm-failed] compile-time asm '" tb-append wa wn tb-append
            "' corrupted return stack pointer" tb-append
            s tb-take str-text fail-tok
        end
    else
        drop drop
    end
end

[*] -> [*, int | any]
word rpop
    ct-rp ct-rp @ 16 - !
    ct-rp @ val@
end

# ---- Text being made (ct-tb, as a stack: a part starts where the text is)

[* | int] -> [*]
word tb-byte
    ct-tb ct-tb-n @ + swap u8!
    ct-tb-n ct-tb-n @ 1 + !
end

[*, addr:ptr | n:int] -> [*]
word tb-append
    let a n in
        a ct-tb ct-tb-n @ + n copy-bytes
        ct-tb-n ct-tb-n @ n + !
    end
end

# The number in decimal, as unsigned below 2^63.
[* | n:int] -> [*]
word tb-udec
    dup 9 > if
        dup 10 / tb-udec
    end
    10 % '0' + tb-byte
end

# The number in decimal, appended.
[* | n:any] -> [*]
word tb-dec
    # (the most negative number has no positive one)
    dup 1 63 shl == if
        drop "-9223372036854775808" tb-append ret
    end
    dup 0 < if
        '-' tb-byte 0 swap -
    end
    tb-udec
end

# The text from start on, as a string record (the text is
# taken back).
[* | start:int] -> [* | rec:StrRec]
word tb-take
    let s in
        ct-tb s + ct-tb-n @ s - ct-str
        ct-tb-n s !
    end
end

# The value's text: an integer in decimal, a string as
# it is, a token's lexeme, Syntax's text, a list's values with spaces.
[*, kind:int | payload:any] -> [*]
word ct-render
    let k v in
        k v ro-note
        k 0 == if
            v tb-dec ret
        end
        k is? [1 | 4] if
            v str-text tb-append ret
        end
        k 3 == if
            v TokenValue.text@ str-text
            # (one that was an escape's, or would not be read back)
            2dup half-quoted? if 1 elif v TokenValue.at@ dup if esc-place end
            if tb-esc else tb-append end
            ret
        end
        k 2 == if
            v CtList.count@ for
                v CtList.count@ r@ - v CtList.items@ swap Value.[] val@ ct-render
                r@ 1 > if
                    32 tb-byte
                end
            end
            ret
        end
        k 7 == if
            ret
        end
        ct-tb-n @
        let s in
            "cannot unquote a " tb-append k kind-text tb-append
            "; use a token, syntax, string, integer, or a list of them" tb-append
            s tb-take str-text fail
        end
    end
end

# ---- Origins of the tokens compile-time code emits
#
# A Syntax is text, not tokens.  The origins of a Syntax's tokens are kept
# beside it (so-get: Origins, by their offset in its text), then of the text
# emitted (eo: offsets in ct-eb) and of the text the parser reads (ao:
# addresses): the place of a definition read from it is its keyword's origin.

[*] -> [* | p:ptr:rax]
inline :asm so-tab { lea rax, [rel l2s_vars + 0xe88] } ;        # Syntax -> its records (OriginSlot)
[*] -> [* | p:ptr:rax]
inline :asm so-ob { lea rax, [rel l2s_vars + 0xe90] } ;         # records being made (a table that grows, as eo-tab, ao-tab and tr-tab)
[*] -> [* | p:ptr:rax]
inline :asm so-obn { lea rax, [rel l2s_vars + 0xe98] } ;
[*] -> [* | p:ptr:rax]
inline :asm eo-tab { lea rax, [rel l2s_vars + 0xea0] } ;        # records of the text emitted
[*] -> [* | p:ptr:rax]
inline :asm eo-n { lea rax, [rel l2s_vars + 0xea8] } ;
[*] -> [* | p:ptr:rax]
inline :asm ao-tab { lea rax, [rel l2s_vars + 0xeb0] } ;        # records of the text read (by address)
[*] -> [* | p:ptr:rax]
inline :asm ao-n { lea rax, [rel l2s_vars + 0xeb8] } ;
[*] -> [* | p:ptr:rax]
inline :asm ao-lo { lea rax, [rel l2s_vars + 0x3928] } ;        # the addresses the records of the text read
[*] -> [* | p:ptr:rax]
inline :asm ao-hi { lea rax, [rel l2s_vars + 0x3930] } ;        # cover, from the lowest to past the highest
[*] -> [* | p:ptr:rax]
inline :asm lh-seen { lea rax, [rel l2s_vars + 0x3938] } ;      # sc-heads-begin's labels seen: each label's
[*] -> [* | p:ptr:rax]
inline :asm lh-cap { lea rax, [rel l2s_vars + 0x3940] } ;       # number of the scan that saw it last (cells,
[*] -> [* | p:ptr:rax]
inline :asm lh-gen { lea rax, [rel l2s_vars + 0x3948] } ;       # how many), the scan's number
[*] -> [* | p:ptr:rax]
inline :asm sl-tab { lea rax, [rel l2s_vars + 0x3950] } ;       # the string literals by their bytes' hash: each
[*] -> [* | p:ptr:rax]
inline :asm sl-cap { lea rax, [rel l2s_vars + 0x3958] } ;       # slot a literal's number plus 1 (0: empty); the
[*] -> [* | p:ptr:rax]
inline :asm sl-used { lea rax, [rel l2s_vars + 0x3960] } ;      # slots, how many are taken
[*] -> [* | p:ptr:rax]
inline :asm wp-tab { lea rax, [rel l2s_vars + 0x3968] } ;       # the entries compile-time code's &name pushed
[*] -> [* | p:ptr:rax]
inline :asm wp-n { lea rax, [rel l2s_vars + 0x3970] } ;         # (call and jmp run them), how
[*] -> [* | p:ptr:rax]
inline :asm wp-cap { lea rax, [rel l2s_vars + 0x3978] } ;       # many, the room
[*] -> [* | p:ptr:rax]
inline :asm opt-given { lea rax, [rel l2s_vars + 0x4400] } ;  # the options given, by name (a list; see note-option)
[*] -> [* | p:ptr:rax]
inline :asm opt-linkf { lea rax, [rel l2s_vars + 0x4408] } ;  # the first link file given (FILE.o, .a, .so), 0 for none
[*] -> [* | p:ptr:rax]
inline :asm opt-olev { lea rax, [rel l2s_vars + 0x4410] } ;   # the last -O given, plus 1 (0: none)
[*] -> [* | p:ptr:rax]
inline :asm ct-rtstr { lea rax, [rel l2s_vars + 0x43f8] } ;    # a string literal pushes its address and length,
                                        # as a program's (the REPL's input)
[*] -> [* | p:ptr:rax]
inline :asm ct-tail { lea rax, [rel l2s_vars + 0x3980] } ;      # a jmp ran its word: the word that jumped ends
[*] -> [* | p:ptr:rax]
inline :asm fx-rok { lea rax, [rel l2s_vars + 0x3988] } ;      # the effect read has an R: effect (fx-read, fx-rdecl)
[*] -> [* | p:ptr:rax]
inline :asm fx-rkn { lea rax, [rel l2s_vars + 0x3990] } ;      # that R: effect is known (not written with ...)
[*] -> [* | p:ptr:rax]
inline :asm fx-rin { lea rax, [rel l2s_vars + 0x3998] } ;      # its inputs: the caller's return stack cells it reaches
[*] -> [* | p:ptr:rax]
inline :asm fx-rout { lea rax, [rel l2s_vars + 0x39a0] } ;      # its outputs
[*] -> [* | p:ptr:rax]
inline :asm rs-net { lea rax, [rel l2s_vars + 0x39a8] } ;      # the word being emitted's R: effect's net, which its returns' check allows
[*] -> [* | p:ptr:rax]
inline :asm rsw-tab { lea rax, [rel l2s_vars + 0x39b0] } ;      # the words emitted with a return stack check: entry, buffer, start, end (32 bytes each)
[*] -> [* | p:ptr:rax]
inline :asm rsw-n { lea rax, [rel l2s_vars + 0x39b8] } ;      # how many
[*] -> [* | p:ptr:rax]
inline :asm rsw-cap { lea rax, [rel l2s_vars + 0x39c0] } ;      # and room for how many
[*] -> [* | p:ptr:rax]
inline :asm fx-rbt { lea rax, [rel l2s_vars + 0x39c8] } ;       # the R: effect counted by the top input (fx-rin, fx-rout the rest)
[*] -> [* | p:ptr:rax]
inline :asm fx-rq { lea rax, [rel l2s_vars + 0x4700] } ;        # the R: effect is `R: ?`: its callers are not checked past it
[*] -> [* | p:ptr:rax]
inline :asm fx-tna { lea rax, [rel l2s_vars + 0x39d0] } ;       # the name of the data stack's top input
[*] -> [* | p:ptr:rax]
inline :asm fx-tnn { lea rax, [rel l2s_vars + 0x39d8] } ;       # (its length)
[*] -> [* | p:ptr:rax]
inline :asm ro-on { lea rax, [rel l2s_vars + 0xec0] } ;         # ct-render records origins: where the text
[*] -> [* | p:ptr:rax]
inline :asm ro-tb { lea rax, [rel l2s_vars + 0xec8] } ;         # being made starts, and where it goes in ct-eb
[*] -> [* | p:ptr:rax]
inline :asm ro-eb { lea rax, [rel l2s_vars + 0xed0] } ;

# The tables made.
[*] -> [*]
word o-init
    so-tab @ if ret end
    so-tab 65536 OriginSlot.size * zero-pages !
    "so-ob" grow-table so-ob swap !
    "eo-tab" grow-table eo-tab swap !
    "ao-tab" grow-table ao-tab swap !
end

[*] -> [* | p:ptr:rax]
inline :asm so-cap { lea rax, [rel l2s_vars + 0x44e0] } ;      # the slots of so-tab (0: 65536)
[*] -> [* | p:ptr:rax]
inline :asm so-used { lea rax, [rel l2s_vars + 0x44e8] } ;     # and how many are taken

# The hash slot of a Syntax (the table grown when half of it is taken).
[* | rec:ptr] -> [* | slot:OriginSlot]
word so-slot
    so-cap @ 0 == if so-cap 65536 ! end
    so-used @ 2 * so-cap @ >= if so-grow end
    so-used so-used @ 1 + !
    3 shr so-cap @ 1 - band
    let h in
        begin
            so-tab @ h OriginSlot.[]
            let sl:OriginSlot in
                sl.key@ 0 == if sl ret end
            end
            h 1 + so-cap @ 1 - band h!
        again
    end
end

# The table twice as big, its entries put in again.
[*] -> [*]
word so-grow
    so-tab @ so-cap @
    let old oc in
        so-cap oc 2 * !
        so-tab so-cap @ OriginSlot.size * zero-pages !
        0
        let i in
            while i oc < do
                old i OriginSlot.[]
                let e:OriginSlot in
                    e.key@ if
                        e.key@ 3 shr so-cap @ 1 - band
                        let h in
                            begin
                                so-tab @ h OriginSlot.[] OriginSlot.key@ 0 == if break end
                                h 1 + so-cap @ 1 - band h!
                            again
                            so-tab @ h OriginSlot.[] dup e.key@ OriginSlot.key! e.origins@ OriginSlot.origins!
                        end
                    end
                end
                1 i+!
            end
        end
        old oc OriginSlot.size * syscall.munmap drop
    end
end

ifdef L2S_LIBRARY
# The records of what is at mark and after it in compile-time memory, given
# back (no record made before them was passed over for one).
[* | mark:ptr] -> [*]
word so-cut
    let mark in
        so-tab @ 0 == if ret end
        so-cap @ for i in
            so-tab @ i OriginSlot.[]
            let e:OriginSlot in
                e.key@ mark >= if 0 e.key! 0 e.origins! so-used so-used @ 1 - ! end
            end
        end
    end
end
endif

# Kept by so-get (keys: a Syntax, a callback's entry).
[*, key:Entry | value:ptr] -> [*]
word so-put
    let k v in
        k so-slot
        let sl:OriginSlot in
            k sl.key! v sl.origins!
        end
    end
end

# records, or 0: a Syntax's origins (records: count, then the records).
[* | rec:ptr] -> [* | records:Origins]
word so-get
    so-tab @ 0 == if drop 0 ret end
    so-cap @ 0 == if so-cap 65536 ! end
    dup 3 shr so-cap @ 1 - band
    let r h in
        begin
            so-tab @ h OriginSlot.[]
            let sl:OriginSlot in
                sl.key@ 0 == if 0 ret end
                sl.key@ r == if sl.origins@ ret end
            end
            h 1 + so-cap @ 1 - band h!
        again
    end
end

# A record made.
[*, off:int, type:int, val:ptr | len:int] -> [*]
word ob-add
    let off ty v ln in
        so-ob @ so-obn @ Origin.[]
        let q:Origin in
            off q.at! ty q.kind! v q.from! ln q.len!
        end
        so-obn so-obn @ 1 + !
    end
end

# The records made from base on, the Syntax's.
[*, rec:StrRec | base:int] -> [*]
word ob-take
    let r b in
        so-obn @ b > if
            so-obn @ b - Origin.size * Origins.items.offset + ct-alloc
            let a:Origins in
                so-obn @ b - a.count!
                so-ob @ b Origin.[] a.items.addr so-obn @ b - Origin.size * copy-bytes
                r so-slot
                let sl:OriginSlot in
                    r sl.key! a sl.origins!
                end
            end
        end
        so-obn b !
    end
end

# A Syntax's records made again, shift bytes on.
[*, records:Origins | shift:int] -> [*]
word ob-copy
    let a:Origins d in
        a if
            a.count@ for
                a.count@ r@ - a.items[]
                let q:Origin in
                    q.at@ d + q.kind@ q.from@ q.len@ ob-add
                end
            end
        end
    end
end

# A record of the text emitted (records past it, of
# text not read, gone).
[*, off:int, type:int, val:ptr | len:int] -> [*]
word eo-add
    let off ty v ln in
        while eo-n @ 0 > and-if eo-tab @ eo-n @ 1 - Origin.[] Origin.at@ off >= end do
            eo-n eo-n @ 1 - !
        end
        eo-tab @ eo-n @ Origin.[]
        let q:Origin in
            off q.at! ty q.kind! v q.from! ln q.len!
        end
        eo-n eo-n @ 1 + !
    end
end

# ct-eb's bytes s to n are read from text: their records by
# address, and those from s on gone (they are in the order of their
# offsets).
[*, s:int, n:int | text:ptr] -> [*]
word eo-read
    let s n text in
        eo-n @
        let i in
            while i 0 > and-if eo-tab @ i 1 - Origin.[] Origin.at@ s >= end do -1 i+! end
            eo-n @ eo-n i !
            let end_ in
                while i end_ < do
                    eo-tab @ i Origin.[]
                    let q:Origin in
                        q.at@ n < if text q.at@ s - + q.kind@ q.from@ q.len@ ao-add end
                    end
                    1 i+!
                end
            end
        end
    end
end

# The records of the text read are found by a hash of the 64 bytes (the
# number of them from 0) an address is in: each bucket is a chain of nodes,
# the newest first.

global ax-heads     # the buckets: each the number of its newest node (0: none)
global ax-cap       # how many, a power of two
global ax-nodes     # the nodes (a table that grows): a record's number, the next node
global ax-n         # the number of the last node

# A record of the text read, the addresses the records cover widened to
# its.
[*, addr:ptr, type:int, val:ptr | len:int] -> [*]
word ao-add
    let at ty v n in
        ao-tab @ ao-n @ Origin.[]
        let q:Origin in at q.at! ty q.kind! v q.from! n q.len! end
        ao-lo @ 0 == at ao-lo @ < or if ao-lo at ! end
        at n 1 max + ao-hi @ > if ao-hi at n 1 max + ! end
    end
    ao-n @ ao-index
    ao-n ao-n @ 1 + !
    ax-n @ ax-cap @ > if ao-reindex end
end

# A node for each 64 bytes the record is in (a token's: where it starts).
[* | i:int] -> [*]
word ao-index
    ax-heads @ 0 == if
        "ax-nodes" grow-table ax-nodes swap !
        4096 ao-buckets
    end
    ao-tab @ over Origin.[]
    let i q:Origin in
        q.at@ 6 shr
        q.kind@ if q.at@ q.len@ 1 max + 1 - 6 shr else dup end
        let c last in
            while c last <= do
                ax-n ax-n @ 1 + !
                c ax-cap @ 1 - band 8 * ax-heads @ +
                ax-nodes @ ax-n @ OriginNode.[]
                let head node:OriginNode in
                    i node.origin! head @ node.next! head ax-n @ !
                end
                1 c+!
            end
        end
    end
end

ifdef L2S_LIBRARY
# The records from the n-th on gone, the newest first: each node of theirs
# is its bucket's first.
[* | n:int] -> [*]
word ao-cut
    let n in
        while ao-n @ n > do
            ao-n ao-n @ 1 - !
            ao-tab @ ao-n @ Origin.[]
            let q:Origin in
                q.at@ 6 shr
                q.kind@ if q.at@ q.len@ 1 max + 1 - 6 shr else dup end
                let first c in
                    while c first >= do
                        c ax-cap @ 1 - band 8 * ax-heads @ + ax-nodes @ ax-n @ OriginNode.[] OriginNode.next@ !
                        ax-n ax-n @ 1 - !
                        -1 c+!
                    end
                end
            end
        end
    end
end
endif

# n empty buckets, no nodes.
[* | n:int] -> [*]
word ao-buckets
    ax-heads @ if ax-heads @ hfree end
    ax-cap swap !
    ax-cap @ 8 * halloc dup ax-cap @ 8 * 0 fill-bytes ax-heads swap !
    ax-n 0 !
end

# Four times the buckets, each record's nodes made again.
[*] -> [*]
word ao-reindex
    ax-cap @ 4 * ao-buckets
    0
    let i in
        while i ao-n @ < do i ao-index 1 i+! end
    end
end

# record, or 0: the record of the text compile-time code emitted that
# the parser reads at that address (a token's at its start, a source's
# text's in it), the newest.
[* | addr:ptr] -> [* | record:Origin|0]
word ao-find
    ao-tab @ 0 == if drop 0 ret end
    # (an address no record covers: none, without a look at any)
    dup ao-lo @ < over ao-hi @ >= or if drop 0 ret end
    dup 6 shr ax-cap @ 1 - band 8 * ax-heads @ + @
    let at node in
        while node do
            ax-nodes @ node OriginNode.[]
            let nd:OriginNode in
                ao-tab @ nd.origin@ Origin.[]
                let q:Origin in
                    q.kind@ if at q.at@ - q.len@ u< else at q.at@ == end if q ret end
                end
                nd.next@ node!
            end
        end
        0
    end
end

# A record ct-render makes (ro-on 1: of the text
# emitted, 2: of a Syntax being made).
[*, off:int, type:int, val:ptr | len:int] -> [*]
word ro-add
    ro-on @ 1 == if eo-add else ob-add end
end

# ct-render's records of a value's tokens.
[*, kind:int | payload:any] -> [*]
word ro-note
    ro-on @ not if 2drop ret end
    ct-tb-n @ ro-tb @ - ro-eb @ +
    let k v at in
        k 3 == if at 0 v 0 ro-add ret end
        k 4 == if
            v so-get
            let a:Origins in
                a if
                    a.count@ for
                        a.count@ r@ - a.items[]
                        let q:Origin in
                            q.at@ at + q.kind@ q.from@ q.len@ ro-add
                        end
                    end
                end
            end
        end
    end
end

# ro-on, ro-tb and ro-eb kept.
[*] -> [*, on:any, tb:any | eb:any]
word ro-save
    ro-on @ ro-tb @ ro-eb @
end

[*, any, any | any] -> [*]
word ro-restore
    ro-eb swap ! ro-tb swap ! ro-on swap !
end

# The value's text, on the text being made (the
# caller takes it back).
[*, kind:int | payload:any] -> [*, addr:ptr | n:int]
word ct-text
    ct-tb-n @
    let k v s in
        k v ct-render
        ct-tb s + ct-tb-n @ s -
    end
end

# ---- Lists

# An empty list with room for that many values.
[* | room:int] -> [* | list:CtList]
word list-sized
    CtList.size ct-alloc
    let n l:CtList in
        0 l.count! n l.room! n Value.size * ct-alloc l.items!
        l
    end
end

[*] -> [* | list:CtList]
word list-make 8 list-sized end

[*, list:CtList, kind:int | payload:any] -> [*]
word list-push
    let l:CtList k v in
        l.count@ l.room@ == if
            l.room@ 2 * Value.size * ct-alloc
            let nb in
                l.items@ nb l.count@ Value.size * copy-bytes
                nb l.items!
                l.room@ 2 * l.room!
            end
        end
        l.items@ l.count@ Value.[] k v val-put
        1 l.count+!
    end
end

# An index from the end when it is negative.
[*, list:CtList | i:int] -> [* | i:int]
word list-norm
    let l:CtList i in
        i 0 < if
            i l.count@ +
        else
            i
        end
    end
end

# Value i's cells (i from the end when it is negative).
[*, list:CtList | i:int] -> [* | value:Value]
word list-at
    let l:CtList i in
        l i list-norm i!
        i 0 < i l.count@ >= or if
            "compile-time code: a list index out of range" fail-tok
        end
        l.items@ i Value.[]
    end
end

# ---- Tokens and Syntax

# The parser's token as a token value: its lexeme's record,
# line, file and column, where its text is and its length (0: none), and
# its origin (0: from its text).
[*] -> [* | token:TokenValue]
word tok-value
    TokenValue.size ct-alloc
    let t:TokenValue in
        tok @ t.place!
        tok @ tok-len @ ct-str t.text!
        tok-line @ t.line!
        file @ t.file!
        tok-column t.col!
        tok @ t.at!
        tok-len @ t.len!
        # (a token compile-time code emitted: its line, file and column those of
        # the token it was)
        ao-tab @ if tok @ ao-find else 0 end
        let o:Origin in
            o 0 == if t ret end
            o.kind@ 0 == if
                o.from@ as TokenValue
                let v:TokenValue in
                    v if
                        v.line@ t.line! v.file@ t.file! v.col@ t.col!
                        v.at@ t.at! v.len@ t.len! v.origin@ t.origin!
                    end
                end
                t ret
            end
            # (emitted from a source's text: where it is there)
            o.from@ tok @ o.at@ - +
        end
        dup addr-file
        let p f in
            f if
                f p file-line-of t.line! f t.file! p col-of t.col!
                p t.at!
            end
        end
        t
    end
end

# The token's column, in code points from 1.
[*] -> [* | n:int]
word tok-column tok @ col-of end

# Of the byte at addr on its line, as in its file: in a text with names
# given prefixes (a private block's, an alias's), not counting the
# prefixes before it on the line.
[* | addr:ptr] -> [* | column:int]
word col-of
    ains-n @ 0 == if col-raw nip ret end
    dup col-raw
    let a p c in
        # (the line's start, or 4096 bytes before)
        p a 4096 - max ains-index
        let i in
            while i ains-at a u< do
                ains-tab @ i Text.[] dup Text.at@ swap Text.len@
                let s k in
                    k for
                        s r@ 1 - + u8@ 0xc0 band 0x80 != if -1 c+! end
                    end
                end
                1 i+!
            end
        end
        c
    end
end

# Of the byte at addr on its line (from 1, in code points; 4097 at
# most): the bytes back to the line's start that do not continue a UTF-8
# character, counted.
[* | addr:ptr:rsi] -> [*, start:ptr:rsi | column:int:rcx]
:asm col-raw {
    xor ecx, ecx
    mov eax, 0x0a0a0a0a
    movd xmm3, eax
    pshufd xmm3, xmm3, 0
    mov eax, 0xc0c0c0c0
    movd xmm4, eax
    pshufd xmm4, xmm4, 0
    pxor xmm5, xmm5
.back:
    cmp rcx, 4080
    ja .byte
    ; (16 bytes at a time, of one page: before a text's first page none is)
    mov eax, esi
    and eax, 4095
    cmp eax, 16
    jb .byte
    movdqu xmm0, [rsi - 16]
    movdqa xmm1, xmm4
    pcmpgtb xmm1, xmm0
    pmovmskb edx, xmm1
    test edx, edx
    jnz .byte
    movdqa xmm1, xmm0
    pcmpeqb xmm0, xmm3
    pcmpeqb xmm1, xmm5
    por xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jnz .line
    sub rsi, 16
    add rcx, 16
    jmp .back
.line:
    bsr eax, eax
    mov edx, 15
    sub edx, eax
    add rcx, rdx
    sub rsi, rdx
    jmp .done
.byte:
    cmp rcx, 4096
    jae .done
    movzx eax, byte [rsi - 1]
    test al, al
    jz .done
    cmp al, 10
    je .done
    dec rsi
    and al, 0xc0
    cmp al, 0x80
    je .back
    inc rcx
    jmp .back
.done:
    inc rcx
} ;

# A backtick token, where the parser's token is.
[*] -> [* | payload:TokenValue]
word bt-value
    tok-value
    dup "`" ct-str TokenValue.text!
    dup 1 TokenValue.len!
end

# addr', or 0: where the byte of a Syntax's text at addr came
# from (its records: the source's text, or a token's).
[*, rec:ptr | addr:ptr] -> [* | addr:ptr]
word syn-map
    over StrRec.size + -
    swap so-get
    let o a:Origins in
        a 0 == if 0 ret end
        a.count@ for
            a.count@ r@ - a.items[]
            let q:Origin in
                q.kind@ 1 == if
                    o q.at@ >= o q.at@ q.len@ + < and if
                        q.from@ o q.at@ - + ret
                    end
                end
                q.kind@ 0 == q.at@ o == and if
                    q.from@ TokenValue.at@ ret
                end
            end
        end
        0
    end
end

# The token read from a Syntax's text at the place its
# bytes came from.
[*, payload:TokenValue | rec:ptr] -> [*]
word syn-place
    over TokenValue.at@ over over syn-map
    let v:TokenValue r ta a in
        a 0 == if ret end
        # (its length there: an escape's character is at its escape)
        r ta v.len@ + 1 - syn-map
        dup if dup u8@ '\\' == if 1 + end end
        dup a >= if a - 1 + v.len! else drop end
        a addr-place
        let f p in
            f 0 == if ret end
            f v.file! p v.at!
            f p file-line-of v.line!
            p col-of v.col!
        end
    end
end

# A Syntax of the text there (a part of the Syntax's
# text), its records those of the part.
[*, rec:ptr, addr:ptr | n:int] -> [* | rec2:StrRec]
word syn-sub
    over over ct-str
    let r a n r2 in
        r so-get
        let recs:Origins in
            recs if
                a r StrRec.size + - o-init so-obn @
                let o b in
                    recs.count@ for
                        recs.count@ r@ - recs.items[]
                        let q:Origin in
                            # (a run: the part of it inside)
                            q.kind@ 1 == if
                                q.at@ o max q.at@ q.len@ + o n + min
                                let s e in
                                    s e < if
                                        s o - 1 q.from@ s q.at@ - + e s - ob-add
                                    end
                                end
                            end
                            # (a token inside)
                            q.kind@ 0 == if
                                q.at@ o >= q.at@ o n + < and if
                                    q.at@ o - 0 q.from@ q.len@ ob-add
                                end
                            end
                        end
                    end
                    r2 b ob-take
                end
            end
        end
        r2
    end
end

# Syntax's tokens (its text read as the source is).
[* | ptr] -> [* | CtList]
word syntax-tokens-read
    lex-keep list-make
    let r st l in
        cur r StrRec.size + ! src-end r str-text + ! mfloor mdepth @ !
        begin
            token
            tok-len @ 0 == if
                break
            end
            # (a quotation is its backticks and its tokens)
            quote-tok? if
                l 3 bt-value dup r syn-place list-push
                r tok @ 1 + tok-len @ 2 - syn-sub syntax-tokens
                0
                let inner i in
                    while i inner @ < do
                        l inner i list-at val@ list-push
                        1 i+!
                    end
                end
                l 3 bt-value
                # (the closing backtick's place)
                dup tok @ tok-len @ + 1 - TokenValue.at! dup r syn-place
                list-push
                continue
            end
            l 3 tok-value dup r syn-place list-push
        again
        # (a Syntax's text read: not the parser's tokens)
        st lex-back
        l
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[* | rec:ptr] -> [* | list:CtList]
word syntax-tokens
    pl-off @ pl-off 1 ! >r syntax-tokens-read r> pl-off swap !
end

# ---- Source cursors

# The length of the UTF-8 character there.
[* | addr:ptr] -> [* | n:int]
word utf8-len
    u8@
    let c in
        c 0xc0 < if
            1 ret
        end
        c 0xe0 < if
            2 ret
        end
        c 0xf0 < if
            3 ret
        end
        4
    end
end

# The code points.
[*, addr:ptr | n:int] -> [* | count:int]
word cp-count
    0
    let a n c in
        while n 0 > do
            a utf8-len n min
            let k in
                k a+!
                n k - n!
                1 c+!
            end
        end
        c
    end
end

# Where code point i starts.
[*, addr:ptr, n:int | i:int] -> [* | offset:int]
word cp-offset
    0
    let a n i off in
        i for
            off n < if
                a off + utf8-len off+!
            end
        end
        off n min
    end
end

[* | cursor:Cursor] -> [* | bool]
word cursor-eof?
    dup Cursor.byte@ swap Cursor.text@ StrRec.len@ >=
end

# The code point at the cursor.
[* | cursor:Cursor] -> [* | cp:int]
word cursor-cp
    dup cursor-eof? if
        # (the word, then the place in the text)
        ct-tb-n @
        let c:Cursor s in
            c.text@ str-text
            let a n in
                a c.name@ a n c.at@ cp-offset dup text-origin
            end
            let m in
                tb-top-frame ": at end of source (" tb-append c.name@ str-text tb-append
                ":" tb-append m "start_line" map-lookup drop nip tb-dec
                ":" tb-append m "start_column" map-lookup drop nip tb-dec ")" tb-append
            end
            s tb-take str-text fail
        end
    end
    dup Cursor.text@ StrRec.size + swap Cursor.byte@ + utf8-value
end

# ---- Compiling a body
#
# The operations (ct-run runs them):
#
#   1 N    push the integer N        9 I     push the address of local I
#   2 V    push the value at V       10 I    push the macro's argument I
#   3 E    call the word E           11 N    a quotation of N parts, the N
#   4 B    run the built-in B                operations after it (12 a
#   5 I    go to operation I                 string, 13 an argument, 14
#   6 I    pop; if false, go to I            the code at I, its value)
#   7      return                    15      the end of a part's code
#   8 B*65536+N: pop N values into   16 I    for: pop the count; none, go
#          locals B ... B+N-1                to I
#                                    17 I    for's next turn: go to I
#                                    35 E    call the returns-twice word E
#                                    36 E    except.sl's __uncaught
#                                    29 E    run the macro E (in a
#                                            macro's body)

[*, op:int | arg:any] -> [*]
word cg-op
    cg-base @ cg-n @ CgOp.[] as Value rot rot val-put
    cg-n cg-n @ 1 + !
end

# Operation i goes to target (a branch_zero's place, above its 32 bits,
# kept).
[*, i:int | target:int] -> [*]
word cg-patch
    swap cg-base @ swap CgOp.[]
    dup CgOp.op@ 6 == if
        CgOp.arg.addr dup @ 0xffffffff bnot band rot bor !
    else
        swap CgOp.arg!
    end
end

# The tokens up to the one that ends them; which it was: 0 end, 1 else,
# 2 do, 3 again, 4 the input's end, 7 ;
[*] -> [* | any]
word ct-seq
    cg-mtop @
    cg-mtop 0 !
    ct-seq-in
end

# (a [ that starts a pattern ends a clause's body when mt:
# 8; => ends a guard: 9).
[* | mt:any] -> [* | ending:any]
word ct-seq-in
    cgf-n @
    let mt sf in
        begin
            token
            tok-len @ 0 == if
                4 ret
            end
            rewrite? if
                continue
            end
            control-override? if
                continue
            end
            block-word? if
                continue
            end
            "=>" tok= if
                9 ret
            end
            mt "[" tok= and if
                match-header? if
                    8 ret
                end
            end
            "end" tok= if
                # (a frame compile-time code opened here is closed first)
                cgf-n @ sf > if
                    bw-end? if continue end
                    cgf-n cgf-n @ 1 - !
                    cgf cgf-n @ CtFrame.[] let f:CtFrame in
                        f.map@ frame-close
                        f.cells@ if f.nloc@ f.slot@ f.nst@ ct-let-leave end
                    end
                    continue
                end
                0 ret
            end
            "else" tok= if
                0 elif-read!
                1 ret
            end
            "elif" tok= if
                1 elif-read!
                1 ret
            end
            "do" tok= if
                2 ret
            end
            "again" tok= if
                3 ret
            end
            # (the ; that ends a macro's body; another, in a list or a word's
            # body, is a word)
            ";" tok= if
                ct-body-semi? if 7 ret end
            end
            cd-on @ if cd-point end
            "if" tok= if
                # (the first if after an elif at its level continues its
                # chain: one end closes them)
                cg-else @ -2 == if
                    cg-else -1 !
                    1 ct-if drop
                    0 ret
                end
                0 ct-if drop
                continue
            end
            ct-token
        again
    end
end

# The ; read is the one the body being compiled ends with: a macro's
# (its record's ending 7), where the macro's reading found its end.
[*] -> [* | bool]
word ct-body-semi?
    ct-cur-rec @ dup 0 == if ret end
    dup CtBody.ends@ 7 == swap CtBody.until@ tok @ tok-len @ + == and
end

# In compile-time code: the block of the elif open ended before an if
# continued its chain.
[*] -> [*]
word elif-no-if-ct
    ctb-top ct-tb-n @
    let b:CtBlock s in
        ctb-note
        "[parser-control-mismatch] 'elif' at " tb-append b.line@ tb-dec ":" tb-append b.col@ tb-dec
        " has no 'if' before this '" tb-append tok @ tok-len @ tb-append
        "': write 'elif <condition> if <body>'" tb-append
        s tb-take str-text fail-here
    end
end noreturn

# LINE:COLUMN of the block compile-time code opened.
[* | map:CtMap] -> [*, addr:ptr | n:int]
word frame-place
    ct-tb-n @ let m s in
        m "line" map-lookup drop nip tb-dec ":" tb-append m "column" map-lookup drop nip tb-dec
        s tb-take str-text
    end
end

# The ending the block wanted; another is an error, at the token.
[*, ending:int | wanted:int] -> [*]
word ct-expect
    let ending wanted in
        ending wanted == if
            ret
        end
        ending 0 == if
            wanted 2 == if
                ctb-note
                "[parser-control-mismatch] 'while' loop has no 'do': write 'while <condition> do <body> end'" fail-here
            end
            wanted 3 == if
                ctb-note
                "[parser-control-mismatch] 'begin' loops close with 'again', not 'end'" fail-here
            end
        end
        ending 1 == if
            "'if'" ctb-control-error
        end
        ending 2 == if
            "'while'" ctb-control-error
        end
        ending 3 == if
            "'begin'" ctb-control-error
        end
        "unexpected token in compile-time code" fail-tok
    end
end

# The blocks compile-time code opens (CtBlock); those of the body compiled are
# above the floor.
[*] -> [* | p:ptr:rax]
inline :asm ctb-tab { lea rax, [rel l2s_vars + 0x1e70] } ;
[*] -> [* | p:ptr:rax]
inline :asm ctb-n { lea rax, [rel l2s_vars + 0x1e78] } ;
[*] -> [* | p:ptr:rax]
inline :asm ctb-floor { lea rax, [rel l2s_vars + 0x1e80] } ;

# A block opens at the token.
[* | kind:int] -> [*]
word ctb-push
    ctb-tab @ 0 == if "ctb-tab" grow-table ctb-tab swap ! end
    ctb-tab @ ctb-n @ CtBlock.[]
    let k b:CtBlock in
        k b.kind! tok-at b.col! b.line! 0 b.merged!
    end
    ctb-n ctb-n @ 1 + !
end

[*] -> [*]
word ctb-pop ctb-n ctb-n @ 1 - ! end

[*] -> [* | block:CtBlock]
word ctb-top ctb-tab @ ctb-n @ 1 - CtBlock.[] end

# The next error's block note: the innermost block open.
[*] -> [*]
word ctb-note
    ctb-n @
    let i in
        i ctb-floor @ > if
            ctb-tab @ i 1 - CtBlock.[]
            ct-tb-n @
            let b:CtBlock s in
                "inside '" tb-append
                b @ match
                    [1] => "if" [2] => "else" [3] => "while_open" [4] => "while" [5] => "begin"
                    [6] => "for" [9] => "let" [_] => "match"
                end
                tb-append "' block opened at " tb-append b.line@ tb-dec ":" tb-append b.col@ tb-dec
                s tb-take str-text dg-fn swap ! dg-fa swap !
            end
        end
    end
end

# The keyword, continuing a block, is not in one of its kind: an error (none
# open: not matched; else the innermost).
[*, wanted-addr:ptr | wanted-n:int] -> [*]
word ctb-control-error ctb-control-error-text fail-here end noreturn

[*, wanted-addr:ptr | wanted-n:int] -> [*, addr:ptr | n:int]
word ctb-control-error-text
    ct-tb-n @
    let wa wn s in
        # (one compile-time code opened: its type)
        cgf-n @ cgf-floor @ > and-if ctb-n @ cgf cgf-n @ 1 - CtFrame.[] CtFrame.blocks@ <= end if
            bw-top dup if
                WordFrame.def@ bw-place let d:BlockWord l c in
                    "inside '" tb-append d.type@ str-text tb-append "' block opened at " tb-append l tb-dec ":" tb-append c tb-dec
                    s tb-take str-text dg-fn swap ! dg-fa swap !
                    "[parser-control-mismatch] '" tb-append tok @ tok-len @ tb-append "' needs an open " tb-append
                    wa wn tb-append ", but the innermost open block is '" tb-append d.name@ str-text tb-append
                    "' (opened at " tb-append l tb-dec ":" tb-append c tb-dec ")" tb-append
                    s tb-take str-text ret
                end
            end
            drop
            cgf cgf-n @ 1 - CtFrame.[] CtFrame.map@ let m:CtMap in
                "inside '" tb-append m frame-type tb-append "' block opened at " tb-append m frame-place tb-append
                s tb-take str-text dg-fn swap ! dg-fa swap !
                "[parser-control-mismatch] '" tb-append tok @ tok-len @ tb-append "' needs an open " tb-append
                wa wn tb-append ", but the innermost open block is '" tb-append m frame-type tb-append
                "' (opened at " tb-append m frame-place tb-append ")" tb-append
                s tb-take str-text ret
            end
        end
        ctb-n @ ctb-floor @ <= if
            "[parser-control-underflow] '" tb-append tok @ tok-len @ tb-append "' without a matching " tb-append
            wa wn tb-append
            s tb-take str-text ret
        end
        ctb-note
        ctb-top
        let b:CtBlock in
            "[parser-control-mismatch] '" tb-append tok @ tok-len @ tb-append "' needs an open " tb-append
            wa wn tb-append ", but the innermost open block is '" tb-append
            b @ match
                [1] => "if" [2] => "else" [3] => "while" [4] => "do" [5] => "begin" [6] => "for"
                [9] => "let" [_] => "match"
            end
            tb-append "' (opened at " tb-append b.line@ tb-dec ":" tb-append b.col@ tb-dec ")" tb-append
            s tb-take str-text
        end
    end
end

# An if (merged: one continuing an elif's chain, which ends at
# the chain's end label).
[* | merged:int] -> [* | merged:int]
word ct-if
    1 ctb-push
    dup ctb-top swap CtBlock.merged!
    cg-else @ cg-n @ pv-c? if pv-clab else -1 end pv-cchain @
    let merged old jz f och in
        "branch_zero" 1 f pv-cop-lab
        6 loc-add 32 shl cg-op
        cg-else -1 !
        ct-seq
        dup 1 == if
            drop
            merged if och 1 - elif pv-c? if pv-clab else -1 end
            ctb-top
            let b:CtBlock in 2 b.kind! tok-at b.col! b.line! end
            cg-n @
            let e jp in
                "jump" 2 e pv-cop-lab "label" 1 f pv-cop-lab
                5 0 cg-op
                jz cg-n @ cg-patch
                elif-read @ if -2 else -1 end cg-else swap !
                pv-cchain e 1 + !
                ct-seq
                cg-else @ -2 == over 1 <= and if elif-no-if-ct end
                0 ct-expect
                pv-cchain och !
                jp cg-n @ cg-patch
                merged not if "label" 2 e pv-cop-lab end
            end
        else
            0 ct-expect
            jz cg-n @ cg-patch
            "label" 1 f pv-cop-lab
        end
        cg-else old !
    end
    ctb-top CtBlock.merged@
    ctb-pop
end

# The loop starts, the loop's state saved.
[* | kind:int] -> [*, loop:any, cont:any, fixfloor:any, else-label:any, loopm:any | loopf:any]
word loop-enter
    cg-loop @ cg-cont @ cg-fixfloor @ cg-else @ cg-loopm @ cg-loopf @
    let k ol oc of oe om olf in
        cg-loop k !
        cg-fixfloor cg-nfix @ !
        cg-else -1 !
        cg-loopm cg-mdepth @ !
        cg-loopf cgf-n @ !
        ol oc of oe om olf
    end
end

# Its breaks go here, the loop ends (the state loop-enter saved put back).
[*, loop:any, cont:any, fixfloor:any, else-label:any, loopm:any | loopf:any] -> [*]
word loop-leave
    cg-loopf swap !
    cg-loopm swap !
    let ol oc of oe in
        cg-nfix @ cg-fixfloor @ - for
            cg-nfix @ r@ - 8 * cg-fixes + @ cg-n @ cg-patch
        end
        cg-nfix cg-fixfloor @ !
        cg-loop ol ! cg-cont oc ! cg-fixfloor of ! cg-else oe !
    end
end

[*] -> [*]
word ct-while
    3 ctb-push
    1 pv-cloop-enter
    "label" 5 pv-cb @ pv-cop-lab
    1 loop-enter
    cg-cont cg-n @ !
    ct-seq 2 ct-expect
    ctb-top
    let b:CtBlock in 4 b.kind! tok-at b.col! b.line! end
    "branch_zero" 6 pv-ce @ pv-cop-lab
    cg-n @
    let jz in
        6 loc-add 32 shl cg-op
        ct-seq 0 ct-expect
        5 cg-cont @ cg-op
        jz cg-n @ cg-patch
    end
    "jump" 5 pv-cb @ pv-cop-lab "label" 6 pv-ce @ pv-cop-lab
    loop-leave
    pv-cloop-leave
    ctb-pop
end

[*] -> [*]
word ct-begin
    5 ctb-push
    2 pv-cloop-enter
    "label" 5 pv-cb @ pv-cop-lab
    1 loop-enter
    cg-cont cg-n @ !
    ct-seq 3 ct-expect
    5 cg-cont @ cg-op
    "jump" 5 pv-cb @ pv-cop-lab "label" 7 pv-ce @ pv-cop-lab
    loop-leave
    pv-cloop-leave
    ctb-pop
end

# for: pop the count (none: to its end), to the body; then each next
# turn, back to the body or out (`for NAME in`: the loop named, see
# ct-li-read)
[*] -> [*]
word ct-for
    for-name ct-li-push
    6 ctb-push
    3 pv-cloop-enter
    "for_begin" pv-cb @ pv-cop-for
    2 loop-enter
    cg-n @
    let fs in
        16 0 cg-op
        5 fs 4 + cg-op
        17 fs 4 + cg-op
        5 0 cg-op
        cg-cont fs 2 + !
        ct-seq 0 ct-expect
        5 fs 2 + cg-op
        fs cg-n @ cg-patch
        fs 3 + cg-n @ cg-patch
    end
    cli-n @ cli-floor @ > if cli-n cli-n @ 1 - ! end
    pv-cfc @ 0 >= if "label" 11 pv-cfc @ pv-cop-lab end
    "for_end" pv-cb @ pv-cop-for
    pv-cfb @ 0 >= if "label" 10 pv-cfb @ pv-cop-lab end
    loop-leave
    pv-cloop-leave
    ctb-pop
end

# A for loop of compile-time code opened (its name, 0 0 for none).
[*, addr:ptr | n:int] -> [*]
word ct-li-push
    let a n in
        cli-n @ cli-cap @ >= if
            cli-cap cli-cap @ 2 * 16 max !
            cli-stk @ 0 == if cli-cap @ CtLoop.size * halloc else cli-stk @ cli-cap @ CtLoop.size * hrealloc end
            cli-stk swap !
        end
        cli-stk @ cli-n @ CtLoop.[]
        let r:CtLoop in a r.name! n r.name_len! cli-kept @ r.kept! cg-wdepth @ r.depth! end
        cli-kept 0 !
        cli-n cli-n @ 1 + !
    end
end

# The index of compile-time code's loop i pushed (op 32: the loops out
# from the innermost, twice, a named range's 1 more).
[* | i:int] -> [*]
word ct-li-read
    cli-stk @ over CtLoop.[] CtLoop.kept@
    let i kept in
        pv-c? if ct-tb-n @ "__loop_index_" tb-append cli-n @ 1 - i - tb-dec pv-cop-made end
        32 cli-n @ 1 - i - 2 * kept bor cg-op
    end
end

# The with depth of the body's local named as the token (-1: none).
[*] -> [* | depth:int]
word ct-local-depth
    cg-nloc @
    begin
        1 -
        dup cg-locfloor @ < if drop -1 ret end
        dup cg-locs swap CtLocal.[]
        dup CtLocal.name@ swap CtLocal.name_len@ tok @ tok-len @ s= if cg-locs swap CtLocal.[] CtLocal.place@ 65536 / ret end
    again
end

# The loop of compile-time code the token names (-1: none).
[*] -> [* | i:int]
word ct-li-seen
    cli-n @
    let i in
        begin
            i cli-floor @ <= if -1 ret end
            -1 i+!
            cli-stk @ i CtLoop.[]
            let r:CtLoop in
                r.name_len@ tok-len @ == and-if r.name@ r.name_len@ tok @ tok-len @ s= end if
                    ct-local-depth r.depth@ > if -1 ret end
                    i ret
                end
            end
        again
    end
end

# The token names a loop of the body (not a local of that name inside
# it): its index pushed.
[*] -> [* | bool]
word ct-li-name
    ct-li-seen dup 0 < if drop 0 ret end
    ct-li-read 1
end

# `K loop-index` in compile-time code (see compile-loop-index).
[*] -> [*]
word ct-loop-index
    cli-lit-tc @ 1 + tok-count @ == cli-lit-at @ cg-n @ == and
    and-if cg-base @ cg-n @ 1 - CgOp.[] CgOp.op@ 1 == end not if
        "[parser-loop-index-invalid] 'loop-index' takes the loop's number, a literal right before it: K loop-index (0 the innermost for loop)" fail-tok
    end
    cg-base @ cg-n @ 1 - CgOp.[] CgOp.arg@
    cg-n cg-n @ 1 - !
    cli-n @ cli-floor @ - 0 max li-k-check
    cli-n @ 1 - swap - ct-li-read
end

# (fails) K loop-index with open loops around it: K one of them.
[*, k:int | open:int] -> [* | k:int]
word li-k-check
    let k open in
        open 0 == if
            ct-tb-n @
            let s in
                "[parser-loop-control-outside-loop] 'loop-index' outside a loop at " tb-append
                tb-tok-at
                s tb-take str-text fail-tok
            end
        end
        k 0 < k open >= or if
            ct-tb-n @
            let s in
                "[parser-loop-index-invalid] '" tb-append k tb-dec " loop-index' reaches past the " tb-append
                open tb-dec open 1 == if " for loop" else " for loops" end tb-append
                " around it (0 is the innermost)" tb-append
                s tb-take str-text fail-tok
            end
        end
        k
    end
end

# Op 32: the index of the running for loop arg/2 out from the innermost
# (its count less its counter; arg odd, a named range's: the >r cell
# under its counter less it).
[* | arg:int] -> [*]
word ct-loop-index-at
    dup 1 shr swap 1 band ct-rp @ 16 -
    let k kept p in
        begin
            p ct-rstack < if
                "[ct-loop-index-unavailable] 'loop-index' used outside of a for loop" fail-tok
            end
            p for-count @ if
                k 0 == if
                    kept if p 8 - @ p 8 + @ - else p for-count @ 1 - p 8 + @ - end
                    cpush-int ret
                end
                -1 k+!
            end
            -16 p+!
        again
    end
end

# Op 33: ?ret's and ?fail's test (`dup 0 <`): 1 pushed when the integer
# on top is negative.
[*] -> [*]
word ct-neg-top
    cpop
    let k v in
        k 0 != if
            ct-tb-n @
            let s in
                "[ct-argument-type] '?ret' and '?fail' take an integer, got " tb-append k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
        k v cpush
        v 0 < cpush-int
    end
end

# A return in compile-time code: the word's loops' counters dropped (op
# 34, a for_drop each cell in the ops' text), its let frames left.
[*] -> [*]
word ct-ret
    0
    cli-n @ cli-floor @ - 0 max for
        cli-stk @ cli-n @ r@ - CtLoop.[] CtLoop.kept@ 1 + +
    end
    dup if
        dup for "for_drop" pv-cop-add end
        34 swap cg-op
    else drop end
    cg-wdepth @ pv-cop-leaves "ret" pv-cop-add 7 0 cg-op
end

# ?ret's and ?fail's test in the body's ops, as qx-test logs it.
[*] -> [* | label:int]
word ct-qx-ops
    "dup" pv-cop-add "0" pv-cop-add "<" pv-cop-add
    pv-c? if pv-clab else -1 end
    dup "branch_zero" rot 1 swap pv-cop-lab
end

# `?ret` in compile-time code: a return (ct-ret) when the value on top is
# negative.
[*] -> [*]
word ct-qret
    33 0 cg-op
    cg-n @ ct-qx-ops
    let jz no in
        6 loc-add 32 shl cg-op
        ct-ret
        jz cg-n @ cg-patch
        "label" 1 no pv-cop-lab
    end
end

# `?fail "msg"` in compile-time code (see compile-qfail).
[*] -> [*]
word ct-qfail
    token
    tok-len @ 0 > and-if tok @ u8@ '"' == end not if
        "[parser-early-return-invalid] '?fail' takes its message, a string literal after it: ?fail \"message\"" fail-tok
    end
    "err_new" find-name "throw" find-name
    let en th in
        en 0 == th 0 == or if
            "[parser-early-return-invalid] '?fail' throws with except.sl's err_new and throw: import stdlib/except.sl" fail-tok
        end
        33 0 cg-op
        cg-n @ ct-qx-ops
        let jz no in
            6 loc-add 32 shl cg-op
            1 lit-place 1 decode-string ct-str 0 lit-place ct-const-op
            en ct-word-ref th ct-word-ref
            jz cg-n @ cg-patch
            "label" 1 no pv-cop-lab
        end
    end
end

# The number of a built-in.
[* | id:int] -> [*]
word ct-builtin-op
    dup tok @ tok-len @ ct-builtin-id == if
        loc-add 16 shl bor
    end
    4 swap cg-op
end

# The place of a byte of the token's text, kept (ct-locs).
[* | addr:ptr] -> [* | index:int]
word loc-at
    tok @ tok-line @
    let a p ln in
        while p a < do
            p u8@ '\n' == if 1 ln+! end
            1 p+!
        end
        ct-nlocs @ 0 == if
            ct-nlocs 1 !
        end
        ct-locs ct-nlocs @ CtPlace.[]
        let l:CtPlace in
            file @ l.file! ln l.line! a col-of l.col!
            a l.tok! 1 l.tok_len!
        end
        ct-nlocs @
        ct-nlocs ct-nlocs @ 1 + !
    end
end

# addr', or 0: the `$(` whose `)` is at addr.
[* | addr:ptr] -> [* | addr:ptr]
word splice-open
    1 - 0 256
    let q d k in
        while k 0 > do
            q u8@ ')' == if 1 d+! end
            q u8@ '(' == if
                d 0 == if q 1 - u8@ '$' == if q 1 - ret end 0 ret end
                -1 d+!
            end
            -1 q+! -1 k+!
        end
        0
    end
end

# A `$( ... )` that did not leave one value (left: the values
# it left), at its `)`.
[*, left:int | loc:int] -> [*]
word splice-error
    ct-locs swap CtPlace.[]
    let left l:CtPlace in
        ct-tb-n @
        let s in
            "[syntax-splice-invalid] `$( " tb-append 0xe2 tb-byte 0x80 tb-byte 0xa6 tb-byte
            " )` must leave one value: it may consume at most one " tb-append
            "value and must push one (net change 0 or +1), got " tb-append
            left 0 >= if '+' tb-byte end
            left tb-dec
            dg-col l.col@ ! dg-len 1 ! dg-line l.line@ !
            s tb-take str-text 0 0 l.file@ l.line@ fail-at
        end
    end
end

# The token's place, kept (ct-locs).
[*] -> [* | index:int]
word loc-add
    ct-nlocs @ 0 == if
        ct-nlocs 1 !
    end
    ct-locs ct-nlocs @ CtPlace.[]
    let l:CtPlace in
        file @ l.file! tok-line @ l.line! tok-column l.col!
        tok @ l.tok! tok-len @ l.tok_len!
    end
    ct-nlocs @
    ct-nlocs ct-nlocs @ 1 + !
end

[*] -> [*]
word ct-break
    1 cg-frame-exit if
        ret
    end
    cg-loop @ 0 == if
        "break outside a loop" fail-tok
    end
    1 pv-cop-exit
    leave-matches
    cg-loop @ 2 == if
        15 ct-builtin-op
    end
    cg-nfix @ 8 * cg-fixes + cg-n @ !
    cg-nfix cg-nfix @ 1 + !
    5 0 cg-op
end

[*] -> [*]
word ct-continue
    0 cg-frame-exit if
        ret
    end
    cg-loop @ 0 == if
        "continue outside a loop" fail-tok
    end
    0 pv-cop-exit
    leave-matches
    5 cg-cont @ cg-op
end

# The flags of compile-time code's locals (a cell each, by local, in
# cg-locs's slot past its entries): 1 a let block's value, 2 a str's two
# cells; the kind its name gives and one, from bit 8 on.
[*] -> [* | addr:ptr]
inline word cg-lflags cg-locs 0x2000000 + end

global ct-floc      # the local ct-find-local found last

# The token, a let block's name in compile-time code (see let-name),
# made its local(s) from that cell on.
[*, cell:int | first:int] -> [* | cells:int]
word ct-let-name
    tok @ tok-len @ let-colon dup 0 >= if 1 + kd-token-brackets else drop end
    tok @ tok-len @ 2dup let-colon
    let k first a n c in
        c 0 >= if c else n end
        let bn in
            c 0 >= and-if c n 1 - == end if
                1 lit-place "[parser-let-invalid] a 'let' name's kind is missing after its ':' (write NAME:KIND)" fail-tok
            end
            tok-len bn !
            '_' name? not local-reserved? or bn 0 == or
            tok-len n !
            if
                1 lit-place "[parser-let-invalid] invalid variable name in 'let'" fail-tok
            end
            cg-nloc @ first - for
                cg-locs cg-nloc @ r@ - CtLocal.[]
                dup CtLocal.name@ swap CtLocal.name_len@ a bn s= if
                    1 lit-place "[parser-let-invalid] duplicate variable name in 'let'" fail-tok
                end
            end
            c 0 >= and-if a c + 1 + n c - 1 - kd-local 2 == end
            let str in
                a bn k str if 2 else 1 end
                c 0 >= if kd-last @ 1 + 8 shl bor kd-last @ lf-kind end
                ct-let-add
                str if
                    a bn ".ptr" k ct-let-part
                    a bn ".len" k 1 + ct-let-part
                    2
                else
                    1
                end
            end
        end
    end
end

# A local of the let block being read in compile-time code.
[*, addr:ptr, n:int, cell:int | flags:int] -> [*]
word ct-let-add
    let a n k f in
        cg-locs cg-nloc @ CtLocal.[]
        let e:CtLocal in
            a e.name! n e.name_len! cg-slot @ k + e.slot!
            cg-wdepth @ 1 + 65536 * k + e.place!
        end
        cg-nloc @ 8 * cg-lflags + f !
        cg-nloc cg-nloc @ 1 + !
    end
end

# A str local's part (NAME.ptr or NAME.len) in compile-time code.
[*, addr:ptr, n:int, suffix-addr:ptr, suffix-n:int | cell:int] -> [*]
word ct-let-part
    let a n sa sn k in
        # (compile-time memory: a failed eval gives it back)
        n sn + ct-alloc
        let p in
            p a n memmove p n + sa sn memmove
            p n sn + k 1 ct-let-add
        end
    end
end

# A frame's cell (ct-find-local's slot) read or set in compile-time code.
[*, slot:int | store:int] -> [*]
word ct-let-cell
    let sl st in
        pv-c? if
            ct-tb-n @ "__wl_" tb-append sl 16 shr 0xffff band tb-dec '_' tb-byte
            sl 32 shr 0xffff band tb-dec pv-cop-made
        end
        9 sl cg-op
        st if "swap" ct-let-call "!" ct-let-call else "@" ct-let-call end
    end
end

# The core word of that name (@, ! or swap) called in compile-time code.
[*, addr:ptr | n:int] -> [*]
word ct-let-call
    find-name
    dup 0 == if drop "[parser-let-invalid] 'let' needs the stdlib's @, !, + and swap" fail-tok end
    pv-c? if dup Entry.name@ over Entry.name_len@ pv-cop-add end
    ct-word-ref
end

# The let local found last (ct-floc) read or set (a str's two cells:
# the pointer then the length; set from the top, the length first).
[*, slot:int | store:int] -> [*]
word ct-let-access
    let sl st in
        ct-floc @ 8 * cg-lflags + @ 2 band if
            sl 0x100000001 +
            let s2 in
                st if
                    s2 1 ct-let-cell sl 1 ct-let-cell
                else
                    sl 0 ct-let-cell s2 0 ct-let-cell
                end
            end
        else
            sl st ct-let-cell
        end
    end
end

# The token is NAME! of a let local of the body: set (1), else nothing
# done (0).
[*] -> [* | bool]
word ct-let-store?
    tok-len @ 1 > and-if tok @ tok-len @ + 1 - u8@ '!' == end not if 0 ret end
    tok-len @
    let n in
        tok-len n 1 - ! ct-find-local tok-len n !
        dup -1 == if drop 0 ret end
        1 let-store-notes 1 ct-let-access 1
    end
end

# The token is NAME+! or NAME-! of a let local of the body: done (1), else
# nothing done (0).
[*] -> [* | bool]
word ct-let-add?
    local-add? not if 0 ret end
    tok-len @
    let n in
        tok-len n 2 - ! ct-find-local tok-len n !
        let sl in
            sl -1 == if 0 ret end
            ct-floc @ 8 * cg-lflags + @ 3 band
            2 band if let-add-refused end
            2 let-store-notes
            sl 0 ct-let-access ct-let-under ct-let-plus sl 1 ct-let-access
        end
        1
    end
end

# As let-under and let-plus, in compile-time code.
[*] -> [*]
word ct-let-under local-add-op drop u8@ '-' == if "swap" ct-let-call end end

[*] -> [*]
word ct-let-plus
    ft-setn @ ft-ev @ 1 > or if pv-c? pv-lg @ 0 != and lg-mute @ 0 == and local-add-op ft-pick-of else 0 end
    let e:Entry in
        e if e.name@ e.name_len@ pv-cop-add e ct-word-ref else local-add-op ct-let-call end
    end
end

# The frame of a let block's cells entered (its locals from that one on, its
# cells after that slot).
[*, first:int, slot:int | cells:int] -> [*]
word ct-let-enter
    let onl os cells in
        pv-c? if
            ct-tb-n @ "__with_enter_" tb-append cells tb-dec pv-cop-made
            cells for
                ct-tb-n @ "__wl_0_" tb-append r@ 1 - tb-dec pv-cop-made
                "swap" pv-cop-add "!" pv-cop-add
            end
            pv-lg @ if onl ct-let-notes end
        end
        8 os 65536 * cells + cg-op
        cg-wdepth cg-wdepth @ 1 + !
        cg-slot os cells + !
        cg-slot @ cg-slots @ > if
            cg-slots cg-slot @ !
        end
    end
end

# It left: the locals, the cells and the stores' notes as they were.
[*, first:int, slot:int | stores:int] -> [*]
word ct-let-leave
    "__with_leave" pv-cop-add
    27 0 cg-op
    cg-wdepth cg-wdepth @ 1 - !
    let-nst! cg-slot swap ! cg-nloc swap !
end

# `let NAMES in ... end` in compile-time code.
[*] -> [*]
word ct-let
    9 ctb-push
    cg-nloc @ cg-slot @ 0 0 let-nst @
    let onl os n cells nst in
        begin
            token
            tok-len @ 0 == if
                "[parser-let-invalid] 'let' without 'in': write 'let a b in ... end'" fail
            end
            "in" tok= if
                break
            end
            cells onl ct-let-name cells+!
            1 n+!
        again
        n 0 == if
            "[parser-let-invalid] 'let' without names: write 'let a b in ... end'" fail-tok
        end
        ctb-top
        let b:CtBlock in tok-at b.col! b.line! end
        onl os cells ct-let-enter
        cg-else @
        cg-else -1 !
        ct-seq 0 ct-expect
        cg-else swap !
        onl os nst ct-let-leave
    end
    ctb-pop
end

# The kinds of a let block's names (from that local on) noted beside the
# body's ops.
[* | first:int] -> [*]
word ct-let-notes
    let first in
        cg-nloc @ first - for i in
            first i + dup 8 * cg-lflags + @ 8 shr swap cg-locs swap CtLocal.[] CtLocal.place@ 0xffff band
            let k cell in k if 1 k 1 - cell 0 0 kd-note end end
        end
    end
end

# The token as a local of the body (-1: none); its frame (the let blocks out,
# 16 bits on, and its cell, 32 on) with it.
[*] -> [* | slot:int]
word ct-find-local
    cg-nloc @
    begin
        1 -
        dup cg-locfloor @ < if
            drop -1 ret
        end
        dup cg-locs swap CtLocal.[]
        dup CtLocal.name@ swap CtLocal.name_len@ tok @ tok-len @ s= if
            dup ct-floc!
            cg-locs swap CtLocal.[]
            dup CtLocal.slot@ swap CtLocal.place@
            dup 65536 / cg-wdepth @ swap - 0 max 0xffff band 16 shl
            swap 0xffff band 32 shl bor bor
            ret
        end
    again
end

# As rt-local-kind, in compile-time code.
[*] -> [* | kind:int]
word ct-local-kind
    cli-n @ cli-floor @ > if ct-li-seen 0 >= if 4 ret end end
    ct-find-local -1 == if 0 ret end
    ct-floc @ 8 * cg-lflags + @ 3 band 1 +
end

# As local-address, in compile-time code.
[*] -> [* | bool]
word ct-local-address
    tok @ tok-len @ let a n in
        tok a 1 + ! tok-len n 1 - !
        ct-local-kind ct-find-local let k slot in
            tok a ! tok-len n !
            k 3 >= if k address-of-refused end
            k if slot ct-local-push end
            k 0 !=
        end
    end
end

# The address of a frame's cell (ct-find-local's slot) in compile-time code.
[* | slot:int] -> [*]
word ct-local-push
    pv-c? if
        ct-tb-n @ "__wl_" tb-append over 16 shr 0xffff band tb-dec '_' tb-byte
        over 32 shr 0xffff band tb-dec pv-cop-made
    end
    9 swap cg-op
end

# The macro parameter of that name (-1: none).
[*, addr:ptr | n:int] -> [* | i:int]
word ct-find-param
    let a n in
        cg-params @ 0 == if
            -1 ret
        end
        cg-params @ @ for
            cg-params @ @ r@ -
            let i in
                cg-params @ i Names.name[] dup Text.at@ swap Text.len@ a n s= if
                    i ret
                end
            end
        end
        -1
    end
end

# An operation pushing a constant value.
[*, value-kind:int | payload:any] -> [*]
word ct-const-op
    16 ct-alloc
    let k v a in
        a k v val-put
        2 a cg-op
    end
end

# A literal's error at the literal, as the parser's (on 1), or the place
# no more set (0).
[* | on:int] -> [*]
word lit-place
    if dg-col tok-column ! dg-len tok-len @ ! dg-line tok-line @ ! else dg-col 0 ! end
end

[*] -> [*]
word ct-token
    tok @ u8@ '"' == and-if '"' closed? end if
        pv-c? if tok @ tok-len @ pv-string-text str-text pv-cop-add end
        fv-lit tok @ ! fv-litn tok-len @ ! fv-litc tok-count @ !
        1 lit-place 1 decode-string ct-str 0 lit-place ct-const-op ret
    end
    tok @ u8@ '\'' == and-if '\'' closed? end if
        pv-c? if ct-tb-n @ char-value tb-dec pv-cop-made end
        1 char-value cg-op ret
    end
    tok @ u8@ '`' == and-if bq-tok? end if
        ct-quote "syntax" pv-cop-add ret
    end
    cli-n @ cli-floor @ > if ct-li-name if ret end end
    ct-find-local dup -1 != if
        0 ct-let-access ret
    end
    drop
    ct-let-store? if ret end
    ct-let-add? if ret end
    let-nst @ if ct-let-field if ret end end
    tok @ u8@ '&' == tok-len @ 1 > and if ct-local-address if ret end end
    tok @ u8@ '$' == tok-len @ 1 > and cg-mdepth @ 0 > and if
        pv-cop-binding
        24 tok @ 1 + tok-len @ 1 - bind-ref cg-op ret
    end
    tok @ u8@ '$' == tok-len @ 1 > and if
        tok @ 1 + tok-len @ 1 - ct-find-param dup -1 != if
            pv-cop-binding
            10 swap cg-op ret
        end
        drop
    end
    "while" tok= if ct-while ret end
    "for" tok= if ct-for ret end
    "begin" tok= if ct-begin ret end
    "let" tok= if ct-let ret end
    "defer" tok= if "[parser-defer-invalid] 'defer' in compile-time code: write the cleanup out where the code leaves" fail-here end
    "arena-scope" tok= if "[parser-defer-invalid] 'arena-scope' in compile-time code: use arena_new and arena_free" fail-here end
    "break" tok= if ct-break ret end
    "continue" tok= if ct-continue ret end
    "ret" tok= if ct-ret ret end
    tok @ u8@ is? ['?' | 'l' | '_'] if
        "?ret" tok= if ct-qret ret end
        "?fail" tok= if ct-qfail ret end
        "loop-index" tok= if ct-loop-index ret end
        "__for_kept" tok= if cli-kept 1 ! ret end
    end
    # (exit returns from the word in compile-time code)
    "exit" tok= if "exit" pv-cop-add 7 0 cg-op ret end
    # (1, run as the word CT: its ct.execute events)
    "CT" tok= if "CT" pv-cop-add 28 0 cg-op ret end
    "match" tok= if
        ct-match ret
    end
    1 lit-place parse-number 0 lit-place if
        pv-c? if ct-tb-n @ over tb-dec pv-cop-made end
        1 swap cg-op
        cli-lit-at cg-n @ ! cli-lit-tc tok-count @ !
        ret
    end
    drop
    1 lit-place parse-float 0 lit-place if
        pv-c? if tok @ tok-len @ pv-float-text str-text pv-cop-add end
        1 swap cg-op ret
    end
    drop
    # (a label ends it as a list does)
    "[" tok= pv-c? and if pv-clab drop end
    # (a list literal: compile-time code's list)
    "[" tok= if "[" pv-cop-add 30 0 cg-op ret end
    "]" tok= if "]" pv-cop-add 31 loc-add cg-op ret end
    # (a compile-only word's ops are logged as it is read)
    ft-setn @ ft-ev @ 1 > or if
        pv-c? pv-lg @ 0 != and lg-mute @ 0 == and ft-pick
        dup if dup dup Entry.name@ swap Entry.name_len@ pv-cop-add ct-word-ref ret end drop
    end
    find-word dup 0 != if
        dup pv-cop-ref
        ct-word-ref ret
    end
    drop
    "as" tok= if kd-as pv-c? pv-lg @ 0 != and if 2 swap 0 tok @ 0 kd-note else drop end ret end
    tok @ tok-len @ ct-builtin-id 271 != if tok @ tok-len @ pv-cop-add end
    # (an operator's built-in stands for the program's definition of it:
    # without one there is none) (immediate: run as the parser reads the
    # definition, not part of the body after)
    tok @ tok-len @ ct-builtin-id 271 == if
        ct-cur-rec @ ct-reading @ == if predeclare-now end
        ret
    end
    tok @ tok-len @ ct-builtin-id dup 0 != tok @ tok-len @ bare-operator? not and
    over stdlib-only? not and if
        ct-builtin-op ret
    end
    drop
    tok @ tok-len @ sw-ask
    hab-read-ct
    # (found when it runs)
    26 tok @ tok-len @ ct-str cg-op
end

# A word the body names, its op (a const's, a macro's and an
# immediate word's are what they give, if anything).
[* | entry:Entry] -> [*]
word pv-cop-ref
    let e:Entry in
        pv-c? if
            e.kind@
            let k in
                k is? [1 | 5] if ret end
                k 6 == if e.flags@ 3 band if ret end end
                tok @ tok-len @ pv-cop-add
                pv-lg @ ft-ev @ 2 != and if e ft-called end
            end
        end
    end
end

# A built-in (ct-builtin-id) that is known as the stdlib's word, not as a
# compile-time built-in: and, or, band, bor, shl, shr, neg, abs, min, max, @
# and !.  Without a definition of it there is no such word.
[* | id:int] -> [* | bool]
word stdlib-only?
    dup is? [31 | 32] swap is? [34..43] or
end

# An operator or return-stack word.
[*, addr:ptr | n:int] -> [* | bool]
word bare-operator?
    let a n in
        a n "+" s= a n "-" s= or a n "*" s= or a n "/" s= or a n "%" s= or
        a n "==" s= or a n "!=" s= or a n "<" s= or a n "<=" s= or a n ">" s= or
        a n ">=" s= or a n "not" s= or a n "pick" s= or a n ">r" s= or a n "r>" s= or
        a n "r@" s= or a n "rdrop" s= or a n "rpick" s= or a n "rswap" s= or
    end
end

# A built-in for compile-time code alone (no operator, no word of the
# stdlib's): without a definition of the name, runtime code's call of it is a
# compile-only word's.
[*, addr:ptr | n:int] -> [* | bool]
word ct-only-builtin?
    let a n in
        a n bare-operator? if 0 ret end
        a n ct-builtin-id dup 0 == if ret end
        stdlib-only?
        not
    end
end

# A runtime word's use of the built-in is a call, which the emission fails at
# only when the optimizer leaves it (and the program has no definition of the
# name by then): a word of the stdlib's (no word at all without it), or one
# the peephole's rules name.
[*, addr:ptr | n:int] -> [* | bool]
word builtin-call?
    let a n in
        a n ct-builtin-id stdlib-only? if 1 ret end
        a n rc-name-id 0 !=
    end
end

ifdef L2S_FULL_EVAL
# A word of l2s's that l2s.NAME reaches (fe-table's, after its count).
struct OwnWord
    field name ptr
    field name_len int
    field code ptr
end

# l2s's l2_word_table.
struct OwnWords
    field count int
    field items OwnWord 1   # count of them
end

# The entry made for an l2s.NAME used (fe-list).
struct OwnEntry
    field entry Entry
    field next OwnEntry*
end

global fe-list

# l2s's l2_word_table.
[*] -> [* | table:OwnWords:rax]
:asm fe-table { lea rax, [rel l2_word_table] } ;

# The code of l2s's word of that name (0: none).
[*, addr:ptr | n:int] -> [* | code:any]
word fe-find
    fe-table dup OwnWords.count@ swap OwnWords.items.addr 0
    let a n k w:OwnWord i in
        while i k < do
            w i OwnWord.[]
            let r:OwnWord in
                r.name_len@ n == if
                    r.name@ n a n s= if r.code@ ret end
                end
            end
            1 i+!
        end
        0
    end
end

# l2s.NAME, a name compile-time code runs that is not defined: an :asm
# word (kept for the name, outside the dictionary) whose body calls l2s's
# word NAME, its stacks the native call's; 0 when the name is not one.
[*, addr:ptr | n:int] -> [* | entry:any]
word fe-bound
    let a n in
        n 4 <= if 0 ret end
        a 4 "l2s." s= not if 0 ret end
        fe-list @ as OwnEntry
        let p:OwnEntry in
            while p 0 != do
                p.entry.name@ p.entry.name_len@ a n s= if p ret end
                p.next@ p!
            end
        end
        a 4 + n 4 - fe-find
        let code in
            code 0 == if 0 ret end
            OwnEntry.size halloc n halloc
            let e:OwnEntry na in
                e OwnEntry.size 0 fill-bytes
                a na n copy-bytes
                na e.entry.name! n e.entry.name_len!
                -1 e.entry.label!
                ct-tb-n @
                let s in
                    "mov rax, " tb-append code tb-dec "\ncall rax\n" tb-append
                    s tb-take e.entry.asmtext!
                end
                fe-list @ e.next!
                fe-list e !
                e
            end
        end
    end
end

# l2s-eval [*, a:any | n:int] -> [*]: the text (a string, or an address and a
# length) compiled into the program as if it were there: at the top level
# at once (its definitions there for the code after the call, its
# compile-time directives run), in a definition after the definition (the
# form being read when the call ran, as an emitted word's text).  Its
# errors are the compile's, at its lines in <l2s-eval>.
[*] -> [*]
word fe-eval
    cpop
    let k v in
        k 1 == if v str-text else cpop-int v end
    end
    let a n in
        cur-def @ 0 == if
            a n "<l2s-eval>" compile-text ret
        end
        a ct-pend ct-pend-n @ + n copy-bytes
        ct-pend ct-pend-n @ + n + '\n' u8!
        ct-pend-n ct-pend-n @ n + 1 + !
    end
end
endif

# A word compile-time code names, found as it runs.
[* | name:any] -> [*]
word ct-late
    dup str-text dup 1 > and-if over u8@ '&' == end if
        rot drop swap 1 + swap 1 - ct-word-ptr ret
    end
    drop drop
    dup str-text find-name
    let nm e in
        nm str-text ct-builtin-id
        let b in
            e 0 != if
                b if
                    b e prefer-def? not if
                        b ct-builtin ret
                    end
                end
                e Entry.kind@ 1 == if
                    tok @ tok-len @
                    let ot otl in
                        tok e Entry.body@ ! tok-len e Entry.body_n@ !
                        parse-number
                        tok ot ! tok-len otl !
                        if
                            cpush-int ret
                        end
                        drop
                    end
                end
                e Entry.ct@ 0 != e Entry.kind@ 5 != and e Entry.asmtext@ 0 != or e Entry.kind@ 7 == or if
                    e ct-call ret
                end
            end
            b 0 != nm str-text bare-operator? not and b stdlib-only? not and if
                b ct-builtin ret
            end
        end
ifdef L2S_FULL_EVAL
        nm str-text "l2s-eval" s= if fe-eval ret end
        nm str-text fe-bound dup if asm-run ret end drop
endif
        e 0 == if nm str-text sw-late dup if ct-call ret end drop end
        e 0 == if nm str-text tail-late if nm ct-late ret end end
        nm ct-unknown
    end
end

# ---- Native code that switches stacks, at compile time ----------------------
#
# In the compile-time VM an :asm word compile-time code runs is native code,
# and a word pointer compile-time code makes (&name) is the address of a stub
# that runs the word in the VM when native code calls it.  Native code may
# switch stacks, as a coroutine does (gen.sl's generators, async.sl's tasks, a
# program's own): so that compile-time execution follows it as it would run
# natively, a word native code calls runs in a context of its own, a mapping
# (ctx-block-size; one finished is kept for the next) with
#   - its native stack, l2s's data and return stacks (where the VM's calls
#     nest: the native stack a coroutine library makes is small);
#   - the VM's state (the compile-time data, return and loop stacks, the
#     call stack: ctx-save's cells; not ct-locs, the places compiled
#     code names, one table for them all), its arrays in
#     the order of the VM's own (so their checks hold);
#   - the native stacks it was called with: its data stack goes on from
#     the native one (a value below its own is taken from there, its
#     result is left there), and the :asm words it runs get those stacks.
# A native call that comes back to a context other than the one last
# running (a coroutine resumed or suspended) puts that context's state in
# the VM.  Native code may start threads that call such words: the VM runs
# one context at a time, under a lock every native call lets go of.

[*] -> [* | p:ptr:rax]
inline :asm ctx-cur { lea rax, [rel l2s_vars + 0x4300] } ;      # the context whose state is the VM's (0: the outermost)
[*] -> [* | p:ptr:rax]
inline :asm ctx-outer { lea rax, [rel l2s_vars + 0x4308] } ;    # the outermost's record (its state while another's is in)
[*] -> [* | p:ptr:rax]
inline :asm ctx-vacant { lea rax, [rel l2s_vars + 0x4310] } ;   # the VM holds no context's state (one finished)
[*] -> [* | p:ptr:rax]
inline :asm ctx-entry-fn { lea rax, [rel l2s_vars + 0x4320] } ; # &ctx-enter, for ct-native-stub

# A context's mapping: its native stack (32 MiB), l2s's data and return
# stacks (1 MiB each), a guard page under each of the three, the compile-time data, return and loop
# stacks (2 MiB each), the call stack and its calls' places (32 MiB each,
# as ct-cstack: room for ct-max-depth), its record, asm-run's scratch
# (512 KiB).
[*] -> [* | int]
inline word ctx-block-size 0x6884000 end
[*] -> [* | int]
inline word ctx-arrays 0x2203000 end
[*] -> [* | int]
inline word ctx-rec-at 0x6803000 end

# The VM's state into the record.
[* | rec:Ctx:rdi] -> [*]
:asm ctx-save {
    mov rax, [rel l2s_vars + 0x240]
    mov [rdi + 16], rax
    mov rax, [rel l2s_vars + 0x248]
    mov [rdi + 24], rax
    mov rax, [rel l2s_vars + 0x250]
    mov [rdi + 32], rax
    mov rax, [rel l2s_vars + 0x258]
    mov [rdi + 40], rax
    mov rax, [rel l2s_vars + 0x968]
    mov [rdi + 48], rax
    mov rax, [rel l2s_vars + 0x930]
    mov [rdi + 64], rax
    mov rax, [rel l2s_vars + 0x938]
    mov [rdi + 72], rax
    mov rax, [rel l2s_vars + 0x970]
    mov [rdi + 80], rax
    mov rax, [rel l2s_vars + 0x3980]
    mov [rdi + 88], rax
    mov rax, [rel l2s_vars + 0x4e8]
    mov [rdi + 96], rax
    mov rax, [rel l2s_vars + 0x3120]
    mov [rdi + 104], rax
    mov rax, [rel l2s_vars + 0x3128]
    mov [rdi + 112], rax
    mov rax, [rel l2s_vars + 0x3130]
    mov [rdi + 120], rax
    mov rax, [rel l2s_vars + 0x3370]
    mov [rdi + 128], rax
} ;

# The record's state into the VM.
[* | rec:any:rdi] -> [*]
:asm ctx-load {
    mov rax, [rdi + 16]
    mov [rel l2s_vars + 0x240], rax
    mov rax, [rdi + 24]
    mov [rel l2s_vars + 0x248], rax
    mov rax, [rdi + 32]
    mov [rel l2s_vars + 0x250], rax
    mov rax, [rdi + 40]
    mov [rel l2s_vars + 0x258], rax
    mov rax, [rdi + 48]
    mov [rel l2s_vars + 0x968], rax
    mov rax, [rdi + 64]
    mov [rel l2s_vars + 0x930], rax
    mov rax, [rdi + 72]
    mov [rel l2s_vars + 0x938], rax
    mov rax, [rdi + 80]
    mov [rel l2s_vars + 0x970], rax
    mov rax, [rdi + 88]
    mov [rel l2s_vars + 0x3980], rax
    mov rax, [rdi + 96]
    mov [rel l2s_vars + 0x4e8], rax
    mov rax, [rdi + 104]
    mov [rel l2s_vars + 0x3120], rax
    mov rax, [rdi + 112]
    mov [rel l2s_vars + 0x3128], rax
    mov rax, [rdi + 120]
    mov [rel l2s_vars + 0x3130], rax
    mov rax, [rdi + 128]
    mov [rel l2s_vars + 0x3370], rax
} ;

# The outermost context's record (made at the first need), asm-run's
# scratch 0x1000 after it, as in a context's mapping.
[*] -> [* | rec:any]
word ctx-outer-rec
    ctx-outer @ dup 0 == if
        drop 0x81000 zero-pages dup ctx-outer swap !
    end
end

# The context's state put in the VM (0: the outermost's), the state there
# kept in its own.
[* | ctx:ptr] -> [*]
word ctx-install
    let c in
        ctx-vacant @ 0 == ctx-cur @ c == and if ret end
        ctx-vacant @ 0 == if
            ctx-cur @ dup 0 == if drop ctx-outer-rec end ctx-save
        end
        c dup 0 == if drop ctx-outer-rec end ctx-load
        ctx-cur c ! ctx-vacant 0 !
    end
end

# The VM runs a word native code called.
[*] -> [* | bool]
word ctx-native?
    ctx-vacant @ 0 == ctx-cur @ 0 != and
end

# In a word native code called, the values below its own taken from the
# native stack it was called with (as many as it takes to have n): 1 when
# it has them.  (Only at the bottom of its stack: not in a macro's frame.)
[* | n:int] -> [* | bool]
word ct-reach
    let n in
        ctx-native? not if 0 ret end
        ct-floor @ ct-stack != if 0 ret end
        ctx-cur @ n ct-sp @ ct-floor @ - Value.size / -
        let c:Ctx k in
            k 0 <= if 1 ret end
            # the values there moved up k places, the new ones under them
            ct-sp @ ct-floor @ - Value.size /
            let len in
                len for
                    ct-floor @ r@ 1 - Value.[] val@
                    ct-floor @ r@ 1 - k + Value.[] rot rot val-put
                end
            end
            k for
                ct-floor @ k r@ - Value.[]
                0 c.nsp@ 8 r@ 1 - * + @ val-put
            end
            ct-sp ct-sp @ k Value.[] !
            k 8 * c.nsp+!
            1
        end
    end
end

# The compile-time stack's values as native cells ending at top (as
# asm-run passes them, the bottom one highest): the stack pointer.
[* | top:ptr] -> [* | sp:ptr]
word ctx-cells-out
    let top in
        top 0
        let sp i in
            while ct-floor @ i Value.[] ct-sp @ < do
                ct-floor @ i Value.[] val@
                let k v in
                    k 1 == if
                        -16 sp+!
                        v str-text sp swap ! sp 8 + swap !
                    else
                        -8 sp+!
                        k 0 == if
                            sp v !
                        else
                            k 7 == if
                                sp 0 !
                            else
                                k 6 == if
                                    sp v StrRec.size + !
                                else
                                    sp 0x4c32 48 shl k 32 shl bor v l2s-base @ - 3 shr bor !
                                end
                            end
                        end
                    end
                end
                1 i+!
            end
            sp
        end
    end
end

# The VM's lock: 0 free, 1 held, 2 held with threads waiting (futex).
[*] -> [* | p:ptr:rax]
inline :asm ctx-lock-cell { lea rax, [rel l2s_vars + 0x4318] } ;

# Set by a thread that has waited 5 ms for it: a loop of compile-time code,
# which may never end, gives way then (ctx-give-way).
[*] -> [* | p:ptr:rax]
inline :asm ctx-want { lea rax, [rel l2s_vars + 0x4b90] } ;

[*] -> [*]
:asm ct-vm-lock {
    xor eax, eax
    mov ecx, 1
    lock cmpxchg [rel l2s_vars + 0x4318], rcx
    jz .done
.wait:
    mov eax, 2
    xchg rax, [rel l2s_vars + 0x4318]
    test rax, rax
    jz .done
    lea rdi, [rel l2s_vars + 0x4318]
    mov esi, 128
    mov edx, 2
    push 5000000
    push 0
    mov r10, rsp
    mov eax, 202
    syscall
    add rsp, 16
    cmp rax, -110
    jne .wait
    mov qword [rel l2s_vars + 0x4b90], 1
    jmp .wait
.done:
} ;

[*] -> [*]
:asm ct-vm-unlock {
    xor eax, eax
    xchg rax, [rel l2s_vars + 0x4318]
    cmp rax, 2
    jne .done
    lea rdi, [rel l2s_vars + 0x4318]
    mov esi, 129
    mov edx, 1
    mov eax, 202
    syscall
.done:
} ;

# The lock let go for 0.1 ms, for the thread that waits.
[*] -> [*]
:asm ct-vm-pass {
    mov qword [rel l2s_vars + 0x4b90], 0
    xor eax, eax
    xchg rax, [rel l2s_vars + 0x4318]
    lea rdi, [rel l2s_vars + 0x4318]
    mov esi, 129
    mov edx, 1
    mov eax, 202
    syscall
    push 100000
    push 0
    mov rdi, rsp
    xor esi, esi
    mov eax, 35
    syscall
    add rsp, 16
} ;

# Where a word pointer's stub goes (rdi the word's entry), called by
# native code (r12 its data stack, r13 its return stack): the lock taken,
# a context's mapping made, ctx-enter run on its stacks, then the mapping
# gone, the lock let go; r12 the data stack after, rbp and r13 kept.
[*] -> [*]
:asm ct-native-stub {
    push rbp
    push rbx
    push r13
    push r14
    push r15
    mov r14, rdi
    xor eax, eax
    mov ecx, 1
    lock cmpxchg [rel l2s_vars + 0x4318], rcx
    jz .locked
.wait:
    mov eax, 2
    xchg rax, [rel l2s_vars + 0x4318]
    test rax, rax
    jz .locked
    lea rdi, [rel l2s_vars + 0x4318]
    mov esi, 128
    mov edx, 2
    push 5000000
    push 0
    mov r10, rsp
    mov eax, 202
    syscall
    add rsp, 16
    cmp rax, -110
    jne .wait
    mov qword [rel l2s_vars + 0x4b90], 1
    jmp .wait
.locked:
    push r12
    xor eax, eax
    xchg rax, [rel ctx_2dspare_global]
    test rax, rax
    jnz .kept
    xor edi, edi
    mov rsi, 0x6884000
    mov edx, 3
    mov r10d, 0x24022
    mov r8, -1
    xor r9d, r9d
    mov eax, 9
    syscall
    mov r15, rax
    ; (the guard pages: under the native stack, l2s's data stack and its
    ; return stack, whichever a deep recursion fills first)
    mov rdi, rax
    call .guard
    lea rdi, [r15 + 0x2001000]
    call .guard
    lea rdi, [r15 + 0x2102000]
    call .guard
    mov rax, r15
.kept:
    mov r15, rax
    pop rdx
    mov rbx, rsp
    mov rcx, r13
    lea rsp, [r15 + 0x2001000]
    lea r13, [r15 + 0x2203000]
    ; (the cells above an empty data stack may be read)
    lea r12, [r15 + 0x2102000 - 64]
    sub r12, 32
    mov [r12 + 24], r15
    mov [r12 + 16], r14
    mov [r12 + 8], rdx
    mov [r12], rcx
    xor ebp, ebp
    push rbx
    push r15
    call [rel l2s_vars + 0x4320]
    mov rax, [r12]
    pop r15
    pop rbx
    mov rsp, rbx
    push rax
    mov rdi, r15
    xchg rdi, [rel ctx_2dspare_global]
    test rdi, rdi
    jz .unlock
    mov rsi, 0x6884000
    mov eax, 11
    syscall
.unlock:
    xor eax, eax
    xchg rax, [rel l2s_vars + 0x4318]
    cmp rax, 2
    jne .unlocked
    lea rdi, [rel l2s_vars + 0x4318]
    mov esi, 129
    mov edx, 1
    mov eax, 202
    syscall
.unlocked:
    pop r12
    pop r15
    pop r14
    pop r13
    pop rbx
    pop rbp
    ret
.guard:
    mov esi, 4096
    xor edx, edx
    mov eax, 10
    syscall
    ret
} ;

# A word native code called through its pointer, run in a context of its
# own (block its mapping, nsp and nr13 the stacks it was called with): the
# native data stack after it.
[*, block:ptr, entry:Entry, nsp:ptr | nr13:ptr] -> [* | nsp:ptr]
word ctx-enter
    let b e nsp nr13 in
        b ctx-rec-at +
        let c:Ctx in
            nsp c.nsp! nr13 c.nrsp!
            ctx-vacant @ 0 == if
                ctx-cur @ dup 0 == if drop ctx-outer-rec end ctx-save
            end
            # (its state: arrays of its own, empty; the calls running counted
            # as they were, the place of the code that called it)
            ct-calls @ ct-op-loc @
            let calls loc in
                c ctx-save
                b ctx-arrays +
                let a in
                    a c.sp! a c.floor!
                    a 0x200000 + c.rp! a 0x400000 + c.lp!
                    0 c.frames! loc c.loc! 0 c.cfloor!
                    0 c.depth! 0 c.tail! calls c.calls!
                    a c.stack! a 0x200000 + c.rstack! a 0x400000 + c.lstack!
                    a 0x600000 + c.cstack!
                end
            end
            c ctx-load ctx-cur c ! ctx-vacant 0 !
            e ct-call
            c.nsp@ ctx-cells-out
            ctx-vacant 1 ! ctx-cur 0 !
        end
    end
end

# native-run, the lock let go for its time, and this context's state put
# back in the VM after it (the call may come back after others ran).
[*, code:any, sp:ptr | rp:ptr] -> [* | sp:any]
word ctx-native-call
    ctx-cur @ ctx-vacant @
    let code sp rp me vac in
        ct-vm-unlock
        tw-rec @ if
            code sp rp tw-rec @ tw-rec 0 ! tw-run
        else
            code sp rp native-run
        end
        ct-vm-lock
        me ctx-install
    end
end

# Another thread's compile-time code runs, then this context's goes on.
[*] -> [*]
word ctx-give-way
    ctx-cur @
    let me in
        ct-vm-pass
        ct-vm-lock
        me ctx-install
    end
end
noinline

[*] -> [* | p:ptr:rax]
inline :asm cb-body-at { lea rax, [rel l2s_vars + 0x4330] } ;   # the output's obuf, on and a buffer for a callback's entry text
      # (cells 0x4330, 0x4338, 0x4340)

# The text written from here goes to a buffer of its own (see cb-text-end).
[*] -> [*]
word cb-text-begin
    cb-body-at
    let k:OutKept in
        k.own@ 0 == if 65536 halloc k.own! end
        obuf @ k.buf! on @ k.len!
        obuf k.own@ ! on 0 !
    end
end

# The text written since cb-text-begin: the entry's :asm body, and written
# to the output as it would have been.
[* | entry:Entry] -> [*]
word cb-text-end
    obuf @ on @
    obuf cb-body-at OutKept.buf@ ! on cb-body-at OutKept.len@ !
    let e:Entry a n in
        a n ct-str e.asmtext!
        a n put
    end
end
# The cell of the next word pointer's stub (0: none made yet), in the
# region (libl2s's contexts have one each).
[*] -> [* | addr:ptr]
word ctx-stub-next code-limit 0x3f8 + end

# The end of the code region's room for code: the 1 MiB above it, below
# the region's guard page (tables-guard), has the dispatch of word
# pointers (ctx-dispatch), the trap of system calls (cth-trap) and the
# stubs of word pointers.
[*] -> [* | addr:ptr]
word code-limit asm-code-base asm-code-size + 0x102000 - end

# The cell the helper's pid is kept in (shared memory: both read it).
[* | dispatch:ptr] -> [* | addr:ptr]
word ctx-helper-pid-at 0x100 + end

# Where the stubs go (rdi the word's entry), at the start of the stubs'
# area, made the first time: in l2s, ct-native-stub; in the helper (a C
# function there called a word back: its pid is the one kept at
# ctx-helper-pid-at), a request to l2s, which runs the word and answers
# with the r12 it leaves (see helper-ask).
[*] -> [* | addr:ptr]
word ctx-dispatch
    code-limit
    dup @ 0 != if ret end
    let d in
        ct-tb-n @
        let s in
            "    push rdi\n    mov eax, 39\n    syscall\n    pop rdi\n    mov rcx, " tb-append d ctx-helper-pid-at tb-dec
            "\n    cmp rax, [rcx]\n    je .helper\n    mov rax, " tb-append &ct-native-stub tb-dec
            "\n    jmp rax\n.helper:\n    sub rsp, 40\n    mov qword [rsp], 4\n    mov [rsp + 8], rdi\n" tb-append
            "    mov [rsp + 16], r12\n    mov [rsp + 24], r13\n    mov edi, 5\n    mov rsi, rsp\n    mov edx, 32\n" tb-append
            "    mov eax, 1\n    syscall\n    mov edi, 4\n    mov rsi, rsp\n    mov edx, 8\n    xor eax, eax\n" tb-append
            "    syscall\n    mov r12, [rsp]\n    add rsp, 40\n    ret\n" tb-append
            oa-resolver @ 0 oa-resolver swap !
            let ores in
                ct-tb s + ct-tb-n @ s - d as int d 0x100 oa-flat
                oa-resolver ores !
            end
            oa-free
            ct-tb-n s !
            0 == if "cannot make the dispatch of word pointers at compile time" fail-tok end
        end
        d
    end
end

# ---- The memory compile-time code maps ---------------------------------------
#
# C functions read and write what compile-time code mapped (`alloc` and
# qsort).  C runs in the helper, which sees l2s's memfd only: an anonymous
# private mmap compile-time code makes (no address asked, no MAP_FIXED) is
# served from the memfd's last 16 GiB (the heap, mapped by both), its munmap
# and mremap too; other system calls are made as they are.  The code's syscall
# instructions are calls of the trap (cth-trap, written by batch-text-ct),
# which hands those three to cth-syscall on a stack of its own, one at a time.

[*] -> [* | p:ptr:rax]
inline :asm cth-vars { lea rax, [rel l2s_vars + 0x4348] } ;   # (HeapVars)
      # (cells 0x4348 to 0x4370; 0x43a8: the process the heap is served in)

[*] -> [* | ptr]
inline word cth-lock cth-vars end
[*] -> [* | ptr]
inline word cth-block cth-vars HeapVars.block.addr end
[*] -> [* | ptr]
inline word cth-next cth-vars HeapVars.next.addr end
[*] -> [* | ptr]
inline word cth-end cth-vars HeapVars.end.addr end
[*] -> [* | ptr]
inline word cth-free cth-vars HeapVars.free.addr end
[*] -> [* | ptr]
inline word cth-nfree cth-vars HeapVars.nfree.addr end
[*] -> [* | ptr]
inline word cth-pid cth-vars 0x60 + end
# (cth-vars 0x68 to 0x78: cth-fork's and cth-private's cells)

[* | addr:int] -> [* | bool]
word cth-ours?
    dup l2s-base @ 0x39f800000 + >= swap cth-end @ < and
end

# The free range i out of the list.
[* | i:int] -> [*]
word cth-free-del
    let i in
        cth-free @ i 1 + HeapRange.[] cth-free @ i HeapRange.[] cth-nfree @ i - 1 - HeapRange.size * copy-bytes
        cth-nfree cth-nfree @ 1 - !
    end
end

# n bytes (whole pages) of the heap: the first free range that has them,
# else from its next address (0: none).
[* | n:int] -> [* | addr:ptr]
word cth-take
    let n in
        0
        let i in
            while i cth-nfree @ < do
                cth-free @ i HeapRange.[]
                let f:HeapRange in
                    f.len@ n >= if
                        f.at@
                        f.len@ n == if
                            i cth-free-del
                        else
                            f dup HeapRange.at@ n + HeapRange.at! f.len@ n - f.len!
                        end
                        ret
                    end
                end
                1 i+!
            end
        end
        cth-next @ n + cth-end @ > if 0 ret end
        cth-next @ dup n + cth-next swap !
    end
end

# A range of the heap given back: its pages dropped (zeros when taken
# again), merged with the free ranges it touches, the heap's next address
# lowered when it ends there.
[*, addr:int | n:int] -> [*]
word cth-give
    let a n in
        n 0 <= if ret end
        a n 3 syscall.mprotect drop
        a n 9 syscall.madvise drop
        a a n +
        let lo hi in
            # (the ranges it touches or overlaps, merged into it)
            0
            let i in
                while i cth-nfree @ < do
                    cth-free @ i HeapRange.[]
                    let f:HeapRange in
                        f.at@ hi <= f.at@ f.len@ + lo >= and if
                            f.at@ lo < if f.at@ lo! end
                            f.at@ f.len@ + hi > if f.at@ f.len@ + hi! end
                            i cth-free-del
                        else
                            1 i+!
                        end
                    end
                end
            end
            hi cth-next @ >= if
                cth-next lo !
                ret
            end
            # (kept by address)
            0
            let i in
                while i cth-nfree @ < and-if cth-free @ i HeapRange.[] HeapRange.at@ lo < end do
                    1 i+!
                end
                cth-free @ i HeapRange.[] dup HeapRange.size + cth-nfree @ i - HeapRange.size * copy-bytes
                cth-free @ i HeapRange.[] dup lo HeapRange.at! hi lo - HeapRange.len!
                cth-nfree cth-nfree @ 1 + !
            end
        end
    end
end

# An anonymous private mapping with no address asked, from the heap
# (zeros: a range given back had its pages dropped).
[*, addr:any, len:int, prot:int | flags:int] -> [*, result:any | handled:int]
word cth-mmap
    let addr len prot flags in
        addr 0 != if 0 0 ret end
        flags 0x0f band 2 != flags 0x20 band 0 == or if 0 0 ret end
        # (MAP_FIXED, MAP_32BIT, MAP_GROWSDOWN, MAP_HUGETLB, MAP_SYNC,
        # MAP_FIXED_NOREPLACE: made as they are)
        flags 0x1C0150 band if 0 0 ret end
        len 0 <= if -22 1 ret end
        len 4095 + -4096 band
        let n in
            n cth-take
            dup 0 == if drop -12 1 ret end
            prot 3 != if dup n prot syscall.mprotect drop end
            1
        end
    end
end

[*, addr:int | len:int] -> [*, result:int | handled:int]
word cth-munmap
    let a len in
        a cth-ours? not if 0 0 ret end
        a 4095 band 0 != len 0 <= or if -22 1 ret end
        a len 4095 + -4096 band cth-end @ a - min cth-give
        0 1
    end
end

# A mapping of the heap grown (in place when it ends at the heap's next
# address, else moved: MREMAP_MAYMOVE) or shrunk.
[*, old:int, oldlen:int, newlen:int | flags:int] -> [*, result:any | handled:int]
word cth-mremap
    let old ol nl flags in
        old cth-ours? not if 0 0 ret end
        old 4095 band 0 != nl 0 <= or flags 2 band 0 != or if -22 1 ret end
        ol 4095 + -4096 band nl 4095 + -4096 band
        let o n in
            n o <= if
                old n + o n - cth-give
                old 1 ret
            end
            old o + cth-next @ == old n + cth-end @ <= and if
                cth-next old n + !
                old 1 ret
            end
            flags 1 band 0 == if -12 1 ret end
            n cth-take
            dup 0 == if drop -12 1 ret end
            let new in
                old as ptr new o copy-bytes
                old o cth-give
                new 1
            end
        end
    end
end

# mmap, munmap or mremap compile-time code makes, served by the heap
# (handled 1, the call's result) when it is one of its (else 0: made as
# it is).
[*, nr:int, a0:int, a1:int, a2:int, a3:int, a4:int | a5:int] -> [*, result:any | handled:any]
word cth-syscall
    let nr a0 a1 a2 a3 a4 a5 in
        mem-fd @ 0 < cth-block @ 0 == or if 0 0 ret end
        # (a process compile-time code forked maps memory of its own: the
        # heap's list is this process's)
        syscall.getpid cth-pid @ != if 0 0 ret end
        nr 9 == if a0 a1 a2 a3 cth-mmap ret end
        nr 11 == if a0 a1 cth-munmap ret end
        nr 25 == if a0 a1 a2 a3 cth-mremap ret end
        # (a process of its own: fork, a clone without CLONE_VM)
        nr 57 == nr 56 == and-if a0 0x100 band 0 == end or
        nr 435 == and-if a0 as ptr @ 0x100 band 0 == end or if
            nr a0 a1 a2 a3 a4 a5 cth-fork ret
        end
        0 0
    end
end

# A process of its own made (the call given): the region (tables,
# stacks, code, data, heap) is a shared memfd's, so the child copies it
# into one of its own and maps that (cth-private) while the parent waits
# (a pipe), as fork's copy is the parent's memory when it forked.
[*, nr:int, a0:int, a1:int, a2:int, a3:int, a4:int | a5:int] -> [*, result:any | handled:any]
word cth-fork
    let nr a0 a1 a2 a3 a4 a5 in
        cth-vars 0x68 +
        let pb in
            pb 0x80000 syscall.pipe2 0 < if
                a0 a1 a2 a3 a4 a5 6 nr syscall 1 ret
            end
            pb @ 0xffffffff band pb @ 32 shr
            let rfd wfd in
                a0 a1 a2 a3 a4 a5 6 nr syscall
                dup 0 == if
                    rfd syscall.close drop
                    cth-private
                    wfd pb 1 syscall.write drop
                    wfd syscall.close drop
                    1 ret
                end
                wfd syscall.close drop
                dup 0 > if rfd pb 1 syscall.read drop end
                rfd syscall.close drop
                1
            end
        end
    end
end

# In a process compile-time code forked: the region copied into a memfd of
# its own (the parts the old one has data in) and mapped from it at the
# same places, the guard pages again, the parent's helper left (a C call
# starts one of its own), the heap its.
[*] -> [*]
word cth-private
    cth-vars 0x68 +
    let pb in
        "l2s\0" drop 1 syscall.memfd_create
        dup 0 < if drop ret end
        mem-fd @
        let new old in
            new mem-sized? not if new syscall.close drop ret end
            0
            let off in
                begin
                    old off 3 syscall.lseek
                    dup 0 < if drop break end
                    old over 4 syscall.lseek
                    let d h in
                        pb d ! pb 8 + d !
                        while
                            pb @ h < and-if
                                old pb new pb 8 + h pb @ - 0 syscall.copy_file_range 0 >
                            end
                        do end
                        h off!
                    end
                again
            end
            l2s-base @
            let r in
                r 0x34f800000 3 0x11 new 0 syscall.mmap drop
                r 0x34f800000 + 0x10000000 7 0x11 new 0x34f800000 syscall.mmap drop
                r 0x35f800000 + 0x40000000 3 0x11 new 0x35f800000 syscall.mmap drop
                r 0x39f800000 + 0x400000000 3 0x11 new 0x39f800000 syscall.mmap drop
            end
            tables-guard
            old syscall.close drop
            mem-fd new !
            helper-in @ if
                helper-in @ syscall.close drop helper-out @ syscall.close drop
                helper-in 0 ! helper-out 0 !
            end
            syscall.getpid cth-pid swap !
        end
    end
end

# The trap: a system call (rax and its arguments as syscall's) made, or for
# mmap, munmap, mremap, fork and a clone with no stack of its own handed to
# cth-syscall first, the registers kept but rax, rcx and r11 (as syscall
# keeps them); a clone onto a stack of its own returns there.
[*] -> [* | addr:ptr]
word cth-trap
    code-limit 0x200 +
    dup @ 0 != if ret end
    let d in
        ct-tb-n @
        let s in
            "    cmp rax, 9\n    je .mm\n    cmp rax, 11\n    je .mm\n    cmp rax, 25\n    je .mm\n" tb-append
            "    cmp rax, 57\n    je .mm\n    cmp rax, 56\n    je .clone\n    cmp rax, 435\n    je .clone3\n" tb-append
            "    syscall\n    ret\n" tb-append
            # (a child on a stack of its own returns there: the return address in it
            # where systrap-line has it, the kernel given the stack 136 bytes lower)
            ".clone:\n    test rsi, rsi\n    jz .mm\n    mov rcx, [rsp]\n    mov [rsi - 136], rcx\n    sub rsi, 136\n" tb-append
            "    syscall\n    lea rsi, [rsi + 136]\n    ret\n" tb-append
            ".clone3:\n    mov rcx, [rdi + 40]\n    test rcx, rcx\n    jz .mm\n    add rcx, [rdi + 48]\n" tb-append
            "    mov r11, [rsp]\n    mov [rcx - 136], r11\n    sub qword [rdi + 48], 136\n    syscall\n" tb-append
            "    test rax, rax\n    jz .c3\n    add qword [rdi + 48], 136\n.c3:\n    ret\n" tb-append
            ".mm:\n    pushfq\n    push rbx\n    push rcx\n    push rdx\n    push rsi\n" tb-append
            "    push rdi\n    push rbp\n    push r8\n    push r9\n    push r10\n    push r11\n    push r12\n" tb-append
            "    push r13\n    push r14\n    push r15\n    push rax\n    mov rbx, " tb-append cth-lock tb-dec
            "\n.spin:\n    mov ecx, 1\n    xchg rcx, [rbx]\n    test rcx, rcx\n    jz .got\n    pause\n    jmp .spin\n" tb-append
            ".got:\n    mov rbp, rsp\n    mov rcx, [rbx + 8]\n    lea rsp, [rcx + 0x40000]\n" tb-append
            "    lea r12, [rcx + 0x50000]\n    lea r13, [rcx + 0x60000]\n    sub r12, 56\n" tb-append
            "    mov rax, [rbp]\n    mov [r12 + 48], rax\n    mov rax, [rbp + 80]\n    mov [r12 + 40], rax\n" tb-append
            "    mov rax, [rbp + 88]\n    mov [r12 + 32], rax\n    mov rax, [rbp + 96]\n    mov [r12 + 24], rax\n" tb-append
            "    mov rax, [rbp + 48]\n    mov [r12 + 16], rax\n    mov rax, [rbp + 64]\n    mov [r12 + 8], rax\n" tb-append
            "    mov rax, [rbp + 56]\n    mov [r12], rax\n    mov rax, " tb-append &cth-syscall tb-dec
            "\n    call rax\n    mov rcx, [r12]\n    mov rax, [r12 + 8]\n    mov rsp, rbp\n    mov r11, " tb-append cth-lock tb-dec
            "\n    mov qword [r11], 0\n    test rcx, rcx\n    jz .raw\n    mov [rsp], rax\n    pop rax\n" tb-append
            "    pop r15\n    pop r14\n    pop r13\n    pop r12\n    pop r11\n    pop r10\n    pop r9\n    pop r8\n" tb-append
            "    pop rbp\n    pop rdi\n    pop rsi\n    pop rdx\n    pop rcx\n    pop rbx\n    popfq\n    ret\n" tb-append
            ".raw:\n    pop rax\n    pop r15\n    pop r14\n    pop r13\n    pop r12\n    pop r11\n    pop r10\n" tb-append
            "    pop r9\n    pop r8\n    pop rbp\n    pop rdi\n    pop rsi\n    pop rdx\n    pop rcx\n    pop rbx\n" tb-append
            "    popfq\n    syscall\n    ret\n" tb-append
            oa-resolver @ 0 oa-resolver swap !
            let ores in
                ct-tb s + ct-tb-n @ s - d as int d 0x1f8 oa-flat
                oa-resolver ores !
            end
            oa-free
            ct-tb-n s !
            0 == if "cannot make the trap of system calls at compile time" fail-tok end
        end
        d
    end
end

# The heap's bounds, its list of free ranges, the trap's stacks and the
# trap (at code-limit + 0x200).
[*] -> [*]
word cth-init
    mem-share
    cth-block @ 0 == if
        cth-block 0x60000 zero-pages !
        cth-free "cth-free" grow-table !
        cth-nfree 0 !
        l2s-base @ 0x39f800000 + dup cth-next swap ! 0x400000000 + cth-end swap !
        syscall.getpid cth-pid swap !
    end
    # (in each region: libl2s's contexts have one each, their labels too)
    "__l2s_systrap" cth-trap sym-add
end

# The lines of text from start to end but extern lines, with each syscall
# instruction a call of the trap (cth-trap: compile-time code's mappings
# are the heap's).
[*, start:ptr | end:ptr] -> [*]
word batch-text-ct
    let p e in
        while p e < do
            p
            let q in
                while q e < and-if q u8@ '\n' != end do
                    1 q+!
                end
                p q p - line-extern? not if
                    p q p - systrap-line '\n' tb-byte
                end
                q 1 + p!
            end
        end
    end
end

[* | c:int] -> [* | bool]
word asm-name-char?
    let c in
        c is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_' | '.' | '$' | '@' | '?']
    end
end

# A line of an :asm body, in the text buffer: a syscall instruction (after
# a label or not) as `call __l2s_systrap`, whose return address goes below the 128
# bytes under the stack pointer, which are the word's.
[*, addr:ptr | n:int] -> [*]
word systrap-line "lea rsp, [rsp - 128]\n    call __l2s_systrap\n    lea rsp, [rsp + 128]" syscall-as end

# A line of an :asm body, in the text buffer: a syscall instruction (after
# a label or not) as the text.
[*, addr:ptr, n:int, text:ptr | tn:int] -> [*]
word syscall-as
    let a n ta tn in
        0 0
        let i j in
            2 for
                while i n < and-if a i + u8@ is? [' ' | '\t'] end do 1 i+! end
                i j!
                while j n < and-if a j + u8@ asm-name-char? end do 1 j+! end
                # (a label: the instruction after it)
                j n < and-if a j + u8@ ':' == end r@ 2 == and if
                    j 1 + i!
                end
            end
            a i + j i - "syscall" lc-is?
            j n < if a j + u8@ is? [' ' | '\t' | ';'] else 1 end and if
                a i tb-append ta tn tb-append a j + n j - tb-append
            else
                a n tb-append
            end
        end
    end
end

# A word pointer's stub: `mov rdi, ENTRY; mov rax, ct-native-stub; jmp
# rax` (32 bytes), in the code region (rwx) above code-limit, so that
# compile-time asm reaches it with a call of 32 bits (`call NAME`, as its
# code is there), apart from the code being assembled.
[* | entry:Entry] -> [* | addr:ptr]
word ctx-stub
    ctx-stub-next @ 0 == if ctx-stub-next code-limit 0x400 + ! end
    ctx-stub-next @
    let p in
        p 32 + code-limit 0x100000 + > if "too many word pointers at compile time" fail-tok end
        ctx-stub-next p 32 + !
        p 0xBF48 u16!
        p 2 + over !
        drop
        p 10 + 0xB848 u16!
        p 12 + ctx-dispatch !
        p 20 + 0xE0FF u16!
        p
    end
end

# A word compile-time code runs or names is in the text put at the input's
# end (a q( ... )'s word or its block, made as the code around it was read),
# which is compiled now, where no definition is being read.
[*, addr:ptr | n:int] -> [* | bool]
word tail-late
    let a n in
        tail-n @ 0 == cur-def @ 0 != or wdepth @ 0 != or in-rword @ or if 0 ret end
        tail tail-n @ a n index_of 0 < if 0 ret end
        tail-n @ ct-alloc tail-n @
        let t tn in
            tail t tn copy-bytes
            tail t tn rs-moved
            tail-n 0 !
            lex-state tok-count @ file @ at-end @
            let c e l d mf t0 n0 tl otc of oa in
                ct-floor @ ct-args @ ct-eb-base @ emit-direct @ ct-rtstr @
                let ofl oargs oeb odir ort in
                    # (the stack below is the code's that runs)
                    ct-floor ct-sp @ ! ct-args 0 ! ct-eb-base ct-eb-n @ ! emit-direct 0 ! ct-rtstr 0 !
                    at-end 0 !
                    t tn "<quotations>" compile-text
                    ct-floor ofl ! ct-args oargs ! ct-eb-base oeb ! emit-direct odir ! ct-rtstr ort !
                end
                at-end oa !
                c e l d mf t0 n0 tl lex-leave
                tok-count otc ! file of !
            end
        end
        a n find-name 0 !=
    end
end

# &name in compile-time code: the word's entry, an integer that call and
# jmp run the word of.
[*, addr:ptr | n:int] -> [*]
word ct-word-ptr
    2dup find-name
    let a n e in
        e 0 == if a n sw-late e! end
        e 0 == if a n tail-late if a n find-name e! end end
        e 0 == if
            ct-tb-n @
            let s in
                "[ct-word-unavailable] unknown word '" tb-append a n tb-append
                "' referenced by pointer during compile-time execution" tb-append
                a n std-hint drop
                s tb-take str-text fail
            end
        end
        # (the value: its stub, native code's to call; see ctx-stub)
        e wp-stub cpush-int
    end
end

# The stub of the word's pointer (made at the first need, then kept).
[* | entry:Entry] -> [* | stub:ptr]
word wp-stub
    let e in
        e wp-value dup 0 == if
            drop
            wp-n @ wp-cap @ >= if
                wp-cap @ 2 * 16 max
                let cap in
                    cap WordStub.size * halloc
                    wp-tab @ if
                        wp-tab @ over wp-n @ WordStub.size * copy-bytes
                        wp-tab @ hfree
                    end
                    wp-tab swap ! wp-cap cap !
                end
            end
            e ctx-stub
            wp-tab @ wp-n @ WordStub.[] dup e WordStub.entry! WordStub.stub.addr over !
            wp-n wp-n @ 1 + !
        end
    end
end

# The entry of a value compile-time code's &name pushed (0: none).
[* | value:ptr] -> [* | entry:Entry]
word wp-entry
    0 0
    let v i hit in
        while i wp-n @ < hit 0 == and do
            wp-tab @ i WordStub.[] WordStub.stub@ v == if wp-tab @ i WordStub.[] WordStub.entry@ hit! end
            1 i+!
        end
        hit
    end
end

# The value &name pushes for an entry (0: none made yet).
[* | entry:Entry] -> [* | value:ptr]
word wp-value
    0 0
    let e i hit in
        while i wp-n @ < hit 0 == and do
            wp-tab @ i WordStub.[] WordStub.entry@ e == if wp-tab @ i WordStub.[] WordStub.stub@ hit! end
            1 i+!
        end
        hit
    end
end

# call or jmp given an entry &name pushed: the word run
# (after jmp's, the word that jumped ends).
[* | entry:Entry] -> [* | bool]
word ct-wp-call?
    let e:Entry in
        wp-n @ 0 == if 0 ret end
        e.name@ e.name_len@
        let a n in
            a n "call" s= a n "jmp" s= or not if 0 ret end
        end
        ct-sp @ Value.size - dup ct-floor @ < if drop 0 ret end
        dup Value.kind@ 0 != if drop 0 ret end
        Value.payload@ wp-entry dup 0 == if drop 0 ret end
        cpop drop drop
        ct-call
        e.name@ e.name_len@ "jmp" s= if ct-tail 1 ! end
        1
    end
end

# A word named in compile-time code.
[* | entry:Entry] -> [*]
word ct-word-ref
    dup Entry.flags@ 0x1000000000000 band if fv-ct end
    let e:Entry in
        e.kind@
        let kind in
            kind 1 == if
                # (registered and expanded as a macro, as in a body; the
                # definition being read ends after)
                e exp-spend
                wce-a @ wce-a 0 ! e const-announce wce-a swap !
                e.flags@ 0x80000 bor e.flags!
                # (its expansion's event when the body is compiled as it is
                # read)
                ct-cur-rec @ ct-reading @ == if
                    ct-target @ ct-target 0 !
                    "macro.expansion" ev-wanted? if
                        e tok @ tok-len @ e.body@ dup e.body_n@ + now-ns macro-event
                    end
                    ct-target swap !
                end
                tok e.body@ ! tok-len e.body_n@ !
                e const-log
                ct-token ret
            end
            kind 5 == if
                # (in a macro's body it runs when the body does, reading
                # its arguments from the input then and adding its text to
                # the body's output)
                cg-params @ 0 != if 29 e dict - cg-op ret end
                e expand-macro ret
            end
            # (the built-in of the name runs, unless the word's own
            # definition is preferred)
            e.name@ e.name_len@ ct-builtin-id dup 0 != if
                dup e prefer-def? not if
                    # (a definition of it may be preferred when it runs)
                    e.ct@ 0 != e.flags@ 3 band 0 == and over 115 != and if
                        dup tok @ tok-len @ ct-builtin-id == if
                            loc-add 16 shl bor
                        end
                        32 shl e dict - bor 25 swap cg-op ret
                    end
                    ct-builtin-op ret
                end
            end
            drop
            kind 6 == if
                e.flags@ 2 band if
                    # (a macro of code in a macro's body: run with it)
                    cg-params @ 0 != if 29 e dict - cg-op ret end
                    e ct-expand-macro ret
                end
                e.flags@ 1 band if
                    e imm-run ret
                end
            end
        end
        e tw-op e dict -
        e.name@ e.name_len@ tok @ tok-len @ s= if
            loc-add 32 shl bor
        end
        cg-op
    end
end

# The word's definition runs rather than the built-in id
# (emit is always the built-in; a definition in L2 runs when it is immediate,
# when it is an operator's (+, ==, pick, >r, ...), or when it is compile-only
# and not a stack, list or nil word).
[*, id:int | entry:Entry] -> [* | bool]
word prefer-def?
    let b e:Entry in
        e.ct@ 0 == b 115 == or if
            0 ret
        end
        e.flags@ 9 band if
            1 ret
        end
        b is? [11..17 | 20..30 | 33] if
            1 ret
        end
        e.flags@ 4 band if
            b 10 <= b is? [70..89] or b 99 == or b 120 == or b 121 == or
            b is? [130..141] or not
            ret
        end
        0
    end
end

# A part of the quotation being compiled.
[*, kind:int | value:any] -> [*]
word seg-push
    cg-segs cg-nsegs @ Value.[] rot rot val-put
    cg-nsegs cg-nsegs @ 1 + !
end

# The quotation's text since start, a part of it.
[* | start:int] -> [*]
word seg-text
    dup ct-tb-n @ < if
        dup ct-tb-n @ swap - qs-run-flush
        tb-take
        # (its text the source's, run by run between the escapes: its
        # tokens' origins there)
        qs-rn @ if
            o-init so-obn @
            let r b in
                qs-rn @ for
                    qs-runs @ qs-rn @ r@ - TextRun.[]
                    let q:TextRun in q.at@ 1 q.from@ q.len@ ob-add end
                end
                r b ob-take
                r
            end
        end
        qs-src 0 ! qs-rn 0 !
        12 swap seg-push
    else
        drop qs-src 0 ! qs-rn 0 !
    end
end

[*] -> [* | p:ptr:rax]
inline :asm qs-src { lea rax, [rel l2s_vars + 0xee8] } ;       # where the run of a quotation's literal
[*] -> [* | p:ptr:rax]
inline :asm qs-off { lea rax, [rel l2s_vars + 0xef0] } ;       # text being read starts in the source
                                        # (0: not known) and in the text
[*] -> [* | p:ptr:rax]
inline :asm qs-rn { lea rax, [rel l2s_vars + 0xfb0] } ;        # the runs read (offset, source, length)
[*] -> [* | p:ptr:rax]
inline :asm qs-runs { lea rax, [rel l2s_vars + 0x1100] } ;

# The run read, to the text's offset end.
[* | end:int] -> [*]
word qs-run-flush
    let e in
        qs-src @ and-if e qs-off @ > end if
            qs-runs @ 0 == if "qs-runs" grow-table qs-runs swap ! end
            qs-runs @ qs-rn @ TextRun.[]
            let q:TextRun in qs-off @ q.at! qs-src @ q.from! e qs-off @ - q.len! end
            qs-rn qs-rn @ 1 + !
        end
        qs-src 0 !
    end
end

# The length of $( ... )'s code, up to its ).
[*, addr:ptr | n:int] -> [* | n:int]
word splice-length
    1 0
    let a n depth i in
        while i n < do
            a i + u8@
            let c in
                c '(' == if
                    1 depth+!
                end
                c ')' == if
                    -1 depth+!
                    depth 0 == if
                        i ret
                    end
                end
                c '`' == if
                    1 i+!
                    while i n < and-if a i + u8@ '`' != end do
                        a i + u8@ '\\' == if
                            1 i+!
                        end
                        1 i+!
                    end
                end
                c is? ['\'' | '#'] if
                    a i + n i - lit-len 1 - i+!
                end
                c '"' == if
                    1 i+!
                    while i n < and-if a i + u8@ '"' != end do
                        a i + u8@ '\\' == if
                            1 i+!
                        end
                        1 i+!
                    end
                end
            end
            1 i+!
        end
        "unterminated $( in a quotation" fail-tok
    end
end

# Compiled as code (of a quotation's $( )).
[*, ptr | int] -> [*]
word ct-compile-text-read
    lex-keep
    let a n st in
        cur a ! src-end a n + ! mfloor mdepth @ !
        ct-seq 4 ct-expect
        st lex-back-counted
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[*, addr:ptr | n:int] -> [*]
word ct-compile-text
    pl-off @ pl-off 1 ! >r ct-compile-text-read r> pl-off swap !
end

# A byte that ends a token in a quotation.
[* | c:int] -> [* | bool]
word quote-sep?
    dup is_space? over single? or swap '`' == or
end

# p starts a token of the quotation starting at q0.
[*, p:ptr | q0:ptr] -> [* | bool]
word starts-token?
    let p q0 in
        p q0 == if
            1 ret
        end
        p 1 - u8@ quote-sep?
    end
end

# The length of the string or character literal, or of the comment (to its
# line's end), at addr in a quotation's n bytes: a token of the tokenizer's
# that is not the quotation's (no escape, $NAME or $( ) in it).
[*, addr:ptr | n:int] -> [* | k:int]
word lit-len
    let a n in
        a u8@ '#' == if
            0
            let i in
                while i n < and-if a i + u8@ '\n' != end do 1 i+! end
                i ret
            end
        end
        1
        let i in
            while i n < and-if a i + u8@ a u8@ != end do
                a i + u8@ '\\' == if 1 i+! end
                1 i+!
            end
            i 1 + n min
        end
    end
end

# The literal at p (n bytes left) copied to the text (tb-byte), its
# escapes as they are: p' past its closing quote (or the end).
[*, p:ptr | n:int] -> [* | p:ptr]
word qs-literal
    let p n in
        p u8@ p n +
        let q e in
            p u8@ tb-byte 1 p+!
            while p e < do
                p u8@
                let d in
                    d tb-byte 1 p+!
                    d '\\' == p e < and if p u8@ tb-byte 1 p+! continue end
                    d q == if p ret end
                end
            end
            p
        end
    end
end

# A quotation: its text, $NAME the argument of a macro's parameter (a
# token of its own), $( CODE ) the value CODE leaves, \` \$ \\ the
# character
[*] -> [*]
word ct-quote
    qs-src 0 ! qs-rn 0 !
    tok @ 1 + tok-len @ 2 - cg-nsegs @ ct-tb-n @
    let p n sfloor ts in
        tok @ 1 +
        let q0 in
            begin
                n 0 <= if
                    break
                end
                # (a string or character literal as it is: no escape, $NAME or
                # $( ) of the quotation in it)
                p u8@ is? ['"' | '\''] if
                    ct-tb-n @ ts == if qs-src p ! qs-off 0 ! qs-rn 0 ! end
                    p n qs-literal
                    let p2 in
                        n p2 p - - n! p2 p!
                    end
                    continue
                end
                p u8@ '\\' == n 1 > and if
                    p 1 + u8@
                    is? ['`' | '$' | '\\'] if
                        # (a run of its own: the character escaped is at
                        # its escape; the next run after it)
                        ct-tb-n @ ts - qs-run-flush
                        qs-src p ! qs-off ct-tb-n @ ts - !
                        1 p+! -1 n+!
                        p u8@ tb-byte
                        ct-tb-n @ ts - qs-run-flush
                        1 p+! -1 n+!
                        qs-src p ! qs-off ct-tb-n @ ts - !
                        continue
                    end
                    p u8@ tb-byte
                    1 p+! -1 n+!
                    continue
                end
                p u8@ is? ['"' | '\'' | '#'] if
                    p n lit-len
                    let k in
                        p u8@ '#' == if
                            # (a comment: dropped, the text's run goes on after it)
                            ct-tb-n @ ts - qs-run-flush
                            k p+! n k - n!
                            qs-src p ! qs-off ct-tb-n @ ts - !
                        else
                            k for
                                ct-tb-n @ ts == if qs-src p ! qs-off 0 ! qs-rn 0 ! end
                                p u8@ tb-byte
                                1 p+! -1 n+!
                            end
                        end
                    end
                    continue
                end
                p u8@ '$' == n 1 > and if
                    p 1 + u8@ '(' == if
                        ts seg-text
                        p 2 + n 2 - splice-length
                        dup p + 3 + over n swap - 3 - rep-suffix
                        dup 0 > if
                            let k sep mn len in
                                p 2 + k sep mn rep-seg
                                p k + 3 + len + p!
                                n k - 3 - len - n!
                            end
                            continue
                        end
                        drop drop drop
                        let k in
                            cg-n @
                            let jp in
                                5 0 cg-op
                                14 p 2 + k + loc-at 32 shl cg-n @ bor seg-push
                                0 pv-cop-unquote
                                p 2 + k ct-compile-text
                                1 pv-cop-unquote
                                15 0 cg-op
                                jp cg-n @ cg-patch
                            end
                            k 3 + p+! n k - 3 - n!
                        end
                        continue
                    end
                    p q0 starts-token? if
                        p 1 +
                        let s in
                            s
                            while dup p n + < and-if dup u8@ quote-sep? not end do
                                1 +
                            end
                            s -
                            let k in
                                ts seg-text
                                cg-mdepth @ 0 > if
                                    16 s k bind-ref seg-push
                                else
                                    s k ct-find-param
                                    dup -1 == if
                                        "unknown macro parameter" s k file @ tok-line @ fail-at
                                    end
                                    13 swap seg-push
                                end
                                k 1 + p+! n k - 1 - n!
                            end
                        end
                        continue
                    end
                end
                ct-tb-n @ ts == if qs-src p ! qs-off 0 ! qs-rn 0 ! end
                p u8@ tb-byte
                1 p+! -1 n+!
            again
        end
        ts seg-text
        11 cg-nsegs @ sfloor - cg-op
        cg-nsegs @ sfloor - for
            cg-segs cg-nsegs @ r@ - Value.[] val@ cg-op
        end
        cg-nsegs sfloor !
    end
end

# * 0, + 1, else -1.
[* | c:int] -> [* | min:int]
word star-char
    let c in
        c '*' == if
            0 ret
        end
        c '+' == if
            1 ret
        end
        -1
    end
end

# What follows a $( )'s ): a repetition's * or +,
# or a separator character and * or + (sep -1: none), the token ending
# there; len 0: not a repetition.
[*, addr:ptr | n:int] -> [*, sep:int, min:int | len:int]
word rep-suffix
    let a n in
        n 0 > if
            a u8@ star-char
            dup 0 >= if
                n 1 == a 1 + u8@ quote-sep? or if
                    -1 swap 1 ret
                end
            end
            drop
        end
        n 1 > if
            a u8@ single? if
                a 1 + u8@ star-char
                dup 0 >= if
                    n 2 == a 2 + u8@ quote-sep? or if
                        a u8@ swap 2 ret
                    end
                end
                drop
            end
        end
        -1 0 0
    end
end

# A part repeating the text of $( ) (addr k); its errors at the
# quotation's backtick (the token).
[*, addr:ptr, k:int, sep:int | min:int] -> [*]
word rep-seg
    40 ct-alloc
    let a k sep mn r:Repeat in
        tok @ r.at!
        a k rep-parts
        r.count!
        r.parts!
        sep r.sep!
        mn r.min!
        17 r seg-push
    end
end

# A $( ) of code inside a $( )* repetition in a quotation's text
# (0: none).
[*, addr:ptr, n:int | in-rep:int] -> [* | addr:ptr]
word rep-splice-at
    let p n inrep in
        begin
            n 1 > not if
                0 ret
            end
            p u8@ '\\' == if
                2 p+! -2 n+!
                continue
            end
            p u8@ '$' == p 1 + u8@ '(' == and if
                p 2 + n 2 - splice-length
                let k in
                    p k + 3 + n k - 3 - rep-suffix
                    let sep mn len in
                        len 0 == if
                            inrep if p ret end
                        else
                            p 2 + k 1 rep-splice-at
                            dup if ret end
                            drop
                        end
                        p k + 3 + len + p!
                        n k - 3 - len - n!
                    end
                end
                continue
            end
            1 p+! -1 n+!
        again
    end
end

# A $( CODE ) at addr in a repetition: the error at its $.
[* | addr:ptr] -> [*]
word splice-in-rep
    "[syntax-splice-invalid] `$( expr )` cannot be used inside a `$( ... )*` repetition"
    rot file @ File.start@
    let p q in
        p q >= p src-end @ < and if
            1
            let ln in
                while q p < do
                    q u8@ '\n' == if 1 ln+! end
                    1 q+!
                end
                dg-col p col-of ! dg-len 1 ! dg-line ln !
                0 0 file @ ln fail-at
            end
        end
        fail
    end
end noreturn

# A repetition's parts: text, $NAME, repetitions.
[*, addr:ptr | n:int] -> [*, segs:ptr | count:int]
word rep-parts
    qs-src 0 ! qs-rn 0 !
    cg-nsegs @ ct-tb-n @
    let p n sfloor ts in
        p
        let q0 in
            begin
                n 0 <= if
                    break
                end
                p u8@ '\\' == n 1 > and if
                    p 1 + u8@
                    is? ['`' | '$' | '\\'] if
                        # (as ct-quote's: the character escaped at its escape)
                        ct-tb-n @ ts - qs-run-flush
                        qs-src p ! qs-off ct-tb-n @ ts - !
                        1 p+! -1 n+!
                        p u8@ tb-byte
                        ct-tb-n @ ts - qs-run-flush
                        1 p+! -1 n+!
                        qs-src p ! qs-off ct-tb-n @ ts - !
                        continue
                    end
                    p u8@ tb-byte
                    1 p+! -1 n+!
                    continue
                end
                p u8@ is? ['"' | '\'' | '#'] if
                    p n lit-len
                    let k in
                        p u8@ '#' == if
                            # (a comment: dropped, the text's run goes on after it)
                            ct-tb-n @ ts - qs-run-flush
                            k p+! n k - n!
                            qs-src p ! qs-off ct-tb-n @ ts - !
                        else
                            k for
                                ct-tb-n @ ts == if qs-src p ! qs-off 0 ! qs-rn 0 ! end
                                p u8@ tb-byte
                                1 p+! -1 n+!
                            end
                        end
                    end
                    continue
                end
                p u8@ '$' == n 1 > and if
                    p 1 + u8@ '(' == if
                        p 2 + n 2 - splice-length
                        let k in
                            p k + 3 + n k - 3 - rep-suffix
                            let sep mn len in
                                len 0 == if
                                    p splice-in-rep
                                end
                                ts seg-text
                                p 2 + k sep mn rep-seg
                                p k + 3 + len + p!
                                n k - 3 - len - n!
                            end
                        end
                        continue
                    end
                    p q0 starts-token? if
                        p 1 +
                        let s in
                            s
                            while dup p n + < and-if dup u8@ quote-sep? not end do
                                1 +
                            end
                            s -
                            let k in
                                ts seg-text
                                16 s k bind-ref seg-push
                                k 1 + p+! n k - 1 - n!
                            end
                        end
                        continue
                    end
                end
                ct-tb-n @ ts == if qs-src p ! qs-off 0 ! qs-rn 0 ! end
                p u8@ tb-byte
                1 p+! -1 n+!
            again
        end
        ts seg-text
        cg-nsegs @ sfloor - Value.size * ct-alloc
        let segs in
            cg-segs sfloor Value.[] segs cg-nsegs @ sfloor - Value.size * copy-bytes
            segs cg-nsegs @ sfloor -
            cg-nsegs sfloor !
        end
    end
end

# The names the parts' $NAME use (in repetitions too).
[*, segs:Value, n:int | list:CtList] -> [*]
word seg-names
    let segs n l in
        n for
            segs n r@ - Value.[] val@
            let sk sa in
                sk 16 == if
                    l 1 sa @ list-index 0 < if
                        l 1 sa @ list-push
                    end
                end
                sk 17 == if
                    sa Repeat.parts@ sa Repeat.count@ l seg-names
                end
            end
        end
    end
end

# The parts' text, on the text being made.
[*, segs:Value | n:int] -> [*]
word segs-render
    let segs n in
        n for
            segs n r@ - Value.[] val@
            let sk sa in
                sk 12 == if
                    4 sa ro-note
                    sa as StrRec str-text tb-append
                end
                sk 16 == if
                    sa splice-value ct-render
                end
                sk 17 == if
                    sa rep-render
                end
            end
        end
    end
end

# A $NAME's value, spliced (a repetition group's
# binding only in a $( )* of its own).
[* | rec:ptr] -> [*, kind:int | payload:any]
word splice-value
    dup bind-value
    let r k v in
        k 2 == r @ str-text 0 bind-find 0 != and if
            ct-tb-n @
            let s in
                "[syntax-splice-invalid] '$" tb-append r @ str-text tb-append
                "' is repeated (bound by a $( )* group); splice it inside $( ... )*" tb-append
                s tb-take str-text rw-error
            end
        end
        k v
    end
end

# A repetition's error, at its quotation.
[*, rec:Repeat, msg-addr:ptr | msg-len:int] -> [*]
word rep-fail
    let r:Repeat ma mn in
        r.at@ dup addr-place
        let q f p in
            f 0 == if ma mn fail-tok end
            dg-col q col-of ! dg-len 1 !
            f p file-line-of dg-line over !
            let ln in
                ma mn 0 0 f ln fail-at
            end
        end
    end
end noreturn

# A repetition's text: its parts once per value of the names
# bound to lists it uses, the separator between.
[* | rec:any] -> [*]
word rep-render
    list-make list-make -1 0
    let r:Repeat names:CtList reps:CtList count i in
        r.parts@ r.count@ names seg-names
        while i names.count@ < do
            names i list-at Value.payload@
            dup str-text 0 bind-find
            dup 0 != if
                dup Binding.value.kind@ 2 == if
                    Binding.value.payload@
                    count -1 == if
                        dup @ count!
                    end
                    dup @ count != if
                        r "$( ... )* repeats bindings of different lengths" rep-fail
                    end
                    reps rot rot list-push
                else
                    drop drop
                end
            else
                drop drop
            end
            1 i+!
        end
        reps.count@ 0 == if
            r "$( ... )* repeats nothing: it uses no binding from a repetition group" rep-fail
        end
        count r.min@ < if
            r "$( ... )+ needs at least one repetition" rep-fail
        end
        0
        let k in
            while k count < do
                k 0 > if
                    32 tb-byte
                    r.sep@ 0 >= if
                        r.sep@ tb-byte 32 tb-byte
                    end
                end
                ct-bind-n @ 0
                let obn j in
                    while j reps.count@ < do
                        reps j list-at val@
                        k list-at val@ bind-push
                        1 j+!
                    end
                    r.parts@ r.count@ segs-render
                    ct-bind-n obn !
                end
                1 k+!
            end
        end
    end
end

# The body compiled (once): its frame's cells, its number of
# operations, the operations.
[* | rec:CtBody] -> [* | code:ptr]
word ct-code
    let r:CtBody in
        r.code@ 0 == if
            # (its compile failed, the error told: the compile ends at the
            # error, not told again)
            r ct-failed? if dg-errs @ if dg-finish end end
            r ct-failed-add ct-ran-n 1 +!
            r cd-on @ if cd-compile else ct-compile end r.code!
            ct-failed-n ct-failed-n @ 1 - !
        end
        r.code@
    end
end

[*] -> [* | p:ptr:rax]
inline :asm ct-failed { lea rax, [rel l2s_vars + 0x4518] } ;    # the bodies being compiled, the innermost last (cells; an
[*] -> [* | p:ptr:rax]
inline :asm ct-failed-n { lea rax, [rel l2s_vars + 0x4520] } ;  # error that ended one leaves it there: a body that failed)

[* | rec:CtBody] -> [*]
word ct-failed-add
    ct-failed @ 0 == if "ct-failed" grow-table ct-failed swap ! end
    ct-failed @ ct-failed-n @ 8 * + swap !
    ct-failed-n ct-failed-n @ 1 + !
end

[* | rec:CtBody] -> [* | bool]
word ct-failed?
    ct-failed @ 0 == if drop 0 ret end
    ct-failed-n @
    let r k in
        0
        let i in
            while i k < do
                ct-failed @ i 8 * + @ r == if 1 ret end
                1 i+!
            end
        end
        0
    end
end

# The word's code to run at compile time.  Compiled from its text the
# first time, which runs the immediate words in it again: when the parser
# read it for the program already (which reads a word once), what they print
# then is dropped.
[* | entry:Entry] -> [* | code:ptr]
word ct-code-of
    dup Entry.ct@ ct-plain @
    let e:Entry r:CtBody pl in
        ct-plain e rm-plain? !
        r.code@ 0 == if e "getenv" std-word? if ct-getenv-code r.code! end end
        r.code@ 0 == e.label@ -1 != and mute-fd @ 0 == and if
            1 syscall.dup
            dup 0 >= if
                "/dev/null" drop 1 0 syscall.open
                dup 0 >= if
                    let sv nf in
                        nf 1 syscall.dup2 drop
                        nf syscall.close drop
                        mute-fd sv 1 + !
                        r ct-code
                        unmute
                    end
                    ct-plain pl !
                    ret
                end
                drop syscall.close drop
            else
                drop
            end
        end
        r ct-code
        ct-plain pl !
    end
end

[*] -> [* | p:ptr:rax]
inline :asm mute-fd { lea rax, [rel l2s_vars + 0x3628] } ;   # stdout's copy (+1) while what a word reread prints is dropped

# stdout back (see ct-code-of).
[*] -> [*]
word unmute
    mute-fd @ if
        mute-fd @ 1 - dup 1 syscall.dup2 drop syscall.close drop
        mute-fd 0 !
    end
end

# A body compiled (see ct-compile-body), with the control
# frames and labels of compile-time code in it its own.
[* | rec:CtBody] -> [* | code:ptr]
word ct-compile
    ct-target @ cgf-floor @ cg-loopf @ cg-labfloor @ cg-lfixfloor @ rw-off @ ct-cur-rec @ rw-snap @
    let r ot ocf olf olb olx orw ocr osn in
        ct-cur-rec r !
        r rw-for-record
        ct-target 1 !
        cgf-floor cgf-n @ ! cg-loopf cgf-n @ !
        cg-labfloor cg-nlab @ ! cg-lfixfloor cg-nlfix @ !
        r ct-compile-body
        cgf-n @ cgf-floor @ > if
            "a block compile-time code opened is not closed" fail-tok
        end
        dup cg-resolve
        cg-nlab cg-labfloor @ ! cg-nlfix cg-lfixfloor @ !
        ct-target ot ! cgf-floor ocf ! cg-loopf olf !
        cg-labfloor olb ! cg-lfixfloor olx ! rw-off orw ! osn rw-in
        ct-cur-rec ocr !
    end
end

[* | CtBody] -> [* | ptr]
word ct-compile-body-read
    lex-keep
    cg-base @ cg-n @ cg-locfloor @ cg-slots @ cg-slot @ cg-params @ cg-else @
    cg-loop @ cg-cont @ cg-fixfloor @ cg-mdepth @ cg-loopm @ cg-mtop @ ctb-floor @
    cli-floor @
    let r:CtBody st ob ocn olf osl osn opa oel olp oct off omd olm omt ocf
            ocl in
        # (the loops of the body around it hidden from it)
        cli-floor cli-n @ !
        cg-mdepth 0 ! cg-loopm 0 ! cg-mtop 0 !
        ctb-floor ctb-n @ !
        cg-base cg-base @ cg-n @ CgOp.[] ! cg-n 0 !
        cg-locfloor cg-nloc @ ! cg-slots 0 ! cg-slot 0 !
        cg-params r.params@ ! cg-else -1 ! cg-loop 0 !
        cur r.start@ ! src-end r.end@ ! lineno r.line@ ! file r.file@ !
        mfloor mdepth @ !
        ct-seq r sa-eof-check r.ends@ ct-expect
        cd-on @ if cd-point end
        # (a word's body ended before the end the look ahead took for its
        # last (ct-word-ahead-scan goes on past an end of no block): an end
        # after it is one at the top level, an error) (static-assert's: where
        # its body ended is noted, see sa-body-end)
        r.until@ -1 == if r sa-body-end else
            r.ends@ 0 == r.until@ 0 != and if r.until@ ct-stray-end end
        end
        7 0 cg-op
        cg-n @ CgOp.size * CgCode.ops.offset + ct-alloc
        dup cg-slots @ CgCode.cells!
        dup cg-n @ CgCode.count!
        cg-base @ over CgCode.ops.addr cg-n @ CgOp.size * copy-bytes
        cg-base ob ! cg-n ocn ! cg-locfloor olf ! cg-slots osl ! cg-slot osn !
        cg-params opa ! cg-else oel ! cg-loop olp ! cg-cont oct ! cg-fixfloor off !
        cg-mdepth omd ! cg-loopm olm ! cg-mtop omt !
        ctb-n ctb-floor @ ! ctb-floor ocf !
        cli-n cli-floor @ ! cli-floor ocl !
        # (the body's text read: not the parser's tokens)
        st lex-back
    end
end

# The tokens up to limit, after a compile-time word's body: an end among
# them is the parser's error.
[* | limit:ptr] -> [*]
word ct-stray-end
    let lim in
        begin
            token
            tok-len @ 0 == tok @ lim >= or if ret end
            "end" tok= if
                ct-tb-n @
                let s in
                    # (outside the definition)
                    cur-def 0 !
                    "[parser-unexpected-end] unexpected 'end'" tb-append
                    s tok-line @ tok-column tok-len @ pattern-error-at
                end
            end
        again
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[* | CtBody] -> [* | ptr]
word ct-compile-body
    pl-off @ pl-off 1 ! >r ct-compile-body-read r> pl-off swap !
end

# ---- match in compile-time code
#
# A match tests the input that follows: the first clause whose pattern
# fits the next values (a token, or a quotation as Syntax) takes them, and
# its $NAME bindings are in force in its body.  A pattern is its elements
# (MatchElem), a clause its alternatives (ClausePat).

[*] -> [* | p:ptr:rax]
inline :asm ct-bind-n { lea rax, [rel l2s_vars + 0x300] } ;    # the bindings in force,
[*] -> [* | p:ptr:rax]
inline :asm ct-save-n { lea rax, [rel l2s_vars + 0x308] } ;    # the clauses entered,
[*] -> [* | p:ptr:rax]
inline :asm mi-n { lea rax, [rel l2s_vars + 0x310] } ;         # the values the match read and
[*] -> [* | p:ptr:rax]
inline :asm mi-done { lea rax, [rel l2s_vars + 0x318] } ;      # whether the input ended there,
[*] -> [* | p:ptr:rax]
inline :asm mt-floor { lea rax, [rel l2s_vars + 0x320] } ;     # the first binding the pattern sees,
[*] -> [* | p:ptr:rax]
inline :asm cg-mdepth { lea rax, [rel l2s_vars + 0x328] } ;    # the matches the body being
[*] -> [* | p:ptr:rax]
inline :asm cg-loopm { lea rax, [rel l2s_vars + 0x330] } ;     # compiled is in (at its innermost
[*] -> [* | p:ptr:rax]
inline :asm cg-mtop { lea rax, [rel l2s_vars + 0x338] } ;      # loop), whether a [ may start a
[*] -> [* | p:ptr:rax]
inline :asm cg-npat { lea rax, [rel l2s_vars + 0x340] } ;      # clause, a pattern's tokens
[*] -> [* | p:ptr:rax]
inline :asm in-rword { lea rax, [rel l2s_vars + 0x348] } ;     # a word's body is compiled into
[*] -> [* | p:ptr:rax]
inline :asm ct-taint { lea rax, [rel l2s_vars + 0x350] } ;     # the program; it uses a
[*] -> [* | p:ptr:rax]
inline :asm taint-name { lea rax, [rel l2s_vars + 0x358] } ;   # compile-only word (the first:
[*] -> [* | p:ptr:rax]
inline :asm taint-len { lea rax, [rel l2s_vars + 0x360] } ;    # its name, file and line)
[*] -> [* | p:ptr:rax]
inline :asm taint-file { lea rax, [rel l2s_vars + 0x368] } ;
[*] -> [* | p:ptr:rax]
inline :asm taint-line { lea rax, [rel l2s_vars + 0x370] } ;
[*] -> [* | p:ptr:rax]
inline :asm taint-col { lea rax, [rel l2s_vars + 0x910] } ;
[*] -> [* | p:ptr:rax]
inline :asm lexscan { lea rax, [rel l2s_vars + 0x918] } ;
[*] -> [* | p:ptr:rax]
inline :asm qerr { lea rax, [rel l2s_vars + 0xf00] } ;
[*] -> [* | p:ptr:rax]
inline :asm tl-op { lea rax, [rel l2s_vars + 0xf10] } ;
[*] -> [* | p:ptr:rax]
inline :asm cimp-a { lea rax, [rel l2s_vars + 0xf18] } ;       # the last cimport's declarations: their
[*] -> [* | p:ptr:rax]
inline :asm cimp-e { lea rax, [rel l2s_vars + 0xf20] } ;       # text (start, end), its line's start in
[*] -> [* | p:ptr:rax]
inline :asm cimp-ls { lea rax, [rel l2s_vars + 0xf28] } ;      # its file, and the file
[*] -> [* | p:ptr:rax]
inline :asm cimp-f { lea rax, [rel l2s_vars + 0xf30] } ;
[*] -> [* | p:ptr:rax]
inline :asm cimp-tab { lea rax, [rel l2s_vars + 0xf38] } ;     # each cimport's (CImport)
[*] -> [* | p:ptr:rax]
inline :asm cimp-n { lea rax, [rel l2s_vars + 0xf40] } ;
[*] -> [* | p:ptr:rax]
inline :asm ains-tab { lea rax, [rel l2s_vars + 0xf48] } ;     # the prefixes an import's alias put in its
[*] -> [* | p:ptr:rax]
inline :asm ains-n { lea rax, [rel l2s_vars + 0xf50] } ;       # text (Text)        # the top-level form is compile-time code's op
[*] -> [* | p:ptr:rax]
inline :asm mb-live { lea rax, [rel l2s_vars + 0xf08] } ;      # a macro's body being read: its depth + 1         # the error is a quotation's (the parse goes on)      # the file read ahead for its strings
[*] -> [* | p:ptr:rax]
inline :asm ct-cstack { mov rax, [rel l2s_vars + 0x3370] } ;    # the compile-time words running (entries)
[*] -> [* | p:ptr:rax]
inline :asm rec-term { lea rax, [rel l2s_vars + 0x920] } ;     # the retry limit a recovery reached (0: none)
[*] -> [* | p:ptr:rax]
inline :asm ct-locs { mov rax, [rel l2s_vars + 0x3378] } ;      # places of built-ins' calls in compiled
                                        # compile-time code (CtPlace)
[*] -> [* | p:ptr:rax]
inline :asm ct-nlocs { lea rax, [rel l2s_vars + 0x928] } ;
[*] -> [* | p:ptr:rax]
inline :asm ct-op-loc { lea rax, [rel l2s_vars + 0x930] } ;    # the built-in running: its place (0: none)
[*] -> [* | p:ptr:rax]
inline :asm ct-cfloor { lea rax, [rel l2s_vars + 0x938] } ;    # the words of ct-cstack the stack note shows
                                        # from (handlers run on their own)
[*] -> [* | p:ptr:rax]
inline :asm pend-n { lea rax, [rel l2s_vars + 0x940] } ;       # an error being dispatched to handlers,
[*] -> [* | p:ptr:rax]
inline :asm pend-term { lea rax, [rel l2s_vars + 0x948] } ;    # as printed (pend-buf), and whether
[*] -> [* | p:ptr:rax]
inline :asm pend-buf { mov rax, [rel l2s_vars + 0x32c8] } ;     # the dispatch is terminal
[*] -> [* | p:ptr:rax]
inline :asm cs-n { lea rax, [rel l2s_vars + 0x968] } ;         # frames in ct-cstack: a word's entry, or a
                                        # built-in's place (with bit 62)
[*] -> [* | p:ptr:rax]
inline :asm rec-done { lea rax, [rel l2s_vars + 0x950] } ;      # the error was dispatched to handlers
[*] -> [* | p:ptr:rax]
inline :asm bi-depth { lea rax, [rel l2s_vars + 0x970] } ;      # the stack's depth as the built-in running began
[*] -> [* | p:ptr:rax]
inline :asm dg-nostack { lea rax, [rel l2s_vars + 0x978] } ;     # no compile-time stack note for the next error
[*] -> [* | p:ptr:rax]
inline :asm dg-xa { lea rax, [rel l2s_vars + 0x980] } ;        # a note after the context's for the next error (text, length)
[*] -> [* | p:ptr:rax]
inline :asm dg-xn { lea rax, [rel l2s_vars + 0x988] } ;
[*] -> [* | p:ptr:rax]
inline :asm pr-tok { lea rax, [rel l2s_vars + 0x990] } ;       # the last priority directive (token, length, line, file)
[*] -> [* | p:ptr:rax]
inline :asm pr-len { lea rax, [rel l2s_vars + 0x998] } ;
[*] -> [* | p:ptr:rax]
inline :asm pr-line { lea rax, [rel l2s_vars + 0x9a0] } ;
[*] -> [* | p:ptr:rax]
inline :asm pr-file { lea rax, [rel l2s_vars + 0x9a8] } ;
[*] -> [* | p:ptr:rax]
inline :asm dg-fa { lea rax, [rel l2s_vars + 0x9b0] } ;        # the block note for the next error, when no block
[*] -> [* | p:ptr:rax]
inline :asm dg-fn { lea rax, [rel l2s_vars + 0x9b8] } ;        # the parser has open is its (text, length)
[*] -> [* | p:ptr:rax]
inline :asm dg-pa { lea rax, [rel l2s_vars + 0x9c0] } ;        # the next error's place is in this text, not
[*] -> [* | p:ptr:rax]
inline :asm dg-pn { lea rax, [rel l2s_vars + 0x9c8] } ;        # a file: its name (alone, without notes)
[*] -> [* | p:ptr:rax]
inline :asm rec-f { lea rax, [rel l2s_vars + 0x958] } ;        # and its place (file, line; 0: the
[*] -> [* | p:ptr:rax]
inline :asm rec-ln { lea rax, [rel l2s_vars + 0x960] } ;       # token's)
[*] -> [* | p:ptr:rax]
inline :asm irecs { mov rax, [rel l2s_vars + 0x3380] } ;        # each word's first recursive inline call (as a taint)
[*] -> [* | p:ptr:rax]
inline :asm lstp { mov rax, [rel l2s_vars + 0x3390] } ;         # each list literal open: its line and column
[*] -> [* | p:Taint:rax]
inline :asm taints { mov rax, [rel l2s_vars + 0x3368] } ;     # each word's first compile-only word
[*] -> [* | p:ptr:rax]
inline :asm ct-pend-n { lea rax, [rel l2s_vars + 0x378] } ;    # definitions compile-time code made,
[*] -> [* | p:ptr:rax]
inline :asm ct-pend { mov rax, [rel l2s_vars + 0x3198] } ;      # read at the next top-level form

[*] -> [* | p:ptr:rax]
inline :asm ct-binds { mov rax, [rel l2s_vars + 0x3158] } ;     # (Binding)
[*] -> [* | p:ptr:rax]
inline :asm ct-saves { mov rax, [rel l2s_vars + 0x3160] } ;     # (ClauseSave)
[*] -> [* | p:ptr:rax]
inline :asm ct-mi { mov rax, [rel l2s_vars + 0x3168] } ;        # (MatchInput)
[*] -> [* | p:ptr:rax]
inline :asm cg-pat { mov rax, [rel l2s_vars + 0x3170] } ;       # address, length

# The input's state (7 cells).
[* | state:LexState] -> [*]
word lex-save
    let m:LexState in
        cur @ m.cur! src-end @ m.end! lineno @ m.line! mdepth @ m.depth!
        tok @ m.tok! tok-len @ m.tok_len! tok-line @ m.tok_line!
    end
end

[* | LexState] -> [*]
word lex-load
    pi-look
    let m:LexState in
        cur m.cur@ ! src-end m.end@ ! lineno m.line@ ! mdepth m.depth@ !
        tok m.tok@ ! tok-len m.tok_len@ ! tok-line m.tok_line@ !
    end
end

global lx-free      # the records lex-back gave back, the first 8 bytes of each the next

# The input's state in a record of its own, for one lex-back or lex-drop:
# all a look ahead, or a text read on its own, changes of it.
[*] -> [* | st:LexKept]
word lex-keep
    lx-free @ dup if lx-free over @ ! else drop 80 halloc end
    let m:LexKept in
        m.state.addr lex-save
        tok-count @ m.tokens! mfloor @ m.mfloor! file @ m.file!
        m
    end
end

# The state put back (the tokens read since then are read again), the
# record given back.
[* | st:LexKept] -> [*]
word lex-back
    let m:LexKept in
        tok-count m.tokens@ !
        m lex-back-counted
    end
end

# The same, the tokens read since then counted as read.
[* | st:LexKept] -> [*]
word lex-back-counted
    let m:LexKept in
        m.state.addr lex-load
        mfloor m.mfloor@ ! file m.file@ !
        m lex-drop
    end
end

# The record given back, the input as it is.
[* | st:LexKept] -> [*]
word lex-drop
    let m:LexKept in lx-free @ m.state.cur! m lx-free! end
end

# A clause entered.
[*] -> [* | save:ClauseSave]
word save-push
    ct-saves ct-save-n @ ClauseSave.[]
    ct-save-n ct-save-n @ 1 + !
end

[*] -> [* | ClauseSave]
word save-top ct-saves ct-save-n @ 1 - ClauseSave.[] end

# The innermost clause left, its bindings gone.
[*] -> [*]
word m-leave
    ct-save-n @ 0 > if
        ct-bind-n save-top @ !
        ct-save-n ct-save-n @ 1 - !
    end
end

[*, name-rec:any, kind:int | payload:any] -> [*]
word bind-push
    ct-binds ct-bind-n @ Binding.[]
    let r k v e:Binding in
        r e.name!
        e.value.addr k v val-put
    end
    ct-bind-n ct-bind-n @ 1 + !
end

# The newest binding of the name from floor on (0:
# none).
[*, addr:ptr, n:int | floor:int] -> [* | binding:Binding]
word bind-find
    let a n fl in
        ct-bind-n @
        begin
            1 -
            dup fl < if
                drop 0 ret
            end
            dup ct-binds swap Binding.[]
            dup Binding.name@ str-text a n s= if
                nip ret
            end
            drop
        again
    end
end

# $NAME in code: the name and its macro parameter (-1: none).
[*, addr:ptr | n:int] -> [* | rec:NameUse]
word bind-ref
    NameUse.size ct-alloc
    let a n r:NameUse in
        a n ct-str r.name!
        a n ct-find-param r.param!
        r
    end
end

# The binding's value, else the macro's argument.
[* | rec:any] -> [*, kind:int | payload:any]
word bind-value
    let r:NameUse in
        r.name@ str-text 0 bind-find
        dup 0 != if
            Binding.value.addr val@ ret
        end
        drop
        r.param@ dup 0 >= if
            ct-args @ swap Value.[] val@ ret
        end
        drop
        "compile-time code: an unbound name" r.name@ str-text file @ tok-line @ fail-at
    end
end

# A quotation's text, \` \\ \$ read as the character.
[*, addr:ptr | n:int] -> [* | rec:StrRec]
word quote-text
    ct-tb-n @
    let a n s in
        while n 0 > do
            a u8@ is? ['"' | '\'' | '#'] if
                a n lit-len
                let k in
                    a u8@ '#' != if a k tb-append end
                    k a+! n k - n!
                end
                continue
            end
            a u8@ '\\' == n 1 > and if
                a 1 + u8@
                is? ['`' | '\\' | '$'] if
                    1 a+! -1 n+!
                end
            end
            a u8@ tb-byte
            1 a+! -1 n+!
        end
        s tb-take
    end
end

# The next input value read.
[*] -> [*]
word mi-read
    token
    tok-len @ 0 == if
        mi-done 1 ! ret
    end
    ct-mi mi-n @ MatchInput.[]
    let m:MatchInput in
        tok @ u8@ '`' == and-if bq-tok? end if
            m.value.addr 4 tok @ 1 + tok-len @ 2 - quote-text val-put
        else
            m.value.addr 3 tok-value val-put
        end
        m.after.addr lex-save
    end
    mi-n mi-n @ 1 + !
end

# Input value i.
[* | i:int] -> [*, kind:int, payload:any | bool]
word mi-get
    let i in
        while i mi-n @ >= mi-done @ not and do
            mi-read
        end
        i mi-n @ < if
            ct-mi i MatchInput.[] MatchInput.value.addr val@ 1
        else
            0 0 0
        end
    end
end

# The text as an integer literal.
[*, addr:ptr | n:int] -> [*, value:int | bool]
word text-int
    tok @ tok-len @
    let a n ot otl in
        tok a ! tok-len n !
        parse-number
        tok ot ! tok-len otl !
    end
end

[*, ptr | int] -> [*, float | bool]
word text-float
    tok @ tok-len @
    let a n ot otl in
        tok a ! tok-len n !
        parse-float
        tok ot ! tok-len otl !
    end
end

[*, addr:ptr | n:int] -> [* | bool]
word ident-text?
    let a n in
        n 0 == if
            0 ret
        end
        a u8@ digit-value 10 < if
            0 ret
        end
        n for
            a n + r@ - u8@
            let c in
                c is_alnum? c '_' == or c 0x80 >= or not if
                    0 ret
                end
            end
        end
        1
    end
end

# The text is an integer as a match's constraints read one: a sign, 0x 0b 0o,
# digits with single _ between them, in 64 bits (a text, not a token: nothing
# out of range is an error).
[*, addr:ptr | n:int] -> [* | bool]
word int-lexeme?
    0 0 10 0 1
    let a n i neg base v und in
        n 0 == if 0 ret end
        a u8@ '+' == a u8@ '-' == or if
            a u8@ '-' == neg! 1 i!
        end
        n i - 2 >= and-if a i + u8@ '0' == end if
            a i + 1 + u8@ 32 bor
            dup 'x' == if 16 base! end
            dup 'b' == if 2 base! end
            'o' == if 8 base! end
            base 10 != if 2 i+! end
        end
        i n >= if 0 ret end
        while i n < do
            a i + u8@
            let c in
                c '_' == if
                    und if 0 ret end
                    1 und!
                else
                    c digit-value
                    let d in
                        d base >= if 0 ret end
                        # (past 2**63: no integer)
                        1 62 shl base 2 / / v u-below if 0 ret end
                        v base * d + v!
                        1 63 shl v u-below if 0 ret end
                    end
                    0 und!
                end
            end
            1 i+!
        end
        und if 0 ret end
        neg not v 1 63 shl == and if 0 ret end
        1
    end
end

# [+-]?(D+.D*|.D+)([eE][+-]?D+)?, as a match's constraints read a float.
[*, addr:ptr | n:int] -> [* | bool]
word float-lexeme?
    0
    let a n i in
        n 0 > and-if a u8@ '+' == a u8@ '-' == or end if 1 i! end
        i
        let st in
            while i n < and-if a i + u8@ c-digit? end do 1 i+! end
            i st -
            i n < and-if a i + u8@ '.' == end not if drop 0 ret end
            1 i+!
            i
            let before st2 in
                while i n < and-if a i + u8@ c-digit? end do 1 i+! end
                before 0 == i st2 == and if 0 ret end
            end
        end
        i n < and-if a i + u8@ 32 bor 'e' == end if
            1 i+!
            i n < and-if a i + u8@ is? ['+' | '-'] end if 1 i+! end
            i n < and-if a i + u8@ c-digit? end not if 0 ret end
            while i n < and-if a i + u8@ c-digit? end do 1 i+! end
        end
        i n ==
    end
end

# The lexeme is of constraint c (2 to 8).
[*, addr:ptr, n:int | c:int] -> [* | bool]
word lexeme-kind?
    let a n c in
        c 2 == if
            a n ident-text? ret
        end
        a n int-lexeme?
        a n float-lexeme? over not and
        n 2 >= and-if
            a u8@ '"' == a n + 1 - u8@ '"' == and
        end
        n 3 >= and-if
            a u8@ '\'' == a n + 1 - u8@ '\'' == and
        end
        let int flt str chr in
            c
            match
                [3] => int
                [4] => flt
                [5] => int flt or
                [6] => str
                [7] => chr
                [_] => int flt or str or chr or
            end
        end
    end
end

[*, kind:int, payload:any | c:int] -> [* | bool]
word fits-constraint?
    let k v c in
        c 2 < if
            1 ret
        end
        c 9 == if
            k 4 == ret
        end
        k 3 != if
            0 ret
        end
        v @ str-text c lexeme-kind?
    end
end

# An integer in the range, a character in one of characters.
[*, addr:ptr, n:int | el:MatchElem] -> [* | bool]
word range-fits?
    let a n el:MatchElem in
        el.constraint@ 7 == if
            a u8@ '\'' == if a n text-value else 0 0 end not if drop 0 ret end
            dup el.lo@ >= swap el.hi@ <= and ret
        end
        a n text-int not if
            drop 0 ret
        end
        dup el.lo@ >= swap el.hi@ <= and
    end
end

# The value fits a token, * or a range.
[*, kind:int, payload:any | el:MatchElem] -> [* | bool]
word elem-fits?
    let k v el:MatchElem in
        el.kind@ 1 == if
            1 ret
        end
        k 3 != if
            0 ret
        end
        el.kind@ 0 == if
            v @ str-text el.text@ str-text s= ret
        end
        v @ str-text el range-fits?
    end
end

[* | alt:ClauseAlt] -> [*, elems:MatchElem | n:int]
inline word alt@ dup ClauseAlt.elems@ swap ClauseAlt.count@ end

# Elements ei on fit the input from value vi;
# their bindings are pushed (none when they do not fit).
[*, elems:MatchElem, n:int, ei:int | vi:int] -> [*, end:int | bool]
word match-seq
    let es n ei vi in
        ei n == if
            vi 1 ret
        end
        es ei MatchElem.[]
        let el:MatchElem in
            el.kind@ 3 == if
                es n ei vi el match-group ret
            end
            vi mi-get
            let vk vp ok in
                ok not if
                    0 0 ret
                end
                el.kind@ 2 == if
                    es n ei vi el vk vp match-capture ret
                end
                vk vp el elem-fits? not if
                    0 0 ret
                end
                es n ei 1 + vi 1 + match-seq
            end
        end
    end
end

[*, es:MatchElem, n:int, ei:int, vi:int, el:MatchElem, vk:int | vp:ptr] -> [*, int | bool]
word match-capture
    let es n ei vi el:MatchElem vk vp in
        vk vp el.constraint@ fits-constraint? not if
            0 0 ret
        end
        el.text@ str-text mt-floor @ bind-find
        dup 0 != if
            Binding.value.addr val@ vk vp val-eq? not if
                0 0 ret
            end
            es n ei 1 + vi 1 + match-seq ret
        end
        drop
        ct-bind-n @
        let obn in
            el.text@ vk vp bind-push
            es n ei 1 + vi 1 + match-seq
            dup not if
                ct-bind-n obn !
            end
        end
    end
end

# One turn of a group (after its separator when
# sep?), its bindings pushed, seeing none before; no values is no turn.
[*, el:MatchElem, start:int | sep?:bool] -> [*, end:int | bool]
word group-turn
    let el:MatchElem start sep in
        sep el.sep@ 0 != and if
            start mi-get
            let sk sp ok in
                ok sk 3 == and not if
                    0 0 ret
                end
                sp @ str-text el.sep@ str-text s= not if
                    0 0 ret
                end
            end
            1 start+!
        end
        mt-floor @
        let of in
            mt-floor ct-bind-n @ !
            el.lo@ el.hi@ 0 start match-seq
            mt-floor of !
            let iend ok in
                iend ok iend start != and
            end
        end
    end
end

# The bindings from obn on: their number, then each.
[* | obn:int] -> [* | block:Bindings]
word binds-block
    let obn in
        ct-bind-n @ obn -
        dup Binding.size * Bindings.items.offset + ct-alloc
        let k b:Bindings in
            k b.count!
            ct-binds obn Binding.[] b.items.addr k Binding.size * copy-bytes
            b
        end
    end
end

# The names the elements bind, once each.
[*, list:CtList, elems:MatchElem | n:int] -> [*]
word names-into
    0
    let l es n i in
        while i n < do
            es i MatchElem.[]
            let el:MatchElem in
                el.kind@ 2 == if
                    l 1 el.text@ list-index 0 < if
                        l 1 el.text@ list-push
                    end
                end
                el.kind@ 3 == if
                    l el.lo@ el.hi@ names-into
                end
            end
            1 i+!
        end
    end
end

# One of them is bound already.
[* | names:CtList] -> [* | bool]
word names-clash?
    0
    let l i in
        while i l @ < do
            l i list-at Value.payload@ str-text mt-floor @ bind-find if
                1 ret
            end
            1 i+!
        end
        0
    end
end

# The name's value in a group's turn (nil:
# none).
[*, block:Bindings | name-rec:StrRec] -> [*, kind:int | payload:any]
word block-find
    let b:Bindings nm in
        b.count@ for
            b.count@ r@ - b.items[]
            dup Binding.name@ str-text nm str-text s= if
                Binding.value.addr val@ ret
            end
            drop
        end
        7 0
    end
end

# Each name bound to the list of its values in the
# first count turns.
[*, names:CtList, turns:CtList | count:int] -> [*]
word bind-lists
    0
    let names:CtList its count k in
        while k names.count@ < do
            names k list-at Value.payload@ list-make 0
            let nm l it in
                while it count < do
                    l its it list-at Value.payload@ nm block-find list-push
                    1 it+!
                end
                nm 2 l bind-push
            end
            1 k+!
        end
    end
end

# A repetition group, as many turns as fit,
# then fewer while the rest of the pattern does not fit.
[*, elems:MatchElem, n:int, ei:int, vi:int | el:MatchElem] -> [*, end:int | bool]
word match-group
    let es n ei vi el:MatchElem in
        list-make vi
        let its:CtList pos in
            begin
                ct-bind-n @
                let obn in
                    el pos its.count@ 0 > group-turn
                    let iend ok in
                        ok if
                            its iend obn binds-block list-push
                            iend pos!
                        end
                        ct-bind-n obn !
                        ok
                    end
                end
                not if
                    break
                end
            again
            list-make dup el.lo@ el.hi@ names-into
            its.count@
            let names count in
                begin
                    count el.least@ < if
                        0 0 ret
                    end
                    names names-clash? if
                        0 0 ret
                    end
                    ct-bind-n @
                    let obn in
                        names its count bind-lists
                        count 0 == if
                            vi
                        else
                            its count 1 - list-at Value.kind@
                        end
                        let after in
                            es n ei 1 + after match-seq
                            let e2 ok2 in
                                ok2 if
                                    e2 1 ret
                                end
                            end
                        end
                        ct-bind-n obn !
                    end
                    -1 count+!
                again
            end
        end
    end
end

# A clause's pattern tried on the input, which stays where it
# is; when it fits, the clause is entered: its bindings pushed, the input's
# state after its values kept.
[* | rec:any] -> [* | bool]
word m-try
    flush-direct
    ct-bind-n @ mt-floor @ 0 0 0 ct-saves ct-save-n @ ClauseSave.[]
    let r:ClausePat obn of ok fin i slot:ClauseSave in
        slot.after.addr lex-save
        mi-n 0 ! mi-done 0 !
        while ok not i r.count@ < and do
            ct-bind-n obn ! mt-floor obn !
            r.alts@ i ClauseAlt.[] alt@ 0 0 match-seq
            ok! fin!
            1 i+!
        end
        mt-floor of !
        slot.after.addr lex-load
        ok not if
            ct-bind-n obn !
            0 ret
        end
        obn slot.nbinds!
        fin 0 > if
            ct-mi fin 1 - MatchInput.[] MatchInput.after.addr slot.after.addr LexState.size copy-bytes
        end
        ct-save-n ct-save-n @ 1 + !
        1
    end
end

# [_]'s clause entered.
[*] -> [*]
word m-default
    save-push
    dup ct-bind-n @ ClauseSave.nbinds!
    ClauseSave.after.addr lex-save
end

[*] -> [*]
word m-fail
    flush-direct
    ct-tb-n @ 0 64 ct-alloc
    let s k ls in
        # (the input read is put back: recovery goes on from where it was)
        ls lex-save
        "[match-no-clause] no match clause fits the input (" tb-append
        while k 4 < do
            token
            tok-len @ 0 == if
                break
            end
            k if " " tb-append end
            tok @ u8@ '`' == if "`...`" else tok @ tok-len @ end tb-append
            1 k+!
        end
        k 0 == if "end of input" tb-append end
        ") and there is no '[_]' default" tb-append
        ls lex-load
        s tb-take str-text fail
    end
end

# ---- Compiling a match

# The token into the pattern's tokens.
[* | i:int] -> [*]
word pat-put
    cg-pat swap Text.[]
    dup tok @ Text.at!
    tok-len @ Text.len!
end

[* | i:int] -> [*, addr:ptr | n:int]
word pat-tok cg-pat swap Text.[] dup Text.at@ swap Text.len@ end

# Token j starts where token i ends.
[*, i:int | j:int] -> [* | bool]
word adjacent?
    swap pat-tok + swap pat-tok drop ==
end

# * 0, + 1, else -1.
[*, addr:ptr | n:int] -> [* | min:int]
word star-plus?
    let a n in
        a n "*" s= if
            0 ret
        end
        a n "+" s= if
            1 ret
        end
        -1
    end
end

# (0: unknown).
[*, addr:ptr | n:int] -> [* | id:int]
word constraint-id
    let a n in
        a n "any" s= if 1 ret end
        a n "ident" s= if 2 ret end
        a n "int" s= if 3 ret end
        a n "float" s= if 4 ret end
        a n "number" s= if 5 ret end
        a n "string" s= if 6 ret end
        a n "char" s= if 7 ret end
        a n "literal" s= if 8 ret end
        a n "syntax" s= if 9 ret end
        0
    end
end

[*, el:MatchElem, kind:int | text-rec:StrRec] -> [*]
word elem-set
    let el:MatchElem k r in
        k el.kind!
        r el.text!
        0 el.constraint!
        0 el.sep!
    end
end

# One end of lo..hi (a character, hex with 0x, else decimal); flag 2 when it does not
# fit in 64 bits (as an integer literal's range).
[*, addr:ptr | n:int] -> [*, value:int | bool]
word range-end
    2dup range-char? if text-value ret end
    0 0 10 0
    let a n neg v base big in
        n 0 > if
            a u8@ '-' == if
                1 neg! 1 a+! -1 n+!
            end
        end
        n 2 > if
            a u8@ '0' == a 1 + u8@ 32 bor 'x' == and if
                16 base! 2 a+! -2 n+!
            end
        end
        n 0 == if
            0 0 ret
        end
        n for
            a u8@ digit-value
            dup base >= if
                drop 0 0 ret
            end
            dup v base fits? not if 1 big! end
            v base * + v!
            1 a+!
        end
        neg if
            v 0 < v 1 63 shl != and if 1 big! end
            0 v -
        else
            v
        end
        big if 2 else 1 end
    end
end

# lo..hi, el made of it (its constraint 7: of characters).
[*, addr:ptr, n:int, el:MatchElem | i:int] -> [* | bool]
word parse-range
    0 -1
    let a n el:MatchElem ti i d in
        while i 1 + n < do
            a i + u8@ '.' == a i + 1 + u8@ '.' == and if
                d 0 >= if
                    0 ret
                end
                i d!
                1 i+!
            end
            1 i+!
        end
        d 0 <= if
            0 ret
        end
        d 2 + n >= if
            0 ret
        end
        a n d range-ends
        let la ln ha hn in
            la ln range-end dup not if
                drop drop 0 ret
            end
            ha hn range-end dup not if
                drop drop drop drop 0 ret
            end
            la ln range-char? ha hn range-char? or
        end
        let lo lf hi hf ch in
            lf 2 == hf 2 == or if
                ct-tb-n @
                let s in
                    "the range '" tb-append a n tb-append
                    "' does not fit in 64 bits (the range is -9223372036854775808 .. 18446744073709551615)" tb-append
                    ti s tb-take str-text pat-fail
                end
            end
            lo hi > if
                ct-tb-n @
                let s in
                    "empty range '" tb-append a n tb-append "' (its start is past its end)" tb-append
                    ti s tb-take str-text pat-fail
                end
            end
            el 4 0 elem-set
            # (it fits characters)
            ch if 7 el.constraint! end
            lo el.lo!
            hi el.hi!
            1
        end
    end
end

# $NAME or $NAME:CONSTRAINT (without the $).
[*, el:MatchElem, addr:ptr, n:int | i:int] -> [*]
word parse-capture
    0
    let el:MatchElem a n ti c in
        n for
            a n + r@ - u8@ ':' == c 0 == and if
                a n + r@ - c!
            end
        end
        c 0 == if
            el 2 a n ct-str elem-set
        else
            el 2 a c a - ct-str elem-set
            c 1 + a n + c - 1 - constraint-id
            dup 0 == if
                ct-tb-n @
                let s in
                    "unknown constraint '" tb-append c 1 + a n + c - 1 - tb-append
                    "'; use one of any, char, float, ident, int, literal, number, string, syntax" tb-append
                    ti s tb-take str-text pat-fail
                end
            end
            el.constraint!
        end
        el.text@ StrRec.len@ 0 == if
            "a binding without a name" fail-tok
        end
    end
end

# A group's elements.
[*, first:int, last:int | el:MatchElem] -> [*]
word group-inner
    let first last el:MatchElem in
        first last parse-elems
        el.hi!
        el.lo!
    end
end

# (0: not a group): $( ... )* or $( ... )+, a separator
# between the ) and the * or +.
[*, i:int, last:int | el:MatchElem] -> [* | i:int]
word parse-group
    let i last el:MatchElem in
        i 1 + 0
        let c depth in
            while c last < do
                c pat-tok "(" s= if
                    1 depth+!
                end
                c pat-tok ")" s= if
                    -1 depth+!
                    depth 0 == if
                        break
                    end
                end
                1 c+!
            end
            c 1 + last >= if
                0 ret
            end
            c c 1 + adjacent? not if
                0 ret
            end
            c 1 + pat-tok star-plus? dup 0 >= if
                el 3 0 elem-set
                el.least!
                i 2 + c el group-inner
                c 2 + ret
            end
            drop
            c 2 + last < if
                c 1 + c 2 + adjacent? if
                    c 2 + pat-tok star-plus? dup 0 >= if
                        el 3 0 elem-set
                        el.least!
                        c 1 + pat-tok ct-str el.sep!
                        i 2 + c el group-inner
                        c 3 + ret
                    end
                    drop
                end
            end
            0
        end
    end
end

# A pattern's error ([match-pattern-invalid] text at L:C), at its token i.
[*, i:int, addr:ptr | n:int] -> [*]
word pat-fail
    let i ma mn in
        i pat-tok tok-len swap ! tok swap !
        tok @ addr-place
        let f p in
            f if tok-line f p file-line-of ! end
        end
        ctb-note
        ct-tb-n @
        let s in
            "[match-pattern-invalid] " tb-append ma mn tb-append " at " tb-append
            tb-tok-at
            s tb-take str-text fail-here
        end
    end
end

# The pattern token i not a form only rewrites take ($*NAME, !X, a
# quantifier after it), and a binding's name an identifier, not a word
# the language reserves.
[*, i:int | last:int] -> [*]
word pat-forms-check
    drop dup pat-tok
    let i a n in
        a u8@ '\\' == if ret end
        n 2 >= and-if a 2 "$*" s= end if
            ct-tb-n @
            let s in
                "'" tb-append a n tb-append "' is a rewrite-only form; write '\\" tb-append
                a n tb-append "' for the literal" tb-append
                i s tb-take str-text pat-fail
            end
        end
        a u8@ '!' == n 1 > and if
            ct-tb-n @
            let s in
                "'" tb-append a n tb-append "' (negation) is a rewrite-only form; write '\\" tb-append
                a n tb-append "' for the literal" tb-append
                i s tb-take str-text pat-fail
            end
        end
        n 1 > and-if a n + 1 - u8@ is? ['?' | '*' | '+'] end if
            ct-tb-n @
            let s in
                "'" tb-append a n tb-append "' ends with the rewrite quantifier '" tb-append
                a n + 1 - u8@ tb-byte "'; write '\\" tb-append
                a n tb-append "' for the literal" tb-append
                i s tb-take str-text pat-fail
            end
        end
        a u8@ '$' == n 1 > and if
            # (the name: to a ':')
            1
            let k in
                while k n < and-if a k + u8@ ':' != end do 1 k+! end
                1 1
                let j ok in
                    k 1 == if 0 ok! end
                    while j k < do
                        a j + u8@
                        let c in
                            c is? ['_' | 'a'..'z' | 'A'..'Z']
                            c 0x80 >= or j 1 > c '0' >= and c '9' <= and or
                            not if 0 ok! end
                        end
                        1 j+!
                    end
                    ok not if
                        ct-tb-n @
                        let s in
                            "invalid binding '" tb-append a n tb-append "'" tb-append
                            i s tb-take str-text pat-fail
                        end
                    end
                end
                a 1 + k 1 -
                let na nn in
                    "if else for while do word with begin end again continue break exit get_addr"
                    let ra rn in
                        0
                        let st in
                            while st rn < do
                                st
                                let en in
                                    while en rn < and-if ra en + u8@ ' ' != end do 1 en+! end
                                    ra st + en st - na nn s= if
                                        ct-tb-n @
                                        let s in
                                            "'" tb-append na nn tb-append
                                            "' is a reserved word and cannot be a binding name" tb-append
                                            i s tb-take str-text pat-fail
                                        end
                                    end
                                    en 1 + st!
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The range with a character at an end that starts at token i, as one text,
# and the token after it (n 0: none starts there).
[*, i:int | last:int] -> [*, addr:ptr, n:int | i:int]
word range-tokens
    let i last in
        i 1 + last >= if 0 0 i ret end
        i pat-tok i 1 + pat-tok
        let a n b m in
            a u8@ '\'' == if
                b m range-dots? not if 0 0 i ret end
                m 2 > i 2 + last >= or if 0 else i 2 + pat-tok "," s= not end
            else
                n 2 > and-if a n + 2 - 2 range-dots? b u8@ '\'' == and end not if 0 0 i ret end
                0
            end
            let more in
                ct-tb-n @ let s in
                    a n tb-append b m tb-append more if i 2 + pat-tok tb-append end
                    s tb-take str-text i 2 + more +
                end
            end
        end
    end
end

# The element at token i.
[*, i:int, last:int | el:MatchElem] -> [* | i:int]
word parse-elem
    let i last el in
        i 1 + last < if
            i pat-tok "$" s= i 1 + pat-tok "(" s= and if
                i i 1 + adjacent? if
                    i last el parse-group dup 0 > if
                        ret
                    end
                    drop
                end
            end
        end
        i pat-tok
        let a n in
            a n "\\" s= if
                i 1 + last >= if
                    "a trailing \\ escapes nothing" fail-tok
                end
                el 0 i 1 + pat-tok ct-str elem-set
                i 2 + ret
            end
            a u8@ '\\' == if
                el 0 a 1 + n 1 - ct-str elem-set
                i 1 + ret
            end
            a n "*" s= if
                el 1 0 elem-set
                i 1 + ret
            end
            i last pat-forms-check
            i last range-tokens let ra rn next in
                rn if
                    ra rn el i parse-range if next ret end
                    ct-tb-n @ let s in
                        "'" tb-append ra rn tb-append
                        "' is no range: each end of lo..hi is an integer or a character, not a name" tb-append
                        i s tb-take str-text pat-fail
                    end
                end
            end
            a n el i parse-range if
                i 1 + ret
            end
            a u8@ '$' == n 1 > and if
                el a 1 + n 1 - i parse-capture
                i 1 + ret
            end
            el 0 a n ct-str elem-set
            i 1 +
        end
    end
end

# The elements of tokens first .. last-1, separated
# by commas.
[*, first:int | last:int] -> [*, elems:MatchElem | n:int]
word parse-elems
    0 0 1
    let i last es:MatchElem cnt expect in
        last i - 1 + MatchElem.size * ct-alloc es!
        while i last < do
            expect not if
                i pat-tok "," s= not if
                    ct-tb-n @
                    let s in
                        "expected ',' between pattern elements, got '" tb-append i pat-tok tb-append "'" tb-append
                        i s tb-take str-text pat-fail
                    end
                end
                1 expect!
                1 i+!
                continue
            end
            i pat-tok "," s= if
                i "empty pattern element" pat-fail
            end
            i last es cnt MatchElem.[] parse-elem i!
            1 cnt+!
            0 expect!
        end
        cnt 0 == if
            "a pattern must match at least one value" fail-tok
        end
        expect if
            last 1 - "trailing ',' in pattern" pat-fail
        end
        es cnt
    end
end

# An alternative ends at token i.
[*, i:int, k:int | depth:int] -> [* | bool]
word alt-end?
    let i k depth in
        i k == if
            1 ret
        end
        i pat-tok "|" s= depth 0 == and
    end
end

# A clause of the pattern's k tokens: its alternatives.
[* | k:int] -> [* | rec:ClausePat]
word pattern-alts
    24 ct-alloc over 1 + ClauseAlt.size * ct-alloc 0 0 0
    let k r:ClausePat alts start depth i in
        0 r.count!
        alts r.alts!
        -1 r.fail!
        while i k <= do
            i 1 + k < if
                i pat-tok "\\" s= if
                    2 i+!
                    continue
                end
                i pat-tok "$" s= i 1 + pat-tok "(" s= and if
                    i i 1 + adjacent? if
                        1 depth+!
                    end
                end
            end
            i k < if
                i pat-tok drop u8@ ')' == depth 0 > and if
                    -1 depth+!
                end
            end
            i k depth alt-end? if
                i start == if
                    i k < if i else k 1 - 0 max end "empty alternative in pattern" pat-fail
                end
                alts r.count@ ClauseAlt.[] let alt:ClauseAlt in start i parse-elems alt.count! alt.elems! end
                1 r.count+!
                i 1 + start!
            end
            1 i+!
        end
        r
    end
end

[*] -> [* | p:ptr:rax]
inline :asm mk-last { lea rax, [rel l2s_vars + 0x3510] } ;     # the key of the pattern match-header read last

# The key of the pattern's k tokens (mk-duplicate's): '|' between its
# alternatives, a $NAME by the order its name first came in (and what
# follows a ':' in it), each other token as its text.
[* | k:int] -> [* | key:StrRec]
word mk-pat-key
    ct-tb-n @ let s in 2 tb-byte s tb-take end
    list-make 0
    let k key names:CtList i in
        while i k < do
            i pat-tok
            let a n in
                a n "|" s= if
                    key 2 mk-byte+ key!
                else
                    key 1 mk-byte+ key!
                    a n "\\" s= i 1 + k < and if
                        1 i+!
                        key "L" mk-key+ key!
                        key i pat-tok mk-key+ key!
                    elif n 1 > and-if a u8@ '$' == end if
                        a 1 + n 1 - 2dup ':' oa-chr
                        dup 0 < if drop else nip end
                        let na nn in
                            -1 0
                            let idx j in
                                while j names.count@ < do
                                    names j list-at val@ nip str-text na nn s= if j idx! end
                                    1 j+!
                                end
                                idx 0 < if
                                    names.count@ idx!
                                    names 1 na nn ct-str list-push
                                end
                                key "C" mk-key+ key!
                                ct-tb-n @
                                let s in idx tb-dec s tb-take str-text end
                                key -rot mk-key+ key!
                                key ":" mk-key+ key!
                                key a 1 + nn + n 1 - nn - mk-key+ key!
                            end
                        end
                    else
                        key "L" mk-key+ key!
                        key a n mk-key+ key!
                    end
                end
            end
            1 i+!
        end
        key
    end
end

# The pattern after a [, up to its ] (0: the default, [_]).
[*] -> [* | rec:ClausePat]
word match-header
    0 tok @ tok-len @ tok-line @
    let k ot on ol in
        begin
            token
            tok-len @ 0 == if
                "an unterminated pattern" fail
            end
            "]" tok= if
                break
            end
            "\\" tok= if
                k pat-put
                1 k+!
                token
                tok-len @ 0 == if
                    "an unterminated pattern" fail
                end
            end
            k pat-put
            1 k+!
        again
        k 0 == if
            tok ot ! tok-len on ! tok-line ol !
            ctb-note
            ct-tb-n @
            let s in
                "[match-pattern-invalid] empty alternative in pattern at " tb-append
                tb-tok-at
                s tb-take str-text fail-here
            end
        end
        k 1 == if
            0 pat-tok "_" s= if
                0 ret
            end
        end
        k mk-pat-key mk-last swap !
        k pattern-alts
        # (the alternatives bind the same names: at the [)
        dup ClausePat.count@ 1 > if
            dup
            list-make
            let r:ClausePat first:CtList in
                first r.alts@ alt@ names-into
                1
                let a in
                    while a r.count@ < do
                        list-make
                        let l:CtList in
                            l r.alts@ a ClauseAlt.[] alt@ names-into
                            l.count@ first.count@ == 0
                            let same i in
                                while same i l.count@ < and do
                                    first l i list-at val@ list-index 0 < if 0 same! end
                                    1 i+!
                                end
                                same not if
                                    tok ot ! tok-len on ! tok-line ol !
                                    ctb-note
                                    ct-tb-n @
                                    let s in
                                        "[match-pattern-invalid] the alternatives of a pattern must bind the same names at "
                                        tb-append tb-tok-at
                                        s tb-take str-text fail-here
                                    end
                                end
                            end
                        end
                        1 a+!
                    end
                end
            end
        end
    end
end

# The tokens after a [ are a clause's pattern (a ] that => or
# when follows).
[*] -> [* | bool]
word match-header?
    lex-keep 0
    let st r in
        begin
            token
            tok-len @ 0 == if
                break
            end
            "\\" tok= if
                token
                continue
            end
            "]" tok= if
                token
                "=>" tok= "when" tok= or r!
                break
            end
        again
        st lex-back
        r
    end
end

# A match: per clause, its pattern tried (18, to the next clause when it
# does not fit), its guard (19), the input taken (20), its body, the
# clause left (21) and on to the end; [_] entered (23); no clause fitting
# is an error (22)
[*] -> [*]
word ct-match
    8 ctb-push
    cg-else @ >r cg-else -1 !
    cg-mdepth cg-mdepth @ 1 + !
    loc-add
    token
    # (a [ that starts a clause: its pattern ends in ] and => or when)
    "[" tok= and-if match-header? end not if
        ctb-note
        ctb-top ct-tb-n @
        let b:CtBlock s in
            "[match-pattern-invalid] 'match' must be followed by a '[pattern] =>' clause at " tb-append
            b.line@ tb-dec ":" tb-append b.col@ tb-dec
            dg-col b.col@ ! dg-len 5 ! dg-line b.line@ !
            s tb-take str-text fail
        end
    end
    # (the match's end label, then one per clause after its guard; the guard
    # is not among the ops)
    pv-c? if pv-clab else -1 end
    "match_select" pv-cop-add
    # (of a word of the program: see rm-try)
    0 -1 0 list-make ct-plain @ if match-cells-ahead 48 shl else 0 end
    let ml pe prev:ClausePat chain dflt keys vm in
        begin
            dflt if
                ctb-note
                ct-tb-n @
                let s in
                    "[match-pattern-invalid] the default clause '[_]' must be the last clause at " tb-append
                    tb-tok-at
                    s tb-take str-text fail-here
                end
            end
            # (the clause's '[': where a duplicate pattern is told)
            tok-place
            match-header
            let ol oc of r in
                token
                r if keys mk-last @ ol oc of "when" tok= mk-duplicate end
                prev if
                    cg-n @ prev.fail!
                end
                r prev!
                r 0 == if
                    "when" tok= if
                        ctb-note
                        ct-tb-n @
                        let s in
                            "[match-pattern-invalid] the default clause '[_]' takes no guard at " tb-append
                            tb-tok-at
                            s tb-take str-text fail-here
                        end
                    end
                    "=>" tok= not if
                        "expected => after [_]" fail-tok
                    end
                    1 dflt!
                    # (a body of _ alone: what it was once, an error)
                    lex-keep
                    let st in
                        token
                        "_" tok= if
                            tok @ tok-len @ tok-line @
                            let ua un ul in
                                token
                                "end" tok= if
                                    tok ua ! tok-len un ! tok-line ul !
                                    ct-tb-n @
                                    let s in
                                        "[match-pattern-invalid] '[_] => _' was removed; an empty default body passes input through at "
                                        tb-append tb-tok-at
                                        s tb-take str-text fail-here
                                    end
                                end
                            end
                        end
                        st lex-back
                    end
                    23 vm rm-op
                else
                    "=>" tok= "when" tok= or not if
                        "expected => or when after a pattern" fail-tok
                    end
                    18 r as int vm bor rm-op
                    "when" tok= if
                        pv-copn @
                        let gn in
                            ct-seq 9 ct-expect
                            pv-c? if pv-copn gn ! end
                        end
                        19 r as int vm bor rm-op
                    end
                    20 vm rm-op
                end
            end
            "label" 9 pv-c? if pv-clab else -1 end pv-cop-lab
            cg-mtop 1 !
            ct-seq
            "match_leave" pv-cop-add "jump" 8 pe pv-cop-lab
            21 vm rm-op
            cg-n @ 5 chain cg-op chain!
            dup 8 == if
                drop continue
            end
            0 ct-expect
            break
        again
        dflt not if
            cg-n @ prev.fail!
            22 ml vm bor rm-op
        end
        chain
        begin
            dup -1 == if
                drop break
            end
            dup cg-base @ swap CgOp.[] CgOp.arg@
            swap cg-n @ cg-patch
        again
        "label" 8 pe pv-cop-lab
    end
    cg-mdepth cg-mdepth @ 1 - !
    r> cg-else swap !
    ctb-pop
end

# As many clauses left as the innermost loop is in (a break or
# continue out of them).
[*] -> [*]
word leave-matches
    cg-mdepth @ cg-loopm @ - for
        21 ct-plain @ 48 shl rm-op
    end
end

# ---- A program's match at compile time
#
# The match of a word of the program tests the value on the stack, also when
# the compile-time machine runs the word (compile-time code that calls it, and
# the REPL): its operations (37 to 42 for 18 to 23) have the cells the match
# tests above their argument's 48 bits.  The match of compile-time code reads
# the input's tokens.

global ct-plain         # the body being compiled is a word of the program

# A match's operation, its argument with the match's cells (0: of
# compile-time code) above its 48 bits.
[*, op:int | arg:int] -> [*]
word rm-op dup 48 shr if swap 19 + swap end cg-op end

# The argument without the cells.
[* | arg:int] -> [* | arg:int]
inline word rm-arg 0xffffffffffff band end

# A word of the program: its matches test the value, at compile time as when
# the program runs (one that is compile-only for what it calls: the input).
[* | entry:Entry] -> [* | bool]
word rm-plain?
    let e:Entry in
        # (the REPL's input's own code)
        opt-repl @ if e.name@ e.name_len@ "__l2s_top_" starts? if 1 ret end end
        e.kind@ is? [0 | 2] e.flags@ 15 band 0 == and
        and-if taints e entry-no Taint.[] Taint.has@ 0 == end
    end
end

# The value tested dropped.
[* | arg:int] -> [*]
word rm-drop rm-cells for cpop 2drop end end

# The values the match tests: a string may be one (compile-time code's), or
# its address and length as in the program.
[* | arg:int] -> [* | cells:int]
word rm-cells
    48 shr
    dup 2 == ct-sp @ ct-floor @ > and if ct-sp @ Value.size - val@ drop 1 == if drop 1 end end
end

# Whether the clause's pattern fits the value; one with a guard after it
# gets a copy of the value.
[*, arg:int | next-op:int] -> [* | bool]
word rm-try
    let arg next in
        arg rm-cells
        let cells in
            ct-sp @ cells Value.size * - ct-floor @ < if cpop 2drop end
            arg rm-arg as ClausePat 0
            let rec:ClausePat fit in
                rec.count@ for i in
                    fit not if rec.alts@ i ClauseAlt.[] alt@ cells rm-fits? fit! end
                end
                fit next 39 != and if
                    cells for ct-sp @ cells Value.size * - val@ cpush end
                end
                fit
            end
        end
    end
end

# Whether an alternative fits the value.
[*, elems:MatchElem, count:int | cells:int] -> [* | bool]
word rm-fits?
    let el:MatchElem n cells in
        n 1 != if 0 ret end
        el.kind@ 1 == if 1 ret end
        ct-sp @ Value.size - val@
        let k v in
            el.kind@ 4 == if v el.lo@ >= v el.hi@ <= and ret end
            tok @ tok-len @ el.text@ str-text tok-len swap ! tok swap !
            tok @ u8@ '"' == if
                cells 2 == if ct-sp @ 2 Value.size * - val@ nip v decode-string s=
                elif k 1 == if v str-text decode-string s=
                else 0 end
            else
                pattern-value? if v == k 1 != and else drop 0 end
            end
            -rot tok-len swap ! tok swap !
        end
    end
end

# ---- Control frames of compile-time code
#
# Compile-time code can open blocks of its own (stdlib/control.sl's if,
# for, while, ...).  A frame is a map: its "type", the labels it uses and
# "close_ops", the operations its end places (maps of "op" and "data").
# In a word's body a frame is a block on the control stack (ctl-fr holds
# it); in compile-time code being compiled, it is on cgf.  ct-target says
# which: 0 the program, 1 the code being compiled.  The operations are
# label, jump, branch_zero, for_begin, for_end, word and literal; a label
# is a name (in the program, its label; in compile-time code, a place
# found when the body is compiled).

# Which control word a definition can replace the name is (-1: none).
[*, addr:ptr | n:int] -> [* | i:int]
word override-index
    let a n in
        n 11 > if -1 ret end
        a u8@
        let c in
            c 'i' == if a n "if" s= if 0 ret end -1 ret end
            c 'e' == if
                a n "else" s= if 1 ret end
                a n "elif" s= if 5 ret end
                -1 ret
            end
            c 'f' == if a n "for" s= if 2 ret end -1 ret end
            c 'w' == if a n "while" s= if 3 ret end -1 ret end
            c 'd' == if
                a n "do" s= if 4 ret end
                a n "defer" s= if 7 ret end
                -1 ret
            end
            c 'l' == if a n "let" s= if 6 ret end -1 ret end
            c 'a' == if a n "arena-scope" s= if 8 ret end end
        end
        -1
    end
end

[*] -> [* | p:ptr:rax]
inline :asm ovr-pend { lea rax, [rel l2s_vars + 0x3620] } ;     # the control words overridden with no word of the name (bits),
        # and (the bits 16 up) those overridden by name: a definition made
        # after it is the override too (by name)

[*] -> [* | p:ptr:rax]
inline :asm ovr-told { lea rax, [rel l2s_vars + 0x9d8] } ;     # the control words whose override was told (bits)

global ovr-sp           # the run-time state of compile-time code before the override of a control word the
global ovr-cs           # program's text has runs (ovr-sp 0: none does)
global ovr-rp
global ovr-lp
global ovr-bn
global ovr-sn
global ovr-fl
global ovr-ar

# That state noted.
[*] -> [*]
word ovr-keep
    ct-sp @ ovr-sp! cs-n @ ovr-cs! ct-rp @ ovr-rp! ct-lp @ ovr-lp!
    ct-bind-n @ ovr-bn! ct-save-n @ ovr-sn! ct-floor @ ovr-fl! ct-args @ ovr-ar!
end

# The override's run ended (its error is the text's own, as a control word's of the
# compiler: the next definitions are still read).
[*] -> [*]
word ovr-end
    ovr-sp@ 0 == if ret end
    ct-exec-unwind
    ct-sp ovr-sp@ ! cs-n ovr-cs@ ! ct-rp ovr-rp@ ! ct-lp ovr-lp@ !
    ct-bind-n ovr-bn@ ! ct-save-n ovr-sn@ ! ct-floor ovr-fl@ ! ct-args ovr-ar@ !
    ct-calls 0 ! 0 ovr-sp!
end

global fnm-at           # the name of the `for NAME in` read last whose for_begin op is to come
global fnm-n            # (0: it has none)

# The NAME in after a for of the program's own read: its loop is the next for_begin op's.
[*] -> [*]
word for-name-keep
    tok @ tok-len @ tok-line @ let a n l in
        for-name fnm-n! fnm-at!
        tok a ! tok-len n ! tok-line l !
    end
end

# That name, taken.
[*] -> [*, addr:ptr | n:int]
word for-name-taken fnm-at@ fnm-n@ 0 fnm-n! end

# The override of the token's control word (the i-th) told, the first
# time; let, defer and arena-scope quietly.
[* | i:int] -> [*]
word override-notice
    dup 5 > if drop ret end
    let i in
        ovr-told @ 1 i shl band if ret end
        ovr-told ovr-told @ 1 i shl bor !
        ct-tb-n @
        let s in
            "[warn] default control structure (" tb-append tok @ tok-len @ tb-append
            ") has been overridden; using custom implementation\n" tb-append
            ct-tb s + ct-tb-n @ s - notice-out
            ct-tb-n s !
        end
    end
end

# The token is a control word replaced by a definition (run here).
[*] -> [* | bool]
word control-override?
    tok @ tok-len @ override-index
    dup 0 < if drop 0 ret end
    # (no defer and no arena-scope are in compile-time code)
    dup 6 > ct-target @ and if drop 0 ret end
    find-word over 1 swap shl
    dup ovr-pend @ band swap 16 shl ovr-pend @ band
    let ix e pend named in
        # (registered with no word of the name: a word of none, no handler)
        e 0 == if
            pend if
                ct-tb-n @
                let s in
                    "[ct-word-unavailable] control override '" tb-append tok @ tok-len @ tb-append
                    "' is registered but its handler is not immediate" tb-append
                    s tb-take str-text fail-tok
                end
            end
            0 ret
        end
        e Entry.flags@ 32 band 0 == pend 0 == and named 0 == and if
            0 ret
        end
        e Entry.flags@ 1 band 0 == if
            ct-tb-n @
            let s in
                "[ct-word-unavailable] control override '" tb-append tok @ tok-len @ tb-append
                "' is registered but its handler is not immediate" tb-append
                s tb-take str-text fail-tok
            end
        end
        ix override-notice
        # (its line, as the compiler's own form's)
        ix 5 > opt-annot @ opt-debug @ or opt-cov @ or and if annotate-here end
        ix 2 == if for-name-keep end
        ct-calls @ 0 == if ovr-keep e imm-run 0 ovr-sp! else e imm-run end
        1
    end
end

# A copy (its keys and values lists new).
[* | map:CtMap] -> [* | map:CtMap]
word map-copy
    map-alloc
    let m:CtMap c:CtMap in
        m.keys@ list-copy c.keys!
        m.vals@ list-copy c.vals!
        c map-indexed
        c
    end
end

# The map's string key set.
[*, map:CtMap, addr:ptr, n:int, kind:int | payload:any] -> [*]
word map-sput
    let m a n k v in
        m 1 a n ct-str k v map-put
    end
end

# A frame's type ("" when it has none).
[* | map:CtMap] -> [*, addr:ptr | n:int]
word frame-type
    "type" map-lookup drop
    let k v in
        k 1 == if
            v str-text ret
        end
        ""
    end
end

# 1 a for loop's frame, 2 a while's or a begin's, 0 another's.
[* | map:CtMap] -> [* | k:int]
word frame-loop-kind
    frame-type
    let a n in
        a n "for" s= if
            1 ret
        end
        a n "while" s= a n "begin" s= or if
            2 ret
        end
        0
    end
end

# A new label's name, L_<prefix>_<n>.
[*, addr:ptr | n:int] -> [* | rec:StrRec]
word label-new
    ct-tb-n @
    let a n s in
        "L_" tb-append a n tb-append "_" tb-append a n label-new-num tb-dec
        s tb-take
    end
end

# The number of a new label of that prefix, from the count pv-lab keeps.  The
# code's own labels are L_KIND_ID, their ids not these numbers: one of the
# same name is written with a suffix (label-renamed?), and its ids after go
# past the number.
[*, addr:ptr | n:int] -> [* | num:any]
word label-new-num
    pv-lab @ dup 1 + pv-lab swap !
    let a n num in
        num labels @ >= if
            labels num 1 + !
        else
            num pv-lmc @ < if pv-lm @ num 8 * + @ 32 shr else 0 end
            let k in
                k 0 > k 13 < and and-if k pv-prefix a n s= end if
                    # (the count went back at the prompt: those past it are gone)
                    while lbl-ren-n @ 0 > and-if lbl-ren @ lbl-ren-n @ 1 - 8 * + @ num >= end do
                        lbl-ren-n lbl-ren-n @ 1 - !
                    end
                    lbl-ren lbl-ren-c lbl-ren-n @ pv-ensure
                    lbl-ren @ lbl-ren-n @ 8 * + num !
                    lbl-ren-n lbl-ren-n @ 1 + !
                end
            end
        end
        num
    end
end

# l2s's label of that id written L_KIND_ID_b: a label of compile-time
# code's has its name L_KIND_ID.
[* | id:int] -> [* | bool]
word label-renamed?
    lbl-ren-n @ 0 == if drop 0 ret end
    # (the numbers go up)
    0 lbl-ren-n @ let id lo hi in
        while lo hi < do
            lo hi + 2 / let mid in
                lbl-ren @ mid 8 * + @ let k in
                    k id == if 1 ret end
                    k id < if mid 1 + lo! else mid hi! end
                end
            end
        end
        0
    end
end

# A value put first.
[*, list:CtList, kind:int | payload:any] -> [*]
word list-front
    let l:CtList k v in
        l k v list-push
        l.count@ 1 - 0 max
        let j in
            while j 0 > do
                l.items@ j Value.[] l.items@ j 1 - Value.[] val@ val-put
                -1 j+!
            end
        end
        l.items@ k v val-put
    end
end

# The frame's close operations (a list made when it has none).
[* | map:CtMap] -> [* | list:any]
word close-ops
    let m in
        m "close_ops" map-lookup drop
        let k v in
            k 2 == if
                v ret
            end
            k 7 != if
                "control frame field 'close_ops' must be a list or nil" fail-tok
            end
            list-make
            let l in
                m "close_ops" 2 l map-sput
                l
            end
        end
    end
end

# Where a break or continue of a loop frame
# goes: a for's label of its own (made the first time, placed by its end:
# a continue's before its next turn, a break's after it), a while's or a
# begin's end or begin.
[*, map:CtMap, isbreak:int | kind:int] -> [*, addr:ptr | n:int]
word frame-target
    let m isbreak fk in
        fk 1 == if
            m isbreak if "break" else "continue" end map-lookup drop
            let k v in
                k 1 == if
                    v str-text ret
                end
            end
            isbreak if "for_break" else "for_continue" end label-new
            let r in
                m isbreak if "break" else "continue" end 1 r map-sput
                map-make
                let d in
                    d "op" 1 "label" ct-str map-sput
                    d "data" 1 r map-sput
                    m close-ops
                    isbreak if
                        8 d list-push
                    else
                        8 d list-front
                    end
                end
                r str-text
            end
            ret
        end
        m isbreak if "end" else "begin" end map-lookup drop
        let k v in
            k 1 != if
                ct-tb-n @
                let s in
                    "'" tb-append tok @ tok-len @ tb-append
                    "': the loop frame has no label to jump to" tb-append
                    s tb-take str-text fail
                end
            end
            v str-text
        end
    end
end

# An operation that cannot be made of the data.
[*, rec:StrRec | kind:int] -> [*]
word op-kind-error
    ct-tb-n @
    let r k s in
        cl-map @ if
            close-op-prefix ": cannot build a '" tb-append
        else
            "[ct-argument-type] ct-op-emit: cannot build a '" tb-append
        end
        r str-text tb-append "' op from a " tb-append
        k kind-text tb-append
        # (a close op's: inside its frame, checked before it closes; its entry
        # is still there)
        cl-map @ if ctl-n ctl-n @ 1 + ! end
        s tb-take str-text fail
    end
end

# A for_begin's or for_end's labels.
[*, kind:int | payload:any] -> [*, la:ptr, ln:int, ea:ptr | en:int]
word loop-labels
    let k v in
        k 8 != if
            "ct-op-emit: a for_begin or for_end op's data is a map of loop and end" fail-tok
        end
        v "loop" map-lookup drop v "end" map-lookup drop
        let lk lv ek ev in
            lk 1 != ek 1 != or if
                "ct-op-emit: a for_begin or for_end op's data is a map of loop and end" fail-tok
            end
            lv str-text ev str-text
        end
    end
end

# The label a ct-op-emit label's name is in the ops (one made for a
# name not seen).
[*, addr:ptr | n:int] -> [* | label:any]
word cl-num 2dup cl-num-as end

# The cell of the name's hash chain.
[*, addr:ptr | n:int] -> [* | addr:ptr]
word cl-bucket
    0xcbf29ce484222325 -rot fnv-bytes dup 32 shr bxor CEL_CHAINS 1 - band 8 * cel-hash @ +
end

# The i-th label put in its chain.
[* | i:int] -> [*]
word cl-chain
    let i in
        cel-tab @ i ShownLabel.[] let c:ShownLabel in
            c.name@ c.name_len@ cl-bucket let b in b @ c.next! b i 1 + ! end
        end
        i 1 + cel-hn!
    end
end

# The label is one as the compiler's own forms make (L_if_false_7): of that kind too, so
# that the code is what theirs is.
[*, label:int, addr:ptr | n:int] -> [*]
word cl-kind
    let l a n in
        n 5 < or-if a 2 "L_" s= not end if ret end
        n
        while dup 2 > and-if a over + 1 - u8@ is? ['0'..'9'] end do 1 - end
        let m in
            m n == m 4 < or or-if a m + 1 - u8@ '_' != end if ret end
            11 for k in
                k 1 + pv-prefix a 2 + m 3 - s= if l k 1 + rc-name-label ret end
            end
        end
    end
end

# The label of the name, which the graph shows as shown.
[*, addr:ptr, n:int, shown:ptr | shown-n:int] -> [* | label:any]
word cl-num-as
    let a n da dn in
        cel-hash @ 0 == if "cel-hash" grow-table cel-hash! end
        # (an eval that failed took its labels back: the chains anew)
        cel-hn @ cel-n @ != if
            cel-hash @ CEL_CHAINS cells 0 fill-bytes 0 cel-hn!
            cel-n @ for i in i cl-chain end
        end
        a n cl-bucket @
        let i in
            while i do
                cel-tab @ i 1 - ShownLabel.[] let c:ShownLabel in
                    c.name@ c.name_len@ a n s= if c.label@ ret end
                    c.next@ i!
                end
            end
        end
        cel-tab @ 0 == if "cel-tab" grow-table cel-tab swap ! end
        new-label
        cel-tab @ cel-n @ ShownLabel.[]
        let l c:ShownLabel in
            a c.name! n c.name_len! l c.label! da c.shown! dn c.shown_len!
            l a n cl-kind
            l
        end
        cel-n @ cl-chain
        cel-n cel-n @ 1 + !
    end
end

# A label's name as given (shown?: as the graph shows it; 0 0: none).
[*, label:int | shown?:int] -> [*, addr:ptr | n:int]
word cl-name
    let l sh in
        0 cel-n @
        let lo hi in
            while lo hi < do
                lo hi + 1 shr let m in
                    cel-tab @ m ShownLabel.[] let c:ShownLabel in
                        c.label@ l == if sh if c.shown@ c.shown_len@ else c.name@ c.name_len@ end ret end
                        c.label@ l < if m 1 + lo! else m hi! end
                    end
                end
            end
        end
        0 0
    end
end

# An operation placed in the program.
[*, rec:StrRec, kind:int | payload:any] -> [*]
word asm-emit-op
    let r k v in
        r str-text
        let a n in
            a n "label" s= a n "jump" s= or a n "branch_zero" s= or if
                k 1 != if
                    r k op-kind-error
                end
                # (a plain build's: ops, the labels named as given)
                rc-st? if
                    v str-text cl-num
                    a n "label" s= if dup li-label else
                        a n "jump" s= if dup li-jump else dup li-goto end
                    end
                    a n "label" s= if 10 elif a n "jump" s= if 9 else 8 end
                    swap 0 rc-put ret
                end
                v str-text li-hkey
                a n "label" s= if li-label else
                    a n "jump" s= if li-jump else li-goto end
                end
                a n "label" s= if
                    v str-text put ":" say ret
                end
                a n "jump" s= if
                    "    jmp " put v str-text put nl ret
                end
                pop-rax
                "    test rax, rax" say
                "    jz " put v str-text put nl
                ret
            end
            a n "for_begin" s= a n "for_end" s= or if
                k v loop-labels
                let la ln ea en in
                    # (its counter followed)
                    rc-st? if
                        la ln cl-num ea en cl-num let lab end_ in
                            a n "for_begin" s= if
                                li-rd li-rd @ 1 + ! lab for-name-taken li-push
                                11
                            else li-close 12 end
                            lab end_ rc-put
                        end
                        ret
                    end
                    a n "for_begin" s= if
                        pop-rax
                        "    cmp rax, 0" say
                        "    jle " put ea en put nl
                        li-rd li-rd @ 1 + !
                        # (as the compiler's own: a loop whose index is read keeps N
                        # beside its counter)
                        rc? if new-label dup 30 swap 0 rc-put
                        else "    sub r13, 8" say "    mov [r13], rax" say -1 end
                        for-name-taken li-push
                        li-n @ 1 - li-rec dw-loop-named
                        opt-align @ if "    align 16" say end
                        la ln put ":" say
                        ret
                    end
                    "    dec qword [r13]" say
                    "    jg " put la ln put nl
                    li-n @ li-floor @ > if li-n @ 1 - li-rec Loop.label@ else -1 end
                    li-close
                    rc? if 31 swap 0 rc-put else drop "    add r13, 8" say end
                    ea en put ":" say
                end
                ret
            end
            a n "word" s= if
                k 1 != if
                    r k op-kind-error
                end
                v @ 0 == if
                    r k op-kind-error
                end
                tok @ tok-len @
                let sa sn in
                    v str-text tok-len swap ! tok swap !
                    # (a call of the word of that name: a macro or a
                    # compile-time word is not expanded or run)
                    find-word dup 0 != if
                        dup Entry.kind@ is? [5 | 6] if
                            drop 0
                        end
                    end
                    dup 0 != if
                        call-entry
                    else
                        drop
                        add-ref
                        "    call " put tok @ tok-len @ put-name nl
                    end
                    tok sa ! tok-len sn !
                end
                ret
            end
            a n "word_ptr" s= if
                k 1 != v @ 0 == or if
                    r k op-kind-error
                end
                tok @ tok-len @
                let sa sn in
                    # (as &NAME: word-pointer reads the name after its &)
                    tok v 7 + ! tok-len v @ 1 + !
                    word-pointer
                    tok sa ! tok-len sn !
                end
                ret
            end
            a n "literal" s= if
                k 0 == if
                    v push-value ret
                end
                k 1 == if
                    v str-text push-bytes ret
                end
                r k op-kind-error
            end
            # (another op: kept, an error where the program emits the
            # definition)
            a n k v op-unsupported-ref
        end
    end
end

# The label of that name in the body being compiled.
[*, addr:ptr | n:int] -> [* | i:int]
word cg-label
    let a n in
        cg-labfloor @
        let i in
            while i cg-nlab @ < do
                cg-labs i CgLabel.[] CgLabel.name@ str-text a n s= if
                    i ret
                end
                1 i+!
            end
        end
        cg-labs cg-nlab @ CgLabel.[]
        dup a n ct-str CgLabel.name!
        -1 CgLabel.at!
        cg-nlab @
        cg-nlab cg-nlab @ 1 + !
    end
end

# The label is here.
[* | i:int] -> [*]
word cg-label-here
    cg-labs swap CgLabel.[] CgLabel.at.addr
    dup @ -1 != if
        "a label placed twice in compile-time code" fail-tok
    end
    cg-n @ !
end

# An operation going to label i (5 jump, 6 branch, 16 and 17 a
# for loop's).
[*, op:int | i:int] -> [*]
word cg-jump-to
    let op li in
        cg-lfix cg-nlfix @ CgJump.[]
        dup cg-n @ CgJump.op!
        li CgJump.label!
        cg-nlfix cg-nlfix @ 1 + !
        # (a branch's place, for the error of what it takes)
        op dup 6 == if loc-add 32 shl else 0 end cg-op
    end
end

# The operations going to labels pointed at them.
[* | code:CgCode] -> [*]
word cg-resolve
    let c:CgCode in
        cg-nlfix @ cg-lfixfloor @ - for
            cg-lfix cg-nlfix @ r@ - CgJump.[]
            let f:CgJump in
                f.label@ cg-labs swap CgLabel.[]
                let lb:CgLabel in
                    lb.at@ -1 == if
                        "a label compile-time code jumps to is not placed"
                        lb.name@ str-text file @ tok-line @ fail-at
                    end
                    f.op@ c.ops[] dup CgOp.arg@ 32 shr 32 shl lb.at@ bor CgOp.arg!
                end
            end
        end
    end
end

# An operation placed in the code being compiled.
[*, rec:StrRec, kind:int | payload:any] -> [*]
word cg-emit-op
    let r k v in
        pv-c? if r k v pv-ct-op-text str-text pv-cop-add end
        r str-text
        let a n in
            a n "label" s= a n "jump" s= or a n "branch_zero" s= or if
                k 1 != if
                    r k op-kind-error
                end
                v str-text cg-label
                let li in
                    a n "label" s= if
                        li cg-label-here ret
                    end
                    a n "jump" s= if 5 else 6 end li cg-jump-to
                end
                ret
            end
            a n "for_begin" s= a n "for_end" s= or if
                k v loop-labels
                let la ln ea en in
                    a n "for_begin" s= if
                        for-name-taken ct-li-push
                        16 ea en cg-label cg-jump-to
                        la ln cg-label cg-label-here
                        ret
                    end
                    cli-n @ cli-floor @ > if cli-n cli-n @ 1 - ! end
                    17 la ln cg-label cg-jump-to
                    ea en cg-label cg-label-here
                end
                ret
            end
            a n "word" s= if
                k 1 != if
                    r k op-kind-error
                end
                v @ 0 == if
                    r k op-kind-error
                end
                tok @ tok-len @
                let sa sn in
                    v str-text tok-len swap ! tok swap !
                    find-word dup 0 != if
                        ct-word-ref
                    else
                        drop
                        tok @ tok-len @ ct-builtin-id dup 0 == if
                            # (found when it runs)
                            drop 26 tok @ tok-len @ ct-str cg-op
                        else
                            ct-builtin-op
                        end
                    end
                    tok sa ! tok-len sn !
                end
                ret
            end
            a n "word_ptr" s= k 1 == and if
                # (found when it runs)
                ct-tb-n @
                let s0 in
                    '&' tb-byte v str-text tb-append
                    26 ct-tb s0 + ct-tb-n @ s0 - ct-str cg-op
                    ct-tb-n s0 !
                end
                ret
            end
            a n "literal" s= if
                k 0 == if
                    1 v cg-op ret
                end
                k 1 == if
                    1 v ct-const-op ret
                end
                r k op-kind-error
            end
            # (another op: kept, an error where the program emits the
            # definition)
            a n k v op-unsupported-ref
        end
    end
end

# An op compile-time code emits, logged.
[*, rec:StrRec, kind:int | payload:any] -> [*]
word lg-ct-op
    let r k v in
        r k v pv-ct-op-text pv-pend-set
        r str-text
        let a n in
            a n "branch_zero" s= if 4 v str-text lg-op ret end
            a n "jump" s= if 5 v str-text lg-op ret end
            a n "label" s= if 6 v str-text lg-op ret end
            a n "for_begin" s= a n "for_end" s= or if
                k v loop-labels
                let la ln ea en in
                    # (its end label in its text: the record holds one)
                    ct-tb-n @ a n tb-append " {'loop': '" tb-append la ln tb-append
                    "', 'end': '" tb-append ea en tb-append "'}" tb-append
                    tb-take pv-pend-set
                    a n "for_begin" s= if 7 else 8 end la ln lg-op
                end
                ret
            end
            a n "for_drop" s= if 15 lg-op0 ret end
            a n "list_begin" s= if 13 lg-op0 ret end
            a n "list_end" s= if 14 lg-op0 ret end
            a n "ret" s= if 9 lg-op0 ret end
            a n "literal" s= if
                k 0 == if 1 v 0 lg-op ret end
                k 1 == if 2 lg-op0 ret end
                0 lg-op0 ret
            end
            a n "word" s= k 1 == and if 3 v str-text lg-op ret end
            a n "word_ptr" s= k 1 == and if 12 v str-text lg-op ret end
            0 lg-op0
        end
    end
end

[*, rec:StrRec, kind:int | payload:any] -> [*]
word emit-op
    ct-target @ if
        cg-emit-op ret
    end
    # (the op is built first)
    let r k v in
        r str-text
        let a n in
            a n "label" s= a n "jump" s= or a n "branch_zero" s= or k 1 != and if
                r k op-kind-error
            end
        end
        r k v lg-ct-op
        r k v
    end
    # (outside a definition: top-level code, an error once the input is read)
    cur-def @ 0 == if
        drop drop drop
        dsp @ dsp-len @ dsp-line @
        let a n l in
            tl-file @ 0 == if
                tl-tok a ! tl-len n ! tl-line l ! tl-file dsp-file @ ! tl-col a col-of ! tl-op 1 !
            end
        end
        ret
    end
    ctl-n @ 0 == if
        "ct-op-emit: outside a definition" fail-tok
    end
    asm-emit-op
end

# "'end' of a 'T' frame: close_ops[i]", the close op cl-i of the frame
# cl-map (to the text being built).
[*] -> [*]
word close-op-prefix
    "[parser-control-frame-invalid] 'end' of a '" tb-append cl-map @ frame-type tb-append
    "' frame: close_ops[" tb-append cl-i @ tb-dec "]" tb-append
end

# A close operation placed.
[*, kind:int | payload:any] -> [*]
word op-desc
    swap 8 != if
        0 0
    else
        dup "op" map-lookup drop
    end
    let d k v in
        k 1 != if
            ct-tb-n @
            let s in
                close-op-prefix " is not a usable op" tb-append
                s tb-take str-text fail-tok
            end
        end
        v d "data" map-lookup drop emit-op
    end
end

# (fails) an end closes a block that is not complete: the block is noted with the error.
[*, addr:ptr | n:int] -> [*]
word frame-close-fail ct-target @ not if ctl-n ctl-n @ 1 + ! end fail-tok end noreturn

# A frame's end: its close operations placed.
[* | map:CtMap] -> [*]
word frame-close
    let m in
        m frame-type
        let ta tn in
            ta tn "begin" s= if
                "[parser-control-mismatch] 'begin' loops close with 'again', not 'end'" fail-tok
            end
            ta tn "while_open" s= if
                "[parser-control-mismatch] 'while' loop has no 'do': write 'while <condition> do <body> end'" frame-close-fail
            end
            # (an if after it takes it off)
            ta tn "elif" s= if
                m frame-elif-error frame-close-fail
            end
        end
        m "close_ops" map-lookup drop
        let k l in
            k 7 == if
                ret
            end
            k 2 != if
                ct-tb-n @
                let s in
                    "[parser-control-frame-invalid] control frame field 'close_ops' must be a list or nil, got " tb-append
                    k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            0
            cl-map m !
            let i in
                while i l @ < do
                    cl-i i !
                    l i list-at val@ op-desc
                    1 i+!
                end
            end
            cl-map 0 !
        end
    end
end

# map, or 0: the innermost block of the body, when compile-time code opened it.
# The control stack's entries below compile-time code's view: those
# under ctl-base, and the definition's body when one is read (code run
# with none open, sees its stack from the bottom).
[*] -> [* | n:int]
word ctl-floor
    ctl-base @
    ctl-n @ over > if
        dup ctl swap Block.[] Block.kind@ 0 == over ctl-fr swap BlockFrame.[] BlockFrame.frame@ 0 == and if 1 + end
    end
end

[*] -> [* | map:CtMap|0]
word ctl-top-frame
    ctl-n @ ctl-base @ > if
        ctl-fr ctl-n @ 1 - BlockFrame.[] BlockFrame.frame@ ret
    end
    0
end

[*] -> [*]
word close-ctl-frame
    ctl-top-frame as CtMap
    # (its close ops checked with it open: an error is inside it)
    dup frame-check
    dup frame-scope? if 0 dfr-scope-close drop end
    ctl-n ctl-n @ 1 - !
    dup frame-close
    frame-ends
end

# (fails) a close op of the frame is not a map with a name.
[* | map:CtMap] -> [*]
word frame-check
    "close_ops" map-lookup drop
    let k l in
        k 2 == if
            0
            let i in
                while i l @ < do
                    l i list-at val@
                    let dk d in
                        dk 8 == and-if d "op" map-lookup drop drop 1 == end
                        not if
                            ct-tb-n @
                            let s in
                                cl-i i ! cl-map ctl-top-frame !
                                close-op-prefix " is not a usable op" tb-append
                                s tb-take str-text fail-tok
                            end
                        end
                    end
                    1 i+!
                end
            end
        end
        k 2 != k 7 != and if
            ct-tb-n @
            let s in
                "[parser-control-frame-invalid] control frame field 'close_ops' must be a list or nil, got " tb-append
                k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
    end
end

# The type of block i, by name.
[* | i:int] -> [*, addr:ptr | n:int]
word ctl-type-name
    let i in
        ctl-fr i BlockFrame.[] BlockFrame.w.addr WordFrame.def@ dup if BlockWord.type@ str-text ret end drop
        ctl-fr i BlockFrame.[] BlockFrame.type@
        match
            [1] => "begin"
            [6] => "begin"
            [2] => "for"
            [3] => "loop"
            [5] => "match"
            [7] => "let" [8] => "defer" [9] => "arena-scope"
            [_] =>
                ctl i Block.[] @ 1 == if
                    ctl-fr i BlockFrame.[] BlockFrame.given@ -1 == if
                        "if" ret
                    end
                    "else" ret
                end
                "block"
        end
    end
end

# Block i, the compiler's own, as compile-time code sees it.
[* | i:int] -> [* | map:CtMap]
word builtin-frame
    map-make
    let i m in
        m "type" 1 i ctl-type-name ct-str map-sput
        m "line" 0 ctl-fr i BlockFrame.[] BlockFrame.line@ map-sput
        m "column" 0 ctl-fr i BlockFrame.[] BlockFrame.col@ map-sput
        m
    end
end

# ct-control-push.
[* | map:CtMap] -> [*]
word frame-push
    map-copy
    let m in
        # (a compiler's block compile-time code took off, back as it was)
        ct-target @ not popped-n @ 0 > and if
            m ctl-n @ builtin-frame frame-same? if
                ctl-n ctl-n @ 1 + ! popped-n popped-n @ 1 - !
                ret
            end
        end
        ct-target @ bw-popped @ 0 > and if
            cgf-n cgf-n @ 1 + !
            m bw-map frame-same? if -1 bw-popped+! ret end
            cgf-n cgf-n @ 1 - !
        end
        popped-n 0 ! 0 bw-popped!
        m "line" map-lookup drop drop
        m "column" map-lookup drop drop
        let lk ck in
            lk 0 != ck 0 != or if
                tok-at let l c in m "line" 0 l map-sput m "column" 0 c map-sput end
            end
        end
        ct-target @ if
            # ("scope" says nothing here: no defer is in compile-time code)
            m frame-scope? 2 == if
                "[parser-control-frame-invalid] a block with exits (as task-group) cannot be in code that runs in the compiler: a compile-time word, an eval, the REPL" fail-tok
            end
            cgf cgf-n @ CtFrame.[] m frame-locals let f:CtFrame l in
                m f.map! cg-mdepth @ f.matches! ctb-n @ f.blocks! f.w.addr 0 WordFrame.def!
                cg-wdepth @ f.lets!
                cg-nloc @ f.nloc! cg-slot @ f.slot! let-nst @ f.nst! 0 f.cells!
                l if
                    l frame-names f.cells!
                    f.nloc@ f.slot@ f.cells@ ct-let-enter
                end
            end
            cgf-n cgf-n @ 1 + !
            ret
        end
        m frame-opens
        # (outside a definition too: the frame stays open for what is read
        # next)
        m frame-type
        let ta tn in
            ctl ctl-n @ Block.[]
            dup ta tn "if" s= ta tn "else" s= or if 1 else 2 end Block.kind!
            0 Block.merged!
        end
        ctl-fr ctl-n @ BlockFrame.[]
        dup m BlockFrame.frame!
        dup BlockFrame.w.addr 0 WordFrame.def!
        dup 0 BlockFrame.type!
        dup -1 BlockFrame.given!
        dup BlockFrame.line.addr m "line" map-lookup drop swap drop !
        dup wdepth @ BlockFrame.withs!
        BlockFrame.col.addr m "column" map-lookup drop swap drop !
        ctl-n ctl-n @ 1 + !
        m frame-scope? dup if
            2 == if 2 dfr-force! end
            1 dfr-scope-open
        else
            drop
        end
    end
end

# The frame's field is a number other than 0.
[*, map:CtMap, addr:ptr | n:int] -> [* | bool]
word frame-flag? map-lookup drop swap 0 == swap 0 != and end

# The frame's "locals", 0 when it has none.
[* | map:CtMap] -> [* | list:any]
word frame-locals
    "locals" map-lookup drop
    let k v in
        k 7 == if 0 ret end
        k 2 != if
            ct-tb-n @
            let s in
                "[parser-control-frame-invalid] control frame field 'locals' must be a list of tokens or nil, got " tb-append
                k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
        v @ if v else 0 end
    end
end

# The frame's block is a scope defers run at the end of: 1, or 2 when the
# code opening it adds one ("exits"); else 0.
[* | map:CtMap] -> [* | kind:bool]
word frame-scope?
    dup "exits" frame-flag? if drop 2 ret end
    "scope" frame-flag?
end

# A frame with "locals" (names, as let's: their values taken from the
# stack to a runtime frame), "scope" or "exits": checked, the names made
# locals and the runtime frame entered.
[* | map:CtMap] -> [*]
word frame-opens
    dup frame-locals over frame-scope?
    let m l sc in
        l sc or 0 == if ret end
        cur-def @ 0 == dsc-n @ 0 == or if m frame-type "outside a definition" dfr-fail end
        sc 2 == if m frame-type dfr-place-check end
        l if
            "swap" call-add "!" call-add "@" call-add
            nlocals @
            l frame-names frame-enter
            let-kind-notes
        end
    end
end

# The tokens, NAME or NAME:KIND, made locals of the frame entered next;
# the cells they take.
[* | tokens:CtList] -> [* | cells:any]
word frame-names
    tok @ tok-len @ tok-line @ ct-target @ if cg-nloc else nlocals end @ 0
    let l t n tl first cells in
        l @ for
            l l @ r@ - list-at val@
            let k v:TokenValue in
                k 3 != if "[parser-control-frame-invalid] control frame field 'locals' must be a list of tokens or nil" fail-tok end
                # (at the token's own text, for an error)
                v.text@ str-text tok-len swap ! tok swap !
                v.len@ tok-len @ == if v.place@ tok-len @ tok @ tok-len @ s= if tok v.place@ ! end end
                tok-line v.line@ !
            end
            cells first ct-target @ if ct-let-name else let-name end cells+!
        end
        tok t ! tok-len n ! tok-line tl !
        cells
    end
end

# The runtime frame of a block compile-time code opened left, its locals
# gone.
[* | map:CtMap] -> [*]
word frame-ends
    frame-locals 0 == if ret end
    while nlocals @ floor @ > and-if nlocals @ 1 - locals entry Local.depth@ wdepth @ == end do
        nlocals nlocals @ 1 - !
    end
    frame-leave
end


# What is told when a block's keyword comes after an elif without its if (m the elif's).
[* | map:CtMap] -> [*, addr:ptr | n:int]
word frame-elif-error
    ct-tb-n @ let m s in
        "[parser-control-mismatch] 'elif' at " tb-append m frame-place tb-append " has no 'if' before this '" tb-append tok @ tok-len @ tb-append "': write 'elif <condition> if <body>'" tb-append
        s tb-take str-text
    end
end

# ct-control-take: the innermost block's frame popped when it is of that type; else the
# error the compiler's own keywords give, at the word being run.
[*] -> [* | map:CtMap]
word frame-take
    "ct-control-take" cpop-string-for str-text "ct-control-take" cpop-string-for str-text
    let wa wn ta tn in
        bw-top if bw-top-type ta tn s= if frame-pop ret end end
        ct-target @ if
            cgf-n @ cgf-floor @ > if cgf cgf-n @ 1 - CtFrame.[] CtFrame.map@ else 0 end
        elif ctl-n @ ctl-floor > if ctl-top-frame else 0 end
        let fm in
            fm and-if fm frame-type ta tn s= end if frame-pop ret end
            fm
        end
        dup if dup frame-type "elif" s= if frame-elif-error else drop 0 0 end else 0 end
        dup 0 == if 2drop ct-target @ if wa wn ctb-control-error-text else wa wn control-error-text end end
        dg-nostack 1 ! ovr-end
        dg-col tok-column ! dg-len tok @ tok-len @ cp-count ! dg-line tok-line @ !
        0 0 file @ tok-line @ fail-at
    end
end

# ct-control-pop.
[*] -> [* | map:CtMap]
word frame-pop
    ct-target @ if
        cgf-n @ cgf-floor @ <= if
            "[parser-control-underflow] ct-control-pop: control stack underflow" fail-tok
        end
        # (a block word's: off, and back when it is pushed as it was)
        bw-top if bw-map cgf-n cgf-n @ 1 - ! 1 bw-popped+! ret end
        cgf cgf-n @ 1 - CtFrame.[] CtFrame.cells@ if
            "[parser-control-frame-invalid] ct-control-pop: a block with locals or a scope is closed by its 'end'" fail-tok
        end
        cgf-n cgf-n @ 1 - !
        cgf cgf-n @ CtFrame.[] CtFrame.map@ map-copy ret
    end
    ctl-n @ ctl-floor <= if
        "[parser-control-underflow] ct-control-pop: control stack underflow" fail-tok
    end
    ctl-top-frame
    dup 0 == if
        # (the compiler's own block, its frame off the stack, the block's own
        # end then the next block's; pushed back as it was, the block again,
        # see frame-push and block-body)
        drop ctl-n @ 1 - builtin-frame
        ctl-n ctl-n @ 1 - !
        popped-n popped-n @ 1 + !
        ret
    end
    dup frame-locals over frame-scope? or if
        "[parser-control-frame-invalid] ct-control-pop: a block with locals or a scope is closed by its 'end'" fail-tok
    end
    ctl-n ctl-n @ 1 - !
    map-copy
end

# The frames have one type, line and column.
[*, map:CtMap | map:CtMap] -> [* | bool]
word frame-same?
    let a b in
        a frame-type b frame-type s=
        a "line" map-lookup drop swap drop b "line" map-lookup drop swap drop == and
        a "column" map-lookup drop swap drop b "column" map-lookup drop swap drop == and
    end
end

# The innermost block of the code being compiled when it is the compiler's own
# (0: compile-time code opened it, or none is open).
[*] -> [* | block:CtBlock]
word ct-own-block
    ctb-n @ cgf-n @ cgf-floor @ > if cgf cgf-n @ 1 - CtFrame.[] CtFrame.blocks@ ctb-floor @ max else ctb-floor @ end
    > if ctb-top else 0 end
end

# It as builtin-frame has a program's.
[* | block:CtBlock] -> [* | map:CtMap]
word ct-block-frame
    map-make
    let b:CtBlock m in
        m "type" 1
        b.kind@ match
            [1] => "if" [2] => "else" [3 | 5] => "begin" [4] => "loop" [6] => "for" [9] => "let" [_] => "match"
        end
        ct-str map-sput
        m "line" 0 b.line@ map-sput
        m "column" 0 b.col@ map-sput
        m
    end
end

# ct-control-peek.
[*] -> [*, kind:int | payload:any]
word frame-peek
    ct-target @ if
        ct-own-block dup if 8 swap ct-block-frame ret end drop
        cgf-n @ cgf-floor @ <= if
            7 0 ret
        end
        bw-top if 8 bw-map ret end
        8 cgf cgf-n @ 1 - CtFrame.[] CtFrame.map@ map-copy ret
    end
    ctl-n @ ctl-floor <= if
        7 0 ret
    end
    ctl-top-frame
    dup if
        8 swap map-copy ret
    end
    drop
    8 ctl-n @ 1 - builtin-frame
end

[*] -> [* | any]
word frame-depth
    ct-target @ if
        cgf-n @ cgf-floor @ - ctb-n @ ctb-floor @ - + ret
    end
    ctl-n @ ctl-floor - 0 max
end

# The first scope block i of the control stack or one in it is.
[* | i:int] -> [* | scope:any]
word dsc-over
    dsc-n @
    let i k in
        while k 0 > and-if k 1 - dsc-rec 8 + @ i > end do -1 k+! end
        k
    end
end

# A break or continue of a loop compile-time code opened
# in the program, when one is the innermost.
[* | isbreak:int] -> [* | bool]
word asm-frame-exit
    ctl-n @ brk @ 0 < if ctl-base @ else loop-ctl @ 1 + end
    let isbreak i lo in
        begin
            -1 i+!
            i lo < if
                0 ret
            end
            ctl-fr i BlockFrame.[] BlockFrame.w.addr WordFrame.def@ dup if BlockWord.loop@ end if i isbreak bw-leave-asm 1 ret end
            ctl-fr i BlockFrame.[] BlockFrame.frame@
            let fm in
                fm if
                    fm frame-loop-kind
                    let fk in
                        fk if
                            i dsc-over isbreak if 4 else 5 end dfr-leave
                            wdepth @ ctl-fr i BlockFrame.[] BlockFrame.withs@ - lg-leaves
                            wdepth @ ctl-fr i BlockFrame.[] BlockFrame.withs@ - unwind
                            fm isbreak fk frame-target
                            let ta tn in
                                isbreak fk 1 == and if
                                    rc? if 13 0 0 rc-put else "    add r13, 8" say end
                                    li-rd li-rd @ 1 - !
                                end
                                isbreak fk 1 == and if 15 lg-op0 end
                                5 ta tn lg-op
                                rc-st? if ta tn cl-num dup li-jump 9 swap 0 rc-put
                                else ta tn li-hkey li-jump "    jmp " put ta tn put nl end
                            end
                            1 ret
                        end
                    end
                end
            end
        again
    end
end

# What a break or continue to the compile-time frame i leaves: the let blocks
# and the matches inside it.
[* | i:int] -> [*]
word cg-leave-blocks
    cgf swap CtFrame.[] let f:CtFrame in
        cg-wdepth @ f.lets@ - pv-cop-leaves
        cg-mdepth @ f.matches@ - for
            "match_leave" pv-cop-add
            21 ct-plain @ 48 shl rm-op
        end
    end
end

# The same in compile-time code being compiled.
[* | isbreak:int] -> [* | bool]
word cg-frame-exit
    cgf-n @
    let isbreak i in
        begin
            -1 i+!
            i cg-loopf @ < if
                0 ret
            end
            cgf i CtFrame.[] CtFrame.w.addr WordFrame.def@ dup if BlockWord.loop@ end if
                i cg-leave-blocks
                i isbreak bw-leave-ct
                1 ret
            end
            cgf i CtFrame.[] CtFrame.map@
            let fm in
                fm if fm frame-loop-kind else 0 end
                let fk in
                    fk if
                        i cg-leave-blocks
                        fm isbreak fk frame-target
                        let ta tn in
                            isbreak fk 1 == and if
                                15 ct-builtin-op
                            end
                            5 ta tn cg-label cg-jump-to
                        end
                        1 ret
                    end
                end
            end
        again
    end
end

# The built-ins

# A nonempty string popped (the errors: "WORD: WHAT must be a string, got
# KIND"; "WORD: WHAT must not be empty").
[*, word-addr:ptr, word-n:int, what-addr:ptr | what-n:int] -> [* | str:any]
word cpop-nonempty
    let wa wn ha hn in
        cpop
        let k v in
            k 1 != v 0 == or or-if v @ 0 == end if
                ct-tb-n @
                let s in
                    k 1 != if "[ct-argument-type] " else "[ct-argument-invalid] " end tb-append
                    wa wn tb-append ": " tb-append ha hn tb-append
                    k 1 != if
                        " must be a string, got " tb-append k kind-text tb-append
                    else
                        " must not be empty" tb-append
                    end
                    s tb-take str-text fail-tok
                end
            end
            v
        end
    end
end

# A control frame popped ("WORD: expects a control frame map, got KIND"
# otherwise).
[*, word-addr:ptr | word-n:int] -> [* | map:any]
word cpop-frame
    let wa wn in
        cpop
        let k v in
            k 8 != if
                ct-tb-n @
                let s in
                    "[ct-argument-type] " tb-append wa wn tb-append ": expects a control frame map, got " tb-append
                    k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            v
        end
    end
end

[*] -> [*]
word b-frame-new
    "[ct-argument-type] ct-control-frame-new: type must be a string" cpop-str-as map-make
    let r m in
        m "type" 1 r map-sput
        8 m cpush
    end
end

[*] -> [*]
word b-control-set
    cpop "[ct-argument-type] ct-control-set: key must be a string" cpop-str-as
    "ct-control-set" cpop-frame
    let vk vp key m in
        m 1 key vk vp map-put
        8 m cpush
    end
end

# ct-control-get (with the flag) or ct-control-get?
[* | bool] -> [*]
word b-control-get
    dup if "[ct-argument-type] ct-control-get: key must be a string" else "[ct-argument-type] ct-control-get?: key must be a string" end
    cpop-str-as
    over if "ct-control-get" else "ct-control-get?" end cpop-frame
    let wantflag key m in
        m key str-text map-lookup
        wantflag if
            rot rot cpush cpush-int
        else
            drop cpush
        end
    end
end

[*] -> [*]
word b-add-close-op
    cpop "ct-control-add-close-op" "op" cpop-nonempty "ct-control-add-close-op" cpop-frame
    let dk dp op m in
        map-make
        let d in
            d "op" 1 op map-sput
            d "data" dk dp map-sput
            m "close_ops" map-lookup drop let k l in
                k 2 == if
                    l 8 d list-push
                elif k 7 == if
                    m close-ops 8 d list-push
                else
                    ct-tb-n @
                    let s in
                        "[ct-argument-type] ct-control-add-close-op expects a frame whose close_ops is a list or nil, got " tb-append
                        k kind-text tb-append
                        s tb-take str-text fail-tok
                    end
                end
            end
        end
        8 m cpush
    end
end

[*] -> [*]
word b-label-new
    "[ct-argument-type] ct-label-new: prefix must be a string" cpop-str-as str-text label-new 1 swap cpush
end

[*] -> [*]
word b-op-emit
    cpop "ct-op-emit" "op" cpop-nonempty
    let dk dp r in
        r dk dp emit-op
    end
end

# ct-parser-collect-block [*] -> [*, tokens:any | found:any]
[*] -> [*]
word b-collect-block
    flush-direct
    list-make 0 -1
    let l depth elm in
        begin
            token
            tok-len @ 0 == if 2 l cpush 0 cpush-int ret end
            depth elm blk-step elm! dup depth! 0 < if break end
            l 3 tok-value list-push
        again
        2 l cpush 1 cpush-int
    end
end

# ct-scope-exit [*] -> [* | how:any]: the way out of its scope the defer's body
# is read for now, nil outside one.
[*] -> [*]
word b-scope-exit
    dfr-how @
    match
        [1] => "end" ct-str 1 swap cpush
        [2] => "ret" ct-str 1 swap cpush
        [3] => "?ret" ct-str 1 swap cpush
        [4] => "break" ct-str 1 swap cpush
        [5] => "continue" ct-str 1 swap cpush
        [6] => "throw" ct-str 1 swap cpush
        [_] => 7 0 cpush
    end
end

# ct-scope-on-exit [* | tokens:any] -> [*]
[*] -> [*]
word b-scope-on-exit
    2 cpop-kind list-copy
    let l in
        l @ for
            l r@ 1 - list-at Value.kind@ 3 != if "[ct-argument-type] ct-scope-on-exit expects a list of tokens" fail-tok end
        end
        # (closed by the end read last, or one made)
        l 3 tok-value
        "end" tok= not if "end" ct-str over swap TokenValue.text! end
        list-push
        l dfr-on-exit
    end
end

[*] -> [* | p:ptr:rax]
inline :asm bo-names { lea rax, [rel l2s_vars + 0x3918] } ;      # the words ct-parser-register-block-opener named: a block (0: none
         # yet) of a count, then (addr, len) pairs, 64 at most

# Where the name is in bo-names, or -1.
[*, addr:ptr | n:int] -> [* | index:int]
word bo-find
    let a n in
        bo-names @ dup 0 == if drop -1 ret end
        0
        let b:Names i in
            while i b.count@ < do
                i b.name[] dup Text.at@ swap Text.len@ a n s= if i ret end
                1 i+!
            end
            -1
        end
    end
end

global bo-mask     # a bit for the first byte and length of each word there

[*, addr:ptr | n:int] -> [* | bit:int]
word bo-bit 5 * swap u8@ + 63 band 1 swap shl end

# The token may be one the scans ahead for an end look at (ct-word-ahead?'s
# and dfr-scan's): it starts and is as long as one of their
# words (a bit for each length), or as one of
# ct-parser-register-block-opener's.
[*] -> [* | bool]
word scan-word?
    tok @ tok-len @ bo-bit bo-mask @ band if 1 ret end
    tok-len @ 12 > if 0 ret end
    tok @ u8@
        match
            ['e'] => 0x58
            ['i'] => 0x244
            ['w'] => 0x30
            ['f'] => 0x8
            ['c'] => 0x11e0
            ['l'] => 0x8
            ['d'] => 0x20
            ['m'] => 0x20
            ['a'] => 0x820
            ['b'] => 0x30
            ['v'] => 0x80
            ['s'] => 0x40
            ['p'] => 0x100
            ['t'] => 0x8
            ['o'] => 0x100
            [':'] => 0x10
            ['['] => 0x2
            [']'] => 0x2
            ['`'] => 0x2
            [_] => 0
        end
    tok-len @ shr 1 band
end

# The token is a word ct-parser-register-block-opener named: it opens a
# block that `end` closes, as the scans ahead for an `end` count it.
[*] -> [* | bool]
word block-opener?
    lang-block? if 1 ret end
    tok @ tok-len @ bo-bit bo-mask @ band 0 == if 0 ret end
    tok @ tok-len @ bo-find 0 >=
end

ifdef L2S_LIBRARY
[*] -> [* | n:int]
word bo-count bo-names @ dup if as Names Names.count@ end end

# The names there after the first n are no openers.
[* | n:int] -> [*]
word bo-cut
    let n in
        while bo-count n > do
            bo-names @ dup Names.count@ 1 - 2dup Names.count!
            Names.name[] Text.at@ hfree
        end
    end
end
endif

[*] -> [*]
word b-block-opener
    "ct-parser-register-block-opener" "name" cpop-nonempty str-text
    let a n in
        a n bo-find 0 >= if ret end
        a n bo-bit bo-mask @ bor bo-mask!
        bo-names @ 0 == if 1032 halloc dup 0 ! bo-names swap ! end
        # (as many as given: room for twice as many at 64, 128, ...)
        bo-names @ @ dup 64 >= over dup 1 - band 0 == and if
            2 * Text.size * Names.name.offset + bo-names @ swap hrealloc bo-names swap !
        else
            drop
        end
        n halloc dup a n memcpy 2drop
        bo-names @ dup Names.count@ Names.name[]
        dup rot Text.at! n Text.len!
        bo-names @ dup Names.count@ 1 + Names.count!
    end
end

# ct-control-register-override (1) or -unregister-override (0).
[* | set:int] -> [*]
word b-override
    dup if "[ct-argument-type] ct-control-register-override: name must be a string"
    else "[ct-argument-type] ct-control-unregister-override: name must be a string" end
    cpop-str-as str-text
    let doset a n in
        a n override-index 0 < if
            ct-tb-n @
            let s in
                "[ct-argument-invalid] " tb-append
                doset if "ct-control-register-override" else "ct-control-unregister-override" end tb-append
                ": only if, else, elif, for, while, do, let, defer, and arena-scope can be overridden, got '" tb-append a n tb-append
                "'" tb-append
                s tb-take str-text fail-tok
            end
        end
        a n find-name
        1 a n override-index shl
        let e bit in
            # (no word of the name: one is registered, with no handler)
            ovr-pend @ bit bor bit - ovr-pend swap !
            e 0 == if
                doset if ovr-pend ovr-pend @ bit bor ! end
                ret
            end
            e Entry.flags.addr ev-keep-cell
            doset if
                e Entry.flags.addr dup @ 32 bor !
                ovr-pend ovr-pend @ bit 16 shl bor !
            else
                e Entry.flags.addr dup @ dup 32 band - !
                ovr-pend ovr-pend @ bit 16 shl bor bit 16 shl - !
            end
        end
    end
end
