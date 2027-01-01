# Of l2s.sl, the compiler, which imports this file in its place: running machine code,
# memory, output, errors.

# ---- Running machine code ---------------------------------------------------------

# The machine code at code run with sp as its data stack
# (r12) and rp as its return stack (r13); the data stack it leaves.
[*, code:any, sp:any | rp:any] -> [* | sp:any]
:asm native-run {
    mov rax, [r12]
    mov rdx, [r12 + 8]
    mov rcx, [r12 + 16]
    add r12, 24
    push r12
    push r13
    push r14
    push r15
    push rbp
    push rbx
    mov r12, rdx
    mov r13, rax
    call rcx
    mov rax, r12
    pop rbx
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    sub r12, 8
    mov [r12], rax
} ;

# A fault's handler (SIGSEGV, SIGBUS): the word in fault-word runs, on
# the signal's stack (it does not return)
[*] -> [*]
:asm fault-entry {
    and rsp, -16
    mov rax, [rsi + 16]
    mov [rel v_fault_addr], rax
    mov rax, [rel v_fault_word]
    call rax
} ;

# SIGPROF's handler (--ct-time-limit), each 0.1 s of l2s's CPU time: one
# tick more when compile-time code runs (ct-calls above ct-tbase); at the
# limit's ticks (ct-tmax), the word in v_prof_word runs, on the
# signal's stack (it does not return); else back to the code it stopped.
[*] -> [*]
:asm prof-entry {
    mov rax, [rel v_ct_calls]
    cmp rax, [rel v_ct_tbase]
    jle .out
    mov rax, [rel v_ct_tticks]
    inc rax
    mov [rel v_ct_tticks], rax
    cmp rax, [rel v_ct_tmax]
    jl .out
    and rsp, -16
    mov rax, [rel v_prof_word]
    call rax
.out:
} ;

# Where prof-entry returns to: the code the signal stopped (rt_sigreturn).
[*] -> [*]
:asm prof-restorer {
    mov eax, 15
    syscall
} ;


compile-time vars-start
# (not of a session: a finished context's mapping, for the next of any, 0:
# none; see ct-native-stub)
global ctx-spare

global l2s-globals

# ---- Memory ----------------------------------------------------------------
#
# l2s's tables and buffers are one region of 0x39f800000 bytes, at the
# address the kernel gives it (kept in l2s-base: 0x20000000 asked for, free
# in l2s and in the helper calling C functions, which maps the region at
# the same address and has its libraries high), given pages as they are
# used.  Each table has a slot of its own there (8 times what it once had,
# 64 MiB at least; `table` declares it), its word the slot's address (set by tables-place); the
# slot's next to last page is a guard, so that a table that fills its slot stops
# l2s with its name (on-fault) rather than writing over the next one.  After
# the tables, at 0x34f800000: the code compile-time :asm words run, then
# their data.  After it, at 0x39f800000, 16 GiB: the memory compile-time
# code maps (an anonymous private mmap, served from there: see cth-mmap),
# which C functions the helper runs see too.  l2s's variables are in its
# own bss (see l2s_vars.sl).

# the region's address (a cell of l2s's own, not in it)
var l2s-base

# where the last fault was (fault-entry's)
var fault-addr

# The argument count argc gives.
[* | n:int] -> [*]
:asm set-argc {
    extern sys_argc
    mov rax, [r12]
    add r12, 8
    mov [rel sys_argc], rax
} ;

# Only the first n arguments kept: they move up in place, to where argv's
# end stays, as the environment (envp) is found after it.
[* | n:int] -> [*]
:asm keep-args {
    extern sys_argc
    extern sys_argv
    mov rax, [r12]
    add r12, 8
    mov rcx, [rel sys_argc]
    mov [rel sys_argc], rax
    sub rcx, rax
    mov rdx, [rel sys_argv]
    lea r8, [rdx + rcx*8]
    mov [rel sys_argv], r8
.move:
    dec rax
    js .done
    mov r9, [rdx + rax*8]
    mov [r8 + rax*8], r9
    jmp .move
.done:
} ;

# An option that takes the next argument as its value.
[*, addr:ptr | n:int] -> [* | bool]
word value-option-c? option_takes OPT_VALUE == end

# Whether the text is a number (digits, a - before them allowed).
[*, addr:ptr | n:int] -> [* | bool]
word num-text?
    let a n in
        n 0 > if a u8@ '-' == if 1 a+! -1 n+! end end
        n 0 > n for a n r@ - + u8@ is? ['0'..'9'] and end
    end
end

sized_global ca-name 64

# The commented-out argument takes next (a C string) as the value it would
# take without its /: "-/o FILE", "--/temp-dir DIR"; an optional value
# (--dump-cfg, --macro-profile, --ct-profile) as the option reads it.
[*, addr:ptr, n:int | next:ptr] -> [* | bool]
word comment-takes-value?
    let a n nx in
        a n arg_commented? not if 0 ret end
        # (without its /)
        n 64 > if 0 ret end
        a 1 + u8@ '/' == if 1 else 2 end
        let d in
            ca-name a d memcpy 2drop
            ca-name d + a d + 1 + n d - 1 - memcpy 2drop
            ca-name n 1 - nx dup strlen option_takes_next?
        end
    end
end

# The arguments before `--` without those commented out (a / after their
# dashes: --/help is not --help) and the values they would take, in place.
[*] -> [*]
word drop-commented-args
    1 1
    let o i in
        while i argc < do
            argv i 8 * + @ dup strlen
            let a n in
                a n "--" s= if
                    # (the program's arguments as they are)
                    while i argc < do
                        argv o 8 * + argv i 8 * + @ ! 1 o+! 1 i+!
                    end
                elif a n arg_commented? if
                    i 1 + argc < if
                        a n argv i 1 + 8 * + @ comment-takes-value? if 1 i+! end
                    end
                    1 i+!
                else
                    # (an option's value as it is: --ct-argv --/x gives main "--/x")
                    i 1 + argc < and-if a n value-option-c? end if
                        argv o 8 * + a ! 1 o+! 1 i+!
                    end
                    argv o 8 * + argv i 8 * + @ ! 1 o+! 1 i+!
                end
            end
        end
        o keep-args
    end
end

# What mem-move reads: the region, the memfd it goes to, and PAGEMAP_SCAN's
# request (struct pm_scan_arg) with the runs of pages it found.
struct MemMove
    field base ptr
    field fd int
    field pagemap int
    field size int
    field flags int
    field start ptr
    field end ptr
    field walk_end ptr
    field vec ptr
    field vec_len int
    field max_pages int
    field inverted int
    field mask int
    field anyof int
    field returned int
    field runs 8 12288      # (start, end, what they are), 4096 of them
end

# The region's pages in use written to the memfd, then the memfd mapped
# in the region's place (0: nothing done, the memfd cannot take them; 2: it
# could not be mapped).  In one piece of assembly that writes no memory of
# the region: the stacks of what runs may be there.  (The offsets are
# MemMove's.)
[* | m:MemMove:rdi] -> [* | ok:bool:rax]
:asm mem-move {
    push rbx
    push rbp
    push r14
    push r15
    mov rbx, rdi
.scan:
    mov eax, 16                 ; ioctl(pagemap, PAGEMAP_SCAN, &size)
    mov rdi, [rbx + 16]
    mov esi, 0xC0606610
    lea rdx, [rbx + 24]
    syscall
    test rax, rax
    js .no
    mov r14, rax
    lea r15, [rbx + 120]
.run:
    test r14, r14
    jz .scanned
    mov rbp, [r15]
.write:
    mov rdx, [r15 + 8]
    sub rdx, rbp
    jbe .written
    mov eax, 18                 ; pwrite64
    mov rdi, [rbx + 8]
    mov rsi, rbp
    mov r10, rbp
    sub r10, [rbx]
    syscall
    test rax, rax
    jle .no
    add rbp, rax
    jmp .write
.written:
    add r15, 24
    dec r14
    jmp .run
.scanned:
    mov rax, [rbx + 56]         ; (as far as the runs had room for)
    cmp rax, [rbx + 48]
    jae .map
    cmp rax, [rbx + 40]
    jbe .no
    mov [rbx + 40], rax
    jmp .scan
.map:
    xor ebp, ebp                ; (four views, one after the other: see heap-init)
    xor r9d, r9d
    mov r14, 0x34f800000
    mov edx, 3
.view:
    mov eax, 9                  ; mmap(MAP_SHARED | MAP_FIXED)
    mov rdi, [rbx]
    add rdi, r9
    mov rsi, r14
    mov r10d, 0x11
    mov r8, [rbx + 8]
    syscall
    test rax, rax
    js .lost
    inc ebp
    mov edx, 3
    cmp ebp, 2
    je .data
    ja .heap
    mov r9, 0x34f800000
    mov r14d, 0x10000000
    mov edx, 7
    jmp .view
.data:
    mov r9, 0x35f800000
    mov r14d, 0x40000000
    jmp .view
.heap:
    cmp ebp, 3
    ja .done
    mov r9, 0x39f800000
    mov r14, 0x400000000
    jmp .view
.done:
    mov eax, 1
    jmp .out
.lost:
    mov eax, 2
    jmp .out
.no:
    xor eax, eax
.out:
    pop r15
    pop r14
    pop rbp
    pop rbx
}
;

# The memfd made as large as the region.  Not tried over the limit for files
# (ulimit -f): the kernel would end the process (SIGXFSZ).
[* | fd:int] -> [* | ok:bool]
word mem-sized?
    0 4096 3 0x22 -1 0 syscall.mmap
    dup 0 < if 2drop 0 ret end
    let fd lim in
        1 lim syscall.getrlimit drop                    # RLIMIT_FSIZE
        lim @ dup 0 < swap 0x79f800000 >= or            # (-1: none)
        lim 4096 syscall.munmap drop
        and-if fd 0x79f800000 syscall.ftruncate 0 == end
    end
end

# The region, private so far (mem-fd -2: pages of its own cost less than a
# memfd's, and large tables have large ones), shared through a memfd: for
# the helper calling C functions at compile time, and before compile-time
# code maps memory or starts a thread.
[*] -> [*]
word mem-share
    mem-fd @ -2 != if ret end
    pi-form @ pi-shared!
    pi-touch
    mem-fd -1 !
    0 MemMove.size 3 0x22 -1 0 syscall.mmap
    dup 0 < if drop ret end
    "l2s\0" drop 1 syscall.memfd_create
    mem-pagemap
    let m:MemMove fd pm in
        fd 0 >= pm 0 >= and and-if fd mem-sized? end if
            l2s-base @ m.base! fd m.fd! pm m.pagemap!
            96 m.size! l2s-base @ m.start! l2s-base @ 0x79f800000 + m.end!
            m MemMove.runs.offset + m.vec! 4096 m.vec_len!
            # (PAGE_IS_PRESENT and PAGE_IS_SWAPPED)
            0x18 m.anyof! 0x18 m.returned!
            m mem-move
            dup 2 == if 2 "l2s: cannot map memory\n" syscall.write drop 1 exit end
            if mem-fd fd ! tables-guard end
        end
        pm 0 >= if pm syscall.close drop end
        fd 0 >= mem-fd @ 0 < and if fd syscall.close drop end
        m MemMove.size syscall.munmap drop
    end
end

# This process's page map (below 0: none).
[*] -> [* | fd:int]
word mem-pagemap "/proc/self/pagemap\0" drop 0x80000 0 syscall.open end

# mem-share can find the pages in use: the kernel has PAGEMAP_SCAN (Linux
# 6.7) and /proc is there.
[*] -> [* | bool]
word mem-shareable?
    mem-pagemap
    dup 0 < if drop 0 ret end
    14 8 * alloc
    let pm q in
        q 112 0 fill-bytes
        q 96 ! q 16 + 0x400000 ! q 24 + 0x401000 ! q 80 + 0x18 !
        pm 0xC0606610 q syscall.ioctl 0 >=
        q 112 free
        pm syscall.close drop
    end
end

[*] -> [*]
word heap-init
    # (private when it can be shared later: see mem-share; else shared
    # through a memfd, for the helper calling C functions at compile time;
    # private when it cannot be)
    # (--repl: private, each input's process a copy of the prompt's)
    0
    argc for argv argc r@ - 8 * + @ dup strlen "--repl" s= or end
    dup if 0 else mem-shareable? end
    dup if -1 else argv @ 1 syscall.memfd_create end
    let repl later fd in
        fd 0 >= repl and if fd syscall.close drop -1 fd! end
        fd 0 >= if
            fd mem-sized? not if fd syscall.close drop -1 fd! end
        end
        # (reserved, nothing usable in it yet)
        0x20000000 0x79f800000 0 0x4022 -1 0 syscall.mmap
        dup 0 < if
            2 "l2s: cannot map memory\n" syscall.write drop
            1 exit
        end
        let r in
            l2s-base r !
            tables-place
            bk-mask 2047 !
            0
            fd 0 >= if
                # (the memfd's views, in place of the reservation)
                r 0x34f800000 3 0x11 fd 0 syscall.mmap r ==
                r 0x34f800000 + 0x10000000 7 0x11 fd 0x34f800000 syscall.mmap r 0x34f800000 + == and
                r 0x35f800000 + 0x40000000 3 0x11 fd 0x35f800000 syscall.mmap r 0x35f800000 + == and
                r 0x39f800000 + 0x400000000 3 0x11 fd 0x39f800000 syscall.mmap r 0x39f800000 + == and
                if mem-fd fd ! drop 1 else fd syscall.close drop end
            end
            not if
                r 0x34f800000 3 0x4032 -1 0 syscall.mmap r ==
                r 0x34f800000 + 0x10000000 7 0x4032 -1 0 syscall.mmap r 0x34f800000 + == and
                r 0x35f800000 + 0x40000000 3 0x4032 -1 0 syscall.mmap r 0x35f800000 + == and
                not if
                    2 "l2s: cannot map memory\n" syscall.write drop
                    1 exit
                end
                mem-fd later if -2 else -1 end !
                later if tables-huge end
            end
            tables-guard
        end
        # (an image keeps them, not the native stack)
        repl if argc argc argv argv argc 1 + 8 * + im-args im-set-args end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm heap-start { lea rax, [rel hma_static_region] } ;

# The pages of the tables every program that imports the standard library
# fills, given at once (half the cost of a fault for each).
[*] -> [*]
word tables-warm
    mem-fd @ -2 != if ret end
    # (the static heap, and the cells after it)
    heap-start -4096 band 0x100000 23 syscall.madvise drop
    srcbuf 184320 23 syscall.madvise drop
    ct-heap 184320 23 syscall.madvise drop
    dict -4096 band 180224 23 syscall.madvise drop
    lw-tab 90112 23 syscall.madvise drop
    fx-tab 90112 23 syscall.madvise drop
    taints 81920 23 syscall.madvise drop
    irecs 69632 23 syscall.madvise drop
end

# The tables a big program fills in large pages past their first 4 MiB
# (a page costs as much as ten small ones, of its 512).
[*] -> [*]
word tables-huge
    ct-heap 0x400000 + 0x7f800000 14 syscall.madvise drop
    code 0x400000 + 0x7f800000 14 syscall.madvise drop
    srcbuf 0x400000 + 0x3f800000 14 syscall.madvise drop
    cl-tab 0x400000 + 0x3800000 14 syscall.madvise drop
end

var cur                         # the next byte of the source
var src-end                     # the end of the current file's text
var lineno                      # the line cur is on
var file                        # the current file's entry
var tok                         # the token: its address and length
var tok-len
var tok-line
var labels                      # labels made so far
var nwords                      # the counts of the tables' entries
var nrefs
var nlocals
var nstrings
var nfiles
var wdepth                      # the let frames open in the word
var src-free                    # where the next file's text goes
var pool-free                   # where the next string's bytes go
var obuf                        # the output: its buffer and length
var on
var pushed                      # the output's length after the last push
var push-at                     # and before it
var floor                       # the first local the code sees
var wordno                      # the word being compiled
var mdepth                      # macro expansions being read
var mfloor                      # the first of them the file reads
var last-on                     # the output's length before the last
                                # word, its refs and its entry (0: the
                                # last definition was no word)
var last-nrefs
var last-entry
var last-def                    # the entry of the last word or :asm definition (noreturn's)
var force-inline                # an inline :asm being read
var own-start                   # the program has its own :asm _start
var prio                        # the priority given to the next
var prio-set                    # definition, and whether one was
var lit-at                      # the last integer pushed: the output's
var lit-end                     # length before and after it, and its
var lit-val                     # value
var nincs                       # the -I directories given by flags
var nctypes                     # the cstructs and cunions
var struct-name                 # the struct being read: its name
var nbss                        # the { } lists
var ndefs                       # the names define gave
var defining                    # the inline word being defined (0: none)
var ctl-n                       # the blocks open (see Blocks)
var ctl-base                    # the first of them the code sees
var elif-hint                   # an if on the line of an else in the definition (its line; 0: none)
var ct-target                   # where compile-time code's operations
                                # go (0 the program, 1 the code being
                                # compiled; see Control frames)
var cgf-n                       # its frames in the code being compiled,
var cgf-floor                   # the first of the body's,
var blk-type                    # the next block's type (see ctl-type-name)
var cg-nlab                     # labels of compile-time code being
var cg-labfloor                 # compiled, and the operations going
var cg-nlfix                    # to them
var cg-lfixfloor
var rw-epoch                    # rewrites (see Rewrites): the rules'
var rw-nrules 16                # changes, each stage's rules (2 cells),
var rw-next                     # the last id, the names made,
var rw-gen
var rw-pipes 16                 # each stage's active pipelines (2 cells),
var rw-max                      # the step budget,
var rw-loopdet                  # loop detection on,
var rw-ready                    # set up,
var rw-count                    # the steps taken,
var rw-ncap                     # the captures of a match,
var tw-n                        # the tokens read ahead, whether the
var tw-eof                      # input ended,
var rw-off                      # a body read without rewrites,
var rw-scope                    # the pipelines saved,
var rw-total                    # the rules,
var rw-scanning                 # a body searched for a match,
var cp-var                      # a capture's parts,
var cp-name
var cp-cons
var rw-sim                      # rewrites run on a list: the list,
var rw-slist                    # the place, the steps, their budget,
var rw-spos                     # the patches
var rw-scount
var rw-slimit
var rw-spatches
var emit-direct                 # compile-time code runs for compile-time
var next-direct                 # (see flush-direct)
var exp-limit                   # ct-expansion-set-depth-limit's (0: 256)
var lp-n                        # language packs (see Language packs),
var hk-n                        # token hooks, the last hook's id,
var hk-next
var hk-sp                       # the hooks being run,
var ct-calls                    # compile-time words running, nested
var lab-n                       # the definition's labels and gotos
var lab-floor                   # (from lab-floor on), and an inline
var lab-x                       # word's expansion's number (0: none)
var lst-n                       # list literals open: their blocks' depth
var ct-pre-n                    # the text preamble compile-time code made
var bss-set                     # its bss replaces the runtime's
var asm-ready                   # :asm words at compile time: the
var code-next                   # memory mapped, the next byte of
var data-next                   # their code and of their data, the
var data-done                   # output's data and bss placed there,
var bss-done                    # the output's replacements made and
var out-gen                     # their count when it was placed, the
var placed-gen                  # labels placed (name, address) and
var nsyms                       # the code made (entry, address)
var njit
var fault-word                  # the word a fault runs (fault-entry)
var nsubs                       # events: the subscriptions, the last
var sub-id                      # one's number, events turned off
var events-off
var out-fd                      # where the assembly is written
var tok-count                   # the tokens read (the parser's
var at-end                      # position), injecting at the input's
var tail-n                      # end, and the text injected there
var rng-index                   # ct-rng-*: the state's next number,
var rng-ready                   # seeded
var nalias                      # names given to definitions' labels
var mem-fd                      # the memfd of l2s's memory (-1:
var helper-in                   # private), the helper's replies and
var helper-out                  # requests (see extern-run)
var rec-limit                   # the retry limit of error recovery
var rec-chain                   # the stage of a chain of attempts
var rec-attempt                 # (0: none), its attempt and limit
var rec-chain-limit
var rec-active                  # the stage of the error being
var rec-resume                  # dispatched (0: none), whether a
var rec-point                   # handler resumed, the point chosen
var npoints                     # restore points made, the last id
var rec-next
var diag-list                   # the warnings and notes raised
var neffs                       # stack effects declared (see effs)
var nctx                        # macros running (see macro-ctx)
var nsess                       # parser sessions open, and the last
var sess-counter                # id given
var nseps                       # separators set (-1: the default)
var opt-rs                      # --check-rstack, --check-dstack,
var opt-ds                      # --stack-guard, --crash-handler,
var opt-sg                      # --source-embed, --word-table
var opt-ch
var opt-se
var opt-wt
var rs-on                       # the word being compiled checks its
var ds-on                       # return stack, its data stack (and
var rs-lab                      # the labels of the failures)
var ds-lab
var rs-used                     # a return stack check written
var kw-addr                     # where the word's name is
var opt-lib                     # a library (--artifact), --c-abi,
var opt-cabi                    # -o's path
var out-path
var hdr-names                   # the C wrappers' names (address,
var hdr-n                       # length), for the header
var pres                        # inline preserve read
var opt-noart                   # --no-artifact: no output
var opt-script                  # --script (no [info] line for it)
var helper-bin                  # the helper's executable (a C string)
var helper-tmp                  # it is a temporary file (not cached)
var ct-ran-entry                # the definition a compile-time
                                # directive ran last
var info-built                  # the [info] built line waits for
                                # the program --ct-run-main runs
var opt-ctdepth                 # --ct-max-depth (0: 1000)
var opt-dsz                     # --stack-size, --rstack-size (0: 64 KiB)
var opt-rsz
var opt-strip                   # --strip, --small: ld -s
var opt-tokens                  # --emit-tokens
var opt-dfmt                    # --diagnostics-format: 0 text, 1 json, 2 sarif
var take-a                      # an option waiting for its value
var take-n
var opt-ctmain                  # --ct-run-main
var opt-leak                    # --leak-check, and its ledgers
var lk-issues                   # the leak check found leaks
var lk-mem                      # (see lk-run)
var lk-regs
var lk-scan
var lk-rng
var lk-nrng
var lk-file
var lk-mreg
var lk-nmreg
var lk-fds
var lk-nfds
var lk-inh
var lk-ninh
var lk-man
var lk-nman
var lk-fan
var lk-nfan
var lk-cnt
var lk-fn
var lk-fnn
var lk-grp
var lk-ngrp
var lk-fdmode
var opt-asm                     # --emit-asm: the assembly written
var opt-run                     # --run: the program run once built
var opt-build                   # --build: the source is a build script, run once built
var art-kind                    # 0 exe, 1 shared, 2 static, 3 obj
var run-from                    # the argument after --, or 0
var in-path                     # the input file's path, or 0
var asm-out                     # the assembly goes to stdout
var elif-hint-col
var def-cur                     # where the definition's body starts:
var def-end                     # the input, its end, line and depth
var def-line
var def-depth
var alias                       # the prefix of the import being read
var alias-len                   # (0: none)
var nanames                     # the names an aliased file defines
var cs-free                     # cimport: the scratch's next byte,
var co-free                     # the declarations' next byte,
var ntdefs                      # the counts of its maps and tables
var ncenv
var ncknown
var ncemitted
var ndnames
var nctoks
var cpos                        # a constant expression's next token
var cfail                       # and whether it failed
var cunit-size                  # a struct's run of bit-fields: the
var cunit-bits                  # unit's size and bits taken, and
var cbits-no                    # the number of the next _bitsN
var struct-name-len

# The dictionary, of 128-byte entries (see Words), and tables of 64-byte
# entries.
table dict 0x4000000
table buckets 0x4000000         # the dictionary's hash chains
table refs 0x4000000            # name, length, file, line: a word used before
                                # its definition
table locals 0x4000000          # name, length, depth, slot
table strings 0x4000000         # address, length
table files 0x6000000           # path, length, device, inode, the text's
                                # end and start, the alias (address,
                                # length)
table pool 0x10000000           # strings' bytes and paths
table srcbuf 0x40000000         # the files' text
table code 0x80000000           # the output
table errbuf 0x4000000          # an error message
table statbuf 0x4000000 Stat    # a file's stat
table ctypes 0x4000000          # cstructs: name, length, size, alignment,
                                # their C classes (see eightbytes)
table defs 0x4000000            # names given by define: name, length
table conds 0x4000000           # the open ifdefs: whether each is active
table ctl 0x4000000             # the blocks open (Block)
table ctl-fr 0x4000000          # and of each (BlockFrame)
table cgf 0x4000000             # frames in compile-time code: map, matches
table cg-labs 0x4000000         # labels: name, operation (-1: not placed)
table cg-lfix 0x4000000         # operations going to labels: index, label
table rw-rules 0x4000000        # rewrite rules, each stage's
table rw-caps 0x4000000         # a match's captures: name, sequence?, start, count
table tw 0x18000000             # tokens read ahead for rewrites
table lp-tab 0x4000000          # language packs (Pack)
table hk-tab 0x4000000          # token hooks (Hook)
table hk-run 0x4000000          # the hooks being run, in order
table own-tab 0x4000000         # each definition's pack, 0 or -1
table labs 0x4000000            # label or goto, name, length, line
table lsts 0x4000000            # (see lst-n)
table err-exits 0x4000000       # ErrorExit, err-exits-n of them (the first is that of
                                # all compile-time code's)
table ct-pre 0x4000000          # (see ct-pre-n)
table asm-syms 0x4000000        # (see nsyms)
table asm-jit 0x4000000         # (see njit)
table asm-scr 0x4000000         # a batch's labels, a time
table asm-cmd 0x4000000         # a command and its arguments
table fault-stack 0x4000000     # the stack a fault is handled on
table tail 0x4000000            # (see tail-n)
table mt-state 0x4000000        # (see rng-index)
table aliases 0x4000000         # (see nalias): name, entry
table cap-buf 0x4000000         # an extern's call, as text
table helper-io 0x4000000       # a request to the helper
table rpoints 0x4000000         # the last 64 restore points
table effs 0x4000000            # stack effects declared
table macro-ctx 0x4000000       # the macros running (maps)
table sessions 0x4000000        # the parser sessions open
table seps 0x4000000            # the separators, as set, and
table sep-order 0x4000000       # longest first
table subs 0x4000000            # (see nsubs): number, pattern,
                                # handler, removed (1) or its owner
                                # (a definition; 0 none)
table anames 0x4000000          # name, length, whether a struct's
table cs-base 0x10000000        # cimport: the scratch,
table co-base 0x4000000         # the declarations,
table tdefs 0x4000000           # the typedefs (name, type),
table cenv 0x4000000            # the constants' values,
table cknown 0x4000000          # the structs by tag and name,
table cemitted 0x4000000        # the consts written,
table dnames 0x4000000          # the #defines in order,
table ctoks 0x4000000           # an expression's tokens,
table cwords 0x4000000          # a string's words,
table cparts 0x4000000          # a list's parts,
table cdecls 0x4000000          # a declaration's declarators
table cdecls2 0x4000000
table bss 0x4000000             # { } lists: their number of cells
table incs 0x4000000            # -I directories: path (a / after it), length
table xargs 0x4000000           # an extern's parameters as they are read

# The address of entry i.
[*, i:int | table:ptr] -> [* | addr:ptr]
inline word entry swap 64 * + end

# ---- Output ----------------------------------------------------------------

[* | int] -> [*]
inline word emit
    obuf @ on @ + swap u8!
    on on @ 1 + !
end

[*, a:ptr | n:int] -> [*]
word put
    let a n in
        obuf @ on @ + a n memmove
        on on @ n + !
    end
end

[*] -> [*]
word nl '\n' emit end

[*, ptr | int] -> [*]
word say put nl end

# (n >= 0, in decimal).
[* | n:int] -> [*]
word put-dec
    dup 9 > if
        dup 10 / put-dec
    end
    10 % '0' + emit
end

# (all 64 bits, in hex).
[* | n:int] -> [*]
word put-hex
    "0x" put
    let v in
        16 for
            v r@ 1 - 4 * shr 15 band hex_char emit
        end
    end
end

var ecap-on                     # stderr held back (from the parse's end
var ecap-buf                    # to the emission's: stdout first), what it holds,
var ecap-n                      # its length
var ecap-cap                    # and room

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
# Stderr written as it comes again, what was held back written.
[*] -> [*]
word ecap-end
    ecap-on @ if
        ecap-on 0 !
        2 ecap-buf @ ecap-n @ write-all
        ecap-n 0 !
    end
end noinline

# What a compile that may be cached told on stderr (bc-on): the cache keeps it
# (bc-save) and it is told again with its result; in an image too.  A warning's
# colours are in it as a 0 in place of the escape byte, for the terminal of then.
global told
global told-n
global told-cap

[*, addr:ptr | n:int] -> [*]
word told-add
    let a n in
        told-n @ n + told-cap @ > if
            told-cap @ 2 * told-n @ n + max 4096 max
            let nc in
                told @ if told @ nc hrealloc else nc halloc end told!
                nc told-cap!
            end
        end
        told @ told-n @ + a n memmove
        told-n n +!
    end
end noinline

# Told text on stderr: with its colours when stderr takes them now.
[*, addr:ptr | n:int] -> [*]
word told-out
    let a n in
        n 0 <= if ret end
        a n 0 index_of_byte 0 < if 2 a n write-plain ret end
        n halloc 2 color-on? 0 0
        let b hued i k in
            while i n < do
                a i + u8@
                let x in
                    x 0 != if b k + x u8! 1 k+! 1 i+!
                    elif hued if b k + 27 u8! 1 k+! 1 i+!
                    else while i n < and-if a i + u8@ 'm' != end do 1 i+! end 1 i+! end
                end
            end
            2 b k write-plain
            b hfree
        end
    end
end noinline

# Text for stderr: noted when it is the compile's.
[*, addr:ptr | n:int] -> [*]
word write-told
    let a n in
        # (-v's lines are not a cached compile's: the first level's are
        # nothing to note, with another's it is not kept)
        n 4 > and-if a 2 "[v" s= a 3 + u8@ ']' == and end if
            a 2 + u8@ '1' != if bc-notes 1 +! end
        elif bc-on @ if
            told-again
            a n told-add
        else
            bc-notes 1 +!
        end
        a n told-out
    end
end noinline

# All of it.
[*, fd:int, addr:ptr | n:int] -> [*]
word write-all
    let fd a n in
        fd 2 == ecap-on @ and if
            ecap-n @ n + ecap-cap @ > if
                ecap-cap @ 2 * ecap-n @ n + max 4096 max
                let nc in
                    ecap-buf @ 0 == if nc halloc else ecap-buf @ nc hrealloc end
                    ecap-buf swap !
                    ecap-cap nc !
                end
            end
            ecap-buf @ ecap-n @ + a n memmove
            ecap-n ecap-n @ n + !
            ret
        end
        fd 2 == n 0 > and if a n write-told ret end
        fd a n write-plain
    end
end

[*, fd:int, addr:ptr | n:int] -> [*]
word write-plain
    let fd a n in
        while n 0 > do
            fd a n syscall.write
            dup 1 < if
                drop 1 exit
            end
            dup a+!
            n swap - n!
        end
    end
end

# ---- Errors ----------------------------------------------------------------
#
# Errors are reported as "error[CODE]: MESSAGE", the place with its source
# line and a caret under the token, notes and helps, all of them at the end
# with their count.  A message may begin with "[CODE] " to name its code;
# otherwise the code is found from the message, with the table below.  An
# error of the parser (of the categories parser_error, macro_error,
# definition_error, import_error and preprocessor_error) does not end the
# compile: the input is skipped to the next definition and parsing goes on, up
# to 20 errors.

table dg-buf 0x8000000          # the diagnostics, as printed
table nt-buf 0x4000000          # the notes of the one being made,
table hp-buf 0x4000000          # and its helps (lines)
table src-scr 0x4800000         # a file read for its source line
var dg-n                        # bytes in dg-buf
var dg-errs                     # the errors and warnings reported
var dg-warns
var jb 40                       # the parser's place to go on from: its
                                # return address, rsp, r12, r13, rbp
var jb-on                       # whether one is set
var nt-n
var hp-n
var cur-def                     # the definition being parsed (entry)
var err-exits-n
var cur-mac                     # the macro being read: name, length
var cur-mac-n
var dg-emit                     # the word being emitted (entry)
var dg-col                      # a place given: column (0: none),
var dg-len                      # caret length and line
var dg-line
var dg-noctx                    # no parser notes for the next error
var dg-max                      # the errors after which the compile stops
var open-line                   # the place of the next block's opener,
var open-col                    # when not the token's (0: the token's)
var ltok                        # the token before the token: address,
var ltok-len                    # length, line, file
var ltok-line
var ltok-file
var tl-tok                      # the first token outside a definition
var tl-len                      # that is no form: address, length,
var tl-line                     # line, file and column
var tl-file
var tl-col
var ncalls                      # calls (cl-tab): caller entry, name, length
table cl-tab 0x4000000
[* | a:any:rax] -> [*]
inline :asm cl-tab! { mov [rel v_cl_tab], rax } ;      # (the calls moved to a bigger table, see call-add)
var no-dce                      # --no-dce: every word emitted
var dsp                         # the token the parser dispatched last
var dsp-len                     # (where an error with no place
var dsp-line                    # of its own is): address, length, line,
var dsp-file                    # file
table reached 0x4000000         # the words main reaches (a byte each: 1 named
                                # once, 2 more often or not counted)

# As jb-set, for an event dispatch: 0, and 1 when ev-jb-throw comes back
# to it (a handler's error resumed).
[*] -> [* | bool]
:asm ev-jb-set {
    lea rcx, [rel v_ev_jb]
    mov rax, [rsp]
    mov [rcx], rax
    lea rax, [rsp + 8]
    mov [rcx + 8], rax
    mov [rcx + 16], r12
    mov [rcx + 24], r13
    mov [rcx + 32], rbp
    sub r12, 8
    mov qword [r12], 0
} ;
returns-twice

# Goes back to where ev-jb was set, with 1.
[*] -> [*]
:asm ev-jb-throw {
    lea rcx, [rel v_ev_jb]
    mov r12, [rcx + 16]
    mov r13, [rcx + 24]
    mov rbp, [rcx + 32]
    mov rsp, [rcx + 8]
    sub r12, 8
    mov qword [r12], 1
    jmp [rcx]
} ; noreturn

var ev-jb 40                    # an event dispatch's catch point (5 cells)
var ev-jb-on                    # the catch point is set
var ev-resumed                  # a handler's error was resumed

# 0, and 1 when jb-throw comes back to it.
[*] -> [* | bool]
:asm jb-set {
    lea rcx, [rel v_jb]
    mov rax, [rsp]
    mov [rcx], rax
    lea rax, [rsp + 8]
    mov [rcx + 8], rax
    mov [rcx + 16], r12
    mov [rcx + 24], r13
    mov [rcx + 32], rbp
    sub r12, 8
    mov qword [r12], 0
} ;
returns-twice

# Goes back to where jb-set was called, with 1.
[*] -> [*]
:asm jb-throw {
    lea rcx, [rel v_jb]
    mov r12, [rcx + 16]
    mov r13, [rcx + 24]
    mov rbp, [rcx + 32]
    mov rsp, [rcx + 8]
    sub r12, 8
    mov qword [r12], 1
    jmp [rcx]
} ; noreturn

# BEGIN DIAGNOSTIC EXPLAIN
# --explain's text of each code, after a line "~~~ CODE".
[*] -> [*, addr:ptr | n:int]
word dg-explain
    "~~~ c-header-effect\nc-header-effect\ncategory: compilation_error, phase: compile\n\nWith `--emit-header` a word's effect gives its C function's parameters and result, and the stack check found that the word takes or leaves other cells than the comment says. Correct the comment, or the word.\n~~~ c-header-name\nc-header-name\ncategory: compilation_error, phase: compile\n\n`--emit-header` gives a word's C function the word's own name, and this one is C's: a keyword, a function or type of the C library, a C function the program calls, or a name the assembly uses. A library with a function of such a name would take the place of C's own. Rename the word (or the struct, enum or kind), or give `--emit-header-prefix P`, which is put before every name.\n~~~ cimport-unreadable\ncimport-unreadable\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ compilation-aborted\ncompilation-aborted\ncategory: compilation_error, phase: compile\n\nThe compilation stopped (too many errors, or a failure without a more precise code).\n~~~ compilation-failed\ncompilation-failed\ncategory: compilation_error, phase: compile\n\nThe compilation stopped (too many errors, or a failure without a more precise code).\n~~~ ct-argument-invalid\nct-argument-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-argument-type\nct-argument-type\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-asm-failed\nct-asm-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-collection-empty\nct-collection-empty\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-control-flow-invalid\nct-control-flow-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-diagnostic-raised\nct-diagnostic-raised\ncategory: ct_diagnostic, phase: ct-diagnostic\n\nCompile-time code raised this error on purpose (ct-parser-error and friends).\n~~~ ct-event-handler-invalid\nct-event-handler-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-extern-unavailable\nct-extern-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-index-out-of-range\nct-index-out-of-range\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-jit-failed\nct-jit-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-loop-index-unavailable\nct-loop-index-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n\nnote: `i` is only valid while executing an active `for ... end` loop body\nhelp: move `i` into the body of a `for ... end` loop\nhelp: if you need a manual counter, track it in a variable\n~~~ ct-map-immutable\nct-map-immutable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-map-key-invalid\nct-map-key-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-memory-fault\nct-memory-fault\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code read or wrote memory it may not use: a bad address (a number used as a pointer, memory already freed) or a native stack overflow (deep recursion in :asm code). It is reported at the op of compile-time code that faulted, with the compile-time words running.\n~~~ ct-memory-limit\nct-memory-limit\ncategory: ct_execution_error, phase: ct-execution\n\nParsing and the compile-time code it runs needed more memory than --ct-memory-limit allows (8192 MB by default), or compile-time code could not map the memory it asked for.\n~~~ ct-note-raised\nct-note-raised\nkind: warning\n\n~~~ ct-parser-error-raised\nct-parser-error-raised\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ ct-recursion-limit\nct-recursion-limit\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code called itself, directly or not, more deeply than --ct-max-depth allows (1000 nested calls by default): usually a recursive word or macro without a base case.\n~~~ ct-rstack-unbalanced\nct-rstack-unbalanced\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-runtime-call-invalid\nct-runtime-call-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-runtime-only-target\nct-runtime-only-target\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-stack-overflow\nct-stack-overflow\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-stack-underflow\nct-stack-underflow\ncategory: ct_execution_error, phase: ct-execution\n\nA word run at compile time took more values than the compile-time stack held.\n\nnote: a compile-time word popped more values than were available\nhelp: check the stack effect of preceding words\nhelp: add missing literals/values before this operation\n~~~ ct-time-limit\nct-time-limit\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code took more CPU time than --ct-time-limit allows (60 s unless given): usually a compile-time loop that does not end.  It is reported at the op of compile-time code that ran at the limit, with the compile-time words running.\n~~~ ct-uncaught-throw\nct-uncaught-throw\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code threw an error (except.sl's `throw`) that no `try` around it catches.  It is reported at the call that threw it, with the error's message and code.\n~~~ ct-warning-raised\nct-warning-raised\nkind: warning\n\n~~~ ct-word-failed\nct-word-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-word-unavailable\nct-word-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ definition-argument-invalid\ndefinition-argument-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-argument-type\ndefinition-argument-type\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-const-invalid\ndefinition-const-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-flags-conflict\ndefinition-flags-conflict\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-kind-invalid\ndefinition-kind-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-modifier-error\ndefinition-modifier-error\ncategory: definition_error, phase: definition\n\nA modifier defined with ct-modifier-define refused the definition it was written with: its handler called ct-modifier-error. The message is the handler's, and the error is at the modifier:\n\n    word leaf-h drop \"leaf words call no other word\" ct-modifier-error end\n    compile-only\n\nSee the reference's user-defined modifiers.\n~~~ definition-modifier-invalid\ndefinition-modifier-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-owned\ndefinition-owned\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-pure-error\ndefinition-pure-error\ncategory: definition_error, phase: definition\n\nA word marked pure does something a pure word may not: it reads or writes memory other than its own locals' cells (`@`, `!` on an address it was given), makes a list, or calls a word that is not marked pure (I/O, syscalls, allocation). The error is at that op and names it:\n\n    [* | addr:ptr] -> [* | any]\n    word peek @ end\n    pure                 # 'peek' is pure, but it reads memory with '@'\n\nThe stdlib's integer and stack words are pure. An :asm word marked pure is looked at too, where what it does can be followed: it may not store outside its own stack or make a system call. Remove pure, or the op.\n~~~ definition-source-invalid\ndefinition-source-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-unknown\ndefinition-unknown\ncategory: definition_error, phase: definition\n\nA ct-def-* word was given the name of a definition that does not exist (yet). `ct-def-find` gives nil for one.\n~~~ effect-invalid\neffect-invalid\ncategory: definition_error, phase: definition\n\nWhat stands in the brackets above a word is no effect. It has the types of the cells the word takes, `->`, and the types of those it leaves: `[*, int | int] -> [* | int]`. A name goes before its type (`n:int`), code is `(int -> int)`, the return stack's effect comes behind it as `R:[* | int] -> [*]`. An effect stands above a word, not above an import, a const or a struct.\n~~~ effect-wrong\neffect-wrong\ncategory: definition_error, phase: definition\n\nThe word takes or leaves another number of cells than the effect above it says, or a cell of another type, or the effect names a type there is none of. Correct the effect, or the word.  A word that leaves as many cells as a loop has rounds says so with `...`: `[* | n:int] -> [*, ...]`.\n~~~ embed-unresolved\nembed-unresolved\ncategory: import_error, phase: import\n\nThe file of an `embed NAME \"path\"` was not found or cannot be read. Its path is searched as an import's: relative to the file with the `embed`, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ emission-bss-list-invalid\nemission-bss-list-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-compile-only-word\nemission-compile-only-word\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: compile-time-only words cannot be emitted into runtime code\nhelp: replace with a runtime word, or run the caller at compile time\nhelp: remove `compile-only` if runtime use is intended\n~~~ emission-early-return-depth\nemission-early-return-depth\ncategory: emission_error, phase: emit\n\nA return with an error (`?ret`, `fail-ret`) in a word that says nothing of one. The word leaves zeros for its other results and the error on top, whatever the stack holds there: so its effect has to have the error last, and how deep the stack is there has to be known.\n\n    [* | path:str] -> [*, n:int | err:Err]\n    word text-length file_read ?ret let text:str in text.len text str_free end 0 end\n\nIn a word without an effect the stack has to be as deep as at its other returns. After a `call` or `qcall` the depth is known when the type says what the code does: `what:ptr(int -> int)`. `main` has an exit code last: end it with a message there, `?fail \"cannot read it\"` (except.sl).\n~~~ emission-entry-mode-invalid\nemission-entry-mode-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-extern-signature\nemission-extern-signature\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: extern signature metadata does not match declared stack arity\nhelp: align extern type list length with declared input count\n~~~ emission-extern-variadic-count\nemission-extern-variadic-count\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: variadic extern lowering requires an explicit literal variadic arg count\nhelp: push a literal count before the variadic extern word\nhelp: example: `2 printf` means two extra variadic arguments\n~~~ emission-inline-invalid\nemission-inline-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-main-missing\nemission-main-missing\ncategory: emission_error, phase: emit\n\nA program (the default `--artifact exe`) needs a word named `main`.\n~~~ emission-op-unsupported\nemission-op-unsupported\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-symbol-collision\nemission-symbol-collision\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-top-level-form\nemission-top-level-form\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-unknown-word\nemission-unknown-word\ncategory: emission_error, phase: emit\n\nA definition that is compiled into the program uses a word that is not defined. A close name is suggested when there is one. Words are resolved when a definition is emitted, so a forward reference to a word defined later works.\n\nhelp: check spelling and ensure the word is defined/imported before use\nhelp: if this word is compile-time only, avoid calling it from runtime code\n~~~ emit-no-input\nemit-no-input\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ eval-sandboxed\neval-sandboxed\ncategory: ct_execution_error, phase: ct-execution\n\nA sandboxed eval (libl2's l2_ctx_set_sandbox) refused code outside the stdlib that would reach past L2: an :asm definition, extern or cimport, a call of a C function, or syscall, call or jmp.  The stdlib's own words still work.\n~~~ event-bus-disabled\nevent-bus-disabled\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ event-handler-failed\nevent-handler-failed\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ event-stream-output-failed\nevent-stream-output-failed\ncategory: event_stream_error, phase: event-stream\n\nThe --events-stream output could not be written.\n~~~ extern-type-invalid\nextern-type-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ format-kind-unknown\nformat-kind-unknown\ncategory: compilation_error, phase: compile\n\nA %v in a literal format (`x \"%v\\n\" printf`) prints its value by the value's\nkind, and here the kind is not known: the value came from memory or from a\nword whose effect does not say it, the definition's stack cannot be\nfollowed to the call (a runtime `match`, a varying effect), or the code runs\nat compile time, where values have no kinds.\n\nSay it with `as KIND` after the value, with a let name's or an input's kind\n(`let p:Point in`, `#f [* | p:Point] -> [*]`), put the call in a word of its\nown, or use the letter that fits (%d, %s, %p, %f).\n~~~ format-show-missing\nformat-show-missing\ncategory: compilation_error, phase: compile\n\nA %v's value is of a type that has no word to print it.  `derive show` after\nthe type (derive.sl), or `derive show for NAME` on a line of its own, makes\nNAME.show; or write it:\n\n  [*, sb:ptr | p:Point] -> [* | sb:ptr]\n  word Point.show let p:Point in p.x@ p.y@ \"(%d, %d)\" strbuf_printf end end\n~~~ frontend-entry-failed\nfrontend-entry-failed\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-entry-unavailable\nfrontend-entry-unavailable\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-header-invalid\nfrontend-header-invalid\ncategory: frontend_error, phase: frontend-header\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-implementation-unavailable\nfrontend-implementation-unavailable\ncategory: frontend_error, phase: frontend-load\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-invalid-result\nfrontend-invalid-result\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ import-malformed\nimport-malformed\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ import-unreadable\nimport-unreadable\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ import-unresolved\nimport-unresolved\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ integrity-check-failed\nintegrity-check-failed\ncategory: tooling_error, phase: tooling\n\nA tool the compiler needs (nasm, a linker, a C compiler) is missing, or --check-integrity found a problem.\n~~~ internal-ct-exception\ninternal-ct-exception\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: unexpected exception while executing compile-time code\nhelp: re-run with a reduced repro and report this as a compiler bug\n~~~ internal-ct-vm\ninternal-ct-vm\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-emitter\ninternal-emitter\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: the emitter encountered an IR node it cannot lower\nhelp: check preceding macro/rewrite output for malformed ops\n~~~ internal-frontend-marker\ninternal-frontend-marker\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-import-directive\ninternal-import-directive\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-no-preloaded-source\ninternal-no-preloaded-source\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-optimizer\ninternal-optimizer\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-parser\ninternal-parser\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: the parser raised an unexpected internal exception\nhelp: re-run with a minimal reproduction and report this as a compiler bug\n~~~ kind-float-late\nkind-float-late\ncategory: compilation_error, phase: compile\n\n`+`, `-`, `*`, `/` or a comparison was compiled as the integer operator, and the stack check found that both of its sides are floats. The float word (`f+`) is chosen where the operator is read, from what is known there: a literal, a `let` name's or an input's kind, a word defined before. Write the float word, or say the kind before the operator:\n\n    word main area 2.0 * fputln 0 end    # area is defined after it\n    [*] -> [* | a:float]\n    word area 1.5 end\n~~~ kind-float-word\nkind-float-word\ncategory: compilation_error, phase: compile\n\nAn operator on two floats is the float word of its name (`f+` for `+`), which float.sl defines: `import float.sl`.\n~~~ language-pack-handle-invalid\nlanguage-pack-handle-invalid\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ language-pack-invalid\nlanguage-pack-invalid\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ language-pack-metadata-invalid\nlanguage-pack-metadata-invalid\ncategory: language_pack_error, phase: language-pack-metadata\n\nA language pack could not be registered, found or used.\n~~~ language-pack-unknown\nlanguage-pack-unknown\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ let-field-unknown\nlet-field-unknown\ncategory: parser_error, phase: parse\n\nThe name after a dot of a `let` name with a struct's kind (`let p:Point in ... p.x@`) is no word of the struct: it has no such field, or the field has not that form (an array's elements are `p.tags@[]`, a struct in a struct has `p.pos.x@`).\n~~~ lexer-integer-out-of-range\nlexer-integer-out-of-range\ncategory: lexer_error, phase: parse\n\nAn integer literal does not fit 64 bits. Literals from -2^63 to 2^64-1 are accepted; 2^63 and above wrap to negative values (0xffffffffffffffff is -1).\n~~~ lexer-invalid-char-literal\nlexer-invalid-char-literal\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ lexer-invalid-escape\nlexer-invalid-escape\ncategory: lexer_error, phase: tokenize\n\nA backslash in a string or character literal is followed by something that is no escape. They are \\n \\t \\r \\0 \\e \\a \\b \\f \\v \\\\ \\\" (\\' in a character literal), \\xHH, the byte of two hexadecimal digits, and \\u{H...}, the character of one to six. A backslash itself is written \\\\, as in the regex \"\\\\d+\".\n~~~ lexer-unterminated-char\nlexer-unterminated-char\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ lexer-unterminated-string\nlexer-unterminated-string\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n\nnote: string literal started but was never closed\nhelp: add a closing double quote (\")\nhelp: escape embedded quotes inside strings\n~~~ macro-body-invalid\nmacro-body-invalid\ncategory: macro_error, phase: macro-definition\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-context-unavailable\nmacro-context-unavailable\ncategory: macro_error, phase: macro-definition\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-expansion-limit\nmacro-expansion-limit\ncategory: macro_error, phase: macro-expansion\n\nMacro expansion did not end: a macro expands, directly or not, into itself (the nesting limit, --macro-expansion-limit), or a compile did more expansions than its budget allows (--max-expansions, a million by default), as a macro that expands into two copies of another, and so on, does.\n~~~ macro-insufficient-arguments\nmacro-insufficient-arguments\ncategory: macro_error, phase: macro-arguments\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-signature-invalid\nmacro-signature-invalid\ncategory: macro_error, phase: macro-expansion\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-duplicate-pattern\nmatch-duplicate-pattern\nkind: warning\n\n~~~ match-no-clause\nmatch-no-clause\ncategory: macro_error, phase: match\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-pattern-invalid\nmatch-pattern-invalid\ncategory: macro_error, phase: match\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-runtime\nmatch-runtime\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ parser-asm-invalid\nparser-asm-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-asm-operand-clash\nparser-asm-operand-clash\ncategory: parser_error, phase: parse\n\nTwo operands of an `:asm` word that declares its operands are in one register: two inputs, or two outputs that the compiler stores (one value left twice, as `dup`'s, is not a clash), or two inputs of one name. Give each its own register; an output that is an input's value unchanged is written by the input's name alone, without a register (the body must then leave the input's register alone: `NAME:REG` is the register's value after the body):\n\n    [*, a:rax | b:rcx] -> [*, a, b | a]\n    :asm over2 { } ;\n~~~ parser-asm-operand-count\nparser-asm-operand-count\ncategory: parser_error, phase: parse\n\nAn `:asm` word declares its operands, `:asm NAME [*, a:REG | b:REG] -> [* | c:REG] { ... } ;`, and the effect above it takes or leaves another number of cells, or the declaration has more than 16 inputs or outputs. Make the two agree, or drop one of them: the registers may stand in the effect above the word.\n~~~ parser-asm-operand-register\nparser-asm-operand-register\ncategory: parser_error, phase: parse\n\nAn operand of an `:asm` word that declares its operands names a register that is not one, or one the compiler keeps (rsp the native stack, rbp the frames of `let`, r12 the data stack, r13 the return stack), or an output has no register: one that is not an input's value left in its cell is written `name:REG`. The registers are rax rbx rcx rdx rsi rdi r8 r9 r10 r11 r14 r15 and xmm0-xmm15:\n\n    [*, a:any:xmm1 | b:any:xmm0] -> [* | c:any:xmm1]\n    :asm f+ { addsd xmm1, xmm0 } ;\n~~~ parser-bss-list-invalid\nparser-bss-list-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-control-frame-invalid\nparser-control-frame-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-control-mismatch\nparser-control-mismatch\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: a control keyword tried to close a different control frame\nhelp: verify proper control flow order: `while ... do ... end`, `if ... else ... end`, `for ... end`\nhelp: check source location notes for where the block was opened\n~~~ parser-control-unclosed\nparser-control-unclosed\ncategory: parser_error, phase: parse\n\nThe file ended with an `if`, `for`, `while`, `begin` or `let` block still open.\n\nnote: control-flow blocks must be explicitly closed\nhelp: add missing `end` tokens for open `if`/`else`/`for`/`while`/`begin` blocks\n~~~ parser-control-underflow\nparser-control-underflow\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: a control keyword appeared without a matching opener\nhelp: ensure `else` follows an `if`, and `do` follows `while`\nhelp: check that every control block starts before it is closed\n~~~ parser-defer-effect\nparser-defer-effect\ncategory: parser_error, phase: parse\n\nA `defer BODY end`'s body changes the data stack, or takes values from below it: it runs where its scope is left, with whatever is on the stack there, so it must be `[*] -> [*]` (leave the stack as it found it). Keep what it needs in a `let` local of the scope and drop what it makes.\n~~~ parser-defer-invalid\nparser-defer-invalid\ncategory: parser_error, phase: parse\n\nA `defer BODY end` is malformed or misplaced: its body has no `ret`, `?ret`, `?fail`, `break`, `continue` or `defer` (it runs where its scope is left) and closes with `end`; it is inside a definition (not in compile-time code, not in a macro's expansion); a scope has 64 defers at most. An `arena-scope BODY end` is too inside a definition and needs arena.sl imported.\n~~~ parser-definition-name-missing\nparser-definition-name-missing\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-name-reserved\nparser-definition-name-reserved\ncategory: parser_error, phase: parse\n\nA word is given the name of a keyword (if, for, again, end, ...). Where it is called the keyword would be read instead: give it another name.\n~~~ parser-definition-scan-failed\nparser-definition-scan-failed\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-terminator\nparser-definition-terminator\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-unclosed\nparser-definition-unclosed\ncategory: parser_error, phase: parse\n\nThe file ended inside a definition: an `end` (or `;` for `:asm`) is missing.\n\nnote: a definition was opened but not closed before end-of-file\nhelp: add a matching `end` for the current definition\n~~~ parser-directive-invalid\nparser-directive-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-early-return-invalid\nparser-early-return-invalid\ncategory: parser_error, phase: parse\n\n`?fail` takes its message, a string literal after it: `?fail \"cannot save\"`.\n~~~ parser-effect-clause-invalid\nparser-effect-clause-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-extern-invalid\nparser-extern-invalid\ncategory: parser_error, phase: parse\n\nThe declaration of a C function is not in one of the forms `extern RET NAME(TYPE name, ...)`, `extern NAME INPUTS OUTPUTS` and `extern RET (*NAME)(TYPE name, ...)`, or that of a callback not in the form `callback RET NAME(TYPE name, ...)`. The third form is a function pointer's: the word NAME takes the arguments and, on top of them, the address of the C function to call. A parameter that is itself a function pointer is written `void*`.\n~~~ parser-kind-invalid\nparser-kind-invalid\ncategory: parser_error, phase: parse\n\nA `kind` is not one of its two forms, `type NAME BASE` and `type NAME (K1 K2 ...)`, names a kind already defined as another, or a kind's name after `as`, in `let NAME:KIND` or in a `kind` is not defined there. The kinds are int, ptr, flag, float, byte, str, any, the structs' names and those `kind` defines, each before its use.\n~~~ parser-label-invalid\nparser-label-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-let-invalid\nparser-let-invalid\ncategory: parser_error, phase: parse\n\nA `let a b in ... end` block is malformed: its names end at `in`, each an identifier, none twice, a name's kind after a `:` (`n:int`, `s:str`) not missing; the block closes with `end`.\n~~~ parser-literal-invalid\nparser-literal-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-loop-control-outside-loop\nparser-loop-control-outside-loop\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-loop-index-invalid\nparser-loop-index-invalid\ncategory: parser_error, phase: parse\n\nA for loop's index cannot be read: `K loop-index` takes K, a literal right before it, smaller than the number of the definition's for loops around it (0 the innermost); a loop's name (`N for NAME in`) is an identifier; and a read needs the return stack's depth from its loop known (no word between with an R: effect that varies, or :asm code that sets r13).\n~~~ parser-macro-unterminated\nparser-macro-unterminated\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: macro declarations must end with ';'\nhelp: add ';' at the end of the macro body\n~~~ parser-nested-definition\nparser-nested-definition\ncategory: parser_error, phase: parse\n\nA definition starts inside another one. Definitions cannot nest; usually the `end` of the previous definition is missing.\n~~~ parser-priority-invalid\nparser-priority-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: priority directives must be immediately followed by a definition\nhelp: place `word`, `:asm`, `:py`, or `extern` right after `priority`\n~~~ parser-py-invalid\nparser-py-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-struct-invalid\nparser-struct-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-unexpected-end\nparser-unexpected-end\ncategory: parser_error, phase: parse\n\nAn `end` closes nothing: there is no open definition or block.\n\nnote: `end` must close an active definition or control block\nhelp: remove this `end` or add its matching opener earlier\nhelp: check nesting around `if`/`else`/`for`/`while`/`begin`/`word`\n~~~ parser-unexpected-eof\nparser-unexpected-eof\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: the parser reached end-of-file before closing the current construct\nhelp: add the missing closing token such as `end`, `;`, `}`, `)`, or `]`\n~~~ parser-fill-unavailable\nparser-fill-unavailable\ncategory: parser_error, phase: parse\n\nA struct set as a whole, `T{ FIELD: VALUE ... }`, its fields as locals, `let { FIELD ... }:T in`, and a `const` of a struct or a list are words of a library: `import lang/fill.sl`.\n~~~ struct-fill-invalid\nstruct-fill-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nWhat is between the { and } of `T{ FIELD: VALUE ... }`, or the value of a `const` of a struct or a list, is not right: a field is missing, unknown or given twice, its value is of another type, an array has another number of elements, or fixed data would hold an address in the memory of the compiler. Or among the names of a `let` `{ FIELD ... }:T` is not right: no such field, no type after the }, a name there twice, or a value that is no T's address. A field that has `= VALUE` in the declaration may be left out.\n\n    struct Point field x int = 0 field y int end\n    const A Point{ y: 2 }\n    const DAYS [ 31 28 31 ]\n\nSee \"A whole struct at once\" in docs/reference/types.md.\n~~~ parser-form-removed\nparser-form-removed\ncategory: parser_error, phase: parse\n\nThe form is of an older L2, another took its place.\n- `with a b in ... end` is `let a b in ... end`: `a` is the value (`a @` before), `V a!` sets it (`a V !` before), and `&a` is its address.\n- `N upto NAME in ... end` is `N for NAME in ... end`; `N upto ... end` is `N for i in i ... end`.\n- `LIST foreachwith x ... end` is `LIST foreach let x in ... end end`.\n\n`l2 migrate --write FILES` rewrites files.\n~~~ parser-word-pointer-invalid\nparser-word-pointer-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ plugin-invalid\nplugin-invalid\ncategory: preprocessor_error, phase: import\n\nA plugin (`-p NAME[=ARG]`) cannot be loaded as asked: it has no name, two plugins have the same name, or `-p` stands in a `flags` line (a plugin is loaded before the files are read: give it on the command line).\n~~~ plugin-not-found\nplugin-not-found\ncategory: import_error, phase: import\n\nNo file of the plugin named by `-p NAME[=ARG]` was found. A NAME with a `/` or ending in `.sl` is a path; another is `plugins/NAME.sl`, looked for next to where l2s runs, in `./stdlib`, in the include directories (-I) and in the compiler's stdlib.\n~~~ preprocessor-directive-invalid\npreprocessor-directive-invalid\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ preprocessor-flags-invalid\npreprocessor-flags-invalid\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ preprocessor-unterminated-conditional\npreprocessor-unterminated-conditional\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ program-rounds-exceeded\nprogram-rounds-exceeded\ncategory: compilation_error, phase: compile\n\nThe handlers of a program event still change the program after the most rounds it is published for (100 of program.parsed, 20 of program.checked): a handler runs again after each round that added source or replaced a body, so it must do that once (test `ct-def-exists?`, or look at the event's `round` or `added`; give a word a new body only when it differs).\n~~~ py-definition-failed\npy-definition-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ recovery-module-removed\nrecovery-module-removed\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-operation-unavailable\nrecovery-operation-unavailable\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-restore-point-invalid\nrecovery-restore-point-invalid\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-retry-limit-exceeded\nrecovery-retry-limit-exceeded\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ reference-unknown\nreference-unknown\ncategory: reference_error, phase: lint\n\n--check-references found a call or `&name` of a word that does not exist, in a definition or macro body. Without the flag this is reported only if the definition is emitted or run.\n~~~ rewrite-control-invalid\nrewrite-control-invalid\ncategory: rewrite_error, phase: rewrite-control\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-expansion-limit\nrewrite-expansion-limit\ncategory: rewrite_error, phase: rewrite-application\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-guard-failed\nrewrite-guard-failed\ncategory: rewrite_error, phase: rewrite-guard\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-handle-invalid\nrewrite-handle-invalid\ncategory: rewrite_error, phase: rewrite-mutation\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-input-invalid\nrewrite-input-invalid\ncategory: rewrite_error, phase: rewrite-input\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-loop-detected\nrewrite-loop-detected\ncategory: rewrite_error, phase: rewrite-loop\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-max-steps\nrewrite-max-steps\ncategory: rewrite_error, phase: rewrite-max-steps\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-mutation-invalid\nrewrite-mutation-invalid\ncategory: rewrite_error, phase: rewrite-mutation\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-name-invalid\nrewrite-name-invalid\ncategory: rewrite_error, phase: rewrite-registration\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-pattern-invalid\nrewrite-pattern-invalid\ncategory: rewrite_error, phase: rewrite-registration\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-query-ambiguous\nrewrite-query-ambiguous\ncategory: rewrite_error, phase: rewrite-query\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-query-invalid\nrewrite-query-invalid\ncategory: rewrite_error, phase: rewrite-query\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ source-cursor-eof\nsource-cursor-eof\ncategory: reader_error, phase: frontend-source\n\nA frontend read past the end of its source cursor.\n~~~ source-cursor-invalid-argument\nsource-cursor-invalid-argument\ncategory: frontend_error, phase: frontend-source\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ static-assertion-failed\nstatic-assertion-failed\ncategory: ct_execution_error, phase: ct-execution\n\nA compile-time check's condition is false: `static-assert CODE \"message\" end` at the top level (the message is the error's), or `condition static-assert` in compile-time code.\n~~~ syntax-binding-unbound\nsyntax-binding-unbound\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ syntax-escape-invalid\nsyntax-escape-invalid\ncategory: lexer_error, phase: quotation\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ syntax-quotation-runtime\nsyntax-quotation-runtime\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ syntax-splice-invalid\nsyntax-splice-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ syntax-unterminated-quotation\nsyntax-unterminated-quotation\ncategory: lexer_error, phase: quotation\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ syntax-unterminated-text\nsyntax-unterminated-text\ncategory: lexer_error, phase: quotation\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ token-hook-failed\ntoken-hook-failed\ncategory: lexer_error, phase: token-hook\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ token-hook-handler-invalid\ntoken-hook-handler-invalid\ncategory: lexer_error, phase: token-hook\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ tokenizer-config-invalid\ntokenizer-config-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ tool-unavailable\ntool-unavailable\ncategory: tooling_error, phase: tooling\n\nA tool the compiler needs (nasm, a linker, a C compiler) is missing, or --check-integrity found a problem.\n~~~ warning-address-zero\nwarning-address-zero\nkind: warning, on by default (off with -W no-kinds, --no-stack-check); an error under --check\n\nA word reads or writes at the address 0, where nothing is: the program stops there with a segmentation fault. The 0 is a literal, a const or a local that nothing else is stored in, and the word one that surely goes there: `@`, `!`, `u8@`, `u8!` and the like, `+!`, `cell@`, `memcpy`, `memset`, a struct's field:\n\n    0 @                          # the address is 0\n    0 let p:Point in p.x@ end    # so it is here\n\nA 0 that is only passed on is not told: `0 free`, `p 0 ==`, a pointer that may be none. Where the address 0 is meant (a machine without an operating system), `0 as ptr @` is not checked.\n\n`!` takes [addr value]. When the value is an address and the address a number, the two are swapped, which is told as warning-kinds, with what to write: `0 total !` is `total 0 !` or `0 total!`.\n~~~ warning-bare-types\nwarning-bare-types\nkind: warning, on by default for a List or Map that does not say of what (-W no-bare-types turns it off); each other ptr with -W bare-types, which -W all does not turn on\n\nTypes in the effects of a file do not say what they hold or point to: `List`, `Map` or `ptr` without a type in brackets. One warning for the file, with their number and the first. What is put in and taken out is not checked there. Write `List(Person)`, `Map(str int)`, `ptr(float)`; `List(any)` and `ptr(any)` say that nothing more is known.\n~~~ warning-divide-by-zero\nwarning-divide-by-zero\nkind: warning, on by default (off with -W no-kinds, --no-stack-check); an error under --check\n\n`/`, `%`, `u/`, `u%` or `*/` divides by a 0 that is a literal, a const or a local that nothing else is stored in: the program stops there with an arithmetic fault. Floats are left out: `f/` by 0.0 is an infinity. Where it is meant, `0 as int /` is not checked.\n~~~ warning-effect-missing\nwarning-effect-missing\nkind: warning, on by default (off with --no-effects, -W no-effect-missing)\n\nWords of a file of the program have no effect above them; one warning for the file, with their number and the first. Write it: `[*, int | int] -> [* | int]` on the line above the word, `[*] -> [*]` for a word that takes and leaves nothing. `main` needs none. --no-effects, or the line `no-effects` in the file, turns the warning off.\n~~~ warning-elif-condition\nwarning-elif-condition\nkind: lint, off by default (-W elif-condition, -W all or --lint)\n\nAn `if` that was meant to be in an elif's condition (-W elif-condition).  The first `if` after an `elif` is the elif's own:\n\n    n 7 == if 1\n    elif n 0 > if a u8@ '#' == else 0 end if 2      # wrong\n    else 3 end\n\nHere `n 0 >` is the elif's whole condition, the `end` closes the chain, and `if 2` tests what the chain left.  Give the condition a word of its own:\n\n    [*, a:ptr | n:int] -> [* | bool]\n    word starts-hash? 0 > if u8@ '#' == else drop 0 end end\n\n    n 7 == if 1\n    elif a n starts-hash? if 2\n    else 3 end\n\nor, where both sides may always run, join them with `and`.\n\nAlso told is a chain that ends with an elif's empty `if end`: everything after the `elif` is its condition then, the body too.\n~~~ warning-exit-code\nwarning-exit-code\nkind: lint, off by default (-W exit-code, -W all or --lint)\n\nThe program exits with a constant outside 0..255 (-W exit-code). The kernel keeps only the low 8 bits of an exit status, so `300` exits with 44 and `256` with 0.\n~~~ warning-extern-type-check\nwarning-extern-type-check\nkind: warning\n\nA call of an extern C function has fewer values on the stack than the function's arguments. --no-extern-type-check turns it off.\n~~~ warning-global-code\nwarning-global-code\nkind: warning, on by default (off with -W no-kinds, --no-stack-check); an error under --check\n\n`&NAME` is the address of a word's code. Of a global that is not where its value is: the global's name alone puts that address, so a read or a store at `&NAME` goes to the code of the word:\n\n    global total\n    &total @           # what the word's code begins with\n    total @            # the global's value\n    total 5 !          # or 5 total!\n\nTold where a word surely reads or writes there: `@`, `!`, `u8@`, `u8!` and the like, `+!`, `cell@`, `strlen`.\n~~~ warning-idiom\nwarning-idiom\nkind: lint, off by default (-W idiom, -W all or --lint)\n\nA sequence that does nothing or never changes (-W idiom): `0 if` (the body never runs), `1 if` or `while 1 do` (always true; an endless loop is `begin ... again`), `dup drop`, `swap swap`, and a `for` loop with an empty body.\n~~~ warning-implicit-compile-only\nwarning-implicit-compile-only\nkind: warning, on by default (-W no-implicit-compile-only turns it off)\n\nA word is compile-only only because it calls a compile-only word (a word marked `compile-only`, one made compile-only so, or a compile-time built-in such as `list-new`), and it is not marked `compile-only` or `immediate` itself. The program does not reach it (where it does, the call is the error emission-compile-only-word), so nothing else says the word cannot run in the program. The warning is at the call; mark the word `compile-only`, or remove the call:\n\n    word ctw 1 end\n    compile-only\n    word twice-ctw ctw 2 * end    # compile-only only because of ctw\n\nUsing an immediate word does not count: it runs while the word is read, and only the code it emits is the word's. A call of a compile-only word that an immediate word emits is reported at the immediate word, with a note naming it.\n~~~ warning-kinds\nwarning-kinds\nkind: an error where a word is given what it cannot take, else a warning (an error under --check); off with -W no-kinds, --no-stack-check\n\nA value of one kind is where another is asked. Kinds come from effects (`fd:Fd`), `let` names (`let p:Point in`), `as`, struct fields and literals; a value whose kind is not known fits everywhere, and kinds make no code:\n\n    type Fd int\n    [* | fd:Fd] -> [*]\n    word fd_close close drop end\n    word f let n:int in n fd_close end end    # an int where an Fd is asked\n\nA number literal fits any kind made over an integer, `ptr` and a struct's pointer fit each other, and the literal 0 fits a pointer. `n as Fd` says that the value is one. The arithmetic of integers warns on a float (`f+` adds floats) and on two addresses, and `if` on a float.\n\nThe effect of a word that takes a quotation or a word's address says what it calls it with, `cmp:(int int -> int)`: the kinds in the code given are checked against that. See `kind` in docs/reference/kinds.md.\n~~~ warning-local-address\nwarning-local-address\nkind: warning, on by default (off with -W no-kinds, --no-stack-check); an error under --check\n\nThe address of a local (`&x` of a `let` name) is still on the stack where its block ends or the word returns. The local's cell is then free for the next block or call, so a read through the address gives something else:\n\n    word f 1 let x in &x end @ puti cr end    # x's cell is gone at `end`\n\nUse the address inside the block, or return the value. For memory that lives longer, use `alloc` or a global.\n~~~ warning-local-hides-word\nwarning-local-hides-word\nkind: warning, on by default (-W no-local-hides-word turns it off)\n\nIn a `let` block NAME! sets the local NAME and NAME+! adds to it, also where a word of that name exists, of a library, of the program or of a global NAME. The local is what is meant most of the time, but not always, and the word is out of reach there:\n\n    [* | n:int] -> [*]\n    word tally! ... end\n    word f let tally in 1 tally! end end    # sets the local, tally! is not called\n\nGive the local another name. The word can then be called, and a reader sees which of the two it is. A library's locals are not reported for the words of the program.\n~~~ warning-main-effect\nwarning-main-effect\nkind: lint, off by default (-W main-effect, -W all or --lint)\n\n`main`'s effect says it leaves something other than one item (-W main-effect). The program's exit code is the top cell `main` leaves, and 0 when it leaves nothing.\n~~~ warning-maybe\nwarning-maybe\nkind: warning, on by default (-W no-maybe turns it off)\n\nA result that may be 0 (nothing found) or an error (a negative number), as the word's effect says with `T|0` or `T|Err`, is used before anything asked which it is: as an address, in arithmetic, or given to a word that wants what is there.\n\n    [* | int] -> [* | ptr|0]\n    word find-price 3 == if price else 0 end end\n\n    word show 3 find-price @ puti end              # reads address 0 when there is none\n    word show 3 find-price dup if @ puti else drop end end\n\nA comparison with a number, an `if`, `while`, `not`, `match`, `is?`, `and-if` and an `assert-...` are tests. A word that returns the value says so itself: `[* | int] -> [* | ptr|0]`. Where you know that it is there, write `as`: `3 find-price as ptr @`. -W maybe=all looks at the library's words too. The check is silent where it is not certain: see \"A result that may be missing\" in docs/reference/compilation.md.\n~~~ warning-memory\nwarning-memory\nkind: warning, on by default for memory freed twice or used after (-W no-memory turns it off); the rest with -W memory, which -W all does not turn on\n\nMemory that is used after it was freed, freed twice, or never freed: on one way through a word that frees it on another, or in each round of a loop (-W memory). Also a string literal that is freed, or a word's own buffer: the result of a word with `tmp` in its effect, such as int>str. With -W memory=all also memory that a word makes, does not return, store or give away, and never frees. What a called word does with its inputs is found from its code, or said by `own` in its effect. What a word leaves that runs a limited number of times (main, and what only main calls) is not told, as the memory goes with the program, but what is lost in each round of a loop is, unless a number in the code says that there are fewer than 16. -W memory=all ends with how many words could not be followed (with -v: which, and why):\n\n    word greet\n        let n in\n            n int>str \" times\" str_cat let a k in\n                n 0 < if ret end             # a is not freed here\n                a k puts a k str_free\n            end\n        end\n    end\n\nFree it on each way (`defer a k str_free end` does), or return it with `own` in the effect.\n~~~ warning-memory-marks\nwarning-memory-marks\nkind: warning, off by default (-W memory=marks)\n\nAn effect without `own` where the word returns new memory or frees an input, or with it where it does not. See \"Who frees it\" in docs/reference/definitions.md.\n~~~ warning-modifier\nwarning-modifier\nkind: warning\n\nA modifier defined with ct-modifier-define warned about the definition it was written with (its handler called ct-modifier-warning). The message is the handler's, and the warning is at the modifier. --Werror makes it an error.\n~~~ warning-must-use\nwarning-must-use\nkind: warning, on by default (-W no-must-use turns it off; an error under --check)\n\nThe result of a word marked must-use (one that allocates what it returns, for example), or of a word whose effect says that it can fail (its last result is an `Err`), is dropped right after the call. Handle the result, or drop it on purpose with `ignore`, which is `drop` with no warning:\n\n    \"out.txt\" O_RDONLY 0 open_file ?ret # the descriptor; an error goes to the caller\n    close ignore                         # the close's error not wanted\n\nThe warning is at the drop. --check makes it an error.\n~~~ warning-null-read\nwarning-null-read\nkind: warning, on by default (-W no-null-read turns it off)\n\nOne side of an `and` or `or` tests whether a pointer is 0 and the other reads through it. Both sides always run, so it is read when it is 0 too:\n\n    n 0 != n.value@ 2 == and                 # crashes when n is 0\n    n 0 != and-if n.value@ 2 == end          # reads n only when it is not 0\n    n 0 == or-if n.value@ 2 == end           # the same for an `or`\n\n`and-if` and `or-if` are of short_circuit.sl.\n~~~ warning-redefine\nwarning-redefine\nkind: warning, off by default (-W redefine or -W all)\n\nA word is defined again (-W redefine). The later definition replaces the earlier one for code compiled after it, unless the earlier one has a higher `priority`.\n~~~ warning-return-stack\nwarning-return-stack\nkind: warning\n\n--check-rstack's static check: a word's paths leave the return stack unbalanced (a >r without its r>).\n~~~ warning-self-recursion\nwarning-self-recursion\nkind: lint, off by default (-W self-recursion, -W all or --lint)\n\nA word calls itself before any branch or `ret` (-W self-recursion). The call is compiled as a tail jump, so the word loops forever instead of overflowing the return stack:\n\n    word f f end\n\nGuard the recursive call with a condition.\n~~~ warning-skipped-else\nwarning-skipped-else\nkind: warning, on by default (-W no-skipped-else turns it off)\n\nAn `else` stands alone on a line of the text an `ifdef` or `ifndef` leaves out, and belongs to no `if`. The other branch of an ifdef begins with `elsedef`; an `else` is a part of the text left out, so neither branch is compiled:\n\n    ifdef FAST\n    word step 8 end\n    elsedef\n    word step 1 end\n    endif\n~~~ warning-stack-check\nwarning-stack-check\nkind: warning\n\nA call takes more values than the calling word has on its stack at that point (main starts empty, a word with an effect with its inputs), or a word with a declared effect leaves another number of values. --no-stack-check turns it off.\n~~~ warning-stack-checkpoint\nwarning-stack-checkpoint\nkind: warning, on by default (off with --no-stack-check); an error under --check\n\nThe stack is not what a checkpoint says. A comment `#: [*, a | b:KIND]` in a word lists the word's own cells at that place (its inputs too), the top one last; an item with a kind is checked against the cell's and gives it to a cell whose kind is not known:\n\n    [*, w:int | h:int] -> [* | a:int]\n    word area\n        over over    #: [*, w, h, w | h]\n        * nip nip    #: [* | a:int]\n    end\n\nAfter `...` only the cells on top are listed (`#: [*, ... | s:str]`). A word the stack check does not follow (one with a runtime `match`, one whose effect varies) has no checkpoints: the depth is not known there.\n~~~ warning-stack-effect\nwarning-stack-effect\nkind: warning\n\nThe stack-effect check: a word's paths leave different depths, its net effect is not what the effect above it (or a declared one) says, or it reaches deeper than the inputs it lists. A loop whose body takes or leaves cells, a number of times nobody knows, is told too, when the effect gives fixed numbers or a round takes the caller's cells; a word that takes or leaves as many cells as a count says has `...` in its effect.\n\nCode given to a word (`q( ... )`, `&WORD`) is told when it takes or leaves another number of cells than the word's effect says it is called with, `cmp:(int int -> int)`, or the type of a struct's field, `field done ptr(int -> )`. --no-stack-check turns the check off.\n~~~ warning-unreachable\nwarning-unreachable\nkind: lint, off by default (-W unreachable, -W all or --lint)\n\nCode follows `ret`, or a call of `exit`, `die`, `abort` or `abort_msg`, in the same block (-W unreachable). It never runs:\n\n    word f 1 ret 2 end\n~~~ warning-unused\nwarning-unused\nkind: lint, off by default (-W unused, -W all or --lint)\n\nA word defined in the program's own files is never used (-W unused): no definition calls it and its name appears nowhere else in those files.  Words that a macro or compile-time code made and named are left out (a struct is named as one), and so are words tagged \"used\" (ct-def-tag), as those with test.sl's `test` after their end.\n~~~ warning-unused-import\nwarning-unused-import\nkind: lint, off by default (-W unused-import, -W all or --lint)\n\nNo word, macro or constant defined by an imported file (or the files it imports) is named in the file that imports it (-W unused-import).\n"
end
# END DIAGNOSTIC EXPLAIN

# --explain CODE: the code's text printed (exit 0), or an error
# naming the closest code (exit 2).
[*, addr:ptr | n:int] -> [*]
word explain
    dg-explain 0 0 99
    let ca cn ta tn best bn bd in
        cn 3 / 1 max 3 min
        let lim in
            0
            let i in
                while i tn < do
                    # (a line "~~~ CODE", the text up to the next)
                    ta i + 4 + 0
                    let na nl in
                        while na nl + u8@ '\n' != do 1 nl+! end
                        na nl + 1 + 0
                        let xa xl in
                            while xa xl + ta tn + < and-if xa xl + 3 "~~~" s= not end do
                                1 xl+!
                            end
                            na nl ca cn s= if
                                1 xa xl write-all 0 exit
                            end
                            ca cn na nl lim osa
                            let d in
                                d bd < or-if
                                    d bd == bn 0 > and and-if na nl best bn strcmp 0 < end
                                end
                                if na best! nl bn! d bd! end
                            end
                            xa xl + ta - i!
                        end
                    end
                end
            end
            ct-tb-n @
            let s in
                "error: unknown diagnostic code '" tb-append ca cn tb-append "'" tb-append
                bd lim <= if
                    "; did you mean '" tb-append best bn tb-append "'?" tb-append
                end
                "\n" tb-append
                2 ct-tb s + ct-tb-n @ s - write-all
            end
            2 exit
        end
    end
end

# The tables of errors: a message's code (the first code whose text it
# contains), a code's category, and a code's note and helps.
[*] -> [*, ptr | int]
word dg-needles
    "unterminated string literal\tlexer-unterminated-string\ninteger division overflow or division by zero\tct-argument-invalid\nunclosed definition at EOF\tparser-definition-unclosed\n' without a matching '\tparser-control-underflow\n' outside a loop\tparser-loop-control-outside-loop\ndefinition name missing after\tparser-definition-name-missing\nunterminated macro definition\tparser-macro-unterminated\nduring emission\temission-unknown-word\ncompile-time only and cannot be used at runtime\temission-compile-only-word\nunknown word '\tct-word-unavailable\nhas no compile-time definition\tct-word-unavailable\nstack underflow\tct-stack-underflow\nis compile-time only and cannot be used at runtime\temission-compile-only-word\nstatic assertion failed\tstatic-assertion-failed\nused outside of a for loop\tct-loop-index-unavailable\nis runtime-only\tct-runtime-only-target\ncould not be run at compile time\tct-asm-failed\nexpected integer on compile-time stack\tct-argument-type\nexpected string on compile-time stack\tct-argument-type\n expects \tct-argument-type\nunexpected 'end'\tparser-unexpected-end\nparser-control-mismatch\tparser-control-mismatch\nparser-definition-name-missing\tparser-definition-name-missing\nparser-loop-control-outside-loop\tparser-loop-control-outside-loop\nparser-control-underflow\tparser-control-underflow\nparser-unexpected-end\tparser-unexpected-end\nmacro-signature-invalid\tmacro-signature-invalid\nlexer-unterminated-string\tlexer-unterminated-string\nparser-py-invalid\tparser-py-invalid\nmatch-pattern-invalid\tmatch-pattern-invalid\ndefinition-source-invalid\tdefinition-source-invalid\nct-runtime-only-target\tct-runtime-only-target\ndefinition-owned\tdefinition-owned\nevent-handler-failed\tevent-handler-failed\nevent-stream-output-failed\tevent-stream-output-failed\nmacro-expansion-limit\tmacro-expansion-limit\nemission-main-missing\temission-main-missing\nct-rstack-unbalanced\tct-rstack-unbalanced\nrewrite-expansion-limit\trewrite-expansion-limit\nreference-unknown\treference-unknown\nevent-bus-disabled\tevent-bus-disabled\nemission-op-unsupported\temission-op-unsupported\ntoken-hook-handler-invalid\ttoken-hook-handler-invalid\nexpects a RewriteHandle\trewrite-handle-invalid\nexpects a TokenHookHandle\tlanguage-pack-handle-invalid\nsyntax-escape-invalid\tsyntax-escape-invalid\nsyntax-binding-unbound\tsyntax-binding-unbound\nloops close with 'again'\tparser-control-mismatch\nparser-directive-invalid\tparser-directive-invalid\nemission-top-level-form\temission-top-level-form\nnested definitions are not supported\tparser-nested-definition\nunclosed control structure\tparser-control-unclosed\nnot enough macro parameters\tmacro-insufficient-arguments\n[frontend-header-invalid]\tfrontend-header-invalid\n[frontend-implementation-unavailable]\tfrontend-implementation-unavailable\n[frontend-entry-unavailable]\tfrontend-entry-unavailable\n[frontend-entry-failed]\tfrontend-entry-failed\n[frontend-invalid-result]\tfrontend-invalid-result\n[import-malformed]\timport-malformed\n[import-unresolved]\timport-unresolved\n"
end

[*] -> [*, ptr | int]
word dg-cats
    "c-header-effect\tcompilation_error\tcompile\nc-header-name\tcompilation_error\tcompile\ncimport-unreadable\timport_error\timport\ncompilation-aborted\tcompilation_error\tcompile\ncompilation-failed\tcompilation_error\tcompile\nct-argument-invalid\tct_execution_error\tct-execution\nct-argument-type\tct_execution_error\tct-execution\nct-asm-failed\tct_execution_error\tct-execution\nct-collection-empty\tct_execution_error\tct-execution\nct-control-flow-invalid\tct_execution_error\tct-execution\nct-diagnostic-raised\tct_diagnostic\tct-diagnostic\nct-event-handler-invalid\tct_execution_error\tct-execution\nct-extern-unavailable\tct_execution_error\tct-execution\nct-index-out-of-range\tct_execution_error\tct-execution\nct-jit-failed\tct_execution_error\tct-execution\nct-loop-index-unavailable\tct_execution_error\tct-execution\nct-map-immutable\tct_execution_error\tct-execution\nct-map-key-invalid\tct_execution_error\tct-execution\nct-memory-fault\tct_execution_error\tct-execution\nct-memory-limit\tct_execution_error\tct-execution\nct-parser-error-raised\tparser_error\tparse\nct-recursion-limit\tct_execution_error\tct-execution\nct-rstack-unbalanced\tct_execution_error\tct-execution\nct-runtime-call-invalid\tct_execution_error\tct-execution\nct-runtime-only-target\tct_execution_error\tct-execution\nct-stack-overflow\tct_execution_error\tct-execution\nct-stack-underflow\tct_execution_error\tct-execution\nct-time-limit\tct_execution_error\tct-execution\nct-uncaught-throw\tct_execution_error\tct-execution\nct-word-failed\tct_execution_error\tct-execution\nct-word-unavailable\tct_execution_error\tct-execution\ndefinition-argument-invalid\tdefinition_error\tdefinition\ndefinition-argument-type\tdefinition_error\tdefinition\ndefinition-const-invalid\tdefinition_error\tdefinition\ndefinition-flags-conflict\tdefinition_error\tdefinition\ndefinition-kind-invalid\tdefinition_error\tdefinition\ndefinition-modifier-error\tdefinition_error\tdefinition\ndefinition-modifier-invalid\tdefinition_error\tdefinition\ndefinition-owned\tdefinition_error\tdefinition\ndefinition-pure-error\tdefinition_error\tdefinition\ndefinition-source-invalid\tdefinition_error\tdefinition\ndefinition-unknown\tdefinition_error\tdefinition\neffect-invalid\tdefinition_error\tdefinition\neffect-wrong\tdefinition_error\tdefinition\nembed-unresolved\timport_error\timport\nemission-bss-list-invalid\temission_error\temit\nemission-compile-only-word\temission_error\temit\nemission-early-return-depth\temission_error\temit\nemission-entry-mode-invalid\temission_error\temit\nemission-extern-signature\temission_error\temit\nemission-extern-variadic-count\temission_error\temit\nemission-inline-invalid\temission_error\temit\nemission-main-missing\temission_error\temit\nemission-op-unsupported\temission_error\temit\nemission-symbol-collision\temission_error\temit\nemission-top-level-form\temission_error\temit\nemission-unknown-word\temission_error\temit\nemit-no-input\tct_execution_error\tct-execution\neval-sandboxed\tct_execution_error\tct-execution\nevent-bus-disabled\tct_execution_error\tct-execution\nevent-handler-failed\trecovery_error\trecovery\nevent-stream-output-failed\tevent_stream_error\tevent-stream\nextern-type-invalid\tct_execution_error\tct-execution\nformat-kind-unknown\tcompilation_error\tcompile\nformat-show-missing\tcompilation_error\tcompile\nfrontend-entry-failed\tfrontend_error\tfrontend-entry\nfrontend-entry-unavailable\tfrontend_error\tfrontend-entry\nfrontend-header-invalid\tfrontend_error\tfrontend-header\nfrontend-implementation-unavailable\tfrontend_error\tfrontend-load\nfrontend-invalid-result\tfrontend_error\tfrontend-entry\nimport-malformed\timport_error\timport\nimport-unreadable\timport_error\timport\nimport-unresolved\timport_error\timport\nintegrity-check-failed\ttooling_error\ttooling\ninternal-ct-exception\tinternal_error\tinternal\ninternal-ct-vm\tinternal_error\tinternal\ninternal-emitter\tinternal_error\tinternal\ninternal-frontend-marker\tinternal_error\tinternal\ninternal-import-directive\tinternal_error\tinternal\ninternal-no-preloaded-source\tinternal_error\tinternal\ninternal-optimizer\tinternal_error\tinternal\ninternal-parser\tinternal_error\tinternal\nkind-float-late\tcompilation_error\tcompile\nkind-float-word\tcompilation_error\tcompile\nlanguage-pack-handle-invalid\tlanguage_pack_error\tlanguage-pack\nlanguage-pack-invalid\tlanguage_pack_error\tlanguage-pack\nlanguage-pack-metadata-invalid\tlanguage_pack_error\tlanguage-pack-metadata\nlanguage-pack-unknown\tlanguage_pack_error\tlanguage-pack\nlet-field-unknown\tparser_error\tparse\nlexer-integer-out-of-range\tlexer_error\tparse\nlexer-invalid-char-literal\tlexer_error\ttokenize\nlexer-invalid-escape\tlexer_error\ttokenize\nlexer-unterminated-char\tlexer_error\ttokenize\nlexer-unterminated-string\tlexer_error\ttokenize\nmacro-body-invalid\tmacro_error\tmacro-definition\nmacro-context-unavailable\tmacro_error\tmacro-definition\nmacro-expansion-limit\tmacro_error\tmacro-expansion\nmacro-insufficient-arguments\tmacro_error\tmacro-arguments\nmacro-signature-invalid\tmacro_error\tmacro-expansion\nmatch-no-clause\tmacro_error\tmatch\nmatch-pattern-invalid\tmacro_error\tmatch\nmatch-runtime\temission_error\temit\nparser-asm-invalid\tparser_error\tparse\nparser-asm-operand-clash\tparser_error\tparse\nparser-asm-operand-count\tparser_error\tparse\nparser-asm-operand-register\tparser_error\tparse\nparser-bss-list-invalid\tparser_error\tparse\nparser-control-frame-invalid\tparser_error\tparse\nparser-control-mismatch\tparser_error\tparse\nparser-control-unclosed\tparser_error\tparse\nparser-control-underflow\tparser_error\tparse\nparser-defer-effect\tparser_error\tparse\nparser-defer-invalid\tparser_error\tparse\nparser-definition-name-missing\tparser_error\tparse\nparser-definition-name-reserved\tparser_error\tparse\nparser-definition-scan-failed\tparser_error\tparse\nparser-definition-terminator\tparser_error\tparse\nparser-definition-unclosed\tparser_error\tparse\nparser-directive-invalid\tparser_error\tparse\nparser-early-return-invalid\tparser_error\tparse\nparser-effect-clause-invalid\tparser_error\tparse\nparser-extern-invalid\tparser_error\tparse\nparser-fill-unavailable\tparser_error\tparse\nparser-form-removed\tparser_error\tparse\nparser-kind-invalid\tparser_error\tparse\nparser-label-invalid\tparser_error\tparse\nparser-let-invalid\tparser_error\tparse\nparser-literal-invalid\tparser_error\tparse\nparser-loop-control-outside-loop\tparser_error\tparse\nparser-loop-index-invalid\tparser_error\tparse\nparser-macro-unterminated\tparser_error\tparse\nparser-nested-definition\tparser_error\tparse\nparser-priority-invalid\tparser_error\tparse\nparser-py-invalid\tparser_error\tparse\nparser-struct-invalid\tparser_error\tparse\nparser-unexpected-end\tparser_error\tparse\nparser-unexpected-eof\tparser_error\tparse\nparser-word-pointer-invalid\tparser_error\tparse\nplugin-invalid\tpreprocessor_error\timport\nplugin-not-found\timport_error\timport\npreprocessor-directive-invalid\tpreprocessor_error\tpreprocess\npreprocessor-flags-invalid\tpreprocessor_error\tpreprocess\npreprocessor-unterminated-conditional\tpreprocessor_error\tpreprocess\nprogram-rounds-exceeded\tcompilation_error\tcompile\npy-definition-failed\tct_execution_error\tct-execution\nrecovery-module-removed\trecovery_error\trecovery\nrecovery-operation-unavailable\trecovery_error\trecovery\nrecovery-restore-point-invalid\trecovery_error\trecovery\nrecovery-retry-limit-exceeded\trecovery_error\trecovery\nreference-unknown\treference_error\tlint\nrewrite-control-invalid\trewrite_error\trewrite-control\nrewrite-expansion-limit\trewrite_error\trewrite-application\nrewrite-guard-failed\trewrite_error\trewrite-guard\nrewrite-handle-invalid\trewrite_error\trewrite-mutation\nrewrite-input-invalid\trewrite_error\trewrite-input\nrewrite-loop-detected\trewrite_error\trewrite-loop\nrewrite-max-steps\trewrite_error\trewrite-max-steps\nrewrite-mutation-invalid\trewrite_error\trewrite-mutation\nrewrite-name-invalid\trewrite_error\trewrite-registration\nrewrite-pattern-invalid\trewrite_error\trewrite-registration\nrewrite-query-ambiguous\trewrite_error\trewrite-query\nrewrite-query-invalid\trewrite_error\trewrite-query\nsource-cursor-eof\treader_error\tfrontend-source\nsource-cursor-invalid-argument\tfrontend_error\tfrontend-source\nstatic-assertion-failed\tct_execution_error\tct-execution\nstruct-fill-invalid\tct_execution_error\tct-execution\nsyntax-binding-unbound\tct_execution_error\tct-execution\nsyntax-escape-invalid\tlexer_error\tquotation\nsyntax-quotation-runtime\temission_error\temit\nsyntax-splice-invalid\tct_execution_error\tct-execution\nsyntax-unterminated-quotation\tlexer_error\tquotation\nsyntax-unterminated-text\tlexer_error\tquotation\ntoken-hook-failed\tlexer_error\ttoken-hook\ntoken-hook-handler-invalid\tlexer_error\ttoken-hook\ntokenizer-config-invalid\tct_execution_error\tct-execution\ntool-unavailable\ttooling_error\ttooling\nwarning-address-zero\tpromoted_warning\twarning\nwarning-bare-types\tpromoted_warning\twarning\nwarning-divide-by-zero\tpromoted_warning\twarning\nwarning-effect-missing\tpromoted_warning\twarning\nwarning-elif-condition\tpromoted_warning\twarning\nwarning-exit-code\tpromoted_warning\twarning\nwarning-global-code\tpromoted_warning\twarning\nwarning-idiom\tpromoted_warning\twarning\nwarning-implicit-compile-only\tpromoted_warning\twarning\nwarning-kinds\tpromoted_warning\twarning\nwarning-local-address\tpromoted_warning\twarning\nwarning-local-hides-word\tpromoted_warning\twarning\nwarning-main-effect\tpromoted_warning\twarning\nwarning-maybe\tpromoted_warning\twarning\nwarning-memory\tpromoted_warning\twarning\nwarning-memory-marks\tpromoted_warning\twarning\nwarning-modifier\tpromoted_warning\twarning\nwarning-must-use\tpromoted_warning\twarning\nwarning-null-read\tpromoted_warning\twarning\nwarning-redefine\tpromoted_warning\twarning\nwarning-self-recursion\tpromoted_warning\twarning\nwarning-skipped-else\tpromoted_warning\twarning\nwarning-stack-checkpoint\tpromoted_warning\twarning\nwarning-unreachable\tpromoted_warning\twarning\nwarning-unused\tpromoted_warning\twarning\nwarning-unused-import\tpromoted_warning\twarning\n"
end

[*] -> [*, ptr | int]
word dg-helps
    "parser-unexpected-eof\tthe parser reached end-of-file before closing the current construct\tadd the missing closing token such as `end`, `;`, `}`, `)`, or `]`\t\nlexer-unterminated-string\tstring literal started but was never closed\tadd a closing double quote (\")\tescape embedded quotes inside strings\nlexer-invalid-escape\t\tthe escapes are \\n \\t \\r \\0 \\e \\a \\b \\f \\v \\\\ \\\", \\xHH (a byte) and \\u{H...} (a character)\tfor a backslash itself (a regex) write two: `\\\\d`\nparser-unexpected-end\t`end` must close an active definition or control block\tremove this `end` or add its matching opener earlier\tcheck nesting around `if`/`else`/`for`/`while`/`begin`/`word`\nparser-control-underflow\ta control keyword appeared without a matching opener\tensure `else` follows an `if`, and `do` follows `while`\tcheck that every control block starts before it is closed\nparser-control-mismatch\ta control keyword tried to close a different control frame\tverify proper control flow order: `while ... do ... end`, `if ... else ... end`, `for ... end`\tcheck source location notes for where the block was opened\nparser-macro-unterminated\tmacro declarations must end with ';'\tadd ';' at the end of the macro body\t\nparser-definition-unclosed\ta definition was opened but not closed before end-of-file\tadd a matching `end` for the current definition\t\nparser-control-unclosed\tcontrol-flow blocks must be explicitly closed\tadd missing `end` tokens for open `if`/`else`/`for`/`while`/`begin` blocks\t\nparser-priority-invalid\tpriority directives must be immediately followed by a definition\tplace `word`, `:asm`, `:py`, or `extern` right after `priority`\t\nct-loop-index-unavailable\t`i` is only valid while executing an active `for ... end` loop body\tmove `i` into the body of a `for ... end` loop\tif you need a manual counter, track it in a variable\nct-stack-underflow\ta compile-time word popped more values than were available\tcheck the stack effect of preceding words\tadd missing literals/values before this operation\nemission-unknown-word\t\tcheck spelling and ensure the word is defined/imported before use\tif this word is compile-time only, avoid calling it from runtime code\nemission-compile-only-word\tcompile-time-only words cannot be emitted into runtime code\treplace with a runtime word, or run the caller at compile time\tremove `compile-only` if runtime use is intended\nemission-extern-variadic-count\tvariadic extern lowering requires an explicit literal variadic arg count\tpush a literal count before the variadic extern word\texample: `2 printf` means two extra variadic arguments\nemission-extern-signature\textern signature metadata does not match declared stack arity\talign extern type list length with declared input count\t\ninternal-emitter\tthe emitter encountered an IR node it cannot lower\tcheck preceding macro/rewrite output for malformed ops\t\ninternal-parser\tthe parser raised an unexpected internal exception\tre-run with a minimal reproduction and report this as a compiler bug\t\ninternal-ct-exception\tunexpected exception while executing compile-time code\tre-run with a reduced repro and report this as a compiler bug\t\nprogram-rounds-exceeded\ta program.parsed or program.checked handler runs again after each round that added source or replaced a body\tdo that once: test `ct-def-exists?`, or look at the event's `round` or `added`, and replace a body only when it changes\t\n"
end

# Field i (from 0) of the line at tab-a (fields
# separated by tabs).
[*, tab-a:ptr, tab-n:int | i:int] -> [*, addr:ptr | n:int]
word tab-field
    let a n i in
        begin
            i 0 == if
                0
                let k in
                    while k n < and-if a k + u8@ dup '\t' != swap '\n' != and end do
                        1 k+!
                    end
                    a k ret
                end
            end
            while n 0 > and-if a u8@ '\t' != end do
                1 a+! -1 n+!
            end
            1 a+! -1 n+!
            -1 i+!
        again
    end
end

# The line whose first
# field is the key.
[*, tab-a:ptr, tab-n:int, key-a:ptr | key-n:int] -> [*, line-a:any, line-n:any | bool]
word tab-find
    let ta tn ka kn in
        begin
            tn 0 <= if
                0 0 0 ret
            end
            0
            let k in
                while k tn < and-if ta k + u8@ '\n' != end do
                    1 k+!
                end
                ta k 0 tab-field ka kn s= if
                    ta k 1 ret
                end
                k 1 + ta+!
                tn k - 1 - tn!
            end
        again
    end
end

# --check-integrity: l2s's own tables hold what its code relies on
# (each diagnostic code registered once, --explain knows each).
[*] -> [*]
word check-integrity
    0 dg-cats
    let bad ta tn in
        begin
            tn 0 <= if break end
            0
            let k in
                while k tn < and-if ta k + u8@ '\n' != end do 1 k+! end
                ta k 0 tab-field
                let ca cn in
                    # (registered again further on?)
                    ta k + tn k -
                    let ra rn in
                        while rn 0 > do
                            1 ra+! -1 rn+!
                            0
                            let j in
                                while j rn < and-if ra j + u8@ '\n' != end do 1 j+! end
                                ra j 0 tab-field ca cn s= if
                                    ct-tb-n @
                                    let s in
                                        "[integrity] code '" tb-append ca cn tb-append "' is registered twice\n" tb-append
                                        2 ct-tb s + ct-tb-n @ s - write-all ct-tb-n s !
                                    end
                                    1 bad+!
                                end
                                j ra+! rn j - rn!
                            end
                        end
                    end
                    ct-tb-n @
                    let s in
                        "~~~ " tb-append ca cn tb-append '\n' tb-byte
                        dg-explain ct-tb s + ct-tb-n @ s - has-text? not if
                            ct-tb-n s !
                            "[integrity] --explain does not know '" tb-append ca cn tb-append "'\n" tb-append
                            2 ct-tb s + ct-tb-n @ s - write-all
                            1 bad+!
                        end
                        ct-tb-n s !
                    end
                end
                k 1 + ta+! tn k - 1 - tn!
            end
        again
        bad if 1 exit end
        1 "ok\n" syscall.write drop 0 exit
    end
end

# The system's text of an error.
[* | errno:int] -> [*, addr:ptr | n:int]
word errno-text
    match
        [2] => "No such file or directory" [13] => "Permission denied" [20] => "Not a directory"
        [21] => "Is a directory" [30] => "Read-only file system" [16] => "Device or resource busy"
        [39] => "Directory not empty" [1] => "Operation not permitted"
        [_] => "Input/output error"
    end
end
