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
#   if ... else ... end         one end per if; an else-if chain on one
#                               line is not taken
#   while ... do ... end, N for ... end (r@ the count, N down to 1),
#   begin ... again, break, continue, ret
#   with A B ... in ... end     locals: a name pushes its cell's address
#   &NAME                       the address of a word (for call)
#   42 -7 0xff 0b101 0o17 1_000 integers
#   'a' '\n' '\x41'             characters
#   "text\n"                    strings: their address, then their length
#   # ...                       comments
#
# There is no standard library: a program defines its primitives as :asm
# words (prims.sl has the stdlib's basic ones).  `main` runs first; the
# value it leaves on the stack, if any, is the exit code.  The code keeps
# l2c's conventions: the data stack in r12, the return stack in r13, a
# with block's frame on the return stack and in rbp, and sys_argc and
# sys_argv set before main.  A small :asm word defined before a call is
# copied there (as l2c does: up to 8 lines, no labels, no rsp), and a push
# of a value followed by a pop of it is left out.

import prims.sl

# ---- Memory ----------------------------------------------------------------
#
# 512 MiB at a fixed address, given pages as they are used.

word base 0x20000000 end

# n -- address of the nth MiB
word mib 1048576 * base + end

word heap-init
    base 512 mib base - 3 0x104022 -1 0 sys-mmap
    base != if
        2 "l2s: cannot map memory\n" sys-write drop
        1 exit
    end
end

# Variables: n -- the address of the nth.
word var 8 * base + end

word cur 0 var end          # the next byte of the source
word src-end 1 var end      # the end of the current file's text
word lineno 2 var end       # the line cur is on
word file 3 var end         # the current file's entry
word tok 4 var end          # the token: its address and length
word tok-len 5 var end
word tok-line 6 var end
word labels 7 var end       # labels made so far
word nwords 8 var end       # the counts of the tables' entries
word nrefs 9 var end
word nlocals 10 var end
word nstrings 11 var end
word nfiles 12 var end
word wdepth 13 var end      # the with frames open in the word
word brk 14 var end         # the innermost loop's labels (-1: none)
word cont 15 var end
word loop-depth 16 var end  # wdepth at the innermost loop
word src-free 17 var end    # where the next file's text goes
word pool-free 18 var end   # where the next string's bytes go
word obuf 19 var end        # the output: its buffer and length
word on 20 var end
word pushed 21 var end      # the output's length after the last push
word push-at 22 var end     # and before it

# Tables of 32-byte entries.
word dict 1 mib end         # name, length, and an :asm body to copy
                            # where it is called: address, length
word refs 2 mib end         # name, length, file, line: a word used before
                            # its definition
word locals 3 mib end       # name, length, depth, slot
word strings 4 mib end      # address, length
word files 5 mib end        # path, length, device, inode
word pool 8 mib end         # strings' bytes and paths
word srcbuf 64 mib end      # the files' text
word code 192 mib end       # the output
word errbuf 448 mib end     # an error message
word statbuf 449 mib end    # a file's stat

# i table -- the address of entry i
word entry swap 32 * + end

# ---- Output ----------------------------------------------------------------

word emit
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

word more cur @ src-end @ < end

word peek cur @ c@ end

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
word token
    skip
    tok cur @ !
    tok-line lineno @ !
    more if
        peek '"' == peek '\'' == or if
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

word find-local tok @ tok-len @ locals nlocals @ find-in end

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
            e @ @ e @ 8 + @ dict nwords @ find-in -1 == if
                "unknown word" e @ @ e @ 8 + @ e @ 16 + @ e @ 24 + @ fail-at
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

# -- flag: the token can name a local: a letter or _, then letters, digits
# and _ (any byte of a UTF-8 sequence counting as a letter)
word name?
    tok @ c@ dup alnum? swap '_' == or tok @ c@ 0x7f > or
    tok @ c@ digit-value 10 < not and
    tok-len @ for
        tok @ tok-len @ + r@ - c@
        with c in
            c @ alnum? c @ '_' == or c @ 0x7f > or and
        end
    end
end

# addr n --: a word's label, w_ and its name: letters and digits as they
# are, _ as __, any other byte as _ and its two hex digits
word put-name
    "w_" type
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

word call-word
    find-word
    dup -1 == if
        drop add-ref
    else
        dict entry 16 +
        dup @ 0 != if
            dup @ swap 8 + @ inline-body ret
        end
        drop
    end
    "    call " type tok @ tok-len @ put-name nl
end

word word-pointer
    tok tok @ 1 + !
    tok-len tok-len @ 1 - !
    find-word -1 == if
        add-ref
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
        compile-body ending @ expect
        cont oc @ ! brk ob @ ! loop-depth od @ !
    end
end

word compile-if
    new-label
    with no in
        no @ branch
        compile-body
        dup 1 == if
            drop
            new-label
            with done in
                done @ jump
                no @ def-label
                compile-body expect-end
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
        compile-body 2 expect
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
            name? not if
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
        compile-body expect-end
        1 unwind
        wdepth wdepth @ 1 - !
        nlocals nlocals @ n @ - !
    end
end

word compile-token
    "if" tok= if compile-if ret end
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
    again
end

# ---- Definitions and files -------------------------------------------------

word compile-word
    token
    tok-len @ 0 == if
        "word without a name" fail
    end
    add-word drop
    tok @ tok-len @ put-name ":" say
    wdepth 0 ! brk -1 !
    compile-body expect-end
    "    ret" say
end

word compile-asm
    token add-word
    tok @ tok-len @ put-name ":" say
    token "{" tok= not if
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
        a @ n @ inlinable? if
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

word compile-import
    token
    tok-len @ 0 == if
        "import without a path" fail
    end
    pool-free @
    with start in
        file @ @ file @ @ file @ 8 + @ dir-length pool-append
        tok @ tok-len @ pool-append 0 pool-byte
        start @ pool-free @ start @ - 1 -
    end
    with a n in
        a @ 0 0 sys-open
        dup 0 < if
            drop
            tok @ tok-len @ c-string n swap ! a swap !
            a @ 0 0 sys-open
            dup 0 < if
                "cannot open" fail-tok
            end
        end
        with fd in
            fd @ imported? if
                fd @ sys-close drop
            else
                a @ n @ fd @ compile-file
            end
        end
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
        "expected word, :asm or import" fail-tok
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
            cur @ src-end @ lineno @ file @
            with oc oe ol of in
                cur start @ ! src-end src-free @ ! lineno 1 ! file rec @ !
                compile-top
                cur oc @ ! src-end oe @ ! lineno ol @ ! file of @ !
            end
        end
    end
end

# The program's start: argc and argv kept, the stacks set, main called, the
# value it leaves the exit code.  Then the strings, and the stacks.
word epilogue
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
    "section .data" say
    "sys_argc: dq 0" say
    "sys_argv: dq 0" say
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
end

word main
    heap-init
    obuf code !
    src-free srcbuf !
    pool-free pool !
    brk -1 !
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
