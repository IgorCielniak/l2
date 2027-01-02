# Of l2s.sl, the compiler: what everything stands on: machine code run, memory, the cells of
# the compile's state, output, and how a compile ends at an error (the errors with a place
# in the source are in l2s_messages.sl).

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

# A fault's handler (SIGSEGV, SIGBUS, SIGFPE, SIGILL): the word in fault-word runs, on
# the signal's stack (it does not return).  Compile-time code may have put
# anything in the registers of the stacks: one that points elsewhere is set.
[*] -> [*]
:asm fault-entry {
    and rsp, -16
    mov rax, [rsi + 16]
    mov [rel v_fault_addr], rax
    mov [rel v_fault_sig], rdi
    lea rax, [rel dstack]
    lea rcx, [rel dstack_top]
    cmp r12, rax
    jb .data
    cmp r12, rcx
    jbe .data_good
.data:
    lea r12, [rcx - 4096]
.data_good:
    lea rax, [rel rstack]
    lea rcx, [rel rstack_top]
    cmp r13, rax
    jb .ret
    cmp r13, rcx
    jbe .ret_good
.ret:
    lea r13, [rcx - 4096]
.ret_good:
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

# Where the heap's regions are made: one after another in a mapping of large pages (a page
# costs as much as ten small ones, of its 512).
global heap-next
global heap-end
const HEAP_ROOM 0x1000000000

# size bytes of zeros, or 0 when there are none: the standard library's, for its heap.
[* | size:int] -> [* | own addr:ptr|0]
priority 1
word try_alloc
    let n in
        heap-end @ 0 == if
            1 heap-end!
            0 HEAP_ROOM 3 0x4022 -1 0 syscall.mmap let at in
                at 0 > if
                    at HEAP_ROOM 14 syscall.madvise drop
                    at 0x1fffff + -0x200000 band heap-next! at HEAP_ROOM + heap-end!
                end
            end
        end
        n 4095 + -4096 band let room in
            n 1048576 >= and-if heap-end @ heap-next @ - room >= end if heap-next @ dup room + heap-next! ret end
        end
        0 n 3 34 -1 0 syscall.mmap dup 0 < if drop 0 end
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

global map-next             # where own-map maps next (0: anywhere)

# n bytes of zeros in a mapping of l2s's own, one after another in the zone (a
# negative errno).
[* | n:int] -> [* | addr:ptr]
word own-map
    let n in
        map-next @ if
            map-next @ n 0x200000 >= if 0x1fffff + -0x200000 band end
            let at in
                at n 3 0x104022 -1 0 syscall.mmap
                dup at == if n 4095 + -4096 band at + map-next! ret end
                dup 0 > if n syscall.munmap end drop
                0 map-next!
            end
        end
        0 n 3 0x4022 -1 0 syscall.mmap
    end
end

# n bytes of zeros in a mapping of their own (kept): a table's, whose pages
# cost nothing until they are used.  Before them the mapping's size and
# the one made before it, for libl2's contexts (ctxfree).
[* | n:int] -> [* | addr:ptr]
word zero-pages
    Mapping.size +
    let n in
        n own-map
        dup 0 < if "out of memory" l2s-die end
        dup n Mapping.bytes! dup zp-last@ Mapping.prev! dup zp-last!
        Mapping.size +
    end
end

# As zero-pages, given pages of 2 MiB as they are used, where the kernel
# has them: a mapping of whole ones, told so before its first use.
[* | n:int] -> [* | addr:ptr]
word huge-pages
    Mapping.size + 0x1fffff + -0x200000 band
    let n in
        n own-map
        dup 0 < if "out of memory" l2s-die end
        dup n 14 syscall.madvise drop
        dup n Mapping.bytes! dup zp-last@ Mapping.prev! dup zp-last!
        Mapping.size +
    end
end

# The room of a table that grows: zeros in a mapping of its own (kept), of
# 1 GiB, else 64 MiB, else 4 MiB, whose pages cost nothing until they are
# used.  Its last page is a guard: a table that fills it stops l2s with its
# name (on-fault).
[*, name:ptr | name-len:int] -> [* | addr:ptr]
word grow-table
    0x40000000 gt-map-try dup if nip nip ret end drop
    0x4000000 gt-map-try dup if nip nip ret end drop
    0x400000 gt-map-try dup if nip nip ret end drop
    2drop "out of memory" l2s-die
end

# grow-table with a mapping of that size (0: it cannot be mapped).  Before
# the table: zero-pages' cells, the mapping of the table made before it, its
# name.
[*, name:ptr, name-len:int | size:int] -> [*, name:ptr, name-len:int | addr:ptr]
word gt-map-try
    let a n size in
        a n
        size own-map
        dup 0 < if drop 0 ret end
        dup size + 4096 - 4096 0 syscall.mprotect drop
        # (left out of a core dump: a crash's dump walks none of it)
        dup size 16 syscall.madvise drop
        dup size Mapping.bytes! dup zp-last@ Mapping.prev! dup zp-last!
        dup gt-last @ TableMapping.prev! dup gt-last swap !
        dup a TableMapping.name! dup n TableMapping.name_len!
        TableMapping.size +
    end
end

# The table that grows whose guard page the address is in (0 0: none).
[* | addr:ptr] -> [*, name:any | name-len:int]
word gt-guard-name
    let at in
        gt-last @
        while dup 0 != do
            dup dup Mapping.bytes@ + 4096 - at swap - 4096 u< if dup TableMapping.name@ swap TableMapping.name_len@ ret end
            TableMapping.prev@
        end
        0
    end
end

var zp-last:Mapping             # zero-pages' last mapping (0: none)
var gt-last                     # grow-table's last mapping (0: none)

# What argc, argv and envp give.
[*, argc:int:rax | argv:any:rcx] -> [*]
:asm im-set-args {
    extern sys_argc
    extern sys_argv
    mov [rel sys_argc], rax
    mov [rel sys_argv], rcx
}
;

# A copy of n arguments, the environment and the auxiliary vector after it, laid
# out as the kernel does, the texts too: what l2s and the session's code keep of
# them stays where it is in an image.  (Not the variable :open starts it with.)
[*, n:int, av:ptr | env:ptr] -> [* | argv:ptr]
word im-args
    let n av env in
        0 0
        let bytes k in
            n for i in av i 8 * + @ strlen 1 + bytes+! end
            env
            while dup @ do dup @ strlen 1 + bytes+! 1 k+! 8 + end
            8 + 0
            let aux na in
                while aux na 16 * + @ do 1 na+! end
                n k + 2 + 8 * na 1 + 16 * + dup bytes + zero-pages
                let vectors block in
                    block vectors + block
                    let text at in
                        n for i in
                            av i 8 * + @ dup strlen 1 +
                            let a len in a text len copy-bytes at text ! 8 at+! len text+! end
                        end
                        8 at+!
                        while env @ do
                            env @ dup strlen 1 +
                            let a len in
                                a len "L2_REPL_OPEN=" starts_with? not if
                                    a text len copy-bytes at text ! 8 at+! len text+!
                                end
                            end
                            8 env+!
                        end
                        8 at+!
                        aux at na 16 * copy-bytes
                    end
                    block
                end
            end
        end
    end
end

var bk-mask                     # the hash chains of the dictionary in use, less 1
var prof-word                   # the word prof-entry runs at the limit
var ct-tticks                   # the ticks of compile-time code so far
var ct-tbase                    # ct-calls of the compile running (a nested one's above 0)
var ct-tmax                     # the limit's ticks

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
                r 0x39f800000 + 0x400000000 3 0x4032 -1 0 syscall.mmap r 0x39f800000 + == and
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

# The tables a big program fills in large pages past their first 4 MiB
# (a page costs as much as ten small ones, of its 512).
[*] -> [*]
word tables-huge
    ct-heap 0x400000 + 0x7f800000 14 syscall.madvise drop
    code 0x400000 + 0x7f800000 14 syscall.madvise drop
    srcbuf 0x400000 + 0x3f800000 14 syscall.madvise drop
    pool 0x400000 + 0xf800000 14 syscall.madvise drop
    cl-tab 0x400000 + 0x3800000 14 syscall.madvise drop
end

var cur                         # the next byte of the source
var src-end                     # the end of the current file's text
var lineno                      # the line cur is on
var file:File                   # the current file's entry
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
var last-entry:Entry
var last-def:Entry              # the entry of the last word or :asm definition (noreturn's)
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
var fault-sig                   # ... and its signal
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
var rs-on                       # the word being compiled checks its
var ds-on                       # return stack, its data stack (and
var rs-lab                      # the labels of the failures)
var ds-lab
var rs-used                     # a return stack check written
var kw-addr                     # where the word's name is
var out-path
var hdr-names:Text              # the C wrappers' names (address,
var hdr-n                       # length), for the header
var pres                        # inline preserve read
var helper-bin                  # the helper's executable (a C string)
var helper-tmp                  # it is a temporary file (not cached)
var ct-ran-entry                # the definition a compile-time
                                # directive ran last
var info-built                  # the [info] built line waits for
                                # the program --ct-run-main runs
var take-a                      # an option waiting for its value
var take-n
var lk-issues                   # the leak check found leaks
var lk-mem                      # (see lk-run)
var lk-regs
var lk-scan
var lk-rng:LeakRange
var lk-nrng
var lk-file
var lk-mreg:LeakRegion
var lk-nmreg
var lk-fds:LeakFd
var lk-nfds
var lk-inh
var lk-ninh
var lk-man
var lk-nman
var lk-fan
var lk-nfan
var lk-cnt:LeakCounts
var lk-fn:LeakFn
var lk-fnn
var lk-grp:LeakGroup
var lk-ngrp
var lk-fdmode
var run-from                    # the argument after --, or 0
var in-path                     # the input file's path, or 0
var asm-out                     # the assembly goes to stdout
var elif-hint-col
# The blocks of the definition read that began on one line and ended on another:
# for the error of an `end` too few (end-help).
struct EndNote
    field line int          # where the block's word is
    field col int
    field end_line int      # and its `end`
    field end_col int
end
const END_NOTES 4096
global end-notes:EndNote
global end-noted
global def-ended            # the last definition's `end`: its line and column
global def-ended-col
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
table file-raws 0x3000000       # the texts as they were read (see FileRaw)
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

# Two processes may make the program, one the stack checks and one the code
# (see l2s_split.sl).
global split-as         # 0 alone, 1 the one that makes the code, 2 the one that checks
global split-fd         # the pipe's end: the word to go on
global split-held       # 1: nothing is written before split-wait

[*] -> [* | bool]
word split-maker? split-as @ 1 == end

# The one that makes the code waits until the checks are done; something was told:
# it ends here.
[*] -> [*]
word split-wait
    split-held @ not if ret end
    0 let c in
        begin split-fd @ &c 1 syscall.read dup -4 != if break end drop again
        1 != if 0 syscall.exit_group drop end
    end
    split-fd @ syscall.close drop
    0 split-held!
end

# A write came back with that: why, unless nobody reads any more (`l2s ... | head`), and the end.
[* | res:int] -> [*]
word write-failed
    dup -32 != if
        match
            [-28] => "[error] a file cannot be written: no space is left on the disk\n"
            [-122] => "[error] a file cannot be written: the disk quota is used up\n"
            [-27] => "[error] a file cannot be written: it is larger than a file may be\n"
            [_] => "[error] a file cannot be written\n"
        end
        let a n in 2 a n syscall.write drop end
    else drop end
    1 exit
end noreturn

[*, fd:int, addr:ptr | n:int] -> [*]
word write-plain
    dup 0 > split-held @ and if split-wait end
    let fd a n in
        while n 0 > do
            fd a n syscall.write
            dup 1 < if write-failed end
            dup a+!
            n swap - n!
        end
    end
end

# exit, of every thread: an error in a thread compile-time code started ends
# the compile, not that thread, and one still running does not keep it from
# ending.  (In the library: its exit, which ends the eval.)
ifdef L2S_LIBRARY
[* | status:int] -> [*]
word l2s-quit exit end
elsedef
[* | status:int:rdi] -> [*]
:asm l2s-quit {
    mov eax, 231
    syscall
}
;
endif
noreturn

# Without a place.
[*, msg-addr:ptr | msg-len:int] -> [*]
word l2s-die
    ecap-end
    obuf errbuf ! on 0 !
    "l2s: " put say
    2 errbuf on @ write-all
    1 l2s-quit
end

# An error of the options ("[error] ..."), exit 2.
[*, addr:ptr | n:int] -> [*]
word die-opt
    let a n in
        2 "[error] " write-all 2 a n write-all 2 "\n" write-all
        2 exit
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
var cur-def:Entry               # the definition being parsed (entry)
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
var tl-file:File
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

# The tables of errors: a message's code (the first code whose text it
# contains), a code's category, and a code's note and helps.
[*] -> [*, ptr | int]
word dg-needles
    "unterminated string literal\tlexer-unterminated-string\ninteger division overflow or division by zero\tct-argument-invalid\nunclosed definition at EOF\tparser-definition-unclosed\n' without a matching '\tparser-control-underflow\n' outside a loop\tparser-loop-control-outside-loop\ndefinition name missing after\tparser-definition-name-missing\nunterminated macro definition\tparser-macro-unterminated\nduring emission\temission-unknown-word\ncompile-time only and cannot be used at runtime\temission-compile-only-word\nunknown word '\tct-word-unavailable\nhas no compile-time definition\tct-word-unavailable\nstack underflow\tct-stack-underflow\nis compile-time only and cannot be used at runtime\temission-compile-only-word\nstatic assertion failed\tstatic-assertion-failed\nused outside of a for loop\tct-loop-index-unavailable\nis runtime-only\tct-runtime-only-target\ncould not be run at compile time\tct-asm-failed\nexpected integer on compile-time stack\tct-argument-type\nexpected string on compile-time stack\tct-argument-type\n expects \tct-argument-type\nunexpected 'end'\tparser-unexpected-end\nparser-control-mismatch\tparser-control-mismatch\nparser-definition-name-missing\tparser-definition-name-missing\nparser-loop-control-outside-loop\tparser-loop-control-outside-loop\nparser-control-underflow\tparser-control-underflow\nparser-unexpected-end\tparser-unexpected-end\nmacro-signature-invalid\tmacro-signature-invalid\nlexer-unterminated-string\tlexer-unterminated-string\nparser-py-invalid\tparser-py-invalid\nmatch-pattern-invalid\tmatch-pattern-invalid\ndefinition-source-invalid\tdefinition-source-invalid\nct-runtime-only-target\tct-runtime-only-target\ndefinition-owned\tdefinition-owned\nevent-handler-failed\tevent-handler-failed\nevent-stream-output-failed\tevent-stream-output-failed\nmacro-expansion-limit\tmacro-expansion-limit\nemission-main-missing\temission-main-missing\nct-rstack-unbalanced\tct-rstack-unbalanced\nrewrite-expansion-limit\trewrite-expansion-limit\nreference-unknown\treference-unknown\nevent-bus-disabled\tevent-bus-disabled\nemission-op-unsupported\temission-op-unsupported\ntoken-hook-handler-invalid\ttoken-hook-handler-invalid\nexpects a RewriteHandle\trewrite-handle-invalid\nexpects a TokenHookHandle\tlanguage-pack-handle-invalid\nsyntax-escape-invalid\tsyntax-escape-invalid\nsyntax-binding-unbound\tsyntax-binding-unbound\nloops close with 'again'\tparser-control-mismatch\nparser-directive-invalid\tparser-directive-invalid\nemission-top-level-form\temission-top-level-form\nnested definitions are not supported\tparser-nested-definition\nunclosed control structure\tparser-control-unclosed\nnot enough macro parameters\tmacro-insufficient-arguments\n[frontend-header-invalid]\tfrontend-header-invalid\n[frontend-implementation-unavailable]\tfrontend-implementation-unavailable\n[frontend-entry-unavailable]\tfrontend-entry-unavailable\n[frontend-entry-failed]\tfrontend-entry-failed\n[frontend-invalid-result]\tfrontend-invalid-result\n[import-malformed]\timport-malformed\n[import-unresolved]\timport-unresolved\n"
end

[*] -> [*, ptr | int]
word dg-cats
    "c-header-effect\tcompilation_error\tcompile\nc-header-name\tcompilation_error\tcompile\ncimport-unreadable\timport_error\timport\ncompilation-aborted\tcompilation_error\tcompile\ncompilation-failed\tcompilation_error\tcompile\nct-argument-invalid\tct_execution_error\tct-execution\nct-argument-type\tct_execution_error\tct-execution\nct-asm-failed\tct_execution_error\tct-execution\nct-collection-empty\tct_execution_error\tct-execution\nct-control-flow-invalid\tct_execution_error\tct-execution\nct-diagnostic-raised\tct_diagnostic\tct-diagnostic\nct-event-handler-invalid\tct_execution_error\tct-execution\nct-extern-unavailable\tct_execution_error\tct-execution\nct-index-out-of-range\tct_execution_error\tct-execution\nct-jit-failed\tct_execution_error\tct-execution\nct-loop-index-unavailable\tct_execution_error\tct-execution\nct-map-immutable\tct_execution_error\tct-execution\nct-map-key-invalid\tct_execution_error\tct-execution\nct-memory-fault\tct_execution_error\tct-execution\nct-memory-limit\tct_execution_error\tct-execution\nct-parser-error-raised\tparser_error\tparse\nct-recursion-limit\tct_execution_error\tct-execution\nct-rstack-unbalanced\tct_execution_error\tct-execution\nct-runtime-call-invalid\tct_execution_error\tct-execution\nct-runtime-only-target\tct_execution_error\tct-execution\nct-stack-overflow\tct_execution_error\tct-execution\nct-stack-underflow\tct_execution_error\tct-execution\nct-time-limit\tct_execution_error\tct-execution\nct-uncaught-throw\tct_execution_error\tct-execution\nct-word-failed\tct_execution_error\tct-execution\nct-word-unavailable\tct_execution_error\tct-execution\ndefinition-argument-invalid\tdefinition_error\tdefinition\ndefinition-argument-type\tdefinition_error\tdefinition\ndefinition-const-invalid\tdefinition_error\tdefinition\ndefinition-flags-conflict\tdefinition_error\tdefinition\ndefinition-kind-invalid\tdefinition_error\tdefinition\ndefinition-modifier-error\tdefinition_error\tdefinition\ndefinition-modifier-invalid\tdefinition_error\tdefinition\ndefinition-owned\tdefinition_error\tdefinition\ndefinition-pure-error\tdefinition_error\tdefinition\ndefinition-source-invalid\tdefinition_error\tdefinition\ndefinition-unknown\tdefinition_error\tdefinition\neffect-invalid\tdefinition_error\tdefinition\neffect-wrong\tdefinition_error\tdefinition\nembed-unresolved\timport_error\timport\nemission-bss-list-invalid\temission_error\temit\nemission-compile-only-word\temission_error\temit\nemission-early-return-depth\temission_error\temit\nemission-entry-mode-invalid\temission_error\temit\nemission-extern-signature\temission_error\temit\nemission-extern-variadic-count\temission_error\temit\nemission-inline-invalid\temission_error\temit\nemission-main-missing\temission_error\temit\nemission-op-unsupported\temission_error\temit\nemission-symbol-collision\temission_error\temit\nemission-top-level-form\temission_error\temit\nemission-unknown-word\temission_error\temit\nemit-no-input\tct_execution_error\tct-execution\neval-sandboxed\tct_execution_error\tct-execution\nevent-bus-disabled\tct_execution_error\tct-execution\nevent-handler-failed\trecovery_error\trecovery\nevent-stream-output-failed\tevent_stream_error\tevent-stream\nextern-type-invalid\tct_execution_error\tct-execution\nformat-kind-unknown\tcompilation_error\tcompile\nformat-show-missing\tcompilation_error\tcompile\nfrontend-entry-failed\tfrontend_error\tfrontend-entry\nfrontend-entry-unavailable\tfrontend_error\tfrontend-entry\nfrontend-header-invalid\tfrontend_error\tfrontend-header\nfrontend-implementation-unavailable\tfrontend_error\tfrontend-load\nfrontend-invalid-result\tfrontend_error\tfrontend-entry\nimport-malformed\timport_error\timport\nimport-unreadable\timport_error\timport\nimport-unresolved\timport_error\timport\nintegrity-check-failed\ttooling_error\ttooling\ninternal-ct-exception\tinternal_error\tinternal\ninternal-ct-vm\tinternal_error\tinternal\ninternal-emitter\tinternal_error\tinternal\ninternal-frontend-marker\tinternal_error\tinternal\ninternal-import-directive\tinternal_error\tinternal\ninternal-no-preloaded-source\tinternal_error\tinternal\ninternal-optimizer\tinternal_error\tinternal\ninternal-parser\tinternal_error\tinternal\nkind-float-late\tcompilation_error\tcompile\nkind-float-word\tcompilation_error\tcompile\nlanguage-pack-handle-invalid\tlanguage_pack_error\tlanguage-pack\nlanguage-pack-invalid\tlanguage_pack_error\tlanguage-pack\nlanguage-pack-metadata-invalid\tlanguage_pack_error\tlanguage-pack-metadata\nlanguage-pack-unknown\tlanguage_pack_error\tlanguage-pack\nlet-field-unknown\tparser_error\tparse\nlexer-integer-out-of-range\tlexer_error\tparse\nlexer-invalid-char-literal\tlexer_error\ttokenize\nlexer-invalid-escape\tlexer_error\ttokenize\nlexer-unterminated-char\tlexer_error\ttokenize\nlexer-unterminated-string\tlexer_error\ttokenize\nmacro-body-invalid\tmacro_error\tmacro-definition\nmacro-context-unavailable\tmacro_error\tmacro-definition\nmacro-expansion-limit\tmacro_error\tmacro-expansion\nmacro-insufficient-arguments\tmacro_error\tmacro-arguments\nmacro-signature-invalid\tmacro_error\tmacro-expansion\nmatch-no-clause\tmacro_error\tmatch\nmatch-pattern-invalid\tmacro_error\tmatch\nmatch-runtime\temission_error\temit\nparser-asm-invalid\tparser_error\tparse\nparser-asm-operand-clash\tparser_error\tparse\nparser-asm-operand-count\tparser_error\tparse\nparser-asm-operand-register\tparser_error\tparse\nparser-bss-list-invalid\tparser_error\tparse\nparser-control-frame-invalid\tparser_error\tparse\nparser-control-mismatch\tparser_error\tparse\nparser-control-unclosed\tparser_error\tparse\nparser-control-underflow\tparser_error\tparse\nparser-defer-effect\tparser_error\tparse\nparser-defer-invalid\tparser_error\tparse\nparser-definition-name-missing\tparser_error\tparse\nparser-definition-name-reserved\tparser_error\tparse\nparser-definition-scan-failed\tparser_error\tparse\nparser-definition-terminator\tparser_error\tparse\nparser-definition-unclosed\tparser_error\tparse\nparser-directive-invalid\tparser_error\tparse\nparser-early-return-invalid\tparser_error\tparse\nparser-effect-clause-invalid\tparser_error\tparse\nparser-extern-invalid\tparser_error\tparse\nparser-fill-unavailable\tparser_error\tparse\nparser-form-removed\tparser_error\tparse\nparser-kind-invalid\tparser_error\tparse\nparser-label-invalid\tparser_error\tparse\nparser-let-invalid\tparser_error\tparse\nparser-literal-invalid\tparser_error\tparse\nparser-loop-control-outside-loop\tparser_error\tparse\nparser-loop-index-invalid\tparser_error\tparse\nparser-macro-unterminated\tparser_error\tparse\nparser-nested-definition\tparser_error\tparse\nparser-priority-invalid\tparser_error\tparse\nparser-py-invalid\tparser_error\tparse\nparser-struct-invalid\tparser_error\tparse\nparser-unexpected-end\tparser_error\tparse\nparser-unexpected-eof\tparser_error\tparse\nparser-word-pointer-invalid\tparser_error\tparse\nplugin-invalid\tpreprocessor_error\timport\nplugin-not-found\timport_error\timport\npreprocessor-directive-invalid\tpreprocessor_error\tpreprocess\npreprocessor-flags-invalid\tpreprocessor_error\tpreprocess\npreprocessor-unterminated-conditional\tpreprocessor_error\tpreprocess\nprogram-rounds-exceeded\tcompilation_error\tcompile\npy-definition-failed\tct_execution_error\tct-execution\nrecovery-module-removed\trecovery_error\trecovery\nrecovery-operation-unavailable\trecovery_error\trecovery\nrecovery-restore-point-invalid\trecovery_error\trecovery\nrecovery-retry-limit-exceeded\trecovery_error\trecovery\nreference-unknown\treference_error\tlint\nrewrite-control-invalid\trewrite_error\trewrite-control\nrewrite-expansion-limit\trewrite_error\trewrite-application\nrewrite-guard-failed\trewrite_error\trewrite-guard\nrewrite-handle-invalid\trewrite_error\trewrite-mutation\nrewrite-input-invalid\trewrite_error\trewrite-input\nrewrite-loop-detected\trewrite_error\trewrite-loop\nrewrite-max-steps\trewrite_error\trewrite-max-steps\nrewrite-mutation-invalid\trewrite_error\trewrite-mutation\nrewrite-name-invalid\trewrite_error\trewrite-registration\nrewrite-pattern-invalid\trewrite_error\trewrite-registration\nrewrite-query-ambiguous\trewrite_error\trewrite-query\nrewrite-query-invalid\trewrite_error\trewrite-query\nsource-cursor-eof\treader_error\tfrontend-source\nsource-cursor-invalid-argument\tfrontend_error\tfrontend-source\nstatic-assertion-failed\tct_execution_error\tct-execution\nstruct-fill-invalid\tct_execution_error\tct-execution\nsyntax-binding-unbound\tct_execution_error\tct-execution\nsyntax-escape-invalid\tlexer_error\tquotation\nsyntax-quotation-runtime\temission_error\temit\nsyntax-splice-invalid\tct_execution_error\tct-execution\nsyntax-unterminated-quotation\tlexer_error\tquotation\nsyntax-unterminated-text\tlexer_error\tquotation\ntoken-hook-failed\tlexer_error\ttoken-hook\ntoken-hook-handler-invalid\tlexer_error\ttoken-hook\ntokenizer-config-invalid\tct_execution_error\tct-execution\ntool-unavailable\ttooling_error\ttooling\nwarning-address-zero\tpromoted_warning\twarning\nwarning-bare-types\tpromoted_warning\twarning\nwarning-divide-by-zero\tpromoted_warning\twarning\nwarning-effect-missing\tpromoted_warning\twarning\nwarning-elif-condition\tpromoted_warning\twarning\nwarning-exit-code\tpromoted_warning\twarning\nwarning-global-code\tpromoted_warning\twarning\nwarning-idiom\tpromoted_warning\twarning\nwarning-implicit-compile-only\tpromoted_warning\twarning\nwarning-kinds\tpromoted_warning\twarning\nwarning-local-address\tpromoted_warning\twarning\nwarning-local-hides-word\tpromoted_warning\twarning\nwarning-main-effect\tpromoted_warning\twarning\nwarning-maybe\tpromoted_warning\twarning\nwarning-memory\tpromoted_warning\twarning\nwarning-memory-marks\tpromoted_warning\twarning\nwarning-modifier\tpromoted_warning\twarning\nwarning-must-use\tpromoted_warning\twarning\nwarning-null-read\tpromoted_warning\twarning\nwarning-redefine\tpromoted_warning\twarning\nwarning-self-recursion\tpromoted_warning\twarning\nwarning-skipped-else\tpromoted_warning\twarning\nwarning-stack-checkpoint\tpromoted_warning\twarning\nwarning-suspicious\tpromoted_warning\twarning\nwarning-unreachable\tpromoted_warning\twarning\nwarning-unused\tpromoted_warning\twarning\nwarning-unused-import\tpromoted_warning\twarning\n"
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
