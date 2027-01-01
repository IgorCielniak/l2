# A word defined again: every call is one of the definition that has its name
# once the program is read (the one of the highest priority, the last of
# those), also a call read before it and one in an inline word copied before it.
# In every mode: the ones that copy an inline word's text as its call is read
# (--debug, --check-rstack, --check-dstack, --annotate-asm) and those that copy
# it when the program is written.
#
# The random programs are made from fixed seeds.  Other runs:
#
#   L2_FUZZ_SEED=7 L2_FUZZ_PROGRAMS=1 tools/l2tests/run.sh tools/l2tests/test_redefined.sl
#                              # only seed 7's program (a failure prints its seed)

import ./fuzz_support.sl
import ./tools_support.sl
import stdlib/rand.sl
import lang/short_circuit.sl

const WORDS 12
const PROGRAMS 5              # the rows of the test below

# The options a program is built with, separated by `;`.  The last runs it at
# compile time.
[*] -> [*, addr:ptr | len:int]
word levels
    ";-O0;-O3;--debug;--check-rstack;--check-dstack;--annotate-asm;--debug --check-overflow;--debug --check-rstack --check-dstack;--ct-run-main --no-artifact"
end

# p.sl of the scratch directory built and run at each level: "", or what the
# first level that does not print the text did.
[*, want:ptr | want_len:int] -> [*, addr:ptr | len:int]
word prints-at-all-levels
    let w wn in
        levels ';' split_char let sl in
            sl strlist_len for i in
                sl i strlist_get let l ln in
                    256 strbuf_new "p.sl --no-cache -o p " +s l ln +s strbuf_detach comp
                    code 0 == and-if
                        l ln "--ct-run-main" contains? not if "p" scratch-path cmd_new 20000 cmd_timeout run end
                        # (the compiler's own line follows at compile time)
                        rc 0 == and-if out wn min w wn streq end
                    end
                    not if
                        512 strbuf_new "\n[" +s l ln +s "] must print\n" +s w wn +s
                        "--- printed (status " +s rc +n ")\n" +s out +s err +s strbuf_detach
                        ret
                    end
                end
            end
        end
        ""
    end
end

# The text as p.sl prints that at every level.
[*, text:ptr, text_len:int, want:ptr | want_len:int] -> [*]
word check-prints
    2swap "p.sl" 2swap write-scratch 2drop
    prints-at-all-levels dup if fail-test else 2drop end
end

# ---- The random programs ----------------------------------------------------

global g-rng
global g-sb                 # the text being made
global g-prio               # each word's: the priority of the definition it is,
global g-value              # its number,
global g-calls              # and the two words it adds (-1: none)
global g-made               # how many words there are

# A random number from 0 up to n (not n).
[* | n:int] -> [* | int]
word roll g-rng @ swap rng_below end

[*, ptr | int] -> [*]
word say-s g-sb @ -rot +s drop end
[* | int] -> [*]
word say-n g-sb @ swap +n drop end

# `w3 +`, or nothing for -1.
[* | word:int] -> [*]
word say-call
    dup 0 < if drop ret end
    " w" say-s say-n " +" say-s
end

# A definition's rest from its name on: number + a's + b's.
[*, shape:int, number:int, a:int | b:int] -> [*]
word say-body
    let shape k a b in
        shape match
            [0] => " " say-s k say-n a say-call b say-call
            [1] => " " say-s k say-n " let c in c" say-s a say-call " c! c" say-s b say-call " end" say-s
            [2] => " 0 " say-s k say-n " for 1 + end" say-s a say-call b say-call
            [3] => " " say-s k say-n a say-call b say-call " dup 0 != if ret end 1 +" say-s
            [4] => " " say-s k say-n " >r 0" say-s a say-call " r> +" say-s b say-call
            [5] => " \"" say-s k for "x" say-s end "\" nip" say-s a say-call b say-call
            [6] => " " say-s k say-n a say-call " dup 1 and if" say-s b say-call " else" say-s b say-call " end" say-s
            [_] => " q( " say-s k say-n a say-call " ) qcall" say-s b say-call
        end
        " end\n" say-s
    end
end

# A definition of the word, of a random sort, with a random priority: the one
# its name has now when none has a higher one.
[* | word:int] -> [*]
word define
    let w in
        3 roll 1 + 9 roll 3 roll
        let k shape prio in
            w 0 > if 4 roll if w roll else -1 end else -1 end
            w 0 > if 2 roll if w roll else -1 end else -1 end
            let a b in
                "priority " say-s prio say-n "\n" say-s
                shape 8 == if
                    -1 a! -1 b!
                    2 roll if "inline " say-s end
                    ":asm w" say-s w say-n " {\n    sub r12, 8\n    mov qword [r12], " say-s k say-n
                    "\n    ret\n} ;\n" say-s
                else
                    4 roll if "inline " say-s end
                    "word w" say-s w say-n shape k a b say-body
                end
                prio g-prio @ w 8 * + @ >= if
                    g-prio @ w 8 * + prio !
                    g-value @ w 8 * + k !
                    g-calls @ w 16 * + a !
                    g-calls @ w 16 * + 8 + b !
                end
            end
        end
    end
end

# What the word gives in the end.
[* | word:int] -> [* | any]
word value-of
    dup 0 < if drop 0 ret end
    let w in
        g-value @ w 8 * + @
        g-calls @ w 16 * + @ value-of +
        g-calls @ w 16 * + 8 + @ value-of +
    end
end

# lib.sl and p.sl, which imports it, for the seed; what the program must print.
[* | seed:int] -> [*, want:ptr | want_len:int]
word make-program
    let seed in 24 halloc seed 1 pcg32_init g-rng! end
    WORDS 8 * halloc g-prio! WORDS 8 * halloc g-value! WORDS 16 * halloc g-calls!
    WORDS for i in g-prio @ i 8 * + -1 ! end
    "import stdlib.sl\nimport lang/quot.sl\n" let head hn in
        4096 strbuf_new head hn +s g-sb!
        # (what comes before this one is in lib.sl)
        WORDS 1 - roll let cut in
            WORDS for i in
                i cut == if
                    "lib.sl" g-sb @ strbuf_detach write-scratch 2drop
                    4096 strbuf_new head hn +s "import lib.sl\n" +s g-sb!
                end
                i define
                while 3 roll do i 1 + roll define end
            end
        end
    end
    "word main\n" say-s
    WORDS for i in "    w" say-s i say-n " puti cr\n" say-s end
    "    0\nend\n" say-s
    # (and one after main)
    WORDS roll define
    "p.sl" g-sb @ strbuf_detach write-scratch 2drop
    256 strbuf_new WORDS for i in i value-of +n "\n" +s end strbuf_detach
    g-prio @ hfree g-value @ hfree g-calls @ hfree g-rng @ hfree
end

test-each "random programs that define their words again print the same in every mode" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 )
    "L2_FUZZ_PROGRAMS" PROGRAMS env-int over <= if drop ret end
    "L2_FUZZ_SEED" 1 env-int +
    let seed in
        seed make-program prints-at-all-levels
        dup if
            1024 strbuf_new "seed " +s seed +n -rot +s "\n--- lib.sl\n" +s
            "lib.sl" scratch-path file_read ignore +s "--- p.sl\n" +s "p.sl" scratch-path file_read ignore +s
            strbuf_detach fail-test
        else 2drop end
    end
end

# ---- By hand ---------------------------------------------------------------

test "an inline word copied before one of a higher priority replaces it"
    "import stdlib.sl
inline word answer 1 end
word ask answer end
priority 1
inline word answer 2 end
word main ask puti cr answer puti cr 0 end
" "2\n2\n" check-prints
end

test "a word of an import copied there and replaced by the program, through a prefix too"
    "lib.sl" "import stdlib.sl
inline word answer 0 1 for 1 + end end
inline word twice answer answer + end
word ask twice end
" write-scratch 2drop
    "import lib.sl as m
priority 1
inline word m.answer 3 let a in a 4 + end end
word main m.ask puti cr 0 end
" "14\n" check-prints
end

test "a private word is its file's: another file's of the name replaces nothing"
    "lib.sl" "import stdlib.sl
inline word __answer 1 end
word ask __answer end
" write-scratch 2drop
    "import lib.sl
inline word __answer 5 end
word mine __answer end
priority 1
inline word __answer 2 end
word main ask puti cr mine puti cr 0 end
" "1\n2\n" check-prints
end

test "a word of a template replaced after it was used"
    "import stdlib.sl
import lang/template.sl
template Box(T)
    inline word Box.cells 4 end
    word Box.twice Box.cells Box.cells + end
end
make Fours Box(int)
word before Fours.twice end
priority 1
inline word Fours.cells 10 end
word main before puti cr Fours.cells puti cr 0 end
" "20\n10\n" check-prints
end

test "a word whose copy holds a definition, and one replaced where its copy stands in another's"
    "import stdlib.sl
inline word a 1 end
inline word b a 10 + a + end
inline word c b 100 + b + end
word ask 7 c + a + end
priority 1
inline word b 5 end
priority 2
inline word a 2 end
word main ask puti cr c puti cr 0 end
" "119\n110\n" check-prints
end
