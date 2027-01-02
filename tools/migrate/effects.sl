# The rule effects of l2 migrate (tools/migrate/main.sl): a word's effect in a comment,
#
#   #find [*, addr:ptr, len:int | key:any] -> [* | i:int]  The first place of it.
#
# written as syntax on the line above the word,
#
#   # The first place of it.
#   [*, addr:ptr, len:int | key:int] -> [* | int]
#
# also that in brackets after an :asm word's name.  A cell with no type gets
# the one the compiler finds in the code (l2s --emit-types), or `any`; a word
# without an effect gets one of the types found.  What a comment says of a
# quotation it takes (`cmp [*, a:int | b:int] -> [* | order:int] says ...`) goes into the
# effect: cmp:(ptr ptr -> int).  Effects in the rest of the comments, and in
# Markdown files, get their types where they stand.
#
# It works on lines, not on tokens: L2 code in a string is written anew too.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import smap.sl
import ../shared/effects.sl
import lang/match_name.sl
import fs.sl
import process.sl
import lang/short_circuit.sl
import lang/is.sl

# A cell of an effect: parts of the text it was read from.
struct MeItem
    field mark ptr          # `own` or `tmp` in front (0 0: none)
    field mark_len int
    field name ptr
    field name_len int
    field type ptr
    field type_len int
    field reg ptr           # an :asm word's register
    field reg_len int
    field like int          # the letter that stands for its type (0: none)
end

# An effect read.
struct MeEffect
    field start int         # where it is in the text
    field end int
    field ins List(MeItem)
    field outs List(List(MeItem))   # each way's
    field never bool        # it does not return
    field r_start int       # behind its R: (0: it has none)
    field r_end int
end

global me_types:Map(str ptr)  # "FILE:LINE\tNAME" and "FILE\tNAME" -> the types (a string's record)
global me_a                   # the text looked at, and its length
global me_n
global me_base                # where it starts in the file
global me_file                # the file's real path
global me_file_n
global me_edits               # the edits of the text looked at: offset, length, text,
                              # its length, what it does and its length each
global me_str                 # the text is a string of the program
global me_tok                 # the token the last line looked for was at or before
global me_said                # the word's comment, where it starts and ends
global me_said_end
global me_md                  # 1: the file is Markdown
global me_errno               # 1: an effect of the file names Errno (linux.sl)
global me_part                # 1: the text looked at is a part of the file (a string's)
global me_names:Map(str ptr)  # the types of the standard library's words, by name
global me_whole:Map(str ptr)  # me_types of the whole file, while a part is looked at
global me_dir                 # a directory for parts to compile (a string; 0: none)
global me_dir_n
global me_heads:List(int)     # the comments' effects already used (offsets)

# ---- Small readers

# The byte at i, 0 outside of the text.
[* | i:int] -> [* | c:int]
word me-at let i in i 0 >= i me_n @ < and if me_a @ i + u8@ else 0 end end end

# Past white space, and past the `#` a comment's next line starts with.
[* | i:int] -> [* | i:int]
word me-gap
    let i in
        begin
            i me-at
            let c in
                c is? [' ' | '\t'] if 1 i+!
                elif c '\n' == if
                    i 1 +
                    let k in
                        while k me-at is? [' ' | '\t'] do 1 k+! end
                        k me-at '#' != if i ret end
                        k 1 + i!
                    end
                else i ret end
            end
        again
        i
    end
end

[* | i:int] -> [* | i:int]
word me-line-start let i in while i 0 > i 1 - me-at '\n' != and do -1 i+! end i end end
[* | i:int] -> [* | i:int]
word me-line-end let i in while i me_n @ < i me-at '\n' != and do 1 i+! end i end end

# The text goes on so at i.
[*, i:int, addr:ptr | len:int] -> [* | bool]
word me-text? let i a n in i 0 >= i n + me_n @ <= and and-if me_a @ i + n a n streq end end end

[*, addr:ptr | len:int] -> [* | bool]
word me-register?
    let a n in
        n 2 < n 5 > or if 0 ret end
        a n "xmm" starts_with? a n "ymm" starts_with? or if 1 ret end
        a u8@ 'r' == a 1 + u8@ is? ['8' | '9'] n 2 == and and if 1 ret end
        " rax rbx rcx rdx rsi rdi rbp rsp r10 r11 r12 r13 r14 r15 eax ebx ecx edx esi edi al bl cl dl "
        let la ln in
            n 2 + strbuf_new " " strbuf_append a n strbuf_append " " strbuf_append
            let sb in la ln sb strbuf_str contains? sb strbuf_free end
        end
    end
end

# ---- An old effect read

# The word is in the list, blanks around each.
[*, list:ptr, list_len:int, addr:ptr | len:int] -> [* | bool]
word me-spaced? " " 2swap str_cat " " str_cat contains? end

# An item that is a type alone, as they are above words: one with a capital
# first, `ptr|0`, code in brackets. (`str` and `ptr` alone are names in comments.)
[*, addr:ptr | len:int] -> [* | bool]
word me-type-name?
    let a n in
        n 0 == if 0 ret end
        a u8@ is? ['A'..'Z'] n 1 > and if 1 ret end
        a u8@ '(' == a n "ptr(" starts_with? or if 1 ret end
        a n '|' index_of_byte dup 0 > if n! else drop 0 ret end
        " int float bool str ptr any " a n me-spaced?
    end
end

# `name`, `name:type`, `:type`, `name:type:reg` or `name:reg`, `own` or `tmp`
# before it.
[*, addr:ptr | len:int] -> [* | item:MeItem]
word me-item
    trim MeItem.size alloc
    let a n t:MeItem in
        t MeItem.size 0 memset
        a n "own " starts_with? a n "tmp " starts_with? or if
            a t.mark! 3 t.mark_len!
            a 4 + n 4 - trim n! a!
        end
        # (`text:ptr in sb`)
        a n " in " index_of dup 0 > if n! else drop end
        # (several words that say what it is: no name)
        a n ' ' index_of_byte 0 >= if
            # (`args ...`, `x0 ... xn`: any number)
            # (`n ...` of a return stack: as many as n says)
            a n "..." contains? if
                a n " ..." ends_with? a n ' ' index_of_byte n 4 - == and a n is? ["* ..."] not and if a n 4 - "..." str_cat else "..." end t.name_len! t.name! t ret
            end
            a n ':' index_of_byte 0 < if t ret end
        end
        a n ':' index_of_byte
        let k in
            k 0 < if
                a n me-type-name? if a t.type! n t.type_len! else a t.name! n t.name_len! end
                t ret
            end
            k 0 > if a t.name! k t.name_len! end
            k 1 + a+! n k - 1 - n!
        end
        a n ':' index_of_byte
        let k in
            k 0 >= if
                a k + 1 + t.reg! n k - 1 - t.reg_len!
                k n!
            elif a n me-register? if
                a t.reg! n t.reg_len! 0 n!
            end
        end
        n if a t.type! n t.type_len! end
        t
    end
end

# The items between the brackets that open at i (end -1: they do not close).
[* | i:int] -> [*, items:ptr | end:int]
word me-side
    1 + 8 da_new
    let i items in
        i 1
        let from depth in
            begin
                i me-at
                let c in
                    c 0 == if items -1 ret end
                    c is? ['[' | '('] if 1 depth+! end
                    c is? [']' | ')'] if -1 depth+! end
                    c '\n' == if
                        # (it goes on in the next comment line)
                        i me-gap i == if items -1 ret end
                    end
                    depth 0 == depth 1 == c is? [',' | '|'] and or if
                        me_a @ from + i from - me-plain
                        let a n in
                            n 0 > if a n "*" streq not if items a n me-item da_push items! end end
                        end
                        i 1 + from!
                        depth 0 == if items i 1 + ret end
                    end
                end
                1 i+!
            again
        end
        items -1
    end
end

# An item trimmed; one over two comment lines on one (a new string, not freed).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word me-plain
    2dup '\n' index_of_byte 0 >= -rot
    trim
    let next_line a n in
        # (it begins in the next comment line)
        next_line n 0 > and-if a u8@ '#' == end and if a 1 + n 1 - trim n! a! end
        # (`\|` in a table of Markdown)
        n 0 > and-if a n + 1 - u8@ '\\' == end if a n 1 - trim n! a! end
        a n '\n' index_of_byte 0 < if a n ret end
        a n "#" " " replace split_ws
        let sl in sl " " join sl strlist_free end
    end
end

# An effect read, given back (0: none).
[* | own effect:MeEffect] -> [*]
word me-free
    let e:MeEffect in
        e 0 == if ret end
        e.outs@ foreach as List(any) da_free end
        e.outs@ da_free e.ins@ da_free
        e MeEffect.size free
    end
end

# The old effect whose first bracket is at i (0: there is none).
[* | i:int] -> [* | effect:MeEffect]
word me-read
    let i in
        i me-at '[' != if 0 ret end
        i me-side
        let ins j in
            j 0 < if 0 ret end
            j me-gap j!
            j "->" me-text? not if 0 ret end
            # (`[*]` or `[*, a | b]`: today's own form has the arrow inside)
            j 2 + me-gap j!
            MeEffect.size alloc
            let e:MeEffect in
                e MeEffect.size 0 memset
                i e.start! ins e.ins! 4 da_new e.outs!
                j "(does not return)" me-text? j "never" me-text? or if
                    1 e.never!
                    e.outs@ 1 da_new da_push e.outs!
                    j j "never" me-text? if 5 else 17 end + e.end!
                    e ret
                end
                begin
                    j me-at '[' != if 0 ret end
                    j me-side
                    let outs k in
                        k 0 < if 0 ret end
                        e.outs@ outs da_push e.outs!
                        k e.end!
                        k me-gap
                        let m in
                            m "||" me-text? if
                                m 2 + me-gap j!
                                # (a way with its own inputs: not known here)
                            else
                                m "R:" me-text? if
                                    m 2 + me-gap
                                    let r in
                                        r me-at '?' == if
                                            r e.r_start! r 1 + e.r_end! r 1 + e.end!
                                        elif r me-at '[' == if
                                            r me-read
                                            let re:MeEffect in
                                                re if r e.r_start! re.end@ e.r_end! re.end@ e.end! end
                                            end
                                        end
                                    end
                                end
                                break
                            end
                        end
                    end
                again
                e me-errno
                e
            end
        end
    end
end

# `T || neg_errno:int`, a cell each: T|Errno, one way.
[* | e:MeEffect] -> [*]
word me-errno
    let e:MeEffect in
        e.outs@ da_len 2 < if ret end
        0
        let error in
            e.outs@ da_len for w in
                e.outs@ w da_get let o in
                    o da_len 1 != if ret end
                    o 0 da_get let t:MeItem in
                        t.name@ t.name_len@ "neg_errno" streq t.name@ t.name_len@ "errno" streq or if 1 error!
                        elif t.type_len@ 0 == if ret end
                    end
                end
            end
            error not if ret end
        end
        e.outs@ 0 da_get 0 da_get let t:MeItem in
            t.reg_len@ if ret end
            64 strbuf_new t.type@ t.type_len@ strbuf_append "|Errno" strbuf_append strbuf_detach t.type_len! t.type!
        end
        e 1 da_new e.outs@ 0 da_get da_push MeEffect.outs!
        1 me_errno!
    end
end

# A bracket opens the old form there: `[*` or `[ ...] ->`.
[* | i:int] -> [* | bool]
word me-old?
    let i in
        i me-at '[' == and-if i 1 + me-gap me-at '*' == end
    end
end

# ---- Types

# A type by today's name.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word me-type
    2dup
    match
        ["flag"] => 2drop "bool"
        ["byte"] => 2drop "int"
        # (a word's address, and nobody says what the word does)
        ["WordAddr"] => 2drop "ptr(... -> ...)"
        [_] =>
    end
end

# The type a name says by itself ("": none).
[*, name:ptr | len:int] -> [*, type:ptr | len:int]
word me-by-name
    match
        ["addr" | "ptr" | "buf" | "dst" | "src"] => "ptr"
        ["len" | "n" | "i" | "count" | "idx" | "index" | "row" | "col" | "width" | "height"] => "int"
        ["flag" | "ok"] => "bool"
        [_ name] => name "_len" ends_with? if "int" elif name "_addr" ends_with? if "ptr" else "" end
    end
end

# `path, path_len`: an address and its length.
[* | items:ptr] -> [*]
word me-pairs
    let items in
        items da_len 1 - for i in
            items i da_get items i 1 + da_get
            let t:MeItem l:MeItem in
                l.name_len@ t.name_len@ 4 + == t.type_len@ 0 == and t.name_len@ 0 != and and-if
                    l.name@ l.name_len@ "_len" ends_with? t.name@ l.name@ t.name_len@ memeq and end
                and-if l.type_len@ 0 == or-if l.type@ l.type_len@ "int" streq end end
                if "ptr" t.type_len! t.type! 0 t.like! "int" l.type_len! l.type! end
            end
        end
    end
end

# The line of the text looked at that i is in, from 1.
[* | i:int] -> [* | line:int]
word me-line let i in 1 i for k in me_a @ k + u8@ '\n' == if 1 + end end end end

# What the compiler found of the word: "TAKES\tLEAVES" ("": nothing).
[*, name:ptr, name_len:int | line:int] -> [*, row:ptr | len:int]
word me-row
    let a n line in
        me_types@ 0 == if "" ret end
        128 strbuf_new me_file @ me_file_n @ strbuf_append
        let sb in
            sb strbuf_len
            let k in
                sb ":" strbuf_append line strbuf_append_int "\t" strbuf_append a n strbuf_append strbuf_str
                me_types@ -rot smap_find if sb strbuf_free str@ ret end drop
                sb k strbuf_truncate "\t" strbuf_append a n strbuf_append strbuf_str
                me_types@ -rot smap_find if sb strbuf_free str@ ret end drop
            end
            sb strbuf_free ""
        end
    end
end

# The items' types where they have none, from the types found (words, a
# strlist, from w on); 0 when they are not as many cells.
[*, items:ptr, words:ptr | w:int] -> [* | ok:bool]
word me-cells
    let items words w in
        items da_len for i in
            items i da_get
            let t:MeItem in
                w words strlist_len >= if 0 ret end
                words w strlist_get
                let a n in
                    t.type_len@ if
                        1 w+!
                        while w words strlist_len < and-if words w strlist_get "+" streq end do 1 w+! end
                    else
                        a n
                        match
                            ["str"] => "ptr" t.type_len! t.type!
                            ["+"] => "int" t.type_len! t.type!
                            [_] =>
                                a u8@ '=' == if a 1 + n 1 - parse_int drop 1 + t.like!
                                elif a u8@ '?' == not if
                                    # (a flag is found to be a number)
                                    t.name@ t.name_len@ match ["flag" | "ok"] => a n "int" streq [_] => 0 end
                                    if "bool" else a n me-type end t.type_len! t.type!
                                end
                        end
                        1 w+!
                    end
                end
            end
        end
        w words strlist_len ==
    end
end

# As many cells as types found (an item with a type may be of several).
[*, items:ptr | words:ptr] -> [* | bool]
word me-fits?
    let items words in
        0
        let w in
            items da_len for i in
                w words strlist_len >= if 0 ret end
                items i da_get MeItem.type_len@
                1 w+!
                if while w words strlist_len < and-if words w strlist_get "+" streq end do 1 w+! end end
            end
            w words strlist_len ==
        end
    end
end

[*, a:MeItem | b:MeItem] -> [* | bool]
word me-same-name?
    let a:MeItem b:MeItem in
        a.name_len@ and-if a.name@ a.name_len@ b.name@ b.name_len@ streq end
    end
end

# `...` or `n...`.
[* | t:MeItem] -> [* | bool]
word me-many? let t:MeItem in t.name@ t.name_len@ "..." ends_with? end end

# The first letter that is no item's name or type.
[* | items:ptr] -> [* | letter:int]
word me-free-letter
    'a'
    let items letter in
        begin
            0
            items da_len for i in
                items i da_get
                let t:MeItem in
                    t.like@ letter == t.name_len@ 1 == and-if t.name@ u8@ letter == end or or
                end
            end
            not if letter ret end
            1 letter+!
        again
        letter
    end
end

# The outputs that are an input again: of its type, or of a letter when that
# is not known.
[* | e:MeEffect] -> [*]
word me-letters
    let e:MeEffect in
        e.ins@ me-pairs
        e.outs@ da_len for w in e.outs@ w da_get me-pairs end
        e.outs@ da_len for w in
            e.outs@ w da_get
            let outs in
                outs da_len for i in
                    outs i da_get
                    let o:MeItem in
                        o.type_len@ 0 == o me-many? not and if
                            -1
                            let from in
                                o.like@ if o.like@ 1 - from!
                                else
                                    e.ins@ da_len for j in e.ins@ j da_get o me-same-name? if j from! end end
                                end
                                from 0 >= from e.ins@ da_len < and if
                                    e.ins@ from da_get
                                    let t:MeItem in
                                        t.type_len@ if
                                            t.type@ o.type! t.type_len@ o.type_len! 0 o.like!
                                        else
                                            # (`n` and `addr` say what they are)
                                            t.like@ if "" else t.name@ t.name_len@ me-by-name end
                                            dup if t.type_len! t.type! t.type@ o.type! t.type_len@ o.type_len! 0 o.like! continue end 2drop
                                            t.like@ 0 == if
                                                # (its own name when that is one letter)
                                                t.name_len@ 1 == and-if t.name@ u8@ is? ['a'..'w'] end if
                                                    t.name@ u8@ t.like!
                                                else e.ins@ me-free-letter t.like! end
                                            end
                                            t.like@ o.like!
                                        end
                                    end
                                else 0 o.like! end
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---- The new form written

# The word's comment has the name as a word (its own effect is not looked at).
[*, name:ptr | len:int] -> [* | bool]
word me-said?
    let a n in
        me_said @
        let i in
            while i me_said_end @ < do
                i a n me-text? if
                    i 1 - me-at me-letter? i n + me-at me-letter? or i n + me-at '\'' == or not if 1 ret end
                end
                1 i+!
            end
        end
        0
    end
end

[* | c:int] -> [* | bool]
word me-letter? dup is_alnum? swap '_' == or end

# A name that says nothing: x, x1, x2'.
[*, name:ptr | len:int] -> [* | bool]
word me-plain-name?
    let a n in
        n 0 == if 1 ret end
        # (`-x`, `0`)
        a u8@ me-letter? not a u8@ is_digit? or if 1 ret end
        # (`x*x`, `fib(n)`)
        n for i in a i + u8@ dup me-letter? over '-' == or over '?' == or over '!' == or swap '\'' == or not if 1 ret end end
        a u8@ 'x' != a n me-said? or if 0 ret end
        n for i in i if a i + u8@ dup is_digit? swap '\'' == or not if 0 ret end end end
        1
    end
end

global me-short                 # code in an effect is written: only types

[*, sb:ptr | t:MeItem] -> [* | sb:ptr]
word me-put-item
    let sb t:MeItem in
        t me-many? if
            me-short @ t.name_len@ 3 == or if sb "..." strbuf_append ret end
            sb t.name@ t.name_len@ 3 - strbuf_append " ..." strbuf_append ret
        end
        t.mark_len@ if sb t.mark@ t.mark_len@ strbuf_append " " strbuf_append drop end
        0 0
        let ty tn in
            t.type_len@ if t.type@ t.type_len@ me-type tn! ty!
            elif t.like@ 0 == if
                t.name@ t.name_len@ me-by-name tn! ty!
                tn 0 == if "any" tn! ty! end
            end
            t.name@ t.name_len@ me-plain-name?
            t.name@ t.name_len@ ty tn streq or
            tn 0 == t.name_len@ 1 == and or
            t.name@ t.name_len@ "flag" streq ty tn "bool" streq and or
            not if
                # (a name with a prime is the one it comes from, later)
                sb t.name@ t.name_len@
                while dup 0 > and-if 2dup 1 - + u8@ '\'' == end do 1 - end
                strbuf_append ":" strbuf_append drop
            end
            tn if sb ty tn strbuf_append drop else sb t.like@ strbuf_append_char drop end
        end
        t.reg_len@ if sb ":" strbuf_append t.reg@ t.reg_len@ strbuf_append drop end
        sb
    end
end

# `T T`, a side of code.
[*, sb:ptr | items:ptr] -> [* | sb:ptr]
word me-put-code-side
    let sb items in
        items da_len for i in
            i if sb " " strbuf_append drop end
            sb items i da_get me-put-item drop
        end
        sb
    end
end

# `(T T -> T)`, the effect of code; short: without the names, as in an effect.
[*, sb:ptr, e:MeEffect | short:bool] -> [* | sb:ptr]
word me-put-code
    let sb e:MeEffect short in
        short me-short!
        sb "(" strbuf_append e.ins@ me-put-code-side " ->" strbuf_append drop
        e.outs@ da_len for w in
            w if sb " ||" strbuf_append drop end
            sb " " strbuf_append e.outs@ w da_get me-put-code-side drop
        end
        0 me-short!
        sb ")" strbuf_append
    end
end

# `[*, T, T | T]`.
[*, sb:ptr | items:ptr] -> [* | sb:ptr]
word me-put-side
    let sb items in
        sb "[*" strbuf_append drop
        items da_len for i in
            sb i 1 + items da_len == items i da_get me-many? not and if " | " else ", " end strbuf_append
            items i da_get me-put-item drop
        end
        sb "]" strbuf_append
    end
end

[*, sb:ptr | e:MeEffect] -> [* | sb:ptr]
word me-put
    let sb e:MeEffect in
        sb e.ins@ me-put-side " -> " strbuf_append drop
        e.outs@ da_len for w in
            w if sb " || " strbuf_append drop end
            sb e.outs@ w da_get me-put-side drop
        end
        e.r_end@ if
            sb "  R: " strbuf_append drop
            e.r_start@ me-at '?' == if sb "?" strbuf_append drop
            else e.r_start@ me-read dup me-letters sb swap me-put drop end
        end
        sb
    end
end

# ---- The comments

# The line there is a comment.
[* | ls:int] -> [* | bool]
word me-comment-line?
    let i in
        while i me-at is? [' ' | '\t'] do 1 i+! end
        i me-at '#' ==
    end
end

# `law ` or `trusted-law ` is before i (`#law [*] -> [*]` is about a word).
[* | i:int] -> [* | bool]
word me-law?
    let i in
        i 4 - "law " me-text? and-if i i 12 - "trusted-" me-text? if 13 else 5 end - me-at let c in c '#' != c '_' != and end end
    end
end

# The bracket there opens the cells of a checkpoint (`#: [*, a | n]`) or what a
# law takes (`law [* | s:str] ...`).
[* | i:int] -> [* | bool]
word me-list?
    let i in i 3 - "#: " me-text? i 3 - "@: " me-text? or i me-law? or end
end

# Where the effect at i starts with the `#NAME` before it, when a string of code
# ends after it: the word comes in the next string. (Else i.)
[*, i:int | effect:MeEffect] -> [* | start:int]
word me-head
    let i e:MeEffect in
        i me-line-start
        let s in
            me_str @ e.end@ me_n @ >= and s me-at '#' == and s 1 + me-at ' ' > and not if i ret end
            s
            let k in
                while k me-at ' ' > do 1 k+! end
                k me-blanks i == if s else i end
            end
        end
    end
end

# Of an item: 0 it is none of today's form, 1 it may be, 2 it surely is (`int`,
# `ptr|0`, `p:ptr:rdi`, code in brackets, the `$1` of a text that code fills in).
[*, addr:ptr | len:int] -> [* | is:int]
word me-new-item
    let a n in
        a n "..." ends_with? a n "?" streq or a n "own" streq or a n "tmp" streq or if 1 ret end
        a n '(' index_of_byte 0 >= a n '$' index_of_byte 0 >= or if 2 ret end
        a n '|' index_of_byte dup 0 > if n! 2 else drop 1 end
        a n ':' index_of_byte
        let sure k in
            k 0 == k 1 + n == or if 0 ret end
            k 0 > if
                a k + 1 + n k - 1 - n! a!
                a n me-register? if 1 ret end
                a n ':' index_of_byte dup 0 > if n! 2 sure! else drop end
            elif " int float bool str ptr any " a n me-spaced? if 2 ret end
            " int float bool str ptr any " a n me-spaced? n 1 == a u8@ 'a' >= and or a u8@ 'A' >= a u8@ 'Z' <= and or if sure else 0 end
        end
    end
end

# The effect there, in no comment, is written in today's form.
[*, from:int | to:int] -> [* | bool]
word me-new?
    let i to in
        i me-line-start me-blanks me-at '#' == if 0 ret end
        0
        let sure in
            while i to < do
                i me-at
                let c in
                    c is? [' ' | '\n'] "[]*,|" c index_of_byte 0 >= or if 1 i+!
                    elif i "->" me-text? i "R:" me-text? or if 2 i+!
                    else
                        i 0
                        let from depth in
                            while i to < and-if i me-at dup is? [' ' | ','] swap ']' == or depth 0 == and not end do
                                i me-at dup '(' == if 1 depth+! end ')' == if -1 depth+! end
                                1 i+!
                            end
                            me_a @ from + i from - me-new-item
                            let is in is 0 == if 0 ret end is 2 == if 1 sure! end end
                        end
                    end
                end
            end
            sure
        end
    end
end

# The word in front of an effect in a text: "`da_push` (`[*, arr | x] -> ...",
# "`parse_int` is `[*, ...".
[* | i:int] -> [*, name:ptr | len:int]
word me-before
    let i in
        2 for
            while i 0 > and-if " `(|#:" i 1 - me-at index_of_byte 0 >= end do -1 i+! end
            i 3 - " is" me-text? if -3 i+! end
        end
        i
        let end_ in
            while i 0 > and-if i 1 - me-at dup ' ' > swap "`(" rot index_of_byte 0 < and end do -1 i+! end
            me_a @ i + end_ i -
        end
    end
end

# The old effects between the offsets that were not taken by a word put in
# today's form.
[*, from:int | to:int] -> [*]
word me-prose
    let i to in
        while i to < do
            i me-old? and-if i me-list? end if i me-side swap da_free dup 0 < if drop i 1 + end i!
            elif i me-old? if
                i me-read
                let e:MeEffect in
                    e if
                        me_heads@ i da_find 0 < i e.end@ me-new? not and if
                            me_names@ if
                                me_names@ i me-before smap_find if str@ let ra rn in e ra rn me-types-in end else drop end
                            end
                            e me-letters
                            64 strbuf_new e me-put
                            me_md @ if i me-line-start me-blanks me-at '|' == if me-barred end end
                            i e me-head
                            let sb from in
                                from e.end@ from - sb strbuf_str "an effect in a comment's text" me-edit
                                sb strbuf_free
                            end
                        end
                        e.end@ i!
                    else 1 i+! end
                    e me-free
                end
            else 1 i+! end
        end
    end
end

# The text for a table of Markdown: each `|` after a backslash.
[* | sb:ptr] -> [* | sb:ptr]
word me-barred
    dup strbuf_str "|" "\\|" replace
    let sb a n in
        sb strbuf_reset a n strbuf_append
        a n str_free
    end
end

# An edit at an offset of the text looked at.
[*, from:int, len:int, text:ptr, text_len:int, what:ptr | what_len:int] -> [*]
word me-edit
    let i n ta tn wa wn in
        ta tn str_copy
        let ca cn in
            me_edits @ i da_push n da_push ca da_push cn da_push wa da_push wn da_push me_edits!
        end
    end
end

# The line starts inside of a string literal of the file (the lines asked for
# in their order).
[* | ls:int] -> [* | bool]
word me-in-string?
    me_base @ +
    let at in
        me_md @ if 0 ret end
        while me_tok @ 1 + ntoks < and-if me_tok @ 1 + tok-off at < end do 1 me_tok+! end
        ntoks 0 == if 0 ret end
        me_tok @ tok-off at < me_tok @ tok-off me_tok @ tok-len + at > and me_part @ not and
    end
end

# ---- The words

# A word that stands before `word` or on a line above it.
[*, addr:ptr | len:int] -> [* | bool]
word me-modifier?
    match
        ["inline" | "immediate" | "compile-only" | "runtime" | "runtime-only" | "compile-time" | "preserve" |
         "noreturn" | "pure" | "priority" | "private" | "hot" | "cold" | "noinline" | "test-only"] => 1
        [_] => 0
    end
end

# The run of bytes that are not white space at i.
[* | i:int] -> [*, addr:ptr | len:int]
word me-token
    let i in
        me_a @ i +
        i
        let j in
            while j me-at dup ' ' > do drop 1 j+! end drop
            j i -
        end
    end
end

[* | i:int] -> [* | i:int]
word me-blanks let i in while i me-at is? [' ' | '\t'] do 1 i+! end i end end

# The definition the line starts: where its name is, and 1 a word, 2 an :asm
# word, 3 a hook, 0 for none.
[* | ls:int] -> [*, at:int, name:ptr, len:int | what:int]
word me-definition
    me-blanks
    let i in
        begin
            i me-token
            let a n in
                n 0 == if 0 0 0 0 ret end
                a n me-modifier? not if
                    a n
                    match ["word"] => 1 [":asm"] => 2 ["hook"] => 3 [_] => 0 end
                    let what in
                        what 0 == if 0 0 0 0 ret end
                        i n + me-blanks i!
                        i i me-token what ret
                    end
                end
                i n + me-blanks i!
                # (`priority N`)
                a n "priority" streq if i me-token nip i + me-blanks i! end
            end
        again
    end
end

# The line has modifiers only.
[* | ls:int] -> [* | bool]
word me-modifier-line?
    me-blanks 0
    let i any in
        begin
            i me-token
            let a n in
                n 0 == if any i me-at is? ['\n' | 0] and ret end
                a n me-modifier? not a n "private" streq or if 0 ret end
                1 any!
                i n + me-blanks i!
                a n "priority" streq if i me-token nip i + me-blanks i! end
            end
        again
    end
end

# The comment lines between the offsets: the last that starts with the name
# and an old effect (0 0: none).
[*, from:int, to:int, name:ptr | len:int] -> [*, line:int | effect:MeEffect]
word me-header
    let from to na nn in
        0 0
        let line found in
            from
            let ls in
                while ls to < do
                    ls me-blanks
                    let i in
                        i me-at '#' == if
                            i 1 + me-blanks i!
                            i me-token
                            let a n in
                                a n na nn streq if
                                    i n + me-gap
                                    let j in
                                        j me-old? if j me-read dup if j 1 + found! ls line! end me-free end
                                    end
                                end
                            end
                        end
                    end
                    ls me-line-end 1 + ls!
                end
            end
            line found dup if 1 - me-read end
        end
    end
end

# Where the comment lines right above the line at `at` start.
[* | at:int] -> [* | from:int]
word me-block
    let at in
        while at 0 > and-if at 1 - me-line-start me-comment-line? end do at 1 - me-line-start at! end
        at
    end
end

# A comment line that is an old effect and nothing else.
[*, from:int | to:int] -> [*, line:int | effect:MeEffect]
word me-nameless
    let from to in
        while from to < do
            from me-blanks
            let i in
                i me-at '#' == if
                    i 1 + me-blanks i!
                    i me-old? if
                        i me-read
                        let e:MeEffect in
                            e if e.end@ me-blanks me-at is? ['\n' | 0] if from e ret end end
                            e me-free
                        end
                    end
                end
            end
            from me-line-end 1 + from!
        end
        0 0
    end
end

# What the comment between the offsets says of the code the word takes: into
# the types of its inputs, out of the comment.
[*, e:MeEffect, from:int | to:int] -> [*]
word me-code
    let e:MeEffect from to in
        e.ins@ da_len for k in
            e.ins@ k da_get
            let t:MeItem in
                t.name_len@ 0 != and-if
                    t.type@ t.type_len@
                    match ["" | "Quot" | "WordAddr" | "ptr" | "any"] => 1 [_] => 0 end
                end
                if
                    from
                    let i in
                        while i to < do
                            i t.name@ t.name_len@ me-text? i 1 - me-at dup ' ' == swap is? ['#' | '('] or and if
                                i t.name_len@ + me-gap
                                let j in
                                    j i t.name_len@ + > and-if j me-old? end if
                                        j me-read
                                        let code:MeEffect in
                                            code and-if me_heads@ j da_find 0 < end if
                                                code me-letters
                                                64 strbuf_new
                                                t.type@ t.type_len@ match ["WordAddr" | "ptr"] => 1 [_] => 0 end if "ptr" strbuf_append end
                                                code 1 me-put-code strbuf_detach t.type_len! t.type!
                                                me_heads@ j da_push me_heads!
                                                i t.name_len@ + code.end@ over - "" "the effect of code a word takes" me-edit
                                                code me-free
                                                break
                                            end
                                            code me-free
                                        end
                                    end
                                end
                            end
                            1 i+!
                        end
                    end
                end
            end
        end
    end
end

# The effect's comment line taken away, what else it says left.
[*, e:MeEffect | line:int] -> [*]
word me-rest
    let e:MeEffect line in
        e.end@
        let i in
            while i me-at dup ' ' == swap dup ':' == swap is? ['.' | ','] or or do 1 i+! end
            i me-at is? ['\n' | 0] if
                line i 1 + me_n @ min line - "" "an effect written above its word" me-edit
            else
                line me-blanks
                let h in h i h - "# " "an effect written above its word" me-edit end
            end
        end
    end
end

# The types found put into the effect, where it says none.
[*, e:MeEffect, row:ptr | len:int] -> [*]
word me-types-in
    let e:MeEffect ra rn in
        ra rn '\t' index_of_byte
        let k in
            k 0 < if ret end
            ra k split_ws ra k + 1 + rn k - 1 - split_ws
            let ins outs in
                e.ins@ ins me-fits? if e.ins@ ins 0 me-cells drop end
                e.outs@ da_len 1 == if e.outs@ 0 da_get outs me-fits? if e.outs@ 0 da_get outs 0 me-cells drop end end
            end
        end
    end
end

# An effect of the types found alone (0: they are not known).
[*, row:ptr | len:int] -> [* | e:MeEffect]
word me-row-effect
    let ra rn in
        ra rn '\t' index_of_byte
        let k in
            k 0 < if 0 ret end
            ra k trim "?" streq ra k + 1 + rn k - 1 - trim "?" streq and ra u8@ '?' == and if 0 ret end
            MeEffect.size alloc
            let e:MeEffect in
                e MeEffect.size 0 memset
                ra k split_ws me-row-side e.ins!
                4 da_new ra k + 1 + rn k - 1 - split_ws me-row-side da_push e.outs!
                e
            end
        end
    end
end

[* | types:ptr] -> [* | items:ptr]
word me-row-side
    8 da_new
    let words items in
        words strlist_len for i in
            words i strlist_get
            let a n in
                a n "+" streq not if
                    MeItem.size alloc
                    let t:MeItem in
                        t MeItem.size 0 memset
                        a u8@ '=' == if a 1 + n 1 - parse_int drop 1 + t.like!
                        elif a u8@ '?' != if a n t.type_len! t.type! end
                        items t da_push items!
                    end
                end
            end
        end
        items
    end
end

[* | c:int] -> [* | bool]
word me-name-char? let c in c is_alnum? c '_' == or end end

# The names the body (from i on) gives its inputs first, `let s:str n:int in`,
# and the types it says where the compiler found none or a plain one.
[*, e:MeEffect | i:int] -> [*]
word me-let-names
    # (the lines of a comment gone past)
    begin
        while dup me-at is? [' ' | '\t' | '\n'] do 1 + end
        dup me-at '#' != if break end
        me-line-end
    again
    let e:MeEffect i in
        i 4 + me_n @ >= if ret end
        me_a @ i + 4 "let " streq not if ret end
        me_a @ i + 4 + me_n @ i 4 + - 200 min split_ws
        let words in
            0
            while dup words strlist_len < and-if words over strlist_get "in" streq not end do 1 + end
            let n in
                n words strlist_len == if ret end
                e.ins@ da_len 1 - 8 da_new
                let at up in
                    # (the last name is the top of the stack)
                    n for j in
                        words n 1 - j - strlist_get 2dup ':' index_of_byte
                        let w:str c in
                            w.ptr c 0 < if w.len else c end
                            c 0 < if "" else w.ptr c + 1 + w.len c - 1 - end
                            let name:str type:str in
                                1 name.len for k in name.ptr k + u8@ me-name-char? and end
                                1 type.len for k in type.ptr k + u8@ me-name-char? and end
                                and not at 0 < or if break end
                                e.ins@ at da_get
                                let t:MeItem in
                                    type "str" streq if
                                        t.type@ t.type_len@ "str" streq not if
                                            # (an address and its length)
                                            at 0 > t.type@ t.type_len@ "int" streq and if e.ins@ at 1 - da_get else 0 end
                                            let a:MeItem in
                                                a and-if a.type@ a.type_len@ "ptr" streq end not if break end
                                                a t!
                                            end
                                            -1 at+!
                                            type t.type_len! t.type!
                                        end
                                    elif t.type@ t.type_len@ "str" streq if break
                                    elif type.len t.type_len@ 0 == t.type@ t.type_len@ "int" streq or t.type@ t.type_len@ "ptr" streq or and if
                                        type t.type_len! t.type! 0 t.like!
                                    end
                                    # (one that ends in `_` stands beside a word of its name)
                                    name.len while dup 1 > and-if name.ptr over + 1 - u8@ '_' == end do 1 - end
                                    let len in name "_" streq not if name.ptr t.name! len t.name_len! end end
                                    up t da_push up!
                                    -1 at+!
                                end
                            end
                        end
                    end
                    # (what is below them stays; of two cells made one the length is gone)
                    8 da_new
                    let ins in
                        at 1 + for j in ins e.ins@ j da_get da_push ins! end
                        up da_len for j in ins up up da_len 1 - j - da_get da_push ins! end
                        ins e.ins!
                    end
                end
            end
        end
    end
end

# The effect in brackets after an :asm word's name (from i on), with the
# types the comment above it has and it does not (0: there is none).
[*, i:int | above:MeEffect] -> [*, e:MeEffect | end:int]
word me-inline
    let i up:MeEffect in
        i me-gap i!
        i me-old? not if up 0 ret end
        i me-read
        let e:MeEffect in
            e 0 == if up 0 ret end
            up if
                up.ins@ da_len e.ins@ da_len == up.outs@ da_len 1 == and if
                    e.ins@ up.ins@ me-fill
                    up.outs@ 0 da_get da_len e.outs@ 0 da_get da_len == if e.outs@ 0 da_get up.outs@ 0 da_get me-fill end
                end
                # (`fd:rax` here, and the comment says it may be an errno)
                up.outs@ da_len 1 == and-if up.outs@ 0 da_get da_len 1 == e.outs@ 0 da_get da_len 1 == and end if
                    up.outs@ 0 da_get 0 da_get e.outs@ 0 da_get 0 da_get let f:MeItem t:MeItem in
                        f.type@ f.type_len@ "|Errno" ends_with? if f.type@ t.type! f.type_len@ t.type_len! end
                    end
                end
                e.r_start@ 0 == if up.r_start@ e.r_start! up.r_end@ e.r_end! end
            end
            e e.end@
        end
    end
end

# The types and marks of the items `from` in those of `to` that have none.
[*, to:ptr | from:ptr] -> [*]
word me-fill
    let to from in
        to da_len for i in
            to i da_get from i da_get
            let t:MeItem f:MeItem in
                t.type_len@ 0 == if f.type@ t.type! f.type_len@ t.type_len! end
                t.mark_len@ 0 == if f.mark@ t.mark! f.mark_len@ t.mark_len! end
            end
        end
    end
end

# The line, when it starts a definition.
[* | ls:int] -> [*]
word me-word
    dup me-definition
    let ls at0 na nn what in
        what 0 == nn 0 == or if ret end
        na me_a @ -
        let at in
            # (the lines of modifiers above it are its own)
            ls
            let top in
                while top 0 > and-if top 1 - me-line-start me-modifier-line? end do top 1 - me-line-start top! end
                top me-block
                let from in
                    from top na nn me-header
                    let line e:MeEffect in
                        e 0 == if
                            # (above something that stands before the word)
                            from 4000 - 0 max me-line-start from na nn me-header
                            dup if me_heads@ over MeEffect.start@ da_find 0 >= if 2drop 0 0 end end
                            e! line!
                        end
                        e 0 == if from top me-nameless e! line! end
                        # (on the word's own line)
                        e if e.end@ else from end me_said! top me_said_end!
                        0
                        let beside in
                            e 0 == if
                                at nn +
                                let i in
                                    i me-line-end
                                    let le in
                                        while i le < i me-at '#' != and do 1 i+! end
                                        i me-at '#' == if
                                            i 1 + me-blanks
                                            let j in
                                                j na nn me-text? if j nn + me-blanks j! end
                                                j me-old? if j me-read e! i beside! end
                                            end
                                        end
                                    end
                                end
                            end
                            0
                            let header_end in
                                what is? [2 | 3] if
                                    e at nn + e me-inline header_end! e!
                                    let was:MeEffect in
                                        was if me_heads@ was.start@ da_push me_heads! end
                                        header_end if
                                            me_heads@ e.start@ da_push me_heads!
                                            at nn + header_end over - "" "its effect written above the word" me-edit
                                        end
                                        was if beside if beside me-beside else was line me-rest end end
                                    end
                                elif e if
                                    me_heads@ e.start@ da_push me_heads!
                                    beside if beside me-beside else e line me-rest end
                                end
                            end
                            na nn ls me-line me-row
                            let ra rn in
                                e if
                                    rn if e ra rn me-types-in end
                                    from top 2dup < if e -rot me-code else 2drop end
                                elif rn na nn "main" streq not and what 3 != and o_written @ not and me_a @ me_n @ ls _ll_effect_above nip nip not and if
                                    ra rn me-row-effect e!
                                    e if what 2 != if e at nn + me-let-names end end
                                end
                            end
                            e if
                                e me-letters
                                128 strbuf_new me_a @ ls + ls me-blanks ls - strbuf_append e me-put "\n" strbuf_append
                                let sb in
                                    top 0 sb strbuf_str "an effect written above its word" me-edit
                                    sb strbuf_free
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The comment at i, on a word's line, taken away up to its effect's end.
[* | i:int] -> [*]
word me-beside
    let i in
        i me-line-end
        let le in
            while i 0 > i 1 - me-at is? [' ' | '\t'] and do -1 i+! end
            i le i - "" "an effect written above its word" me-edit
        end
    end
end

# The text's lines gone through: the words, then the comments that are left.
[*] -> [*]
word me-lines
    0 me_tok!
    0
    let ls in
        while ls me_n @ < do
            ls me-in-string? not if ls me-word end
            ls me-line-end 1 + ls!
        end
    end
end

# A line with a struct's field that holds code, `field cells Quot*  # [* | a:any] -> [* | b:any]: says ...`: the effect goes into its type, `field cells (a -> b)  # says ...`.
[*, ls:int | le:int] -> [* | done:bool]
word me-field
    let ls le in
        me_a @ ls + le ls -
        let a n in
            a n '#' index_of_byte
            let k in
                k 0 < if 0 ret end
                ls k + 1 + me-blanks me-old? not if 0 ret end
                a k trim
                let b bn in
                    # (the field's type is the last word before the comment)
                    b bn "Quot*" ends_with? if 5 0 elif b bn "Quot" ends_with? if 4 0 elif b bn "WordAddr" ends_with? if 8 1 else 0 ret end
                    let w address in
                        b bn w - trim " " last_index_of 0 < if 0 ret end
                        ls k + 1 + me-blanks me-read
                        let e:MeEffect in
                            e 0 == if 0 ret end
                            e.outs@ da_len 1 > if 0 ret end
                            e me-letters
                            128 strbuf_new address if "ptr" strbuf_append end e 0 me-put-code
                            let ty in
                                b bn + w - me_a @ - w ty strbuf_str "the effect of a field's code in its type" me-edit
                                ty strbuf_free
                            end
                            # (what is left of the comment)
                            e.end@
                            let i in
                                while i me-at dup ':' == swap is? [',' | ' '] or do 1 i+! end
                                i le >= if b bn + me_a @ - le over - "" "an effect in a comment's text" me-edit
                                else ls k + 1 + me-blanks i over - "" "an effect in a comment's text" me-edit end
                            end
                            1
                        end
                    end
                end
            end
        end
    end
end

# The effects left in the comments.
[*] -> [*]
word me-comments
    0 me_tok!
    0
    let ls in
        while ls me_n @ < do
            ls me-in-string? not if
                ls me-line-end
                let le in
                    ls me-comment-line? ls "law [" me-text? or ls "trusted-law [" me-text? or if ls le me-prose
                    elif ls le me-field if
                    else
                        me_a @ ls + le ls - "#: [*" index_of
                        # (none in a string that starts on the line)
                        let k in k 0 >= if ls k + me-in-string? not if ls k + le me-prose end end end
                    end
                end
            end
            ls me-line-end 1 + ls!
        end
    end
end

# ---- The rule

# "[*, ptr | int] -> [* | int]" as "ptr int\tint", "?" as "?\t?".
[*, effect:ptr | len:int] -> [*, row:ptr | len:int]
word me-row-of
    2dup "?" streq if 2drop "?\t?" ret end
    "] -> [*" "\t" replace "[*" "" replace "]" "" replace ", " " " replace " | " " " replace
end

# A line of --emit-types into me_types.
[*, line:ptr | len:int] -> [*]
word me-take-row
    let a n in
        a n '\t' index_of_byte
        let k in
            k 0 < if ret end
            a k + 1 + n k - 1 - '\t' index_of_byte
            let m in
                m 0 < if ret end
                a k + 1 + m + 1 +
                let ta in
                    ta n ta a - - str_copy
                    me-row-of
                    # (a private type of the word's own file, FILE.sl:NAME: its name alone)
                    a k ':' last_index_of_byte let c in
                        c 0 > if a c path_base ":" str_cat "" replace end
                    end
                    let ra rn in
                        16 alloc
                        let r in
                            r ra rn str!
                            a k m + 1 + r me-merge
                            # (the library's words by their names, for what is said of them elsewhere)
                            a k "/stdlib/" contains? if
                                me_types@ me_names@ dup 0 == if drop 1024 smap_new end me_types!
                                a k + 1 + m r me-merge
                                me_types@ me_names! me_types!
                            end
                            # (without its line: when there is only one)
                            a k ':' last_index_of_byte
                            let c in
                                c 0 > if
                                    a c str_copy a k + m 1 + str_cat
                                    let na nn in na nn r me-merge na nn str_free end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# How many cells of a row are not known.
[*, addr:ptr | len:int] -> [* | n:int]
word me-known
    let a n in
        0
        n for i in a i + u8@ '?' == if 1 + end end
    end
end

# The type of a cell two programs found, a and b: the one that is known; when
# both are and they are not the same, the plain one (int or ptr), else any.
[*, a:ptr, an:int, b:ptr | bn:int] -> [*, type:ptr | len:int]
word me-one
    let a an b bn in
        a an b bn streq if a an ret end
        a an "any" streq b bn "any" streq or if "any" ret end
        a u8@ '?' == if b bn ret end
        b u8@ '?' == if a an ret end
        a an is? ["ptr" | "int"] b bn is? ["ptr" | "int"] 2dup and if 2drop "any" ret end
        swap if drop a an ret end
        if b bn else "any" end
    end
end

# The row of a word, of all the programs that gave one, cell by cell.
[*, key:ptr, len:int | row:ptr] -> [*]
word me-merge
    let ka kn r in
        me_types@ ka kn smap_find
        let was found in
            found if
                r str@ was str@ let a an b bn in
                    a an b bn streq if ret end
                    # (`?\t?`: nothing known)
                    b bn "?\t?" streq not a an "?\t?" streq and if ret end
                    b bn "?\t?" streq not if
                        a an " " split b bn " " split let la lb in
                            la strlist_len lb strlist_len == if
                                64 strbuf_new let sb in
                                    la strlist_len for i in
                                        i if sb ' ' strbuf_append_char drop end
                                        la i strlist_get lb i strlist_get
                                        # (the tab between the sides stays)
                                        me-cell-pair sb -rot strbuf_append drop
                                    end
                                    sb strbuf_detach let ta tn in 16 alloc let v in v ta tn str! v r! end end
                                end
                            else ret end
                        end
                    end
                end
            end
            me_types@ ka kn r smap_set me_types!
        end
    end
end

# me-one, of cells the tab may stand behind.
[*, a:ptr, an:int, b:ptr | bn:int] -> [*, type:ptr | len:int]
word me-cell-pair
    let a an b bn in
        an and-if a an + 1 - u8@ '\t' == end bn and-if b bn + 1 - u8@ '\t' == end
        2dup and if 2drop
            a an 1 - b bn 1 - me-one "\t" str_cat ret
        end
        or if a an ret end
        an 0 == bn 0 == or if a an ret end
        a an b bn me-one
    end
end

# The types of the words in the file k and in those it imports.
[* | k:int] -> [*]
word me-ask
    let k in
        in_reals@ k strlist_get me-ask-file
    end
end

[*, path:ptr | len:int] -> [*]
word me-ask-file
    let p pn in
        o_l2s @ o_l2s_n @ cmd_new p pn cmd_arg "--emit-types" cmd_arg "--no-cache" cmd_arg
        p pn root-of cmd_cwd
        o_timeout @ 1000 * cmd_timeout
        dup cmd_capture
        let cmd oa on ea en code in
            cmd cmd_free ea en str_free
            code 0 == if
                oa on lines
                let sl in
                    sl strlist_len for i in sl i strlist_get me-take-row end
                    sl strlist_free
                end
            end
            oa on str_free
        end
    end
end

# The compiler asked for the types of each file (o_types: files that have them
# already).
[*] -> [*]
word effects-prepare
    256 smap_new me_types!
    o_types@ strlist_len if
        o_types@ strlist_len for i in
            o_types@ i strlist_get file_read if
                let ta tn in
                    ta tn lines
                    let sl in sl strlist_len for j in sl j strlist_get me-take-row end sl strlist_free end
                end
            else 2drop "cannot read the types in" o_types@ i strlist_get error-of end
        end
        ret
    end
    choose-l2s not if ret end
    in_reals@ strlist_len for k in k me-ask end
end

# A text to look at.
[*, text:ptr | len:int] -> [*]
word me-begin
    me_n! me_a!
    me_heads@ dup if da_clear drop else drop 64 da_new me_heads! end
    me_edits @ dup if da_clear drop else drop 64 da_new me_edits! end
end

# The edits made of the text, put with the file's: it stands in it at me_base.
[*] -> [*]
word me-made
    me_edits @ da_len 6 / for e in
        me_base @ me_edits @ e 6 * da_get +
        5 for k in me_edits @ e 6 * k + 1 + da_get end
        edit
    end
end

# The file an example is `(a part of FILE)` of ("": of none).
[*, text:ptr | len:int] -> [*, path:ptr | len:int]
word me-part-of
    let a n in
        a n "(a part of " index_of
        let k in
            k 0 < if "" ret end
            a k + 11 + n k - 11 - 2dup ')' index_of_byte dup 0 < if drop else nip end
            let f fn in
                f fn ".sl" ends_with? not if "" ret end
                in_reals@ cur-index strlist_get root-of f fn path_join
                2dup exists? not if 2drop "" end
            end
        end
    end
end

# The compiler asked for the types of a text that is a part of a file.
[*, text:ptr | len:int] -> [*]
word me-types-of
    let a n in
        me_types@ me_whole!
        0 me_types!
        a n me-part-of let p pn in
            pn if
                p pn me_file_n! me_file!
                me_whole@ me_types!
                me_types@ 0 == o_l2s @ and if 64 smap_new me_types! p pn me-ask-file end
                ret
            end
        end
        a n "[*" contains? not o_l2s @ 0 == or if ret end
        # (no place for the part: nothing is known of its types)
        me_dir @ 0 == if "l2migrate-" mkdtemp if 2drop 64 smap_new me_types! ret end me_dir_n! me_dir! end
        me_dir @ me_dir_n @ "part.sl" path_join
        let p pn in
            64 smap_new me_types!
            p pn a n file_write if p pn str_free ret end
            p pn me_file_n! me_file!
            p pn me-ask-file
        end
    end
end

[*] -> [*]
word me-types-back me_whole@ me_types! in_reals@ cur-index strlist_get me_file_n! me_file! end

# A string literal's text (a new string; of an escape other than \n \t \" \\ \'
# the `\` is the byte 1, which me-escaped makes one again).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word me-unescaped
    dup 16 + strbuf_new
    let a n sb in
        0
        let i in
            while i n < do
                a i + u8@
                let b in
                    b '\\' == i 1 + n < and if
                        1 i+!
                        a i + u8@
                        match
                            ['n'] => sb '\n' strbuf_append_char drop
                            ['t'] => sb '\t' strbuf_append_char drop
                            ['"' | '\\' | '\''] => sb a i + u8@ strbuf_append_char drop
                            [_] => sb 1 strbuf_append_char a i + u8@ strbuf_append_char drop
                        end
                    else sb b strbuf_append_char drop end
                end
                1 i+!
            end
        end
        sb strbuf_detach
    end
end

# The text as a string literal has it; raw: over as many lines as it has.
[*, sb:ptr, addr:ptr, len:int | raw:bool] -> [* | sb:ptr]
word me-escaped
    let sb a n raw in
        n for i in
            sb
            a i + u8@
            match
                ['\n'] => raw if "\n" else "\\n" end strbuf_append
                ['\t'] => "\\t" strbuf_append
                ['"'] => "\\\"" strbuf_append
                ['\\'] => "\\\\" strbuf_append
                [1] => "\\" strbuf_append
                [_] => a i + 1 strbuf_append
            end
            drop
        end
        sb
    end
end

# The text looked at with its edits made (a new string).
[*] -> [*, text:ptr | len:int]
word me-applied
    me_n @ 64 + strbuf_new
    me_edits @ 6 by-offset
    let sb order in
        0
        let pos in
            order da_len for k in
                me_edits @ order k da_get 6 * da_data_at
                let e in
                    sb me_a @ pos + e @ pos - strbuf_append e 16 + @ e 24 + @ strbuf_append drop
                    e @ e 8 + @ + pos!
                end
            end
            sb me_a @ pos + me_n @ pos - strbuf_append drop
        end
        order da_free
        sb strbuf_detach
    end
end

[*, arr:ptr | i:int] -> [* | addr:ptr]
word da_data_at 8 * swap da_data + end

# L2 code, or an effect, in the string literal t.
[* | t:int] -> [*]
word me-string
    let t in
        t tok-text
        let a n in
            n 5 < if ret end
            a 1 + n 2 -
            let b m in
                b m "[*" contains? not if ret end
                b m me-unescaped
                b m '\n' index_of_byte 0 >=
                let u k over_lines in
                    1 me_str!
                    u k me-types-of
                    # (a string whose lines end in both ways gets them all in one)
                    over_lines b m "\\n" contains? not and if
                        # (in its place)
                        t tok-off 1 + me_base!
                        b m me-begin
                        me-lines me-any me-made
                    else
                        0 me_base!
                        u k me-begin
                        me-lines me-any
                        me_edits @ da_len if
                            me-applied
                            let na nn in
                                nn n + strbuf_new "\"" strbuf_append na nn over_lines me-escaped "\"" strbuf_append
                                let sb in
                                    t tok-off n sb strbuf_str "effects in a string" edit
                                    sb strbuf_free
                                end
                                na nn str_free
                            end
                        end
                    end
                    me-types-back
                    0 me_str!
                    u k str_free
                end
            end
        end
    end
end

# Every old effect of the text that is left.
[*] -> [*]
word me-any 0 me_n @ me-prose end

# The start of the line that closes the fence before `at`.
[*, text:ptr, len:int | at:int] -> [* | end:int]
word me-fence-end
    let a n at in
        begin
            at n >= if n ret end
            a at + n at - ltrim "```" starts_with? if at ret end
            a at + n at - '\n' index_of_byte
            let k in k 0 < if n ret end k 1 + at+! end
        again
        n
    end
end

# A Markdown file: L2 code between fences, and effects in the text.
[*] -> [*]
word me-markdown
    cur-text 0
    let a n ls in
        while ls n < do
            a ls + n ls - '\n' index_of_byte dup 0 < if drop n else ls + 1 + end
            let le in
                a ls + le ls - ltrim "```" starts_with? if
                    a n le me-fence-end
                    let fe in
                        a le + fe le -
                        let b m in
                            b m "[*" contains? b m me-part-of nip or if
                                b m me-types-of
                                le me_base! b m me-begin me-lines me-any me-made
                                me-types-back
                            end
                        end
                        a fe + n fe - '\n' index_of_byte dup 0 < if drop n else fe + 1 + end ls!
                    end
                else
                    ls me_base! a ls + le ls - me-begin me-any me-made
                    le ls!
                end
            end
        end
    end
end

# `import core/linux.sl` (it has Errno) after the file's last import, when it has
# neither that nor stdlib.sl or io.sl.
[*] -> [*]
word me-import
    0 me_errno!
    cur-text "import core/linux.sl" contains? cur-text "import stdlib.sl" contains? or cur-text "import core/io.sl" contains? or if ret end
    -1 let last in
        cur-text me-begin
        0 let i in
            while i me_n @ < do
                i "import " me-text? if i last! end
                i me-line-end 1 + i!
            end
        end
        last 0 < if ret end
        last me-line-end 0 "\nimport core/linux.sl" "import core/linux.sl, for Errno" edit
    end
end

[*] -> [*]
word effects-file
    in_reals@ cur-index strlist_get me_file_n! me_file!
    0 me_base! 0 me_part!
    in_paths@ cur-index strlist_get ".md" ends_with? me_md!
    me_md @ if me-markdown ret end
    cur-text me-begin
    me-lines me-comments me-made
    1 me_part!
    ntoks for t in t tok-kind Kind.string == if t me-string end end
    0 me_part!
    me_errno @ if me-import end
end
