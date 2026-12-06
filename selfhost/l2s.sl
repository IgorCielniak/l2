# l2s: a compiler of a subset of L2, written in that subset; it compiles
# itself.  It reads a program (the file named, or stdin) and writes NASM
# x86-64 assembly on stdout:
#
#     l2s prog.sl > prog.asm
#     nasm -f elf64 prog.asm -o prog.o && ld prog.o -o prog
#
# The subset:
#
#   word NAME ... end           a word; words may call words defined later
#   :asm NAME { ... } ;         a word of assembly, its body copied as it is
#   import PATH                 a file, once (next to the importing file, or
#                               as the path says)
#   const NAME VALUE            NAME stands for the token VALUE
#   macro NAME (P ...) `...` emit ;
#                               a macro of a quotation: $P in it stands
#                               for the argument (a token or a quotation);
#                               the other macros, and the words marked
#                               immediate or compile-only, are compile-time
#                               code: they are not taken
#   inline word NAME ... end    a word whose body is compiled where it is
#                               called
#   inline :asm NAME { ... } ;  an :asm word copied where it is called
#   preserve, noinline          taken and ignored (every word is emitted,
#                               and only inline words are copied)
#   if ... else ... end         an if on the line of an else continues its
#                               chain, which one end closes
#   while ... do ... end, N for ... end (r@ the count, N down to 1),
#   begin ... again, break, continue, ret, label NAME, goto NAME
#   with A B ... in ... end     locals: a name pushes its cell's address
#   &NAME                       the address of a word (for call)
#   42 -7 0xff 0b101 0o17 1_000 integers
#   'a' '\n' '\x41'             characters
#   "text\n"                    strings: their address, then their length
#   # ...                       comments
#
# A program defines its primitives as :asm words: prims.sl has the
# stdlib's basic ones, and l2s compiles the stdlib's stdlib.sl (with its
# imports) too.  An import is looked for next to the importing file, as
# its path says, then in stdlib/.  syscall is built in, as in l2c, and an
# :asm _start replaces the start l2s writes.  `main` runs first; the
# value it leaves on the stack, if any, is the exit code.  The code keeps
# l2c's conventions: the data stack in r12, the return stack in r13, a
# with block's frame on the return stack and in rbp, and sys_argc and
# sys_argv set before main.  A small :asm word defined before a call is
# copied there (as l2c does: up to 8 lines, no labels, no rsp), and a push
# of a value followed by a pop of it is left out.

import prims.sl

# ---- Memory ----------------------------------------------------------------
#
# 512 MiB at a fixed address (0x20000000), given pages as they are used:
# the variables (a cell each) first, then the tables and buffers, each at
# its MiB.

const base 0x20000000
const heap_size 0x20000000

word heap-init
    base heap_size 3 0x104022 -1 0 sys-mmap
    base != if
        2 "l2s: cannot map memory\n" sys-write drop
        1 exit
    end
end

inline word cur 0x20000000 end          # the next byte of the source
inline word src-end 0x20000008 end      # the end of the current file's text
inline word lineno 0x20000010 end       # the line cur is on
inline word file 0x20000018 end         # the current file's entry
inline word tok 0x20000020 end          # the token: its address and length
inline word tok-len 0x20000028 end
inline word tok-line 0x20000030 end
inline word labels 0x20000038 end       # labels made so far
inline word nwords 0x20000040 end       # the counts of the tables' entries
inline word nrefs 0x20000048 end
inline word nlocals 0x20000050 end
inline word nstrings 0x20000058 end
inline word nfiles 0x20000060 end
inline word wdepth 0x20000068 end       # the with frames open in the word
inline word brk 0x20000070 end          # the innermost loop's labels (-1: none)
inline word cont 0x20000078 end
inline word loop-depth 0x20000080 end   # wdepth at the innermost loop
inline word src-free 0x20000088 end     # where the next file's text goes
inline word pool-free 0x20000090 end    # where the next string's bytes go
inline word obuf 0x20000098 end         # the output: its buffer and length
inline word on 0x200000a0 end
inline word pushed 0x200000a8 end       # the output's length after the last push
inline word push-at 0x200000b0 end      # and before it
inline word floor 0x200000b8 end        # the first local the code sees
inline word wordno 0x200000c0 end       # the word being compiled
inline word mdepth 0x200000c8 end       # macro expansions being read
inline word mfloor 0x200000d0 end       # the first of them the file reads
inline word last-on 0x200000d8 end      # the output's length before the last
                                        # word, its refs and its entry (0: the
                                        # last definition was no word)
inline word last-nrefs 0x200000e0 end
inline word last-entry 0x200000e8 end
inline word force-inline 0x200000f0 end # an inline :asm being read
inline word chain-line 0x200000f8 end   # the line of the else whose block is
                                        # compiled (-1: in no else's block)
inline word chain-close 0x20000100 end  # an if of an else-chain just ended
inline word own-start 0x20000108 end    # the program has its own :asm _start

# Tables of 64-byte entries.
inline word dict 0x20400000 end         # name, length; an :asm body to copy where it
                                        # is called (address, length); the kind (1 a
                                        # const, 2 an inline word, 3 one being copied,
                                        # 4 a const being read, 5 a macro, 6 a
                                        # compile-time word) and its token, body or
                                        # text (address and length, or address,
                                        # line, file, or address, length,
                                        # parameters)
inline word refs 0x20800000 end         # name, length, file, line: a word used before
                                        # its definition
inline word locals 0x20c00000 end       # name, length, depth, slot
inline word strings 0x21000000 end      # address, length
inline word files 0x21400000 end        # path, length, device, inode, the text's end
inline word pool 0x22000000 end         # strings' bytes and paths
inline word srcbuf 0x24000000 end       # the files' text
inline word code 0x2c000000 end         # the output
inline word errbuf 0x3c000000 end       # an error message
inline word statbuf 0x3c100000 end      # a file's stat
inline word mstack 0x3c300000 end       # the input under each macro expansion:
                                        # cur, its end, the line

# i table -- the address of entry i
inline word entry swap 64 * + end

# ---- Output ----------------------------------------------------------------

inline word emit
    obuf @ on @ + swap c!
    on on @ 1 + !
end

word type
    with a n in
        n @ for
            a @ n @ + r@ - c@ emit
        end
    end
end

word nl '\n' emit end

word say type nl end

# n -- (n >= 0, in decimal)
word put-dec
    dup 9 > if
        dup 10 / put-dec
    end
    10 % '0' + emit
end

word hex-digit
    dup 10 < if
        '0' +
    else
        'a' + 10 -
    end
end

# n -- (all 64 bits, in hex)
word put-hex
    "0x" type
    with v in
        16 for
            v @ r@ 1 - 4 * shr 15 band hex-digit emit
        end
    end
end

# fd addr n --: all of it
word write-all
    with fd a n in
        while n @ 0 > do
            fd @ a @ n @ sys-write
            dup 1 < if
                drop 1 exit
            end
            a over a @ + !
            n n @ rot - !
        end
    end
end

# ---- Errors ----------------------------------------------------------------

# msg-addr msg-len extra-addr extra-len file line --: "l2s: FILE:LINE: MSG:
# EXTRA" on stderr, and exit 1
word fail-at
    with ma mn xa xn f ln in
        obuf errbuf ! on 0 !
        "l2s: " type
        f @ @ f @ 8 + @ type
        ":" type ln @ put-dec ": " type
        ma @ mn @ type
        xn @ 0 > if
            ": " type xa @ xn @ type
        end
        nl
        2 errbuf on @ write-all
        1 exit
    end
end

# msg-addr msg-len --: at the token's line
word fail 0 0 file @ tok-line @ fail-at end

# msg-addr msg-len --: and the token
word fail-tok tok @ tok-len @ file @ tok-line @ fail-at end

# msg-addr msg-len --: without a place
word die
    obuf errbuf ! on 0 !
    "l2s: " type say
    2 errbuf on @ write-all
    1 exit
end

# ---- Tokens ----------------------------------------------------------------

inline word more cur @ src-end @ < end

inline word peek cur @ c@ end

word adv
    peek '\n' == if
        lineno lineno @ 1 + !
    end
    cur cur @ 1 + !
end

# c -- flag: a token of its own
word single?
    with c in
        c @ '(' == c @ ')' == or c @ '[' == or c @ ']' == or
        c @ '{' == or c @ '}' == or c @ ';' == or c @ ',' == or
    end
end

# White space and comments.
word skip
    begin
        more not if
            break
        end
        peek '#' == if
            while more if peek '\n' != else 0 end do
                adv
            end
        else
            peek 32 > if
                break
            end
            adv
        end
    again
end

# up to the closing quote q, past escapes
word scan-quoted
    with q in
        adv
        while more if peek q @ != else 0 end do
            peek '\\' == if
                adv
            end
            more if
                adv
            end
        end
        more not if
            "unterminated literal" fail
        end
        adv
    end
end

# The next token: tok and tok-len (0 at the file's end).  A string or a
# character literal is one token, its quotes included.
# start end --: text read next, the input after it read when it ends
word push-input
    mdepth @ 1000 >= if
        "macro expansion too deep" fail
    end
    mdepth @ mstack entry
    with start e m in
        m @ cur @ !
        m @ 8 + src-end @ !
        m @ 16 + lineno @ !
        cur start @ !
        src-end e @ !
    end
    mdepth mdepth @ 1 + !
end

word pop-input
    mdepth mdepth @ 1 - !
    mdepth @ mstack entry
    with m in
        cur m @ @ !
        src-end m @ 8 + @ !
        lineno m @ 16 + @ !
    end
end

word token
    begin
        skip
        more if
            break
        end
        mdepth @ mfloor @ <= if
            break
        end
        pop-input
    again
    tok cur @ !
    tok-line lineno @ !
    more if
        peek '"' == peek '\'' == or peek '`' == or if
            peek scan-quoted
        else
            peek single? if
                adv
            else
                while more if peek 32 > peek '#' != and peek single? not and else 0 end do
                    adv
                end
            end
        end
    end
    tok-len cur @ tok @ - !
end

# a1 n1 a2 n2 -- flag
word s=
    rot over == if
        mem=
    else
        drop drop drop 0
    end
end

word tok= tok @ tok-len @ s= end

# ---- Literals --------------------------------------------------------------

# c -- its value as a digit (36 when it is not one)
word digit-value
    with c in
        c @ '0' >= c @ '9' <= and if
            c @ '0' - ret
        end
        c @ 'a' >= c @ 'z' <= and if
            c @ 'a' - 10 + ret
        end
        c @ 'A' >= c @ 'Z' <= and if
            c @ 'A' - 10 + ret
        end
        36
    end
end

# -- value 1, or 0 0 when the token is not an integer
word parse-number
    tok @ tok-len @ 0 10 0 0
    with p n neg radix v digits in
        n @ 1 > if
            p @ c@ '-' == if
                neg 1 !
            end
            p @ c@ '-' == p @ c@ '+' == or if
                p p @ 1 + ! n n @ 1 - !
            end
        end
        n @ 2 > p @ c@ '0' == and if
            p @ 1 + c@
            with c in
                c @ 'x' == if
                    radix 16 !
                end
                c @ 'b' == if
                    radix 2 !
                end
                c @ 'o' == if
                    radix 8 !
                end
            end
            radix @ 10 != if
                p p @ 2 + ! n n @ 2 - !
            end
        end
        n @ for
            p @ c@
            dup '_' == digits @ 0 > and if
                drop
            else
                digit-value dup radix @ < if
                    v v @ radix @ * rot + !
                    digits digits @ 1 + !
                else
                    drop 0 0 ret
                end
            end
            p p @ 1 + !
        end
        digits @ 0 == if
            0 0 ret
        end
        neg @ if
            0 v @ -
        else
            v @
        end
        1
    end
end

# c -- the byte of the escape \c (-1 when there is none)
word escape
    with c in
        c @ 'n' == if 10 ret end
        c @ 't' == if 9 ret end
        c @ 'r' == if 13 ret end
        c @ '0' == if 0 ret end
        c @ 'e' == if 27 ret end
        c @ '"' == if 34 ret end
        c @ '\\' == if 92 ret end
        -1
    end
end

# addr -- the code point of the UTF-8 character there
word utf8-value
    with p in
        p @ c@
        with c in
            c @ 0x80 < if
                c @ ret
            end
            c @ 0xe0 < if
                c @ 0x1f band 1
            else
                c @ 0xf0 < if
                    c @ 0x0f band 2
                else
                    c @ 0x07 band 3
                end
            end
            for
                6 shl p p @ 1 + ! p @ c@ 0x3f band bor
            end
        end
    end
end

# -- the value of the character literal
word char-value
    tok @ 1 + c@ '\\' != if
        tok @ 1 + utf8-value ret
    end
    tok @ 2 + c@
    with c in
        c @ 'x' == if
            tok @ 3 + c@ digit-value 16 * tok @ 4 + c@ digit-value + ret
        end
        c @ '\'' == if
            39 ret
        end
        c @ escape
        dup 0 < if
            "invalid escape" fail-tok
        end
    end
end

# byte --
word pool-byte
    pool-free @ swap c!
    pool-free pool-free @ 1 + !
end

# addr n --
word pool-append
    with a n in
        n @ for
            a @ n @ + r@ - c@ pool-byte
        end
    end
end

# -- addr n: the string literal's bytes, NUL after them
word decode-string
    pool-free @ tok @ 1 + tok-len @ 2 -
    with start p n in
        while n @ 0 > do
            p @ c@
            dup '\\' == if
                drop
                p p @ 1 + ! n n @ 1 - !
                p @ c@ escape
                dup 0 < if
                    "invalid escape" fail-tok
                end
            end
            pool-byte
            p p @ 1 + ! n n @ 1 - !
        end
        0 pool-byte
        start @ pool-free @ start @ - 1 -
    end
end

# ---- Tables ----------------------------------------------------------------

# name-addr name-len table count -- the last entry of that name, or -1
word find-in
    with a n table i in
        begin
            i i @ 1 - !
            i @ 0 < if
                -1 ret
            end
            i @ table @ entry dup @ swap 8 + @ a @ n @ s= if
                i @ ret
            end
        again
    end
end

word find-word tok @ tok-len @ dict nwords @ find-in end

word find-local
    tok @ tok-len @ locals nlocals @ find-in
    dup floor @ < if
        drop -1
    end
end

# -- entry: the token as a word
word add-word
    find-word -1 != if
        "already defined" fail-tok
    end
    nwords @ dict entry
    dup tok @ !
    dup 8 + tok-len @ !
    nwords nwords @ 1 + !
end

# The token as a word used before its definition.
word add-ref
    nrefs @ refs entry
    with e in
        e @ tok @ !
        e @ 8 + tok-len @ !
        e @ 16 + file @ !
        e @ 24 + tok-line @ !
    end
    nrefs nrefs @ 1 + !
end

# The words used and never defined: an error.
word check-refs
    nrefs @ for
        nrefs @ r@ - refs entry
        with e in
            e @ @ e @ 8 + @ dict nwords @ find-in
            dup -1 == if
                "unknown word" e @ @ e @ 8 + @ e @ 16 + @ e @ 24 + @ fail-at
            end
            dict entry 32 + @
            dup 1 == swap 5 == or if
                "used before its definition" e @ @ e @ 8 + @ e @ 16 + @ e @ 24 + @ fail-at
            end
        end
    end
end

# ---- Code ------------------------------------------------------------------

word new-label labels @ dup 1 + labels swap ! end

word put-label "L" type put-dec end

word def-label put-label ":" say end

word jump "    jmp " type put-label nl end

# A push of rax right before is taken back instead (rax holds the value).
word pop-rax
    on @ pushed @ == if
        unpush
    else
        "    mov rax, [r12]" say
        "    add r12, 8" say
    end
end

word push-rax
    push-at on @ !
    "    sub r12, 8" say
    "    mov [r12], rax" say
    pushed on @ !
end

# label --: pop, and to the label when it was 0
word branch
    pop-rax
    "    test rax, rax" say
    "    jz " type put-label nl
end

# c -- flag
word alnum?
    with c in
        c @ '0' >= c @ '9' <= and
        c @ 'a' >= c @ 'z' <= and or
        c @ 'A' >= c @ 'Z' <= and or
    end
end

# extra -- flag: the token can name a local or a const: a letter or _, then
# letters, digits, _ and the extra byte (any byte of a UTF-8 sequence
# counting as a letter)
word name?
    tok @ c@ dup alnum? swap '_' == or tok @ c@ 0x7f > or
    tok @ c@ digit-value 10 < not and
    swap
    with extra in
        tok-len @ for
            tok @ tok-len @ + r@ - c@
            with c in
                c @ alnum? c @ '_' == or c @ 0x7f > or c @ extra @ == or and
            end
        end
    end
end

# addr n --: a word's label, w_ and its name: letters and digits as they
# are, _ as __, any other byte as _ and its two hex digits
word put-name "w_" type put-mangled end

# addr n --: the name in a label
word put-mangled
    with a n in
        n @ for
            a @ n @ + r@ - c@
            with c in
                c @ alnum? if
                    c @ emit
                else
                    c @ '_' == if
                        "__" type
                    else
                        '_' emit c @ 4 shr hex-digit emit c @ 15 band hex-digit emit
                    end
                end
            end
        end
    end
end

# value --
word push-value
    "    mov rax, " type put-hex nl
    push-rax
end

word push-string
    decode-string
    with a n in
        nstrings @
        with k in
            begin
                k k @ 1 - !
                k @ 0 < if
                    break
                end
                k @ strings entry dup @ swap 8 + @ a @ n @ s= if
                    break
                end
            again
            k @ 0 < if
                nstrings @ strings entry
                dup a @ ! 8 + n @ !
                k nstrings @ !
                nstrings nstrings @ 1 + !
            end
            "    lea rax, [rel S" type k @ put-dec "]" say
            push-rax
        end
        n @ push-value
    end
end

# n --: leave n with frames
word unwind
    for
        "    mov r13, rbp" say
        "    mov rbp, [r13]" say
        "    add r13, 8" say
    end
end

# i --: the address of local i
word push-local
    locals entry
    with e in
        wdepth @ e @ 16 + @ -
        dup 0 == if
            drop
            "    lea rax, [rbp - " type
        else
            "    mov rax, rbp" say
            for
                "    mov rax, [rax]" say
            end
            "    lea rax, [rax - " type
        end
        e @ 24 + @ 1 + 8 * put-dec "]" say
        push-rax
    end
end

# addr end -- the end of the line at addr (its newline, or end)
word line-end
    with p e in
        while p @ e @ < if p @ c@ '\n' != else 0 end do
            p p @ 1 + !
        end
        p @
    end
end

# start end -- start' end': without the white space around
word trim
    with s e in
        while s @ e @ < if s @ c@ 33 < else 0 end do
            s s @ 1 + !
        end
        while e @ s @ > if e @ 1 - c@ 33 < else 0 end do
            e e @ 1 - !
        end
        s @ e @
    end
end

# start end -- flag (for a trimmed line)
word ret-line? over - "ret" s= end

word has-rsp?
    with s e in
        0
        while s @ 3 + e @ <= do
            s @ "rsp" drop 3 mem= or
            s s @ 1 + !
        end
    end
end

# start end -- flag: the line starts with a label
word label?
    with s e in
        while s @ e @ < if s @ c@ 32 > else 0 end do
            s @ c@ ':' == if
                1 ret
            end
            s s @ 1 + !
        end
        0
    end
end

# addr n -- flag: an :asm body copied where it is called, as l2c's: up to
# 8 lines of code, without labels, rsp, or a ret before its end
word inlinable?
    over + 0 0
    with p e count rets in
        while p @ e @ < do
            p @ e @ line-end
            with q in
                p @ q @ trim
                with s t in
                    t @ s @ > if
                        s @ t @ ret-line? if
                            rets rets @ 1 + !
                        else
                            rets @ 0 > if
                                0 ret
                            end
                            s @ t @ label? s @ t @ has-rsp? or if
                                0 ret
                            end
                            count count @ 1 + !
                            count @ 8 > if
                                0 ret
                            end
                        end
                    end
                end
                p q @ 1 + !
            end
        end
        1
    end
end

# p e -- s t next: the first line from p on that is not blank, trimmed,
# and where the line after it starts (s = t = next = e when there is none)
word code-line
    with p e in
        begin
            p @ e @ >= if
                e @ e @ e @ ret
            end
            p @ p @ e @ line-end
            with q in
                q @ trim
                over over < if
                    q @ e @ < if
                        q @ 1 +
                    else
                        e @
                    end
                    ret
                end
                drop drop
                p q @ 1 + !
            end
        again
    end
end

# addr n -- addr' n' flag: whether the body's first two lines pop the top
# into rax (addr' n': the rest of it, when they do)
word pops-first?
    over +
    with a e in
        a @ e @ code-line
        with s t q in
            s @ t @ over - "mov rax, [r12]" s= if
                q @ e @ code-line
                with s2 t2 q2 in
                    s2 @ t2 @ over - "add r12, 8" s= if
                        q2 @ e @ over - 1 ret
                    end
                end
            end
        end
        a @ e @ over - 0
    end
end

# The push just emitted taken back.
word unpush
    on push-at @ !
    pushed -1 !
end

# addr n --: the body's lines, but blank ones and ret
word inline-body
    on @ pushed @ == if
        pops-first? if
            unpush
        end
    end
    over +
    with p e in
        while p @ e @ < do
            p @ e @ line-end
            with q in
                p @ q @ trim
                over over < if
                    over over ret-line? not if
                        p @ q @ p @ - say
                    end
                end
                drop drop
                p q @ 1 + !
            end
        end
    end
end

# entry --: an inline word's body compiled here, where its definition is
# (the caller's locals and loops hidden from it)
word expand-inline
    with e in
        e @ 32 + @ 3 == if
            "recursive inline word" fail-tok
        end
        e @ 32 + 3 !
        cur @ src-end @ lineno @ file @ brk @ floor @ mfloor @
        with oc oe ol of ob ofl omf in
            mfloor mdepth @ !
            cur e @ 40 + @ !
            lineno e @ 48 + @ !
            file e @ 56 + @ !
            src-end file @ 32 + @ !
            brk -1 !
            floor nlocals @ !
            -1 block-body expect-end
            cur oc @ ! src-end oe @ ! lineno ol @ ! file of @ ! brk ob @ ! floor ofl @ ! mfloor omf @ !
        end
        e @ 32 + 2 !
    end
end

word call-word
    find-word
    dup -1 == if
        drop add-ref
    else
        dict entry
        with e in
            e @ 32 + @ 4 == if
                "recursive const" fail-tok
            end
            e @ 32 + @ 1 == if
                e @ 32 + 4 !
                tok e @ 40 + @ !
                tok-len e @ 48 + @ !
                compile-token
                e @ 32 + 1 !
                ret
            end
            e @ 32 + @ 5 == if
                e @ expand-macro ret
            end
            e @ 32 + @ 6 == if
                "a compile-time word is not taken" fail-tok
            end
            e @ 32 + @ 2 >= if
                e @ expand-inline ret
            end
            e @ 16 + @ 0 != if
                e @ 16 + @ e @ 24 + @ inline-body ret
            end
        end
    end
    "    call " type tok @ tok-len @ put-name nl
end

word word-pointer
    tok tok @ 1 + !
    tok-len tok-len @ 1 - !
    find-word
    dup -1 == if
        drop add-ref
    else
        dict entry 32 + @ 0 != if
            "a const or inline word has no address" fail-tok
        end
    end
    "    lea rax, [rel " type tok @ tok-len @ put-name "]" say
    push-rax
end

# ---- Blocks ----------------------------------------------------------------
#
# compile-body compiles tokens up to the one that ends them and gives which
# it was: 0 end, 1 else, 2 do, 3 again, 4 the file's end.

# ending wanted --
word expect
    != if
        tok-len @ 0 == if
            "unexpected end of file" fail
        end
        "unexpected" fail-tok
    end
end

word expect-end 0 expect end

# continue-label break-label ending --: a loop's body, break and continue
# going to the labels
word loop-body
    cont @ brk @ loop-depth @
    with c b ending oc ob od in
        cont c @ ! brk b @ ! loop-depth wdepth @ !
        -1 block-body ending @ expect
        cont oc @ ! brk ob @ ! loop-depth od @ !
    end
end

word compile-if
    new-label
    with no in
        no @ branch
        -1 block-body
        dup 1 == if
            drop
            new-label
            with done in
                done @ jump
                no @ def-label
                tok-line @ block-body expect-end
                done @ def-label
            end
        else
            expect-end
            no @ def-label
        end
    end
end

word compile-while
    new-label new-label
    with top done in
        top @ def-label
        -1 block-body 2 expect
        done @ branch
        top @ done @ 0 loop-body
        top @ jump
        done @ def-label
    end
end

# The count on the return stack, from N down to 1.
word compile-for
    new-label new-label new-label new-label
    with top next out done in
        pop-rax
        "    cmp rax, 0" say
        "    jle " type done @ put-label nl
        "    sub r13, 8" say
        "    mov [r13], rax" say
        top @ def-label
        next @ out @ 0 loop-body
        next @ def-label
        "    dec qword [r13]" say
        "    jg " type top @ put-label nl
        out @ def-label
        "    add r13, 8" say
        done @ def-label
    end
end

word compile-begin
    new-label new-label
    with top done in
        top @ def-label
        top @ done @ 3 loop-body
        top @ jump
        done @ def-label
    end
end

# label --: to a loop's label, leaving the with frames opened inside it
word loop-jump
    brk @ 0 < if
        "outside a loop" fail-tok
    end
    wdepth @ loop-depth @ - unwind
    jump
end

# The frame: the old rbp, then a cell for each name, the last name's
# taking the top of the stack.
word compile-with
    0
    with n in
        begin
            token
            tok-len @ 0 == if
                "with without in" fail
            end
            "in" tok= if
                break
            end
            '_' name? not if
                "invalid name" fail-tok
            end
            nlocals @ locals entry
            dup tok @ !
            dup 8 + tok-len @ !
            dup 16 + wdepth @ 1 + !
            24 + n @ !
            nlocals nlocals @ 1 + !
            n n @ 1 + !
        again
        n @ 0 == if
            "with without names" fail
        end
        "    sub r13, 8" say
        "    mov [r13], rbp" say
        "    mov rbp, r13" say
        "    sub r13, " type n @ 8 * put-dec nl
        n @ for
            pop-rax
            "    mov [rbp - " type r@ 8 * put-dec "], rax" say
        end
        wdepth wdepth @ 1 + !
        -1 block-body expect-end
        1 unwind
        wdepth wdepth @ 1 - !
        nlocals nlocals @ n @ - !
    end
end

word compile-token
    "if" tok= if
        tok-line @ chain-line @ == if
            chain-line -1 !
            compile-if
            chain-close 1 !
        else
            compile-if
        end
        ret
    end
    "while" tok= if compile-while ret end
    "for" tok= if compile-for ret end
    "begin" tok= if compile-begin ret end
    "with" tok= if compile-with ret end
    "break" tok= if brk @ loop-jump ret end
    "continue" tok= if cont @ loop-jump ret end
    "ret" tok= if
        wdepth @ unwind
        "    ret" say
        ret
    end
    "label" tok= if
        token "L" type wordno @ put-dec "_" type tok @ tok-len @ put-mangled ":" say
        ret
    end
    "goto" tok= if
        token "    jmp L" type wordno @ put-dec "_" type tok @ tok-len @ put-mangled nl
        ret
    end
    tok @ c@ '"' == if push-string ret end
    tok @ c@ '\'' == if char-value push-value ret end
    parse-number if push-value ret end
    drop
    find-local dup -1 != if push-local ret end
    drop
    tok @ c@ '&' == tok-len @ 1 > and if word-pointer ret end
    call-word
end

word compile-body
    begin
        token
        tok-len @ 0 == if 4 ret end
        "end" tok= if 0 ret end
        "else" tok= if 1 ret end
        "do" tok= if 2 ret end
        "again" tok= if 3 ret end
        compile-token
        chain-close @ if
            chain-close 0 !
            0 ret
        end
    again
end

# line -- ending: a block's body; an if on the line given (an else's)
# continues the else's chain, and the end of that if ends the block too
word block-body
    chain-line @
    with line old in
        chain-line line @ !
        compile-body
        chain-line old @ !
    end
end

# ---- Macros ----------------------------------------------------------------
#
# A macro whose body is a quotation it emits: a call reads one token or
# quotation for each parameter, and the quotation's text, $NAME standing
# for the argument of that parameter, is read next.  The other macros'
# bodies are compile-time code: they are skipped, and a use of one is an
# error.

# value --
word pool-cell
    pool-free @ swap !
    pool-free pool-free @ 8 + !
end

word compile-macro
    token
    tok-len @ 0 == if
        "macro without a name" fail
    end
    add-word
    pool-free @ 0
    with e params count in
        0 pool-cell
        token
        "(" tok= if
            begin
                token
                tok-len @ 0 == if
                    "unterminated parameters" fail
                end
                ")" tok= if
                    break
                end
                tok @ pool-cell tok-len @ pool-cell
                count count @ 1 + !
            again
            token
        end
        params @ count @ !
        e @ 56 + params @ !
        e @ 32 + 6 !
        tok @ c@ '`' == if
            e @ 40 + tok @ 1 + !
            e @ 48 + tok-len @ 2 - !
            token
            "emit" tok= if
                token
                ";" tok= if
                    e @ 32 + 5 !
                    ret
                end
            end
        end
        while ";" tok= not do
            tok-len @ 0 == if
                "unterminated macro" fail
            end
            token
        end
    end
end

# c -- flag: a byte of a parameter's name
word name-byte?
    with c in
        c @ alnum? c @ '_' == or c @ 0x7f > or
    end
end

# addr n params args --: the argument of the parameter named
word put-argument
    with a n params args in
        params @ @ for
            params @ @ r@ -
            with i in
                params @ 8 + i @ 16 * + dup @ swap 8 + @ a @ n @ s= if
                    args @ i @ 16 * + dup @ swap 8 + @ pool-append
                    ret
                end
            end
        end
        "unknown macro parameter" a @ n @ file @ tok-line @ fail-at
    end
end

# entry --
word expand-macro
    with e in
        e @ 56 + @ pool-free @
        with params args in
            params @ @ for
                token
                tok-len @ 0 == if
                    "missing macro argument" fail
                end
                tok @ c@ '`' == if
                    tok @ 1 + pool-cell tok-len @ 2 - pool-cell
                else
                    tok @ pool-cell tok-len @ pool-cell
                end
            end
            e @ 40 + @ e @ 48 + @ pool-free @
            with p n start in
                while n @ 0 > do
                    p @ c@
                    with c in
                        c @ '\\' == n @ 1 > and if
                            p @ 1 + c@
                            dup '`' == over '$' == or swap '\\' == or if
                                p p @ 1 + ! n n @ 1 - !
                            end
                            p @ c@ pool-byte
                            p p @ 1 + ! n n @ 1 - !
                        else
                            c @ '$' == if
                                p p @ 1 + ! n n @ 1 - !
                                p @ 0
                                with s len in
                                    while n @ 0 > if p @ c@ name-byte? else 0 end do
                                        p p @ 1 + ! n n @ 1 - ! len len @ 1 + !
                                    end
                                    len @ 0 == if
                                        "$( ) in a macro is not taken" fail-tok
                                    end
                                    s @ len @ params @ args @ put-argument
                                end
                            else
                                c @ pool-byte
                                p p @ 1 + ! n n @ 1 - !
                            end
                        end
                    end
                end
                start @ pool-free @ push-input
            end
        end
    end
end

# ---- Definitions and files -------------------------------------------------

word compile-word
    token
    tok-len @ 0 == if
        "word without a name" fail
    end
    wordno nwords @ !
    last-on on @ !
    last-nrefs nrefs @ !
    add-word last-entry swap !
    tok @ tok-len @ put-name ":" say
    # (main by its own name too, for an :asm _start that calls it)
    "main" tok= if
        "main:" say
    end
    wdepth 0 ! brk -1 ! floor 0 !
    -1 block-body expect-end
    "    ret" say
end

word compile-const
    token
    tok-len @ 0 == if
        "const without a name" fail
    end
    '.' name? not if
        "invalid const name" fail-tok
    end
    add-word
    token
    tok-len @ 0 == if
        "const without a value" fail
    end
    with e in
        e @ 32 + 1 !
        e @ 40 + tok @ !
        e @ 48 + tok-len @ !
    end
end

# The body is compiled here as a word's, for the calls before its
# definition (l2c finds the words after the whole program is read); each
# call after it compiles the body again.
word compile-inline
    token
    tok-len @ 0 == if
        "word without a name" fail
    end
    wordno nwords @ !
    add-word
    with e in
        e @ 32 + 2 !
        e @ 40 + cur @ !
        e @ 48 + lineno @ !
        e @ 56 + file @ !
        e @ @ e @ 8 + @ put-name ":" say
        wdepth 0 ! brk -1 ! floor 0 !
        -1 block-body expect-end
        "    ret" say
    end
end

word compile-asm
    token add-word
    "_start" tok= if
        own-start 1 !
        "global _start" say
        "_start:" say
    end
    tok @ tok-len @ put-name ":" say
    token
    "(" tok= if
        while ")" tok= not do
            tok-len @ 0 == if
                "unterminated effects" fail
            end
            token
        end
        token
    end
    "{" tok= not if
        "expected {" fail-tok
    end
    cur @
    while more if peek '}' != else 0 end do
        adv
    end
    more not if
        "unterminated :asm body" fail
    end
    cur @ over -
    over over say
    with e a n in
        force-inline @ a @ n @ inlinable? or if
            e @ 16 + a @ !
            e @ 24 + n @ !
        end
    end
    adv
    token ";" tok= not if
        "expected ;" fail-tok
    end
    "    ret" say
end

# fd -- flag: the file was read before (the same device and inode)
word imported?
    statbuf sys-fstat drop
    0
    nfiles @ for
        nfiles @ r@ - files entry
        with e in
            e @ 16 + @ statbuf @ == e @ 24 + @ statbuf 8 + @ == and or
        end
    end
end

# path-addr path-len --: the length of the directory part, with its /
word dir-length
    with a n in
        n @
        begin
            dup 0 == if
                break
            end
            dup 1 - a @ + c@ '/' == if
                break
            end
            1 -
        again
    end
end

# addr n -- addr' n: a copy with a NUL after it
word c-string
    pool-free @
    with a n start in
        a @ n @ pool-append 0 pool-byte
        start @ n @
    end
end

# prefix-addr prefix-len -- path-addr path-len fd: the prefix and the
# token, opened (fd < 0 when it cannot be)
word open-at
    pool-free @
    with a n start in
        a @ n @ pool-append
        tok @ tok-len @ pool-append 0 pool-byte
        start @ pool-free @ start @ - 1 -
        over 0 0 sys-open
    end
end

# The file is looked for next to the importing file, then as the path
# says, then in stdlib/ (as l2c looks, but for -I and its own directory).
word compile-import
    token
    tok-len @ 0 == if
        "import without a path" fail
    end
    file @ @ file @ @ file @ 8 + @ dir-length open-at
    dup 0 < if
        drop drop drop "" open-at
    end
    dup 0 < if
        drop drop drop "stdlib/" open-at
    end
    dup 0 < if
        "cannot open" fail-tok
    end
    with a n fd in
        begin
            fd @ imported? if
                fd @ sys-close drop
            else
                a @ n @ fd @ compile-file
            end
            break
        again
    end
end

word compile-top
    begin
        token
        tok-len @ 0 == if
            break
        end
        "word" tok= if
            compile-word continue
        end
        ":asm" tok= if
            compile-asm continue
        end
        "import" tok= if
            compile-import continue
        end
        "const" tok= if
            compile-const continue
        end
        "immediate" tok= "compile-only" tok= or if
            last-entry @ 0 != if
                on last-on @ !
                nrefs last-nrefs @ !
                pushed -1 !
                last-entry @ 32 + 6 !
            end
            continue
        end
        last-entry 0 !
        "macro" tok= if
            compile-macro continue
        end
        "inline" tok= if
            token
            ":asm" tok= if
                force-inline 1 !
                compile-asm
                force-inline 0 !
                continue
            end
            "word" tok= not if
                "expected word or :asm after inline" fail-tok
            end
            compile-inline continue
        end
        "noinline" tok= "preserve" tok= or "runtime-only" tok= or "runtime" tok= or if
            continue
        end
        "priority" tok= if
            token continue
        end
        find-word dup -1 != if
            dict entry
            dup 32 + @ 5 == if
                expand-macro continue
            end
        end
        drop
        "expected a definition" fail-tok
    again
end

# path-addr path-len fd --: the file's text read and compiled
word compile-file
    with a n fd in
        fd @ statbuf sys-fstat drop
        nfiles @ files entry
        dup a @ !
        dup 8 + n @ !
        dup 16 + statbuf @ !
        dup 24 + statbuf 8 + @ !
        nfiles nfiles @ 1 + !
        src-free @
        with rec start in
            begin
                fd @ src-free @ 1048576 sys-read
                dup 0 > if
                    src-free @ + src-free swap !
                else
                    0 < if
                        "cannot read" a @ n @ rec @ 0 fail-at
                    end
                    break
                end
            again
            fd @ sys-close drop
            rec @ 32 + src-free @ !
            cur @ src-end @ lineno @ file @ mfloor @
            with oc oe ol of omf in
                cur start @ ! src-end src-free @ ! lineno 1 ! file rec @ ! mfloor mdepth @ !
                compile-top
                cur oc @ ! src-end oe @ ! lineno ol @ ! file of @ ! mfloor omf @ !
            end
        end
    end
end

# The built-in syscall: [*, args ... , count | number] -> [* | result]
word put-syscall
    "w_syscall:" say
    "    mov rax, [r12]" say
    "    mov rcx, [r12 + 8]" say
    "    add r12, 16" say
    "    cmp rcx, 6" say
    "    jle .args" say
    "    mov rcx, 6" say
    ".args:" say
    "    cmp rcx, 6" say
    "    jl .a5" say
    "    mov r9, [r12]" say
    "    add r12, 8" say
    ".a5:" say
    "    cmp rcx, 5" say
    "    jl .a4" say
    "    mov r8, [r12]" say
    "    add r12, 8" say
    ".a4:" say
    "    cmp rcx, 4" say
    "    jl .a3" say
    "    mov r10, [r12]" say
    "    add r12, 8" say
    ".a3:" say
    "    cmp rcx, 3" say
    "    jl .a2" say
    "    mov rdx, [r12]" say
    "    add r12, 8" say
    ".a2:" say
    "    cmp rcx, 2" say
    "    jl .a1" say
    "    mov rsi, [r12]" say
    "    add r12, 8" say
    ".a1:" say
    "    cmp rcx, 1" say
    "    jl .call" say
    "    mov rdi, [r12]" say
    "    add r12, 8" say
    ".call:" say
    "    syscall" say
    "    sub r12, 8" say
    "    mov [r12], rax" say
    "    ret" say
end

# The default start: argc and argv kept, the stacks set, main called, the
# value it leaves the exit code.
word put-start
    "global _start" say
    "_start:" say
    "    mov rdi, [rsp]" say
    "    lea rsi, [rsp + 8]" say
    "    mov [rel sys_argc], rdi" say
    "    mov [rel sys_argv], rsi" say
    "    lea r12, [rel dstack_top]" say
    "    lea r13, [rel rstack_top]" say
    "    call w_main" say
    "    xor edi, edi" say
    "    lea rcx, [rel dstack_top]" say
    "    cmp r12, rcx" say
    "    je .exit" say
    "    mov rdi, [r12]" say
    ".exit:" say
    "    mov eax, 60" say
    "    syscall" say
end

# After the program's words: syscall, the start (unless the program has its
# own), the strings, and the stacks and buffers l2c's runtime has.
word epilogue
    put-syscall
    own-start @ not if
        put-start
    end
    "section .data" say
    nstrings @ for
        nstrings @ r@ -
        with k in
            "S" type k @ put-dec ": db " type
            k @ strings entry dup @ swap 8 + @
            with a n in
                n @ for
                    a @ n @ + r@ - c@ put-dec "," type
                end
            end
            "0" say
        end
    end
    "section .bss" say
    "dstack: resb 8388608" say
    "dstack_top:" say
    "rstack: resb 8388608" say
    "rstack_top:" say
    "global print_buf" say
    "global print_buf_end" say
    "global persistent" say
    "print_buf: resb 128" say
    "print_buf_end:" say
    "align 16" say
    "persistent: resb 64" say
    "global list_capture_sp" say
    "global list_capture_tmp" say
    "global list_capture_stack" say
    "align 16" say
    "list_capture_sp: resq 1" say
    "list_capture_tmp: resq 1" say
    "list_capture_stack: resq 1024" say
end

word main
    heap-init
    obuf code !
    src-free srcbuf !
    pool-free pool !
    brk -1 !
    "syscall" tok-len swap ! tok swap !
    add-word drop
    # (first: an :asm body may name them extern, which nasm takes only
    # after their definition)
    "global sys_argc" say
    "global sys_argv" say
    "section .data" say
    "sys_argc: dq 0" say
    "sys_argv: dq 0" say
    "section .text" say
    argc 1 > if
        argv 8 + @ dup strlen
        with a n in
            a @ 0 0 sys-open
            dup 0 < if
                "cannot open the input" die
            end
            a @ n @ rot compile-file
        end
    else
        "<stdin>" 0 compile-file
    end
    check-refs
    "main" tok-len swap ! tok swap !
    find-word -1 == if
        "no main" die
    end
    epilogue
    1 code on @ write-all
    0
end
