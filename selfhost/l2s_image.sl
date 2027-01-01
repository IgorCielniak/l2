# The image of l2s's memory in a file: a session of the REPL and a program made of one
# (l2s_session.sl), the start of a compile kept for the next (l2s_prefix.sl).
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
# nothing but registers and the native stack), and the caller goes on in it.

import lang/short_circuit.sl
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

[*] -> [* | int]
inline word IM-MAGIC 0x0a4547414d49324c end     # "L2IMAGE\n"
[*] -> [* | int]
inline word IM-VERSION 1 end
[*] -> [* | int]
inline word IM-MAX-FD 512 end

# (after ImageOut in its memory)
[*] -> [* | int]
inline word IM-BUF 0x10000 end          # the pages to write next
[*] -> [* | int]
inline word IM-BUF-SIZE 0x100000 end
[*] -> [* | int]
inline word IM-TEXT 0x200000 end        # /proc/self/maps, pagemap's cells
[*] -> [* | int]
inline word IM-TEXT-SIZE 0x1000000 end
[*] -> [* | int]
inline word IM-MAPS 0x1200000 end       # the ImageMaps
[*] -> [* | int]
inline word IM-RUNS 0x2000000 end       # the ImageRuns
[*] -> [* | int]
inline word IM-ROOM 0x20000000 end

global im-out               # an ImageOut
global im-own               # l2s's .data and .bss, when they came from an image
global im-own-end
global im-tries             # how often l2s started again (im-again)
global im-first             # a file's first cell
global im-fds0              # the descriptors open when the session began (a byte each)

[*] -> [*]
word l2s-image-decl "align 8\nl2s_image: dq 0" ct-output-append-data end
compile-only
compile-time l2s-image-decl

# Where l2s's executable has an image (0: none).
[*] -> [* | cell:ptr:rax]
inline :asm im-at { lea rax, [rel l2s_image] } ;

# n bytes (whole cells) more into the sum: any cell that differs gives
# another one.
[*, a:ptr:rsi, n:int:rcx | h:int:rax] -> [* | h:int:rax]
:asm im-hash {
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

# A page copied, addresses from low up to high as 0; 0 when it is all zeros.
[*, from:ptr:rsi, to:ptr:rdi, low:int:rcx | high:int:rdx] -> [* | any:int:rax]
:asm im-page {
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

# The first of pagemap's cells from i on of a page that is there (n: none).
[*, cells:ptr:rsi, n:int:rcx | i:int:rax] -> [* | i:int:rax]
:asm im-present {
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

# The first of the cells from i on that is not 0 (n: none).
[*, cells:ptr:rsi, n:int:rcx | i:int:rax] -> [* | i:int:rax]
:asm im-nonzero {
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

# l2s's own memory made new, the pages put in their places and the mappings
# protected.  (The offsets are ImageHead's.)
[* | head:ptr:rdi] -> [* | head:ptr:rax]
:asm im-restore {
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

# ---- What the kernel keeps for the process -----------------------------------

# The signals' handlers and their stack, and the segments' bases, noted.
[* | head:ImageHead] -> [*]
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

[* | head:ImageHead] -> [*]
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

# The session begins: the descriptors it was given.
[*] -> [*]
word im-note-fds
    IM-MAX-FD ct-alloc im-fds0!
    IM-MAX-FD for i in im-fds0 @ i + i 1 0 syscall.fcntl 0 >= u8! end
end

# A descriptor the session opened.
[* | fd:int] -> [* | bool]
word im-fd-opened?
    let fd in fd 2 > im-fds0 @ fd + u8@ 0 == and and-if fd 1 0 syscall.fcntl 0 >= end end
end

# The session's descriptors, noted.
[* | head:ImageHead] -> [*]
word im-open-fds
    let h:ImageHead in
        IM-MAX-FD for i in
            i im-fd-opened? if
                h ImageHead.fds.offset + h.nfds@ 2 * + i u16!
                1 h.nfds+!
            end
        end
    end
end

# Their numbers taken: a read or a write of one is an error (EBADF), not
# another file's.
[* | head:ImageHead] -> [*]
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

[*, fds:ptr, n:int | fd:int] -> [* | bool]
word im-fd-in?
    let fds n fd in n for i in fds i 2 * + u16@ fd == if 1 ret end end 0 end
end

# ---- Writing -----------------------------------------------------------------

# n bytes to the file, and into its sum.
[*, a:ptr | n:int] -> [*]
word im-put
    im-out @
    let a n o:ImageOut in
        a n o.sum@ im-hash o.sum!
        o.head.addr dup ImageHead.bytes@ n + ImageHead.bytes!
        while n 0 > o.failed@ 0 == and do
            o.fd@ a n syscall.write
            let done in
                done 0 > if done a+! n done - n! elif done -4 != if done 0 == if 28 else 0 done - end o.failed! end
            end
        end
    end
end

[*] -> [*]
word im-flush
    im-out @
    let o:ImageOut in o IM-BUF + o.n@ im-put 0 o.n! end
end

# The page at that address, read at from, among what is written when there is
# something in it.
[*, page:int | from:ptr] -> [*]
word im-take
    im-out @ dup ImageOut.head.addr
    let page from o:ImageOut h:ImageHead in
        o.n@ IM-BUF-SIZE == if im-flush end
        from o IM-BUF + o.n@ + o.low@ o.high@ im-page 0 == if ret end
        4096 o.n+!
        o IM-RUNS + h.nruns@ ImageRun.size * +
        let r:ImageRun in
            h.nruns@ and-if r ImageRun.size - dup ImageRun.at@ swap ImageRun.bytes@ + page == end if
                r ImageRun.size - ImageRun.bytes.addr 4096 +!
            else
                page r.at! 4096 r.bytes!
                1 h.nruns+!
                r ImageRun.size 2 * + im-out @ - IM-ROOM > if 12 o.failed! 0 h.nruns! end
            end
        end
    end
end

# The hex number at a, and where it ends.
[* | a:ptr] -> [*, a:ptr | int]
word im-hex
    0
    let a x in
        begin
            a u8@
            let c in
                c '0' >= c '9' <= and if c '0' - elif c 'a' >= c 'f' <= and if c 'a' - 10 + else a x ret end
                x 4 shl + x!
            end
            1 a+!
        again
    end
end

# The mappings an image has, from /proc/self/maps.  Not the kernel's, l2s's code
# (its executable's), and what of l2s's own is only for its processes.
[*] -> [*]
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
                n+!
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
                            pn 2 >= and-if pa 2 "[v" s= pa pn "[stack]" s= or end if continue end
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
                                    1 h.nmaps+!
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# Every page written that has something; readable already: opened.
[*, from:ptr, to:ptr | opened:bool] -> [*]
word im-pages
    let from to opened in
        opened not if from to from - 1 syscall.mprotect drop end
        while from to < do from as int from im-take 4096 from+! end
    end
end

# im-map-pages for a large mapping before Linux 6.7: mincore, a byte a page and
# the empty parts at once.  It does not know pages that are swapped out: 0 when
# this process has some.
[*, from:ptr, to:ptr | opened:bool] -> [* | ok:bool]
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
                        1 i+!
                    again
                end
                n 12 shl from+!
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

# A mapping's pages, those the kernel has made.
[* | m:ImageMap] -> [*]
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
                    4096 from+!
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
                            1 i+!
                        again
                    end
                    n 12 shl from+!
                end
            end
        end
    end
end

global rp-head    # shared: its child the session goes on in (0: the one it made last)
global rp-back              # (a ReplBack)

# The memory an image is written with (0: none).
[* | kind:int] -> [* | out:ImageOut]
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

# This process's memory to the file, from base on.
[*, fd:int | base:int] -> [* | errno:int]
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

# l2s's executable, read into a mapping of its own (0 0: it cannot be).
[*] -> [*, a:ptr | n:int]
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
                    got+!
                end
                fd syscall.close drop
                a n
            end
        end
    end
end

# Which l2s this is: its executable's sum.
[*] -> [* | sum:int]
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

# The file at path (a C string) starts as an image does.
[* | path:ptr] -> [* | bool]
word im-session?
    0x80000 0 syscall.open
    let fd in
        fd 0 < if 0 ret end
        fd im-first 8 0 syscall.pread64 8 == and-if im-first @ IM-MAGIC == end
        fd syscall.close drop
    end
end

# The image in the file at path (a C string) from base on, in a mapping of its
# own; 0 and why not.
[*, path:ptr | base:int] -> [*, head:ImageHead, why:ptr | n:int]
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
                        got+!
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

# What is wrong with an image read (an empty text: nothing).
[*, got:int, bytes:int | head:ImageHead] -> [*, why:ptr | n:int]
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
        h.kind@ 1 == and-if h.exe@ im-exe-sum != end if
            "another build of l2s wrote it (only the same one can open it)" ret
        end
        "" 
    end
end

[*, head:ImageHead | i:int] -> [* | m:ImageMap]
word im-map@
    let h:ImageHead i in h 4096 + h.pages@ + h.nruns@ ImageRun.size * + i ImageMap.size * + end
end

# The image moved to where none of its mappings goes (0: it cannot be).
[* | head:ImageHead] -> [* | head:ImageHead]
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
                0x10000000000 to+!
                to 0x700000000000 > if 0 ret end
            again
        end
    end
end

# The image's mappings made, but l2s's own memory.
[* | head:ImageHead] -> [* | ok:bool]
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

# ---- Going on ----------------------------------------------------------------

# How often l2s has started again for a place that was taken: in the first
# variable of the environment (im-again), which goes.
[*] -> [*]
word im-tried
    envp @ dup if dup strlen "L2_IMAGE_TRY=" starts_with? end not if ret end
    envp @ 13 + 0
    let a n in
        while a u8@ do n 10 * a u8@ + '0' - n! 1 a+! end
        n im-tries!
    end
    # (the arguments one cell up, over it: envp comes after them)
    argv 8 + argv argc 1 + 8 * memmove
    argc argv 8 + im-set-args
end

# Starts l2s again as it was started: the kernel puts the few mappings it makes
# itself (the vDSO) at random addresses, and one was where the image goes.
# Comes back when that has not helped a hundred times.
[*] -> [*]
word im-again
    im-tries @ 99 >= if ret end
    0
    let n in
        while envp n 8 * + @ do 1 n+! end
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
