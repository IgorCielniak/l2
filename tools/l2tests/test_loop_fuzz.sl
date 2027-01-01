# Random loops over arrays, most of them of the kind -O3 does with vectors
# (selfhost/l2s_ssa_loop.sl): cells, doubles, 32-bit numbers and bytes, up and
# down, sums and counts; called with counts to 70, some below 0 and with
# addresses that are apart, the same, or overlap by any number of bytes.  Each
# call prints what the word leaves and a hash of the memory: at every level the
# same as at -O0.
#
#   L2_FUZZ_SEED=7 L2_FUZZ_PROGRAMS=1 tools/l2tests/run.sh tools/l2tests/test_loop_fuzz.sl
#                              # only seed 7's program (a failure prints its seed)

import ./fuzz_support.sl

const SHARDS 6
const PROGRAMS 24
const WORDS 12
const CALLS 40          # of each word

global rnd
global sb               # the program

# 0 to n - 1.
[* | n:int] -> [* | r:int]
word chance rnd @ 6364136223846793005 * 1442695040888963407 + dup rnd! 33 shr swap % end

[*, a:ptr | n:int] -> [*]
word txt sb @ -rot +s sb! end
[* | n:int] -> [*]
word num sb @ swap +n sb! end

# One of the words of the text.
[*, a:ptr | n:int] -> [*]
word any-of split_ws let ws in ws ws strlist_len chance strlist_get txt " " txt ws strlist_free end end

global size             # the bytes of an element
global doubles          # they are doubles
# The text with the size for each #.
[*, a:ptr | n:int] -> [*]
word sized
    '#' split_char let parts in
        parts strlist_len for i in i if size @ num end parts i strlist_get txt end
        parts strlist_free
    end
end

global form             # how the loop counts: 0 for i, 1 plain for, 2 up, 3 up to a limit (<=),
                        # 4 until it is there (!=), 5 down, 6 until after, 7 an address goes on
global index            # the index's text
global index_n

# The address of an element.
[*] -> [*]
word place
    3 chance "a b c " drop swap 2 * + 2
    let p pn in
        form @ 7 == if
            2 chance if "p " txt else "p a - " txt p pn txt "+ " txt end
        else
            # (not one loop's: its first round is done with any count)
            8 chance form @ 6 == if drop 1 end
            let turned in
                turned 0 == if "n " txt end
                index @ index_n @ txt
                turned 0 == if "- " txt end
                4 chance 0 == if 5 chance 2 - num " + " txt end
            end
            size @ num " * " txt p pn txt "+ " txt
        end
    end
    3 chance 0 == if "0 1 16 8 -8 -16 24 -1 " any-of "+ " txt end
end

[*] -> [*]
word element
    12 chance 0 == if "q @ " txt ret end
    place
    size @ 8 == if "@ "
    elif size @ 4 == if 2 chance if "u32@ " else "i32@ " end
    elif size @ 2 == if 2 chance if "u16@ " else "i16@ " end
    else 3 chance if "u8@ " else "i8@ " end end txt
end

[* | depth:int] -> [*]
word expr
    let depth in
        depth 0 == 10 chance 3 < or if element ret end
        10 chance
        dup 0 == if drop "0 1 -1 3 255 65535 2147483648 12345678901 -77 " any-of ret end
        dup 1 == if drop "k " txt ret end
        2 == if form @ 7 == if "p a - " else index @ index_n @ end txt ret end
        depth 1 - expr
        doubles @ if
            5 chance 0 == if "fneg fsqrt " any-of else depth 1 - expr "f+ f- f* f/ " any-of end
            ret
        end
        8 chance
        dup 0 == if drop "neg bnot " any-of ret end
        dup 1 == if drop "0 1 3 7 8 15 31 33 63 " any-of "shl shl shr " any-of ret end
        dup 2 == if drop "2 4 3 16 " any-of "* " txt ret end
        3 == if "0 1 10 255 -5 " any-of "== != " any-of ret end
        depth 1 - expr "+ - band bor bxor + - " any-of
    end
end

# s0's or s1's next value.
[* | k:int] -> [*]
word sum
    let k in
        4 chance 0 == if
            element 2 chance if "10 0 255 k " any-of else element end "== != == < " any-of "if " txt
            "1 1 3 k 200 " any-of "s" txt k num "+! end " txt ret
        end
        size @ 8 == if "+ + - bxor band bor " else "+ + - " end split_ws
        let ops in
            ops ops strlist_len chance strlist_get
            let op opn in
                "s" txt k num " " txt 3 chance if element else 1 expr end op opn txt " " txt
                3 chance 0 == if element op opn txt " " txt end
                "s" txt k num "! " txt
            end
            ops strlist_free
        end
    end
end

[* | i:int] -> [*]
word one-word
    let i in
        "8 8 8 4 4 1 1 2 " split_ws let ws in ws ws strlist_len chance strlist_get parse_int drop size! end
        size @ 8 == if 3 chance 0 == else 0 end doubles!
        8 chance form!
        form @ 1 == if "r@ " else "i " end index_n! index!
        "[*, a:ptr, b:ptr, c:ptr, q:ptr, k:int, m:int | n:int] -> [* | int]\nword w" txt i num
        "\n    0 0 let a b c q k m n s0 s1 in\n    " txt
        2 chance if "k s0! -1 s1! " txt end
        form @ match
            [0] => "n for i in "
            [1] => "n for "
            [2] => "m let i in while i n < do "
            [3] => "m let i in while i n <= do "
            [4] => "0 let i in while i n 0 max != do "
            [5] => "n let i in while i m > do "
            [6] => "m let i in begin "
            [_] => "a let p in while p a n # * + < do "
        end
        sized
        0
        let sums in
            3 chance 1 + for
                3 chance 0 == sums 2 < and if sums sum 1 sums+!
                else
                    place 3 chance expr
                    size @ 8 == if "! " elif size @ 4 == if "u32! " elif size @ 2 == if "u16! " else "u8! " end txt
                end
            end
        end
        form @ match
            [0] => "end 0 "
            [1] => "end 0 "
            [5] => "-1 i+! end i end "
            [6] => "1 i+! i n >= if break end again i end "
            [7] => "# p+! end p a - end "
            [_] => "1 i+! end i end "
        end
        sized
        "s0 bxor s1 31 * bxor\n    end\nend" txt 2 chance if " noinline" txt end "\n\n" txt
    end
end

[* | seed:int] -> [*, a:ptr | n:int]
word program
    1000003 * 12345 + rnd!
    4096 strbuf_new sb!
    "import stdlib.sl\nimport float.sl\nimport lang/gvars.sl\n\nglobal mem\nglobal rnd\n
[*] -> [* | n:int]
word next rnd @ 6364136223846793005 * 1442695040888963407 + dup rnd! 33 shr end

[* | n:int] -> [* | n:int]
word below next swap % end

[*] -> [*]
word fill
    1024 for i in mem @ i 8 * + next 32 shl next bxor 4 below 0 == if 0x0a000a000a0a0a0a band end ! end
    64 for i in mem @ i 8 * + i 3 * 7 - ! end
end

[*] -> [*]
word show 1469598103934665603 1024 for i in mem @ i 8 * + @ bxor 1099511628211 * dup 29 shr bxor end puti cr end

# n bytes on, or now and then a number of elements or bytes nearby.
[*, a:ptr, size:int | n:int] -> [* | a:ptr]
word off
    let a size n in
        4 below dup 0 == if drop 40 below 20 - size * elif 1 == if 128 below 64 - else n end a +
    end
end

[*] -> [* | n:int]
word count 4 below dup 0 == if drop 6 below 2 - elif 1 == if 20 below elif 12 below 0 == if 1 63 shl else 70 below end end

" txt
    WORDS for i in i one-word end
    "word main\n    8192 alloc mem!\n    " txt rnd @ num " rnd!\n    fill\n" txt
    WORDS for i in
        "    " txt CALLS num " for\n        8 below 0 == if fill end\n        mem @ 2048 + 8 below 0 == if 64 below + end\n        let a in\n            a a 8 1024 off a 8 2048 off 2 below if mem @ 1024 + 3000 below + else a 100 below + 20 - end\n            2 below if 256 below else next 32 shl next bxor end 5 below count w" txt
        i num " puti 32 putc show\n        end\n    end\n" txt
        # (counts known where the word is called)
        3 for
            "    mem @ 2048 + dup " txt "0 8 -8 1024 16 -16 24 " any-of "+ over " txt "0 8 -8 2048 -1024 40 " any-of
            "+ mem @ 3000 + 77 1 " txt "0 1 2 3 4 5 8 9 16 17 33 50 -1 -9223372036854775808 " any-of "w" txt i num " puti 32 putc show\n" txt
        end
    end
    "    mem @ 8192 free\n    0\nend\n" txt
    sb @ strbuf_detach
end

# Builds p.sl at the level and runs it; out is what it prints.
[*, level:ptr | len:int] -> [*]
word at-level
    let l ln in
        scratch l2s-in "p.sl" scratch-path cmd_arg l ln args "-W no-kinds" args "--no-cache" cmd_arg "-o" cmd_arg "p" scratch-path cmd_arg
        "--temp-dir" cmd_arg "p.t" scratch-path cmd_arg 60000 cmd_timeout run
        code if "does not build at " l ln str_cat "\n" str_cat err str_cat fail-test end
        "p" scratch-path cmd_new 20000 cmd_timeout run
        rc if "does not end well at " l ln str_cat fail-test end
    end
end

# Which word's call is the first that differs.
[*, want:ptr, want_len:int, got:ptr | got_len:int] -> [*, addr:ptr | len:int]
word first-other
    lines -rot lines
    let gs ws in
        ws strlist_len gs strlist_len min for i in
            ws i strlist_get gs i strlist_get streq not if
                "w" i CALLS 3 + / int>str str_cat ", its call " str_cat i CALLS 3 + % int>str str_cat ret
            end
        end
        "one ends sooner"
    end
end

test-each "loops over arrays do what they do at -O0" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 )
    let shard in
        "L2_FUZZ_SEED" 1 env-int shard + "L2_FUZZ_PROGRAMS" PROGRAMS env-int
        let seed programs in
            shard
            while dup programs < do
                "p.sl" seed program write-scratch 2drop
                "-O0" at-level out str_copy
                let want:str in
                    "-O3" at-level
                    out want streq not if
                        "seed " seed int>str str_cat " differs at -O3: " str_cat
                        want out first-other str_cat "\n" str_cat "p.sl" scratch-path file_read ignore str_cat fail-test
                    end
                end
                seed SHARDS + seed!
                SHARDS +
            end drop
        end
    end
end
