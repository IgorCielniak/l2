# l2s's own linker: ELF objects (the program's, the link files', the
# members archives give) linked into an executable or a shared library,
# with the dynamic loader binding them to shared libraries (PT_INTERP,
# PT_DYNAMIC, .dynsym and its hash table, a GOT and a lazy PLT, copy
# relocations for C data, thread-local storage), and the ar archive of
# --artifact static.  ld, cc and ar are needed only with --linker ld or
# cc, and to link what the own linker cannot (thin archives, linker
# scripts beyond lists of inputs, ld options it does not know): then ld
# or cc links it, unless --linker own was asked for.  REL objects are
# linked as RELA ones (each addend read from the bytes it relocates); a
# dynamic relocation in a read-only section of a shared library or PIE
# makes it DT_TEXTREL (-z text: an error).
#
# Thread-local storage is laid out as ld lays it out (.tdata, .tbss,
# PT_TLS, the thread pointer at the segment's end rounded up to its
# alignment), and an executable's general and local dynamic code and TLS
# descriptors are relaxed as ld relaxes them: to initial exec (a GOT
# entry, R_X86_64_TPOFF64) for a shared library's variable, else to
# local exec.  A shared library keeps the models its code uses (DTPMOD64
# and DTPOFF64 pairs, TLSDESC, TPOFF64 with DF_STATIC_TLS).
#
# Symbols are bound as ld binds them: an executable's references to a
# shared library's functions go through the PLT (the PLT entry is the
# function's address where its address is taken), to its data through a
# copy in .bss (a copy relocation); a shared library's references to its
# own global symbols of default visibility through the PLT, the GOT and
# symbolic relocations, so that the program may preempt them.  A symbol
# bound to a versioned library's (libc's) records that version, as ld's
# do (.gnu.version, .gnu.version_r); .dynsym has a DT_HASH and a
# DT_GNU_HASH table (--hash-style); the part of the writable segment up
# to .got (all of .got.plt with -z now) is PT_GNU_RELRO, read-only once
# the dynamic loader has relocated it (-z norelro: none).

# The linker's variables, a cell each, in a bss of their own.
word lk-vars-decl "alignb 16\nl2s_elf_vars: resb 0x300" ct-output-append-bss end
compile-only
compile-time lk-vars-decl

inline :asm lk-objs { lea rax, [rel l2s_elf_vars + 0]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-sos { lea rax, [rel l2s_elf_vars + 8]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-syms { lea rax, [rel l2s_elf_vars + 16]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-smap { lea rax, [rel l2s_elf_vars + 24]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-kind { lea rax, [rel l2s_elf_vars + 32]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-pie { lea rax, [rel l2s_elf_vars + 40]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-strip { lea rax, [rel l2s_elf_vars + 48]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-dyn { lea rax, [rel l2s_elf_vars + 56]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-base { lea rax, [rel l2s_elf_vars + 64]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-osec { lea rax, [rel l2s_elf_vars + 72]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-err { lea rax, [rel l2s_elf_vars + 80]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-why { lea rax, [rel l2s_elf_vars + 88]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-ldirs { lea rax, [rel l2s_elf_vars + 96]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-rpath { lea rax, [rel l2s_elf_vars + 104]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-soname { lea rax, [rel l2s_elf_vars + 112]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-nplt { lea rax, [rel l2s_elf_vars + 120]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-ngot { lea rax, [rel l2s_elf_vars + 128]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-nrela { lea rax, [rel l2s_elf_vars + 136]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-ndsym { lea rax, [rel l2s_elf_vars + 144]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-dynstr { lea rax, [rel l2s_elf_vars + 152]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-rela { lea rax, [rel l2s_elf_vars + 160]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-dsyms { lea rax, [rel l2s_elf_vars + 168]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-maps { lea rax, [rel l2s_elf_vars + 176]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-sodefs { lea rax, [rel l2s_elf_vars + 184]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-soundefs { lea rax, [rel l2s_elf_vars + 192]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-libc { lea rax, [rel l2s_elf_vars + 200]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-out { lea rax, [rel l2s_elf_vars + 208]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-bindnow { lea rax, [rel l2s_elf_vars + 216]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-expall { lea rax, [rel l2s_elf_vars + 224]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-groups { lea rax, [rel l2s_elf_vars + 232]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-ars { lea rax, [rel l2s_elf_vars + 240]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-asneeded { lea rax, [rel l2s_elf_vars + 248]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-interp { lea rax, [rel l2s_elf_vars + 256]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-msg { lea rax, [rel l2s_elf_vars + 264]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-keep { lea rax, [rel l2s_elf_vars + 272]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-gotv { lea rax, [rel l2s_elf_vars + 280]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-mode { lea rax, [rel l2s_elf_vars + 288]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-unsup { lea rax, [rel l2s_elf_vars + 296]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-nlocal { lea rax, [rel l2s_elf_vars + 304]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-ndtag { lea rax, [rel l2s_elf_vars + 312]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-copysz { lea rax, [rel l2s_elf_vars + 320]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-syn { lea rax, [rel l2s_elf_vars + 328]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-nph { lea rax, [rel l2s_elf_vars + 336]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-symtab { lea rax, [rel l2s_elf_vars + 344]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-strtab { lea rax, [rel l2s_elf_vars + 352]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-shstr { lea rax, [rel l2s_elf_vars + 360]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-rplt { lea rax, [rel l2s_elf_vars + 368]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-ehsz { lea rax, [rel l2s_elf_vars + 376]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-rc { lea rax, [rel l2s_elf_vars + 384]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-gotplt-g { lea rax, [rel l2s_elf_vars + 392]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-nneed { lea rax, [rel l2s_elf_vars + 400]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-sonoff { lea rax, [rel l2s_elf_vars + 408]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-rpoff { lea rax, [rel l2s_elf_vars + 416]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-njs { lea rax, [rel l2s_elf_vars + 424]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-tlsb { lea rax, [rel l2s_elf_vars + 432]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-tlsoff { lea rax, [rel l2s_elf_vars + 440]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-skip { lea rax, [rel l2s_elf_vars + 448]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-ldgot { lea rax, [rel l2s_elf_vars + 456]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-stls { lea rax, [rel l2s_elf_vars + 464]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-textrel { lea rax, [rel l2s_elf_vars + 472]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-relro { lea rax, [rel l2s_elf_vars + 480]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-hashst { lea rax, [rel l2s_elf_vars + 488]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-nodefs { lea rax, [rel l2s_elf_vars + 496]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-relro-end { lea rax, [rel l2s_elf_vars + 504]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-vdelta { lea rax, [rel l2s_elf_vars + 512]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-ztext { lea rax, [rel l2s_elf_vars + 520]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-nverneed { lea rax, [rel l2s_elf_vars + 528]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-vers { lea rax, [rel l2s_elf_vars + 536]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-nvn { lea rax, [rel l2s_elf_vars + 544]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-ngh { lea rax, [rel l2s_elf_vars + 552]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-gnb { lea rax, [rel l2s_elf_vars + 560]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-gmw { lea rax, [rel l2s_elf_vars + 568]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-gsh { lea rax, [rel l2s_elf_vars + 576]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-tbmode { lea rax, [rel l2s_elf_vars + 584]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-fx { lea rax, [rel l2s_elf_vars + 592]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-f1x { lea rax, [rel l2s_elf_vars + 600]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-oldtags { lea rax, [rel l2s_elf_vars + 608]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-bstatic { lea rax, [rel l2s_elf_vars + 616]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-ehv { lea rax, [rel l2s_elf_vars + 624]
    sub r12, 8
    mov [r12], rax
} ;
inline :asm lk-nsecs { lea rax, [rel l2s_elf_vars + 632]
    sub r12, 8
    mov [r12], rax
} ;

# The relocation being linked (lk-rc's block): its object, its section,
# its symbol (rc.g its global, -1 for a local one), type, offset, addend,
# whether its section is writable, the pass (0 scan, 1 count, 2 apply),
# its address in the output and the address of its bytes, the symbol's
# address, whether that is not an address the load moves, the section's
# bytes in the object, the symbol's size, (rc.x) whether its section is
# code, (rc.sz) the section's size.
#rc.oi [*] -> [* | addr]
word rc.oi lk-rc @ 0 + end
#rc.t [*] -> [* | addr]
word rc.t lk-rc @ 8 + end
#rc.si [*] -> [* | addr]
word rc.si lk-rc @ 16 + end
#rc.g [*] -> [* | addr]
word rc.g lk-rc @ 24 + end
#rc.ty [*] -> [* | addr]
word rc.ty lk-rc @ 32 + end
#rc.off [*] -> [* | addr]
word rc.off lk-rc @ 40 + end
#rc.add [*] -> [* | addr]
word rc.add lk-rc @ 48 + end
#rc.wr [*] -> [* | addr]
word rc.wr lk-rc @ 56 + end
#rc.mode [*] -> [* | addr]
word rc.mode lk-rc @ 64 + end
#rc.P [*] -> [* | addr]
word rc.P lk-rc @ 72 + end
#rc.ptr [*] -> [* | addr]
word rc.ptr lk-rc @ 80 + end
#rc.S [*] -> [* | addr]
word rc.S lk-rc @ 88 + end
#rc.abs [*] -> [* | addr]
word rc.abs lk-rc @ 96 + end
#rc.data [*] -> [* | addr]
word rc.data lk-rc @ 104 + end
#rc.size [*] -> [* | addr]
word rc.size lk-rc @ 112 + end
#rc.k [*] -> [* | addr]
word rc.k lk-rc @ 120 + end
#rc.x [*] -> [* | addr]
word rc.x lk-rc @ 128 + end
#rc.sz [*] -> [* | addr]
word rc.sz lk-rc @ 136 + end

# ---- Small tools -------------------------------------------------------------

#lk-z [* | n] -> [* | addr]
# A zeroed block of n bytes (halloc's).
word lk-z
    dup halloc dup rot memzero
end

#lk-al [*, x | a] -> [* | y]
# x rounded up to a multiple of a (a power of 2; 0 and 1 leave it).
word lk-al
    dup 2 < if drop ret end
    1 - dup rot + swap bnot band
end

#lk-hold [* | addr] -> [* | addr]
# The block freed when the link ends.
word lk-hold
    lk-keep @ vec-add lk-keep @ swap vec-at over !
end

#lk-cstring [*, addr | n] -> [* | cstr]
# A copy with a NUL after it, freed when the link ends.
word lk-cstring
    with a n in
        n @ 1 + lk-z lk-hold
        dup a @ n @ memcpy 2drop
    end
end

# A vector: 32 bytes, [ptr, count, room, record size]; a record's address
# holds until the next vec-add.

#vec-new [* | rs] -> [* | v]
# An empty vector of records of rs bytes.
word vec-new
    with rs in
        32 halloc
        dup rs @ 16 * lk-z !
        dup 8 + 0 !
        dup 16 + 16 !
        dup 24 + rs @ !
    end
end

#vec-grow [* | v] -> [*]
# Twice the room.
word vec-grow
    with v in
        v @ 16 + @ 2 * v @ 24 + @ * lk-z
        dup v @ @ v @ 8 + @ v @ 24 + @ * memcpy 2drop
        v @ @ hfree
        v @ swap !
        v @ 16 + dup @ 2 * !
    end
end

#vec-add [* | v] -> [* | i]
# A zeroed record added at the end: its index.
word vec-add
    with v in
        v @ 8 + @ v @ 16 + @ >= if v @ vec-grow end
        v @ 8 + @
        v @ 8 + 1 +!
    end
end

#vec-at [*, v | i] -> [* | addr]
# The record's address.
word vec-at over 24 + @ * swap @ + end

#vec-n [* | v] -> [* | n]
# How many records.
word vec-n 8 + @ end

#vec-drop [* | v] -> [*]
# The vector's memory freed (0: nothing).
word vec-drop
    dup 0 == if drop ret end
    dup @ hfree hfree
end

#buf-put [*, v, addr | n] -> [* | off]
# The bytes appended to the byte vector: where they start.
word buf-put
    with v a n in
        while v @ 8 + @ n @ + v @ 16 + @ > do v @ vec-grow end
        v @ 8 + @
        dup v @ @ + a @ n @ memcpy 2drop
        v @ 8 + n @ +!
    end
end

#buf-zeros [*, v | n] -> [* | off]
# n zero bytes appended: where they start.
word buf-zeros
    with v n in
        while v @ 8 + @ n @ + v @ 16 + @ > do v @ vec-grow end
        v @ 8 + @
        v @ 8 + n @ +!
    end
end

#buf-str [*, v, addr | n] -> [* | off]
# The text and a NUL appended: where it starts.
word buf-str
    with v a n in
        v @ a @ n @ buf-put
        v @ 1 buf-zeros drop
    end
end

#buf-ptr [*, v | off] -> [* | addr]
# The address of the byte at off.
word buf-ptr swap @ + end

# ---- Messages ------------------------------------------------------------------

#msg [*, addr | n] -> [*]
# Text added to the message being made.
word msg lk-msg @ -rot buf-put drop end

#msg-dec [* | x] -> [*]
# A number added to the message, in decimal.
word msg-dec
    dup 0 < if "-" msg neg end
    32 lk-z
    with x b in
        31
        with i in
            begin
                i i @ 1 - !
                b @ i @ + x @ 10 u% '0' + c!
                x x @ 10 u/ !
                x @ 0 == if break end
            again
            b @ i @ + 31 i @ - msg
        end
        b @ hfree
    end
end

#msg-hex [* | x] -> [*]
# A number added to the message, as 0x and hexadecimal digits.
word msg-hex
    "0x" msg
    32 lk-z
    with x b in
        31
        with i in
            begin
                i i @ 1 - !
                x @ 15 band dup 10 < if '0' else 87 end + b @ i @ + swap c!
                x x @ 4 shr !
                x @ 0 == if break end
            again
            b @ i @ + 31 i @ - msg
        end
        b @ hfree
    end
end

#msg-out [*] -> [*]
# The message and a newline on stderr; a new message starts.
word msg-out
    "\n" msg
    2 lk-msg @ @ lk-msg @ vec-n write-all
    lk-msg @ 8 + 0 !
end

#msg-error [*] -> [*]
# "[error] link: " starts a message of an error, which fails the link.
word msg-error
    lk-msg @ 8 + 0 !
    "[error] link: " msg
    lk-err 1 +!
end

#lk-error [*, addr | n] -> [*]
# An error of the link, said.
word lk-error msg-error msg msg-out end

#lk-unsupported [*, addr | n] -> [*]
# What the own linker cannot link: the reason kept (lk-why), the link
# stopped; ld or cc may link it instead.
word lk-unsupported
    lk-unsup @ if 2drop ret end
    lk-cstring lk-why swap !
    lk-unsup 1 !
end

#lk-unsupported-n [*, addr, n | x] -> [*]
# lk-unsupported with a number after the text.
word lk-unsupported-n
    lk-msg @ 8 + 0 !
    -rot msg msg-dec
    lk-msg @ @ lk-msg @ vec-n lk-unsupported
    lk-msg @ 8 + 0 !
end

#lk-unsupported-s [*, addr, n, name | name-n] -> [*]
# lk-unsupported with a name after the text.
word lk-unsupported-s
    lk-msg @ 8 + 0 !
    2swap msg msg
    lk-msg @ @ lk-msg @ vec-n lk-unsupported
    lk-msg @ 8 + 0 !
end

#lk-cc? [*] -> [* | flag]
# The C compiler links the program when the own linker cannot (--libc),
# with libraries and directories of its own (libgcc's, libstdc++'s).
word lk-cc? lk-libc @ lk-kind @ 0 == and end

#lk-bad? [*] -> [* | flag]
# The link has failed or stopped.
word lk-bad? lk-err @ 0 != lk-unsup @ or end

# ---- Files -----------------------------------------------------------------------

#lk-map [* | cpath] -> [*, addr | n]
# The file mapped read-only (unmapped when the link ends); 0 0 when it
# cannot be read or is empty.
word lk-map
    0 0 syscall.open
    dup 0 < if drop 0 0 ret end
    with fd in
        fd @ 0 2 syscall.lseek
        with n in
            n @ 0 <= if fd @ syscall.close drop 0 0 ret end
            0 n @ 1 2 fd @ 0 mmap
            fd @ syscall.close drop
            dup 0 < if drop 0 0 ret end
            lk-maps @ vec-add lk-maps @ swap vec-at
            2dup swap ! 8 + n @ !
            n @
        end
    end
end

#lk-there? [* | cpath] -> [* | flag]
# The file exists.
word lk-there? 0 2 21 syscall 0 == end

#lk-path [*, dir, dn, name | nn] -> [* | cpath]
# dir/name, a C string freed when the link ends.
word lk-path
    with d dn a n in
        dn @ n @ + 2 + lk-z lk-hold
        dup d @ dn @ memcpy 2drop
        dup dn @ + '/' c!
        dup dn @ + 1 + a @ n @ memcpy 2drop
    end
end

#lk-cstring-n [* | cstr] -> [*, addr | n]
# The C string as text.
word lk-cstring-n dup strlen end

# ---- ELF records -------------------------------------------------------------------
#
# An input object (lk-objs, 128 bytes): +0 its bytes, +8 their count, +16
# its name (a C string), +24 the section headers, +32 their count, +40 the
# symbols, +48 their count, +56 the symbols' names, +64 the sections'
# names, +72 where each section goes (16 bytes each: the output section
# + 1, 0 for none, and the offset in it), +80 each symbol's global (-1:
# a local one), +88 the first global symbol, +96 each local symbol's GOT
# entry + 1 (0 until one needs one), +104 its TLS GOT entries + 1 (24
# bytes each: lk-got-cell's kinds 1, 2 and 5).
#
# A global symbol (lk-syms, 192 bytes): +0 +8 its name, +16 its state (0
# undefined, 1 defined by an object, 2 by a shared library, 3 common, 4
# defined by the link), +24 the object or library, +32 its section in the
# object, +40 its value there (a common's: its offset in .bss), +48 its
# st_info, +56 its visibility, +64 its size, +72 flags (1 PLT, 2 GOT, 4
# a copy relocation, 8 the PLT entry is its address, 16 in .dynsym, 32
# referred to, 64 referred to not weakly), +80 its address, +88 its PLT
# entry, +96 its GOT entry + 1, +104 its index in .dynsym, +112 its index
# in the library's symbols, +152 +160 +168 its TLS GOT entries + 1
# (lk-got-cell's kinds 1, 2 and 5).
#
# A shared library (lk-sos, 96 bytes): +0 its bytes, +8 their count, +16
# +24 its DT_NEEDED name, +32 the dynamic symbols, +40 their count, +48
# their names, +56 their versions (0: none), +64 needed only when used,
# +72 used.
#
# An archive (lk-ars, 64 bytes): +0 its bytes, +8 their count, +16 its
# name, +24 the symbols its index has, +32 their members' offsets, +40
# their names, +48 the members loaded (a vector of offsets).
#
# An output section (lk-osec, 112 bytes): +0 +8 its name, +16 type, +24
# flags, +32 alignment, +40 size, +48 address, +56 file offset, +64 its
# bytes, +72 its index among the section headers (0: not written), +80
# sh_link (an output section), +88 sh_info, +96 sh_entsize.
#
# The output sections in their order (lk-osec-init's): the read-only
# segment's up to LK_PLT, the code's up to LK_RW, the writable one's up
# to LK_NOS (PT_GNU_RELRO's up to LK_GOT, LK_GOTPLT too with -z now),
# then the sections not loaded.
const LK_INTERP 0
const LK_HASH 1
const LK_GNUHASH 2
const LK_DYNSYM 3
const LK_DYNSTR 4
const LK_VERSYM 5
const LK_VERNEED 6
const LK_RELADYN 7
const LK_RELAPLT 8
const LK_RODATA 9
const LK_EHHDR 10
const LK_EHFRAME 11
const LK_PLT 12
const LK_TEXT 13
const LK_RW 14
const LK_TDATA 14
const LK_TBSS 15
const LK_INIT 16
const LK_FINI 17
const LK_RELROD 18
const LK_DYNAMIC 19
const LK_GOT 20
const LK_GOTPLT 21
const LK_DATA 22
const LK_BSS 23
const LK_NOS 24

#lk-obj [* | oi] -> [* | o]
# The object's record.
word lk-obj lk-objs @ swap vec-at end

#lk-g [* | g] -> [* | gs]
# The global symbol's record.
word lk-g lk-syms @ swap vec-at end

#lk-so [* | si] -> [* | s]
# The shared library's record.
word lk-so lk-sos @ swap vec-at end

#lk-os [* | k] -> [* | os]
# The output section's record.
word lk-os lk-osec @ swap vec-at end

#lk-shdr [*, o | k] -> [* | sh]
# The object's section header k.
word lk-shdr 64 * swap 24 + @ + end

#lk-sym [*, o | k] -> [* | sym]
# The object's symbol k.
word lk-sym 24 * swap 40 + @ + end

#lk-sym-name [*, o | sym] -> [*, addr | n]
# The symbol's name.
word lk-sym-name u32@ swap 56 + @ + dup strlen end

#lk-sec-name [*, o | sh] -> [*, addr | n]
# The section's name.
word lk-sec-name u32@ swap 64 + @ + dup strlen end

#lk-starts? [*, addr, n, paddr | pn] -> [* | flag]
# The text starts with the prefix.
word lk-starts?
    with a n p pn in
        n @ pn @ < if 0 ret end
        a @ pn @ p @ pn @ streq
    end
end

#lk-gfind [*, addr | n] -> [* | g]
# The global symbol of the name, -1 when there is none.
word lk-gfind
    lk-smap @ -rot smap_get
    if nip 1 - else 2drop -1 end
end

#lk-gsym [*, addr | n] -> [* | g]
# The global symbol of the name, made when there is none.
word lk-gsym
    with a n in
        a @ n @ lk-gfind
        dup 0 >= if ret end
        drop
        lk-syms @ vec-add
        with g in
            g @ lk-g
            dup a @ !
            8 + n @ !
            lk-smap @ a @ n @ g @ 1 + smap_set drop
            g @
        end
    end
end

#lk-gflag [*, g | bits] -> [*]
# Flags set on the global symbol.
word lk-gflag
    swap lk-g 72 + dup @ rot bor !
end

#lk-g? [*, g | bits] -> [* | flag]
# The global symbol has one of the flags.
word lk-g? swap lk-g 72 + @ band 0 != end

# ---- Inputs ------------------------------------------------------------------------

#lk-elf? [*, addr, n | type] -> [* | flag]
# An ELF64 little-endian x86-64 file of the type (1 an object, 3 a shared
# library), its section headers in it.
word lk-elf?
    with a n t in
        n @ 64 < if 0 ret end
        a @ u32@ 0x464c457f != if 0 ret end
        a @ 4 + c@ 2 != a @ 5 + c@ 1 != or if 0 ret end
        a @ 16 + u16@ t @ != a @ 18 + u16@ 62 != or if 0 ret end
        a @ 40 + @ a @ 60 + u16@ 64 * + n @ <=
    end
end

#lk-bad-input [*, cname, addr | n] -> [*]
# The input named cannot be linked: an error saying why.
word lk-bad-input
    with c a n in
        msg-error c @ lk-cstring-n msg ": " msg a @ n @ msg msg-out
    end
end

#lk-dropped? [*, o | k] -> [* | flag]
# The object's section is left out (a COMDAT group already linked).
word lk-dropped? 16 * swap 72 + @ + @ -1 == end

#lk-obj-groups [* | oi] -> [*]
# The object's COMDAT groups: those linked already (by signature) left
# out, their sections dropped.
word lk-obj-groups
    lk-obj
    with o in
        0
        with k in
            while k @ o @ 32 + @ < do
                o @ k @ lk-shdr
                with sh in
                    sh @ 4 + u32@ 17 == if
                        o @ @ sh @ 24 + @ +
                        with d in
                            d @ u32@ 1 band if
                                # (the signature: the name of the symbol sh_info names)
                                o @ o @ sh @ 44 + u32@ lk-sym lk-sym-name
                                with sa sn in
                                    lk-groups @ sa @ sn @ smap_has? nip
                                    if
                                        4
                                        with j in
                                            while j @ sh @ 32 + @ < do
                                                o @ 72 + @ d @ j @ + u32@ 16 * + -1 !
                                                j j @ 4 + !
                                            end
                                        end
                                    else
                                        lk-groups @ sa @ sn @ 1 smap_set drop
                                    end
                                end
                            end
                        end
                    end
                end
                k k @ 1 + !
            end
        end
    end
end

#lk-gdef [*, g, oi | sym] -> [*]
# The object's symbol (a global one) entered as the global symbol's
# definition, or as a reference to it.
word lk-gdef
    with g oi s in
        s @ 6 + u16@ s @ 4 + c@ g @ lk-g
        with shn info gs in
            info @ 4 shr
            s @ 5 + c@ 3 band
            with bind vis in
                # (the most constraining visibility of all its symbols)
                vis @ if gs @ 56 + @ dup 0 == swap vis @ > or if gs @ 56 + vis @ ! end end
                shn @ 0 == if
                    g @ 32 lk-gflag
                    bind @ 2 != if g @ 64 lk-gflag end
                    gs @ 16 + @ 0 == if gs @ 48 + info @ ! end
                    ret
                end
                oi @ lk-obj shn @ shn @ 0xff00 < if lk-dropped? else 2drop 0 end if ret end
                shn @ 0xfff2 == if
                    gs @ 16 + @ dup 0 == swap 3 == or if
                        gs @ 16 + 3 !
                        gs @ 24 + oi @ !
                        gs @ 64 + dup @ s @ 16 + @ max !
                        gs @ 40 + dup @ s @ 8 + @ max !
                        gs @ 48 + 0x11 !
                    end
                    ret
                end
                gs @ 16 + @ 1 == if
                    gs @ 48 + @ 4 shr 2 == bind @ 2 != and not if
                        bind @ 2 != gs @ 48 + @ 4 shr 2 != and if
                            msg-error "multiple definition of `" msg gs @ @ gs @ 8 + @ msg
                            "' (" msg gs @ 24 + @ lk-obj 16 + @ lk-cstring-n msg ", " msg
                            oi @ lk-obj 16 + @ lk-cstring-n msg ")" msg msg-out
                        end
                        ret
                    end
                end
                gs @ 16 + 1 !
                gs @ 24 + oi @ !
                gs @ 32 + shn @ !
                gs @ 40 + s @ 8 + @ !
                gs @ 48 + info @ !
                gs @ 64 + s @ 16 + @ !
            end
        end
    end
end

#lk-obj-syms [* | oi] -> [*]
# The object's global symbols entered (lk-gdef); its locals' globals -1.
word lk-obj-syms
    dup lk-obj
    with oi o in
        0
        with k in
            while k @ o @ 48 + @ < do
                o @ k @ lk-sym
                with s in
                    # (an IFUNC needs an IRELATIVE relocation the own linker does not write)
                    s @ 4 + c@ 15 band 10 == s @ 6 + u16@ 0 != and if
                        "an IFUNC symbol (STT_GNU_IFUNC), " o @ s @ lk-sym-name lk-unsupported-s
                    end
                    k @ o @ 88 + @ >= s @ 4 + c@ 4 shr 0 != and if
                        o @ s @ lk-sym-name lk-gsym
                        with g in
                            o @ 80 + @ k @ 8 * + g @ !
                            g @ oi @ s @ lk-gdef
                        end
                    else
                        o @ 80 + @ k @ 8 * + -1 !
                    end
                end
                k k @ 1 + !
            end
        end
    end
end

#lk-add-obj [*, addr, n | cname] -> [*]
# An object (its bytes): its sections and symbols read, its global
# symbols entered.
word lk-add-obj
    with a n nm in
        a @ n @ 1 lk-elf? not if nm @ "not an x86-64 ELF object" lk-bad-input ret end
        lk-objs @ vec-add
        with oi in
            oi @ lk-obj
            with o in
                o @ a @ ! o @ 8 + n @ ! o @ 16 + nm @ !
                o @ 24 + a @ a @ 40 + @ + !
                o @ 32 + a @ 60 + u16@ !
                o @ 64 + o @ a @ 62 + u16@ lk-shdr 24 + @ a @ + !
                o @ 72 + o @ 32 + @ 16 * 16 max lk-z lk-hold !
                0
                with k in
                    while k @ o @ 32 + @ < do
                        o @ k @ lk-shdr
                        with sh in
                            sh @ 4 + u32@ 2 == if
                                o @ 40 + sh @ 24 + @ a @ + !
                                o @ 48 + sh @ 32 + @ 24 / !
                                o @ 88 + sh @ 44 + u32@ !
                                o @ 56 + o @ sh @ 40 + u32@ lk-shdr 24 + @ a @ + !
                            end
                        end
                        k k @ 1 + !
                    end
                end
                o @ 80 + o @ 48 + @ 8 * 8 max lk-z lk-hold !
            end
            oi @ lk-obj-groups
            oi @ lk-obj-syms
        end
    end
end

#lk-atoi [*, addr | n] -> [* | x]
# The decimal number the text starts with.
word lk-atoi
    with a n in
        0 0
        with x i in
            while i @ n @ < if a @ i @ + c@ dup '0' >= swap '9' <= and else 0 end do
                x x @ 10 * a @ i @ + c@ '0' - + !
                i i @ 1 + !
            end
            x @
        end
    end
end

#lk-add-ar [*, addr, n | cname] -> [*]
# An archive: its index read; its members are loaded as they are needed
# (lk-pull).
word lk-add-ar
    with a n nm in
        n @ 68 < if ret end
        a @ 8 + 16 "/               " streq not if
            a @ 8 + 8 "/SYM64/ " streq if "an archive with a 64-bit index" lk-unsupported ret end
            nm @ "an archive without a symbol index (run ranlib on it)" lk-bad-input ret
        end
        lk-ars @ vec-add lk-ars @ swap vec-at
        with r in
            r @ a @ ! r @ 8 + n @ ! r @ 16 + nm @ !
            a @ 68 +
            with d in
                r @ 24 + d @ be32@ !
                r @ 32 + d @ 4 + !
                r @ 40 + d @ 4 + r @ 24 + @ 4 * + !
            end
            r @ 48 + 8 vec-new !
        end
    end
end

#lk-ar-member [*, ai | off] -> [* | n]
# The archive's member at the offset loaded: 1, or 0 when it was already.
word lk-ar-member
    with ai off in
        lk-ars @ ai @ vec-at
        with r in
            r @ 48 + @
            with lv in
                0
                with k in
                    while k @ lv @ vec-n < do
                        lv @ k @ vec-at @ off @ == if 0 ret end
                        k k @ 1 + !
                    end
                end
                lv @ vec-add lv @ swap vec-at off @ !
            end
            r @ @ off @ +
            r @ 16 + @
            with h nm in
                h @ 60 + h @ 48 + 10 lk-atoi nm @ lk-add-obj
            end
        end
        1
    end
end

#lk-ar-pull [* | ai] -> [* | n]
# The archive's members that define a symbol still undefined (referred to
# not weakly) loaded: how many.
word lk-ar-pull
    with ai in
        0 0 lk-ars @ ai @ vec-at 40 + @
        with cnt j p in
            while j @ lk-ars @ ai @ vec-at 24 + @ < do
                p @ dup strlen
                with na nn in
                    na @ nn @ lk-gfind
                    dup 0 >= if
                        dup lk-g 16 + @ 0 == over 64 lk-g? and if
                            cnt ai @ lk-ars @ ai @ vec-at 32 + @ j @ 4 * + be32@ lk-ar-member +!
                        end
                    end
                    drop
                    p p @ nn @ + 1 + !
                end
                j j @ 1 + !
            end
            cnt @
        end
    end
end

#lk-pull [*] -> [*]
# The archives' members loaded until none is needed.
word lk-pull
    begin
        0 0
        with cnt ai in
            while ai @ lk-ars @ vec-n < do
                cnt ai @ lk-ar-pull +!
                ai ai @ 1 + !
            end
            cnt @ 0 == lk-bad? or if break end
        end
    again
end

#lk-add-so [*, addr, n, name | name-n] -> [*]
# A shared library: its dynamic symbols read (those it defines in
# lk-sodefs, those it needs in lk-soundefs); its DT_NEEDED name its
# DT_SONAME, else the name given.
word lk-add-so
    with a n na nn in
        a @ 40 + @ a @ + a @ 60 + u16@ 0
        with sh shn dyn in
            shn @ 0 == if "a shared library without section headers" lk-unsupported ret end
            lk-sos @ vec-add
            with si in
                si @ lk-so
                with s in
                    s @ a @ ! s @ 8 + n @ ! s @ 16 + na @ ! s @ 24 + nn @ !
                    s @ 64 + lk-asneeded @ !
                    0
                    with k in
                        while k @ shn @ < do
                            sh @ k @ 64 * +
                            with h in
                                h @ 4 + u32@ 11 == if
                                    s @ 32 + h @ 24 + @ a @ + !
                                    s @ 40 + h @ 32 + @ 24 / !
                                    s @ 48 + sh @ h @ 40 + u32@ 64 * + 24 + @ a @ + !
                                end
                                h @ 4 + u32@ 0x6fffffff == if s @ 56 + h @ 24 + @ a @ + ! end
                                h @ 4 + u32@ 0x6ffffffd == if s @ 88 + h @ 24 + @ a @ + ! s @ 96 + h @ 44 + u32@ ! end
                                h @ 4 + u32@ 6 == if dyn h @ ! end
                            end
                            k k @ 1 + !
                        end
                    end
                    s @ 32 + @ 0 == if na @ nn @ lk-cstring "a shared library without dynamic symbols" lk-bad-input ret end
                    # (DT_SONAME)
                    dyn @ if
                        a @ dyn @ 24 + @ +
                        with d in
                            0
                            with j in
                                while j @ dyn @ 32 + @ < do
                                    d @ j @ + @ 14 == if
                                        s @ 48 + @ d @ j @ + 8 + @ + dup strlen
                                        s @ 24 + swap ! s @ 16 + swap !
                                    end
                                    j j @ 16 + !
                                end
                            end
                        end
                    end
                    1
                    with k in
                        while k @ s @ 40 + @ < do
                            s @ 32 + @ k @ 24 * +
                            with y in
                                y @ 4 + c@ 4 shr 0 != if
                                    s @ 48 + @ y @ u32@ + dup strlen
                                    with ya yn in
                                        y @ 6 + u16@ 0 == if
                                            lk-soundefs @ ya @ yn @ 1 smap_set drop
                                        else
                                            # (not a hidden or local version: an
                                            # unversioned reference binds to it)
                                            s @ 56 + @ dup if k @ 2 * + u16@ else drop 1 end
                                            dup 0x8000 band 0 == swap 0x7fff band 0 != and if
                                                lk-sodefs @ ya @ yn @ smap_has? nip not if
                                                    lk-sodefs @ ya @ yn @ si @ 32 shl k @ bor 1 + smap_set drop
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            k k @ 1 + !
                        end
                    end
                end
            end
        end
    end
end

#lk-ws? [* | c] -> [* | flag]
# A blank of a linker script.
word lk-ws? dup 32 == over 9 == or over 10 == or swap 13 == or end

#lk-word-char? [* | c] -> [* | flag]
# A character of a linker script's word (a name or a file).
word lk-word-char?
    dup lk-ws? not over '(' != and over ')' != and over ',' != and over '{' != and
    over '}' != and over ';' != and swap '=' != and
end

#lk-script-tokens [*, addr | n] -> [* | v]
# A linker script's words and parentheses (16 bytes each: address and
# length), its comments, blanks and commas left out.
word lk-script-tokens
    with a n in
        16 vec-new 0
        with v i in
            while i @ n @ < do
                a @ i @ + c@
                with c in
                    c @ lk-ws? c @ ',' == or if i i @ 1 + ! continue end
                    c @ '/' == i @ 1 + n @ < and if
                        a @ i @ + 1 + c@ '*' == if
                            i i @ 2 + !
                            while i @ 1 + n @ < if a @ i @ + c@ '*' != a @ i @ + 1 + c@ '/' != or else 0 end do
                                i i @ 1 + !
                            end
                            i i @ 2 + !
                            continue
                        end
                    end
                    i @
                    with b in
                        c @ lk-word-char? if
                            while i @ n @ < if a @ i @ + c@ lk-word-char? else 0 end do i i @ 1 + ! end
                        else
                            i i @ 1 + !
                        end
                        v @ vec-add v @ swap vec-at
                        dup a @ b @ + ! 8 + i @ b @ - !
                    end
                end
            end
            v @
        end
    end
end

#lk-tok= [*, v, i, addr | n] -> [* | flag]
# The script's token i is the text (none past the end).
word lk-tok=
    with v i a n in
        i @ v @ vec-n >= if 0 ret end
        v @ i @ vec-at dup @ swap 8 + @ a @ n @ streq
    end
end

#lk-script [*, addr, n, cname | depth] -> [*]
# A linker script of inputs, as the C library's libc.so and libm.so are
# (GROUP, INPUT, AS_NEEDED; SEARCH_DIR's directories added; OUTPUT_FORMAT
# and OUTPUT_ARCH read past): its files linked; any other command is
# beyond the own linker.
word lk-script
    with a n nm depth in
        a @ n @ lk-script-tokens 64 lk-z 0 0
        with v st sp i in
            while i @ v @ vec-n < lk-bad? not and do
                v @ i @ vec-at dup @ swap 8 + @
                with ta tn in
                    ta @ tn @ ")" streq if
                        sp @ 0 > if sp sp @ 1 - ! end
                        i i @ 1 + !
                    elif tn @ 1 == ta @ c@ lk-word-char? not and if
                        "a linker script beyond GROUP, INPUT, AS_NEEDED and OUTPUT_FORMAT" lk-unsupported
                    elif v @ i @ 1 + "(" lk-tok= if
                        sp @ 7 >= if
                            "a linker script nested too deep" lk-unsupported
                        else
                            st @ sp @ 8 * +
                            ta @ tn @ "GROUP" streq ta @ tn @ "INPUT" streq or if 1
                            elif ta @ tn @ "AS_NEEDED" streq if 2
                            elif ta @ tn @ "OUTPUT_FORMAT" streq ta @ tn @ "OUTPUT_ARCH" streq or if 3
                            elif ta @ tn @ "SEARCH_DIR" streq if 4
                            else "the linker script command " ta @ tn @ lk-unsupported-s 3 end
                            !
                            sp sp @ 1 + !
                        end
                        i i @ 2 + !
                    elif sp @ 0 == if
                        "a linker script beyond GROUP, INPUT, AS_NEEDED and OUTPUT_FORMAT" lk-unsupported
                    else
                        st @ sp @ 1 - 8 * + @ lk-asneeded @
                        with mode was in
                            mode @ 4 == if ta @ tn @ lk-add-dirs
                            elif mode @ 3 != if
                                mode @ 2 == if lk-asneeded 1 ! end
                                ta @ tn @ depth @ 1 + lk-script-input
                                lk-asneeded was @ !
                            end
                        end
                        i i @ 1 + !
                    end
                end
            end
            st @ hfree v @ vec-drop
        end
    end
end

#lk-script-input [*, addr, n | depth] -> [*]
# A file a linker script names: -lNAME, a path, or a name in the current
# directory, else in the library directories (as ld looks for it).
word lk-script-input
    with a n depth in
        a @ c@ '/' == a @ n @ "-l" lk-starts? or if a @ n @ depth @ lk-arg-input ret end
        a @ n @ lk-cstring lk-there? if a @ n @ depth @ lk-arg-input ret end
        a @ n @ lk-find
        dup 0 == if drop a @ n @ depth @ lk-arg-input ret end
        a @ n @ depth @ lk-input
    end
end

#lk-input [*, cpath, name, name-n | depth] -> [*]
# A file linked by what it holds: an object, an archive, a shared library
# (DT_NEEDED the name unless it has a DT_SONAME) or a linker script.
word lk-input
    with p na nn depth in
        depth @ 8 > if "linker scripts nested too deep" lk-unsupported ret end
        p @ lk-map
        with a n in
            a @ 0 == if p @ "cannot read it" lk-bad-input ret end
            n @ 8 >= if a @ 8 "!<arch>\n" streq else 0 end if a @ n @ p @ lk-add-ar ret end
            n @ 8 >= if a @ 8 "!<thin>\n" streq else 0 end if "a thin archive" lk-unsupported ret end
            a @ n @ 1 lk-elf? if a @ n @ p @ lk-add-obj ret end
            a @ n @ 3 lk-elf? if a @ n @ na @ nn @ lk-add-so ret end
            n @ 4 >= if a @ u32@ 0x464c457f == else 0 end if p @ "not an x86-64 object or shared library" lk-bad-input ret end
            a @ n @ p @ depth @ lk-script
        end
    end
end

#lk-default-dirs [*] -> [*, addr | n]
# The system's library directories, as ld searches them on x86-64.
word lk-default-dirs
    "/usr/local/lib/x86_64-linux-gnu:/lib/x86_64-linux-gnu:/usr/lib/x86_64-linux-gnu:/usr/local/lib64:/lib64:/usr/lib64:/usr/local/lib:/lib:/usr/lib"
end

#lk-add-dirs [*, addr | n] -> [*]
# The directories (separated by colons) added to where -l looks.
word lk-add-dirs
    with a n in
        0
        with i in
            while i @ n @ < do
                i @
                with b in
                    while i @ n @ < if a @ i @ + c@ ':' != else 0 end do i i @ 1 + ! end
                    i @ b @ > if
                        lk-ldirs @ vec-add lk-ldirs @ swap vec-at
                        dup a @ b @ + ! 8 + i @ b @ - !
                    end
                    i i @ 1 + !
                end
            end
        end
    end
end

#lk-find [*, name | n] -> [* | cpath]
# The file in the first -L or system directory that has it; 0: none.
word lk-find
    with a n in
        0
        with i in
            while i @ lk-ldirs @ vec-n < do
                lk-ldirs @ i @ vec-at
                dup @ swap 8 + @ a @ n @ lk-path
                dup lk-there? if ret end
                drop
                i i @ 1 + !
            end
        end
        0
    end
end

#lk-lib [*, addr, n | depth] -> [*]
# -l's library linked: NAME's libNAME.so (not after -Bstatic), else
# libNAME.a, in each directory in turn; :FILE's FILE.
word lk-lib
    with a n depth in
        a @ c@ ':' == if
            a @ 1 + n @ 1 -
            with fa fn in
                fa @ fn @ lk-find
                dup 0 == if
                    drop
                    lk-cc? if "cannot find -l:" fa @ fn @ lk-unsupported-s ret end
                    msg-error "cannot find -l:" msg fa @ fn @ msg msg-out ret
                end
                fa @ fn @ depth @ lk-input
            end
            ret
        end
        n @ 7 + lk-z lk-hold n @ 7 + lk-z lk-hold
        with so ar in
            so @ "lib" memcpy 2drop so @ 3 + a @ n @ memcpy 2drop so @ n @ 3 + + ".so" memcpy 2drop
            ar @ "lib" memcpy 2drop ar @ 3 + a @ n @ memcpy 2drop ar @ n @ 3 + + ".a" memcpy 2drop
            0
            with i in
                while i @ lk-ldirs @ vec-n < do
                    lk-ldirs @ i @ vec-at
                    with d in
                        d @ @ d @ 8 + @ so @ n @ 6 + lk-path
                        dup lk-there? lk-bstatic @ not and if so @ n @ 6 + depth @ lk-input ret end
                        drop
                        d @ @ d @ 8 + @ ar @ n @ 5 + lk-path
                        dup lk-there? if ar @ n @ 5 + depth @ lk-input ret end
                        drop
                    end
                    i i @ 1 + !
                end
            end
        end
        lk-cc? if "cannot find -l" a @ n @ lk-unsupported-s ret end
        msg-error "cannot find -l" msg a @ n @ msg msg-out
    end
end

#lk-arg-input [*, addr, n | depth] -> [*]
# An input named in a linker script or on the command line: -lNAME, or a
# file's path.
word lk-arg-input
    with a n depth in
        a @ n @ "-l" lk-starts? if a @ 2 + n @ 2 - depth @ lk-lib ret end
        a @ n @ lk-cstring a @ n @ depth @ lk-input
    end
end

# ---- Symbols ------------------------------------------------------------------------

#lk-linker-sym [*, addr | n] -> [* | code]
# The symbol the link defines by that name (1 _GLOBAL_OFFSET_TABLE_, 2
# _DYNAMIC, 3 __dso_handle, 4 the ELF header, 5 6 .init_array's start and
# end, 7 8 .fini_array's, 9 the end of .bss, 10 of .data, 11 .bss's
# start, 12 the end of .text, 13 the TLS segment's start; from 16 on
# lk-sec-sym's); 0: none.
word lk-linker-sym
    with a n in
        a @ n @ "_GLOBAL_OFFSET_TABLE_" streq if 1 ret end
        a @ n @ "_DYNAMIC" streq if 2 ret end
        a @ n @ "__dso_handle" streq if 3 ret end
        a @ n @ "__ehdr_start" streq a @ n @ "__executable_start" streq or if 4 ret end
        a @ n @ "__init_array_start" streq a @ n @ "__preinit_array_start" streq or
        a @ n @ "__preinit_array_end" streq or if 5 ret end
        a @ n @ "__init_array_end" streq if 6 ret end
        a @ n @ "__fini_array_start" streq if 7 ret end
        a @ n @ "__fini_array_end" streq if 8 ret end
        a @ n @ "_end" streq a @ n @ "end" streq or if 9 ret end
        a @ n @ "_edata" streq a @ n @ "edata" streq or if 10 ret end
        a @ n @ "__bss_start" streq if 11 ret end
        a @ n @ "etext" streq a @ n @ "_etext" streq or a @ n @ "__etext" streq or if 12 ret end
        a @ n @ "_TLS_MODULE_BASE_" streq if 13 ret end
        0
    end
end

#lk-sec-named? [*, oi, k, addr | n] -> [* | flag]
# The object's section is loaded and has the name.
word lk-sec-named?
    with oi k a n in
        oi @ lk-obj k @ lk-dropped? if 0 ret end
        oi @ lk-obj k @ lk-shdr
        with sh in
            sh @ 8 + @ 2 band 0 == if 0 ret end
            oi @ lk-obj sh @ lk-sec-name a @ n @ streq
        end
    end
end

#lk-has-sec? [*, addr | n] -> [* | flag]
# An object has a loaded section of the name.
word lk-has-sec?
    with a n in
        0
        with oi in
            while oi @ lk-objs @ vec-n < do
                1
                with k in
                    while k @ oi @ lk-obj 32 + @ < do
                        oi @ k @ a @ n @ lk-sec-named? if 1 ret end
                        k k @ 1 + !
                    end
                end
                oi oi @ 1 + !
            end
        end
        0
    end
end

#lk-sec-sym [*, addr | n] -> [* | code]
# __start_NAME's and __stop_NAME's code (lk-ldef-addr's), the start and the
# end of the objects' sections of the name NAME, kept together (lk-nsecs,
# 40 bytes each: the name, the output section + 1, the start and the end
# in it); 0: another symbol, or no such section.
word lk-sec-sym
    with a n in
        a @ n @ "__start_" lk-starts? if 8 0
        elif a @ n @ "__stop_" lk-starts? if 7 1
        else 0 ret end
        with p stop in
            a @ p @ + n @ p @ -
            with na nn in
                nn @ 0 == if 0 ret end
                na @ c@ '.' == if 0 ret end
                0
                with i in
                    while i @ lk-nsecs @ vec-n < do
                        lk-nsecs @ i @ vec-at dup @ swap 8 + @ na @ nn @ streq if i @ 2 * stop @ + 16 + ret end
                        i i @ 1 + !
                    end
                    na @ nn @ lk-has-sec? not if 0 ret end
                    lk-nsecs @ vec-add lk-nsecs @ swap vec-at dup na @ ! 8 + nn @ !
                    i @ 2 * stop @ + 16 +
                end
            end
        end
    end
end

#lk-bind-syms [*] -> [*]
# Each global symbol still undefined taken from the first shared library
# that defines it, or the link's own; one that nothing defines and is
# referred to not weakly is an error in an executable (in a shared
# library too with --no-undefined).
word lk-bind-syms
    0
    with g in
        while g @ lk-syms @ vec-n < do
            g @ lk-g
            with gs in
                gs @ 16 + @ 0 == if
                    gs @ @ gs @ 8 + @ lk-sec-sym
                    dup if gs @ 16 + 4 ! gs @ 40 + swap ! else drop end
                end
                gs @ 16 + @ 0 == if
                    lk-sodefs @ gs @ @ gs @ 8 + @ smap_get rot drop
                    if
                        1 -
                        dup 32 shr swap 0xffffffff band
                        with si k in
                            si @ lk-so 32 + @ k @ 24 * +
                            with y in
                                gs @ 16 + 2 ! gs @ 24 + si @ ! gs @ 112 + k @ !
                                gs @ 48 + y @ 4 + c@ ! gs @ 64 + y @ 16 + @ !
                                gs @ 40 + y @ 8 + @ !
                            end
                            si @ lk-so 72 + 1 !
                        end
                    else
                        drop
                        gs @ @ gs @ 8 + @ lk-linker-sym
                        dup if gs @ 16 + 4 ! gs @ 40 + swap ! else drop end
                    end
                end
                gs @ 16 + @ 0 == lk-kind @ 0 == lk-nodefs @ or and g @ 64 lk-g? and if
                    lk-cc? if "undefined reference to " gs @ @ gs @ 8 + @ lk-unsupported-s ret end
                    msg-error "undefined reference to `" msg gs @ @ gs @ 8 + @ msg "'" msg
                    gs @ 120 + @ if " (" msg gs @ 120 + @ 1 - lk-obj 16 + @ lk-cstring-n msg ")" msg end
                    msg-out
                end
            end
            g g @ 1 + !
        end
    end
end

#lk-pic? [*] -> [* | flag]
# The output is loaded anywhere: a PIE or a shared library.
word lk-pic? lk-pie @ lk-kind @ 1 == or end

#lk-dyn-g? [* | g] -> [* | flag]
# References to the global symbol go through the dynamic loader: a
# shared library defines it, or the output is a shared library and it is
# undefined or may be preempted (default visibility).
word lk-dyn-g?
    lk-g
    with gs in
        gs @ 16 + @
        with st in
            st @ 2 == if 1 ret end
            lk-kind @ 1 != if 0 ret end
            st @ 0 == if 1 ret end
            st @ 4 == if 0 ret end
            gs @ 56 + @ 0 == gs @ 48 + @ 4 shr 0 != and
        end
    end
end

#lk-gfun? [* | g] -> [* | flag]
# The symbol is a function (or an indirect one).
word lk-gfun? lk-g 48 + @ 15 band dup 2 == swap 10 == or end

#lk-gname [* | g] -> [*]
# The symbol's name added to the message.
word lk-gname lk-g dup @ swap 8 + @ msg end

#lk-ty-name [* | ty] -> [*, addr | n]
# The relocation type's name.
word lk-ty-name
    dup 1 == if drop "R_X86_64_64" ret end
    dup 2 == if drop "R_X86_64_PC32" ret end
    dup 10 == if drop "R_X86_64_32" ret end
    dup 11 == if drop "R_X86_64_32S" ret end
    dup 24 == if drop "R_X86_64_PC64" ret end
    drop "a relocation"
end

#lk-rc-target [*] -> [*]
# The current relocation's symbol added to the message: `NAME', or the
# section's name.
word lk-rc-target
    rc.g @ 0 >= if "`" msg rc.g @ lk-gname "'" msg ret end
    rc.oi @ lk-obj rc.si @ lk-sym
    with s in
        s @ 4 + c@ 15 band 3 == if
            rc.oi @ lk-obj dup s @ 6 + u16@ lk-shdr lk-sec-name msg
        else
            "`" msg rc.oi @ lk-obj s @ lk-sym-name msg "'" msg
        end
    end
end

#lk-rc-error [*, addr | n] -> [*]
# An error of the current relocation: its type, its symbol, the text and
# the object.
word lk-rc-error
    msg-error "relocation " msg rc.ty @ lk-ty-name msg " against " msg lk-rc-target
    " " msg msg " (" msg rc.oi @ lk-obj 16 + @ lk-cstring-n msg ")" msg msg-out
end

#lk-branch? [*] -> [* | flag]
# The current relocation is the operand of a call, a jmp or a jcc (an
# address taken otherwise needs the function's own address).
word lk-branch?
    rc.data @ rc.off @ +
    with p in
        rc.off @ 1 >= if p @ 1 - c@ dup 0xe8 == swap 0xe9 == or if 1 ret end end
        rc.off @ 2 >= if p @ 2 - c@ 0x0f == p @ 1 - c@ 0xf0 band 0x80 == and if 1 ret end end
        0
    end
end

#lk-got-cell [* | kind] -> [* | addr]
# The cell holding the GOT entry + 1 of the kind (0 the address, 1 the
# offset from the thread pointer, 2 a general dynamic pair, 5 a TLS
# descriptor; 4 the module's local dynamic pair) of the current
# relocation's symbol: 0 until it has one.
word lk-got-cell
    with kd in
        kd @ 4 == if lk-ldgot ret end
        rc.g @ 0 >= if
            rc.g @ lk-g kd @ 0 == if 96 elif kd @ 1 == if 152 elif kd @ 2 == if 160 else 168 end + ret
        end
        kd @ 0 == if
            rc.oi @ lk-obj 96 + @ 0 == if
                rc.oi @ lk-obj dup 48 + @ 8 * 8 max lk-z lk-hold swap 96 + swap !
            end
            rc.oi @ lk-obj 96 + @ rc.si @ 8 * + ret
        end
        rc.oi @ lk-obj 104 + @ 0 == if
            rc.oi @ lk-obj dup 48 + @ 24 * 24 max lk-z lk-hold swap 104 + swap !
        end
        rc.oi @ lk-obj 104 + @ rc.si @ 24 * +
        kd @ 1 == if 0 elif kd @ 2 == if 8 else 16 end +
    end
end

#lk-need-got-k [* | kind] -> [*]
# A GOT entry of the kind (lk-got-cell's) for the current relocation's
# symbol; the pairs take two entries, the second of kind 3.
word lk-need-got-k
    with kd in
        kd @ lk-got-cell
        with c in
            c @ @ 0 == if
                lk-gotv @ vec-add
                dup 1 + c @ swap !
                lk-gotv @ swap vec-at
                with e in
                    rc.g @ 0 >= if e @ rc.g @ ! e @ 8 + -1 ! else e @ rc.oi @ ! e @ 8 + rc.si @ ! end
                    e @ 16 + kd @ !
                end
                kd @ 2 == kd @ 4 == or kd @ 5 == or if
                    lk-gotv @ vec-add lk-gotv @ swap vec-at 16 + 3 !
                end
            end
        end
        rc.g @ 0 >= kd @ 4 != and if
            kd @ 0 == if rc.g @ 2 lk-gflag end
            rc.g @ lk-dyn-g? if rc.g @ 16 lk-gflag end
        end
    end
end

#lk-need-got [*] -> [*]
# A GOT entry for the current relocation's symbol's address.
word lk-need-got 0 lk-need-got-k end

#lk-tls-ty? [* | ty] -> [* | flag]
# A relocation type of thread-local storage.
word lk-tls-ty? dup 16 >= over 23 <= and over 34 == or swap 35 == or end

#lk-tls-relax? [*] -> [* | flag]
# The code of an executable's TLSGD, TLSLD, GOTPC32_TLSDESC or
# TLSDESC_CALL relocation is the sequence ld relaxes (a TLSGD's or
# TLSLD's call of __tls_get_addr then left out: lk-skip); else the own
# linker cannot link it.  1 for the other relocations.
word lk-tls-relax?
    rc.data @ rc.off @ + rc.off @ rc.sz @ rc.ty @
    with p o sz ty in
        ty @ 19 == if
            o @ 4 >= o @ 12 + sz @ <= and if
                p @ 4 - u32@ 0x3d8d4866 == p @ 4 + u32@ dup 0xe8486666 == swap 0x15ff4866 == or and
            else 0 end
            dup if lk-skip o @ 8 + ! end
        elif ty @ 20 == if
            o @ 3 >= o @ 10 + sz @ <= and if
                p @ 3 - u16@ 0x8d48 == p @ 1 - c@ 0x3d == and
                p @ 4 + c@ 0xe8 == if dup if lk-skip o @ 5 + ! end
                elif p @ 4 + u16@ 0x15ff == if dup if lk-skip o @ 6 + ! end
                else drop 0 end
            else 0 end
        elif ty @ 34 == if
            o @ 3 >= if p @ 3 - c@ 0xfb band 0x48 == p @ 2 - c@ 0x8d == and p @ 1 - c@ 0xc7 band 5 == and else 0 end
        elif ty @ 35 == if
            o @ 2 + sz @ <= if p @ u16@ 0x10ff == else 0 end
        else 1 end
        dup not if "TLS code of a form ld does not relax" lk-unsupported end
    end
end

#lk-tls-scan [*] -> [*]
# What the current TLS relocation needs: GOT entries (in an executable
# the general and local dynamic models and TLS descriptors relaxed, as
# ld relaxes them: to initial exec for a shared library's variable, else
# to local exec).
word lk-tls-scan
    rc.ty @ rc.g @
    with ty g in
        g @ 0 >= if g @ lk-dyn-g? else 0 end lk-kind @ 0 ==
        with dyn exe in
            exe @ if lk-tls-relax? not if ret end end
            ty @ 17 == ty @ 21 == or ty @ 35 == or if ret end
            ty @ 16 == if "R_X86_64_DTPMOD64 outside the GOT" lk-unsupported ret end
            ty @ 22 == if 1 lk-need-got-k ret end
            ty @ 23 == if
                exe @ not if "can not be used when making a shared object; recompile with -fPIC" lk-rc-error ret end
                dyn @ if "against a symbol of a shared library" lk-rc-error end
                ret
            end
            ty @ 18 == if dyn @ if g @ 16 lk-gflag end ret end
            ty @ 19 == if exe @ if dyn @ if 1 lk-need-got-k end else 2 lk-need-got-k end ret end
            ty @ 20 == if exe @ not if 4 lk-need-got-k end ret end
            # (GOTPC32_TLSDESC)
            exe @ not if 5 lk-need-got-k ret end
            dyn @ if 1 lk-need-got-k ret end
            g @ 0 >= if
                g @ lk-g 16 + @ 4 == if "a TLS descriptor of _TLS_MODULE_BASE_ in an executable" lk-unsupported end
            end
        end
    end
end

#lk-tls-do [*] -> [*]
# The current TLS relocation counted (its dynamic relocations) or applied
# (an executable's code relaxed as lk-tls-scan says).
word lk-tls-do
    lk-rc-sym
    rc.ty @ rc.g @ rc.S @ rc.add @ rc.P @ rc.mode @ 2 == rc.ptr @
    with ty g s a p w q in
        g @ 0 >= if g @ lk-dyn-g? else 0 end lk-kind @ 0 ==
        with dyn exe in
            exe @ if lk-tls-relax? drop end
            ty @ 18 == if
                exe @ dyn @ not and if w @ if q @ s @ lk-tpoff a @ + ! end ret end
                dyn @ if p @ g @ lk-g 104 + @ 32 shl 18 bor a @ lk-dynrel
                else lk-stls 1 ! p @ 18 s @ lk-dtpoff a @ + lk-dynrel end
                w @ if q @ 0 ! end
                ret
            end
            w @ not if ret end
            ty @ 17 == if q @ s @ lk-dtpoff a @ + ! ret end
            ty @ 21 == if exe @ rc.x @ and if s @ lk-tpoff else s @ lk-dtpoff end a @ + 1 lk-put32 ret end
            ty @ 23 == if s @ lk-tpoff a @ + 1 lk-put32 ret end
            ty @ 22 == if 1 lk-rc-got-k a @ + p @ - 1 lk-put32 ret end
            ty @ 35 == if exe @ if q @ 0x9066 u16! end ret end
            exe @ not if
                ty @ 19 == if 2 elif ty @ 20 == if 4 else 5 end lk-rc-got-k a @ + p @ - 1 lk-put32 ret
            end
            ty @ 19 == if
                dyn @ if
                    q @ 4 - "64488b042500000000480305" lk-hex
                    q @ 8 + 1 lk-rc-got-k p @ 12 + - u32!
                else
                    q @ 4 - "64488b042500000000488d80" lk-hex
                    rc.ptr q @ 8 + ! s @ lk-tpoff 1 lk-put32
                end
                ret
            end
            ty @ 20 == if
                rc.data @ rc.off @ + 4 + c@ 0xe8 == if q @ 3 - "66666664488b042500000000" lk-hex
                else q @ 3 - "6666666664488b042500000000" lk-hex end
                ret
            end
            # (GOTPC32_TLSDESC: lea to mov $off, or to mov from the GOT)
            dyn @ if
                q @ 2 - 0x8b c!
                1 lk-rc-got-k a @ + p @ - 1 lk-put32
            else
                rc.data @ rc.off @ + 3 - dup c@ swap 2 + c@
                with rex modrm in
                    q @ 3 - rex @ 2 shr 1 band 0x48 bor c!
                    q @ 2 - 0xc7 c!
                    q @ 1 - modrm @ 3 shr 7 band 0xc0 bor c!
                end
                s @ lk-tpoff 1 lk-put32
            end
        end
    end
end

#lk-dtpoff [* | addr] -> [* | off]
# The address's offset in the TLS segment.
word lk-dtpoff lk-tlsb @ - end

#lk-tpoff [* | addr] -> [* | off]
# The address's offset from the thread pointer, which is at the TLS
# segment's end (its size rounded up to its alignment).
word lk-tpoff lk-tlsb @ - lk-tlsoff @ - end

#lk-gvalue [* | g] -> [* | v]
# The global symbol's value in the output: its address, a TLS symbol's
# offset in the TLS segment.
word lk-gvalue
    lk-g dup 80 + @ swap 48 + @ 15 band 6 == if lk-dtpoff end
end

#lk-text-rel [*] -> [*]
# The current relocation needs a dynamic relocation in a read-only
# section: the output has DT_TEXTREL (an error with -z text).
word lk-text-rel
    lk-ztext @ 1 == if "in a read-only section, with -z text" lk-rc-error ret end
    lk-textrel 1 !
end

#lk-rel-scan [*] -> [*]
# What the current relocation needs: a GOT entry, a PLT entry, a copy
# relocation, the PLT entry as the function's address, the symbol in
# .dynsym; an error for what cannot be linked.
word lk-rel-scan
    rc.ty @ rc.g @
    with ty g in
        g @ 0 >= if g @ lk-dyn-g? else 0 end
        with dyn in
            ty @ 9 == ty @ 41 == or ty @ 42 == or if lk-need-got ret end
            ty @ 4 == if dyn @ if g @ 17 lk-gflag end ret end
            ty @ 1 == if
                dyn @ if
                    rc.wr @ if g @ 16 lk-gflag ret end
                    lk-kind @ 1 == if g @ 16 lk-gflag lk-text-rel ret end
                    g @ lk-gfun? if g @ 25 lk-gflag else g @ 20 lk-gflag end
                    ret
                end
                lk-pic? rc.wr @ not and rc.abs @ not and if lk-text-rel end
                ret
            end
            ty @ 2 == ty @ 10 == or ty @ 11 == or ty @ 24 == or if
                dyn @ if
                    lk-kind @ 1 == if
                        g @ lk-g 16 + @ 1 == if ret end
                        "can not be used when making a shared object; recompile with -fPIC" lk-rc-error ret
                    end
                    g @ lk-gfun? if
                        ty @ 2 == lk-branch? and if g @ 17 lk-gflag else g @ 25 lk-gflag end
                    else
                        g @ 20 lk-gflag
                    end
                    ret
                end
                ty @ 10 == ty @ 11 == or lk-pic? and if
                    rc.abs @ not if
                        lk-kind @ 1 == if "can not be used when making a shared object; recompile with -fPIC"
                        else "can not be used when making a PIE object; recompile with -fPIE" end
                        lk-rc-error
                    end
                end
                ret
            end
            ty @ 25 == if dyn @ if "GOTOFF64 against a symbol of a shared library" lk-unsupported end ret end
            ty @ lk-tls-ty? if lk-tls-scan ret end
            ty @ 26 == ty @ 29 == or ty @ 32 == or ty @ 33 == or if ret end
            "relocation type " ty @ lk-unsupported-n
        end
    end
end

#lk-sec-addr [*, oi | k] -> [* | addr]
# Where the object's section is in the output (0: left out).
word lk-sec-addr
    swap lk-obj 72 + @ swap 16 * +
    dup @ 0 <= if drop 0 ret end
    dup @ 1 - lk-os 48 + @ swap 8 + @ +
end

#lk-rc-sym [*] -> [*]
# The current relocation's symbol's address (rc.S; rc.abs: it is not an
# address in the output, which a PIE's relocation would move) and size
# (rc.size).
word lk-rc-sym
    rc.abs 0 !
    rc.g @ 0 >= if
        rc.g @ lk-g
        with gs in
            rc.size gs @ 64 + @ !
            rc.g @ 8 lk-g? if rc.S rc.g @ lk-plt-addr ! ret end
            rc.S gs @ 80 + @ !
            gs @ 16 + @
            with st in
                st @ 0 == if rc.abs 1 ! end
                st @ 2 == rc.g @ 4 lk-g? not and if rc.abs 1 ! end
                st @ 1 == gs @ 32 + @ 0xfff1 == and if rc.abs 1 ! end
            end
        end
        ret
    end
    rc.oi @ lk-obj rc.si @ lk-sym
    with s in
        rc.size s @ 16 + @ !
        s @ 6 + u16@
        with shn in
            shn @ 0 == if rc.S 0 ! rc.abs 1 ! ret end
            shn @ 0xfff1 == if rc.S s @ 8 + @ ! rc.abs 1 ! ret end
            shn @ 0xff00 >= if rc.S 0 ! rc.abs 1 ! ret end
            rc.S rc.oi @ shn @ lk-sec-addr s @ 8 + @ + !
        end
    end
end

#lk-dynrel [*, off, info | addend] -> [*]
# A dynamic relocation: counted (rc.mode 1) or written into .rela.dyn.
word lk-dynrel
    rc.mode @ 2 != if 2drop drop lk-nrela 1 +! ret end
    with o i a in
        lk-rela @ vec-add lk-rela @ swap vec-at
        dup o @ ! dup 8 + i @ ! 16 + a @ !
    end
end

#lk-put32 [*, v | signed] -> [*]
# The current relocation's 32 bits written, an error when the value does
# not fit (signed: as a signed number).
word lk-put32
    with v sg in
        sg @ if v @ -0x80000000 < v @ 0x7fffffff > or else v @ 0 < v @ 0xffffffff > or end if
            "is out of range (relocation truncated to fit)" lk-rc-error ret
        end
        rc.ptr @ v @ u32!
    end
end

#lk-rel-do [*] -> [*]
# The current relocation counted (rc.mode 1: the dynamic relocations it
# needs) or applied (2).
word lk-rel-do
    rc.ty @ lk-tls-ty? if lk-tls-do ret end
    lk-rc-sym
    rc.ty @ rc.g @ rc.S @ rc.add @ rc.P @ rc.mode @ 2 ==
    with ty g s a p w in
        g @ 0 >= if g @ lk-dyn-g? g @ 12 lk-g? not and else 0 end
        with dyn in
            ty @ 1 == if
                dyn @ if p @ g @ lk-g 104 + @ 32 shl 1 bor a @ lk-dynrel w @ if rc.ptr @ 0 ! end ret end
                w @ if rc.ptr @ s @ a @ + ! end
                lk-pic? rc.abs @ not and if p @ 8 s @ a @ + lk-dynrel end
                ret
            end
            w @ not if ret end
            ty @ 2 == ty @ 4 == or ty @ 24 == or ty @ 10 == or ty @ 11 == or if
                dyn @ if g @ 1 lk-g? if s g @ lk-plt-addr ! end end
                ty @ 24 == if rc.ptr @ s @ a @ + p @ - ! ret end
                ty @ 10 == if s @ a @ + 0 lk-put32 ret end
                ty @ 11 == if s @ a @ + 1 lk-put32 ret end
                s @ a @ + p @ - 1 lk-put32 ret
            end
            ty @ 9 == ty @ 41 == or ty @ 42 == or if
                lk-rc-got a @ + p @ - 1 lk-put32 ret
            end
            ty @ 25 == if rc.ptr @ s @ a @ + LK_GOTPLT lk-os 48 + @ - ! ret end
            ty @ 26 == if LK_GOTPLT lk-os 48 + @ a @ + p @ - 1 lk-put32 ret end
            ty @ 29 == if rc.ptr @ LK_GOTPLT lk-os 48 + @ a @ + p @ - ! ret end
            ty @ 32 == if rc.size @ a @ + 0 lk-put32 ret end
            ty @ 33 == if rc.ptr @ rc.size @ a @ + ! ret end
        end
    end
end

#lk-rc-got-k [* | kind] -> [* | addr]
# The address of the current relocation's symbol's GOT entry of the kind
# (lk-got-cell's).
word lk-rc-got-k lk-got-cell @ 1 - 8 * LK_GOT lk-os 48 + @ + end

#lk-rc-got [*] -> [* | addr]
# The address of the current relocation's symbol's GOT entry.
word lk-rc-got 0 lk-rc-got-k end

#lk-rel-noalloc [*] -> [*]
# A relocation in a section that is not loaded (DWARF's): the symbol's
# address written as it is.
word lk-rel-noalloc
    lk-rc-sym
    rc.ty @ rc.S @ rc.add @ +
    with ty v in
        ty @ 1 == if rc.ptr @ v @ ! ret end
        ty @ 10 == ty @ 11 == or if rc.ptr @ v @ u32! ret end
        ty @ 2 == if rc.ptr @ v @ rc.P @ - u32! ret end
        ty @ 24 == if rc.ptr @ v @ rc.P @ - ! ret end
        ty @ 32 == if rc.ptr @ rc.size @ rc.add @ + u32! ret end
        ty @ 33 == if rc.ptr @ rc.size @ rc.add @ + ! ret end
        ty @ 17 == if rc.ptr @ v @ lk-dtpoff ! ret end
        ty @ 21 == if rc.ptr @ v @ lk-dtpoff u32! ret end
    end
end

#lk-rel-addend [*] -> [* | addend]
# The current REL relocation's addend: the bytes it relocates, as many
# as its type writes (sign-extended but R_X86_64_32's).
word lk-rel-addend
    rc.data @ rc.off @ + rc.ty @
    with p ty in
        ty @ 0 == ty @ 35 == or if 0 ret end
        ty @ 1 == ty @ 24 == or ty @ 25 == or ty @ 29 == or ty @ 33 == or
        ty @ 16 >= ty @ 18 <= and or if p @ @ ret end
        ty @ 10 == if p @ u32@ ret end
        p @ u32@ dup 0x80000000 band if 0x100000000 - end
    end
end

#lk-relocs [* | mode] -> [*]
# Each relocation of the objects' sections that are linked: scanned for
# what it needs (mode 0), counted (1) or applied (2).
word lk-relocs
    rc.mode swap !
    0
    with oi in
        while oi @ lk-objs @ vec-n < do
            0
            with k in
                while k @ oi @ lk-obj 32 + @ < do
                    oi @ lk-obj k @ lk-shdr
                    with rh in
                        rh @ 4 + u32@ dup 4 == swap 9 == or if
                            rh @ 44 + u32@ oi @ lk-obj
                            with t o in
                                o @ 72 + @ t @ 16 * + @ 0 > if
                                    o @ t @ lk-shdr
                                    with th in
                                        o @ 72 + @ t @ 16 * +
                                        with so in
                                            so @ @ 1 - lk-os
                                            with os in
                                                rc.oi oi @ ! rc.t t @ !
                                                rc.wr th @ 8 + @ 1 band !
                                                rc.x th @ 8 + @ 4 band !
                                                rc.sz th @ 32 + @ !
                                                lk-skip -1 !
                                                rc.data o @ @ th @ 24 + @ + !
                                                o @ @ rh @ 24 + @ +
                                                rh @ 4 + u32@ 9 == if 16 else 24 end
                                                dup rh @ 32 + @ swap /
                                                th @ 8 + @ 2 band 0 !=
                                                with rb es nr alloc in
                                                    0
                                                    with j in
                                                        while j @ nr @ < do
                                                            rb @ j @ es @ * +
                                                            with r in
                                                                rc.ty r @ 8 + @ 0xffffffff band !
                                                                rc.si r @ 8 + @ 32 shr !
                                                                rc.off r @ @ !
                                                                rc.add es @ 24 == if r @ 16 + @ else lk-rel-addend end !
                                                                rc.g o @ 80 + @ rc.si @ 8 * + @ !
                                                                rc.P os @ 48 + @ so @ 8 + @ + rc.off @ + !
                                                                rc.ptr os @ 64 + @ so @ 8 + @ + rc.off @ + !
                                                                rc.ty @ 0 != rc.off @ lk-skip @ != and if
                                                                    alloc @ if
                                                                        rc.mode @ 0 == if lk-rc-sym lk-rel-scan else lk-rel-do end
                                                                    else
                                                                        rc.mode @ 2 == if lk-rel-noalloc end
                                                                    end
                                                                end
                                                            end
                                                            j j @ 1 + !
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
                    k k @ 1 + !
                end
            end
            lk-unsup @ if ret end
            oi oi @ 1 + !
        end
    end
end

# ---- Output sections ------------------------------------------------------------------

#lk-osdef [*, addr, n, type, flags, align | entsize] -> [*]
# An output section added, empty.
word lk-osdef
    with a n ty fl al es in
        lk-osec @ vec-add lk-os
        dup a @ ! dup 8 + n @ ! dup 16 + ty @ ! dup 24 + fl @ ! dup 32 + al @ ! 96 + es @ !
    end
end

#lk-osec-init [*] -> [*]
# The output sections in their order: the read-only ones, the code, the
# writable ones (each segment's), then the ones not loaded.
word lk-osec-init
    112 vec-new lk-osec swap !
    ".interp" 1 2 1 0 lk-osdef
    ".hash" 5 2 8 4 lk-osdef
    ".gnu.hash" 0x6ffffff6 2 8 0 lk-osdef
    ".dynsym" 11 2 8 24 lk-osdef
    ".dynstr" 3 2 1 0 lk-osdef
    ".gnu.version" 0x6fffffff 2 2 2 lk-osdef
    ".gnu.version_r" 0x6ffffffe 2 8 0 lk-osdef
    ".rela.dyn" 4 2 8 24 lk-osdef
    ".rela.plt" 4 0x42 8 24 lk-osdef
    ".rodata" 1 2 1 0 lk-osdef
    ".eh_frame_hdr" 1 2 4 0 lk-osdef
    ".eh_frame" 1 2 8 0 lk-osdef
    ".plt" 1 6 16 16 lk-osdef
    ".text" 1 6 16 0 lk-osdef
    ".tdata" 1 0x403 1 0 lk-osdef
    ".tbss" 8 0x403 1 0 lk-osdef
    ".init_array" 14 3 8 8 lk-osdef
    ".fini_array" 15 3 8 8 lk-osdef
    ".data.rel.ro" 1 3 1 0 lk-osdef
    ".dynamic" 6 3 8 16 lk-osdef
    ".got" 1 3 8 8 lk-osdef
    ".got.plt" 1 3 8 8 lk-osdef
    ".data" 1 3 1 0 lk-osdef
    ".bss" 8 3 1 0 lk-osdef
end

#lk-debug-os [*, addr | n] -> [* | k]
# The output section (not loaded) of the name, made when there is none.
word lk-debug-os
    with a n in
        LK_NOS
        with k in
            while k @ lk-osec @ vec-n < do
                k @ lk-os dup @ swap 8 + @ a @ n @ streq if k @ ret end
                k k @ 1 + !
            end
        end
        a @ n @ 1 0 1 0 lk-osdef
        lk-osec @ vec-n 1 -
    end
end

#lk-place [*, oi, k | os] -> [*]
# The object's section placed at the end of the output section.
word lk-place
    with oi k os in
        oi @ lk-obj k @ lk-shdr os @ lk-os
        with sh r in
            r @ 40 + @ sh @ 48 + @ lk-al
            with off in
                oi @ lk-obj 72 + @ k @ 16 * +
                dup os @ 1 + ! 8 + off @ !
                r @ 40 + off @ sh @ 32 + @ + !
                r @ 32 + dup @ sh @ 48 + @ max !
                os @ LK_EHFRAME == if
                    lk-ehv @ vec-add lk-ehv @ swap vec-at
                    dup oi @ lk-obj @ sh @ 24 + @ + ! dup 8 + off @ ! 16 + sh @ 32 + @ !
                end
            end
        end
    end
end

#lk-sec-os [*, oi | k] -> [* | os]
# The output section the object's section goes to: -1 for none.
word lk-sec-os
    with oi k in
        oi @ lk-obj k @ lk-shdr
        with sh in
            sh @ 4 + u32@ sh @ 8 + @ oi @ lk-obj sh @ lk-sec-name
            with ty fl a n in
                fl @ 2 band 0 == if
                    lk-strip @ if -1 ret end
                    a @ n @ ".debug" lk-starts? if a @ n @ lk-debug-os ret end
                    -1 ret
                end
                ty @ 4 == ty @ 2 == or ty @ 17 == or if -1 ret end
                fl @ 0x400 band if ty @ 8 == if LK_TBSS else LK_TDATA end ret end
                ty @ 16 == if "a .preinit_array" lk-unsupported -1 ret end
                a @ n @ ".ctors" lk-starts? a @ n @ ".dtors" lk-starts? or sh @ 32 + @ 0 != and if
                    "a .ctors or .dtors section" lk-unsupported -1 ret
                end
                ty @ 8 == if LK_BSS ret end
                ty @ 14 == a @ n @ ".init_array" lk-starts? or if LK_INIT ret end
                ty @ 15 == a @ n @ ".fini_array" lk-starts? or if LK_FINI ret end
                a @ n @ ".eh_frame" streq ty @ 0x70000001 == or if
                    # (crtend.o's: the zero that ends them all, lk-eh-prepare's)
                    sh @ 32 + @ 4 == if -1 else LK_EHFRAME end ret
                end
                fl @ 4 band if LK_TEXT ret end
                fl @ 1 band if
                    a @ n @ ".data.rel.ro" streq a @ n @ ".data.rel.ro." lk-starts? or if LK_RELROD else LK_DATA end ret
                end
                LK_RODATA
            end
        end
    end
end

#lk-init-prio [*, oi | k] -> [* | prio]
# The priority of the object's section when it is one of .init_array.N or
# .fini_array.N (65536: N is not a number), -1 when it is another.
word lk-init-prio
    swap lk-obj swap
    2dup lk-dropped? if 2drop -1 ret end
    over swap lk-shdr lk-sec-name
    with a n in
        a @ n @ ".init_array." lk-starts? a @ n @ ".fini_array." lk-starts? or not if -1 ret end
        0 12
        with v i in
            n @ 12 == if 65536 ret end
            while i @ n @ < do
                a @ i @ + c@ dup '0' < swap '9' > or v @ 65535 > or if 65536 ret end
                v v @ 10 * a @ i @ + c@ + '0' - !
                i i @ 1 + !
            end
            v @
        end
    end
end

#lk-map-inits [*] -> [*]
# The sections with constructors and destructors of a priority placed, the
# lowest first (those of one in the inputs' order), before the others.
word lk-map-inits
    -1
    with last in
        begin
            1000000 0
            with next oi in
                while oi @ lk-objs @ vec-n < do
                    1
                    with k in
                        while k @ oi @ lk-obj 32 + @ < do
                            oi @ k @ lk-init-prio
                            with pr in
                                pr @ 0 >= if
                                    pr @ last @ == if oi @ k @ 2dup lk-sec-os lk-place end
                                    pr @ last @ > if next dup @ pr @ min ! end
                                end
                            end
                            k k @ 1 + !
                        end
                    end
                    oi oi @ 1 + !
                end
                next @ 1000000 == if ret end
                last next @ !
            end
        again
    end
end

#lk-map-named [*] -> [*]
# The sections whose start or end a symbol names (lk-sec-sym) placed, each
# name's together.
word lk-map-named
    0
    with i in
        while i @ lk-nsecs @ vec-n < do
            lk-nsecs @ i @ vec-at 0
            with r oi in
                while oi @ lk-objs @ vec-n < do
                    1
                    with k in
                        while k @ oi @ lk-obj 32 + @ < do
                            oi @ k @ r @ @ r @ 8 + @ lk-sec-named? if
                                oi @ k @ lk-sec-os
                                with os in
                                    lk-bad? if ret end
                                    oi @ k @ os @ lk-place
                                    r @ 16 + @ 0 == if
                                        r @ 16 + os @ 1 + !
                                        r @ 24 + oi @ lk-obj 72 + @ k @ 16 * + 8 + @ !
                                    end
                                    r @ 16 + @ os @ 1 + != if
                                        "sections of one name (__start_NAME) of different kinds, " r @ @ r @ 8 + @ lk-unsupported-s ret
                                    end
                                    r @ 32 + os @ lk-os 40 + @ !
                                end
                            end
                            k k @ 1 + !
                        end
                    end
                    oi oi @ 1 + !
                end
            end
            i i @ 1 + !
        end
    end
end

#lk-map-secs [*] -> [*]
# Each object's sections given their place in the output sections.
word lk-map-secs
    lk-map-inits lk-map-named
    0
    with oi in
        while oi @ lk-objs @ vec-n < do
            1
            with k in
                while k @ oi @ lk-obj 32 + @ < do
                    oi @ lk-obj 72 + @ k @ 16 * + @ 0 == if
                        oi @ k @ lk-sec-os
                        dup 0 >= if oi @ k @ rot lk-place else drop end
                    end
                    k k @ 1 + !
                end
            end
            oi oi @ 1 + !
        end
    end
end

#lk-bss-add [*, size | align] -> [* | off]
# Room added at the end of .bss: its offset there.
word lk-bss-add
    with sz al in
        LK_BSS lk-os
        with os in
            os @ 40 + @ al @ lk-al
            dup sz @ + os @ 40 + swap !
            os @ 32 + dup @ al @ max !
        end
    end
end

#lk-copy-align [* | size] -> [* | align]
# A copied object's alignment, from its size.
word lk-copy-align
    dup 16 >= if drop 16 ret end
    dup 8 >= if drop 8 ret end
    dup 4 >= if drop 4 ret end
    2 >= if 2 else 1 end
end

#lk-copy-aliases [* | g] -> [*]
# A weak copied object copied as the library's global symbol at its
# address (the copy relocation's, as ld makes it), the weak one its alias:
# the library's references to either find the copy.
word lk-copy-aliases
    with g in
        g @ lk-g 48 + @ 4 shr 2 != if ret end
        g @ lk-g dup 24 + @ swap dup 112 + @ swap 40 + @
        with si k v in
            1
            with j in
                while j @ si @ lk-so 40 + @ < do
                    si @ lk-so 32 + @ j @ 24 * +
                    with y in
                        j @ k @ != y @ 6 + u16@ 0 != and y @ 4 + c@ 15 band 1 == and
                        y @ 8 + @ v @ == and y @ 4 + c@ 4 shr 1 == and if
                            si @ lk-so 48 + @ y @ u32@ + dup strlen lk-gsym
                            with a in
                                a @ lk-g
                                with as in
                                    as @ 16 + @ 2 == as @ 24 + @ si @ == and
                                    as @ 16 + @ 0 == a @ 32 lk-g? not and or if
                                        as @ 16 + 2 ! as @ 24 + si @ ! as @ 112 + j @ !
                                        as @ 48 + y @ 4 + c@ ! as @ 64 + y @ 16 + @ ! as @ 40 + v @ !
                                        a @ 20 lk-gflag
                                        g @ lk-g 136 + a @ !
                                        g @ 128 lk-gflag
                                        ret
                                    end
                                end
                            end
                        end
                    end
                    j j @ 1 + !
                end
            end
        end
    end
end

#lk-export-ldef [*, addr | n] -> [*]
# The symbol the link defines by the name exported (in .dynsym), unless
# something else defines it.
word lk-export-ldef
    2dup lk-gsym
    with a n g in
        g @ lk-g 16 + @ dup 0 == swap 4 == or if
            g @ lk-g 16 + 4 ! g @ lk-g 40 + a @ n @ lk-linker-sym !
            g @ 16 lk-gflag
        end
    end
end

#lk-weak-alias [* | g] -> [*]
# A shared library's weak object the output refers to through .dynsym
# (not copied): its global name at its address in .dynsym too, undefined,
# as ld adds it.
word lk-weak-alias
    with g in
        g @ lk-g dup 16 + @ 2 != swap 48 + @ dup 4 shr 2 != swap 15 band 1 != or or if ret end
        g @ lk-g dup 24 + @ swap dup 112 + @ swap 40 + @
        with si k v in
            1
            with j in
                while j @ si @ lk-so 40 + @ < do
                    si @ lk-so 32 + @ j @ 24 * +
                    with y in
                        j @ k @ != y @ 6 + u16@ 0 != and y @ 4 + c@ 15 band 1 == and
                        y @ 8 + @ v @ == and y @ 4 + c@ 4 shr 1 == and if
                            si @ lk-so 48 + @ y @ u32@ + dup strlen lk-gsym
                            with a in
                                a @ lk-g
                                with as in
                                    as @ 16 + @ 0 == a @ 32 lk-g? not and if
                                        as @ 16 + 2 ! as @ 24 + si @ ! as @ 112 + j @ !
                                        as @ 48 + y @ 4 + c@ ! as @ 64 + y @ 16 + @ ! as @ 40 + v @ !
                                        a @ 80 lk-gflag
                                    end
                                    ret
                                end
                            end
                        end
                    end
                    j j @ 1 + !
                end
            end
        end
    end
end

#lk-strtab-add [*, v, addr | n] -> [* | off]
# A name added to a string table (one already there at its end shared).
word lk-strtab-add buf-str end

#lk-prepare [*] -> [*]
# After the relocations' scan: the symbols the output exports, the
# copies, the commons, the PLT and .dynsym's order, the dynamic strings,
# the dynamic relocations counted, the synthesized sections' sizes.
word lk-prepare
    # (exports)
    0
    with g in
        while g @ lk-syms @ vec-n < do
            g @ lk-g
            with gs in
                gs @ 16 + @ dup 1 == swap 3 == or gs @ 48 + @ 4 shr 0 != and
                gs @ 56 + @ dup 0 == swap 3 == or and if
                    lk-kind @ 1 == lk-expall @ or if g @ 16 lk-gflag
                    else
                        # (a shared library's references, its own definition's
                        # too, as ld's: the library binds to the program's)
                        lk-soundefs @ gs @ @ gs @ 8 + @ smap_has? nip
                        lk-sodefs @ gs @ @ gs @ 8 + @ smap_has? nip or if g @ 16 lk-gflag end
                    end
                end
            end
            g g @ 1 + !
        end
    end
    # (--export-dynamic: an executable's ends of .data and .bss too, as ld
    # exports them)
    lk-expall @ lk-kind @ 0 == and if
        "__bss_start" lk-export-ldef "_edata" lk-export-ldef "_end" lk-export-ldef
    end
    # (the copies' other names; those copied twice made one; a weak
    # object's global name in .dynsym too, as ld's)
    0
    with g in
        while g @ lk-syms @ vec-n < do
            g @ 4 lk-g? g @ 128 lk-g? not and if g @ lk-copy-aliases
            elif g @ 16 lk-g? g @ 4 lk-g? not and if g @ lk-weak-alias end
            g g @ 1 + !
        end
    end
    # (the commons, then the copies, at the end of .bss)
    0
    with g in
        while g @ lk-syms @ vec-n < do
            g @ lk-g
            with gs in
                gs @ 16 + @ 3 == if gs @ 40 + gs @ 64 + @ gs @ 40 + @ 1 max lk-bss-add ! end
            end
            g g @ 1 + !
        end
    end
    0
    with g in
        while g @ lk-syms @ vec-n < do
            g @ 4 lk-g? g @ 128 lk-g? not and if
                g @ lk-g 128 + g @ lk-g 64 + @ dup lk-copy-align lk-bss-add !
            end
            g g @ 1 + !
        end
    end
    # (the PLT's entries, .dynsym's symbols)
    0
    with g in
        while g @ lk-syms @ vec-n < do
            # (a symbol with a GOT entry too jumps through it: no .got.plt
            # slot, no JUMP_SLOT, as ld's .plt.got)
            g @ 1 lk-g? if
                g @ lk-g 88 + lk-nplt @ ! lk-nplt 1 +!
                g @ 2 lk-g? g @ 8 lk-g? not and if g @ lk-g 120 + 0 !
                else g @ lk-g 120 + lk-njs @ 1 + ! lk-njs 1 +! end
            end
            g @ 16 lk-g? if
                lk-dsyms @ vec-add
                dup 1 + g @ lk-g 104 + swap !
                lk-dsyms @ swap vec-at g @ !
            end
            g g @ 1 + !
        end
    end
    lk-dsyms @ vec-n lk-ndsym swap !
    lk-dsym-order
    # (the libraries needed: each name once; one needed only when used,
    # and not used, left out)
    lk-dynstr @ 1 buf-zeros drop
    0
    with si in
        while si @ lk-sos @ vec-n < do
            si @ lk-so
            with s in
                s @ 80 + -1 !
                s @ 64 + @ not s @ 72 + @ or if
                    1 0
                    with fresh j in
                        while j @ si @ < do
                            j @ lk-so 80 + @ 0 >= if
                                j @ lk-so dup 16 + @ swap 24 + @ s @ 16 + @ s @ 24 + @ streq if fresh 0 ! end
                            end
                            j j @ 1 + !
                        end
                        fresh @ if
                            s @ 80 + lk-dynstr @ s @ 16 + @ s @ 24 + @ buf-str !
                            lk-nneed 1 +!
                        end
                    end
                end
            end
            si si @ 1 + !
        end
    end
    lk-kind @ 1 == lk-pie @ or lk-nneed @ 0 > or lk-dyn swap !
    lk-soname @ if lk-sonoff lk-dynstr @ lk-soname @ lk-cstring-n buf-str ! end
    lk-rpath @ if lk-rpoff lk-dynstr @ lk-rpath @ lk-cstring-n buf-str ! end
    0
    with i in
        while i @ lk-ndsym @ < do
            lk-dsyms @ i @ vec-at @ lk-g
            dup 144 + swap dup @ swap 8 + @ lk-dynstr @ -rot buf-str !
            i i @ 1 + !
        end
    end
    lk-versions
    # (the dynamic relocations)
    1 lk-relocs
    1 lk-got-pass
    1 lk-copy-pass
    lk-eh-prepare
    lk-sizes
end

#lk-sizes [*] -> [*]
# The synthesized sections' sizes, the dynamic section's entries counted.
word lk-sizes
    lk-dyn @
    with d in
        d @ lk-kind @ 0 == and if LK_INTERP lk-os 40 + lk-interp @ strlen 1 + ! end
        d @ if
            lk-hashst @ 1 band if
                lk-ndsym @ 1 + lk-hash-buckets
                LK_HASH lk-os 40 + swap lk-ndsym @ 1 + + 2 + 4 * !
            end
            lk-hashst @ 2 band if
                LK_GNUHASH lk-os 40 + 16 lk-gmw @ 8 * + lk-gnb @ 4 * + lk-ngh @ 4 * + !
            end
            LK_DYNSYM lk-os 40 + lk-ndsym @ 1 + 24 * !
            LK_DYNSTR lk-os 40 + lk-dynstr @ vec-n !
            lk-vers @ vec-n if
                LK_VERSYM lk-os 40 + lk-ndsym @ 1 + 2 * !
                LK_VERNEED lk-os 40 + lk-nverneed @ lk-vers @ vec-n + 16 * !
            end
        end
        LK_RELADYN lk-os 40 + lk-nrela @ 24 * !
        LK_RELAPLT lk-os 40 + lk-njs @ 24 * !
        lk-nplt @ if LK_PLT lk-os 40 + lk-nplt @ 1 + 16 * ! end
        LK_GOT lk-os 40 + lk-gotv @ vec-n 8 * !
        lk-njs @ lk-gotplt-g @ or d @ and if LK_GOTPLT lk-os 40 + lk-njs @ 3 + 8 * ! end
        d @ if
            lk-ndtag 0 !
            0 lk-dynamic
            LK_DYNAMIC lk-os 40 + lk-ndtag @ 16 * !
        end
    end
end

#lk-hash-buckets [* | n] -> [* | buckets]
# The hash table's buckets for n symbols (as ld chooses them).
word lk-hash-buckets
    with n in
        1
        with best in
            best 1 !
            n @ 3 >= if best 3 ! end
            n @ 17 >= if best 17 ! end
            n @ 37 >= if best 37 ! end
            n @ 67 >= if best 67 ! end
            n @ 97 >= if best 97 ! end
            n @ 131 >= if best 131 ! end
            n @ 197 >= if best 197 ! end
            n @ 263 >= if best 263 ! end
            n @ 521 >= if best 521 ! end
            n @ 1031 >= if best 1031 ! end
            n @ 2053 >= if best 2053 ! end
            n @ 4099 >= if best 4099 ! end
            n @ 8209 >= if best 8209 ! end
            n @ 16411 >= if best 16411 ! end
            n @ 32771 >= if best 32771 ! end
            best @
        end
    end
end

#lk-elf-hash [*, addr | n] -> [* | h]
# The SysV ELF hash of the name.
word lk-elf-hash
    with a n in
        0 0
        with h i in
            while i @ n @ < do
                h h @ 4 shl a @ i @ + c@ + !
                h @ 0xf0000000 band
                with t in
                    t @ if h h @ t @ 24 shr bxor ! end
                    h h @ t @ bnot band !
                end
                i i @ 1 + !
            end
            h @ 0xffffffff band
        end
    end
end

#lk-dtag [*, tag | value] -> [*]
# A dynamic section entry: counted (lk-ndtag) or written (when the
# section has its bytes).
word lk-dtag
    with t v in
        LK_DYNAMIC lk-os 64 + @
        dup if lk-ndtag @ 16 * + dup t @ ! 8 + v @ ! else drop end
        lk-ndtag 1 +!
    end
end

#lk-dynamic [* | write] -> [*]
# The dynamic section's entries.
word lk-dynamic
    drop
    0
    with si in
        while si @ lk-sos @ vec-n < do
            si @ lk-so 80 + @ dup 0 >= if 1 swap lk-dtag else drop end
            si si @ 1 + !
        end
    end
    lk-soname @ if 14 lk-sonoff @ lk-dtag end
    lk-rpath @ if lk-oldtags @ if 15 else 29 end lk-rpoff @ lk-dtag end
    lk-hashst @ 1 band if 4 LK_HASH lk-os 48 + @ lk-dtag end
    lk-hashst @ 2 band if 0x6ffffef5 LK_GNUHASH lk-os 48 + @ lk-dtag end
    lk-vers @ vec-n if
        0x6ffffff0 LK_VERSYM lk-os 48 + @ lk-dtag
        0x6ffffffe LK_VERNEED lk-os 48 + @ lk-dtag
        0x6fffffff lk-nverneed @ lk-dtag
    end
    5 LK_DYNSTR lk-os 48 + @ lk-dtag
    6 LK_DYNSYM lk-os 48 + @ lk-dtag
    10 LK_DYNSTR lk-os 40 + @ lk-dtag
    11 24 lk-dtag
    lk-kind @ 0 == if 21 0 lk-dtag end
    LK_GOTPLT lk-os 40 + @ if 3 LK_GOTPLT lk-os 48 + @ lk-dtag end
    lk-njs @ if
        2 LK_RELAPLT lk-os 40 + @ lk-dtag
        20 7 lk-dtag
        23 LK_RELAPLT lk-os 48 + @ lk-dtag
    end
    lk-nrela @ if
        7 LK_RELADYN lk-os 48 + @ lk-dtag
        8 LK_RELADYN lk-os 40 + @ lk-dtag
        9 24 lk-dtag
    end
    LK_INIT lk-os 40 + @ if
        25 LK_INIT lk-os 48 + @ lk-dtag
        27 LK_INIT lk-os 40 + @ lk-dtag
    end
    LK_FINI lk-os 40 + @ if
        26 LK_FINI lk-os 48 + @ lk-dtag
        28 LK_FINI lk-os 40 + @ lk-dtag
    end
    lk-textrel @ if 22 0 lk-dtag end
    lk-bindnow @ if 8 else 0 end lk-stls @ if 0x10 bor end lk-textrel @ if 4 bor end lk-fx @ bor
    dup if 30 swap lk-dtag else drop end
    lk-bindnow @ if 1 else 0 end lk-pie @ if 0x08000000 bor end lk-f1x @ bor
    dup if 0x6ffffffb swap lk-dtag else drop end
    0 0 lk-dtag
end

#lk-plt-addr [* | g] -> [* | addr]
# The address of the symbol's PLT entry.
word lk-plt-addr lk-g 88 + @ 1 + 16 * LK_PLT lk-os 48 + @ + end

#lk-got-pass [* | mode] -> [*]
# The GOT's entries: their dynamic relocations counted (mode 1), or the
# entries and their relocations written (2).
word lk-got-pass
    rc.mode swap !
    0
    with i in
        while i @ lk-gotv @ vec-n < do
            lk-gotv @ i @ vec-at
            LK_GOT lk-os 48 + @ i @ 8 * +
            with e at in
                rc.mode @ 2 == if rc.ptr LK_GOT lk-os 64 + @ i @ 8 * + ! end
                e @ 8 + @ -1 == if
                    rc.g e @ @ !
                else
                    rc.g -1 ! rc.oi e @ @ ! rc.si e @ 8 + @ !
                end
                e @ 16 + @
                with kd in
                    kd @ 0 == if
                        rc.g @ 0 >= if rc.g @ lk-dyn-g? else 0 end if
                            at @ rc.g @ lk-g 104 + @ 32 shl 6 bor 0 lk-dynrel
                        else
                            lk-rc-sym
                            rc.mode @ 2 == if rc.ptr @ rc.S @ ! end
                            lk-pic? rc.abs @ not and if at @ 8 rc.S @ lk-dynrel end
                        end
                    elif kd @ 3 != if
                        at @ kd @ lk-got-tls
                    end
                end
            end
            i i @ 1 + !
        end
    end
end

#lk-got-tls [*, at | kind] -> [*]
# A TLS entry of the GOT (lk-got-cell's kinds): its dynamic relocations
# counted or written, or its value (an executable's offset from the
# thread pointer, the offset in the TLS segment of a pair's second).
word lk-got-tls
    with at kd in
        rc.g @ 0 >= kd @ 4 != and if rc.g @ lk-dyn-g? else 0 end
        with dyn in
            dyn @ if rc.g @ lk-g 104 + @ 32 shl else 0 end
            with sy in
                kd @ 4 == if at @ 16 0 lk-dynrel ret end
                lk-rc-sym
                kd @ 1 == if
                    dyn @ if at @ sy @ 18 bor 0 lk-dynrel ret end
                    lk-kind @ 1 == if lk-stls 1 ! at @ 18 rc.S @ lk-dtpoff lk-dynrel ret end
                    rc.mode @ 2 == if rc.ptr @ rc.S @ lk-tpoff ! end
                    ret
                end
                kd @ 2 == if
                    at @ sy @ 16 bor 0 lk-dynrel
                    dyn @ if at @ 8 + sy @ 17 bor 0 lk-dynrel ret end
                    rc.mode @ 2 == if rc.ptr @ 8 + rc.S @ lk-dtpoff ! end
                    ret
                end
                dyn @ if at @ sy @ 36 bor 0 lk-dynrel ret end
                at @ 36 rc.S @ lk-dtpoff lk-dynrel
            end
        end
    end
end

#lk-copy-pass [* | mode] -> [*]
# The copy relocations: counted (mode 1) or written (2).
word lk-copy-pass
    rc.mode swap !
    0
    with g in
        while g @ lk-syms @ vec-n < do
            g @ 4 lk-g? g @ 128 lk-g? not and if
                g @ lk-g dup 80 + @ swap 104 + @ 32 shl 5 bor 0 lk-dynrel
            end
            g g @ 1 + !
        end
    end
end

# ---- Layout -----------------------------------------------------------------------------

#lk-seg-has? [*, from | to] -> [* | flag]
# One of the output sections from to to - 1 has bytes or room.
word lk-seg-has?
    with a b in
        a @
        with k in
            while k @ b @ < do
                k @ lk-os 40 + @ 0 > if 1 ret end
                k k @ 1 + !
            end
        end
        0
    end
end

#lk-put-os [*, off | k] -> [* | off]
# The output section placed at the file offset (aligned), its address the
# base's plus the offset (and lk-vdelta): the offset after it.
word lk-put-os
    lk-os
    with off os in
        off @ os @ 32 + @ lk-al
        dup os @ 56 + swap !
        dup lk-base @ + lk-vdelta @ + os @ 48 + swap !
        os @ 16 + @ 8 != if os @ 40 + @ + end
    end
end

#lk-layout [*] -> [*]
# The program headers counted, each output section's file offset and
# address: the read-only segment from the ELF header on, the code's and
# the writable one's each at a page of their own (with --small the code
# shares the first).
word lk-layout
    lk-pic? if 0 else 0x400000 end lk-base swap !
    # (the TLS sections aligned alike: the segment's start aligned)
    LK_TDATA lk-os 32 + @ LK_TBSS lk-os 32 + @ max
    dup LK_TDATA lk-os 32 + swap ! LK_TBSS lk-os 32 + swap !
    0
    lk-dyn @ lk-kind @ 0 == and if 2 + end
    1 +
    lk-strip @ 2 != LK_PLT LK_RW lk-seg-has? and if 1 + end
    LK_RW LK_NOS lk-seg-has? if 1 + end
    lk-dyn @ if 1 + end
    LK_TDATA LK_TBSS 1 + lk-seg-has? if 1 + end
    lk-relro-on? if 1 + end
    LK_EHHDR LK_EHFRAME lk-seg-has? if 1 + end
    1 +
    lk-nph swap !
    lk-vdelta 0 !
    64 lk-nph @ 56 * +
    0 while dup LK_PLT < do dup >r lk-put-os r> 1 + end drop
    lk-strip @ 2 != if 0x1000 lk-al end
    LK_PLT while dup LK_RW < do dup >r lk-put-os r> 1 + end drop
    lk-relro-on? if
        lk-rw-relro
    else
        0x1000 lk-al
        LK_RW while dup LK_BSS < do dup >r lk-put-os r> 1 + end drop
    end
    LK_BSS lk-os
    with off bss in
        lk-base @ lk-vdelta @ + off @ + bss @ 32 + @ lk-al
        bss @ 48 + over !
        lk-base @ - lk-vdelta @ - bss @ 56 + swap !
        LK_NOS
        with k in
            while k @ lk-osec @ vec-n < do
                k @ lk-os
                with os in
                    off @ os @ 32 + @ lk-al
                    dup os @ 56 + swap !
                    os @ 48 + 0 !
                    os @ 40 + @ + off swap !
                end
                k k @ 1 + !
            end
        end
        lk-ehsz off @ !
    end
    lk-tls-layout
end

#lk-relro-on? [*] -> [* | flag]
# The output has a PT_GNU_RELRO, which the dynamic loader makes read-only
# once it is relocated (-z norelro: none).
word lk-relro-on? lk-dyn @ lk-relro @ and end

#lk-relro-off [*] -> [* | off]
# Where PT_GNU_RELRO ends in the file, the sections placed: .got.plt's end
# with -z now, else after its first three entries (the dynamic loader's),
# as ld's; .got's end without a .got.plt.
word lk-relro-off
    LK_GOTPLT lk-os
    with gp in
        gp @ 40 + @ 0 == if LK_GOT lk-os dup 56 + @ swap 40 + @ + ret end
        gp @ 56 + @ lk-bindnow @ if gp @ 40 + @ else 24 end +
    end
end

#lk-rw-relro [* | off] -> [* | off']
# The writable segment's sections placed after the offset, as ld places
# them: in the file right after the code, in memory at a page of its own
# (lk-vdelta), where PT_GNU_RELRO's part ends at a page's start
# (lk-relro-end): the segment starts that much further, and what its
# alignment leaves goes before .dynamic.
word lk-rw-relro
    with off0 in
        off0 @ 0x1000 lk-al
        with t in
            # (a trial placement from the next page: the relro part's size)
            t @ LK_RW while dup LK_DATA < do dup >r lk-put-os r> 1 + end drop drop
            lk-relro-off t @ - 1 LK_RW
            with r m k in
                while k @ LK_DYNAMIC < do k @ lk-os 32 + @ m @ max m swap ! k k @ 1 + ! end
                0x1000 r @ 0x1000 u% - 0x1000 u%
                with pad in
                    pad @ m @ 1 - bnot band t @ +
                    with ts in
                        ts @ off0 @ - 0x1000 u% off0 @ +
                        with st in
                            lk-vdelta ts @ st @ - !
                            st @ LK_RW while dup LK_DYNAMIC < do dup >r lk-put-os r> 1 + end drop
                            pad @ ts @ t @ - - +
                            LK_DYNAMIC while dup LK_BSS < do dup >r lk-put-os r> 1 + end drop
                            lk-relro-end lk-relro-off lk-base @ + lk-vdelta @ + !
                        end
                    end
                end
            end
        end
    end
end

#lk-tls-layout [*] -> [*]
# The TLS segment's start (lk-tlsb) and its size rounded up to its
# alignment (lk-tlsoff: the thread pointer is that far past its start).
word lk-tls-layout
    LK_TDATA lk-os LK_TBSS lk-os
    with td tb in
        td @ 40 + @ if td @ 48 + @ else tb @ 48 + @ end lk-tlsb swap !
        lk-tls-end lk-tlsb @ - td @ 32 + @ lk-al lk-tlsoff swap !
    end
end

#lk-tls-end [*] -> [* | addr]
# The end of the TLS segment in memory.
word lk-tls-end
    LK_TBSS lk-os 40 + @ if LK_TBSS else LK_TDATA end lk-os dup 48 + @ swap 40 + @ +
end

#lk-ldef-addr [* | code] -> [* | addr]
# The address of a symbol the link defines (lk-linker-sym's code).
word lk-ldef-addr
    with c in
        c @ 16 >= if
            lk-nsecs @ c @ 16 - 2 / vec-at
            dup 16 + @ 1 - lk-os 48 + @ swap c @ 1 band 8 * 24 + + @ + ret
        end
        c @ 1 == if LK_GOTPLT lk-os 40 + @ if LK_GOTPLT else LK_GOT end lk-os 48 + @ ret end
        c @ 2 == if LK_DYNAMIC lk-os 48 + @ ret end
        c @ 3 == c @ 4 == or if lk-base @ ret end
        c @ 5 == if LK_INIT lk-os 48 + @ ret end
        c @ 6 == if LK_INIT lk-os dup 48 + @ swap 40 + @ + ret end
        c @ 7 == if LK_FINI lk-os 48 + @ ret end
        c @ 8 == if LK_FINI lk-os dup 48 + @ swap 40 + @ + ret end
        c @ 9 == if LK_BSS lk-os dup 48 + @ swap 40 + @ + ret end
        c @ 10 == if LK_DATA lk-os dup 48 + @ swap 40 + @ + ret end
        c @ 11 == if LK_BSS lk-os 48 + @ ret end
        c @ 13 == if lk-tlsb @ ret end
        LK_TEXT lk-os dup 48 + @ swap 40 + @ +
    end
end

#lk-gaddrs [*] -> [*]
# Each global symbol's address.
word lk-gaddrs
    0
    with g in
        while g @ lk-syms @ vec-n < do
            g @ lk-g
            with gs in
                gs @ 16 + @
                with st in
                    st @ 1 == if
                        gs @ 32 + @ 0xfff1 == if gs @ 40 + @
                        else gs @ 24 + @ gs @ 32 + @ lk-sec-addr gs @ 40 + @ + end
                    elif st @ 3 == if LK_BSS lk-os 48 + @ gs @ 40 + @ +
                    elif st @ 4 == if gs @ 40 + @ lk-ldef-addr
                    elif g @ 8 lk-g? if g @ lk-plt-addr
                    elif g @ 4 lk-g? g @ 128 lk-g? not and if LK_BSS lk-os 48 + @ gs @ 128 + @ +
                    else 0 end
                    gs @ 80 + swap !
                end
            end
            g g @ 1 + !
        end
    end
    0
    with g in
        while g @ lk-syms @ vec-n < do
            g @ 128 lk-g? if g @ lk-g dup 136 + @ lk-g 80 + @ swap 80 + swap ! end
            g g @ 1 + !
        end
    end
end

#lk-g-shndx [* | g] -> [* | shndx]
# The output section index of the symbol's definition (0 undefined).
word lk-g-shndx
    dup lk-g
    with g gs in
        gs @ 16 + @
        with st in
            st @ 1 == if
                gs @ 32 + @ 0xfff1 == if 0xfff1 ret end
                gs @ 24 + @ lk-obj 72 + @ gs @ 32 + @ 16 * + @
                dup 0 <= if drop 0 ret end
                1 - lk-os 72 + @ ret
            end
            st @ 3 == g @ 4 lk-g? or if LK_BSS lk-os 72 + @ ret end
            st @ 4 == if
                # (the ends of .data and .bss: in a section, which the load
                # moves)
                gs @ 40 + @
                with c in
                    c @ 16 >= if lk-nsecs @ c @ 16 - 2 / vec-at 16 + @ 1 -
                    elif c @ 9 == c @ 11 == or if LK_BSS elif c @ 10 == if LK_DATA else -1 end
                    dup 0 < if drop 0xfff1 ret end
                    lk-os 72 + @ dup 0 == if drop LK_TEXT lk-os 72 + @ end
                end
                ret
            end
            0
        end
    end
end

# ---- Symbol tables ------------------------------------------------------------------------

#lk-symout [*, name, info, other, shndx, value | size] -> [*]
# A symbol added to .symtab.
word lk-symout
    with no inf oth shn val sz in
        lk-symtab @ vec-add lk-symtab @ swap vec-at
        dup no @ u32! dup 4 + inf @ c! dup 5 + oth @ c! dup 6 + shn @ u16! dup 8 + val @ ! 16 + sz @ !
    end
end

#lk-gsymout [*, g | bind] -> [*]
# The global symbol added to .symtab, with the binding (-1: its own).
word lk-gsymout
    over lk-g
    with g bind gs in
        lk-strtab @ gs @ @ gs @ 8 + @ buf-str
        gs @ 16 + @
        with no st in
            st @ 1 == st @ 3 == or st @ 4 == or g @ 4 lk-g? or if
                st @ 3 == if 0x11 elif st @ 4 == if 0 else gs @ 48 + @ end
                bind @ 0 >= if 15 band bind @ 4 shl bor end
                with inf in
                    no @ inf @ gs @ 56 + @ g @ lk-g-shndx g @ lk-gvalue gs @ 64 + @ lk-symout
                end
            else
                g @ 64 lk-g? if 0x10 else 0x20 end gs @ 48 + @ 15 band bor
                with inf in
                    no @ inf @ 0 0 g @ 8 lk-g? if gs @ 80 + @ else 0 end 0 lk-symout
                end
            end
        end
    end
end

#lk-build-symtab [*] -> [*]
# .symtab and .strtab: the objects' local symbols (not their sections'),
# the hidden ones and those the link defines as locals, then the globals.
word lk-build-symtab
    lk-strtab @ 1 buf-zeros drop
    0 0 0 0 0 0 lk-symout
    0
    with oi in
        while oi @ lk-objs @ vec-n < do
            oi @ lk-obj
            with o in
                1
                with k in
                    while k @ o @ 88 + @ < do
                        o @ k @ lk-sym
                        with s in
                            s @ 4 + c@ 15 band s @ 6 + u16@
                            with ty shn in
                                ty @ 4 == if
                                    lk-strtab @ o @ s @ lk-sym-name buf-str 4 0 0xfff1 0 0 lk-symout
                                elif ty @ 3 == shn @ 0 == or if
                                elif shn @ 0xfff1 == if
                                    lk-strtab @ o @ s @ lk-sym-name buf-str s @ 4 + c@ s @ 5 + c@ 0xfff1 s @ 8 + @ s @ 16 + @ lk-symout
                                elif shn @ 0xff00 < if
                                    o @ 72 + @ shn @ 16 * + @
                                    dup 0 > if 1 - lk-os 72 + @ else drop 0 end
                                    with osx in
                                        osx @ if
                                            lk-strtab @ o @ s @ lk-sym-name buf-str s @ 4 + c@ s @ 5 + c@ osx @
                                            oi @ shn @ lk-sec-addr s @ 8 + @ + ty @ 6 == if lk-dtpoff end s @ 16 + @ lk-symout
                                        end
                                    end
                                end
                            end
                        end
                        k k @ 1 + !
                    end
                end
            end
            oi oi @ 1 + !
        end
    end
    # (hidden symbols and the link's are local in the output)
    0
    with g in
        while g @ lk-syms @ vec-n < do
            g @ lk-g
            with gs in
                gs @ 16 + @ dup 1 == swap 3 == or gs @ 56 + @ dup 1 == swap 2 == or and
                gs @ 16 + @ 4 == or if g @ 0 lk-gsymout end
            end
            g g @ 1 + !
        end
    end
    lk-nlocal lk-symtab @ vec-n !
    0
    with g in
        while g @ lk-syms @ vec-n < do
            g @ lk-g
            with gs in
                gs @ 16 + @ dup 1 == swap 3 == or gs @ 56 + @ dup 1 == swap 2 == or and
                gs @ 16 + @ 4 == or not if g @ -1 lk-gsymout end
            end
            g g @ 1 + !
        end
    end
end

#lk-dynsym-write [*] -> [*]
# .dynsym's entries, the hash table, .dynstr.
word lk-dynsym-write
    LK_DYNSYM lk-os 64 + @
    with d in
        0
        with i in
            while i @ lk-ndsym @ < do
                lk-dsyms @ i @ vec-at @
                dup lk-g d @ i @ 1 + 24 * +
                with g gs e in
                    e @ gs @ 144 + @ u32!
                    gs @ 16 + @
                    with st in
                        st @ 1 == st @ 3 == or st @ 4 == or g @ 4 lk-g? or if
                            e @ 4 + st @ 3 == if 0x11 elif st @ 4 == if 0x10 else gs @ 48 + @ end c!
                            e @ 5 + gs @ 56 + @ c!
                            e @ 6 + g @ lk-g-shndx u16!
                            e @ 8 + g @ lk-gvalue !
                            e @ 16 + gs @ 64 + @ !
                        else
                            e @ 4 + g @ 64 lk-g? if 0x10 else 0x20 end gs @ 48 + @ 15 band bor c!
                            g @ 8 lk-g? if e @ 8 + gs @ 80 + @ ! end
                        end
                    end
                end
                i i @ 1 + !
            end
        end
    end
    lk-hashst @ 2 band if lk-gnu-hash-write end
    lk-vers @ vec-n if lk-versions-write end
    lk-hashst @ 1 band if lk-sysv-hash-write end
    LK_DYNSTR lk-os 64 + @ lk-dynstr @ @ lk-dynstr @ vec-n memcpy 2drop
end

#lk-sysv-hash-write [*] -> [*]
# The SysV hash table (DT_HASH).
word lk-sysv-hash-write
    lk-ndsym @ 1 + dup lk-hash-buckets LK_HASH lk-os 64 + @
    with nc nb h in
        h @ nb @ u32! h @ 4 + nc @ u32!
        1
        with i in
            while i @ nc @ < do
                lk-dsyms @ i @ 1 - vec-at @ lk-g dup @ swap 8 + @ lk-elf-hash nb @ u%
                4 * h @ 8 + +
                with b in
                    h @ 8 + nb @ 4 * + i @ 4 * + b @ u32@ u32!
                    b @ i @ u32!
                end
                i i @ 1 + !
            end
        end
    end
end

#lk-gnu-hash [*, addr | n] -> [* | h]
# The GNU hash of the name (DT_GNU_HASH's).
word lk-gnu-hash
    with a n in
        5381 0
        with h i in
            while i @ n @ < do
                h h @ 33 * a @ i @ + c@ + 0xffffffff band !
                i i @ 1 + !
            end
            h @
        end
    end
end

#lk-ghashed? [* | g] -> [* | flag]
# The symbol is one DT_GNU_HASH finds: defined in the output, or a
# function whose address is its PLT entry.
word lk-ghashed?
    dup lk-g 16 + @
    with g st in
        st @ 1 == st @ 3 == or st @ 4 == or g @ 4 lk-g? or g @ 8 lk-g? or
    end
end

#lk-dsym-order [*] -> [*]
# .dynsym's order, as DT_GNU_HASH needs it: the symbols it does not find
# first, then the others by their hash's bucket; each symbol's index in
# .dynsym (+104), the hash table's size (lk-ngh hashed symbols, lk-gnb
# buckets, lk-gmw words of its Bloom filter, lk-gsh its shift).
word lk-dsym-order
    lk-ndsym @ 0 0
    with n nh i in
        while i @ n @ < do
            lk-dsyms @ i @ vec-at
            with r in
                r @ @ lk-ghashed? if
                    r @ 8 + r @ @ lk-g dup @ swap 8 + @ lk-gnu-hash !
                    nh nh @ 1 + !
                else
                    r @ 8 + -1 !
                end
            end
            i i @ 1 + !
        end
        lk-ngh nh @ !
        lk-gnb nh @ lk-hash-buckets !
        # (the Bloom filter: a word for each 64 symbols or so, a power of 2)
        6 while 1 over 3 - shl nh @ < do 1 + end
        dup lk-gsh swap ! 1 swap 6 - shl lk-gmw swap !
        n @ 16 * 16 max lk-z lk-gnb @ 1 + 8 * lk-z n @ nh @ -
        with tmp cnt nu in
            # (the buckets' starts, after the symbols not hashed)
            0
            with j in
                while j @ n @ < do
                    lk-dsyms @ j @ vec-at 8 + @
                    dup -1 != if lk-gnb @ u% 1 + 8 * cnt @ + 1 +! else drop end
                    j j @ 1 + !
                end
            end
            nu @ 0
            with acc b in
                while b @ lk-gnb @ < do
                    cnt @ b @ 1 + 8 * + @
                    cnt @ b @ 1 + 8 * + acc @ !
                    acc swap +!
                    b b @ 1 + !
                end
            end
            0 0
            with j u in
                while j @ n @ < do
                    lk-dsyms @ j @ vec-at
                    with r in
                        r @ 8 + @ -1 == if
                            u @
                            u u @ 1 + !
                        else
                            cnt @ r @ 8 + @ lk-gnb @ u% 1 + 8 * +
                            dup @ swap 1 +!
                        end
                        16 * tmp @ +
                        dup r @ @ ! 8 + r @ 8 + @ !
                    end
                    j j @ 1 + !
                end
            end
            lk-dsyms @ @ tmp @ n @ 16 * memcpy 2drop
            0
            with j in
                while j @ n @ < do
                    lk-dsyms @ j @ vec-at @ lk-g 104 + j @ 1 + !
                    j j @ 1 + !
                end
            end
            tmp @ hfree cnt @ hfree
        end
    end
end

#lk-gnu-hash-write [*] -> [*]
# The GNU hash table (DT_GNU_HASH): its header, Bloom filter, buckets and
# chains, for .dynsym's symbols from the first one it hashes.
word lk-gnu-hash-write
    LK_GNUHASH lk-os 64 + @ lk-gnb @ lk-gmw @ lk-ngh @ lk-ndsym @ 1 + lk-ngh @ -
    with h nb mw nh off in
        h @ nb @ u32! h @ 4 + off @ u32! h @ 8 + mw @ u32! h @ 12 + lk-gsh @ u32!
        h @ 16 + h @ 16 + mw @ 8 * + dup nb @ 4 * +
        with bl bk ch in
            0
            with i in
                while i @ nh @ < do
                    lk-dsyms @ off @ 1 - i @ + vec-at 8 + @
                    with hv in
                        bl @ hv @ 6 shr mw @ 1 - band 8 * +
                        dup @ 1 hv @ 63 band shl bor 1 hv @ lk-gsh @ shr 63 band shl bor !
                        hv @ nb @ u%
                        with b in
                            bk @ b @ 4 * + u32@ 0 == if bk @ b @ 4 * + off @ i @ + u32! end
                            i @ 1 + nh @ == if 1 else
                                lk-dsyms @ off @ i @ + vec-at 8 + @ nb @ u% b @ !=
                            end
                            hv @ 1 bnot band bor
                            ch @ i @ 4 * + swap u32!
                        end
                    end
                    i i @ 1 + !
                end
            end
        end
    end
end

#lk-so-version [*, si | k] -> [*, addr | n]
# The version the shared library gives its dynamic symbol k (its
# .gnu.version's, named in .gnu.version_d): 0 0 for none (or the base
# version).
word lk-so-version
    with si k in
        si @ lk-so
        with s in
            s @ 56 + @ 0 == s @ 88 + @ 0 == or if 0 0 ret end
            s @ 56 + @ k @ 2 * + u16@ 0x7fff band
            with v in
                v @ 2 < if 0 0 ret end
                s @ 88 + @ 0
                with d j in
                    while j @ s @ 96 + @ < do
                        d @ 4 + u16@ v @ == if
                            d @ 2 + u16@ 1 band if 0 0 ret end
                            s @ 48 + @ d @ d @ 12 + u32@ + u32@ + dup strlen ret
                        end
                        d @ 16 + u32@ 0 == if 0 0 ret end
                        d d @ d @ 16 + u32@ + !
                        j j @ 1 + !
                    end
                end
            end
        end
        0 0
    end
end

#lk-versions [*] -> [*]
# Each symbol of .dynsym bound to a versioned library's symbol given the
# version (+176: lk-vers's record's index + 2; 1 for the others): the
# records (40 bytes: the library, the name and its length, the index,
# the name in .dynstr), one for each library and version; lk-nverneed
# the libraries.
word lk-versions
    0
    with i in
        while i @ lk-ndsym @ < do
            lk-dsyms @ i @ vec-at @ lk-g
            with gs in
                gs @ 176 + 1 !
                gs @ 16 + @ 2 == if
                    gs @ 24 + @ dup lk-so 80 + @ 0 >= if gs @ 112 + @ lk-so-version else drop 0 0 end
                    with va vn in
                        vn @ if gs @ 176 + gs @ 24 + @ va @ vn @ lk-ver-index ! end
                    end
                end
            end
            i i @ 1 + !
        end
    end
    lk-nverneed 0 !
    0
    with si in
        while si @ lk-sos @ vec-n < do
            0
            with j in
                while j @ lk-vers @ vec-n < do
                    lk-vers @ j @ vec-at @ si @ == if lk-nverneed 1 +! break end
                    j j @ 1 + !
                end
            end
            si si @ 1 + !
        end
    end
end

#lk-ver-index [*, si, addr | n] -> [* | ndx]
# The version index of the library's version of the name: its lk-vers
# record's, made when there is none.
word lk-ver-index
    with si a n in
        0
        with j in
            while j @ lk-vers @ vec-n < do
                lk-vers @ j @ vec-at
                with r in
                    r @ @ si @ == r @ 8 + @ r @ 16 + @ a @ n @ streq and if r @ 24 + @ ret end
                end
                j j @ 1 + !
            end
        end
        lk-vers @ vec-add lk-vers @ swap vec-at
        with r in
            r @ si @ ! r @ 8 + a @ ! r @ 16 + n @ !
            r @ 24 + lk-vers @ vec-n 1 + !
            r @ 32 + lk-dynstr @ a @ n @ buf-str !
            r @ 24 + @
        end
    end
end

#lk-versions-write [*] -> [*]
# .gnu.version (each .dynsym symbol's version index) and .gnu.version_r
# (for each library, its versions the output needs).
word lk-versions-write
    LK_VERSYM lk-os 64 + @
    with vs in
        0
        with i in
            while i @ lk-ndsym @ < do
                vs @ i @ 1 + 2 * + lk-dsyms @ i @ vec-at @ lk-g 176 + @ u16!
                i i @ 1 + !
            end
        end
    end
    LK_VERNEED lk-os 64 + @ 0 0
    with p left si in
        lk-nverneed @ left swap !
        while si @ lk-sos @ vec-n < do
            0
            with cnt in
                0
                with j in
                    while j @ lk-vers @ vec-n < do
                        lk-vers @ j @ vec-at @ si @ == if cnt 1 +! end
                        j j @ 1 + !
                    end
                end
                cnt @ if
                    p @ 1 u16! p @ 2 + cnt @ u16! p @ 4 + si @ lk-so 80 + @ u32! p @ 8 + 16 u32!
                    left left @ 1 - !
                    p @ 12 + left @ if cnt @ 1 + 16 * else 0 end u32!
                    p p @ 16 + !
                    0
                    with j in
                        while j @ lk-vers @ vec-n < do
                            lk-vers @ j @ vec-at
                            with r in
                                r @ @ si @ == if
                                    cnt cnt @ 1 - !
                                    p @ r @ 8 + @ r @ 16 + @ lk-elf-hash u32!
                                    p @ 6 + r @ 24 + @ u16! p @ 8 + r @ 32 + @ u32!
                                    p @ 12 + cnt @ if 16 else 0 end u32!
                                    p p @ 16 + !
                                end
                            end
                            j j @ 1 + !
                        end
                    end
                end
            end
            si si @ 1 + !
        end
    end
end

#lk-plt-write [*] -> [*]
# The PLT (its first entry calls the dynamic loader; each other one jumps
# through its .got.plt slot, at first to its own push), .got.plt, and
# .rela.plt's JUMP_SLOT relocations.
word lk-plt-write
    LK_PLT lk-os dup 48 + @ swap 64 + @ LK_GOTPLT lk-os dup 48 + @ swap 64 + @ LK_RELAPLT lk-os 64 + @
    with pv pd gv gd rp in
        gd @ LK_DYNAMIC lk-os 48 + @ !
        lk-nplt @ 0 == if ret end
        pd @ 0x35ff u16! pd @ 2 + gv @ 8 + pv @ 6 + - u32!
        pd @ 6 + 0x25ff u16! pd @ 8 + gv @ 16 + pv @ 12 + - u32!
        pd @ 12 + 0x00401f0f u32!
        0
        with g in
            while g @ lk-syms @ vec-n < do
                g @ 1 lk-g? if
                    g @ lk-g dup 88 + @ swap 120 + @ 1 -
                    with i js in
                        pv @ i @ 1 + 16 * + pd @ i @ 1 + 16 * +
                        with e ed in
                            ed @ 0x25ff u16!
                            js @ 0 < if
                                ed @ 2 + g @ lk-g 96 + @ 1 - 8 * LK_GOT lk-os 48 + @ + e @ 6 + - u32!
                                ed @ 6 + "660f1f4400000f1f4000" lk-hex
                            else
                                gv @ js @ 3 + 8 * +
                                with slot in
                                    ed @ 2 + slot @ e @ 6 + - u32!
                                    ed @ 6 + 0x68 c! ed @ 7 + js @ u32!
                                    ed @ 11 + 0xe9 c! ed @ 12 + pv @ e @ 16 + - u32!
                                    gd @ js @ 3 + 8 * + e @ 6 + !
                                    rp @ js @ 24 * +
                                    dup slot @ ! dup 8 + g @ lk-g 104 + @ 32 shl 7 bor ! 16 + 0 !
                                end
                            end
                        end
                    end
                end
                g g @ 1 + !
            end
        end
    end
end

#lk-hex [*, dst, addr | n] -> [*]
# The bytes the hexadecimal text spells written at dst.
word lk-hex
    with d a n in
        0
        with i in
            while i @ 1 + n @ < do
                a @ i @ + c@ lk-hexdig 4 shl a @ i @ + 1 + c@ lk-hexdig bor
                d @ i @ 2 / + swap c!
                i i @ 2 + !
            end
        end
    end
end

#lk-hexdig [* | c] -> [* | x]
# A hexadecimal digit's value.
word lk-hexdig
    dup '9' <= if '0' - ret end
    dup 'F' <= if 'A' - 10 + ret end
    'a' - 10 +
end

#lk-start-obj [*] -> [*]
# --libc's start, as the C library's crt1 starts a program: _start calls
# __libc_start_main(main, argc, argv, 0, 0, the loader's finalizer, the
# stack's end), an object of the link's own.
word lk-start-obj
    712 lk-z lk-hold
    with b in
        b @ "7f454c46020101" lk-hex
        b @ 16 + 1 u16! b @ 18 + 62 u16! b @ 20 + 1 u32!
        b @ 40 + 328 ! b @ 52 + 64 u16! b @ 58 + 64 u16! b @ 60 + 6 u16! b @ 62 + 5 u16!
        b @ 64 + "31ed4989d15e4889e24883e4f0505445 31c031c9488d3d00000000ff1500000000f4" lk-hex-ws
        # (the relocations: main's address, __libc_start_main's GOT entry)
        b @ 104 + 23 ! b @ 112 + 2 32 shl 2 bor ! b @ 120 + -4 !
        b @ 128 + 29 ! b @ 136 + 3 32 shl 41 bor ! b @ 144 + -4 !
        # (the symbols: _start, main, __libc_start_main)
        b @ 176 + 1 u32! b @ 180 + 0x12 c! b @ 182 + 1 u16! b @ 192 + 34 !
        b @ 200 + 8 u32! b @ 204 + 0x10 c!
        b @ 224 + 13 u32! b @ 228 + 0x12 c!
        b @ 249 + "_start" memcpy 2drop
        b @ 256 + "main" memcpy 2drop
        b @ 261 + "__libc_start_main" memcpy 2drop
        b @ 280 + ".text" memcpy 2drop
        b @ 286 + ".rela.text" memcpy 2drop
        b @ 297 + ".symtab" memcpy 2drop
        b @ 305 + ".strtab" memcpy 2drop
        b @ 313 + ".shstrtab" memcpy 2drop
        b @ 392 +
        with s in
            s @ 1 u32! s @ 4 + 1 u32! s @ 8 + 6 ! s @ 24 + 64 ! s @ 32 + 34 ! s @ 48 + 16 !
            s @ 64 + 7 u32! s @ 68 + 4 u32! s @ 72 + 0x40 ! s @ 88 + 104 ! s @ 96 + 48 !
            s @ 104 + 3 u32! s @ 108 + 1 u32! s @ 112 + 8 ! s @ 120 + 24 !
            s @ 128 + 18 u32! s @ 132 + 2 u32! s @ 152 + 152 ! s @ 160 + 96 !
            s @ 168 + 4 u32! s @ 172 + 1 u32! s @ 176 + 8 ! s @ 184 + 24 !
            s @ 192 + 26 u32! s @ 196 + 3 u32! s @ 216 + 248 ! s @ 224 + 31 ! s @ 240 + 1 !
            s @ 256 + 34 u32! s @ 260 + 3 u32! s @ 280 + 279 ! s @ 288 + 44 ! s @ 304 + 1 !
        end
        b @ 712 "<l2s's start>" lk-cstring lk-add-obj
    end
end

#lk-hex-ws [*, dst, addr | n] -> [*]
# lk-hex, the blanks in the text skipped.
word lk-hex-ws
    with d a n in
        n @ lk-z
        0 0
        with t i m in
            while i @ n @ < do
                a @ i @ + c@ 32 != if t @ m @ + a @ i @ + c@ c! m m @ 1 + ! end
                i i @ 1 + !
            end
            d @ t @ m @ lk-hex
            t @ hfree
        end
    end
end

# ---- The unwinder's table ---------------------------------------------------------------
#
# .eh_frame_hdr (PT_GNU_EH_FRAME), which the C++ runtime finds a
# function's unwind information with: where .eh_frame is, and the
# addresses of its FDEs sorted by the functions' (8 bytes each: both from
# .eh_frame_hdr).  lk-ehv has the objects' .eh_frame sections in their
# order (24 bytes each: +0 the bytes in the object, +8 where it is in the
# output's, +16 its size).

#lk-eh-prepare [*] -> [*]
# .eh_frame's end (a zero length) and .eh_frame_hdr's size, room for
# every FDE.
word lk-eh-prepare
    LK_EHFRAME lk-os 40 + @ 0 == if ret end
    LK_EHFRAME lk-os 40 + dup @ 4 lk-al 4 + !
    0 0
    with nf i in
        while i @ lk-ehv @ vec-n < do
            lk-ehv @ i @ vec-at dup @ dup rot 16 + @ +
            with p e in
                while p @ 8 + e @ <= if p @ u32@ else 0 end do
                    p @ 4 + u32@ if nf nf @ 1 + ! end
                    p p @ dup u32@ + 4 + !
                end
            end
            i i @ 1 + !
        end
        LK_EHHDR lk-os 40 + nf @ 8 * 12 + !
    end
end

#lk-leb-skip [* | p] -> [* | p']
# The address after the LEB128 number.
word lk-leb-skip while dup c@ 128 band do 1 + end 1 + end

#lk-eh-size [* | enc] -> [* | bytes]
# How many bytes a DW_EH_PE_* encoding's value has (0: not a fixed size).
word lk-eh-size
    dup 0x50 == if drop 0 ret end
    7 band
    dup 0 == over 4 == or if drop 8 ret end
    dup 3 == if drop 4 ret end
    2 == if 2 else 0 end
end

#lk-eh-enc [* | cie] -> [* | enc]
# How the CIE's FDEs have their function's address (DW_EH_PE_*); -1 when
# it cannot be told.
word lk-eh-enc
    dup 8 + c@ swap 9 + dup dup strlen + 1 +
    with ver aug p in
        ver @ 1 != ver @ 3 != and if -1 ret end
        aug @ c@ 0 == if 0 ret end
        aug @ c@ 'z' != if -1 ret end
        p p @ lk-leb-skip lk-leb-skip !
        p ver @ 1 == if p @ 1 + else p @ lk-leb-skip end !
        p p @ lk-leb-skip !
        while aug aug @ 1 + ! aug @ c@ do
            aug @ c@ 'R' == if p @ c@ ret end
            aug @ c@ 'L' == if p p @ 1 + !
            elif aug @ c@ 'P' == if
                p @ c@ lk-eh-size dup 0 == if drop -1 ret end
                p @ + 1 + p swap !
            elif aug @ c@ 'S' != aug @ c@ 'B' != and if -1 ret end
        end
        0
    end
end

#lk-sift [*, a, i | n] -> [*]
# The heap's number i moved down to its place among the n.
word lk-sift
    with a i n in
        while i @ 2 * 1 + n @ < do
            i @ 2 * 1 +
            with c in
                c @ 1 + n @ < if
                    a @ c @ 1 + 8 * + @ a @ c @ 8 * + @ > if c c @ 1 + ! end
                end
                a @ i @ 8 * + a @ c @ 8 * +
                with x y in
                    x @ @ y @ @ >= if ret end
                    x @ @ y @ @ x @ swap ! y @ swap !
                end
                i c @ !
            end
        end
    end
end

#lk-sort [*, a | n] -> [*]
# The n numbers sorted (a heap sort).
word lk-sort
    dup 2 /
    with a n i in
        while i @ 0 > do i i @ 1 - ! a @ i @ n @ lk-sift end
        while n @ 1 > do
            n n @ 1 - !
            a @ @ a @ n @ 8 * + @ a @ swap ! a @ n @ 8 * + swap !
            a @ 0 n @ lk-sift
        end
    end
end

#lk-eh-fde [*, p | va] -> [*, entry | what]
# The FDE at p (at the address va in the output): 1 and its entry (its
# function's address in the high half, both from .eh_frame_hdr), 0 when
# its function is not in the output, -1 when it cannot be read.
word lk-eh-fde
    over 4 + dup u32@ - lk-eh-enc
    with p va enc in
        enc @ 0x70 band 0 != enc @ 0x70 band 0x10 != and enc @ 128 band or
        enc @ lk-eh-size 4 < or if 0 -1 ret end
        enc @ lk-eh-size 8 == if p @ 16 + @ p @ 8 + @
        else p @ 12 + u32@ p @ 8 + u32@ enc @ 8 band if 32 shl 32 sar end end
        enc @ 0x70 band if va @ 8 + + end
        LK_TEXT lk-os dup 48 + @ swap 40 + @ over +
        with len pc t te in
            len @ 0 == pc @ t @ < or pc @ te @ >= or if 0 0 ret end
            LK_EHHDR lk-os 48 + @
            pc @ over - 32 shl va @ rot - 0xffffffff band bor 1
        end
    end
end

#lk-eh-write [*] -> [*]
# .eh_frame_hdr written, .eh_frame's bytes in place and relocated: its
# table, or without one (the unwinder reads .eh_frame then) when an FDE
# cannot be read.  A gap between two objects' sections, which would end
# them there, is made the last record's before it.
word lk-eh-write
    LK_EHHDR lk-os 40 + @ 0 == if ret end
    LK_EHHDR lk-os dup 64 + @ swap 48 + @ LK_EHFRAME lk-os dup 64 + @ swap 48 + @
    with hd ha ed ea in
        0 0 0 0 0
        with n bad last pend i in
            while i @ lk-ehv @ vec-n < do
                lk-ehv @ i @ vec-at 8 + dup @ dup rot 8 + @ +
                with o e in
                    last @ if last @ dup u32@ o @ pend @ - + u32! end
                    last 0 !
                    while o @ 8 + e @ <= if ed @ o @ + u32@ else 0 end do
                        ed @ o @ +
                        with p in
                            p @ u32@ 0xffffffff == if bad 1 ! o e @ ! last 0 !
                            else
                                p @ 4 + u32@ if
                                    p @ ea @ o @ + lk-eh-fde
                                    dup 1 == if drop hd @ 12 + n @ 8 * + swap ! n n @ 1 + !
                                    else 0 < if bad 1 ! end drop end
                                end
                                last p @ !
                                o o @ p @ u32@ + 4 + !
                            end
                        end
                    end
                    o @ e @ != if last 0 ! end
                    pend e @ !
                end
                i i @ 1 + !
            end
            last @ if last @ dup u32@ LK_EHFRAME lk-os 40 + @ 4 - pend @ - + u32! end
            hd @ 1 c! hd @ 1 + 0x1b c!
            hd @ 4 + ea @ ha @ 4 + - u32!
            bad @ if
                hd @ 2 + 0xffff u16!
                hd @ 8 + LK_EHHDR lk-os 40 + @ 8 - memzero
                LK_EHHDR lk-os 40 + 8 !
                ret
            end
            hd @ 2 + 0x3b03 u16!
            hd @ 8 + n @ u32!
            LK_EHHDR lk-os 40 + n @ 8 * 12 + !
            hd @ 12 + n @ lk-sort
            0
            with j in
                while j @ n @ < do
                    hd @ 12 + j @ 8 * + dup @ dup 32 shr swap 32 shl bor !
                    j j @ 1 + !
                end
            end
        end
    end
end

# ---- The output file --------------------------------------------------------------------

#lk-ph [*, p, type, flags, off, vaddr, filesz, memsz | align] -> [* | p']
# A program header written: the address after it.
word lk-ph
    with p ty fl off va fs ms al in
        p @ ty @ u32! p @ 4 + fl @ u32! p @ 8 + off @ ! p @ 16 + va @ ! p @ 24 + va @ !
        p @ 32 + fs @ ! p @ 40 + ms @ ! p @ 48 + al @ !
        p @ 56 +
    end
end

#lk-range-end [*, from, to | mem] -> [* | end]
# The end of the output sections from to to - 1: in the file (the
# largest offset plus size; NOBITS ones not), or in memory (mem).
word lk-range-end
    with a b mem in
        0 a @
        with e k in
            while k @ b @ < do
                k @ lk-os
                with os in
                    mem @ if
                        os @ 48 + @ os @ 40 + @ + e @ max e swap !
                    else
                        os @ 16 + @ 8 != if os @ 56 + @ os @ 40 + @ + e @ max e swap ! end
                    end
                end
                k k @ 1 + !
            end
            e @
        end
    end
end

#lk-phdrs [* | buf] -> [*]
# The program headers.
word lk-phdrs
    64 + lk-base @ lk-nph @ 56 *
    with p base phs in
        lk-dyn @ lk-kind @ 0 == and if
            p p @ 6 4 64 base @ 64 + phs @ phs @ 8 lk-ph !
            LK_INTERP lk-os
            with os in p p @ 3 4 os @ 56 + @ os @ 48 + @ os @ 40 + @ dup 1 lk-ph ! end
        end
        lk-strip @ 2 == if
            0 LK_RW 0 lk-range-end
            with e in p p @ 1 5 0 base @ e @ e @ 0x1000 lk-ph ! end
        else
            0 LK_PLT 0 lk-range-end 64 phs @ + max
            with e in p p @ 1 4 0 base @ e @ e @ 0x1000 lk-ph ! end
            LK_PLT LK_RW lk-seg-has? if
                LK_PLT lk-os 56 + @ LK_PLT LK_RW 0 lk-range-end
                with s e in p p @ 1 5 s @ base @ s @ + e @ s @ - dup 0x1000 lk-ph ! end
            end
        end
        LK_RW LK_NOS lk-seg-has? if
            LK_RW lk-os 56 + @ LK_RW LK_BSS 0 lk-range-end LK_RW LK_NOS 1 lk-range-end
            with s e me in
                e @ s @ max e swap !
                p p @ 1 6 s @ base @ lk-vdelta @ + s @ + e @ s @ - me @ base @ lk-vdelta @ + s @ + - 0x1000 lk-ph !
            end
        end
        lk-dyn @ if
            LK_DYNAMIC lk-os
            with os in p p @ 2 6 os @ 56 + @ os @ 48 + @ os @ 40 + @ dup 8 lk-ph ! end
        end
        LK_TDATA LK_TBSS 1 + lk-seg-has? if
            LK_TDATA lk-os LK_TBSS lk-os
            with td tb in
                p p @ 7 4 td @ 40 + @ if td @ else tb @ end 56 + @ lk-tlsb @ td @ 40 + @
                lk-tls-end lk-tlsb @ - td @ 32 + @ lk-ph !
            end
        end
        LK_EHHDR LK_EHFRAME lk-seg-has? if
            LK_EHHDR lk-os
            with os in p p @ 0x6474e550 4 os @ 56 + @ os @ 48 + @ os @ 40 + @ dup 4 lk-ph ! end
        end
        p p @ 0x6474e551 6 0 0 0 0 16 lk-ph !
        lk-relro-on? if
            LK_RW lk-os
            with os in
                lk-relro-end @ os @ 48 + @ -
                with sz in p p @ 0x6474e552 4 os @ 56 + @ os @ 48 + @ sz @ sz @ 1 lk-ph ! end
            end
        end
    end
end

#lk-shdr-out [*, at, name, type, flags, addr, off, size, link, info, align | entsize] -> [*]
# A section header written.
word lk-shdr-out
    with at nm ty fl ad off sz ln inf al es in
        at @ nm @ u32! at @ 4 + ty @ u32! at @ 8 + fl @ ! at @ 16 + ad @ ! at @ 24 + off @ !
        at @ 32 + sz @ ! at @ 40 + ln @ u32! at @ 44 + inf @ u32! at @ 48 + al @ ! at @ 56 + es @ !
    end
end

#lk-write-file [*, cpath, addr, n | mode] -> [* | ok]
# The bytes written to the file (made again: a running program's file is
# left to it), with the mode.
word lk-write-file
    with p a n md in
        p @ 1 87 syscall drop
        p @ 0x241 md @ syscall.open
        dup 0 < if drop 0 ret end
        with fd in
            0
            with i in
                while i @ n @ < do
                    fd @ a @ i @ + n @ i @ - syscall.write
                    dup 0 <= if drop fd @ syscall.close drop 0 ret end
                    i swap +!
                end
            end
            fd @ syscall.close drop
        end
        1
    end
end

#lk-emit [*] -> [*]
# The output written: the sections' bytes (the objects', the relocations
# applied, the synthesized ones), the symbol tables, the headers.
word lk-emit
    lk-gaddrs
    # (the section headers' indices: the sections with bytes or room)
    1
    with ix in
        0
        with k in
            while k @ lk-osec @ vec-n < do
                k @ lk-os
                with os in
                    os @ 40 + @ 0 > if os @ 72 + ix @ ! ix ix @ 1 + ! end
                end
                k k @ 1 + !
            end
        end
        lk-strip @ not if lk-build-symtab end
        lk-shstr @ 1 buf-zeros drop
        0
        with k in
            while k @ lk-osec @ vec-n < do
                k @ lk-os
                with os in
                    os @ 72 + @ if os @ 104 + lk-shstr @ os @ @ os @ 8 + @ buf-str ! end
                end
                k k @ 1 + !
            end
        end
        lk-shstr @ ".symtab" buf-str lk-shstr @ ".strtab" buf-str lk-shstr @ ".shstrtab" buf-str
        lk-ehsz @ 8 lk-al
        with nsym nstr nsh symoff in
            symoff @ lk-strip @ if 0 else lk-symtab @ vec-n 24 * end +
            dup lk-strtab @ vec-n lk-strip @ if drop 0 end +
            dup lk-shstr @ vec-n + 8 lk-al
            lk-strip @ if ix @ 1 + else ix @ 3 + end
            with stroff shoff2 shoff shnum in
                shoff @ shnum @ 64 * +
                dup lk-z
                with total buf in
                    # (each section's bytes, in the file's)
                    0
                    with k in
                        while k @ lk-osec @ vec-n < do
                            k @ lk-os
                            with os in
                                os @ 16 + @ 8 != if os @ 64 + buf @ os @ 56 + @ + ! end
                            end
                            k k @ 1 + !
                        end
                    end
                    lk-copy-inputs
                    2 lk-relocs
                    2 lk-got-pass
                    2 lk-copy-pass
                    lk-eh-write
                    lk-rela @ vec-n lk-nrela @ != if "internal error: the dynamic relocations miscounted" lk-error end
                    LK_RELADYN lk-os 64 + @ lk-rela @ @ lk-rela @ vec-n 24 * memcpy 2drop
                    lk-dyn @ if
                        lk-kind @ 0 == if LK_INTERP lk-os 64 + @ lk-interp @ dup strlen memcpy 2drop end
                        lk-dynsym-write
                        lk-ndtag 0 ! 1 lk-dynamic
                    end
                    LK_GOTPLT lk-os 40 + @ lk-nplt @ or if lk-plt-write end
                    lk-strip @ not if
                        buf @ symoff @ + lk-symtab @ @ lk-symtab @ vec-n 24 * memcpy 2drop
                        buf @ stroff @ + lk-strtab @ @ lk-strtab @ vec-n memcpy 2drop
                    end
                    buf @ shoff2 @ + lk-shstr @ @ lk-shstr @ vec-n memcpy 2drop
                    # (the ELF header)
                    buf @ "7f454c46020101" lk-hex
                    buf @ 16 + lk-pic? if 3 else 2 end u16!
                    buf @ 18 + 62 u16! buf @ 20 + 1 u32!
                    buf @ 24 + lk-entry !
                    buf @ 32 + 64 ! buf @ 40 + shoff @ !
                    buf @ 52 + 64 u16! buf @ 54 + 56 u16! buf @ 56 + lk-nph @ u16!
                    buf @ 58 + 64 u16! buf @ 60 + shnum @ u16! buf @ 62 + shnum @ 1 - u16!
                    buf @ lk-phdrs
                    # (the section headers)
                    0
                    with k in
                        while k @ lk-osec @ vec-n < do
                            k @ lk-os
                            with os in
                                os @ 72 + @ if
                                    buf @ shoff @ + os @ 72 + @ 64 * +
                                    os @ 104 + @ os @ 16 + @ os @ 24 + @
                                    os @ 24 + @ 2 band if os @ 48 + @ else 0 end
                                    os @ 56 + @ os @ 40 + @
                                    k @ lk-shlink k @ lk-shinfo
                                    os @ 32 + @ os @ 96 + @ lk-shdr-out
                                end
                            end
                            k k @ 1 + !
                        end
                    end
                    lk-strip @ not if
                        buf @ shoff @ + ix @ 64 * + nsym @ 2 0 0 symoff @ lk-symtab @ vec-n 24 *
                        ix @ 1 + lk-nlocal @ 8 24 lk-shdr-out
                        buf @ shoff @ + ix @ 1 + 64 * + nstr @ 3 0 0 stroff @ lk-strtab @ vec-n 0 0 1 0 lk-shdr-out
                    end
                    buf @ shoff @ + shnum @ 1 - 64 * + nsh @ 3 0 0 shoff2 @ lk-shstr @ vec-n 0 0 1 0 lk-shdr-out
                    lk-bad? not if
                        lk-out @ buf @ total @ 0x1ed lk-write-file not if
                            msg-error "cannot write " msg lk-out @ lk-cstring-n msg msg-out
                        end
                    end
                    buf @ hfree
                end
            end
        end
    end
end

#lk-entry [*] -> [* | addr]
# Where the program starts: _start, else the code's start (none in a
# shared library).
word lk-entry
    lk-kind @ 1 == if 0 ret end
    "_start" lk-gfind
    dup 0 >= if lk-g dup 16 + @ 1 == if 80 + @ ret end end
    drop LK_TEXT lk-os 48 + @
end

#lk-shlink [* | k] -> [* | link]
# The output section's sh_link.
word lk-shlink
    dup LK_HASH == over LK_GNUHASH == or over LK_VERSYM == or over LK_RELADYN == or over LK_RELAPLT == or
    if drop LK_DYNSYM lk-os 72 + @ ret end
    dup LK_DYNSYM == over LK_DYNAMIC == or swap LK_VERNEED == or if LK_DYNSTR lk-os 72 + @ ret end
    0
end

#lk-shinfo [* | k] -> [* | info]
# The output section's sh_info.
word lk-shinfo
    dup LK_DYNSYM == if drop 1 ret end
    dup LK_VERNEED == if drop lk-nverneed @ ret end
    LK_RELAPLT == if LK_GOTPLT lk-os 72 + @ ret end
    0
end

#lk-copy-inputs [*] -> [*]
# The objects' sections' bytes copied to their places.
word lk-copy-inputs
    0
    with oi in
        while oi @ lk-objs @ vec-n < do
            oi @ lk-obj
            with o in
                1
                with k in
                    while k @ o @ 32 + @ < do
                        o @ 72 + @ k @ 16 * +
                        with e in
                            e @ @ 0 > if
                                o @ k @ lk-shdr
                                with sh in
                                    sh @ 4 + u32@ 8 != if
                                        e @ @ 1 - lk-os 64 + @ e @ 8 + @ +
                                        o @ @ sh @ 24 + @ + sh @ 32 + @ memcpy 2drop
                                    end
                                end
                            end
                        end
                        k k @ 1 + !
                    end
                end
            end
            oi oi @ 1 + !
        end
    end
end

# ---- The link ---------------------------------------------------------------------------

#lk-split [*, addr | n] -> [* | v]
# The arguments as sh splits them (blanks between them; '...' quoted, \
# quoting the next character): a vector of texts (address, length).
word lk-split
    with a n in
        16 vec-new 1 vec-new 0 0 0
        with v t i q has in
            while i @ n @ <= do
                i @ n @ == if 32 else a @ i @ + c@ end
                with c in
                    q @ if
                        c @ '\'' == if q 0 ! else t @ c @ lk-byte end
                    elif c @ '\'' == if q 1 ! has 1 !
                    elif c @ '\\' == i @ 1 + n @ < and if i i @ 1 + ! t @ a @ i @ + c@ lk-byte has 1 !
                    elif c @ 32 == c @ 9 == or c @ 10 == or if
                        has @ if
                            v @ vec-add v @ swap vec-at
                            dup t @ @ t @ vec-n lk-cstring ! 8 + t @ vec-n !
                            t @ 8 + 0 ! has 0 !
                        end
                    else
                        t @ c @ lk-byte has 1 !
                    end
                end
                i i @ 1 + !
            end
            t @ vec-drop
            v @
        end
    end
end

#lk-byte [*, v | c] -> [*]
# A byte appended to the byte vector.
word lk-byte
    with v c in
        v @ 1 buf-zeros v @ swap buf-ptr c @ c!
    end
end

#lk-opt-value [*, v, i, addr, n | plen] -> [*, addr, n | i']
# An ld option's value: what follows its plen characters (after an = when
# there is one), else the next item (i' its index).
word lk-opt-value
    with v i a n pl in
        n @ pl @ > if
            a @ pl @ + c@ '=' == if a @ pl @ + 1 + n @ pl @ - 1 - i @ ret end
            a @ pl @ + n @ pl @ - i @ ret
        end
        i @ 1 + v @ vec-n < if
            v @ i @ 1 + vec-at dup @ swap 8 + @ i @ 1 + ret
        end
        "" i @
    end
end

#lk-rpath-add [*, addr | n] -> [*]
# A directory added to DT_RUNPATH.
word lk-rpath-add
    with a n in
        lk-rpath @ 0 == if a @ n @ lk-cstring lk-rpath swap ! ret end
        lk-rpath @ lk-cstring-n
        with ra rn in
            rn @ n @ + 2 + lk-z lk-hold
            dup ra @ rn @ memcpy 2drop
            dup rn @ + ':' c!
            dup rn @ + 1 + a @ n @ memcpy 2drop
            lk-rpath swap !
        end
    end
end

#lk-wl [*, addr | n] -> [*]
# -Wl's options (separated by commas), those the own linker knows.
word lk-wl
    with a n in
        a @ n @ lk-commas 0
        with v i in
            while i @ v @ vec-n < lk-bad? not and do
                v @ i @ vec-at dup @ swap 8 + @
                with oa on in
                    oa @ on @ "-rpath-link" lk-starts? oa @ on @ "--rpath-link" lk-starts? or if
                        v @ i @ oa @ on @ 99 lk-opt-value i swap ! 2drop
                    elif oa @ on @ "-rpath" lk-starts? oa @ on @ "--rpath" lk-starts? or oa @ on @ "-R" streq or if
                        v @ i @ oa @ on @ oa @ c@ '-' == oa @ 1 + c@ '-' == and if 7 elif oa @ 1 + c@ 'R' == if 2 else 6 end
                        lk-opt-value i swap ! lk-rpath-add
                    elif oa @ on @ "-soname" lk-starts? oa @ on @ "--soname" lk-starts? or oa @ on @ "-h" streq or if
                        v @ i @ oa @ on @ oa @ 1 + c@ 'h' == if 2 elif oa @ 1 + c@ '-' == if 8 else 7 end
                        lk-opt-value i swap ! lk-cstring lk-soname swap !
                    elif oa @ on @ "-dynamic-linker" lk-starts? oa @ on @ "--dynamic-linker" lk-starts? or if
                        v @ i @ oa @ on @ oa @ 1 + c@ '-' == if 16 else 15 end
                        lk-opt-value i swap ! lk-cstring lk-interp swap !
                    elif oa @ on @ "-z" lk-starts? if
                        v @ i @ oa @ on @ 2 lk-opt-value i swap ! lk-zopt
                    elif oa @ on @ "--export-dynamic" streq oa @ on @ "-E" streq or if lk-expall 1 !
                    elif oa @ on @ "--as-needed" streq if lk-asneeded 1 !
                    elif oa @ on @ "--no-as-needed" streq if lk-asneeded 0 !
                    elif oa @ on @ "-l" streq oa @ on @ "-L" streq or if
                        i @ 1 + v @ vec-n < if
                            i i @ 1 + !
                            oa @ 1 + c@ 'l' == if v @ i @ vec-at dup @ swap 8 + @ 0 lk-lib end
                        end
                    elif oa @ on @ "-l" lk-starts? if oa @ 2 + on @ 2 - 0 lk-lib
                    elif oa @ on @ "-L" lk-starts? if
                    elif oa @ on @ "--no-undefined" streq if lk-nodefs 1 !
                    elif oa @ on @ "--hash-style=" lk-starts? if oa @ 13 + on @ 13 - lk-hash-style
                    elif oa @ on @ "--disable-new-dtags" streq if lk-oldtags 1 !
                    elif oa @ on @ "--enable-new-dtags" streq if lk-oldtags 0 !
                    elif oa @ on @ "-Bstatic" streq oa @ on @ "-static" streq or oa @ on @ "-dn" streq or
                    oa @ on @ "-non_shared" streq or if lk-bstatic 1 !
                    elif oa @ on @ "-Bdynamic" streq oa @ on @ "-dy" streq or oa @ on @ "-call_shared" streq or if lk-bstatic 0 !
                    elif oa @ on @ lk-wl-ignored? if
                    else
                        lk-msg @ 8 + 0 ! "the ld option " msg oa @ on @ msg
                        lk-msg @ @ lk-msg @ vec-n lk-unsupported lk-msg @ 8 + 0 !
                    end
                end
                i i @ 1 + !
            end
            v @ vec-drop
        end
    end
end

#lk-wl-dirs [*, addr | n] -> [*]
# -Wl's -L directories (-LDIR, or -L and the next part) added to where -l
# looks.
word lk-wl-dirs
    lk-commas
    with v in
        0
        with i in
            while i @ v @ vec-n < do
                v @ i @ vec-at dup @ swap 8 + @
                with a n in
                    a @ n @ "-L" lk-starts? if
                        n @ 2 > if a @ 2 + n @ 2 - lk-add-dirs
                        elif i @ 1 + v @ vec-n < if i i @ 1 + ! v @ i @ vec-at dup @ swap 8 + @ lk-add-dirs end
                    end
                end
                i i @ 1 + !
            end
        end
        v @ vec-drop
    end
end

#lk-wl-ignored? [*, addr | n] -> [* | flag]
# An ld option that changes nothing the own linker writes (the archives
# are searched as one group whatever the groups).
word lk-wl-ignored?
    with a n in
        a @ n @ "-O1" streq a @ n @ "-O2" streq or a @ n @ "--eh-frame-hdr" streq or
        a @ n @ "--build-id" lk-starts? or a @ n @ "--no-as-needed" streq or
        a @ n @ "--gc-sections" streq or a @ n @ "--no-gc-sections" streq or
        a @ n @ "--start-group" streq or a @ n @ "--end-group" streq or a @ n @ "-(" streq or a @ n @ "-)" streq or
        a @ n @ "--allow-shlib-undefined" streq or a @ n @ "--no-allow-shlib-undefined" streq or
    end
end

#lk-hash-style [*, addr | n] -> [*]
# --hash-style's value: sysv (DT_HASH), gnu (DT_GNU_HASH) or both.
word lk-hash-style
    with a n in
        a @ n @ "sysv" streq if lk-hashst 1 ! ret end
        a @ n @ "gnu" streq if lk-hashst 2 ! ret end
        a @ n @ "both" streq if lk-hashst 3 ! ret end
        "the ld option --hash-style=" a @ n @ lk-unsupported-s
    end
end

#lk-zopt [*, addr | n] -> [*]
# A -z keyword.
word lk-zopt
    with a n in
        a @ n @ "now" streq if lk-bindnow 1 ! ret end
        a @ n @ "lazy" streq if lk-bindnow 0 ! ret end
        a @ n @ "relro" streq if lk-relro 1 ! ret end
        a @ n @ "text" streq if lk-ztext 1 ! ret end
        a @ n @ "notext" streq if lk-ztext -1 ! ret end
        a @ n @ "norelro" streq if lk-relro 0 ! ret end
        a @ n @ "defs" streq if lk-nodefs 1 ! ret end
        a @ n @ "undefs" streq if lk-nodefs 0 ! ret end
        a @ n @ "nodelete" streq if lk-f1x dup @ 8 bor ! ret end
        a @ n @ "origin" streq if lk-fx dup @ 1 bor ! lk-f1x dup @ 0x80 bor ! ret end
        a @ n @ "noexecstack" streq
        a @ n @ "separate-code" streq or a @ n @ "noseparate-code" streq or if ret end
        lk-msg @ 8 + 0 ! "the ld option -z " msg a @ n @ msg
        lk-msg @ @ lk-msg @ vec-n lk-unsupported lk-msg @ 8 + 0 !
    end
end

#lk-commas [*, addr | n] -> [* | v]
# The text's parts between commas (a vector of texts).
word lk-commas
    with a n in
        16 vec-new 0
        with v i in
            while i @ n @ <= do
                i @
                with b in
                    while i @ n @ < if a @ i @ + c@ ',' != else 0 end do i i @ 1 + ! end
                    v @ vec-add v @ swap vec-at dup a @ b @ + ! 8 + i @ b @ - !
                    i i @ 1 + !
                end
            end
            v @
        end
    end
end

#lk-args [*, addr | n] -> [*]
# The link's arguments: -L's directories (wherever they are), then the
# inputs in their order (paths, -l, -Wl's options).
word lk-args
    lk-split
    with v in
        0
        with i in
            while i @ v @ vec-n < do
                v @ i @ vec-at dup @ swap 8 + @
                with a n in
                    a @ n @ "-L" lk-starts? if a @ 2 + n @ 2 - lk-add-dirs end
                    a @ n @ "-Wl," lk-starts? if a @ 4 + n @ 4 - lk-wl-dirs end
                end
                i i @ 1 + !
            end
        end
        lk-default-dirs lk-add-dirs
        0
        with i in
            while i @ v @ vec-n < lk-bad? not and do
                v @ i @ vec-at dup @ swap 8 + @
                with a n in
                    a @ n @ "-L" lk-starts? if
                    elif a @ n @ "-l" lk-starts? if a @ 2 + n @ 2 - 0 lk-lib
                    elif a @ n @ "-Wl," lk-starts? if a @ 4 + n @ 4 - lk-wl
                    else a @ n @ lk-cstring a @ n @ 0 lk-input end
                end
                i i @ 1 + !
            end
        end
        v @ vec-drop
    end
end

#lk-init [*] -> [*]
# The link's state, empty (lk-kind, lk-pie, lk-strip, lk-libc and lk-out
# are the caller's).
word lk-init
    lk-why @ if lk-why @ hfree end
    lk-why 0 !
    8 vec-new lk-keep swap !
    128 vec-new lk-objs swap ! 128 vec-new lk-sos swap ! 192 vec-new lk-syms swap !
    64 vec-new lk-ars swap ! 16 vec-new lk-ldirs swap ! 16 vec-new lk-maps swap !
    24 vec-new lk-gotv swap ! 24 vec-new lk-rela swap ! 16 vec-new lk-dsyms swap !
    24 vec-new lk-ehv swap ! 40 vec-new lk-nsecs swap !
    1 vec-new lk-msg swap ! 1 vec-new lk-dynstr swap ! 24 vec-new lk-symtab swap !
    1 vec-new lk-strtab swap ! 1 vec-new lk-shstr swap !
    1024 smap_new_borrowed lk-smap swap ! 4096 smap_new_borrowed lk-sodefs swap !
    1024 smap_new_borrowed lk-soundefs swap ! 64 smap_new_borrowed lk-groups swap !
    40 vec-new lk-vers swap !
    256 lk-z lk-rc swap !
    lk-osec-init
    lk-err 0 ! lk-unsup 0 ! lk-nplt 0 ! lk-njs 0 ! lk-nrela 0 ! lk-ndsym 0 ! lk-dyn 0 ! lk-nneed 0 !
    lk-rpath 0 ! lk-soname 0 ! lk-bindnow 0 ! lk-expall 0 ! lk-asneeded 0 ! lk-gotplt-g 0 !
    lk-tlsb 0 ! lk-tlsoff 0 ! lk-skip -1 ! lk-ldgot 0 ! lk-stls 0 ! lk-textrel 0 ! lk-relro 1 !
    lk-hashst 3 ! lk-nodefs 0 ! lk-relro-end 0 ! lk-vdelta 0 ! lk-ztext 0 ! lk-nverneed 0 ! lk-nvn 0 !
    lk-fx 0 ! lk-f1x 0 ! lk-oldtags 0 ! lk-bstatic 0 !
    lk-interp "/lib64/ld-linux-x86-64.so.2" lk-cstring !
end

#lk-done [*] -> [*]
# The link's memory let go of (lk-why kept for the caller).
word lk-done
    lk-why @ if
        lk-why @ lk-cstring-n
        with wa wn in wn @ 1 + halloc dup wa @ wn @ 1 + memcpy 2drop lk-why swap ! end
    end
    0
    with i in
        while i @ lk-maps @ vec-n < do
            lk-maps @ i @ vec-at dup @ swap 8 + @ munmap drop
            i i @ 1 + !
        end
    end
    0
    with i in
        while i @ lk-ars @ vec-n < do
            lk-ars @ i @ vec-at 48 + @ vec-drop
            i i @ 1 + !
        end
    end
    0
    with i in
        while i @ lk-keep @ vec-n < do
            lk-keep @ i @ vec-at @ hfree
            i i @ 1 + !
        end
    end
    lk-keep @ vec-drop lk-objs @ vec-drop lk-sos @ vec-drop lk-syms @ vec-drop
    lk-ars @ vec-drop lk-ldirs @ vec-drop lk-maps @ vec-drop lk-gotv @ vec-drop
    lk-rela @ vec-drop lk-dsyms @ vec-drop lk-ehv @ vec-drop lk-nsecs @ vec-drop lk-msg @ vec-drop lk-dynstr @ vec-drop
    lk-symtab @ vec-drop lk-strtab @ vec-drop lk-shstr @ vec-drop lk-osec @ vec-drop lk-vers @ vec-drop
    lk-smap @ smap_free lk-sodefs @ smap_free lk-soundefs @ smap_free lk-groups @ smap_free
    lk-rc @ hfree
end

#elf-link [*, addr | n] -> [* | status]
# The own linker: the arguments (as ld's: objects, archives, shared
# libraries, linker scripts, -l, -L, -Wl) linked into lk-out, an
# executable (lk-kind 0; lk-pie, a position-independent one; lk-libc,
# started by the C library) or a shared library (lk-kind 1), lk-strip 1
# without its symbols, 2 the headers in the code's segment too.  0 when
# it is written, 1 after an error (said), 2 when the own linker cannot
# link it (lk-why says why).
word elf-link
    with a n in
        lk-init
        # (--libc: as the C compiler links, a library needed only when used)
        lk-cc? if lk-start-obj lk-asneeded 1 ! end
        a @ n @ lk-args
        lk-bad? not if lk-pull end
        lk-bad? not if lk-bind-syms end
        lk-bad? not if lk-map-secs end
        lk-bad? not if 0 lk-relocs end
        lk-bad? not lk-textrel @ and lk-ztext @ 0 >= and if
            lk-msg @ 8 + 0 ! "[warn] link: creating DT_TEXTREL in a " msg
            lk-kind @ 1 == if "shared object" else "PIE" end msg msg-out
        end
        lk-bad? not if lk-prepare end
        lk-bad? not if lk-layout lk-emit end
        lk-unsup @ if 2 elif lk-err @ if 1 else 0 end
        lk-done
    end
end

# ---- Archives -----------------------------------------------------------------------------

#lk-ar-hdr [*, v, name, nn, mode, mn | size] -> [*]
# An ar member's header: the name, the date, owner and group 0, the mode,
# the size.
word lk-ar-hdr
    with v a n m mn sz in
        v @ 60 buf-zeros v @ swap buf-ptr
        with h in
            h @ 60 32 memset_bytes
            h @ a @ n @ memcpy 2drop
            h @ 16 + '0' c! h @ 28 + '0' c! h @ 34 + '0' c!
            h @ 40 + m @ mn @ memcpy 2drop
            lk-msg @ 8 + 0 ! sz @ msg-dec
            h @ 48 + lk-msg @ @ lk-msg @ vec-n memcpy 2drop
            lk-msg @ 8 + 0 !
            h @ 58 + '`' c! h @ 59 + 10 c!
        end
    end
end

#elf-ar [*, obj | out] -> [* | status]
# --artifact static: the object (a C string's path) in an ar archive at
# out, with the index of the symbols it defines (as ar rcs writes it, its
# dates and owners 0).  0, or 1 after an error (said).
word elf-ar
    with op out in
        lk-init
        op @ lk-map
        with a n in
            a @ n @ 1 lk-elf? not if op @ "not an x86-64 ELF object" lk-bad-input lk-done 1 ret end
            a @ n @ op @ lk-add-obj
            0 lk-obj
            with o in
                # (the names it defines)
                16 vec-new 0 0
                with names nb k in
                    k o @ 88 + @ !
                    while k @ o @ 48 + @ < do
                        o @ k @ lk-sym
                        with s in
                            s @ 6 + u16@ 0 != s @ 4 + c@ 4 shr dup 1 == swap 2 == or and if
                                names @ vec-add names @ swap vec-at
                                o @ s @ lk-sym-name
                                with ya yn in
                                    dup ya @ ! 8 + yn @ ! nb nb @ yn @ + 1 + !
                                end
                            end
                        end
                        k k @ 1 + !
                    end
                    # (the member's name: the object's file name)
                    op @ lk-cstring-n
                    with pa pn in
                        pn @
                        with b in
                            while b @ 0 > if pa @ b @ 1 - + c@ '/' != else 0 end do b b @ 1 - ! end
                            pa @ b @ + pn @ b @ -
                        end
                    end
                    1 vec-new
                    names @ vec-n
                    with ma mn v cnt in
                        4 cnt @ 4 * + nb @ + dup 1 band +
                        mn @ 15 > if mn @ 2 + dup 1 band + else 0 end
                        with isz lsz in
                            8 60 + isz @ + lsz @ if 60 lsz @ + + end
                            with moff in
                                v @ "!<arch>\n" buf-put drop
                                v @ "/" "0" isz @ lk-ar-hdr
                                v @ 4 buf-zeros v @ swap buf-ptr cnt @ be32!
                                0
                                with j in
                                    while j @ cnt @ < do
                                        v @ 4 buf-zeros v @ swap buf-ptr moff @ be32!
                                        j j @ 1 + !
                                    end
                                end
                                0
                                with j in
                                    while j @ cnt @ < do
                                        names @ j @ vec-at v @ over @ rot 8 + @ buf-str drop
                                        j j @ 1 + !
                                    end
                                end
                                nb @ 1 band if v @ 1 buf-zeros drop end
                                lsz @ if
                                    v @ "//" "0" lsz @ lk-ar-hdr
                                    v @ ma @ mn @ buf-put drop v @ "/\n" buf-put drop
                                    mn @ 1 band if v @ "\n" buf-put drop end
                                    v @ "/0" "644" n @ lk-ar-hdr
                                else
                                    mn @ 1 + lk-z
                                    dup ma @ mn @ memcpy 2drop dup mn @ + '/' c!
                                    dup v @ swap mn @ 1 + "644" n @ lk-ar-hdr
                                    hfree
                                end
                                v @ a @ n @ buf-put drop
                                n @ 1 band if v @ "\n" buf-put drop end
                                out @ v @ @ v @ vec-n 0x1a4 lk-write-file
                                not if msg-error "cannot write " msg out @ lk-cstring-n msg msg-out end
                            end
                        end
                        v @ vec-drop
                    end
                    names @ vec-drop
                end
            end
        end
        lk-err @ if 1 else 0 end
        lk-done
    end
end

# ---- l2s's link step ----------------------------------------------------------------------

#lk-option [*, addr | n] -> [*]
# --linker's value: own, ld or cc.
word lk-option
    with a n in
        a @ n @ "own" streq if lk-mode 1 ! ret end
        a @ n @ "ld" streq if lk-mode 2 ! ret end
        a @ n @ "cc" streq if lk-mode 3 ! ret end
        2 "[error] argument --linker: invalid choice: '" write-all 2 a @ n @ write-all
        2 "' (choose from 'own', 'ld', 'cc')\n" write-all
        2 exit
    end
end

#lk-choice [*] -> [* | k]
# The linker: --linker's (1 own, 2 ld, 3 cc), else L2_LINKER's, else 0:
# the own one, and ld or cc for what it cannot link.
word lk-choice
    lk-mode @ if lk-mode @ ret end
    "L2_LINKER" oa-getenv
    dup 0 == if drop 0 ret end
    dup c@ 0 == if drop 0 ret end
    dup dup strlen
    with v a n in
        a @ n @ "own" streq if 1 ret end
        a @ n @ "ld" streq if 2 ret end
        a @ n @ "cc" streq if 3 ret end
        2 "[error] unknown linker '" write-all 2 a @ n @ write-all
        2 "' in L2_LINKER (own, ld or cc)\n" write-all
        1 exit
    end
end

#lk-tools [*] -> [*]
# The tools the link runs on PATH (l2c's report of the one missing): ld,
# cc and ar for --linker ld, cc and ar for --linker cc, none for the own
# linker.
word lk-tools
    lk-choice
    with m in
        m @ 2 == if
            art-kind @ 2 == if "ar" tool-check end
            art-kind @ 1 == art-kind @ 0 == opt-libc @ not and or if "ld" tool-check end
            art-kind @ 0 == opt-libc @ and if "cc" tool-check end
        end
        m @ 3 == if
            art-kind @ 2 == if "ar" tool-check end
            art-kind @ 2 < if "cc" tool-check end
        end
    end
end

#lk-tb-inputs [* | obj] -> [*]
# The link's inputs on ct-tb, as ld or cc takes them: the object, l2s's
# library for eval, the command line's -l, -L, -Wl and files, libc and
# libm for C functions (a library's before the command line's).
word lk-tb-inputs
    dup strlen tb-quoted
    art-kind @ 1 == if
        uses-eval? if tb-eval-lib end
        uses-c? if " -lc -lm" tb-append end
        tb-link-args
        ret
    end
    uses-eval? if tb-eval-lib end
    tb-link-args
    opt-libc @ if " -lm -lc" tb-append ret end
    uses-c? if " -lc -lm" tb-append end
end

#lk-cc-link [* | obj] -> [*]
# --linker cc: the C compiler links the program (without the C library's
# start unless --libc) or the shared library.
word lk-cc-link
    with op in
        ct-tb-n @
        with s in
            "rm -f" tb-append out-path @ dup strlen tb-quoted " && cc -Wl,-z,noexecstack" tb-append
            art-kind @ 1 == if " -shared" tb-append end
            opt-libc @ not if " -nostartfiles" tb-append end
            art-kind @ 0 == if opt-pie @ if " -pie" else " -no-pie" end tb-append end
            opt-strip @ if " -s" tb-append end
            opt-strip @ 2 == if " -Wl,-z,noseparate-code" tb-append end
            " -o" tb-append out-path @ dup strlen tb-quoted
            op @ lk-tb-inputs
            " >&2" tb-append
            ct-tb s @ + ct-tb-n @ s @ - sh-run
            ct-tb-n s @ !
            0 != if 2 "[error] command failed\n" write-all 1 exit end
        end
    end
end

#lk-tb-wl [*, addr | n] -> [*]
# A -Wl,OPTIONS argument of the command line on ct-tb, for the link: as
# it is for the own linker (lk-tbmode 1) and cc, its options (split at
# its commas) for ld itself (lk-tbmode 2, or 0 when ld links it).
word lk-tb-wl
    lk-tbmode @ 1 == if tb-quoted ret end
    lk-tbmode @ 0 == if
        lk-choice 3 == art-kind @ 0 == opt-libc @ and or if tb-quoted ret end
    end
    with a n in
        a @ 4 + n @ 4 - lk-commas
        with v in
            0
            with i in
                while i @ v @ vec-n < do
                    v @ i @ vec-at dup @ swap 8 + @ tb-quoted
                    i i @ 1 + !
                end
            end
            v @ vec-drop
        end
    end
end

#lk-why-line [*, addr | n] -> [*]
# "linker own: " and why the own linker cannot link the output, then the
# text, on ct-tb.
word lk-why-line
    "linker own: " tb-append lk-why @ dup strlen tb-append tb-append
end

#lk-link [* | obj] -> [* | flag]
# The link of the object (TEMP/STEM.o) into the output, by the linker
# lk-choice names: 0 when it is done, 1 when ld, cc or ar do it as
# before (--linker ld, an object to copy, or what the own linker cannot
# link: said with -v, or an error with --linker own).
word lk-link
    with op in
        art-kind @ 3 >= if 1 ret end
        lk-choice
        with m in
            m @ 2 == if 1 ret end
            vb-t0 now-ns !
            m @ 3 == if
                art-kind @ 2 == if 1 ret end
                op @ lk-cc-link 0 ret
            end
            art-kind @ 2 == if
                op @ out-path @ elf-ar if 1 exit end
                0 ret
            end
            lk-kind art-kind @ ! lk-pie opt-pie @ ! lk-strip opt-strip @ !
            lk-libc opt-libc @ ! lk-out out-path @ !
            ct-tb-n @
            with s in
                lk-tbmode 1 ! op @ lk-tb-inputs lk-tbmode 0 !
                ct-tb s @ + ct-tb-n @ s @ - elf-link
                ct-tb-n s @ !
            end
            dup 0 == if drop 0 ret end
            1 == if 1 exit end
            ct-tb-n @
            with s in
                m @ 1 == if
                    "[error] " tb-append "\n" lk-why-line
                    2 ct-tb s @ + ct-tb-n @ s @ - write-all
                    1 exit
                end
                opt-libc @ art-kind @ 0 == and if "cc" else "ld" end
                with ta tn in
                    ta @ tn @ tool-on-path? not if
                        "[error] " tb-append "; " lk-why-line ta @ tn @ tb-append
                        ", which would link it instead, is not on PATH\n" tb-append
                        2 ct-tb s @ + ct-tb-n @ s @ - write-all
                        1 exit
                    end
                    opt-verbose @ 1 >= if
                        "[v1] " tb-append "; using " lk-why-line ta @ tn @ tb-append "\n" tb-append
                        2 ct-tb s @ + ct-tb-n @ s @ - write-all
                    end
                end
                ct-tb-n s @ !
            end
            1
        end
    end
end

#lk-oh-text [*] -> [*, addr | n]
# --help --linker's text (oh-texts' form).
word lk-oh-text
    "~~~ --linker\n--linker {own,ld,cc}\nWhat links the program or the library: own, the compiler's own linker (the\ndefault), which writes executables, PIEs, shared libraries and the archives\nof --artifact static itself, dynamically linked to the shared libraries\ngiven (-l, files, libc for C functions); ld, ld (cc with --libc, ar for an\narchive); cc, the C compiler (ar for an archive).  What the own linker\ncannot link (an ld option it does not know, a thin archive, a linker\nscript command beyond libc.so's) goes to ld or cc, unless own was asked\nfor.  L2_LINKER sets the default.\nexamples:\n  %c app.sl --linker ld\n  L2_LINKER=own %c lib.sl --artifact shared\n"
end

#oh-texts-all [*] -> [*, addr | n]
# The options' --help texts: oh-texts' and --linker's.
word oh-texts-all
    oh-texts lk-oh-text
    with a n b m in
        n @ m @ + halloc
        dup a @ n @ memcpy 2drop
        dup n @ + b @ m @ memcpy 2drop
        n @ m @ +
    end
end

#lk-ct-link [*] -> [* | done]
# The program --ct-run-main and --leak-check run (1 asm-tmp, linked from
# the object beside it, as ld links it: the command line's -l libraries,
# archives and objects, libc and libm) linked by the own linker: 1, the
# object removed; 0 with --linker ld or cc.  What the own linker cannot
# link goes to ld, unless --linker own was asked for.
word lk-ct-link
    lk-choice dup 2 >= if drop 0 ret end
    1 asm-tmp
    with m pa pn in
        pn @ 3 + halloc
        with ob in
            ob @ pa @ pn @ memcpy 2drop
            ob @ pn @ + ".o" memcpy 2drop ob @ pn @ + 2 + 0 c!
            lk-kind 0 ! lk-pie 0 ! lk-strip 0 ! lk-libc 0 ! lk-out pa @ !
            ct-tb-n @
            with s in
                ob @ dup strlen tb-quoted lk-tbmode 1 ! tb-link-args lk-tbmode 0 ! " -lc -lm" tb-append
                ct-tb s @ + ct-tb-n @ s @ - elf-link
                ct-tb-n s @ !
            end
            dup 2 == m @ 0 == and "ld" tool-on-path? and if
                drop
                ct-tb-n @
                with s in
                    "ld -z noexecstack --eh-frame-hdr -o '" tb-append pa @ pn @ tb-append "' '" tb-append ob @ dup strlen tb-append
                    "'" tb-append lk-tbmode 2 ! tb-link-args lk-tbmode 0 ! " -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm >&2" tb-append
                    ct-tb s @ + ct-tb-n @ s @ - sh-run
                    ct-tb-n s @ !
                end
                0 != if 1 else 0 end
            end
            ob @ 1 87 syscall drop
            ob @ hfree
            dup 2 == if
                drop
                ct-tb-n @
                with s in
                    "the program to run cannot be built (" tb-append ")" lk-why-line
                    ct-tb s @ + ct-tb-n @ s @ - l2s-die
                end
            end
            if "the program to run cannot be built (the own linker)" l2s-die end
        end
    end
    1
end
