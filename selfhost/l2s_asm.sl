# Of l2s.sl, the compiler, which imports this file in its place: the own assembler and
# ELF writer.

# ---- The own assembler and ELF writer (--backend native) -------------------
#
# The assembly written is read again (sections, labels, %define, equ, data
# directives, instructions), its jumps made as short as NASM's passes make
# them, and its instructions encoded by the native encoder.  A static program
# becomes an ELF executable without nasm or ld; any other (externs, --artifact
# obj, static or shared, --libc, -l) a relocatable object that ld or ar then
# takes.  What it does not cover goes to nasm, with an "[info] backend native:
# WHY; using nasm" line: an instruction it cannot encode is a reason to, never
# wrong bytes.
#
# An instruction is encoded once, as it is read: its bytes go to .text's
# bytes, and the fields its labels fill are kept as fixups (absolute,
# pc-relative, a datum, the difference of two labels), filled once the layout
# has placed the labels, or made relocations in an object. .text's items are
# runs of such bytes, jumps (sized by the layout), labels, alignments and
# space; .data's bytes and .bss's size are laid out as they are read.  Its
# buffers are the heap's (halloc), freed when it is done.

# A buffer (oa-buf).
struct OaBuf
    field a ptr         # its bytes
    field n int         # how many are used
    field cap int       # its room
end

# A symbol.
struct OaSym
    field name int      # its name (an offset in oa-names)
    field len int
    field hash int
    field flags int     # 1 a label defined, 2 global, 4 extern, 8 an equ, 16 a relocation names it
    field sect int      # 1 .text, 2 .data, 3 .bss, 5 and more: see oa-gname
    field val int       # the offset in its section (in .text the layout's address)
    field seq int       # its label's place among the items
    field equ int       # an equ's value; writing an object, its index in the symbol table
end

# An item of .text.
struct OaItem
    field kind int      # 1 bytes, 2 a jump, 3 a label, 4 an alignment, 5 space; of
                        # bytes, the instructions whose [rel LABEL] names a label read
                        # later << 8 (one byte more in NASM's first pass); 6 the place
                        # of a jump kept off a 32-byte boundary (oa-jump-place)
    field a int         # the bytes' offset in oa-tb; a jump's or label's symbol; the amount;
                        # a jump place's: how many bytes stay together
    field b int         # the bytes' count; a jump's displacement; an alignment's: 1 for NOPs
    field c int         # the bytes' fixups: the first's offset in oa-tfx | their size << 32;
                        # a jump's condition + 1 (0: jmp) | its size << 8 | long << 16 |
                        # sized by the layout << 17
end

# A fixup: a field an instruction or a datum leaves to be filled.
struct OaFix
    field pos int       # its offset (in oa-tb, oa-db or oa-gb)
    field sym int       # its label (-1: none)
    field add int       # its addend
    field info int      # kind | size << 8 | flags << 16 | dist << 24 | aux << 32
end

# A relocation of an object.
struct OaRel
    field off int       # where in the section
    field type int
    field sym int       # its symbol, by number in oa-syms
    field add int
end

# An entry of the layout's passes after the first (oa-lent).
struct OaLent
    field head int      # 1 a run of bytes, 2 a jump to a label of .text whose size the
                        # passes choose (its long size << 8, its size << 16, its label's
                        # entry's number << 32), 3 a label (its id << 32), 4 an align,
                        # 5 a jump's place
    field val int       # the run's count, the jump's displacement, the label's offset in
                        # its block, the align's amount, the place's bytes
end

# A jump of the entries: its label's entry's number, its own offset in its
# block (<< 32).
struct OaLayJump
    field ent OaLent*
    field to int
end

# oa-lay-pass's tables (oa-lay-setup), by block of 128 entries.
struct OaLay
    field ents OaLent*  # the entries, and their end
    field end OaLent*
    field nblk int      # how many blocks
    field base ptr      # the blocks' bases in this pass,
    field last ptr      # in the last,
    field prev ptr      # in the one before
    field chg ptr       # whether a block's offsets changed in this pass,
    field lchg ptr      # in the last
    field size ptr      # the blocks' sizes
    field align ptr     # a block's largest align less one
    field labs ptr      # whether it has labels
    field from ptr      # where each block's entries in deps start
    field deps ptr      # the blocks its jumps read labels of (2 * block, + 1 from the last pass)
    field pass int
    field jumps OaLayJump*  # the jumps, in their order
    field taddr int     # .text's address
    field tend int      # where it ends (from oa-lay-pass)
    field jfrom ptr     # where each block's start in jumps
    field room int 14   # (oa-lay-pass's own)
end

# The NAME equ LABEL's: how many, and after it each one.
struct OaAliases
    field n int
end
struct OaAlias
    field label int     # the label's symbol
    field name int      # NAME's
end

# The phases' times (ns).
struct OaTimes
    field start int
    field parsed int
    field laid int
    field made int
    field written int
end

# A %define: its name and value in the text.
struct OaDef
    field a ptr
    field n int
    field va ptr
    field vn int
end

# An operand read.
struct OaOpnd
    field kind int      # 'r', 'h' (ah to bh) or 'x' a register, 'm' memory, 'i' an immediate
    field size int      # in bytes (0: none said)
    field reg int
    field base int      # an address's registers (-1: none)
    field index int
    field scale int
    field disp int      # the displacement or the immediate
    field sym int       # the label in it (-1: none)
    field rip int       # it is rip-relative
    field sized int     # a size was written
end

[*] -> [* | p:ptr:rax]
inline :asm oa-why { lea rax, [rel l2s_vars + 0x1900] } ;       # why the own assembler cannot build
                                        # the program (a C string; 0: it can)
[*] -> [* | p:ptr:rax]
inline :asm oa-obj { lea rax, [rel l2s_vars + 0x1918] } ;       # 1: a relocatable object is made
[*] -> [* | p:ptr:rax]
inline :asm oa-sect { lea rax, [rel l2s_vars + 0x1920] } ;      # the section read: 1 .text, 2 .data, 3 .bss
[*] -> [* | p:ptr:rax]
inline :asm oa-defrel { lea rax, [rel l2s_vars + 0x1928] } ;    # `default rel`
[*] -> [* | p:ptr:rax]
inline :asm oa-seq { lea rax, [rel l2s_vars + 0x1930] } ;       # the items read so far, in all
                                        # sections
[*] -> [* | p:ptr:rax]
inline :asm oa-scope { lea rax, [rel l2s_vars + 0x1938] } ;     # the last non-local label (-1: none)
[*] -> [* | p:ptr:rax]
inline :asm oa-nequ { lea rax, [rel l2s_vars + 0x1940] } ;      # the equ constants
[*] -> [* | b:OaBuf:rax]
inline :asm oa-syms { lea rax, [rel l2s_vars + 0x1948] } ;      # symbols (OaSym)
[*] -> [* | b:OaBuf:rax]
inline :asm oa-names { lea rax, [rel l2s_vars + 0x1970] } ;     # their names
[*] -> [* | b:OaBuf:rax]
inline :asm oa-items { lea rax, [rel l2s_vars + 0x1988] } ;     # .text's items (OaItem)
[*] -> [* | b:OaBuf:rax]
inline :asm oa-tb { lea rax, [rel l2s_vars + 0x19a0] } ;        # .text's bytes as read
[*] -> [* | b:OaBuf:rax]
inline :asm oa-db { lea rax, [rel l2s_vars + 0x19b8] } ;        # .data's bytes
[*] -> [* | p:ptr:rax]
inline :asm oa-bssn { lea rax, [rel l2s_vars + 0x19d0] } ;      # .bss's size and its largest alignment
[*] -> [* | p:ptr:rax]
inline :asm oa-bssal { lea rax, [rel l2s_vars + 0x19d8] } ;
[*] -> [* | b:OaBuf:rax]
inline :asm oa-tfx { lea rax, [rel l2s_vars + 0x19e0] } ;       # fixups in .text and in .data
[*] -> [* | b:OaBuf:rax]
inline :asm oa-dfx { lea rax, [rel l2s_vars + 0x19f8] } ;       # (OaFix)
[*] -> [* | b:OaBuf:rax]
inline :asm oa-defs { lea rax, [rel l2s_vars + 0x1a10] } ;      # %defines (OaDef)
[*] -> [* | b:OaBuf:rax]
inline :asm oa-lbuf { lea rax, [rel l2s_vars + 0x1a28] } ;      # a line with its %defines replaced
[*] -> [* | b:OaBuf:rax]
inline :asm oa-img { lea rax, [rel l2s_vars + 0x1a40] } ;       # the file written
[*] -> [* | b:OaBuf:rax]
inline :asm oa-obuf { lea rax, [rel l2s_vars + 0x1a58] } ;      # an object's .text
[*] -> [* | b:OaBuf:rax]
inline :asm oa-rt { lea rax, [rel l2s_vars + 0x1a70] } ;        # an object's relocations (OaRel) in .text and
[*] -> [* | b:OaBuf:rax]
inline :asm oa-rd { lea rax, [rel l2s_vars + 0x1a88] } ;        # .data
[*] -> [* | b:OaBuf:rax]
inline :asm oa-gb { lea rax, [rel l2s_vars + 0x4078] } ;      # the DWARF sections' bytes, one after the other
                                        # (.debug_frame, .debug_info,
                                        # .debug_abbrev, .debug_line: section
                                        # 5 to 8, not loaded, their labels
                                        # offsets in them)
[*] -> [* | b:OaBuf:rax]
inline :asm oa-gfx { lea rax, [rel l2s_vars + 0x4090] } ;      # their fixups
[*] -> [* | b:OaBuf:rax]
inline :asm oa-rg { lea rax, [rel l2s_vars + 0x40a8] } ;      # their relocations (at offsets in oa-gb)
[*] -> [* | b:OaBuf:rax]
inline :asm oa-rga { lea rax, [rel l2s_vars + 0x40c0] } ;      # a section's as ELF's Rela entries
[*] -> [* | p:ptr:rax]
inline :asm oa-raddr { lea rax, [rel l2s_vars + 0x4990] } ;      # .rodata's address and end (section 9,
[*] -> [* | p:ptr:rax]
inline :asm oa-rend { lea rax, [rel l2s_vars + 0x4998] } ;       # kept as the DWARF ones are, loaded after the code)
[*] -> [* | p:ptr:rax]
inline :asm oa-gsec { lea rax, [rel l2s_vars + 0x49c0] } ;      # 5 cells: where each DWARF section and .rodata start in oa-gb
                                        # (-1: not given)
[*] -> [* | p:ptr:rax]
inline :asm oa-goff { lea rax, [rel l2s_vars + 0x49f0] } ;      # 4 cells: each one's offset in the file written
[*] -> [* | p:ptr:rax]
inline :asm oa-groff { lea rax, [rel l2s_vars + 0x4a20] } ;      # 4 cells: those of its relocations (in an object)
[*] -> [* | p:ptr:rax]
inline :asm oa-grlen { lea rax, [rel l2s_vars + 0x4a50] } ;      # 4 cells: and their size
[*] -> [* | b:OaBuf:rax]
inline :asm oa-ids { lea rax, [rel l2s_vars + 0x1aa0] } ;       # symbols to sort, and the sort's room
[*] -> [* | b:OaBuf:rax]
inline :asm oa-tmp { lea rax, [rel l2s_vars + 0x1ab8] } ;
[*] -> [* | b:OaBuf:rax]
inline :asm oa-symtab { lea rax, [rel l2s_vars + 0x1ad0] } ;    # the ELF symbol table and its strings
[*] -> [* | b:OaBuf:rax]
inline :asm oa-strtab { lea rax, [rel l2s_vars + 0x1ae8] } ;
[*] -> [* | p:ptr:rax]
inline :asm oa-hash { lea rax, [rel l2s_vars + 0x1b00] } ;      # the symbols' hash table (ids + 1), its mask
[*] -> [* | p:ptr:rax]
inline :asm oa-hmask { lea rax, [rel l2s_vars + 0x1b08] } ;
[*] -> [* | p:ptr:rax]
inline :asm oa-ops { lea rax, [rel l2s_vars + 0x1b10] } ;       # the operands read (OaOpnd)
[*] -> [* | p:ptr:rax]
inline :asm oa-mtab { lea rax, [rel l2s_vars + 0x1b18] } ;      # mnemonics, directives and size words by
[*] -> [* | p:ptr:rax]
inline :asm oa-rtab { lea rax, [rel l2s_vars + 0x1b20] } ;      # name, registers by name (see oa-key)
[*] -> [* | p:ptr:rax]
inline :asm oa-cls { lea rax, [rel l2s_vars + 0x1b28] } ;       # each byte's classes (see oa-init)
[*] -> [* | p:ptr:rax]
inline :asm oa-dst { lea rax, [rel l2s_vars + 0x1b30] } ;       # where data goes: its bytes' buffer and
[*] -> [* | p:ptr:rax]
inline :asm oa-fxv { lea rax, [rel l2s_vars + 0x1b38] } ;       # its fixups'
[*] -> [* | p:ptr:rax]
inline :asm oa-eqa { lea rax, [rel l2s_vars + 0x1b40] } ;       # an equ's value (address, length)
[*] -> [* | p:ptr:rax]
inline :asm oa-eqn { lea rax, [rel l2s_vars + 0x1b48] } ;
[*] -> [* | p:ptr:rax]
inline :asm oa-rawa { lea rax, [rel l2s_vars + 0x1b50] } ;      # the operand read (address, length)
[*] -> [* | p:ptr:rax]
inline :asm oa-rawn { lea rax, [rel l2s_vars + 0x1b58] } ;
[*] -> [* | p:ptr:rax]
inline :asm oa-ia { lea rax, [rel l2s_vars + 0x1b60] } ;        # the instruction read (address, length),
[*] -> [* | p:ptr:rax]
inline :asm oa-in { lea rax, [rel l2s_vars + 0x1b68] } ;
[*] -> [* | p:ptr:rax]
inline :asm oa-mn { lea rax, [rel l2s_vars + 0x1b70] } ;        # its mnemonic's class and parameter,
[*] -> [* | p:ptr:rax]
inline :asm oa-ikey { lea rax, [rel l2s_vars + 0x1b78] } ;      # its mnemonic's key,
[*] -> [* | p:ptr:rax]
inline :asm oa-nops { lea rax, [rel l2s_vars + 0x1b80] } ;      # its operands,
[*] -> [* | p:ptr:rax]
inline :asm oa-ipfx { lea rax, [rel l2s_vars + 0x1b88] } ;      # its prefixes' bytes and their count,
[*] -> [* | p:ptr:rax]
inline :asm oa-ipfxn { lea rax, [rel l2s_vars + 0x1b90] } ;
[*] -> [* | p:ptr:rax]
inline :asm oa-iflags { lea rax, [rel l2s_vars + 0x1b98] } ;    # its fixups' flags (2 call or jmp, 4 a branch, 8 an imm32 of a
         # 32-bit operation: zero-extended, R_X86_64_32 as NASM's)
[*] -> [* | p:ptr:rax]
inline :asm oa-isjump { lea rax, [rel l2s_vars + 0x1ba0] } ;    # it became a jump item
[*] -> [* | p:ptr:rax]
inline :asm e-opc { lea rax, [rel l2s_vars + 0x1ba8] } ;        # oa-emit's opcode (bytes, the first
[*] -> [* | p:ptr:rax]
inline :asm e-opn { lea rax, [rel l2s_vars + 0x1bb0] } ;        # lowest) and its length, ModRM's reg,
[*] -> [* | p:ptr:rax]
inline :asm e-reg { lea rax, [rel l2s_vars + 0x1bb8] } ;        # the r/m operand, REX.W, the operand
[*] -> [* | p:ptr:rax]
inline :asm e-rm { lea rax, [rel l2s_vars + 0x1bc0] } ;         # size prefix (0x66 or 0), a mandatory
[*] -> [* | p:ptr:rax]
inline :asm e-w { lea rax, [rel l2s_vars + 0x1bc8] } ;          # prefix (0: none), the immediate's
[*] -> [* | p:ptr:rax]
inline :asm e-pfx { lea rax, [rel l2s_vars + 0x1bd0] } ;        # size (0: none), value, label (-1:
[*] -> [* | p:ptr:rax]
inline :asm e-mand { lea rax, [rel l2s_vars + 0x1bd8] } ;       # none) and its addend, and the byte
[*] -> [* | p:ptr:rax]
inline :asm e-imms { lea rax, [rel l2s_vars + 0x1be0] } ;       # registers to check (0: none)
[*] -> [* | p:ptr:rax]
inline :asm e-immv { lea rax, [rel l2s_vars + 0x1be8] } ;
[*] -> [* | p:ptr:rax]
inline :asm e-immsym { lea rax, [rel l2s_vars + 0x1bf0] } ;
[*] -> [* | p:ptr:rax]
inline :asm e-immadd { lea rax, [rel l2s_vars + 0x1bf8] } ;
[*] -> [* | p:ptr:rax]
inline :asm e-b1 { lea rax, [rel l2s_vars + 0x1c00] } ;
[*] -> [* | p:ptr:rax]
inline :asm e-b2 { lea rax, [rel l2s_vars + 0x1c08] } ;
[*] -> [* | p:ptr:rax]
inline :asm m-mode { lea rax, [rel l2s_vars + 0x1c10] } ;       # the r/m operand: 0 a register, 1
[*] -> [* | p:ptr:rax]
inline :asm m-modrm { lea rax, [rel l2s_vars + 0x1c18] } ;      # rip-relative, 2 memory; ModRM, SIB
[*] -> [* | p:ptr:rax]
inline :asm m-sib { lea rax, [rel l2s_vars + 0x1c20] } ;        # (-1: none), the displacement's size
[*] -> [* | p:ptr:rax]
inline :asm m-dsz { lea rax, [rel l2s_vars + 0x1c28] } ;        # and value, and whether a label
[*] -> [* | p:ptr:rax]
inline :asm m-dval { lea rax, [rel l2s_vars + 0x1c30] } ;       # fills it
[*] -> [* | p:ptr:rax]
inline :asm m-dsym { lea rax, [rel l2s_vars + 0x1c38] } ;
[*] -> [* | p:ptr:rax]
inline :asm oa-taddr { lea rax, [rel l2s_vars + 0x1c40] } ;     # .text's address and end, .data's
[*] -> [* | p:ptr:rax]
inline :asm oa-tend { lea rax, [rel l2s_vars + 0x1c48] } ;      # address, .bss's
[*] -> [* | p:ptr:rax]
inline :asm oa-daddr { lea rax, [rel l2s_vars + 0x1c50] } ;
[*] -> [* | p:ptr:rax]
inline :asm oa-baddr { lea rax, [rel l2s_vars + 0x1c58] } ;
[*] -> [* | t:OaTimes:rax]
inline :asm oa-times { lea rax, [rel l2s_vars + 0x1c60] } ;     # the phases' times
[*] -> [* | p:ptr:rax]
inline :asm opt-backend { lea rax, [rel l2s_vars + 0x1c88] } ;  # --backend: 0 not given, 1 nasm,
                                        # 3 native
[*] -> [* | p:ptr:rax]
inline :asm opt-verbose { lea rax, [rel l2s_vars + 0x1c90] } ;  # -v, --verbose
[*] -> [* | p:ptr:rax]
inline :asm oa-alias { lea rax, [rel l2s_vars + 0x4830] } ;       # NAME equ LABEL's (OaAliases, 0: none)
[*] -> [* | p:ptr:rax]
inline :asm oa-hasequ { lea rax, [rel l2s_vars + 0x1c98] } ;    # a line looks like an equ

# The symbol's entry.
[* | id:int] -> [* | e:OaSym]
inline word oa-sym@ OaSym.size * oa-syms OaBuf.a@ + end

# The instruction's operands.
[*] -> [* | o:OaOpnd]
inline word o0 oa-ops @ end
[*] -> [* | o:OaOpnd]
inline word o1 oa-ops @ 1 OaOpnd.[] end
[*] -> [* | o:OaOpnd]
inline word o2 oa-ops @ 2 OaOpnd.[] end

# ---- Buffers and failure

# The buffer at var made, empty, with room for size bytes (one
# kept from the last assembly, as the library's evals keep theirs, emptied
# when it has the room).
[*, var:OaBuf | size:int] -> [*]
word oa-buf
    let v:OaBuf size in
        v.a@ if
            v.cap@ size >= if 0 v.n! ret end
            v.a@ hfree
        end
        size halloc
        dup 0 == if "out of memory" l2s-die end
        v.a!
        0 v.n!
        size v.cap!
    end
end

# The buffer at var freed.
[* | var:OaBuf] -> [*]
word oa-unbuf
    let v:OaBuf in
        v.a@ if v.a@ hfree end
        0 v.a! 0 v.n! 0 v.cap!
    end
end

# Room for need more bytes (and 8 to spare) in the buffer at
# var, which doubles as it grows.
[*, var:OaBuf | need:int] -> [*]
word oa-room
    let v:OaBuf need in
        v.n@ need + 8 + v.cap@ > if
            v.cap@ 2 * v.n@ need + 64 + max
            let cap in
                v.a@ cap hrealloc
                dup 0 == if "out of memory" l2s-die end
                v.a!
                cap v.cap!
            end
        end
    end
end

# The bytes appended to the buffer at var.
[*, var:OaBuf, a:ptr | n:int] -> [*]
word oa-put
    let v:OaBuf a n in
        v n oa-room
        v.a@ v.n@ + a n memcpy 2drop
        n v.n+!
    end
end

# n zero bytes appended to the buffer at var.
[*, var:OaBuf | n:int] -> [*]
word oa-zeros
    let v:OaBuf n in
        v n oa-room
        v.a@ v.n@ + n 0 memset_bytes
        n v.n+!
    end
end

# The own assembler cannot build the program: why (the first
# reason given is kept, in the pool).
[*, a:ptr, n:int, a2:ptr | n2:int] -> [*]
word oa-fail2
    oa-why @ if 2drop 2drop ret end
    pool-free @ >r
    2swap pool-str pool-str 0 pool-byte
    oa-why r> !
end

[*, a:ptr | n:int] -> [*]
word oa-fail 0 0 oa-fail2 end

# The reason, then the operand read.
[*, a:ptr | n:int] -> [*]
word oa-fail-raw oa-rawa @ oa-rawn @ oa-fail2 end

# ---- The DWARF sections: .debug_frame,
# .debug_info, .debug_abbrev and .debug_line (k 0 to 3, section 5 + k),
# each one's bytes in oa-gb after those of the one given before it

[* | k:int] -> [*, a:ptr | n:int]
word oa-gname
    dup 0 == if drop ".debug_frame" ret end
    dup 1 == if drop ".debug_info" ret end
    dup 4 == if drop ".rodata" ret end
    2 == if ".debug_abbrev" else ".debug_line" end
end

# Where section k starts in oa-gb (-1: not given).
[* | k:int] -> [* | start:int]
word oa-gstart 8 * oa-gsec + @ end

# Where it ends: where the next one starts, or oa-gb's end.
[* | k:int] -> [* | end:int]
word oa-gend
    oa-gstart oa-gb OaBuf.n@
    let s e in
        5 for
            5 r@ - oa-gstart
            dup s > over e < and if e! else drop end
        end
        e
    end
end

# Its size (0: not given, or empty: not written).
[* | k:int] -> [* | n:int]
word oa-glen dup oa-gstart 0 < if drop 0 else dup oa-gend swap oa-gstart - end end

# How many sections written come before it.
[* | k:int] -> [* | r:any]
word oa-grank
    0 swap
    for
        r@ 1 - oa-glen 0 != if 1 + end
    end
end

# Section k read from here on (again only right after its own bytes).
[* | k:int] -> [*]
word oa-gsect
    dup 5 + oa-sect swap !
    dup oa-gstart 0 >= if
        dup oa-gend oa-gb OaBuf.n@ != if "section given again: " rot oa-gname oa-fail2 else drop end
        ret
    end
    # (one that starts here is empty: not given, or it would have k's bytes)
    5 for
        5 r@ - dup oa-gstart oa-gb OaBuf.n@ == if 8 * oa-gsec + -1 ! else drop end
    end
    8 * oa-gsec + oa-gb OaBuf.n@ !
end

# A symbol's name.
[* | id:int] -> [*, a:ptr | n:int]
word oa-name
    oa-sym@
    dup OaSym.name@ oa-names OaBuf.a@ + swap OaSym.len@
end

# ---- Scanning (the hot loops, in assembly)

# A byte of .text's bytes.
[* | byte:int:rax] -> [*]
:asm oa-b {
    mov rcx, [rel l2s_vars + 0x19a8]
    mov rdx, [rel l2s_vars + 0x19a0]
    mov [rdx + rcx], al
    inc rcx
    mov [rel l2s_vars + 0x19a8], rcx
} ;

# The value's low size bytes (1, 2, 4 or 8) in .text's bytes,
# little-endian (8 are stored: oa-room leaves 8 to spare).
[*, value:any:rax | size:int:rcx] -> [*]
:asm oa-imm {
    mov rdx, [rel l2s_vars + 0x19a0]
    add rdx, [rel l2s_vars + 0x19a8]
    mov [rdx], rax
    add [rel l2s_vars + 0x19a8], rcx
} ;

# The same in the buffer at oa-dst.
[*, value:any:rax | size:int:rcx] -> [*]
:asm oa-dimm {
    mov rsi, [rel l2s_vars + 0x1b30]
    mov rdx, [rsi]
    add rdx, [rsi + 8]
    mov [rdx], rax
    add [rsi + 8], rcx
} ;

# The value's low size bytes at addr, little-endian.
[*, addr:ptr:rdi, value:any:rax | size:int:rcx] -> [*]
:asm oa-store {
.next:
    test rcx, rcx
    jz .done
    mov [rdi], al
    shr rax, 8
    inc rdi
    dec rcx
    jmp .next
.done:
} ;

# The line at p (up to a newline or end), its comment
# (from a ; outside quotes) left out and the space around it; next is
# where the next line starts.
[*, p:ptr | end:ptr] -> [*, next:any, a:any | n:int]
:asm oa-next-line {
    mov rdx, [r12]
    mov rsi, [r12 + 8]
    sub r12, 8
    mov r9, [rel l2s_vars + 0x1b28]
    mov rdi, rsi
    xor ecx, ecx
    mov r8, -1
.scan:
    test ecx, ecx
    jnz .scanq
.fast:
    cmp rdi, rdx
    jae .eol
    movzx eax, byte [rdi]
    test byte [r9 + rax], 32
    jnz .special
    inc rdi
    jmp .fast
.scanq:
    cmp rdi, rdx
    jae .eol
    movzx eax, byte [rdi]
.special:
    cmp al, 10
    je .eol
    test ecx, ecx
    jnz .inq
    cmp al, 59
    je .comment
    cmp al, 39
    je .q
    cmp al, 34
    je .q
    cmp al, 96
    je .q
    inc rdi
    jmp .scan
.q:
    mov ecx, eax
    inc rdi
    jmp .scan
.inq:
    cmp ecx, 96
    jne .inq1
    cmp al, 92
    jne .inq1
    lea r11, [rdi + 1]
    cmp r11, rdx
    jae .inq2
    cmp byte [r11], 10
    je .inq2
    add rdi, 2
    jmp .scan
.inq1:
    cmp eax, ecx
    jne .inq2
    xor ecx, ecx
.inq2:
    inc rdi
    jmp .scan
.comment:
    mov r8, rdi
.c2:
    inc rdi
    cmp rdi, rdx
    jae .eol
    cmp byte [rdi], 10
    jne .c2
.eol:
    mov r10, rdi
    cmp rdi, rdx
    jae .last
    inc r10
.last:
    mov [r12 + 16], r10
    cmp r8, -1
    je .lt
    mov rdi, r8
.lt:
    cmp rsi, rdi
    jae .tr
    movzx eax, byte [rsi]
    test byte [r9 + rax], 4
    jz .tr
    inc rsi
    jmp .lt
.tr:
    cmp rdi, rsi
    jbe .out
    movzx eax, byte [rdi - 1]
    test byte [r9 + rax], 4
    jz .out
    dec rdi
    jmp .tr
.out:
    mov [r12 + 8], rsi
    sub rdi, rsi
    mov [r12], rdi
} ;

# The text without the space around it (C's isspace).
[*, a:any | n:int] -> [*, a:ptr | n:int]
:asm oa-trim {
    mov rcx, [r12]
    mov rsi, [r12 + 8]
    mov r9, [rel l2s_vars + 0x1b28]
    lea rdi, [rsi + rcx]
.lt:
    cmp rsi, rdi
    jae .tr
    movzx eax, byte [rsi]
    test byte [r9 + rax], 4
    jz .tr
    inc rsi
    jmp .lt
.tr:
    cmp rdi, rsi
    jbe .out
    movzx eax, byte [rdi - 1]
    test byte [r9 + rax], 4
    jz .out
    dec rdi
    jmp .tr
.out:
    mov [r12 + 8], rsi
    sub rdi, rsi
    mov [r12], rdi
} ;

# The text up to the next comma outside brackets and quotes
# (trimmed), and where the text after that comma starts (e + 1 after the
# last).
[*, p:ptr | e:any] -> [*, p:any, a:any | n:int]
:asm oa-part {
    mov rdx, [r12]
    mov rsi, [r12 + 8]
    sub r12, 8
    mov rdi, rsi
    xor ecx, ecx
    xor r8d, r8d
.scan:
    cmp rdi, rdx
    jae .end
    movzx eax, byte [rdi]
    test ecx, ecx
    jz .noq
    cmp ecx, 96
    jne .inq
    cmp al, 92
    jne .inq
    lea r11, [rdi + 1]
    cmp r11, rdx
    jae .adv
    mov rdi, r11
    jmp .adv
.inq:
    cmp eax, ecx
    jne .adv
    xor ecx, ecx
    jmp .adv
.noq:
    cmp al, 44
    jne .q1
    test r8, r8
    jz .end
    jmp .adv
.q1:
    cmp al, 39
    je .setq
    cmp al, 34
    je .setq
    cmp al, 96
    je .setq
    cmp al, 91
    jne .q2
    inc r8
    jmp .adv
.q2:
    cmp al, 93
    jne .adv
    dec r8
    jmp .adv
.setq:
    mov ecx, eax
.adv:
    inc rdi
    jmp .scan
.end:
    lea rax, [rdi + 1]
    mov [r12 + 16], rax
    mov r9, [rel l2s_vars + 0x1b28]
.lt:
    cmp rsi, rdi
    jae .tr
    movzx eax, byte [rsi]
    test byte [r9 + rax], 4
    jz .tr
    inc rsi
    jmp .lt
.tr:
    cmp rdi, rsi
    jbe .out
    movzx eax, byte [rdi - 1]
    test byte [r9 + rax], 4
    jz .out
    dec rdi
    jmp .tr
.out:
    mov [r12 + 8], rsi
    sub rdi, rsi
    mov [r12], rdi
} ;

# The next term of a sum: its sign (the + and - before it), its text (trimmed;
# n -1 when there is none) and where the text after it starts (at the + or -
# that ends it).  A + or - after a * is the sign of a factor; with a <<
# outside parentheses, all the rest is one term (a shift, below + and -).
[*, p:ptr | e:any] -> [*, p:any, sign:any, a:any | n:int]
:asm oa-term {
    mov rdx, [r12]
    mov rsi, [r12 + 8]
    sub r12, 16
    mov r9, [rel l2s_vars + 0x1b28]
    mov r10, 1
.lead:
    cmp rsi, rdx
    jae .none
    movzx eax, byte [rsi]
    test byte [r9 + rax], 4
    jnz .lskip
    cmp al, 43
    je .lskip
    cmp al, 45
    jne .start
    neg r10
.lskip:
    inc rsi
    jmp .lead
.none:
    mov [r12 + 24], rsi
    mov [r12 + 16], r10
    mov [r12 + 8], rsi
    mov qword [r12], -1
    jmp .done
.start:
    mov rdi, rsi
    xor ecx, ecx
    xor r8d, r8d
.ps:
    cmp rdi, rdx
    jae .psend
    movzx eax, byte [rdi]
    test ecx, ecx
    jz .psnq
    cmp ecx, 96
    jne .psiq
    cmp al, 92
    jne .psiq
    lea r11, [rdi + 1]
    cmp r11, rdx
    jae .psadv
    mov rdi, r11
    jmp .psadv
.psiq:
    cmp eax, ecx
    jne .psadv
    xor ecx, ecx
    jmp .psadv
.psnq:
    cmp al, 39
    je .psq
    cmp al, 34
    je .psq
    cmp al, 96
    je .psq
    cmp al, 40
    je .psopen
    cmp al, 41
    je .psclose
    cmp al, 60
    jne .psadv
    test r8, r8
    jnz .psadv
    lea r11, [rdi + 1]
    cmp r11, rdx
    jae .psadv
    cmp byte [r11], 60
    jne .psadv
    mov rdi, rdx
    jmp .end
.psq:
    mov ecx, eax
    jmp .psadv
.psopen:
    inc r8
    jmp .psadv
.psclose:
    dec r8
.psadv:
    inc rdi
    jmp .ps
.psend:
    mov rdi, rsi
    xor ecx, ecx
    xor r8d, r8d
.scan:
    cmp rdi, rdx
    jae .end
    movzx eax, byte [rdi]
    test ecx, ecx
    jz .nq
    cmp ecx, 96
    jne .inq
    cmp al, 92
    jne .inq
    lea r11, [rdi + 1]
    cmp r11, rdx
    jae .adv
    mov rdi, r11
    jmp .adv
.inq:
    cmp eax, ecx
    jne .adv
    xor ecx, ecx
    jmp .adv
.nq:
    cmp al, 39
    je .sq
    cmp al, 34
    je .sq
    cmp al, 96
    je .sq
    cmp al, 40
    je .open
    cmp al, 41
    je .close
    cmp al, 43
    je .op
    cmp al, 45
    jne .adv
.op:
    test r8, r8
    jnz .adv
    mov r11, rdi
.opb:
    cmp r11, rsi
    jbe .end
    dec r11
    movzx eax, byte [r11]
    test byte [r9 + rax], 4
    jnz .opb
    cmp al, 42
    je .adv
    jmp .end
.open:
    inc r8
    jmp .adv
.close:
    dec r8
    jmp .adv
.sq:
    mov ecx, eax
.adv:
    inc rdi
    jmp .scan
.end:
    mov [r12 + 24], rdi
    mov [r12 + 16], r10
.tr:
    cmp rdi, rsi
    jbe .out
    movzx eax, byte [rdi - 1]
    test byte [r9 + rax], 4
    jz .out
    dec rdi
    jmp .tr
.out:
    mov [r12 + 8], rsi
    sub rdi, rsi
    mov [r12], rdi
.done:
} ;

# The length of the text before its first space or tab.
[*, a:any:rsi | n:int:rcx] -> [* | k:int:rax]
:asm oa-wordlen {
    xor eax, eax
.next:
    cmp rax, rcx
    jae .done
    movzx edx, byte [rsi + rax]
    cmp dl, 32
    je .done
    cmp dl, 9
    je .done
    inc rax
    jmp .next
.done:
} ;

# The length of the text before its first space.
[*, a:any:rsi | n:int:rcx] -> [* | k:int:rax]
:asm oa-splen {
    xor eax, eax
.next:
    cmp rax, rcx
    jae .done
    cmp byte [rsi + rax], 32
    je .done
    inc rax
    jmp .next
.done:
} ;

# Where the byte c first is in the text (-1: nowhere).
[*, a:any:rsi, n:int:rcx | c:any:rdx] -> [* | i:int:rax]
:asm oa-chr {
    xor eax, eax
.next:
    cmp rax, rcx
    jae .none
    cmp [rsi + rax], dl
    je .done
    inc rax
    jmp .next
.none:
    mov rax, -1
.done:
} ;

# A byte of the text is marked (not 0) in the table of 256 bytes.
[*, a:any:rsi, n:int:rcx | table:any:rdi] -> [* | bool:rax]
:asm oa-anyin {
    xor eax, eax
.next:
    test rcx, rcx
    jz .done
    movzx edx, byte [rsi]
    cmp byte [rdi + rdx], 0
    jne .yes
    inc rsi
    dec rcx
    jmp .next
.yes:
    mov eax, 1
.done:
} ;

# Past the spaces and tabs at a.
[*, a:any:rsi | e:any:rdx] -> [* | a:ptr:rsi]
:asm oa-skipsp {
.next:
    cmp rsi, rdx
    jae .done
    movzx eax, byte [rsi]
    cmp al, 32
    je .skip
    cmp al, 9
    jne .done
.skip:
    inc rsi
    jmp .next
.done:
} ;

# Past the spaces at a.
[*, a:any:rsi | e:any:rdx] -> [* | a:ptr:rsi]
:asm oa-skip1 {
.next:
    cmp rsi, rdx
    jae .done
    cmp byte [rsi], 32
    jne .done
    inc rsi
    jmp .next
.done:
} ;

# The length of the label at the text's start (0: none).
[*, a:any:rsi | n:int:rcx] -> [* | k:int:rax]
:asm oa-identlen {
    mov rdi, [rel l2s_vars + 0x1b28]
    xor eax, eax
    test rcx, rcx
    jz .done
    movzx edx, byte [rsi]
    test byte [rdi + rdx], 1
    jz .done
    inc rax
.next:
    cmp rax, rcx
    jae .done
    movzx edx, byte [rsi + rax]
    test byte [rdi + rdx], 2
    jz .done
    inc rax
    jmp .next
.done:
} ;

# The text is a symbol.
[*, a:ptr | n:int] -> [* | bool]
word oa-symbol?
    2dup oa-identlen over == swap 0 > and nip
end

# The text lowercased, 7 bits a byte, the first byte lowest (0:
# more than 9 bytes, or one not ASCII): mnemonics, registers, directives.
[*, a:any:rsi | n:int:rcx] -> [* | key:any:rax]
:asm oa-key {
    xor eax, eax
    cmp rcx, 9
    ja .none
    test rcx, rcx
    jz .done
.next:
    movzx edx, byte [rsi + rcx - 1]
    test dl, dl
    js .none
    lea edi, [rdx - 65]
    cmp edi, 25
    ja .keep
    or edx, 32
.keep:
    shl rax, 7
    or rax, rdx
    dec rcx
    jnz .next
    jmp .done
.none:
    xor eax, eax
.done:
} ;

# The same, its spaces left out (an address's terms are read so).
[*, a:any:rsi | n:int:rcx] -> [* | key:any:rax]
:asm oa-keyns {
    xor eax, eax
    xor r8d, r8d
    test rcx, rcx
    jz .done
.next:
    movzx edx, byte [rsi + rcx - 1]
    cmp dl, 32
    je .skip
    test dl, dl
    js .none
    inc r8
    cmp r8, 9
    ja .none
    lea edi, [rdx - 65]
    cmp edi, 25
    ja .keep
    or edx, 32
.keep:
    shl rax, 7
    or rax, rdx
.skip:
    dec rcx
    jnz .next
    jmp .done
.none:
    xor eax, eax
.done:
} ;

# An entry of a table by key (1024 of them).
struct OaKey
    field key int       # (oa-key's; 0: free)
    field val int
end

# The value of the key in a table of 1024 OaKey (0: none).
[*, key:any:rax | table:any:rdi] -> [* | value:any:rax]
:asm oa-tab-get {
    mov rcx, rax
    imul rcx, rcx, 0x5bd1e995
    shr rcx, 20
    and ecx, 1023
.probe:
    mov rsi, rcx
    shl rsi, 4
    mov rdx, [rdi + rsi]
    test rdx, rdx
    jz .none
    cmp rdx, rax
    je .found
    inc ecx
    and ecx, 1023
    jmp .probe
.found:
    mov rax, [rdi + rsi + 8]
    jmp .done
.none:
    xor eax, eax
.done:
} ;

[*, key:int, value:int | table:OaKey] -> [*]
word oa-tab-put
    let k v t:OaKey in
        k 0x5bd1e995 * 20 shr 1023 band
        begin
            t over OaKey.[] OaKey.key@ 0 == if break end
            1 + 1023 band
        again
        t swap OaKey.[]
        let e:OaKey in k e.key! v e.val! end
    end
end
wrapping

# The hash continued over the bytes (h * 31 + byte).
[*, h:int:rax, a:any:rsi | n:int:rcx] -> [* | h:int:rax]
:asm oa-strhash {
    test rcx, rcx
    jz .done
.next:
    imul rax, rax, 31
    movzx edx, byte [rsi]
    add rax, rdx
    inc rsi
    dec rcx
    jnz .next
.done:
} ;

# The text as a number of that base (every byte one
# of its digits, at least one).
[*, a:any, n:int | base:any] -> [*, value:any | ok:bool]
:asm oa-digits {
    mov r8, [r12]
    mov rcx, [r12 + 8]
    mov rsi, [r12 + 16]
    add r12, 8
    xor eax, eax
    test rcx, rcx
    jz .bad
.next:
    movzx edx, byte [rsi]
    lea edi, [rdx - 48]
    cmp edi, 9
    jbe .have
    or edx, 32
    lea edi, [rdx - 87]
    cmp edi, 10
    jb .bad
.have:
    cmp rdi, r8
    jae .bad
    imul rax, r8
    add rax, rdi
    inc rsi
    dec rcx
    jnz .next
    mov [r12 + 8], rax
    mov qword [r12], 1
    jmp .done
.bad:
    mov qword [r12 + 8], 0
    mov qword [r12], 0
.done:
} ;

# The text b m is in the text a n.
[*, a:any:rsi, n:int:rcx, b:any:rdi | m:any:r8] -> [* | bool:rax]
:asm oa-find {
    xor eax, eax
    test r8, r8
    jz .yes
    sub rcx, r8
    jl .done
.outer:
    xor edx, edx
.inner:
    movzx r9d, byte [rsi + rdx]
    cmp r9b, [rdi + rdx]
    jne .miss
    inc rdx
    cmp rdx, r8
    jb .inner
.yes:
    mov eax, 1
    jmp .done
.miss:
    inc rsi
    dec rcx
    jge .outer
.done:
} ;

# The n bytes at a against those at b (-1, 0, 1, unsigned).
[*, a:any:rsi, b:any:rdi | n:int:rcx] -> [* | c:any:rax]
:asm oa-memcmp {
    xor eax, eax
.next:
    test rcx, rcx
    jz .done
    movzx edx, byte [rsi]
    movzx r8d, byte [rdi]
    cmp edx, r8d
    jb .less
    ja .more
    inc rsi
    inc rdi
    dec rcx
    jmp .next
.less:
    mov rax, -1
    jmp .done
.more:
    mov eax, 1
.done:
} ;

# The monotonic clock.
[*] -> [* | ns:any]
word oa-now
    1 oa-cls @ 256 + syscall.clock_gettime drop
    oa-cls @ 256 + @ 1000000000 * oa-cls @ 264 + @ +
end


# ---- Tables: mnemonics, directives and size words; registers
#
# A mnemonic's value is its class (the low byte) and a parameter: 1 one of
# no operands (its bytes and their count, << 24), 2 jmp, 3 jcc (the
# condition), 4 call, 5 loop and jrcxz (the opcode), 7 the ALU's (ModRM's
# digit), 8 mov, 9 test, 10 lea, 11 inc and dec, 12 not, neg, mul, div,
# idiv, 13 imul, 14 shifts and rotates, 15 movzx and movsx, 16 movsxd, 17
# setcc, 18 cmovcc, 19 push and pop, 20 xchg, 21 cmpxchg and xadd, 22 movq
# and movd, 23 movsd and movss, 24 movapd, movaps, movupd, movups, 25 the
# SSE operations (prefix << 8 | opcode), 26 cvtsi2sd and cvtsi2ss, 27 the
# conversions to integers, 28 bswap, 29 bt, bts, btr, btc, 30 bsf, bsr,
# popcnt, lzcnt, tzcnt; 100 section, segment, 101 global, 102 extern, 103
# default, 104 bits, 105 times, 106 db, dw, dd, dq (the size), 107 resb,
# resw, resd, resq (the unit), 108 align and alignb (1: align), 110 a prefix
# (rep, lock: its byte), 120 a size word (the size), 121 short, near,
# strict, ptr and abs.  A register's value: its kind ('r', 'h' ah to bh,
# 'x'), number << 8 and size << 16.

[*, a:ptr, n:int | value:int] -> [*]
word oa-mn! -rot oa-key swap oa-mtab @ oa-tab-put end

[*, a:ptr, n:int, kind:int, num:int | size:int] -> [*]
word oa-reg!
    16 shl swap 8 shl bor bor
    -rot oa-key swap oa-rtab @ oa-tab-put
end

# A condition's jcc, setcc and cmovcc.
[*, a:ptr, n:int | code:int] -> [*]
word oa-cond!
    let a n c in
        a n oa-key
        let k in
            "j" oa-key k 7 shl bor c 8 shl 3 bor oa-mtab @ oa-tab-put
            "set" oa-key k 21 shl bor c 8 shl 17 bor oa-mtab @ oa-tab-put
            "cmov" oa-key k 28 shl bor c 8 shl 18 bor oa-mtab @ oa-tab-put
        end
    end
end

# A mnemonic of no operands.
[*, a:ptr, n:int, bytes:int | count:int] -> [*]
word oa-none! 24 shl bor 8 shl 1 bor oa-mn! end

# A general register's four names.
[*, r8-a:ptr, r8-n:int, r16-a:ptr, r16-n:int, r32-a:ptr, r32-n:int, r64-a:ptr, r64-n:int | num:int] -> [*]
word oa-gpr!
    let a1 n1 a2 n2 a3 n3 a4 n4 num in
        a1 n1 'r' num 1 oa-reg!
        a2 n2 'r' num 2 oa-reg!
        a3 n3 'r' num 4 oa-reg!
        a4 n4 'r' num 8 oa-reg!
    end
end

# The tables made (once) and the classes of bytes: 1 a label's first
# byte (a letter, _ . $ ? @), 2 a label's (and digits, # ~), 4 space (C's
# isspace), 8 a %define's name (letters, digits, _), 16 the first of a
# label in a difference (a letter, _ . $ ?), 32 one a line's scan stops at
# (a newline, ; and the quotes).
[*] -> [*]
word oa-init
    oa-mtab @ if ret end
    512 halloc dup 512 0 memset_bytes oa-cls swap !
    256 for
        256 r@ -
        let ch in
            0
            ch is? ['a'..'z' | 'A'..'Z']
            let alpha in
                alpha ch '_' == or ch '.' == or ch '$' == or ch '?' == or ch '@' == or if 1 bor end
                alpha ch is? ['0'..'9'] or ch '_' == or ch '.' == or ch '$' == or
                ch '?' == or ch '@' == or ch '#' == or ch '~' == or if 2 bor end
                ch is? [32 | 9..13] if 4 bor end
                alpha ch is? ['0'..'9'] or ch '_' == or if 8 bor end
                alpha ch '_' == or ch '.' == or ch '$' == or ch '?' == or if 16 bor end
                ch is? [10 | ';' | 39 | 34 | 96] if 32 bor end
            end
            oa-cls @ ch + swap u8!
        end
    end
    16384 halloc dup 16384 0 memset_bytes oa-mtab swap !
    16384 halloc dup 16384 0 memset_bytes oa-rtab swap !
    # (the operands: three of an instruction, one of a datum)
    OaOpnd.size 4 * dup halloc dup rot 0 memset_bytes oa-ops swap !
    "ret" 0xc3 1 oa-none! "syscall" 0x050f 2 oa-none! "cqo" 0x9948 2 oa-none!
    "cdq" 0x99 1 oa-none! "cdqe" 0x9848 2 oa-none! "nop" 0x90 1 oa-none!
    "int3" 0xcc 1 oa-none! "hlt" 0xf4 1 oa-none! "leave" 0xc9 1 oa-none!
    "ud2" 0x0b0f 2 oa-none! "cld" 0xfc 1 oa-none! "std" 0xfd 1 oa-none!
    "pause" 0x90f3 2 oa-none! "mfence" 0xf0ae0f 3 oa-none! "lfence" 0xe8ae0f 3 oa-none!
    "sfence" 0xf8ae0f 3 oa-none! "rdtsc" 0x310f 2 oa-none! "cpuid" 0xa20f 2 oa-none!
    "movsb" 0xa4 1 oa-none! "movsq" 0xa548 2 oa-none! "stosb" 0xaa 1 oa-none!
    "stosq" 0xab48 2 oa-none! "lodsb" 0xac 1 oa-none! "cmpsb" 0xa6 1 oa-none!
    "scasb" 0xae 1 oa-none!
    "jmp" 2 oa-mn! "call" 4 oa-mn! "loop" 0xe205 oa-mn! "jrcxz" 0xe305 oa-mn!
    "o" 0 oa-cond! "no" 1 oa-cond! "b" 2 oa-cond! "c" 2 oa-cond! "nae" 2 oa-cond!
    "ae" 3 oa-cond! "nb" 3 oa-cond! "nc" 3 oa-cond! "e" 4 oa-cond! "z" 4 oa-cond!
    "ne" 5 oa-cond! "nz" 5 oa-cond! "be" 6 oa-cond! "na" 6 oa-cond! "a" 7 oa-cond!
    "nbe" 7 oa-cond! "s" 8 oa-cond! "ns" 9 oa-cond! "p" 10 oa-cond! "pe" 10 oa-cond!
    "np" 11 oa-cond! "po" 11 oa-cond! "l" 12 oa-cond! "nge" 12 oa-cond!
    "ge" 13 oa-cond! "nl" 13 oa-cond! "le" 14 oa-cond! "ng" 14 oa-cond!
    "g" 15 oa-cond! "nle" 15 oa-cond!
    "add" 0x007 oa-mn! "or" 0x107 oa-mn! "adc" 0x207 oa-mn! "sbb" 0x307 oa-mn!
    "and" 0x407 oa-mn! "sub" 0x507 oa-mn! "xor" 0x607 oa-mn! "cmp" 0x707 oa-mn!
    "mov" 8 oa-mn! "test" 9 oa-mn! "lea" 10 oa-mn! "inc" 0x00b oa-mn! "dec" 0x10b oa-mn!
    "not" 0x20c oa-mn! "neg" 0x30c oa-mn! "mul" 0x40c oa-mn! "div" 0x60c oa-mn!
    "idiv" 0x70c oa-mn! "imul" 13 oa-mn!
    "rol" 0x00e oa-mn! "ror" 0x10e oa-mn! "rcl" 0x20e oa-mn! "rcr" 0x30e oa-mn!
    "shl" 0x40e oa-mn! "sal" 0x40e oa-mn! "shr" 0x50e oa-mn! "sar" 0x70e oa-mn!
    "movzx" 0xb60f oa-mn! "movsx" 0xbe0f oa-mn! "movsxd" 16 oa-mn!
    "push" 0x113 oa-mn! "pop" 0x013 oa-mn! "xchg" 20 oa-mn!
    "cmpxchg" 0xb015 oa-mn! "xadd" 0xc015 oa-mn! "movq" 0x116 oa-mn! "movd" 0x016 oa-mn!
    "movsd" 0xf217 oa-mn! "movss" 0xf317 oa-mn!
    "movapd" 0x12818 oa-mn! "movaps" 0x02818 oa-mn! "movupd" 0x11018 oa-mn! "movups" 0x01018 oa-mn!
    "addsd" 0xf25819 oa-mn! "subsd" 0xf25c19 oa-mn! "mulsd" 0xf25919 oa-mn!
    "divsd" 0xf25e19 oa-mn! "sqrtsd" 0xf25119 oa-mn! "minsd" 0xf25d19 oa-mn!
    "maxsd" 0xf25f19 oa-mn! "addss" 0xf35819 oa-mn! "subss" 0xf35c19 oa-mn!
    "mulss" 0xf35919 oa-mn! "divss" 0xf35e19 oa-mn! "ucomisd" 0x662e19 oa-mn!
    "comisd" 0x662f19 oa-mn! "xorpd" 0x665719 oa-mn! "andpd" 0x665419 oa-mn!
    "orpd" 0x665619 oa-mn! "andnpd" 0x665519 oa-mn! "xorps" 0x005719 oa-mn!
    "andps" 0x005419 oa-mn! "cvtsd2ss" 0xf25a19 oa-mn! "cvtss2sd" 0xf35a19 oa-mn!
    "unpcklpd" 0x661419 oa-mn!
    "cvtsi2sd" 0xf21a oa-mn! "cvtsi2ss" 0xf31a oa-mn!
    "cvttsd2si" 0xf22c1b oa-mn! "cvtsd2si" 0xf22d1b oa-mn!
    "cvttss2si" 0xf32c1b oa-mn! "cvtss2si" 0xf32d1b oa-mn!
    "bswap" 28 oa-mn!
    "bt" 0xa3041d oa-mn! "bts" 0xab051d oa-mn! "btr" 0xb3061d oa-mn! "btc" 0xbb071d oa-mn!
    "bsf" 0x00bc1e oa-mn! "bsr" 0x00bd1e oa-mn! "popcnt" 0x01b81e oa-mn!
    "lzcnt" 0x01bd1e oa-mn! "tzcnt" 0x01bc1e oa-mn!
    "section" 100 oa-mn! "segment" 100 oa-mn! "global" 101 oa-mn! "extern" 102 oa-mn!
    "default" 103 oa-mn! "bits" 104 oa-mn! "times" 105 oa-mn!
    "db" 0x16a oa-mn! "dw" 0x26a oa-mn! "dd" 0x46a oa-mn! "dq" 0x86a oa-mn!
    "resb" 0x16b oa-mn! "resw" 0x26b oa-mn! "resd" 0x46b oa-mn! "resq" 0x86b oa-mn! "incbin" 109 oa-mn!
    "align" 0x16c oa-mn! "alignb" 0x06c oa-mn!
    "rep" 0xf36e oa-mn! "repe" 0xf36e oa-mn! "repz" 0xf36e oa-mn!
    "repne" 0xf26e oa-mn! "repnz" 0xf26e oa-mn! "lock" 0xf06e oa-mn!
    "byte" 0x178 oa-mn! "word" 0x278 oa-mn! "dword" 0x478 oa-mn! "qword" 0x878 oa-mn!
    "oword" 0x1078 oa-mn! "tword" 0xa78 oa-mn!
    "short" 122 oa-mn! "near" 122 oa-mn! "strict" 122 oa-mn! "far" 122 oa-mn! "to" 122 oa-mn!
    "ptr" 121 oa-mn! "abs" 121 oa-mn!
    "al" "ax" "eax" "rax" 0 oa-gpr! "cl" "cx" "ecx" "rcx" 1 oa-gpr!
    "dl" "dx" "edx" "rdx" 2 oa-gpr! "bl" "bx" "ebx" "rbx" 3 oa-gpr!
    "spl" "sp" "esp" "rsp" 4 oa-gpr! "bpl" "bp" "ebp" "rbp" 5 oa-gpr!
    "sil" "si" "esi" "rsi" 6 oa-gpr! "dil" "di" "edi" "rdi" 7 oa-gpr!
    "r8b" "r8w" "r8d" "r8" 8 oa-gpr! "r9b" "r9w" "r9d" "r9" 9 oa-gpr!
    "r10b" "r10w" "r10d" "r10" 10 oa-gpr! "r11b" "r11w" "r11d" "r11" 11 oa-gpr!
    "r12b" "r12w" "r12d" "r12" 12 oa-gpr! "r13b" "r13w" "r13d" "r13" 13 oa-gpr!
    "r14b" "r14w" "r14d" "r14" 14 oa-gpr! "r15b" "r15w" "r15d" "r15" 15 oa-gpr!
    "ah" 'h' 4 1 oa-reg! "ch" 'h' 5 1 oa-reg! "dh" 'h' 6 1 oa-reg! "bh" 'h' 7 1 oa-reg!
    "xmm0" 'x' 0 16 oa-reg! "xmm1" 'x' 1 16 oa-reg! "xmm2" 'x' 2 16 oa-reg!
    "xmm3" 'x' 3 16 oa-reg! "xmm4" 'x' 4 16 oa-reg! "xmm5" 'x' 5 16 oa-reg!
    "xmm6" 'x' 6 16 oa-reg! "xmm7" 'x' 7 16 oa-reg! "xmm8" 'x' 8 16 oa-reg!
    "xmm9" 'x' 9 16 oa-reg! "xmm10" 'x' 10 16 oa-reg! "xmm11" 'x' 11 16 oa-reg!
    "xmm12" 'x' 12 16 oa-reg! "xmm13" 'x' 13 16 oa-reg! "xmm14" 'x' 14 16 oa-reg!
    "xmm15" 'x' 15 16 oa-reg!
end

# ---- Symbols
#
# A symbol (OaSym) is known by its number in oa-syms.

# The hash table, its size doubled, the symbols put in it again.
[*] -> [*]
word oa-rehash
    oa-hash @ hfree
    oa-hmask @ 1 + 2 *
    dup 8 * halloc dup 0 == if "out of memory" l2s-die end
    dup 2 pick 8 * 0 memset_bytes oa-hash swap !
    1 - oa-hmask swap !
    oa-syms OaBuf.n@ OaSym.size /
    let n in
        0
        while dup n < do
            dup oa-sym@ OaSym.hash@ 0x9e3779b1 * 16 shr oa-hmask @ band
            begin
                dup 8 * oa-hash @ + @ 0 == if break end
                1 + oa-hmask @ band
            again
            8 * oa-hash @ + over 1 + !
            1 +
        end
        drop
    end
end
wrapping

global oa-looks     # how many names were looked up

# The symbol named by the two texts one after the
# other (a local label's scope and name, or nothing and a name); -1 when
# there is none and create is 0.
[*, a1:ptr, n1:int, a2:ptr, n2:int | create:int] -> [* | id:int]
word oa-sym-look
    oa-looks dup @ 1 + !
    let a1 n1 a2 n2 cr in
        5381 a1 n1 oa-strhash a2 n2 oa-strhash
        dup 0x9e3779b1 * 16 shr oa-hmask @ band
        let h i in
            begin
                oa-hash @ i 8 * + @
                dup 0 == if drop break end
                1 -
                dup oa-sym@
                dup OaSym.hash@ h == over OaSym.len@ n1 n2 + == and if
                    OaSym.name@ oa-names OaBuf.a@ +
                    dup a1 n1 memeq swap n1 + a2 n2 memeq and if ret end
                else
                    drop
                end
                drop
                i 1 + oa-hmask @ band i!
            again
            cr not if -1 ret end
            oa-syms OaBuf.n@ OaSym.size /
            let id in
                oa-syms OaSym.size oa-room
                oa-names n1 n2 + oa-room
                id oa-sym@
                let e:OaSym in
                    oa-names OaBuf.n@ e.name!
                    n1 n2 + e.len!
                    h e.hash!
                    0 e.flags!
                    0 e.sect!
                    -1 e.val!
                    -1 e.seq!
                    0 e.equ!
                end
                oa-names a1 n1 oa-put
                oa-names a2 n2 oa-put
                oa-syms dup OaBuf.n@ OaSym.size + OaBuf.n!
                oa-hash @ i 8 * + id 1 + !
                oa-syms OaBuf.n@ OaSym.size / 2 * oa-hmask @ > if oa-rehash end
                id
            end
        end
    end
end
wrapping

# The symbol of a label named in the code: a local one (.name)
# is the last non-local label's, $ before it left out.
[*, a:ptr | n:int] -> [* | id:int]
word oa-qsym
    over u8@ '$' == if 1 - swap 1 + swap end
    let a n in
        n 1 >= if
            a u8@ '.' == if
                n 2 < or-if a 1 + u8@ '.' != end
                oa-scope @ 0 >= and if
                    # (room first: the scope's name is in oa-names)
                    oa-names oa-scope @ oa-sym@ OaSym.len@ n + oa-room
                    oa-scope @ oa-name a n 1 oa-sym-look ret
                end
            end
        end
        0 0 a n 1 oa-sym-look
    end
end


# ---- Numbers and operands

[*, v:int, ok:bool | neg:bool] -> [*, v:int | ok:bool]
word oa-negif
    if swap 0 swap - swap end
end

# The text without its underscores (in the line buffer's
# spare room: a number is short).
[*, a:ptr | n:int] -> [*, a:ptr | n:int]
word oa-nounder
    oa-cls @ 272 +
    let a n d in
        0 0
        let k i in
            while i n < k 95 < and do
                a i + u8@ dup '_' != if d k + swap u8! 1 k+! else drop end
                1 i+!
            end
            d k
        end
    end
end

# A hexadecimal digit's value (-1: not one).
[* | c:int] -> [* | v:int]
word oa-hexval
    dup is? ['0'..'9'] if '0' - ret end
    32 bor dup is? ['a'..'f'] if 'a' - 10 + else drop -1 end
end

# The byte a backslash and c stand for in a `string` (any other c
# stands for itself, as \\ \' \" \` \?).
[* | c:int] -> [* | byte:int]
word oa-escape
    dup 'n' == if drop 10 ret end
    dup 't' == if drop 9 ret end
    dup 'r' == if drop 13 ret end
    dup 'a' == if drop 7 ret end
    dup 'b' == if drop 8 ret end
    dup 'f' == if drop 12 ret end
    dup 'v' == if drop 11 ret end
    dup 'e' == if drop 27 ret end
end

# Up to most digits of the base from i on (where they end, their value
# and how many there are).
[*, a:ptr, n:int, i:int, base:int | most:int] -> [*, i:int, v:int | count:int]
word oa-bq-digits
    let a n i base most in
        0 0
        let v k in
            while k most < i n < and and-if
                a i + u8@ oa-hexval dup 0 >= swap base < and
            end do
                v base * a i + u8@ oa-hexval + v!
                1 i+! 1 k+!
            end
            i v k
        end
    end
end

# The code point in UTF-8 as NASM writes \u and \U (up to six bytes, the
# first lowest).
[* | v:int] -> [*, bytes:int | k:int]
word oa-utf8
    dup 0x80 < if 1 ret end
    let v in
        v 0x800 < if 2 0xc0 elif v 0x10000 < if 3 0xe0 elif v 0x200000 < if 4 0xf0 else
        v 0x4000000 < if 5 0xf8 else 6 0xfc end end
        let k lead in
            v k 1 - 6 * shr lead bor 0xff band 1
            let out j in
                while j k < do
                    v k 1 - j - 6 * shr 63 band 0x80 bor j 8 * shl out bor out!
                    1 j+!
                end
                out k
            end
        end
    end
end

# The bytes of the `string`'s character or escape at i, as NASM reads
# them (\xHH, \ooo octal, \uHHHH and \UHHHHHHHH in UTF-8, \n ...): k
# of them, the first lowest, and where the next starts.
[*, a:ptr, n:int | i:int] -> [*, i:int, bytes:int | k:int]
word oa-bq-unit
    let a n i in
        a i + u8@ '\\' != i 1 + n >= or if i 1 + a i + u8@ 1 ret end
        a i + 1 + u8@
        let nx in
            nx 32 bor 'x' == if
                a n i 2 + 16 2 oa-bq-digits
                dup 0 == if drop 2drop i 2 + nx 1 ret end
                drop 1 ret
            end
            nx is? ['u' | 'U'] if
                a n i 2 + 16 nx 'u' == if 4 else 8 end oa-bq-digits
                dup 0 == if drop 2drop i 2 + nx 1 ret end
                drop oa-utf8 ret
            end
            nx is? ['0'..'7'] if
                a n i 1 + 8 3 oa-bq-digits drop 0xff band 1 ret
            end
            i 2 + nx oa-escape 1
        end
    end
end

# A `string` as a number (its first 8 bytes, the first lowest), its escapes
# read.
[*, a:ptr | n:int] -> [*, value:int | ok:bool]
word oa-bq-value
    let a n in
        0 0 0
        let i v sh in
            while i n < do
                a n i oa-bq-unit
                let i2 b k in
                    k for
                        sh 64 < if b 0xff band sh shl v bor v! end
                        b 8 shr b! 8 sh+!
                    end
                    i2 i!
                end
            end
            v 1
        end
    end
end

# An integer in NASM's notation.
[*, a:ptr | n:int] -> [*, value:int | ok:bool]
word oa-int
    oa-trim
    let a n in
        n 0 == if 0 0 ret end
        a u8@
        let c0 in
            n 3 >= c0 96 == and if
                a n + 1 - u8@ c0 == if a 1 + n 2 - oa-bq-value ret end
            end
            n 3 >= c0 is? [39 | 34] and if
                a n + 1 - u8@ c0 == if
                    0 1
                    let v i in
                        while i 1 + n < i 8 <= and do
                            v a i + u8@ i 1 - 8 * shl bor v!
                            1 i+!
                        end
                        v 1
                    end
                    ret
                end
            end
            # (quickly: not a number)
            c0 is? ['0'..'9' | '-' | '+' | '_'] not if 0 0 ret end
        end
        a n '_' oa-chr 0 >= if a n oa-nounder n! a! end
        0
        let neg in
            n 0 > if
                a u8@ is? ['-' | '+'] if
                    a u8@ '-' == neg! 1 a+! -1 n+!
                end
            end
            n 0 == if 0 0 ret end
            a u8@ '0' == n 2 >= and if
                a 1 + u8@ 32 bor
                dup 'x' == if drop a 2 + n 2 - 16 oa-digits neg oa-negif ret end
                dup 'b' == if drop a 2 + n 2 - 2 oa-digits neg oa-negif ret end
                is? ['o' | 'q'] if a 2 + n 2 - 8 oa-digits neg oa-negif ret end
            end
            n 1 > a n + 1 - u8@ 32 bor 'h' == and a u8@ '0' >= and a u8@ '9' <= and if
                a n 1 - 16 oa-digits neg oa-negif ret
            end
            a n 10 oa-digits neg oa-negif
        end
    end
end

# An equ's value.
[*, a:ptr | n:int] -> [*, value:int | ok:bool]
word oa-equ-get
    oa-nequ @ 0 == if 2drop 0 0 ret end
    0 0 2swap 0 oa-sym-look
    dup 0 < if drop 0 0 ret end
    oa-sym@ dup OaSym.flags@ 8 band if OaSym.equ@ 1 else drop 0 0 end
end

# The terms of a sum, each a constant.
[*, a:ptr | n:int] -> [*, value:any | ok:bool]
word oa-sum
    over +
    0 1
    let p e total ok in
        0
        begin
            p e oa-term
            dup 0 < if 2drop 2drop break end
            let s ta tn in
                p!
                1 +
                ta tn oa-value if
                    s * total+!
                else
                    drop 0 ok!
                end
            end
        again
        0 > ok and total swap
    end
end

# Where the last c outside parentheses and quotes is, "<<" when c is
# '<' (-1: nowhere).
[*, a:ptr, n:int | c:int] -> [* | i:int]
word oa-top
    let a n c in
        0 0 0 -1
        let i depth q last in
            while i n < do
                a i + u8@
                let ch in
                    q if
                        q 96 == ch '\\' == and if
                            1 i+!
                        else
                            ch q == if 0 q! end
                        end
                    else
                        ch is? [39 | 34 | 96] if ch q! end
                        ch '(' == if 1 depth+! end
                        ch ')' == if -1 depth+! end
                        ch c == depth 0 == and if
                            c '<' != if
                                i last!
                            else
                                i 1 + n < if
                                    a i + 1 + u8@ '<' == if i last! 1 i+! end
                                end
                            end
                        end
                    end
                end
                1 i+!
            end
            last
        end
    end
end

# The text's first ( closes at its end (it starts with ( and ends with )).
[*, a:ptr | n:int] -> [* | bool]
word oa-wrapped?
    let a n in
        0 0 0
        let i depth q in
            while i n < do
                a i + u8@
                let ch in
                    q if
                        q 96 == ch '\\' == and if
                            1 i+!
                        else
                            ch q == if 0 q! end
                        end
                    else
                        ch is? [39 | 34 | 96] if ch q! end
                        ch '(' == if 1 depth+! end
                        ch ')' == if
                            -1 depth+!
                            depth 0 == i 1 + n < and if 0 ret end
                        end
                    end
                end
                1 i+!
            end
            1
        end
    end
end

# The factors of a product, at the * outside parentheses and quotes
# (an empty one: not a product).
[*, a:ptr | n:int] -> [*, value:any | ok:bool]
word oa-product
    let a n in
        a n '*' oa-top
        dup 0 < if drop a n oa-value ret end
        let i in
            a i oa-product
            a i + 1 + n i - 1 - oa-value
            let x okx y oky in
                okx oky and if x y * 1 else 0 0 end
            end
        end
    end
end

# A constant term: a number, an equ, a product, a shift, a sum in parentheses
# (NASM's precedence: << below + and -, below *).
[*, a:ptr | n:int] -> [*, value:any | ok:bool]
word oa-value
    oa-trim
    let a n in
        n 0 == if 0 0 ret end
        # (a shift, left to right: at the last << outside parentheses)
        a n '<' oa-chr 0 >= if
            a n '<' oa-top
            dup 0 >= if
                let s in
                    a s oa-sum
                    a s + 2 + n s - 2 - oa-sum
                    let x okx y oky in
                        okx oky and if x y shl 1 else 0 0 end
                    end
                end
                ret
            end
            drop
        end
        n 2 >= if
            a u8@ '(' == a n + 1 - u8@ ')' == and if
                a n oa-wrapped? if a 1 + n 2 - oa-sum ret end
            end
        end
        a n '*' oa-chr 0 >= if
            a n '*' oa-top 0 >= if a n oa-product ret end
        end
        a n oa-int dup if ret end
        2drop
        a n oa-equ-get
    end
end

# An operand cleared.
[* | op:OaOpnd] -> [*]
word oa-op-clear
    let op:OaOpnd in
        0 op.kind! 0 op.size! 0 op.reg! -1 op.base! -1 op.index!
        1 op.scale! 0 op.disp! -1 op.sym! 0 op.rip! 0 op.sized!
    end
end

# A size word's size (0: short, near, strict, ptr, abs; -1: not one).
[* | key:any] -> [* | v:int]
word oa-sizekind
    oa-mtab @ oa-tab-get
    dup 0xff band 120 == if 8 shr ret end
    # (short, near, strict, far, to: the table's, as NASM reads them)
    dup 0xff band 122 == if drop oa-tabled 1 ! 0 ret end
    0xff band 121 == if 0 else -1 end
end

# The operand after its size words (the size set).
[*, a:ptr, n:int | op:OaOpnd] -> [*, a:ptr | n:int]
word oa-sizewords
    let a n op:OaOpnd in
        begin
            a n oa-splen
            dup 16 >= over n >= or if drop a n ret end
            a over + a n + oa-skip1
            dup a n + >= if 2drop a n ret end
            swap a swap oa-key
            oa-sizekind
            dup 0 < if 2drop a n ret end
            dup if dup op.size! 1 op.sized! end
            drop
            a n + over - n!
            a!
        again
    end
end

# An operand's term in brackets, with its sign.
[*, a:ptr, n:int, sign:int | op:OaOpnd] -> [*]
word oa-mterm
    let a n s op:OaOpnd in
        a n '*' oa-chr
        dup 0 >= if
            let st in
                a st oa-keyns oa-rtab @ oa-tab-get
                a st + 1 + n st - 1 -
                let ra ba bn in
                    ra if
                        ra ba bn
                    else
                        ba bn oa-keyns oa-rtab @ oa-tab-get a st
                    end
                    let rv sa sn in
                        rv 0xff band 'r' == if
                            sa sn oa-value
                            let v ok in
                                ok v is? [1 | 2 | 3 | 4 | 5 | 8 | 9] and s 0 > and op.index@ 0 < and not if
                                    "bad index in " oa-fail-raw ret
                                end
                                rv 8 shr 0xff band op.index!
                                v op.scale!
                                ret
                            end
                        end
                    end
                end
            end
        else
            drop
        end
        a n oa-keyns
        dup oa-rtab @ oa-tab-get
        dup 0xff band 'r' == over 16 shr 8 == and if
            nip 8 shr 0xff band
            s 0 < if drop "negative register in " oa-fail-raw ret end
            op.base@ 0 < if op.base! ret end
            op.index@ 0 < if op.index! ret end
            drop "three registers in " oa-fail-raw ret
        end
        drop
        # (rip is no term of an address: NASM reads it as a symbol)
        "rip" oa-key == if "rip in " oa-fail-raw ret end
        a n oa-value if s * op.disp+! ret end
        drop
        a n oa-symbol? op.sym@ 0 < and s 0 > and if
            a n oa-qsym op.sym! ret
        end
        "cannot read the address " oa-fail-raw
    end
end

# A memory operand (the text in its brackets).
[*, a:ptr, n:int | op:OaOpnd] -> [*]
word oa-mem
    let a n op:OaOpnd in
        'm' op.kind!
        a n oa-trim n! a!
        0
        n 4 >= if
            a 3 + u8@ 32 == if
                a 3 oa-key
                dup "rel" oa-key == if 1 op.rip! 4 a+! -4 n+! end
                "abs" oa-key == if drop 1 4 a+! -4 n+! end
            end
        end
        let abs in
            a a n +
            let p e in
                begin
                    p e oa-term
                    dup 0 < if 2drop 2drop break end
                    let s ta tn in
                        p!
                        ta tn s op oa-mterm
                    end
                again
            end
            # (default rel: a label's address rip-relative, but after abs)
            op.sym@ 0 >= op.base@ 0 < and op.index@ 0 < and oa-defrel @ and abs not and if 1 op.rip! end
            # (rel and a number: NASM makes the address absolute)
            op.sym@ 0 < op.base@ 0 < and op.index@ 0 < and if 0 op.rip! end
            op.rip@ op.base@ 0 >= op.index@ 0 >= or and if "rip with registers in " oa-fail-raw end
        end
    end
end

# An immediate operand's terms.
[*, a:ptr, n:int | op:OaOpnd] -> [*]
word oa-iterms
    let a n op:OaOpnd in
        a a n +
        let p e in
            begin
                p e oa-term
                dup 0 < if 2drop 2drop break end
                let s ta tn in
                    p!
                    ta tn oa-value if
                        s * op.disp+!
                    else
                        drop
                        ta tn oa-symbol? op.sym@ 0 < and s 0 > and if
                            ta tn oa-qsym op.sym!
                        else
                            "cannot read the operand " oa-fail-raw
                        end
                    end
                end
            again
        end
    end
end
wrapping

# A register of NASM's the hand-written cases do not have (a segment,
# control or debug register, st0, mm0, xmm16, k1 ...): its name 2 to 5
# letters and digits.
[*, a:ptr | n:int] -> [* | bool]
word oa-xreg?
    let a n in
        n 2 < n 5 > or if 0 ret end
        0
        while dup n < do
            a over + u8@ dup '_' == swap oa-cls @ + u8@ 8 band 0 == or if drop 0 ret end
            1 +
        end
        drop
        c-world a n c-str-of dup x86_register 0 >= swap ca-free
    end
end

# An operand read (the text is trimmed).
[*, a:ptr, n:int | op:OaOpnd] -> [*]
word oa-operand
    let a n op:OaOpnd in
        oa-rawa a ! oa-rawn n !
        op oa-op-clear
        a n op oa-sizewords n! a!
        a n oa-key oa-rtab @ oa-tab-get
        dup if
            op over 0xff band OaOpnd.kind!
            dup 8 shr 0xff band op.reg!
            16 shr op.size!
            ret
        end
        drop
        n 2 >= if
            a u8@ '[' == a n + 1 - u8@ ']' == and if
                a 1 + n 2 - op oa-mem ret
            end
        end
        a n oa-xreg? if oa-tabled 1 ! end
        'i' op.kind!
        a n op oa-iterms
    end
end


# ---- Items, fixups
#
# A fixup's (OaFix) kinds: 1 absolute (label + addend), 2
# pc-relative (label + addend - the end of the instruction, dist bytes after
# the field), 3 a datum (label + addend), 4 a difference (addend + label -
# the label aux).  Flags: 1 a [rel LABEL] (aux: the instruction's seq), 2 in
# a call or jmp, 4 in a branch.

# An item of .text.
[*, kind:int, a:int, b:int | c:int] -> [*]
word oa-item
    oa-items OaItem.size oa-room
    oa-items OaBuf.a@ as OaItem oa-items OaBuf.n@ +
    let k a b c e:OaItem in
        k e.kind! a e.a! b e.b! c e.c!
    end
    oa-items dup OaBuf.n@ OaItem.size + OaBuf.n!
end

# A fixup in the list at var.
[*, pos:int, sym:int, addend:int, info:int | var:OaBuf] -> [*]
word oa-fix
    let p s a i v:OaBuf in
        v OaFix.size oa-room
        v.a@ v.n@ +
        let f:OaFix in p f.pos! s f.sym! a f.add! i f.info! end
        OaFix.size v.n+!
    end
end

# A fixup of the instruction's field at
# the end of .text's bytes.
[*, sym:int, addend:int, kind:int, size:int, dist:int | rip:int] -> [*]
word oa-ifix
    let s a k z d r in
        oa-tb OaBuf.n@ s a
        k z 8 shl bor oa-iflags @ r bor 16 shl bor d 24 shl bor
        r if oa-seq @ 32 shl bor end
        oa-tfx oa-fix
    end
end

# .text's bytes from s0 on (their fixups from f0 on) an item, or
# a part of the item of bytes before them.
[*, s0:int | f0:int] -> [*]
word oa-blob
    let s0 f0 in
        oa-tb OaBuf.n@ s0 - oa-tfx OaBuf.n@ f0 -
        let len fl in
            len 0 == fl 0 == and if ret end
            oa-items OaBuf.n@ 0 > if
                oa-items OaBuf.a@ oa-items OaBuf.n@ + OaItem.size - as OaItem
                dup OaItem.kind@ 0xff band 1 == if
                    dup dup OaItem.b@ len + OaItem.b!
                    dup OaItem.c@ fl 32 shl + OaItem.c!
                    ret
                end
                drop
            end
            1 s0 len f0 fl 32 shl bor oa-item
        end
    end
end

# The label (its entry e) defined at this place already: in this section,
# nothing between but labels (nasm takes a label defined again where it
# is).
[*, id:int | e:OaSym] -> [* | bool]
word oa-label-here?
    let id e:OaSym in
        e.sect@ oa-sect @ != if 0 ret end
        oa-sect @ 2 == if e.val@ oa-db OaBuf.n@ == ret end
        oa-sect @ 3 == if e.val@ oa-bssn @ == ret end
        oa-sect @ 5 >= if e.val@ oa-gb OaBuf.n@ oa-sect @ 5 - oa-gstart - == ret end
        oa-sect @ 1 != if 0 ret end
        oa-items OaBuf.a@ oa-items OaBuf.n@ + OaItem.size - as OaItem
        let p:OaItem in
            while p oa-items OaBuf.a@ >= and-if p.kind@ 0xff band 3 == end do
                p.a@ id == if 1 ret end
                p OaItem.size - p!
            end
        end
        0
    end
end

# The i-th NAME equ LABEL.
[* | i:int] -> [* | a:OaAlias]
word oa-alias-at oa-alias @ OaAliases.size + as OaAlias swap OaAlias.[] end

# The label defined here, in the section read.
[* | id:int] -> [*]
word oa-label
    dup oa-sym@
    let id e:OaSym in
        e.flags@ 1 band if
            id e oa-label-here? if ret end
            # ("the label NAME is defined twice")
            oa-why @ if ret end
            pool-free @ >r
            "the label " pool-str id oa-name pool-str " is defined twice" pool-str 0 pool-byte
            oa-why r> ! ret
        end
        e.flags@ 1 bor e.flags!
        oa-sect @ e.sect!
        oa-seq @ e.seq!
        oa-sect @ 2 == if oa-db OaBuf.n@ e.val! end
        oa-sect @ 3 == if oa-bssn @ e.val! end
        oa-sect @ 5 >= if oa-gb OaBuf.n@ oa-sect @ 5 - oa-gstart - e.val! end
        oa-sect @ 1 == if 3 id 0 0 oa-item end
        oa-seq oa-seq @ 1 + !
        # (NAME equ LABEL: NAME a label here too)
        oa-alias @ if
            0
            let i in
                while i oa-alias @ OaAliases.n@ < do
                    i oa-alias-at dup OaAlias.label@ id == if OaAlias.name@ oa-label else drop end
                    1 i+!
                end
            end
        end
    end
end

# An equ whose value is a label's name (nasm's alias of it): the name is
# defined where the label is (0: the value is not a name).
[*, name:ptr, name-n:int, value:ptr | value-n:int] -> [* | ok:bool]
word oa-alias-add
    let na nn va vn in
        va dup vn + oa-skipsp
        dup va - vn swap - vn! va!
        while vn 0 > and-if va vn + 1 - u8@ is? [32 | 9] end do -1 vn+! end
        va vn oa-identlen dup 0 == swap vn != or if 0 ret end
        oa-alias @ 0 == if
            oa-alias 64 OaAlias.size * OaAliases.size + halloc !
            oa-alias @ 0 OaAliases.n!
        end
        # (room for 64 pairs more each time a block of 64 is full)
        oa-alias @ OaAliases.n@ dup 0 > swap 64 % 0 == and if
            oa-alias oa-alias @ oa-alias @ OaAliases.n@ 64 + OaAlias.size * OaAliases.size + hrealloc !
        end
        oa-alias @ OaAliases.n@ oa-alias-at
        let r:OaAlias in
            0 0 va vn 1 oa-sym-look r.label!
            0 0 na nn 1 oa-sym-look r.name!
        end
        oa-alias @ dup OaAliases.n@ 1 + OaAliases.n!
        1
    end
end

# ---- The native encoder

[* | v:int] -> [* | bool]
word oa-fits8 is? [-128..127] end
[* | int] -> [* | bool]
word oa-fits32 is? [-2147483648..2147483647] end

# The value as a signed number of size bytes.
[*, v:int | size:int] -> [* | v:int]
word oa-sized
    dup 8 >= if drop ret end
    64 swap 8 * -
    let k in k shl k sar end
end

# (-1: not a scale).
[* | scale:int] -> [* | bits:int]
word oa-scalebits
    dup 1 == if drop 0 ret end
    dup 2 == if drop 1 ret end
    dup 4 == if drop 2 ret end
    8 == if 3 else -1 end
end

# Its size counts first (a register, or memory with a size).
[* | op:OaOpnd] -> [* | bool]
word oa-sized?
    dup OaOpnd.kind@ is? ['r' | 'h'] if drop 1 ret end
    dup OaOpnd.kind@ 'm' == swap OaOpnd.size@ 0 != and
end

# The operation's size (b may be 0).
[*, a:OaOpnd | b:OaOpnd] -> [* | size:int]
word oa-opsize
    let a:OaOpnd b:OaOpnd in
        a oa-sized? if a.size@ ret end
        b if b oa-sized? if b.size@ ret end end
        a.size@ if a.size@ ret end
        b if b.size@ if b.size@ ret end end
        "operation size not specified" oa-fail 8
    end
end

# oa-emit's settings cleared.
[*] -> [*]
word oa-e0
    e-pfx 0 ! e-mand 0 ! e-imms 0 ! e-immsym -1 ! e-b1 0 ! e-b2 0 ! e-w 0 !
end

# The immediate oa-emit writes after the operands.
[*, op:OaOpnd, value:int | size:int] -> [*]
word oa-setimm
    e-imms swap ! e-immv swap !
    dup OaOpnd.sym@ e-immsym swap ! OaOpnd.disp@ e-immadd swap !
end

# The immediate written next is of a 32-bit operation (zero-extended).
[*] -> [*]
word oa-zext oa-iflags dup @ 8 bor ! end

# An immediate written now: its label's field a fixup.
[*, op:OaOpnd, value:int | size:int] -> [*]
word oa-immfield
    let op:OaOpnd v z in
        op.sym@ 0 >= if
            op.sym@ op.disp@ 1 z 0 0 oa-ifix 0 z oa-imm
        else
            v z oa-imm
        end
    end
end

# A byte register of the operation: spl to dil need a
# REX prefix, ah to bh cannot have one.
[*, op:OaOpnd, rex:int | need:bool] -> [* | need:bool]
word oa-bytereg
    let op:OaOpnd rex need in
        op.kind@ 'r' == op.size@ 1 == and op.reg@ 4 >= and op.reg@ 7 <= and if 1 need! end
        op.kind@ 'h' == rex need or and if "ah/bh/ch/dh with a REX prefix" oa-fail end
        need
    end
end

# A memory operand's ModRM, SIB and displacement (in
# m-modrm, m-sib, m-dsz, m-dval, m-dsym).
[*, rex:int, rm:OaOpnd | reg:int] -> [* | rex:int]
word oa-memform
    let rex rm:OaOpnd reg in
        rm.base@ rm.index@ rm.scale@ rm.sym@ 0 >= rm.disp@
        let base index scale hs disp in
            base 0 < index 0 >= and if
                scale is? [3 | 5 | 9] if
                    index base! -1 scale+!
                else
                    scale 2 == if
                        index base! 1 scale!
                    else
                        scale 1 == if index base! -1 index! end
                    end
                end
            end
            scale oa-scalebits 0 < if "scale" oa-fail rex ret end
            index 4 == if
                base 0 < scale 1 == and if
                    4 base! -1 index!
                else
                    scale 1 == base 0 >= and base 4 != and if
                        base index base! index!
                    else
                        "rsp cannot be an index" oa-fail rex ret
                    end
                end
            end
            m-sib -1 ! m-dsym 0 ! m-dsz 0 ! m-dval disp !
            base 0 < index 0 < and if
                m-modrm reg 7 band 3 shl 4 bor !
                m-sib 0x25 !
                m-dsym hs ! m-dsz 4 !
                rex ret
            end
            index 8 >= if rex 2 bor rex! end
            base 8 >= if rex 1 bor rex! end
            2
            hs not if
                disp 0 == base 0 < base 7 band 5 != or and if
                    drop 0
                else
                    disp oa-fits8 base 0 >= and if drop 1 end
                end
            end
            let mod in
                mod 1 == if m-dsz 1 ! end
                mod 2 == if m-dsz 4 ! m-dsym hs ! end
                base 0 < if
                    m-dsz 4 ! m-dsym hs !
                    m-modrm reg 7 band 3 shl 4 bor !
                    m-sib scale oa-scalebits 6 shl index 7 band 3 shl bor 5 bor !
                else
                    index 0 < base 7 band 4 != and if
                        m-modrm mod 6 shl reg 7 band 3 shl bor base 7 band bor !
                    else
                        m-modrm mod 6 shl reg 7 band 3 shl bor 4 bor !
                        m-sib scale oa-scalebits 6 shl index 0 < if 4 else index 7 band end
                        3 shl bor base 7 band bor !
                    end
                end
            end
            rex
        end
    end
end

# The operation set up in e-* encoded: prefixes, REX, the opcode, ModRM (SIB,
# displacement) and the immediate.
[*] -> [*]
word oa-emit
    e-rm @ e-reg @
    let rm:OaOpnd reg in
        reg 8 >= if 4 else 0 end
        let rex in
            rm.kind@ is? ['r' | 'h' | 'x'] if
                rm.reg@ 8 >= if rex 1 bor rex! end
                m-mode 0 !
                m-modrm 0xc0 reg 7 band 3 shl bor rm.reg@ 7 band bor !
            else
                rm.rip@ if
                    m-mode 1 !
                else
                    m-mode 2 !
                    rex rm reg oa-memform rex!
                end
            end
            e-w @ if rex 8 bor rex! end
            rex 0 !=
            let need in
                e-b1 @ if e-b1 @ rex need oa-bytereg need! end
                e-b2 @ if e-b2 @ rex need oa-bytereg need! end
                e-pfx @ if e-pfx @ oa-b end
                e-mand @ if e-mand @ oa-b end
                need if rex 0x40 bor oa-b end
                e-opc @ e-opn @ oa-imm
                m-mode @ 1 == if
                    reg 7 band 3 shl 5 bor oa-b
                    rm.sym@ rm.disp@ 2 4 4 e-imms @ + 1 oa-ifix
                    0 4 oa-imm
                else
                    m-modrm @ oa-b
                    m-mode @ 2 == if
                        m-sib @ 0 >= if m-sib @ oa-b end
                        m-dsym @ if
                            rm.sym@ rm.disp@ 1 4 0 0 oa-ifix 0 4 oa-imm
                        else
                            m-dsz @ if m-dval @ m-dsz @ oa-imm end
                        end
                    end
                end
                e-imms @ if
                    e-immsym @ 0 >= if
                        e-imms @ 4 == e-w @ 0 == and if oa-zext end
                        e-immsym @ e-immadd @ 1 e-imms @ 0 0 oa-ifix 0 e-imms @ oa-imm
                    else
                        e-immv @ e-imms @ oa-imm
                    end
                end
            end
        end
    end
end

# oa-emit with these (the opcode's first byte lowest).
[*, opcode:int, n:int, reg:int, rm:OaOpnd | w:int] -> [*]
word oa-em
    e-w swap ! e-rm swap ! e-reg swap ! e-opn swap ! e-opc swap !
    oa-emit
end

# 0x66 before an operation of 2 bytes.
[* | size:int] -> [*]
word oa-szpfx 2 == if e-pfx 0x66 ! end end

# The encoder has no such instruction.
[*] -> [*]
word oa-no
    ct-tb-n @
    let s in
        "the native encoder has no " tb-append oa-ia @ oa-ia @ oa-in @ oa-splen tb-append
        " (" tb-append oa-ia @ oa-in @ tb-append ")" tb-append
        ct-tb s + ct-tb-n @ s - oa-fail
        ct-tb-n s !
    end
end

# The reason, then the instruction's text.
[*, a:ptr | n:int] -> [*]
word oa-fail-text oa-ia @ oa-in @ oa-fail2 end

# Add, or, adc, sbb, and, sub, xor, cmp.
[* | digit:int] -> [*]
word oa-alu
    o0 o1 2dup oa-opsize
    let digit dst:OaOpnd src:OaOpnd size in
        size oa-szpfx
        src.kind@ 'i' == if
            src.disp@ size oa-sized
            let value in
                size 1 == if
                    dst.kind@ 'r' == dst.reg@ 0 == and if
                        digit 8 * 4 + oa-b src value 1 oa-immfield ret
                    end
                    src value 1 oa-setimm e-b1 dst !
                    0x80 1 digit dst 0 oa-em ret
                end
                src.sym@ 0 < value oa-fits8 and src.sized@ src.size@ 1 > and not and if
                    src value 1 oa-setimm
                    0x83 1 digit dst size 8 == oa-em ret
                end
                size 2 == if 2 else 4 end
                let isize in
                    dst.kind@ 'r' == dst.reg@ 0 == and if
                        size 2 == if 0x66 oa-b end
                        size 8 == if 0x48 oa-b end
                        digit 8 * 5 + oa-b
                        size 4 == if oa-zext end
                        src value isize oa-immfield ret
                    end
                    src value isize oa-setimm
                    0x81 1 digit dst size 8 == oa-em
                end
            end
            ret
        end
        src.kind@ is? ['r' | 'h'] if
            e-b1 dst ! e-b2 src !
            digit 8 * size 1 == if 0 else 1 end + 1 src.reg@ dst size 8 == oa-em ret
        end
        e-b1 dst !
        digit 8 * size 1 == if 2 else 3 end + 1 dst.reg@ src size 8 == oa-em
    end
end

[*] -> [*]
word oa-mov
    o0 o1 2dup oa-opsize
    let dst:OaOpnd src:OaOpnd size in
        size oa-szpfx
        src.kind@ 'i' == if
            src.disp@ src.sym@ dst.reg@
            let value sym r in
                dst.kind@ is? ['r' | 'h'] if
                    size 8 == if
                        sym 0 < value 0 >= and value 0xffffffff <= and if
                            r 8 >= if 0x41 oa-b end
                            0xb8 r 7 band + oa-b value 4 oa-imm ret
                        end
                        sym 0 < value oa-fits32 and if
                            src value 4 oa-setimm
                            0xc7 1 0 dst 1 oa-em ret
                        end
                        0x48 r 8 >= if 1 bor end oa-b
                        0xb8 r 7 band + oa-b
                        src value 8 oa-immfield ret
                    end
                    size 1 == if
                        dst.kind@ 'r' == r 4 >= and if
                            0x40 r 8 >= if 1 bor end oa-b
                        end
                        0xb0 r 7 band + oa-b src value 1 oa-immfield ret
                    end
                    size 2 == if 0x66 oa-b end
                    r 8 >= if 0x41 oa-b end
                    size 4 == if oa-zext end
                    0xb8 r 7 band + oa-b src value size oa-immfield ret
                end
                src value size 4 min oa-setimm
                e-b1 dst !
                size 1 == if 0xc6 1 0 dst 0 oa-em ret end
                0xc7 1 0 dst size 8 == oa-em ret
            end
        end
        src.kind@ is? ['r' | 'h']
        dst.kind@ is? ['r' | 'h' | 'm'] and if
            e-b1 dst ! e-b2 src !
            size 1 == if
                0x88 1 src.reg@ dst 0 oa-em
            else
                0x89 1 src.reg@ dst size 8 == oa-em
            end
            ret
        end
        dst.kind@ is? ['r' | 'h'] src.kind@ 'm' == and if
            e-b1 dst !
            size 1 == if
                0x8a 1 dst.reg@ src 0 oa-em
            else
                0x8b 1 dst.reg@ src size 8 == oa-em
            end
            ret
        end
        "mov operands" oa-fail
    end
end

[*] -> [*]
word oa-test
    o0 o1 2dup oa-opsize
    let a:OaOpnd b:OaOpnd size in
        size oa-szpfx
        b.kind@ 'i' == if
            b.disp@
            let value in
                size 1 == if
                    a.kind@ 'r' == a.reg@ 0 == and if 0xa8 oa-b b value 1 oa-immfield ret end
                    b value 1 oa-setimm e-b1 a !
                    0xf6 1 0 a 0 oa-em ret
                end
                size 2 == if 2 else 4 end
                let isize in
                    a.kind@ 'r' == a.reg@ 0 == and if
                        size 2 == if 0x66 oa-b end
                        size 8 == if 0x48 oa-b end
                        size 4 == if oa-zext end
                        0xa9 oa-b b value isize oa-immfield ret
                    end
                    b value isize oa-setimm
                    0xf7 1 0 a size 8 == oa-em
                end
            end
            ret
        end
        b.kind@ is? ['r' | 'h'] if b a else a b end
        let reg:OaOpnd rm in
            e-b1 a ! e-b2 b !
            size 1 == if
                0x84 1 reg.reg@ rm 0 oa-em
            else
                0x85 1 reg.reg@ rm size 8 == oa-em
            end
        end
    end
end

# Inc, dec, not, neg, mul, imul, div, idiv of one
# operand (0xfe or 0xf6, the next for more than a byte).
[*, opcode-byte:int | digit:int] -> [*]
word oa-unary
    o0 0 oa-opsize
    let code digit size in
        e-b1 o0 !
        size 1 == if
            code 1 digit o0 0 oa-em
        else
            size oa-szpfx
            code 1 + 1 digit o0 size 8 == oa-em
        end
    end
end

[*] -> [*]
word oa-imul
    oa-nops @ 1 == if 0xf6 5 oa-unary ret end
    oa-nops @ 2 == o1 OaOpnd.kind@ 'i' == and if
        o2 o1 80 memcpy 2drop
        o1 o0 80 memcpy 2drop
        oa-nops 3 !
    end
    o0 OaOpnd.size@ oa-szpfx
    oa-nops @ 2 == if
        0xaf0f 2 o0 OaOpnd.reg@ o1 o0 OaOpnd.size@ 8 == oa-em ret
    end
    oa-nops @ 3 == if
        o2 OaOpnd.disp@ o0 OaOpnd.size@ oa-sized
        let value in
            o2 OaOpnd.sym@ 0 < value oa-fits8 and if
                o2 value 1 oa-setimm
                0x6b 1 o0 OaOpnd.reg@ o1 o0 OaOpnd.size@ 8 == oa-em
            else
                o2 value o0 OaOpnd.size@ 2 == if 2 else 4 end oa-setimm
                0x69 1 o0 OaOpnd.reg@ o1 o0 OaOpnd.size@ 8 == oa-em
            end
        end
        ret
    end
    oa-no
end

# Rol, ror, rcl, rcr, shl, sal, shr, sar.
[* | digit:int] -> [*]
word oa-shift
    o0 0 oa-opsize
    let digit size in
        size oa-szpfx
        e-b1 o0 !
        oa-nops @ 1 > if
            o1 OaOpnd.kind@ 'r' == o1 OaOpnd.reg@ 1 == and o1 OaOpnd.size@ 1 == and if
                size 1 == if 0xd2 else 0xd3 end 1 digit o0 size 8 == oa-em ret
            end
            o1 OaOpnd.disp@ 1 == o1 OaOpnd.sym@ 0 < and not if
                o1 o1 OaOpnd.disp@ 1 oa-setimm
                size 1 == if 0xc0 else 0xc1 end 1 digit o0 size 8 == oa-em ret
            end
        end
        size 1 == if 0xd0 else 0xd1 end 1 digit o0 size 8 == oa-em
    end
end

# Movzx, movsx.
[* | code:int] -> [*]
word oa-movx
    o1 OaOpnd.size@ dup 0 == if drop o1 OaOpnd.kind@ 'h' == if 1 else 0 end end
    let code ssz in
        ssz 1 != ssz 2 != and if "movzx/movsx source size" oa-fail ret end
        e-b1 o1 !
        o0 OaOpnd.size@ oa-szpfx
        code ssz 2 == if 1 else 0 end + 8 shl 0x0f bor 2 o0 OaOpnd.reg@ o1 o0 OaOpnd.size@ 8 == oa-em
    end
end

# push (1) or pop (0).
[* | push:int] -> [*]
word oa-pushpop
    let push in
        o0 OaOpnd.kind@ 'r' == if
            o0 OaOpnd.reg@ 8 >= if 0x41 oa-b end
            push if 0x50 else 0x58 end o0 OaOpnd.reg@ 7 band + oa-b ret
        end
        push o0 OaOpnd.kind@ 'i' == and if
            o0 OaOpnd.sym@ 0 < o0 OaOpnd.disp@ oa-fits8 and if
                0x6a oa-b o0 OaOpnd.disp@ 1 oa-imm
            else
                0x68 oa-b o0 o0 OaOpnd.disp@ 4 oa-immfield
            end
            ret
        end
        push if 0xff 1 6 o0 0 oa-em else 0x8f 1 0 o0 0 oa-em end
    end
end

[*] -> [*]
word oa-xchg
    o0 o1 2dup oa-opsize
    let a:OaOpnd b:OaOpnd size in
        # (not eax with itself: 90 is a NOP, xchg eax, eax clears rax's top)
        a.kind@ 'r' == b.kind@ 'r' == and size 1 != and a.reg@ 0 == b.reg@ 0 == or and
        size 4 == a.reg@ b.reg@ or 0 == and not and if
            a.reg@ 0 == if b else a end OaOpnd.reg@
            let r in
                size 2 == if 0x66 oa-b end
                size 8 == if 8 else 0 end
                r 8 >= if 1 bor end
                dup if 0x40 bor oa-b else drop end
                0x90 r 7 band + oa-b
            end
            ret
        end
        a.kind@ 'r' == b.kind@ 'm' == and if a b else b a end
        let reg:OaOpnd rm in
            e-b1 a ! e-b2 b !
            size oa-szpfx
            size 1 == if
                0x86 1 reg.reg@ rm 0 oa-em
            else
                0x87 1 reg.reg@ rm size 8 == oa-em
            end
        end
    end
end

# Cmpxchg, xadd.
[* | code:int] -> [*]
word oa-xop
    o0 o1 oa-opsize
    let code size in
        e-b1 o0 ! e-b2 o1 !
        size oa-szpfx
        code size 1 == if 0 else 1 end + 8 shl 0x0f bor 2 o1 OaOpnd.reg@ o0 size 8 == oa-em
    end
end

# Movq (1), movd (0).
[* | q:int] -> [*]
word oa-movqd
    let q in
        o0 OaOpnd.kind@ 'x' == o1 OaOpnd.kind@ is? ['r' | 'm'] and o1 OaOpnd.kind@ 'm' == q and not and if
            e-mand 0x66 ! 0x6e0f 2 o0 OaOpnd.reg@ o1 q oa-em ret
        end
        o1 OaOpnd.kind@ 'x' == o0 OaOpnd.kind@ 'r' == and if
            e-mand 0x66 ! 0x7e0f 2 o1 OaOpnd.reg@ o0 q oa-em ret
        end
        o0 OaOpnd.kind@ 'x' == o1 OaOpnd.kind@ is? ['x' | 'm'] and if
            e-mand 0xf3 ! 0x7e0f 2 o0 OaOpnd.reg@ o1 0 oa-em ret
        end
        o1 OaOpnd.kind@ 'x' == o0 OaOpnd.kind@ 'm' == and if
            e-mand 0x66 ! q if 0xd60f else 0x7e0f end 2 o1 OaOpnd.reg@ o0 0 oa-em ret
        end
        "" oa-fail-text
    end
end

# A jmp or jcc to a label, an item the layout sizes.
[* | cc:int] -> [*]
word oa-jump
    let cc in
        oa-ipfxn @ if "a prefix on a jump: " oa-fail-text ret end
        o0 OaOpnd.sym@ 0 < if "a jump to a number: " oa-fail-text ret end
        2 o0 OaOpnd.sym@ o0 OaOpnd.disp@ cc 1 + 2 8 shl bor oa-item
        oa-isjump 1 !
    end
end

# Jmp, jcc, call, loop, jrcxz.
[*, class:int | param:int] -> [*]
word oa-branch
    let c p in
        oa-nops @ 0 == if oa-no ret end
        o0 OaOpnd.kind@ 'i' != if
            c is? [2 | 4] not if "" oa-fail-text ret end
            0xff 1 c 2 == if 4 else 2 end o0 0 oa-em ret
        end
        c 4 == if 0xe8 oa-b o0 OaOpnd.sym@ o0 OaOpnd.disp@ 2 4 4 0 oa-ifix 0 4 oa-imm ret end
        c 5 == if p oa-b o0 OaOpnd.sym@ o0 OaOpnd.disp@ 2 1 1 0 oa-ifix 0 1 oa-imm ret end
        c 2 == if -1 else p end oa-jump
    end
end

# The instruction's prefixes.
[*] -> [*]
word oa-pfx-out oa-ipfxn @ if oa-ipfx @ oa-ipfxn @ oa-imm end end

# A general register (ah to bh too).
[* | op:OaOpnd] -> [* | bool]
word oa-g? OaOpnd.kind@ is? ['r' | 'h'] end

# A general register or memory.
[* | op:OaOpnd] -> [* | bool]
word oa-rm? dup oa-g? swap OaOpnd.kind@ 'm' == or end

[* | op:OaOpnd] -> [* | size:int]
word oa-sz OaOpnd.size@ end

# The two sizes agree (an unsized memory operand takes the other's).
[*, a:OaOpnd | b:OaOpnd] -> [* | bool]
word oa-same?
    oa-sz swap oa-sz
    let x y in x 0 == y 0 == or x y == or end
end

# A general register (not ah to bh) of min bytes or more.
[*, op:OaOpnd | min:int] -> [* | bool]
word oa-reg? swap dup OaOpnd.kind@ 'r' == swap oa-sz rot >= and end

# Memory of that size, or unsized.
[*, op:OaOpnd | size:int] -> [* | bool]
word oa-msz?
    let op:OaOpnd z in op.kind@ 'm' == op oa-sz is? [0 | z] and end
end

# The size of a memory operand of movsd/movss, movap*/movup* or an SSE
# operation.
[*, class:int | param:int] -> [* | size:int]
word oa-sse-size
    let c p in
        c 23 == if p 0xf2 == if 8 else 4 end ret end
        c 24 == if 16 ret end
        p 0xff band is? [0x2e | 0x2f] if 8 ret end
        p 8 shr 0xff band
        dup 0xf2 == if drop 8 ret end
        0xf3 == if 4 else 16 end
    end
end

# The operands read are ones the hand-written case of the mnemonic takes
# (kinds and sizes as NASM's table has them); any other (lea rax, rbx;
# push eax; shl rax, rcx; mov rax, byte [rax] ...) is the table
# encoder's, which says why NASM refuses it.
[*] -> [* | bool]
word oa-valid?
    oa-mn @ 0xff band oa-mn @ 8 shr oa-nops @
    let c p n in
        c is? [2 | 4] if
            n 1 != if 0 ret end
            o0 OaOpnd.kind@ 'i' == if 1 ret end
            o0 8 oa-reg? if 1 ret end
            o0 8 oa-msz? ret
        end
        c is? [3 | 5] if n 1 == o0 OaOpnd.kind@ 'i' == and ret end
        c is? [7 | 8 | 9 | 20] if
            n 2 != if 0 ret end
            o0 oa-rm? not if 0 ret end
            o0 OaOpnd.kind@ 'm' == o1 OaOpnd.kind@ 'm' == and if 0 ret end
            o1 OaOpnd.kind@ 'i' == if c 20 != o0 oa-sz 0 != and ret end
            o1 oa-rm? o0 o1 oa-same? and ret
        end
        c 10 == if n 2 == o0 2 oa-reg? and o1 OaOpnd.kind@ 'm' == and ret end
        c is? [11 | 12] if n 1 == o0 oa-rm? and ret end
        c 13 == if
            n 1 == if o0 oa-rm? ret end
            o0 2 oa-reg? not if 0 ret end
            n 2 == if o1 OaOpnd.kind@ 'i' == if 1 ret end o1 oa-rm? o0 o1 oa-same? and ret end
            n 3 == o1 oa-rm? and o2 OaOpnd.kind@ 'i' == and o0 o1 oa-same? and ret
        end
        c 14 == if
            n 1 < n 2 > or if 0 ret end
            o0 oa-rm? not if 0 ret end
            n 1 == o1 OaOpnd.kind@ 'i' == or if 1 ret end
            o1 OaOpnd.kind@ 'r' == o1 OaOpnd.reg@ 1 == and o1 oa-sz 1 == and ret
        end
        c 15 == if
            n 2 == o0 2 oa-reg? and o1 oa-rm? and not if 0 ret end
            o1 oa-sz dup is? [1 | 2] swap o0 oa-sz < and ret
        end
        c 16 == if n 2 == o0 8 oa-reg? and o1 oa-rm? and o1 oa-sz 4 == and ret end
        c 17 == if
            n 1 != if 0 ret end
            o0 oa-g? o0 oa-sz 1 == and if 1 ret end
            o0 1 oa-msz? ret
        end
        c is? [18 | 30] if n 2 == o0 2 oa-reg? and o1 oa-rm? and o0 o1 oa-same? and ret end
        c 19 == if
            n 1 != if 0 ret end
            o0 OaOpnd.kind@ 'i' == if p ret end
            o0 OaOpnd.kind@ is? ['r' | 'm'] o0 oa-sz 8 == and ret
        end
        c 21 == if n 2 == o0 oa-rm? and o1 oa-g? and o0 o1 oa-same? and ret end
        c 22 == if
            n 2 != if 0 ret end
            o0 OaOpnd.kind@ 'x' == if o1 o0 else o0 o1 end
            p if 8 else 4 end
            let other:OaOpnd xr:OaOpnd z in
                xr.kind@ 'x' != if 0 ret end
                other.kind@ 'x' == if p ret end
                other z oa-msz? if 1 ret end
                other.kind@ 'r' == other oa-sz z == and
            end
            ret
        end
        c is? [23 | 24 | 25] if
            n 2 != if 0 ret end
            c p oa-sse-size
            let z in
                o0 OaOpnd.kind@ 'x' == if o1 OaOpnd.kind@ 'x' == o1 z oa-msz? or ret end
                c 25 != o0 z oa-msz? and o1 OaOpnd.kind@ 'x' == and
            end
            ret
        end
        c 26 == if
            n 2 == o0 OaOpnd.kind@ 'x' == and o1 OaOpnd.kind@ is? ['r' | 'm'] and
            o1 oa-sz is? [4 | 8] and ret
        end
        c 27 == if
            n 2 == o0 OaOpnd.kind@ 'r' == and o0 oa-sz is? [4 | 8] and not if 0 ret end
            o1 OaOpnd.kind@ 'x' == o1 p 8 shr 0xff band 0xf2 == if 8 else 4 end oa-msz? or ret
        end
        c 28 == if n 1 == o0 OaOpnd.kind@ 'r' == and o0 oa-sz is? [4 | 8] and ret end
        c 29 == if
            n 2 == o0 oa-rm? and not if 0 ret end
            o1 OaOpnd.kind@ 'i' == if o0 oa-sz 2 >= ret end
            o1 2 oa-reg? o0 o1 oa-same? and ret
        end
        1
    end
end

# The instruction read encoded into .text's bytes and fixups (or made a
# jump item).
[*] -> [*]
word oa-encode1
    oa-e0
    oa-valid? not if oa-no ret end
    oa-mn @ 0xff band oa-mn @ 8 shr oa-nops @
    let c p n in
        c 1 == if
            n 0 == if oa-pfx-out p 0xffffff band p 24 shr oa-imm ret end
            oa-ikey @ "ret" oa-key == n 1 == and o0 OaOpnd.kind@ 'i' == and if
                0xc2 oa-b o0 OaOpnd.disp@ 2 oa-imm ret
            end
            oa-no ret
        end
        oa-pfx-out
        c 8 == if n 2 == if oa-mov ret end oa-no ret end
        c 7 == if n 2 == if p oa-alu ret end oa-no ret end
        c 10 == if
            n 2 == if o0 OaOpnd.size@ oa-szpfx 0x8d 1 o0 OaOpnd.reg@ o1 o0 OaOpnd.size@ 8 == oa-em ret end
            oa-no ret
        end
        c 5 <= if c 2 >= if c p oa-branch ret end end
        c 9 == if n 2 == if oa-test ret end oa-no ret end
        c 17 == if
            n 1 == if e-b1 o0 ! p 0x90 + 8 shl 0x0f bor 2 0 o0 0 oa-em ret end
            oa-no ret
        end
        c 15 == if n 2 == if p oa-movx ret end oa-no ret end
        c 11 == if n 1 == if 0xfe p oa-unary ret end oa-no ret end
        c 12 == if n 1 == if 0xf6 p oa-unary ret end oa-no ret end
        c 13 == if oa-imul ret end
        c 14 == if n 1 >= if p oa-shift ret end oa-no ret end
        c 18 == if
            n 2 == if
                o0 OaOpnd.size@ oa-szpfx p 0x40 + 8 shl 0x0f bor 2 o0 OaOpnd.reg@ o1 o0 OaOpnd.size@ 8 == oa-em ret
            end
            oa-no ret
        end
        c 19 == if n 1 == if p oa-pushpop ret end oa-no ret end
        c 16 == if n 2 == if 0x63 1 o0 OaOpnd.reg@ o1 1 oa-em ret end oa-no ret end
        c 20 == if n 2 == if oa-xchg ret end oa-no ret end
        c 21 == if n 2 == if p oa-xop ret end oa-no ret end
        c 22 == if n 2 == if p oa-movqd ret end oa-no ret end
        c 23 == if
            n 2 == if
                e-mand p !
                o0 OaOpnd.kind@ 'x' == if
                    0x100f 2 o0 OaOpnd.reg@ o1 0 oa-em
                else
                    0x110f 2 o1 OaOpnd.reg@ o0 0 oa-em
                end
                ret
            end
            oa-no ret
        end
        c 24 == if
            n 2 == if
                p 8 shr if e-mand 0x66 ! end
                o0 OaOpnd.kind@ 'x' == if
                    p 0xff band 8 shl 0x0f bor 2 o0 OaOpnd.reg@ o1 0 oa-em
                else
                    p 0xff band 1 + 8 shl 0x0f bor 2 o1 OaOpnd.reg@ o0 0 oa-em
                end
                ret
            end
            oa-no ret
        end
        c 25 == if
            n 2 == if
                e-mand p 8 shr !
                p 0xff band 8 shl 0x0f bor 2 o0 OaOpnd.reg@ o1 0 oa-em ret
            end
            oa-no ret
        end
        c 26 == if
            n 2 == if
                e-mand p !
                0x2a0f 2 o0 OaOpnd.reg@ o1 o1 0 oa-opsize 8 == oa-em ret
            end
            oa-no ret
        end
        c 27 == if
            n 2 == if
                e-mand p 8 shr !
                p 0xff band 8 shl 0x0f bor 2 o0 OaOpnd.reg@ o1 o0 OaOpnd.size@ 8 == oa-em ret
            end
            oa-no ret
        end
        c 28 == if
            n 1 == if
                o0 OaOpnd.size@ 8 == if 8 else 0 end
                o0 OaOpnd.reg@ 8 >= if 1 bor end
                dup if 0x40 bor oa-b else drop end
                0x0f oa-b 0xc8 o0 OaOpnd.reg@ 7 band + oa-b ret
            end
            oa-no ret
        end
        c 29 == if
            n 2 == if
                o0 0 oa-opsize
                let size in
                    size oa-szpfx
                    o1 OaOpnd.kind@ 'i' == if
                        e-imms 1 ! e-immv o1 OaOpnd.disp@ !
                        0xba0f 2 p 0xff band o0 size 8 == oa-em
                    else
                        p 8 shr 8 shl 0x0f bor 2 o1 OaOpnd.reg@ o0 size 8 == oa-em
                    end
                end
                ret
            end
            oa-no ret
        end
        c 30 == if
            n 2 == if
                o0 OaOpnd.size@ oa-szpfx
                p 8 shr if e-mand 0xf3 ! end
                p 0xff band 8 shl 0x0f bor 2 o0 OaOpnd.reg@ o1 o0 OaOpnd.size@ 8 == oa-em ret
            end
            oa-no ret
        end
        oa-no
    end
end

[*] -> [* | p:ptr:rax]
inline :asm oa-xbuf { lea rax, [rel l2s_vars + 0x38b8] } ;      # the table encoder's results (oa-table)

[*] -> [* | p:ptr:rax]
inline :asm oa-tabled { lea rax, [rel l2s_vars + 0x38c0] } ;   # the instruction read is the table's

# The instruction read is one the hand-written cases encode otherwise
# than NASM (these go to the table).
[*] -> [* | bool]
word oa-table?
    oa-nops @ 0
    let n i in
        while i n < do
            oa-ops @ i OaOpnd.[]
            let op:OaOpnd in
                # (an immediate with a size word: NASM's strict size)
                op.kind@ 'i' == op.sized@ 0 != and if 1 ret end
                # (a 16-bit push or pop)
                oa-ikey @ "push" oa-key == oa-ikey @ "pop" oa-key == or op.size@ 2 == and if 1 ret end
            end
            1 i+!
        end
    end
    # (a branch to a number, loop or jrcxz with a count register)
    oa-mn @ 0xff band is? [2..5] oa-nops @ 1 >= and if
        o0 OaOpnd.kind@ 'i' == o0 OaOpnd.sym@ 0 < and if 1 ret end
    end
    oa-ikey @ "loop" oa-key == oa-ikey @ "jrcxz" oa-key == or oa-nops @ 1 != and
end

# An instruction as the table encodes it (x86_l2s_encode), and a field in it
# to be filled.
struct OaCode
    field bytes u8 32
    field len int
    field nfix int
    field fix 8 34      # (OaCodeFix)
end
struct OaCodeFix
    field at int
    field size int
    field flags int     # a fixup's kind, 4 its fourth flag
    field sym ptr       # the label (0: none)
    field add int
end

# The instruction (its line, prefixes and all) encoded from NASM's
# instruction table (x86_l2s_encode), its label fields fixups.
[*, a:ptr | n:int] -> [*]
word oa-table
    c-world
    oa-xbuf @ 0 == if OaCode.size halloc dup 0 == if "out of memory" l2s-die end oa-xbuf swap ! end
    oa-xbuf @
    let a n x:OaCode in
        a n c-str-of dup >r oa-defrel @ x x.len.addr x.fix.addr x.nfix.addr x86_l2s_encode
        dup if
            r> ca-free
            dup u8@ 0 == if drop oa-no ret end
            ct-tb-n @
            let why s in
                why dup c-strlen tb-append " (" tb-append oa-ia @ oa-in @ tb-append ")" tb-append
                ct-tb s + ct-tb-n @ s - oa-fail
                ct-tb-n s !
            end
            ret
        end
        rdrop drop
        oa-tb 64 oa-room
        x.len@ 0
        let len i in
            0
            while dup x.nfix@ < do
                x.fix.addr as OaCodeFix over OaCodeFix.[]
                let k f:OaCodeFix in
                    while i f.at@ < do x i + u8@ oa-b 1 i+! end
                    f.sym@ dup if dup c-strlen oa-qsym else drop -1 end
                    f.add@
                    f.flags@ 3 band
                    f.size@
                    len f.at@ -
                    f.flags@ 4 band 0 != oa-ifix
                    f.size@ 0
                    while 2dup > do 0 oa-b 1 + end
                    2drop
                    f.size@ i+!
                    k 1 +
                end
            end
            drop
            while i len < do x i + u8@ oa-b 1 i+! end
        end
    end
end

# An instruction (its prefixes, mnemonic and operands) read and
# encoded: by the hand-written cases when they cover it, else from NASM's
# instruction table (oa-table).
[*, a:ptr | n:int] -> [*]
word oa-instr
    oa-ipfx 0 ! oa-ipfxn 0 !
    oa-why @ if 2drop ret end
    2dup
    let a0 n0 a n in
        # (rep, repe, repz, repne, repnz, lock before it)
        begin
            a n oa-splen
            dup n >= if drop break end
            a over oa-key oa-mtab @ oa-tab-get
            dup 0xff band 110 != if 2drop break end
            8 shr swap a + a n + oa-skip1
            dup a n + >= if 2drop break end
            let pb r in
                oa-ipfxn @ 4 < if
                    oa-ipfx oa-ipfx @ pb oa-ipfxn @ 8 * shl bor !
                    oa-ipfxn oa-ipfxn @ 1 + !
                end
                a n + r - n! r a!
            end
        again
        oa-ia a ! oa-in n !
        a n oa-splen
        let k in
            k 24 >= if "instruction " a n oa-fail2 ret end
            oa-tabled 0 !
            k 16 >= if 0 else a k oa-key end
            dup oa-ikey swap ! dup if oa-mtab @ oa-tab-get end oa-mn swap !
            # (a mnemonic the hand-written cases do not have: the table's)
            oa-mn @ 0xff band dup 0 == swap 100 >= or if oa-mn 0 ! oa-tabled 1 ! end
            oa-mn @ 0xff band
            let cl in
                0
                cl is? [2 | 4] if drop 6 end
                cl is? [3 | 5] if drop 4 end
                oa-iflags swap !
                # (call $NAME wrt ..plt, as l2s writes a C function's call
                # in a library: its call is through the PLT anyway)
                cl is? [2 | 4] n k 10 + > and if
                    a n + 10 - " wrt ..plt" memeq if -10 n+! end
                end
            end
            0
            k n < if
                a k + 1 + a n +
                let p e in
                    p e p - oa-trim nip 0 > if
                        while p e <= do
                            p e oa-part
                            let pa pn in
                                p!
                                dup 3 < if
                                    oa-ops @ over OaOpnd.[] pa pn rot oa-operand
                                end
                                1 +
                            end
                        end
                    end
                end
            end
            dup 3 > if oa-tabled 1 ! end
            3 min oa-nops swap !
        end
        oa-tb 64 oa-room
        oa-isjump 0 !
        oa-tb OaBuf.n@ oa-tfx OaBuf.n@ oa-items OaBuf.n@
        let s0 f0 i0 in
            oa-why @ oa-tabled @ or oa-table? or not if
                oa-encode1
                oa-why @ if
                    # (what the hand-written cases do not encode is the table's)
                    oa-tb s0 OaBuf.n! oa-tfx f0 OaBuf.n! oa-items i0 OaBuf.n!
                    oa-isjump 0 !
                    oa-tabled 1 !
                end
            else
                oa-tabled 1 !
            end
            oa-tabled @ if
                oa-why 0 !
                a0 n0 oa-table
            end
            oa-isjump @ not if s0 f0 oa-blob end
        end
        oa-seq oa-seq @ 1 + !
    end
end


# ---- Directives and data

# Past the space (C's isspace) at a.
[*, a:ptr | e:ptr] -> [* | a:ptr]
word oa-skipws
    let p e in
        while p e < and-if p u8@ oa-cls @ + u8@ 4 band end do 1 p+! end
        p
    end
end

# NASM's NOP of k bytes (1 to 8), little-endian.
[* | k:int] -> [* | v:int]
word oa-nopv
    dup 1 == if drop 0x90 ret end
    dup 2 == if drop 0x9066 ret end
    dup 3 == if drop 0x001f0f ret end
    dup 4 == if drop 0x00401f0f ret end
    dup 5 == if drop 0x0000441f0f ret end
    dup 6 == if drop 0x0000441f0f66 ret end
    7 == if 0x00000000801f0f else 0x841f0f end
end

# An align's padding in code, as NASM's smartalign makes it: NOPs of up to 8
# bytes, or over 16 a jump past one-byte NOPs.
[*, addr:ptr | pad:int] -> [*]
word oa-nops-at
    let p pad in
        pad 16 > if
            pad 2 - 127 <= if
                p 0xeb u8! p 1 + pad 2 - u8!
                p 2 + pad 2 - 0x90 memset_bytes
            else
                p 0xe9 u8! p 1 + pad 5 - 4 oa-store
                p 5 + pad 5 - 0x90 memset_bytes
            end
            ret
        end
        while pad 0 > do
            pad 8 min
            let k in
                p k oa-nopv k oa-store
                k p+! pad k - pad!
            end
        end
    end
end

# An align's padding in data: as in code (NASM's smartalign pads
# every section alike).
[*, var:OaBuf | pad:int] -> [*]
word oa-nops-data
    let v:OaBuf pad in
        v pad 8 + oa-room
        v.a@ v.n@ + pad oa-nops-at
        pad v.n+!
    end
end

# A `string`'s bytes, its escapes read.
[*, a:ptr | n:int] -> [*]
word oa-bq
    let a n in
        oa-dst @ n oa-room
        0
        let i in
            while i n < do
                a n i oa-bq-unit
                let i2 v k in
                    v k oa-dimm
                    i2 i!
                end
            end
        end
    end
end

# A datum `A - B` of two labels, its fixup made.
[*, a:ptr, n:int | size:int] -> [* | bool]
word oa-labdiff
    let a n size in
        n 0 == if 0 ret end
        a u8@ oa-cls @ + u8@ 16 band 0 == if 0 ret end
        a n oa-identlen a n +
        let la e in
            a la + e oa-skipws
            dup e >= if drop 0 ret end
            dup u8@ '-' != if drop 0 ret end
            1 + e oa-skipws
            dup e >= if drop 0 ret end
            dup u8@ oa-cls @ + u8@ 16 band 0 == if drop 0 ret end
            dup e over - oa-identlen
            let b lb in
                b lb + e != if 0 ret end
                a la oa-qsym b lb oa-qsym
                let sa sb in
                    oa-dst @ OaBuf.n@ sa 0 4 size 8 shl bor sb 32 shl bor oa-fxv @ oa-fix
                    0 size oa-dimm
                end
            end
        end
        1
    end
end

# A datum of db, dw, dd or dq.
[*, a:ptr, n:int | size:int] -> [*]
word oa-datum
    let a n size in
        oa-dst @ 16 oa-room
        # (a string: its bytes, in dw, dd and dq padded with zeros to a
        # whole number of them, as NASM's)
        n 2 >= if
            a u8@ is? [39 | 34 | 96] a n + 1 - u8@ a u8@ == and if
                oa-dst @ OaBuf.n@
                a u8@ 96 == if a 1 + n 2 - oa-bq else oa-dst @ a 1 + n 2 - oa-put end
                oa-dst @ OaBuf.n@ swap - size % dup if size swap - oa-dst @ swap oa-zeros else drop end
                ret
            end
        end
        a n size oa-labdiff if ret end
        # (a decimal number, quickly)
        a n 10 oa-digits if size oa-dimm ret end
        drop
        oa-ops @ 3 OaOpnd.[]
        let op:OaOpnd in
            a n op oa-operand
            op.kind@ 'i' != if "data " a n oa-fail2 ret end
            op.sym@ 0 >= if
                oa-dst @ OaBuf.n@ op.sym@ op.disp@ 3 size 8 shl bor oa-fxv @ oa-fix
                0 size oa-dimm
            else
                op.disp@ size oa-dimm
            end
        end
    end
end

# The bytes from d0 on (and fixups from f0 on) of oa-dst
# (oa-fxv) there rep times (times).
[*, d0:int, f0:int | rep:int] -> [*]
word oa-repeat
    let d0 f0 rep in
        rep 1 <= if
            rep 1 < if oa-dst @ d0 OaBuf.n! oa-fxv @ f0 OaBuf.n! end
            ret
        end
        oa-dst @ OaBuf.n@ d0 - oa-fxv @ OaBuf.n@ f0 - 1
        let dl fl r in
            oa-dst @ dl rep * oa-room
            oa-fxv @ fl rep * oa-room
            while r rep < do
                oa-dst @ OaBuf.a@ oa-dst @ OaBuf.n@ + oa-dst @ OaBuf.a@ d0 + dl memcpy 2drop
                oa-dst @ dup OaBuf.n@ dl + OaBuf.n!
                f0
                let f in
                    while f f0 fl + < do
                        oa-fxv @ OaBuf.a@ f +
                        let x:OaFix in
                            x.pos@ r dl * + x.sym@ x.add@ x.info@ oa-fxv @ oa-fix
                        end
                        OaFix.size f+!
                    end
                end
                1 r+!
            end
        end
    end
end

# Db, dw, dd, dq (the text after the directive).
[*, a:ptr, n:int, size:int | rep:int] -> [*]
word oa-data
    let a n size rep in
        oa-sect @ 3 == if "data in .bss" oa-fail ret end
        oa-sect @ 1 == if oa-tb oa-tfx elif oa-sect @ 5 >= if oa-gb oa-gfx else oa-db oa-dfx end
        oa-fxv swap ! oa-dst swap !
        oa-dst @ OaBuf.n@ oa-fxv @ OaBuf.n@
        let d0 f0 in
            a n oa-trim nip 0 > if
                a a n +
                let p e in
                    while p e <= do
                        p e oa-part
                        let pa pn in
                            p!
                            pa pn size oa-datum
                        end
                    end
                end
            end
            d0 f0 rep oa-repeat
            oa-sect @ 1 == if d0 f0 oa-blob end
            oa-seq oa-seq @ rep 0 max + !
        end
    end
end

# incbin "PATH"[, SKIP[, LENGTH]] (the text after the word), a file's bytes.
[*, a:ptr, n:int | rep:int] -> [*]
word oa-incbin
    -rot oa-trim
    let rep a n in
        oa-sect @ 3 == if "data in .bss" oa-fail ret end
        n 3 >= and-if a u8@ '"' == end not if "incbin " a n oa-fail2 ret end
        a 1 + n 1 - '"' oa-chr
        let q in
            q 1 < if "incbin " a n oa-fail2 ret end
            a 1 + q c-copy
            # (SKIP and LENGTH; -1: to the end)
            a q + 2 + n q - 2 - oa-trim 0 -1
            let path b m skip len in
                m if
                    b u8@ ',' != if "incbin " a n oa-fail2 ret end
                    1 b+! -1 m+!
                    b m ',' oa-chr
                    let c in
                        b c 0 < if m else c end oa-value not if drop "incbin " a n oa-fail2 ret end skip!
                        c 0 >= if
                            b c + 1 + m c - 1 - oa-value not if drop "incbin " a n oa-fail2 ret end len!
                        end
                    end
                end
                path file-read
                let f size in
                    f 0 == if "incbin cannot read " path dup strlen oa-fail2 ret end
                    len 0 < if size skip - 0 max len! end
                    skip 0 < skip len + size > or if "incbin past the end of " path dup strlen oa-fail2 ret end
                    oa-sect @ 1 == if oa-tb oa-tfx elif oa-sect @ 5 >= if oa-gb oa-gfx else oa-db oa-dfx end
                    let d:OaBuf x:OaBuf in
                        d.n@ x.n@
                        let d0 f0 in
                            rep for d f skip + len oa-put end
                            oa-sect @ 1 == if d0 f0 oa-blob end
                        end
                    end
                    oa-seq oa-seq @ rep 0 max + !
                end
            end
        end
    end
end

# Resb, resw, resd, resq.
[* | amount:int] -> [*]
word oa-space
    let amt in
        oa-sect @ 5 >= if "only data in " oa-sect @ 5 - oa-gname oa-fail2 ret end
        oa-sect @ 1 == if 5 amt 0 0 oa-item end
        oa-sect @ 2 == if oa-db amt 0 max oa-zeros end
        oa-sect @ 3 == if oa-bssn dup @ amt + ! end
        oa-seq oa-seq @ 1 + !
    end
end

# An align's fill, the text after its comma (n 0: none): 1 NOPs as
# NASM's smartalign makes them, 0x100 bor a byte that byte (nop, int3,
# db V), -1 one the own assembler does not make.
[*, a:ptr | n:int] -> [* | fill:int]
word oa-fill
    oa-trim
    let a n in
        n 0 == if 1 ret end
        n 3 == if a "nop" memeq if 0x190 ret end end
        n 4 == if a "int3" memeq if 0x1cc ret end end
        n 3 > if
            a "db" memeq a 2 + u8@ oa-cls @ + u8@ 4 band 0 != and if
                a 2 + n 2 - oa-value if 0xff band 0x100 bor ret end
                drop
            end
        end
        -1
    end
end

# A data section's align: the bytes added to its buffer, in which the
# section starts at from.
[*, buf:OaBuf, amount:int, fill:int | from:int] -> [*]
word oa-align-data
    let buf:OaBuf amt fill from in
        buf.n@ from - dup amt 1 - + amt neg band swap -
        let pad in
            fill 1 == if
                buf pad oa-nops-data
            else
                buf pad oa-room
                buf.a@ buf.n@ + pad fill 0xff band memset_bytes
                pad buf.n+!
            end
        end
    end
end

# Where n bytes at addr that end in a jump go: they do not cross or touch a
# 32-byte boundary (Intel's processors before the 10th generation run such a
# jump from the slow decoders: the erratum of jumps and the microcode's cure).
[*, addr:int | n:int] -> [* | addr:int]
word oa-jump-place
    over 31 band + 32 >= if 31 + -32 band end
end

# Align (fill: 1 NOPs, 0x100 bor a byte that byte), alignb (0x100:
# zeros).
[*, amount:int | fill:int] -> [*]
word oa-align
    let amt fill in
        # (.rodata, 9, is placed at 16 bytes)
        oa-sect @ 9 == amt 16 <= and not oa-sect @ 5 >= and if "only data in " oa-sect @ 5 - oa-gname oa-fail2 ret end
        oa-sect @ 1 == if 4 amt fill 0 oa-item amt oa-tal @ > if oa-tal amt ! end end
        oa-sect @ 2 == if
            amt oa-dal @ > if oa-dal amt ! end
            oa-db amt fill 0 oa-align-data
        end
        oa-sect @ 9 == if oa-gb amt fill 4 oa-gstart oa-align-data end
        oa-sect @ 3 == if
            oa-bssn dup @ amt 1 - + amt neg band !
            amt oa-bssal @ > if oa-bssal amt ! end
        end
        oa-seq oa-seq @ 1 + !
    end
end

# Section NAME.
[*, a:ptr | e:ptr] -> [*]
word oa-section
    dup -rot oa-skipws swap
    let p e in
        p
        while dup e < and-if dup u8@ oa-cls @ + u8@ 4 band 0 == end do 1 + end
        p -
        let n in
            n 0 == if "section" oa-fail ret end
            n 5 >= if p ".note" memeq if ret end end
            p n ".text" s= if oa-sect 1 ! ret end
            p n ".data" s= if oa-sect 2 ! ret end
            p n ".bss" s= if oa-sect 3 ! ret end
            p n ".debug_frame" s= if 0 oa-gsect ret end
            p n ".debug_info" s= if 1 oa-gsect ret end
            p n ".debug_abbrev" s= if 2 oa-gsect ret end
            p n ".debug_line" s= if 3 oa-gsect ret end
            p n ".rodata" s= if 4 oa-gsect ret end
            "section " p n oa-fail2
        end
    end
end

# Global (2) or extern (4) NAME, ...
[*, a:ptr, e:ptr | bool] -> [*]
word oa-names-dir
    let p e fl in
        while p e <= do
            p e p - ',' oa-chr
            dup 0 < if drop e p - end
            p swap
            let q k in
                q k oa-trim
                # (NAME:weak a weak symbol, flag 0x100; NAME:function a
                # function's, 0x200, NAME:data an object's, 0x400)
                2dup 0 -rot 2dup ':' oa-chr dup 0 >= if
                    let wa wn wc in
                        wa wc + 1 + wn wc - 1 - oa-trim
                        let ta tn in
                            drop ta tn oa-sym-flags
                        end
                    end
                else
                    drop 2drop
                end
                -rot
                2dup ':' oa-chr dup 0 >= if nip else drop end oa-trim
                fl 4 == if over u8@ '$' == if 1 - swap 1 + swap end end
                rot fl bor -rot
                dup 0 > if
                    0 0 2swap 1 oa-sym-look oa-sym@ dup OaSym.flags@ rot bor OaSym.flags!
                else
                    2drop drop
                end
                q k + 1 + p!
            end
        end
    end
end

# Rel and not nrel in the text (default rel).
[*, a:ptr | e:ptr] -> [* | bool]
word oa-default
    over - 2dup "rel" oa-find -rot "nrel" oa-find not and
end

# Bits N, only 64.
[*, a:ptr | e:ptr] -> [*]
word oa-bits
    dup -rot oa-skipws swap
    let p e in
        0
        while p e < and-if p u8@ is? ['0'..'9'] end do
            10 * p u8@ '0' - + 1 p+!
        end
        64 != if "bits other than 64" oa-fail end
    end
end

# The length of the name of an equ (NAME[:] equ VALUE; 0: not
# one), its value's text at oa-eqa and oa-eqn.
[*, a:ptr | n:int] -> [* | nl:int]
word oa-equ
    let a n in
        a n oa-identlen
        dup 0 == if ret end
        a over +
        dup a n + < if dup u8@ ':' == if 1 + end end
        a n + oa-skipsp
        a n + over -
        let nl q r in
            r 4 < if 0 ret end
            q 3 + u8@ is? [32 | 9] not if 0 ret end
            q 3 oa-key "equ" oa-key != if 0 ret end
            oa-eqa q 4 + ! oa-eqn r 4 - !
            nl
        end
    end
end

# The label's symbol the scope of local labels after it.
[* | id:int] -> [*]
word oa-scope! oa-scope swap ! end

global oa-here-n     # the labels made for $ so far (the last one's number)
global oa-dfirst     # 256 bytes: the first bytes of the %defines' names (1 each)
global oa-hbuf       # (OaBuf) a line, its $ replaced

# 1: the text has $ (its line's position) outside quotes, 2: $$ (its
# section's start), 0: neither ($NAME and $HEX are a name and a number).
# With a name (nn > 0), the text is appended to oa-hbuf, each $ that name.
[*, a:ptr, n:int, na:ptr | nn:int] -> [* | kind:int]
word oa-dollar
    # (no $ at all: the usual line, without the scan)
    dup 0 == if 2over '$' oa-chr 0 < if 2drop 2drop 0 ret end end
    0 0 0
    let a n na nn i q found in
        while i n < do
            a i + u8@ 0
            let c here in
                q if
                    q 96 == c '\\' == and i 1 + n < and if
                        nn if oa-hbuf @ a i + 1 oa-put end
                        1 i+! a i + u8@ c!
                    else
                        c q == if 0 q! end
                    end
                else
                    c is? [39 | 34 | 96] if
                        c q!
                    else
                        c '$' == i 0 > if a i + 1 - u8@ oa-cls @ + u8@ 2 band 0 == else 1 end and if
                            i 1 + n < if a i + 1 + u8@ else 0 end
                            let nx in
                                nx '$' == if 2 ret end
                                nx oa-cls @ + u8@ 2 band 0 == if 1 here! end
                            end
                        end
                    end
                end
                here if
                    1 found!
                    nn if oa-hbuf @ na nn oa-put end
                else
                    nn if oa-hbuf @ a i + 1 oa-put end
                end
            end
            1 i+!
        end
        found
    end
end

# The number in decimal appended to the buffer at var.
[*, var:OaBuf | n:int] -> [*]
word oa-put-udec
    let v:OaBuf x in
        x 10 >= if v x 10 / oa-put-udec end
        v 1 oa-room
        v.a@ v.n@ + x 10 % '0' + u8!
        1 v.n+!
    end
end

# A label made here, at the line's start (..@$N: no scope's), and the line
# with its name in place of each $ (in oa-hbuf).
[*, a:ptr | n:int] -> [*, a:ptr | n:int]
word oa-here-line
    let a n in
        oa-hbuf @ 0 == if
            OaBuf.size halloc dup 0 == if "out of memory" l2s-die end
            dup OaBuf.size 0 memset_bytes oa-hbuf!
        end
        oa-here-n dup @ 1 + !
        oa-hbuf @ 0 OaBuf.n!
        oa-hbuf @ "..@$" oa-put
        oa-hbuf @ oa-here-n @ oa-put-udec
        0 0 oa-hbuf @ OaBuf.a@ oa-hbuf @ OaBuf.n@ 1 oa-sym-look
        dup oa-label
        oa-hbuf @ 0 OaBuf.n!
        oa-name
        let na nn in
            a n na nn oa-dollar drop
        end
        oa-hbuf @ OaBuf.a@ oa-hbuf @ OaBuf.n@
    end
end

# A line of the assembly read.
[*, a:ptr | n:int] -> [*]
word oa-stmt
    let a n in
        n 2 == if a u8@ ';' == if oa-sect @ 1 == if 6 0 0 0 oa-item 32 oa-tal @ > if oa-tal 32 ! end end ret end end
        a n oa-equ if ret end
        a n oa-wordlen
        let wl in
            a wl oa-key oa-mtab @ oa-tab-get 0xff band
            a wl + a n +
            let c r e in
                c 100 == if r e oa-section ret end
                c 101 == if r e 2 oa-names-dir ret end
                c 102 == if r e 4 oa-names-dir ret end
                c 103 == if r e oa-default oa-defrel swap ! oa-memo-new ret end
                c 104 == if r e oa-bits ret end
            end
        end
        # (a label, and what follows it)
        a n oa-identlen
        let nl in
            nl 0 > nl n < and if
                a nl + u8@ ':' == if
                    a nl over u8@ '$' == if 1 - swap 1 + swap end
                    2dup oa-key oa-rtab @ oa-tab-get 0 == if
                        over u8@ '.' != if
                            oa-qsym dup oa-scope! oa-label
                        else
                            oa-qsym oa-label
                        end
                        a nl + 1 + a n + oa-skipsp
                        a n + over -
                        dup 0 == if 2drop ret end
                        n! a!
                    else
                        2drop
                    end
                else
                    a nl + u8@ is? [32 | 9] if
                        a nl + a n + oa-skipsp
                        a n + over - 2dup oa-wordlen
                        let q qn qw in
                            q qw oa-key oa-mtab @ oa-tab-get 0xff band
                            is? [105 | 106 | 107] if
                                a nl oa-qsym
                                a u8@ '.' != if dup oa-scope! end
                                oa-label
                                q a! qn n!
                            end
                        end
                    end
                end
            end
        end
        oa-why @ if ret end
        # ($, the line's position: a label made at the line's start, its
        # name in place of each $)
        oa-sect @ 1 == oa-sect @ 2 == or if
            a n 0 0 oa-dollar
            dup 2 == if drop "$$ (its section's start) in " a n oa-fail2 ret end
            if
                a n oa-wordlen a swap oa-key "times" oa-key == if
                    "$ in times (each repeat its own position): " a n oa-fail2 ret
                end
                a n oa-here-line n! a!
            end
        end
        1
        let rep in
            a n oa-wordlen
            a over oa-key oa-mtab @ oa-tab-get
            let wl v in
                v 0xff band 105 == if
                    a 5 + a n + oa-skip1
                    dup
                    while dup a n + < and-if dup u8@ oa-cls @ + u8@ 4 band 0 == end do 1 + end
                    let q qe in
                        q qe q - oa-value not if drop "times " q qe q - oa-fail2 ret end
                        rep!
                        qe a n + oa-skip1
                        a n + over - n! a!
                    end
                    a n oa-wordlen wl!
                    a wl oa-key oa-mtab @ oa-tab-get v!
                end
                v 0xff band 106 == if a 2 + n 2 - v 8 shr rep oa-data ret end
                v 0xff band 109 == if a 6 + n 6 - rep oa-incbin ret end
                v 0xff band 107 == if
                    a 4 + n 4 - oa-value not if drop "" a n oa-fail2 ret end
                    v 8 shr * rep * oa-space ret
                end
                v 0xff band 108 == if
                    a wl + n wl - 2dup ',' oa-chr
                    let aa an comma in
                        comma 0 < if an else comma end
                        aa swap oa-value
                        let amt ok in
                            ok amt 0 > and amt amt 1 - band 0 == and not if "" a n oa-fail2 ret end
                            comma 0 < if 0 0 else aa comma + 1 + an comma - 1 - end
                            v 8 shr if
                                oa-fill
                            else
                                # (alignb's second operand reserves, as resb)
                                nip if -1 else 0x100 end
                            end
                            dup 0 < if drop "the fill of " a n oa-fail2 ret end
                            amt swap oa-align
                        end
                    end
                    ret
                end
            end
            oa-sect @ 1 != if "instruction outside .text: " a n oa-fail2 ret end
            while rep 0 > do
                a n oa-instr
                oa-why @ if ret end
                -1 rep+!
            end
        end
    end
end

# The line with its %defines' names replaced by their values
# (whole words; of two of a name, the last before the line).
[*, a:ptr | n:int] -> [*, a:ptr | n:int]
word oa-subst
    let a n in
        # (no byte a %define's name starts with: no name in it)
        a n oa-dfirst @ oa-anyin not if a n ret end
        0
        oa-defs OaBuf.a@ oa-defs OaBuf.n@ +
        oa-defs OaBuf.a@ as OaDef
        # (a %define counts from its line on, as NASM's preprocessor reads
        # it: its name, in the text, before the line)
        while dup 2 pick < do
            dup OaDef.a@ a < if
                dup OaDef.a@ over OaDef.n@ a n 2swap oa-find if rot drop 1 -rot end
            end
            OaDef.size +
        end
        2drop
        not if a n ret end
        oa-lbuf 0 OaBuf.n!
        0
        let i in
            while i n < do
                a i + u8@ oa-cls @ + u8@ 8 band if
                    i
                    while dup n < and-if a over + u8@ oa-cls @ + u8@ 8 band end do 1 + end
                    let j in
                        a i + j i - 0 0
                        oa-defs OaBuf.a@ oa-defs OaBuf.n@ +
                        oa-defs OaBuf.a@
                        let wa wn ra rn de d:OaDef in
                            while d de < do
                                d.n@ wn == d.a@ a < and if
                                    d.a@ wa wn memeq if d.va@ ra! d.vn@ rn! end
                                end
                                OaDef.size d+!
                            end
                            ra if oa-lbuf ra rn oa-put else oa-lbuf wa wn oa-put end
                        end
                        j i!
                    end
                else
                    oa-lbuf a i + 1 oa-put
                    1 i+!
                end
            end
        end
        oa-lbuf OaBuf.a@ oa-lbuf OaBuf.n@
    end
end

# The text has equ in it (in any case).
[*, a:ptr | n:int] -> [* | bool]
word oa-equ-in?
    let a n in
        0
        let i in
            while i 3 + n <= do
                a i + 3 oa-key "equ" oa-key == if 1 ret end
                1 i+!
            end
        end
        0
    end
end

# A %define, %line or another preprocessor line (before the rest).
[*, a:ptr | n:int] -> [*]
word oa-pre
    let a n in
        n 8 >= if
            a "%define " drop 8 memeq if
                a 8 + a n + oa-skipsp
                dup
                while dup a n + < and-if dup u8@ oa-cls @ + u8@ 4 band 0 == end do 1 + end
                let na nb in
                    nb a n + >= if "bad %define: " a n oa-fail2 ret end
                    oa-defs OaDef.size oa-room
                    nb a n + nb - oa-trim oa-defs OaBuf.a@ oa-defs OaBuf.n@ +
                    let d:OaDef in d.vn! d.va! na d.a! nb na - d.n! end
                    oa-defs dup OaBuf.n@ OaDef.size + OaBuf.n!
                    oa-dfirst @ 0 == if 256 halloc dup 0 == if "out of memory" l2s-die end dup 256 0 memset_bytes oa-dfirst! end
                    oa-dfirst @ na u8@ + 1 u8!
                    # (a value with equ in it can make a line an equ: the
                    # equs' pass reads the lines then)
                    oa-defs OaBuf.a@ oa-defs OaBuf.n@ + OaDef.size - as OaDef dup OaDef.va@ swap OaDef.vn@ oa-equ-in? if oa-hasequ 1 ! end
                end
                ret
            end
        end
        n 5 >= if a "%line" drop 5 memeq if ret end end
        "preprocessor directive " a n oa-fail2
    end
end

# The next line that is not empty (n 0 at the end).
[*, p:ptr | end:ptr] -> [*, next:any, a:any | n:int]
word oa-line
    let p e in
        begin
            p e >= if p p 0 ret end
            p e oa-next-line
            dup if ret end
            # (";@", a jump's place)
            drop dup 2 + e < if dup u8@ ';' == over 1 + u8@ '@' == and over 2 + u8@ 10 == and if 2 ret end end
            drop p!
        again
    end
end

# Instructions read before, by their line's text: code has the same lines
# over and over, and one that names no label is the same bytes each time.
struct OaMemo
    field tab ptr           # its OaSeen, by the text's hash (the last one of
                            # a slot kept)
    field mask int          # its size - 1
    field out ptr           # oa-run: where the bytes go
    field end ptr           # the end of the room there
    field count int         # how many instructions they are
    field epoch int         # the entries that count (a %define or a default
                            # ends the ones before)
end
struct OaSeen
    field text ptr
    field text_len u8       # and it: 0 free
    field len u8            # the bytes, how many
    field epoch u16
    field hash u32
    field bytes u8 16
end
global oa-memo              # (OaMemo)

# The next % or "equ" and a blank after it (in any case; e: none): lines
# without them define nothing.
[*, p:ptr:rsi | e:ptr:rdx] -> [* | p:ptr:rsi]
:asm oa-next-def {
    lea r8, [rdx - 20]
    mov eax, 0x20202020
    movd xmm4, eax
    pshufd xmm4, xmm4, 0
    mov eax, 0x25252525
    movd xmm5, eax
    pshufd xmm5, xmm5, 0
    mov eax, 0x65656565
    movd xmm6, eax
    pshufd xmm6, xmm6, 0
    mov eax, 0x71717171
    movd xmm7, eax
    pshufd xmm7, xmm7, 0
.block:
    cmp rsi, r8
    ja .tail
    movdqu xmm0, [rsi]
    movdqu xmm1, [rsi + 1]
    movdqa xmm2, xmm0
    pcmpeqb xmm2, xmm5
    por xmm0, xmm4
    por xmm1, xmm4
    pcmpeqb xmm0, xmm6
    pcmpeqb xmm1, xmm7
    pand xmm0, xmm1
    por xmm0, xmm2
    pmovmskb eax, xmm0
    test eax, eax
    jnz .some
    add rsi, 16
    jmp .block
.some:
    bsf ecx, eax
    movzx r9d, byte [rsi + rcx]
    cmp r9b, 37
    je .found
    movzx r9d, byte [rsi + rcx + 2]
    or r9d, 32
    cmp r9b, 117
    jne .no
    movzx r9d, byte [rsi + rcx + 3]
    cmp r9b, 32
    je .found
    cmp r9b, 9
    je .found
.no:
    lea ecx, [rax - 1]
    and eax, ecx
    jnz .some
    add rsi, 16
    jmp .block
.found:
    add rsi, rcx
    jmp .done
.tail:
    ; (the last bytes: the line they are in is read)
    cmp rsi, rdx
    jb .done
    mov rsi, rdx
.done:
} ;

# A line's hash (8 bytes at a time, the last ones maybe twice; 7 bytes
# after it may be read).
[*, a:ptr:rsi | n:int:rcx] -> [* | h:int:rax]
:asm oa-seen-hash {
    mov r8, 0x9e3779b97f4a7c15
    mov rax, rcx
    cmp ecx, 8
    jb .short
    lea r9, [rsi + rcx - 8]
.cell:
    xor rax, [rsi]
    imul rax, r8
    rol rax, 29
    add rsi, 8
    cmp rsi, r9
    jb .cell
    xor rax, [r9]
    jmp .last
.short:
    mov rdx, [rsi]
    neg ecx
    lea ecx, [rcx * 8 + 64]
    shl rdx, cl
    xor rax, rdx
.last:
    imul rax, r8
    shr rax, 32
} ;

# The lines from p on that were seen before, their bytes put out: where the
# first other one starts.
[*, p:ptr:rsi, e:ptr:rdx | m:OaMemo:rdi] -> [* | p:ptr:rsi]
:asm oa-run {
    push rbx
    push rbp
    push r14
    push r15
    sub rdx, 80
    mov r14, [rdi + 16]
    mov r15, 0x9e3779b97f4a7c15
    xor ebp, ebp
    mov eax, 0x0a0a0a0a
    movd xmm4, eax
    pshufd xmm4, xmm4, 0
.line:
    cmp rsi, rdx
    jae .done
    cmp r14, [rdi + 24]
    jae .done
    mov r10, rsi
    cmp dword [rsi], 0x20202020
    jne .blank
    add r10, 4
.blank:
    cmp byte [r10], 32
    ja .text
    jne .done
    inc r10
    cmp r10, rdx
    jb .blank
    jmp .done
.text:
    movdqu xmm0, [r10]
    pcmpeqb xmm0, xmm4
    pmovmskb ecx, xmm0
    test ecx, ecx
    jz .longer
    bsf ecx, ecx
    jmp .hash
.longer:
    movdqu xmm0, [r10 + 16]
    pcmpeqb xmm0, xmm4
    pmovmskb ecx, xmm0
    test ecx, ecx
    jz .longest
    bsf ecx, ecx
    add ecx, 16
    jmp .hash
.longest:
    movdqu xmm0, [r10 + 32]
    pcmpeqb xmm0, xmm4
    pmovmskb ecx, xmm0
    test ecx, ecx
    jz .done
    bsf ecx, ecx
    add ecx, 32
.hash:
    ; (as oa-seen-hash)
    mov eax, ecx
    cmp ecx, 8
    jb .short
    lea r9, [r10 + rcx - 8]
    mov r8, r10
.cell:
    xor rax, [r8]
    imul rax, r15
    rol rax, 29
    add r8, 8
    cmp r8, r9
    jb .cell
    xor rax, [r9]
    jmp .last
.short:
    mov r8, [r10]
    mov r9d, ecx
    neg ecx
    lea ecx, [rcx * 8 + 64]
    shl r8, cl
    mov ecx, r9d
    xor rax, r8
.last:
    imul rax, r15
    shr rax, 32
    mov r11, rax
    and r11, [rdi + 8]
    shl r11, 5
    add r11, [rdi]
    cmp dword [r11 + 12], eax
    jne .done
    cmp byte [r11 + 8], cl
    jne .done
    movzx eax, word [r11 + 10]
    cmp rax, [rdi + 40]
    jne .done
    ; (the text itself)
    mov r8, [r11]
    cmp ecx, 8
    jb .same_short
    lea r9, [rcx - 8]
    xor ebx, ebx
.same:
    mov rax, [r8 + rbx]
    cmp rax, [r10 + rbx]
    jne .done
    add rbx, 8
    cmp rbx, r9
    jb .same
    mov rax, [r8 + r9]
    cmp rax, [r10 + r9]
    jne .done
    jmp .hit
.same_short:
    mov rax, [r8]
    xor rax, [r10]
    mov ebx, ecx
    neg ecx
    lea ecx, [rcx * 8 + 64]
    shl rax, cl
    test rax, rax
    mov ecx, ebx
    jnz .done
.hit:
    movdqu xmm0, [r11 + 16]
    movdqu [r14], xmm0
    movzx eax, byte [r11 + 9]
    add r14, rax
    inc rbp
    lea rsi, [r10 + rcx + 1]
    jmp .line
.done:
    mov [rdi + 16], r14
    mov [rdi + 32], rbp
    pop r15
    pop r14
    pop rbp
    pop rbx
} ;

# What was seen does not count for the lines after this one.
[*] -> [*]
word oa-memo-new
    oa-memo @
    let m:OaMemo in
        1 m.epoch+!
        m.epoch@ 65535 > if
            m.tab@ m.mask@ 1 + OaSeen.size * 0 fill-bytes
            1 m.epoch!
        end
    end
end

# The table made for a text of n bytes, empty.
[* | n:int] -> [*]
word oa-memo-start
    oa-memo @ 0 == if
        oa-memo OaMemo.size halloc dup 0 == if "out of memory" l2s-die end !
        oa-memo @ 0 OaMemo.tab!
    end
    64 swap 512 / 8192 min
    begin 2dup < not if drop break end swap 2 * swap again
    let n in
        oa-memo @
        let m:OaMemo in
            # (the table of the text before: an eval's assembly frees nothing)
            m.tab@ if
                m.mask@ n 1 - == if oa-memo-new ret end
                m.tab@ hfree
            end
            n OaSeen.size * halloc dup 0 == if "out of memory" l2s-die end m.tab!
            m.tab@ n OaSeen.size * 0 fill-bytes
            n 1 - m.mask!
            1 m.epoch!
        end
    end
end

# The instructions from p on that were read before (oa-run), in .text.
[*, p:ptr | e:ptr] -> [* | p:ptr]
word oa-seen-before
    oa-sect @ 1 != if drop ret end
    oa-tb 1024 oa-room
    oa-memo @ oa-tb OaBuf.n@
    let p e m:OaMemo s0 in
        oa-tb OaBuf.a@ s0 + m.out!
        oa-tb OaBuf.a@ oa-tb OaBuf.cap@ + 16 - m.end!
        p e m oa-run
        m.count@ if
            m.out@ oa-tb OaBuf.a@ - oa-tb swap OaBuf.n!
            oa-seq oa-seq @ m.count@ + !
            s0 oa-tfx OaBuf.n@ oa-blob
        end
    end
end

# A line read (oa-stmt), and kept for oa-run when it is an instruction of
# .text that names nothing: its text is the line's to its end.
[*, a:ptr, n:int, next:ptr | e:ptr] -> [*]
word oa-stmt-kept
    let a n next e in
        oa-tb OaBuf.n@ oa-tfx OaBuf.n@ oa-items OaBuf.n@ oa-looks @ oa-seq @
        let s0 f0 i0 l0 q0 in
            a n oa-stmt
            next a - 1 -
            let k in
                k n < k 48 >= or e next - 80 < or if ret end
                oa-looks @ l0 != oa-seq @ q0 1 + != or oa-tfx OaBuf.n@ f0 != or if ret end
                oa-why @ oa-sect @ 1 != or if ret end
                oa-tb OaBuf.n@ s0 -
                let len in
                    len 1 < len 16 > or if ret end
                    oa-items OaBuf.n@ i0 - OaItem.size > if ret end
                    oa-items OaBuf.a@ oa-items OaBuf.n@ + OaItem.size - as OaItem OaItem.kind@ 0xff band 1 != if ret end
                    oa-memo @ a k oa-seen-hash
                    let m:OaMemo h in
                        m.tab@ as OaSeen h m.mask@ band OaSeen.[]
                        let r:OaSeen in
                            a r.text! k r.text_len! len r.len! m.epoch@ r.epoch! h r.hash!
                            r.bytes.addr oa-tb OaBuf.a@ s0 + len memmove
                        end
                    end
                end
            end
        end
    end
end

# The assembly read: %defines first, then equs (NASM lets code use
# them before they are defined), then the rest.
[*, a:ptr | n:int] -> [*]
word oa-parse
    let a n in
        a a n +
        let p e in
            begin
                p e oa-next-def
                dup e >= if drop break end
                while dup p > and-if dup 1 - u8@ '\n' != end do 1 - end
                e oa-line
                dup 0 == if 2drop drop break end
                rot p!
                over u8@ '%' == if
                    oa-pre
                    oa-why @ if ret end
                else
                    oa-equ if oa-hasequ 1 ! end
                end
            again
        end
        oa-hasequ @ if
            a a n +
            let p e in
                begin
                    p e oa-line
                    dup 0 == if 2drop drop break end
                    rot p!
                    over u8@ '%' == if
                        2drop
                    else
                        oa-defs OaBuf.n@ if oa-subst end
                        2dup oa-equ
                        dup if
                            let la ln nl in
                                oa-eqa @ oa-eqn @ oa-value not if
                                    drop
                                    la nl oa-eqa @ oa-eqn @ oa-alias-add not if "equ " la ln oa-fail2 ret end
                                    continue
                                end
                                0 0 la nl 1 oa-sym-look oa-sym@
                                dup dup OaSym.flags@ 8 bor OaSym.flags! swap OaSym.equ!
                                oa-nequ oa-nequ @ 1 + !
                            end
                        else
                            drop 2drop
                        end
                    end
                again
            end
        end
        n oa-memo-start
        a a n +
        let p e in
            begin
                p e oa-seen-before e oa-line
                dup 0 == if 2drop drop break end
                rot p!
                over u8@ '%' == if
                    2drop oa-memo-new
                else
                    oa-defs OaBuf.n@ if
                        2dup oa-subst
                        # (with a %define's value in it: not kept)
                        3 pick 2 pick != if oa-stmt 2drop else 2swap 2drop p e oa-stmt-kept end
                    else
                        p e oa-stmt-kept
                    end
                    oa-why @ if ret end
                end
            again
        end
    end
end


# ---- Layout

[*] -> [* | p:ptr:rax]
inline :asm oa-pbase { lea rax, [rel l2s_vars + 0x1ca0] } ;     # the section written: in memory,
[*] -> [* | p:ptr:rax]
inline :asm oa-paddr { lea rax, [rel l2s_vars + 0x1ca8] } ;     # its address, its relocations' buffer
[*] -> [* | p:ptr:rax]
inline :asm oa-rvar { lea rax, [rel l2s_vars + 0x1cb0] } ;
[*] -> [* | p:ptr:rax]
inline :asm oa-sortm { lea rax, [rel l2s_vars + 0x1cb8] } ;     # the order oa-sort sorts by
[*] -> [* | p:ptr:rax]
inline :asm oa-npass { lea rax, [rel l2s_vars + 0x1cc0] } ;     # the layout's passes
[*] -> [* | b:OaBuf:rax]
inline :asm oa-lents { lea rax, [rel l2s_vars + 0x38c8] } ;     # the entries of the passes after the first (oa-lent)
[*] -> [* | b:OaBuf:rax]
inline :asm oa-llab { lea rax, [rel l2s_vars + 0x38e0] } ;     # a label's entry's number by id (oa-lay-ents)
[*] -> [* | p:ptr:rax]
inline :asm oa-lpar { lea rax, [rel l2s_vars + 0x3900] } ;     # oa-lay-pass's tables (oa-lay-setup)
[*] -> [* | p:ptr:rax]
inline :asm ao-lht { lea rax, [rel l2s_vars + 0x3908] } ;     # the labels' hash table: an entry's number + 1 (0: none)
[*] -> [* | p:ptr:rax]
inline :asm ao-lhcap { lea rax, [rel l2s_vars + 0x3910] } ;     # its size (a power of two)

# An entry of the layout's passes after the first (OaLent): head's low
# byte its kind. The entries are in blocks of 128 (oa-lay-pass).
[*, head:int | val:int] -> [*]
word oa-lent
    let h v in
        oa-lents OaLent.size oa-room
        oa-lents OaBuf.a@ oa-lents OaBuf.n@ +
        let e:OaLent in h e.head! v e.val! end
        oa-lents dup OaBuf.n@ OaLent.size + OaBuf.n!
    end
end

# The item is a jump to a label of .text whose size the passes choose.
[* | item:OaItem] -> [* | bool]
word oa-lay-jump?
    dup OaItem.kind@ 0xff band 2 == if
        dup OaItem.c@ 0x20000 band 0 != swap OaItem.a@ oa-sym@ OaSym.sect@ 1 == and
    else
        drop 0
    end
end

# The entries the layout's passes after the first go over (what is between
# two labels, aligns or such jumps is one run, at its size after the first
# pass: a jump to a label not of .text is short in every pass, one of fixed
# size that size), a label's offset its address in the first pass (its
# block's base 0 then), and the blocks' tables (oa-lay-setup).
[*] -> [*]
word oa-lay-ents
    oa-lents 0 OaBuf.n!
    oa-items OaBuf.a@ dup oa-items OaBuf.n@ + 0
    let it:OaItem ie run in
        while it ie < do
            it.kind@ 0xff band
            dup 1 == if it.b@ run+! end
            dup 5 == if it.a@ run+! end
            dup 2 == if
                it oa-lay-jump? if
                    run if 1 run oa-lent 0 run! end
                    it.c@
                    dup 0xff band if 6 else 5 end 8 shl
                    swap 8 shr 0xff band 16 shl bor
                    it.a@ 32 shl bor 2 bor
                    it.b@ oa-lent
                else
                    it.c@ 8 shr 0xff band run+!
                end
            end
            dup 3 == if
                run if 1 run oa-lent 0 run! end
                it.a@ dup 32 shl 3 bor swap oa-sym@ OaSym.val@ oa-lent
            end
            dup 4 == if
                run if 1 run oa-lent 0 run! end
                4 it.a@ oa-lent
            end
            dup 6 == if
                run if 1 run oa-lent 0 run! end
                5 it.a@ oa-lent
            end
            drop
            OaItem.size it+!
        end
        run if 1 run oa-lent end
    end
    # a jump's label by its entry's number (oa-llab: the number by id)
    oa-syms OaBuf.n@ OaSym.size / 8 *
    oa-llab 0 OaBuf.n!
    oa-llab swap oa-room
    oa-lents OaBuf.a@ as OaLent dup oa-lents OaBuf.n@ +
    let e0:OaLent ee in
        e0
        while dup ee < do
            dup OaLent.head@ dup 0xff band 3 == if
                32 shr 8 * oa-llab OaBuf.a@ + over e0 - OaLent.size / !
            else
                drop
            end
            OaLent.size +
        end
        drop
        e0
        while dup ee < do
            dup OaLent.head@ dup 0xff band 2 == if
                dup 0xffffffff band swap 32 shr 8 * oa-llab OaBuf.a@ + @ 32 shl bor over swap OaLent.head!
            else
                drop
            end
            OaLent.size +
        end
        drop
    end
    oa-lay-setup
end

# The tables of oa-lay-pass, after its 32 cells (oa-lpar, OaLay). All 0 at first: the first pass's labels are
# at their offsets.
[*] -> [*]
word oa-lay-setup
    oa-lents OaBuf.n@ OaLent.size /
    dup 127 + 7 shr 0
    let ne nb nj in
        ne for k in oa-lents OaBuf.a@ as OaLent k OaLent.[] OaLent.head@ 0xff band 2 == nj+! end
        nb 2 + 10 * 32 + ne + 8 * nj OaLayJump.size * +
        halloc dup 0 == if "out of memory" l2s-die end
        # (deps and the jumps are written before they are read)
        dup nb 2 + 10 * 32 + 8 * 0 memset_bytes
        oa-lpar over !
        let p:OaLay in
            oa-lents OaBuf.a@ p.ents!
            oa-lents OaBuf.a@ oa-lents OaBuf.n@ + p.end!
            nb p.nblk!
            oa-taddr @ p.taddr!
            p OaLay.size +
            # (the blocks' tables after the cells: base to deps)
            OaLay.base.offset
            while dup OaLay.deps.offset < do
                p over + 2 pick !
                swap nb 2 + 8 * + swap
                8 +
            end
            drop
            dup p.jfrom! nb 2 + 8 * +
            dup p.deps! ne 8 * + p.jumps!
            0 nj!
            # the aligns and labels of each block
            p.ents@
            0
            while dup ne < do
                over OaLent.head@ 0xff band
                dup 4 == if
                    p.align@ 2 pick 7 shr 8 * +
                    dup @ 4 pick OaLent.val@ 1 - max !
                end
                dup 5 == if
                    p.align@ 2 pick 7 shr 8 * +
                    dup @ 31 max !
                end
                3 == if p.labs@ over 7 shr 8 * + 1 ! end
                swap OaLent.size + swap 1 +
            end
            2drop
            # the blocks each block's jumps read
            0 0
            let blk nd in
                while blk nb < do
                    p.from@ blk 8 * + nd ! p.jfrom@ blk 8 * + nj !
                    blk 7 shl
                    dup 128 + ne min
                    let k ke in
                        while k ke < do
                            p.ents@ k OaLent.[] OaLent.head@
                            dup 0xff band 2 == if
                                32 shr
                                let li in
                                    p.jumps@ nj OaLayJump.[] dup p.ents@ k OaLent.[] OaLayJump.ent! li OaLayJump.to!
                                    1 nj+!
                                    li 7 shr
                                    dup blk == li k < and if
                                        drop
                                    else
                                        dup 2 * swap blk >= +
                                        let dep in
                                            p.from@ blk 8 * + @
                                            0
                                            let q have in
                                                while q nd < have not and do
                                                    p.deps@ q 8 * + @ dep == have!
                                                    1 q+!
                                                end
                                                have not if
                                                    p.deps@ nd 8 * + dep !
                                                    1 nd+!
                                                end
                                            end
                                        end
                                    end
                                end
                            else
                                drop
                            end
                            1 k+!
                        end
                    end
                    1 blk+!
                end
                p.from@ nb 8 * + nd ! p.jfrom@ nb 8 * + nj !
            end
        end
    end
end

# After a pass: its bases and offsets' changes are the last pass's.
[*] -> [*]
word oa-lay-turn
    oa-lpar @
    let p:OaLay in
        p.prev@
        p.last@ p.prev!
        p.base@ p.last!
        p.base!
        p.lchg@
        p.chg@ p.lchg!
        p.chg!
    end
end

# The passes' labels' addresses and jumps' sizes put back in the symbols
# and the items, and oa-lay-pass's tables freed.
[*] -> [*]
word oa-lay-back
    oa-lpar @
    let p:OaLay in
        p.end@ p.ents@ - OaLent.size /
        0
        let ne k in
            while k ne < do
                p.ents@ k OaLent.[]
                dup OaLent.head@ 0xff band 3 == if
                    p.last@ k 7 shr 8 * + @ over OaLent.val@ +
                    swap OaLent.head@ 32 shr oa-sym@ swap OaSym.val!
                else
                    drop
                end
                1 k+!
            end
        end
        p hfree
    end
    oa-items OaBuf.a@ as OaItem dup oa-items OaBuf.n@ + oa-lents OaBuf.a@ as OaLent
    let it:OaItem ie en:OaLent in
        while it ie < do
            it oa-lay-jump? if
                while en.head@ 0xff band 2 != do OaLent.size en+! end
                it.c@
                dup 0xff band swap 0x30000 band bor en.head@ 16 shr 0xff band 8 shl bor
                it.c!
                OaLent.size en+!
            end
            OaItem.size it+!
        end
    end
end

# A pass over the entries (tables: oa-lay-setup's), as NASM's: a jump
# reads a label behind from this pass, one ahead from the last. A label's
# address is its block's base in that pass plus its offset. From the
# fourth pass a block reached moved by d from the last, d a multiple of its
# largest align (its offsets stay), whose jumps read only labels moved by
# d too in the passes they read (their blocks' bases moved so, their
# offsets the same), sizes its jumps as the last pass did and is passed
# over: a jump grown across a large align moves all .text after it, so
# most of a large program is. So is one whose labels moved otherwise when
# each of its jumps, at its offset from the last pass, keeps its size.
# Whether a label's address or a jump's size
# changed.
[* | tables:any] -> [* | changed:any]
:asm oa-lay-pass {
    push rbx
    push rbp
    push r14
    push r15
    mov rbp, [r12]
    mov rax, [rbp + 120]
    xor r15d, r15d
    xor ebx, ebx
.blk:
    cmp rbx, [rbp + 16]
    jae .done
    mov rcx, [rbp + 24]
    mov rdx, [rbp + 32]
    mov r14, rax
    sub r14, [rdx + rbx*8]
    mov [rcx + rbx*8], rax
    cmp qword [rbp + 104], 4
    jl .process
    mov rsi, [rbp + 72]
    test r14, [rsi + rbx*8]
    jnz .process
    mov rsi, [rbp + 88]
    mov rdi, [rsi + rbx*8 + 8]
    mov rsi, [rsi + rbx*8]
.dep:
    cmp rsi, rdi
    jae .skip
    mov r8, [rbp + 96]
    mov r8, [r8 + rsi*8]
    mov r9, r8
    shr r9, 1
    test r8d, 1
    jnz .dep_last
    mov r10, [rcx + r9*8]
    sub r10, [rdx + r9*8]
    cmp r10, r14
    jne .jumps
    mov r10, [rbp + 48]
    cmp qword [r10 + r9*8], 0
    jne .jumps
    inc rsi
    jmp .dep
.dep_last:
    mov r10, [rdx + r9*8]
    mov r11, [rbp + 40]
    sub r10, [r11 + r9*8]
    cmp r10, r14
    jne .jumps
    mov r10, [rbp + 56]
    cmp qword [r10 + r9*8], 0
    jne .jumps
    inc rsi
    jmp .dep
.jumps:
    mov rsi, [rbp + 136]
    mov rdi, [rsi + rbx*8 + 8]
    mov rsi, [rsi + rbx*8]
    shl rdi, 4
    shl rsi, 4
    add rdi, [rbp + 112]
    add rsi, [rbp + 112]
.sized_as:
    cmp rsi, rdi
    jae .skip
    mov r8, [rsi]
    mov r9d, [rsi + 8]
    mov r10, r9
    shl r10, 4
    add r10, [rbp]
    shr r9, 7
    cmp r10, r8
    mov r10, [r10 + 8]
    jb .as_behind
    add r10, [rdx + r9*8]
    jmp .as_read
.as_behind:
    add r10, [rcx + r9*8]
.as_read:
    add r10, [r8 + 8]
    sub r10, rax
    mov r9d, [rsi + 12]
    sub r10, r9
    add r10, 126
    add rsi, 16
    movzx r9d, byte [r8 + 2]
    cmp r10, 255
    ja .as_long
    cmp r9d, 2
    je .sized_as
    jmp .process
.as_long:
    cmp r9b, [r8 + 1]
    je .sized_as
    jmp .process
.skip:
    mov r10, [rbp + 48]
    mov qword [r10 + rbx*8], 0
    test r14, r14
    jz .skip_same
    mov r10, [rbp + 80]
    or r15, [r10 + rbx*8]
.skip_same:
    mov r10, [rbp + 64]
    add rax, [r10 + rbx*8]
    inc rbx
    jmp .blk
.process:
    mov rsi, rbx
    shl rsi, 11
    add rsi, [rbp]
    lea rdi, [rsi + 2048]
    cmp rdi, [rbp + 8]
    jbe .limit
    mov rdi, [rbp + 8]
.limit:
    mov r9, [rbp + 48]
    mov qword [r9 + rbx*8], 0
    mov r11, [rbp + 136]
    mov r11, [r11 + rbx*8]
    shl r11, 4
    add r11, [rbp + 112]
.ent:
    cmp rsi, rdi
    jae .ent_done
    mov r8, [rsi]
    cmp r8b, 1
    jne .not_run
    add rax, [rsi + 8]
    add rsi, 16
    jmp .ent
.not_run:
    cmp r8b, 3
    jne .not_label
    mov r9, rax
    sub r9, [rcx + rbx*8]
    mov r10, [rsi + 8]
    cmp r9, r10
    je .off_same
    mov [rsi + 8], r9
    mov r9, [rbp + 48]
    mov qword [r9 + rbx*8], 1
.off_same:
    add r10, [rdx + rbx*8]
    cmp r10, rax
    je .label_same
    mov r15d, 1
.label_same:
    add rsi, 16
    jmp .ent
.not_label:
    cmp r8b, 4
    jne .not_align
    mov r9, [rsi + 8]
    lea rax, [rax + r9 - 1]
    neg r9
    and rax, r9
    add rsi, 16
    jmp .ent
.not_align:
    cmp r8b, 5
    jne .jump
    mov r9d, eax
    and r9d, 31
    add r9, [rsi + 8]
    add rsi, 16
    cmp r9, 32
    jb .ent
    add rax, 31
    and rax, -32
    jmp .ent
.jump:
    mov r9, rax
    sub r9, [rcx + rbx*8]
    mov [r11 + 12], r9d
    add r11, 16
    mov r9, r8
    shr r9, 32
    mov r10, r9
    shl r10, 4
    add r10, [rbp]
    shr r9, 7
    cmp r10, rsi
    mov r10, [r10 + 8]
    jb .behind
    add r10, [rdx + r9*8]
    jmp .read
.behind:
    add r10, [rcx + r9*8]
.read:
    add r10, [rsi + 8]
    sub r10, rax
    add r10, 126
    mov r9d, 2
    cmp r10, 255
    jbe .sized
    mov r9, r8
    shr r9, 8
    and r9d, 0xff
.sized:
    movzx r10d, byte [rsi + 2]
    cmp r10d, r9d
    je .jump_same
    mov [rsi + 2], r9b
    mov r15d, 1
.jump_same:
    add rax, r9
    add rsi, 16
    jmp .ent
.ent_done:
    mov r9, rax
    sub r9, [rcx + rbx*8]
    mov r10, [rbp + 64]
    mov [r10 + rbx*8], r9
    inc rbx
    jmp .blk
.done:
    mov [rbp + 128], rax
    mov [r12], r15
    pop r15
    pop r14
    pop rbp
    pop rbx
}
;

# The jumps of .text sized as NASM's passes size them: in the first, in
# source order, a jump to a label not seen yet short and an instruction
# whose [rel LABEL] names a label read later one byte longer; in each later
# one a label behind from this pass, one ahead from the pass before, until
# nothing changes (oa-tend: where .text ends).  In an object, a jump to a
# label not in .text is long (a relocation).  A change travels only so far
# down the code in a pass, so a large program takes many (l2s's own
# assembly some 220): l2s goes on, as NASM does, up to 20000.
[*] -> [*]
word oa-layout
    oa-items OaBuf.a@ as OaItem dup oa-items OaBuf.n@ +
    let it:OaItem ie in
        while it ie < do
            it.kind@ 0xff band
            dup 1 == if
                0
                it.c@ dup 0xffffffff band oa-tfx OaBuf.a@ + as OaFix swap 32 shr over +
                let f:OaFix fe in
                    while f fe < do
                        f.info@ 16 shr 1 band f.sym@ 0 >= and if
                            f.sym@ oa-sym@
                            dup OaSym.flags@ 1 band if
                                OaSym.seq@ f.info@ 32 shr > if 1 + end
                            else
                                drop
                            end
                        end
                        OaFix.size f+!
                    end
                end
                8 shl 1 bor it.kind!
            end
            dup 3 == if it.a@ oa-sym@ -1 OaSym.val! end
            dup 6 == if
                # (the bytes before the jump, and it in its short form)
                it OaItem.size +
                let nx:OaItem in
                    0
                    nx ie < if nx.kind@ 1 == if drop nx.b@ OaItem.size nx+! end end
                    nx ie < and-if nx.kind@ 0xff band 2 == end if 2 + else drop 0 end
                    dup 24 > if drop 0 end
                    it.a!
                end
            end
            dup 2 == if
                it.a@ oa-sym@ it.c@
                let e:OaSym c in
                    oa-obj @ oa-inmem @ or e.sect@ 1 != and e.flags@ 1 band 0 == or if
                        c 0xff band 0x10000 bor c 0xff band if 6 else 5 end 8 shl bor c!
                    else
                        e.flags@ 1 band if c 0x20000 bor c! end
                    end
                    oa-obj @ not e.flags@ 1 band 0 == and if c 0xff band 2 8 shl bor c! end
                    c it.c!
                end
            end
            drop
            OaItem.size it+!
        end
    end
    # the first pass, over the items
    oa-items OaBuf.a@ as OaItem dup oa-items OaBuf.n@ + oa-taddr @
    let it:OaItem ie addr in
        while it ie < do
            it.kind@
            let c0 in
                c0 0xff band
                dup 1 == if addr it.b@ + c0 8 shr + addr! end
                dup 3 == if it.a@ oa-sym@ addr OaSym.val! end
                dup 2 == if
                    it.c@
                    let c in
                        c 8 shr 0xff band
                        c 0x20000 band if
                            drop 2
                            it.a@ oa-sym@
                            let e:OaSym in
                                e.sect@ 1 == e.val@ 0 >= and if
                                    e.val@ it.b@ + addr 2 + - oa-fits8 not if
                                        drop c 0xff band if 6 else 5 end
                                    end
                                end
                            end
                            dup c 8 shr 0xff band != if
                                dup 8 shl c 0xff band bor c 0x30000 band bor it.c!
                            end
                        end
                        addr+!
                    end
                end
                dup 4 == if addr it.a@ 1 - + it.a@ neg band addr! end
                dup 5 == if it.a@ addr+! end
                dup 6 == if addr it.a@ oa-jump-place addr! end
                drop
            end
            OaItem.size it+!
        end
    end
    # the later passes, over the entries (oa-lay-ents) until one changes nothing
    oa-lay-ents
    2
    let pass in
        begin
            pass 20000 >= if oa-lpar @ hfree "the layout does not settle" oa-fail ret end
            oa-lpar @ pass OaLay.pass!
            oa-lpar @ oa-lay-pass oa-lay-turn
            not if oa-tend oa-lpar @ OaLay.tend@ ! oa-npass pass ! oa-lay-back ret end
            1 pass+!
        again
    end
end

# A label's address (in an object its offset in its section;
# -1: not a label).
[* | id:int] -> [* | addr:int]
word oa-addr
    oa-sym@ dup OaSym.flags@ 1 band 0 == if drop -1 ret end
    dup OaSym.val@ swap OaSym.sect@
    dup 1 == if drop ret end
    dup 4 == if drop ret end
    dup 9 == if drop oa-obj @ not if oa-raddr @ + end ret end
    dup 5 >= if drop ret end
    oa-obj @ if drop ret end
    2 == if oa-daddr @ + else oa-baddr @ + end
end

# The reason in three parts.
[*, a:ptr, n:int, a2:ptr, n2:int, a3:ptr | n3:int] -> [*]
word oa-fail3
    ct-tb-n @
    let a n a2 n2 a3 n3 s in
        a n tb-append a2 n2 tb-append a3 n3 tb-append
        ct-tb s + ct-tb-n @ s - oa-fail
        ct-tb-n s !
    end
end

# The label is not known.
[* | id:int] -> [*]
word oa-unknown "unknown label " rot oa-name oa-fail2 end

# A relocation in the section written.
[*, off:int, type:int, sym:int | addend:int] -> [*]
word oa-reloc
    let o t s a in
        s oa-sym@ dup OaSym.flags@ 16 bor OaSym.flags!
        oa-rvar @ OaRel.size oa-room
        oa-rvar @ OaBuf.a@ oa-rvar @ OaBuf.n@ +
        let r:OaRel in o r.off! t r.type! s r.sym! a r.add! end
        oa-rvar @ dup OaBuf.n@ OaRel.size + OaBuf.n!
    end
end

# The fixup f, its field off bytes into the section written,
# filled; in an object, a relocation made (but for a pc-relative field and a
# label of .text).
[*, f:OaFix | off:int] -> [*]
word oa-patch
    let f:OaFix off in
        f.info@
        let info in
            info 0xff band info 8 shr 0xff band info 16 shr 0xff band info 24 shr 0xff band
            info 32 shr f.sym@ f.add@ oa-pbase @ off + oa-paddr @ off +
            let k z fl d aux s a m p in
                k 4 == if
                    s oa-addr aux oa-addr
                    let va vb in
                        va 0 < if s oa-unknown ret end
                        vb 0 < if aux oa-unknown ret end
                        oa-obj @ if
                            s oa-sym@ OaSym.sect@ aux oa-sym@ OaSym.sect@ != if
                                s oa-name " - " aux oa-name oa-fail3
                                "needs two labels of one section" oa-why @ 0 == if oa-fail else 2drop end
                                ret
                            end
                        end
                        m a va + vb - z oa-store
                    end
                    ret
                end
                # (no label: a number; relative, a jump to that address)
                s 0 < if
                    k 2 == if m a p d + - z oa-store else m a z oa-store end
                    ret
                end
                s oa-addr s oa-sym@ OaSym.flags@
                let sv sf in
                    oa-obj @ not if
                        # (an undefined weak extern is 0, as a linker
                        # makes it: meta.sl's l2_source_catalog in eval)
                        k 3 == sv 0 < and sf 0x100 band 0 == and if s oa-unknown ret end
                        sv 0 < if 0 sv! end
                        k 2 == if
                            sv a + p d + -
                            z 1 == s 0 >= and sf 1 band and if
                                dup oa-fits8 not if drop "a loop or jrcxz out of range" oa-fail ret end
                            end
                            oa-inmem @ z 4 == and if
                                dup oa-fits32 not if drop "label " s oa-name oa-fail2 ret end
                            end
                            m swap z oa-store ret
                        end
                        m sv a + z oa-store ret
                    end
                    # (an object)
                    k 2 == if
                        sf 1 band s oa-sym@ OaSym.sect@ 1 == and if
                            sv a + p d + -
                            z 1 == if dup oa-fits8 not if drop "a loop or jrcxz out of range" oa-fail ret end end
                            m swap z oa-store ret
                        end
                    end
                    sf 5 band 0 == if s oa-unknown ret end
                    k 2 == if
                        z 4 != if "a label in a short branch" oa-fail ret end
                        p fl 2 band fl 4 band sf 4 band and or if 4 else 2 end s a d - oa-reloc ret
                    end
                    k 3 == if
                        z 4 != z 8 != and if "a label in a datum of other than 4 or 8 bytes" oa-fail ret end
                        p z 8 == if 1 else 10 end s a oa-reloc ret
                    end
                    z 4 != z 8 != and if "a label in a field of other than 4 or 8 bytes" oa-fail ret end
                    p z 8 == if 1 elif fl 8 band if 10 else 11 end s a oa-reloc
                end
            end
        end
    end
end

# A jump item's bytes at m (o bytes into .text).
[*, m:ptr, it:OaItem | o:int] -> [*]
word oa-jump-out
    let m it:OaItem o in
        it.c@ it.a@ it.b@
        let jc s disp in
            jc 8 shr 0xff band jc 0xff band 1 - oa-taddr @ o + s oa-addr s oa-sym@
            let size cc p sv e:OaSym in
                oa-obj @ if e.sect@ 1 == sv 0 >= and else sv 0 >= end
                let known in
                    size 2 == if
                        known if sv disp + p 2 + - else 0 end
                        dup oa-fits8 not if drop "a jump changed size" oa-fail ret end
                        m cc 0 < if 0xeb else 0x70 cc + end u8!
                        m 1 + swap u8!
                        ret
                    end
                    size 5 == if
                        m 0xe9 u8! 1
                    else
                        m 0x0f u8! m 1 + 0x80 cc + u8! 2
                    end
                    let fo in
                        known if
                            sv disp + p size + -
                            oa-inmem @ if dup oa-fits32 not if drop "label " s oa-name oa-fail2 ret end end
                            m fo + swap 4 oa-store ret
                        end
                        oa-obj @ not if ret end
                        e.flags@ 5 band 0 == if s oa-unknown ret end
                        p fo + cc 0 < e.flags@ 4 band or if 4 else 2 end s disp 4 - oa-reloc
                    end
                end
            end
        end
    end
end

# .text's bytes written at base (in memory; oa-taddr its address):
# jumps encoded, alignments padded, fixups filled.
[* | base:ptr] -> [*]
word oa-emit-text
    let base in
        oa-pbase base ! oa-paddr oa-taddr @ ! oa-rvar oa-rt !
        oa-items OaBuf.a@ as OaItem dup oa-items OaBuf.n@ + 0
        let it:OaItem ie o in
            while it ie < do
                it.kind@ 0xff band
                dup 1 == if
                    base o + oa-tb OaBuf.a@ it.a@ + it.b@ memcpy 2drop
                    it.c@ dup 0xffffffff band oa-tfx OaBuf.a@ + as OaFix swap 32 shr over +
                    let f:OaFix fe in
                        while f fe < do
                            f dup OaFix.pos@ o + it.a@ - oa-patch
                            OaFix.size f+!
                        end
                    end
                    it.b@ o+!
                end
                dup 2 == if
                    base o + it o oa-jump-out
                    it.c@ 8 shr 0xff band o+!
                end
                dup 4 == if
                    o oa-taddr @ + dup it.a@ 1 - + it.a@ neg band swap -
                    it.b@ 1 == if
                        base o + over oa-nops-at
                    else
                        base o + over it.b@ 0xff band memset_bytes
                    end
                    o+!
                end
                dup 5 == if it.a@ o+! end
                dup 6 == if
                    o oa-taddr @ + dup it.a@ oa-jump-place swap -
                    base o + over oa-nops-at
                    o+!
                end
                drop
                oa-why @ if ret end
                OaItem.size it+!
            end
        end
    end
end

# .data's bytes written at base (oa-daddr its address), fixups filled.
[* | base:ptr] -> [*]
word oa-emit-data
    let base in
        oa-pbase base ! oa-paddr oa-daddr @ ! oa-rvar oa-rd !
        base oa-db OaBuf.a@ oa-db OaBuf.n@ memcpy 2drop
        oa-dfx OaBuf.a@ as OaFix dup oa-dfx OaBuf.n@ +
        let f:OaFix fe in
            while f fe < do
                f dup OaFix.pos@ oa-patch
                oa-why @ if ret end
                OaFix.size f+!
            end
        end
    end
end

# .debug_frame's fixups filled (in its bytes, at 0).
[*] -> [*]
word oa-emit-debug
    oa-pbase oa-gb OaBuf.a@ ! oa-paddr 0 ! oa-rvar oa-rg !
    oa-gfx OaBuf.a@ as OaFix dup oa-gfx OaBuf.n@ +
    let f:OaFix fe in
        while f fe < do
            f dup OaFix.pos@ oa-patch
            oa-why @ if ret end
            OaFix.size f+!
        end
    end
end

# Every global a label or an extern.
[*] -> [*]
word oa-check-globals
    oa-syms OaBuf.a@ as OaSym dup oa-syms OaBuf.n@ +
    let e:OaSym ee in
        while e ee < do
            e.flags@ dup 2 band swap 5 band 0 == and if
                "global " e.name@ oa-names OaBuf.a@ + e.len@ " is not defined" oa-fail3 ret
            end
            OaSym.size e+!
        end
    end
end

# An instruction's label that is not one (an extern: the program
# needs the linker).
[* | id:int] -> [*]
word oa-check-sym
    dup 0 < if drop ret end
    dup oa-sym@ OaSym.flags@
    dup 1 band if 2drop ret end
    4 band if drop "extern functions" oa-fail ret end
    oa-unknown
end

# The labels the instructions name all labels (the last check).
[*] -> [*]
word oa-check-operands
    oa-items OaBuf.a@ as OaItem dup oa-items OaBuf.n@ +
    let it:OaItem ie in
        while it ie < do
            it.kind@ 0xff band
            dup 1 == if
                it.c@ dup 0xffffffff band oa-tfx OaBuf.a@ + as OaFix swap 32 shr over +
                let f:OaFix fe in
                    while f fe < do
                        f.info@ 0xff band 3 < if f.sym@ oa-check-sym end
                        OaFix.size f+!
                    end
                end
            end
            2 == if it.a@ oa-check-sym end
            oa-why @ if ret end
            OaItem.size it+!
        end
    end
end

# ---- Sorting symbols, writing ELF

# Two symbols' order (-1, 0, 1): by address and name (oa-sortm
# 0), by section, offset and name (1), by name (2).
[*, int | y:int] -> [* | c:any]
word oa-cmp
    let x y in
        oa-sortm @ 0 == if
            x oa-addr y oa-addr 2dup != if < if -1 else 1 end ret end 2drop
        end
        oa-sortm @ 1 == if
            x oa-sym@ OaSym.sect@ y oa-sym@ OaSym.sect@ 2dup != if < if -1 else 1 end ret end 2drop
            x oa-sym@ OaSym.val@ y oa-sym@ OaSym.val@ 2dup != if < if -1 else 1 end ret end 2drop
        end
        x oa-name y oa-name
        let xa xn ya yn in
            xa ya xn yn min oa-memcmp
            dup if ret end
            drop
            xn yn < if -1 ret end
            xn yn > if 1 else 0 end
        end
    end
end

# The n symbols at oa-ids sorted (a merge sort, oa-tmp its room).
[* | n:int] -> [*]
word oa-sort
    let n in
        oa-tmp n 8 * oa-room
        1
        let w in
            while w n < do
                0
                let lo in
                    while lo n < do
                        lo w + n min lo w 2 * + n min
                        let mid hi in
                            lo mid lo
                            let i j k in
                                while k hi < do
                                    j hi >= or-if
                                        i mid < and-if
                                            oa-ids OaBuf.a@ i 8 * + @ oa-ids OaBuf.a@ j 8 * + @ oa-cmp 0 <=
                                        end
                                    end
                                    if
                                        oa-tmp OaBuf.a@ k 8 * + oa-ids OaBuf.a@ i 8 * + @ ! 1 i+!
                                    else
                                        oa-tmp OaBuf.a@ k 8 * + oa-ids OaBuf.a@ j 8 * + @ ! 1 j+!
                                    end
                                    1 k+!
                                end
                            end
                        end
                        w 2 * lo+!
                    end
                end
                oa-ids OaBuf.a@ oa-tmp OaBuf.a@ n 8 * memcpy 2drop
                w 2 * w!
            end
        end
    end
end

# The symbols that pass the test (a word: id -- flag) at
# oa-ids, in the order of their ids.
[* | test:ptr] -> [* | n:int]
word oa-collect
    let t in
        oa-ids 0 OaBuf.n!
        oa-syms OaBuf.n@ OaSym.size /
        0
        let n id in
            while id n < do
                id t call if
                    oa-ids 8 oa-room
                    oa-ids OaBuf.a@ oa-ids OaBuf.n@ + id !
                    oa-ids dup OaBuf.n@ 8 + OaBuf.n!
                end
                1 id+!
            end
        end
        oa-ids OaBuf.n@ 8 /
    end
end

# The name of a code block's label inside a word (L_ and a number in it:
# L_ir3_7, L_if_end_4; syscall_ or qcall_ and a number: qcall_5_done) or of
# a check's (L2DK, L2DS, L2RC or L2RS and a number).
[*, addr:ptr | n:int] -> [* | bool]
word oa-block-label?
    let a n in
        n 3 < if 0 ret end
        a u8@ 'L' == if
            a 1 + u8@ '_' == if
                n 2 - for a n + r@ - u8@ is_digit? if 1 ret end end
                0 ret
            end
            n 5 < if 0 ret end
            a 4 "L2DK" s= a 4 "L2DS" s= or a 4 "L2RC" s= or a 4 "L2RS" s= or a 4 + u8@ is_digit? and
            ret
        end
        n 7 < if 0 ret end
        a 6 "qcall_" s= if a 6 + u8@ is_digit? ret end
        n 9 < if 0 ret end
        a 8 "syscall_" s= and-if a 8 + u8@ is_digit? end
    end
end

# A label for the symbol table: without a dot in its name, and without
# --debug no block's, unless global (they are most of a program's labels,
# and a debugger or a profiler names the code by its words; nm-drop is
# nasm's).
[* | id:int] -> [* | bool]
word oa-plain-label?
    dup oa-sym@ OaSym.flags@
    dup 1 band 0 == if 2drop 0 ret end
    swap oa-name 2dup '.' oa-chr 0 >= if 2drop drop 0 ret end
    rot 2 band opt-debug @ or if 2drop 1 ret end
    oa-block-label? not
end

# Such a label, not global.
[* | id:int] -> [* | bool]
word oa-local-label?
    dup oa-plain-label? over oa-sym@ OaSym.flags@ 2 band 0 == and swap oa-sym@ OaSym.sect@ 5 < and
end

# A global label.
[* | id:int] -> [* | bool]
word oa-global-label?
    oa-sym@ OaSym.flags@ 3 band 3 ==
end

# An extern not defined that a relocation names (or global).
[* | id:int] -> [* | bool]
word oa-used-extern?
    oa-sym@ OaSym.flags@ dup 4 band swap dup 1 band 0 == swap 18 band 0 != and and
end

# n bytes of the value at the end of the image.
[*, v:any | n:int] -> [*]
word oa-le
    let v n in
        oa-img n oa-room
        oa-img OaBuf.a@ oa-img OaBuf.n@ + v n oa-store
        oa-img dup OaBuf.n@ n + OaBuf.n!
    end
end

# The same in another buffer.
[*, var:OaBuf, v:int | n:int] -> [*]
word oa-le-in
    let b:OaBuf v n in
        b n oa-room
        b.a@ b.n@ + v n oa-store
        n b.n+!
    end
end

# A symbol in oa-symtab (its name in
# oa-strtab).
[*, name-a:ptr, name-n:int, info:int, shndx:int | value:int] -> [*]
word oa-put-sym
    let a n info sh v in
        n if oa-strtab OaBuf.n@ else 0 end
        n if oa-strtab a n oa-put oa-strtab 0 1 oa-le-in end
        oa-symtab swap 4 oa-le-in
        oa-symtab info 1 oa-le-in oa-symtab 0 1 oa-le-in
        oa-symtab sh 2 oa-le-in oa-symtab v 8 oa-le-in oa-symtab 0 8 oa-le-in
    end
end

# The image padded to a multiple of n bytes.
[* | n:int] -> [*]
word oa-pad
    let n in
        while oa-img OaBuf.n@ n % 0 != do 0 1 oa-le end
    end
end

# A section header.
[*, name:int, type:int, flags:int, addr:any, off:int, size:int, link:int, info:int, align:int | entsize:int] -> [*]
word oa-shdr
    let nm ty fl ad of sz ln inf al es in
        nm 4 oa-le ty 4 oa-le fl 8 oa-le ad 8 oa-le of 8 oa-le
        sz 8 oa-le ln 4 oa-le inf 4 oa-le al 8 oa-le es 8 oa-le
    end
end

# The ELF header's first 16 bytes and type at the image's start.
[*] -> [*]
word oa-elf-ident
    0x464c457f 4 oa-le 2 1 oa-le 1 1 oa-le 1 1 oa-le 0 1 oa-le 0 1 oa-le 0 7 oa-le
end

# .rodata's bytes written at its address (base the address 0's place).
[* | base:ptr] -> [*]
word oa-put-rodata
    oa-raddr @ + oa-gb OaBuf.a@ 4 oa-gstart + 4 oa-glen
    dup if memcpy 2drop else 2drop drop end
end

# .rodata's address, after the code, and the end of the two.
[*] -> [*]
word oa-place-rodata
    oa-tend @ 4 oa-glen if 15 + -16 band end
    oa-raddr over !
    4 oa-glen + oa-rend swap !
end

# ---- The build id
#
# A --debug program's note of what it is made of (NT_GNU_BUILD_ID, 16
# bytes): a debugger tells by it whether a core file is this program's.

const BUILD_NOTE 32         # the note's size

# The note written at at, a place in the image, which is else complete: the
# id is computed from all its bytes (the id's own as 0).
[*, image:ptr, n:int | at:ptr] -> [*]
word build-id!
    let p n at in
        at 4 u32! at 4 + 16 u32! at 8 + 3 u32! at 12 + 0x554e47 u32!
        at 16 + 0 ! at 24 + 0 !
        n 0x9e3779b97f4a7c15 p p n -8 band +
        let h k q e in
            while q e < do
                h q @ bxor 0xff51afd7ed558ccd * dup 32 shr bxor h!
                k h + 0xc4ceb9fe1a85ec53 * dup 29 shr bxor k!
                8 q+!
            end
            while q p n + < do
                h q u8@ bxor 0xff51afd7ed558ccd * dup 32 shr bxor h!
                k h + 0xc4ceb9fe1a85ec53 * dup 29 shr bxor k!
                1 q+!
            end
            at 16 + h ! at 24 + k !
        end
    end
end

# The static executable in oa-img; .text and .data are laid out at oa-taddr
# and oa-daddr.
[* | strip:any] -> [*]
word oa-write-exe
    let strip in
        0 0 "_start" 0 oa-sym-look
        dup 0 < if drop "no _start" oa-fail ret end
        dup oa-sym@ OaSym.flags@ 1 band 0 == if drop "no _start" oa-fail ret end
        oa-taddr @ 0x400000 - oa-tend @ 0x400000 - oa-doff @ oa-db OaBuf.n@
        let start toff tend doff dlen in
            # (the image: .text and .data in place, then the tables)
            oa-img doff dlen + 4096 + oa-buf
            oa-img doff dlen + oa-zeros
            oa-img OaBuf.a@ toff + oa-emit-text
            oa-why @ if ret end
            oa-img OaBuf.a@ doff + oa-emit-data
            oa-why @ if ret end
            oa-emit-debug
            oa-why @ if ret end
            oa-img OaBuf.a@ 0x400000 - oa-put-rodata
            oa-check-globals oa-why @ if ret end
            oa-check-operands oa-why @ if ret end
            oa-symtab 4096 oa-buf oa-strtab 4096 oa-buf
            oa-strtab 0 1 oa-le-in
            0
            strip not if
                oa-symtab 24 oa-zeros
                oa-sortm 0 !
                &oa-plain-label? oa-collect
                dup oa-sort
                0
                let n i in
                    while i n < do
                        oa-ids OaBuf.a@ i 8 * + @
                        dup start != if
                            dup oa-addr
                            dup oa-taddr @ >= over oa-tend @ <= and if 1 else
                                dup oa-daddr @ >= over oa-daddr @ dlen + < and if 2 else
                                    # (.rodata's header is the last)
                                    dup oa-raddr @ >= over oa-rend @ < and if 7 4 oa-grank + else 3 end
                                end
                            end
                            nip
                            let id sh in
                                id oa-name 0 sh id oa-addr oa-put-sym
                            end
                            1 +
                        else
                            drop
                        end
                        1 i+!
                    end
                end
                start oa-name 0x10 1 start oa-addr oa-put-sym
                1 +
            end
            let nlocal in
                # (the DWARF sections' names only when they are written: a
                # build without them is as before)
                strip not 4 oa-grank 0 != and
                let dbg in
                    oa-img OaBuf.n@
                    oa-img "\0.text\0.data\0.bss\0.shstrtab\0.symtab\0.strtab\0" oa-put
                    4 oa-glen if oa-img ".rodata\0" oa-put end
                    opt-debug @ if oa-img ".note.gnu.build-id\0" oa-put end
                    dbg if
                        4 for
                            4 r@ - dup oa-glen if oa-img swap oa-gname oa-put oa-img 0 1 oa-le-in else drop end
                        end
                    end
                    oa-img OaBuf.n@ over -
                    0 0
                    strip not if
                        drop drop
                        8 oa-pad oa-img OaBuf.n@ oa-img oa-symtab OaBuf.a@ oa-symtab OaBuf.n@ oa-put
                        oa-img OaBuf.n@ oa-img oa-strtab OaBuf.a@ oa-strtab OaBuf.n@ oa-put
                    end
                    dbg if
                        4 for
                            4 r@ -
                            dup oa-glen if
                                dup 0 == if 8 else 1 end oa-pad
                                dup 8 * oa-goff + oa-img OaBuf.n@ !
                                oa-img oa-gb OaBuf.a@ 2 pick oa-gstart + rot oa-glen oa-put
                            else drop end
                        end
                    end
                    8 oa-pad
                    oa-img OaBuf.n@
                end
                strip not 4 oa-grank 0 != and
                let shs shslen symo stro sho dbg in
                    0 0 0 0 0 0 0 0 0 0 oa-shdr
                    1 1 6 oa-taddr @ toff tend toff - 0 0 16 0 oa-shdr
                    7 1 3 oa-daddr @ doff dlen 0 0 8 0 oa-shdr
                    13 8 3 oa-baddr @ doff dlen + oa-bssn @ 0 0 oa-bssal @ 16 max 0 oa-shdr
                    18 3 0 0 shs shslen 0 0 1 0 oa-shdr
                    strip not if
                        28 2 0 0 symo oa-symtab OaBuf.n@ 6 nlocal 8 24 oa-shdr
                        36 3 0 0 stro oa-strtab OaBuf.n@ 0 0 1 0 oa-shdr
                    end
                    dbg if
                        44 4 oa-glen if 8 + end opt-debug @ if 19 + end
                        4 for
                            4 r@ -
                            dup oa-glen if
                                over 1 0 0 4 pick 8 * oa-goff + @ 5 pick oa-glen 0 0 8 pick 0 == if 8 else 1 end 0 oa-shdr
                                oa-gname nip 1 + +
                            else drop end
                        end
                        drop
                    end
                    4 oa-glen if
                        44 1 2 oa-raddr @ dup 0x400000 - 4 oa-glen 0 0 16 0 oa-shdr
                    end
                    opt-debug @ if
                        44 4 oa-glen if 8 + end 7 2 oa-taddr @ BUILD_NOTE - toff BUILD_NOTE - BUILD_NOTE 0 0 4 0 oa-shdr
                    end
                    # (the header and program headers, over the image's start)
                    oa-img OaBuf.n@
                    let total in
                        oa-img 0 OaBuf.n!
                        oa-elf-ident
                        2 2 oa-le 0x3e 2 oa-le 1 4 oa-le start oa-addr 8 oa-le 64 8 oa-le sho 8 oa-le
                        0 4 oa-le 64 2 oa-le 56 2 oa-le opt-debug @ if 4 else 3 end 2 oa-le 64 2 oa-le
                        strip if 5 else 7 end dbg if 4 oa-grank + end 4 oa-glen if 1 + end opt-debug @ if 1 + end 2 oa-le
                        4 2 oa-le
                        1 4 oa-le 5 4 oa-le 0 8 oa-le 0x400000 8 oa-le 0x400000 8 oa-le
                        oa-rend @ 0x400000 - 8 oa-le oa-rend @ 0x400000 - 8 oa-le 0x1000 8 oa-le
                        1 4 oa-le 6 4 oa-le doff 8 oa-le oa-daddr @ 8 oa-le oa-daddr @ 8 oa-le
                        dlen 8 oa-le oa-baddr @ oa-bssn @ + oa-daddr @ - 8 oa-le 0x1000 8 oa-le
                        0x6474e551 4 oa-le 6 4 oa-le 0 8 oa-le 0 8 oa-le 0 8 oa-le
                        0 8 oa-le 0 8 oa-le 16 8 oa-le
                        opt-debug @ if
                            4 4 oa-le 4 4 oa-le toff BUILD_NOTE - 8 oa-le oa-taddr @ BUILD_NOTE - dup 8 oa-le 8 oa-le
                            BUILD_NOTE 8 oa-le BUILD_NOTE 8 oa-le 4 8 oa-le
                            oa-img OaBuf.a@ total over toff + BUILD_NOTE - build-id!
                        end
                        oa-img total OaBuf.n!
                    end
                end
            end
        end
    end
end

# The words after a global's colon ("data weak"): weak 0x100, function
# 0x200, data or object 0x400.
[*, addr:ptr | n:int] -> [* | flags:int]
word oa-sym-flags
    0
    let a n f in
        while n 0 > do
            0
            let k in
                while k n < and-if a k + u8@ dup ' ' != swap '\t' != and end do 1 k+! end
                a k "weak" s= if f 0x100 bor f! end
                a k "function" s= if f 0x200 bor f! end
                a k "data" s= a k "object" s= or if f 0x400 bor f! end
                while k n < and-if a k + u8@ is? [' ' | '\t'] end do 1 k+! end
                k a+! n k - n!
            end
        end
        f
    end
end

# A defined global.
[* | id:int] -> [* | bool]
word oa-def-global? oa-global-label? end

# A global symbol's binding (weak with :weak) and type (a function's with
# :function, an object's with :data).
[* | id:int] -> [* | info:int]
word oa-bind
    oa-sym@ OaSym.flags@
    dup 0x100 band if 0x20 else 0x10 end
    over 0x200 band if 2 bor end
    swap 0x400 band if 1 bor end
end

# The relocatable object in oa-img.
[*] -> [*]
word oa-write-obj
    oa-symtab 4096 oa-buf oa-strtab 4096 oa-buf
    oa-strtab 0 1 oa-le-in
    oa-symtab 24 oa-zeros
    0 0 3 1 0 oa-put-sym 0 0 3 2 0 oa-put-sym 0 0 3 3 0 oa-put-sym
    # (the DWARF sections there are come after the others, from section
    # 10, each followed by its relocations: their symbols after the first
    # three)
    5 for
        5 r@ - dup oa-glen if 0 0 3 3 pick oa-grank 2 * 10 + 0 oa-put-sym end drop
    end
    oa-sortm 1 !
    &oa-local-label? oa-collect dup oa-sort
    0
    let n i in
        while i n < do
            oa-ids OaBuf.a@ i 8 * + @
            dup oa-name 0 3 pick oa-sym@ OaSym.sect@ 4 pick oa-sym@ OaSym.val@ oa-put-sym drop
            1 i+!
        end
    end
    oa-symtab OaBuf.n@ ElfSym.size /
    let first in
        oa-sortm 2 !
        &oa-def-global? oa-collect dup oa-sort
        0
        let n i in
            while i n < do
                oa-ids OaBuf.a@ i 8 * + @
                dup oa-sym@ oa-symtab OaBuf.n@ ElfSym.size / OaSym.seq!
                dup oa-name 2 pick oa-bind 3 pick oa-sym@ OaSym.sect@ 4 pick oa-sym@ OaSym.val@ oa-put-sym drop
                1 i+!
            end
        end
        &oa-used-extern? oa-collect dup oa-sort
        0
        let n i in
            while i n < do
                oa-ids OaBuf.a@ i 8 * + @
                dup oa-sym@ oa-symtab OaBuf.n@ ElfSym.size / OaSym.seq!
                dup oa-name rot oa-bind 0 0 oa-put-sym
                1 i+!
            end
        end
        # (the relocations: a label's by its section's symbol)
        oa-ids 0 OaBuf.n! oa-tmp 0 OaBuf.n!
        oa-rt OaBuf.a@ oa-rt OaBuf.n@ oa-ids 0 -1 oa-relas
        oa-rd OaBuf.a@ oa-rd OaBuf.n@ oa-tmp 0 -1 oa-relas
        oa-img oa-obuf OaBuf.n@ oa-db OaBuf.n@ + 4096 + oa-buf
        oa-img 64 oa-zeros
        16 oa-pad oa-img OaBuf.n@ oa-img oa-obuf OaBuf.a@ oa-obuf OaBuf.n@ oa-put
        16 oa-pad oa-img OaBuf.n@ oa-img oa-db OaBuf.a@ oa-db OaBuf.n@ oa-put
        8 oa-pad oa-img OaBuf.n@ oa-img oa-ids OaBuf.a@ oa-ids OaBuf.n@ oa-put
        8 oa-pad oa-img OaBuf.n@ oa-img oa-tmp OaBuf.a@ oa-tmp OaBuf.n@ oa-put
        8 oa-pad oa-img OaBuf.n@ oa-img oa-symtab OaBuf.a@ oa-symtab OaBuf.n@ oa-put
        oa-img OaBuf.n@ oa-img oa-strtab OaBuf.a@ oa-strtab OaBuf.n@ oa-put
        oa-img OaBuf.n@ oa-img "\0.text\0.data\0.bss\0.rela.text\0.rela.data\0.note.GNU-stack\0.symtab\0.strtab\0.shstrtab\0" oa-put
        # (each DWARF section's name, then .rela and it)
        5 for
            5 r@ - dup oa-glen if
                dup oa-gname oa-img -rot oa-put oa-img 0 1 oa-le-in
                oa-img ".rela" oa-put oa-gname oa-img -rot oa-put oa-img 0 1 oa-le-in
            else drop end
        end
        oa-img OaBuf.n@ over -
        # (each one, then its relocations)
        5 for
            5 r@ - dup oa-glen if
                dup 0 == if 8 elif dup 4 == if 16 else 1 end oa-pad
                dup 8 * oa-goff + oa-img OaBuf.n@ !
                oa-img oa-gb OaBuf.a@ 2 pick oa-gstart + 2 pick oa-glen oa-put
                oa-rga 0 OaBuf.n!
                oa-rg OaBuf.a@ oa-rg OaBuf.n@ oa-rga 3 pick oa-gstart 4 pick oa-gend oa-relas
                8 oa-pad
                dup 8 * oa-groff + oa-img OaBuf.n@ !
                dup 8 * oa-grlen + oa-rga OaBuf.n@ !
                oa-img oa-rga OaBuf.a@ oa-rga OaBuf.n@ oa-put
            end
            drop
        end
        8 oa-pad oa-img OaBuf.n@
        let otext odata ort ord osym ostr oshs oshslen sho in
            0 0 0 0 0 0 0 0 0 0 oa-shdr
            1 1 6 0 otext oa-obuf OaBuf.n@ 0 0 oa-tal @ 0 oa-shdr
            7 1 3 0 odata oa-db OaBuf.n@ 0 0 oa-dal @ 0 oa-shdr
            # (.bss aligned as its largest alignb, as nasm's)
            13 8 3 0 odata oa-db OaBuf.n@ + oa-bssn @ 0 0 oa-bssal @ 16 max 0 oa-shdr
            18 4 0x40 0 ort oa-ids OaBuf.n@ 7 1 8 24 oa-shdr
            29 4 0x40 0 ord oa-tmp OaBuf.n@ 7 2 8 24 oa-shdr
            40 1 0 0 oshs 0 0 0 1 0 oa-shdr
            56 2 0 0 osym oa-symtab OaBuf.n@ 8 first 8 24 oa-shdr
            64 3 0 0 ostr oa-strtab OaBuf.n@ 0 0 1 0 oa-shdr
            72 3 0 0 oshs oshslen 0 0 1 0 oa-shdr
            82
            5 for
                5 r@ - dup oa-glen if
                    # (.rodata is loaded, at 16 bytes)
                    over 1 2 pick 4 == if 2 else 0 end 0 4 pick 8 * oa-goff + @ 5 pick oa-glen 0 0
                    8 pick 0 == if 8 elif 8 pick 4 == if 16 else 1 end 0 oa-shdr
                    over over oa-gname nip + 1 + 4 0x40 0 4 pick 8 * oa-groff + @ 5 pick 8 * oa-grlen + @
                    7 7 pick oa-grank 2 * 10 + 8 24 oa-shdr
                    oa-gname nip 2 * 7 + +
                else drop end
            end
            drop
            oa-img OaBuf.n@
            let total in
                oa-img 0 OaBuf.n!
                oa-elf-ident
                1 2 oa-le 0x3e 2 oa-le 1 4 oa-le 0 8 oa-le 0 8 oa-le sho 8 oa-le
                0 4 oa-le 64 2 oa-le 0 2 oa-le 0 2 oa-le 64 2 oa-le 5 oa-grank 2 * 10 + 2 oa-le 9 2 oa-le
                oa-img total OaBuf.n!
            end
        end
    end
end

# Relocations (OaRel) as ELF's Rela entries at the end
# of the buffer: those at offsets from lo up to hi (unsigned), at their
# offsets less lo (a DWARF section's, in oa-gb).
[*, a:ptr, n:int, var:OaBuf, lo:int | hi:int] -> [*]
word oa-relas
    let a n b lo hi in
        a a n +
        let r:OaRel re in
            while r re < do
                r.off@ lo - hi lo - u< if
                    r.sym@ oa-sym@
                    let e:OaSym in
                        b r.off@ lo - 8 oa-le-in
                        e.flags@ 1 band if
                            # (a DWARF section's symbol after the first three)
                            b e.sect@ dup 5 >= if 5 - oa-grank 4 + end 32 shl r.type@ bor 8 oa-le-in
                            b r.add@ e.val@ + 8 oa-le-in
                        else
                            b e.seq@ 32 shl r.type@ bor 8 oa-le-in
                            b r.add@ 8 oa-le-in
                        end
                    end
                end
                OaRel.size r+!
            end
        end
    end
end


# ---- Building: an executable or an object

# The buffers made empty, the symbols none.
[*] -> [*]
word oa-reset
    oa-init
    oa-syms 65536 oa-buf oa-names 65536 oa-buf oa-items 262144 oa-buf
    oa-tb 262144 oa-buf oa-db 65536 oa-buf oa-tfx 65536 oa-buf oa-dfx 4096 oa-buf
    oa-defs 1024 oa-buf oa-lbuf 4096 oa-buf oa-rt 4096 oa-buf oa-rd 4096 oa-buf
    oa-ids 4096 oa-buf oa-tmp 4096 oa-buf
    oa-gb 64 oa-buf oa-gfx 64 oa-buf oa-rg 64 oa-buf oa-rga 64 oa-buf
    oa-gsec -1 ! oa-gsec 8 + -1 ! oa-gsec 16 + -1 ! oa-gsec 24 + -1 ! oa-gsec 32 + -1 !
    # (a table kept from the last assembly emptied, unless it grew)
    oa-hash @ if oa-hmask @ 4095 != if oa-hash @ hfree oa-hash 0 ! end end
    oa-hash @ dup 0 == if
        drop 32768 halloc dup 0 == if "out of memory" l2s-die end
    end
    dup 32768 0 memset_bytes oa-hash swap !
    oa-hmask 4095 !
    oa-why 0 ! oa-sect 1 ! oa-scope -1 ! oa-seq 0 ! oa-defrel 0 ! oa-nequ 0 ! oa-hasequ 0 !
    oa-alias @ if oa-alias @ 0 OaAliases.n! end
    oa-dfirst @ if oa-dfirst @ 256 0 memset_bytes end
    oa-bssn 0 ! oa-bssal 16 ! oa-tal 16 ! oa-dal 16 ! oa-taddr 0 ! oa-tend 0 ! oa-daddr 0 ! oa-baddr 0 !
end

# L2_ASM_PROBE=FILE (a testing switch): each line of FILE, an instruction,
# encoded at address 0, printed as hex (or "error: WHY").
[* | path:ptr] -> [*]
word oa-probe
    file-read
    let a n in
        oa-reset
        a a n +
        let p e in
            while p e < do
                p e p - 10 oa-chr
                dup 0 < if drop e p - end
                p over oa-trim
                let len la ln in
                    oa-tb 0 OaBuf.n! oa-tfx 0 OaBuf.n! oa-items 0 OaBuf.n! oa-why 0 !
                    la ln oa-instr
                    oa-why @ 0 == if
                        oa-pbase oa-tb OaBuf.a@ ! oa-paddr 0 ! oa-rvar oa-rt !
                        0
                        while dup oa-tfx OaBuf.n@ < do
                            dup oa-tfx OaBuf.a@ + dup @ oa-patch
                            32 +
                        end
                        drop
                    end
                    oa-why @ if
                        1 "error: " write-all 1 oa-why @ dup strlen write-all 1 "\n" write-all
                    else
                        # (the line in the byte classes' spare room)
                        oa-cls @ 384 + oa-tb OaBuf.n@ 60 min
                        let line k in
                            k for i in
                                oa-tb OaBuf.a@ i + u8@
                                let b in
                                    line i 2 * + b 4 shr hex_char u8!
                                    line i 2 * + 1 + b 15 band hex_char u8!
                                end
                            end
                            line k 2 * + 10 u8!
                            1 line k 2 * 1 + write-all
                        end
                    end
                    len 1 + p+!
                end
            end
        end
    end
end

# The buffers freed (l2s may build again: --watch).
[*] -> [*]
word oa-free
    oa-memo @ if oa-memo @ OaMemo.tab@ dup if hfree else drop end oa-memo @ 0 OaMemo.tab! end
    oa-syms oa-unbuf oa-names oa-unbuf oa-items oa-unbuf oa-tb oa-unbuf oa-db oa-unbuf
    oa-tfx oa-unbuf oa-dfx oa-unbuf oa-defs oa-unbuf oa-lbuf oa-unbuf oa-img oa-unbuf
    oa-obuf oa-unbuf oa-rt oa-unbuf oa-rd oa-unbuf oa-ids oa-unbuf oa-tmp oa-unbuf
    oa-symtab oa-unbuf oa-strtab oa-unbuf
    oa-gb oa-unbuf oa-gfx oa-unbuf oa-rg oa-unbuf oa-rga oa-unbuf
    oa-hash @ dup if hfree else drop end
    oa-hash 0 !
end

# The own assembler's build over: its buffers freed.
[*] -> [*]
word oa-done oa-free end

# The assembly read and its .text laid out (at an executable's address, or at
# 0 in an object), .data and .bss placed after it; 0: it cannot be (why at
# oa-why).
[*, a:ptr, n:int | obj:int] -> [* | bool]
word oa-assemble
    let a n ob in
        oa-reset
        oa-obj ob !
        oa-times oa-now OaTimes.start!
        "parse and encode" tr-in a n oa-parse tr-out
        oa-why @ if 0 ret end
        oa-times oa-now OaTimes.parsed!
        # (.text after the headers, at a 64-byte boundary: the code on the
        # cache lines as ld's page-aligned .text has it)
        # (--debug: the build id's note and its header are there too)
        ob if 0 elif opt-debug @ if 0x400140 else 0x400100 end oa-taddr swap !
        # (--small: after the headers, at the code's alignment)
        ob not opt-strip @ 2 == and if
            0x4000e8 oa-tal @ 16 max 1 - + oa-tal @ 16 max neg band oa-taddr swap !
        end
        "layout" tr-in oa-layout tr-out
        oa-why @ if 0 ret end
        ob not if
            oa-place-rodata
            oa-rend @ 4095 + -4096 band 4096 + oa-daddr swap !
            oa-daddr @ 0x401000 - oa-doff swap !
            opt-strip @ 2 == if
                # (in the file right after the code, at the next page in
                # memory at the same offset in it)
                oa-rend @ 0x400000 - oa-dal @ 1 - + oa-dal @ neg band
                dup oa-doff swap !
                0x400000 over + 4095 + -4096 band swap 4095 band + oa-daddr swap !
            end
            oa-daddr @ oa-db OaBuf.n@ + oa-bssal @ 16 max 1 - + oa-bssal @ 16 max neg band oa-baddr swap !
        end
        oa-times oa-now OaTimes.laid!
        1
    end
end

# The bytes written to path (a C string) through
# path.tmp, renamed over it, or to path itself when path.tmp cannot be
# made (a device's directory: -o /dev/null); 0: why at oa-why.
[*, a:ptr, n:int, path:ptr | mode:int] -> [*]
word oa-write-file
    let a n path mode in
        pool-free @
        path dup strlen pool-append ".tmp" pool-str 0 pool-byte
        let tmp in
            tmp 0x241 mode syscall.open
            dup 0 < if
                drop
                path 0x241 mode syscall.open
                dup 0 < if drop "cannot write " tmp dup strlen oa-fail2 ret end
                dup a n write-all
                # (path.tmp a directory, say: a regular file made executable
                # all the same; a device keeps its mode)
                mode 420 != if
                    Stat.size halloc
                    let st:Stat in
                        dup st syscall.newfstat 0 == if
                            st.mode@ 0xf000 band 0x8000 == if dup mode syscall.fchmod drop end
                        end
                        st hfree
                    end
                end
                syscall.close drop
                ret
            end
            dup a n write-all
            syscall.close drop
            # (chmod: the mode whatever the umask)
            mode 420 != if tmp mode syscall.chmod drop end
            tmp path syscall.rename drop
        end
    end
end

# The directories of the path made (the output's directory).
[* | path:ptr] -> [*]
word oa-mkdirs
    dup strlen pool-free @
    let pa pn start in
        pn for
            pa pn r@ - + u8@ '/' == pn r@ - 0 > and if
                pa pn r@ - pool-append 0 pool-byte
                start 0x1ed syscall.mkdir drop
                pool-free start !
            end
        end
    end
end

# The static executable built.
[*, a:ptr, n:int, path:ptr | strip:any] -> [* | bool]
word oa-build-exe
    let a n path strip in
        a n 0 oa-assemble not if 0 ret end
        "fixups and ELF" tr-in strip oa-write-exe tr-out
        oa-why @ if 0 ret end
        oa-times oa-now OaTimes.made!
        "write" tr-in
        path oa-mkdirs
        oa-img OaBuf.a@ oa-img OaBuf.n@ path 493 oa-write-file
        tr-out
        oa-times oa-now OaTimes.written!
        oa-why @ not
    end
end

# The relocatable object written.
[*, a:ptr, n:int | path:ptr] -> [* | bool]
word oa-build-obj
    let a n path in
        a n 1 oa-assemble not if 0 ret end
        oa-obuf oa-tend @ 64 + oa-buf
        oa-obuf oa-tend @ oa-zeros
        oa-obuf OaBuf.a@ oa-emit-text
        oa-why @ if 0 ret end
        oa-db OaBuf.a@ oa-emit-data
        oa-why @ if 0 ret end
        oa-emit-debug
        oa-why @ if 0 ret end
        oa-check-globals
        oa-why @ if 0 ret end
        oa-write-obj
        oa-times oa-now OaTimes.made!
        oa-img OaBuf.a@ oa-img OaBuf.n@ path 420 oa-write-file
        oa-times oa-now OaTimes.written!
        oa-why @ not
    end
end

[*] -> [* | p:ptr:rax]
inline :asm oa-inmem { lea rax, [rel l2s_vars + 0x2800] } ;       # 1: the text is assembled into memory
[*] -> [* | p:ptr:rax]
inline :asm oa-resolver { lea rax, [rel l2s_vars + 0x2808] } ;  # the word giving the address of a label
                                        # the text does not define (a n --
                                        # address flag; 0: none)

# The labels the text names but does not define, given the addresses
# oa-resolver finds for them (absolute: their section 4).
[*] -> [*]
word oa-flat-resolve
    oa-resolver @ 0 == if ret end
    oa-syms OaBuf.a@ as OaSym dup oa-syms OaBuf.n@ +
    let e:OaSym ee in
        while e ee < do
            e.flags@ 9 band 0 == if
                e.name@ oa-names OaBuf.a@ + e.len@ oa-resolver @ call
                if
                    e.val!
                    4 e.sect!
                    # (an extern found is a label at that address)
                    e.flags@ 1 bor -5 band e.flags!
                else
                    drop
                end
            end
            OaSym.size e+!
        end
    end
end

# The text assembled into memory (l2s's in-memory
# encode entry): its .text laid out at the address org, its .data after it
# (at its largest alignment, 16 at least) and its .bss after that, their
# bytes written at dest (the bss as zeros), at most room of them; the labels it does not define are
# oa-resolver's.  len: the bytes the three take (0: the text cannot be
# assembled, why at oa-why).  The buffers stay until oa-free.
[*, a:ptr, n:int, org:int, dest:ptr | room:int] -> [* | len:int]
word oa-flat
    let a n org dest room in
        oa-reset
        oa-inmem 1 !
        oa-obj 0 !
        a n oa-parse
        oa-why @ if oa-inmem 0 ! 0 ret end
        oa-flat-resolve
        oa-taddr org !
        oa-layout
        oa-why @ if oa-inmem 0 ! 0 ret end
        # (at its largest alignment: an align in it pads from its start)
        oa-place-rodata
        oa-daddr oa-rend @ oa-dal @ 16 max 1 - + oa-dal @ 16 max neg band !
        oa-daddr @ oa-db OaBuf.n@ + oa-bssal @ 16 max 1 - + oa-bssal @ 16 max neg band oa-baddr swap !
        oa-baddr @ oa-bssn @ + org -
        let total in
            total room > if "out of room for the code" oa-fail oa-inmem 0 ! 0 ret end
            oa-check-operands
            oa-why @ if oa-inmem 0 ! 0 ret end
            dest oa-emit-text
            oa-why @ if oa-inmem 0 ! 0 ret end
            dest oa-daddr @ org - + oa-emit-data
            oa-why @ if oa-inmem 0 ! 0 ret end
            4 oa-glen if
                oa-emit-debug
                oa-why @ if oa-inmem 0 ! 0 ret end
                dest org - oa-put-rodata
            end
            dest oa-baddr @ org - + oa-bssn @ 0 memset_bytes
            oa-inmem 0 !
            total
        end
    end
end

# The [v1] times, in ms with two decimals.
[* | ns:int] -> [*]
word oa-tb-ms
    10000 / dup 100 / tb-dec '.' tb-byte
    100 % dup 10 < if '0' tb-byte end tb-dec "ms" tb-append
end

# -v's line of the own assembler's phases on stderr.
[*] -> [*]
word oa-times-line
    opt-verbose @ 1 < if ret end
    ct-tb-n @
    let s in
        "[v1] backend native: parse and encode " tb-append oa-times OaTimes.parsed@ oa-times OaTimes.start@ - oa-tb-ms
        ", layout " tb-append oa-times OaTimes.laid@ oa-times OaTimes.parsed@ - oa-tb-ms
        " (" tb-append oa-npass @ tb-dec " passes)" tb-append
        ", fixups and ELF " tb-append oa-times OaTimes.made@ oa-times OaTimes.laid@ - oa-tb-ms
        ", write " tb-append oa-times OaTimes.written@ oa-times OaTimes.made@ - oa-tb-ms
        '\n' tb-byte
        2 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end

# The backend (1 nasm, 3 native, 4 native as the
# default): --backend's, else L2_BACKEND's, else native; another name in
# L2_BACKEND is an error.
[*] -> [* | k:int]
word oa-backend
    opt-backend @ if opt-backend @ ret end
    "L2_BACKEND" oa-getenv
    dup 0 == if drop 4 ret end
    dup u8@ 0 == if drop 4 ret end
    dup dup strlen
    let v a n in
        a n "nasm" s= if 1 ret end
        a n "native" s= if 3 ret end
        2 "[error] unknown backend '" write-all 2 a n write-all
        2 "' (nasm or native)\n" write-all
        1 exit
    end
end

# Arguments for the linker (-l, -L, files) on the command line.
[*] -> [* | bool]
word oa-user-libs?
    ct-tb-n @
    let s in
        tb-link-args
        ct-tb-n @ s >
        ct-tb-n s !
    end
end

# The assembly carries its DWARF information (pf-dw-out's): a --debug build of
# it needs no nasm -g, and the own assembler writes it.
[*] -> [* | bool]
word asm-dwarf? code on @ "\nsection .debug_info " oa-find end

# The tool is a file that can run in a directory of PATH.
[*, addr:ptr | n:int] -> [* | bool]
word tool-on-path?
    "PATH" oa-getenv
    let a n path in
        path if
            path
            let p in
                begin
                    p
                    let q in
                        while q u8@ 0 != and-if q u8@ ':' != end do 1 q+! end
                        pool-free @
                        p q p - pool-append
                        q p == if "." pool-str end
                        '/' pool-byte a n pool-append 0 pool-byte
                        dup 1 syscall.access
                        swap pool-free swap !
                        0 == if 1 ret end
                        q u8@ 0 == if break end
                        q 1 + p!
                    end
                again
            end
        end
        0
    end
end

# The own assembler's step of a build: 0 nasm assembles, 1 the object is at
# obj-path (the output for --artifact obj), 2 the executable is built.
[* | obj-path:ptr] -> [* | k:int]
word oa-step
    oa-backend
    let op bk in
        bk 1 == if 0 ret end
        0 0 1
        let ra rn try in
            opt-debug @ and-if asm-dwarf? not end if "--debug" rn! ra! 0 try! end
            try art-kind @ 0 == and oa-user-libs? not and opt-pie @ not and opt-libc @ not and if
                code on @ out-path @ opt-strip @ oa-build-exe if oa-times-line oa-done 2 ret end
                oa-why @ dup strlen "extern" oa-find not if
                    oa-why @ ra! oa-why @ strlen rn! 0 try!
                end
            end
            try if
                oa-free
                code on @ op oa-build-obj if oa-times-line oa-done 1 ret end
                oa-why @ ra! oa-why @ strlen rn!
            end
            oa-done
            # (no nasm to fall back on: why the own assembler cannot build
            # it, not only that nasm is missing)
            "nasm" tool-on-path? not if
                ct-tb-n @
                let s in
                    "[error] backend native: " tb-append ra rn tb-append
                    "; nasm, which would build it instead, is not on PATH\n" tb-append
                    2 ct-tb s + ct-tb-n @ s - write-all
                    1 exit
                end
            end
            # (said when a backend was asked for; the default goes to nasm
            # quietly)
            bk 4 == if 0 ret end
            ct-tb-n @
            let s in
                "backend native: " tb-append ra rn tb-append "; using nasm" tb-append
                ct-tb s + ct-tb-n @ s - 0 0 info-line
                ct-tb-n s !
            end
            0
        end
    end
end
