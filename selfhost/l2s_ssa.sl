# l2s's SSA form (-O3): the pass over each definition's ops into a graph
# of values in SSA form, its passes over that graph, the allocation of
# registers and the code written from it, with the words called with
# their arguments in registers (wr_NAME), is l2s_ssa_c.sl (first
# translated from the retired l2c's C, hand-written L2 since).  This file
# is the C world that code sees: its memory model, the C library it
# calls, and the structures it reads (Word, Definition, Op, EmitContext
# ...) made from l2s's dictionary and ops.
#
# The memory model of the translated code: every scalar is a cell (8
# bytes, a char 1), a struct a field per cell; scalar locals are a with
# frame's cells, struct and array locals are on a stack of their own
# (cstk), globals in a block of memory (cglob).  A 32-bit int is kept
# sign-extended in its cell (sx32 where C narrows).  The structs the
# translation laid out as C does (PACKED_STRUCTS: the form's values, made
# by the million) hold their ints in 4 bytes and their bools in 1, read
# and written by ci32@, cu32@ and ci32!.

inline :asm cstk [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3400] } ;       # the struct and array locals' stack (its top)
inline :asm cglob [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3408] } ;      # the translated code's globals
inline :asm tx-stk [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3410] } ;     # the texts being formatted (24 bytes each:
inline :asm tx-n [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3418] } ;       # address, length, room), how many
inline :asm ssa-ctx [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3420] } ;    # l2c's EmitContext, the Dictionary, the
inline :asm ssa-dict [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3428] } ;   # Parser (the definitions), the builder
inline :asm ssa-parser [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3430] } ;
inline :asm ssa-builder [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3438] } ;
inline :asm ssa-bad [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3440] } ;    # a word the form cannot take was met: the
                                        # definition's code is l2s's own
inline :asm ssa-strs [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3448] } ;   # each string literal's label (C string), by
                                        # its number; the room
inline :asm ssa-scap [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3458] } ;
inline :asm opt-o3 [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3460] } ;     # -O3: the SSA form
inline :asm ssa-ready [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3468] } ;  # its structures made
inline :asm ssa-alias [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3470] } ;  # the definition's merged labels: pairs of label and the one it is
inline :asm ssa-nalias [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3488] } ; # their count
inline :asm ssa-ext [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3490] } ;    # the C calls l2s wrote as text: where in the code, the
inline :asm ssa-next [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3498] } ;   # function, the count a variadic one took, its text and
inline :asm ssa-extcap [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x34a0] } ; # whether its result is pushed (48 bytes each), how many, the room
inline :asm ca-bins [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x34a8] } ;    # the C world's heap: its free blocks by size class,
inline :asm ca-cur [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4590] } ;     # where the next block is carved from the chunk, the
inline :asm ca-end [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4598] } ;     # chunk's end
inline :asm opt-irrep [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3478] } ;  # --ir-report: each definition's fate on stderr
inline :asm opt-irdump [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3480] } ; # --dump-ir: the form of each on stderr

# ---- The C model's own operations ------------------------------------------

# (shifts, not :asm reading the cell: -O3 keeps them in registers)
inline word sx8 56 shl 56 sar end
inline word sx32 32 shl 32 sar end
inline word zx32 32 shl 32 shr end
# (a 32-bit int field of a struct laid out as C does: -O3 makes each a
# movsxd, mov or 32-bit store in place)
#ci32@ [* | addr:ptr] -> [* | n:int]
:asm ci32@ [* | addr:ptr:rax] -> [* | n:int:rax] { movsxd rax, dword [rax] }
;
#cu32@ [* | addr:ptr] -> [* | n:int]
:asm cu32@ [* | addr:ptr:rax] -> [* | n:int:rax] { mov eax, dword [rax] }
;
#ci32! [*, addr:ptr | n:int] -> [*]
:asm ci32! {
    mov rax, [r12]
    mov rcx, [r12 + 8]
    mov dword [rcx], eax
    add r12, 16
}
;
#ctz64 [* | x] -> [* | n:int]
# Its trailing zero bits (x not 0).
inline :asm ctz64 {
    bsf rax, [r12]
    mov [r12], rax
} ;

#c-tri_u128 [* | n:int] -> [* | t]
# (n n + 1) / 2 of n as 64 bits (C's through 128 bits).
word c-tri_u128
    dup 1 band if dup 1 + 1 shr * else dup 1 shr swap 1 + * end
end

# ---- The C library ---------------------------------------------------------

# The C world's heap: a block of up to 1008 bytes is taken from a free list
# of its size class (16-byte steps, its head included), a larger one, up
# to 1 GiB, is a power of two of bytes (class 100 + its log) from its
# class's list; a block freed goes on its class's list.  A block no list
# has is carved from a chunk of 4 MiB mapped for the heap (one over 1 MiB
# mapped on its own), memory not used before: all 0, which c-zalloc does
# not clear again.  (Not the stdlib's halloc: it looks its free list
# through for each block.)  A larger block still is halloc's.  The cell
# before a block holds its class (0: halloc's, its size in the cell
# before).

#ca-log2up [* | n:int] -> [* | k:int]
# The least k with 2^k >= n (n > 1).
inline :asm ca-log2up [* | n:int:rax] -> [* | k:int:rax] {
    dec rax
    bsr rax, rax
    inc rax
} ;

#ca-carve [* | n:int] -> [* | p:ptr]
# n bytes (a multiple of 16) of the current chunk, a new chunk of 4 MiB
# mapped when it has not the room.
word ca-carve
    ca-cur @ over + ca-end @ > if
        # (4 MiB with zero-pages' own cells)
        4194288 zero-pages
        dup 4194288 + ca-end swap !
        ca-cur swap !
    end
    ca-cur @ dup rot + ca-cur swap !
end

#ca-get [* | n:int] -> [*, p:ptr | fresh:flag]
# n bytes, 16-byte aligned, and whether they are memory not used before
# (all 0).
word ca-get
    ca-bins @ 0 == if 136 8 * halloc dup 136 8 * 0 fill-bytes ca-bins swap ! end
    dup 1008 > over 1073741824 <= and if
        ca-log2up 100 +
        with c in
            ca-bins @ c @ 8 * + @
            dup if
                dup @ ca-bins @ c @ 8 * + swap !
                0 ret
            end
            drop
            1 c @ 100 - shl 16 +
            dup 1048592 > if
                zero-pages
            else
                ca-carve
            end
            dup 8 + c @ !
            16 + 1
        end
        ret
    end
    dup 1008 <= if
        15 + 4 shr 1 +
        with c in
            ca-bins @ c @ 8 * + @
            dup if
                dup @ ca-bins @ c @ 8 * + swap !
                0 ret
            end
            drop
            c @ 16 * ca-carve
            dup 8 + c @ !
            16 + 1
        end
        ret
    end
    dup 16 + halloc
    dup rot !
    dup 8 + 0 !
    16 + 0
end

#ca-alloc [* | n:int] -> [* | p:ptr]
# n bytes, 16-byte aligned.
word ca-alloc ca-get drop end

#ca-free [* | p:ptr] -> [*]
word ca-free
    dup 8 - @
    dup 0 == if drop 16 - hfree ret end
    with p c in
        p @ ca-bins @ c @ 8 * + @ !
        ca-bins @ c @ 8 * + p @ !
    end
end

#ca-realloc [*, p:ptr | n:int] -> [* | p':ptr]
# p's block made n bytes (p itself when it has the room).
word ca-realloc
    over 0 == if nip ca-alloc ret end
    over 8 - @ dup 0 == if drop over 16 - @ else dup 100 >= if 100 - 1 swap shl else 16 * 16 - end end
    with p n cap in
        n @ cap @ <= if p @ ret end
        n @ ca-alloc
        dup p @ cap @ memmove
        p @ ca-free
    end
end

#c-xmalloc [* | size:int] -> [* | p:ptr]
word c-xmalloc dup 0 == if drop 8 end ca-alloc end
#c-xrealloc [*, p:ptr | size:int] -> [* | p:ptr]
word c-xrealloc
    over 0 == if nip c-xmalloc ret end
    dup 0 == if drop 8 end ca-realloc
end
word c-realloc c-xrealloc end
#c-free [* | p:ptr] -> [*]
word c-free dup 0 == if drop ret end ca-free end
#c-exit [* | code:int] -> [*]
word c-exit exit end

#c-memset [*, p:ptr, c:int | n:int] -> [* | p:ptr]
# (C's memset).
word c-memset
    with p c n in
        p @ n @ c @ fill-bytes
        p @
    end
end
#c-memcpy [*, d:ptr, s:ptr | n:int] -> [* | d:ptr]
word c-memcpy
    with d s n in
        d @ s @ n @ memmove
        d @
    end
end
word c-memmove c-memcpy end

#c-memcmp [*, a:ptr, b:ptr | n:int] -> [* | r:int]
word c-memcmp
    with a b n in
        0
        while dup n @ < do
            a @ over + c@ b @ 2 pick + c@ -
            dup 0 != if nip ret end
            drop 1 +
        end
        drop 0
    end
end

#c-memchr [*, p:ptr, c:int | n:int] -> [* | q:ptr]
# (0: none).
word c-memchr
    with p c n in
        0
        while dup n @ < do
            p @ over + c@ c @ 255 band == if p @ + ret end
            1 +
        end
        drop 0
    end
end

#c-strlen [* | s:ptr] -> [* | n:int]
word c-strlen
    dup
    while dup c@ 0 != do 1 + end
    swap -
end

#c-strcmp [*, a:ptr | b:ptr] -> [* | r:int]
word c-strcmp
    with a b in
        begin
            a @ c@ b @ c@
            over over != if - ret end
            drop 0 == if 0 ret end
            a a @ 1 + ! b b @ 1 + !
        again
    end
end

#c-strncmp [*, a:ptr, b:ptr | n:int] -> [* | r:int]
word c-strncmp
    with a b n in
        0
        while dup n @ < do
            a @ over + c@ b @ 2 pick + c@
            over over != if - nip ret end
            drop 0 == if drop 0 ret end
            1 +
        end
        drop 0
    end
end

#c-tolower [* | c:int] -> [* | c:int]
word c-tolower dup 'A' >= over 'Z' <= and if 32 + end end

#c-strncasecmp [*, a:ptr, b:ptr | n:int] -> [* | r:int]
word c-strncasecmp
    with a b n in
        0
        while dup n @ < do
            a @ over + c@ c-tolower b @ 2 pick + c@ c-tolower
            over over != if - nip ret end
            drop 0 == if drop 0 ret end
            1 +
        end
        drop 0
    end
end
#c-strncasecmp_all [*, a:ptr | b:ptr] -> [* | r:int]
word c-strncasecmp_all 0x7fffffffffffffff c-strncasecmp end

#c-strrchr [*, s:ptr | c:int] -> [* | p:ptr]
# (0: none).
word c-strrchr
    with s c in
        0 s @
        begin
            dup c@ c @ 255 band == if nip dup end
            dup c@ 0 == if drop ret end
            1 +
        again
    end
end

#c-isxdigit [* | c:int] -> [* | flag:flag]
word c-isxdigit
    dup c-isdigit swap 32 bor dup 'a' >= swap 'f' <= and or
end

#c-asm_value [*, equs, term | out:ptr] -> [* | ok:flag]
# A constant term (l2c's asm_value): l2s's oa-value (its equs l2s's).
word c-asm_value
    with e t out in
        t @ dup c-strlen oa-value
        dup if drop out @ swap ! 1 else nip end
    end
end

#c-asm_qualify [*, name:ptr | scope] -> [* | s:ptr]
# A label as written (l2s qualifies it when it makes the fixup).
word c-asm_qualify drop c-str-of-cstr end

#c-asm_resolve [*, enc:ptr, name:ptr | out] -> [* | 0]
# (the labels are placed after the code is read)
word c-asm_resolve 2drop drop 0 end

#c-strchr [*, s:ptr | c:int] -> [* | p:ptr]
# (0: none; the NUL found for c 0).
word c-strchr
    with s c in
        s @
        begin
            dup c@ c @ 255 band == if ret end
            dup c@ 0 == if drop 0 ret end
            1 +
        again
    end
end

#c-strstr [*, s:ptr | t] -> [* | p:ptr]
# (0: none).
word c-strstr
    with s t in
        t @ c-strlen
        with n in
            s @
            begin
                dup t @ n @ c-strncmp 0 == if ret end
                dup c@ 0 == if drop 0 ret end
                1 +
            again
        end
    end
end

#c-strcspn [*, s:ptr | reject:ptr] -> [* | n:int]
word c-strcspn
    with s r in
        0
        while s @ over + c@ dup 0 != if r @ swap c-strchr 0 == else drop 0 end do 1 + end
    end
end

word c-isspace dup 32 == swap dup 9 >= swap 13 <= and or end
word c-isdigit dup '0' >= swap '9' <= and end
word c-isalpha 32 bor dup 'a' >= swap 'z' <= and end
word c-isalnum dup c-isdigit swap c-isalpha or end

#c-digit [*, c:int | base:int] -> [* | digit:int]
# (-1: not one).
word c-digit
    with c b in
        c @ c-isdigit if c @ '0' - else
            c @ c-isalpha if c @ 32 bor 'a' - 10 + else -1 end
        end
        dup b @ >= if drop -1 end
    end
end

#c-strtol [*, s:ptr, endp:ptr | base:int] -> [* | n:int]
# (C's strtol, without its overflow).
word c-strtol
    with s e b in
        s @
        while dup c@ c-isspace do 1 + end
        0
        with p neg in
            p @ c@ '-' == if neg 1 ! p p @ 1 + ! else p @ c@ '+' == if p p @ 1 + ! end end
            b @ 0 == b @ 16 == or if
                p @ c@ '0' == p @ 1 + c@ 32 bor 'x' == and p @ 2 + c@ 16 c-digit 0 >= and if
                    p p @ 2 + ! b 16 !
                end
            end
            b @ 0 == if p @ c@ '0' == if 8 else 10 end b swap ! end
            0 p @
            with v q in
                while q @ c@ b @ c-digit dup 0 >= if v @ b @ * + v swap ! 1 else drop 0 end do
                    q q @ 1 + !
                end
                e @ if e @ q @ p @ == if s @ else q @ end ! end
                v @ neg @ if 0 swap - end
            end
        end
    end
end
#c-atoi [* | s:ptr] -> [* | n:int]
word c-atoi 0 10 c-strtol end

#c-getenv [* | name:ptr] -> [* | value:ptr]
# (0: none).
word c-getenv dup c-strlen oa-getenv end

#c-qsort [*, base:ptr, n:int, size:int | cmp:ptr] -> [*]
# C's qsort (stable: a merge sort).
word c-qsort
    with base n size cmp in
        n @ 2 < if ret end
        n @ size @ * ca-alloc
        with tmp in
            1
            with w in
                while w @ n @ < do
                    0
                    with lo in
                        while lo @ n @ < do
                            lo @ w @ + n @ min lo @ w @ 2 * + n @ min
                            with mid hi in
                                lo @ mid @ 0 0
                                with i j k x in
                                    i lo @ ! j mid @ ! k lo @ !
                                    while k @ hi @ < do
                                        i @ mid @ < if
                                            j @ hi @ < if
                                                base @ i @ size @ * + base @ j @ size @ * + cmp @ call sx32 0 <=
                                            else 1 end
                                        else 0 end
                                        if
                                            tmp @ k @ size @ * + base @ i @ size @ * + size @ memmove
                                            i i @ 1 + !
                                        else
                                            tmp @ k @ size @ * + base @ j @ size @ * + size @ memmove
                                            j j @ 1 + !
                                        end
                                        k k @ 1 + !
                                    end
                                end
                            end
                            lo lo @ w @ 2 * + !
                        end
                    end
                    base @ tmp @ n @ size @ * memmove
                    w w @ 2 * !
                end
            end
            tmp @ ca-free
        end
    end
end

# ---- vectors (l2c's VEC_*: data, len, cap) ---------------------------------

#vec-room [*, v | size:int] -> [*]
# Room for one more element of size bytes.
word vec-room
    over dup 8 + @ swap 16 + @ < if 2drop ret end     # (the room there: no frame)
    with v s in
        v @ 16 + @ 2 * 8 max
        with c in
            v @ @ if v @ @ c @ s @ * ca-realloc else c @ s @ * ca-alloc end
            dup 0 == if "out of memory" l2s-die end
            v @ swap !
            v @ 16 + c @ !
        end
    end
end
#vec-push [*, v | x] -> [*]
word vec-push
    over 8 vec-room
    over dup @ swap 8 + @ 8 * + swap !
    8 + dup @ 1 + !
end
#vec-push-byte [*, v | x:int] -> [*]
word vec-push-byte
    over 1 vec-room
    over dup @ swap 8 + @ + swap c!
    8 + dup @ 1 + !
end
#vec-push-agg [*, v, src:ptr | size:int] -> [*]
word vec-push-agg
    with v s n in
        v @ n @ vec-room
        v @ @ v @ 8 + @ n @ * + s @ n @ memmove
        v @ 8 + dup @ 1 + !
    end
end
#vec-init [* | v] -> [*]
word vec-init dup 0 ! dup 8 + 0 ! 16 + 0 ! end
#vec-free [* | v] -> [*]
word vec-free dup @ c-free vec-init end

# ---- Formatted text (printf's) --------------------------------------------
# A text is begun (tx-begin), parts appended, and taken (as a C string, into
# a buffer, written to a file or emitted as a line); texts nest (a part's
# value may format one of its own).

#tx-top [*] -> [* | text:ptr]
# The text being made.
word tx-top tx-stk @ tx-n @ 1 - 24 * + end

word tx-begin
    tx-stk @ 0 == if tx-stk 64 24 * ca-alloc ! tx-stk @ 64 24 * 0 fill-bytes end
    tx-n @ 64 >= if "texts formatted inside each other too deep" l2s-die end
    tx-n tx-n @ 1 + !
    tx-top 8 + 0 !
end

#tx-append [*, a:ptr | n:int] -> [*]
word tx-append
    tx-top
    with a n t in
        t @ 8 + @ n @ + t @ 16 + @ > if
            t @ 8 + @ n @ + 2 * 64 max
            with c in
                t @ @ if t @ @ c @ ca-realloc else c @ ca-alloc end
                t @ swap !
                t @ 16 + c @ !
            end
        end
        t @ @ t @ 8 + @ + a @ n @ memmove
        t @ 8 + dup @ n @ + !
    end
end

#tx-char [* | c:int] -> [*]
word tx-char
    with c in
        c tx-top drop 1 tx-append
    end
end

#tx-uint [* | u:int] -> [*]
# In decimal, unsigned.
word tx-uint
    dup 10 u< if '0' + tx-char ret end
    dup 10 u/ tx-uint 10 u% '0' + tx-char
end
#tx-int [* | n:int] -> [*]
word tx-int
    dup 0 < if '-' tx-char 0 swap - end
    tx-uint
end
#tx-hex [* | u] -> [*]
# In hex (lower case).
word tx-hex
    dup 16 u< if hex_char tx-char ret end
    dup 4 shr tx-hex 15 band hex_char tx-char
end
#tx-cstr [* | s:ptr] -> [*]
# A C string ((null) for 0).
word tx-cstr
    dup 0 == if drop "(null)" tx-append ret end
    dup c-strlen tx-append
end

#tx-string [*] -> [* | s:ptr]
# The text as a C string.
word tx-string
    tx-top
    with t in
        t @ 8 + @ 1 + ca-alloc
        dup t @ @ t @ 8 + @ memmove
        dup t @ 8 + @ + 0 c!
    end
    tx-n tx-n @ 1 - !
end
#tx-into [*, buf:ptr | size:int] -> [* | n:int]
# As snprintf.
word tx-into
    tx-top
    with b s t in
        s @ 0 > if
            b @ t @ @ t @ 8 + @ s @ 1 - min memmove
            b @ t @ 8 + @ s @ 1 - min + 0 c!
        end
        t @ 8 + @
    end
    tx-n tx-n @ 1 - !
end
#tx-write [* | f] -> [* | n:int]
# As fprintf (f: 1 stdout, else stderr).
word tx-write
    tx-top
    with f t in
        f @ 1 == if 1 else 2 end t @ @ t @ 8 + @ write-all
        t @ 8 + @
    end
    tx-n tx-n @ 1 - !
end

# ---- sscanf ----------------------------------------------------------------
# Of the conversions l2c's code uses: %d, %li (with C's prefixes: 0x, 0),
# %c, %N[set] (ranges as a-z), %n, and the format's spaces (any white space,
# none too) and other bytes (themselves).

#c-sscanf [*, s:ptr, fmt:ptr, args ... | n:int] -> [* | count:int]
# (-1: the input ended before the first).
word c-sscanf
    with n in
        n @ 8 * 8 + ca-alloc
        with args in
            n @ for
                args @ r@ 1 - 8 * + swap !
            end
            args @
        end
    end
    0 0 0 0 0 0 0 0 0 0
    with s f args ai count failed p width conv ss se d k in
        p s @ !
        begin
            f @ c@ 0 == if break end
            f @ c@ c-isspace if
                while p @ c@ c-isspace do p p @ 1 + ! end
                f f @ 1 + !
                continue
            end
            f @ c@ '%' != if
                p @ c@ f @ c@ != if break end
                p p @ 1 + ! f f @ 1 + !
                continue
            end
            f f @ 1 + !
            width 0 !
            while f @ c@ c-isdigit do width width @ 10 * f @ c@ '0' - + ! f f @ 1 + ! end
            while f @ c@ 'l' == f @ c@ 'h' == or do f f @ 1 + ! end
            conv f @ c@ !
            f f @ 1 + !
            conv @ 'n' == if
                args @ ai @ 8 * + @ p @ s @ - !
                ai ai @ 1 + !
                continue
            end
            p @ c@ 0 == if count @ 0 == if count -1 ! end break end
            conv @ 'c' == if
                args @ ai @ 8 * + @ p @ c@ c!
                p p @ 1 + ! ai ai @ 1 + ! count count @ 1 + !
                continue
            end
            conv @ 'd' == conv @ 'i' == or if
                d p @ !
                p @ p conv @ 'd' == if 10 else 0 end c-strtol
                p @ d @ == if drop break end
                args @ ai @ 8 * + @ swap !
                ai ai @ 1 + ! count count @ 1 + !
                continue
            end
            conv @ '[' != if break end
            ss f @ !
            while f @ c@ ']' != do f f @ 1 + ! end
            se f @ !
            f f @ 1 + !
            d args @ ai @ 8 * + @ !
            k 0 !
            while
                width @ 0 == k @ width @ < or if p @ c@ ss @ se @ c-in-set else 0 end
            do
                d @ k @ + p @ c@ c!
                p p @ 1 + ! k k @ 1 + !
            end
            k @ 0 == if break end
            d @ k @ + 0 c!
            ai ai @ 1 + ! count count @ 1 + !
        again
        args @ ca-free
        count @
    end
end

#c-in-set [*, c:int, set:ptr | end:ptr] -> [* | flag:flag]
# c is in the set [set, end) (ranges as a-z).
word c-in-set
    with c s e in
        c @ 0 == if 0 ret end
        while s @ e @ < do
            s @ 2 + e @ < if s @ 1 + c@ '-' == else 0 end if
                c @ s @ c@ >= c @ s @ 2 + c@ <= and if 1 ret end
                s s @ 3 + !
            else
                s @ c@ c @ == if 1 ret end
                s s @ 1 + !
            end
        end
        0
    end
end

# ---- l2c's structures, made from l2s's ------------------------------------

#c-str-of [*, addr:ptr | n:int] -> [* | s:ptr]
# A C string of the bytes (a copy).
word c-str-of
    with a n in
        n @ 1 + ca-alloc
        dup a @ n @ memmove
        dup n @ + 0 c!
    end
end

#c-str-of-cstr [* | s:ptr] -> [* | s:ptr]
# A copy of a C string.
word c-str-of-cstr dup c-strlen c-str-of end

#c-zalloc [* | size:int] -> [* | p:ptr]
# Zeroed memory.
word c-zalloc dup ca-get if nip else dup rot 0 fill-bytes end end

#ssa-name [* | entry] -> [* | s:ptr]
# Its name as a C string.
word ssa-name dup @ swap 8 + @ c-str-of end

#ssa-fx [*, entry | fx] -> [*]
# A StackEffect of the entry's declared (or commented) effect.
word ssa-fx
    with e fx in
        e @ fx-decl
        fx @ StackEffect.comment + fd-c @ !
        fx @ StackEffect.exact + fd-x @ !
        fx @ StackEffect.has_in + fd-hi @ !
        fx @ StackEffect.has_out + fd-ho @ !
        fx @ StackEffect.in + fd-in @ !
        fx @ StackEffect.out + fd-out @ !
    end
end

#ssa-string [* | k:int] -> [* | s:ptr]
# String literal k's bytes as the C string l2c's op holds (a NUL
# as 0xff), after a header of a mark and k (so its label is found again).
word ssa-string
    with k in
        k @ strings entry dup @ swap 8 + @
        with a n in
            n @ 17 + ca-alloc
            with h in
                h @ 0x5353415f4c495431 !
                h @ 8 + k @ !
                h @ 16 + a @ n @ memmove
                h @ 16 + n @ + 0 c!
                h @ 16 +
            end
            0
            with s i in
                while i @ n @ < do
                    s @ i @ + c@ 0 == if s @ i @ + 255 c! end
                    i i @ 1 + !
                end
                s @
            end
        end
    end
end

#ssa-unalias [* | n:int] -> [* | n':int]
# The label n stands for (itself unless merged into a later one).
word ssa-unalias
    0
    with l i in
        while i @ ssa-nalias @ < do
            ssa-alias @ i @ 16 * + @ l @ == if
                ssa-alias @ i @ 16 * + 8 + @ ret
            end
            i i @ 1 + !
        end
        l @
    end
end

#ssa-label [* | n:int] -> [* | s:ptr]
# Label n's name ("L" and the number of the label it stands for;
# not l2c's names, which two of l2s's labels can share).
word ssa-label ssa-unalias tx-begin "L" tx-append tx-int tx-string end

#ssa-aliases [*, p:ptr | n:int] -> [*]
# The labels of ops p (n of them) that l2c's parser does not have,
# merged into the label that follows (an if's end label in an else-chain
# that ends at the chain's own: l2s's label unnamed in l2c's names).
word ssa-aliases
    with p n in
        ssa-nalias 0 !
        ssa-alias @ dup if ca-free else drop end
        n @ 16 * 16 + ca-alloc ssa-alias swap !
        n @ 1 -
        with i in
            while i @ 0 > do
                p @ i @ 1 - 32 * +
                with o in
                    o @ @ 10 == if p @ i @ 32 * + @ 10 == else 0 end if
                        o @ 8 + @
                        with l in
                            l @ 0 >= l @ pv-lmc @ < and if pv-lm @ l @ 8 * + @ else 0 end 0 == if
                                ssa-alias @ ssa-nalias @ 16 * + l @ !
                                ssa-alias @ ssa-nalias @ 16 * + 8 + p @ i @ 32 * + 8 + @ ssa-unalias !
                                ssa-nalias ssa-nalias @ 1 + !
                            end
                        end
                    end
                end
                i i @ 1 - !
            end
        end
    end
end

#ssa-op [*, o | def] -> [* | flag]
# Rc op o as an l2c op pushed on the definition's body (0:
# one the form does not take).
word ssa-op
    with o def in
        o @ @ Op.size c-zalloc
        with k op in
            # (a plain build's marks of the stack cache: the flush before a
            # variadic call's count, and the span of a C call or a word's
            # address, its text read as one op)
            k @ 4 == k @ 15 == or k @ 20 == or k @ 22 == or k @ 23 == or if op @ ca-free 1 ret end
            k @ 3 == if
                op @ Op.kind + 0 !
                op @ Op.lit_kind + o @ 24 + @ 2 == if 1 else 0 end !
                op @ Op.data + o @ 8 + @ !
            else k @ 16 == if
                op @ Op.kind + 0 !
                op @ Op.lit_kind + 2 !
                op @ Op.data + o @ 8 + @ ssa-string !
            else k @ 7 == if
                op @ Op.kind + 1 !
                op @ Op.data + o @ 8 + @ o @ 16 + @ c-str-of !
            else k @ 17 == if
                op @ Op.kind + 1 !
                op @ Op.data + tx-begin "__wl_" tx-append o @ 8 + @ tx-int "_" tx-append o @ 16 + @ tx-int tx-string !
            else k @ 18 == if
                op @ Op.kind + 1 !
                op @ Op.data + tx-begin "__with_enter_" tx-append o @ 8 + @ tx-int tx-string !
            else k @ 19 == if
                op @ Op.kind + 1 !
                op @ Op.data + "__with_leave" c-str-of !
            else k @ 8 == if
                op @ Op.kind + 2 !
                op @ Op.data + o @ 8 + @ ssa-label !
            else k @ 9 == if
                op @ Op.kind + 3 !
                op @ Op.data + o @ 8 + @ ssa-label !
            else k @ 10 == if
                o @ 8 + @ dup ssa-unalias != if op @ ca-free 1 ret end
                op @ Op.kind + 4 !
                op @ Op.data + o @ 8 + @ ssa-label !
            else k @ 11 == k @ 12 == or if
                op @ Op.kind + k @ 11 == if 5 else 6 end !
                op @ Op.data + o @ 8 + @ ssa-label !
                op @ Op.data + 8 + o @ 16 + @ ssa-label !
                # (N kept with its counter, for its index: 1 more cell)
                op @ Op.lit_kind + o @ 8 + @ li-marked? !
            else k @ 13 == k @ 27 == or if
                op @ Op.kind + 7 !
                op @ Op.lit_kind + k @ 27 == if 1 else 0 end !
            else k @ 28 == if
                op @ Op.kind + 17 !
                op @ Op.data + o @ 16 + @ ssa-label !
            else k @ 29 == if
                # (the cells of the for loops a ret leaves)
                o @ 16 + @ 0 == if op @ ca-free 1 ret end
                op @ Op.kind + 7 !
                op @ Op.lit_kind + o @ 16 + @ 1 - !
            else k @ 14 == if
                op @ Op.kind + 11 !
            else
                op @ ca-free 0 ret
            end end end end end end end end end end end end end end
            def @ Definition.body + op @ Op.size vec-push-agg
            op @ ca-free
            1
        end
    end
end

# ---- code l2s writes as text, as l2c's ops ---------------------------------
# A list literal's [ and ] and a word's address are text in l2s's ops (with
# labels and the push of rax between): the text read back, as l2c's
# OP_LIST_BEGIN, OP_LIST_END and OP_WORD_PTR.

#ssa-list-begin? [*, a:ptr | n:int] -> [*, a':ptr, n':int | flag:flag]
# The text starts with a list literal's [ (skipped).
word ssa-list-begin?
    over over
    "    ; list begin\n    lea r11, [rel list_capture_sp]\n    cmp qword [rel l2_tls_on], 0\n    db 0x74, 0x09\n    mov r11, [gs:16]\n    mov rax, [r11]\n    mov [r11 + rax*8 + 8], r12\n    inc rax\n    mov [r11], rax\n"
    with pa pn in
        pa @ pn @ starts_with? if pn @ - swap pn @ + swap 1 else 0 end
    end
end

# the texts of a list literal's ]: before its loop, its loop, after it
word ssa-le-a
    "    ; list end\n    lea r11, [rel list_capture_sp]\n    cmp qword [rel l2_tls_on], 0\n    db 0x74, 0x09\n    mov r11, [gs:16]\n    mov rax, [r11]\n    dec rax\n    mov [r11], rax\n    mov rbx, [r11 + rax*8 + 8]\n    mov rcx, rbx\n    sub rcx, r12\n    shr rcx, 3\n    push rcx\n    mov rsi, rcx\n    inc rsi\n    shl rsi, 3\n    xor rdi, rdi\n    mov rdx, 3\n    mov r10, 34\n    mov r8, -1\n    xor r9, r9\n    mov rax, 9\n    syscall\n    pop rdx\n    mov [rax], rdx\n    xor rcx, rcx\n"
end
word ssa-le-b
    "\n    mov r8, rdx\n    dec r8\n    sub r8, rcx\n    shl r8, 3\n    mov r9, [r12 + r8]\n    mov [rax + 8 + rcx*8], r9\n    inc rcx\n"
end

#ssa-text [* | o] -> [*, a:ptr | n:int]
# A text op's text.
word ssa-text dup 8 + @ code + swap 16 + @ end

#ssa-list-end? [*, p, i:int, n:int, a:ptr | n':int] -> [* | flag:flag]
# The text (a n') ends ops p's i'th, and a list
# literal's ] is it and the ops after (its loop's labels and jump, the
# push of the list).
word ssa-list-end?
    with p i n a m in
        a @ m @ ssa-le-a s= not if 0 ret end
        i @ 6 + n @ >= if 0 ret end
        p @ i @ 32 * +
        with o in
            o @ 32 + @ 10 != if 0 ret end
            o @ 64 + @ 0 != if 0 ret end
            o @ 96 + @ 9 != if 0 ret end
            o @ 128 + @ 10 != if 0 ret end
            o @ 160 + @ 0 != if 0 ret end
            o @ 192 + @ 1 != if 0 ret end
            o @ 32 + 8 + @ o @ 96 + 8 + @ != if 0 ret end
            o @ 160 + ssa-text "    mov r12, rbx\n" s= not if 0 ret end
            o @ 64 + ssa-text
            with b bn in
                b @ bn @ "    cmp rcx, rdx\n    je " starts_with? not if 0 ret end
                # (the je's label: up to the line's end)
                24
                with k in
                    while k @ bn @ < if b @ k @ + c@ '\n' != else 0 end do k k @ 1 + ! end
                    b @ k @ + bn @ k @ - ssa-le-b s=
                end
            end
        end
    end
end

#ssa-hex-value [* | c:int] -> [* | v:int]
# A lower case hex digit's value, -1 for another byte.
word ssa-hex-value
    dup '0' >= over '9' <= and if '0' - ret end
    dup 'a' >= over 'f' <= and if 'a' - 10 + ret end
    drop -1
end

#ssa-label-word [*, a:ptr | n:int] -> [* | entry]
# entry, or 0: the word a label (w_ and its name mangled) names.
word ssa-label-word
    with a n in
        a @ n @ "w_" starts_with? not if 0 ret end
        a a @ 2 + ! n n @ 2 - !
        # (each _ and two hex digits as its byte, else the label as it is)
        n @ 1 + ca-alloc 0 0
        with s k j in
            while j @ n @ < do
                a @ j @ + c@ '_' == j @ 2 + n @ < and if
                    a @ j @ + 1 + c@ ssa-hex-value a @ j @ + 2 + c@ ssa-hex-value
                    with h l in
                        h @ 0 >= l @ 0 >= and if
                            s @ k @ + h @ 4 shl l @ bor c!
                            k k @ 1 + ! j j @ 3 + !
                        else
                            s @ k @ + '_' c! k k @ 1 + ! j j @ 1 + !
                        end
                    end
                else
                    s @ k @ + a @ j @ + c@ c! k k @ 1 + ! j j @ 1 + !
                end
            end
            # (the decoded name's word when it has a label of its own: a
            # const or an extern of that name is not the label's)
            s @ k @ find-name
            dup if dup label-clash-entry? not if drop 0 end end
            dup 0 == if drop a @ n @ find-name end
            s @ ca-free
        end
    end
end

#ssa-push-kind [*, kind | def] -> [* | op]
# An op of the kind pushed on the definition's body (its
# data set after).
word ssa-push-kind
    with k def in
        Op.size c-zalloc
        dup Op.kind + k @ !
        def @ Definition.body + over Op.size vec-push-agg
        ca-free
        def @ Definition.body + @ def @ Definition.body + 8 + @ 1 - Op.size * +
    end
end

#ssa-ext-note [*, start | entry] -> [*]
# A C call written as text since start, noted (with the
# count of a variadic call's extra arguments, which l2s's ops do not keep).
word ssa-ext-note
    with s e in
        ssa-next @ ssa-extcap @ >= if
            ssa-extcap @ 2 * 64 max
            with c in
                ssa-ext @ if ssa-ext @ c @ 48 * ca-realloc else c @ 48 * ca-alloc end
                ssa-ext swap !
                ssa-extcap c @ !
            end
        end
        ssa-ext @ ssa-next @ 48 * +
        with r in
            r @ s @ !
            r @ 8 + on @ s @ - !
            r @ 16 + e @ !
            r @ 24 + e @ 40 + @ 16 + @ if lit-val @ else -1 end !
            r @ 32 + code s @ + on @ s @ - c-str-of !
            # (its result pushed: the text ended by the push's op)
            r @ 40 + rc-mark @ on @ == !
        end
        ssa-next ssa-next @ 1 + !
    end
end

#ssa-ext-at [*, a:ptr | n:int] -> [* | rec]
# rec, or 0: the C call noted whose text the text (a n) starts with,
# where it was written.
word ssa-ext-at
    with a n in
        ssa-next @
        with i in
            while i @ 0 > do
                i i @ 1 - !
                ssa-ext @ i @ 48 * +
                with r in
                    code r @ @ + a @ == r @ 8 + @ n @ <= and if
                        a @ r @ 8 + @ r @ 32 + @ r @ 8 + @ s= if r @ ret end
                    end
                end
            end
        end
        0
    end
end

#ssa-text-ops [*, p, i:int, n:int | def] -> [* | i':int]
# The text op p's i'th (and the ops after it it takes) as
# l2c's ops, the index of the next; -1 for text the form does not take.
word ssa-text-ops
    with p i n def in
        p @ i @ 32 * + ssa-text
        with a m in
            # (text split only by a C call's save of the stacks (an op of
            # its own, no text at the parse): one text)
            while i @ 2 + n @ < if p @ i @ 1 + 32 * + @ 21 == p @ i @ 2 + 32 * + @ 0 == and else 0 end
                  if p @ i @ 2 + 32 * + 8 + @ code + a @ m @ + == else 0 end do
                m m @ p @ i @ 2 + 32 * + 16 + @ + !
                i i @ 2 + !
            end
            # (a match clause's drop of the cell, its form's own)
            ssa-mdrop @ if
                a m ssa-mdrop @ 8 == if "    add r12, 8\n" else "    add r12, 16\n" end ssa-eat-at not if -1 ret end
                ssa-mdrop 0 !
            end
            begin
                m @ 0 == if i @ 1 + ret end
                a @ m @ ssa-list-begin? if
                    m swap ! a swap !
                    9 def @ ssa-push-kind drop
                    continue
                end
                drop drop
                p @ i @ n @ a @ m @ ssa-list-end? if
                    10 def @ ssa-push-kind drop
                    i @ 7 + ret
                end
                # (a C function's call)
                a @ m @ ssa-ext-at
                dup if
                    with r in
                        r @ 24 + @ 0 >= if
                            0 def @ ssa-push-kind Op.data + r @ 24 + @ !
                        end
                        1 def @ ssa-push-kind Op.data + r @ 16 + @ ssa-name !
                        a a @ r @ 8 + @ + ! m m @ r @ 8 + @ - !
                        # (the push of its result: the op after the text)
                        r @ 40 + @ if
                            m @ 0 != if -1 ret end
                            i @ 1 + n @ < if p @ i @ 1 + 32 * + @ 1 == else 0 end not if -1 ret end
                            i @ 2 + ret
                        end
                    end
                    continue
                end
                drop
                # (a word's address as a plain build writes it: the push
                # in the text, the label after its comment)
                a @ m @ ssa-label-push
                dup if
                    with e in
                        e @ 1 == if drop drop -1 ret end
                        14 def @ ssa-push-kind Op.data + e @ ssa-name !
                    end
                    m swap ! a swap !
                    continue
                end
                drop drop drop
                a m ssa-bss
                ?ret
                dup if 8 def @ ssa-push-kind Op.data + swap ! continue end
                drop
                a m def @ ssa-user-label if continue end
                # (a call written as text: of a word defined later than it)
                a @ m @ "    call w_" starts_with? if
                    9
                    with j in
                        while j @ m @ < if a @ j @ + c@ '\n' != else 0 end do j j @ 1 + ! end
                        j @ m @ < if
                            a @ 9 + j @ 9 - ssa-label-word
                            with e in
                                e @ 0 == if -1 ret end
                                e @ 112 + @ 0x20000 band if -1 ret end
                                1 def @ ssa-push-kind Op.data + e @ ssa-name !
                            end
                            a a @ j @ + 1 + ! m m @ j @ - 1 - !
                            continue
                        end
                    end
                end
                # (a word's address: the whole text, the push of it next)
                a @ m @ "    lea rax, [rel " starts_with? m @ 19 > and if
                    a @ m @ + 2 - c@ ']' == a @ m @ + 1 - c@ '\n' == and
                    i @ 1 + n @ < if p @ i @ 1 + 32 * + @ 1 == else 0 end and if
                        a @ 18 + m @ 20 - ssa-label-word
                        with e in
                            e @ 0 == if -1 ret end
                            # (a C function's address: l2s's code of it its own)
                            e @ 112 + @ 0x20000 band if -1 ret end
                            14 def @ ssa-push-kind Op.data + e @ ssa-name !
                            i @ 2 + ret
                        end
                    end
                end
                -1 ret
            again
        end
    end
end

# ---- a match, a { } list, a label and a goto, as l2c's ops ---------------
# A match's tests are text, between ops: l2s's record of the match (see
# l2s.sl's mn-begin), named by an op of kind 24 before them, gives l2c's
# MatchSpec, and its tests are skipped, up to each clause's label (its
# body, the cell dropped first: the drop's text skipped too) and from the
# label of the next clause's tests.

inline :asm ssa-mstk [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1db8] } ;    # the records of the matches open (64 at most)
inline :asm ssa-mn [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1dc0] } ;      # how many
inline :asm ssa-mskip [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1dc8] } ;   # the innermost's tests are skipped
inline :asm ssa-mdrop [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1dd0] } ;   # the bytes the drop of a clause's cell takes (the text next starts with it)

inline :asm ssa-mguard [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1dd8] } ;  # the clause (its record's) whose guard is read
inline :asm ssa-mgcopy [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1de0] } ;  # the ops of the copy of the cell before it left (a text and a push for each cell)
inline :asm ssa-mgstart [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1de8] } ; # where its ops start in the definition's body

#ssa-mtop [*] -> [* | rec]
# The innermost match's record.
word ssa-mtop ssa-mstk @ ssa-mn @ 1 - 8 * + @ end

#ssa-mclause? [*, l | k:int] -> [* | clause]
# clause, or 0: the innermost match's clause (its record's) whose
# field at k (0 the label its tests go to, 8 the label of the next
# clause's tests) is label l.
word ssa-mclause?
    ssa-mtop
    with l k r in
        r @ 16 + @ for
            r @ r @ 16 + @ r@ - mn-clause-at
            dup k @ + @ l @ == if ret end
            drop
        end
        0
    end
end

#ssa-match-spec [* | rec] -> [* | spec]
# spec, or 0: l2c's MatchSpec of a match's record (0: the form does not
# take it).
word ssa-match-spec
    with r in
        r @ 32 + @ if 0 ret end
        r @ 8 + @ 1 < r @ 8 + @ 2 > or if 0 ret end
        r @ 16 + @
        with nc in
            nc @ 0 == if 0 ret end
            48 c-zalloc nc @ 1 + 56 * c-zalloc 0 0
            with spec cl k c in
                spec @ cl @ !
                while c @ nc @ < do
                    r @ c @ mn-clause-at
                    with q in
                        q @ 16 + @ 0 == if 0 ret end
                        # (_: the default, alone and the last clause)
                        0 q @ 16 + @ for q @ 24 + @ r@ 1 - 40 * + @ 4 == or end if
                            q @ 16 + @ 1 != c @ nc @ 1 - != or if 0 ret end
                            spec @ 24 + q @ @ ssa-label !
                        else
                            cl @ k @ 56 * + q @ 16 + @ dup 40 * c-zalloc
                            with mc nt ts in
                                ts @ q @ 24 + @ nt @ 40 * memmove
                                nt @ for
                                    ts @ r@ 1 - 40 * +
                                    with t in
                                        t @ @ 2 == if t @ 24 + dup @ ssa-string ! end
                                    end
                                end
                                mc @ ts @ ! mc @ 8 + nt @ !
                                mc @ 16 + q @ @ ssa-label !
                                q @ 40 + mc @ !
                            end
                            k k @ 1 + !
                        end
                    end
                    c c @ 1 + !
                end
                spec @ 8 + k @ ! spec @ 16 + k @ !
                spec @ 32 + r @ @ ssa-label !
                spec @ 40 + r @ 8 + @ 2 == !
                spec @
            end
        end
    end
end

#ssa-match-op [*, o | def] -> [* | r:int]
# Op o of a match (1: taken, 0: not one, -1: the form does not
# take it).
word ssa-match-op
    with o def in
        o @ @
        with k in
            ssa-mdrop @ if
                k @ 0 != if -1 ret end
                0 ret
            end
            # (a guard: the copy of the cell skipped, its ops up to its
            # branch to the next clause's tests the clause's guard, and the
            # clause's label after it)
            ssa-mgcopy @ if
                ssa-mgcopy @ 2 % 0 == if
                    k @ 0 != if -1 ret end
                    o @ ssa-text ssa-mtop 8 + @ 2 == if "    mov rax, [r12 + 8]\n" else "    mov rax, [r12]\n" end s= not if -1 ret end
                else
                    k @ 1 != if -1 ret end
                end
                ssa-mgcopy ssa-mgcopy @ 1 - !
                ssa-mgcopy @ 0 == if ssa-mgstart def @ Definition.body + 8 + @ ! end
                1 ret
            end
            ssa-mguard @ if
                k @ 24 == if -1 ret end
                k @ 8 == if o @ 24 + @ 0 != o @ 8 + @ ssa-mguard @ 8 + @ == and else 0 end if
                    ssa-mguard @
                    with q in
                        24 c-zalloc
                        with g in
                            g @ vec-init
                            def @ Definition.body + @ ssa-mgstart @ Op.size * +
                            def @ Definition.body + 8 + @ ssa-mgstart @ -
                            for g @ over Op.size vec-push-agg Op.size + end drop
                            def @ Definition.body + 8 + ssa-mgstart @ !
                            q @ 40 + @ 48 + g @ !
                        end
                        4 def @ ssa-push-kind Op.data + q @ @ ssa-label !
                    end
                    ssa-mguard 0 !
                    ssa-mdrop ssa-mtop 8 + @ 8 * !
                    1 ret
                end
                0 ret
            end
            ssa-mskip @ if
                k @ 10 == if
                    o @ 8 + @ 0 ssa-mclause?
                    dup if
                        with q in
                            ssa-mskip 0 !
                            q @ 32 + @ if
                                q @ 40 + @ 0 == if -1 ret end
                                ssa-mguard q @ ! ssa-mgcopy ssa-mtop 8 + @ 2 * !
                                1 ret
                            end
                        end
                        o @ def @ ssa-op not if -1 ret end
                        ssa-mdrop ssa-mtop 8 + @ 8 * !
                        1 ret
                    end
                    drop
                    o @ 8 + @ ssa-mtop @ == if
                        ssa-mskip 0 !
                        o @ def @ ssa-op not if -1 ret end
                        ssa-mn ssa-mn @ 1 - !
                        1 ret
                    end
                end
                k @ 24 == if -1 ret end
                1 ret
            end
            k @ 24 == if
                o @ 8 + @ ssa-match-spec
                dup 0 == if drop -1 ret end
                15 def @ ssa-push-kind Op.data + swap !
                ssa-mn @ 64 >= if -1 ret end
                ssa-mstk @ 0 == if ssa-mstk 64 8 * ca-alloc ! end
                ssa-mstk @ ssa-mn @ 8 * + o @ 8 + @ !
                ssa-mn ssa-mn @ 1 + !
                ssa-mskip 1 !
                1 ret
            end
            k @ 10 == ssa-mn @ 0 > and if
                o @ 8 + @ 8 ssa-mclause? if ssa-mskip 1 ! 1 ret end
            end
            # (a clause's jump to the match's end: l2c's leave before it)
            k @ 9 == ssa-mn @ 0 > and if
                o @ 8 + @ ssa-mtop @ == if 16 def @ ssa-push-kind drop end
            end
            0
        end
    end
end

#ssa-eat-at [*, pa:ptr, pm:ptr, s:ptr | n:int] -> [* | flag:flag]
# The text (a and m at pa and pm) past s, when it
# starts with it.
word ssa-eat-at
    with pa pm s n in
        pa @ @ pm @ @ s @ n @ starts_with? if
            pa @ dup @ n @ + ! pm @ dup @ n @ - ! 1
        else
            0
        end
    end
end

#ssa-dec-at [*, pa:ptr | pm:ptr] -> [*, v | flag:flag]
# The decimal number the text starts with, read.
word ssa-dec-at
    0 0 0
    with pa pm v neg j in
        pa @ @ pm @ @
        with a m in
            m @ 0 > if a @ c@ '-' == else 0 end if neg 1 ! j 1 ! end
            j @
            with j0 in
                while j @ m @ < if a @ j @ + c@ dup '0' >= swap '9' <= and else 0 end do
                    v v @ 10 * a @ j @ + c@ '0' - + !
                    j j @ 1 + !
                end
                j @ j0 @ == if 0 0 ret end
            end
            pa @ a @ j @ + ! pm @ m @ j @ - !
            neg @ if 0 v @ - else v @ end 1
        end
    end
end

#ssa-bss [*, pa:ptr | pm:ptr] -> [* | r]
# A { } list's text (l2s.sl's compile-bss-list) read as l2c's
# BssList (0: not one, -1: not as l2s writes it).
word ssa-bss
    0 0 0 0
    with pa pm k size vals nv in
        pa @ pm @ "    ; bss list literal\n    lea rax, [rel bss_list_" ssa-eat-at not if 0 ret end
        pa @ pm @ ssa-dec-at not if drop -1 ret end k swap !
        pa @ pm @ "]\n    mov qword [rax], " ssa-eat-at not if -1 ret end
        pa @ pm @ ssa-dec-at not if drop -1 ret end size swap !
        pa @ pm @ "\n" ssa-eat-at not if -1 ret end
        size @ 0 < size @ 4096 > or if -1 ret end
        vals size @ 1 max 8 * ca-alloc !
        begin
            pa @ pm @ "    sub r12, 8\n    mov [r12], rax\n" ssa-eat-at if break end
            nv @ size @ >= if -1 ret end
            pa @ pm @ "    mov r11, " ssa-eat-at if
                pa @ pm @ ssa-dec-at not if drop -1 ret end
                pa @ pm @ "\n    mov qword [rax + " ssa-eat-at not if drop -1 ret end
                pa @ pm @ ssa-dec-at not if drop drop -1 ret end
                nv @ 1 + 8 * != if drop -1 ret end
                pa @ pm @ "], r11\n" ssa-eat-at not if drop -1 ret end
            else
                pa @ pm @ "    mov qword [rax + " ssa-eat-at not if -1 ret end
                pa @ pm @ ssa-dec-at not if drop -1 ret end
                nv @ 1 + 8 * != if -1 ret end
                pa @ pm @ "], " ssa-eat-at not if -1 ret end
                pa @ pm @ ssa-dec-at not if drop -1 ret end
                pa @ pm @ "\n" ssa-eat-at not if drop -1 ret end
            end
            vals @ nv @ 8 * + swap !
            nv nv @ 1 + !
        again
        40 c-zalloc
        with bss in
            bss @ size @ ! bss @ 8 + nv @ ! bss @ 16 + vals @ !
            # (its storage l2s's, made for the list)
            bss @ 32 + tx-begin "bss_list_" tx-append k @ tx-int tx-string !
            bss @
        end
    end
end

#ssa-lab-char? [* | c:int] -> [* | flag:flag]
# A byte of a label.
word ssa-lab-char?
    dup '_' == over 'a' >= 2 pick 'z' <= and or over 'A' >= 2 pick 'Z' <= and or swap dup '0' >= swap '9' <= and or
end

#ssa-user-label [*, pa:ptr, pm:ptr | def] -> [* | r:int]
# A label of the definition (label NAME) or a goto (goto
# NAME) as l2s writes it, read as l2c's label or jump (1), else 0.
word ssa-user-label
    with pa pm def in
        pa @ @ pm @ @
        with a m in
            a @ m @ "L_" starts_with? if
                0
                with j in
                    while j @ m @ < if a @ j @ + c@ ssa-lab-char? else 0 end do j j @ 1 + ! end
                    j @ 2 + m @ <= if a @ j @ + c@ ':' == a @ j @ + 1 + c@ '\n' == and else 0 end if
                        4 def @ ssa-push-kind Op.data + a @ j @ c-str-of !
                        pa @ a @ j @ + 2 + ! pm @ m @ j @ - 2 - !
                        1 ret
                    end
                end
            end
            a @ m @ "    jmp L_" starts_with? if
                8
                with j in
                    while j @ m @ < if a @ j @ + c@ ssa-lab-char? else 0 end do j j @ 1 + ! end
                    j @ m @ < if a @ j @ + c@ '\n' == else 0 end if
                        3 def @ ssa-push-kind Op.data + a @ 8 + j @ 8 - c-str-of !
                        pa @ a @ j @ + 1 + ! pm @ m @ j @ - 1 - !
                        1 ret
                    end
                end
            end
            0
        end
    end
end

#ssa-label-push [*, a:ptr | n:int] -> [*, a':ptr, n':int | e]
# a n 0, or a' n' e: the text starts with a plain build's push of a
# label ("; push L", sub r12, lea of L, the store), skipped; e the word it
# names, or 1 for a C function's or a label no word has.
word ssa-label-push
    over over "    ; push " starts_with? not if 0 ret end
    over over
    with a n a0 n0 in
        a a @ 11 + ! n n @ 11 - !
        0
        with l in
            while l @ n @ < if a @ l @ + c@ '\n' != else 0 end do l l @ 1 + ! end
            l @ 0 == l @ n @ >= or if a0 @ n0 @ 0 ret end
            a @ l @ + 1 + n @ l @ - 1 -
            with b bn in
                b @ bn @ "    sub r12, 8\n    lea rax, [rel " starts_with? not if a0 @ n0 @ 0 ret end
                b b @ 33 + ! bn bn @ 33 - !
                bn @ l @ 21 + < if a0 @ n0 @ 0 ret end
                b @ l @ a @ l @ streq not if a0 @ n0 @ 0 ret end
                b @ l @ + bn @ l @ - "]\n    mov [r12], rax\n" starts_with? not if a0 @ n0 @ 0 ret end
                b @ l @ + 21 + bn @ l @ - 21 -
                a @ l @ ssa-label-word
                with e in
                    e @ 0 == if 1 ret end
                    # (a C function's address: l2s's code of it its own)
                    e @ 112 + @ 0x20000 band if 1 ret end
                    e @
                end
            end
        end
    end
end

# ---- --coverage: the points of a plain build, as calls of :asm words ------
# Each point is the text l2s's own code writes for the op (rc-emit-cov),
# made when the definition is: an op calling an :asm word of that text and
# no cells, which the form keeps (it writes memory) and never merges with
# another (each its own word).

#ssa-cov-point [*, o | place] -> [* | after]
# The point rc-emit-cov writes with op o, written to the output; whether
# it goes after the op (a label's, which a jump reaches).
word ssa-cov-point
    over @
    with o pl k in
        k @ 0 == if
            o @ 16 + @ 0 == o @ 8 + @ -7 == o @ 8 + @ -8 == or and if
                o @ 8 + @ pl @ cov-guard-point 0 ret
            end
        end
        cv-n @
        with n0 in
            k @ 4 == k @ 5 == or k @ 15 == or k @ 20 == or k @ 21 == or k @ 23 == or not if
                pl @ cov-point
            end
            pl @ 7 band 2 == if n0 @ cov-match-begin end
        end
        k @ 10 ==
    end
end

#ssa-cov-tail? [* | o] -> [* | flag:flag]
# Op o (op rc-ei of the ops rc-ep) is a call rc-call writes as a jump.
word ssa-cov-tail?
    dup @ 7 != if drop 0 ret end
    rc-res
    with e in
        e @ 0 == if 0 ret end
        e @ rc-flag-inline? if
            e @ rc-copying? not if e @ rc-inline-ok? else 0 end if 0 ret end
        end
        e @ 32 + @ 0 == if e @ rc-asm-inline? else 0 end if 0 ret end
        e @ rc-qcall? if 0 ret end
        e @ rc-auto-inline? if 0 ret end
        e @ dict == if 0 ret end
        e @ rc-word-kind? rc-tail? and
    end
end

#ssa-cov-plan [* | entry] -> [* | table]
# The points of the definition's ops: two cells an op, its point's text
# (a C string; 0: none) and whether it goes after the op (a label's,
# which a jump reaches).
word ssa-cov-plan
    dup rc-rec dup @ swap 8 + @
    cv-emw @ cv-def @ cv-file @ cv-line @
    with e p n ow od of ol in
        # (the words rc-emit-ops gives points (see there), and the inline
        # words, whose copies the form makes from these ops: l2s's own
        # code copies them with the caller's)
        e @ 32 + @ dup 0 == swap 2 == or
        e @ 112 + @ 0x200010 band 0 == and if e @ else 0 end
        cv-emw swap ! cv-def 0 !
        rc-ep @ rc-en @ rc-ei @ rc-dep @
        e @ rc-dl-slot @ n @ 1 max 16 * c-zalloc 0
        with sp sn si sd pl t i in
            # (an inline word's ops copied: no call in it a jump)
            rc-ep p @ ! rc-en n @ ! rc-dep e @ 32 + @ 2 == !
            while i @ n @ < do
                on @ t @ i @ 16 * +
                with o0 r in
                    p @ i @ 32 * + pl @ dup if i @ 8 * + @ end ssa-cov-point
                    r @ 8 + swap !
                    on @ o0 @ > if
                        r @ obuf @ o0 @ + on @ o0 @ - c-str-of !
                        on o0 @ !
                    end
                    # (a call l2s's code makes a jump, the return right
                    # after it skipped: no point of the return)
                    rc-ei i @ !
                    i @ 1 + n @ < if p @ i @ 1 + 32 * + @ 14 == else 0 end if
                        p @ i @ 32 * + ssa-cov-tail? if i i @ 1 + ! end
                    end
                end
                i i @ 1 + !
            end
            cv-emw ow @ ! cv-def od @ ! cv-file of @ ! cv-line ol @ !
            rc-ep sp @ ! rc-en sn @ ! rc-ei si @ ! rc-dep sd @ !
            t @
        end
    end
end

#ssa-cov-op [*, text:ptr | def] -> [*]
# A call of an :asm word of the text and no cells pushed on the
# definition's body.
word ssa-cov-op
    swap ssa-cov-word
    with def nm in
        1 def @ ssa-push-kind Op.data + nm @ !
    end
end

#ssa-cov-word [* | text:ptr] -> [* | name:ptr]
# An :asm word of the text and no cells, its name.
word ssa-cov-word
    with s in
        tx-begin "__l2s_cov_" tx-append s @ tx-hex tx-string
        AsmDefinition.size c-zalloc Word.size c-zalloc
        with nm a w in
            a @ AsmDefinition.name + nm @ !
            a @ AsmDefinition.body + s @ !
            a @ AsmDefinition.inline_def + 1 !
            a @ AsmDefinition.fx +
            with fx in
                fx @ StackEffect.exact + 1 !
                fx @ StackEffect.has_in + 1 !
                fx @ StackEffect.has_out + 1 !
            end
            w @ Word.name + nm @ !
            w @ Word.asm_def + a @ !
            w @ Word.inline_def + 1 !
            ssa-dict @ nm @ w @ strmap_set
            nm @
        end
    end
end

#ssa-loc-stamp [*, def, from | place] -> [*]
# The place given to the definition's ops from the cell from's count on,
# the count set to all of them.
word ssa-loc-stamp
    with def fr pl in
        def @ Definition.body + dup @ swap 8 + @
        with b n in
            fr @ @
            with k in
                while k @ n @ < do
                    b @ k @ Op.size * + Op.loc + pl @ !
                    k k @ 1 + !
                end
            end
            fr @ n @ !
        end
    end
end

#ssa-cov-join [*, table, from:int | to:int] -> [* | text:ptr]
# The points of ops from up to to as one text (0: none), taken.
word ssa-cov-join
    0
    with t a b n in
        tx-begin
        while a @ b @ < do
            t @ a @ 16 * +
            with r in
                r @ @ if r @ @ tx-cstr r @ 0 ! n n @ 1 + ! end
            end
            a a @ 1 + !
        end
        tx-string
        n @ 0 == if ca-free 0 end
    end
end

#ssa-cov-flush [*, table, from:int, to:int, def | before:int] -> [*]
# The points of ops from up to to not yet pushed, pushed (before: only
# those that go before their ops).
word ssa-cov-flush
    with t a b def pre in
        while a @ b @ < do
            t @ a @ 16 * +
            with r in
                pre @ r @ 8 + @ and not if
                    r @ @ dup if def @ ssa-cov-op r @ 0 ! else drop end
                end
            end
            a a @ 1 + !
        end
    end
end

# ---- the lines of -O3 --profile's builds, and --profile-use ---------------
#
# An -O3 --profile build's code has the key of its source line before it
# (";@ KEY", see ssa-annot-text), which frame-table makes the table
# __l2_prof_lines: where each line's code starts.  The program writes it
# into l2prof.out before the samples, so --profile-use FILE reads there how
# often each line ran, whatever became of the program since.  A line's key
# is a hash of its file's name, its text and how many lines above it have
# the same text: lines added or taken out elsewhere leave it as it is.

#line-keys-make [* | file] -> [* | keys]
# The key of each line of the file, by its number (the first 1; 0: how many).
word line-keys-make
    dup @ dup c-strlen
    with f nm nn in
        # (the name without its directories)
        nn @ while dup 0 > if dup 1 - nm @ + c@ '/' != else 0 end do 1 - end
        0xcbf29ce484222325 nm @ 2 pick + nn @ 3 pick - fnv-bytes nip
        f @ 40 + @ f @ 32 + @ 1
        with h0 p e n in
            p @ while dup e @ < do dup c@ '\n' == if n n @ 1 + ! end 1 + end drop
            16 while dup n @ 2 * < do 2 * end
            n @ 1 + 8 * c-zalloc over 16 * c-zalloc 1
            with cap keys tab ln in
                keys @ n @ !
                while ln @ n @ <= do
                    p @ while dup e @ < if dup c@ '\n' != else 0 end do 1 + end
                    with q in
                        h0 @ p @ q @ trim-span over - fnv-bytes
                        with h in
                            h @ dup 29 shr bxor cap @ 1 - band
                            while dup 16 * tab @ + dup 8 + @ 0 != swap @ h @ != and do 1 + cap @ 1 - band end
                            16 * tab @ + dup h @ !
                            8 + dup @ 1 + tuck !
                            h @ swap 0x9e3779b97f4a7c15 * bxor
                            dup 32 shr bxor 0xd6e8feb86659fd93 * dup 32 shr bxor
                            0x3fffffffffffffff band 1 bor
                            keys @ ln @ 8 * + swap !
                        end
                        p q @ 1 + !
                    end
                    ln ln @ 1 + !
                end
                tab @ ca-free
                keys @
            end
        end
    end
end

#place-key [* | place] -> [* | key]
# The key of the place's line (0: none).
word place-key
    dup 7 band dup 1 == swap 4 == or if drop 0 ret end
    dup 47 shr swap 1 47 shl 1 - band -8 band
    with ln f in
        f @ 0 == ln @ 0 == or if 0 ret end
        # (the files' keys: a list of file and keys, the last one read first)
        g_ir_pk @
        while dup if dup 8 + @ f @ != else 0 end do @ end
        dup 0 == if
            drop 24 c-zalloc
            dup g_ir_pk @ ! dup 8 + f @ ! dup 16 + f @ line-keys-make !
            g_ir_pk over !
        end
        16 + @
        dup @ ln @ < if drop 0 ret end
        ln @ 8 * + @
    end
end

#pgo-header? [*, a:ptr | n:int] -> [* | flag:flag]
# The bytes are a profile with its program's lines.
word pgo-header?
    with a n in
        n @ 32 < if 0 ret end
        a @ @ 0x0300464f5250324c != if 0 ret end
        a @ 24 + @ dup 0 > swap 16 * 32 + n @ <= and
    end
end

#pgo-row [* | addr:ptr] -> [* | key]
# The line whose code the address is in (0: none).
word pgo-row
    opt-pgo @ @ dup 24 + @ swap 32 +
    with x n p in
        0 n @
        with lo hi in
            while lo @ hi @ < do
                lo @ hi @ + 2 /
                dup 16 * p @ + @ x @ <= if 1 + lo swap ! else hi swap ! end
            end
            lo @ if lo @ 1 - 16 * p @ + 8 + @ else 0 end
        end
    end
end

#pgo-slot [* | key] -> [* | rec]
# The key's record: the key, the samples in its code, those in it or in a
# word called from it, the last sample counted there.
word pgo-slot
    with key in
        key @ g_ir_pgo_cap @ 1 - band
        while dup 32 * g_ir_pgo @ + @ dup 0 != swap key @ != and do 1 + g_ir_pgo_cap @ 1 - band end
        32 * g_ir_pgo @ +
    end
end

#pgo-load [*] -> [*]
# The samples counted by line (once).
word pgo-load
    g_ir_pgo @ if ret end
    opt-pgo @ dup @ swap 8 + @
    with a n in
        16 while dup a @ 24 + @ 2 * < do 2 * end
        g_ir_pgo_cap over ! 32 * c-zalloc g_ir_pgo swap !
        # (every line with code has a record)
        a @ 24 + @ for
            r@ 16 * a @ 24 + + @ dup if dup pgo-slot swap ! else drop end
        end
        a @ 24 + @ 2 * 4 + n @ 8 /
        with i cells in
            while i @ cells @ < do
                a @ i @ 8 * + @ 0xffffffff band 0
                with m k in
                    m @ 0 == i @ 1 + m @ + cells @ > or if ret end
                    g_ir_pgo_n dup @ 1 + !
                    while k @ m @ < do
                        # (a return address: the call before it)
                        a @ i @ 1 + k @ + 8 * + @ k @ 0 != - pgo-row
                        dup if
                            pgo-slot
                            with r in
                                k @ 0 == if r @ 8 + dup @ 1 + ! end
                                r @ 24 + @ g_ir_pgo_n @ != if
                                    r @ 16 + dup @ 1 + ! r @ 24 + g_ir_pgo_n @ !
                                end
                            end
                        else drop end
                        k k @ 1 + !
                    end
                    i i @ 1 + m @ + !
                end
            end
        end
    end
end

#pgo-count [*, place | cell] -> [* | n:int]
# The samples in the line's own code (cell 8) or in it or a word called from
# it (16); -1: the profile's program had no code of the line.
word pgo-count
    pgo-load
    swap place-key dup 0 == if 2drop -1 ret end
    pgo-slot dup @ 0 == if 2drop -1 else + @ end
end

#pgo-def-share [* | def] -> [* | n:int]
# The samples in the definition's lines (each once), kept in it.
word pgo-def-share
    with d in
        d @ Definition.l2s_share + @ dup if 1 - ret end drop
        d @ Definition.body + dup @ swap 8 + @ 0 0 0
        with p n i last sum in
            while i @ n @ < do
                p @ i @ Op.size * + Op.loc + @
                with pl in
                    pl @ last @ != if
                        last pl @ !
                        # (a line met before is left out: its record marked
                        # with the definition)
                        pl @ place-key dup if pgo-slot dup @ else 0 end
                        if
                            dup 24 + @ d @ != if dup 24 + d @ ! sum over 8 + @ sum @ + ! end
                        end
                        drop
                    end
                end
                i i @ 1 + !
            end
            d @ Definition.l2s_share + sum @ 1 + !
            sum @
        end
    end
end

# ---- --annotate-asm: the source line of the code, from the ops' places --

#ssa-line-of [*, file | line] -> [*, addr | n]
# The text of the file's line (1 the first), without its newline.
word ssa-line-of
    with f ln in
        f @ 40 + @ 1
        g_ir_lf @ f @ == g_ir_ll @ ln @ <= and if drop drop g_ir_lp @ g_ir_ll @ end
        with p k in
            while k @ ln @ < if p @ f @ 32 + @ < else 0 end do
                p @ c@ '\n' == if k k @ 1 + ! end
                p p @ 1 + !
            end
            g_ir_lf f @ ! g_ir_ll k @ ! g_ir_lp p @ !
            p @
            while dup f @ 32 + @ < if dup c@ '\n' != else 0 end do 1 + end
            p @ - p @ swap
        end
    end
end

#tx-path [* | file] -> [*]
# The file's path added to the text: from the working directory when it is
# under it.
word tx-path
    g_ir_cwd @ 0 == if
        256 c-zalloc dup 256 syscall.getcwd 0 > not if dup 0 c! end g_ir_cwd swap !
    end
    file-abs-path norm-path str-text
    g_ir_cwd @ dup c-strlen
    with pa pn ca cn in
        cn @ 0 > pn @ cn @ > and if pa @ cn @ ca @ cn @ s= pa @ cn @ + c@ '/' == and else 0 end if
            pa pa @ cn @ + 1 + ! pn pn @ cn @ - 1 - !
        end
        pa @ pn @ tx-append
    end
end

#ssa-annot-text [* | place] -> [* | s:ptr]
# The comment --annotate-asm writes for the place (as annotate-here's: the
# path from the working directory when under it, the line, its text), a C
# string; 0 for none (a place the parser hid).
word ssa-annot-text
    dup 7 band dup 1 == swap 4 == or if drop 0 ret end
    dup dup 47 shr swap 1 47 shl 1 - band -8 band
    with pl ln f in
        f @ 0 == ln @ 0 == or if 0 ret end
        # (--profile's: the line's key, see frame-table)
        tx-begin
        opt-annot @ 2 band if
            "    ;@ " tx-append pl @ place-key tx-int
            opt-annot @ 2 == if tx-string g_ir_last_loc pl @ -8 band ! ret end
            '\n' tx-char
        end
        "    ; " tx-append
        f @ tx-path
        ':' tx-char ln @ tx-int
        f @ ln @ ssa-line-of
        with la lk in
            while lk @ 0 > if la @ c@ dup 32 == swap 9 == or else 0 end do la la @ 1 + ! lk lk @ 1 - ! end
            while lk @ 0 > if la @ lk @ + 1 - c@ dup 32 == over 9 == or swap 13 == or else 0 end do lk lk @ 1 - ! end
            lk @ if "  " tx-append la @ lk @ tx-append end
        end
        tx-string
        g_ir_last_loc pl @ -8 band !
    end
end

#ssa-annot-rc [*, kind | place] -> [*]
# --annotate-asm in a plain build: l2s's own code of an op of the kind
# (one that writes code) after the comment of its place, when its line is
# not the last one's.
word ssa-annot-rc
    with k pl in
        k @ 4 == k @ 5 == or k @ 15 == or k @ 20 == or k @ 21 == or k @ 23 == or if ret end
        pl @ 0 == if ret end
        pl @ 47 shr pl @ 1 47 shl 1 - band -8 band
        with ln f in
            f @ an-file @ == ln @ an-line @ == and if ret end
            pl @ ssa-annot-text
            dup 0 == if drop ret end
            an-file f @ ! an-line ln @ !
            dup dup c-strlen say ca-free
        end
    end
end

#ssa-plain? [*] -> [* | flag:flag]
# -O3's SSA form may write the code: --annotate-asm's build is a plain one
# then, the form writing its notes from the ops' places.
word ssa-plain?
    opt-o3 @ opt-o0 @ opt-noai @ or not and opt-nopass @ 2 band 0 == and
end

# ---- --check-rstack and --check-dstack: each word's checks around its code --

#ssa-chk? [*] -> [* | flag:flag]
# A plain build with the stack checks: -O3's, whose words get them at their
# labels (see ssa-chk-enter), not as the parser reads them.
word ssa-chk? opt-rs @ opt-ds @ or if ssa-plain? else 0 end end

#ssa-rq-calls? [*, entry | depth:int] -> [* | flag:flag]
# The word calls one whose R: effect is `R: ?` (in the inline words it
# copies too): it is not checked, as the parser's checks leave it.
word ssa-rq-calls?
    with e dp in
        dp @ 16 > if 0 ret end
        e @ rc-rec dup @ swap 8 + @ 0
        with p n i in
            while i @ n @ < do
                p @ i @ 32 * +
                with o in
                    o @ @ 7 == if
                        o @ rc-res
                        with c in
                            c @ if
                                c @ rq-word? if 1 ret end
                                c @ 32 + @ 2 == if c @ dp @ 1 + ssa-rq-calls? if 1 ret end end
                            end
                        end
                    elif o @ @ 5 == if
                        o @ 8 + @
                        with c in
                            c @ rq-word? if 1 ret end
                            c @ dp @ 1 + ssa-rq-calls? if 1 ret end
                        end
                    end
                end
                i i @ 1 + !
            end
        end
        0
    end
end

#ssa-chk-say [*, out | s:ptr] -> [*]
# A line of the checks: into the output (out 0), the code after the
# program's (-1, see ssa-chk-stubs) or the SSA form's text.
word ssa-chk-say
    with out s in
        out @ 0 == if s @ dup c-strlen say
        elif out @ -1 == if
            s @ c-strlen
            with n in
                g_chk_n @ n @ + 1 + g_chk_cap @ > if
                    g_chk_n @ n @ + 1 + g_chk_cap @ 2 * max 4096 max
                    with c in g_chk_txt g_chk_txt @ c @ c-xrealloc ! g_chk_cap c @ ! end
                end
                g_chk_txt @ g_chk_n @ + s @ n @ memmove
                g_chk_txt @ g_chk_n @ + n @ + 10 c!
                g_chk_n g_chk_n @ n @ + 1 + !
            end
        else out @ s @ c-emit_line end
        s @ ca-free
    end
end

#ssa-chk-stubs [*] -> [*]
# Where the words' --check-rstack checks return to (see ssa-chk-enter):
# after the program's code (past __l2_text_end, which names no word for
# the crash handler's walk).
word ssa-chk-stubs
    ssa-ready @ not if ret end
    g_chk_n @ 0 == if ret end
    g_chk_txt @ g_chk_n @ put-bytes
    g_chk_n 0 !
end

#ssa-chk-db [*, out | entry] -> [*]
# "db" the name's bytes and 10 (after the call of a failed check's
# routine, which prints them).
word ssa-chk-db
    with out e in
        tx-begin "    db " tx-append
        e @ @ e @ 8 + @
        with a n in
            0
            with i in
                while i @ n @ < do a @ i @ + c@ tx-int "," tx-append i i @ 1 + ! end
            end
        end
        "10" tx-append tx-string out @ swap ssa-chk-say
    end
end

#ssa-chk-needs [* | entry] -> [* | n:int]
# The cells its effect comment says it takes (the parser's fx-needs, read
# from its file).
word ssa-chk-needs
    lw-rec
    with r in
        r @ @ 0 == r @ 8 + @ 0 == or if 0 ret end
        file @ file r @ 8 + @ ! r @ @ fx-needs swap file swap !
    end
end

#ssa-chk-enter [*, entry | out] -> [*]
# The checks at the word's label (just written): --check-dstack's of the
# cells its effect comment says it takes, then --check-rstack's, which
# calls the code after it (its body) and checks r13 when it returns (its
# R: effect's change made), so every way out of the body is checked; as
# the parser's checks, not of _start, nor with an R: effect not known or a
# call of a word of `R: ?`.  A word with a register body has them there
# (out: its text), not in the code moving its cells (out 0, the output).
word ssa-chk-enter
    with e out in
        # (the program's code, written from its ops)
        ssa-chk? rc-off @ and not if ret end
        e @ @ e @ 8 + @ "_start" s= if ret end
        # (a word's: not an :asm word's, an inline word's or a callback's)
        e @ 32 + @ 0 != e @ 112 + @ 0x200000 band 0 != or if ret end
        ssa-ready @ not if ret end
        ssa-dict @ e @ ssa-name c-dictionary_lookup
        dup if Word.definition + @ end
        dup if Definition.l2s_entry + @ e @ == end
        not if ret end
        out @ 0 == if
            g_ir_reg e @ ssa-name strmap_get
            dup if IrRegWord.in + @ 0 >= end
            if ret end
        end
        opt-ds @ if
            e @ ssa-chk-needs new-label
            with nd lab in
                tx-begin
                nd @ 0 > if "    lea rax, [r12 + " tx-append nd @ 8 * 1 - tx-int "]" tx-append
                else "    lea rax, [r12 - 1]" tx-append end
                tx-string out @ swap ssa-chk-say
                out @ "    lea rcx, [rel dstack_top]" drop str_dup ssa-chk-say
                out @ "    sub rax, rcx" drop str_dup ssa-chk-say
                tx-begin "    cmp rax, " tx-append opt-dsz @ dup 0 == if drop 65536 end tx-int tx-string out @ swap ssa-chk-say
                tx-begin "    jae L2DK" tx-append lab @ tx-int tx-string out @ swap ssa-chk-say
                out @ "    call __l2_dstack_fail" drop str_dup ssa-chk-say
                out @ e @ ssa-chk-db
                tx-begin "L2DK" tx-append lab @ tx-int ":" tx-append tx-string out @ swap ssa-chk-say
            end
        end
        opt-rs @ if
            e @ fx-rdecl
            fx-rok @ fx-rkn @ not and if ret end
            fx-rok @ if fx-rout @ fx-rin @ - else 0 end
            # (after the effect read: the callees' are read then)
            e @ 0 ssa-rq-calls? if drop ret end
            new-label
            with net lab in
                # (r13 as it is to be at the returns, then where they go:
                # the check, out of the words' code; r11 is free at a call)
                out @ "    push r13" drop str_dup ssa-chk-say
                net @ 0 > if tx-begin "    sub qword [rsp], " tx-append net @ 8 * tx-int tx-string out @ swap ssa-chk-say end
                net @ 0 < if tx-begin "    add qword [rsp], " tx-append 0 net @ - 8 * tx-int tx-string out @ swap ssa-chk-say end
                tx-begin "    lea r11, [rel L2RC" tx-append lab @ tx-int "]" tx-append tx-string out @ swap ssa-chk-say
                out @ "    push r11" drop str_dup ssa-chk-say
                tx-begin "L2RC" tx-append lab @ tx-int ":" tx-append tx-string -1 swap ssa-chk-say
                -1 "    cmp r13, [rsp]" drop str_dup ssa-chk-say
                tx-begin "    jne L2RS" tx-append lab @ tx-int tx-string -1 swap ssa-chk-say
                -1 "    lea rsp, [rsp + 8]" drop str_dup ssa-chk-say
                -1 "    ret" drop str_dup ssa-chk-say
                tx-begin "L2RS" tx-append lab @ tx-int ":" tx-append tx-string -1 swap ssa-chk-say
                -1 "    call __rstack_fail" drop str_dup ssa-chk-say
                -1 e @ ssa-chk-db
                rs-used 1 !
            end
        end
    end
end

#ssa-def-make [* | entry] -> [* | Definition]
# The definition of a word of code, its ops l2c's.
word ssa-def-make
    Definition.size c-zalloc
    with e d in
        d @ Definition.name + e @ ssa-name !
        d @ Definition.l2s_entry + e @ !
        e @ 112 + @
        with f in
            d @ Definition.immediate + f @ 1 band 0 != !
            d @ Definition.compile_only + f @ 4 band 0 != !
            d @ Definition.preserve_def + f @ 512 band 0 != !
        end
        d @ Definition.inline_def + e @ 32 + @ 2 == !
        e @ d @ Definition.fx + ssa-fx
        e @ rc-rec dup @ swap 8 + @
        with p n in
            # (the definition's label first)
            n @ 0 == if 1 else p @ @ 4 != end if
                d @ Definition.l2s_refused + 100 !
            end
            p @ n @ ssa-aliases
            ssa-mn 0 ! ssa-mskip 0 ! ssa-mdrop 0 ! ssa-mguard 0 ! ssa-mgcopy 0 !
            # (--coverage: the points made first, pushed before their ops, a
            # label's after it, those of a match's skipped tests and of the
            # copy of its cell once they are past)
            cv-n @ opt-cov @ if e @ ssa-cov-plan else 0 end cv-n @ 0 0
            opt-annot @ opt-pgo @ or if e @ rc-dl-slot @ else 0 end 0 0
            with c0 ct c1 cd i pl sn pi in
                while i @ n @ < if d @ Definition.l2s_refused + @ not else 0 end do
                    # (--annotate-asm: the ops made for the last op its place)
                    pl @ if d @ sn pl @ pi @ 8 * + @ ssa-loc-stamp pi i @ ! end
                    ct @ if
                        # (a clause's label: the points of its tests the
                        # clause's, made where the form tests it)
                        ssa-mskip @ if p @ i @ 32 * + @ 10 == else 0 end if
                            p @ i @ 32 * + 8 + @ 0 ssa-mclause?
                            dup if 40 + @ end
                            dup if ct @ cd @ i @ ssa-cov-join dup if ssa-cov-word end swap 24 + swap ! cd i @ ! else drop end
                        end
                        ssa-mskip @ ssa-mdrop @ or ssa-mgcopy @ or not if
                            ct @ cd @ i @ d @ 0 ssa-cov-flush
                            ct @ i @ i @ 1 + d @ 1 ssa-cov-flush
                            cd i @ !
                        end
                    end
                    p @ i @ 32 * + d @ ssa-match-op
                    dup 0 < if drop d @ Definition.l2s_refused + 1 ! continue end
                    if i i @ 1 + ! continue end
                    p @ i @ 32 * + @ 0 == if
                        p @ i @ n @ d @ ssa-text-ops
                        dup 0 < if drop d @ Definition.l2s_refused + 1 ! else i swap ! end
                    else
                        p @ i @ 32 * + d @ ssa-op not if
                            # (the kind of the op, plus 1: the reason given)
                            d @ Definition.l2s_refused + p @ i @ 32 * + @ 1 + !
                        end
                        i i @ 1 + !
                    end
                end
                # (a match left open: not as l2s writes one)
                ssa-mn @ ssa-mskip @ or ssa-mdrop @ or ssa-mguard @ or ssa-mgcopy @ or if
                    d @ Definition.l2s_refused + @ 0 == if d @ Definition.l2s_refused + 1 ! end
                end
                pl @ if d @ sn pl @ pi @ 8 * + @ ssa-loc-stamp end
                ct @ if
                    ct @ cd @ n @ d @ 0 ssa-cov-flush
                    # (a definition the form refuses: its points made again
                    # by l2s's own code, these taken back when the last)
                    d @ Definition.l2s_refused + @ if cv-n @ c1 @ == if cv-n c0 @ ! end end
                end
            end
        end
        d @
    end
end

#ssa-asm-make [* | entry] -> [* | AsmDefinition]
word ssa-asm-make
    AsmDefinition.size c-zalloc
    with e d in
        d @ AsmDefinition.name + e @ ssa-name !
        d @ AsmDefinition.l2s_entry + e @ !
        d @ AsmDefinition.body + e @ 120 + @ dup if 8 + else drop "" drop end !
        e @ 112 + @
        with f in
            d @ AsmDefinition.immediate + f @ 1 band 0 != !
            d @ AsmDefinition.compile_only + f @ 4 band 0 != !
            d @ AsmDefinition.inline_def + f @ 128 band 0 != !
            d @ AsmDefinition.preserve_def + f @ 512 band 0 != !
        end
        e @ d @ AsmDefinition.fx + ssa-fx
        d @
    end
end

#ssa-decl-reg [* | reg:int] -> [* | r:int]
# A declared operand's general register (x86's number) as the form numbers
# its registers (ir_regs: rbx rcx rsi rdi r8 r9 r10 r14 rax rdx; -1: one it
# does not allocate, or rbx or r14, which a register body keeps for its
# caller).
word ssa-decl-reg
    dup 0 < over 15 > or if drop -1 ret end
    "819---23456-----" drop + c@
    dup '-' == if drop -1 else '0' - end
end

#ssa-decl-ra [* | rec] -> [* | ra]
# A call of an :asm word that declares its operands, as the form's copies of
# :asm bodies are (ir_asm_regs_read's record): its body copied in (ad-mid)
# when it may be, else wr_NAME called; the inputs in their registers, at most
# 6, one new value left (0: not so; kept in the record).
word ssa-decl-ra
    dup ad-ra @ dup if nip dup -1 == if drop 0 end ret end drop
    with r in
        r @ ad-ra -1 !
        opt-leak @ if 0 ret end
        r @ ad-flags @
        with f in
            f @ 8 band not if 0 ret end
            f @ 4 band not f @ 2 band not and if 0 ret end
        end
        136 c-zalloc
        with ra in
            ra @ 116 + -1 ci32!
            0 0
            with k c in
                while k @ r @ ad-nin @ < do
                    r @ k @ ad-in
                    with it in
                        it @ 16 + @ 0 >= if
                            c @ 6 >= if ra @ c-free 0 ret end
                            it @ 24 + @ ssa-decl-reg
                            dup 0 < if drop ra @ c-free 0 ret end
                            ra @ 28 + c @ 4 * + swap ci32!
                            ra @ 4 + c @ 4 * + k @ ci32!
                            c c @ 1 + !
                        end
                    end
                    k k @ 1 + !
                end
                ra @ c @ ci32!
                k 0 ! c 0 !
                while k @ r @ ad-nout @ < do
                    r @ k @ ad-out
                    with it in
                        it @ 40 + @ 0 >= if
                            ra @ 52 + k @ 4 * + it @ 40 + @ ci32!
                        else
                            c @ 1 >= if ra @ c-free 0 ret end
                            it @ 24 + @ ssa-decl-reg
                            dup 0 < if drop ra @ c-free 0 ret end
                            ra @ 116 + swap ci32!
                            ra @ 52 + k @ 4 * + -1 ci32!
                            c c @ 1 + !
                        end
                    end
                    k k @ 1 + !
                end
            end
            # (the body copied, or the call of wr_NAME; what it changes)
            r @ ad-flags @ 4 band
            with inl in
                inl @ if r @ ad-mid @ else r @ ad-wrl @ end 8 + str_dup
                ra @ 120 + swap !
                r @ ad-mid @ 8 + inl @ not ir_asm_text_clobbers
                with m in
                    m @ 1023 == m @ 129 band 0 != or if ra @ 120 + @ c-free ra @ c-free 0 ret end
                    0
                    with i in
                        while i @ ra @ ci32@ < do
                            m m @ 1 ra @ 28 + i @ 4 * + ci32@ shl bor !
                            i i @ 1 + !
                        end
                    end
                    ra @ 116 + ci32@ 0 >= if m m @ 1 ra @ 116 + ci32@ shl bor ! end
                    ra @ 128 + m @ ci32!
                end
            end
            r @ ad-flags @ 4 band if r @ ra @ ir_fp_decl end
            r @ ad-ra ra @ !
            ra @
        end
    end
end

#ssa-decl-call [*, b | word] -> [* | flag:flag]
# The call of an :asm word that declares its operands, made from the
# declaration (ssa-decl-ra; 0: not so).
word ssa-decl-call
    with b w in
        w @ 120 + @ dup 0 == if drop 0 ret end
        AsmDefinition.l2s_entry + @ dup 0 == if drop 0 ret end
        ad-rec dup 0 == if drop 0 ret end
        dup ssa-decl-ra dup 0 == if 2drop 0 ret end
        with r ra in
            b @ ra @ r @ ad-nin @ r @ ad-nout @ ir_rasm
            1
        end
    end
end

#ssa-starts? [*, addr:ptr, n:int, prefix-addr:ptr | prefix-n:int] -> [* | flag:flag]
word ssa-starts?
    with a n pa pn in
        pn @ n @ > if 0 ret end
        a @ pn @ pa @ pn @ s=
    end
end

#ssa-num [* | s:ptr] -> [*, n:int | flag:flag]
# The decimal number at s, and whether one was there.
word ssa-num
    0 0
    with s v k in
        while s @ k @ + c@ c-isdigit do v v @ 10 * s @ k @ + c@ '0' - + ! k k @ 1 + ! end
        v @ k @ 0 >
    end
end

#ssa-with-word [*, name:ptr | word] -> [* | flag:flag]
# The word made for one of l2c's with words (their names
# l2c's: __with_enter_N, __with_leave, __wl_LEVEL_CELL).
word ssa-with-word
    0 0 0
    with s w a n body in
        s @ a swap !
        n s @ c-strlen !
        a @ n @ "__with_leave" s= if
            w @ Word.with_op + 2 !
            body "    mov r13, rbp\n    mov rbp, [r13]\n    add r13, 8\n" drop !
        else a @ n @ "__with_enter_" ssa-starts? if
            a @ 13 + ssa-num not if drop 0 ret end
            w @ Word.with_op + 1 !
            w @ Word.with_a + over !
            tx-begin "    sub r13, 8\n    mov [r13], rbp\n    mov rbp, r13\n    sub r13, " tx-append 8 * tx-int "\n" tx-append
            body tx-string !
        else a @ n @ "__wl_" ssa-starts? if
            a @ 5 + ssa-num not if drop 0 ret end
            w @ Word.with_a + over !
            a @ 5 +
            while dup c@ '_' != do 1 + end
            1 + ssa-num not if 2drop 0 ret end
            w @ Word.with_b + over !
            w @ Word.with_op + 3 !
            with lv q in
                tx-begin
                lv @ 0 == if
                    "    lea rax, [rbp - " tx-append
                else
                    "    mov rax, rbp\n" tx-append
                    lv @ for "    mov rax, [rax]\n" tx-append end
                    "    lea rax, [rax - " tx-append
                end
                q @ 1 + 8 * tx-int "]\n    sub r12, 8\n    mov [r12], rax\n" tx-append
                body tx-string !
            end
        else
            0 ret
        end end end
        AsmDefinition.size c-zalloc
        dup AsmDefinition.name + s @ !
        dup AsmDefinition.body + body @ !
        w @ Word.asm_def + swap !
        1
    end
end

#ssa-cb-asm [*, entry | name:ptr] -> [* | AsmDefinition]
# A callback's word (NAME.cb, l2s's code as text): an :asm word pushing
# the address of its C entry ([*] -> [* | fn]), called (its code, the
# entry's label after the stub's ret, not copied: the code's text holds
# the entry, and the call keeps it written).
word ssa-cb-asm
    AsmDefinition.size c-zalloc
    with e s d in
        d @ AsmDefinition.name + s @ !
        d @ AsmDefinition.l2s_entry + e @ !
        s @ dup c-strlen 3 - ct_strndup ssa-word-label-new
        with lab in
            tx-begin "    lea rax, [rel l2cb_" tx-append lab @ tx-cstr
            "]\n    sub r12, 8\n    mov [r12], rax\n    ret\nl2cb_" tx-append lab @ tx-cstr ":\n" tx-append
            d @ AsmDefinition.body + tx-string !
        end
        d @ AsmDefinition.fx +
        with fx in
            fx @ StackEffect.exact + 1 !
            fx @ StackEffect.has_in + 1 !
            fx @ StackEffect.has_out + 1 !
            fx @ StackEffect.in + 0 !
            fx @ StackEffect.out + 1 !
        end
        d @
    end
end

#c-dictionary_lookup [*, dict | name:ptr] -> [* | Word]
# l2c's dictionary_lookup (a name not known: a word the
# form refuses).
word c-dictionary_lookup
    nip
    ssa-dict @ over strmap_get dup if nip ret end drop
    c-str-of-cstr
    Word.size c-zalloc
    with s w in
        w @ Word.name + s @ !
        ssa-dict @ s @ w @ strmap_set
        s @ dup c-strlen find-name
        with e in
            e @ 0 == if
                s @ w @ ssa-with-word not if w @ Word.l2s_refused + 1 ! end
                w @ ret
            end
            w @ Word.l2s_entry + e @ !
            e @ 112 + @ e @ 32 + @
            with f k in
                w @ Word.immediate + f @ 1 band 0 != !
                w @ Word.compile_only + f @ 4 band 0 != !
                w @ Word.noinline + f @ 0x40000000 band 0 != !
                w @ Word.returns_twice + f @ 0x1000000000 band 0 != !
                w @ Word.noreturn + f @ 0x800000000 band 0 != !
                w @ Word.runtime_only + f @ 2048 band 0 != !
                f @ 0x200000 band if
                    w @ Word.asm_def + e @ s @ ssa-cb-asm !
                    w @ ret
                end
                e @ extern? if
                    e @ 40 + @
                    with sig in
                        sig @ 24 + @ if w @ Word.l2s_refused + 1 ! w @ ret end
                        w @ Word.is_extern + 1 !
                        w @ Word.extern_ret_type + sig @ @ 0 == if "void" else "long" end drop !
                        w @ Word.extern_arg_count + sig @ 8 + @ !
                        w @ Word.extern_inputs + sig @ 8 + @ !
                        w @ Word.extern_outputs + sig @ @ 0 != !
                        w @ Word.extern_variadic + sig @ 16 + @ 0 != !
                    end
                    w @ ret
                end
                e @ dict == s @ "syscall" drop c-strcmp 0 == and if
                    w @ Word.asm_def + g_builtin_syscall_def @ !
                    w @ ret
                end
                k @ 0 == f @ 16 band 0 != and if
                    w @ Word.asm_def + e @ ssa-asm-make !
                    w @ Word.inline_def + f @ 128 band 0 != !
                    w @ ret
                end
                k @ 0 == k @ 2 == or if
                    w @ Word.definition + e @ ssa-def-make !
                    w @ Word.inline_def + k @ 2 == !
                    w @ ret
                end
                w @ Word.l2s_refused + 1 !
                w @
            end
        end
    end
end

inline :asm ssa-labmap [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1e00] } ;   # the words' labels made (by name), as l2c's label_cache

#c-emit_word_label [*, ctx | name:ptr] -> [* | label]
# l2c's emit_word_label (w_ and the name mangled as
# l2s's labels are), one string for each name (the form takes two
# addresses of one word, its labels the same pointer, for one value).
word c-emit_word_label
    nip
    ssa-labmap @ 0 == if 32 c-zalloc dup strmap_init ssa-labmap swap ! end
    ssa-labmap @ over strmap_get
    dup if nip ret end
    drop
    dup ssa-word-label-new
    ssa-labmap @ 2 pick str_dup 2 pick strmap_set
    nip
end

#ssa-word-label-new [* | name:ptr] -> [* | label]
# w_ and the name mangled.
word ssa-word-label-new
    tx-begin "w_" tx-append
    dup c-strlen 0
    with a n i in
        n @ 0 == if "a" tx-append tx-string ret end
        a @ c@ c-isdigit if "_" tx-append end
        while i @ n @ < do
            a @ i @ + c@
            dup is_alnum? over '_' == or if
                tx-char
            else
                '_' tx-char dup 4 shr hex_char tx-char 15 band hex_char tx-char
            end
            i i @ 1 + !
        end
    end
    tx-string
end

#c-emit_string_literal [*, ctx | s:ptr] -> [* | label]
# A string literal's label (S and its number).
word c-emit_string_literal
    nip
    with s in
        s @ 16 - @ 0x5353415f4c495431 != if
            ssa-bad 1 ! "S0" drop ret
        end
        s @ 8 - @
        with k in
            # (one label string for each literal, as l2c's: its form takes
            # two addresses of one literal for one value)
            k @ ssa-scap @ >= if
                k @ 1 + 2 * 256 max
                with c in
                    ssa-strs @ if ssa-strs @ c @ 8 * ca-realloc else c @ 8 * ca-alloc end
                    ssa-strs swap !
                    ssa-strs @ ssa-scap @ 8 * + c @ ssa-scap @ - 8 * 0 fill-bytes
                    ssa-scap c @ !
                end
            end
            ssa-strs @ k @ 8 * + @ dup if ret end
            drop tx-begin "S" tx-append k @ tx-int tx-string
            dup ssa-strs @ k @ 8 * + swap !
        end
    end
end

#ssa-lit-of [* | label] -> [* | k:int]
# The string literal the label is of (-1: another label's).
word ssa-lit-of
    let l in
        l 0 == if -1 ret end
        l c@ 'S' != if -1 ret end
        l 1 + ssa-num not if drop -1 ret end
        let k in
            k ssa-scap @ >= if -1 ret end
            ssa-strs @ k 8 * + @ dup 0 == if drop -1 ret end
            l c-strcmp 0 == if k else -1 end
        end
    end
end

#ir_literal_load [*, b, v | out] -> [* | flag:flag]
# The value v, a load (17: 8 bytes, 18: one), reads bytes of a string
# literal at a constant place in it (its NUL counts): out what is there.
word ir_literal_load
    let b v out in
        v 32 + ci32@ 0 >= if 0 ret end
        v 40 + @
        v
        with at x in
            # (the address: a literal's label, or constants added to one)
            5 for
                x @ 24 + @ if break end
                x @ ci32@ 3 == x @ v == or not if 0 ret end
                x @ v == if
                    x @ 8 + ci32@
                else
                    0
                    with k in
                        b x @ 12 + ci32@ k ir_is_const if x @ 8 + ci32@
                        elif b x @ 8 + ci32@ k ir_is_const if x @ 12 + ci32@
                        else 0 ret end
                        at at @ k @ + !
                    end
                end
                dup 0 < if drop 0 ret end
                120 * b 8 + @ + x swap !
            end
            # (a label's address, or the load's own)
            x @ v == if x @ 8 + ci32@ 0 >= else x @ ci32@ 21 != end if 0 ret end
            x @ 24 + @ ssa-lit-of
            let s in
                s 0 < if 0 ret end
                s strings entry dup @ swap 8 + @
                let a n in
                    v ci32@ 17 == if 8 else 1 end
                    let size in
                        at @ 0 < at @ size + n 1 + > or if 0 ret end
                        # (from the last byte)
                        0
                        size for
                            8 shl
                            at @ r@ + 1 - dup n < if a + c@ else drop 0 end bor
                        end
                        out swap !
                    end
                end
            end
        end
        1
    end
end

#c-emit_line [*, builder | line:ptr] -> [*]
# The line kept in the builder's text (the form reads
# back what it wrote), written out once the definition's code is done.
word c-emit_line
    # (--annotate-asm: a note kept for the code, before it)
    g_ir_pend @ if
        over FunctionEmitter.text + @ g_ir_pend @ vec-push g_ir_pend 0 !
    end
    c-str-of-cstr swap FunctionEmitter.text + @ swap vec-push
end

#ssa-capture [*, builder | from:int] -> [*]
# The output written since from (by l2s's own code) moved
# into the builder's lines.
word ssa-capture
    with bld from in
        obuf @ from @ +
        with p in
            while p @ obuf @ on @ + < do
                p @ obuf @ on @ + line-end
                with q in
                    bld @ FunctionEmitter.text + @ p @ q @ p @ - c-str-of vec-push
                    p q @ 1 + !
                end
            end
        end
        on from @ !
    end
end

#ssa-flush [* | builder] -> [*]
# Its lines written out.
word ssa-flush
    FunctionEmitter.text + @
    with t in
        0
        while dup t @ 8 + @ < do
            t @ @ over 8 * + @ ssa-say
            1 +
        end
        drop
        t @ 8 + 0 !
    end
end

#c-emit_extern [*, ctx | name:ptr] -> [*]
# (l2s declares its externs where they are defined).
word c-emit_extern 2drop end

#c-emit_extern_call [*, ctx, builder | word] -> [*]
# The call of a C function, its arguments on the
# data stack (a variadic one's count of extra arguments in the context's
# pending_va, as the literal l2s's call takes back).
word c-emit_extern_call
    with ctx bld w in
        w @ Word.l2s_entry + @
        dup 40 + @ 16 + @ if
            lit-end on @ ! lit-at on @ ! lit-val ctx @ EmitContext.pending_va + @ !
        end
        on @ swap put-extern-call
        bld @ swap ssa-capture
    end
end

#c-emit_asm_inline_from [*, ctx, builder, def | skip] -> [*]
# An :asm word's body copied.
word c-emit_asm_inline_from
    with ctx bld d skip in
        on @
        d @ AsmDefinition.l2s_entry + @
        dup if
            rc-asm-copy
        else
            drop
            d @ AsmDefinition.body + @
            begin
                dup c@ 0 == if drop break end
                dup
                while dup c@ dup 0 != swap '\n' != and do 1 + end
                over over swap - rot swap type nl
                dup c@ if 1 + end
            again
        end
        bld @ swap ssa-capture
    end
end

word c-ct_word_bare_operator drop 0 end
#c-rt_match_plan_of [*, dict | spec] -> [* | plan]
# A match's RtMatchPlan, from the spec ssa-match-spec
# made (its clauses' tests l2c's RtMatchTests, a string's or not in the
# spec's line).
word c-rt_match_plan_of
    nip
    with spec in
        24 c-zalloc spec @ 8 + @ dup 1 + 40 * c-zalloc
        with plan n cl in
            plan @ spec @ 40 + @ !
            plan @ 8 + cl @ !
            plan @ 16 + n @ !
            0
            with c in
                while c @ n @ < do
                    cl @ c @ 40 * + spec @ @ c @ 56 * +
                    with rc mc in
                        rc @ mc @ @ ! rc @ 8 + mc @ 8 + @ !
                        rc @ 16 + mc @ 48 + @ ! rc @ 24 + mc @ 16 + @ !
                        rc @ 32 + mc @ 24 + @ !
                    end
                    c c @ 1 + !
                end
            end
            plan @
        end
    end
end

# ---- The form at work: each definition's code -----------------------------

#ssa-on? [*] -> [* | flag:flag]
# The SSA form writes the definitions' code: -O3 of an optimized
# plain build, as l2c's (not -O0, --no-peephole, --no-auto-inline or the
# debug build).
word ssa-on?
    opt-o3 @ not if 0 ret end
    opt-o0 @ opt-noai @ or if 0 ret end
    opt-nopass @ 2 band if 0 ret end
    opt-debug @ if 0 ret end
    rc-plain?
end

#ssa-say [* | s:ptr] -> [*]
# A line of the output.
word ssa-say dup c-strlen type nl end

inline :asm c-ready [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x38b0] } ;    # the C world made

#c-world [*] -> [*]
# The translated code's memory: its stack of struct and array locals, its
# globals.
word c-world
    c-ready @ if ret end
    c-ready 1 !
    cstk 8388608 ca-alloc !
    cglob-init
end

#ssa-setup [*] -> [*]
# The C world and l2c's structures made, the effects found by the stack
# check given (l2c's g_fx_exact), the words called with their arguments in
# registers chosen.
word ssa-setup
    ssa-ready @ if ret end
    ssa-ready 1 !
    c-world
    EmitContext.size c-zalloc ssa-ctx swap !
    StrMap.size c-zalloc ssa-dict swap !
    ssa-dict @ strmap_init
    ssa-ctx @ EmitContext.dictionary + ssa-dict @ !
    Parser.size c-zalloc ssa-parser swap !
    ssa-parser @ Parser.dictionary + ssa-dict @ !
    FunctionEmitter.size c-zalloc ssa-builder swap !
    ssa-builder @ FunctionEmitter.text + 24 c-zalloc !
    emit_inline_ops rc-inline-ops !
    emit_tail_calls opt-leak @ not !
    emit_no_string_dedup opt-nodedup @ !
    emit_ct_run_main ct-main? !
    g_ir_enabled 1 !
    g_ir_report opt-irrep @ 1 band !
    g_ir_annot opt-annot @ if 1 else opt-pgo @ if 2 else 0 end end !
    # (--check-dstack: a word's cells on the data stack when it is called,
    # for its check)
    g_ir_noreg opt-ds @ !
    # (L2_IR_JT_MIN: the fewest values of a jump table, for measuring)
    g_ir_jt_min "L2_IR_JT_MIN" drop c-getenv dup if c-atoi else drop 5 end !
    g_ir_dump opt-irdump @ !
    stdout 1 !
    # (l2c's built-in syscall: l2s's first word)
    AsmDefinition.size c-zalloc
    dup AsmDefinition.name + "syscall" drop !
    dup AsmDefinition.body + dict 120 + @ 8 + !
    g_builtin_syscall_def swap !
    g_fx_exact strmap_init
    0
    with i in
        while i @ nwords @ < do
            i @ 128 * dict +
            with e in
                e @ 80 + @ opt-nofx @ not and if
                    e @ fx-rec
                    with r in
                        r @ @ 0 != r @ 8 + @ 1 == and r @ 40 + @ 0 == and if
                            Fx.size c-zalloc
                            dup Fx.kind + 1 !
                            dup Fx.net + r @ 16 + @ !
                            dup Fx.needs + r @ 24 + @ !
                            g_fx_exact e @ ssa-name rot strmap_set
                        end
                    end
                end
            end
            i i @ 1 + !
        end
        # (the definitions written, in their order: l2c's forms)
        i 0 !
        while i @ nwords @ < do
            i @ 128 * dict +
            with e in
                e @ 80 + @ e @ 88 + @ 0 >= and e @ extern? not and if
                    ssa-dict @ e @ ssa-name c-dictionary_lookup
                    with w in
                        w @ Word.l2s_entry + @ e @ == if
                            w @ Word.definition + @ if
                                Form.size c-zalloc
                                dup Form.kind + 0 !
                                dup Form.ptr + w @ Word.definition + @ !
                                ssa-parser @ Parser.module + over Form.size vec-push-agg
                                ca-free
                            else w @ Word.asm_def + @ if
                                Form.size c-zalloc
                                dup Form.kind + 1 !
                                dup Form.ptr + w @ Word.asm_def + @ !
                                ssa-parser @ Parser.module + over Form.size vec-push-agg
                                ca-free
                            end end
                        end
                    end
                end
            end
            i i @ 1 + !
        end
    end
    ssa-ctx @ ssa-parser @ 0 ir_plan_register_words
end

#ssa-reg-stub [*, rw | lab] -> [*]
# A word with a register body: its cells moved into the
# registers, its body called, its results put back (as l2c's).
word ssa-reg-stub
    with rw lab in
        0
        with k in
            while k @ rw @ IrRegWord.in + @ < do
                rw @ IrRegWord.xmm + @ k @ shr 1 band if
                    tx-begin "    movsd xmm" tx-append k @ tx-int ", [r12 + " tx-append k @ 8 * tx-int "]" tx-append tx-string ssa-say
                    k k @ 1 + ! continue
                end
                tx-begin "    mov " tx-append
                k @ 0 == if "rdi" else k @ 1 == if "rsi" else k @ 2 == if "rdx" else k @ 3 == if "rcx"
                else k @ 4 == if "r8" else "r9" end end end end end tx-append
                ", [r12 + " tx-append k @ 8 * tx-int "]" tx-append tx-string ssa-say
                k k @ 1 + !
            end
            # (its cells popped before the call, as a register call has
            # them: the body's depth is the stack's)
            rw @ IrRegWord.in + @
            dup 0 > if tx-begin "    add r12, " tx-append dup 8 * tx-int tx-string ssa-say end
            drop
            tx-begin "    call wr_" tx-append lab @ 2 + tx-cstr tx-string ssa-say
            rw @ IrRegWord.out + @
            dup 0 > if tx-begin "    sub r12, " tx-append dup 8 * tx-int tx-string ssa-say end
            drop
            k 0 !
            while k @ rw @ IrRegWord.out + @ < do
                rw @ IrRegWord.xmm + @ k @ 8 + shr 1 band
                tx-begin dup if "    movsd [r12 + " else "    mov [r12 + " end tx-append rw @ IrRegWord.out + @ 1 - k @ - 8 * tx-int "], " tx-append
                if "xmm" tx-append k @ tx-int tx-string ssa-say k k @ 1 + ! continue end
                k @ 0 == if "rax" else k @ 1 == if "rdx" else k @ 2 == if "rcx" else "rsi" end end end tx-append
                tx-string ssa-say
                k k @ 1 + !
            end
            "    ret" say
        end
    end
end

#ssa-emit [* | entry] -> [* | flag:flag]
# ssa-form, and with --o3-fallbacks a line of a word the form does not
# take: where it is defined and why.
word ssa-emit
    opt-irrep @ 2 band 0 == if ssa-form ret end
    ssa-setup
    g_ir_why 0 !
    dup ssa-form g_ir_why @
    with e done why in
        done @ why @ or if g_ir_ntried dup @ 1 + ! end
        why @ if
            g_ir_nleft dup @ 1 + !
            tx-begin
            e @ def-place drop
            with f ln in f @ if f @ tx-path ':' tx-char ln @ tx-int ": " tx-append end end
            "'" tx-append e @ @ e @ 8 + @ tx-append "' is compiled as at -O2: " tx-append
            # (l2s's own reasons without their "l2s: ")
            why @ dup c-strlen
            over 5 "l2s: " s= if 5 - swap 5 + swap end
            tx-append "\n" tx-append 2 tx-write drop
        end
        done @
    end
end

#ssa-fallbacks-end [*] -> [*]
# --o3-fallbacks' last line.
word ssa-fallbacks-end
    opt-irrep @ 2 band 0 == if ret end
    tx-begin "[info] -O3: " tx-append
    ssa-on? 0 == if "this build's options compile every word as at -O2" tx-append
    elif c-ready @ 0 == if "no words to compile" tx-append
    elif g_ir_nleft @ 0 == if "none of " tx-append g_ir_ntried @ tx-int " words is compiled as at -O2" tx-append
    else
        g_ir_nleft @ tx-int " of " tx-append g_ir_ntried @ tx-int " words compiled as at -O2" tx-append
    end
    "\n" tx-append 2 tx-write drop
end

#ssa-form [* | entry] -> [* | flag:flag]
# The definition's code written by the SSA form, and the
# pass over it (0: nothing written, the form does not take it).
word ssa-form
    ssa-setup
    on @ 0 0 0
    with e o0 w d rw in
        e @ @ e @ 8 + @ "_start" s= if 0 ret end
        ssa-dict @ e @ ssa-name c-dictionary_lookup w swap !
        w @ Word.definition + @ d swap !
        d @ 0 == if 0 ret end
        d @ Definition.l2s_entry + @ e @ != if 0 ret end
        # (an inline word lives in its callers, as l2c's: not written by
        # the form unless preserved, main or its address taken)
        e @ 32 + @ 2 == if
            e @ 112 + @ 0x1000200 band 0 == if e @ @ e @ 8 + @ "main" s= not if 0 ret end end
        end
        # (one l2s keeps: only its fate told, with --ir-report)
        d @ Definition.l2s_refused + @ if
            opt-irrep @ if
                ssa-ctx @ d @ ssa-builder @ ir_emit_word drop
                ssa-builder @ ssa-flush on o0 @ !
            end
            0 ret
        end
        # (its label: the first op)
        e @ rc-rec @ rc-emit-op
        ssa-bad 0 !
        g_ir_reg d @ Definition.name + @ strmap_get rw swap !
        rw @ if rw @ IrRegWord.in + @ 0 >= else 0 end if
            rw @ ssa-ctx @ d @ Definition.name + @ c-emit_word_label ssa-reg-stub
            1
        else
            ssa-ctx @ d @ ssa-builder @ ir_emit_word
            ssa-builder @ ssa-flush
        end
        ssa-bad @ if drop 0 g_ir_why "code it could not write" drop ! end
        not if on o0 @ ! 0 ret end
        o0 @ ao-region
        rw @ if rw @ IrRegWord.in + @ 0 >= else 0 end if
            e @ on @ crash-rpos!
            e @ on @ dce-rblock-begin
            on @
            ssa-ctx @ d @ ssa-builder @ ir_emit_register_body
            ssa-builder @ ssa-flush
            ssa-bad @ if "l2s: a register body the SSA form could not write" l2s-die end
            ao-region
        end
        1
    end
end

#rc-slot [* | entry] -> [*]
# A definition's code (its ops' or, -O3, the SSA form's) and the
# pass over it.
word rc-slot
    # (the label after it: the last region's, not the SSA form's first)
    ao-next @ ao-next 0 !
    with nx in
        ssa-on? if dup ssa-emit if drop ret end end
        ao-next nx @ !
        on @ swap rc-emit ao-region
    end
end

import l2s_ssa_c.sl
import l2s_ssa_fp.sl
