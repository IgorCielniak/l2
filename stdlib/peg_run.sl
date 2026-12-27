# peg_run - what the parsers of peg.sl run on: the parser's state, the nodes of a
# tree, the text of an error.  `import peg.sl`, it imports this.

import stdlib.sl
import str.sl
import strbuf.sl
import errors.sl

const PEG_MAX_DEPTH 1024       # so many rules inside each other, those that nest
const PEG_MAX_STACK 49152      # and so many bytes of the return stack (it has 65536)
const __PEG_IDS 16              # so many places of an error are told
const __PEG_CLASS 257           # a class's row: a byte each, the end's (0) last

# The parser at work.  (The scanners, in assembly, know the first eight.)
struct Peg
    field p ptr                 # 0: where it is
    field end ptr               # 8
    field tab ptr               # 16: the grammar's classes
    field far ptr               # 24: the last place where something was expected
    field far_n int             # 32: how many sets of names, and these
    field tail ptr              # 40: the end of the last thing matched
    field from ptr              # 48: and its start
    field ids int 16            # 56
    field start ptr
    field sets ptr              # the sets' names, a line each, \t between them
    field depth int
    field rstack ptr            # the return stack where the parse began
    field ctx int               # the program's own value
    field msg str               # an action's error, and where
    field msg_at ptr
    field last ptr              # where the next node's address goes
    field top ptr               # the nodes' block: the free place, its end
    field top_end ptr
    field block ptr             # the block (its first cell: the one before)
end

struct PegNode
    field kind int
    field text str
    field first PegNode*
    field next PegNode*
end

# ---------------------------------------------------------------------------
#  At run time
# ---------------------------------------------------------------------------

#peg_fail [*, addr:ptr, len:int | peg:Peg] -> [*]
# In an action: the parse ends with this error, at the token read last (the
# first one counts).
word peg_fail
    let a n peg:Peg in
        peg.msg@ nip if ret end
        a n str_copy peg.msg! peg.from@ peg.msg_at!
        # (nothing matches any more)
        peg.p@ peg.end!
    end
end

#_peg_note [*, peg:Peg | set:int] -> [*]
# One of the set was expected here.
:asm _peg_note [*, peg:Peg:rdi | set:int:rsi] -> [*] {
    mov rax, [rdi]
    cmp rax, [rdi + 24]
    jb .done
    je .add
    mov [rdi + 24], rax
    mov qword [rdi + 32], 0
.add:
    mov rcx, [rdi + 32]
    cmp rcx, 16
    jae .done
    mov [rdi + 56 + rcx*8], rsi
    inc qword [rdi + 32]
.done:
}
;

#_peg_named [*, peg:Peg, set:int, far:ptr | far_n:int] -> [*]
# A rule with a name of its own did not match where it began: it was expected,
# not what it begins with (far, far_n: as they were before it).
word _peg_named
    let peg:Peg set far n in
        peg.far@ peg.p@ != if ret end
        far peg.p@ == if n else 0 end peg.far_n!
        peg set _peg_note
    end
end

#__peg_rstack [*] -> [* | r:ptr]
:asm __peg_rstack [*] -> [* | r:ptr:rax] { mov rax, r13 } ;

#_peg_deeper [* | peg:Peg] -> [*]
# One rule more inside the others: too many end the parse.
word _peg_deeper
    let peg:Peg in
        peg.depth@ 1 + peg.depth!
        peg.depth@ PEG_MAX_DEPTH > peg.rstack@ __peg_rstack - PEG_MAX_STACK > or if peg __peg_deep end
    end
end

#__peg_deep [* | peg:Peg] -> [*]
word __peg_deep dup Peg.p@ over Peg.from! "nested too deeply" rot peg_fail end

#_peg_new [*, addr:ptr, len:int, tab:ptr | sets:int] -> [* | peg:Peg]
word _peg_new
    Peg.size halloc let a n tab sets peg:Peg in
        peg Peg.size memzero
        a peg.p! a peg.start! a peg.tail! a peg.from! a peg.far! a n + peg.end!
        __peg_rstack peg.rstack! tab peg.tab! tab sets + peg.sets!
        peg
    end
end

#_peg_block [*, peg:Peg | size:int] -> [*]
# A new block for nodes.
word _peg_block
    let peg:Peg size in
        size halloc let b in
            b peg.block@ ! b 8 + size !
            b peg.block! b 16 + peg.top! b size + peg.top_end!
        end
    end
end

#_peg_node [*, peg:Peg, kind:int, addr:ptr | len:int] -> [* | n:PegNode]
# A new node, in no list yet.
word _peg_node
    let peg:Peg kind a len in
        peg.top@ PegNode.size + peg.top_end@ > if peg peg.block@ 8 + @ 2 * 16777216 min _peg_block end
        peg.top@ let n:PegNode in
            n PegNode.size + peg.top!
            kind n.kind! a len n.text! 0 n.first! 0 n.next!
            n
        end
    end
end

#_peg_root [* | peg:Peg] -> [* | root:PegNode]
# The first block, in it the root.
word _peg_root
    let peg:Peg in
        peg 4096 _peg_block
        peg 0 peg.p@ peg.end@ peg.p@ - _peg_node let n:PegNode in
            n PegNode.first.addr peg.last!
            n
        end
    end
end

#_peg_back [*, peg:Peg, p:ptr, last:ptr | top:ptr] -> [*]
# The parser as it was: at p, the nodes made since gone.
word _peg_back
    let peg:Peg p last top in
        p peg.p! last peg.last! last 0 !
        top peg.block@ > top peg.top_end@ <= and if top else peg.block@ 16 + end peg.top!
    end
end

#_peg_wrap [*, peg:Peg, kind:int, addr:ptr, len:int | slot:ptr] -> [* | n:PegNode]
# A node round the one at the slot, in its place; the next goes behind that.
word _peg_wrap
    let peg:Peg kind a len slot in
        peg kind a len _peg_node let n:PegNode in
            slot @ dup n.first! 0 == if n PegNode.first.addr peg.last! end
            slot n ! n
        end
    end
end

#_peg_blocks_free [* | block:ptr] -> [*]
word _peg_blocks_free
    let b in
        while b do b @ b hfree b! end
    end
end

#peg_free [* | root:PegNode] -> [*]
# A tree of NAME.parse freed (0: nothing).
word peg_free
    let root in
        root if
            # (the root is at the start of the first block, which knows the last)
            root 8 - @ _peg_blocks_free
        end
    end
end

#__peg_got [*, sb:ptr | peg:Peg] -> [*]
# ", got 'x'": the word or the character where it went wrong.
word __peg_got
    let sb peg:Peg in
        peg.far@ peg.end@ let a e in
            a e >= if sb ", got the end of the text" strbuf_append drop ret end
            a u8@ '\n' == if sb ", got the end of the line" strbuf_append drop ret end
            a let b in
                while b e < if b u8@ dup is_alnum? swap dup '_' == swap 127 > or or else 0 end do b 1 + b! end
                a b == if b 1 + b! end
                b a - 30 > let cut in
                    cut if a 30 + b! while b u8@ 0xc0 band 0x80 == do b 1 - b! end end
                    sb ", got '" strbuf_append a b a - strbuf_append cut if "..." strbuf_append end "'" strbuf_append drop
                end
            end
        end
    end
end

#__peg_names [*, sb:ptr | peg:Peg] -> [*]
# "a, b or c": the names of the sets noted, each once.
word __peg_names
    128 strbuf_new let sb peg:Peg all in
        # (each name followed by a \t, in the order noted)
        peg.far_n@ for i in
            peg.sets@ let s in
                i peg.ids@[] for while s u8@ '\n' != do s 1 + s! end s 1 + s! end
                while s u8@ '\n' != do
                    s let e in
                        while e u8@ '\t' != do e 1 + e! end
                        e 1 + e!
                        # (there already?)
                        all strbuf_str let have hn in
                            have while dup have hn + < if dup s e s - memeq not else 0 end do
                                while dup u8@ '\t' != do 1 + end 1 +
                            end
                            have hn + == if all s e s - strbuf_append drop end
                        end
                        e s!
                    end
                end
            end
        end
        all strbuf_str let a n in
            a n + let stop in
                a while dup stop < do
                    let s in
                        s while dup u8@ '\t' != do 1 + end let e in
                            s a != if sb e 1 + stop < if ", " else " or " end strbuf_append drop end
                            sb s e s - strbuf_append drop
                            e 1 +
                        end
                    end
                end
                drop
            end
        end
        all strbuf_free
    end
end

#_peg_error [* | peg:Peg] -> [*, err:ptr | len:int]
# What is wrong: "line 2:5: expected ..., got ...".
word _peg_error
    64 strbuf_new let peg:Peg sb in
        peg.msg@ nip if peg.msg_at@ else peg.far@ end peg.start@ 1 1 let at s line col in
            while s at < do
                s u8@ '\n' == if line 1 + line! 1 col! else s u8@ 0xc0 band 0x80 != if col 1 + col! end end
                s 1 + s!
            end
            sb "line " strbuf_append line strbuf_append_int ":" strbuf_append col strbuf_append_int ": " strbuf_append drop
        end
        peg.msg@ let m mn in
            mn if
                sb m mn strbuf_append drop
                m mn str_free
            else
                sb "expected " strbuf_append peg __peg_names
                sb peg __peg_got
            end
        end
        sb strbuf_detach
    end
end

#_peg_parsed [*, peg:Peg | root:PegNode] -> [* | root:PegNode]
# The tree is whole: its first block told of the last, for peg_free.
word _peg_parsed let peg:Peg root in root 8 - peg.block@ ! root end end

#_peg_line [*, lines:ptr | i:int] -> [*, addr:ptr | len:int]
# Line i of the lines.
word _peg_line
    for while dup u8@ '\n' != do 1 + end 1 + end
    dup while dup u8@ '\n' != do 1 + end over -
end

#_peg_show [*, sb:ptr, node:PegNode | names:ptr] -> [* | sb:ptr]
# The tree as text: (sum (number "1") (number "2")); the text of a node with
# children when it is an operator's.
word _peg_show
    let sb n:PegNode names in
        sb "(" strbuf_append names n.kind@ _peg_line strbuf_append drop
        n.first@ let ch:PegNode in
            n.text@ let a len in
                ch if n.kind@ 0 != ch.text@ drop dup a >= swap a len + < and not and else 1 end if
                    sb " \"" strbuf_append a len strbuf_append "\"" strbuf_append drop
                end
            end
            while ch do
                sb " " strbuf_append ch names _peg_show drop
                ch.next@ ch!
            end
        end
        sb ")" strbuf_append
    end
end
