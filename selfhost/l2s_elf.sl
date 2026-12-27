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

# The linker's variables.
global lk-objs
global lk-sos
global lk-syms
global lk-smap
global lk-kind
global lk-pie
global lk-strip
global lk-dyn
global lk-base
global lk-osec
global lk-err
global lk-why
global lk-ldirs
global lk-rpath
global lk-soname
global lk-nplt
global lk-ngot
global lk-nrela
global lk-ndsym
global lk-dynstr
global lk-rela
global lk-dsyms
global lk-maps
global lk-sodefs
global lk-soundefs
global lk-libc
global lk-out
global lk-bindnow
global lk-expall
global lk-groups
global lk-ars
global lk-asneeded
global lk-interp
global lk-msg
global lk-keep
global lk-gotv
global lk-mode
global lk-unsup
global lk-nlocal
global lk-ndtag
global lk-copysz
global lk-syn
global lk-nph
global lk-symtab
global lk-strtab
global lk-shstr
global lk-rplt
global lk-ehsz
global lk-gotplt-g
global lk-nneed
global lk-sonoff
global lk-rpoff
global lk-njs
global lk-tlsb
global lk-tlsoff
global lk-skip
global lk-ldgot
global lk-stls
global lk-textrel
global lk-relro
global lk-hashst
global lk-nodefs
global lk-relro-end
global lk-vdelta
global lk-ztext
global lk-nverneed
global lk-vers
global lk-nvn
global lk-ngh
global lk-gnb
global lk-gmw
global lk-gsh
global lk-tbmode
global lk-fx
global lk-f1x
global lk-oldtags
global lk-bstatic
global lk-ehv
global lk-nsecs
global lk-buildid            # 1: the output gets a build id

# ---- Records -------------------------------------------------------------------

# A vector: a record's address holds until the next vec-add.
struct LkVec
    field data ptr
    field n int
    field room int
    field rsize int         # a record's size
end

# A symbol's GOT entries for thread-local variables, + 1 (0 until one
# needs one).
struct LkTls
    field ie int            # its offset from the thread pointer (lk-got-cell's kind 1)
    field gd int            # its module and offset (2)
    field desc int          # its descriptor (5)
end

# An input object (lk-objs).
struct LkObj
    field data ptr
    field len int
    field name ptr          # a C string
    field shdrs ElfShdr*
    field nshdr int
    field syms ElfSym*
    field nsym int
    field symstr ptr        # the symbols' names
    field shstr ptr         # the sections' names
    field places LkPlace*   # where each section goes
    field globals ptr       # each symbol's global (-1: a local one)
    field first int         # the first global symbol
    field got ptr           # each local symbol's GOT entry + 1 (0 until one needs one)
    field tlsgot LkTls*     # and its TLS ones
end

# Where an object's section goes.
struct LkPlace
    field osec int          # the output section + 1 (0: none)
    field off int           # the offset in it
end

# A global symbol (lk-syms).
struct LkSym
    field name ptr
    field name_len int
    field state int         # 0 undefined, 1 defined by an object, 2 by a
                            # shared library, 3 common, 4 defined by the link
    field from int          # the object or library
    field shndx int         # its section in the object
    field value int         # its value there (a common's: its offset in .bss)
    field info int          # its st_info
    field vis int           # its visibility
    field size int
    field flags int         # 1 PLT, 2 GOT, 4 a copy relocation, 8 the PLT
                            # entry is its address, 16 in .dynsym, 32 referred
                            # to, 64 referred to not weakly, 128 an alias of
                            # the one copied
    field addr int
    field plt int           # its PLT entry
    field got int           # its GOT entry + 1
    field dynsym int        # its index in .dynsym
    field soindex int       # its index in the library's symbols
    field slot int          # its .got.plt slot + 1 (0: bound at once); of an
                            # undefined one, an object that refers to it + 1
    field copy int          # where in .bss its copy is
    field alias int         # the symbol whose copy it shares
    field dynname int       # its name in .dynstr
    field tls LkTls
    field version int       # its version's index (1: none)
end

# A shared library (lk-sos).
struct LkSo
    field data ptr
    field len int
    field name ptr          # its DT_NEEDED name
    field name_len int
    field syms ElfSym*      # the dynamic symbols
    field nsym int
    field symstr ptr        # their names
    field versions ptr      # their versions (0: none)
    field asneeded int      # needed only when used
    field used int
    field needed int        # its name in .dynstr (-1: not needed)
    field verdefs ptr       # the versions it defines (ElfVerdef; 0: none)
    field nverdef int
end

# A version a shared library defines, in the file.
struct ElfVerdef
    field version u16
    field flags u16         # 1 the library's own
    field index u16
    field cnt u16
    field hash u32
    field aux u32           # where its name is, from here
    field next u32          # where the next one is, from here (0: the last)
end

# A library whose versions the output needs, and one of them, in the file.
struct ElfVerneed
    field version u16
    field cnt u16
    field file u32          # the library's name
    field aux u32           # where the versions are, from here
    field next u32          # where the next library is (0: the last)
end

struct ElfVernaux
    field hash u32
    field flags u16
    field other u16         # its index
    field name u32
    field next u32          # where the next version is (0: the last)
end

# An archive (lk-ars).
struct LkAr
    field data ptr
    field len int
    field name ptr          # a C string
    field nsym int          # the symbols its index has
    field offsets ptr       # their members' offsets
    field names ptr         # their names
    field loaded LkVec*     # the offsets of the members loaded
end

# An output section (lk-osec).
struct LkOsec
    field name ptr
    field name_len int
    field type int
    field flags int
    field align int
    field size int
    field addr int
    field offset int        # in the file
    field data ptr
    field index int         # among the section headers (0: not written)
    field link int          # sh_link (an output section)
    field info int
    field entsize int
    field shname int        # its name in .shstrtab
end

# A text in a vector (lk-tok, lk-ldirs, lk-maps, the arguments).
struct LkText
    field a ptr
    field n int
end

# The objects' sections of one name, kept together (lk-nsecs).
struct LkNsec
    field name ptr
    field name_len int
    field osec int          # the output section + 1
    field start int         # in it
    field stop int
end

# A symbol of .dynsym (lk-dsyms).
struct LkDsym
    field g int
    field hash int          # DT_GNU_HASH's (-1: not hashed)
end

# A GOT entry (lk-gotv).
struct LkGot
    field g int             # its symbol; of a local one the object
    field si int            # and the symbol in it (-1: a global one)
    field kind int          # lk-got-cell's; 3: the second of two
end

# A version of a library's that is needed (lk-vers).
struct LkVer
    field so int
    field name ptr
    field name_len int
    field index int
    field dynname int       # its name in .dynstr
end

# An object's .eh_frame (lk-ehv).
struct LkEh
    field data ptr
    field off int           # where it is in the output's
    field size int
end

# An archive member's header (each field text).
struct ArHdr
    field name u8 16
    field date u8 12
    field uid u8 6
    field gid u8 6
    field mode u8 8
    field len u8 10
    field magic u8 2
end

# The object lk-start-obj makes, as in a file.
struct LkStart
    field hdr ElfHdr
    field code u8 40        # .text
    field rela ElfRela 2    # .rela.text
    field sym ElfSym 4      # .symtab (the first one null)
    field str u8 31         # .strtab
    field shstr u8 49       # .shstrtab
    field sh ElfShdr 6      # (the first one null)
end

# The relocation being linked.
global rc.oi            # its object
global rc.t             # its section
global rc.si            # its symbol
global rc.g             # the symbol's global (-1: a local one)
global rc.ty            # its type
global rc.off           # its offset
global rc.add           # its addend
global rc.wr            # its section is writable
global rc.x             # is code
global rc.sz            # the section's size
global rc.data          # the section's bytes in the object
global rc.mode          # the pass: 0 scan, 1 count, 2 apply
global rc.P             # its address in the output
global rc.ptr           # the address of its bytes
global rc.S             # the symbol's address
global rc.abs           # that is not an address the load moves
global rc.size          # the symbol's size

# ---- Small tools -------------------------------------------------------------

#lk-z [* | n:int] -> [* | addr:ptr]
# A zeroed block of n bytes (halloc's).
word lk-z
    dup halloc dup rot memzero
end

#lk-al [*, x:int | a] -> [* | y]
# x rounded up to a multiple of a (a power of 2; 0 and 1 leave it).
word lk-al
    dup 2 < if drop ret end
    1 - dup rot + swap bnot band
end

#lk-hold [* | addr:ptr] -> [* | addr:ptr]
# The block freed when the link ends.
word lk-hold
    lk-keep @ vec-add lk-keep @ swap vec-at over !
end

#lk-cstring [*, addr:ptr | n:int] -> [* | cstr:ptr]
# A copy with a NUL after it, freed when the link ends.
word lk-cstring
    let a n in
        n 1 + lk-z lk-hold
        dup a n memcpy 2drop
    end
end

#vec-new [* | rs:int] -> [* | v:LkVec]
# An empty vector of records of rs bytes.
word vec-new
    let rs in
        32 halloc
        dup rs 16 * lk-z !
        dup 0 LkVec.n!
        dup 16 LkVec.room!
        dup rs LkVec.rsize!
    end
end

#vec-grow [* | v:LkVec] -> [*]
# Twice the room.
word vec-grow
    let v:LkVec in
        v.room@ 2 * v.rsize@ * lk-z
        dup v.data@ v.n@ v.rsize@ * memcpy 2drop
        v.data@ hfree
        v.data!
        v.room@ 2 * v.room!
    end
end

#vec-add [* | v:LkVec] -> [* | i:int]
# A zeroed record added at the end: its index.
word vec-add
    let v:LkVec in
        v.n@ v.room@ >= if v vec-grow end
        v.n@
        v.n@ 1 + v.n!
    end
end

#vec-at [*, v:LkVec | i:int] -> [* | addr:ptr]
# The record's address.
word vec-at over LkVec.rsize@ * swap LkVec.data@ + end

#vec-n [* | v:LkVec] -> [* | n:int]
# How many records.
word vec-n LkVec.n@ end

#vec-empty [* | v:LkVec] -> [*]
# Its records dropped.
word vec-empty 0 LkVec.n! end

#vec-drop [* | v:LkVec] -> [*]
# The vector's memory freed (0: nothing).
word vec-drop
    dup 0 == if drop ret end
    dup LkVec.data@ hfree hfree
end

#buf-put [*, v:LkVec, addr:ptr | n:int] -> [* | off:int]
# The bytes appended to the byte vector: where they start.
word buf-put
    let v:LkVec a n in
        while v.n@ n + v.room@ > do v vec-grow end
        v.n@
        dup v.data@ + a n memcpy 2drop
        v.n@ n + v.n!
    end
end

#buf-zeros [*, v:LkVec | n:int] -> [* | off:int]
# n zero bytes appended: where they start.
word buf-zeros
    let v:LkVec n in
        while v.n@ n + v.room@ > do v vec-grow end
        v.n@
        v.n@ n + v.n!
    end
end

#buf-str [*, v:LkVec, addr:ptr | n:int] -> [* | off:int]
# The text and a NUL appended: where it starts.
word buf-str
    let v a n in
        v a n buf-put
        v 1 buf-zeros drop
    end
end

#buf-ptr [*, v:LkVec | off:int] -> [* | addr:ptr]
# The address of the byte at off.
word buf-ptr swap LkVec.data@ + end

# ---- Messages ------------------------------------------------------------------

#msg [*, addr:ptr | n:int] -> [*]
# Text added to the message being made.
word msg lk-msg @ -rot buf-put drop end

#msg-dec [* | x:int] -> [*]
# A number added to the message, in decimal.
word msg-dec
    dup 0 < if "-" msg neg end
    32 lk-z
    let x b in
        31
        let i in
            begin
                i 1 - i!
                b i + x 10 u% '0' + c!
                x 10 u/ x!
                x 0 == if break end
            again
            b i + 31 i - msg
        end
        b hfree
    end
end

#msg-out [*] -> [*]
# The message and a newline on stderr; a new message starts.
word msg-out
    "\n" msg
    2 lk-msg @ @ lk-msg @ vec-n write-all
    lk-msg @ vec-empty
end

#msg-error [*] -> [*]
# "[error] link: " starts a message of an error, which fails the link.
word msg-error
    lk-msg @ vec-empty
    "[error] link: " msg
    1 lk-err+!
end

#lk-error [*, addr:ptr | n:int] -> [*]
# An error of the link, said.
word lk-error msg-error msg msg-out end

#lk-unsupported [*, addr:ptr | n:int] -> [*]
# What the own linker cannot link: the reason kept (lk-why), the link
# stopped; ld or cc may link it instead.
word lk-unsupported
    lk-unsup @ if 2drop ret end
    lk-cstring lk-why!
    1 lk-unsup!
end

#lk-unsupported-n [*, addr:ptr, n:int | x:int] -> [*]
# lk-unsupported with a number after the text.
word lk-unsupported-n
    lk-msg @ vec-empty
    -rot msg msg-dec
    lk-msg @ @ lk-msg @ vec-n lk-unsupported
    lk-msg @ vec-empty
end

#lk-unsupported-s [*, addr:ptr, n:int, name:ptr | name-n:int] -> [*]
# lk-unsupported with a name after the text.
word lk-unsupported-s
    lk-msg @ vec-empty
    2swap msg msg
    lk-msg @ @ lk-msg @ vec-n lk-unsupported
    lk-msg @ vec-empty
end

#lk-cc? [*] -> [* | flag:flag]
# The C compiler links the program when the own linker cannot (--libc),
# with libraries and directories of its own (libgcc's, libstdc++'s).
word lk-cc? lk-libc @ lk-kind @ 0 == and end

#lk-bad? [*] -> [* | flag:flag]
# The link has failed or stopped.
word lk-bad? lk-err @ 0 != lk-unsup @ or end

# ---- Files -----------------------------------------------------------------------

#lk-map [* | cpath:ptr] -> [*, addr:ptr | n:int]
# The file mapped read-only (unmapped when the link ends); 0 0 when it
# cannot be read or is empty.
word lk-map
    0 0 syscall.open
    dup 0 < if drop 0 0 ret end
    let fd in
        fd 0 2 syscall.lseek
        let n in
            n 0 <= if fd syscall.close drop 0 0 ret end
            0 n 1 2 fd 0 mmap
            fd syscall.close drop
            dup 0 < if drop 0 0 ret end
            lk-maps @ vec-add lk-maps @ swap vec-at as LkText
            2dup swap LkText.a! n LkText.n!
            n
        end
    end
end

#lk-there? [* | cpath:ptr] -> [* | flag:flag]
# The file exists.
word lk-there? 0 syscall.access 0 == end

#lk-path [*, dir:ptr, dn:int, name:ptr | nn:int] -> [* | cpath:ptr]
# dir/name, a C string freed when the link ends.
word lk-path
    let d dn a n in
        dn n + 2 + lk-z lk-hold
        dup d dn memcpy 2drop
        dup dn + '/' c!
        dup dn + 1 + a n memcpy 2drop
    end
end

#lk-cstring-n [* | cstr:ptr] -> [*, addr:ptr | n:int]
# The C string as text.
word lk-cstring-n dup strlen end

# ---- ELF records -------------------------------------------------------------------
#
# The output sections in their order (lk-osec-init's): the read-only
# segment's up to LK_PLT, the code's up to LK_RW, the writable one's up
# to LK_NOS (PT_GNU_RELRO's up to LK_GOT, LK_GOTPLT too with -z now),
# then the sections not loaded.
const LK_INTERP 0
const LK_BUILDID 1
const LK_HASH 2
const LK_GNUHASH 3
const LK_DYNSYM 4
const LK_DYNSTR 5
const LK_VERSYM 6
const LK_VERNEED 7
const LK_RELADYN 8
const LK_RELAPLT 9
const LK_RODATA 10
const LK_EHHDR 11
const LK_EHFRAME 12
const LK_PLT 13
const LK_TEXT 14
const LK_RW 15
const LK_TDATA 15
const LK_TBSS 16
const LK_INIT 17
const LK_FINI 18
const LK_RELROD 19
const LK_DYNAMIC 20
const LK_GOT 21
const LK_GOTPLT 22
const LK_DATA 23
const LK_BSS 24
const LK_NOS 25

#vec-text [*, v:LkVec | i:int] -> [*, addr:ptr | n:int]
# The vector's text i.
word vec-text vec-at as LkText dup LkText.a@ swap LkText.n@ end

#lk-obj [* | oi:int] -> [* | o:LkObj]
# The object's record.
word lk-obj lk-objs @ swap vec-at end

#lk-g [* | g:int] -> [* | gs:LkSym]
# The global symbol's record.
word lk-g lk-syms @ swap vec-at end

#lk-so [* | si:int] -> [* | s:LkSo]
# The shared library's record.
word lk-so lk-sos @ swap vec-at end

#lk-os [* | k:int] -> [* | os:LkOsec]
# The output section's record.
word lk-os lk-osec @ swap vec-at end

#lk-shdr [*, o:LkObj | k:int] -> [* | sh:ElfShdr]
# The object's section header k.
word lk-shdr swap LkObj.shdrs@ swap ElfShdr.[] end

#lk-sym [*, o:LkObj | k:int] -> [* | sym:ElfSym]
# The object's symbol k.
word lk-sym swap LkObj.syms@ swap ElfSym.[] end

#lk-sym-name [*, o:LkObj | sym:ElfSym] -> [*, addr:ptr | n:int]
# The symbol's name.
word lk-sym-name ElfSym.name@ swap LkObj.symstr@ + dup strlen end

#lk-sec-name [*, o:LkObj | sh:ElfShdr] -> [*, addr:ptr | n:int]
# The section's name.
word lk-sec-name ElfShdr.name@ swap LkObj.shstr@ + dup strlen end

#lk-starts? [*, addr:ptr, n:int, paddr:ptr | pn:int] -> [* | flag:flag]
# The text starts with the prefix.
word lk-starts?
    let a n p pn in
        n pn < if 0 ret end
        a pn p pn streq
    end
end

#lk-gfind [*, addr:ptr | n:int] -> [* | g:int]
# The global symbol of the name, -1 when there is none.
word lk-gfind
    lk-smap @ -rot smap_get
    if nip 1 - else 2drop -1 end
end

#lk-gsym [*, addr:ptr | n:int] -> [* | g:int]
# The global symbol of the name, made when there is none.
word lk-gsym
    let a n in
        a n lk-gfind
        dup 0 >= if ret end
        drop
        lk-syms @ vec-add
        let g in
            g lk-g
            dup a LkSym.name!
            n LkSym.name_len!
            lk-smap @ a n g 1 + smap_set drop
            g
        end
    end
end

#lk-gflag [*, g:int | bits:int] -> [*]
# Flags set on the global symbol.
word lk-gflag
    swap lk-g LkSym.flags.addr dup @ rot bor !
end

#lk-g? [*, g:int | bits:int] -> [* | flag:flag]
# The global symbol has one of the flags.
word lk-g? swap lk-g LkSym.flags@ band 0 != end

# ---- Inputs ------------------------------------------------------------------------

#lk-elf? [*, addr:ptr, n:int | type:int] -> [* | flag:flag]
# An ELF64 little-endian x86-64 file of the type (1 an object, 3 a shared
# library), its section headers in it.
word lk-elf?
    let a:ElfHdr n t in
        n 64 < if 0 ret end
        a u32@ 0x464c457f != if 0 ret end
        4 a.ident@[] 2 != 5 a.ident@[] 1 != or if 0 ret end
        a.type@ t != a.machine@ 62 != or if 0 ret end
        a.shoff@ a.shnum@ ElfShdr.size * + n <=
    end
end

#lk-bad-input [*, cname:ptr, addr:ptr | n:int] -> [*]
# The input named cannot be linked: an error saying why.
word lk-bad-input
    let c a n in
        msg-error c lk-cstring-n msg ": " msg a n msg msg-out
    end
end

#lk-dropped? [*, o | k:int] -> [* | flag:flag]
# The object's section is left out (a COMDAT group already linked).
word lk-dropped? swap LkObj.places@ swap LkPlace.[] LkPlace.osec@ -1 == end

#lk-obj-groups [* | oi:int] -> [*]
# The object's COMDAT groups: those linked already (by signature) left
# out, their sections dropped.
word lk-obj-groups
    lk-obj
    let o:LkObj in
        0
        let k in
            while k o.nshdr@ < do
                o k lk-shdr
                let sh:ElfShdr in
                    sh.type@ 17 == if
                        o.data@ sh.offset@ +
                        let d in
                            d u32@ 1 band if
                                # (the signature: the name of the symbol sh_info names)
                                o o sh.info@ lk-sym lk-sym-name
                                let sa sn in
                                    lk-groups @ sa sn smap_has? nip
                                    if
                                        4
                                        let j in
                                            while j sh.size@ < do
                                                o.places@ d j + u32@ LkPlace.[] -1 LkPlace.osec!
                                                j 4 + j!
                                            end
                                        end
                                    else
                                        lk-groups @ sa sn 1 smap_set drop
                                    end
                                end
                            end
                        end
                    end
                end
                k 1 + k!
            end
        end
    end
end

#lk-gdef [*, g:int, oi:int | sym:ElfSym] -> [*]
# The object's symbol (a global one) entered as the global symbol's
# definition, or as a reference to it.
word lk-gdef
    let g oi s:ElfSym in
        s.shndx@ s.info@ g lk-g
        let shn info gs:LkSym in
            info 4 shr
            s.other@ 3 band
            let bind vis in
                # (the most constraining visibility of all its symbols)
                vis if gs.vis@ dup 0 == swap vis > or if vis gs.vis! end end
                shn 0 == if
                    g 32 lk-gflag
                    bind 2 != if g 64 lk-gflag end
                    gs.state@ 0 == if info gs.info! end
                    ret
                end
                oi lk-obj shn shn 0xff00 < if lk-dropped? else 2drop 0 end if ret end
                shn 0xfff2 == if
                    gs.state@ dup 0 == swap 3 == or if
                        3 gs.state!
                        oi gs.from!
                        gs.size@ s.size@ max gs.size!
                        gs.value@ s.value@ max gs.value!
                        0x11 gs.info!
                    end
                    ret
                end
                gs.state@ 1 == if
                    gs.info@ 4 shr 2 == bind 2 != and not if
                        bind 2 != gs.info@ 4 shr 2 != and if
                            msg-error "multiple definition of `" msg gs.name@ gs.name_len@ msg
                            "' (" msg gs.from@ lk-obj LkObj.name@ lk-cstring-n msg ", " msg
                            oi lk-obj LkObj.name@ lk-cstring-n msg ")" msg msg-out
                        end
                        ret
                    end
                end
                1 gs.state!
                oi gs.from!
                shn gs.shndx!
                s.value@ gs.value!
                info gs.info!
                s.size@ gs.size!
            end
        end
    end
end

#lk-obj-syms [* | oi:int] -> [*]
# The object's global symbols entered (lk-gdef); its locals' globals -1.
word lk-obj-syms
    dup lk-obj
    let oi o:LkObj in
        0
        let k in
            while k o.nsym@ < do
                o k lk-sym
                let s:ElfSym in
                    # (an IFUNC needs an IRELATIVE relocation the own linker does not write)
                    s.info@ 15 band 10 == s.shndx@ 0 != and if
                        "an IFUNC symbol (STT_GNU_IFUNC), " o s lk-sym-name lk-unsupported-s
                    end
                    k o.first@ >= s.info@ 4 shr 0 != and if
                        o s lk-sym-name lk-gsym
                        let g in
                            o.globals@ k 8 * + g !
                            g oi s lk-gdef
                        end
                    else
                        o.globals@ k 8 * + -1 !
                    end
                end
                k 1 + k!
            end
        end
    end
end

#lk-add-obj [*, addr:ElfHdr, n:int | cname:ptr] -> [*]
# An object (its bytes): its sections and symbols read, its global
# symbols entered.
word lk-add-obj
    let a:ElfHdr n nm in
        a n 1 lk-elf? not if nm "not an x86-64 ELF object" lk-bad-input ret end
        lk-objs @ vec-add
        let oi in
            oi lk-obj
            let o:LkObj in
                a o.data! n o.len! nm o.name!
                a a.shoff@ + o.shdrs!
                a.shnum@ o.nshdr!
                o a.shstrndx@ lk-shdr ElfShdr.offset@ a + o.shstr!
                o.nshdr@ LkPlace.size * LkPlace.size max lk-z lk-hold o.places!
                0
                let k in
                    while k o.nshdr@ < do
                        o k lk-shdr
                        let sh:ElfShdr in
                            sh.type@ 2 == if
                                sh.offset@ a + o.syms!
                                sh.size@ ElfSym.size / o.nsym!
                                sh.info@ o.first!
                                o sh.link@ lk-shdr ElfShdr.offset@ a + o.symstr!
                            end
                        end
                        k 1 + k!
                    end
                end
                o.nsym@ 8 * 8 max lk-z lk-hold o.globals!
            end
            oi lk-obj-groups
            oi lk-obj-syms
        end
    end
end

#lk-atoi [*, addr:ptr | n:int] -> [* | x:int]
# The decimal number the text starts with.
word lk-atoi
    let a n in
        0 0
        let x i in
            while i n < if a i + c@ dup '0' >= swap '9' <= and else 0 end do
                x 10 * a i + c@ '0' - + x!
                i 1 + i!
            end
            x
        end
    end
end

#lk-add-ar [*, addr:ptr, n:int | cname:ptr] -> [*]
# An archive: its index read; its members are loaded as they are needed
# (lk-pull).
word lk-add-ar
    let a n nm in
        n 68 < if ret end
        a 8 + 16 "/               " streq not if
            a 8 + 8 "/SYM64/ " streq if "an archive with a 64-bit index" lk-unsupported ret end
            nm "an archive without a symbol index (run ranlib on it)" lk-bad-input ret
        end
        lk-ars @ vec-add lk-ars @ swap vec-at as LkAr
        let r:LkAr in
            a r.data! n r.len! nm r.name!
            a 68 +
            let d in
                d be32@ r.nsym!
                d 4 + r.offsets!
                d 4 + r.nsym@ 4 * + r.names!
            end
            8 vec-new r.loaded!
        end
    end
end

#lk-ar-member [*, ai:int | off:int] -> [* | n:int]
# The archive's member at the offset loaded: 1, or 0 when it was already.
word lk-ar-member
    let ai off in
        lk-ars @ ai vec-at as LkAr
        let r:LkAr in
            r.loaded@
            let lv in
                0
                let k in
                    while k lv vec-n < do
                        lv k vec-at @ off == if 0 ret end
                        k 1 + k!
                    end
                end
                lv vec-add lv swap vec-at off !
            end
            r.data@ off +
            r.name@
            let h:ArHdr nm in
                h ArHdr.size + h.len.addr 10 lk-atoi nm lk-add-obj
            end
        end
        1
    end
end

#lk-ar-pull [* | ai:int] -> [* | n:int]
# The archive's members that define a symbol still undefined (referred to
# not weakly) loaded: how many.
word lk-ar-pull
    let ai in
        0 0 lk-ars @ ai vec-at as LkAr LkAr.names@
        let cnt j p in
            while j lk-ars @ ai vec-at as LkAr LkAr.nsym@ < do
                p dup strlen
                let na nn in
                    na nn lk-gfind
                    dup 0 >= if
                        dup lk-g LkSym.state@ 0 == over 64 lk-g? and if
                            cnt ai lk-ars @ ai vec-at as LkAr LkAr.offsets@ j 4 * + be32@ lk-ar-member + cnt!
                        end
                    end
                    drop
                    p nn + 1 + p!
                end
                j 1 + j!
            end
            cnt
        end
    end
end

#lk-pull [*] -> [*]
# The archives' members loaded until none is needed.
word lk-pull
    begin
        0 0
        let cnt ai in
            while ai lk-ars @ vec-n < do
                cnt ai lk-ar-pull + cnt!
                ai 1 + ai!
            end
            cnt 0 == lk-bad? or if break end
        end
    again
end

#lk-add-so [*, addr:ptr, n:int, name:ptr | name-n:int] -> [*]
# A shared library: its dynamic symbols read (those it defines in
# lk-sodefs, those it needs in lk-soundefs); its DT_NEEDED name its
# DT_SONAME, else the name given.
word lk-add-so
    let a n na nn in
        a as ElfHdr dup ElfHdr.shoff@ a + swap ElfHdr.shnum@ 0
        let sh:ElfShdr shn dyn:ElfShdr in
            shn 0 == if "a shared library without section headers" lk-unsupported ret end
            lk-sos @ vec-add
            let si in
                si lk-so
                let s:LkSo in
                    a s.data! n s.len! na s.name! nn s.name_len!
                    lk-asneeded @ s.asneeded!
                    0
                    let k in
                        while k shn < do
                            sh k ElfShdr.[]
                            let h:ElfShdr in
                                h.type@ 11 == if
                                    h.offset@ a + s.syms!
                                    h.size@ ElfSym.size / s.nsym!
                                    sh h.link@ ElfShdr.[] ElfShdr.offset@ a + s.symstr!
                                end
                                h.type@ 0x6fffffff == if h.offset@ a + s.versions! end
                                h.type@ 0x6ffffffd == if h.offset@ a + s.verdefs! h.info@ s.nverdef! end
                                h.type@ 6 == if h dyn! end
                            end
                            k 1 + k!
                        end
                    end
                    s.syms@ 0 == if na nn lk-cstring "a shared library without dynamic symbols" lk-bad-input ret end
                    # (DT_SONAME)
                    dyn if
                        a dyn.offset@ +
                        let d in
                            0
                            let j in
                                while j dyn.size@ < do
                                    d j + as ElfDyn ElfDyn.tag@ 14 == if
                                        s.symstr@ d j + as ElfDyn ElfDyn.val@ + dup strlen
                                        s.name_len! s.name!
                                    end
                                    j 16 + j!
                                end
                            end
                        end
                    end
                    1
                    let k in
                        while k s.nsym@ < do
                            s.syms@ k ElfSym.[]
                            let y:ElfSym in
                                y.info@ 4 shr 0 != if
                                    s.symstr@ y.name@ + dup strlen
                                    let ya yn in
                                        y.shndx@ 0 == if
                                            lk-soundefs @ ya yn 1 smap_set drop
                                        else
                                            # (not a hidden or local version: an
                                            # unversioned reference binds to it)
                                            s.versions@ dup if k 2 * + u16@ else drop 1 end
                                            dup 0x8000 band 0 == swap 0x7fff band 0 != and if
                                                lk-sodefs @ ya yn smap_has? nip not if
                                                    lk-sodefs @ ya yn si 32 shl k bor 1 + smap_set drop
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            k 1 + k!
                        end
                    end
                end
            end
        end
    end
end

#lk-ws? [* | c:int] -> [* | flag:flag]
# A blank of a linker script.
word lk-ws? dup 32 == over 9 == or over 10 == or swap 13 == or end

#lk-word-char? [* | c:int] -> [* | flag:flag]
# A character of a linker script's word (a name or a file).
word lk-word-char?
    dup lk-ws? not over '(' != and over ')' != and over ',' != and over '{' != and
    over '}' != and over ';' != and swap '=' != and
end

#lk-script-tokens [*, addr:ptr | n:int] -> [* | v]
# A linker script's words and parentheses (16 bytes each: address and
# length), its comments, blanks and commas left out.
word lk-script-tokens
    let a n in
        16 vec-new 0
        let v i in
            while i n < do
                a i + c@
                let c in
                    c lk-ws? c ',' == or if i 1 + i! continue end
                    c '/' == i 1 + n < and if
                        a i + 1 + c@ '*' == if
                            i 2 + i!
                            while i 1 + n < if a i + c@ '*' != a i + 1 + c@ '/' != or else 0 end do
                                i 1 + i!
                            end
                            i 2 + i!
                            continue
                        end
                    end
                    i
                    let b in
                        c lk-word-char? if
                            while i n < if a i + c@ lk-word-char? else 0 end do i 1 + i! end
                        else
                            i 1 + i!
                        end
                        v vec-add v swap vec-at
                        as LkText dup a b + LkText.a! i b - LkText.n!
                    end
                end
            end
            v
        end
    end
end

#lk-tok= [*, v, i:int, addr:ptr | n:int] -> [* | flag:flag]
# The script's token i is the text (none past the end).
word lk-tok=
    let v i a n in
        i v vec-n >= if 0 ret end
        v i vec-text a n streq
    end
end

#lk-script [*, addr:ptr, n:int, cname:ptr | depth:int] -> [*]
# A linker script of inputs, as the C library's libc.so and libm.so are
# (GROUP, INPUT, AS_NEEDED; SEARCH_DIR's directories added; OUTPUT_FORMAT
# and OUTPUT_ARCH read past): its files linked; any other command is
# beyond the own linker.
word lk-script
    let a n nm depth in
        a n lk-script-tokens 64 lk-z 0 0
        let v st sp i in
            while i v vec-n < lk-bad? not and do
                v i vec-text
                let ta tn in
                    ta tn ")" streq if
                        sp 0 > if sp 1 - sp! end
                        i 1 + i!
                    elif tn 1 == ta c@ lk-word-char? not and if
                        "a linker script beyond GROUP, INPUT, AS_NEEDED and OUTPUT_FORMAT" lk-unsupported
                    elif v i 1 + "(" lk-tok= if
                        sp 7 >= if
                            "a linker script nested too deep" lk-unsupported
                        else
                            st sp 8 * +
                            ta tn "GROUP" streq ta tn "INPUT" streq or if 1
                            elif ta tn "AS_NEEDED" streq if 2
                            elif ta tn "OUTPUT_FORMAT" streq ta tn "OUTPUT_ARCH" streq or if 3
                            elif ta tn "SEARCH_DIR" streq if 4
                            else "the linker script command " ta tn lk-unsupported-s 3 end
                            !
                            sp 1 + sp!
                        end
                        i 2 + i!
                    elif sp 0 == if
                        "a linker script beyond GROUP, INPUT, AS_NEEDED and OUTPUT_FORMAT" lk-unsupported
                    else
                        st sp 1 - 8 * + @ lk-asneeded @
                        let mode was in
                            mode 4 == if ta tn lk-add-dirs
                            elif mode 3 != if
                                mode 2 == if 1 lk-asneeded! end
                                ta tn depth 1 + lk-script-input
                                was lk-asneeded!
                            end
                        end
                        i 1 + i!
                    end
                end
            end
            st hfree v vec-drop
        end
    end
end

#lk-script-input [*, addr:ptr, n:int | depth:int] -> [*]
# A file a linker script names: -lNAME, a path, or a name in the current
# directory, else in the library directories (as ld looks for it).
word lk-script-input
    let a n depth in
        a c@ '/' == a n "-l" lk-starts? or if a n depth lk-arg-input ret end
        a n lk-cstring lk-there? if a n depth lk-arg-input ret end
        a n lk-find
        dup 0 == if drop a n depth lk-arg-input ret end
        a n depth lk-input
    end
end

#lk-input [*, cpath:ptr, name:ptr, name-n:int | depth:int] -> [*]
# A file linked by what it holds: an object, an archive, a shared library
# (DT_NEEDED the name unless it has a DT_SONAME) or a linker script.
word lk-input
    let p na nn depth in
        depth 8 > if "linker scripts nested too deep" lk-unsupported ret end
        p lk-map
        let a n in
            a 0 == if p "cannot read it" lk-bad-input ret end
            n 8 >= if a 8 "!<arch>\n" streq else 0 end if a n p lk-add-ar ret end
            n 8 >= if a 8 "!<thin>\n" streq else 0 end if "a thin archive" lk-unsupported ret end
            a n 1 lk-elf? if a n p lk-add-obj ret end
            a n 3 lk-elf? if a n na nn lk-add-so ret end
            n 4 >= if a u32@ 0x464c457f == else 0 end if p "not an x86-64 object or shared library" lk-bad-input ret end
            a n p depth lk-script
        end
    end
end

#lk-default-dirs [*] -> [*, addr:ptr | n:int]
# The system's library directories, as ld searches them on x86-64.
word lk-default-dirs
    "/usr/local/lib/x86_64-linux-gnu:/lib/x86_64-linux-gnu:/usr/lib/x86_64-linux-gnu:/usr/local/lib64:/lib64:/usr/lib64:/usr/local/lib:/lib:/usr/lib"
end

#lk-add-dirs [*, addr:ptr | n:int] -> [*]
# The directories (separated by colons) added to where -l looks.
word lk-add-dirs
    let a n in
        0
        let i in
            while i n < do
                i
                let b in
                    while i n < if a i + c@ ':' != else 0 end do i 1 + i! end
                    i b > if
                        lk-ldirs @ vec-add lk-ldirs @ swap vec-at as LkText
                        dup a b + LkText.a! i b - LkText.n!
                    end
                    i 1 + i!
                end
            end
        end
    end
end

#lk-find [*, name:ptr | n:int] -> [* | cpath:ptr]
# The file in the first -L or system directory that has it; 0: none.
word lk-find
    let a n in
        0
        let i in
            while i lk-ldirs @ vec-n < do
                lk-ldirs @ i vec-at as LkText
                dup LkText.a@ swap LkText.n@ a n lk-path
                dup lk-there? if ret end
                drop
                i 1 + i!
            end
        end
        0
    end
end

#lk-lib [*, addr:ptr, n:int | depth:int] -> [*]
# -l's library linked: NAME's libNAME.so (not after -Bstatic), else
# libNAME.a, in each directory in turn; :FILE's FILE.
word lk-lib
    let a n depth in
        a c@ ':' == if
            a 1 + n 1 -
            let fa fn in
                fa fn lk-find
                dup 0 == if
                    drop
                    lk-cc? if "cannot find -l:" fa fn lk-unsupported-s ret end
                    msg-error "cannot find -l:" msg fa fn msg msg-out ret
                end
                fa fn depth lk-input
            end
            ret
        end
        n 7 + lk-z lk-hold n 7 + lk-z lk-hold
        let so ar in
            so "lib" memcpy 2drop so 3 + a n memcpy 2drop so n 3 + + ".so" memcpy 2drop
            ar "lib" memcpy 2drop ar 3 + a n memcpy 2drop ar n 3 + + ".a" memcpy 2drop
            0
            let i in
                while i lk-ldirs @ vec-n < do
                    lk-ldirs @ i vec-at as LkText
                    let d:LkText in
                        d.a@ d.n@ so n 6 + lk-path
                        dup lk-there? lk-bstatic @ not and if so n 6 + depth lk-input ret end
                        drop
                        d.a@ d.n@ ar n 5 + lk-path
                        dup lk-there? if ar n 5 + depth lk-input ret end
                        drop
                    end
                    i 1 + i!
                end
            end
        end
        lk-cc? if "cannot find -l" a n lk-unsupported-s ret end
        msg-error "cannot find -l" msg a n msg msg-out
    end
end

#lk-arg-input [*, addr:ptr, n:int | depth:int] -> [*]
# An input named in a linker script or on the command line: -lNAME, or a
# file's path.
word lk-arg-input
    let a n depth in
        a n "-l" lk-starts? if a 2 + n 2 - depth lk-lib ret end
        a n lk-cstring a n depth lk-input
    end
end

# ---- Symbols ------------------------------------------------------------------------

#lk-linker-sym [*, addr:ptr | n:int] -> [* | code:int]
# The symbol the link defines by that name (1 _GLOBAL_OFFSET_TABLE_, 2
# _DYNAMIC, 3 __dso_handle, 4 the ELF header, 5 6 .init_array's start and
# end, 7 8 .fini_array's, 9 the end of .bss, 10 of .data, 11 .bss's
# start, 12 the end of .text, 13 the TLS segment's start; from 16 on
# lk-sec-sym's); 0: none.
word lk-linker-sym
    let a n in
        a n "_GLOBAL_OFFSET_TABLE_" streq if 1 ret end
        a n "_DYNAMIC" streq if 2 ret end
        a n "__dso_handle" streq if 3 ret end
        a n "__ehdr_start" streq a n "__executable_start" streq or if 4 ret end
        a n "__init_array_start" streq a n "__preinit_array_start" streq or
        a n "__preinit_array_end" streq or if 5 ret end
        a n "__init_array_end" streq if 6 ret end
        a n "__fini_array_start" streq if 7 ret end
        a n "__fini_array_end" streq if 8 ret end
        a n "_end" streq a n "end" streq or if 9 ret end
        a n "_edata" streq a n "edata" streq or if 10 ret end
        a n "__bss_start" streq if 11 ret end
        a n "etext" streq a n "_etext" streq or a n "__etext" streq or if 12 ret end
        a n "_TLS_MODULE_BASE_" streq if 13 ret end
        0
    end
end

#lk-sec-named? [*, oi:int, k:int, addr:ptr | n:int] -> [* | flag:flag]
# The object's section is loaded and has the name.
word lk-sec-named?
    let oi k a n in
        oi lk-obj k lk-dropped? if 0 ret end
        oi lk-obj k lk-shdr
        let sh:ElfShdr in
            sh.flags@ 2 band 0 == if 0 ret end
            oi lk-obj sh lk-sec-name a n streq
        end
    end
end

#lk-has-sec? [*, addr:ptr | n:int] -> [* | flag:flag]
# An object has a loaded section of the name.
word lk-has-sec?
    let a n in
        0
        let oi in
            while oi lk-objs @ vec-n < do
                1
                let k in
                    while k oi lk-obj LkObj.nshdr@ < do
                        oi k a n lk-sec-named? if 1 ret end
                        k 1 + k!
                    end
                end
                oi 1 + oi!
            end
        end
        0
    end
end

#lk-sec-sym [*, addr:ptr | n:int] -> [* | code:int]
# __start_NAME's and __stop_NAME's code (lk-ldef-addr's), the start and the
# end of the objects' sections of the name NAME, kept together (lk-nsecs,
# 40 bytes each: the name, the output section + 1, the start and the end
# in it); 0: another symbol, or no such section.
word lk-sec-sym
    let a n in
        a n "__start_" lk-starts? if 8 0
        elif a n "__stop_" lk-starts? if 7 1
        else 0 ret end
        let p stop in
            a p + n p -
            let na nn in
                nn 0 == if 0 ret end
                na c@ '.' == if 0 ret end
                0
                let i in
                    while i lk-nsecs @ vec-n < do
                        lk-nsecs @ i vec-at as LkNsec dup LkNsec.name@ swap LkNsec.name_len@ na nn streq if i 2 * stop + 16 + ret end
                        i 1 + i!
                    end
                    na nn lk-has-sec? not if 0 ret end
                    lk-nsecs @ vec-add lk-nsecs @ swap vec-at as LkNsec dup na LkNsec.name! nn LkNsec.name_len!
                    i 2 * stop + 16 +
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
    let g in
        while g lk-syms @ vec-n < do
            g lk-g
            let gs:LkSym in
                gs.state@ 0 == if
                    gs.name@ gs.name_len@ lk-sec-sym
                    dup if 4 gs.state! gs.value! else drop end
                end
                gs.state@ 0 == if
                    lk-sodefs @ gs.name@ gs.name_len@ smap_get rot drop
                    if
                        1 -
                        dup 32 shr swap 0xffffffff band
                        let si k in
                            si lk-so LkSo.syms@ k ElfSym.[]
                            let y:ElfSym in
                                2 gs.state! si gs.from! k gs.soindex!
                                y.info@ gs.info! y.size@ gs.size!
                                y.value@ gs.value!
                            end
                            si lk-so 1 LkSo.used!
                        end
                    else
                        drop
                        gs.name@ gs.name_len@ lk-linker-sym
                        dup if 4 gs.state! gs.value! else drop end
                    end
                end
                gs.state@ 0 == lk-kind @ 0 == lk-nodefs @ or and g 64 lk-g? and if
                    lk-cc? if "undefined reference to " gs.name@ gs.name_len@ lk-unsupported-s ret end
                    msg-error "undefined reference to `" msg gs.name@ gs.name_len@ msg "'" msg
                    gs.slot@ if " (" msg gs.slot@ 1 - lk-obj LkObj.name@ lk-cstring-n msg ")" msg end
                    msg-out
                end
            end
            g 1 + g!
        end
    end
end

#lk-pic? [*] -> [* | flag:flag]
# The output is loaded anywhere: a PIE or a shared library.
word lk-pic? lk-pie @ lk-kind @ 1 == or end

#lk-dyn-g? [* | g:int] -> [* | flag:flag]
# References to the global symbol go through the dynamic loader: a
# shared library defines it, or the output is a shared library and it is
# undefined or may be preempted (default visibility).
word lk-dyn-g?
    lk-g
    let gs:LkSym in
        gs.state@
        let st in
            st 2 == if 1 ret end
            lk-kind @ 1 != if 0 ret end
            st 0 == if 1 ret end
            st 4 == if 0 ret end
            gs.vis@ 0 == gs.info@ 4 shr 0 != and
        end
    end
end

#lk-gfun? [* | g:int] -> [* | flag:flag]
# The symbol is a function (or an indirect one).
word lk-gfun? lk-g LkSym.info@ 15 band dup 2 == swap 10 == or end

#lk-gname [* | g:int] -> [*]
# The symbol's name added to the message.
word lk-gname lk-g dup LkSym.name@ swap LkSym.name_len@ msg end

#lk-ty-name [* | ty:int] -> [*, addr:ptr | n:int]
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
    let s:ElfSym in
        s.info@ 15 band 3 == if
            rc.oi @ lk-obj dup s.shndx@ lk-shdr lk-sec-name msg
        else
            "`" msg rc.oi @ lk-obj s lk-sym-name msg "'" msg
        end
    end
end

#lk-rc-error [*, addr:ptr | n:int] -> [*]
# An error of the current relocation: its type, its symbol, the text and
# the object.
word lk-rc-error
    msg-error "relocation " msg rc.ty @ lk-ty-name msg " against " msg lk-rc-target
    " " msg msg " (" msg rc.oi @ lk-obj LkObj.name@ lk-cstring-n msg ")" msg msg-out
end

#lk-branch? [*] -> [* | flag:flag]
# The current relocation is the operand of a call, a jmp or a jcc (an
# address taken otherwise needs the function's own address).
word lk-branch?
    rc.data @ rc.off @ +
    let p in
        rc.off @ 1 >= if p 1 - c@ dup 0xe8 == swap 0xe9 == or if 1 ret end end
        rc.off @ 2 >= if p 2 - c@ 0x0f == p 1 - c@ 0xf0 band 0x80 == and if 1 ret end end
        0
    end
end

#lk-got-cell [* | kind:int] -> [* | addr]
# The cell holding the GOT entry + 1 of the kind (0 the address, 1 the
# offset from the thread pointer, 2 a general dynamic pair, 5 a TLS
# descriptor; 4 the module's local dynamic pair) of the current
# relocation's symbol: 0 until it has one.
word lk-got-cell
    let kd in
        kd 4 == if lk-ldgot ret end
        rc.g @ 0 >= if
            rc.g @ lk-g kd 0 == if LkSym.got.addr ret end
            LkSym.tls.addr
        else
            rc.oi @ lk-obj
            let o:LkObj in
                kd 0 == if
                    o.got@ 0 == if o.nsym@ 8 * 8 max lk-z lk-hold o.got! end
                    o.got@ rc.si @ 8 * + ret
                end
                o.tlsgot@ 0 == if o.nsym@ LkTls.size * LkTls.size max lk-z lk-hold o.tlsgot! end
                o.tlsgot@ rc.si @ LkTls.[]
            end
        end
        kd 1 == if LkTls.ie.addr elif kd 2 == if LkTls.gd.addr else LkTls.desc.addr end
    end
end

#lk-need-got-k [* | kind:int] -> [*]
# A GOT entry of the kind (lk-got-cell's) for the current relocation's
# symbol; the pairs take two entries, the second of kind 3.
word lk-need-got-k
    let kd in
        kd lk-got-cell
        let c in
            c @ 0 == if
                lk-gotv @ vec-add
                dup 1 + c swap !
                lk-gotv @ swap vec-at as LkGot
                let e:LkGot in
                    rc.g @ 0 >= if rc.g @ e.g! -1 e.si! else rc.oi @ e.g! rc.si @ e.si! end
                    kd e.kind!
                end
                kd 2 == kd 4 == or kd 5 == or if
                    lk-gotv @ vec-add lk-gotv @ swap vec-at as LkGot 3 LkGot.kind!
                end
            end
        end
        rc.g @ 0 >= kd 4 != and if
            kd 0 == if rc.g @ 2 lk-gflag end
            rc.g @ lk-dyn-g? if rc.g @ 16 lk-gflag end
        end
    end
end

#lk-need-got [*] -> [*]
# A GOT entry for the current relocation's symbol's address.
word lk-need-got 0 lk-need-got-k end

#lk-tls-ty? [* | ty:int] -> [* | flag:flag]
# A relocation type of thread-local storage.
word lk-tls-ty? dup 16 >= over 23 <= and over 34 == or swap 35 == or end

#lk-tls-relax? [*] -> [* | flag:flag]
# The code of an executable's TLSGD, TLSLD, GOTPC32_TLSDESC or
# TLSDESC_CALL relocation is the sequence ld relaxes (a TLSGD's or
# TLSLD's call of __tls_get_addr then left out: lk-skip); else the own
# linker cannot link it.  1 for the other relocations.
word lk-tls-relax?
    rc.data @ rc.off @ + rc.off @ rc.sz @ rc.ty @
    let p o sz ty in
        ty 19 == if
            o 4 >= o 12 + sz <= and if
                p 4 - u32@ 0x3d8d4866 == p 4 + u32@ dup 0xe8486666 == swap 0x15ff4866 == or and
            else 0 end
            dup if o 8 + lk-skip! end
        elif ty 20 == if
            o 3 >= o 10 + sz <= and if
                p 3 - u16@ 0x8d48 == p 1 - c@ 0x3d == and
                p 4 + c@ 0xe8 == if dup if o 5 + lk-skip! end
                elif p 4 + u16@ 0x15ff == if dup if o 6 + lk-skip! end
                else drop 0 end
            else 0 end
        elif ty 34 == if
            o 3 >= if p 3 - c@ 0xfb band 0x48 == p 2 - c@ 0x8d == and p 1 - c@ 0xc7 band 5 == and else 0 end
        elif ty 35 == if
            o 2 + sz <= if p u16@ 0x10ff == else 0 end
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
    let ty g in
        g 0 >= if g lk-dyn-g? else 0 end lk-kind @ 0 ==
        let dyn exe in
            exe if lk-tls-relax? not if ret end end
            ty 17 == ty 21 == or ty 35 == or if ret end
            ty 16 == if "R_X86_64_DTPMOD64 outside the GOT" lk-unsupported ret end
            ty 22 == if 1 lk-need-got-k ret end
            ty 23 == if
                exe not if "can not be used when making a shared object; recompile with -fPIC" lk-rc-error ret end
                dyn if "against a symbol of a shared library" lk-rc-error end
                ret
            end
            ty 18 == if dyn if g 16 lk-gflag end ret end
            ty 19 == if exe if dyn if 1 lk-need-got-k end else 2 lk-need-got-k end ret end
            ty 20 == if exe not if 4 lk-need-got-k end ret end
            # (GOTPC32_TLSDESC)
            exe not if 5 lk-need-got-k ret end
            dyn if 1 lk-need-got-k ret end
            g 0 >= if
                g lk-g LkSym.state@ 4 == if "a TLS descriptor of _TLS_MODULE_BASE_ in an executable" lk-unsupported end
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
    let ty g s a p w q in
        g 0 >= if g lk-dyn-g? else 0 end lk-kind @ 0 ==
        let dyn exe in
            exe if lk-tls-relax? drop end
            ty 18 == if
                exe dyn not and if w if q s lk-tpoff a + ! end ret end
                dyn if p g lk-g LkSym.dynsym@ 32 shl 18 bor a lk-dynrel
                else 1 lk-stls! p 18 s lk-dtpoff a + lk-dynrel end
                w if q 0 ! end
                ret
            end
            w not if ret end
            ty 17 == if q s lk-dtpoff a + ! ret end
            ty 21 == if exe rc.x @ and if s lk-tpoff else s lk-dtpoff end a + 1 lk-put32 ret end
            ty 23 == if s lk-tpoff a + 1 lk-put32 ret end
            ty 22 == if 1 lk-rc-got-k a + p - 1 lk-put32 ret end
            ty 35 == if exe if q 0x9066 u16! end ret end
            exe not if
                ty 19 == if 2 elif ty 20 == if 4 else 5 end lk-rc-got-k a + p - 1 lk-put32 ret
            end
            ty 19 == if
                dyn if
                    q 4 - "64488b042500000000480305" lk-hex
                    q 8 + 1 lk-rc-got-k p 12 + - u32!
                else
                    q 4 - "64488b042500000000488d80" lk-hex
                    q 8 + rc.ptr! s lk-tpoff 1 lk-put32
                end
                ret
            end
            ty 20 == if
                rc.data @ rc.off @ + 4 + c@ 0xe8 == if q 3 - "66666664488b042500000000" lk-hex
                else q 3 - "6666666664488b042500000000" lk-hex end
                ret
            end
            # (GOTPC32_TLSDESC: lea to mov $off, or to mov from the GOT)
            dyn if
                q 2 - 0x8b c!
                1 lk-rc-got-k a + p - 1 lk-put32
            else
                rc.data @ rc.off @ + 3 - dup c@ swap 2 + c@
                let rex modrm in
                    q 3 - rex 2 shr 1 band 0x48 bor c!
                    q 2 - 0xc7 c!
                    q 1 - modrm 3 shr 7 band 0xc0 bor c!
                end
                s lk-tpoff 1 lk-put32
            end
        end
    end
end

#lk-dtpoff [* | addr:int] -> [* | off:int]
# The address's offset in the TLS segment.
word lk-dtpoff lk-tlsb @ - end

#lk-tpoff [* | addr:ptr] -> [* | off:int]
# The address's offset from the thread pointer, which is at the TLS
# segment's end (its size rounded up to its alignment).
word lk-tpoff lk-tlsb @ - lk-tlsoff @ - end

#lk-gvalue [* | g:int] -> [* | v]
# The global symbol's value in the output: its address, a TLS symbol's
# offset in the TLS segment.
word lk-gvalue
    lk-g dup LkSym.addr@ swap LkSym.info@ 15 band 6 == if lk-dtpoff end
end

#lk-text-rel [*] -> [*]
# The current relocation needs a dynamic relocation in a read-only
# section: the output has DT_TEXTREL (an error with -z text).
word lk-text-rel
    lk-ztext @ 1 == if "in a read-only section, with -z text" lk-rc-error ret end
    1 lk-textrel!
end

#lk-rel-scan [*] -> [*]
# What the current relocation needs: a GOT entry, a PLT entry, a copy
# relocation, the PLT entry as the function's address, the symbol in
# .dynsym; an error for what cannot be linked.
word lk-rel-scan
    rc.ty @ rc.g @
    let ty g in
        g 0 >= if g lk-dyn-g? else 0 end
        let dyn in
            ty 9 == ty 41 == or ty 42 == or if lk-need-got ret end
            ty 4 == if dyn if g 17 lk-gflag end ret end
            ty 1 == if
                dyn if
                    rc.wr @ if g 16 lk-gflag ret end
                    lk-kind @ 1 == if g 16 lk-gflag lk-text-rel ret end
                    g lk-gfun? if g 25 lk-gflag else g 20 lk-gflag end
                    ret
                end
                lk-pic? rc.wr @ not and rc.abs @ not and if lk-text-rel end
                ret
            end
            ty 2 == ty 10 == or ty 11 == or ty 24 == or if
                dyn if
                    lk-kind @ 1 == if
                        g lk-g LkSym.state@ 1 == if ret end
                        "can not be used when making a shared object; recompile with -fPIC" lk-rc-error ret
                    end
                    g lk-gfun? if
                        ty 2 == lk-branch? and if g 17 lk-gflag else g 25 lk-gflag end
                    else
                        g 20 lk-gflag
                    end
                    ret
                end
                ty 10 == ty 11 == or lk-pic? and if
                    rc.abs @ not if
                        lk-kind @ 1 == if "can not be used when making a shared object; recompile with -fPIC"
                        else "can not be used when making a PIE object; recompile with -fPIE" end
                        lk-rc-error
                    end
                end
                ret
            end
            ty 25 == if dyn if "GOTOFF64 against a symbol of a shared library" lk-unsupported end ret end
            ty lk-tls-ty? if lk-tls-scan ret end
            ty 26 == ty 29 == or ty 32 == or ty 33 == or if ret end
            "relocation type " ty lk-unsupported-n
        end
    end
end

#lk-sec-addr [*, oi:int | k:int] -> [* | addr:int]
# Where the object's section is in the output (0: left out).
word lk-sec-addr
    swap lk-obj LkObj.places@ swap LkPlace.[]
    dup LkPlace.osec@ 0 <= if drop 0 ret end
    dup LkPlace.osec@ 1 - lk-os LkOsec.addr@ swap LkPlace.off@ +
end

#lk-rc-sym [*] -> [*]
# The current relocation's symbol's address (rc.S; rc.abs: it is not an
# address in the output, which a PIE's relocation would move) and size
# (rc.size).
word lk-rc-sym
    0 rc.abs!
    rc.g @ 0 >= if
        rc.g @ lk-g
        let gs:LkSym in
            gs.size@ rc.size!
            rc.g @ 8 lk-g? if rc.g @ lk-plt-addr rc.S! ret end
            gs.addr@ rc.S!
            gs.state@
            let st in
                st 0 == if 1 rc.abs! end
                st 2 == rc.g @ 4 lk-g? not and if 1 rc.abs! end
                st 1 == gs.shndx@ 0xfff1 == and if 1 rc.abs! end
            end
        end
        ret
    end
    rc.oi @ lk-obj rc.si @ lk-sym
    let s:ElfSym in
        s.size@ rc.size!
        s.shndx@
        let shn in
            shn 0 == if 0 rc.S! 1 rc.abs! ret end
            shn 0xfff1 == if s.value@ rc.S! 1 rc.abs! ret end
            shn 0xff00 >= if 0 rc.S! 1 rc.abs! ret end
            rc.oi @ shn lk-sec-addr s.value@ + rc.S!
        end
    end
end

#lk-dynrel [*, off:int, info:int | addend:int] -> [*]
# A dynamic relocation: counted (rc.mode 1) or written into .rela.dyn.
word lk-dynrel
    rc.mode @ 2 != if 2drop drop 1 lk-nrela+! ret end
    let o i a in
        lk-rela @ vec-add lk-rela @ swap vec-at as ElfRela
        dup o ElfRela.offset! dup i ElfRela.info! a ElfRela.addend!
    end
end

#lk-put32 [*, v | signed:flag] -> [*]
# The current relocation's 32 bits written, an error when the value does
# not fit (signed: as a signed number).
word lk-put32
    let v sg in
        sg if v -0x80000000 < v 0x7fffffff > or else v 0 < v 0xffffffff > or end if
            "is out of range (relocation truncated to fit)" lk-rc-error ret
        end
        rc.ptr @ v u32!
    end
end

#lk-rel-do [*] -> [*]
# The current relocation counted (rc.mode 1: the dynamic relocations it
# needs) or applied (2).
word lk-rel-do
    rc.ty @ lk-tls-ty? if lk-tls-do ret end
    lk-rc-sym
    rc.ty @ rc.g @ rc.S @ rc.add @ rc.P @ rc.mode @ 2 ==
    let ty g s a p w in
        g 0 >= if g lk-dyn-g? g 12 lk-g? not and else 0 end
        let dyn in
            ty 1 == if
                dyn if p g lk-g LkSym.dynsym@ 32 shl 1 bor a lk-dynrel w if rc.ptr @ 0 ! end ret end
                w if rc.ptr @ s a + ! end
                lk-pic? rc.abs @ not and if p 8 s a + lk-dynrel end
                ret
            end
            w not if ret end
            ty 2 == ty 4 == or ty 24 == or ty 10 == or ty 11 == or if
                dyn if g 1 lk-g? if g lk-plt-addr s! end end
                ty 24 == if rc.ptr @ s a + p - ! ret end
                ty 10 == if s a + 0 lk-put32 ret end
                ty 11 == if s a + 1 lk-put32 ret end
                s a + p - 1 lk-put32 ret
            end
            ty 9 == ty 41 == or ty 42 == or if
                lk-rc-got a + p - 1 lk-put32 ret
            end
            ty 25 == if rc.ptr @ s a + LK_GOTPLT lk-os LkOsec.addr@ - ! ret end
            ty 26 == if LK_GOTPLT lk-os LkOsec.addr@ a + p - 1 lk-put32 ret end
            ty 29 == if rc.ptr @ LK_GOTPLT lk-os LkOsec.addr@ a + p - ! ret end
            ty 32 == if rc.size @ a + 0 lk-put32 ret end
            ty 33 == if rc.ptr @ rc.size @ a + ! ret end
        end
    end
end

#lk-rc-got-k [* | kind:int] -> [* | addr:ptr]
# The address of the current relocation's symbol's GOT entry of the kind
# (lk-got-cell's).
word lk-rc-got-k lk-got-cell @ 1 - 8 * LK_GOT lk-os LkOsec.addr@ + end

#lk-rc-got [*] -> [* | addr:ptr]
# The address of the current relocation's symbol's GOT entry.
word lk-rc-got 0 lk-rc-got-k end

#lk-rel-noalloc [*] -> [*]
# A relocation in a section that is not loaded (DWARF's): the symbol's
# address written as it is.
word lk-rel-noalloc
    lk-rc-sym
    rc.ty @ rc.S @ rc.add @ +
    let ty v in
        ty 1 == if rc.ptr @ v ! ret end
        ty 10 == ty 11 == or if rc.ptr @ v u32! ret end
        ty 2 == if rc.ptr @ v rc.P @ - u32! ret end
        ty 24 == if rc.ptr @ v rc.P @ - ! ret end
        ty 32 == if rc.ptr @ rc.size @ rc.add @ + u32! ret end
        ty 33 == if rc.ptr @ rc.size @ rc.add @ + ! ret end
        ty 17 == if rc.ptr @ v lk-dtpoff ! ret end
        ty 21 == if rc.ptr @ v lk-dtpoff u32! ret end
    end
end

#lk-rel-addend [*] -> [* | addend:int]
# The current REL relocation's addend: the bytes it relocates, as many
# as its type writes (sign-extended but R_X86_64_32's).
word lk-rel-addend
    rc.data @ rc.off @ + rc.ty @
    let p ty in
        ty 0 == ty 35 == or if 0 ret end
        ty 1 == ty 24 == or ty 25 == or ty 29 == or ty 33 == or
        ty 16 >= ty 18 <= and or if p @ ret end
        ty 10 == if p u32@ ret end
        p u32@ dup 0x80000000 band if 0x100000000 - end
    end
end

#lk-relocs [* | mode:int] -> [*]
# Each relocation of the objects' sections that are linked: scanned for
# what it needs (mode 0), counted (1) or applied (2).
word lk-relocs
    rc.mode!
    0
    let oi in
        while oi lk-objs @ vec-n < do
            0
            let k in
                while k oi lk-obj LkObj.nshdr@ < do
                    oi lk-obj k lk-shdr
                    let rh:ElfShdr in
                        rh.type@ dup 4 == swap 9 == or if
                            rh.info@ oi lk-obj
                            let t o:LkObj in
                                o.places@ t LkPlace.[] LkPlace.osec@ 0 > if
                                    o t lk-shdr
                                    let th:ElfShdr in
                                        o.places@ t LkPlace.[]
                                        let so:LkPlace in
                                            so.osec@ 1 - lk-os
                                            let os:LkOsec in
                                                oi rc.oi! t rc.t!
                                                th.flags@ 1 band rc.wr!
                                                th.flags@ 4 band rc.x!
                                                th.size@ rc.sz!
                                                -1 lk-skip!
                                                o.data@ th.offset@ + rc.data!
                                                o.data@ rh.offset@ +
                                                rh.type@ 9 == if 16 else ElfRela.size end
                                                dup rh.size@ swap /
                                                th.flags@ 2 band 0 !=
                                                let rb es nr alloc in
                                                    0
                                                    let j in
                                                        while j nr < do
                                                            rb j es * +
                                                            let r:ElfRela in
                                                                r.info@ 0xffffffff band rc.ty!
                                                                r.info@ 32 shr rc.si!
                                                                r.offset@ rc.off!
                                                                es 24 == if r.addend@ else lk-rel-addend end rc.add!
                                                                o.globals@ rc.si @ 8 * + @ rc.g!
                                                                os.addr@ so.off@ + rc.off @ + rc.P!
                                                                os.data@ so.off@ + rc.off @ + rc.ptr!
                                                                rc.ty @ 0 != rc.off @ lk-skip @ != and if
                                                                    alloc if
                                                                        rc.mode @ 0 == if lk-rc-sym lk-rel-scan else lk-rel-do end
                                                                    else
                                                                        rc.mode @ 2 == if lk-rel-noalloc end
                                                                    end
                                                                end
                                                            end
                                                            j 1 + j!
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
                    k 1 + k!
                end
            end
            lk-unsup @ if ret end
            oi 1 + oi!
        end
    end
end

# ---- Output sections ------------------------------------------------------------------

#lk-osdef [*, addr:ptr, n:int, type:int, flags:int, align:int | entsize:int] -> [*]
# An output section added, empty.
word lk-osdef
    let a n ty fl al es in
        lk-osec @ vec-add lk-os
        dup a LkOsec.name! dup n LkOsec.name_len! dup ty LkOsec.type! dup fl LkOsec.flags! dup al LkOsec.align! es LkOsec.entsize!
    end
end

#lk-osec-init [*] -> [*]
# The output sections in their order: the read-only ones, the code, the
# writable ones (each segment's), then the ones not loaded.
word lk-osec-init
    LkOsec.size vec-new lk-osec!
    ".interp" 1 2 1 0 lk-osdef
    ".note.gnu.build-id" 7 2 4 0 lk-osdef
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

#lk-debug-os [*, addr:ptr | n:int] -> [* | k:int]
# The output section (not loaded) of the name, made when there is none.
word lk-debug-os
    let a n in
        LK_NOS
        let k in
            while k lk-osec @ vec-n < do
                k lk-os dup LkOsec.name@ swap LkOsec.name_len@ a n streq if k ret end
                k 1 + k!
            end
        end
        a n 1 0 1 0 lk-osdef
        lk-osec @ vec-n 1 -
    end
end

#lk-place [*, oi:int, k:int | os] -> [*]
# The object's section placed at the end of the output section.
word lk-place
    let oi k os in
        oi lk-obj k lk-shdr os lk-os
        let sh:ElfShdr r:LkOsec in
            r.size@ sh.addralign@ lk-al
            let off in
                oi lk-obj LkObj.places@ k LkPlace.[]
                dup os 1 + LkPlace.osec! off LkPlace.off!
                off sh.size@ + r.size!
                r.align@ sh.addralign@ max r.align!
                os LK_EHFRAME == if
                    lk-ehv @ vec-add lk-ehv @ swap vec-at as LkEh
                    dup oi lk-obj LkObj.data@ sh.offset@ + LkEh.data! dup off LkEh.off! sh.size@ LkEh.size!
                end
            end
        end
    end
end

#lk-sec-os [*, oi:int | k:int] -> [* | os]
# The output section the object's section goes to: -1 for none.
word lk-sec-os
    let oi k in
        oi lk-obj k lk-shdr
        let sh:ElfShdr in
            sh.type@ sh.flags@ oi lk-obj sh lk-sec-name
            let ty fl a n in
                fl 2 band 0 == if
                    lk-strip @ if -1 ret end
                    a n ".debug" lk-starts? if a n lk-debug-os ret end
                    -1 ret
                end
                ty 4 == ty 2 == or ty 17 == or if -1 ret end
                fl 0x400 band if ty 8 == if LK_TBSS else LK_TDATA end ret end
                ty 16 == if "a .preinit_array" lk-unsupported -1 ret end
                a n ".ctors" lk-starts? a n ".dtors" lk-starts? or sh.size@ 0 != and if
                    "a .ctors or .dtors section" lk-unsupported -1 ret
                end
                ty 8 == if LK_BSS ret end
                ty 14 == a n ".init_array" lk-starts? or if LK_INIT ret end
                ty 15 == a n ".fini_array" lk-starts? or if LK_FINI ret end
                a n ".eh_frame" streq ty 0x70000001 == or if
                    # (crtend.o's: the zero that ends them all, lk-eh-prepare's)
                    sh.size@ 4 == if -1 else LK_EHFRAME end ret
                end
                fl 4 band if LK_TEXT ret end
                fl 1 band if
                    a n ".data.rel.ro" streq a n ".data.rel.ro." lk-starts? or if LK_RELROD else LK_DATA end ret
                end
                LK_RODATA
            end
        end
    end
end

#lk-init-prio [*, oi:int | k:int] -> [* | prio:int]
# The priority of the object's section when it is one of .init_array.N or
# .fini_array.N (65536: N is not a number), -1 when it is another.
word lk-init-prio
    swap lk-obj swap
    2dup lk-dropped? if 2drop -1 ret end
    over swap lk-shdr lk-sec-name
    let a n in
        a n ".init_array." lk-starts? a n ".fini_array." lk-starts? or not if -1 ret end
        0 12
        let v i in
            n 12 == if 65536 ret end
            while i n < do
                a i + c@ dup '0' < swap '9' > or v 65535 > or if 65536 ret end
                v 10 * a i + c@ + '0' - v!
                i 1 + i!
            end
            v
        end
    end
end

#lk-map-inits [*] -> [*]
# The sections with constructors and destructors of a priority placed, the
# lowest first (those of one in the inputs' order), before the others.
word lk-map-inits
    -1
    let last in
        begin
            1000000 0
            let next oi in
                while oi lk-objs @ vec-n < do
                    1
                    let k in
                        while k oi lk-obj LkObj.nshdr@ < do
                            oi k lk-init-prio
                            let pr in
                                pr 0 >= if
                                    pr last == if oi k 2dup lk-sec-os lk-place end
                                    pr last > if next pr min next! end
                                end
                            end
                            k 1 + k!
                        end
                    end
                    oi 1 + oi!
                end
                next 1000000 == if ret end
                next last!
            end
        again
    end
end

#lk-map-named [*] -> [*]
# The sections whose start or end a symbol names (lk-sec-sym) placed, each
# name's together.
word lk-map-named
    0
    let i in
        while i lk-nsecs @ vec-n < do
            lk-nsecs @ i vec-at as LkNsec 0
            let r:LkNsec oi in
                while oi lk-objs @ vec-n < do
                    1
                    let k in
                        while k oi lk-obj LkObj.nshdr@ < do
                            oi k r.name@ r.name_len@ lk-sec-named? if
                                oi k lk-sec-os
                                let os in
                                    lk-bad? if ret end
                                    oi k os lk-place
                                    r.osec@ 0 == if
                                        os 1 + r.osec!
                                        oi lk-obj LkObj.places@ k LkPlace.[] LkPlace.off@ r.start!
                                    end
                                    r.osec@ os 1 + != if
                                        "sections of one name (__start_NAME) of different kinds, " r.name@ r.name_len@ lk-unsupported-s ret
                                    end
                                    os lk-os LkOsec.size@ r.stop!
                                end
                            end
                            k 1 + k!
                        end
                    end
                    oi 1 + oi!
                end
            end
            i 1 + i!
        end
    end
end

#lk-map-secs [*] -> [*]
# Each object's sections given their place in the output sections.
word lk-map-secs
    lk-map-inits lk-map-named
    0
    let oi in
        while oi lk-objs @ vec-n < do
            1
            let k in
                while k oi lk-obj LkObj.nshdr@ < do
                    oi lk-obj LkObj.places@ k LkPlace.[] LkPlace.osec@ 0 == if
                        oi k lk-sec-os
                        dup 0 >= if oi k rot lk-place else drop end
                    end
                    k 1 + k!
                end
            end
            oi 1 + oi!
        end
    end
end

#lk-bss-add [*, size:int | align:int] -> [* | off:int]
# Room added at the end of .bss: its offset there.
word lk-bss-add
    let sz al in
        LK_BSS lk-os
        let os:LkOsec in
            os.size@ al lk-al
            dup sz + os.size!
            os.align@ al max os.align!
        end
    end
end

#lk-copy-align [* | size:int] -> [* | align:int]
# A copied object's alignment, from its size.
word lk-copy-align
    dup 16 >= if drop 16 ret end
    dup 8 >= if drop 8 ret end
    dup 4 >= if drop 4 ret end
    2 >= if 2 else 1 end
end

#lk-copy-aliases [* | g:int] -> [*]
# A weak copied object copied as the library's global symbol at its
# address (the copy relocation's, as ld makes it), the weak one its alias:
# the library's references to either find the copy.
word lk-copy-aliases
    let g in
        g lk-g LkSym.info@ 4 shr 2 != if ret end
        g lk-g dup LkSym.from@ swap dup LkSym.soindex@ swap LkSym.value@
        let si k v in
            1
            let j in
                while j si lk-so LkSo.nsym@ < do
                    si lk-so LkSo.syms@ j ElfSym.[]
                    let y:ElfSym in
                        j k != y.shndx@ 0 != and y.info@ 15 band 1 == and
                        y.value@ v == and y.info@ 4 shr 1 == and if
                            si lk-so LkSo.symstr@ y.name@ + dup strlen lk-gsym
                            let a in
                                a lk-g
                                let as:LkSym in
                                    as.state@ 2 == as.from@ si == and
                                    as.state@ 0 == a 32 lk-g? not and or if
                                        2 as.state! si as.from! j as.soindex!
                                        y.info@ as.info! y.size@ as.size! v as.value!
                                        a 20 lk-gflag
                                        g lk-g a LkSym.alias!
                                        g 128 lk-gflag
                                        ret
                                    end
                                end
                            end
                        end
                    end
                    j 1 + j!
                end
            end
        end
    end
end

#lk-export-ldef [*, addr:ptr | n:int] -> [*]
# The symbol the link defines by the name exported (in .dynsym), unless
# something else defines it.
word lk-export-ldef
    2dup lk-gsym
    let a n g in
        g lk-g LkSym.state@ dup 0 == swap 4 == or if
            g lk-g 4 LkSym.state! g lk-g a n lk-linker-sym LkSym.value!
            g 16 lk-gflag
        end
    end
end

#lk-weak-alias [* | g:int] -> [*]
# A shared library's weak object the output refers to through .dynsym
# (not copied): its global name at its address in .dynsym too, undefined,
# as ld adds it.
word lk-weak-alias
    let g in
        g lk-g dup LkSym.state@ 2 != swap LkSym.info@ dup 4 shr 2 != swap 15 band 1 != or or if ret end
        g lk-g dup LkSym.from@ swap dup LkSym.soindex@ swap LkSym.value@
        let si k v in
            1
            let j in
                while j si lk-so LkSo.nsym@ < do
                    si lk-so LkSo.syms@ j ElfSym.[]
                    let y:ElfSym in
                        j k != y.shndx@ 0 != and y.info@ 15 band 1 == and
                        y.value@ v == and y.info@ 4 shr 1 == and if
                            si lk-so LkSo.symstr@ y.name@ + dup strlen lk-gsym
                            let a in
                                a lk-g
                                let as:LkSym in
                                    as.state@ 0 == a 32 lk-g? not and if
                                        2 as.state! si as.from! j as.soindex!
                                        y.info@ as.info! y.size@ as.size! v as.value!
                                        a 80 lk-gflag
                                    end
                                    ret
                                end
                            end
                        end
                    end
                    j 1 + j!
                end
            end
        end
    end
end

#lk-prepare [*] -> [*]
# After the relocations' scan: the symbols the output exports, the
# copies, the commons, the PLT and .dynsym's order, the dynamic strings,
# the dynamic relocations counted, the synthesized sections' sizes.
word lk-prepare
    # (exports)
    0
    let g in
        while g lk-syms @ vec-n < do
            g lk-g
            let gs:LkSym in
                gs.state@ dup 1 == swap 3 == or gs.info@ 4 shr 0 != and
                gs.vis@ dup 0 == swap 3 == or and if
                    lk-kind @ 1 == lk-expall @ or if g 16 lk-gflag
                    else
                        # (a shared library's references, its own definition's
                        # too, as ld's: the library binds to the program's)
                        lk-soundefs @ gs.name@ gs.name_len@ smap_has? nip
                        lk-sodefs @ gs.name@ gs.name_len@ smap_has? nip or if g 16 lk-gflag end
                    end
                end
            end
            g 1 + g!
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
    let g in
        while g lk-syms @ vec-n < do
            g 4 lk-g? g 128 lk-g? not and if g lk-copy-aliases
            elif g 16 lk-g? g 4 lk-g? not and if g lk-weak-alias end
            g 1 + g!
        end
    end
    # (the commons, then the copies, at the end of .bss)
    0
    let g in
        while g lk-syms @ vec-n < do
            g lk-g
            let gs:LkSym in
                gs.state@ 3 == if gs.size@ gs.value@ 1 max lk-bss-add gs.value! end
            end
            g 1 + g!
        end
    end
    0
    let g in
        while g lk-syms @ vec-n < do
            g 4 lk-g? g 128 lk-g? not and if
                g lk-g g lk-g LkSym.size@ dup lk-copy-align lk-bss-add LkSym.copy!
            end
            g 1 + g!
        end
    end
    # (the PLT's entries, .dynsym's symbols)
    0
    let g in
        while g lk-syms @ vec-n < do
            # (a symbol with a GOT entry too jumps through it: no .got.plt
            # slot, no JUMP_SLOT, as ld's .plt.got)
            g 1 lk-g? if
                g lk-g lk-nplt @ LkSym.plt! 1 lk-nplt+!
                g 2 lk-g? g 8 lk-g? not and if g lk-g 0 LkSym.slot!
                else g lk-g lk-njs @ 1 + LkSym.slot! 1 lk-njs+! end
            end
            g 16 lk-g? if
                lk-dsyms @ vec-add
                dup 1 + g lk-g swap LkSym.dynsym!
                lk-dsyms @ swap vec-at as LkDsym g LkDsym.g!
            end
            g 1 + g!
        end
    end
    lk-dsyms @ vec-n lk-ndsym!
    lk-dsym-order
    # (the libraries needed: each name once; one needed only when used,
    # and not used, left out)
    lk-dynstr @ 1 buf-zeros drop
    0
    let si in
        while si lk-sos @ vec-n < do
            si lk-so
            let s:LkSo in
                -1 s.needed!
                s.asneeded@ not s.used@ or if
                    1 0
                    let fresh j in
                        while j si < do
                            j lk-so LkSo.needed@ 0 >= if
                                j lk-so dup LkSo.name@ swap LkSo.name_len@ s.name@ s.name_len@ streq if 0 fresh! end
                            end
                            j 1 + j!
                        end
                        fresh if
                            lk-dynstr @ s.name@ s.name_len@ buf-str s.needed!
                            1 lk-nneed+!
                        end
                    end
                end
            end
            si 1 + si!
        end
    end
    lk-kind @ 1 == lk-pie @ or lk-nneed @ 0 > or lk-dyn!
    lk-soname @ if lk-dynstr @ lk-soname @ lk-cstring-n buf-str lk-sonoff! end
    lk-rpath @ if lk-dynstr @ lk-rpath @ lk-cstring-n buf-str lk-rpoff! end
    0
    let i in
        while i lk-ndsym @ < do
            lk-dsyms @ i vec-at as LkDsym LkDsym.g@ lk-g
            dup LkSym.dynname.addr swap dup LkSym.name@ swap LkSym.name_len@ lk-dynstr @ -rot buf-str !
            i 1 + i!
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
    let d in
        d lk-kind @ 0 == and if LK_INTERP lk-os lk-interp @ strlen 1 + LkOsec.size! end
        d if
            lk-hashst @ 1 band if
                lk-ndsym @ 1 + lk-hash-buckets
                LK_HASH lk-os LkOsec.size.addr swap lk-ndsym @ 1 + + 2 + 4 * !
            end
            lk-hashst @ 2 band if
                LK_GNUHASH lk-os 16 lk-gmw @ 8 * + lk-gnb @ 4 * + lk-ngh @ 4 * + LkOsec.size!
            end
            LK_DYNSYM lk-os lk-ndsym @ 1 + ElfSym.size * LkOsec.size!
            LK_DYNSTR lk-os lk-dynstr @ vec-n LkOsec.size!
            lk-vers @ vec-n if
                LK_VERSYM lk-os lk-ndsym @ 1 + 2 * LkOsec.size!
                LK_VERNEED lk-os lk-nverneed @ lk-vers @ vec-n + 16 * LkOsec.size!
            end
        end
        LK_RELADYN lk-os lk-nrela @ ElfRela.size * LkOsec.size!
        LK_RELAPLT lk-os lk-njs @ ElfRela.size * LkOsec.size!
        lk-nplt @ if LK_PLT lk-os lk-nplt @ 1 + 16 * LkOsec.size! end
        LK_GOT lk-os lk-gotv @ vec-n 8 * LkOsec.size!
        lk-njs @ lk-gotplt-g @ or d and if LK_GOTPLT lk-os lk-njs @ 3 + 8 * LkOsec.size! end
        d if
            0 lk-ndtag!
            0 lk-dynamic
            LK_DYNAMIC lk-os lk-ndtag @ 16 * LkOsec.size!
        end
    end
end

#lk-hash-buckets [* | n:int] -> [* | buckets:int]
# The hash table's buckets for n symbols (as ld chooses them).
word lk-hash-buckets
    let n in
        1
        let best in
            1 best!
            n 3 >= if 3 best! end
            n 17 >= if 17 best! end
            n 37 >= if 37 best! end
            n 67 >= if 67 best! end
            n 97 >= if 97 best! end
            n 131 >= if 131 best! end
            n 197 >= if 197 best! end
            n 263 >= if 263 best! end
            n 521 >= if 521 best! end
            n 1031 >= if 1031 best! end
            n 2053 >= if 2053 best! end
            n 4099 >= if 4099 best! end
            n 8209 >= if 8209 best! end
            n 16411 >= if 16411 best! end
            n 32771 >= if 32771 best! end
            best
        end
    end
end

#lk-elf-hash [*, addr:ptr | n:int] -> [* | h:int]
# The SysV ELF hash of the name.
word lk-elf-hash
    let a n in
        0 0
        let h i in
            while i n < do
                h 4 shl a i + c@ + h!
                h 0xf0000000 band
                let t in
                    t if h t 24 shr bxor h! end
                    h t bnot band h!
                end
                i 1 + i!
            end
            h 0xffffffff band
        end
    end
end

#lk-dtag [*, tag:int | value] -> [*]
# A dynamic section entry: counted (lk-ndtag) or written (when the
# section has its bytes).
word lk-dtag
    let t v in
        LK_DYNAMIC lk-os LkOsec.data@
        dup if as ElfDyn lk-ndtag @ ElfDyn.[] dup t ElfDyn.tag! v ElfDyn.val! else drop end
        1 lk-ndtag+!
    end
end

#lk-dynamic [* | write] -> [*]
# The dynamic section's entries.
word lk-dynamic
    drop
    0
    let si in
        while si lk-sos @ vec-n < do
            si lk-so LkSo.needed@ dup 0 >= if 1 swap lk-dtag else drop end
            si 1 + si!
        end
    end
    lk-soname @ if 14 lk-sonoff @ lk-dtag end
    lk-rpath @ if lk-oldtags @ if 15 else 29 end lk-rpoff @ lk-dtag end
    lk-hashst @ 1 band if 4 LK_HASH lk-os LkOsec.addr@ lk-dtag end
    lk-hashst @ 2 band if 0x6ffffef5 LK_GNUHASH lk-os LkOsec.addr@ lk-dtag end
    lk-vers @ vec-n if
        0x6ffffff0 LK_VERSYM lk-os LkOsec.addr@ lk-dtag
        0x6ffffffe LK_VERNEED lk-os LkOsec.addr@ lk-dtag
        0x6fffffff lk-nverneed @ lk-dtag
    end
    5 LK_DYNSTR lk-os LkOsec.addr@ lk-dtag
    6 LK_DYNSYM lk-os LkOsec.addr@ lk-dtag
    10 LK_DYNSTR lk-os LkOsec.size@ lk-dtag
    11 24 lk-dtag
    lk-kind @ 0 == if 21 0 lk-dtag end
    LK_GOTPLT lk-os LkOsec.size@ if 3 LK_GOTPLT lk-os LkOsec.addr@ lk-dtag end
    lk-njs @ if
        2 LK_RELAPLT lk-os LkOsec.size@ lk-dtag
        20 7 lk-dtag
        23 LK_RELAPLT lk-os LkOsec.addr@ lk-dtag
    end
    lk-nrela @ if
        7 LK_RELADYN lk-os LkOsec.addr@ lk-dtag
        8 LK_RELADYN lk-os LkOsec.size@ lk-dtag
        9 24 lk-dtag
    end
    LK_INIT lk-os LkOsec.size@ if
        25 LK_INIT lk-os LkOsec.addr@ lk-dtag
        27 LK_INIT lk-os LkOsec.size@ lk-dtag
    end
    LK_FINI lk-os LkOsec.size@ if
        26 LK_FINI lk-os LkOsec.addr@ lk-dtag
        28 LK_FINI lk-os LkOsec.size@ lk-dtag
    end
    lk-textrel @ if 22 0 lk-dtag end
    lk-bindnow @ if 8 else 0 end lk-stls @ if 0x10 bor end lk-textrel @ if 4 bor end lk-fx @ bor
    dup if 30 swap lk-dtag else drop end
    lk-bindnow @ if 1 else 0 end lk-pie @ if 0x08000000 bor end lk-f1x @ bor
    dup if 0x6ffffffb swap lk-dtag else drop end
    0 0 lk-dtag
end

#lk-plt-addr [* | g:int] -> [* | addr:int]
# The address of the symbol's PLT entry.
word lk-plt-addr lk-g LkSym.plt@ 1 + 16 * LK_PLT lk-os LkOsec.addr@ + end

#lk-got-pass [* | mode:int] -> [*]
# The GOT's entries: their dynamic relocations counted (mode 1), or the
# entries and their relocations written (2).
word lk-got-pass
    rc.mode!
    0
    let i in
        while i lk-gotv @ vec-n < do
            lk-gotv @ i vec-at as LkGot
            LK_GOT lk-os LkOsec.addr@ i 8 * +
            let e:LkGot at in
                rc.mode @ 2 == if LK_GOT lk-os LkOsec.data@ i 8 * + rc.ptr! end
                e.si@ -1 == if
                    e.g@ rc.g!
                else
                    -1 rc.g! e.g@ rc.oi! e.si@ rc.si!
                end
                e.kind@
                let kd in
                    kd 0 == if
                        rc.g @ 0 >= if rc.g @ lk-dyn-g? else 0 end if
                            at rc.g @ lk-g LkSym.dynsym@ 32 shl 6 bor 0 lk-dynrel
                        else
                            lk-rc-sym
                            rc.mode @ 2 == if rc.ptr @ rc.S @ ! end
                            lk-pic? rc.abs @ not and if at 8 rc.S @ lk-dynrel end
                        end
                    elif kd 3 != if
                        at kd lk-got-tls
                    end
                end
            end
            i 1 + i!
        end
    end
end

#lk-got-tls [*, at | kind:int] -> [*]
# A TLS entry of the GOT (lk-got-cell's kinds): its dynamic relocations
# counted or written, or its value (an executable's offset from the
# thread pointer, the offset in the TLS segment of a pair's second).
word lk-got-tls
    let at kd in
        rc.g @ 0 >= kd 4 != and if rc.g @ lk-dyn-g? else 0 end
        let dyn in
            dyn if rc.g @ lk-g LkSym.dynsym@ 32 shl else 0 end
            let sy in
                kd 4 == if at 16 0 lk-dynrel ret end
                lk-rc-sym
                kd 1 == if
                    dyn if at sy 18 bor 0 lk-dynrel ret end
                    lk-kind @ 1 == if 1 lk-stls! at 18 rc.S @ lk-dtpoff lk-dynrel ret end
                    rc.mode @ 2 == if rc.ptr @ rc.S @ lk-tpoff ! end
                    ret
                end
                kd 2 == if
                    at sy 16 bor 0 lk-dynrel
                    dyn if at 8 + sy 17 bor 0 lk-dynrel ret end
                    rc.mode @ 2 == if rc.ptr @ 8 + rc.S @ lk-dtpoff ! end
                    ret
                end
                dyn if at sy 36 bor 0 lk-dynrel ret end
                at 36 rc.S @ lk-dtpoff lk-dynrel
            end
        end
    end
end

#lk-copy-pass [* | mode:int] -> [*]
# The copy relocations: counted (mode 1) or written (2).
word lk-copy-pass
    rc.mode!
    0
    let g in
        while g lk-syms @ vec-n < do
            g 4 lk-g? g 128 lk-g? not and if
                g lk-g dup LkSym.addr@ swap LkSym.dynsym@ 32 shl 5 bor 0 lk-dynrel
            end
            g 1 + g!
        end
    end
end

# ---- Layout -----------------------------------------------------------------------------

#lk-seg-has? [*, from | to] -> [* | flag:flag]
# One of the output sections from to to - 1 has bytes or room.
word lk-seg-has?
    let a b in
        a
        let k in
            while k b < do
                k lk-os LkOsec.size@ 0 > if 1 ret end
                k 1 + k!
            end
        end
        0
    end
end

#lk-put-os [*, off:int | k:int] -> [* | off:int]
# The output section placed at the file offset (aligned), its address the
# base's plus the offset (and lk-vdelta): the offset after it.
word lk-put-os
    lk-os
    let off os:LkOsec in
        off os.align@ lk-al
        dup os.offset!
        dup lk-base @ + lk-vdelta @ + os.addr!
        os.type@ 8 != if os.size@ + end
    end
end

#lk-layout [*] -> [*]
# The program headers counted, each output section's file offset and
# address: the read-only segment from the ELF header on, the code's and
# the writable one's each at a page of their own (with --small the code
# shares the first).
word lk-layout
    lk-pic? if 0 else 0x400000 end lk-base!
    # (the TLS sections aligned alike: the segment's start aligned)
    LK_TDATA lk-os LkOsec.align@ LK_TBSS lk-os LkOsec.align@ max
    dup LK_TDATA lk-os swap LkOsec.align! LK_TBSS lk-os swap LkOsec.align!
    0
    lk-dyn @ lk-kind @ 0 == and if 2 + end
    1 +
    lk-strip @ 2 != LK_PLT LK_RW lk-seg-has? and if 1 + end
    LK_RW LK_NOS lk-seg-has? if 1 + end
    lk-dyn @ if 1 + end
    LK_TDATA LK_TBSS 1 + lk-seg-has? if 1 + end
    lk-relro-on? if 1 + end
    LK_EHHDR LK_EHFRAME lk-seg-has? if 1 + end
    lk-buildid @ if 1 + LK_BUILDID lk-os BUILD_NOTE LkOsec.size! end
    1 +
    lk-nph!
    0 lk-vdelta!
    ElfHdr.size lk-nph @ ElfPhdr.size * +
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
    let off bss in
        lk-base @ lk-vdelta @ + off + bss LkOsec.align@ lk-al
        bss LkOsec.addr.addr over !
        lk-base @ - lk-vdelta @ - bss swap LkOsec.offset!
        LK_NOS
        let k in
            while k lk-osec @ vec-n < do
                k lk-os
                let os:LkOsec in
                    off os.align@ lk-al
                    dup os.offset!
                    0 os.addr!
                    os.size@ + off!
                end
                k 1 + k!
            end
        end
        off lk-ehsz!
    end
    lk-tls-layout
end

#lk-relro-on? [*] -> [* | flag:flag]
# The output has a PT_GNU_RELRO, which the dynamic loader makes read-only
# once it is relocated (-z norelro: none).
word lk-relro-on? lk-dyn @ lk-relro @ and end

#lk-relro-off [*] -> [* | off:int]
# Where PT_GNU_RELRO ends in the file, the sections placed: .got.plt's end
# with -z now, else after its first three entries (the dynamic loader's),
# as ld's; .got's end without a .got.plt.
word lk-relro-off
    LK_GOTPLT lk-os
    let gp:LkOsec in
        gp.size@ 0 == if LK_GOT lk-os dup LkOsec.offset@ swap LkOsec.size@ + ret end
        gp.offset@ lk-bindnow @ if gp.size@ else 24 end +
    end
end

#lk-rw-relro [* | off:int] -> [* | off':int]
# The writable segment's sections placed after the offset, as ld places
# them: in the file right after the code, in memory at a page of its own
# (lk-vdelta), where PT_GNU_RELRO's part ends at a page's start
# (lk-relro-end): the segment starts that much further, and what its
# alignment leaves goes before .dynamic.
word lk-rw-relro
    let off0 in
        off0 0x1000 lk-al
        let t in
            # (a trial placement from the next page: the relro part's size)
            t LK_RW while dup LK_DATA < do dup >r lk-put-os r> 1 + end drop drop
            lk-relro-off t - 1 LK_RW
            let r m k in
                while k LK_DYNAMIC < do k lk-os LkOsec.align@ m max m! k 1 + k! end
                0x1000 r 0x1000 u% - 0x1000 u%
                let pad in
                    pad m 1 - bnot band t +
                    let ts in
                        ts off0 - 0x1000 u% off0 +
                        let st in
                            ts st - lk-vdelta!
                            st LK_RW while dup LK_DYNAMIC < do dup >r lk-put-os r> 1 + end drop
                            pad ts t - - +
                            LK_DYNAMIC while dup LK_BSS < do dup >r lk-put-os r> 1 + end drop
                            lk-relro-off lk-base @ + lk-vdelta @ + lk-relro-end!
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
    let td:LkOsec tb:LkOsec in
        td.size@ if td.addr@ else tb.addr@ end lk-tlsb!
        lk-tls-end lk-tlsb @ - td.align@ lk-al lk-tlsoff!
    end
end

#lk-tls-end [*] -> [* | addr:int]
# The end of the TLS segment in memory.
word lk-tls-end
    LK_TBSS lk-os LkOsec.size@ if LK_TBSS else LK_TDATA end lk-os dup LkOsec.addr@ swap LkOsec.size@ +
end

#lk-ldef-addr [* | code:int] -> [* | addr]
# The address of a symbol the link defines (lk-linker-sym's code).
word lk-ldef-addr
    let c in
        c 16 >= if
            lk-nsecs @ c 16 - 2 / vec-at as LkNsec
            dup LkNsec.osec@ 1 - lk-os LkOsec.addr@ swap c 1 band if LkNsec.stop@ else LkNsec.start@ end + ret
        end
        c 1 == if LK_GOTPLT lk-os LkOsec.size@ if LK_GOTPLT else LK_GOT end lk-os LkOsec.addr@ ret end
        c 2 == if LK_DYNAMIC lk-os LkOsec.addr@ ret end
        c 3 == c 4 == or if lk-base @ ret end
        c 5 == if LK_INIT lk-os LkOsec.addr@ ret end
        c 6 == if LK_INIT lk-os dup LkOsec.addr@ swap LkOsec.size@ + ret end
        c 7 == if LK_FINI lk-os LkOsec.addr@ ret end
        c 8 == if LK_FINI lk-os dup LkOsec.addr@ swap LkOsec.size@ + ret end
        c 9 == if LK_BSS lk-os dup LkOsec.addr@ swap LkOsec.size@ + ret end
        c 10 == if LK_DATA lk-os dup LkOsec.addr@ swap LkOsec.size@ + ret end
        c 11 == if LK_BSS lk-os LkOsec.addr@ ret end
        c 13 == if lk-tlsb @ ret end
        LK_TEXT lk-os dup LkOsec.addr@ swap LkOsec.size@ +
    end
end

#lk-gaddrs [*] -> [*]
# Each global symbol's address.
word lk-gaddrs
    0
    let g in
        while g lk-syms @ vec-n < do
            g lk-g
            let gs:LkSym in
                gs.state@
                let st in
                    st 1 == if
                        gs.shndx@ 0xfff1 == if gs.value@
                        else gs.from@ gs.shndx@ lk-sec-addr gs.value@ + end
                    elif st 3 == if LK_BSS lk-os LkOsec.addr@ gs.value@ +
                    elif st 4 == if gs.value@ lk-ldef-addr
                    elif g 8 lk-g? if g lk-plt-addr
                    elif g 4 lk-g? g 128 lk-g? not and if LK_BSS lk-os LkOsec.addr@ gs.copy@ +
                    else 0 end
                    gs.addr!
                end
            end
            g 1 + g!
        end
    end
    0
    let g in
        while g lk-syms @ vec-n < do
            g 128 lk-g? if g lk-g dup LkSym.alias@ lk-g LkSym.addr@ LkSym.addr! end
            g 1 + g!
        end
    end
end

#lk-g-shndx [* | g:int] -> [* | shndx:int]
# The output section index of the symbol's definition (0 undefined).
word lk-g-shndx
    dup lk-g
    let g gs:LkSym in
        gs.state@
        let st in
            st 1 == if
                gs.shndx@ 0xfff1 == if 0xfff1 ret end
                gs.from@ lk-obj LkObj.places@ gs.shndx@ LkPlace.[] LkPlace.osec@
                dup 0 <= if drop 0 ret end
                1 - lk-os LkOsec.index@ ret
            end
            st 3 == g 4 lk-g? or if LK_BSS lk-os LkOsec.index@ ret end
            st 4 == if
                # (the ends of .data and .bss: in a section, which the load
                # moves)
                gs.value@
                let c in
                    c 16 >= if lk-nsecs @ c 16 - 2 / vec-at as LkNsec LkNsec.osec@ 1 -
                    elif c 9 == c 11 == or if LK_BSS elif c 10 == if LK_DATA else -1 end
                    dup 0 < if drop 0xfff1 ret end
                    lk-os LkOsec.index@ dup 0 == if drop LK_TEXT lk-os LkOsec.index@ end
                end
                ret
            end
            0
        end
    end
end

# ---- Symbol tables ------------------------------------------------------------------------

#elf-sym! [*, sym:ElfSym, name:int, info:int, other:int, shndx:int, value | size:int] -> [*]
# The symbol written.
word elf-sym!
    let s:ElfSym no inf oth shn val sz in
        no s.name! inf s.info! oth s.other! shn s.shndx! val s.value! sz s.size!
    end
end

#elf-rela! [*, rela:ElfRela, offset:int, info:int | addend:int] -> [*]
# The relocation written.
word elf-rela! let r:ElfRela o i a in o r.offset! i r.info! a r.addend! end end

#lk-symout [*, name, info:int, other:int, shndx:int, value | size:int] -> [*]
# A symbol added to .symtab.
word lk-symout
    let no inf oth shn val sz in
        lk-symtab @ vec-add lk-symtab @ swap vec-at as ElfSym
        dup no ElfSym.name! dup inf ElfSym.info! dup oth ElfSym.other! dup shn ElfSym.shndx! dup val ElfSym.value! sz ElfSym.size!
    end
end

#lk-gsymout [*, g:int | bind:int] -> [*]
# The global symbol added to .symtab, with the binding (-1: its own).
word lk-gsymout
    over lk-g
    let g bind gs:LkSym in
        lk-strtab @ gs.name@ gs.name_len@ buf-str
        gs.state@
        let no st in
            st 1 == st 3 == or st 4 == or g 4 lk-g? or if
                st 3 == if 0x11 elif st 4 == if 0 else gs.info@ end
                bind 0 >= if 15 band bind 4 shl bor end
                let inf in
                    no inf gs.vis@ g lk-g-shndx g lk-gvalue gs.size@ lk-symout
                end
            else
                g 64 lk-g? if 0x10 else 0x20 end gs.info@ 15 band bor
                let inf in
                    no inf 0 0 g 8 lk-g? if gs.addr@ else 0 end 0 lk-symout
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
    let oi in
        while oi lk-objs @ vec-n < do
            oi lk-obj
            let o:LkObj in
                1
                let k in
                    while k o.first@ < do
                        o k lk-sym
                        let s:ElfSym in
                            s.info@ 15 band s.shndx@
                            let ty shn in
                                ty 4 == if
                                    lk-strtab @ o s lk-sym-name buf-str 4 0 0xfff1 0 0 lk-symout
                                elif ty 3 == shn 0 == or if
                                elif shn 0xfff1 == if
                                    lk-strtab @ o s lk-sym-name buf-str s.info@ s.other@ 0xfff1 s.value@ s.size@ lk-symout
                                elif shn 0xff00 < if
                                    o.places@ shn LkPlace.[] LkPlace.osec@
                                    dup 0 > if 1 - lk-os LkOsec.index@ else drop 0 end
                                    let osx in
                                        osx if
                                            lk-strtab @ o s lk-sym-name buf-str s.info@ s.other@ osx
                                            oi shn lk-sec-addr s.value@ + ty 6 == if lk-dtpoff end s.size@ lk-symout
                                        end
                                    end
                                end
                            end
                        end
                        k 1 + k!
                    end
                end
            end
            oi 1 + oi!
        end
    end
    # (hidden symbols and the link's are local in the output)
    0
    let g in
        while g lk-syms @ vec-n < do
            g lk-g
            let gs:LkSym in
                gs.state@ dup 1 == swap 3 == or gs.vis@ dup 1 == swap 2 == or and
                gs.state@ 4 == or if g 0 lk-gsymout end
            end
            g 1 + g!
        end
    end
    lk-symtab @ vec-n lk-nlocal!
    0
    let g in
        while g lk-syms @ vec-n < do
            g lk-g
            let gs:LkSym in
                gs.state@ dup 1 == swap 3 == or gs.vis@ dup 1 == swap 2 == or and
                gs.state@ 4 == or not if g -1 lk-gsymout end
            end
            g 1 + g!
        end
    end
end

#lk-dynsym-write [*] -> [*]
# .dynsym's entries, the hash table, .dynstr.
word lk-dynsym-write
    LK_DYNSYM lk-os LkOsec.data@
    let d in
        0
        let i in
            while i lk-ndsym @ < do
                lk-dsyms @ i vec-at as LkDsym LkDsym.g@
                dup lk-g d i 1 + ElfSym.[]
                let g gs:LkSym e:ElfSym in
                    gs.dynname@ e.name!
                    gs.state@
                    let st in
                        st 1 == st 3 == or st 4 == or g 4 lk-g? or if
                            st 3 == if 0x11 elif st 4 == if 0x10 else gs.info@ end e.info!
                            gs.vis@ e.other!
                            g lk-g-shndx e.shndx!
                            g lk-gvalue e.value!
                            gs.size@ e.size!
                        else
                            g 64 lk-g? if 0x10 else 0x20 end gs.info@ 15 band bor e.info!
                            g 8 lk-g? if gs.addr@ e.value! end
                        end
                    end
                end
                i 1 + i!
            end
        end
    end
    lk-hashst @ 2 band if lk-gnu-hash-write end
    lk-vers @ vec-n if lk-versions-write end
    lk-hashst @ 1 band if lk-sysv-hash-write end
    LK_DYNSTR lk-os LkOsec.data@ lk-dynstr @ @ lk-dynstr @ vec-n memcpy 2drop
end

#lk-sysv-hash-write [*] -> [*]
# The SysV hash table (DT_HASH).
word lk-sysv-hash-write
    lk-ndsym @ 1 + dup lk-hash-buckets LK_HASH lk-os LkOsec.data@
    let nc nb h in
        h nb u32! h 4 + nc u32!
        1
        let i in
            while i nc < do
                lk-dsyms @ i 1 - vec-at as LkDsym LkDsym.g@ lk-g dup LkSym.name@ swap LkSym.name_len@ lk-elf-hash nb u%
                4 * h 8 + +
                let b in
                    h 8 + nb 4 * + i 4 * + b u32@ u32!
                    b i u32!
                end
                i 1 + i!
            end
        end
    end
end

#lk-gnu-hash [*, addr:ptr | n:int] -> [* | h:int]
# The GNU hash of the name (DT_GNU_HASH's).
word lk-gnu-hash
    let a n in
        5381 0
        let h i in
            while i n < do
                h 33 * a i + c@ + 0xffffffff band h!
                i 1 + i!
            end
            h
        end
    end
end

#lk-ghashed? [* | g:int] -> [* | flag:flag]
# The symbol is one DT_GNU_HASH finds: defined in the output, or a
# function whose address is its PLT entry.
word lk-ghashed?
    dup lk-g LkSym.state@
    let g st in
        st 1 == st 3 == or st 4 == or g 4 lk-g? or g 8 lk-g? or
    end
end

#lk-dsym-order [*] -> [*]
# .dynsym's order, as DT_GNU_HASH needs it: the symbols it does not find
# first, then the others by their hash's bucket; each symbol's index in
# .dynsym (+104), the hash table's size (lk-ngh hashed symbols, lk-gnb
# buckets, lk-gmw words of its Bloom filter, lk-gsh its shift).
word lk-dsym-order
    lk-ndsym @ 0 0
    let n nh i in
        while i n < do
            lk-dsyms @ i vec-at as LkDsym
            let r:LkDsym in
                r.g@ lk-ghashed? if
                    r.g@ lk-g dup LkSym.name@ swap LkSym.name_len@ lk-gnu-hash r.hash!
                    nh 1 + nh!
                else
                    -1 r.hash!
                end
            end
            i 1 + i!
        end
        nh lk-ngh!
        nh lk-hash-buckets lk-gnb!
        # (the Bloom filter: a word for each 64 symbols or so, a power of 2)
        6 while 1 over 3 - shl nh < do 1 + end
        dup lk-gsh! 1 swap 6 - shl lk-gmw!
        n LkDsym.size * LkDsym.size max lk-z lk-gnb @ 1 + 8 * lk-z n nh -
        let tmp cnt nu in
            # (the buckets' starts, after the symbols not hashed)
            0
            let j in
                while j n < do
                    lk-dsyms @ j vec-at as LkDsym LkDsym.hash@
                    dup -1 != if lk-gnb @ u% 1 + 8 * cnt + 1 +! else drop end
                    j 1 + j!
                end
            end
            nu 0
            let acc b in
                while b lk-gnb @ < do
                    cnt b 1 + 8 * + @
                    cnt b 1 + 8 * + acc !
                    acc + acc!
                    b 1 + b!
                end
            end
            0 0
            let j u in
                while j n < do
                    lk-dsyms @ j vec-at as LkDsym
                    let r:LkDsym in
                        r.hash@ -1 == if
                            u
                            u 1 + u!
                        else
                            cnt r.hash@ lk-gnb @ u% 1 + 8 * +
                            dup @ swap 1 +!
                        end
                        tmp swap LkDsym.[]
                        dup r.g@ LkDsym.g! r.hash@ LkDsym.hash!
                    end
                    j 1 + j!
                end
            end
            lk-dsyms @ @ tmp n LkDsym.size * memcpy 2drop
            0
            let j in
                while j n < do
                    lk-dsyms @ j vec-at as LkDsym LkDsym.g@ lk-g j 1 + LkSym.dynsym!
                    j 1 + j!
                end
            end
            tmp hfree cnt hfree
        end
    end
end

#lk-gnu-hash-write [*] -> [*]
# The GNU hash table (DT_GNU_HASH): its header, Bloom filter, buckets and
# chains, for .dynsym's symbols from the first one it hashes.
word lk-gnu-hash-write
    LK_GNUHASH lk-os LkOsec.data@ lk-gnb @ lk-gmw @ lk-ngh @ lk-ndsym @ 1 + lk-ngh @ -
    let h nb mw nh off in
        h nb u32! h 4 + off u32! h 8 + mw u32! h 12 + lk-gsh @ u32!
        h 16 + h 16 + mw 8 * + dup nb 4 * +
        let bl bk ch in
            0
            let i in
                while i nh < do
                    lk-dsyms @ off 1 - i + vec-at as LkDsym LkDsym.hash@
                    let hv in
                        bl hv 6 shr mw 1 - band 8 * +
                        dup @ 1 hv 63 band shl bor 1 hv lk-gsh @ shr 63 band shl bor !
                        hv nb u%
                        let b in
                            bk b 4 * + u32@ 0 == if bk b 4 * + off i + u32! end
                            i 1 + nh == if 1 else
                                lk-dsyms @ off i + vec-at as LkDsym LkDsym.hash@ nb u% b !=
                            end
                            hv 1 bnot band bor
                            ch i 4 * + swap u32!
                        end
                    end
                    i 1 + i!
                end
            end
        end
    end
end

#lk-so-version [*, si:int | k:int] -> [*, addr:ptr | n:int]
# The version the shared library gives its dynamic symbol k (its
# .gnu.version's, named in .gnu.version_d): 0 0 for none (or the base
# version).
word lk-so-version
    let si k in
        si lk-so
        let s:LkSo in
            s.versions@ 0 == s.verdefs@ 0 == or if 0 0 ret end
            s.versions@ k 2 * + u16@ 0x7fff band
            let v in
                v 2 < if 0 0 ret end
                s.verdefs@ 0
                let d:ElfVerdef j in
                    while j s.nverdef@ < do
                        d.index@ v == if
                            d.flags@ 1 band if 0 0 ret end
                            s.symstr@ d d.aux@ + u32@ + dup strlen ret
                        end
                        d.next@ 0 == if 0 0 ret end
                        d d.next@ + d!
                        j 1 + j!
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
    let i in
        while i lk-ndsym @ < do
            lk-dsyms @ i vec-at as LkDsym LkDsym.g@ lk-g
            let gs:LkSym in
                1 gs.version!
                gs.state@ 2 == if
                    gs.from@ dup lk-so LkSo.needed@ 0 >= if gs.soindex@ lk-so-version else drop 0 0 end
                    let va vn in
                        vn if gs.from@ va vn lk-ver-index gs.version! end
                    end
                end
            end
            i 1 + i!
        end
    end
    0 lk-nverneed!
    0
    let si in
        while si lk-sos @ vec-n < do
            0
            let j in
                while j lk-vers @ vec-n < do
                    lk-vers @ j vec-at as LkVer LkVer.so@ si == if 1 lk-nverneed+! break end
                    j 1 + j!
                end
            end
            si 1 + si!
        end
    end
end

#lk-ver-index [*, si:int, addr:ptr | n:int] -> [* | ndx:int]
# The version index of the library's version of the name: its lk-vers
# record's, made when there is none.
word lk-ver-index
    let si a n in
        0
        let j in
            while j lk-vers @ vec-n < do
                lk-vers @ j vec-at as LkVer
                let r:LkVer in
                    r.so@ si == r.name@ r.name_len@ a n streq and if r.index@ ret end
                end
                j 1 + j!
            end
        end
        lk-vers @ vec-add lk-vers @ swap vec-at as LkVer
        let r:LkVer in
            si r.so! a r.name! n r.name_len!
            lk-vers @ vec-n 1 + r.index!
            lk-dynstr @ a n buf-str r.dynname!
            r.index@
        end
    end
end

#lk-versions-write [*] -> [*]
# .gnu.version (each .dynsym symbol's version index) and .gnu.version_r
# (for each library, its versions the output needs).
word lk-versions-write
    LK_VERSYM lk-os LkOsec.data@
    let vs in
        0
        let i in
            while i lk-ndsym @ < do
                vs i 1 + 2 * + lk-dsyms @ i vec-at as LkDsym LkDsym.g@ lk-g LkSym.version@ u16!
                i 1 + i!
            end
        end
    end
    LK_VERNEED lk-os LkOsec.data@ 0 0
    let p left si in
        lk-nverneed @ left!
        while si lk-sos @ vec-n < do
            0
            let cnt in
                0
                let j in
                    while j lk-vers @ vec-n < do
                        lk-vers @ j vec-at as LkVer LkVer.so@ si == if cnt 1 + cnt! end
                        j 1 + j!
                    end
                end
                cnt if
                    left 1 - left!
                    p as ElfVerneed
                    let n:ElfVerneed in
                        1 n.version! cnt n.cnt! si lk-so LkSo.needed@ n.file! ElfVerneed.size n.aux!
                        left if ElfVerneed.size cnt ElfVernaux.size * + else 0 end n.next!
                    end
                    p ElfVerneed.size + p!
                    0
                    let j in
                        while j lk-vers @ vec-n < do
                            lk-vers @ j vec-at as LkVer
                            let r:LkVer in
                                r.so@ si == if
                                    cnt 1 - cnt!
                                    p as ElfVernaux
                                    let a:ElfVernaux in
                                        r.name@ r.name_len@ lk-elf-hash a.hash!
                                        r.index@ a.other! r.dynname@ a.name!
                                        cnt if ElfVernaux.size else 0 end a.next!
                                    end
                                    p ElfVernaux.size + p!
                                end
                            end
                            j 1 + j!
                        end
                    end
                end
            end
            si 1 + si!
        end
    end
end

#lk-plt-write [*] -> [*]
# The PLT (its first entry calls the dynamic loader; each other one jumps
# through its .got.plt slot, at first to its own push), .got.plt, and
# .rela.plt's JUMP_SLOT relocations.
word lk-plt-write
    LK_PLT lk-os dup LkOsec.addr@ swap LkOsec.data@ LK_GOTPLT lk-os dup LkOsec.addr@ swap LkOsec.data@ LK_RELAPLT lk-os LkOsec.data@
    let pv pd gv gd rp in
        gd LK_DYNAMIC lk-os LkOsec.addr@ !
        lk-nplt @ 0 == if ret end
        pd 0x35ff u16! pd 2 + gv 8 + pv 6 + - u32!
        pd 6 + 0x25ff u16! pd 8 + gv 16 + pv 12 + - u32!
        pd 12 + 0x00401f0f u32!
        0
        let g in
            while g lk-syms @ vec-n < do
                g 1 lk-g? if
                    g lk-g dup LkSym.plt@ swap LkSym.slot@ 1 -
                    let i js in
                        pv i 1 + 16 * + pd i 1 + 16 * +
                        let e ed in
                            ed 0x25ff u16!
                            js 0 < if
                                ed 2 + g lk-g LkSym.got@ 1 - 8 * LK_GOT lk-os LkOsec.addr@ + e 6 + - u32!
                                ed 6 + "660f1f4400000f1f4000" lk-hex
                            else
                                gv js 3 + 8 * +
                                let slot in
                                    ed 2 + slot e 6 + - u32!
                                    ed 6 + 0x68 c! ed 7 + js u32!
                                    ed 11 + 0xe9 c! ed 12 + pv e 16 + - u32!
                                    gd js 3 + 8 * + e 6 + !
                                    rp js ElfRela.[]
                                    slot g lk-g LkSym.dynsym@ 32 shl 7 bor 0 elf-rela!
                                end
                            end
                        end
                    end
                end
                g 1 + g!
            end
        end
    end
end

#lk-hex [*, dst:ptr, addr:ptr | n:int] -> [*]
# The bytes the hexadecimal text spells written at dst.
word lk-hex
    let d a n in
        0
        let i in
            while i 1 + n < do
                a i + c@ lk-hexdig 4 shl a i + 1 + c@ lk-hexdig bor
                d i 2 / + swap c!
                i 2 + i!
            end
        end
    end
end

#lk-hexdig [* | c:int] -> [* | x:int]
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
    LkStart.size lk-z lk-hold as LkStart
    let b:LkStart in
        b.hdr.addr "7f454c46020101" lk-hex
        1 b.hdr.type! 62 b.hdr.machine! 1 b.hdr.version!
        b.sh.offset b.hdr.shoff!
        ElfHdr.size b.hdr.ehsize! ElfShdr.size b.hdr.shentsize! 6 b.hdr.shnum! 5 b.hdr.shstrndx!
        b.code.addr "31ed4989d15e4889e24883e4f0505445 31c031c9488d3d00000000ff1500000000f4" lk-hex-ws
        # (the relocations: main's address, __libc_start_main's GOT entry)
        0 b.rela[] 23 2 32 shl 2 bor -4 elf-rela!
        1 b.rela[] 29 3 32 shl 41 bor -4 elf-rela!
        # (the symbols: _start, main, __libc_start_main)
        1 b.sym[] 1 0x12 0 1 0 34 elf-sym!
        2 b.sym[] 8 0x10 0 0 0 0 elf-sym!
        3 b.sym[] 13 0x12 0 0 0 0 elf-sym!
        b.str.addr
        dup 1 + "_start" memcpy 2drop
        dup 8 + "main" memcpy 2drop
        13 + "__libc_start_main" memcpy 2drop
        b.shstr.addr
        dup 1 + ".text" memcpy 2drop
        dup 7 + ".rela.text" memcpy 2drop
        dup 18 + ".symtab" memcpy 2drop
        dup 26 + ".strtab" memcpy 2drop
        34 + ".shstrtab" memcpy 2drop
        1 b.sh[] 1 1 6 0 b.code.offset 34 0 0 16 0 lk-shdr-out
        2 b.sh[] 7 4 0x40 0 b.rela.offset 48 3 1 8 24 lk-shdr-out
        3 b.sh[] 18 2 0 0 b.sym.offset 96 4 1 8 24 lk-shdr-out
        4 b.sh[] 26 3 0 0 b.str.offset 31 0 0 1 0 lk-shdr-out
        5 b.sh[] 34 3 0 0 b.shstr.offset 44 0 0 1 0 lk-shdr-out
        b.hdr.addr LkStart.size "<l2s's start>" lk-cstring lk-add-obj
    end
end

#lk-hex-ws [*, dst:ptr, addr:ptr | n:int] -> [*]
# lk-hex, the blanks in the text skipped.
word lk-hex-ws
    let d a n in
        n lk-z
        0 0
        let t i m in
            while i n < do
                a i + c@ 32 != if t m + a i + c@ c! m 1 + m! end
                i 1 + i!
            end
            d t m lk-hex
            t hfree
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
    LK_EHFRAME lk-os LkOsec.size@ 0 == if ret end
    LK_EHFRAME lk-os LkOsec.size.addr dup @ 4 lk-al 4 + !
    0 0
    let nf i in
        while i lk-ehv @ vec-n < do
            lk-ehv @ i vec-at as LkEh dup LkEh.data@ dup rot LkEh.size@ +
            let p e in
                while p 8 + e <= if p u32@ else 0 end do
                    p 4 + u32@ if nf 1 + nf! end
                    p dup u32@ + 4 + p!
                end
            end
            i 1 + i!
        end
        LK_EHHDR lk-os nf 8 * 12 + LkOsec.size!
    end
end

#lk-leb-skip [* | p] -> [* | p']
# The address after the LEB128 number.
word lk-leb-skip while dup c@ 128 band do 1 + end 1 + end

#lk-eh-size [* | enc:int] -> [* | bytes:int]
# How many bytes a DW_EH_PE_* encoding's value has (0: not a fixed size).
word lk-eh-size
    dup 0x50 == if drop 0 ret end
    7 band
    dup 0 == over 4 == or if drop 8 ret end
    dup 3 == if drop 4 ret end
    2 == if 2 else 0 end
end

#lk-eh-enc [* | cie] -> [* | enc:int]
# How the CIE's FDEs have their function's address (DW_EH_PE_*); -1 when
# it cannot be told.
word lk-eh-enc
    dup 8 + c@ swap 9 + dup dup strlen + 1 +
    let ver aug p in
        ver 1 != ver 3 != and if -1 ret end
        aug c@ 0 == if 0 ret end
        aug c@ 'z' != if -1 ret end
        p lk-leb-skip lk-leb-skip p!
        ver 1 == if p 1 + else p lk-leb-skip end p!
        p lk-leb-skip p!
        while aug 1 + aug! aug c@ do
            aug c@ 'R' == if p c@ ret end
            aug c@ 'L' == if p 1 + p!
            elif aug c@ 'P' == if
                p c@ lk-eh-size dup 0 == if drop -1 ret end
                p + 1 + p!
            elif aug c@ 'S' != aug c@ 'B' != and if -1 ret end
        end
        0
    end
end

#lk-sift [*, a, i:int | n:int] -> [*]
# The heap's number i moved down to its place among the n.
word lk-sift
    let a i n in
        while i 2 * 1 + n < do
            i 2 * 1 +
            let c in
                c 1 + n < if
                    a c 1 + 8 * + @ a c 8 * + @ > if c 1 + c! end
                end
                a i 8 * + a c 8 * +
                let x y in
                    x @ y @ >= if ret end
                    x @ y @ x swap ! y swap !
                end
                c i!
            end
        end
    end
end

#lk-sort [*, a | n:int] -> [*]
# The n numbers sorted (a heap sort).
word lk-sort
    dup 2 /
    let a n i in
        while i 0 > do i 1 - i! a i n lk-sift end
        while n 1 > do
            n 1 - n!
            a @ a n 8 * + @ a swap ! a n 8 * + swap !
            a 0 n lk-sift
        end
    end
end

#lk-eh-fde [*, p | va] -> [*, entry | what]
# The FDE at p (at the address va in the output): 1 and its entry (its
# function's address in the high half, both from .eh_frame_hdr), 0 when
# its function is not in the output, -1 when it cannot be read.
word lk-eh-fde
    over 4 + dup u32@ - lk-eh-enc
    let p va enc in
        enc 0x70 band 0 != enc 0x70 band 0x10 != and enc 128 band or
        enc lk-eh-size 4 < or if 0 -1 ret end
        enc lk-eh-size 8 == if p 16 + @ p 8 + @
        elif p 12 + u32@ p 8 + u32@ enc 8 band if 32 shl 32 sar end
        enc 0x70 band if va 8 + + end
        LK_TEXT lk-os dup LkOsec.addr@ swap LkOsec.size@ over +
        let len pc t te in
            len 0 == pc t < or pc te >= or if 0 0 ret end
            LK_EHHDR lk-os LkOsec.addr@
            pc over - 32 shl va rot - 0xffffffff band bor 1
        end
    end
end

#lk-eh-write [*] -> [*]
# .eh_frame_hdr written, .eh_frame's bytes in place and relocated: its
# table, or without one (the unwinder reads .eh_frame then) when an FDE
# cannot be read.  A gap between two objects' sections, which would end
# them there, is made the last record's before it.
word lk-eh-write
    LK_EHHDR lk-os LkOsec.size@ 0 == if ret end
    LK_EHHDR lk-os dup LkOsec.data@ swap LkOsec.addr@ LK_EHFRAME lk-os dup LkOsec.data@ swap LkOsec.addr@
    let hd ha ed ea in
        0 0 0 0 0
        let n bad last pend i in
            while i lk-ehv @ vec-n < do
                lk-ehv @ i vec-at as LkEh dup LkEh.off@ dup rot LkEh.size@ +
                let o e in
                    last if last dup u32@ o pend - + u32! end
                    0 last!
                    while o 8 + e <= if ed o + u32@ else 0 end do
                        ed o +
                        let p in
                            p u32@ 0xffffffff == if 1 bad! e o! 0 last!
                            else
                                p 4 + u32@ if
                                    p ea o + lk-eh-fde
                                    dup 1 == if drop hd 12 + n 8 * + swap ! n 1 + n!
                                    else 0 < if 1 bad! end drop end
                                end
                                p last!
                                o p u32@ + 4 + o!
                            end
                        end
                    end
                    o e != if 0 last! end
                    e pend!
                end
                i 1 + i!
            end
            last if last dup u32@ LK_EHFRAME lk-os LkOsec.size@ 4 - pend - + u32! end
            hd 1 c! hd 1 + 0x1b c!
            hd 4 + ea ha 4 + - u32!
            bad if
                hd 2 + 0xffff u16!
                hd 8 + LK_EHHDR lk-os LkOsec.size@ 8 - memzero
                LK_EHHDR lk-os 8 LkOsec.size!
                ret
            end
            hd 2 + 0x3b03 u16!
            hd 8 + n u32!
            LK_EHHDR lk-os n 8 * 12 + LkOsec.size!
            hd 12 + n lk-sort
            0
            let j in
                while j n < do
                    hd 12 + j 8 * + dup @ dup 32 shr swap 32 shl bor !
                    j 1 + j!
                end
            end
        end
    end
end

# ---- The output file --------------------------------------------------------------------

#lk-ph [*, p, type:int, flags:int, off:int, vaddr:int, filesz:int, memsz:int | align:int] -> [* | p']
# A program header written: the address after it.
word lk-ph
    let p:ElfPhdr ty fl off va fs ms al in
        ty p.type! fl p.flags! off p.offset! va p.vaddr! va p.paddr!
        fs p.filesz! ms p.memsz! al p.align!
        p ElfPhdr.size +
    end
end

#lk-range-end [*, from, to | mem] -> [* | end]
# The end of the output sections from to to - 1: in the file (the
# largest offset plus size; NOBITS ones not), or in memory (mem).
word lk-range-end
    let a b mem in
        0 a
        let e k in
            while k b < do
                k lk-os
                let os:LkOsec in
                    mem if
                        os.addr@ os.size@ + e max e!
                    else
                        os.type@ 8 != if os.offset@ os.size@ + e max e! end
                    end
                end
                k 1 + k!
            end
            e
        end
    end
end

#lk-phdrs [* | buf] -> [*]
# The program headers.
word lk-phdrs
    ElfHdr.size + lk-base @ lk-nph @ ElfPhdr.size *
    let p base phs in
        lk-dyn @ lk-kind @ 0 == and if
            p 6 4 64 base 64 + phs phs 8 lk-ph p!
            LK_INTERP lk-os
            let os:LkOsec in p 3 4 os.offset@ os.addr@ os.size@ dup 1 lk-ph p! end
        end
        lk-strip @ 2 == if
            0 LK_RW 0 lk-range-end
            let e in p 1 5 0 base e e 0x1000 lk-ph p! end
        else
            0 LK_PLT 0 lk-range-end 64 phs + max
            let e in p 1 4 0 base e e 0x1000 lk-ph p! end
            LK_PLT LK_RW lk-seg-has? if
                LK_PLT lk-os LkOsec.offset@ LK_PLT LK_RW 0 lk-range-end
                let s e in p 1 5 s base s + e s - dup 0x1000 lk-ph p! end
            end
        end
        LK_RW LK_NOS lk-seg-has? if
            LK_RW lk-os LkOsec.offset@ LK_RW LK_BSS 0 lk-range-end LK_RW LK_NOS 1 lk-range-end
            let s e me in
                e s max e!
                p 1 6 s base lk-vdelta @ + s + e s - me base lk-vdelta @ + s + - 0x1000 lk-ph p!
            end
        end
        lk-dyn @ if
            LK_DYNAMIC lk-os
            let os:LkOsec in p 2 6 os.offset@ os.addr@ os.size@ dup 8 lk-ph p! end
        end
        LK_TDATA LK_TBSS 1 + lk-seg-has? if
            LK_TDATA lk-os LK_TBSS lk-os
            let td:LkOsec tb in
                p 7 4 td.size@ if td else tb end LkOsec.offset@ lk-tlsb @ td.size@
                lk-tls-end lk-tlsb @ - td.align@ lk-ph p!
            end
        end
        LK_EHHDR LK_EHFRAME lk-seg-has? if
            LK_EHHDR lk-os
            let os:LkOsec in p 0x6474e550 4 os.offset@ os.addr@ os.size@ dup 4 lk-ph p! end
        end
        lk-buildid @ if
            LK_BUILDID lk-os
            let os:LkOsec in p 4 4 os.offset@ os.addr@ os.size@ dup 4 lk-ph p! end
        end
        p 0x6474e551 6 0 0 0 0 16 lk-ph p!
        lk-relro-on? if
            LK_RW lk-os
            let os:LkOsec in
                lk-relro-end @ os.addr@ -
                let sz in p 0x6474e552 4 os.offset@ os.addr@ sz sz 1 lk-ph p! end
            end
        end
    end
end

#lk-shdr-out [*, at, name, type:int, flags:int, addr:int, off, size:int, link:int, info:int, align:int | entsize:int] -> [*]
# A section header written.
word lk-shdr-out
    let at:ElfShdr nm ty fl ad off sz ln inf al es in
        nm at.name! ty at.type! fl at.flags! ad at.addr! off at.offset!
        sz at.size! ln at.link! inf at.info! al at.addralign! es at.entsize!
    end
end

#lk-write-file [*, cpath:ptr, addr:ptr, n:int | mode:int] -> [* | ok:flag]
# The bytes written to the file (made again: a running program's file is
# left to it), with the mode.
word lk-write-file
    let p a n md in
        p syscall.unlink drop
        p 0x241 md syscall.open
        dup 0 < if drop 0 ret end
        let fd in
            0
            let i in
                while i n < do
                    fd a i + n i - syscall.write
                    dup 0 <= if drop fd syscall.close drop 0 ret end
                    i + i!
                end
            end
            fd syscall.close drop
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
    let ix in
        0
        let k in
            while k lk-osec @ vec-n < do
                k lk-os
                let os:LkOsec in
                    os.size@ 0 > if ix os.index! ix 1 + ix! end
                end
                k 1 + k!
            end
        end
        lk-strip @ not if lk-build-symtab end
        lk-shstr @ 1 buf-zeros drop
        0
        let k in
            while k lk-osec @ vec-n < do
                k lk-os
                let os:LkOsec in
                    os.index@ if lk-shstr @ os.name@ os.name_len@ buf-str os.shname! end
                end
                k 1 + k!
            end
        end
        lk-shstr @ ".symtab" buf-str lk-shstr @ ".strtab" buf-str lk-shstr @ ".shstrtab" buf-str
        lk-ehsz @ 8 lk-al
        let nsym nstr nsh symoff in
            symoff lk-strip @ if 0 else lk-symtab @ vec-n ElfSym.size * end +
            dup lk-strtab @ vec-n lk-strip @ if drop 0 end +
            dup lk-shstr @ vec-n + 8 lk-al
            lk-strip @ if ix 1 + else ix 3 + end
            let stroff shoff2 shoff shnum in
                shoff shnum ElfShdr.size * +
                # (a mapping of its own: the kernel's zeros, not written again over
                # megabytes of a heap block used before)
                dup own-map dup 0 < if "out of memory" l2s-die end
                let total buf in
                    # (each section's bytes, in the file's)
                    0
                    let k in
                        while k lk-osec @ vec-n < do
                            k lk-os
                            let os:LkOsec in
                                os.type@ 8 != if buf os.offset@ + os.data! end
                            end
                            k 1 + k!
                        end
                    end
                    lk-copy-inputs
                    2 lk-relocs
                    2 lk-got-pass
                    2 lk-copy-pass
                    lk-eh-write
                    lk-rela @ vec-n lk-nrela @ != if "internal error: the dynamic relocations miscounted" lk-error end
                    LK_RELADYN lk-os LkOsec.data@ lk-rela @ @ lk-rela @ vec-n ElfRela.size * memcpy 2drop
                    lk-dyn @ if
                        lk-kind @ 0 == if LK_INTERP lk-os LkOsec.data@ lk-interp @ dup strlen memcpy 2drop end
                        lk-dynsym-write
                        0 lk-ndtag! 1 lk-dynamic
                    end
                    LK_GOTPLT lk-os LkOsec.size@ lk-nplt @ or if lk-plt-write end
                    lk-strip @ not if
                        buf symoff + lk-symtab @ @ lk-symtab @ vec-n ElfSym.size * memcpy 2drop
                        buf stroff + lk-strtab @ @ lk-strtab @ vec-n memcpy 2drop
                    end
                    buf shoff2 + lk-shstr @ @ lk-shstr @ vec-n memcpy 2drop
                    # (the ELF header)
                    buf "7f454c46020101" lk-hex
                    buf as ElfHdr
                    let h:ElfHdr in
                        lk-pic? if 3 else 2 end h.type! 62 h.machine! 1 h.version!
                        lk-entry h.entry! ElfHdr.size h.phoff! shoff h.shoff!
                        ElfHdr.size h.ehsize! ElfPhdr.size h.phentsize! lk-nph @ h.phnum!
                        ElfShdr.size h.shentsize! shnum h.shnum! shnum 1 - h.shstrndx!
                    end
                    buf lk-phdrs
                    # (the section headers)
                    0
                    let k in
                        while k lk-osec @ vec-n < do
                            k lk-os
                            let os:LkOsec in
                                os.index@ if
                                    buf shoff + os.index@ ElfShdr.[]
                                    os.shname@ os.type@ os.flags@
                                    os.flags@ 2 band if os.addr@ else 0 end
                                    os.offset@ os.size@
                                    k lk-shlink k lk-shinfo
                                    os.align@ os.entsize@ lk-shdr-out
                                end
                            end
                            k 1 + k!
                        end
                    end
                    lk-strip @ not if
                        buf shoff + ix ElfShdr.[] nsym 2 0 0 symoff lk-symtab @ vec-n ElfSym.size *
                        ix 1 + lk-nlocal @ 8 24 lk-shdr-out
                        buf shoff + ix 1 + ElfShdr.[] nstr 3 0 0 stroff lk-strtab @ vec-n 0 0 1 0 lk-shdr-out
                    end
                    buf shoff + shnum 1 - ElfShdr.[] nsh 3 0 0 shoff2 lk-shstr @ vec-n 0 0 1 0 lk-shdr-out
                    lk-buildid @ if buf total LK_BUILDID lk-os LkOsec.data@ build-id! end
                    lk-bad? not if
                        lk-out @ buf total 0x1ed lk-write-file not if
                            msg-error "cannot write " msg lk-out @ lk-cstring-n msg msg-out
                        end
                    end
                    buf total syscall.munmap drop
                end
            end
        end
    end
end

#lk-entry [*] -> [* | addr:int]
# Where the program starts: _start, else the code's start (none in a
# shared library).
word lk-entry
    lk-kind @ 1 == if 0 ret end
    "_start" lk-gfind
    dup 0 >= if lk-g dup LkSym.state@ 1 == if LkSym.addr@ ret end end
    drop LK_TEXT lk-os LkOsec.addr@
end

#lk-shlink [* | k:int] -> [* | link:int]
# The output section's sh_link.
word lk-shlink
    dup LK_HASH == over LK_GNUHASH == or over LK_VERSYM == or over LK_RELADYN == or over LK_RELAPLT == or
    if drop LK_DYNSYM lk-os LkOsec.index@ ret end
    dup LK_DYNSYM == over LK_DYNAMIC == or swap LK_VERNEED == or if LK_DYNSTR lk-os LkOsec.index@ ret end
    0
end

#lk-shinfo [* | k:int] -> [* | info:int]
# The output section's sh_info.
word lk-shinfo
    dup LK_DYNSYM == if drop 1 ret end
    dup LK_VERNEED == if drop lk-nverneed @ ret end
    LK_RELAPLT == if LK_GOTPLT lk-os LkOsec.index@ ret end
    0
end

#lk-copy-inputs [*] -> [*]
# The objects' sections' bytes copied to their places.
word lk-copy-inputs
    0
    let oi in
        while oi lk-objs @ vec-n < do
            oi lk-obj
            let o:LkObj in
                1
                let k in
                    while k o.nshdr@ < do
                        o.places@ k LkPlace.[]
                        let e:LkPlace in
                            e.osec@ 0 > if
                                o k lk-shdr
                                let sh:ElfShdr in
                                    sh.type@ 8 != if
                                        e.osec@ 1 - lk-os LkOsec.data@ e.off@ +
                                        o.data@ sh.offset@ + sh.size@ memcpy 2drop
                                    end
                                end
                            end
                        end
                        k 1 + k!
                    end
                end
            end
            oi 1 + oi!
        end
    end
end

# ---- The link ---------------------------------------------------------------------------

#lk-split [*, addr:ptr | n:int] -> [* | v]
# The arguments as sh splits them (blanks between them; '...' quoted, \
# quoting the next character): a vector of texts (address, length).
word lk-split
    let a n in
        16 vec-new 1 vec-new 0 0 0
        let v t:LkVec i q has in
            while i n <= do
                i n == if 32 else a i + c@ end
                let c in
                    q if
                        c '\'' == if 0 q! else t c lk-byte end
                    elif c '\'' == if 1 q! 1 has!
                    elif c '\\' == i 1 + n < and if i 1 + i! t a i + c@ lk-byte 1 has!
                    elif c 32 == c 9 == or c 10 == or if
                        has if
                            v vec-add v swap vec-at
                            as LkText dup t.data@ t vec-n lk-cstring LkText.a! t vec-n LkText.n!
                            0 t.n! 0 has!
                        end
                    else
                        t c lk-byte 1 has!
                    end
                end
                i 1 + i!
            end
            t vec-drop
            v
        end
    end
end

#lk-byte [*, v:LkVec | x:int] -> [*]
# A byte appended to the byte vector.
word lk-byte
    let v:LkVec x in
        v 1 buf-zeros v swap buf-ptr x c!
    end
end

#lk-opt-value [*, v, i:int, addr:ptr, n:int | plen:int] -> [*, addr:ptr, n:int | i':int]
# An ld option's value: what follows its plen characters (after an = when
# there is one), else the next item (i' its index).
word lk-opt-value
    let v i a n pl in
        n pl > if
            a pl + c@ '=' == if a pl + 1 + n pl - 1 - i ret end
            a pl + n pl - i ret
        end
        i 1 + v vec-n < if
            v i 1 + vec-text i 1 + ret
        end
        "" i
    end
end

#lk-rpath-add [*, addr:ptr | n:int] -> [*]
# A directory added to DT_RUNPATH.
word lk-rpath-add
    let a n in
        lk-rpath @ 0 == if a n lk-cstring lk-rpath! ret end
        lk-rpath @ lk-cstring-n
        let ra rn in
            rn n + 2 + lk-z lk-hold
            dup ra rn memcpy 2drop
            dup rn + ':' c!
            dup rn + 1 + a n memcpy 2drop
            lk-rpath!
        end
    end
end

#lk-wl [*, addr:ptr | n:int] -> [*]
# -Wl's options (separated by commas), those the own linker knows.
word lk-wl
    let a n in
        a n lk-commas 0
        let v i in
            while i v vec-n < lk-bad? not and do
                v i vec-text
                let oa on in
                    oa on "-rpath-link" lk-starts? oa on "--rpath-link" lk-starts? or if
                        v i oa on 99 lk-opt-value i! 2drop
                    elif oa on "-rpath" lk-starts? oa on "--rpath" lk-starts? or oa on "-R" streq or if
                        v i oa on oa c@ '-' == oa 1 + c@ '-' == and if 7 elif oa 1 + c@ 'R' == if 2 else 6 end
                        lk-opt-value i! lk-rpath-add
                    elif oa on "-soname" lk-starts? oa on "--soname" lk-starts? or oa on "-h" streq or if
                        v i oa on oa 1 + c@ 'h' == if 2 elif oa 1 + c@ '-' == if 8 else 7 end
                        lk-opt-value i! lk-cstring lk-soname!
                    elif oa on "-dynamic-linker" lk-starts? oa on "--dynamic-linker" lk-starts? or if
                        v i oa on oa 1 + c@ '-' == if 16 else 15 end
                        lk-opt-value i! lk-cstring lk-interp!
                    elif oa on "-z" lk-starts? if
                        v i oa on 2 lk-opt-value i! lk-zopt
                    elif oa on "--export-dynamic" streq oa on "-E" streq or if 1 lk-expall!
                    elif oa on "--as-needed" streq if 1 lk-asneeded!
                    elif oa on "--no-as-needed" streq if 0 lk-asneeded!
                    elif oa on "-l" streq oa on "-L" streq or if
                        i 1 + v vec-n < if
                            i 1 + i!
                            oa 1 + c@ 'l' == if v i vec-text 0 lk-lib end
                        end
                    elif oa on "-l" lk-starts? if oa 2 + on 2 - 0 lk-lib
                    elif oa on "-L" lk-starts? if
                    elif oa on "--no-undefined" streq if 1 lk-nodefs!
                    elif oa on "--hash-style=" lk-starts? if oa 13 + on 13 - lk-hash-style
                    elif oa on "--disable-new-dtags" streq if 1 lk-oldtags!
                    elif oa on "--enable-new-dtags" streq if 0 lk-oldtags!
                    elif oa on "-Bstatic" streq oa on "-static" streq or oa on "-dn" streq or
                    oa on "-non_shared" streq or if 1 lk-bstatic!
                    elif oa on "-Bdynamic" streq oa on "-dy" streq or oa on "-call_shared" streq or if 0 lk-bstatic!
                    elif oa on lk-wl-ignored? if
                    else
                        lk-msg @ vec-empty "the ld option " msg oa on msg
                        lk-msg @ @ lk-msg @ vec-n lk-unsupported lk-msg @ vec-empty
                    end
                end
                i 1 + i!
            end
            v vec-drop
        end
    end
end

#lk-wl-dirs [*, addr:ptr | n:int] -> [*]
# -Wl's -L directories (-LDIR, or -L and the next part) added to where -l
# looks.
word lk-wl-dirs
    lk-commas
    let v in
        0
        let i in
            while i v vec-n < do
                v i vec-text
                let a n in
                    a n "-L" lk-starts? if
                        n 2 > if a 2 + n 2 - lk-add-dirs
                        elif i 1 + v vec-n < if i 1 + i! v i vec-text lk-add-dirs end
                    end
                end
                i 1 + i!
            end
        end
        v vec-drop
    end
end

#lk-wl-ignored? [*, addr:ptr | n:int] -> [* | flag:flag]
# An ld option that changes nothing the own linker writes (the archives
# are searched as one group whatever the groups).
word lk-wl-ignored?
    let a n in
        a n "-O1" streq a n "-O2" streq or a n "--eh-frame-hdr" streq or
        a n "--build-id" lk-starts? or a n "--no-as-needed" streq or
        a n "--gc-sections" streq or a n "--no-gc-sections" streq or
        a n "--start-group" streq or a n "--end-group" streq or a n "-(" streq or a n "-)" streq or
        a n "--allow-shlib-undefined" streq or a n "--no-allow-shlib-undefined" streq or
    end
end

#lk-hash-style [*, addr:ptr | n:int] -> [*]
# --hash-style's value: sysv (DT_HASH), gnu (DT_GNU_HASH) or both.
word lk-hash-style
    let a n in
        a n "sysv" streq if 1 lk-hashst! ret end
        a n "gnu" streq if 2 lk-hashst! ret end
        a n "both" streq if 3 lk-hashst! ret end
        "the ld option --hash-style=" a n lk-unsupported-s
    end
end

#lk-zopt [*, addr:ptr | n:int] -> [*]
# A -z keyword.
word lk-zopt
    let a n in
        a n "now" streq if 1 lk-bindnow! ret end
        a n "lazy" streq if 0 lk-bindnow! ret end
        a n "relro" streq if 1 lk-relro! ret end
        a n "text" streq if 1 lk-ztext! ret end
        a n "notext" streq if -1 lk-ztext! ret end
        a n "norelro" streq if 0 lk-relro! ret end
        a n "defs" streq if 1 lk-nodefs! ret end
        a n "undefs" streq if 0 lk-nodefs! ret end
        a n "nodelete" streq if lk-f1x dup @ 8 bor ! ret end
        a n "origin" streq if lk-fx dup @ 1 bor ! lk-f1x dup @ 0x80 bor ! ret end
        a n "noexecstack" streq
        a n "separate-code" streq or a n "noseparate-code" streq or if ret end
        lk-msg @ vec-empty "the ld option -z " msg a n msg
        lk-msg @ @ lk-msg @ vec-n lk-unsupported lk-msg @ vec-empty
    end
end

#lk-commas [*, addr:ptr | n:int] -> [* | v]
# The text's parts between commas (a vector of texts).
word lk-commas
    let a n in
        16 vec-new 0
        let v i in
            while i n <= do
                i
                let b in
                    while i n < if a i + c@ ',' != else 0 end do i 1 + i! end
                    v vec-add v swap vec-at as LkText dup a b + LkText.a! i b - LkText.n!
                    i 1 + i!
                end
            end
            v
        end
    end
end

#lk-args [*, addr:ptr | n:int] -> [*]
# The link's arguments: -L's directories (wherever they are), then the
# inputs in their order (paths, -l, -Wl's options).
word lk-args
    lk-split
    let v in
        0
        let i in
            while i v vec-n < do
                v i vec-text
                let a n in
                    a n "-L" lk-starts? if a 2 + n 2 - lk-add-dirs end
                    a n "-Wl," lk-starts? if a 4 + n 4 - lk-wl-dirs end
                end
                i 1 + i!
            end
        end
        lk-default-dirs lk-add-dirs
        0
        let i in
            while i v vec-n < lk-bad? not and do
                v i vec-text
                let a n in
                    a n "-L" lk-starts? if
                    elif a n "-l" lk-starts? if a 2 + n 2 - 0 lk-lib
                    elif a n "-Wl," lk-starts? if a 4 + n 4 - lk-wl
                    else a n lk-cstring a n 0 lk-input end
                end
                i 1 + i!
            end
        end
        v vec-drop
    end
end

#lk-lib-seen [*, files:LkVec, addr:ptr | n:int] -> [*]
# The files a -l may stand for (its argument: NAME or :FILE) in the
# directories where it looks, added to the vector.
word lk-lib-seen
    let files:LkVec a n in
        n 0 == if ret end
        # (libNAME.so and libNAME.a, or FILE)
        a c@ ':' == if a 1 + n 1 - 1 else a n 2 end
        let na nn kinds in
            kinds for k in
                n 7 + lk-z lk-hold
                let f in
                    kinds 1 == if f na nn memcpy 2drop
                    else
                        f "lib" memcpy 2drop f 3 + na nn memcpy 2drop
                        f 3 + nn + k if ".a" else ".so" end memcpy 2drop
                    end
                    lk-ldirs @ vec-n for i in
                        lk-ldirs @ i vec-text f dup strlen lk-path
                        dup lk-there? if
                            files vec-add files swap vec-at as LkText
                            2dup swap LkText.a! swap strlen LkText.n!
                        else drop end
                    end
                end
            end
        end
    end
end

#lk-lib-files [*, addr:ptr | n:int] -> [* | files:LkVec]
# The files the -l's of a link's arguments may stand for (a vector of
# paths, C strings too, valid until lk-done; lk-init called): each
# libNAME.so and libNAME.a in the -L and the system's directories.
word lk-lib-files
    lk-split LkText.size vec-new
    let v files:LkVec in
        v vec-n for i in
            v i vec-text
            let a n in
                a n "-L" lk-starts? if a 2 + n 2 - lk-add-dirs end
                a n "-Wl," lk-starts? if a 4 + n 4 - lk-wl-dirs end
            end
        end
        lk-default-dirs lk-add-dirs
        v vec-n for i in
            v i vec-text
            let a n in
                a n "-l" lk-starts? if files a 2 + n 2 - lk-lib-seen end
                a n "-Wl," lk-starts? if
                    a 4 + n 4 - lk-commas
                    let parts in
                        parts vec-n for k in
                            parts k vec-text
                            let pa pn in pa pn "-l" lk-starts? if files pa 2 + pn 2 - lk-lib-seen end end
                        end
                        parts vec-drop
                    end
                end
            end
        end
        v vec-drop
        files
    end
end

#lk-init [*] -> [*]
# The link's state, empty (lk-kind, lk-pie, lk-strip, lk-libc and lk-out
# are the caller's).
word lk-init
    lk-why @ if lk-why @ hfree end
    0 lk-why!
    8 vec-new lk-keep!
    LkObj.size vec-new lk-objs! LkSo.size vec-new lk-sos! LkSym.size vec-new lk-syms!
    LkAr.size vec-new lk-ars! LkText.size vec-new lk-ldirs! LkText.size vec-new lk-maps!
    LkGot.size vec-new lk-gotv! ElfRela.size vec-new lk-rela! LkDsym.size vec-new lk-dsyms!
    LkEh.size vec-new lk-ehv! LkNsec.size vec-new lk-nsecs!
    1 vec-new lk-msg! 1 vec-new lk-dynstr! ElfSym.size vec-new lk-symtab!
    1 vec-new lk-strtab! 1 vec-new lk-shstr!
    1024 smap_new_borrowed lk-smap! 4096 smap_new_borrowed lk-sodefs!
    1024 smap_new_borrowed lk-soundefs! 64 smap_new_borrowed lk-groups!
    LkVer.size vec-new lk-vers!
    lk-osec-init
    0 lk-err! 0 lk-unsup! 0 lk-nplt! 0 lk-njs! 0 lk-nrela! 0 lk-ndsym! 0 lk-dyn! 0 lk-nneed!
    0 lk-rpath! 0 lk-soname! 0 lk-bindnow! 0 lk-expall! 0 lk-asneeded! 0 lk-gotplt-g!
    0 lk-tlsb! 0 lk-tlsoff! -1 lk-skip! 0 lk-ldgot! 0 lk-stls! 0 lk-textrel! 1 lk-relro!
    3 lk-hashst! 0 lk-nodefs! 0 lk-relro-end! 0 lk-vdelta! 0 lk-ztext! 0 lk-nverneed! 0 lk-nvn!
    0 lk-fx! 0 lk-f1x! 0 lk-oldtags! 0 lk-bstatic!
    "/lib64/ld-linux-x86-64.so.2" lk-cstring lk-interp!
end

#lk-done [*] -> [*]
# The link's memory let go of (lk-why kept for the caller).
word lk-done
    lk-why @ if
        lk-why @ lk-cstring-n
        let wa wn in wn 1 + halloc dup wa wn 1 + memcpy 2drop lk-why! end
    end
    0
    let i in
        while i lk-maps @ vec-n < do
            lk-maps @ i vec-text munmap drop
            i 1 + i!
        end
    end
    0
    let i in
        while i lk-ars @ vec-n < do
            lk-ars @ i vec-at as LkAr LkAr.loaded@ vec-drop
            i 1 + i!
        end
    end
    0
    let i in
        while i lk-keep @ vec-n < do
            lk-keep @ i vec-at @ hfree
            i 1 + i!
        end
    end
    lk-keep @ vec-drop lk-objs @ vec-drop lk-sos @ vec-drop lk-syms @ vec-drop
    lk-ars @ vec-drop lk-ldirs @ vec-drop lk-maps @ vec-drop lk-gotv @ vec-drop
    lk-rela @ vec-drop lk-dsyms @ vec-drop lk-ehv @ vec-drop lk-nsecs @ vec-drop lk-msg @ vec-drop lk-dynstr @ vec-drop
    lk-symtab @ vec-drop lk-strtab @ vec-drop lk-shstr @ vec-drop lk-osec @ vec-drop lk-vers @ vec-drop
    lk-smap @ smap_free lk-sodefs @ smap_free lk-soundefs @ smap_free lk-groups @ smap_free
end

#elf-link [*, addr:ptr | n:int] -> [* | status:int]
# The own linker: the arguments (as ld's: objects, archives, shared
# libraries, linker scripts, -l, -L, -Wl) linked into lk-out, an
# executable (lk-kind 0; lk-pie, a position-independent one; lk-libc,
# started by the C library) or a shared library (lk-kind 1), lk-strip 1
# without its symbols, 2 the headers in the code's segment too.  0 when
# it is written, 1 after an error (said), 2 when the own linker cannot
# link it (lk-why says why).
word elf-link
    let a n in
        lk-init
        # (--libc: as the C compiler links, a library needed only when used)
        lk-cc? if lk-start-obj 1 lk-asneeded! end
        a n lk-args
        lk-bad? not if lk-pull end
        lk-bad? not if lk-bind-syms end
        lk-bad? not if lk-map-secs end
        lk-bad? not if 0 lk-relocs end
        lk-bad? not lk-textrel @ and lk-ztext @ 0 >= and if
            lk-msg @ vec-empty "[warn] link: creating DT_TEXTREL in a " msg
            lk-kind @ 1 == if "shared object" else "PIE" end msg msg-out
        end
        lk-bad? not if lk-prepare end
        lk-bad? not if lk-layout lk-emit end
        lk-unsup @ if 2 elif lk-err @ if 1 else 0 end
        lk-done
    end
end

# ---- Archives -----------------------------------------------------------------------------

#lk-ar-hdr [*, v:LkVec, name:ptr, nn:int, mode, mn | size:int] -> [*]
# An ar member's header: the name, the date, owner and group 0, the mode,
# the size.
word lk-ar-hdr
    let v a n m mn sz in
        v ArHdr.size buf-zeros v swap buf-ptr
        let h:ArHdr in
            h ArHdr.size 32 memset_bytes
            h a n memcpy 2drop
            h.date.addr '0' c! h.uid.addr '0' c! h.gid.addr '0' c!
            h.mode.addr m mn memcpy 2drop
            lk-msg @ vec-empty sz msg-dec
            h.len.addr lk-msg @ @ lk-msg @ vec-n memcpy 2drop
            lk-msg @ vec-empty
            0 '`' h.magic![] 1 10 h.magic![]
        end
    end
end

#elf-ar [*, obj | out] -> [* | status:int]
# --artifact static: the object (a C string's path) in an ar archive at
# out, with the index of the symbols it defines (as ar rcs writes it, its
# dates and owners 0).  0, or 1 after an error (said).
word elf-ar
    let op out in
        lk-init
        op lk-map
        let a n in
            a n 1 lk-elf? not if op "not an x86-64 ELF object" lk-bad-input lk-done 1 ret end
            a n op lk-add-obj
            0 lk-obj
            let o:LkObj in
                # (the names it defines)
                16 vec-new 0 0
                let names nb k in
                    o.first@ k!
                    while k o.nsym@ < do
                        o k lk-sym
                        let s:ElfSym in
                            s.shndx@ 0 != s.info@ 4 shr dup 1 == swap 2 == or and if
                                names vec-add names swap vec-at
                                o s lk-sym-name
                                let ya yn in
                                    as LkText dup ya LkText.a! yn LkText.n! nb yn + 1 + nb!
                                end
                            end
                        end
                        k 1 + k!
                    end
                    # (the member's name: the object's file name)
                    op lk-cstring-n
                    let pa pn in
                        pn
                        let b in
                            while b 0 > if pa b 1 - + c@ '/' != else 0 end do b 1 - b! end
                            pa b + pn b -
                        end
                    end
                    1 vec-new
                    names vec-n
                    let ma mn v:LkVec cnt in
                        4 cnt 4 * + nb + dup 1 band +
                        mn 15 > if mn 2 + dup 1 band + else 0 end
                        let isz lsz in
                            8 60 + isz + lsz if 60 lsz + + end
                            let moff in
                                v "!<arch>\n" buf-put drop
                                v "/" "0" isz lk-ar-hdr
                                v 4 buf-zeros v swap buf-ptr cnt be32!
                                0
                                let j in
                                    while j cnt < do
                                        v 4 buf-zeros v swap buf-ptr moff be32!
                                        j 1 + j!
                                    end
                                end
                                0
                                let j in
                                    while j cnt < do
                                        v names j vec-text buf-str drop
                                        j 1 + j!
                                    end
                                end
                                nb 1 band if v 1 buf-zeros drop end
                                lsz if
                                    v "//" "0" lsz lk-ar-hdr
                                    v ma mn buf-put drop v "/\n" buf-put drop
                                    mn 1 band if v "\n" buf-put drop end
                                    v "/0" "644" n lk-ar-hdr
                                else
                                    mn 1 + lk-z
                                    dup ma mn memcpy 2drop dup mn + '/' c!
                                    dup v swap mn 1 + "644" n lk-ar-hdr
                                    hfree
                                end
                                v a n buf-put drop
                                n 1 band if v "\n" buf-put drop end
                                out v.data@ v vec-n 0x1a4 lk-write-file
                                not if msg-error "cannot write " msg out lk-cstring-n msg msg-out end
                            end
                        end
                        v vec-drop
                    end
                    names vec-drop
                end
            end
        end
        lk-err @ if 1 else 0 end
        lk-done
    end
end

# ---- l2s's link step ----------------------------------------------------------------------

#lk-option [*, addr:ptr | n:int] -> [*]
# --linker's value: own, ld or cc.
word lk-option
    let a n in
        a n "own" streq if 1 lk-mode! ret end
        a n "ld" streq if 2 lk-mode! ret end
        a n "cc" streq if 3 lk-mode! ret end
        2 "[error] argument --linker: invalid choice: '" write-all 2 a n write-all
        2 "' (choose from 'own', 'ld', 'cc')\n" write-all
        2 exit
    end
end

#lk-choice [*] -> [* | k:int]
# The linker: --linker's (1 own, 2 ld, 3 cc), else L2_LINKER's, else 0:
# the own one, and ld or cc for what it cannot link.
word lk-choice
    lk-mode @ if lk-mode @ ret end
    "L2_LINKER" oa-getenv
    dup 0 == if drop 0 ret end
    dup c@ 0 == if drop 0 ret end
    dup dup strlen
    let v a n in
        a n "own" streq if 1 ret end
        a n "ld" streq if 2 ret end
        a n "cc" streq if 3 ret end
        2 "[error] unknown linker '" write-all 2 a n write-all
        2 "' in L2_LINKER (own, ld or cc)\n" write-all
        1 exit
    end
end

#lk-tools [*] -> [*]
# The tools the link runs are on PATH, or the one missing is reported: ld,
# cc and ar for --linker ld, cc and ar for --linker cc, none for the own
# linker.
word lk-tools
    lk-choice
    let m in
        m 2 == if
            art-kind @ 2 == if "ar" tool-check end
            art-kind @ 1 == art-kind @ 0 == opt-libc @ not and or if "ld" tool-check end
            art-kind @ 0 == opt-libc @ and if "cc" tool-check end
        end
        m 3 == if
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
    let op in
        ct-tb-n @
        let s in
            "rm -f" tb-append out-path @ dup strlen tb-quoted " && cc -Wl,-z,noexecstack" tb-append
            art-kind @ 1 == if " -shared" tb-append end
            opt-libc @ not if " -nostartfiles" tb-append end
            art-kind @ 0 == if opt-pie @ if " -pie" else " -no-pie" end tb-append end
            opt-strip @ if " -s" tb-append end
            opt-strip @ 2 == if " -Wl,-z,noseparate-code" tb-append end
            opt-debug @ if " -Wl,--build-id" tb-append end
            " -o" tb-append out-path @ dup strlen tb-quoted
            op lk-tb-inputs
            " >&2" tb-append
            ct-tb s + ct-tb-n @ s - sh-run
            ct-tb-n s !
            0 != if 2 "[error] command failed\n" write-all 1 exit end
        end
    end
end

#lk-tb-wl [*, addr:ptr | n:int] -> [*]
# A -Wl,OPTIONS argument of the command line on ct-tb, for the link: as
# it is for the own linker (lk-tbmode 1) and cc, its options (split at
# its commas) for ld itself (lk-tbmode 2, or 0 when ld links it).
word lk-tb-wl
    lk-tbmode @ 1 == if tb-quoted ret end
    lk-tbmode @ 0 == if
        lk-choice 3 == art-kind @ 0 == opt-libc @ and or if tb-quoted ret end
    end
    let a n in
        a 4 + n 4 - lk-commas
        let v in
            0
            let i in
                while i v vec-n < do
                    v i vec-text tb-quoted
                    i 1 + i!
                end
            end
            v vec-drop
        end
    end
end

#lk-why-line [*, addr:ptr | n:int] -> [*]
# "linker own: " and why the own linker cannot link the output, then the
# text, on ct-tb.
word lk-why-line
    "linker own: " tb-append lk-why @ dup strlen tb-append tb-append
end

#lk-link [* | obj] -> [* | flag:flag]
# The link of the object (TEMP/STEM.o) into the output, by the linker
# lk-choice names: 0 when it is done, 1 when ld, cc or ar do it as
# before (--linker ld, an object to copy, or what the own linker cannot
# link: said with -v, or an error with --linker own).
word lk-link
    let op in
        art-kind @ 3 >= if 1 ret end
        lk-choice
        let m in
            m 2 == if 1 ret end
            vb-t0 now-ns !
            m 3 == if
                art-kind @ 2 == if 1 ret end
                op lk-cc-link 0 ret
            end
            art-kind @ 2 == if
                op out-path @ elf-ar if 1 exit end
                0 ret
            end
            art-kind @ lk-kind! opt-pie @ lk-pie! opt-strip @ lk-strip!
            opt-libc @ lk-libc! out-path @ lk-out! opt-debug @ lk-buildid!
            ct-tb-n @
            let s in
                1 lk-tbmode! op lk-tb-inputs 0 lk-tbmode!
                ct-tb s + ct-tb-n @ s - elf-link
                ct-tb-n s !
            end
            dup 0 == if drop 0 ret end
            1 == if 1 exit end
            ct-tb-n @
            let s in
                m 1 == if
                    "[error] " tb-append "\n" lk-why-line
                    2 ct-tb s + ct-tb-n @ s - write-all
                    1 exit
                end
                opt-libc @ art-kind @ 0 == and if "cc" else "ld" end
                let ta tn in
                    ta tn tool-on-path? not if
                        "[error] " tb-append "; " lk-why-line ta tn tb-append
                        ", which would link it instead, is not on PATH\n" tb-append
                        2 ct-tb s + ct-tb-n @ s - write-all
                        1 exit
                    end
                    opt-verbose @ 1 >= if
                        "[v1] " tb-append "; using " lk-why-line ta tn tb-append "\n" tb-append
                        2 ct-tb s + ct-tb-n @ s - write-all
                    end
                end
                ct-tb-n s !
            end
            1
        end
    end
end

#lk-oh-text [*] -> [*, addr:ptr | n:int]
# --help --linker's text (oh-texts' form).
word lk-oh-text
    "~~~ --linker\n--linker {own,ld,cc}\nWhat links the program or the library: own, the compiler's own linker (the\ndefault), which writes executables, PIEs, shared libraries and the archives\nof --artifact static itself, dynamically linked to the shared libraries\ngiven (-l, files, libc for C functions); ld, ld (cc with --libc, ar for an\narchive); cc, the C compiler (ar for an archive).  What the own linker\ncannot link (an ld option it does not know, a thin archive, a linker\nscript command beyond libc.so's) goes to ld or cc, unless own was asked\nfor.  L2_LINKER sets the default.\nexamples:\n  %c app.sl --linker ld\n  L2_LINKER=own %c lib.sl --artifact shared\n"
end

#oh-texts-all [*] -> [*, addr:ptr | n:int]
# The options' --help texts: oh-texts' and --linker's.
word oh-texts-all
    oh-texts lk-oh-text
    let a n b m in
        n m + halloc
        dup a n memcpy 2drop
        dup n + b m memcpy 2drop
        n m +
    end
end

#lk-ct-link [*] -> [* | done:flag]
# The program --ct-run-main and --leak-check run (1 asm-tmp, linked from
# the object beside it, as ld links it: l2s's library for eval, the command
# line's -l libraries, archives and objects, libc and libm) linked by the own linker: 1, the
# object removed; 0 with --linker ld or cc.  What the own linker cannot
# link goes to ld, unless --linker own was asked for.
word lk-ct-link
    lk-choice dup 2 >= if drop 0 ret end
    1 asm-tmp
    let m pa pn in
        pn 3 + halloc
        let ob in
            ob pa pn memcpy 2drop
            ob pn + ".o" memcpy 2drop ob pn + 2 + 0 c!
            0 lk-kind! 0 lk-pie! 0 lk-strip! 0 lk-libc! 0 lk-buildid! pa lk-out!
            ct-tb-n @
            let s in
                ob dup strlen tb-quoted uses-eval? if tb-eval-lib end 1 lk-tbmode! tb-link-args 0 lk-tbmode! " -lc -lm" tb-append
                ct-tb s + ct-tb-n @ s - elf-link
                ct-tb-n s !
            end
            dup 2 == m 0 == and "ld" tool-on-path? and if
                drop
                ct-tb-n @
                let s in
                    "ld -z noexecstack --eh-frame-hdr -o '" tb-append pa pn tb-append "' '" tb-append ob dup strlen tb-append
                    "'" tb-append uses-eval? if tb-eval-lib end 2 lk-tbmode! tb-link-args 0 lk-tbmode! " -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm >&2" tb-append
                    ct-tb s + ct-tb-n @ s - sh-run
                    ct-tb-n s !
                end
                0 != if 1 else 0 end
            end
            ob syscall.unlink drop
            ob hfree
            dup 2 == if
                drop
                ct-tb-n @
                let s in
                    "the program to run cannot be built (" tb-append ")" lk-why-line
                    ct-tb s + ct-tb-n @ s - l2s-die
                end
            end
            if "the program to run cannot be built (the own linker)" l2s-die end
        end
    end
    1
end
