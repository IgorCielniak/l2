# The compiler's own assembler (--backend native) against NASM, for the
# compiler under test (support.sl's compiler-path):
#
# * Executables: each test program's executable, as the own assembler and
#   ELF writer lay it out, has the .text NASM makes of the program's
#   assembly (-f bin, the sections at the executable's addresses).
# * The same with the jumps sized as the own assembler does by default (in some ten
#   passes, where NASM's take hundreds: beside an `align` it can settle another
#   way), with each jump's size told to NASM.
# * Objects: each program as an object (--artifact obj) has the same code,
#   data and relocations with --backend native as with --backend nasm.
# * Instructions: random instructions, in an :asm word, encode as NASM's.
#
# The programs are tests/*.sl, tests/*/*.sl, examples/*.sl and
# tools/bench/runtime/*.sl, split between 8 tests of each kind (which run at
# once) by a hash of their paths.  A program the own assembler leaves to nasm (`cannot read ...` as
# `wrt ..plt`, as designed), or that does not build with nasm either, is
# not compared; nor is a program with externs for its executable (ld links
# it); more than half of a test's programs must be compared.  A failure
# lists every program that differs, and how.  The executables and objects
# are compared byte for byte only with NASM 2.x (nasm-reference?: the own
# assembler's encodings are NASM 2.16's), else skipped; the random
# instructions with any nasm (`xchg a, b` of two registers may be NASM's
# `xchg b, a`, which NASM 3 writes the other way round).
#
#   selfhost/l2s tools/l2tests/test_own_asm.sl -o build/l2tests/test_own_asm
#   build/l2tests/test_own_asm
#   L2_OWN_ASM_SEED=7 L2_OWN_ASM_COUNT=10000 build/l2tests/test_own_asm 'random*'
#
# (L2_OWN_ASM_SEED and L2_OWN_ASM_COUNT choose the random instructions:
# seed 1 and 3000 by default; L2_OWN_ASM_SHOW how many differences a
# failure shows, 10 by default.)
#
# L2_OWN_ASM_LARGE=0 (tools/matrix/main.sl's --changed) leaves out the objects
# with more than LARGE bytes of code: nasm's time grows with the square of
# their size, and these few take most of it.

import ./asm_support.sl
import encoding.sl
import lang/short_circuit.sl

# What comparing one program gave: not compared, the same, or different
# (with what differs).
const CMP_SKIP 0
const CMP_OK 1
const CMP_BAD 2
const CMP_LEFT 3            # a large object left out

# The number of tests each kind of program comparison is split into (the
# shards: shard-of).
const SHARDS 8

# The .text size from which an object is a large one (L2_OWN_ASM_LARGE).
const LARGE 100000

# ---------------------------------------------------------------------------
#  The programs
# ---------------------------------------------------------------------------

# Adds DIR/*.sl (as glob matches them: not the names starting with a dot)
# as absolute paths, in the directory's order (none when DIR is not a
# directory).
[*, sl:List(str), dir:ptr | dir_len:int] -> [* | sl:List(str)]
word add-sl-into
    let sl d dn in
        d dn root-path listdir ignore let dl in
            dl dl_len for j in
                j dl swap dl_name
                2dup ".sl" ends_with? 2 pick u8@ '.' != and if
                    d dn "/" str_cat 2swap str_cat root-path sl -rot strlist_push sl!
                else 2drop end
            end
            dl dl_free
            sl
        end
    end
end

# Adds DIR/*.sl in name order.
[*, sl:List(str), dir:ptr | dir_len:int] -> [* | sl:List(str)]
word add-sl
    let sl d dn in
        sl strlist_new d dn add-sl-into strlist_sort strlist_extend
    end
end

# The programs compared: tests/*.sl, tests/*/*.sl, examples/*.sl and
# tools/bench/runtime/*.sl, each pattern's paths in order.
[*] -> [* | sl:List(str)]
word programs
    strlist_new "tests" add-sl
    strlist_new
    "tests" root-path listdir ignore
    let sl subs dl in
        dl dl_len for j in
            j dl swap dl_name
            over u8@ '.' != if
                "tests/" 2swap str_cat subs -rot add-sl-into subs!
            else 2drop end
        end
        dl dl_free
        sl subs strlist_sort strlist_extend
    end
    "examples" add-sl "tools/bench/runtime" add-sl
end

# The path relative to the root.
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word rel root "/" str_cat strip_prefix drop end

# ---------------------------------------------------------------------------
#  Builds
# ---------------------------------------------------------------------------

# The jumps of the loops where they fall: the own assembler keeps them off
# 32-byte boundaries, which NASM is not told.
[* | cmd:ptr] -> [* | cmd:ptr]
word unplaced "L2_IR_OFF" "ir_place_jumps" cmd_env end

# What L2_JUMPS is for the own assembler (see l2s_asm.sl): NASM's own passes, or
# its own with the jumps' sizes written to a file.
global g_jumps
global g_jumps_n
[* | value:str] -> [*]
word jumps-as g_jumps_n! g_jumps! end
[*] -> [* | value:str]
word jumps g_jumps @ g_jumps_n @ end

# Runs the compiler under test, with the target's settings, as
# `SOURCE --no-cache FLAGS -o OUT --temp-dir TEMP` (FLAGS split at spaces):
# code, out and err give what it did.
[*, source:ptr, source_len:int, flags:ptr, flags_len:int, out:ptr, out_len:int, temp:ptr | temp_len:int] -> [*]
word build
    let s sn f fn o on t tn in
        l2s target-env unplaced "L2_JUMPS" jumps cmd_env s sn cmd_arg "--no-cache" cmd_arg f fn args
        "-o" cmd_arg o on cmd_arg "--temp-dir" cmd_arg t tn cmd_arg run
    end
end

# Why the last build's own assembler left it to nasm ("" when it did not):
# the stdout line "[info] backend ...: WHY; using nasm".
[*] -> [*, addr:ptr | len:int]
word fell-back
    out lines
    let sl in
        sl strlist_len for j in
            j sl swap strlist_get
            2dup "[info] backend " starts_with? 2 pick 2 pick "; using nasm" ends_with? and if
                2dup ": " index_of 2 + let a n i in
                    a i + n i - 12 - ret
                end
            else 2drop end
        end
        ""
    end
end

# The text without white space at its ends, its last 300 bytes at most.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word tail-300 trim dup 300 > if 300 - + 300 end end

# Builds the source with --backend native (and the flags) into OUT: CMP_OK
# when the own assembler built it; CMP_SKIP when it is not compared (the
# program does not build with nasm either, or the own assembler does not
# take its syntax, `cannot read ...` as `wrt ..plt`, and nasm builds it, as
# designed); else CMP_BAD and what is wrong.
[*, source:ptr, source_len:int, flags:ptr, flags_len:int, out:ptr, out_len:int, tmp:ptr | tmp_len:int] -> [*, why:ptr, why_len:int | kind:int]
word own-build
    let s sn f fn o on t tn in
        s sn f fn " --backend native" str_cat o on t tn "build-native" path_join build
        code 0 == o on exists? and if
            fell-back
            dup 0 == if CMP_OK ret end
            2dup "cannot read" starts_with? if CMP_SKIP ret end
            "own assembler: " 2swap str_cat CMP_BAD ret
        end
        out+err
        let why whyn in
            s sn f fn " --backend nasm" str_cat t tn "nasm-build" path_join
            t tn "build-nasm" path_join build
            code 0 != t tn "nasm-build" path_join exists? not or if "" CMP_SKIP ret end
            "builds with nasm, not native: " why whyn tail-300 str_cat CMP_BAD
        end
    end
end

# ---------------------------------------------------------------------------
#  ELF files
# ---------------------------------------------------------------------------

# The address of section header i of the ELF64 file at data.
[*, data:ptr | i:int] -> [* | header:any]
word elf-header 64 * over 40 + @ + + end

# The section's name.
[*, data:ptr | header:ptr] -> [*, addr:ptr | len:int]
word elf-name
    let d h in
        d d dup 62 + u16@ elf-header 24 + @ + h u32@ +
        dup strlen
    end
end

# The header of the section of that name, or 0 when there is none.
[*, data:ptr, name:ptr | name_len:int] -> [* | header:any]
word elf-section
    let d nm nmn in
        0 d 60 + u16@ for j in
            j d swap elf-header
            d over elf-name nm nmn streq if nip else drop end
        end
    end
end

# The bytes of the section of that name (none when there is no such
# section).
[*, data:ptr, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word elf-body
    2 pick -rot elf-section
    dup 0 == if 2drop "" ret end
    let d h in d h 24 + @ + h 32 + @ end
end

# The name of symbol k of the symbol table (a section symbol's is its
# section's name).
[*, data:ptr, symtab:ptr | k:int] -> [*, addr:ptr | len:int]
word elf-symbol
    let d st k in
        d st 24 + @ + k 24 * +
        let sym in
            sym 4 + u8@ 15 band 3 == if
                d d sym 6 + u16@ elf-header elf-name ret
            end
            sym u32@ dup 0 == if drop "" ret end
            d d st 40 + u32@ elf-header 24 + @ + + dup strlen
        end
    end
end

# The relocations of the object's .text and .data as "(SECTION, OFFSET,
# TYPE, SYMBOL, ADDEND)" strings, sorted; an R_X86_64_PLT32 (4) is written
# as R_X86_64_PC32 (2), as a call may be either.
[* | data:ptr] -> [* | sl:List(str)]
word elf-relocs
    strlist_new
    let d sl in
        2 for j in
            j match [0] => ".text" [_] => ".data" end
            let sec secn in
                d ".rela" sec secn str_cat elf-section
                dup if
                    let rela in
                        rela 32 + @ 24 / for k in
                            k d rela 24 + @ + swap 24 * +
                            let r in
                                r 8 + @ 4294967295 band dup 4 == if drop 2 end
                                let type in
                                    "(" sec secn str_cat ", 0x" str_cat r @ int>hex str_cat
                                    ", " str_cat type int>s str_cat ", " str_cat
                                    d d ".symtab" elf-section r 8 + @ 32 shr elf-symbol str_cat
                                    ", " str_cat r 16 + @ int>s str_cat ")" str_cat
                                    sl -rot strlist_push sl!
                                end
                            end
                        end
                    end
                else drop end
            end
        end
        sl strlist_sort
    end
end

# The first index at which the two byte strings differ (the shorter one's
# length when one starts the other).
[*, a:ptr, a_len:int, b:ptr | b_len:int] -> [* | i:int]
word first-diff
    let a an b bn in
        an bn min
        dup for j in
            j dup a + u8@ over b + u8@ != if nip ret end drop
        end
    end
end

# At most n bytes of the string from index i, in hexadecimal.
[*, addr:ptr, len:int, i:int | n:int] -> [*, addr:ptr | len:int]
word hex-at
    let a an i n in
        i an min a + an i - 0 max n min to_hex
    end
end

# ---------------------------------------------------------------------------
#  The comparisons
# ---------------------------------------------------------------------------

# Whether the two string lists hold the same strings in the same order.
[*, a:ptr | b:ptr] -> [* | bool]
word strlists=
    let a b in
        a strlist_len b strlist_len != if 0 ret end
        a strlist_len for j in
            j dup a swap strlist_get rot b swap strlist_get streq not if 0 ret end
        end
        1
    end
end

# Adds to OUT at most n strings of FROM that OTHER does not have.
[*, from:ptr, other:ptr, out:ptr | n:int] -> [* | out:ptr]
word add-missing
    let from other o n in
        from strlist_len for j in
            j n 0 > if
                from swap strlist_get other 2 pick 2 pick strlist_contains? if 2drop else
                    o -rot strlist_push o! -1 n+!
                end
            else drop end
        end
        o
    end
end

# Whether the object is a large one and those are left out.
[*, path:ptr | len:int] -> [* | bool]
word large-left-out?
    "L2_OWN_ASM_LARGE" getenv not if 2drop 2drop 0 ret end
    "0" streq not if 2drop 0 ret end
    file_read ignore drop ".text" elf-body LARGE > nip
end

# Whether the program's object (--artifact obj) has the same code, data (.rodata too) and
# relocations with --backend native as with --backend nasm.
[*, source:ptr, source_len:int, tmp:ptr | tmp_len:int] -> [*, why:ptr, why_len:int | kind:int]
word compare-object
    let s sn t tn in
        "nasm" jumps-as s sn "--artifact obj" t tn "own.o" path_join t tn own-build
        dup CMP_OK != if ret end
        drop 2drop
        t tn "own.o" path_join large-left-out? if "" CMP_LEFT ret end
        s sn "--artifact obj --backend nasm" t tn "nasm.o" path_join t tn "build-nasm" path_join build
        code 0 != t tn "nasm.o" path_join exists? not or if
            "builds with native, not nasm: " out+err tail-300 str_cat CMP_BAD ret
        end
        t tn "nasm.o" path_join file_read ignore t tn "own.o" path_join file_read ignore
        let a an b bn in
            a ".text" elf-body b ".text" elf-body
            let x xn y yn in
                x xn y yn streq not if
                    x xn y yn first-diff
                    let i in
                        ".text differs at 0x" i int>hex str_cat ": nasm " str_cat
                        x xn i 10 hex-at str_cat " own " str_cat y yn i 10 hex-at str_cat
                        CMP_BAD ret
                    end
                end
            end
            a ".data" elf-body b ".data" elf-body streq not if ".data differs" CMP_BAD ret end
            a ".rodata" elf-body b ".rodata" elf-body streq not if ".rodata differs" CMP_BAD ret end
            a elf-relocs b elf-relocs
            let ra rb in
                ra rb strlists= if "" CMP_OK ret end
                strlist_new
                let diff in
                    ra rb diff 2 add-missing rb ra rot 2 add-missing
                    ", " join "relocations differ: [" 2swap str_cat "]" str_cat CMP_BAD
                end
            end
        end
    end
end

# The program's assembly (--emit-asm), or "" when it does not compile.
[*, source:ptr, source_len:int, tmp:ptr | tmp_len:int] -> [*, addr:ptr | len:int]
word emit-asm
    let s sn t tn in
        l2s target-env unplaced s sn cmd_arg "--no-cache" cmd_arg "--emit-asm" cmd_arg "-o" cmd_arg
        t tn "p.asm" path_join cmd_arg run
        code 0 != if "" ret end
        t tn "p.asm" path_join file_read if 2drop "" end
    end
end

# The program's assembly for `nasm -f bin`, as the compiler runs NASM: bits
# 64, smartalign's p6 alignment, its .text, .rodata, .data and .bss at the
# executable's addresses (data) and aligned to 1, without .note sections,
# globals and externs.
[*, asm:ptr, asm_len:int, data:ptr | data_len:int] -> [*, addr:ptr | len:int]
word nasm-asm
    drop
    let a an d in
        1024 strbuf_new "bits 64\n%use smartalign\nalignmode p6\n" strbuf_append
        a an lines
        let sb sl in
            sl strlist_len for j in
                j sl swap strlist_get
                2dup trim to_lower
                let l ln lo lon in
                    ".rodata" ".bss" ".data" ".text" 4 for
                        let nm nmn in
                            lo lon "section " nm nmn str_cat starts_with? if
                                "section " nm nmn str_cat " start=" str_cat
                                # (one the executable leaves out, empty: after its code)
                                d nm nmn elf-section dup if 16 + @
                                else drop d ".text" elf-section dup 16 + @ swap 32 + @ + end int>s str_cat
                                nm nmn ".bss" streq if " nobits" str_cat end
                                " align=1" str_cat ln! l!
                            end
                        end
                    end
                    lo lon "section .note" starts_with?
                    lo lon "global " starts_with? or
                    lo lon "extern " starts_with? or if "" ln! l! end
                    sb l ln strbuf_append 10 strbuf_append_char sb!
                end
            end
            sb strbuf_detach
        end
    end
end

# Whether a line of the assembly starts with "extern " (any case, after
# white space).
[*, asm:ptr | asm_len:int] -> [* | bool]
word has-extern?
    lines
    let sl in
        sl strlist_len for j in
            j sl swap strlist_get ltrim to_lower "extern " starts_with? if 1 ret end
        end
        0
    end
end

# Whether the executable d has the .text NASM makes of the assembly a.
[*, asm:ptr, asm_len:int, data:ptr, data_len:int, tmp:ptr | tmp_len:int] -> [*, why:ptr, why_len:int | kind:int]
word compare-text
    let a an d dn t tn in
        d ".text" elf-section
        let h in
            d h 24 + @ + h 32 + @
            a an d dn nasm-asm t tn "x.asm" path_join 2swap file_write ignore
            "nasm" cmd_new "-f" cmd_arg "bin" cmd_arg t tn "x.asm" path_join cmd_arg
            "-o" cmd_arg t tn "x.bin" path_join cmd_arg run
            code 0 != if 2drop "nasm: " err dup 2000 min nip str_cat CMP_BAD ret end
            t tn "x.bin" path_join file_read ignore h 32 + @ min
            let x xn y yn in
                y yn x xn streq if "" CMP_OK ret end
                y yn x xn first-diff
                dup yn xn min < if
                    let i in
                        "first difference at .text+0x" i int>hex str_cat ": nasm " str_cat
                        y yn i 12 hex-at str_cat " own " str_cat x xn i 12 hex-at str_cat
                    end
                else
                    drop "lengths differ: nasm " yn int>s str_cat " own " str_cat xn int>s str_cat
                end
                CMP_BAD
            end
        end
    end
end

# Whether the own assembler's executable of the program has the .text NASM
# makes of its assembly (not compared: a program with externs, which ld
# links).
[*, source:ptr, source_len:int, tmp:ptr | tmp_len:int] -> [*, why:ptr, why_len:int | kind:int]
word compare-exe
    let s sn t tn in
        s sn t tn emit-asm
        let a an in
            an 0 == a an has-extern? or if "" CMP_SKIP ret end
            "nasm" jumps-as s sn "" t tn "p" path_join t tn own-build
            dup CMP_OK != if ret end
            drop 2drop
            a an t tn "p" path_join file_read ignore t tn compare-text
        end
    end
end

# The assembly with the size told at each jump, a digit of sizes for each in their
# order (2: short), and how many there were.
[*, asm:ptr, asm_len:int, sizes:ptr | sizes_len:int] -> [*, addr:ptr, len:int | jumps:int]
word with-sizes
    0 let a an z zn k in
        an 1024 + strbuf_new a an lines let sb sl in
            sl strlist_len for i in
                sl i strlist_get let l ln in
                    # (`jmp NAME`, `jcc NAME`; not through a register or memory)
                    l ln ltrim let t tn in
                        t tn ' ' index_of_byte let at in
                            tn 1 > and-if t u8@ 'j' == end and-if at 0 > end and-if t at ':' index_of_byte 0 < end
                            and-if t at + 1 + u8@ '[' != end
                            and-if t at + 1 + tn at - 1 - split_ws 0 strlist_get "rax rcx rdx rbx rsp rbp rsi rdi r8 r9 r10 r11 r12 r13 r14 r15 short near qword" split_ws -rot strlist_contains? not end
                            if
                                k zn < if
                                    sb t at strbuf_append z k + u8@ '2' == if " short" else " near" end strbuf_append
                                    t at + tn at - strbuf_append 10 strbuf_append_char drop
                                end
                                1 k+!
                            else
                                sb l ln strbuf_append 10 strbuf_append_char drop
                            end
                        end
                    end
                end
            end
            sb strbuf_detach k
        end
    end
end

# The same with the jumps sized as they are by default, where that gives another
# program than NASM's passes: NASM, told each jump's size, makes the same bytes.
[*, source:ptr, source_len:int, tmp:ptr | tmp_len:int] -> [*, why:ptr, why_len:int | kind:int]
word compare-sized
    let s sn t tn in
        s sn t tn emit-asm
        let a an in
            an 0 == a an has-extern? or if "" CMP_SKIP ret end
            "nasm" jumps-as s sn "" t tn "n" path_join t tn own-build
            dup CMP_OK != if ret end
            drop 2drop
            "to:" t tn "sizes" path_join str_cat jumps-as s sn "" t tn "p" path_join t tn own-build
            dup CMP_OK != if ret end
            drop 2drop
            t tn "p" path_join file_read ignore t tn "n" path_join file_read ignore
            let d dn m mn in
                d dn m mn streq if "" CMP_OK ret end
                a an t tn "sizes" path_join file_read ignore
                let z zn in
                    z zn with-sizes zn != if 2drop "other jumps in the assembly than in the program" CMP_BAD ret end
                    d dn t tn compare-text
                end
            end
        end
    end
end

# The shard (0 .. SHARDS-1) of a program: a hash of its path from the root,
# so that a program stays in its shard when others come and go.
[*, path:ptr | path_len:int] -> [* | shard:int]
word shard-of
    rel 0 let a n h in
        n for j in j a + u8@ h 31 * + h! end
        h 1 shr SHARDS %
    end
end

# Compares the programs of the shard (shard-of) with fn, each in a new
# directory of its own: the test fails listing those that differ, or when
# no more than half of them were compared.
[*, shard:any | fn:ptr(source:ptr source_len:int tmp:ptr tmp_len:int -> why:ptr why_len:int kind:any)] -> [*]
word check-programs
    let shard fn in
        programs 0 0 256 strbuf_new
        let sl total_ ok sb in
            sl strlist_len 100 assert>
            sl strlist_len for j in
                j dup sl swap strlist_get shard-of shard == if
                    1 total_+!
                    dup int>s scratch-path 2dup mkdir_p ignore
                    let i t tn in
                        sl i strlist_get 2dup t tn fn call
                        match
                            [CMP_OK] => 2drop 2drop 1 ok+!
                            [CMP_LEFT] => 2drop 2drop -1 total_+!
                            [CMP_BAD] => 2swap rel sb -rot strbuf_append ": " strbuf_append -rot strbuf_append 10 strbuf_append_char drop
                            [_] => 2drop 2drop
                        end
                        t tn rm_tree ignore
                    end
                else drop end
            end
            sb strbuf_str "" assert-str=
            # (most are the own assembler's: a program it gives to nasm is not compared)
            ok total_ 2 / assert>
        end
    end
end

# ---------------------------------------------------------------------------
#  Random instructions
# ---------------------------------------------------------------------------

# Each line's bytes as NASM assembles it (bits 64), read from its listing:
# a dyn_arr of strbufs, one a line (the test fails when nasm does not
# assemble the lines).
[*, sl:List(str), tmp:ptr | tmp_len:int] -> [* | bytes:ptr]
word listing-bytes
    let sl t tn in
        t tn "x.asm" path_join "bits 64\n" sl "\n" join str_cat "\n" str_cat file_write ignore
        "nasm" cmd_new "-f" cmd_arg "bin" cmd_arg t tn "x.asm" path_join cmd_arg
        "-o" cmd_arg t tn "x.bin" path_join cmd_arg "-l" cmd_arg t tn "x.lst" path_join cmd_arg run
        code 0 != if err dup 3000 min nip fail-test end
        sl strlist_len da_new
        sl strlist_len for 16 strbuf_new da_push end
        t tn "x.lst" path_join file_read ignore lines
        let out ls in
            ls strlist_len for j in
                j ls swap strlist_get split_ws
                let parts in
                    parts strlist_len 3 >= and-if parts 0 strlist_get digits? end if
                        parts 0 strlist_get parse_int drop 2 -
                        dup 0 >= over sl strlist_len < and if
                            parts 2 strlist_get unbracket from_hex if
                                let i b bn in out i da_get b bn strbuf_append drop end
                            else 2drop drop end
                        else drop end
                    end
                    parts strlist_free
                end
            end
            out
        end
    end
end

# Whether the string is one or more decimal digits.
[*, addr:ptr | len:int] -> [* | bool]
word digits?
    let a n in
        n 0 == if 0 ret end
        n for j in j a + u8@ is_digit? not if 0 ret end end
        1
    end
end

# The listing's bytes field without the "-" at its end and without the brackets
# and parentheses NASM puts around relocated values.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word unbracket
    while 2dup "-" ends_with? do 1 - end
    "[" "" replace "]" "" replace "(" "" replace ")" "" replace
end

# The lines with `xchg A, B` of two registers written `xchg B, A` (a new
# list).
[* | sl:List(str)] -> [* | sl:List(str)]
word swap-xchg
    strlist_new
    let sl o in
        sl strlist_len for j in
            j sl swap strlist_get
            2dup "xchg " starts_with? if
                2dup 5 - swap 5 + swap ", " split
                let a n ops in
                    ops strlist_len 2 == and-if
                        ops 0 strlist_get reg? ops 1 strlist_get reg? and
                    end
                    if
                        "xchg " ops 1 strlist_get str_cat ", " str_cat ops 0 strlist_get str_cat
                    else a n end
                end
            end
            o -rot strlist_push o!
        end
        o
    end
end

# Whether the name is one of the general registers (R64, R32, R16, R8).
[*, addr:ptr | len:int] -> [* | bool]
word reg?
    let a n in
        _ra_r64 @ a n strlist_contains? _ra_r32 @ a n strlist_contains? or
        _ra_r16 @ a n strlist_contains? or _ra_r8 @ a n strlist_contains? or
    end
end

# The lines (in an :asm word built as an object with each backend) whose
# own encoding is not NASM's, as "LINE: nasm HEX own HEX" lines (after
# one of another length, the rest are out of step); or why they could not
# be compared.  `xchg a, b` of two registers may be NASM's `xchg b, a` (the
# same operation: NASM 3 encodes it the other way round from NASM 2).
[*, sl:List(str), tmp:ptr | tmp_len:int] -> [* | bad:ptr]
word compare-instructions
    let sl t tn in
        sl t tn listing-bytes
        sl swap-xchg t tn listing-bytes
        strlist_new
        let ref alt bad_ in
            t tn "probe.sl" path_join
            ":asm __own_asm_probe {\n" sl "\n    " join "    " 2swap str_cat str_cat "\n}\n;\nword main 0 end\n" str_cat
            file_write ignore
            2 for j in
                j match [0] => "native" [_] => "nasm" end
                let b bn in
                    t tn "probe.sl" path_join "--artifact obj -O0 --no-dce --backend " b bn str_cat
                    t tn b bn ".o" str_cat path_join t tn "build-" b bn str_cat path_join build
                    code 0 != if bad_ "(build) " b bn str_cat ": " str_cat out+err tail-300 str_cat strlist_push ret end
                    fell-back dup if "(own assembler) " 2swap str_cat bad_ -rot strlist_push ret end 2drop
                end
            end
            t tn "nasm.o" path_join file_read ignore drop ".text" elf-body
            t tn "native.o" path_join file_read ignore drop ".text" elf-body
            64 strbuf_new
            ref da_len for j in j ref swap da_get strbuf_str strbuf_append end
            strbuf_str
            let nt ntn own ownn want wantn in
                nt ntn want wantn index_of
                dup 0 < if drop bad_ "(nasm) the probe's bytes are not in NASM's object" strlist_push ret end
                let offset in
                    sl strlist_len for i in
                        ref i da_get strbuf_str alt i da_get strbuf_str
                        let w wn x xn in
                            own offset + ownn offset - 0 max wn min
                            let g gn in
                                g gn w wn streq g gn x xn streq or not if
                                    bad_ sl i strlist_get ": nasm " str_cat w wn to_hex str_cat
                                    " own " str_cat g gn to_hex str_cat strlist_push bad_!
                                end
                            end
                            wn offset+!
                        end
                    end
                end
            end
            bad_
        end
    end
end

# The first n strings of the list, a line each, and how many there are in
# all.
[*, sl:List(str) | n:int] -> [*, addr:ptr | len:int]
word show-lines
    let sl n in
        "" sl strlist_len n min for j in j sl swap strlist_get str_cat "\n" str_cat end
        "(" str_cat sl strlist_len int>s str_cat " in all)\n" str_cat
    end
end

# ---------------------------------------------------------------------------
#  The tests
# ---------------------------------------------------------------------------

# Skips the test when nasm is not installed.
[*] -> [*]
word need-nasm "nasm" have? not if "nasm is not installed" skip-test end end

@timeout 1800000
test-each "objects are nasm's" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 )
    compiler-path "the compiler under test" require
    need-nasm require-nasm-reference
    &compare-object check-programs
end

@timeout 1800000
test-each "text is nasm's" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 )
    compiler-path "the compiler under test" require
    need-nasm require-nasm-reference
    &compare-exe check-programs
end

@timeout 1800000
test-each "text is nasm's with the jumps' sizes told" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 )
    compiler-path "the compiler under test" require
    need-nasm require-nasm-reference
    &compare-sized check-programs
end

@timeout 600000
test "random instructions"
    compiler-path "the compiler under test" require
    need-nasm
    "L2_OWN_ASM_SEED" 1 env-int "L2_OWN_ASM_COUNT" 3000 env-int random-instructions
    scratch compare-instructions
    dup strlist_len if "L2_OWN_ASM_SHOW" 10 env-int show-lines fail-test else drop end
end

# ---------------------------------------------------------------------------
#  NASM's syntax, read as NASM reads it (no nasm needed)
# ---------------------------------------------------------------------------

# Builds the program text (as the scratch directory's n.sl) with --backend
# native and the flags into the scratch directory's n: code, out and err
# give what it did.
[*, source:ptr, source_len:int, flags:ptr | flags_len:int] -> [*]
word native-build
    let s sn f fn in
        "n.sl" s sn write-scratch
        let p pn in
            l2s target-env p pn cmd_arg "--no-cache --backend native --no-stack-check" args
            f fn args "-o" cmd_arg "n" scratch-path cmd_arg "--temp-dir" cmd_arg scratch cmd_arg run
        end
    end
end

# The program built by the own assembler alone (the test fails when it
# leaves any of it to nasm), run: its output.
[*, source:ptr | source_len:int] -> [*, addr:ptr | len:int]
word native-run
    "--no-asm-opt" native-build
    code 0 != if "the build failed: " out+err str_cat fail-test end
    fell-back dup if "the own assembler left it to nasm: " 2swap str_cat fail-test else 2drop end
    "n" scratch-path cmd_new run out
end

# An :asm word pushing the value of each expression of the list (a line
# starting with % is a preprocessor line, as it is), and a main printing
# the values, the last first.
[* | sl:List(str)] -> [*, addr:ptr | len:int]
word value-program
    0
    let sl n in
        "import stdlib.sl\n:asm zz {\n"
        sl strlist_len for j in
            j sl swap strlist_get
            dup 0 > and-if over u8@ '%' == end if
                str_cat "\n" str_cat
            else
                1 n+!
                "    mov rax, " 2swap str_cat "\n    sub r12, 8\n    mov [r12], rax\n" str_cat str_cat
            end
        end
        "}\n;\nword main zz " str_cat n int>s str_cat " for puti cr end 0 end\n" str_cat
    end
end

test "xchg eax, eax zero-extends (not 90, a nop)"
    compiler-path "the compiler under test" require
    "import stdlib.sl\n:asm zz {\n    mov rax, -1\n    xchg eax, eax\n    sub r12, 8\n    mov [r12], rax\n}\n;\nword main zz puti cr 0 end\n"
    native-run "4294967295\n" assert-str=
end

test "a label defined again where it is: taken, as nasm takes it"
    compiler-path "the compiler under test" require
    "import stdlib.sl\n:asm zz {\n    jmp foo\nfoo:\nbar:\nfoo:\n    mov rax, 7\n    sub r12, 8\n    mov [r12], rax\n}\n;\nword main zz puti cr 0 end\n"
    native-run "7\n" assert-str=
end

test "a label defined again elsewhere: left to nasm, which refuses it"
    compiler-path "the compiler under test" require
    need-nasm
    "import stdlib.sl\n:asm zz {\nfoo:\n    nop\nfoo:\n    ret\n}\n;\nword main zz 0 end\n"
    "--no-asm-opt" native-build
    code 0 assert!=
    fell-back "the label foo is defined twice" assert-str=
end

test "expressions: precedence, %define from its line on, escapes in `...` constants"
    compiler-path "the compiler under test" require
    strlist_new
    "%define ZV 1" strlist_push "ZV" strlist_push "%define ZV 2" strlist_push "ZV" strlist_push
    "2*-3" strlist_push "1<<2+1" strlist_push "1<<2*3" strlist_push "1 << 3 << 2" strlist_push
    "10-2-3" strlist_push "2*3+4*5" strlist_push "(1+2)*(3+4)" strlist_push "-(2*3)" strlist_push
    "`\\n`" strlist_push "`\\x41\\x4`" strlist_push "`\\101\\7`" strlist_push "`\\u00e9`" strlist_push
    "`a\\`b`" strlist_push
    value-program native-run
    "6447201\n43459\n1857\n1089\n10\n-6\n21\n26\n5\n32\n64\n8\n-6\n2\n1\n" assert-str=
end

# (r15: a %define goes on past its word, and the start code after it names
# rax, rcx, rdx, rsi, rdi and r8 to r11)
test "a line read before: read again after a %define of a word in it, in .text only"
    compiler-path "the compiler under test" require
    strlist_new
    "7" strlist_push "r15" strlist_push "7" strlist_push "r15" strlist_push "%define r15 5" strlist_push
    "7" strlist_push "r15" strlist_push "r15" strlist_push "%define r15 6" strlist_push "r15" strlist_push "7 ; r15" strlist_push
    "`;`" strlist_push "`;`" strlist_push
    value-program ":asm zz {\n" ":asm zz {\n    mov r15, 9\n" replace
    native-run "59\n59\n7\n6\n5\n5\n7\n9\n7\n9\n7\n" assert-str=
    "import stdlib.sl\n:asm zz {\n    inc rax\n    inc rax\n    section .data\n    inc rax\n    section .text\n}\n;\nword main zz 0 end\n"
    "--no-asm-opt" native-build
    fell-back "instruction outside .text" contains? assert-true
end

test "a %define's value with equ in it makes its line an equ"
    compiler-path "the compiler under test" require
    "import stdlib.sl\n:asm zz {\n%define MKEQ EQU\nzk MKEQ 41\n    mov rax, zk + 1\n    sub r12, 8\n    mov [r12], rax\n}\n;\nword main zz puti cr 0 end\n"
    native-run "42\n" assert-str=
end

test "NAME equ LABEL: the name is a label where the label is"
    compiler-path "the compiler under test" require
    "import stdlib.sl\n:asm zz {\n    jmp zb\n    mov rax, 1\nza:\n    mov rax, 42\n    sub r12, 8\n    mov [r12], rax\nzb equ za\n}\n;\nword main zz puti cr 0 end\n"
    native-run "42\n" assert-str=
end

# Strings and alignments in .data (zq, 16-aligned), and a main printing
# its first 57 bytes, one a line.
[*] -> [*, addr:ptr | len:int]
word data-program
    "import stdlib.sl\nword __d\n"
    "    \"align 16\" ct-output-append-data\n" str_cat
    "    \"zq: db `\\\\101\\\\x7g\\\\x\\\\u00e9\\\\U0001F600\\\\400\\\\777\\\\8\\\\e\\\\?`, 0\" ct-output-append-data\n" str_cat
    "    \"dd 'abcde'\" ct-output-append-data\n" str_cat
    "    \"dw `abc`\" ct-output-append-data\n" str_cat
    "    \"dq 'ab'\" ct-output-append-data\n" str_cat
    "    \"db `a\\\\`;b`, 0\" ct-output-append-data\n" str_cat
    "    \"align 8, db 0xee\" ct-output-append-data\n" str_cat
    "    \"db 1\" ct-output-append-data\n" str_cat
    "    \"align 4, nop\" ct-output-append-data\n" str_cat
    "    \"db 2\" ct-output-append-data\n" str_cat
    "    \"alignb 4\" ct-output-append-data\n" str_cat
    "    \"db 3\" ct-output-append-data\n" str_cat
    "end\nimmediate compile-only\n__d\n" str_cat
    ":asm zz {\n    lea rax, [rel zq]\n    sub r12, 8\n    mov [r12], rax\n}\n;\n" str_cat
    "word main zz 57 for dup u8@ puti cr 1 + end drop 0 end\n" str_cat
end

test "data: escapes in `...` strings, dw/dd/dq strings padded, align's fill"
    compiler-path "the compiler under test" require
    data-program native-run
    # (\101 \x7 g \x \u00e9 \U0001F600 \400 \777 \8 \e \? 0; 'abcde' 0 0 0;
    # `abc` 0; 'ab' and six 0; a ` ; b 0; seven 0xee; 1, three 0x90; 2,
    # three zeros; 3)
    "65 7 103 120 195 169 240 159 152 128 0 255 56 27 63 0 97 98 99 100 101 0 0 0 97 98 99 0 97 98 0 0 0 0 0 0 97 96 59 98 0 238 238 238 238 238 238 238 1 144 144 144 2 0 0 0 3 "
    " " "\n" replace assert-str=
end

# Code (from .a, 16-aligned, to .e): mov rax, [rel 0x1000] and alignments
# with fills; a main printing its length and its bytes, one a line.
[*] -> [*, addr:ptr | len:int]
word text-program
    "import stdlib.sl\n:asm zz {\n"
    "    lea rax, [rel .a]\n    sub r12, 8\n    mov [r12], rax\n" str_cat
    "    lea rax, [rel .e]\n    sub r12, 8\n    mov [r12], rax\n    jmp .e\n    align 16\n.a:\n" str_cat
    "    mov rax, [rel 0x1000]\n    align 16, int3\n    db 0x55\n    align 8, nop\n    db 0x66\n" str_cat
    "    align 8, db 0x41\n    db 0x77\n    alignb 8\n.e:\n}\n;\n" str_cat
    "word main zz over - dup puti cr for dup u8@ puti cr 1 + end drop 0 end\n" str_cat
end

test "code: [rel NUMBER] is absolute, align's fill, alignb's zeros"
    compiler-path "the compiler under test" require
    text-program native-run
    "40 72 139 4 37 0 16 0 0 204 204 204 204 204 204 204 204 85 144 144 144 144 144 144 144 102 65 65 65 65 65 65 65 119 0 0 0 0 0 0 0 "
    " " "\n" replace assert-str=
end

test "compile-time .data at its alignment"
    compiler-path "the compiler under test" require
    # (data used at compile time before, so the later .data starts where
    # 16-alignment puts it)
    "import stdlib.sl\nword __d1\n    \"zc_x: db 1, 2, 3\" ct-output-append-data\nend\nimmediate compile-only\n__d1\n"
    ":asm zcx {\n    lea rax, [rel zc_x]\n    sub r12, 8\n    mov [r12], rax\n}\n;\n" str_cat
    "word __s1 zcx u8@ puti cr end\nimmediate compile-only\n__s1\n" str_cat
    "word __d\n    \"zc_w: db 5\" ct-output-append-data\n    \"align 64\" ct-output-append-data\n" str_cat
    "    \"zc_y: dq 77\" ct-output-append-data\nend\nimmediate compile-only\n__d\n" str_cat
    ":asm zcy {\n    lea rax, [rel zc_y]\n    sub r12, 8\n    mov [r12], rax\n}\n;\n" str_cat
    "word __show zcy dup 64 % puti cr @ puti cr end\nimmediate compile-only\n__show\n" str_cat
    "word main zcy dup 64 % puti cr @ puti cr 0 end\n" str_cat
    "" native-build
    code 0 assert=
    out "1\n0\n77\n" assert-starts-with
end

# Labels as immediates: three of 32-bit operations, one of push.
[*] -> [*, addr:ptr | len:int]
word reloc-program
    "import stdlib.sl\nword __d\n    \"zq: dq 1\" ct-output-append-data\nend\nimmediate compile-only\n__d\n"
    ":asm zz {\n    mov eax, zq\n    cmp ecx, zq\n    mov dword [rax], zq\n    push zq\n    pop rax\n}\n;\n" str_cat
    "word main zz 0 end\n" str_cat
end

test "an imm32 of a 32-bit operation: R_X86_64_32"
    compiler-path "the compiler under test" require
    reloc-program "--artifact obj --no-dce" native-build
    code 0 assert=
    fell-back "" assert-str=
    "n" read-scratch drop elf-relocs
    0
    let sl k in
        sl strlist_len for j in
            j sl swap strlist_get
            2dup "(.text, " starts_with? -rot ", 10, " contains? and if 1 k+! end
        end
        k 3 assert>=
    end
end

# $ in code and data, and [abs LABEL] under default rel: a main printing
# what they give, the last first.
[*] -> [*, addr:ptr | len:int]
word dollar-program
    "import stdlib.sl\nword __d\n    \"zd_a: dq $, 7\" ct-output-append-data\n"
    "    \"zd_b: dq $ - zd_a\" ct-output-append-data\nend\nimmediate compile-only\n__d\n" str_cat
    ":asm zz {\n.h:\n    lea rax, [rel $]\n    lea rcx, [rel .h]\n    sub rax, rcx\n" str_cat
    "    sub r12, 8\n    mov [r12], rax\n" str_cat
    ".i:\n    mov rax, $\n    lea rcx, [rel .i]\n    sub rax, rcx\n    sub r12, 8\n    mov [r12], rax\n" str_cat
    "    jmp $+2\n" str_cat
    ".j:\n    mov rax, [abs zd_a]\n    lea rcx, [rel zd_a]\n    sub rax, rcx\n    sub r12, 8\n    mov [r12], rax\n" str_cat
    "    mov eax, [rel .j]\n    sub r12, 8\n    mov [r12], rax\n" str_cat
    "    mov rax, [rel zd_b]\n    sub r12, 8\n    mov [r12], rax\n}\n;\n" str_cat
    "word main zz 5 for puti cr end 0 end\n" str_cat
end

# .rodata with alignments in it, given twice, before the strings and the
# floats go there: a main printing two cells of it.
[*] -> [*, addr:ptr | len:int]
word rodata-program
    "import stdlib.sl\nimport float.sl\n:asm zz {\n    lea rax, [rel zr_q]\n    mov rax, [rax]\n"
    "    sub r12, 8\n    mov [r12], rax\n    movzx rax, byte [rel zr_z]\n    sub r12, 8\n    mov [r12], rax\n    ret\n" str_cat
    "section .rodata\n    db 1, 2, 3\n    align 8\nzr_q: dq 77\n    db 7\nsection .text\n    nop\n" str_cat
    "section .rodata\n    align 16, db 9\nzr_z: db 5\nsection .text\n}\n;\n" str_cat
    "word main zz puti cr puti cr \"ab\" puts 1.5 2.25 f+ fputln 0 end\n" str_cat
end

test "align in .rodata"
    compiler-path "the compiler under test" require
    rodata-program native-run "5\n77\nab\n3.750000\n" assert-str=
end

test "$ is its line's position, [abs LABEL] absolute under default rel"
    compiler-path "the compiler under test" require
    # (zd_b - zd_a; mov rax, [abs zd_a]'s first bytes 48 8b 04 25, no
    # rip-relative form; zd_a holds its own address; mov rax, $ and lea
    # rax, [rel $] give the instruction's own address)
    dollar-program native-run "16\n621054792\n0\n0\n0\n" assert-str=
end

@timeout 600000
test "strings, alignments, relocations, $: objects as nasm's"
    compiler-path "the compiler under test" require
    need-nasm require-nasm-reference
    "data.sl" data-program write-scratch "data" scratch-path 2dup mkdir_p ignore compare-object
    CMP_OK assert= "" assert-str=
    "text.sl" text-program write-scratch "text" scratch-path 2dup mkdir_p ignore compare-object
    CMP_OK assert= "" assert-str=
    "reloc.sl" reloc-program write-scratch "reloc" scratch-path 2dup mkdir_p ignore compare-object
    CMP_OK assert= "" assert-str=
    "dollar.sl" dollar-program write-scratch "dollar" scratch-path 2dup mkdir_p ignore compare-object
    CMP_OK assert= "" assert-str=
    "rodata.sl" rodata-program write-scratch "rodata" scratch-path 2dup mkdir_p ignore compare-object
    CMP_OK assert= "" assert-str=
end

# ( instruction, why )
@timeout 600000
test-each "an instruction NASM refuses, without nasm: the reason"
    ( "lea rax, rbx" "invalid combination of opcode and operands" )
    ( "shl rax, rcx" "invalid combination of opcode and operands" )
    ( "add xmm0, xmm1" "invalid combination of opcode and operands" )
    ( "test 5, rax" "invalid combination of opcode and operands" )
    ( "imul rax, 5, 6" "invalid combination of opcode and operands" )
    ( "xchg rax, 5" "invalid combination of opcode and operands" )
    ( "push eax" "invalid combination of opcode and operands" )
    ( "setz rax" "invalid combination of opcode and operands" )
    ( "cmovz al, bl" "invalid combination of opcode and operands" )
    ( "bswap ax" "invalid combination of opcode and operands" )
    ( "movd rax, xmm0" "invalid combination of opcode and operands" )
    ( "movq eax, xmm0" "invalid combination of opcode and operands" )
    ( "movd xmm0, xmm1" "invalid combination of opcode and operands" )
    ( "mov rax, byte [rax]" "mismatch in operand sizes" )
    ( "mov byte [rax], rax" "mismatch in operand sizes" )
    ( "push [rax]" "operation size not specified" )
    ( "mov rax, [rip+8]" "cannot read" )
    ( "jmp $$" "$$ (its section's start) in jmp $$" )
    ( "times 2 dq $" "$ in times (each repeat its own position): times 2 dq $" )
    let ins insn why whyn in
        compiler-path "the compiler under test" require
        "n.sl" "import stdlib.sl\n:asm zz {\n    " ins insn str_cat "\n}\n;\nword main zz 0 end\n" str_cat
        write-scratch
        let p pn in
            # (PATH without nasm, as on a machine that has none; the build
            # stops before it would run anything else)
            l2s target-env p pn cmd_arg "--no-cache --no-stack-check -o" args "n" scratch-path cmd_arg
            "--temp-dir" cmd_arg scratch cmd_arg "PATH" scratch cmd_env run
        end
        code 1 assert=
        # (at the instruction's place, when the reason has the instruction)
        err "[error] backend native: " why whyn str_cat contains? err "error[parser-asm-invalid]: " why whyn str_cat contains? or assert-true
        err ins insn assert-contains
        err "; nasm, which would build it instead, is not on PATH\n" assert-contains
    end
end
