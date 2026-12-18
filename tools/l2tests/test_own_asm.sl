# The compiler's own assembler (--backend native) against NASM, for the
# compiler under test (support.sl's l2c-path):
#
# * Executables: each test program's executable, as the own assembler and
#   ELF writer lay it out, has the .text NASM makes of the program's
#   assembly (-f bin, the sections at the executable's addresses).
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
#   build/l2c tools/l2tests/test_own_asm.sl -o build/l2tests/test_own_asm
#   build/l2tests/test_own_asm
#   L2_OWN_ASM_SEED=7 L2_OWN_ASM_COUNT=10000 build/l2tests/test_own_asm 'random*'
#
# (L2_OWN_ASM_SEED and L2_OWN_ASM_COUNT choose the random instructions:
# seed 1 and 3000 by default; L2_OWN_ASM_SHOW how many differences a
# failure shows, 10 by default.)

import ./asm_support.sl
import encoding.sl

# What comparing one program gave: not compared, the same, or different
# (with what differs).
const CMP_SKIP 0
const CMP_OK 1
const CMP_BAD 2

# The number of tests each kind of program comparison is split into (the
# shards: shard-of).
const SHARDS 8

# ---------------------------------------------------------------------------
#  The programs
# ---------------------------------------------------------------------------

#add-sl-into [*, sl, dir | dir_len] -> [* | sl]
# Adds DIR/*.sl (as glob matches them: not the names starting with a dot)
# as absolute paths, in the directory's order (none when DIR is not a
# directory).
word add-sl-into
    with sl d dn in
        d @ dn @ root-path listdir
        dup 0 < if drop sl @ ret end
        with dl in
            dl @ dl_len upto
                dl @ swap dl_name
                2dup ".sl" ends_with? 2 pick c@ '.' != and if
                    d @ dn @ "/" str_cat 2swap str_cat root-path sl @ -rot strlist_push sl swap !
                else 2drop end
            end
            dl @ dl_free
            sl @
        end
    end
end

#add-sl [*, sl, dir | dir_len] -> [* | sl]
# Adds DIR/*.sl in name order.
word add-sl
    with sl d dn in
        sl @ strlist_new d @ dn @ add-sl-into strlist_sort strlist_extend
    end
end

#programs [*] -> [* | sl]
# The programs compared: tests/*.sl, tests/*/*.sl, examples/*.sl and
# tools/bench/runtime/*.sl, each pattern's paths in order.
word programs
    strlist_new "tests" add-sl
    strlist_new
    "tests" root-path listdir
    with sl subs dl in
        dl @ 0 >= if
            dl @ dl_len upto
                dl @ swap dl_name
                over c@ '.' != if
                    "tests/" 2swap str_cat subs @ -rot add-sl-into subs swap !
                else 2drop end
            end
            dl @ dl_free
        end
        sl @ subs @ strlist_sort strlist_extend
    end
    "examples" add-sl "tools/bench/runtime" add-sl
end

#rel [*, path | path_len] -> [*, addr | len]
# The path relative to the root.
word rel root "/" str_cat strip_prefix drop end

# ---------------------------------------------------------------------------
#  Builds
# ---------------------------------------------------------------------------

#build [*, source, source_len, flags, flags_len, out, out_len, temp | temp_len] -> [*]
# Runs the compiler under test, with the target's settings, as
# `SOURCE --no-cache FLAGS -o OUT --temp-dir TEMP` (FLAGS split at spaces):
# code, out and err give what it did.
word build
    with s sn f fn o on t tn in
        l2c target-env s @ sn @ cmd_arg "--no-cache" cmd_arg f @ fn @ args
        "-o" cmd_arg o @ on @ cmd_arg "--temp-dir" cmd_arg t @ tn @ cmd_arg run
    end
end

#fell-back [*] -> [*, addr | len]
# Why the last build's own assembler left it to nasm ("" when it did not):
# the stdout line "[info] backend ...: WHY; using nasm".
word fell-back
    out lines
    with sl in
        sl @ strlist_len upto
            sl @ swap strlist_get
            2dup "[info] backend " starts_with? 2 pick 2 pick "; using nasm" ends_with? and if
                2dup ": " index_of 2 + with a n i in
                    a @ i @ + n @ i @ - 12 - ret
                end
            else 2drop end
        end
        ""
    end
end

#tail-300 [*, addr | len] -> [*, addr | len]
# The text without white space at its ends, its last 300 bytes at most.
word tail-300 trim dup 300 > if 300 - + 300 end end

#own-build [*, source, source_len, flags, flags_len, out, out_len, tmp | tmp_len] -> [*, why, why_len | kind]
# Builds the source with --backend native (and the flags) into OUT: CMP_OK
# when the own assembler built it; CMP_SKIP when it is not compared (the
# program does not build with nasm either, or the own assembler does not
# take its syntax, `cannot read ...` as `wrt ..plt`, and nasm builds it, as
# designed); else CMP_BAD and what is wrong.
word own-build
    with s sn f fn o on t tn in
        s @ sn @ f @ fn @ " --backend native" str_cat o @ on @ t @ tn @ "build-native" path_join build
        code 0 == o @ on @ exists? and if
            fell-back
            dup 0 == if CMP_OK ret end
            2dup "cannot read" starts_with? if CMP_SKIP ret end
            "own assembler: " 2swap str_cat CMP_BAD ret
        end
        out+err
        with why whyn in
            s @ sn @ f @ fn @ " --backend nasm" str_cat t @ tn @ "nasm-build" path_join
            t @ tn @ "build-nasm" path_join build
            code 0 != t @ tn @ "nasm-build" path_join exists? not or if "" CMP_SKIP ret end
            "builds with nasm, not native: " why @ whyn @ tail-300 str_cat CMP_BAD
        end
    end
end

# ---------------------------------------------------------------------------
#  ELF files
# ---------------------------------------------------------------------------

#elf-header [*, data | i] -> [* | header]
# The address of section header i of the ELF64 file at data.
word elf-header 64 * over 40 + @ + + end

#elf-name [*, data | header] -> [*, addr | len]
# The section's name.
word elf-name
    with d h in
        d @ d @ dup 62 + u16@ elf-header 24 + @ + h @ u32@ +
        dup strlen
    end
end

#elf-section [*, data, name | name_len] -> [* | header]
# The header of the section of that name, or 0 when there is none.
word elf-section
    with d nm nmn in
        0 d @ 60 + u16@ upto
            d @ swap elf-header
            d @ over elf-name nm @ nmn @ streq if nip else drop end
        end
    end
end

#elf-body [*, data, name | name_len] -> [*, addr | len]
# The bytes of the section of that name (none when there is no such
# section).
word elf-body
    2 pick -rot elf-section
    dup 0 == if 2drop "" ret end
    with d h in d @ h @ 24 + @ + h @ 32 + @ end
end

#elf-symbol [*, data, symtab | k] -> [*, addr | len]
# The name of symbol k of the symbol table (a section symbol's is its
# section's name).
word elf-symbol
    with d st k in
        d @ st @ 24 + @ + k @ 24 * +
        with sym in
            sym @ 4 + c@ 15 band 3 == if
                d @ d @ sym @ 6 + u16@ elf-header elf-name ret
            end
            sym @ u32@ dup 0 == if drop "" ret end
            d @ d @ st @ 40 + u32@ elf-header 24 + @ + + dup strlen
        end
    end
end

#elf-relocs [* | data] -> [* | sl]
# The relocations of the object's .text and .data as "(SECTION, OFFSET,
# TYPE, SYMBOL, ADDEND)" strings, sorted; an R_X86_64_PLT32 (4) is written
# as R_X86_64_PC32 (2), as a call may be either.
word elf-relocs
    strlist_new
    with d sl in
        2 upto
            match [0] => ".text" [_] => ".data" end
            with sec secn in
                d @ ".rela" sec @ secn @ str_cat elf-section
                dup if
                    with rela in
                        rela @ 32 + @ 24 / upto
                            d @ rela @ 24 + @ + swap 24 * +
                            with r in
                                r @ 8 + @ 4294967295 band dup 4 == if drop 2 end
                                with type in
                                    "(" sec @ secn @ str_cat ", 0x" str_cat r @ @ int>hex str_cat
                                    ", " str_cat type @ int>s str_cat ", " str_cat
                                    d @ d @ ".symtab" elf-section r @ 8 + @ 32 shr elf-symbol str_cat
                                    ", " str_cat r @ 16 + @ int>s str_cat ")" str_cat
                                    sl @ -rot strlist_push sl swap !
                                end
                            end
                        end
                    end
                else drop end
            end
        end
        sl @ strlist_sort
    end
end

#first-diff [*, a, a_len, b | b_len] -> [* | i]
# The first index at which the two byte strings differ (the shorter one's
# length when one starts the other).
word first-diff
    with a an b bn in
        an @ bn @ min
        dup upto
            dup a @ + c@ over b @ + c@ != if nip ret end drop
        end
    end
end

#hex-at [*, addr, len, i | n] -> [*, addr | len]
# At most n bytes of the string from index i, in hexadecimal.
word hex-at
    with a an i n in
        i @ an @ min a @ + an @ i @ - 0 max n @ min to_hex
    end
end

# ---------------------------------------------------------------------------
#  The comparisons
# ---------------------------------------------------------------------------

#strlists= [*, a | b] -> [* | flag]
# Whether the two string lists hold the same strings in the same order.
word strlists=
    with a b in
        a @ strlist_len b @ strlist_len != if 0 ret end
        a @ strlist_len upto
            dup a @ swap strlist_get rot b @ swap strlist_get streq not if 0 ret end
        end
        1
    end
end

#add-missing [*, from, other, out | n] -> [* | out]
# Adds to OUT at most n strings of FROM that OTHER does not have.
word add-missing
    with from other o n in
        from @ strlist_len upto
            n @ 0 > if
                from @ swap strlist_get other @ 2 pick 2 pick strlist_has? if 2drop else
                    o @ -rot strlist_push o swap ! n n @ 1 - !
                end
            else drop end
        end
        o @
    end
end

#compare-object [*, source, source_len, tmp | tmp_len] -> [*, why, why_len | kind]
# Whether the program's object (--artifact obj) has the same code, data and
# relocations with --backend native as with --backend nasm.
word compare-object
    with s sn t tn in
        s @ sn @ "--artifact obj" t @ tn @ "own.o" path_join t @ tn @ own-build
        dup CMP_OK != if ret end
        drop 2drop
        s @ sn @ "--artifact obj --backend nasm" t @ tn @ "nasm.o" path_join t @ tn @ "build-nasm" path_join build
        code 0 != t @ tn @ "nasm.o" path_join exists? not or if
            "builds with native, not nasm: " out+err tail-300 str_cat CMP_BAD ret
        end
        t @ tn @ "nasm.o" path_join file_read drop t @ tn @ "own.o" path_join file_read drop
        with a an b bn in
            a @ ".text" elf-body b @ ".text" elf-body
            with x xn y yn in
                x @ xn @ y @ yn @ streq not if
                    x @ xn @ y @ yn @ first-diff
                    with i in
                        ".text differs at 0x" i @ int>hex str_cat ": nasm " str_cat
                        x @ xn @ i @ 10 hex-at str_cat " own " str_cat y @ yn @ i @ 10 hex-at str_cat
                        CMP_BAD ret
                    end
                end
            end
            a @ ".data" elf-body b @ ".data" elf-body streq not if ".data differs" CMP_BAD ret end
            a @ elf-relocs b @ elf-relocs
            with ra rb in
                ra @ rb @ strlists= if "" CMP_OK ret end
                strlist_new
                with diff in
                    ra @ rb @ diff @ 2 add-missing rb @ ra @ rot 2 add-missing
                    ", " join "relocations differ: [" 2swap str_cat "]" str_cat CMP_BAD
                end
            end
        end
    end
end

#emit-asm [*, source, source_len, tmp | tmp_len] -> [*, addr | len]
# The program's assembly (--emit-asm), or "" when it does not compile.
word emit-asm
    with s sn t tn in
        l2c target-env s @ sn @ cmd_arg "--no-cache" cmd_arg "--emit-asm" cmd_arg "-o" cmd_arg
        t @ tn @ "p.asm" path_join cmd_arg run
        code 0 != if "" ret end
        t @ tn @ "p.asm" path_join file_read not if 2drop "" end
    end
end

#nasm-asm [*, asm, asm_len, data | data_len] -> [*, addr | len]
# The program's assembly for `nasm -f bin`, as the compilers run NASM: bits
# 64, smartalign's p6 alignment, its .text, .data and .bss at the
# executable's addresses (data) and aligned to 1, without .note sections,
# globals and externs.
word nasm-asm
    drop
    with a an d in
        1024 strbuf_new "bits 64\n%use smartalign\nalignmode p6\n" strbuf_append
        a @ an @ lines
        with sb sl in
            sl @ strlist_len upto
                sl @ swap strlist_get
                2dup trim to_lower
                with l ln lo lon in
                    ".bss" ".data" ".text" 3 for
                        with nm nmn in
                            lo @ lon @ "section " nm @ nmn @ str_cat starts_with? if
                                "section " nm @ nmn @ str_cat " start=" str_cat
                                d @ nm @ nmn @ elf-section dup if 16 + @ else drop 0 end int>s str_cat
                                nm @ nmn @ ".bss" streq if " nobits" str_cat end
                                " align=1" str_cat ln swap ! l swap !
                            end
                        end
                    end
                    lo @ lon @ "section .note" starts_with?
                    lo @ lon @ "global " starts_with? or
                    lo @ lon @ "extern " starts_with? or if "" ln swap ! l swap ! end
                    sb @ l @ ln @ strbuf_append 10 strbuf_append_char sb swap !
                end
            end
            sb @ strbuf_detach
        end
    end
end

#has-extern? [*, asm | asm_len] -> [* | flag]
# Whether a line of the assembly starts with "extern " (any case, after
# white space).
word has-extern?
    lines
    with sl in
        sl @ strlist_len upto
            sl @ swap strlist_get ltrim to_lower "extern " starts_with? if 1 ret end
        end
        0
    end
end

#compare-exe [*, source, source_len, tmp | tmp_len] -> [*, why, why_len | kind]
# Whether the own assembler's executable of the program has the .text NASM
# makes of its assembly (not compared: a program with externs, which ld
# links).
word compare-exe
    with s sn t tn in
        s @ sn @ t @ tn @ emit-asm
        with a an in
            an @ 0 == a @ an @ has-extern? or if "" CMP_SKIP ret end
            s @ sn @ "" t @ tn @ "p" path_join t @ tn @ own-build
            dup CMP_OK != if ret end
            drop 2drop
            t @ tn @ "p" path_join file_read drop
            with d dn in
                d @ ".text" elf-section
                with h in
                    d @ h @ 24 + @ + h @ 32 + @
                    a @ an @ d @ dn @ nasm-asm t @ tn @ "x.asm" path_join 2swap file_write drop
                    "nasm" cmd_new "-f" cmd_arg "bin" cmd_arg t @ tn @ "x.asm" path_join cmd_arg
                    "-o" cmd_arg t @ tn @ "x.bin" path_join cmd_arg run
                    code 0 != if 2drop "nasm: " err dup 2000 min nip str_cat CMP_BAD ret end
                    t @ tn @ "x.bin" path_join file_read drop h @ 32 + @ min
                    with x xn y yn in
                        y @ yn @ x @ xn @ streq if "" CMP_OK ret end
                        y @ yn @ x @ xn @ first-diff
                        dup yn @ xn @ min < if
                            with i in
                                "first difference at .text+0x" i @ int>hex str_cat ": nasm " str_cat
                                y @ yn @ i @ 12 hex-at str_cat " own " str_cat x @ xn @ i @ 12 hex-at str_cat
                            end
                        else
                            drop "lengths differ: nasm " yn @ int>s str_cat " own " str_cat xn @ int>s str_cat
                        end
                        CMP_BAD
                    end
                end
            end
        end
    end
end

#shard-of [*, path | path_len] -> [* | shard]
# The shard (0 .. SHARDS-1) of a program: a hash of its path from the root,
# so that a program stays in its shard when others come and go.
word shard-of
    rel 0 with a n h in
        n @ upto a @ + c@ h @ 31 * + h swap ! end
        h @ 1 shr SHARDS %
    end
end

#check-programs [*, shard | fn] -> [*]
# Compares the programs of the shard (shard-of) with fn [*, source,
# source_len, tmp | tmp_len] -> [*, why, why_len | kind], each in a new
# directory of its own: the test fails listing those that differ, or when
# no more than half of them were compared.
word check-programs
    with shard fn in
        programs 0 0 256 strbuf_new
        with sl total ok sb in
            sl @ strlist_len 100 assert>
            sl @ strlist_len upto
                dup sl @ swap strlist_get shard-of shard @ == if
                    total total @ 1 + !
                    dup int>s scratch-path 2dup mkdir_p drop
                    with i t tn in
                        sl @ i @ strlist_get 2dup t @ tn @ fn @ call
                        match
                            [CMP_OK] => 2drop 2drop ok ok @ 1 + !
                            [CMP_BAD] => 2swap rel sb @ -rot strbuf_append ": " strbuf_append -rot strbuf_append 10 strbuf_append_char drop
                            [_] => 2drop 2drop
                        end
                        t @ tn @ rm_tree drop
                    end
                else drop end
            end
            sb @ strbuf_str "" assert-str=
            # (most are the own assembler's: a program it gives to nasm is not compared)
            ok @ total @ 2 / assert>
        end
    end
end

# ---------------------------------------------------------------------------
#  Random instructions
# ---------------------------------------------------------------------------

#listing-bytes [*, sl, tmp | tmp_len] -> [* | bytes]
# Each line's bytes as NASM assembles it (bits 64), read from its listing:
# a dyn_arr of strbufs, one a line (the test fails when nasm does not
# assemble the lines).
word listing-bytes
    with sl t tn in
        t @ tn @ "x.asm" path_join "bits 64\n" sl @ "\n" join str_cat "\n" str_cat file_write drop
        "nasm" cmd_new "-f" cmd_arg "bin" cmd_arg t @ tn @ "x.asm" path_join cmd_arg
        "-o" cmd_arg t @ tn @ "x.bin" path_join cmd_arg "-l" cmd_arg t @ tn @ "x.lst" path_join cmd_arg run
        code 0 != if err dup 3000 min nip fail-test end
        sl @ strlist_len da_new
        sl @ strlist_len for 16 strbuf_new da_push end
        t @ tn @ "x.lst" path_join file_read drop lines
        with out ls in
            ls @ strlist_len upto
                ls @ swap strlist_get split_ws
                with parts in
                    parts @ strlist_len 3 >= if parts @ 0 strlist_get digits? else 0 end if
                        parts @ 0 strlist_get parse_int drop 2 -
                        dup 0 >= over sl @ strlist_len < and if
                            parts @ 2 strlist_get unbracket from_hex if
                                with i b bn in out @ i @ da_get b @ bn @ strbuf_append drop end
                            else 2drop drop end
                        else drop end
                    end
                    parts @ strlist_free
                end
            end
            out @
        end
    end
end

#digits? [*, addr | len] -> [* | flag]
# Whether the string is one or more decimal digits.
word digits?
    with a n in
        n @ 0 == if 0 ret end
        n @ upto a @ + c@ is_digit? not if 0 ret end end
        1
    end
end

#unbracket [*, addr | len] -> [*, addr | len]
# The listing's bytes field without the "-" at its end and without the brackets
# and parentheses NASM puts around relocated values.
word unbracket
    while 2dup "-" ends_with? do 1 - end
    "[" "" replace "]" "" replace "(" "" replace ")" "" replace
end

#swap-xchg [* | sl] -> [* | sl]
# The lines with `xchg A, B` of two registers written `xchg B, A` (a new
# list).
word swap-xchg
    strlist_new
    with sl o in
        sl @ strlist_len upto
            sl @ swap strlist_get
            2dup "xchg " starts_with? if
                2dup 5 - swap 5 + swap ", " split
                with a n ops in
                    ops @ strlist_len 2 == if
                        ops @ 0 strlist_get reg? ops @ 1 strlist_get reg? and
                    else 0 end
                    if
                        "xchg " ops @ 1 strlist_get str_cat ", " str_cat ops @ 0 strlist_get str_cat
                    else a @ n @ end
                end
            end
            o @ -rot strlist_push o swap !
        end
        o @
    end
end

#reg? [*, addr | len] -> [* | flag]
# Whether the name is one of the general registers (R64, R32, R16, R8).
word reg?
    with a n in
        __ra_r64 @ a @ n @ strlist_has? __ra_r32 @ a @ n @ strlist_has? or
        __ra_r16 @ a @ n @ strlist_has? or __ra_r8 @ a @ n @ strlist_has? or
    end
end

#compare-instructions [*, sl, tmp | tmp_len] -> [* | bad]
# The lines (in an :asm word built as an object with each backend) whose
# own encoding is not NASM's, as "LINE: nasm HEX own HEX" lines (after
# one of another length, the rest are out of step); or why they could not
# be compared.  `xchg a, b` of two registers may be NASM's `xchg b, a` (the
# same operation: NASM 3 encodes it the other way round from NASM 2).
word compare-instructions
    with sl t tn in
        sl @ t @ tn @ listing-bytes
        sl @ swap-xchg t @ tn @ listing-bytes
        strlist_new
        with ref alt bad in
            t @ tn @ "probe.sl" path_join
            ":asm __own_asm_probe {\n" sl @ "\n    " join "    " 2swap str_cat str_cat "\n}\n;\nword main 0 end\n" str_cat
            file_write drop
            2 upto
                match [0] => "native" [_] => "nasm" end
                with b bn in
                    t @ tn @ "probe.sl" path_join "--artifact obj -O0 --no-dce --backend " b @ bn @ str_cat
                    t @ tn @ b @ bn @ ".o" str_cat path_join t @ tn @ "build-" b @ bn @ str_cat path_join build
                    code 0 != if bad @ "(build) " b @ bn @ str_cat ": " str_cat out+err tail-300 str_cat strlist_push ret end
                    fell-back dup if "(own assembler) " 2swap str_cat bad @ -rot strlist_push ret end 2drop
                end
            end
            t @ tn @ "nasm.o" path_join file_read drop drop ".text" elf-body
            t @ tn @ "native.o" path_join file_read drop drop ".text" elf-body
            64 strbuf_new
            ref @ da_len upto ref @ swap da_get strbuf_str strbuf_append end
            strbuf_str
            with nt ntn own ownn want wantn in
                nt @ ntn @ want @ wantn @ index_of
                dup 0 < if drop bad @ "(nasm) the probe's bytes are not in NASM's object" strlist_push ret end
                with offset in
                    sl @ strlist_len upto
                        with i in
                            ref @ i @ da_get strbuf_str alt @ i @ da_get strbuf_str
                            with w wn x xn in
                                own @ offset @ + ownn @ offset @ - 0 max wn @ min
                                with g gn in
                                    g @ gn @ w @ wn @ streq g @ gn @ x @ xn @ streq or not if
                                        bad @ sl @ i @ strlist_get ": nasm " str_cat w @ wn @ to_hex str_cat
                                        " own " str_cat g @ gn @ to_hex str_cat strlist_push bad swap !
                                    end
                                end
                                offset offset @ wn @ + !
                            end
                        end
                    end
                end
            end
            bad @
        end
    end
end

#show-lines [*, sl | n] -> [*, addr | len]
# The first n strings of the list, a line each, and how many there are in
# all.
word show-lines
    with sl n in
        "" sl @ strlist_len n @ min upto sl @ swap strlist_get str_cat "\n" str_cat end
        "(" str_cat sl @ strlist_len int>s str_cat " in all)\n" str_cat
    end
end

# ---------------------------------------------------------------------------
#  The tests
# ---------------------------------------------------------------------------

#need-nasm [*] -> [*]
# Skips the test when nasm is not installed.
word need-nasm "nasm" have? not if "nasm is not installed" skip-test end end

@timeout 1800000
test-each "objects are nasm's" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 )
    l2c-path "the compiler under test" require
    need-nasm require-nasm-reference
    &compare-object check-programs
end

@timeout 1800000
test-each "text is nasm's" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 )
    l2c-path "the compiler under test" require
    need-nasm require-nasm-reference
    &compare-exe check-programs
end

@timeout 600000
test "random instructions"
    l2c-path "the compiler under test" require
    need-nasm
    "L2_OWN_ASM_SEED" 1 env-int "L2_OWN_ASM_COUNT" 3000 env-int random-instructions
    scratch compare-instructions
    dup strlist_len if "L2_OWN_ASM_SHOW" 10 env-int show-lines fail-test else drop end
end
