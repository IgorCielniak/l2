# Of l2s.sl, the compiler: -W suspicious, what is right as far as the types go and yet
# cannot be meant.
#
# A definition's ops (as kd-walk gets them) are gone through once.  Each cell of the stack
# and each local has the number of a value: a node of its own (a literal, an operator on two
# values, what was read at an address, memory of a known size) or one nothing is known of.
# Values do not change, so two cells of one number, or of nodes made of the same parts, are
# equal, and what a test found out about a value holds wherever that test was passed.  Where
# paths meet, what differs is a new value; at a loop's head so is each local that the loop
# stores in.

# What a value is made of.
struct SuNode
    field op int            # SN_...
    field a int             # the values it is made of (a literal: its number)
    field b int
    field entry Entry*      # SN_OP: the operator
    field code int          # SN_OP: what it does (SC_...); SN_READ: how it is read
    field at int            # the op that made it
end

const SN_LIT 1              # a number (b: 1 when it has a name)
const SN_OP 2               # a pure operator on a and b (b: -1 when it has one input)
const SN_READ 3             # what is at the address a, memory as it was at the time b
const SN_MEM 4              # memory of a bytes that this word made (b: 1 when nothing wrote there)
const SR_LEN 20            # a SN_READ that is a length (what it is the length of at a)
const SN_TEXT 5             # a text of a bytes, with a 0 after it

const SN_INDEX 6            # the index of the `for` at the op a, which makes b rounds (-1: not known)
const SN_GLOBAL 7           # the address of the global `entry`
# A value nothing is known of has a number from here on.
const SU_NEW 0x100000000

# What is known of a word of the library's.  Shuffles, and what reads or writes.
const SC_DUP 1
const SC_DROP 2
const SC_SWAP 3
const SC_OVER 4
const SC_ROT 5
const SC_MROT 6
const SC_NIP 7
const SC_TUCK 8
const SC_2DUP 9
const SC_2DROP 10
const SC_2SWAP 11
const SC_2OVER 12
# Operators on two numbers,
const SC_ADD 20
const SC_SUB 21
const SC_MUL 22
const SC_DIV 23
const SC_MOD 24
const SC_EQ 25
const SC_NE 26
const SC_LT 27
const SC_GT 28
const SC_LE 29
const SC_GE 30
const SC_ULT 31
const SC_BAND 32
const SC_BOR 33
const SC_BXOR 34
const SC_SHL 35
const SC_SHR 36
const SC_SAR 37
const SC_AND 38
const SC_OR 39
const SC_MIN 40
const SC_MAX 41
const SC_UDIV 42
const SC_UMOD 43
# on one,
const SC_NOT 50
const SC_NEG 51
const SC_ABS 52
const SC_BNOT 53
const SC_CELLS 54
# and memory.
const SC_READ 60            # @ u8@ i8@ u16@ i16@ u32@ i32@ f32@
const SC_WRITE 70           # ! u8! u16! u32! f32! +!
const SC_HALLOC 80
const SC_ALLOC 81
const SC_FREE 82
const SC_COPY 83            # [dst src n]
const SC_FILL 84            # [addr n value]
const SC_LENGTH 85          # how long what it is given is
const SC_NONE 255

# A local's cell.
struct SuSlot
    field reads int         # how often it is read
    field stored int        # the op (+ 1) that stored in it last, after its `let`
    field sets int          # how often that is
    field open bool         # its address is used for something else
    field unread int        # the store (+ 1) that nothing has read yet
    field zero bool         # it stored a 0
end

# A frame of locals.
struct SuFrame
    field outer int         # the one around it (its number; 0: none)
    field cells int
    field base int          # where its values are in su-loc
    field first int         # its first slot
    field at int            # the op that enters it
end

# What was found out of a value.
struct SuFact
    field node int
    field truth bool
    field at int            # the test
end

# The state kept where a branch goes, its values after it: the stack's, where each was
# read, the locals', then the facts.
struct SuState
    field frame int
    field memory int
    field facts int
    field cells int
    field locals int
    field joined bool       # more than one path came
end

# A loop.
struct SuLoop
    field head int
    field last int          # the op that goes back
    field values int        # the nodes and new values there were at its head
    field news int
    field exits int         # how many branches leave it
    field other bool        # it can end in another way (a ret, a word that does not return)
end

global su-classes              # what each word of the dictionary is (a byte each, SC_...; 0: not looked at)
global su-classes-n
global su-names                # the library's names -> SC_...

global su-nodes
global su-nn
global su-news                 # how many values nothing is known of
global su-stk                  # the values on the stack, from the lowest on, and
global su-via                  # the op (+ 1) each was read from a local with
global su-nin
global su-loc                  # the locals' values
global su-slots:SuSlot
global su-nslots
global su-frames
global su-nframes
global su-frame
global su-facts:SuFact
global su-nfacts
global su-memory               # the time of memory: a write is a new one
global su-times
global su-at:SuState           # by op: the SuState that branches left there
global su-rounds               # by op: how many rounds a `for` makes, + 1 (0: not known)
global su-loops:SuLoop
global su-nloops
global su-ops:LogOp
global su-n
global su-sdep
global su-seen
global su-tgt
global su-heads
global su-end
global su-ents
global su-skip                 # the ops after this one that were looked at with it
global su-pc
global su-told:LogOp           # the op told of last
global su-tries                # the word has a `try`: a store may be read after an error
global su-block                # the last op where paths part or meet

const SU_FACTS 256
const SU_OPS 30000          # longer words are not looked at

[*, code:int, names:ptr | names-n:int] -> [*]
word su-codes
    let code a n in
        while n 0 > do
            a n ' ' index_of_byte dup 0 < if drop n end let k in
                su-names @ a k code smap_set drop
                1 code+!
                k 1 + n min dup a+! n swap - n!
            end
        end
    end
end

[*] -> [*]
word su-names-make
    su-names @ if ret end
    128 smap_new su-names!
    SC_DUP "dup drop swap over rot -rot nip tuck 2dup 2drop 2swap 2over" su-codes
    SC_ADD "+ - * / % == != < > <= >= u< band bor bxor shl shr sar and or min max u/ u%" su-codes
    SC_NOT "not neg abs bnot cells" su-codes
    SC_READ "@ u8@ i8@ u16@ i16@ u32@ i32@ f32@" su-codes
    SC_WRITE "! u8! u16! u32! f32! +!" su-codes
    SC_HALLOC "halloc alloc free memcpy memset" su-codes
    su-names @ "memset_bytes" SC_FILL smap_set drop
    su-names @ "strlen" SC_LENGTH smap_set drop su-names @ "da_len" SC_LENGTH smap_set drop su-names @ "strbuf_len" SC_LENGTH smap_set drop
    su-names @ "memmove" SC_COPY smap_set drop
end

# What the word is (SC_...).
[* | entry:Entry] -> [* | code:int]
word su-class
    let e:Entry in
        e entry-no su-classes @ + let p in
            p u8@ dup if ret end drop
            e library-name let a n in
                n if su-names @ a n smap_find not if drop SC_NONE end else SC_NONE end
            end
            dup p swap u8!
        end
    end
end

# ---- Values

[* | id:int] -> [* | node:SuNode]
inline word su-node SuNode.size * su-nodes @ + end

[* | id:int] -> [* | bool]
inline word su-node? SU_NEW < end

[*] -> [* | id:int]
word su-new su-news @ dup 1 + su-news! SU_NEW + end

[*, op:int, a:int, b:int, entry:Entry|0 | code:int] -> [* | id:int]
word su-make
    let op a b e c in
        su-nn @ let id in
            id su-node let n:SuNode in op n.op! a n.a! b n.b! e n.entry! c n.code! su-pc @ n.at! end
            id 1 + su-nn!
            id
        end
    end
end

# A literal; named: it is a const's.
[*, number:int | named:bool] -> [* | id:int]
word su-literal SN_LIT -rot 0 as Entry 0 su-make end

[* | id:int] -> [* | bool]
word su-literal? dup su-node? if su-node SuNode.op@ SN_LIT == else drop 0 end end

[* | id:int] -> [* | bool]
word su-op? dup su-node? if su-node SuNode.op@ SN_OP == else drop 0 end end

# What the operator of the value does (0: it is none).
[* | id:int] -> [* | code:int]
word su-code-of dup su-op? if su-node SuNode.code@ else drop 0 end end

[* | code:int] -> [* | bool]
inline word su-compares? let c in c SC_EQ >= c SC_ULT <= and end end

# The two are equal whatever the program does.
[*, a:int, b:int | deep:int] -> [* | bool]
word su-same
    let a b deep in
        a b == if 1 ret end
        a su-node? b su-node? and not deep 0 == or if 0 ret end
        a su-node b su-node let x:SuNode y:SuNode in
            x.op@ y.op@ != if 0 ret end
            x.op@ match
                [SN_LIT] => x.a@ y.a@ ==
                [SN_OP] => x.entry@ y.entry@ == and-if x.a@ y.a@ deep 1 - su-same end and-if x.b@ y.b@ == or-if x.b@ 0 >= y.b@ 0 >= and and-if x.b@ y.b@ deep 1 - su-same end end end
                [SN_INDEX] => x.a@ y.a@ ==
                [SN_GLOBAL] => x.entry@ y.entry@ ==
                [SN_READ] => x.code@ y.code@ == x.b@ y.b@ == and and-if x.a@ y.a@ deep 1 - su-same end
                [_] => 0
            end
        end
    end
end

[*, code:int, a:int | b:int] -> [* | n:int]
word su-calculate
    let c a b in
        c match
            [SC_ADD] => a b + [SC_SUB] => a b - [SC_MUL] => a b *
            [SC_EQ] => a b == [SC_NE] => a b != [SC_LT] => a b < [SC_GT] => a b >
            [SC_LE] => a b <= [SC_GE] => a b >= [SC_ULT] => a b u<
            [SC_BAND] => a b band [SC_BOR] => a b bor [SC_BXOR] => a b bxor
            [SC_SHL] => b 64 u< if a b shl else 0 end
            [SC_NEG] => a neg [SC_BNOT] => a bnot [SC_CELLS] => a 8 *
            [_] => 0
        end
    end
end
wrapping

# An operator on two values (b -1: on one).
[*, entry:Entry, code:int, a:int | b:int] -> [* | id:int]
word su-operator
    let e c a b in
        a su-literal? b 0 < or-if b su-literal? end and if
            c is? [SC_ADD | SC_SUB | SC_MUL | SC_BAND | SC_BOR | SC_BXOR | SC_SHL | SC_NEG | SC_BNOT | SC_CELLS] if
                c a su-node SuNode.a@ b 0 < if 0 else b su-node SuNode.a@ end su-calculate
                a su-node SuNode.b@ su-literal ret
            end
        end
        SN_OP a b e c su-make
    end
end

# The least and the most the value can be (ok 0: nothing is known).
[* | id:int] -> [*, low:int, high:int | ok:bool]
word su-range
    let id in
        id su-node? not if 0 0 0 ret end
        id su-node let n:SuNode in
            n.op@ SN_LIT == if n.a@ dup 1 ret end
            n.op@ SN_INDEX == if n.b@ 0 > if 0 n.b@ 1 - 1 else 0 0 0 end ret end
            n.op@ SN_READ == if
                n.code@ match
                    [1] => 0 255 1 [2] => -128 127 1 [3] => 0 65535 1 [4] => -32768 32767 1
                    [5] => 0 0xffffffff 1 [6] => -2147483648 2147483647 1
                    [SR_LEN] => 0 0x7fffffffffffffff 1
                    [_] => 0 0 0
                end
                ret
            end
            n.op@ SN_OP != if 0 0 0 ret end
            n.code@ su-compares? n.code@ SC_NOT == or if 0 1 1 ret end
            n.b@ su-literal? if
                n.b@ su-node SuNode.a@ let m in
                    n.code@ SC_BAND == m 0 >= and if 0 m 1 ret end
                    n.code@ SC_SHR == m 0 > and m 64 < and if 0 -1 m shr 1 ret end
                end
            end
            0 0 0
        end
    end
end

# ---- What is known of a test

[*, node:int, truth:bool | at:int] -> [*]
word su-learn
    let n t at in
        su-nfacts @ SU_FACTS >= if ret end
        su-facts@ su-nfacts @ SuFact.[] let f:SuFact in n f.node! t f.truth! at f.at! end
        su-nfacts @ 1 + su-nfacts!
        # (what follows from it)
        n su-op? not if ret end
        n su-node let x:SuNode in
            x.code@ SC_NOT == if x.a@ t not at su-learn ret end
            x.code@ SC_AND == t and x.code@ SC_OR == t not and or if x.a@ t at su-learn x.b@ t at su-learn ret end
            x.b@ su-literal? and-if x.b@ su-node SuNode.a@ 0 == end if
                x.code@ SC_EQ == if x.a@ t not at su-learn end
                x.code@ SC_NE == if x.a@ t at su-learn end
            end
        end
    end
end

# A comparison of a value with a literal: the value, what compares and the number.
[* | id:int] -> [*, value:int, code:int, number:int | ok:bool]
word su-with-number
    let id in
        id su-op? if
            id su-node let n:SuNode in
                n.code@ su-compares? if
                    n.b@ su-literal? and-if n.a@ su-literal? not end if n.a@ n.code@ n.b@ su-node SuNode.a@ 1 ret end
                end
            end
        end
        0 0 0 0
    end
end

# Of the numbers that make the first comparison true (how 1) or false (0), what the second
# one says: 1 always true, 2 always false, 0 it depends.
[*, code-a:int, number-a:int, truth:bool, code-b:int | number-b:int] -> [* | always:int]
word su-implies
    0 0 0 let ca na truth cb nb yes no i in
        # (the numbers next to both, and the ends, are enough)
        while i 8 < do
            i match
                [0] => na 1 - [1] => na [2] => na 1 + [3] => nb 1 - [4] => nb [5] => nb 1 +
                [6] => 1 63 shl [_] => 1 63 shl bnot
            end
            let x in
                ca x na su-calculate 0 != truth 0 != == if
                    cb x nb su-calculate if 1 yes! else 1 no! end
                end
            end
            1 i+!
        end
        yes no and if 0 elif yes if 1 elif no if 2 else 0 end
    end
end
wrapping

# What a comparison's sides say by themselves: 1 always true, 2 never, 0 it depends.
[* | id:int] -> [* | always:int]
word su-by-range
    let id in
        id su-op? not if 0 ret end
        id su-node let n:SuNode in
            n.code@ su-compares? not if 0 ret end
            n.a@ su-literal? n.b@ su-literal? and if 0 ret end
            n.code@ SC_ULT == if n.b@ su-literal? and-if n.b@ su-node SuNode.a@ 0 == end if 2 else 0 end ret end
            n.a@ su-range n.b@ su-range let al ah aok bl bh bok in
                aok bok and not if 0 ret end
                n.code@ match
                    [SC_EQ] => ah bl < al bh > or if 2 else 0 end
                    [SC_NE] => ah bl < al bh > or if 1 else 0 end
                    [SC_LT] => ah bl < if 1 elif al bh >= if 2 else 0 end
                    [SC_GE] => ah bl < if 2 elif al bh >= if 1 else 0 end
                    [SC_GT] => al bh > if 1 elif ah bl <= if 2 else 0 end
                    [SC_LE] => al bh > if 2 elif ah bl <= if 1 else 0 end
                    [_] => 0
                end
            end
        end
    end
end

# What the tests passed on the way say of it, and which of them (an op).
[* | id:int] -> [*, at:int | always:int]
word su-by-facts
    let id in
        id su-literal? if 0 0 ret end
        id su-with-number let v c k ok in
            su-nfacts @ for i in
                su-facts@ i SuFact.[] let f:SuFact in
                    # (the code of a `defer` stands where its scope is left: after tests below it)
                    su-ops@ f.at@ LogOp.[] su-op nr-before? not if continue end
                    f.node@ id 6 su-same if f.at@ f.truth@ if 1 else 2 end ret end
                    ok if
                        f.node@ su-with-number let v2 c2 k2 ok2 in
                            ok2 and-if v v2 6 su-same end if
                                c2 k2 f.truth@ c k su-implies let r in r if f.at@ r ret end end
                            end
                        end
                    end
                end
            end
        end
        0 0
    end
end

# ---- What is told

# The op's word stands in the program's text (no macro wrote it).
[*, op:LogOp, addr:ptr | n:int] -> [* | bool]
word su-written?
    let o a n in o nr-token let ta tn in ta tn a n s= end end
end

[* | op:LogOp] -> [* | bool]
word su-written-op? let o:LogOp in o.kind@ 3 == and-if o o.a@ o.n@ fx-source-name su-written? end end end

# The message is in ct-tb from lint-s on; told once at an op.
[* | op:LogOp] -> [*]
word su-tell-at
    let o:LogOp in
        su-told@ o == if ct-tb-n lint-s @ ! ret end
        o su-told!
        o nr-token nip let n in "suspicious" o n 1 max lint-at-op end
    end
end

[*] -> [*]
inline word su-begin ct-tb-n @ lint-s swap ! end

[*] -> [* | op:LogOp]
inline word su-op su-ops@ su-pc @ LogOp.[] end

[* | pc:int] -> [*]
word su-tb-line
    su-ops@ swap LogOp.[] let o:LogOp in
        o.line@ su-op LogOp.line@ == if " on this line" tb-append else " on line " tb-append o.line@ tb-dec end
    end
end

# The number, with a `-` when it is below 0.
[* | n:int] -> [*]
word su-tb-number dup 0 < if '-' tb-byte neg end tb-dec end

# A test that the branch at hand decides by, and its outcome is known before.
[* | id:int] -> [*]
word su-check-test
    let id in
        id su-by-facts let at r in
            r if
                su-begin "this test is always " tb-append r 1 == if "true" else "false" end tb-append
                " here: the one" tb-append at su-tb-line " has settled it" tb-append
                su-op su-tell-at
            end
        end
    end
end

# Why a comparison is settled by what its sides are.
[* | id:int] -> [*]
word su-tb-why
    su-node let n:SuNode in
        n.code@ SC_ULT == if "`u<` takes both as numbers without a sign, and none is below 0" tb-append ret end
        n.a@ su-literal? if n.b@ else n.a@ end dup su-range let v low high ok in
            v su-node? and-if v su-node SuNode.op@ SN_READ == end if "what is read there" else "the value" end tb-append
            " is from " tb-append low su-tb-number " to " tb-append high su-tb-number
        end
    end
end

# Two comparisons of one value joined by `and` or `or`.
[*, a:int, b:int | or:bool] -> [*]
word su-check-pair
    let a b isor in
        a b 6 su-same a su-literal? not and if
            su-begin "both sides of `" tb-append isor if "or" else "and" end tb-append "` are the same" tb-append
            su-op su-tell-at ret
        end
        a su-with-number b su-with-number let va ca ka oka vb cb kb okb in
            oka okb and and-if va vb 6 su-same end if
                # (`or`: when the first is false, what is the second?)
                ca ka isor not cb kb su-implies let r in
                    r 2 == isor not and if
                        su-begin "`and` of these two is never true: one value cannot be both" tb-append su-op su-tell-at
                    elif r 1 == isor and if
                        su-begin "`or` of these two is always true: a value is one or the other" tb-append su-op su-tell-at
                    end
                end
            end
        end
    end
end

# A comparison that is settled by what its two sides are.
[* | id:int] -> [*]
word su-check-range
    let id in
        id su-by-range let r in
            r 0 == or-if su-op su-written-op? not end if ret end
            su-begin "this is always " tb-append r 1 == if "true" else "false" end tb-append
            ": " tb-append id su-tb-why
            su-op su-tell-at
        end
    end
end

# The operator at hand, on a and b.
[*, code:int, a:int | b:int] -> [*]
word su-check-operator
    let c a b in
        c SC_AND == c SC_OR == or if
            a b c SC_OR == su-check-pair
            a su-literal? if a elif b su-literal? if b else ret end su-node let n:SuNode in
                n.a@ -1 < n.a@ 1 > or if
                    su-op su-written-op? not if ret end
                    su-begin "`" tb-append su-op LogOp.a@ su-op LogOp.n@ tb-append "` takes yes or no, and " tb-append n.a@ su-tb-number
                    " is always yes: the bits are `" tb-append c SC_AND == if "band" else "bor" end tb-append "`" tb-append
                    su-op su-tell-at
                end
            end
            ret
        end
        b su-literal? and-if c is? [SC_SHL | SC_SHR | SC_SAR] end if
            b su-node SuNode.a@ let k in
                k 63 u> if
                    su-op su-written-op? not if ret end
                    su-begin "a shift by " tb-append k su-tb-number ": only 0 to 63 are meant (the machine takes the lowest 6 bits)" tb-append
                    su-op su-tell-at
                end
            end
            ret
        end
        c su-compares? c is? [SC_SUB | SC_DIV | SC_MOD | SC_BXOR | SC_UDIV | SC_UMOD] or if
            a b 6 su-same a su-literal? not and if
                su-op su-written-op? not if ret end
                su-begin "both sides of `" tb-append su-op LogOp.a@ su-op LogOp.n@ tb-append "` are the same value" tb-append
                su-op su-tell-at ret
            end
        end
        # (the bits that a mask leaves, compared with others)
        c SC_EQ == c SC_NE == or and-if b su-literal? a su-code-of SC_BAND == and end if
            a su-node let m:SuNode in
                m.b@ su-literal? if m.b@ elif m.a@ su-literal? if m.a@ else ret end su-node SuNode.a@ let mask in
                    b su-node SuNode.a@ mask bnot band if
                        su-op su-written-op? not if ret end
                        su-begin "never equal: `band` with " tb-append mask su-tb-number " leaves none of the other bits of " tb-append b su-node SuNode.a@ su-tb-number
                        su-op su-tell-at
                    end
                end
            end
        end
    end
end

# ---- Memory

# The memory an address is in and how far from its start (-1 0: not known).
[* | id:int] -> [*, memory:int | offset:int]
word su-place
    0 let id off in
        while id su-node? do
            id su-node let n:SuNode in
                n.op@ SN_MEM == n.op@ SN_TEXT == or if id off ret end
                n.op@ SN_OP != if -1 0 ret end
                n.code@ SC_ADD == and-if n.b@ su-literal? end if n.b@ su-node SuNode.a@ off+! n.a@ id!
                elif n.code@ SC_ADD == and-if n.a@ su-literal? end if n.a@ su-node SuNode.a@ off+! n.b@ id!
                elif n.code@ SC_SUB == and-if n.b@ su-literal? end if off n.b@ su-node SuNode.a@ - off! n.a@ id!
                else -1 0 ret end
            end
        end
        -1 0
    end
end
wrapping

# The value is made by operations, no more than that many deep, of what is read at the address.
[*, id:int, address:int | depth:int] -> [* | bool]
word su-made-of-read?
    let id at depth in
        id su-op? if
            depth 0 == if 0 ret end
            id su-node let n:SuNode in
                n.a@ at depth 1 - su-made-of-read? or-if n.b@ at depth 1 - su-made-of-read? end ret
            end
        end
        id su-node? not if 0 ret end
        id su-node let n:SuNode in n.op@ SN_READ == n.code@ SR_LEN != and and-if n.a@ at 3 su-same end end
    end
end

# `hits @ 1 + hits !`: what is stored is the address that the other was read from.  (A list's
# `NODE @ NODE !` is meant: of a global it is told, and where something odd was added.)
[*, address:int | value:int] -> [* | bool]
word su-swapped?
    dup su-node? and-if dup su-node SuNode.op@ SN_GLOBAL == end if 4 su-made-of-read? ret end
    0 let id value odd in
        while id su-op? do
            id su-node let n:SuNode in
                n.code@ SC_ADD == n.code@ SC_SUB == or and-if n.b@ su-literal? end if odd n.b@ su-node SuNode.a@ bor odd! n.a@ id!
                elif n.code@ SC_ADD == and-if n.a@ su-literal? end if odd n.a@ su-node SuNode.a@ bor odd! n.b@ id!
                else 0 ret end
            end
        end
        id su-node? not if 0 ret end
        id su-node let n:SuNode in
            n.op@ SN_READ != n.code@ SR_LEN == or if 0 ret end
            n.a@ value 3 su-same not if 0 ret end
            odd 7 band 0 !=
        end
    end
end

[*, op:LogOp | value:int] -> [*]
word su-tell-swapped
    let o:LogOp value in
        su-begin "address and value look swapped: `" tb-append o.a@ o.n@ tb-append "` takes [addr value], and this stores the address" tb-append
        value su-node? and-if value su-node SuNode.op@ SN_GLOBAL == end if
            value su-node SuNode.entry@ let e:Entry in e.name@ e.name_len@ fx-source-name end let a n in
                " of `" tb-append a n tb-append "`: put `" tb-append a n tb-append "` before the value, or write `" tb-append a n tb-append "!`" tb-append
            end
        else " at a place made of what is read there" tb-append end
        o su-tell-at
    end
end

# Bytes of it read or written at an address.
[*, address:int, bytes:int | writes:bool] -> [*]
word su-access
    let id bytes writes in
        id su-place let mem off in
            mem 0 < if id bytes writes su-access-along id su-gone ret end
            mem su-node let m:SuNode in
                m.a@ m.op@ SN_TEXT == if 1 + end let size in
                    size 0 >= off 0 < off bytes + size > or and bytes 0 > and if
                        su-begin bytes tb-dec " byte" tb-append bytes 1 != if 's' tb-byte end
                        writes if " written" else " read" end tb-append
                        off 0 < if " before the start of" else " at " tb-append off tb-dec " of" end tb-append
                        m.op@ SN_TEXT == if " a text of " else " a block of " end tb-append m.a@ tb-dec " bytes" tb-append
                        m.at@ su-tb-line
                        su-op su-tell-at ret
                    end
                end
                writes if 0 m.b! ret end
                m.op@ SN_MEM == m.b@ and if
                    0 m.b!
                    su-begin "read before anything was written there: `halloc`" tb-append m.at@ su-tb-line
                    " gives memory with what was in it before" tb-append
                    su-op su-tell-at
                end
            end
        end
    end
end

# The index a loop's body reads: of which `for` (the one around it of that name), a value
# that is another one in each round.
[* | op:LogOp] -> [* | id:int]
word su-index
    let o:LogOp in
        o nr-token let t tn in
            su-pc @ 1 - let p in
                while p 0 >= su-pc @ p - 2000 < and do
                    su-ops@ p LogOp.[] let f:LogOp in
                        f.kind@ 7 == and-if su-tgt @ p 8 * + @ su-pc @ > end if
                            f su-for-name t tn s= if SN_INDEX p su-rounds @ p 8 * + @ 1 - 0 as Entry 0 su-make ret end
                        end
                    end
                    -1 p+!
                end
            end
        end
        su-new
    end
end

# The name before the `in` of a `for` ("": it has none).
[* | op:LogOp] -> [*, addr:ptr | n:int]
word su-for-name
    nr-token let t tn in
        t tn "in" s= not if t 0 ret end
        while t 1 - u8@ is? [' ' | '\t'] do -1 t+! end
        0 let n in
            while t n - 1 - u8@ 32 > do 1 n+! end
            t n - n
        end
    end
end

# An address that goes along with a loop's index: the memory (-1: another's), the first and
# the last offset it reaches, how far it goes each round, the loop's op (-1: it is no such one).
[* | id:int] -> [*, mem:int, low:int, high:int, step:int | loop:int]
word su-along
    let id in
        id su-node? not if -1 0 0 0 -1 ret end
        id su-node let n:SuNode in
            n.op@ is? [SN_MEM | SN_TEXT] if id 0 0 0 -1 ret end
            n.op@ SN_LIT == if -1 n.a@ n.a@ 0 -1 ret end
            n.op@ SN_INDEX == if -1 0 n.b@ 1 - n.b@ 1 < if drop -1 end 1 n.a@ ret end
            n.op@ SN_OP != if -1 0 0 0 -1 ret end
            n.code@ SC_ADD == if
                n.a@ su-along n.b@ su-along let m l h s f m2 l2 h2 s2 f2 in
                    # (one index, one memory)
                    f 0 >= f2 0 >= and if -1 0 0 0 -1 ret end
                    m m2 max l l2 + h h2 + s s2 + f f2 max
                end
                ret
            end
            n.code@ is? [SC_MUL | SC_SHL | SC_CELLS] if
                n.code@ SC_CELLS == if 8
                elif n.b@ su-literal? not if 0
                elif n.code@ SC_SHL == if 1 n.b@ su-node SuNode.a@ 0 max 20 min shl
                else n.b@ su-node SuNode.a@ end
                n.a@ su-along let k m l h s f in
                    m 0 >= k 1 < or k 1000000 > or if -1 0 0 0 -1 ret end
                    -1 l k * h k * s k * f
                end
                ret
            end
            -1 0 0 0 -1
        end
    end
end
wrapping

# Bytes read or written at an address that goes along with a loop's index.
[*, address:int, bytes:int | writes:bool] -> [*]
word su-access-along
    let id bytes writes in
        id su-along let mem low high step loop in
            # (in every round: nothing in the loop goes another way before)
            loop 0 < or-if loop su-block @ != or-if loop su-goes-on? not end end if ret end
            su-op su-written-by-program? not if ret end
            writes bytes step > and step 0 > and if
                su-begin bytes tb-dec " bytes written every " tb-append step 1 == if "byte" else step tb-dec " bytes" end tb-append
                ": each round writes over the one before" tb-append
                step 1 == if " (`" tb-append bytes 8 == if "i 8 *" else "i " tb-append bytes tb-dec " *" end tb-append "` is meant?)" tb-append end
                su-op su-tell-at ret
            end
            mem 0 < high 0 < or if ret end
            mem su-node let m:SuNode in
                m.a@ m.op@ SN_TEXT == if 1 + end let size in
                    size 0 < high bytes + size <= or if ret end
                    su-begin bytes tb-dec " byte" tb-append bytes 1 != if 's' tb-byte end
                    writes if " written at " else " read at " end tb-append high tb-dec " in the loop's last round, of" tb-append
                    m.op@ SN_TEXT == if " a text of " else " a block of " end tb-append m.a@ tb-dec " bytes" tb-append
                    m.at@ su-tb-line
                    su-op su-tell-at
                end
            end
        end
    end
end

# The op stands in the program's text, whatever word it is of.
[* | op:LogOp] -> [* | bool]
word su-written-by-program? nr-token nip 0 > end

# The loop makes all its rounds: nothing in it leaves it.
[* | for:int] -> [* | bool]
word su-goes-on?
    dup 8 * su-tgt @ + @ let p stop in
        1 p+!
        while p stop < do
            su-ops@ p LogOp.[] LogOp.kind@ let k in
                k is? [9 | 17] if 0 ret end
                k is? [4 | 5] and-if su-tgt @ p 8 * + @ stop >= end if 0 ret end
                k 3 == and-if su-ents @ p 8 * + @ dup if Entry.flags@ 0x800000000 band end end if 0 ret end
            end
            1 p+!
        end
        1
    end
end

# The value goes where this walk does not follow it.
[* | id:int] -> [*]
word su-gone 8 su-gone-in end

[*, id:int | deep:int] -> [*]
word su-gone-in
    let id deep in
        id su-node? not deep 0 == or if ret end
        id su-node let n:SuNode in
            n.op@ SN_MEM == if 0 n.b! ret end
            n.op@ SN_OP == if n.a@ deep 1 - su-gone-in n.b@ 0 >= if n.b@ deep 1 - su-gone-in end end
        end
    end
end

# How many bytes the word at (its first) of SC_READ or SC_WRITE reaches.
[* | i:int] -> [* | bytes:int]
word su-width match [0 | 15] => 8 [1 | 2 | 11] => 1 [3 | 4 | 12] => 2 [5 | 6 | 7 | 13 | 14] => 4 [_] => 8 end end

# A literal that does not fit where it is stored.
[*, value:int | bytes:int] -> [*]
word su-check-fits
    let v bytes in
        bytes 8 >= v su-literal? not or if ret end
        v su-node SuNode.a@ let k in
            1 bytes 8 * shl k > k 1 bytes 8 * 1 - shl neg >= and if ret end
            su-op su-written-op? not if ret end
            su-begin k su-tb-number " does not fit in " tb-append bytes tb-dec " byte" tb-append bytes 1 != if 's' tb-byte end
            ": the rest of it is lost" tb-append
            su-op su-tell-at
        end
    end
end

# ---- The state

[* | depth:int] -> [* | i:int]
inline word su-cell su-nin @ + end

[* | depth:int] -> [* | id:int]
word su-get su-cell let i in i 64 u< if su-stk @ i 8 * + @ else su-new end end end

[*, depth:int, id:int | via:int] -> [*]
word su-put let d id via in d su-cell let i in i 64 u< if su-stk @ i 8 * + id ! su-via @ i 8 * + via ! end end end end

[* | depth:int] -> [* | via:int]
word su-via-of su-cell let i in i 64 u< if su-via @ i 8 * + @ else 0 end end end

[* | number:int] -> [* | frame:SuFrame]
inline word su-frame-of SuFrame.size * su-frames @ + end

# How many locals' values there are.
[*] -> [* | n:int]
word su-nlocals su-frame @ dup if su-frame-of let f:SuFrame in f.base@ f.cells@ + end end end

# Nothing is known of the stack's cells from a depth up to another.
[*, from:int | to:int] -> [*]
word su-forget 64 su-nin @ - min let from to in while from to < do from su-get su-gone from su-new 0 su-put 1 from+! end end end

[*] -> [*]
word su-wrote su-times @ 1 + dup su-times! su-memory! end

# The cell of a local that an op names (__local_D_K): where its value is and its slot (-1
# 0: not known).
[*, addr:ptr | n:int] -> [*, i:int | slot:SuSlot]
word su-local
    let a n in
        n 9 < or-if a 8 + u8@ is_digit? not end if -1 0 as SuSlot ret end
        a 8 + n 8 - kw-number let q m d in
            q 1 + m 1 - kw-number nip nip su-frame @ let k f in
                while d 0 > f 0 != and do f su-frame-of SuFrame.outer@ f! -1 d+! end
                f 0 == if -1 0 as SuSlot ret end
                f su-frame-of let r:SuFrame in
                    k r.cells@ >= if -1 0 as SuSlot ret end
                    r.base@ k + su-slots@ r.first@ k + SuSlot.[]
                end
            end
        end
    end
end

[* | bytes:int] -> [* | addr:ptr]
word su-take 7 + -8 band dup fx-room dup rot + fx-room-to end

# A path goes from here to an op.
[*, to:int | depth:int] -> [*]
word su-jump
    let to d in
        to su-pc @ <= if ret end
        d su-cell 0 max 64 min su-nlocals let cells locals in
            su-at@ to 8 * + @ as SuState let s:SuState in
                s 0 == if
                    SuState.size cells 2 * locals + 8 * + su-nfacts @ SuFact.size * + su-take s!
                    su-at@ to 8 * + s !
                    su-frame @ s.frame! su-memory @ s.memory! su-nfacts @ s.facts! cells s.cells! locals s.locals! 0 as bool s.joined!
                    s SuState.size + let p in
                        su-stk @ p cells 8 * copy-bytes cells 8 * p+!
                        su-via @ p cells 8 * copy-bytes cells 8 * p+!
                        su-loc @ p locals 8 * copy-bytes locals 8 * p+!
                        su-facts@ p su-nfacts @ SuFact.size * copy-bytes
                    end
                else s cells locals su-meet end
            end
        end
    end
end

# The state at hand joined into the one kept.
[*, kept:SuState, cells:int | locals:int] -> [*]
word su-meet
    let s:SuState cells locals in
        s SuState.size + let p in
            cells s.cells@ min for i in
                p i 8 * + @ su-stk @ i 8 * + @ 4 su-same not if p i 8 * + su-new ! end
                p s.cells@ i + 8 * + let v in v @ su-via @ i 8 * + @ != if v 0 ! end end
            end
            s.cells@ 2 * 8 * p+!
            locals s.locals@ min for i in
                p i 8 * + @ su-loc @ i 8 * + @ 4 su-same not if p i 8 * + su-new ! end
            end
            s.locals@ 8 * p+!
            s.memory@ su-memory @ != if su-times @ 1 + dup su-times! s.memory! end
            # (the facts both have)
            0 let n in
                s.facts@ for i in
                    p i SuFact.[] let f:SuFact in
                        su-nfacts @ for j in
                            su-facts@ j SuFact.[] let g:SuFact in
                                g.node@ f.node@ == g.truth@ f.truth@ == and if
                                    f p n SuFact.[] SuFact.size copy-bytes 1 n+! break
                                end
                            end
                        end
                    end
                end
                n s.facts!
            end
            1 as bool s.joined!
        end
    end
end

# The state kept there is the one at hand.
[*, kept:SuState | depth:int] -> [*]
word su-load
    let s:SuState d in
        s.cells@ let cells in
            # (deeper than any path that came says: after a word that does not return)
            d su-cell 64 min cells > if cells su-nin @ - d su-forget end
            s SuState.size + let p in
                p su-stk @ cells 8 * copy-bytes cells 8 * p+!
                p su-via @ cells 8 * copy-bytes cells 8 * p+!
                p su-loc @ s.locals@ 8 * copy-bytes s.locals@ 8 * p+!
                p su-facts@ s.facts@ SuFact.size * copy-bytes
            end
            s.frame@ su-frame! s.memory@ su-memory! s.facts@ su-nfacts!
        end
    end
end

# ---- Loops

# The loop whose head is at hand: what it stores in is not known, and how it ends.
[*, head:int | depth:int] -> [*]
word su-head
    su-nn @ su-news @ let head d values news in
        # (the stack at a loop's head: a round may have changed each cell)
        su-nin @ neg d su-forget
        # (its last op that goes back)
        -1 head let last i in
            while i su-n @ < do
                su-ops@ i LogOp.[] LogOp.kind@ let k in
                    k 5 == k 4 == or if su-tgt @ i 8 * + @ dup head == swap head 1 + == or if i last! end end
                    k 8 == if su-tgt @ i 8 * + @ head == if i last! break end end
                end
                1 i+!
            end
            last 0 < if su-all-new ret end
            su-loops@ su-nloops @ SuLoop.[] let l:SuLoop in
                su-nloops @ 1 + su-nloops!
                head l.head! last l.last! 0 l.exits! 0 as bool l.other!
                values l.values! news l.news!
                head last su-stored-in
                su-wrote
                head i!
                while i last <= do
                    su-ops@ i LogOp.[] let o:LogOp in
                        o.kind@ is? [4 | 5 | 7] and-if su-tgt @ i 8 * + @ last 1 + > end if
                            l.exits@ 1 + l.exits! o.kind@ 4 != if 1 as bool l.other! end
                        end
                        o.kind@ is? [9 | 10 | 17] if 1 as bool l.other! end
                        o.kind@ 3 == and-if su-ents @ i 8 * + @ dup if Entry.flags@ 0x800000000 band 0 != end end if 1 as bool l.other! end
                    end
                    1 i+!
                end
            end
        end
    end
end

[*] -> [*]
word su-all-new su-nlocals for i in su-loc @ i 8 * + su-new ! end su-wrote end

# A new value in each local that the ops from one to the other store in, or whose address
# they use otherwise.
[*, from:int | to:int] -> [*]
word su-stored-in
    let from to in
        while from to <= do
            su-ops@ from LogOp.[] let o:LogOp in
                o.kind@ 3 == and-if o.n@ 8 > end and-if o.a@ 8 "__local_" s= end and-if o.a@ 8 + u8@ is_digit? end and-if o LogOp.size + "@" kw-named? not end if
                    o.a@ 8 + o.n@ 8 - kw-number let q m d in q 1 + m 1 - kw-number nip nip d swap su-spoil end
                end
            end
            1 from+!
        end
    end
end

# A new value in the local k of each frame up to d further out (how many of them the loop
# itself enters is not asked).
[*, d:int | k:int] -> [*]
word su-spoil
    su-frame @ let d k f in
        while d 0 >= f 0 != and do
            f su-frame-of let r:SuFrame in
                k r.cells@ < if su-loc @ r.base@ k + 8 * + su-new ! end
                r.outer@ f! -1 d+!
            end
        end
    end
end

# The value was there before the loop began, and so are all it is made of.
[*, id:int, loop:SuLoop | deep:int] -> [* | bool]
word su-older?
    let id l:SuLoop deep in
        deep 0 == if 0 ret end
        id su-node? not if id SU_NEW - l.news@ < ret end
        id l.values@ < if 1 ret end
        id su-node let n:SuNode in
            n.op@ match
                [SN_LIT] => 1
                [SN_OP] => n.a@ l deep 1 - su-older? and-if n.b@ 0 < or-if n.b@ l deep 1 - su-older? end end
                [_] => 0
            end
        end
    end
end

# A loop's only way out is a test that no round changes.
[* | test:int] -> [*]
word su-check-loop
    let id in
        id su-literal? if ret end
        su-tgt @ su-pc @ 8 * + @ let to in
            su-nloops @ for i in
                su-loops@ su-nloops @ 1 - i - SuLoop.[] let l:SuLoop in
                    l.head@ su-pc @ <= l.last@ su-pc @ >= and to l.last@ 1 + > and if
                        l.exits@ 1 == l.other@ not and and-if id l 8 su-older? end if
                            su-begin "this loop ends by its test alone, and nothing in it changes what the test looks at" tb-append
                            su-op su-tell-at
                        end
                        ret
                    end
                end
            end
        end
    end
end

# ---- The ops

# A `try`'s: the other way is its handler, where the locals, the stack and the memory are as
# the error left them.
[* | depth:int] -> [*]
word su-catch
    let d in
        su-tgt @ su-pc @ 8 * + @ let to in
            to 0 == if ret end
            d 1 - d! to 1 - to!
            to d su-jump
            su-at@ to 8 * + @ as SuState let s:SuState in
                s 0 == if ret end
                s SuState.size + s.cells@ 2 * 8 * + let p in
                    s.cells@ for i in s SuState.size + i 8 * + su-new ! s SuState.size + s.cells@ i + 8 * + 0 ! end
                    s.locals@ for i in p i 8 * + su-new ! end
                end
                0 s.facts! su-times @ 1 + dup su-times! s.memory!
            end
        end
    end
end

# An `if` with nothing in it (a comment says that it is meant).
[*, token:ptr | to:int] -> [*]
word su-check-empty
    let t to in
        to su-pc @ 2 + != if ret end
        2 t+!
        while t u8@ 32 <= and-if t u8@ end do 1 t+! end
        t 3 "end" s= and-if t 3 + u8@ 33 < end if su-begin "nothing between this `if` and its `end`" tb-append su-op su-tell-at end
    end
end

# The branch at hand, on 0.
[* | depth:int] -> [*]
word su-branch
    let d in
        su-pc @ and-if su-ops@ su-pc @ 1 - LogOp.[] "_try_save" kw-named? end if d su-catch ret end
        d 1 - su-get su-tgt @ su-pc @ 8 * + @ let id to in
            su-op nr-token let t tn in
                t tn is? ["if" | "do" | "elif" | "while" | "until"] if id su-check-test id su-check-loop end
                t tn "if" s= if su-check-sides t to su-check-empty end
            end
            su-nfacts @ let was in
                id su-literal? not if id 0 as bool su-pc @ su-learn end
                to if to 1 - d 1 - su-jump end
                was su-nfacts!
                id su-literal? not if id 1 as bool su-pc @ su-learn end
            end
        end
    end
end

# The source between an `if` and its `else` is what comes after the `else`, spaces apart.
[*, if_:ptr, if_n:int, else_:ptr | else_n:int] -> [* | bool]
word su-same-text?
    let p pn e en in
        e en "else" s= not e p <= or e p - 4000 > or if 0 ret end
        pn p+! e en + let q in
            begin
                # (spaces: as many, or a line's end and what comes before the next one's text)
                p u8@ '\n' == q u8@ '\n' == and if
                    while p e < and-if p u8@ 32 <= end do 1 p+! end
                    while q u8@ 32 <= and-if q u8@ 0 != end do 1 q+! end
                end
                p e >= if 1 ret end
                p u8@ q u8@ != if 0 ret end
                1 p+! 1 q+!
            again
        end
    end
end

# An `if` whose two sides do the same.
[*] -> [*]
word su-check-sides
    su-pc @ 1 + su-tgt @ su-pc @ 8 * + @ let a b in
        # (the jump over the other side, then its label)
        b 2 - let j in
            j a <= b su-n @ >= or if ret end
            su-ops@ j LogOp.[] LogOp.kind@ 5 != if ret end
            su-tgt @ j 8 * + @ 1 - let end_ in
                end_ b - j a - != if ret end
                j a - for i in
                    su-ops@ a i + LogOp.[] su-ops@ b i + LogOp.[] let x:LogOp y:LogOp in
                        x.kind@ y.kind@ != x.kind@ is? [1 | 2 | 3 | 12 | 16] not or if ret end
                        x.kind@ is? [3 | 12] if x.a@ x.n@ y.a@ y.n@ s= else x.a@ y.a@ == end not if ret end
                    end
                end
                su-op nr-token su-ops@ j LogOp.[] nr-token su-same-text? not if ret end
                su-begin "both sides of this `if` do the same" tb-append
                su-op su-tell-at
            end
        end
    end
end

# A name of a local that an op reads, as the source has it.
[* | via:int] -> [*, addr:ptr | n:int]
word su-via-name
    dup 0 == if drop "" ret end
    su-ops@ swap 1 - LogOp.[] nr-token
    # (`p` of `p.next@`)
    let a n in a n '.' index_of_byte 0 >= if "" else a n end end
end

# The word the op at hand calls is called nowhere else in the definition (`a b step b a
# step` goes there and back: it is meant).
[*] -> [* | bool]
word su-called-once?
    0 su-ents @ su-pc @ 8 * + @ let n e in
        su-n @ for i in su-ents @ i 8 * + @ e == if 1 n+! end end
        n 1 <=
    end
end

# Arguments in each other's places: two that are named as the word names the other (names
# of one or two letters say too little: `a b` are swapped on purpose).
[*, sig:Sig, first:int | nin:int] -> [*]
word su-check-names
    let s first nin in
        nin 2 < nin 12 > or if ret end
        0 nin for i in first i + su-via-of 0 != if 1 + end end 2 < if ret end
        nin for i in
            first i + su-via-of su-via-name let a an in
                an 2 > and-if s i kf-cell kf-name a an s= not end if
                    i for j in
                        first j + su-via-of su-via-name let b bn in
                            bn 2 > and-if s i kf-cell kf-name b bn s= end and-if s j kf-cell kf-name a an s= end and-if su-op su-written-op? su-called-once? and end if
                                su-begin "'" tb-append a an tb-append "' and '" tb-append b bn tb-append "' are in each other's places: '" tb-append
                                su-op LogOp.a@ su-op LogOp.n@ fx-source-name tb-append "' takes " tb-append
                                nin for k in k if ' ' tb-byte end s k kf-cell kf-name tb-append end
                                su-op su-tell-at ret
                            end
                        end
                    end
                end
            end
        end
    end
end

# The number a word stands for, whose whole body is a literal.
[* | entry:Entry] -> [*, number:int | ok:bool]
word su-const
    lw-rec let r:Def in
        r.ops@ 0 != and-if r.ops_end@ r.ops@ - LogOp.size == end if
            r.ops@ as LogOp let o:LogOp in o.kind@ 1 == if o.a@ 1 ret end end
        end
        0 0
    end
end

# A struct's field read or written, its address or a number of it.
[*, op:int, depth:int | nd:int] -> [* | done:bool]
word su-field
    sw-f@ sw-off @ let op d nd f:FieldRec off in
        f 0 == if 0 ret end
        op SW-ADDR == if d 1 - d 1 - su-get off su-plus 0 su-put 1 ret end
        f.access@ 1 < f.access@ 8 > or f.count@ 0 >= or if 0 ret end
        op SW-GET == if
            d 1 - su-get off su-plus let at in
                at f.bytes@ 0 su-access
                d 1 - SN_READ at su-memory @ 0 as Entry f.access@ 1 - su-make 0 su-put
            end
            1 ret
        end
        op SW-SET == if
            d 2 - su-get off su-plus f.bytes@ 1 su-access
            d 1 - su-get dup f.bytes@ su-check-fits su-gone
            su-wrote
            1 ret
        end
        0
    end
end

[*, id:int | n:int] -> [* | id:int]
word su-plus dup 0 == if drop else 0 su-literal let a b in SN_OP a b 0 as Entry SC_ADD su-make end end end

# A word's op, the depth before and after it.
[*, op:LogOp, d:int | nd:int] -> [*]
word su-word
    let o:LogOp d nd in
        o.a@ o.n@ let a n in
            a u8@ '_' == if
                n 12 > and-if a 12 "__let_enter_" s= end if a 12 + n 12 - kw-number nip nip su-enter ret end
                a n "__local_idx" s= if d o su-index 0 su-put ret end
                a n "__let_leave" s= if su-frame @ if su-frame @ su-frame-of SuFrame.outer@ su-frame! end ret end
                n 8 > and-if a 8 "__local_" s= end if a n d su-at-local ret end
            end
            su-ents @ su-pc @ 8 * + @ as Entry let e:Entry in
                e 0 == if su-nin @ neg d nd max su-forget su-wrote ret end
                e su-class let c in
                    c SC_NONE != if o e c d nd su-known ret end
                    # (a local's address that is read or stored in: su-at-local has done it)
                    e su-const if 0 != nd d 1 + == and if e su-const drop 1 su-literal d swap 0 su-put ret end else drop end
                    a n + 1 - u8@ is? ['@' | '!'] if
                        a n sw-read let op in op if op d nd su-field if ret end end end
                    end
                    # (a global's name: the same address each time)
                    nd d 1 + == e.flags@ 16 band 0 != and and-if a n gv-global? end if d SN_GLOBAL 0 0 e 0 su-make 0 su-put ret end
                    e kf-of let s:Sig in
                        s 100 < or-if s.ins@ SIG-TAIL band 0 != end if su-nin @ neg d nd max su-forget su-wrote ret end
                        s.ins@ 0xffffffff band s.outs@ let nin nout in
                            nd d - nout nin - != nin 32 > or if su-nin @ neg d nd max su-forget su-wrote ret end
                            s d nin - nin su-check-names
                            nin for i in d nin - i + su-get su-gone end
                            d nin - nd su-forget
                            su-wrote
                        end
                    end
                end
            end
        end
    end
end

[* | cells:int] -> [*]
word su-enter
    su-nlocals let n base in
        su-nframes @ 1 + dup su-nframes! su-frame-of let f:SuFrame in
            su-frame @ f.outer! n f.cells! base f.base! su-nslots @ f.first! su-pc @ f.at!
            n for i in
                su-loc @ base i + 8 * + su-new !
                su-slots@ su-nslots @ i + SuSlot.[] SuSlot.size 0 fill-bytes
            end
            su-nslots @ n + su-nslots!
            su-nframes @ su-frame!
        end
    end
end

# An op that puts a local's address there: read or stored in by the ops after it, which
# are not looked at again then.
[*, addr:ptr, n:int | d:int] -> [*]
word su-at-local
    su-op let a n d o:LogOp in
        a n su-local let i s:SuSlot in
            i 0 < if d su-new 0 su-put ret end
            o LogOp.size + let p:LogOp in
                su-pc @ 1 + su-n @ >= if d su-new 0 su-put ret end
                p "@" kw-named? if
                    s.reads@ 1 + s.reads! 0 s.unread!
                    d s.open@ if su-new else su-loc @ i 8 * + @ end su-pc @ 1 + su-put
                    1 su-skip! ret
                end
                p "swap" kw-named? and-if su-pc @ 2 + su-n @ < and-if p LogOp.size + "!" kw-named? end end if
                    d 1 - su-get i s d 1 - su-via-of su-store
                    2 su-skip! ret
                end
                1 as bool s.open!
                d su-new 0 su-put
            end
        end
    end
end

# An error may leave the word, and something in it reads the locals then: a `try`'s handler,
# or the code after `on-failure` (which is among the ops only where a throw is written).
[*] -> [* | bool]
word su-fails?
    su-tries @ if 1 ret end
    su-ops@ nr-token su-ops@ su-n @ 1 - LogOp.[] nr-token let a n e en in
        n 0 > en 0 > and and-if e a > end if a e a - "on-failure" has-text? else 0 end
    end
end

# A value stored in a local.
[*, id:int, i:int, slot:SuSlot | via:int] -> [*]
word su-store
    su-op let id i s:SuSlot via o:LogOp in
        su-loc @ i 8 * + id !
        # (the let's own)
        o nr-token let t tn in
            t tn is? ["in" | "let" | "for"] if ret end
            # (or what a library's word made, whose place is in another word)
            tn 2 < or-if t tn + 1 - u8@ '!' != end or-if o.col@ 1 > and-if t 1 - u8@ is? [' ' | '\t' | '(' | '{'] not end end if 1 as bool s.open! ret end
            # (`n+!` reads it only for itself)
            tn 2 > and-if t tn + 2 - u8@ is? ['+' | '-'] end if s.reads@ 1 - s.reads! 0 s.unread!
            else
                via and-if su-ops@ via 1 - LogOp.[] let r:LogOp in r.a@ r.n@ o.a@ o.n@ s= end end and-if via su-pc @ 1 - == end if
                    su-begin "a local stored in itself" tb-append o su-tell-at
                end
            end
            s.unread@ dup if 1 - su-block @ > end if
                # (a 0 stored first says that it has nothing)
                s.open@ not s.zero@ not and and-if su-fails? not end if
                    su-begin "'" tb-append t tn 1 - tb-append "' is set again here, and nothing has read what it got" tb-append s.unread@ 1 - su-tb-line
                    o su-tell-at
                end
            end
            su-pc @ 1 + dup s.stored! s.unread! s.sets@ 1 + s.sets!
            id su-literal? and-if id su-node SuNode.a@ 0 == end as bool s.zero!
        end
    end
end

# A word this walk knows.
[*, op:LogOp, entry:Entry, code:int, d:int | nd:int] -> [*]
word su-known
    let o:LogOp e c d nd in
        d 1 - su-get d 2 - su-get d 1 - su-via-of d 2 - su-via-of let y x vy vx in
            c match
                [SC_DUP] => d y vy su-put
                [SC_DROP] => o y su-check-drop
                [SC_SWAP] => d 2 - y vy su-put d 1 - x vx su-put
                [SC_OVER] => d x vx su-put
                [SC_ROT] => d 3 - su-get d 3 - su-via-of let w vw in d 3 - x vx su-put d 2 - y vy su-put d 1 - w vw su-put end
                [SC_MROT] => d 3 - su-get d 3 - su-via-of let w vw in d 3 - y vy su-put d 2 - w vw su-put d 1 - x vx su-put end
                [SC_NIP] => d 2 - y vy su-put
                [SC_TUCK] => d 2 - y vy su-put d 1 - x vx su-put d y vy su-put
                [SC_2DUP] => d x vx su-put d 1 + y vy su-put
                [SC_2DROP] =>
                [SC_2SWAP] =>
                    d 4 - su-get d 4 - su-via-of d 3 - su-get d 3 - su-via-of let v vv w vw in
                        d 4 - x vx su-put d 3 - y vy su-put d 2 - v vv su-put d 1 - w vw su-put
                    end
                [SC_2OVER] => d d 4 - su-get d 4 - su-via-of su-put d 1 + d 3 - su-get d 3 - su-via-of su-put
                [SC_HALLOC | SC_ALLOC] =>
                    d 1 - y su-literal? if SN_MEM y su-node SuNode.a@ c SC_HALLOC == 0 as Entry c su-make else su-new end 0 su-put
                [SC_FREE] =>
                    x su-place let mem off in
                        mem 0 >= and-if mem su-node SuNode.op@ SN_MEM == end and-if y su-literal? off 0 == and end if
                            mem su-node y su-node let m:SuNode k:SuNode in
                                m.code@ SC_ALLOC == m.a@ k.a@ != and if
                                    su-begin "freed as " tb-append k.a@ su-tb-number " bytes, and `alloc`" tb-append m.at@ su-tb-line " made it of " tb-append m.a@ su-tb-number
                                    o su-tell-at
                                end
                            end
                        end
                        x su-gone
                    end
                [SC_COPY] =>
                    d 3 - su-get let w in
                        y su-literal? if x y su-node SuNode.a@ 0 su-access w y su-node SuNode.a@ 1 su-access else x su-gone w su-gone end
                        nd 2 - w 0 su-put nd 1 - su-new 0 su-put su-wrote
                    end
                [SC_LENGTH] => y su-gone d 1 - SN_READ y su-memory @ 0 as Entry SR_LEN su-make 0 su-put
                [SC_FILL] =>
                    d 3 - su-get x su-literal? if x su-node SuNode.a@ 1 su-access else su-gone end su-wrote
                [_] =>
                    c SC_NOT < if c x y su-check-operator e c x y su-operator let r in r su-check-range d 2 - r 0 su-put end
                    elif c SC_READ < if d 1 - e c y -1 su-operator 0 su-put
                    elif c SC_WRITE < if
                        y c SC_READ - su-width 0 su-access
                        d 1 - SN_READ y su-memory @ 0 as Entry c SC_READ - su-make 0 su-put
                    else
                        c SC_WRITE - 5 < and-if x y su-swapped? end if o y su-tell-swapped end
                        # (`1 x +!`: [addr value] as well)
                        x c SC_WRITE - match [0 | 5] => 8 [1] => 1 [2] => 2 [_] => 4 end let bytes in
                            bytes 1 su-access
                            c SC_WRITE 5 + != if y bytes su-check-fits end
                        end
                        y su-gone su-wrote
                    end
            end
        end
    end
end

# A result that is worked out and thrown away at once.
[*, op:LogOp | id:int] -> [*]
word su-check-drop
    let o id in
        id su-op? not if ret end
        id su-node let n:SuNode in
            # (a division is an error when it is by 0)
            n.code@ is? [SC_DIV | SC_MOD] if ret end
            n.at@ su-pc @ 1 - == and-if su-ops@ n.at@ LogOp.[] su-written-op? o su-written-op? and end if
                su-begin "the result of `" tb-append su-ops@ n.at@ LogOp.[] let p:LogOp in p.a@ p.n@ tb-append end "` is thrown away" tb-append
                o su-tell-at
            end
        end
    end
end

# The locals that are set and never read.
[*] -> [*]
word su-check-locals
    su-nslots @ for i in
        su-slots@ i SuSlot.[] let s:SuSlot in
            s.stored@ s.reads@ 0 <= and s.open@ not and and-if su-fails? not end if
                s.stored@ 1 - su-pc!
                su-op nr-token let t tn in
                    su-begin "'" tb-append t tn 1 - tn 2 > and-if t tn + 2 - u8@ is? ['+' | '-'] end if 1 - end tb-append "' is set here, and nothing reads it" tb-append
                    su-op su-tell-at
                end
            end
        end
    end
end

# What main leaves under its exit code: nothing took it. (A main with an effect is held to that.)
[*] -> [*]
word su-check-left
    su-end @ 1 - let left in
        left 0 > and-if kw-e@ let e:Entry in e.name@ e.name_len@ "main" s= and-if e fx-decl fd-hi @ fd-ho @ and not end end end not if ret end
        # (the op that the lowest one is there since)
        -1 su-n @ for i in su-seen @ i + u8@ and-if su-sdep @ i 8 * + @ 0 <= end if drop i end end
        let at in
            at 0 < if ret end
            at su-pc!
            su-begin "'main' ends with " tb-append left tb-dec left 1 == if " value" else " values" end tb-append
            " under its exit code, and nothing takes " tb-append left 1 == if "it: it is" else "them: the first is" end tb-append " on the stack from here on" tb-append
            su-op su-tell-at
        end
    end
end

# A loop of main's that leaves something each round, and nothing takes it. (A main with an
# effect is held to that, and where one loop takes cells it may be what another left.)
[*, us:UnevenLoops, entry:Entry, ops:LogOp, n:int | left:int] -> [*]
word uneven-main
    let us:UnevenLoops e:Entry ops n left in
        lint-on @ 1024 band and-if e.name@ e.name_len@ "main" s= e mz-own? and end not if ret end
        e fx-decl fd-hi @ fd-ho @ and if ret end
        us.n@ for i in us.loops.addr i UnevenLoop.[] UnevenLoop.net@ 0 <= if ret end end
        us.counted@ us.over.net@ 0 <= left 1 <= or and if ret end
        n for i in ops i LogOp.[] let o:LogOp in o.kind@ 3 == if o.a@ o.n@ "depth" s= if ret end end end end
        us.n@ if us.loops.addr else us.over.addr end let l:UnevenLoop in
            ops l.head@ LogOp.[] l.head@ 0 > if dup LogOp.size - LogOp.kind@ 7 == if LogOp.size - end end let o:LogOp in
                o nr-token let t tn in
                    su-begin
                    "each round of this loop leaves " tb-append l.net@ tb-dec l.net@ 1 == if " value" else " values" end tb-append " on the stack, and nothing takes " tb-append
                    l.net@ 1 == if "it" else "them" end tb-append
                    t tn "foreach" s= if "; `foreach let x in ... end end` names the element, `foreach i in ... end` only its number" tb-append end
                    "suspicious" o tn 1 max lint-at-op
                end
            end
        end
    end
end

# The last op of the loop that the op at i is in (-1: in none).
[* | i:int] -> [* | j:int]
word su-loop-end
    0 let i open in
        su-n @ i 1 + - for k in
            i 1 + k + su-ops@ over LogOp.[] LogOp.kind@ let j kind in
                kind match
                    [7] => 1 open+!
                    [8] => open 0 == if j ret end -1 open+!
                    [4 | 5] => su-tgt @ j 8 * + @ let t in t 0 > t 1 - i <= and if j ret end end
                    [_] =>
                end
            end
        end
        -1
    end
end

# The op is a call of a word of the standard library with this name.
[*, i:int, addr:ptr | n:int] -> [* | bool]
word su-std-call?
    let i a n in
        su-ops@ i LogOp.[] a n kw-named? and-if su-ents @ i 8 * + @ dup if lw-rec Def.file@ own-file? not end end
    end
end

# `N alloc` of a small N that is freed again in the same round of a loop: each pair is two
# system calls and a page made and cleared. (With =all: anywhere.)
[*] -> [*]
word su-check-alloc
    su-n @ 1 - 0 max for k in
        k 1 + let i in
            su-seen @ i + u8@ and-if i "alloc" su-std-call? end and-if su-ops@ k LogOp.[] let o:LogOp in o.kind@ 1 == o.a@ 0 > and o.a@ 65536 <= and end end if
                i su-loop-end dup 0 < if lint-on @ 2048 band if drop su-n @ end end let last in
                    last i - 1 - 0 max for j in
                        i 1 + j + "free" su-std-call? if
                            i su-pc!
                            su-begin
                            "`alloc` and `free` ask the system for a page each time" tb-append
                            last su-n @ != if ", here in each round of a loop" tb-append end
                            ": for a small block `halloc` and `hfree` (`import hma.sl`) take a hundredth of the time" tb-append
                            su-ops@ k LogOp.[] LogOp.a@ 8 == if ", and for one cell a local does: `0 let x in ... &x`" tb-append end
                            su-op su-tell-at
                            break
                        end
                    end
                end
            end
        end
    end
end

# The definition kd-walk was given.
[*] -> [*]
word su-walk
    kw-n @ dup 0 == swap SU_OPS > or if ret end
    lint-on @ 2048 band 0 == if kw-e@ mz-own? not if ret end end
    kw-e@ sw-own? if ret end
    su-names-make
    nwords @ su-classes-n @ > if
        su-classes @ if su-classes @ hfree end
        nwords @ 1023 + -1024 band dup su-classes-n! dup halloc dup su-classes! swap 0 fill-bytes
    end
    kw-ops@ su-ops! kw-n @ su-n! kw-sdep @ su-sdep! kw-seen @ su-seen! kw-tgt @ su-tgt! kw-lh @ su-heads! kw-end @ su-end! kw-ents @ su-ents!
    kw-nin @ 0 max su-nin!
    su-nin @ 60 > if ret end
    fx-sp @ fx-bsp @ let base big in
        su-go
        fx-sp base ! fx-bsp big !
    end
end

[*] -> [*]
word su-go
    0 0 0 0 0 su-ops@ let n i:int slots frames heads o:LogOp in
        su-n @ n! 0 su-tries!
        while i n < do
            o.kind@ 3 == and-if o.n@ 12 > and-if o.a@ 12 "__let_enter_" s= end end if
                1 frames+! o.a@ 12 + o.n@ 12 - kw-number nip nip slots+!
            end
            o "_try_save" kw-named? if 1 su-tries! end
            su-heads @ i + u8@ if 1 heads+! end
            o LogOp.size + o! 1 i+!
        end
        n 3 * 256 + SuNode.size * su-take su-nodes! 0 su-nn! 0 su-news!
        512 su-take su-stk! 512 su-take su-via!
        slots 1 + 8 * su-take su-loc! slots 1 + SuSlot.size * su-take su-slots! 0 su-nslots!
        frames 2 + SuFrame.size * su-take su-frames! 0 su-nframes! 0 su-frame!
        SU_FACTS 1 + SuFact.size * su-take su-facts! 0 su-nfacts!
        n 2 + 8 * su-take su-at! su-at@ n 2 + 8 * 0 fill-bytes
        n 2 + 8 * su-take su-rounds!
        heads 1 + SuLoop.size * su-take su-loops! 0 su-nloops!
        0 su-memory! 0 su-times! 0 su-told! 0 su-block!
        64 for i in su-stk @ i 8 * + su-new ! su-via @ i 8 * + 0 ! end
        1 0 let live pc in
            while pc n < do
                pc su-pc!
                su-seen @ pc + u8@ if
                    su-sdep @ pc 8 * + @ let d in
                        su-at@ pc 8 * + @ as SuState let s:SuState in
                            s if
                                live if pc 1 + su-pc! su-pc @ 1 - su-pc! s d su-cell 0 max 64 min su-nlocals su-meet end
                                s d su-load 1 live!
                            elif live not if
                                # (a match's clause, or what is reached from further on)
                                su-nin @ neg d su-forget su-all-new 0 su-nfacts! 1 live!
                            end
                        end
                        su-heads @ pc + u8@ if pc d su-head end
                        0 su-skip!
                        pc d su-step live!
                    end
                else
                    pc su-check-reached
                    0 live!
                end
                su-skip @ 1 + pc+! 0 su-skip!
            end
            live if su-check-left end
        end
        su-check-locals
        su-check-alloc
    end
end

# The op at pc, which no way comes to, right after one that goes elsewhere.
[* | pc:int] -> [*]
word su-check-reached
    # (the lint `unreachable` tells of it too, and of more)
    lint-want @ if lint-want @ "unreachable" list-index-text 0 >= if drop ret end end
    dup 1 - let pc q in
        # (past the label after a loop that nothing leaves)
        while q 0 > and-if su-seen @ q + u8@ not end and-if su-ops@ q LogOp.[] LogOp.kind@ 6 == end do -1 q+! end
        q 0 < or-if su-seen @ q + u8@ not end if ret end
        su-ops@ q LogOp.[] su-ops@ pc LogOp.[] let b:LogOp o:LogOp in
            b.kind@ is? [5 | 9] not o.kind@ is? [1 | 2 | 3 | 12 | 16] not or if ret end
            b nr-token o nr-token let w wn t tn in
                wn 0 == tn 0 == or if ret end
                w wn is? ["ret" | "break" | "continue" | "again"] not if ret end
                # (the code of a `defer` stands where its scope ends, and a macro's nowhere)
                w t >= or-if o.kind@ 3 == and-if o su-written-op? not end end if ret end
                su-begin "this is never reached: `" tb-append w wn tb-append "` stands right before it" tb-append
                o su-tell-at
            end
        end
    end
end

# A text and its length, which are known when the source has it without an escape.
[*, op:LogOp | d:int] -> [*]
word su-text
    let o:LogOp d in
        o nr-token let a n in
            n 2 < or-if a u8@ '"' != a n '\\' index_of_byte 0 >= or end if d su-new 0 su-put d 1 + su-new 0 su-put
            else d SN_TEXT n 2 - 0 0 as Entry 0 su-make 0 su-put d 1 + n 2 - 0 su-literal 0 su-put end
        end
    end
end

# `a[0]`, where a list is begun right behind a name: that is meant as an element.
[* | op:LogOp] -> [*]
word su-check-index
    let o:LogOp in
        o nr-token let a n in
            n 1 == and-if a u8@ '[' == end and-if o.col@ 1 > end and-if a 1 - u8@ dup is_alnum? swap '_' == or end not if ret end
            su-begin "this `[` begins a new list: an element is `a 0 arr_get`, a growing list's `a 0 da_get`, a byte `a 0 + u8@`" tb-append
            o su-tell-at
        end
    end
end

# The op at hand; whether the one after it is reached from here.
[*, pc:int | d:int] -> [* | live:bool]
word su-step
    let pc d in
        su-ops@ pc LogOp.[] pc 1 + su-n @ >= if su-end @ else su-sdep @ pc 1 + 8 * + @ end let o:LogOp nd in
            o.kind@ is? [1 | 2 | 3 | 12 | 16] not if pc su-block! end
            o.kind@ match
                [1] => d o.a@ 0 su-literal 0 su-put 1
                [2] => o d su-text 1
                [3] =>
                    o d nd su-word
                    su-ents @ pc 8 * + @ dup if Entry.flags@ 0x800000000 band 0 == else drop 1 end
                [4] => d su-branch 1
                [5] => su-tgt @ pc 8 * + @ dup if 1 - d su-jump else drop end 0
                [6] => 1
                [7] =>
                    # (how many rounds it makes, + 1)
                    su-rounds @ pc 8 * + d 1 - su-get dup su-literal? if su-node SuNode.a@ 0 max 1 + else drop 0 end !
                    su-tgt @ pc 8 * + @ dup if nd su-jump else drop end 1
                [8] => 1
                [9] => 0
                [13] => o su-check-index su-nin @ neg d nd max su-forget 1
                [_] => su-nin @ neg d nd max su-forget 1
            end
        end
    end
end
