# elf - an x86-64 ELF program read for a debugger or a profiler: its
# sections, its symbols and its DWARF line table (.debug_line, versions 2
# to 4, as l2s writes it with --debug), and the macros' expansions it
# describes in .debug_info as inlined functions, with the locals an address
# sees and their types
#
#   "a.out" elf_open                         # elf (0: not an ELF64 file)
#   dup ".text" elf_section                  # file offset, size, address, found
#   ... 2drop 2drop
#   dup elf_sym_count for i in ... end       # elf_sym_name elf_sym_value ...
#   dup elf_lines                            # the line table (0: none)
#   dup elf_line_count for i in ... end      # elf_line_row: address, file, line
#   2dup elf_inlines                         # the inlined functions: elf_inline_at ...
#   ... dup address elf_block_at             # the locals: elf_local_name ... elf_type
#   elf_inlines_free  elf_lines_free  elf_free
#
# What a damaged file says of itself is not believed: a place outside of it is no
# place, and what is read there is empty.
#
# The file is read whole; the names it gives are parts of it (valid until
# elf_free).

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import encoding.sl
import lang/short_circuit.sl
import lang/is.sl

# (so many 0s are behind the file's bytes: a text, a number or a table that does not end
# ends there)
const __ELF_AFTER 4096

struct Elf
    field data                  # the file's bytes
    field len
    field shoff                 # the section headers
    field shnum
    field shstr                 # the section names' table: its file offset
    field symoff                # .symtab: where, how many entries, and its names' table
    field symnum
    field stroff
end

[*, elf:ptr | off:int] -> [* | any]
word __elf_u64 swap Elf.data@ + @ end

[*, elf:ptr | off:int] -> [* | any]
word __elf_u32 swap Elf.data@ + u32@ end

[*, elf:ptr | off:int] -> [* | int]
word __elf_u16 swap Elf.data@ + u16@ end

# The NUL-ended string at the offset (a part of the file).
[*, elf:Elf | off:int] -> [*, addr:ptr | len:int]
word __elf_cstr
    let e o in
        # (a place outside of the file: "")
        o 0 < if "" ret end
        e Elf.data@ o +
        0 while dup o + e Elf.len@ < and-if over over + u8@ 0 != end do 1 + end
    end
end

# The n bytes from the offset are in the file.
[*, elf:Elf, off:int | n:int] -> [* | bool]
word __elf_in?
    let e:Elf off n in off 0 >= n 0 >= and off e.len@ <= and and-if n e.len@ off - <= end end
end

# Where section header i is in the file.
[*, elf:ptr | i:int] -> [* | off:any]
word __elf_sh let e i in e Elf.shoff@ i 64 * + end end

# The symbols are those of the sections of that kind (.symtab's, .dynsym's), their names
# where its sh_link says; those that are not in the file are left out.
[*, elf:Elf | kind:int] -> [*]
word __elf_symbols
    let e:Elf kind in
        0 e.symnum!
        e.shnum@ for i in
            e i __elf_sh let h in
                e h 4 + __elf_u32 kind == if
                    e h 24 + __elf_u64 e h 32 + __elf_u64 e h 40 + __elf_u32 let off size names in
                        e off size __elf_in? names e.shnum@ < and if
                            off e.symoff! size 24 / e.symnum!
                            e e names __elf_sh 24 + __elf_u64 e.stroff!
                        end
                    end
                end
            end
        end
    end
end

# The program those bytes are (a copy of them is kept), or 0 when they are no ELF64
# x86-64 file.
[*, addr:ptr | len:int] -> [* | own elf:ptr|0]
word elf_of
    let a n in
        n 64 < if 0 ret end
        a u32@ 0x464c457f != a 4 + u8@ 2 != or a 18 + u16@ 62 != or if 0 ret end
        Elf.size alloc
        let e:Elf in
            n __ELF_AFTER + alloc let data:ptr in
                data a n memcpy 2drop
                data e.data! n e.len!
            end
            e 40 __elf_u64 e.shoff! e 60 __elf_u16 e.shnum!
            e e.shoff@ e.shnum@ 64 * __elf_in? not if 0 e.shnum! end
            e 62 __elf_u16 let names in
                names e.shnum@ < if e e names __elf_sh 24 + __elf_u64 e.shstr! end
            end
            e 2 __elf_symbols
            e
        end
    end
end

# The program read, or 0 when it cannot be read or is no ELF64 x86-64 file.
[*, path:ptr | path_len:int] -> [* | own elf:ptr|0]
word elf_open
    file_read if 2drop 0 ret end
    let a n in a n elf_of a n str_free end
end

# The symbols are those of .dynsym from now on: what a library gives to others,
# which is there when .symtab was stripped.
[* | elf:Elf] -> [*]
word elf_dynamic 11 __elf_symbols end

[* | own elf:ptr] -> [*]
word elf_free
    let e in e Elf.data@ e Elf.len@ __ELF_AFTER + free e Elf.size free end
end

# The section of that name: its file offset, size and address (0 0 0 0
# when there is none, or it is not all in the file; one without bytes there,
# .bss, has its size).
[*, elf:Elf, name:ptr | name_len:int] -> [*, offset:any, size:any, address:any | found:int]
word elf_section
    let e na nn in
        e Elf.shnum@ for j in
            j e swap __elf_sh
            let h in
                e e Elf.shstr@ e h __elf_u32 + __elf_cstr na nn streq if
                    e h 24 + __elf_u64 e h 32 + __elf_u64 let off size in
                        e h 4 + __elf_u32 8 == or-if e off size __elf_in? end if off size e h 16 + __elf_u64 1 ret end
                    end
                end
            end
        end
        0 0 0 0
    end
end

# Where the file's bytes are (a section's offset from here).
[* | elf:Elf] -> [* | addr:ptr]
word elf_data Elf.data@ end

[* | elf:ptr] -> [* | address:any]
word elf_entry 24 __elf_u64 end

# The id of what the file was made of (NT_GNU_BUILD_ID, which --debug gives a
# program), and its address in the program.
[* | elf:Elf] -> [*, bytes:any, len:int, address:any | found:int]
word elf_build_id
    dup ".note.gnu.build-id" elf_section
    let e off n at found in
        found n 16 > and e off n __elf_in? and if
            # (the note: its name's size, the id's, the kind, "GNU")
            e off __elf_u32 4 == e off 8 + __elf_u32 3 == and if
                e off 4 + __elf_u32 let len in
                    len 16 + n <= if e Elf.data@ off + 16 + len at 16 + 1 ret end
                end
            end
        end
        0 0 0 0
    end
end

# The symbols in .symtab (0 without one).
[* | elf:Elf] -> [* | n:int]
word elf_sym_count Elf.symnum@ end

[*, elf:Elf | i:int] -> [* | off:any]
word __elf_sym let e i in e Elf.symoff@ i 24 * + end end

[*, elf:ptr | i:int] -> [*, addr:ptr | len:int]
word elf_sym_name
    let e i in e e Elf.stroff@ e e i __elf_sym __elf_u32 + __elf_cstr end
end

[*, elf:ptr | i:int] -> [* | address:any]
word elf_sym_value let e i in e e i __elf_sym 8 + __elf_u64 end end

[*, elf:Elf | i:int] -> [* | size:any]
word elf_sym_size let e i in e e i __elf_sym 16 + __elf_u64 end end

# The symbol is in a section of code (SHF_EXECINSTR), and no file or
# section symbol.
[*, elf:ptr | i:int] -> [* | bool]
word elf_sym_code?
    let e i in
        e i __elf_sym
        let s in
            e Elf.data@ s + 4 + u8@ 15 band 3 >= if 0 ret end
            e s 6 + __elf_u16
            let x in
                x 0 == x e Elf.shnum@ >= or if 0 ret end
                e e x __elf_sh 8 + __elf_u64 4 band 0 !=
            end
        end
    end
end

# A code symbol of this name is a word's or a routine's: no local label, no
# branch's, string's, check's, callback's or system call's.
[*, name:ptr | name_len:int] -> [* | bool]
word elf_word_symbol?
    let a n in
        n 0 == if 0 ret end
        a n 46 index_of_byte 0 >= if 0 ret end
        a n "L_" starts_with? a n "L2DS" starts_with? or a n "l2cb_" starts_with? or if 0 ret end
        a n "syscall_" starts_with? a n "_skip_r" contains? a n "_count_" contains? or and not
    end
end

# The symbol of that name's value.
[*, elf:ptr, name:ptr | name_len:int] -> [*, address:any | found:int]
word elf_sym_find
    let e na nn in
        e elf_sym_count for i in
            e i elf_sym_name na nn streq if e i elf_sym_value 1 ret end
        end
        0 0
    end
end

# ---------------------------------------------------------------------------
#  The line table
# ---------------------------------------------------------------------------

struct ElfLines
    field rows                  # 4 cells a row: address, file (from 1), line, 1 at a sequence's end
    field files                 # a strlist of the file names (parts of the file)
    field units                 # 2 cells a unit: where it is in .debug_line, the files before its own
end

[* | lines:ptr] -> [* | n:int]
word elf_line_count ElfLines.rows@ da_len 4 / end

[*, lines:ElfLines | i:int] -> [*, address:any, file:any | line:any]
word elf_line_row
    let t i in
        t ElfLines.rows@ i 4 * da_get t ElfLines.rows@ i 4 * 1 + da_get t ElfLines.rows@ i 4 * 2 + da_get
    end
end

# How many file names the table has.
[* | lines:ElfLines] -> [* | n:int]
word elf_line_files ElfLines.files@ strlist_len end

# The row ends a sequence (its address is past the code it covers).
[*, lines:ElfLines | i:int] -> [* | bool]
word elf_line_end? let t i in t ElfLines.rows@ i 4 * 3 + da_get end end

# A file's name (from 1, as the rows give them; "" for none).
[*, lines:ptr | file:int] -> [*, addr:ptr | len:int]
word elf_line_file
    let t f in
        f 1 < f t ElfLines.files@ strlist_len > or if "" ret end
        t ElfLines.files@ f 1 - strlist_get
    end
end

[* | own lines:ptr] -> [*]
word elf_lines_free
    let t in t ElfLines.rows@ da_free t ElfLines.files@ strlist_free t ElfLines.units@ da_free t ElfLines.size free end
end

[*, lines:ElfLines, address:any, file:int, line:int | end:int] -> [*]
word __elf_row
    let t a f l x in
        t ElfLines.rows@ a da_push f da_push l da_push x da_push t swap ElfLines.rows!
    end
end

# The ULEB128 at p, and where it ends.
[* | p:ptr] -> [*, value:int | p:ptr]
word __elf_uleb
    dup u8@ dup 128 < if swap 1 + ret end
    drop dup 16 uleb_decode rot +
end

[* | p:ptr] -> [*, value:int | p:ptr]
word __elf_sleb dup 16 sleb_decode rot + end

# Past the NUL-ended string at p.
[* | p:ptr] -> [* | p:ptr]
word __elf_skip_str while dup u8@ do 1 + end 1 + end

# A line number program (its unit's bytes from p, after its length, to
# end) run: its rows added.
[*, lines:ptr, p:ptr | end:ptr] -> [*]
word __elf_line_unit
    let t p e in
        p u16@ dup 2 < swap 4 > or if ret end
        p u16@
        let ver in
            p 6 + p 2 + u32@ +
            let prog in
                p 6 + u8@ p 7 +
                ver 4 >= if 1 + end
                let mininst q in
                    q 1 + u8@ dup 128 >= if 256 - end q 2 + u8@ q 3 + u8@
                    let lbase lrange obase in
                        lrange 0 == prog e > or if ret end
                        q 4 +
                        # (the standard opcodes' lengths, then the directories)
                        obase 1 - +
                        while dup u8@ do __elf_skip_str end 1 +
                        # (the files)
                        t ElfLines.files@ strlist_len
                        let fbase in
                            while dup u8@ do
                                dup dup 0 while 2dup + u8@ do 1 + end nip
                                t ElfLines.files@ -rot strlist_push t swap ElfLines.files!
                                __elf_skip_str __elf_uleb nip __elf_uleb nip __elf_uleb nip
                            end
                            drop
                            # (the program: a state machine whose rows are kept)
                            prog 0 1 1
                            let pc addr file_ line in
                                while pc e < do
                                    pc u8@ 1 pc+!
                                    let op in
                                        op obase >= if
                                            op obase -
                                            let adj in
                                                adj lrange / mininst * addr+!
                                                line lbase + adj lrange % + line!
                                                t addr file_ fbase + line 0 __elf_row
                                            end
                                        else
                                            op 0 == if
                                                pc __elf_uleb
                                                let len at in
                                                    at u8@
                                                    let sub in
                                                        sub 1 == if
                                                            t addr file_ fbase + line 1 __elf_row
                                                            0 addr! 1 file_! 1 line!
                                                        end
                                                        sub 2 == if at 1 + @ addr! end
                                                    end
                                                    len e at - min 0 max at + pc!
                                                end
                                            else
                                                op 1 == if t addr file_ fbase + line 0 __elf_row end
                                                op 2 == if pc __elf_uleb pc! mininst * addr+! end
                                                op 3 == if pc __elf_sleb pc! line+! end
                                                op 4 == if pc __elf_uleb pc! file_! end
                                                op is? [5 | 12] if pc __elf_uleb pc! drop end
                                                op 8 == if 255 obase - lrange / mininst * addr+! end
                                                op 9 == if pc u16@ addr+! 2 pc+! end
                                                # (an opcode this reader does not know: its arguments skipped)
                                                op 12 > if
                                                    q 4 + op 1 - + u8@ for pc __elf_uleb pc! drop end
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
        end
    end
end

# The DWARF line table (each unit's rows, in order), or 0 without one (or with
# none of DWARF 2 to 4).
[* | elf:ptr] -> [* | lines:ptr|0]
word elf_lines
    let e in
        e ".debug_line" elf_section not if drop drop drop 0 ret end
        drop
        let off size in
            ElfLines.size alloc
            let t in
                t 64 da_new ElfLines.rows! t strlist_new ElfLines.files! t 8 da_new ElfLines.units!
                e Elf.data@ off +
                let p in
                    p size +
                    let end_ in
                        while p 4 + end_ <= do
                            p u32@
                            let len in
                                len 0xfffffff0 >= if break end
                                t t ElfLines.units@ p e Elf.data@ off + - da_push t ElfLines.files@ strlist_len da_push ElfLines.units!
                                t p 4 + p 4 + len + end_ min __elf_line_unit
                                4 len + p+!
                            end
                        end
                    end
                end
                # (a table of DWARF 5, as C compilers write it, is not read)
                t elf_line_count 0 == if t elf_lines_free 0 else t end
            end
        end
    end
end

# The last row at or before the address (the rows in address order, as one
# unit's sequence is), or -1.
[*, lines:ElfLines | address:int] -> [* | i:int]
word elf_line_find
    let t a in
        0 t elf_line_count
        let lo hi in
            while lo hi < do
                lo hi + 2 /
                let m in
                    t ElfLines.rows@ m 4 * da_get a <= if m 1 + lo! else m hi! end
                end
            end
            lo 1 -
        end
    end
end

# The source line the code at the address belongs to (0 0 for none: before
# the first row, or at or past a sequence's end).
[*, lines:ptr | address:int] -> [*, file:any | line:any]
word elf_line_of
    let t a in
        t a elf_line_find
        let i in
            i 0 < if 0 0 ret end
            t i elf_line_end? if 0 0 ret end
            t i elf_line_row rot drop
        end
    end
end

# ---------------------------------------------------------------------------
#  The inlined functions
# ---------------------------------------------------------------------------

struct ElfInlines
    field all                   # 7 cells a function: its code (low and high address), its name
                                # (address, length), the file and line of its call, and the
                                # function it is in (-1: a word)
    field blocks                # 5 cells a block of locals: its code (low and high address), its
                                # frames, its first local and how many
    field vars                  # 5 cells a local: its name (address, length), its type, where it
                                # is (a DWARF expression: address, length)
    field units                 # 3 cells a unit: its first byte, its end and its abbreviations
    field stop ptr              # the end of the file's bytes
end

# A type (elf_type), or a struct's field.
struct ElfType
    field kind int              # ELF_T_...
    field name ptr              # ("": it has none)
    field name_len int
    field size int              # in bytes (an array's 0)
    field of ptr                # the type of what a pointer points to, of an array's elements
                                # or of a field (0: none)
    field count int             # an array's elements
    field first ptr             # the first member (for elf_field; 0: none)
    field offset int            # a field's; the value of an enum's name, a case's tag
end

const ELF_T_INT 1
const ELF_T_UINT 2
const ELF_T_FLOAT 3
const ELF_T_CHAR 4
const ELF_T_PTR 5
const ELF_T_STRUCT 6
const ELF_T_ARRAY 7
const ELF_T_ENUM 8              # its members are its names
const ELF_T_BITS 9              # a set of bits, the same
const ELF_T_VARIANT 10          # a variant's record: its members are the cases, each of a
                                # struct's type (its fields are where they are in the record)

# What was read of an entry of .debug_info.
struct __ElfDie
    field tag
    field children
    field name                  # NUL-ended (0: none)
    field producer
    field low
    field high                  # (a length)
    field origin                # its place in the unit
    field file
    field line
    field stmt
    field type                  # (its place in the unit)
    field at                    # DW_AT_location: the expression (address, length)
    field at_len
    field frames                # l2s's 0x2c32: the frames open in a block
    field size
    field enc
    field offset
    field count
    field value                 # DW_AT_const_value or discr_value
    field own                   # l2s's 0x2c33: of an enumeration a set of bits, of a
                                # structure a variant
    field stop ptr              # the end of the file's bytes (__elf_die_new's)
    field table ptr             # the abbreviations that places is for
    field places 256            # where those of the codes 0 to 31 are (0: not looked for yet)
end

[* | stop:ptr] -> [* | own die:__ElfDie]
word __elf_die_new
    __ElfDie.size halloc as __ElfDie let d:__ElfDie in
        d __ElfDie.size memzero
        d.stop! d
    end
end

# Where the abbreviation of that code (its tag) is in the table at p, or 0.
[*, p:ptr | code:int] -> [* | p:any]
word __elf_abbrev
    let p code in
        begin
            p __elf_uleb p!
            let c in
                c 0 == if 0 ret end
                c code == if p ret end
            end
            p __elf_uleb nip 1 +
            begin __elf_uleb __elf_uleb rot rot or 0 == if break end again
            p!
        again
    end
end

# The entry at p read (tag 0: the end of a list); where the next one is, or
# 0 when a form is not one l2s writes.
[*, die:__ElfDie, p:ptr | abbrevs:ptr] -> [* | p:ptr]
word __elf_die
    let d p abbrevs in
        d __ElfDie.stop.offset 0 memset_bytes
        p d __ElfDie.stop@ >= if 0 ret end
        p __elf_uleb p!
        let code in
            code 0 == if p ret end
            code 32 < if
                abbrevs d __ElfDie.table@ != if
                    d abbrevs __ElfDie.table!
                    d __ElfDie.places.offset + 256 memzero
                end
                d __ElfDie.places.offset + code 8 * + let place in
                    place @ dup 0 == if drop abbrevs code __elf_abbrev place over ! end
                end
            else abbrevs code __elf_abbrev end
        end
        let a in
            a 0 == if 0 ret end
            a __elf_uleb a! d swap __ElfDie.tag!
            d a u8@ __ElfDie.children! 1 a+!
            begin
                p d __ElfDie.stop@ > if 0 ret end
                a __elf_uleb __elf_uleb a!
                let at form in
                    at form or 0 == if break end
                    form match
                        [1] => p @ 8 p+!
                        [7] => p @ 8 p+!
                        [8] => p p __elf_skip_str p!
                        [11] => p u8@ 1 p+!
                        [5] => p u16@ 2 p+!
                        [13] => p __elf_sleb p!
                        [15] => p __elf_uleb p!
                        [19] => p u32@ 4 p+!
                        [23] => p u32@ 4 p+!
                        [24] => p __elf_uleb let n at_ in n 0 < n d __ElfDie.stop@ at_ - > or if 0 ret end d n __ElfDie.at_len! at_ at_ n + p! end
                        [25] => 1
                        [_] => 0 ret
                    end
                    let v in
                        at 0x03 == form 8 == and if d v __ElfDie.name! end
                        at 0x25 == form 8 == and if d v __ElfDie.producer! end
                        at 0x11 == if d v __ElfDie.low! end
                        at 0x12 == if d v __ElfDie.high! end
                        at 0x31 == if d v __ElfDie.origin! end
                        at 0x58 == if d v __ElfDie.file! end
                        at 0x59 == if d v __ElfDie.line! end
                        at 0x10 == if d v __ElfDie.stmt! end
                        at 0x49 == if d v __ElfDie.type! end
                        at 0x02 == if d v __ElfDie.at! end
                        at 0x0b == if d v __ElfDie.size! end
                        at 0x3e == if d v __ElfDie.enc! end
                        at 0x38 == if d v __ElfDie.offset! end
                        at 0x37 == if d v __ElfDie.count! end
                        at is? [0x1c | 0x16] if d v __ElfDie.value! end
                        at 0x2c32 == if d v __ElfDie.frames! end
                        at 0x2c33 == if d v __ElfDie.own! end
                    end
                end
            again
        end
        p
    end
end

# The NUL-ended string at p (0: "").
[* | p:ptr] -> [*, addr:ptr | len:int]
word __elf_text dup if dup __elf_skip_str over - 1 - else drop "" end end

# The inlined functions of a unit l2s wrote (its bytes from its length to
# end) added.
[*, inl:ptr, lines:ElfLines|0, unit:ptr, end:ptr | abbrevs:ptr] -> [*]
word __elf_inline_unit
    let t lines u stop abbrevs in
        u 4 + u16@ 4 != if ret end
        t ElfInlines.stop@ __elf_die_new t ElfInlines.stop@ __elf_die_new 8 da_new
        let d o open in
            defer d hfree o hfree open da_free end
            d u 11 + abbrevs __elf_die
            let p in
                p 0 == if ret end
                d __ElfDie.producer@ __elf_text "L2" streq not if ret end
                t dup ElfInlines.units@ u da_push stop da_push abbrevs da_push ElfInlines.units!
                # (its files' first in the line table's)
                0
                lines not if drop ret end
                lines ElfLines.units@ da_len 2 / for i in
                    lines ElfLines.units@ i 2 * da_get d __ElfDie.stmt@ == if
                        drop lines ElfLines.units@ i 2 * 1 + da_get
                    end
                end
                let files in
                    # (open: the inlined function each list being read is in)
                    -1
                    let in_ in
                        while p and-if p stop < end do
                            d p abbrevs __elf_die p!
                            d __ElfDie.tag@ 0 == if
                                open da_len if open da_pop in_! open! else break end
                            else
                                d __ElfDie.tag@ 0x1d == if
                                    o u d __ElfDie.origin@ + abbrevs __elf_die drop
                                    t ElfInlines.all@
                                    d __ElfDie.low@ da_push d __ElfDie.low@ d __ElfDie.high@ + da_push
                                    o __ElfDie.name@ __elf_text rot rot da_push swap da_push
                                    d __ElfDie.file@ dup if files + end da_push d __ElfDie.line@ da_push
                                    in_ da_push
                                    t swap ElfInlines.all!
                                    d __ElfDie.children@ if
                                        open in_ da_push open!
                                        t ElfInlines.all@ da_len 7 / 1 - in_!
                                    end
                                elif d __ElfDie.tag@ 0x0b == if
                                    t ElfInlines.blocks@
                                    d __ElfDie.low@ da_push d __ElfDie.low@ d __ElfDie.high@ + da_push
                                    d __ElfDie.frames@ da_push t ElfInlines.vars@ da_len 5 / da_push 0 da_push
                                    t swap ElfInlines.blocks!
                                    d __ElfDie.children@ if open in_ da_push open! end
                                elif d __ElfDie.tag@ 0x34 == if
                                    d __ElfDie.name@ __elf_text
                                    let na nn in t ElfInlines.vars@ na da_push nn da_push end
                                    u d __ElfDie.type@ + da_push
                                    d __ElfDie.at@ da_push d __ElfDie.at_len@ da_push
                                    t swap ElfInlines.vars!
                                    t ElfInlines.blocks@ dup da_len 1 -
                                    let bs k in k 0 >= if bs k over k da_get 1 + da_set_at end end
                                elif d __ElfDie.children@ if open in_ da_push open! end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The macros' expansions of an l2s --debug build, as inlined functions (their
# files are the line table's), each after the one it is in; and its words'
# locals (elf_block_at).
[*, elf:Elf | lines:ElfLines|0] -> [* | own inlines:ptr]
word elf_inlines
    let e lines in
        ElfInlines.size alloc
        let t in
            t 64 da_new ElfInlines.all! t 64 da_new ElfInlines.blocks! t 64 da_new ElfInlines.vars!
            t 8 da_new ElfInlines.units! t e Elf.data@ e Elf.len@ + ElfInlines.stop!
            e ".debug_abbrev" elf_section
            let aoff asize aaddr afound in
                e ".debug_info" elf_section swap drop
                let off size found in
                    afound found and not if t ret end
                    e Elf.data@ off + dup size +
                    let p stop in
                        while p 11 + stop <= do
                            p u32@ 4 +
                            let len in
                                len 0xfffffff4 >= if break end
                                t lines p p len + stop min e Elf.data@ aoff + p 6 + u32@ + t ElfInlines.stop@ min __elf_inline_unit
                                len p+!
                            end
                        end
                    end
                end
            end
            t
        end
    end
end

# Every address known (the symbols', the lines', the functions' and the
# blocks') moved by so many bytes: a position independent program is
# somewhere else when it runs.  lines and inlines may be 0.
[*, elf:Elf, lines:ElfLines|0, inlines:ElfInlines|0 | by:int] -> [*]
word elf_move
    let e:Elf t inl by in
        e elf_sym_count for i in
            e i __elf_sym e.data@ +
            let s in
                # (not one that is elsewhere, a number, or in a thread's own block)
                s 6 + u16@ let x in x 0 != x 0xff00 < and s 4 + u8@ 15 band 6 != and end if s 8 + by +! end
            end
        end
        t if t elf_line_count for i in t ElfLines.rows@ da_data i 32 * + by +! end end
        inl if
            inl ElfInlines.all@ dup da_len 7 / let a n in n for i in a da_data i 56 * + dup by +! 8 + by +! end end
            inl ElfInlines.blocks@ dup da_len 5 / let a n in n for i in a da_data i 40 * + dup by +! 8 + by +! end end
        end
    end
end

[* | own inlines:ElfInlines] -> [*]
word elf_inlines_free
    dup ElfInlines.all@ da_free dup ElfInlines.blocks@ da_free dup ElfInlines.vars@ da_free
    dup ElfInlines.units@ da_free
    ElfInlines.size free
end

[* | inlines:ElfInlines] -> [* | n:int]
word elf_inline_count ElfInlines.all@ da_len 7 / end

[*, inlines:ElfInlines, i:int | k:int] -> [* | any]
word __elf_inline swap 7 * + swap ElfInlines.all@ swap da_get end

# Where its code is: from low to before high.
[*, inlines:ElfInlines | i:int] -> [*, low:any | high:any]
word elf_inline_range let t i in t i 0 __elf_inline t i 1 __elf_inline end end

[*, inlines:ElfInlines | i:int] -> [*, addr:ptr | len:int]
word elf_inline_name let t i in t i 2 __elf_inline t i 3 __elf_inline end end

# Where it was called.
[*, inlines:ElfInlines | i:int] -> [*, file:any | line:any]
word elf_inline_call let t i in t i 4 __elf_inline t i 5 __elf_inline end end

# The inlined function it was called in, or -1 for a word.
[*, inlines:ElfInlines | i:int] -> [* | i:int]
word elf_inline_in 6 __elf_inline end

# The innermost inlined function with the code at the address, or -1.
[*, inlines:ElfInlines | address:int] -> [* | i:int]
word elf_inline_at
    let t a in
        -1
        t elf_inline_count for i in
            t i elf_inline_range a > swap a <= and if drop i end
        end
    end
end

# The locals the code at the address sees (elf_local's numbers, the
# innermost first) and the frames its word has open there: the let
# frames of rbp's chain, or with none the cells its loops keep on the
# return stack * 65536.
[*, inlines:ElfInlines | address:int] -> [*, first:any, count:int | frames:any]
word elf_block_at
    let t a in
        t ElfInlines.blocks@
        let bs in
            bs da_len 5 / for i in
                bs i 5 * da_get a <= bs i 5 * 1 + da_get a > and if
                    bs i 5 * 3 + da_get bs i 5 * 4 + da_get bs i 5 * 2 + da_get ret
                end
            end
        end
        0 0 0
    end
end

[*, inlines:ElfInlines | i:int] -> [*, addr:ptr | len:int]
word elf_local_name let t i in t ElfInlines.vars@ i 5 * da_get t ElfInlines.vars@ i 5 * 1 + da_get end end

# Its type (for elf_type).
[*, inlines:ElfInlines | i:int] -> [* | type:any]
word elf_local_type let t i in t ElfInlines.vars@ i 5 * 2 + da_get end end

# Where it is: a DWARF expression.
[*, inlines:ElfInlines | i:int] -> [*, addr:ptr | len:int]
word elf_local_expr let t i in t ElfInlines.vars@ i 5 * 3 + da_get t ElfInlines.vars@ i 5 * 4 + da_get end end

# The entry at the address read: its unit and where the next one is (0 0:
# in no unit).
[*, inlines:ElfInlines, die:__ElfDie | at:ptr] -> [*, unit:ptr | next:ptr]
word __elf_unit_die
    let t d at in
        t ElfInlines.units@
        let us in
            us da_len 3 / for i in
                us i 3 * da_get at <= us i 3 * 1 + da_get at > and if
                    us i 3 * da_get d at us i 3 * 2 + da_get __elf_die ret
                end
            end
        end
        0 0
    end
end

# The type read into out: 0 when it is none this knows.  l2s's: int (a
# number), f64, u8 ... f32, char, a pointer, an
# array, a str (a struct of its len and ptr) and the program's structs, enums,
# sets of bits and variants.
[*, inlines:ElfInlines, out:ElfType | type:ptr] -> [* | ok:bool]
word elf_type
    let t out:ElfType ty in
        out ElfType.size 0 memset_bytes
        ty 0 == if 0 ret end
        t ElfInlines.stop@ __elf_die_new
        let d in
            defer d hfree end
            t d ty __elf_unit_die
            let u next in
                next 0 == if 0 ret end
                d __ElfDie.name@ __elf_text out.name_len! out.name!
                d __ElfDie.size@ out.size!
                d __ElfDie.type@ dup if u + end out.of!
                d __ElfDie.tag@
                match
                    [0x24] =>
                        d __ElfDie.enc@ match [4] => ELF_T_FLOAT [6] => ELF_T_CHAR [7] => ELF_T_UINT [_] => ELF_T_INT end
                        out.kind!
                    [0x0f] => ELF_T_PTR out.kind!
                    [0x13] =>
                        d __ElfDie.own@ if ELF_T_VARIANT else ELF_T_STRUCT end out.kind!
                        # (a variant's cases: after its tag, in one entry of their own)
                        d __ElfDie.own@ if t d t d next __elf_unit_die nip __elf_unit_die nip next! end
                        d __ElfDie.children@ if next out.first! end
                    [0x04] =>
                        d __ElfDie.own@ if ELF_T_BITS else ELF_T_ENUM end out.kind!
                        d __ElfDie.children@ if next out.first! end
                    [0x01] =>
                        ELF_T_ARRAY out.kind!
                        t d next __elf_unit_die 2drop d __ElfDie.count@ out.count!
                    [_] => 0 ret
                end
                1
            end
        end
    end
end

# The first struct, variant, enum or set of bits of that name, or whose name
# ends so (0: none).
[*, inlines:ElfInlines, name:ptr, name_len:int | ending:int] -> [* | type:ptr|0]
word __elf_type_by
    let t a n ending in
        t ElfInlines.stop@ __elf_die_new t ElfInlines.units@
        let d us in
            defer d hfree end
            us da_len 3 / for i in
                us i 3 * da_get
                let u in
                    d u 11 + us i 3 * 2 + da_get __elf_die
                    let p in
                        while p and-if p us i 3 * 1 + da_get < end do
                            p let at in
                                d p us i 3 * 2 + da_get __elf_die p!
                                d __ElfDie.tag@ is? [0x13 | 0x04] if
                                    d __ElfDie.name@ __elf_text a n ending if ends_with? else streq end if at ret end
                                end
                            end
                        end
                    end
                end
            end
        end
        0
    end
end

# The struct, variant, enum or set of bits of that name, for elf_type (0: none).
[*, inlines:ElfInlines, name:ptr | name_len:int] -> [* | type:ptr|0]
word elf_type_named 0 __elf_type_by end

# The first one whose name ends so (`.Color`: that of a file imported under a
# name), or 0.
[*, inlines:ElfInlines, end:ptr | end_len:int] -> [* | type:ptr|0]
word elf_type_ending 1 __elf_type_by end

# A struct's field read into out (its name, offset and, in of, its type), or
# an enum's name (in offset its value), a variant's case (the same, and of)
# and the next one's place, or 0 at the end; the first is at the struct's
# ElfType.first.
[*, inlines:ElfInlines, out:ElfType | at:ptr] -> [* | next:any]
word elf_field
    let t out:ElfType at in
        out ElfType.size 0 memset_bytes
        at 0 == if 0 ret end
        t ElfInlines.stop@ __elf_die_new
        let d in
            defer d hfree end
            t d at __elf_unit_die
            let u next in
                next 0 == if 0 ret end
                d __ElfDie.value@ out.offset!
                d __ElfDie.tag@ 0x28 == if d __ElfDie.name@ __elf_text out.name_len! out.name! next ret end
                d __ElfDie.tag@ 0x19 == if
                    # (the case's one field, and the end of its list)
                    out.offset@
                    let tag in
                        t out next elf_field next! tag out.offset!
                        t d next __elf_unit_die nip ret
                    end
                end
                d __ElfDie.tag@ 0x0d != if 0 ret end
                d __ElfDie.name@ __elf_text out.name_len! out.name!
                d __ElfDie.offset@ out.offset!
                d __ElfDie.type@ dup if u + end out.of!
                next
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  L2's labels
# ---------------------------------------------------------------------------

# The byte _XX (lowercase hex digits) at AT writes, or -1.
[*, addr:ptr, len:int | at:int] -> [* | byte:int]
word __elf_hex2
    let a n at in
        at 3 + n > if -1 ret end
        a at + u8@ 95 != if -1 ret end
        0 1
        let v k in
            while k 3 < do
                a at + k + u8@
                let c in
                    c is? [48..57] if
                        v 16 * c 48 - + v!
                    else
                        c is? [97..102] not if -1 ret end
                        v 16 * c 87 - + v!
                    end
                end
                1 k+!
            end
            v
        end
    end
end

[* | byte:int] -> [* | bool]
word __elf_alnum?
    let b in
        b is? [48..57] if 1 ret end
        b is? [65..90] if 1 ret end
        b is? [97..122]
    end
end

# The bytes of a UTF-8 character that starts with the byte (from 0xc2 on).
[* | byte:int] -> [* | n:int]
word __elf_need
    dup 224 < if drop 2 ret end
    240 < if 3 ret end
    4
end

# Whether the N bytes at SEQ are one well-formed UTF-8 character (of 2 to
# 4 bytes).
[*, seq:ptr | n:int] -> [* | bool]
word __elf_utf8?
    let s n in
        s u8@ __elf_need
        n != if 0 ret end
        s u8@ 244 > if 0 ret end
        s u8@ s 1 + u8@
        let b0 b1 in
            b0 224 == b1 160 < and if 0 ret end
            b0 237 == b1 159 > and if 0 ret end
            b0 240 == b1 144 < and if 0 ret end
            b0 244 == b1 143 > and if 0 ret end
        end
        1
    end
end

# The bytes of a UTF-8 character _XX writes from AT on (BYTE the first),
# into SEQ: as many as are there (up to NEED, each from 0x80 to 0xbf), and
# where the text after them starts.
[*, addr:ptr, len:int, at:int, byte:int, seq:ptr | need:int] -> [*, got:int | follow:int]
word __elf_seq
    let a n at b seq need in
        seq b u8! 1 at 3 +
        let got_ follow in
            while got_ need < do
                a n follow __elf_hex2
                dup 128 < over 191 > or if drop got_ follow ret end
                seq got_ + swap u8!
                1 got_+! 3 follow+!
            end
            got_ follow
        end
    end
end

# The source name of a word label (w_NAME, the bytes of NAME's UTF-8 other
# than ASCII letters, digits and _ written _XX: one ASCII byte, or a whole
# character's), or the symbol itself; a register body wr_NAME (-O3's) is
# the word too.  A new string.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word elf_word_name
    2dup "wr_" starts_with? if
        3 - swap 3 + swap
    else
        2dup "w_" starts_with? not if str_copy ret end
        2 - swap 2 + swap
    end
    0 over 1 + strbuf_new 8 alloc
    let a n at sb seq in
        while at n < do
            a n at __elf_hex2 0
            let b done_ in
                b 0 >= b 128 < and b __elf_alnum? not and b 95 != and if
                    sb b strbuf_append_char sb!
                    3 at+!
                    1 done_!
                end
                done_ not b 194 >= and if
                    b __elf_need
                    let need in
                        a n at b seq need __elf_seq
                        let got follow in
                            got need == if
                                seq got __elf_utf8? if
                                    sb seq got strbuf_append sb!
                                    follow at!
                                    1 done_!
                                end
                            end
                        end
                    end
                end
                done_ not if
                    sb a at + u8@ strbuf_append_char sb!
                    1 at+!
                end
            end
        end
        seq 8 free
        sb strbuf_detach
    end
end
