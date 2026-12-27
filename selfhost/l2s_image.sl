# A session of the REPL in a file, and a program made of one (:save, :open,
# :build): the image of l2s's memory.
#
# l2s is loaded at a fixed address, so its memory put back where it was is the
# session as it was: tables, compiled code, the program's heap, the stacks.  An
# image holds the pages with something in them, of every mapping of the process
# but the kernel's (the native stack, the vDSO); only the same l2s can take it.
#
# The file: a page (ImageHead), the pages, one after another, then where they
# go (ImageRun) and the mappings (ImageMap).  A program is l2s's executable with
# an image after it, l2s_image (in .data) saying where.
#
# Opening: the file is read and checked (im-load), the mappings are made
# (im-maps), then l2s's own memory is written over (im-restore, which uses
# nothing but registers and the native stack), and im-resume goes on in it.

struct ImageHead
    field magic int
    field version int
    field kind int          # 1 a session, 2 a program
    field exe int           # the l2s that wrote it (im-exe-sum)
    field bytes int         # the image's length
    field sum int           # of all its cells (this one 0)
    field nruns int
    field nmaps int
    field pages int         # the pages' bytes: the runs' records come after them
    field own int           # l2s's .data and .bss
    field own_end int
    field entry Entry*      # 2: the word to run
    field argc int          # (at opening: what the kernel gave)
    field argv ptr
    field nfds int          # the descriptors that were open (fds)
    field altstack 8 3
    field gs int            # where the threads' block is (the segments' bases)
    field fs int
    field handlers 8 256    # the signals' (a SigAction each, from signal 1)
    field fds 2 512
end

struct ImageRun
    field at int
    field bytes int
end

struct ImageMap
    field at int
    field bytes int
    field prot int
    field own int           # part of l2s's .data and .bss
end

# What im-write keeps, in shared memory (which no image has).
struct ImageOut
    field fd int
    field base int          # the image's place in the file
    field n int             # bytes in buf
    field sum int
    field failed int        # an errno
    field low int           # the vDSO: its addresses are not kept
    field high int
    field pagemap int
    field mem int
    field head_page int     # what the session's processes share (rp-head, rp-back)
    field back_page int
    field scan 8 14         # PAGEMAP_SCAN's request (struct pm_scan_arg)
    field exe_len int
    field exe 1 4096
    field head ImageHead 1
end

inline word IM-MAGIC 0x0a4547414d49324c end     # "L2IMAGE\n"
inline word IM-VERSION 1 end
inline word IM-MAX-FD 512 end

# (after ImageOut in its memory)
inline word IM-BUF 0x10000 end          # the pages to write next
inline word IM-BUF-SIZE 0x100000 end
inline word IM-TEXT 0x200000 end        # /proc/self/maps, pagemap's cells
inline word IM-TEXT-SIZE 0x1000000 end
inline word IM-MAPS 0x1200000 end       # the ImageMaps
inline word IM-RUNS 0x2000000 end       # the ImageRuns
inline word IM-ROOM 0x20000000 end

global im-out               # an ImageOut
global im-own               # l2s's .data and .bss, when they came from an image
global im-own-end
global im-tries             # how often l2s started again (im-again)
global im-first             # a file's first cell
global im-fds0              # the descriptors open when the session began (a byte each)

word l2s-image-decl "align 8\nl2s_image: dq 0" ct-output-append-data end
compile-only
compile-time l2s-image-decl

#im-at [*] -> [* | cell:ptr]
# Where l2s's executable has an image (0: none).
inline :asm im-at [*] -> [* | cell:ptr:rax] { lea rax, [rel l2s_image] } ;

#im-hash [*, a:ptr, n:int | h:int] -> [* | h:int]
# n bytes (whole cells) more into the sum: any cell that differs gives
# another one.
:asm im-hash [*, a:ptr:rsi, n:int:rcx | h:int:rax] -> [* | h:int:rax] {
    mov rdx, 0x9E3779B97F4A7C15
    shr rcx, 3
    jz .done
.next:
    xor rax, [rsi]
    imul rax, rdx
    rol rax, 29
    add rsi, 8
    dec rcx
    jnz .next
.done:
}
;

#im-page [*, from:ptr, to:ptr, low:int | high:int] -> [* | any:int]
# A page copied, addresses from low up to high as 0; 0 when it is all zeros.
:asm im-page [*, from:ptr:rsi, to:ptr:rdi, low:int:rcx | high:int:rdx] -> [* | any:int:rax] {
    sub rdx, rcx
    mov r8d, 512
    xor eax, eax
.next:
    mov r9, [rsi]
    mov r10, r9
    sub r10, rcx
    cmp r10, rdx
    jae .keep
    xor r9d, r9d
.keep:
    mov [rdi], r9
    or rax, r9
    add rsi, 8
    add rdi, 8
    dec r8d
    jnz .next
}
;

#im-present [*, cells:ptr, n:int | i:int] -> [* | i:int]
# The first of pagemap's cells from i on of a page that is there (n: none).
:asm im-present [*, cells:ptr:rsi, n:int:rcx | i:int:rax] -> [* | i:int:rax] {
    mov rdx, 0xC000000000000000
.next:
    cmp rax, rcx
    jge .done
    test [rsi + rax*8], rdx
    jnz .done
    inc rax
    jmp .next
.done:
}
;

#im-nonzero [*, cells:ptr, n:int | i:int] -> [* | i:int]
# The first of the cells from i on that is not 0 (n: none).
:asm im-nonzero [*, cells:ptr:rsi, n:int:rcx | i:int:rax] -> [* | i:int:rax] {
.next:
    cmp rax, rcx
    jge .done
    cmp qword [rsi + rax*8], 0
    jne .done
    inc rax
    jmp .next
.done:
}
;

#im-restore [* | head:ptr] -> [* | head:ptr]
# l2s's own memory made new, the pages put in their places and the mappings
# protected.  (The offsets are ImageHead's.)
:asm im-restore [* | head:ptr:rdi] -> [* | head:ptr:rax] {
    push rbx
    push rbp
    push r14
    push r15
    mov rbx, rdi
    mov eax, 9                  ; mmap(own, .., MAP_PRIVATE | MAP_FIXED | MAP_ANONYMOUS)
    mov rdi, [rbx + 72]
    mov rsi, [rbx + 80]
    sub rsi, rdi
    mov edx, 3
    mov r10d, 0x32
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, [rbx + 72]
    jne .lost
    lea rsi, [rbx + 4096]
    mov rbp, [rbx + 64]
    add rbp, rsi                ; the runs
    mov r14, [rbx + 48]
.run:
    test r14, r14
    jz .copied
    mov rdi, [rbp]
    mov rcx, [rbp + 8]
    shr rcx, 3
    rep movsq
    add rbp, 16
    dec r14
    jmp .run
.copied:
    mov r14, [rbx + 56]         ; the maps, after them
.map:
    test r14, r14
    jz .out
    mov rdx, [rbp + 16]
    mov eax, edx
    and eax, 3
    cmp eax, 3
    je .kept
    mov eax, 10                 ; mprotect
    mov rdi, [rbp]
    mov rsi, [rbp + 8]
    syscall
    test rax, rax
    jnz .lost
.kept:
    add rbp, 32
    dec r14
    jmp .map
.lost:
    mov eax, 60
    mov edi, 1
    syscall
.out:
    mov rax, rbx
    pop r15
    pop r14
    pop rbp
    pop rbx
}
;

#im-set-args [*, argc:int | argv:any] -> [*]
# What argc, argv and envp give.
:asm im-set-args [*, argc:int:rax | argv:any:rcx] -> [*] {
    extern sys_argc
    extern sys_argv
    mov [rel sys_argc], rax
    mov [rel sys_argv], rcx
}
;

# ---- The arguments and the environment ---------------------------------------

#im-args [*, n:int, av:ptr | env:ptr] -> [* | argv:ptr]
# A copy of n arguments, the environment and the auxiliary vector after it, laid
# out as the kernel does, the texts too: what l2s and the session's code keep of
# them stays where it is in an image.  (Not the variable :open starts it with.)
word im-args
    let n av env in
        0 0
        let bytes k in
            n for i in av i 8 * + @ strlen 1 + bytes + bytes! end
            env
            while dup @ do dup @ strlen 1 + bytes + bytes! k 1 + k! 8 + end
            8 + 0
            let aux na in
                while aux na 16 * + @ do na 1 + na! end
                n k + 2 + 8 * na 1 + 16 * + dup bytes + zero-pages
                let vectors block in
                    block vectors + block
                    let text at in
                        n for i in
                            av i 8 * + @ dup strlen 1 +
                            let a len in a text len copy-bytes at text ! at 8 + at! text len + text! end
                        end
                        at 8 + at!
                        while env @ do
                            env @ dup strlen 1 +
                            let a len in
                                a len "L2_REPL_OPEN=" starts_with? not if
                                    a text len copy-bytes at text ! at 8 + at! text len + text!
                                end
                            end
                            env 8 + env!
                        end
                        at 8 + at!
                        aux at na 16 * copy-bytes
                    end
                    block
                end
            end
        end
    end
end

#im-session-args [* | env:ptr] -> [*]
# argc, argv and envp in the session's code: the program's name, the arguments
# after --, the environment.
word im-session-args
    asm-init
    ct-args-cells @
    let env cells in
        # (-- itself is where the name goes)
        run-from @ if argc run-from @ - 1 + argv run-from @ 1 - 8 * + else 1 argv end
        let n av in
            n av env im-args
            let block in
                run-from @ if argv @ block swap ! end
                cells n ! cells 8 + block !
            end
        end
    end
end

#im-forget-env [*, n:int | av:ptr] -> [*]
# The environment after those arguments, made by im-args, as zeros.
word im-forget-env
    swap 1 + 8 * +
    let env in
        while env @ do
            env @ dup strlen 0 fill-bytes
            env 0 ! env 8 + env!
        end
        env 8 + env!
        while env @ do env 0 ! env 8 + 0 ! env 16 + env! end
    end
end

# ---- What the kernel keeps for the process -----------------------------------

#im-handlers [* | head:ImageHead] -> [*]
# The signals' handlers and their stack, and the segments' bases, noted.
word im-handlers
    let h:ImageHead in
        64 for i in
            i 1 + 0 h ImageHead.handlers.offset + i 32 * + 8 syscall.rt_sigaction drop
        end
        0 h ImageHead.altstack.offset + syscall.sigaltstack drop
        # (ARCH_GET_GS, ARCH_GET_FS)
        0x1004 h.gs.addr syscall.arch_prctl drop
        0x1003 h.fs.addr syscall.arch_prctl drop
    end
end

#im-handlers-back [* | head:ImageHead] -> [*]
word im-handlers-back
    let h:ImageHead in
        h ImageHead.altstack.offset + 0 syscall.sigaltstack drop
        h.gs@ if 0x1001 h.gs@ syscall.arch_prctl drop end
        h.fs@ if 0x1002 h.fs@ syscall.arch_prctl drop end
        64 for i in
            # (one that was ignored or left alone stays the new process's)
            h ImageHead.handlers.offset + i 32 * +
            dup @ 1 u> if i 1 + swap 0 8 syscall.rt_sigaction drop else drop end
        end
    end
end

#im-note-fds [*] -> [*]
# The session begins: the descriptors it was given.
word im-note-fds
    IM-MAX-FD ct-alloc im-fds0!
    IM-MAX-FD for i in im-fds0 @ i + i 1 0 syscall.fcntl 0 >= u8! end
end

#im-fd-opened? [* | fd:int] -> [* | flag:flag]
# A descriptor the session opened.
word im-fd-opened?
    let fd in fd 2 > im-fds0 @ fd + u8@ 0 == and if fd 1 0 syscall.fcntl 0 >= else 0 end end
end

#im-open-fds [* | head:ImageHead] -> [*]
# The session's descriptors, noted.
word im-open-fds
    let h:ImageHead in
        IM-MAX-FD for i in
            i im-fd-opened? if
                h ImageHead.fds.offset + h.nfds@ 2 * + i u16!
                h.nfds@ 1 + h.nfds!
            end
        end
    end
end

#im-hold-fds [* | head:ImageHead] -> [*]
# Their numbers taken: a read or a write of one is an error (EBADF), not
# another file's.
word im-hold-fds
    let h:ImageHead in
        h.nfds@ 0 == if ret end
        # (O_PATH)
        "/\0" drop 0x280000 0 syscall.open
        let none in
            none 0 < if ret end
            h.nfds@ for i in
                h ImageHead.fds.offset + i 2 * + u16@
                let fd in fd none != if none fd 0x80000 syscall.dup3 drop end end
            end
            h ImageHead.fds.offset + h.nfds@ none im-fd-in? not if none syscall.close drop end
        end
    end
end

#im-fd-in? [*, fds:ptr, n:int | fd:int] -> [* | flag:flag]
word im-fd-in?
    let fds n fd in n for i in fds i 2 * + u16@ fd == if 1 ret end end 0 end
end

# ---- Writing -----------------------------------------------------------------

#im-put [*, a:ptr | n:int] -> [*]
# n bytes to the file, and into its sum.
word im-put
    im-out @
    let a n o:ImageOut in
        a n o.sum@ im-hash o.sum!
        o.head.addr dup ImageHead.bytes@ n + ImageHead.bytes!
        while n 0 > o.failed@ 0 == and do
            o.fd@ a n syscall.write
            let done in
                done 0 > if a done + a! n done - n! elif done -4 != if done 0 == if 28 else 0 done - end o.failed! end
            end
        end
    end
end

#im-flush [*] -> [*]
word im-flush
    im-out @
    let o:ImageOut in o IM-BUF + o.n@ im-put 0 o.n! end
end

#im-take [*, page:int | from:ptr] -> [*]
# The page at that address, read at from, among what is written when there is
# something in it.
word im-take
    im-out @ dup ImageOut.head.addr
    let page from o:ImageOut h:ImageHead in
        o.n@ IM-BUF-SIZE == if im-flush end
        from o IM-BUF + o.n@ + o.low@ o.high@ im-page 0 == if ret end
        o.n@ 4096 + o.n!
        o IM-RUNS + h.nruns@ ImageRun.size * +
        let r:ImageRun in
            h.nruns@ if r ImageRun.size - dup ImageRun.at@ swap ImageRun.bytes@ + page == else 0 end if
                r ImageRun.size - ImageRun.bytes.addr 4096 +!
            else
                page r.at! 4096 r.bytes!
                h.nruns@ 1 + h.nruns!
                r ImageRun.size 2 * + im-out @ - IM-ROOM > if 12 o.failed! 0 h.nruns! end
            end
        end
    end
end

#im-hex [* | a:ptr] -> [*, a:ptr | x:int]
# The hex number at a, and where it ends.
word im-hex
    0
    let a x in
        begin
            a u8@
            let c in
                c '0' >= c '9' <= and if c '0' - elif c 'a' >= c 'f' <= and if c 'a' - 10 + else a x ret end
                x 4 shl + x!
            end
            a 1 + a!
        again
    end
end

#im-list-maps [*] -> [*]
# The mappings an image has, from /proc/self/maps.  Not the kernel's, l2s's code
# (its executable's), and what of l2s's own is only for its processes.
word im-list-maps
    im-out @ dup ImageOut.head.addr
    let o:ImageOut h:ImageHead in
        "/proc/self/maps\0" drop 0x80000 0 syscall.open
        o IM-TEXT + 0
        let fd text n in
            fd 0 < if 0 fd - o.failed! ret end
            begin
                fd text n + IM-TEXT-SIZE n - 1 - syscall.read
                dup 0 <= if drop break end
                n + n!
            again
            fd syscall.close drop
            while text u8@ do
                text im-hex swap 1 + im-hex swap 1 +
                let from to flags in
                    flags u8@ 'r' == flags 1 + u8@ 'w' == 2 * + flags 2 + u8@ 'x' == 4 * +
                    flags 3 + u8@ 's' ==
                    # (the offset, the device and the inode before the path)
                    flags 5 +
                    3 for while dup u8@ ' ' != do 1 + end 1 + end
                    while dup u8@ dup ' ' != swap '\n' != and do 1 + end
                    while dup u8@ ' ' == do 1 + end
                    dup
                    while dup u8@ '\n' != do 1 + end
                    dup 1 + text!
                    let prot shared path end_ in
                        path end_ path - o.exe.addr o.exe_len@ s=
                        path end_ path - 
                        let ours pa pn in
                            pa pn "[vdso]" s= if from o.low! to o.high! continue end
                            pn 2 >= if pa 2 "[v" s= pa pn "[stack]" s= or else 0 end if continue end
                            from to pi-lists? if continue end
                            shared if
                                0 im-out @ from >= im-out @ to < and or
                                o.head_page@ from >= o.head_page@ to < and or
                                o.back_page@ from >= o.back_page@ to < and or
                                if continue end
                            end
                            h.own@ 0 == if
                                from im-own @ == if
                                    from h.own! im-own-end @ h.own_end!
                                elif ours if
                                    prot 2 band 0 == if continue end
                                    from h.own! to h.own_end!
                                end
                            elif im-own @ 0 == from h.own_end@ == and pn 0 == ours or and if
                                to h.own_end!
                            end
                            h.own@ 0 != from h.own_end@ < and
                            let own in
                                own not shared pn 0 > from as ptr pi-file-page? not and pa pn "[heap]" s= not and pa 6 "[anon:" s= not and or and if 2 own! end
                                o IM-MAPS + h.nmaps@ ImageMap.size * +
                                let m:ImageMap in
                                    from m.at! to from - m.bytes! prot m.prot! own m.own!
                                    h.nmaps@ 1 + h.nmaps!
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#im-pages [*, from:ptr, to:ptr | opened:flag] -> [*]
# Every page written that has something; readable already: opened.
word im-pages
    let from to opened in
        opened not if from to from - 1 syscall.mprotect drop end
        while from to < do from as int from im-take from 4096 + from! end
    end
end

#im-core [*, from:ptr, to:ptr | opened:flag] -> [* | ok:flag]
# im-map-pages for a large mapping before Linux 6.7: mincore, a byte a page and
# the empty parts at once.  It does not know pages that are swapped out: 0 when
# this process has some.
word im-core
    im-out @ IM-TEXT +
    let from to opened cells in
        while from to < do
            to from - 12 shr IM-TEXT-SIZE min
            let n in
                from n 12 shl cells syscall.mincore 0 != if 0 ret end
                0
                let i in
                    begin
                        cells n 7 + 3 shr i im-nonzero i!
                        i n 7 + 3 shr >= if break end
                        from i 15 shl + dup 0x8000 + to min opened im-pages
                        i 1 + i!
                    again
                end
                from n 12 shl + from!
            end
        end
        cells 65536 0 fill-bytes
        "/proc/self/status\0" drop 0x80000 0 syscall.open
        let fd in
            fd 0 < if 0 ret end
            fd cells 65535 syscall.read fd syscall.close drop
            let n in
                n 0 max cells swap "\nVmSwap:" index_of
                let at in
                    at 0 < if 0 ret end
                    cells at + 8 +
                    while dup u8@ dup ' ' == swap '\t' == or do 1 + end
                    # (0 kB)
                    dup u8@ '0' == swap 1 + u8@ ' ' == and
                end
            end
        end
    end
end

#im-map-pages [* | m:ImageMap] -> [*]
# A mapping's pages, those the kernel has made.
word im-map-pages
    im-out @
    let m:ImageMap o:ImageOut in
        m.at@ m.at@ m.bytes@ + m.prot@ 1 band
        let from to opened in
            m.own@ 2 == if
                # (a file's or a shared one: any page may be there, or none
                # past a file's end)
                while from to < do
                    o.mem@ o IM-TEXT + 4096 from syscall.pread64 4096 == if from o IM-TEXT + im-take end
                    from 4096 + from!
                end
                ret
            end
            # (present or swapped, from Linux 6.7 on)
            o.scan.addr
            let q:ptr in
                q 96 ! q 16 + from ! q 24 + to ! q 40 + o IM-TEXT + ! q 48 + 4096 ! q 80 + 0x18 ! q 88 + 0x18 !
                begin
                    o.pagemap@ 0xC0606610 q syscall.ioctl
                    let n in
                        n 0 < if break end
                        n for i in
                            o IM-TEXT + i 24 * + dup @ swap 8 + @ opened im-pages
                        end
                    end
                    q 32 + @ to >= if ret end
                    q 16 + q 32 + @ !
                again
            end
            # (the log's terabyte takes seconds so)
            to from - 0x40000000 > if from as ptr to as ptr opened im-core if ret end end
            while from to < do
                to from - 12 shr IM-TEXT-SIZE 3 shr min
                let n in
                    o.pagemap@ o IM-TEXT + n 8 * from 9 shr syscall.pread64
                    dup 0 <= if 0 swap - 5 max o.failed! ret end
                    3 shr n!
                    0
                    let i in
                        begin
                            o IM-TEXT + n i im-present i!
                            i n >= if break end
                            from i 12 shl + dup 4096 + opened im-pages
                            i 1 + i!
                        again
                    end
                    from n 12 shl + from!
                end
            end
        end
    end
end

#im-start [* | kind:int] -> [* | out:ImageOut]
# The memory an image is written with (0: none).
word im-start
    0 IM-ROOM 3 0x4021 -1 0 syscall.mmap dup 0 < if 2drop 0 ret end
    im-out!
    let kind in
        im-out @ dup ImageOut.head.addr
        let o:ImageOut h:ImageHead in
            IM-MAGIC h.magic! IM-VERSION h.version! kind h.kind! 4096 h.bytes!
            h im-open-fds
            "/proc/self/exe\0" drop o.exe.addr 4096 syscall.readlink 0 max o.exe_len!
            "/proc/self/pagemap\0" drop 0x80000 0 syscall.open o.pagemap!
            "/proc/self/mem\0" drop 0x80000 0 syscall.open o.mem!
            rp-head @ o.head_page! rp-back @ o.back_page!
            o.pagemap@ 0 < if 0 o.pagemap@ - o.failed! end
        end
    end
    im-out @
end

#im-write [*, fd:int | base:int] -> [* | errno:int]
# This process's memory to the file, from base on.
word im-write
    im-out @ dup ImageOut.head.addr
    let fd base o:ImageOut h:ImageHead in
        fd o.fd!
        im-list-maps
        # (only a session's cells may hold the vDSO's addresses)
        h.kind@ 3 == if 0 o.low! 0 o.high! end
        o.failed@ if o.failed@ ret end
        fd base 4096 + 0 syscall.lseek drop
        h.nmaps@ for i in
            o.failed@ 0 == if o IM-MAPS + i ImageMap.size * + im-map-pages end
        end
        im-flush
        h.bytes@ 4096 - h.pages!
        o IM-RUNS + h.nruns@ ImageRun.size * im-put
        o IM-MAPS + h.nmaps@ ImageMap.size * im-put
        h 4096 o.sum@ im-hash h.sum!
        o.failed@ 0 == if fd h 4096 base syscall.pwrite64 4096 != if 28 o.failed! end end
        o.failed@
    end
end

#im-exe [*] -> [*, a:ptr | n:int]
# l2s's executable, read into a mapping of its own (0 0: it cannot be).
word im-exe
    "/proc/self/exe\0" drop 0x80000 0 syscall.open
    let fd in
        fd 0 < if 0 0 ret end
        fd 0 2 syscall.lseek
        let n in
            0 n 8 + 3 0x22 -1 0 syscall.mmap 0
            let a got in
                a 0 < if fd syscall.close drop 0 0 ret end
                while got n < do
                    fd a got + n got - got syscall.pread64
                    dup 0 <= if drop break end
                    got + got!
                end
                fd syscall.close drop
                a n
            end
        end
    end
end

#im-exe-sum [*] -> [* | sum:int]
# Which l2s this is: its executable's sum.
word im-exe-sum
    im-exe
    let a n in
        n 0 == if 0 ret end
        # (zeros after its last bytes, up to a whole cell)
        a n 7 + -8 band n im-hash
        a n 8 + syscall.munmap drop
    end
end

# ---- Reading -----------------------------------------------------------------

#im-session? [* | path:ptr] -> [* | flag:flag]
# The file at path (a C string) starts as an image does.
word im-session?
    0x80000 0 syscall.open
    let fd in
        fd 0 < if 0 ret end
        fd im-first 8 0 syscall.pread64 8 == if im-first @ IM-MAGIC == else 0 end
        fd syscall.close drop
    end
end

#im-no-source? [*, path:ptr | n:int] -> [* | flag:flag]
# A file that cannot be a source's (a saved session, or bytes of 0 near its
# start), told with what to do.
word im-no-source?
    let a n in
        a n im-source-name? if 0 ret end
        a im-session? if
            "\e[31m" "[repl] " a n " is a saved session: :open goes on with it" rp-say-word 1 ret
        end
        a 0x80000 0 syscall.open
        let fd in
            fd 0 < if 0 ret end
            4096 ct-alloc
            let buf in
                buf fd buf 4096 syscall.read 0 max 0 index_of_byte 0 >=
                buf ct-give-back
            end
            fd syscall.close drop
        end
        dup if "\e[31m" "[repl] " a n " is no L2 source" rp-say-word end
    end
end

#im-load [*, path:ptr | base:int] -> [*, head:ImageHead, why:ptr | n:int]
# The image in the file at path (a C string) from base on, in a mapping of its
# own; 0 and why not.
word im-load
    let path base in
        path 0x80000 0 syscall.open
        let fd in
            fd 0 < if 0 0 fd - strerror ret end
            0 fd 0 2 syscall.lseek base -
            let h:ImageHead bytes in
                bytes 8 < if fd syscall.close drop 0 "it is no saved session" ret end
                0 bytes 4096 max 3 0x22 -1 0 syscall.mmap h!
                h 0 < if fd syscall.close drop 0 "no memory" ret end
                0
                let got in
                    while got bytes < do
                        fd h got + bytes got - base got + syscall.pread64
                        dup 0 <= if drop break end
                        got + got!
                    end
                    fd syscall.close drop
                    got bytes h im-wrong
                    let why n in
                        n if h bytes 4096 max syscall.munmap drop 0 else h end
                        why n
                    end
                end
            end
        end
    end
end

#im-wrong [*, got:int, bytes:int | head:ImageHead] -> [*, why:ptr | n:int]
# What is wrong with an image read (an empty text: nothing).
word im-wrong
    let got bytes h:ImageHead in
        h.magic@ IM-MAGIC != if "it is no saved session" ret end
        got bytes != bytes 4096 < or if "it is damaged (cut short)" ret end
        h.version@ IM-VERSION != if "another version of l2s wrote it" ret end
        h.bytes@ bytes != if "it is damaged (cut short, or longer than it was)" ret end
        h.sum@
        let sum in
            0 h.sum!
            h 4096 h 4096 + bytes 4096 - 0 im-hash im-hash
            sum h.sum!
            sum != if "it is damaged (its checksum is wrong)" ret end
        end
        h.kind@ 1 == if h.exe@ im-exe-sum != else 0 end if
            "another build of l2s wrote it (only the same one can open it)" ret
        end
        "" 
    end
end

#im-map@ [*, head:ImageHead | i:int] -> [* | m:ImageMap]
word im-map@
    let h:ImageHead i in h 4096 + h.pages@ + h.nruns@ ImageRun.size * + i ImageMap.size * + end
end

#im-aside [* | head:ImageHead] -> [* | head:ImageHead]
# The image moved to where none of its mappings goes (0: it cannot be).
word im-aside
    0x100000000000
    let h:ImageHead to in
        h.bytes@ 4095 + -4096 band
        let bytes in
            begin
                0
                h.nmaps@ for i in
                    h i im-map@
                    let m:ImageMap in m.at@ to bytes + < m.at@ m.bytes@ + to > and if drop m.at@ m.bytes@ + end end
                end
                dup if to! continue end
                drop
                to bytes 3 0x104022 -1 0 syscall.mmap
                dup to == if drop h bytes bytes 3 to syscall.mremap dup 0 < if drop 0 end ret end
                dup 0 > if bytes syscall.munmap end drop
                to 0x10000000000 + to!
                to 0x700000000000 > if 0 ret end
            again
        end
    end
end

#im-maps [* | head:ImageHead] -> [* | ok:flag]
# The image's mappings made, but l2s's own memory.
word im-maps
    let h:ImageHead in
        h.nmaps@ for i in
            h i im-map@
            let m:ImageMap in
                m.own@ 1 != if
                    # (MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE | MAP_FIXED_NOREPLACE)
                    m.at@ m.bytes@ m.prot@ 3 bor 0x104022 -1 0 syscall.mmap m.at@ != if 0 ret end
                end
            end
        end
        1
    end
end

#im-enter [* | head:ImageHead] -> [*]
# Goes on in the image; comes back when its addresses are not free.
word im-enter
    im-aside
    dup 0 == if drop ret end
    dup argc ImageHead.argc! dup argv ImageHead.argv!
    dup im-maps not if drop ret end
    im-restore im-resume
end

# ---- Going on ----------------------------------------------------------------

#im-resume [* | head:ImageHead] -> [*]
# In the image's memory: the session's prompt, or the program's word.
word im-resume
    let h:ImageHead in
        h im-handlers-back
        h.own@ im-own! h.own_end@ im-own-end!
        h.argv@ h.argc@ 1 + 8 * +
        let env in
            h.kind@ 2 == if
                h.argc@ h.argv@ im-set-args
                ct-args-cells @ dup h.argc@ ! 8 + h.argv@ !
                h.entry@ h h.bytes@ syscall.munmap drop im-run
            end
            argc argc argv env im-args im-set-args
            env im-session-args
        end
        im-own-dirs
        im-prompt
        im-note-fds h im-hold-fds
        h.nfds@
        h h.bytes@ syscall.munmap drop
        im-told
    end
    repl-loop
end

#im-run [* | entry:Entry] -> [*]
# A program's word run on the stack the session left; what it leaves on it is
# the exit status, as a main's.
word im-run
    ct-sp @
    let e before in
        e repl-call
        ct-sp @ before > if ct-sp @ Value.size - Value.payload@ else 0 end exit
    end
end noreturn

#im-own-dirs [*] -> [*]
# The standard library's directories, which are this l2s's: another machine may
# have them elsewhere, and the files read from there with them.
word im-own-dirs
    nincs @ 0 incs entry
    let n own in
        own Text.at@ own Text.len@
        let a len in
            add-own-dirs
            nincs n !
            own Text.at@ own Text.len@ a len s= if ret end
            std-cache 24 im-blank
            nfiles @ for i in
                i files entry
                let f:File in
                    f.path_len@ len > if f.path@ len a len s= else 0 end if
                        ct-tb-n @
                        let s in
                            own Text.at@ own Text.len@ tb-append f.path@ len + f.path_len@ len - tb-append 0 tb-byte
                            s tb-take str-text 1 - f.path_len! f.path!
                        end
                        144 ct-alloc
                        let st in
                            f.path@ st syscall.newstat 0 == if st Stat.dev@ f.dev! st Stat.ino@ f.ino! end
                            st ct-give-back
                        end
                    end
                end
            end
        end
    end
end

#im-prompt [*] -> [*]
# The session's record made again for this terminal, with what the session
# knows; the lines typed in it are the history when there is none here.
word im-prompt
    rp @
    let old:ReplSession in
        rp-init
        rp @ old.line@
        let r:ReplSession lines in
            old.imports@ r.imports! old.loads@ r.loads! old.defs@ r.defs!
            old.editor@ r.editor! old.autostack@ r.autostack!
            r.line@ le_history_count 0 == if
                lines le_history_count for i in r.line@ lines i le_history_get le_history_add end
            end
            lines le_free
        end
    end
end

#im-holds [*] -> [*, a:ptr | n:int]
# What the session has, in words.
word im-holds
    rp-defs-n @ rp-imports-n @ rp-loads-n @ rp-counts
    ct-sp @ ct-stack - 16 / ct-tb-n @
    let ca cn values s in
        ca cn tb-append
        s values "value" tb-rp-count
        values 0 > if " on the stack" tb-append end
        ct-tb-n @ s == if "nothing defined" tb-append end
        s tb-take str-text
    end
end

#im-told [* | nfds:int] -> [*]
# The session goes on: what it has, and has not any more.
word im-told
    let nfds in
        "\e[1m" "[repl] the saved session goes on: " im-holds "" rp-say-word
        nfds if "\e[2m" "[repl] the files it had open are closed: reading or writing them fails" rp-say end
    end
end

#im-die [*, a:ptr, n:int, b:ptr, bn:int, c:ptr | cn:int] -> [*]
# An error before there is anything (exit 1).
word im-die
    let a n b bn c cn in
        2 "l2s: " syscall.write drop
        2 a n syscall.write drop 2 b bn syscall.write drop 2 c cn syscall.write drop
        2 "\n" syscall.write drop
        1 exit
    end
end noreturn

#im-source-name? [*, a:ptr | n:int] -> [* | flag:flag]
# A name ending in .sl: a source's, whatever is in the file.
word im-source-name?
    let a n in n 3 >= if a n + 3 - 3 ".sl" s= else 0 end end
end

#im-tried [*] -> [*]
# How often l2s has started again for a place that was taken: in the first
# variable of the environment (im-again), which goes.
word im-tried
    envp @ dup if dup strlen "L2_IMAGE_TRY=" starts_with? end not if ret end
    envp @ 13 + 0
    let a n in
        while a u8@ do n 10 * a u8@ + '0' - n! a 1 + a! end
        n im-tries!
    end
    # (the arguments one cell up, over it: envp comes after them)
    argv 8 + argv argc 1 + 8 * memmove
    argc argv 8 + im-set-args
end

#im-again [*] -> [*]
# Starts l2s again as it was started: the kernel puts the few mappings it makes
# itself (the vDSO) at random addresses, and one was where the image goes.
# Comes back when that has not helped a hundred times.
word im-again
    im-tries @ 99 >= if ret end
    0
    let n in
        while envp n 8 * + @ do n 1 + n! end
        0 n 2 + 8 * 8192 + 3 0x22 -1 0 syscall.mmap
        let mem in
            mem 0 < if ret end
            "L2_IMAGE_TRY=" let a an in a mem an copy-bytes end
            mem 13 + im-tries @ 1 + dup 10 / '0' + swap 10 % '0' + 256 * + u16!
            mem 8192 + mem !
            envp mem 8200 + n 8 * copy-bytes
            "/proc/self/exe\0" drop mem 4096 + 4000 syscall.readlink drop
            mem 4096 + argv mem 8192 + syscall.execve drop
            "/proc/self/exe\0" drop argv mem 8192 + syscall.execve drop
        end
    end
end

#im-begin [*] -> [*]
# l2s starts: an image it has (a program), or that it is asked to open
# (--repl FILE, :open's L2_REPL_OPEN), taken before anything else is mapped.
word im-begin
    im-at @ if
        im-tried
        "/proc/self/exe\0" drop im-at @ im-load
        let h why n in
            h if h im-enter im-again "its memory's place is taken" n! why! end
            "this program cannot start: " why n "" im-die
        end
    end
    0 0
    let repl file in
        argc 1 - 0 max for i in
            argv i 1 + 8 * + @
            let a in
                a dup strlen "--repl" s= if 1 repl! elif a u8@ '-' != if a file! end
            end
        end
        repl 0 == if ret end
        im-tried
        "L2_REPL_OPEN" oa-getenv
        let asked in
            asked if
                asked file!
            else
                file 0 == if ret end
                file dup strlen im-source-name? if ret end
                file im-session? not if ret end
                argc 3 != if
                    "a saved session has the options it was saved with: " file dup strlen " is opened with no others" im-die
                end
            end
            file 0 im-load
            let h why n in
                h if h im-enter im-again "its memory's place is taken" n! why! end
                asked not if file dup strlen ": " why n im-die end
                2 "l2s: " syscall.write drop 2 file dup strlen syscall.write drop 2 ": " syscall.write drop
                2 why n syscall.write drop 2 "\n" syscall.write drop
            end
        end
    end
end

# ---- :save, :open and :build -------------------------------------------------

#im-cannot [*, what:ptr, wn:int, path:ptr, why:ptr | n:int] -> [*]
# "[repl] cannot save FILE: WHY".
word im-cannot
    let wa wn p a n in
        ct-tb-n @
        let s in
            "[repl] cannot " tb-append wa wn tb-append ' ' tb-byte p dup strlen tb-append ": " tb-append a n tb-append
            "\e[31m" s tb-take str-text rp-say
        end
    end
end

#tb-im-size [* | bytes:int] -> [*]
# 2.4 MB, to ct-tb.
word tb-im-size
    99999 + 100000 / dup 10 / tb-udec '.' tb-byte 10 % tb-udec " MB" tb-append
end

#im-other? [* | pid:int] -> [* | flag:flag]
# A process that runs another program than l2s (the session's own do not, and
# one that has ended runs none).
word im-other?
    ct-tb-n @ 8192 ct-alloc
    let pid s a in
        "/proc/" tb-append pid tb-udec "/exe" tb-append 0 tb-byte
        s tb-take str-text drop a 4096 syscall.readlink
        "/proc/self/exe\0" drop a 4096 + 4096 syscall.readlink
        let n k in n 0 > if a n a 4096 + k s= not else 0 end end
        a ct-give-back
    end
end

#im-processes [* | pid:int] -> [* | n:int]
# How many programs that process, one of the session's, has started and that
# run.
word im-processes
    ct-tb-n @ 0
    let pid s n in
        "/proc/" tb-append pid tb-udec "/task/" tb-append pid tb-udec "/children" tb-append 0 tb-byte
        s tb-take str-text drop 0 0 syscall.open
        let fd in
            fd 0 < if 0 ret end
            4096 ct-alloc
            let buf in
                fd buf 4095 syscall.read drop fd syscall.close drop
                while buf u8@ do
                    buf 0
                    while over u8@ '0' >= do 10 * over u8@ + '0' - swap 1 + swap end
                    let next kid in
                        kid im-other? if n 1 + n! end
                        next while dup u8@ ' ' == do 1 + end buf!
                    end
                end
            end
        end
        n
    end
end

#im-lost [*] -> [*, a:ptr | n:int]
# What of the session cannot be in a file.
word im-lost
    ct-tb-n @ 0
    let s nfds in
        rp-mark @ if "the marks" tb-append end
        rp @ ReplSession.pid@ if ct-tb-n @ s > if ", " tb-append end "the program attached to" tb-append end
        syscall.getpid im-processes rp-top @ dup 0 != over syscall.getpid != and if im-processes else drop 0 end +
        ct-tb-n @ s > over 0 > and if ", " tb-append end
        dup 0 > if ct-tb-n @ swap "running program" tb-rp-count else drop end
        IM-MAX-FD for i in
            # (not one that holds the place of a file an image had)
            i im-fd-opened? if i 3 0 syscall.fcntl 0x200000 band 0 == else 0 end if
                nfds 0 == if ct-tb-n @ s > if ", " tb-append end "open files: " else ", " end tb-append
                nfds 1 + nfds!
                i tb-udec
                ct-tb-n @
                let q in
                    "/proc/self/fd/" tb-append i tb-udec 0 tb-byte
                    4096 ct-alloc
                    let buf in
                        ct-tb q + buf 4096 syscall.readlink
                        let n in
                            ct-tb-n q !
                            n 0 > if " (" tb-append buf n tb-append ')' tb-byte end
                        end
                    end
                end
            end
        end
        s tb-take str-text
    end
end

#im-child [*, path:ptr, new:ptr, kind:int | entry:Entry] -> [*]
# This process, a copy of the prompt's, written to the file, under the name new
# until it is whole (0: done; else 1, and what is wrong is told).
word im-child
    let path new kind e in
        kind 2 == if "build" else "save" end
        kind im-start
        let what wn o:ImageOut in
            o 0 == if what wn path "no memory" im-cannot 1 exit end
            new 0x800c1 kind 2 == if 511 else 384 end syscall.open
            let fd in
                fd 0 < if what wn path fd strerror im-cannot 1 exit end
                o.head.addr
                let h:ImageHead in
                    h im-handlers
                    e h.entry!
                    0 rp-top! 0 rp-head! 0 rp-prev! 0 rp-dying! 0 rp-back! 0 rp-mark!
                    cth-pid 0 !
                    rp @ 0 ReplSession.pid!
                    argc argv im-forget-env
                    ct-args-cells @ dup @ swap 8 + @ im-forget-env
                    kind 1 == if im-exe-sum h.exe! end
                end
                o.failed@ 0 == if
                    kind 2 == if fd im-put-exe im-strip else 0 end
                    o.failed@ 0 == if fd swap im-write else drop o.failed@ end
                else
                    o.failed@
                end
                let failed in
                    failed 0 == if fd syscall.fsync drop new path syscall.rename dup 0 < if 0 swap - else drop 0 end failed! end
                    failed if what wn path failed strerror im-cannot 1 exit end
                end
            end
        end
    end
    0 exit
end noreturn

#im-put-exe [* | fd:int] -> [* | base:int]
# l2s's executable to the file, with where the image after it is.
word im-put-exe
    im-exe
    let fd a n in
        n 0 == if im-out @ 2 ImageOut.failed! 0 ret end
        n 4095 + -4096 band 0
        let base done in
            # (where l2s_image is in it: by the program headers)
            a 56 + u16@ for i in
                a a 32 + @ + i 56 * +
                let part in
                    im-at part 16 + @ -
                    let off in
                        part u32@ 1 == off 0 >= and off part 32 + @ < and if a part 8 + @ + off + base ! 1 done! end
                    end
                end
            end
            done 0 == if im-out @ 8 ImageOut.failed! 0 ret end
            0
            let at:int in
                while at n < do
                    fd a at + n at - syscall.write
                    dup 0 <= if 0 swap - 28 max im-out @ swap ImageOut.failed! 0 ret end
                    at + at!
                end
            end
            a n 8 + syscall.munmap drop
            base
        end
    end
end

#im-file [*, path:ptr, kind:int | entry:Entry] -> [* | bytes:int]
# The session written to the file by a copy of this process (0: it was not).
word im-file
    let path kind e in
        ct-tb-n @
        let s in
            path dup strlen tb-append '.' tb-byte syscall.getpid tb-udec ".tmp" tb-append 0 tb-byte
            s tb-take str-text drop
        end
        syscall.fork
        let new pid in
            pid 0 == if path new kind e im-child end
            pid 0 < if kind 2 == if "build" else "save" end path pid strerror im-cannot 0 ret end
            pid rp-wait 0 != if new syscall.unlink drop 0 ret end
        end
        path im-size
    end
end

#im-size [* | path:ptr] -> [* | bytes:int]
# A file's size (0: none).
word im-size
    144 ct-alloc
    let p st in p st syscall.newstat 0 == if st Stat.size@ else 0 end st ct-give-back end
end

#rp-save [*, a:ptr | n:int] -> [*]
# :save FILE.
word rp-save
    let a n in
        n 0 == if "\e[31m" "[repl] usage: :save <file>" rp-say ret end
        a n c-copy
        let p in
            a n im-source-name? if "save" p "a name ending in .sl is a source's" im-cannot ret end
            p im-size 0 > if p im-session? not else 0 end if
                "save" p "it is there already and is no saved session" im-cannot ret
            end
            im-lost
            let la ln in
                p 1 0 im-file
                let bytes in
                    bytes 0 == if ret end
                    ct-tb-n @
                    let s in
                        a n tb-append " (" tb-append bytes tb-im-size "): " tb-append im-holds tb-append
                        "\e[2m" "[repl] saved to " s tb-take str-text "" rp-say-word
                    end
                end
                ln if "\e[2m" "[repl] not in the file: " la ln "" rp-say-word end
            end
        end
    end
end

#rp-open [*, a:ptr | n:int] -> [*]
# :open FILE: l2s starts again with it, when it is whole and this l2s's.
word rp-open
    let a n in
        n 0 == if "\e[31m" "[repl] usage: :open <file>" rp-say ret end
        a n c-copy
        let p in
            p 0 im-load
            let h:ImageHead why wn in
                h 0 == if "open" p why wn im-cannot ret end
                h h.bytes@ syscall.munmap drop
            end
        end
        "L2_REPL_OPEN" a n rp-restart
    end
end

#im-complete? [*, path:ptr | entry:Entry] -> [* | ok:flag]
# Every word the entry calls is defined, and those that it calls in turn: the
# program would find out only when it comes there.  Their code is made now, so
# an error in one is told here.  (The standard library's own are not followed.)
word im-complete?
    nwords @ zero-pages
    nwords @ 8 * zero-pages 0 1
    let p e:Entry seen list i n in
        list e !
        seen e entry-no + 1 u8!
        while i n < do
            list i 8 * + @ e!
            i 1 + i!
            e.asmtext@ 0 == e.ct@ 0 != and if e.ct@ CtBody.file@ file-stdlib? not else 0 end if
                e rw-freeze
                e.ct@ CtBody.code@
                let cd:CgCode in
                    cd if cd.count@ else 0 end for k in
                        k cd.ops[] op-val
                        let op arg in
                            op 26 == if
                                arg as StrRec str-text im-known? not if
                                    ct-tb-n @
                                    let s in
                                        e.name@ e.name_len@ tb-append " calls '" tb-append arg as StrRec str-text tb-append "', which is not defined" tb-append
                                        "build" p s tb-take str-text im-cannot
                                    end
                                    0 ret
                                end
                            end
                            op 3 == op 25 == or if
                                # (as ct-resolve: the one of its name now)
                                arg 0xffffffff band dict +
                                dup Entry.seen@ 0 == if dup Entry.name@ over Entry.name_len@ find-name dup if nip else drop end end
                                dict -
                                let at in
                                    at 0 >= at nwords @ Entry.size * < and if
                                        seen at Entry.size / + u8@ 0 == if
                                            seen at Entry.size / + 1 u8!
                                            list n 8 * + dict at + !
                                            n 1 + n!
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    1
end

#im-known? [*, a:ptr | n:int] -> [* | flag:flag]
# Compile-time code finds a word of that name (see ct-late).
word im-known?
    let a n in
        n 1 > if a u8@ '&' == else 0 end if a 1 + a! n 1 - n! end
        a n find-name 0 != a n ct-builtin-id 0 != or a n sw-late 0 != or a n tail-late or
    end
end

#rp-build [*, a:ptr | n:int] -> [*]
# :build FILE [WORD]: a program of the session as it is, that runs the word
# (main).
word rp-build
    2dup rp-first-token
    let a n fa fn in
        fn 0 == if "\e[31m" "[repl] usage: :build <file> [word]" rp-say ret end
        fa fn + a n + fa fn + - rp-first-token
        dup 0 == if 2drop "main" end
        fa fn c-copy
        let wa wn p in
            fa fn im-source-name? if "build" p "a name ending in .sl is a source's" im-cannot ret end
            wa wn find-name
            let e:Entry in
                e 0 == if wa wn rp-not-found ret end
                e.kind@ 5 == e.kind@ 7 == or if "build" p "the program starts at a word, not a macro or an extern" im-cannot ret end
                p e im-complete? not if ret end
                p 2 e im-file
                let bytes in
                    bytes 0 == if ret end
                    ct-tb-n @
                    let s in
                        fa fn tb-append " (" tb-append bytes tb-im-size "): it starts at " tb-append wa wn tb-append
                        "\e[2m" "[repl] built " s tb-take str-text "" rp-say-word
                    end
                end
            end
        end
    end
end

#im-strip [*] -> [*]
# What a program does not need and nobody should find in it: the lines typed
# that define nothing, the session's record and history, this machine's
# directories.  (A definition's text stays: what compile-time code calls is
# compiled from it when it is first called.)
word im-strip
    im-strip-lines
    im-strip-session
    im-strip-paths
    argc for i in argv i 8 * + @ dup strlen im-blank end
    ct-args-cells @
    let cells in cells @ for i in cells 8 + @ i 8 * + @ dup strlen im-blank end end
    # (texts being made: none)
    ct-tb 0x4000000 4095 - 4 syscall.madvise drop
end

#im-blank [*, a:ptr | n:int] -> [*]
inline word im-blank 0 fill-bytes end

#im-strip-lines [*] -> [*]
# The texts of the inputs that nothing is compiled from: not those a word, a
# quotation or a macro is in, but a line's own run word.
word im-strip-lines
    nfiles @ zero-pages
    let kept in
        nwords @ for i in
            dict i Entry.[]
            let e:Entry in
                e.name@ e.name_len@ "__l2s_top_" starts_with? not if
                    kept e.name@ im-keep
                    kept e.asmtext@ dup if str-text drop end im-keep
                    e.kind@ 1 == e.kind@ 5 == or if kept e.body@ im-keep end
                    e.ct@ if kept e.ct@ CtBody.start@ im-keep end
                end
            end
        end
        nfiles @ for i in
            i files entry
            let f:File in
                f.path@ f.path_len@ "<repl>" s= kept i + u8@ 0 == and if f.start@ f.end@ f.start@ - im-blank end
            end
        end
    end
end

#im-keep [*, kept:ptr | a:ptr] -> [*]
# The file whose text a is in is kept.
word im-keep
    let kept a in
        a srcbuf >= a src-free @ < and if
            a addr-file dup if files - File.size / kept + 1 u8! else drop end
        end
    end
end

#im-strip-session [*] -> [*]
# The session's record: the lines, the history, the editor's name.
word im-strip-session
    rp @
    let r:ReplSession in
        3 for k in
            r k 8 * + @
            let l:List in
                l.count@ for i in l i list-text im-blank end
            end
        end
        r.editor@ str-text im-blank
        r.note@ dup if str-text im-blank else drop end
        r.path@ dup strlen im-blank
        r.line@
        let le in
            le le_history_count for i in le i le_history_get im-blank end
            le le_free
        end
    end
    # (of the input's table the pages it used, but its first, which says how
    # large it is)
    rp-input @ dup if
        dup 4095 + -4096 band
        let from page in from page from - im-blank page 0x200000 4 syscall.madvise drop end
    else
        drop
    end
end

#im-strip-paths [*] -> [*]
# Files under the names they have in their directories (the standard library's:
# stdlib/NAME), and no directories to look in.
word im-strip-paths
    in-path 0 !
    0 incs entry text-of
    let own on in
        nfiles @ for i in
            i files entry
            let f:File in
                f.path@ f.path_len@
                let a n in
                    # (what another file of that path left)
                    while n 0 > if a u8@ 0 == else 0 end do a 1 + a! n 1 - n! end
                    n on 7 + > if a on own on s= a on + 7 "stdlib/" s= and else 0 end if on else a n "/" last_index_of 1 + end
                    let k in
                        a k + f.path! n k - f.path_len!
                        k 0 > k on != and if a k a k + n k - im-hide end
                    end
                end
            end
        end
        nincs @ for i in
            i incs entry
            let t:Text in t.at@ own != if t.at@ t.len@ 0 0 im-hide end 0 t.len! end
        end
        own on 0 0 im-hide
    end
    nincs 0 !
    std-cache @ if std-cache @ str-text im-blank end
    std-cache 24 im-blank
end

#im-hide [*, dir:ptr, dn:int, name:ptr | n:int] -> [*]
# A directory taken out of the texts l2s keeps, where that name comes after it
# (none: wherever it is).
word im-hide
    let a dn b n in
        dn 1 <= if ret end
        0 dn n + 3 0x22 -1 0 syscall.mmap
        let what in
            a what dn copy-bytes b what dn + n copy-bytes
            pool pool-free @ what dn n im-hide-in
            ct-heap ct-free @ what dn n im-hide-in
            what dn n + syscall.munmap drop
        end
    end
end

#im-hide-in [*, from:ptr, to:ptr, what:ptr, dn:int | n:int] -> [*]
word im-hide-in
    let from to what dn n in
        dn n +
        let len in
            what u8@
            let first in
                while from len + to <= do
                    from u8@ first == if from len what len s= else 0 end if from dn im-blank end
                    from 1 + from!
                end
            end
        end
    end
end
