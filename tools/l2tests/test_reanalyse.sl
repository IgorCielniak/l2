# tools/shared/source.sl's analysis of a document after a change (ll_reanalyse,
# which lev runs at each key) against the analysis of the whole text
# (ll_analyse): after each of many random changes of small L2 texts, letters,
# lines and the words that make definitions put in and taken out, both give
# the same tokens and the same definitions, with the same effects.
#
#   selfhost/l2s tools/l2tests/test_reanalyse.sl -o build/l2tests/test_reanalyse
#   L2_REANALYSE_SEED=7 L2_REANALYSE_COUNT=100000 build/l2tests/test_reanalyse

import ./fuzz_support.sl
import ../shared/source.sl

global seed             # the random numbers' state
global quick            # how many changes ll_reanalyse made without a whole analysis

# A random number from 0 up to, not including, n.
[* | n:int] -> [* | int]
word rnd
    seed @ dup 13 shl bxor dup 7 shr bxor dup 17 shl bxor dup seed!
    1 shr swap %
end

# The texts the changes start from: every kind of definition, and what
# reads past its own line (structs, enums, strings and :asm bodies of more
# lines, comments with effects).
[*] -> [* | sl:List(str)]
word texts
    strlist_new
    "import stdlib.sl
import ./other.sl as O
import nowhere.sl

# a comment
# Twice the number.
[* | n:int] -> [* | m:any]
word twice
    # (inside)
    dup + # its end
end
inline
word three \"a string
of two lines\" puts 'x' drop let kind bits in kind bits + end end
const LIMIT 10 end
global here
sized_global there 16
struct Point
    field x     # the place
    field y
    field tags 8 4
end
word last 1 if 2 else 3 end end
" strlist_push
    "[*, a:any:rax | b:any:rbx] -> [* | c:any:rax]
:asm fast { add rax, rbx ; a comment
} ;
[* | a:any] -> [*]
:asm slow
{ add r12, 8
}
;
extern int puts(const char *s)
extern void (*visit)(int a)
extern raw 1 2
callback int cmp(const void *a, const void *b)
cstruct S cfield p struct T* cfield q int end
enum Colour Red Green 7 Blue end
bits Flags One Two end
variant Shape
    case Circle r
    case Square a b:float
end
macro twin 1 $0 $0 ;
type Meters int
type Any (int ptr)
embed DATA \"some.bin\"
word f bits
    variant x 2 end
end
word g enum end
" strlist_push
end

# What a change puts in (between commas).
[*] -> [* | sl:List(str)]
word pieces
    "a,b,x, , ,\n,\n,\n    ,#,# ,\",',`,{,},(,),[,],;,:,1,end,end ,\nend\n,word ,word w ,\nword w2 1 end\n,struct ,\nstruct P2 field z end\n,field k\n,:asm ,extern ,\nextern int q(int z)\n,callback ,import ,import ./other.sl\n,import other.sl,const ,const C 1 end,global ,enum ,\nenum E A B end\n,bits ,variant ,case ,kind ,\ntype K int\n,embed ,macro ,inline ,cfield ,as ,#e [* | a:any] -> [* | b:any]\n,[*] -> [* | n:int],if ,'}',\\,(*,)("
    "," split
end

# The analysis: the document's tokens, and every file's definitions with
# their effects.
[*] -> [*, addr:ptr | len:int]
word dump
    4096 strbuf_new
    0 _ll_ftoks
    let sb t in
        t ll_ntoks for i in
            5 for j in j t i rot ll_tok sb swap strbuf_append_int 32 strbuf_append_char drop end
            sb 10 strbuf_append_char drop
        end
        ll_ndefs for d in
            sb d ll_def_name strbuf_append 32 strbuf_append_char drop
            2 6 range j in j d swap ll_def sb swap strbuf_append_int 32 strbuf_append_char drop end
            sb d ll_effect strbuf_append 10 strbuf_append_char drop
            sb d ll_def_name ll_find strbuf_append_int 10 strbuf_append_char drop
        end
        ll_paths @ strlist_len for j in j sb ll_paths @ rot strlist_get strbuf_append 10 strbuf_append_char drop end
        sb ll_texts @ 0 strlist_get strbuf_append strbuf_detach
    end
end

# The text with a random change (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word change
    pieces
    let a n ps in
        n 1 + rnd
        let p in
            3 rnd 0 == if 0 else ps strlist_len rnd 1 + end
            3 rnd 0 == if 12 rnd else 0 end n p - min
            let k cut in
                a p str_copy
                k if ps k 1 - strlist_get else "" end str_cat
                a p + cut + n p - cut - str_cat
            end
        end
        ps strlist_free
    end
end

# Some changes of the text one after the other, the analysis kept up with
# each: at the end it is what the whole text's is.
[*, addr:ptr | len:int] -> [*]
word round
    str_copy "doc.sl" scratch-path
    let a n pa pn in
        pa pn a n ll_analyse
        20 rnd 1 + for
            a n change
            let b m in
                # (effects asked for between the changes, as the editor does)
                ll_ndefs if ll_ndefs rnd ll_effect 2drop end
                # (a whole analysis empties ll_made)
                ll_made @ "x" str_copy strlist_push ll_made!
                pa pn b m ll_reanalyse
                ll_made @ strlist_len if quick quick @ 1 + ! end
                a n str_free
                b a! m n!
            end
        end
        dump pa pn a n ll_analyse dump
        let xa xn ya yn in
            xa xn ya yn streq not if xa xn ya yn assert-str= end
            xa xn str_free ya yn str_free
        end
        a n str_free pa pn str_free
    end
end

test-each "after random changes: as the whole text's analysis" ( 0 ) ( 1 )
    let which in
        "other.sl" "[*] -> [*]\nword o end\nstruct T field a end\n" write-scratch 2drop
        "/nowhere" ll_root_n! ll_root!
        "L2_REANALYSE_SEED" 1 env-int which 1000003 * + 88172645463325252 bxor seed!
        "L2_REANALYSE_COUNT" 120 env-int for
            texts which strlist_get round
            test-failed? if break end
        end
        # (most changes are ones it keeps up with)
        quick @ "L2_REANALYSE_COUNT" 120 env-int 3 * assert>
    end
end

# After the change the analysis is what the whole text's is.
[*, old:ptr, old_len:int, new:ptr | new_len:int] -> [*]
word same-after
    "doc.sl" scratch-path let a n b m pa pn in
        "/nowhere" ll_root_n! ll_root!
        pa pn a n str_copy ll_analyse
        ll_ndefs for d in d ll_effect 2drop end
        pa pn b m str_copy ll_reanalyse dump
        pa pn b m str_copy ll_analyse dump assert-str=
    end
end

test "an end that is a field's name ends no struct"
    "struct word f bits\n    field# k\n end\nend\nword g 1 end\n" "struct word f bits\n    field# k\n end\nen# d\nword g 1 end\n" same-after
end

test "a type with its brackets on the line after the field's name"
    "struct S field k\ncmp(a, b)\nfield q int end\nword g 1 end\n" "struct S field k\ncmp(a, xb)\nfield q int end\nword g 1 end\n" same-after
    "struct S field k field\ncmp(a, b) end\nword g 1 end\n" "struct S field k fiel\ncmp(a, b) end\nword g 1 end\n" same-after
end

test "a newline in quotes, and a word in the middle of an effect"
    "word f 'x' end\nword g 1 end\n" "word f '\nx' end\nword g 1 end\n" same-after
    "a '\nx' b" ll_tokens let t in t 2 2 ll_tok 1 assert= t 2 3 ll_tok 3 assert= t da_free end
    "[*, a:any | b:any] -> [*\nword w 1 end\n | c:any]\nword f 1 end\n" "[*, a:any | b:anas y] -> [*\nword w 1 end\n | c:any]\nword f 1 end\n" same-after
end

test "an imported file that changed, or is there now, is read again"
    "/nowhere" ll_root_n! ll_root!
    "in.sl" "word one end\n" write-scratch 2drop
    "doc.sl" scratch-path
    let pa pn in
        pa pn "import ./in.sl\nimport ./later.sl\nword f 1 end\n" str_copy ll_analyse
        "one" ll_find 0 assert>=
        pa pn "import ./in.sl\nimport ./later.sl\nword f 12 end\n" str_copy ll_reanalyse
        "in.sl" "word two end\n" write-scratch
        # (its time set, for a file system with coarse ones)
        "touch" cmd_new "-d" cmd_arg "2001-01-01" cmd_arg -rot cmd_arg run
        pa pn "import ./in.sl\nimport ./later.sl\nword f 123 end\n" str_copy ll_reanalyse
        "two" ll_find 0 assert>= "one" ll_find -1 assert=
        "later.sl" "word three end\n" write-scratch 2drop
        pa pn "import ./in.sl\nimport ./later.sl\nword f 1234 end\n" str_copy ll_reanalyse
        "three" ll_find 0 assert>=
    end
end
