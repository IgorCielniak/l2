# feature_fuzz - random valid programs that combine the block words, with
# what they print worked out beside the compiler (test_feature_fuzz.sl
# builds and runs them)
#
#   7 ff-program                 # makes the program of seed 7
#   ff-ok? if ff-text ff-expected end     # its source, and what it must print
#   q( ff-text try-it ) ff-shrink         # makes it smaller while the quotation
#                                         # says it still fails
#
# A program is a tree (nodes of a kind, three cells and children).  Three
# walks read it: ff-text writes it as L2, and finds whether it is a valid
# program (each name read is the one meant where it is read, no break
# outside a loop, no ret out of a try, ...); ff-expected runs it, by the
# rules of docs/reference/locals.md (which defers run when, where a throw lands,
# ...), so a bug that every optimization level has shows too; ff-shrink
# changes it, keeping what is still valid and still fails.
#
# A program has several cases, each a few words calling the ones before
# them and an entry called inside a `try`; each prints the words' output,
# the result or the error, two cells left on the data and return stacks
# around it, and whether an arena scope or a try was left open.
#
# What is made: let (nested, shadowing, NAME!, &NAME), if/elif/else, for
# (named and unnamed, read by loop-index), while, begin, break, continue,
# ret, ?ret, ?fail, defer in every kind of scope (one that throws too),
# throw, try/catch/finally across words, arena-scope, match on numbers
# (constants, ranges, alternatives, guards, `_`), strings and an enum's names, enums, bits and variants,
# quotations with captures, generators, calls through pointers, words
# before and after their callers, recursion, and inline, noinline, pure and
# must-use words, generators given up while they wait, foreach (also over a
# dyn_arr), macros whose expansion
# opens a scope with a defer and goes on with a body given to them, :asm
# words that declare their operands (in general and xmm registers, or left
# in their cell; small ones and ones too large to copy, that change other
# registers, have operands in rbx, r14 or r15, or use rbp), kinds on a
# let's names and after `as`, embedded files.
#
# Not made, as the language does not have them: a ret, break or continue
# out of a try's body, a finally part or a defer (nor a break in a defer's
# own loop), a ?fail in a defer; a defer, a name of an enum, a store
# through a local's address in a pure word; a macro whose expansion is
# a defer of the scope around it; a gen_yield in what gen_free runs.

import stdlib.sl
import str.sl
import time.sl
import lang/gvars.sl
import hma.sl
import strbuf.sl
import dyn_arr.sl
import float.sl
import ./pyrandom.sl
import lang/short_circuit.sl
import lang/is.sl

# ---------------------------------------------------------------------------
#  The tree
# ---------------------------------------------------------------------------

# Expressions: each leaves one cell.
const E_NUM 1           # x
const E_VAR 2           # x the variable, y 1: a loop's index by loop-index
const E_BIN 3           # x the operator; a b
const E_UN 4            # x the operator, y its literal; a
const E_STK 5           # x which stack words; a b
const E_CALL 6          # x the word, y how; the arguments
const E_IF 7            # c a b
const E_BLOCK 8         # a block, then an expression
const E_MATCH 9         # x 1: Hue's names, not str-of's; the value, then a pattern and an expression per clause
const E_TRY 10          # x the error's variable; body, handler
const E_QUOT 11         # x how it is called, y its parameter, z its first
                        # captured copy; argument, body, the variables captured
const E_RS 12           # a kept on the return stack while b runs, added
const E_QRET 13         # a, or the word left with it when it is negative: a checked ?ret
const E_LET 14          # x the variable, value, body
const E_ARENA 15        # whether an arena scope is open
const E_FAIL 16         # a checked ?fail, a brought near 0
const E_ENUM 17         # x the name's number (0 1 2: Hue's, 3 4 5: Perm's)
const E_ASM 19          # x which :asm word, y 1: through a pointer; its arguments
const E_EMBED 20        # x what is read of the embedded files; a
const E_VARIANT 18      # x the fields' first variable, y 1: with a [_] clause;
                        # which, a, b, the value for each clause
# Statements: the stacks as they were.
const S_BLOCK 30        # statements
const S_PRINT 31        # e
const S_DROP 32         # e
const S_SET 33          # x the variable, y 1: added to; e
const S_LET 34          # x the first variable, z how many; values, body
const S_IF 35           # y 1: nested ifs; c1 b1 c2 b2 ... [else]
const S_FOR 36          # x the index's variable, y 1: unnamed, 2: range NAME
                        # (from z); count, body
const S_WHILE 37        # x the counter's variable, y 1: on the stack; count, body
const S_BEGIN 38        # x how many times; body
const S_BREAK 39
const S_CONT 40
const S_RET 41          # e (none in a generator)
const S_DEFER 42        # body
const S_TRY 43          # x 0: plain, 1: catch, 2: finally, y the error's variable;
                        # body, handler
const S_THROW 44        # e
const S_RETHROW 45      # x the error's variable
const S_ARENA 46        # x a cell's variable, y 1: by alloc; its value, body
const S_MATCH 47        # x 1: Hue's names, not str-of's; the value, then a pattern and a block per clause
const S_GEN 48          # x the value's variable, y the generator; argument, body
const S_YIELD 49        # e
const S_EACH 50         # x the element's variable, y 0: a list by foreach, 1: a
                        # dyn_arr, 2: its indexes named, z how many; elements, body
const S_MARK 51         # y 0: a scope a macro opens, its defer prints a's value,
                        # 1: a for loop's; a, body
const N_PAT 60          # x what kind, y, z

# Variables' kinds
const V_LET 0
const V_ADDR 1          # a let read and set through its address
const V_LOOP 2
const V_GLOBAL 3
const V_CELL 4          # a let of a cell's address
const V_FIXED 5         # a let no program sets

# Words' flags
const W_PURE 1
const W_MUST 2
const W_INLINE 4
const W_NOINLINE 8
const W_GEN 16
const W_FUEL 64         # its first parameter counts its recursion down
const W_FLAT 128        # written on one line
const W_ADDR 256        # its parameters read and set through their addresses
const W_LATE 512        # written after the words that call it
const W_REG 1024        # made of what -O3 compiles on registers, with many
                        # :asm words and calls: values kept across those

const FF_VARS 16384
const FF_WORDS 1024
const FF_GLOBALS 3

global ff-nv                            # the variables made (the first are the globals)
sized_global ff-vname 131072
sized_global ff-vkind 131072
global ff-nw                            # the words made
sized_global ff-wnp 8192                # how many parameters
sized_global ff-wv0 8192                # the first variable (the parameters first)
sized_global ff-wnv 8192                # how many variables
sized_global ff-wbody 8192
sized_global ff-wflags 8192
sized_global ff-wcase 8192              # the case it is in
global ff-cases                         # a dyn_arr: each case's call of its entry

[*, i:int | table:ptr] -> [* | any]
word t@ swap 8 * + @ end

[*, any, i:int | table:ptr] -> [*]
word t! swap 8 * + swap ! end

# The program's own :asm words, a0 to a11, 32 cells each.  A word works out
# z from its inputs, then changes registers its declaration does not name,
# and leaves z and inputs of its own; an input it does not read, or only
# passes on, has its register named by the declaration (or a load) alone.
const FF_ASMS 12
const A_N 0             # how many inputs
const A_DECL 1          # its operands are declared
const A_INLINE 2
const A_OUT 3           # z's register
const A_CONST 4         # what z starts from, when that is no input's register
const A_REG 5           # the inputs' registers
const A_OP 9            # what each input does to z (0: nothing, + - bxor, z + 2x)
const A_NOUT 13
const A_OUTS 14         # what it leaves, the top last: an input, -1: z, or -2: y
const A_FOLD 18         # the operators that make one value of those
const A_JUNK 21         # which registers it changes besides, and how
const A_JREG 22
const A_NOPS 23         # too long to be copied
const A_NAMED 24        # an input passed on is written with its register
const A_OUT2 25         # y's register, when it leaves two new values
const A_OP2 26          # ... and how it is made from z (-z, ~z, 3z + 7, z / 8)
sized_global ff-asm 3072

[*, w:int | cell:int] -> [* | v:any]
word a@ swap 32 * + ff-asm t@ end

[*, v:int, w:int | cell:int] -> [*]
word a! swap 32 * + ff-asm t! end

# A new node with no children.
[*, kind:int, int | y:int] -> [* | n:ptr]
word nd
    40 halloc
    let k x y n in
        n k ! n 8 + x ! n 16 + y ! n 24 + 0 ! n 32 + 2 da_new !
        n
    end
end

[* | n:ptr] -> [* | kind:int]
word nk @ end
[* | n:ptr] -> [* | int]
word nx 8 + @ end
[* | n:ptr] -> [* | y:int]
word ny 16 + @ end
[* | n:ptr] -> [* | z:int]
word nz 24 + @ end
[* | ptr] -> [* | any]
word nkids 32 + @ end

[* | n:ptr] -> [* | count:int]
word nlen nkids da_len end

[*, n:ptr | i:int] -> [* | child:any]
word kid swap nkids swap da_get end

[*, n:ptr | child:ptr] -> [* | n:ptr]
word n+ let n c in n 32 + n nkids c da_push ! n end end

[* | v:int] -> [* | n:ptr]
word num E_NUM swap 0 nd end

[*, a:ptr, b:ptr, op:ptr | op_len:int] -> [* | n:ptr]
word bin
    let a b o on in
        E_BIN o on ff-opn 0 nd a n+ b n+
    end
end

[*] -> [*, addr:ptr | len:int]
word ff-ops "+ - * band bor bxor min max == != < > <= >=" end

# The operator's number.
[*, addr:ptr | len:int] -> [* | op:int]
word ff-opn
    let a n in
        ff-ops 32 items-count for i in
            ff-ops 32 i item-at a n streq if i ret end
        end
        "ff-opn: no such operator" die 0
    end
end

[*, kind:int | name:int] -> [* | v:any]
word new-var
    let k c in
        ff-nv @ FF_VARS >= if "feature_fuzz: too many variables" die end
        k ff-nv @ ff-vkind t! c ff-nv @ ff-vname t!
        ff-nv @ 1 ff-nv+!
    end
end

# ---------------------------------------------------------------------------
#  Where a walk is: what may be written there, and the names seen
# ---------------------------------------------------------------------------

sized_global ff-ctx 88
[*] -> [* | ptr]
word c-d ff-ctx end                     # the cells on the data stack
[*] -> [* | ptr]
word c-ld ff-ctx 8 + end                # ... at the loop's start (-1: no break here)
[*] -> [* | ptr]
word c-ret ff-ctx 16 + end              # ret may be written
[*] -> [* | ptr]
word c-pure ff-ctx 24 + end
[*] -> [* | ptr]
word c-mac ff-ctx 32 + end              # in a macro's argument
[*] -> [* | ptr]
word c-def ff-ctx 40 + end              # in a defer (a quotation in one is too)
[*] -> [* | ptr]
word c-sb ff-ctx 48 + end               # the definition's first name in ff-scope
[*] -> [* | ptr]
word c-sn ff-ctx 56 + end               # the names in ff-scope
[*] -> [* | ptr]
word c-lb ff-ctx 64 + end               # the same for the for loops
[*] -> [* | ptr]
word c-ln ff-ctx 72 + end
[*] -> [* | ptr]
word c-gen ff-ctx 80 + end              # in a generator's word

sized_global ff-scope 32768
sized_global ff-loops 8192

[*] -> [* | saved:ptr]
word ctx-save 88 halloc dup ff-ctx 88 memcpy 2drop end

[* | saved:ptr] -> [*]
word ctx-back dup ff-ctx swap 88 memcpy 2drop hfree end

global ff-known         # whether a ?ret can be written in the word

# At a definition's start.
[*] -> [*]
word ctx-word
    c-d 0 ! c-ld -1 ! c-ret c-def @ not ! c-sb c-sn @ ! c-lb c-ln @ ! c-gen 0 !
end

# Inside what no ret or break may leave.
[*] -> [*]
word ctx-shut c-ret 0 ! c-ld -1 ! end

# In a loop's body (a defer has no break, not of its own loop either).
[*] -> [*]
word ctx-loop c-ld c-def @ if -1 else c-d @ end ! end

[* | n:int] -> [*]
word c-d+ c-d @ + c-d swap ! end

# The variable's name is opened.
[* | v:int] -> [*]
word see c-sn @ ff-scope t! c-sn c-sn @ 1 + ! end

[* | v:int] -> [*]
word see-loop c-ln @ ff-loops t! c-ln c-ln @ 1 + ! end

# The variable's name means the variable here.
[* | v:int] -> [* | bool]
word seen?
    let v in
        v FF_GLOBALS < if c-pure @ not ret end
        c-sn @ c-sb @ - for i in
            c-sn @ 1 - i - ff-scope t@
            dup v == if drop 1 ret end
            ff-vname t@ v ff-vname t@ == if 0 ret end
        end
        0
    end
end

# How many for loops are inside the variable's one (-1: it is not around).
# (-1 in ff-loops: a for loop without a variable of the program's.)
[* | v:int] -> [* | k:int]
word loop-at
    let v in
        c-ln @ c-lb @ - for i in
            c-ln @ 1 - i - ff-loops t@ v == if i ret end
        end
        -1
    end
end

[*, w:int | bool] -> [* | set:bool]
word w-flag? swap ff-wflags t@ band 0 != end

# ---------------------------------------------------------------------------
#  The program as text
# ---------------------------------------------------------------------------

global ff-sb
global ff-bad                           # the text is not a valid program
global ff-ind                           # the indent (-1: one line)

[*, addr:ptr | len:int] -> [*]
word o ff-sb @ -rot strbuf_append ff-sb! end

[* | n:int] -> [*]
word on ff-sb @ swap strbuf_append_int ff-sb! end

# A new line (a space in a word written on one).
[*] -> [*]
word o-nl
    ff-ind @ 0 < if " " o ret end
    "\n" o ff-ind @ for "  " o end
end

[*] -> [*]
word o-in ff-ind @ 0 >= if 1 ff-ind+! end end

[*] -> [*]
word o-out ff-ind @ 0 >= if -1 ff-ind+! end end

[*] -> [*]
word bad 1 ff-bad! end

[* | bool] -> [*]
word need not if bad end end

[* | v:int] -> [*]
word o-name
    let v in
        v FF_GLOBALS < if "g" o v on ret end
        ff-sb @ v ff-vname t@ strbuf_append_char ff-sb!
    end
end

global ff-kinds                         # kinds are written (they change nothing)

# A let's name where it is bound, some with a kind.
[* | v:int] -> [*]
word o-bind
    let v in
        v o-name
        ff-kinds @ if
            v ff-vkind t@ match
                [V_LET | V_FIXED] => v 6 % match [0] => ":int" o [1] => ":Num" o [2] => ":any" o [_] => 0 drop end
                [V_CELL] => v 1 band if ":ptr" o end
                [_] => 0 drop
            end
        end
    end
end

[* | w:int] -> [*]
word o-word dup W_GEN w-flag? if "y" else "w" end o on end

# A variable's value.
[* | n:ptr] -> [*]
word o-var
    let n in
        n nx let v in
            n ny if
                v loop-at dup 0 < if drop bad 0 end on " loop-index" o ret
            end
            v seen? need
            v ff-vkind t@ V_ADDR == if "&" o end
            v o-name
            v ff-vkind t@ is? [V_ADDR | V_GLOBAL | V_CELL] if " @" o end
        end
    end
end

# A match clause's pattern.
[* | n:ptr] -> [*]
word o-pat
    let n in
        n nx match
            [0] => "[" o n ny on "]" o
            [1] => "[K" o n ny on "]" o
            [2] => "[" o n ny on ".." o n nz on "]" o
            [3] => "[" o n ny on " | " o n nz on "]" o
            [4] => "[*] when " o n ny on " >" o
            [5] => "[_]" o
            [6] => "[" o n ny on ".." o n nz on "] when 1 band" o
            [7] => "[\"" o n ny ff-str o "\"]" o
            [8] => "[" o n ny ff-member o "]" o
        end
        " => " o
    end
end

# The strings a string match is given: str-of's, then Hue's names.
[* | i:int] -> [*, addr:ptr | len:int]
word ff-str
    match
        [0] => ""
        [1] => "a"
        [2] => "ab"
        [3] => "abc"
        [4] => "red"
        [5] => "green"
        [6] => "blue"
        [_] => ""
    end
end

# The number of the string a string match gets for v (x its node's).
[*, v:int | x:int] -> [* | i:int]
word ff-str-of
    not if 3 band ret end
    match [0] => 4 [5] => 5 [6] => 6 [_] => 0 end
end

[* | i:int] -> [*, addr:ptr | len:int]
word ff-member let i in "Hue.red Hue.green Hue.blue Perm.r Perm.w Perm.x" 32 i item-at end end

[* | i:int] -> [* | v:int]
word ff-member-value
    match [0] => 0 [1] => 5 [2] => 6 [3] => 1 [4] => 2 [_] => 16 end
end

# A pattern's kind, a range with a guard as the range (after it, it can
# never be selected: a warning).
[* | kind:a] -> [* | kind:a]
word pat-kind dup 6 == if drop 2 end end

# The value matched on, and the clauses, each body by the quotation; the
# clauses after a `_` and a pattern twice are not valid.
[*, n:ptr | walk:Quot] -> [*]
word o-match
    let n w in
        n 0 kid o-expr
        n nlen 1 > if n 1 kid nx 7 == if n nx if c-pure @ if bad end " Hue.name" else " str-of" end o end end
        " match" o
        o-in
        n nlen 2 / for i in
            o-nl
            n i 2 * 1 + kid let p in
                p nx 8 == if n n nlen 2 - kid nx 5 == need end
                p nx 5 == i 1 + n nlen 2 / != and if bad end
                p nx 7 == n 1 kid nx 7 == != p nx 5 != and if bad end
                i for j in
                    n j 2 * 1 + kid let q in
                        p nx pat-kind q nx pat-kind == p ny q ny == and p nz q nz == and if bad end
                    end
                end
                p o-pat
            end
            n i 2 * 2 + kid w qcall
        end
        o-out o-nl "end" o
    end
end

# The value of e, just written, dropped (a must-use word's by `ignore`).
[* | e:ptr] -> [*]
word o-drop-of
    let e in e nk E_CALL == and-if e nx W_MUST w-flag? end if " ignore" else " drop" end o end
end

[* | n:ptr] -> [*]
word o-expr
    let n in
        n nk match
            [E_NUM] => n nx on
            [E_VAR] => n o-var
            [E_BIN] =>
                n 0 kid o-expr " " o 1 c-d+ n 1 kid o-expr -1 c-d+
                " " o ff-ops 32 n nx item-at o
            [E_UN] =>
                n 0 kid o-expr " " o
                n nx match
                    [0] => "neg" o
                    [1] => "not" o
                    [2] => "abs" o
                    [3] => "bnot" o
                    [4] => n ny on " /" o
                    [5] => n ny on " %" o
                    [6] => n ny on " shl" o
                    [7] => n ny on " shr" o
                    [9] => ff-kinds @ if " as " o n ny match [1 | 2 | 3] => "Num" [4 | 5] => "any" [_] => "int" end o end
                    [_] => "dup *" o
                end
            [E_STK] =>
                n 0 kid o-expr " " o 1 c-d+ n 1 kid o-expr -1 c-d+
                n nx match
                    [0] => " swap -" o
                    [1] => " over + *" o
                    [2] => " 2dup + -rot - *" o
                    [3] => " nip" o
                    [4] => n 1 kid o-drop-of
                    [5] => " tuck - +" o
                    [_] => c-pure @ if " over + +" else " 1 pick + +" end o
                end
            [E_CALL] => n o-call
            [E_IF] =>
                n 0 kid o-expr " if " o n 1 kid o-expr " else " o n 2 kid o-expr " end" o
            [E_BLOCK] => n 0 kid o-block o-nl n 1 kid o-expr
            [E_MATCH] =>
                n nlen 1 > if n n nlen 2 - kid nx 5 == need else bad end
                n q( o-expr ) o-match
            [E_TRY] =>
                c-pure @ if bad end
                "try " o
                ctx-save ctx-shut n 0 kid o-expr ctx-back
                " catch err_code let " o n nx o-bind " in " o
                ctx-save n nx see n 1 kid o-expr ctx-back
                " end end" o
            [E_QUOT] => n o-quot
            [E_RS] =>
                n 0 kid o-expr " >r " o
                ctx-save ctx-shut n 1 kid o-expr ctx-back
                " r> +" o
            [E_QRET] =>
                c-ret @ c-gen @ not and need
                n 0 kid o-expr
                # (what lies under the error goes, whatever it is; but how much that
                # is has to be known)
                ff-known @ if " checked ?ret" o
                else " dup 0 < if >r " o c-d @ o-drops "r> ret end" o end
            [E_LET] =>
                n 0 kid o-expr " let " o n nx o-bind " in " o
                ctx-save n nx see n 1 kid o-expr ctx-back
                " end" o
            [E_ARENA] => c-pure @ if bad end "arena_current 0 !=" o
            [E_FAIL] => c-pure @ c-def @ or if bad end n 0 kid o-expr " 1023 band 500 - checked ?fail \"m\"" o
            [E_ENUM] => n nx ff-member o
            [E_VARIANT] => n o-variant
            [E_ASM] =>
                c-pure @ n ny n nx 16 >= and-if n nx 16 - A_JUNK a@ 10 == end or and n nlen n nx asm-args != or if bad end
                n nlen for i in n i kid o-expr " " o 1 c-d+ end
                n nlen neg c-d+
                n ny if "&" o end n nx o-asm-name
                n ny if " call" o end
                n nx 16 < if n nx match [1 | 2] => " -" o [3] => " *" o [_] => 0 drop end
                else
                    n nx 16 - let w in
                        w A_NOUT a@ 1 - for i in " " o w A_FOLD i + a@ match [0] => "+" [1] => "bxor" [_] => "-" end o end
                    end
                end
            [E_EMBED] =>
                c-pure @ if bad end
                n 0 kid o-expr
                n nx match
                    [0] => " 7 band D0 drop + u8@" o
                    [1] => " D0 nip +" o
                    [2] => " D1 nip D1 drop u8@ + +" o
                    [_] => " D0 + u8@ +" o
                end
            [_] => bad
        end
    end
end

[* | which:int] -> [* | n:int]
word asm-args
    dup 16 >= if 16 - A_N a@ ret end
    is? [7 | 15] if 3 else 2 end
end

# The :asm words, a-NAME each.
[*] -> [*, addr:ptr | len:int]
word asm-text
    "
[*, a:any:rax | b:any:rbx] -> [* | c:any:rax]
:asm a-mix { lea rax, [rax + rbx*2] } ; pure
[*, a | b:any:rbx] -> [*, a | c:any:rbx]
:asm a-keep { add rbx, 5 } ; pure
[*, a:rbx | b:r14] -> [*, b | a]
inline :asm a-swap { } ; pure
[*, a:rdi | b:any:rsi] -> [*, c:any:rax | a]
:asm a-tee { lea rax, [rdi + rsi] } ; pure
[*, a:int:xmm1 | b:int:xmm0] -> [* | c:int:xmm1]
:asm a-xor { pxor xmm1, xmm0 } ; pure
[*, a:any:xmm7 | b:any:r9] -> [* | c:any:rdx]
:asm a-add {
    movq rdx, xmm7
    mov r15, 2
    mov rcx, 4
    mov r11, 5
    add rdx, r9
} ; pure
[*, a:any:rax | b:any] -> [* | c:any:rax]
:asm a-drop { neg rax } ; pure
[*, a:any:r8, b:any:r9 | c:any:r10] -> [* | d:any:r11]
:asm a-three {
    lea r11, [r8 + r9*2]
    sub r11, r10
} ; pure
[*, a:any:rcx | b:any:rdx] -> [* | c:any:rsi]
:asm a-loop {
    and rcx, 7
    mov rsi, rdx
    mov r8, 1
    mov r9, 2
    mov r10, 3
    mov r11, 4
    mov rdi, 5
    mov rax, 6
.again:
    add rsi, 3
    dec rcx
    jns .again
} ; pure
[*, a:any:xmm2 | b:any:r14] -> [* | c:any:xmm3]
:asm a-many {
    movq rax, xmm2
    imul rax, r14
    movq xmm3, rax
    mov rbx, 1
    mov rcx, 2
    mov rdx, 3
    mov rsi, 4
    mov rdi, 5
    mov r8, 6
    mov r9, 7
    mov r14, 8
    mov r15, 9
    pxor xmm0, xmm0
    pxor xmm1, xmm1
} ; pure
[*, a:any:r14 | b:any:rax] -> [* | c:any:rax]
:asm a-hi { sub rax, r14 } ; pure
[*, a:any:r15 | b:any:rbx] -> [* | c:any:r15]
:asm a-last { lea r15, [r15 + rbx*4] } ; pure
[*, a:any:rbx | b:any:rcx] -> [* | c:any:rbx]
:asm a-base {
    push rbp
    mov rbp, rcx
    sub rbx, rbp
    mov r14, rbp
    pop rbp
} ; pure
[*, a:any | b:any] -> [* | c:any]
inline :asm a-text {
    mov rax, [r12]
    mov rbx, [r12 + 8]
    add r12, 8
    lea rax, [rax + rbx*2]
    mov [r12], rax
} ; pure
[*, a:any | b:any] -> [* | c:any]
:asm a-plain {
    mov r14, [r12]
    mov r15, [r12 + 8]
    add r12, 8
    xor r15, r14
    mov [r12], r15
    mov rbx, r14
} ; pure
[*, a:any:rbx, b:any:r14 | c:any:r15] -> [* | d:any:rbx]
:asm a-all {
    and rbx, 3
.next:
    add r14, r15
    dec rbx
    jns .next
    mov rbx, r14
    mov r14, 11
    mov r15, 12
} ; pure
"
end

[* | r:int] -> [*]
word o-reg let r in "rax rbx rcx rdx rsi rdi r8 r9 r10 r11 r14 r15" 32 r item-at o end end

[* | r:int] -> [*]
word o-reg8 let r in "al bl cl dl sil dil r8b r9b r10b r11b r14b r15b" 32 r item-at o end end

[* | r:int] -> [*]
word o-reg32 let r in "eax EBX ecx edx esi edi r8d r9d r10d r11d R14D r15d" 32 r item-at o end end

# Whether the word's junk changes the register.
[*, w:int | r:int] -> [* | bool]
word junk-hits?
    let w r in
        w A_JREG a@ r == let own in
            w A_JUNK a@ match
                [0] => 0
                [3] => r 4 <
                [4] => r is? [0 | 3]
                [5] => r is? [0 | 2 | 3]
                [10] => r is? [0 | 2 | 9]
                [11] => own r 4 == or
                [12] => own r 0 == or r 5 == or
                [_] => own
            end
        end
    end
end

[* | w:int] -> [*]
word o-junk
    let w in
        w A_JREG a@ let g in
            w A_JUNK a@ match
                [1] => "    mov " o g o-reg32 ", 77\n" o
                [2] => "    mov " o g o-reg8 ", 5\n" o
                [3] => "    xor ecx, ecx\n    xor eax, eax\n    cpuid\n" o
                [4] => "    mov eax, 3\n    mov edx, 5\n    mul rdx\n" o
                [5] => "    xor edx, edx\n    mov eax, 9\n    mov ecx, 2\n    div rcx\n" o
                [6] => "    push " o g o-reg "\n    mov " o g o-reg ", 5\n    pop " o g o-reg "\n" o
                [7] => "    push 11\n    pop " o g o-reg "\n" o
                [8] => "    mov " o g o-reg ", 3\n.turn:\n    dec " o g o-reg "\n    jnz .turn\n" o
                [9] => "    movq xmm3, r12\n    movq " o g o-reg ", xmm3\n" o
                [10] => "    mov eax, 39\n    syscall\n" o
                [11] => "    xchg " o g o-reg ", rsi\n" o
                [12] => "    mov eax, 1\n    cmp eax, eax\n    setne dil\n    cmove " o g o-reg ", rax\n" o
                [_] => 0 drop
            end
        end
    end
end

# A word of the table, or a fixed one of asm-text.
[* | w:int] -> [*]
word o-asm-name
    let w in
        "a" o
        w 16 < if "-" o "mix keep swap tee xor add drop three loop many hi last base text plain all" 32 w item-at o
        else w 16 - on end
    end
end

# How many of the outputs are the input.
[*, w:int | input:int] -> [* | n:int]
word asm-outs
    let w c in
        0 w A_NOUT a@ for i in w A_OUTS i + a@ c == if 1 + end end
    end
end

# Whether it leaves both z and y.
[* | w:int] -> [* | bool]
word asm-two? -2 asm-outs end

# The register that an output (a cell of A_OUTS) is left in.
[*, w:int | out:int] -> [* | r:any]
word asm-out-reg
    let w c in c -2 == if w A_OUT2 elif c 0 < if w A_OUT else w A_REG c + end a@ end
end

# One side of a declaration, or of the effect of a word that has
# none.
[*, w:int | outs:int] -> [*]
word o-asm-side
    let w outs in
        outs if w A_NOUT a@ else w A_N a@ end let n in
            "[*" o
            n for i in
                i n 1 - == if " | " else ", " end o
                outs if w A_OUTS i + a@ else i end let c in
                    # (an output that is an input has its name, or one more and its register)
                    c 0 < if c -2 == if "y" else "z" end o i on else "abcd" drop c + 1 o end
                    outs c 0 >= and and-if w A_DECL a@ if w A_NAMED a@ w c asm-outs 1 == and else 1 end end
                    let more in
                        more if i on end
                        ":any" o
                        w A_DECL a@ if
                            c 0 < if ":" o w c asm-out-reg o-reg
                            elif outs not more or if ":" o w A_REG c + a@ o-reg end
                        end
                    end
                end
            end
            "]" o
        end
    end
end

# A word of the table, its definition.
[* | w:int] -> [*]
word o-asm
    let w in
        w A_N a@ w A_NOUT a@ w A_DECL a@ let n q decl in
            w 0 o-asm-side " -> " o w 1 o-asm-side "\n" o
            w A_INLINE a@ if "inline " o end
            ":asm a" o w on
            " {\n" o
            decl not if n for i in "    mov " o w A_REG i + a@ o-reg ", [r12 + " o n 1 - i - 8 * on "]\n" o end end
            w A_CONST a@ dup 0 >= if "    mov " o w A_OUT a@ o-reg ", " o on "\n" o else drop end
            n for i in
                w A_OP i + a@ let k in
                    k if
                        "    " o k match [1] => "add " [2] => "sub " [3] => "xor " [_] => "lea " end o
                        w A_OUT a@ o-reg ", " o
                        k 4 == if "[" o w A_OUT a@ o-reg " + " o w A_REG i + a@ o-reg "*2]" o else w A_REG i + a@ o-reg end
                        "\n" o
                    end
                end
            end
            w asm-two? if
                "    mov " o w A_OUT2 a@ o-reg ", " o w A_OUT a@ o-reg "\n    " o
                w A_OP2 a@ match [0] => "neg " [1] => "not " [2] => "lea " [_] => "sar " end o
                w A_OUT2 a@ o-reg
                w A_OP2 a@ match
                    [2] => ", [" o w A_OUT2 a@ o-reg "*3 + 7]" o
                    [3] => ", 3" o
                    [_] => 0 drop
                end
                "\n" o
            end
            w o-junk
            w A_NOPS a@ if 9 for "    nop\n" o end end
            decl not if
                n q > if "    add r12, " o n q - 8 * on "\n" o elif n q < if "    sub r12, " o q n - 8 * on "\n" o end
                q for i in
                    "    mov [r12 + " o q 1 - i - 8 * on "], " o
                    w w A_OUTS i + a@ asm-out-reg o-reg "\n" o
                end
            end
            "} ;" o w A_JUNK a@ 10 == if "\n" else " pure\n" end o
        end
    end
end

# A register none of the mask, often one that -O3 keeps for a caller.
[* | taken:int] -> [* | r:int]
word m-reg-of
    let taken in
        begin
            0.5 g-chance if "1 10 11" g-pick parse_int drop else 0 11 g-int end
            dup 1 swap shl taken band 0 == if ret end
            drop
        again
    end
end

# How the word makes its second value y, and where: in the register of an
# input that it does not leave, or in one of its own.
[*, w:int | taken:int] -> [*]
word m-out2
    let w taken in
        0 3 g-int w A_OP2 a!
        w A_N a@ for i in
            w A_REG i + a@ w A_OUT a@ != w i asm-outs 0 == and if
                0.4 g-chance if w A_REG i + a@ w A_OUT2 a! ret end
            end
        end
        taken 1 w A_OUT a@ shl bor m-reg-of w A_OUT2 a!
    end
end

# Makes a word of the table.
[* | w:int] -> [*]
word m-asm-word
    let w in
        32 for i in 0 w i a! end
        0.1 g-chance if 0 else 1 4 g-int end 0.6 g-chance 0.45 g-chance 0.5 g-chance let n decl inl two in
            n w A_N a! decl w A_DECL a! inl w A_INLINE a!
            0 let taken in
                n for i in taken taken m-reg-of dup w A_REG i + a! 1 swap shl bor taken! end
                # z starts from an input, or from a number
                0.5 g-chance n and if 0 n 1 - g-int else -1 end let own in
                    own 0 >= if w A_REG own + a@ -1 else taken m-reg-of 0 99 g-int end
                    w A_CONST a! w A_OUT a!
                    n for i in i own != if 0.45 g-chance if 1 4 g-int w A_OP i + a! end end end
                    # (a declaration names a register for one output: z is there once)
                    decl n 1 == and own 0 == and n 0 == or if two if 2 else 1 end else 1 4 g-int end let q in
                        q w A_NOUT a!
                        0 q 1 - g-int let at in
                            q for i in
                                n if 0 n 1 - g-int else 0 end let c in
                                    decl c own == and if c 1 + n % c! end
                                    i at == c own == or if -1 else c end w A_OUTS i + a!
                                end
                            end
                            two q 1 > and if -2 w A_OUTS at 1 + 0 q 2 - g-int + q % + a! w taken m-out2 end
                        end
                        3 for i in 0 2 g-int w A_FOLD i + a! end
                        0.6 g-chance if 0 else 0 12 g-int end w A_JUNK a!
                        0 11 g-int w A_JREG a!
                        # (not a register of what it leaves)
                        w w A_OUT a@ junk-hits? w asm-two? if w w A_OUT2 a@ junk-hits? or end
                        q for i in w A_OUTS i + a@ let c in c 0 >= if w w A_REG c + a@ junk-hits? or end end end
                        if 0 w A_JUNK a! end
                    end
                end
            end
            0.2 g-chance w A_NOPS a!
            0.4 g-chance w A_NAMED a!
        end
    end
end

[* | n:ptr] -> [*]
word o-call
    let n in
        n nx let w in
            c-pure @ if w W_PURE w-flag? n ny 0 == and need end
            n nlen for i in n i kid o-expr " " o 1 c-d+ end
            n nlen neg c-d+
            n ny match
                [0] => w o-word
                [1] => "&" o w o-word " call" o
                [_] => "&" o w o-word " quot qcall" o
            end
        end
    end
end

# A quotation called where it is made, called through a local and freed,
# or given to a word that calls it twice.
[* | n:ptr] -> [*]
word o-quot
    let n in
        c-pure @ if bad end
        n nx 1 != if n 0 kid o-expr " " o end
        "q( " o
        n nlen 2 - let c in
            c for i in
                n i 2 + kid let s in
                    s nx seen? s nx ff-vkind t@ dup V_GLOBAL != swap V_CELL != and and need
                    s nx o-name " " o
                end
            end
            c if "| " o end
            "let " o n ny o-name " in " o
            ctx-save
            ctx-word
            c for i in n nz i + see end
            n ny see
            n 1 kid o-expr
            ctx-back
        end
        " end )" o
        n nx match
            [0] => " qcall" o
            [1] =>
                " let Q in " o n 0 kid o-expr " Q qcall Q qfree end" o
            [_] => " q-twice" o
        end
    end
end

# A Shape made, taken apart and freed.
[* | n:ptr] -> [*]
word o-variant
    let n in
        c-pure @ if bad end
        n 1 kid o-expr " " o 1 c-d+ n 2 kid o-expr " " o 1 c-d+ n 0 kid o-expr -2 c-d+
        " if Shape.rect else drop Shape.circle end let S in S match [Shape.circle " o
        n nx o-name "] => " o
        ctx-save n nx see n 3 kid o-expr ctx-back
        n ny if " [_] => " else " [Shape.rect " o n nx 1 + o-name " " o n nx 2 + o-name "] => " end o
        ctx-save n ny not if n nx 1 + see n nx 2 + see end n 4 kid o-expr ctx-back
        " end S Shape.free end" o
    end
end

[* | n:ptr] -> [*]
word o-block
    let n in
        n nk S_BLOCK == need
        n nlen for i in o-nl n i kid o-stmt end
    end
end

# A block inside a construct, its words indented.
[* | n:ptr] -> [*]
word o-body o-in o-block o-out o-nl end

# Whether an `if` is written anywhere in the tree (not one that ?ret and ?fail put there: it is
# no elif's).
[* | n:ptr] -> [* | bool]
word has-if?
    let n in
        n nk E_IF == n nk S_IF == or n nk E_VARIANT == or n nk E_QRET == ff-known @ not and or if 1 ret end
        n nlen for i in n i kid has-if? if 1 ret end end
        0
    end
end

# The if's test at child i, and what comes after it (an elif's test has no
# `if` of its own: it would be the elif's).
[*, n:ptr | i:int] -> [*]
word o-if
    let n i in
        n i kid o-expr " if" o
        n i 1 + kid o-body
        n nlen i 2 + - let left in
            left 1 == if "else" o n i 2 + kid o-body
            elif left 1 > if
                n ny n i 2 + kid has-if? or let nested in
                    nested if "else " else "elif " end o
                    n i 2 + o-if
                    nested if "end " o end
                end
            end
        end
    end
end

[* | n:int] -> [*]
word o-drops for "drop " o end end

[* | n:ptr] -> [*]
word o-stmt
    let n in
        n nk match
            [S_BLOCK] => n o-block
            [S_PRINT] => c-pure @ if bad end n 0 kid o-expr " pr" o
            [S_DROP] =>
                n 0 kid let e in
                    e o-expr e o-drop-of
                end
            [S_SET] => n o-set
            [S_LET] =>
                n nz for i in n i kid o-expr " " o 1 c-d+ end
                n nz neg c-d+
                "let " o
                n nz for i in n nx i + o-bind " " o end
                "in" o
                ctx-save n nz for i in n nx i + see end n n nz kid o-body ctx-back
                "end" o
            [S_IF] => n 0 o-if "end" o
            [S_FOR] =>
                n ny 2 == if n nz on " " o 1 c-d+ end
                n 0 kid o-expr " 3 band " o
                n ny 2 == if n nz on " + " o -1 c-d+ end
                n ny 2 == if "range " else "for " end o
                n ny 1 != if n nx o-name " in" o end
                ctx-save ctx-loop
                n nx see-loop n ny 1 != if n nx see end
                n 1 kid o-body ctx-back
                "end" o
            [S_WHILE] =>
                n 0 kid o-expr " 3 band " o
                ctx-save
                n ny if
                    "while dup 0 > do 1 -" o 1 c-d+ ctx-loop n 1 kid o-body "end drop" o
                else
                    n nx let v in
                        "let " o v o-bind " in while " o v o-name " 0 > do " o
                        v o-name " 1 - " o v o-name "!" o
                        ctx-loop v see n 1 kid o-body "end end" o
                    end
                end
                ctx-back
            [S_BEGIN] =>
                c-def @ if bad end
                "0 begin 1 + dup " o n nx on " > if break end" o
                ctx-save 1 c-d+ ctx-loop n 0 kid o-body ctx-back
                "again drop" o
            [S_BREAK] => c-ld @ 0 >= need c-d @ c-ld @ - o-drops "break" o
            [S_CONT] => c-ld @ 0 >= need c-d @ c-ld @ - o-drops "continue" o
            [S_RET] =>
                c-ret @ need
                c-gen @ n nlen 0 == == need
                c-d @ o-drops
                n nlen if ctx-save c-d 0 ! n 0 kid o-expr " " o ctx-back end
                "ret" o
            [S_DEFER] =>
                c-def @ c-pure @ or if bad end
                "defer" o
                ctx-save ctx-shut c-d 0 ! c-def 1 ! n 0 kid o-body ctx-back
                "end" o
            [S_TRY] =>
                c-pure @ if bad end
                "try" o
                ctx-save ctx-shut n 0 kid o-body ctx-back
                n nx match
                    [1] =>
                        "catch err_code let " o n ny o-name " in" o
                        ctx-save n ny see n 1 kid o-body ctx-back
                        "end " o
                    [2] => "finally" o ctx-save ctx-shut n 1 kid o-body ctx-back
                    [_] => 0 drop
                end
                "end" o
            [S_THROW] =>
                c-pure @ if bad end
                n 0 kid o-expr " 1023 band 1 + throw" o
            [S_RETHROW] =>
                c-pure @ if bad end
                n nx seen? need
                n nx o-name " 65535 min rethrow" o
            [S_ARENA] =>
                c-pure @ if bad end
                "arena-scope " o n 0 kid o-expr " " o
                n ny if "1 arena_redirect 16 alloc" else "arena_current 16 arena_alloc" end o
                " tuck swap ! let " o n nx o-bind " in" o
                ctx-save n nx see n 1 kid o-body ctx-back
                "end end" o
            [S_MATCH] => n q( o-body ) o-match
            [S_GEN] =>
                c-pure @ if bad end
                "&" o n ny o-word " " o 1 c-d+ n 0 kid o-expr -1 c-d+
                " gen_new_arg dup foreach let " o n nx o-name " in" o
                ctx-save 1 c-d+ ctx-loop n nx see n 1 kid o-body ctx-back
                "end end gen_free" o
            [S_EACH] => n o-each
            [S_MARK] =>
                c-pure @ c-mac @ or if bad end
                n ny if "each-marked " else "marked " end o
                n 0 kid dup nk E_NUM == need o-expr " `" o
                ctx-save c-mac 1 !
                # (the scope the macro opens has names of its own)
                n ny if ctx-loop -1 see-loop end
                n 1 kid o-body ctx-back
                "`" o
            [S_YIELD] => c-gen @ need n 0 kid o-expr " gen_yield" o
            [_] => bad
        end
    end
end

# A loop over a list or a dyn_arr.
[* | n:ptr] -> [*]
word o-each
    let n in
        c-pure @ n nlen n nz 1 + != or if bad end
        n ny 0 == if
            # (the elements of a list are read on its own stack)
            "[ " o n nz for i in n i kid dup nk E_NUM == over nk E_VAR == or need o-expr " " o end "] " o
            "foreach let " o n nx o-bind " in" o
            ctx-save ctx-loop
        else
            "4 da_new " o 1 c-d+
            n nz for i in n i kid o-expr " da_push " o end
            -1 c-d+
            "let L:List in L foreach " o
            n ny 2 == if "i in " o end "let " o n nx o-bind " in" o
            n ny 2 == if " i 1 band drop" o end
            ctx-save ctx-loop
            n ny 2 == if -1 see-loop end
        end
        n nx see n n nz kid o-body ctx-back
        n ny if "end end L da_free end" else "end end" end o
    end
end

[* | n:ptr] -> [*]
word o-set
    let n in
        n nx let v in
            v seen? need
            # (a pure word's stores are followed for NAME! only)
            v ff-vkind t@ V_ADDR == c-pure @ and if bad end
            v ff-vkind t@ match
                [V_LET] =>
                    n ny if v o-name " " o 1 c-d+ end
                    n 0 kid o-expr
                    n ny if -1 c-d+ " +" o end
                    " " o v o-name "!" o
                [V_GLOBAL] => n 0 kid o-expr " " o v o-name n ny if "+!" else "!" end o
                [V_ADDR | V_CELL] =>
                    v ff-vkind t@ V_ADDR == let by in
                    by if "&" o end v o-name " " o 1 c-d+
                    n ny if by if "&" o end v o-name " @ " o 1 c-d+ end
                    end
                    n 0 kid o-expr
                    n ny if " +" o -1 c-d+ end
                    -1 c-d+ " !" o
                [_] => bad
            end
        end
    end
end

# Nothing in the tree is called in a way that hides what it does to the stack: through a
# pointer, as a quotation, by a generator.
[* | n:ptr] -> [* | bool]
word all-known?
    let n in
        n nk is? [E_QUOT | S_GEN] if 0 ret end
        n nk is? [E_CALL | E_ASM] and-if n ny end if 0 ret end
        n nlen for i in n i kid all-known? not if 0 ret end end
        1
    end
end

# A word's definition.
[* | w:int] -> [*]
word o-def
    let w in
        w ff-wbody t@ all-known? ff-known!
        c-sn 0 ! c-ln 0 ! c-def 0 ! ctx-word
        c-pure w W_PURE w-flag? !
        c-gen w W_GEN w-flag? !
        w ff-wnp t@ let np in
            "\n[*" o
            np for i in i np 1 - == if " | p" else ", p" end o i on ":any" o end
            w W_GEN w-flag? if "] -> [*]\n" else "] -> [* | any]\n" end o
            w W_INLINE w-flag? if "inline " o end
            "word " o w o-word
            w W_FLAT w-flag? if -1 else 1 end ff-ind!
            o-nl "let " o
            np for i in w ff-wv0 t@ i + dup o-bind " " o see end
            "in" o o-in
            w W_GEN w-flag? if w ff-wbody t@ o-block else o-nl w ff-wbody t@ o-expr end
            o-out o-nl "end" o
            o-out o-nl "end" o
        end
        w W_PURE w-flag? if " pure" o end
        w W_MUST w-flag? if " must-use" o end
        w W_NOINLINE w-flag? if " noinline" o end
        "\n" o
    end
end

[*] -> [* | bool]
word ff-has-gen? ff-nw @ for i in i W_GEN w-flag? if 1 ret end end 0 end

# The tree uses the word of the table.
[*, n:ptr | w:int] -> [* | bool]
word asm-in?
    let n w in
        n nk E_ASM == n nx w 16 + == and if 1 ret end
        n nlen for i in n i kid w asm-in? if 1 ret end end
        0
    end
end

[* | w:int] -> [* | bool]
word asm-used?
    let w in
        ff-nw @ for i in i ff-wbody t@ dup if w asm-in? end if 1 ret end end
        ff-cases @ da_len for i in ff-cases @ i da_get dup if w asm-in? end if 1 ret end end
        0
    end
end

# The program's source (a new string); ff-bad is 1 when it is not valid.
[*] -> [*, addr:ptr | len:int]
word ff-text
    0 ff-bad!
    8192 strbuf_new ff-sb!
    "import stdlib.sl\nimport except.sl\nimport arena.sl\nimport lang/quot.sl\nimport lang/gvars.sl\nimport arr.sl\nimport lang/enum.sl\nimport dyn_arr.sl\n" o
    ff-has-gen? if "import gen.sl\n" o end
    "\nglobal g0\nglobal g1\nglobal g2\nconst K0 0\nconst K1 3\nconst K2 -2\nconst K3 5\nenum Hue red green 5 blue end\nbits Perm r w x 16 end\nvariant Shape case circle r:int case rect w:int h:int end\ntype Num int\nembed D0 \"d0.txt\"\nembed D1 \"d1.txt\"\n" o
    "macro marked (n b) `$n let M in defer M pr end $b end` emit ;\nmacro each-marked (n b) `$n for defer 77 pr end $b end` emit ;\n" o
    asm-text o
    FF_ASMS for w in w asm-used? if w o-asm end end
    "\n[* | n:any] -> [*]\nword pr puti 32 putc end\n" o
    "\n[* | n:int] -> [*, addr:ptr | len:int]\nword str-of 3 band match [0] => \"\" [1] => \"a\" [2] => \"ab\" [_] => \"abc\" end end pure\n" o
    "\n[*, x:any | q:Quot] -> [* | any]\nword q-twice let x q in x q qcall x 1 + q qcall + end end\n" o
    2 for pass in
        ff-nw @ for w in
            w ff-wbody t@ 0 != w W_LATE w-flag? pass == and if w o-def end
        end
    end
    ff-cases @ da_len let nc in
        nc for i in
            ff-cases @ i da_get let c in
                c if
                    c-sn 0 ! c-ln 0 ! c-def 0 ! ctx-word c-pure 0 !
                    "\n[*] -> [*]\nword case" o i on
                    "\n  \"#" o i on " \" write_buf 4242 1717 >r\n  try " o
                    ctx-shut c o-expr
                    " pr catch err_code let e in \"E\" write_buf e pr end end\n" o
                    "  r> pr pr arena_current pr exc_depth pr cr\nend\n" o
                end
            end
        end
        "\nword main\n" o
        nc for i in ff-cases @ i da_get if "  case" o i on "\n" o end end
    end
    "  g0 @ pr g1 @ pr g2 @ pr cr\n  0\nend\n" o
    ff-sb @ strbuf_detach
end

# ---------------------------------------------------------------------------
#  What the program prints
# ---------------------------------------------------------------------------

const R_BREAK 1
const R_CONT 2
const R_RET 3
const R_THROW 4
const R_CLOSE 5         # gen_free of a generator that waits: what it has open ends
const R_LIMIT 6         # too long a run: not a program to test
const R_GONE 7          # a generator given up while it waits, not freed: nothing of it runs

const ENV_CELLS 65536
const STEP_LIMIT 6000
const OUT_LIMIT 1500

global ff-out
sized_global ff-env 524288
global r-top                            # ff-env's cells in use
global r-fb                             # where the running word's variable 0 would be
sized_global r-g 24                     # the globals
sized_global r-defers 65536             # the defers to run, the innermost scope's last
sized_global r-dfb 65536
global r-nd
global r-st                             # how the code run last ended (0: at its end)
global r-v                              # the value of a ret or a throw
global r-steps
global r-deep
global r-arena                          # the arena scopes open
global r-use                            # the generator loop running (0: none), a node
global r-use-fb
global r-use-up                         # the record of the one around it
global r-closing                        # the running generator is ended by gen_free

[* | v:int] -> [* | addr:ptr]
word r-var
    dup FF_GLOBALS < if 8 * r-g + ret end
    8 * r-fb @ +
end

[*] -> [*]
word step 1 r-steps+! r-steps @ STEP_LIMIT > if R_LIMIT r-st! end end

[* | n:int] -> [*]
word say-n
    ff-out @ swap strbuf_append_int 32 strbuf_append_char ff-out!
end

# Leaves a scope: its defers run, the latest first, whatever ends it.
[* | base:any] -> [*]
word scope-out
    let base in
        while r-nd @ base > do
            -1 r-nd+!
            r-st @ R_LIMIT < if
                r-st @ r-v @ r-fb @ let st v fb in
                    0 r-st!
                    r-nd @ r-dfb t@ r-fb!
                    r-nd @ r-defers t@ run-stmt
                    fb r-fb!
                    r-st @ 0 == if st r-st! v r-v! end
                end
            end
        end
    end
end

[* | n:int] -> [*]
word arena-out r-arena! end

[*, a:int | n:ptr] -> [* | v:int]
word r-un
    let a n in
        n ny let k in
            n nx match
                [0] => a neg
                [1] => a not
                [2] => a abs
                [3] => a bnot
                [4] => a k /
                [5] => a k %
                [6] => a k shl
                [7] => a k shr
                [9] => a
                [_] => a a *
            end
        end
    end
end

[*, a:int, b:int | op:int] -> [* | v:int]
word r-bin
    match
        [0] => +
        [1] => -
        [2] => *
        [3] => band
        [4] => bor
        [5] => bxor
        [6] => min
        [7] => max
        [8] => ==
        [9] => !=
        [10] => <
        [11] => >
        [12] => <=
        [_] => >=
    end
end

[*, a:int, b:int | which:int] -> [* | v:int]
word r-stk
    let a b w in
        w match
            [0] => b a -
            [1] => a b a + *
            [2] => a b + a b - *
            [3] => b
            [4] => a
            [5] => a b - b +
            [_] => a b + a +
        end
    end
end

# What d0.txt holds (d1.txt is empty); at least 8 bytes.
[*] -> [*, addr:ptr | len:int]
word ff-data0 "hello, embed\n" end

[*, a:int, b:int, c:int | which:int] -> [* | v:int]
word r-asm
    let a b c w in
        w match
            [0] => a b 2 * +
            [1] => a b 5 + -
            [2] => b a -
            [3] => a b + a *
            [4] => a b bxor
            [5] => a b +
            [6] => a neg
            [7] => a b 2 * + c -
            [8] => a 7 band 1 + 3 * b +
            [10] => b a -
            [11] => a b 4 * +
            [12] => a b -
            [13] => a 2 * b +
            [14] => a b bxor
            [15] => a 3 band 1 + c * b +
            [_] => a b *
        end
    end
end

[*, v:int | pat:ptr] -> [* | bool]
word fits?
    let v p in
        p nx match
            [0] => v p ny ==
            [1] => v p ny match [0] => 0 [1] => 3 [2] => -2 [_] => 5 end ==
            [2] => v p ny >= v p nz <= and
            [3] => v p ny == v p nz == or
            [4] => v p ny >
            [6] => v p ny >= v p nz <= and v 1 band and
            [7] => v p ny ==
            [8] => v p ny ff-member-value ==
            [_] => 1
        end
    end
end

# The body of the first clause that fits (0: none does).
[*, n:ptr | v:int] -> [* | body:any]
word clause
    let n v in
        n nlen 1 > if n 1 kid nx 7 == if v n nx ff-str-of v! end end
        n nlen 2 / for i in
            v n i 2 * 1 + kid fits? if n i 2 * 2 + kid ret end
        end
        0
    end
end

# The expression's value (0 when it did not end: r-st).
[* | n:ptr] -> [* | v:any]
word run-expr
    let n in
        step
        r-st @ if 0 ret end
        n nk match
            [E_NUM] => n nx
            [E_VAR] => n nx r-var @
            [E_BIN | E_STK] =>
                n 0 kid run-expr r-st @ if drop 0 ret end
                n 1 kid run-expr r-st @ if 2drop 0 ret end
                n nx n nk E_BIN == if r-bin else r-stk end
            [E_UN] => n 0 kid run-expr n r-un
            [E_RS] =>
                n 0 kid run-expr r-st @ if drop 0 ret end
                n 1 kid run-expr +
            [E_CALL] => n run-call
            [E_IF] =>
                n 0 kid run-expr r-st @ if drop 0 ret end
                n swap if 1 else 2 end kid run-expr
            [E_BLOCK] =>
                n 0 kid run-stmt r-st @ if 0 ret end
                n 1 kid run-expr
            [E_MATCH] =>
                n 0 kid run-expr r-st @ if drop 0 ret end
                n swap clause run-expr
            [E_TRY] =>
                n 0 kid run-expr
                r-st @ R_THROW == if
                    drop 0 r-st!
                    n nx r-var r-v @ !
                    r-nd @ n 1 kid run-expr swap scope-out
                end
            [E_QUOT] =>
                # (called through a local: its let is the argument's scope)
                r-nd @ n run-quot swap n nx 1 == if scope-out else drop end
            [E_QRET] =>
                n 0 kid run-expr r-st @ if drop 0 ret end
                dup 0 < if r-v! R_RET r-st! 0 end
            [E_ENUM] => n nx ff-member-value
            [E_ASM] =>
                n nx 16 >= if n run-asm ret end
                n 0 kid run-expr r-st @ if drop 0 ret end
                n 1 kid run-expr r-st @ if 2drop 0 ret end
                n nlen 3 == if n 2 kid run-expr r-st @ if drop 2drop 0 ret end else 0 end
                n nx r-asm
            [E_EMBED] =>
                n 0 kid run-expr r-st @ if drop 0 ret end
                n nx match [0] => 7 band ff-data0 drop + u8@ [1] => ff-data0 nip + [_] => 0 drop end
            [E_FAIL] =>
                n 0 kid run-expr r-st @ if drop 0 ret end
                1023 band 500 - dup 0 < if r-v! R_THROW r-st! 0 end
            [E_VARIANT] =>
                n 1 kid run-expr r-st @ if drop 0 ret end
                n 2 kid run-expr r-st @ if 2drop 0 ret end
                n 0 kid run-expr r-st @ if 2drop drop 0 ret end
                let a b which in
                    which n ny not and if n nx 1 + r-var a ! n nx 2 + r-var b ! end
                    which not if n nx r-var a ! end
                    # (in the let the text takes it apart in: its defers end there)
                    r-nd @ n which if 4 else 3 end kid run-expr swap scope-out
                end
            [E_LET] =>
                n 0 kid run-expr r-st @ if drop 0 ret end
                n nx r-var swap !
                r-nd @ n 1 kid run-expr swap scope-out
            [_] => r-arena @ 0 !=
        end
        r-st @ if drop 0 end
    end
end

# The second value that the word makes from z.
[*, w:int | z:int] -> [* | y:int]
word asm-y
    let w z in z w A_OP2 a@ match [0] => neg [1] => bnot [2] => 3 * 7 + [_] => 3 sar end end
end

# A use of a word of the table.
[* | n:ptr] -> [* | v:any]
word run-asm
    let n in
        r-top @ n nx 16 - let base w in
            n nlen for i in
                n i kid run-expr
                r-st @ if drop base r-top! 0 ret end
                r-top @ ff-env t! 1 r-top+!
            end
            w A_CONST a@
            w A_N a@ for i in w A_OUT a@ w A_REG i + a@ == if drop base i + ff-env t@ end end
            w A_N a@ for i in
                base i + ff-env t@ w A_OP i + a@ match
                    [0] => drop
                    [1] => +
                    [2] => -
                    [3] => bxor
                    [_] => 2 * +
                end
            end
            w A_NOUT a@ let z q in
                q for i in w A_OUTS i + a@ let c in c -2 == if w z asm-y elif c 0 < if z else base c + ff-env t@ end end end
                q 1 - for i in w A_FOLD i + a@ match [0] => + [1] => bxor [_] => - end end
            end
            base r-top!
        end
    end
end

[* | n:ptr] -> [* | v:any]
word run-call
    let n in
        r-top @ let base in
            n nlen for i in
                n i kid run-expr
                r-st @ if drop base r-top! 0 ret end
                r-top @ ff-env t! 1 r-top+!
            end
            n nx let w in
                w base run-word
            end
            base r-top!
        end
    end
end

# Runs the word, its arguments in ff-env from base.
[*, w:int | base:int] -> [* | v:any]
word run-word
    r-fb @
    let w base fb in
        r-deep @ 40 > base ENV_CELLS 2000 - > or if R_LIMIT r-st! 0 ret end
        1 r-deep+!
        base w ff-wnv t@ + r-top!
        ff-env base w ff-wv0 t@ - 8 * + r-fb!
        r-nd @
        w W_GEN w-flag? if w ff-wbody t@ run-stmt 0 else w ff-wbody t@ run-expr end
        swap scope-out
        r-st @ R_RET == if drop 0 r-st! r-v @ end
        fb r-fb!
        -1 r-deep+!
    end
end

[* | n:ptr] -> [* | v:any]
word run-quot
    let n in
        n nx 1 == if 0 elif n 0 kid run-expr r-st @ if drop 0 ret end
        r-top @ n nlen 2 -
        let arg base c in
            # (the captured values, copied for each call)
            c for i in n i 2 + kid nx r-var @ base i + ff-env t! end
            c r-top+!
            n nx 1 == if n 0 kid run-expr r-st @ if drop base r-top! 0 ret end else arg end
            let x in
                0
                n nx 2 == if 2 else 1 end for k in
                    c for i in n nz i + r-var base i + ff-env t@ ! end
                    n ny r-var x k + !
                    r-nd @ n 1 kid run-expr swap scope-out
                    r-st @ R_RET == if drop 0 r-st! r-v @ end
                    r-st @ if 2drop base r-top! 0 ret end
                    +
                end
            end
            base r-top!
        end
    end
end

# After a loop's body: whether the loop ends there.
[*] -> [* | bool]
word loop-end?
    r-st @ match
        [0] => 0
        [R_CONT] => 0 r-st! 0
        [R_BREAK] => 0 r-st! 1
        [_] => 1
    end
end

[* | n:ptr] -> [*]
word run-scope r-nd @ swap run-stmt scope-out end

# A loop over a generator: its word runs here, and each yield runs the
# loop's body.
[* | n:ptr] -> [*]
word run-gen
    let n in
        n 0 kid run-expr r-st @ if drop ret end
        r-use @ r-use-fb @ r-use-up @ r-arena @ r-top @ r-nd @
        let arg use ufb up ar top nd0 in
            r-closing @ 0 r-closing!
            40 halloc let closing rec in
                rec use ! rec 8 + ufb ! rec 16 + up ! rec 24 + ar ! rec 32 + closing !
                n r-use! r-fb @ r-use-fb! rec r-use-up!
                arg top ff-env t!
                n ny top run-word drop
                use r-use! ufb r-use-fb! up r-use-up!
                ar r-arena! top r-top! closing r-closing!
                r-st @ R_CLOSE == if 0 r-st! end
                # (a generator further out may be the one given up)
                r-st @ R_GONE == r-gone-rec @ rec == and if
                    nd0 r-nd!
                    r-gone @ r-st! r-gone-v @ r-v!
                    r-st @ R_CLOSE == if 1 r-closing! end
                    loop-end? drop
                end
                rec hfree
            end
        end
    end
end

global r-gone                           # how the loop's body ended that gave its generator up
global r-gone-rec                       # and which loop's that is
global r-gone-v                         # and with which value (a defer of the generator's may run
                                        # for an error of its own, which is over then)

[* | v:any] -> [*]
word run-yield
    # (gen_free lets it wait no more: that ends the program)
    r-closing @ if drop R_LIMIT r-st! ret end
    r-use @ r-use-fb @ r-use-up @ r-fb @ r-arena @
    let v n ufb up fb ar in
        up @ r-use! up 8 + @ r-use-fb! up 16 + @ r-use-up! up 24 + @ r-arena! up 32 + @ r-closing!
        ufb r-fb!
        n nx r-var v !
        n 1 kid run-scope
        n r-use! ufb r-use-fb! up r-use-up! ar r-arena!
        fb r-fb!
        0 r-closing!
        r-st @ R_CONT == if 0 r-st! end
        # (R_CLOSE: the body is in a generator that is ended)
        r-st @ dup 0 != swap R_BREAK != and r-st @ R_CLOSE <= and if
            r-st @ r-gone! r-v @ r-gone-v! up r-gone-rec! R_GONE r-st!
        end
        r-st @ R_BREAK == if R_CLOSE r-st! 1 r-closing! end
    end
end

[* | n:ptr] -> [*]
word run-stmt
    let n in
        step
        r-st @ if ret end
        n nk match
            [S_BLOCK] =>
                n nlen for i in n i kid run-stmt r-st @ if ret end end
            [S_PRINT] =>
                n 0 kid run-expr
                r-st @ if drop else say-n end
                ff-out @ strbuf_len OUT_LIMIT > if R_LIMIT r-st! end
            [S_DROP] => n 0 kid run-expr drop
            [S_SET] =>
                # (the old value is read before the new one is worked out, but
                # NAME+! reads it after)
                n nx r-var @
                n 0 kid run-expr
                r-st @ if 2drop ret end
                n nx FF_GLOBALS < if nip n nx r-var @ swap end
                n ny if + else nip end
                n nx r-var swap !
            [S_LET] =>
                n nz for i in
                    n i kid run-expr r-st @ if drop i drops-r ret end
                    r-top @ ff-env t! 1 r-top+!
                end
                n nz neg r-top+!
                n nz for i in n nx i + r-var r-top @ i + ff-env t@ ! end
                n n nz kid run-scope
            [S_IF] =>
                n nlen 2 / for i in
                    n i 2 * kid run-expr r-st @ if drop ret end
                    if n i 2 * 1 + kid run-stmt ret end
                end
                n nlen 1 band if n n nlen 1 - kid run-stmt end
            [S_FOR] =>
                n 0 kid run-expr r-st @ if drop ret end
                3 band for i in
                    n nx r-var i n ny 2 == if n nz + end !
                    n 1 kid run-scope
                    loop-end? if break end
                end
            [S_WHILE] =>
                n 0 kid run-expr r-st @ if drop ret end
                3 band
                let k in
                    while k 0 > do
                        -1 k+!
                        n nx r-var k !
                        n 1 kid run-scope
                        loop-end? if break end
                    end
                end
            [S_BEGIN] =>
                n nx for
                    n 0 kid run-scope
                    loop-end? if break end
                end
            [S_BREAK] => R_BREAK r-st!
            [S_CONT] => R_CONT r-st!
            [S_RET] =>
                n nlen if n 0 kid run-expr r-st @ if drop ret end r-v! end
                R_RET r-st!
            [S_DEFER] =>
                n 0 kid r-nd @ r-defers t! r-fb @ r-nd @ r-dfb t! 1 r-nd+!
            [S_TRY] => n run-try
            [S_THROW] =>
                n 0 kid run-expr r-st @ if drop ret end
                1023 band 1 + r-v! R_THROW r-st!
            [S_RETHROW] => n nx r-var @ 65535 min r-v! R_THROW r-st!
            [S_ARENA] =>
                r-arena @ r-nd @
                let ar nd0 in
                    1 r-arena+!
                    n 0 kid run-expr r-st @ if drop else n nx r-var swap ! n 1 kid run-scope end
                    nd0 scope-out
                    ar r-arena!
                end
            [S_MATCH] =>
                n 0 kid run-expr r-st @ if drop ret end
                n swap clause dup if run-stmt else drop end
            [S_GEN] => n run-gen
            [S_EACH] =>
                n nz for i in
                    n i kid run-expr r-st @ if drop i drops-r ret end
                    r-top @ ff-env t! 1 r-top+!
                end
                # (the list's cells stay while the body runs)
                r-top @ n nz - let base in
                    n nz for i in
                        n nx r-var base i + ff-env t@ !
                        n n nz kid run-scope
                        loop-end? if break end
                    end
                    base r-top!
                end
            [S_MARK] =>
                n 0 kid nx let v in
                    n ny if v 0 max else 1 end for
                        n 1 kid run-scope
                        # (the macro's own defer is the scope's first)
                        r-st @ R_LIMIT < if n ny if 77 else v end say-n end
                        n ny if loop-end? else r-st @ end if break end
                    end
                end
            [S_YIELD] => n 0 kid run-expr r-st @ if drop else run-yield end
        end
    end
end

# Forgets the n values kept last.
[* | n:int] -> [*]
word drops-r neg r-top+! end

[* | n:ptr] -> [*]
word run-try
    let n in
        n 0 kid run-stmt
        n nx match
            [0] => r-st @ R_THROW == if 0 r-st! end
            [1] =>
                r-st @ R_THROW == if
                    0 r-st!
                    n ny r-var r-v @ !
                    n 1 kid run-scope
                end
            [_] =>
                r-st @ R_LIMIT < if
                    r-st @ r-v @ let st v in
                        0 r-st!
                        n 1 kid run-stmt
                        r-st @ 0 == if st r-st! v r-v! end
                    end
                end
        end
    end
end

[* | i:int] -> [*]
word run-case
    let i in
        ff-cases @ i da_get let c in
            c 0 == if ret end
            0 r-top! 0 r-nd! 0 r-st! 0 r-steps! 0 r-deep! 0 r-arena! 0 r-use! 0 r-closing!
            ff-out @ "#" strbuf_append i strbuf_append_int 32 strbuf_append_char ff-out!
            c run-expr
            r-st @ R_THROW == if drop ff-out @ "E" strbuf_append ff-out! r-v @ 0 r-st! end
            say-n
            ff-out @ "1717 4242 0 0 \n" strbuf_append ff-out!
        end
    end
end

# What the program prints (a new string); ff-bad is 1 when it runs too long.
[*] -> [*, addr:ptr | len:int]
word ff-expected
    512 strbuf_new ff-out!
    3 for i in r-g i 8 * + 0 ! end
    ff-cases @ da_len for i in
        i run-case r-st @ if bad ff-out @ strbuf_detach ret end
    end
    3 for i in r-g i 8 * + @ say-n end
    ff-out @ 10 strbuf_append_char strbuf_detach
end

# ---------------------------------------------------------------------------
#  Making programs
# ---------------------------------------------------------------------------

global m-word                           # the word being made
global m-first                          # its case's first word
global m-regs                           # the case is of such words alone
global m-reg                            # it is a W_REG one
global m-nodes                          # how many nodes it may still have

# A name, of few: many are shadowed.
[*] -> [* | c:int]
word m-name "a b c d x y" g-pick drop u8@ end

# A variable seen here, of a kind in the mask (-1: none).
[* | kinds:int] -> [* | v:any]
word m-var
    let mask in
        16 da_new let l in
            c-pure @ not mask 1 V_GLOBAL shl band and if FF_GLOBALS for i in l i da_push l! end end
            c-sn @ c-sb @ - for i in
                c-sb @ i + ff-scope t@ let v in
                    v seen? 1 v ff-vkind t@ shl mask band and if
                        # (twice: the locals more often than the globals)
                        l v da_push v da_push l!
                    end
                end
            end
            l da_len 0 == if -1 else l l da_len g-below da_get end
            l da_free
        end
    end
end

[*] -> [* | n:ptr]
word m-num
    0 11 g-int match
        [0] => 0
        [1] => 1
        [2] => -1
        [3] => -1000 1000 g-int
        [4] => "2147483648 -2147483649 4294967295 9223372036854775807 255 -129 65536" g-pick parse_int drop
        [_] => -3 7 g-int
    end
    num
end

[*] -> [* | n:ptr]
word m-leaf
    0.7 g-chance if
        63 m-var
        dup 0 >= if
            let v in
                E_VAR v v ff-vkind t@ V_LOOP == v loop-at 0 >= and if 0.4 g-chance else 0 end nd ret
            end
        end
        drop
    end
    m-num
end

# A word made before in this case that may be called here (-1: none).
[* | gen:bool] -> [* | w:int]
word m-callee
    let gen in
        8 for
            m-word @ m-first @ <= if -1 ret end
            m-first @ m-word @ 1 - g-int
            let w in
                w W_GEN w-flag? gen ==
                w W_PURE w-flag? c-pure @ not or and
                if w ret end
            end
        end
        -1
    end
end

[* | fuel:int] -> [* | n:ptr]
word m-call
    let f in
        m-word @ W_FUEL w-flag? 0.5 g-chance and if
            m-word @ ff-wv0 t@ let v in
                v seen? c-def @ not and if
                    # recursion, on a counter that goes down
                    E_IF 0 0 nd
                    E_VAR v 0 nd 0 num ">" bin n+
                    E_CALL m-word @ 0 nd
                    E_VAR v 0 nd 1 num "-" bin n+
                    m-word @ ff-wnp t@ 1 - for 0 m-expr n+ end n+
                    m-leaf n+
                    ret
                end
            end
        end
        0 m-callee let w in
            w 0 < if f m-bin ret end
            E_CALL w c-pure @ if 0 else "0 0 0 0 1 2" g-pick parse_int drop end nd
            w ff-wnp t@ for i in
                i 0 == w W_FUEL w-flag? and if 0 3 g-int num
                elif w W_PURE w-flag? 0.5 g-chance and if -5 9 g-int num
                else f 1 - m-expr end
                n+
            end
        end
    end
end

[* | fuel:int] -> [* | n:ptr]
word m-bin
    let f in
        E_BIN 0 13 g-int 0 nd
        f 1 - m-expr n+ 1 c-d+ f 1 - m-expr n+ -1 c-d+
    end
end

# A test.
[* | fuel:int] -> [* | n:ptr]
word m-cond
    let f in
        0.75 g-chance if m-leaf -2 4 g-int num "< > == != <= >=" g-pick bin
        else f 1 - m-expr end
    end
end

# A use of an :asm word that declares its operands, or loads them itself.
[* | fuel:int] -> [* | n:ptr]
word m-asm
    let f in
        0.25 g-chance if 0 15 g-int else 16 15 FF_ASMS + g-int end let w in
            # (one with a system call is not pure)
            c-pure @ and-if w 16 >= and-if w 16 - A_JUNK a@ 10 == end end if 0 w! end
            E_ASM w c-pure @ if 0 else 0.15 g-chance end nd
            w asm-args for i in f 1 - m-expr n+ 1 c-d+ end
            w asm-args neg c-d+
        end
    end
end

[* | fuel:int] -> [* | n:ptr]
word m-quot
    let f in
        E_QUOT 0 2 g-int 0 nd
        let q in
            f 1 - m-expr
            0 2 g-int let c in
                4 da_new
                c for
                    39 m-var
                    let l v in
                        v V_LET < if 0 else l v da_find 0 < end and-if
                            # (a name once)
                            1 l da_len for i in l i da_get ff-vname t@ v ff-vname t@ == if drop 0 end end
                        end
                        if l v da_push else l end
                    end
                end
                let arg caps in
                    q 24 + ff-nv @ !
                    caps da_len for i in V_ADDR caps i da_get ff-vname t@ new-var drop end
                    q 16 + V_LET m-name new-var !
                    ctx-save
                    ctx-word
                    caps da_len for i in q nz i + see end
                    q ny see
                    f 1 - m-body
                    let body in
                        ctx-back
                        q arg n+ body n+ drop
                    end
                    caps da_len for i in q E_VAR caps i da_get 0 nd n+ drop end
                    caps da_free
                end
            end
            q
        end
    end
end

# A block, then its value.
[* | fuel:int] -> [* | n:ptr]
word m-body let f in E_BLOCK 0 0 nd f m-block n+ f 1 - m-expr n+ end end

# Clauses, each with a body the quotation makes from the fuel; the last a
# `_` when default is 1 (when it is 2, half the time).
[*, n:ptr, fuel:int, strings:any, default:int | body:Quot] -> [* | n:ptr]
word m-pats
    let n f str def body in
        1 4 g-int for i in
            str if
                # (a name's text is not empty: no "" for one)
                7 i n nx if i 3 == if drop 0 else 4 + end end 0
            elif def 1 == 0.15 g-chance and if 8 0 2 g-int 0
            else
                0 6 g-int match
                    [0] => 1 0 3 g-int 0
                    [1] => -4 0 g-int dup 0 5 g-int + 1 + 2 -rot
                    [2] => 3 -3 0 g-int 1 9 g-int
                    [3] => 4 -5 20 g-int 0
                    [4] => -9 0 g-int dup 0 30 g-int + 1 + 6 -rot
                    [_] => 0 i 2 - 0
                end
            end
            let k y z in
                # (not a pattern the match has)
                1 n nlen 2 / for j in
                    n j 2 * 1 + kid let q in
                        q nx pat-kind k pat-kind == q ny y == and q nz z == and if drop 0 end
                    end
                end
                if
                    N_PAT k y nd dup 24 + z !
                    n swap n+ f body qcall n+ drop
                end
            end
        end
        def 1 == def 2 == 0.5 g-chance and or n nlen 1 == or if
            n N_PAT 5 0 nd n+ f body qcall n+ drop
        end
        n
    end
end

[* | fuel:int] -> [* | n:ptr]
word m-expr
    let f in
        -1 m-nodes+!
        f 0 <= m-nodes @ 0 < or if m-leaf ret end
        0.3 g-chance if m-leaf ret end
        0 99 g-int let r in
            # (no match there)
            m-reg @ if
                r 18 < if f m-asm ret end
                r 45 < if f m-call ret end
                r 66 >= r 71 < and if f m-bin ret end
            end
            r 22 < if f m-bin
            elif r 30 < if
                0 9 g-int let op in
                    E_UN op op match [6 | 7] => 0 63 g-int [_] => 1 9 g-int end nd
                    f 1 - m-expr n+
                end
            elif r 38 < if
                E_STK 0 6 g-int 0 nd f 1 - m-expr n+ 1 c-d+ f 1 - m-expr n+ -1 c-d+
            elif r 44 < if f m-asm
            elif r 54 < if f m-call
            elif r 55 < c-pure @ not and if E_EMBED 0 3 g-int 0 nd f 1 - m-expr n+
            elif r 60 < if E_IF 0 0 nd f m-cond n+ f 1 - m-expr n+ f 1 - m-expr n+
            elif r 66 < if f 1 - m-body
            elif r 71 < if
                0.25 g-chance let str in
                    E_MATCH str c-pure @ not and if 0.5 g-chance else 0 end 0 nd f 1 - m-expr n+ f 1 - str 1 q( m-expr ) m-pats
                end
            elif r 78 < c-pure @ not and if
                V_LET m-name new-var let v in
                    E_TRY v 0 nd
                    ctx-save ctx-shut f 1 - m-body swap ctx-back n+
                    ctx-save v see f 1 - m-expr swap ctx-back n+
                end
            elif r 86 < c-pure @ not and if f m-quot
            elif r 90 < if
                E_RS 0 0 nd f 1 - m-expr n+
                ctx-save ctx-shut f 1 - m-expr swap ctx-back n+
            elif r 92 < c-ret @ c-gen @ not and and if
                E_QRET 0 0 nd f 1 - m-expr n+
            elif r 93 < c-pure @ not and if E_ARENA 0 0 nd
            elif r 95 < c-pure @ c-def @ or not and if E_FAIL 0 0 nd f 1 - m-expr n+
            elif r 96 < if E_ENUM 0 5 g-int 0 nd
            elif r 97 < c-pure @ not and if
                V_LET m-name new-var V_LET "a b c" g-pick drop u8@ new-var drop V_LET "d x y" g-pick drop u8@ new-var drop
                0.3 g-chance let v def in
                    E_VARIANT v def nd
                    f m-cond n+ f 1 - m-expr n+ f 1 - m-expr n+
                    ctx-save v see f 1 - m-expr swap ctx-back n+
                    ctx-save def not if v 1 + see v 2 + see end f 1 - m-expr swap ctx-back n+
                end
            else
                0.4 g-chance let w in
                    w if V_ADDR else V_LET end m-name new-var let v in
                        E_LET v 0 nd f 1 - m-expr n+
                        ctx-save v see
                        0.4 g-chance if f 1 - m-body else f 1 - m-expr end
                        swap ctx-back n+
                    end
                end
            end
        end
    end
end

[* | fuel:int] -> [* | n:ptr]
word m-block
    let f in
        S_BLOCK 0 0 nd
        1 f 1 > if 3 else 2 end g-int for f m-stmt n+ end
    end
end

# A loop that adds what a call or an :asm word gives to a local, kept
# across it.
[*] -> [* | n:ptr]
word m-kept
    V_LOOP m-name new-var let v in
        S_FOR v 0 nd 2 3 g-int num n+
        ctx-save ctx-loop v see-loop v see
        1 V_LET shl m-var
        let saved sum in
            S_BLOCK 0 0 nd
            sum 0 < if S_DROP 0 0 nd else S_SET sum 1 nd 1 c-d+ end
            0.75 g-chance if 1 m-call else 1 m-asm end n+
            sum 0 < not if -1 c-d+ end
            n+ n+
            saved ctx-back
        end
    end
end

# k locals, made of calls and :asm words, each added after what is in it.
[*, fuel:int | k:int] -> [* | n:ptr]
word m-lets
    let f k in
        k 0 <= if f m-body ret end
        V_LET m-name new-var let v in
            E_LET v 0 nd 0.6 g-chance if 2 m-asm else 2 m-call end n+
            ctx-save v see
            E_BIN 0 0 nd f k 1 - m-lets n+ E_VAR v 0 nd n+
            swap ctx-back n+
        end
    end
end

# A generator's: a yield, often with a defer or a finally part open, for a
# loop that gives it up there.
[*] -> [* | n:ptr]
word m-gen-body
    0.3 g-chance if 3 m-block ret end
    S_BLOCK 0 0 nd
    0.6 g-chance if
        S_DEFER 0 0 nd ctx-save swap ctx-shut c-d 0 ! c-def 1 ! 1 m-in n+
    end
    0.4 g-chance let fin in
        fin if
            S_TRY 2 0 nd ctx-save swap ctx-shut
            S_BLOCK 0 0 nd S_YIELD 0 0 nd 1 m-expr n+ n+ 2 m-stmt n+
            rot ctx-back n+
            ctx-save swap ctx-shut 1 m-in n+
        else S_YIELD 0 0 nd 2 m-expr n+ n+ end
    end
    2 m-block n+
end

# A block made in the state set since ctx-save, added to the node; the
# state goes back.
[*, saved:ptr, n:ptr | fuel:int] -> [* | n:ptr]
word m-in let s n f in f m-block s ctx-back n swap n+ end end

[* | fuel:int] -> [* | n:ptr]
word m-set
    let f in
        # let, one by its address, global, cell
        c-pure @ if 1 else 27 end m-var let v in
            v 0 < if S_DROP 0 0 nd f 1 - m-expr n+ ret end
            v ff-vkind t@ let k in
                S_SET v 0.4 g-chance nd
                k is? [V_ADDR | V_CELL] if 1 else 0 end let up in
                    up c-d+ f 1 - m-expr up neg c-d+
                end
                n+
            end
        end
    end
end

# A way out of what the code is in, taken when a test holds.
[* | fuel:int] -> [* | n:ptr]
word m-exit
    let f in
        0 9 g-int let r in
            r 3 < c-ld @ 0 >= and if S_BREAK 0 0 nd
            elif r 6 < c-ld @ 0 >= and if S_CONT 0 0 nd
            elif r 8 < c-ret @ and if S_RET 0 0 nd c-gen @ not if ctx-save c-d 0 ! f 1 - m-expr swap ctx-back n+ end
            elif c-pure @ not if S_THROW 0 0 nd m-leaf n+
            elif c-ret @ if S_RET 0 0 nd c-gen @ not if m-leaf n+ end
            else f m-set ret end
        end
        let way in
            S_IF 0 0 nd f m-cond n+
            S_BLOCK 0 0 nd 0.3 g-chance if 0 m-stmt n+ end way n+ n+
        end
    end
end

# A loop over a list or a dyn_arr.
[* | fuel:int] -> [* | n:ptr]
word m-each
    let f in
        0 3 g-int 0 3 g-int let how k in
            how 0 > how 3 == + how!
            S_EACH 0 how nd
            let n in
                n 24 + k !
                how if 1 c-d+ end
                k for i in n how if f 1 - m-expr elif m-leaf dup nk E_VAR == if dup ny if drop 5 num end end n+ drop end
                how if -1 c-d+ end
                n 8 + 0.3 g-chance if V_ADDR else V_LET end m-name new-var !
                n ctx-save swap ctx-loop how 2 == if -1 see-loop end n nx see
                f 1 - m-in
            end
        end
    end
end

# A loop over the generator w.
[*, fuel:int | w:int] -> [* | n:ptr]
word m-gen-loop
    let f w in
        V_LET m-name new-var let v in
            S_GEN v w nd
            w W_FUEL w-flag? if 0 3 g-int num else 1 c-d+ f 1 - m-expr -1 c-d+ end n+
            ctx-save swap 1 c-d+ ctx-loop v see f 1 - m-in
            # (given up at its first or a later value)
            0.4 g-chance c-def @ not and if
                dup dup nlen 1 - kid
                0.5 g-chance if S_BREAK 0 0 nd
                else S_IF 0 0 nd E_VAR 0 0 nd 0 num ">" bin n+ S_BLOCK 0 0 nd S_BREAK 0 0 nd n+ n+ end
                n+ drop
            end
        end
    end
end

[* | fuel:int] -> [* | n:ptr]
word m-stmt
    let f in
        -1 m-nodes+!
        f 0 <= m-nodes @ 0 < or if
            c-pure @ 0.4 g-chance or if 0 m-set else S_PRINT 0 0 nd m-leaf n+ end ret
        end
        c-pure @ not 0.12 g-chance and if 1 m-callee let w in w 0 >= if f w m-gen-loop ret end end end
        c-gen @ 0.25 g-chance and if S_YIELD 0 0 nd f 1 - m-expr n+ ret end
        0 99 g-int let r in
            m-reg @ if
                r 25 < if m-kept ret end
                r 88 >= if f m-set ret end
            end
            r 12 < c-pure @ not and if S_PRINT 0 0 nd f m-expr n+
            elif r 24 < if f m-set
            elif r 35 < if
                1 3 g-int 0.4 g-chance let c w in
                    S_LET ff-nv @ 0 nd dup 24 + c !
                    let n in
                        c for i in n f 1 - m-expr n+ drop 1 c-d+ end
                        c neg c-d+
                        n 8 + ff-nv @ !
                        ctx-save
                        c for i in
                            # (names that differ)
                            m-name
                            i for j in
                                begin
                                    1 i for k in over n nx k + ff-vname t@ == if drop 0 end end
                                    if break end
                                    drop m-name
                                again
                            end
                            w if V_ADDR else V_LET end swap new-var drop
                        end
                        c for i in n nx i + see end
                        n f 1 - m-in
                    end
                end
            elif r 45 < if
                S_IF 0 0.4 g-chance nd
                1 3 g-int for f m-cond n+ f 1 - m-block n+ end
                0.6 g-chance if f 1 - m-block n+ end
            elif r 53 < if
                V_LOOP m-name new-var "0 0 0 1 1 2" g-pick parse_int drop let v how in
                    S_FOR v how nd dup 24 + -2 2 g-int ! 0.6 g-chance if 1 3 g-int num else f 1 - m-expr end n+
                    ctx-save swap ctx-loop v see-loop how 1 != if v see end
                    f 1 - m-in
                end
            elif r 58 < if
                V_FIXED m-name new-var 0.5 g-chance let v st in
                    S_WHILE v st nd 0.6 g-chance if 1 3 g-int num else f 1 - m-expr end n+
                    ctx-save swap st if 1 c-d+ else v see end ctx-loop
                    f 1 - m-in
                end
            elif r 60 < c-pure @ not and if f m-each
            elif r 61 < c-pure @ c-mac @ or not and if
                S_MARK 0 0.5 g-chance nd dup ny if 0 3 g-int else -9 99 g-int end num n+
                ctx-save swap c-mac 1 !
                dup ny if ctx-loop -1 see-loop end
                f 1 - m-in
            elif r 63 < c-def @ not and if
                S_BEGIN 1 3 g-int 0 nd
                ctx-save swap 1 c-d+ ctx-loop f 1 - m-in
            elif r 70 < if f m-exit
            elif r 81 < c-def @ c-pure @ or not and if
                S_DEFER 0 0 nd
                ctx-save swap ctx-shut c-d 0 ! c-def 1 !
                f 2 min 1 - m-in
            elif r 88 < c-pure @ not and if
                0 5 g-int 2 min 2 swap - V_LET m-name new-var let mode v in
                    S_TRY mode v nd
                    ctx-save swap ctx-shut f 1 - m-in
                    mode 1 == if
                        ctx-save swap v see f 1 - m-in
                        0.2 g-chance if
                            dup 1 kid S_RETHROW v 0 nd n+ drop
                        end
                    elif mode 2 == if
                        ctx-save swap ctx-shut f 1 - m-in
                    end
                end
            elif r 93 < c-pure @ not and if
                V_CELL m-name new-var let v in
                    S_ARENA v 0.4 g-chance nd
                    f 1 - m-expr n+
                    ctx-save swap v see f 1 - m-in
                end
            elif r 97 < if
                0.25 g-chance let str in
                    S_MATCH str c-pure @ not and if 0.5 g-chance else 0 end 0 nd f 1 - m-expr n+ f 1 - str 2 q( m-block ) m-pats
                end
            else
                1 m-callee let w in
                    w 0 < c-pure @ or if S_DROP 0 0 nd f m-call n+ else f w m-gen-loop end
                end
            end
        end
    end
end

# Makes a word.
[* | flags:int] -> [*]
word m-def
    let fl in
        ff-nw @ m-word!
        m-word @ let w in
            fl w ff-wflags t!
            ff-nv @ w ff-wv0 t!
            fl W_GEN band if 1 else 1 3 g-int end w ff-wnp t!
            12 45 g-int m-nodes!
            c-sn 0 ! c-ln 0 ! c-def 0 ! ctx-word
            c-pure fl W_PURE band 0 != !
            c-gen fl W_GEN band 0 != !
            fl W_REG band m-reg!
            w ff-wnp t@ for i in
                i 0 == fl W_FUEL band and if V_FIXED
                elif fl W_ADDR band if V_ADDR
                else V_LET end
                "abc" drop i + u8@ new-var see
            end
            fl W_GEN band if m-gen-body
            elif fl W_REG band if 0.35 g-chance if 1 m-asm else 1 2 4 g-int m-lets end
            else 3 m-body end w ff-wbody t!
            ff-nv @ w ff-wv0 t@ - w ff-wnv t!
            1 ff-nw+!
        end
    end
end

# A new word's flags; the last of a case is not a generator.
[* | last:bool] -> [* | flags:int]
word m-flags
    let last in
        m-regs @ last not 0.15 g-chance and or if
            W_REG W_PURE bor W_NOINLINE bor
            0.4 g-chance if W_ADDR bor end ret
        end
        0
        0 9 g-int let r in
            r 2 < if W_PURE bor
            elif r 4 < if W_INLINE bor
            elif r 5 < if W_NOINLINE bor
            elif r 7 < last not and if W_GEN bor end
        end
        dup W_GEN W_INLINE bor band 0 == if
            0.2 g-chance if W_FUEL bor end
            0.2 g-chance if W_MUST bor end
        end
        dup W_PURE W_INLINE bor band 0 == if 0.35 g-chance if W_LATE bor end end
        0.3 g-chance if W_FLAT bor end
        dup W_FUEL band 0 == if 0.4 g-chance if W_ADDR bor end end
    end
end

# Makes a case that is a valid program and ends soon enough.
[*] -> [*]
word m-case
    ff-nw @ ff-nv @ ff-cases @ da_len
    let nw nv i in
        begin
            nw ff-nw! nv ff-nv! ff-cases @ i da_truncate ff-cases!
            nw m-first!
            0.35 g-chance m-regs!
            m-regs @ if 3 6 else 2 5 end g-int let c in
                c for k in
                    k c 1 - == m-flags m-def
                end
            end
            E_CALL ff-nw @ 1 - 0 nd
            ff-nw @ 1 - ff-wnp t@ for i in -2 5 g-int num n+ end
            ff-cases @ swap da_push ff-cases!
            i ff-case-ok? if break end
        again
    end
end

sized_global m-g 24                     # the globals as the cases made so far leave them

# Whether the case is valid and ends (its words' text is thrown away).
[* | i:int] -> [* | bool]
word ff-case-ok?
    let i in
        r-g m-g 24 memcpy 2drop
        ff-text str_free
        ff-bad @ if 0 ret end
        256 strbuf_new ff-out!
        i run-case
        ff-out @ strbuf_free
        r-st @ 0 == dup if m-g r-g 24 memcpy 2drop end
    end
end

# Makes the seed's program.
[*, seed:int | cases:int] -> [*]
word ff-program
    let seed cases in
        seed mt_new dup py-use 1 ff-kinds!
        0 ff-nw! 0 ff-nv! 8 da_new ff-cases!
        FF_GLOBALS for V_GLOBAL 0 new-var drop end
        FF_ASMS for w in w m-asm-word end
        3 for i in m-g i 8 * + 0 ! end
        cases for m-case end
        mt_free
    end
end

# Whether the program is valid and ends soon enough.
[*] -> [* | bool]
word ff-ok? ff-text str_free ff-bad @ if 0 ret end ff-expected str_free ff-bad @ not end

# ---------------------------------------------------------------------------
#  Shrinking
# ---------------------------------------------------------------------------

global s-test                           # the quotation: [* | fails]
global s-any                            # a change was kept in this round
global s-until                          # when to stop (monotonic_ns)

# Whether the changed program is valid and still fails.
[*] -> [* | bool]
word s-keep?
    monotonic_ns s-until @ > if 0 ret end
    ff-ok? not if 0 ret end
    s-test @ qcall dup if 1 s-any! end
end

# Tries another child i.
[*, n:ptr, i:int | new:ptr] -> [* | kept:int]
word s-put
    let n i new in
        n i kid let old in
            n nkids i new da_set_at
            s-keep? if 1 ret end
            n nkids i old da_set_at
            0
        end
    end
end

# Tries the node without its child i.
[*, n:ptr | i:int] -> [* | kept:int]
word s-cut
    let n i in
        n nkids i da_remove let old in
            drop
            s-keep? if 1 ret end
            n nkids i old da_insert drop
            0
        end
    end
end

# Tries another value for a node's (or a table's) cell.
[*, addr:ptr | v:int] -> [* | kept:int]
word s-cell
    let a v in
        a @ let old in
            old v == if 0 ret end
            a v !
            s-keep? if 1 ret end
            a old !
            0
        end
    end
end

[* | n:ptr] -> [* | bool]
word s-expr? nk S_BLOCK < end

# Tries something smaller for the child i.
[*, n:ptr | i:int] -> [* | kept:int]
word s-kid
    let n i in
        n i kid let c in
            n nk S_BLOCK == if n i s-cut if 1 ret end
            elif c nk S_BLOCK == c nlen 0 > and if
                n i S_BLOCK 0 0 nd s-put if 1 ret end
                # (half of it, then the other half)
                c nlen 3 > if
                    2 for h in
                        S_BLOCK 0 0 nd let b in
                            c nlen for k in k c nlen 2 / < h 0 == == if b c k kid n+ drop end end
                            n i b s-put if 1 ret end
                        end
                    end
                end
            end
            c s-expr? if
                c nk E_NUM != if
                    n i 0 num s-put if 1 ret end
                    n i 1 num s-put if 1 ret end
                end
                c nlen for k in
                    c k kid s-expr? if n i c k kid s-put if 1 ret end end
                end
            elif c nk N_PAT != if
                c nlen for k in
                    c k kid nk S_BLOCK == if n i c k kid s-put if 1 ret end end
                end
            end
            # an if's arm, a match's clause
            c nk is? [S_IF | S_MATCH | E_MATCH] if
                c nlen 2 / for k in
                    k 2 * c nk S_IF != if 1 + end let at in
                        at 1 + c nlen < c nlen 3 > and if
                            c nkids at da_remove swap at da_remove nip let p b in
                                s-keep? if 1 ret end
                                c nkids at b da_insert at p da_insert drop
                            end
                        end
                    end
                end
                c nk S_IF == c nlen 1 band and if c c nlen 1 - s-cut if 1 ret end end
            end
            c nk E_NUM == if
                c 8 + 0 s-cell if 1 ret end
                c nx abs 1 > if c 8 + 1 s-cell if 1 ret end c 8 + c nx 2 / s-cell if 1 ret end end
            end
            c nk is? [E_CALL | S_SET | S_IF | S_ARENA | S_FOR | S_WHILE | S_EACH | S_MARK | E_ASM]
            if c 16 + 0 s-cell if 1 ret end end
            c nk E_QUOT == if
                c 8 + 0 s-cell if 1 ret end
                # (the captured copies are numbered from the first: the last goes)
                c nlen 2 > if c c nlen 1 - s-cut if 1 ret end end
            end
            0
        end
    end
end

# Tries each child, the largest first, then what is left of them.
[* | n:ptr] -> [*]
word s-node
    let n in
        0
        while dup n nlen < do
            dup n swap s-kid not if
                n over kid s-node
                1 +
            end
            monotonic_ns s-until @ > if break end
        end
        drop
    end
end

[* | w:int] -> [* | bool]
word s-called?
    let w in
        ff-nw @ for i in i ff-wbody t@ dup if w s-calls? else drop 0 end if 1 ret end end
        ff-cases @ da_len for i in ff-cases @ i da_get dup if w s-calls? else drop 0 end if 1 ret end end
        0
    end
end

[*, n:ptr | w:int] -> [* | bool]
word s-calls?
    let n w in
        n nk E_CALL == n nx w == and n nk S_GEN == n ny w == and or if 1 ret end
        n nlen for i in n i kid w s-calls? if 1 ret end end
        0
    end
end

# Drops the words nothing calls, all at once, else one by one.
[*] -> [*]
word s-uncalled
    FF_WORDS 8 * halloc dup ff-wbody FF_WORDS 8 * memcpy 2drop
    let all in
        0 begin
            # (a word only a dropped one calls goes too)
            0 ff-nw @ for w in
                w ff-wbody t@ 0 != if w s-called? not if 0 w ff-wbody t! 1 + end end
            end
            dup if + else drop break end
        again
        let gone in
            gone 0 == if all hfree ret end
            s-keep? not if
                ff-wbody all FF_WORDS 8 * memcpy 2drop
                gone 1 > if
                    ff-nw @ for w in
                        w ff-wbody t@ let b in
                            b 0 != and-if w s-called? not end if
                                0 w ff-wbody t! s-keep? not if b w ff-wbody t! end
                            end
                        end
                    end
                end
            end
        end
        all hfree
    end
end

# Drops the words' flags that do not matter.
[*] -> [*]
word s-flags
    ff-nw @ for w in
        w ff-wbody t@ if
            10 for bit in
                1 bit shl let fl in
                    fl W_FLAT W_LATE bor W_MUST bor W_PURE bor W_INLINE bor W_NOINLINE bor band
                    w fl w-flag? and if
                        w 8 * ff-wflags + w ff-wflags t@ fl bxor s-cell drop
                    end
                end
            end
        end
    end
end

# Finds a case that fails alone, else drops those that do not matter.
[*] -> [*]
word s-cases
    ff-cases @ da_len let nc in
        ff-cases @ da_clone let all in
            nc for i in
                nc for j in ff-cases @ i j == if all i da_get else 0 end j swap da_set_at end
                s-keep? if ret end
            end
            nc for j in ff-cases @ j all j da_get da_set_at end
            nc for i in
                ff-cases @ i 0 da_set_at
                s-keep? not if ff-cases @ i all i da_get da_set_at end
            end
        end
    end
end

# Makes the program smaller while the quotation ([*] -> [* | bool]) says
# it still fails, for ms milliseconds at most.
[*, still_fails:Quot | ms:int] -> [*]
word ff-shrink
    1000000 * monotonic_ns + s-until!
    s-test!
    s-cases
    ff-kinds 0 s-cell drop
    begin
        0 s-any!
        ff-nw @ for i in
            s-uncalled
            ff-nw @ 1 - i - ff-wbody t@ dup if s-node else drop end
        end
        s-flags
        ff-cases @ da_len for i in ff-cases @ i da_get dup if s-node else drop end end
        s-any @ not monotonic_ns s-until @ > or if break end
    again
end
