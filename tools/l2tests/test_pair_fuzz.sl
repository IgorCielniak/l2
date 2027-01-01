# Random words that load, compute and store doubles, most of them two next to
# each other in the same way (selfhost/l2s_ssa_pair.sl computes these at
# once), called with addresses that are apart, the same, or overlap: at every
# level the memory holds after each call what it does at -O0, bit for bit.
# Some are loops over structs, whose addresses the optimizer keeps running.
#
#   L2_FUZZ_SEED=7 L2_FUZZ_PROGRAMS=1 tools/l2tests/run.sh tools/l2tests/test_pair_fuzz.sl
#                              # only seed 7's program (a failure prints its seed)

import ./fuzz_support.sl

const SHARDS 6
const PROGRAMS 24
const WORDS 24

global rnd
global sb               # the program

# 0 to n - 1.
[* | n:int] -> [* | r:int]
word chance rnd @ 6364136223846793005 * 1442695040888963407 + dup rnd! 33 shr swap % end

[*, a:ptr | n:int] -> [*]
word txt sb @ -rot +s sb! end
[* | n:int] -> [*]
word num sb @ swap +n sb! end

global temps            # doubles in `let` names t0, t1 ...

# An expression; with the same rnd and a shift of 1 it is the neighbour's.
[*, shift:int | depth:int] -> [*]
word expr
    let sh depth in
        depth 0 > if 7 else 4 end chance
        dup 1 <= if drop
            3 chance "a b c " drop swap 2 * + 2 txt 5 chance sh + 8 * num " + @ " txt
        elif dup 2 == if drop
            5 chance "k m k k 1.75 " drop over 4 < if swap 2 * + 2 else nip 8 + 5 end txt
        elif dup 3 == if drop
            temps @ 2 / dup 0 == if drop "m " txt else chance 2 * sh + "t" txt num " " txt end
        else drop
            10 chance
            let op in
                sh depth 1 - expr
                op 9 == if "fsqrt " txt
                elif op 8 == if "fneg " txt
                else
                    sh depth 1 - expr
                    op 4 % 3 * "f+ f- f* f/ " drop swap + 3 txt
                end
            end
        end
    end
end

# The same expression for the first cell and for the second (now and then
# another one for this).
[* | shift:int] -> [*]
word both
    let sh in
        12 chance 0 == if 1 chance drop end
        sh 2 expr
    end
end

[* | cell:int] -> [*]
word place 3 chance "a b c " drop swap 2 * + 2 txt 8 * num " + " txt end

# Two stores next to each other, in either order.
[*] -> [*]
word stores
    5 chance 2 chance rnd @ 8 chance
    let cell turned from odd in
        turned from rnd!
        let first in
            from rnd! cell first + place first both "! " txt
            odd 0 == if 5 chance place "7 ! " txt end
            odd 1 == if "a 11 + 65 u8! " txt end
            odd 2 == if "b 8 + @ x+! " txt end
            from odd 3 == if 1 + end rnd! cell 1 first - + place 1 first - both "!\n" txt
        end
    end
end

[* | i:int] -> [*]
word one-word
    let i in
        0 temps!
        "[*, a:ptr, b:ptr, c:ptr, k:float | m:float] -> [*]\n" txt
        "word w" txt i num "\n    let a b c k m in\n" txt
        3 chance 3 chance let loop over_structs in
            loop 0 == loop! over_structs 0 == loop and over_structs!
            loop if 2 chance if "0" else "k m f> " end txt " while dup 3 < do\n" txt end
            # (the index times a struct's size: selfhost/l2s_ssa_step.sl)
            over_structs if
                "dup " txt 2 chance if 24 else 40 end num " * " txt 3 chance "a+b+c+" drop swap 2 * + 1 txt " + let a in\n" txt
            end
            3 chance 0
            let lets n in
                while n lets < do
                    rnd @ let from in 0 1 expr from rnd! 1 1 expr end
                    "let t" txt temps @ num " t" txt temps @ 1 + num " in\n" txt
                    temps @ 2 + temps!
                    1 n+!
                end
                3 chance 1 + for stores end
                4 chance 0 == if "k m f> if " txt stores "end\n" txt stores end
                lets for "end " txt end
            end
            over_structs if "end\n" txt end
            loop if 4 chance 0 == if "2" else "1" end txt " + end drop\n" txt end
        end
        "    end\nend" txt 2 chance if " noinline" txt end "\n\n" txt
    end
end

[* | seed:int] -> [*, a:ptr | n:int]
word program
    1000003 * 12345 + rnd!
    4096 strbuf_new sb!
    "import stdlib.sl\nimport float.sl\nimport lang/gvars.sl\n\nglobal x\nglobal mem\n
[*] -> [*]
word fill 24 for i in mem @ i 8 * + i 3 - int>float 1.25 f* 0.5 f+ ! end end

[*] -> [*]
word show
    0 24 for i in 31 * mem @ i 8 * + @ bxor end puti cr
    x @ puti cr
end

" txt
    WORDS for i in i one-word end
    "word main\n    192 alloc mem!\n" txt
    WORDS for i in
        3 for j in
            j 1 <= if "fill " txt end
            3 for 6 chance 8 * "mem @ " txt num " + " txt end
            2 chance if "0.5 2.5 " else "-1.5 3.0 " end txt "w" txt i num " show\n" txt
        end
    end
    "    mem @ 192 free\n    0\nend\n" txt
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

# Which line is the first that differs, and the program's name for it.
[*, want:ptr, want_len:int, got:ptr | got_len:int] -> [*, addr:ptr | len:int]
word first-other
    lines -rot lines
    let gs ws in
        ws strlist_len gs strlist_len min for i in
            ws i strlist_get gs i strlist_get streq not if
                "call " i 2 / int>str str_cat " (of 3 of each word)" str_cat ret
            end
        end
        "one ends sooner"
    end
end

test-each "doubles next to each other are computed as at -O0" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 )
    let shard in
        "L2_FUZZ_SEED" 1 env-int shard + "L2_FUZZ_PROGRAMS" PROGRAMS env-int
        let seed programs in
            shard
            while dup programs < do
                "p.sl" seed program write-scratch 2drop
                "-O0" at-level out str_copy
                let want:str in
                    ";-O2;-O3" ';' split_char let ls in
                        3 for i in
                            ls i strlist_get 2dup at-level
                            out want streq not if
                                "seed " seed int>str str_cat " differs at '" str_cat 2swap str_cat "'\n" str_cat
                                want out first-other str_cat "\n" str_cat "p.sl" scratch-path file_read ignore str_cat fail-test
                            end
                            2drop
                        end
                    end
                end
                seed SHARDS + seed!
                SHARDS +
            end drop
        end
    end
end
