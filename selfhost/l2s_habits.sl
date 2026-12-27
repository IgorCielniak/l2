# What an unknown word was meant to be: the counter of a `for` without a name,
# NAME@ of a name that has none, and the words of Forth and C that are written
# otherwise here (`=`, `then`, `return`).  Told only where the word is unknown,
# so a program's own word of such a name is never touched.
#
# A message that knows the text that is right gives it with fix+ beside its
# help: --diagnostics-format's "fixes", which editors apply.

# ---- The fixes a message gives

global fg-buf               # them (Fix), how many, and the room
global fg-n
global fg-cap

global hb-near              # the name `did you mean` gives is what was meant: one letter
                            # off, and no other is as near

global fx-imports           # the imports among the fixes made from the helps

#near-sure! [* | flag:flag] -> [*]
word near-sure! hb-near! end

#near-sure? [*] -> [* | flag:flag]
word near-sure? hb-near @ end

#fix+ [*, line:int, col:int, len:int, text:ptr | text_len:int] -> [*]
# A fix of the message about to be reported, in its file: the text for the len
# characters at line and column (len 0: put in there; no text: taken out).
# Those of one message are applied together.
word fix+ 1 fix-as+ end

#fix-as+ [*, line:int, col:int, len:int, text:ptr, text_len:int | certain:flag] -> [*]
# The same, told whether it is what was meant: editors make a certain one at
# once and ask for another.
word fix-as+
    let line col len a n sure in
        fg-buf fg-n fg-cap Fix.size sr-room
        fg-buf @ fg-n @ Fix.[] let f:Fix in
            line f.line! col f.col! len f.len! n f.text_len! sure f.certain!
            n 1 max halloc f.text! a f.text@ n copy-bytes
        end
        fg-n @ 1 + fg-n!
    end
end

#fix-guess! [*] -> [*]
# The fix just given is a guess.
word fix-guess! fg-n @ if 0 fg-buf @ fg-n @ 1 - Fix.[] swap Fix.certain! end end

#fixes-given [*] -> [*]
# Those of the message, for its record (fx-buf).
word fixes-given
    fg-n @ for i in
        fg-buf @ i Fix.[] fx-buf fx-n @ + Fix.size copy-bytes
        fx-n fx-n @ Fix.size + !
    end
end

#fixes-drop [*] -> [*]
# None (the message was reported).
word fixes-drop
    0 hb-near!
    fg-n @ if
        fg-n @ for i in fg-buf @ i Fix.[] Fix.text@ hfree end
        0 fg-n!
    end
end

# ---- What is noted when an unknown word is read

# An unknown word, and what stood around it.
struct HabitNote
    field tok ptr           # the word
    field len int
    field kind int          # 1 in a `for` without a name, 2 on a let name
    field line int          # where the `for` is
    field col int
end

global hb-tab
global hb-n
global hb-cap
global hb-end               # a word that ends a block elsewhere (then), the first of
global hb-endn              # the definition hb-def
global hb-line
global hb-col
global hb-file
global hb-def

#hab-note [*, kind:int, line:int | col:int] -> [*]
# The token noted.
word hab-note
    let k l c in
        hb-tab hb-n hb-cap HabitNote.size sr-room
        hb-tab @ hb-n @ HabitNote.[] let h:HabitNote in
            tok @ h.tok! tok-len @ h.len! k h.kind! l h.line! c h.col!
        end
        hb-n @ 1 + hb-n!
    end
end

#hab-loop [* | outer:int] -> [*]
# i, j or k: the open `for` without a name that is so many out from the
# innermost one (the outermost, when there are fewer) noted.
word hab-loop
    0 li-n @ 1 - ctl-n @ 1 -
    let k found l i in
        while i ctl-base @ >= do
            ctl-fr i BlockFrame.[] let b:BlockFrame in
                b.type@ 2 == b.frame@ 0 == and l li-floor @ >= and if
                    l li-rec Loop.name_len@ 0 == if
                        b found!
                        k 0 == if break end
                        k 1 - k!
                    end
                    l 1 - l!
                end
            end
            i 1 - i!
        end
        found if 1 found BlockFrame.line@ found BlockFrame.col@ hab-note end
    end
end

#gone-now [* | name:str] -> [* | now:str]
# What took the place of a form of an older L2 ("": none).
word gone-now
    let a n in
        a n match
            ["with"] => "`let NAMES in ... end`: `NAME` is the value (`NAME @` before), `V NAME!` sets it (`NAME V !` before), `&NAME` is its address"
            ["upto"] => "`N for NAME in ... end`, NAME the index"
            ["foreachwith"] => "`LIST foreach let NAME in ... end end`"
            [_] => ""
        end
    end
end

#defined-later? [*, name:ptr | n:int] -> [* | flag:flag]
# The rest of the file (which starts at the name) defines a word of that name.
word defined-later?
    let a n in
        a addr-file dup 0 == if ret end
        File.end@ a - let left in
            n while
                a over + left 2 pick - a n text-find dup 0 >=
            do
                # (the name found: a word that defines before it, a blank after it)
                + a over + let at in
                    at 5 - 5 "word " s= at 5 - 5 ":asm " s= or at 6 - 6 "macro " s= or
                    a left + at n + > if at n + c@ 33 u< else 0 end and if drop 1 ret end
                end
                n +
            end
            2drop 0
        end
    end
end

#form-gone [*] -> [*]
# An unknown word (the token) that is a form of an older L2: an error that
# says what to write.
word form-gone
    tok-len @ dup 4 != swap 11 != and if ret end
    tok @ tok-len @ gone-now let now now_n in
        now_n 0 == if ret end
        tok @ tok-len @ defined-later? if ret end
        ct-tb-n @ let s in
            "write " tb-append now now_n tb-append tok-len @ 4 == if "; `l2 migrate` rewrites a file" tb-append end
            s tb-take str-text help+
        end
        ct-tb-n @ let s in
            "[parser-form-removed] there is no '" tb-append tok @ tok-len @ tb-append "' any more" tb-append
            s tb-take str-text fail-here
        end
    end
end

#hab-read-ct [*] -> [*]
# An unknown word (the token) was read in compile-time code: i, j and k as
# hab-loop has them.
word hab-read-ct
    form-gone
    tok-len @ 1 != if ret end
    tok @ u8@ dup 'i' < over 'k' > or if drop ret end
    'i' - 0 cli-n @ 1 - ctb-n @ 1 -
    let k found l i in
        while i ctb-floor @ >= do
            ctb-tab @ i CtBlock.[] let b:CtBlock in
                b.kind@ 6 == l cli-floor @ >= and if
                    cli-stk @ l CtLoop.[] CtLoop.name_len@ 0 == if
                        b found!
                        k 0 == if break end
                        k 1 - k!
                    end
                    l 1 - l!
                end
            end
            i 1 - i!
        end
        found if 1 found CtBlock.line@ found CtBlock.col@ hab-note end
    end
end

#hab-base [*, a:ptr | n:int] -> [* | len:int]
# The length of NAME in NAME@, NAME! or NAME+! (0: it is none).
word hab-base
    let a n in
        n 2 < if 0 ret end
        a n + 1 - u8@ dup '@' == if drop n 1 - ret end
        '!' != if 0 ret end
        n 2 > if a n + 2 - u8@ '+' == else 0 end if n 2 - else n 1 - end
    end
end

#set-tok-len [* | n:int] -> [*]
word set-tok-len tok-len swap ! end

#hab-local [*] -> [*]
# NAME@, NAME! or NAME+! of a let name noted.
word hab-local
    tok-len @ let n in
        tok @ n hab-base set-tok-len
        find-local
        n set-tok-len
        let l in
            l 0 >= if 2 0 0 hab-note end
        end
    end
end

#hab-read [*] -> [*]
# An unknown word (the token) was read in a definition.
word hab-read
    form-gone
    tok @ tok-len @ let a n in
        n 1 == a u8@ ';' != and if a u8@ dup 'i' >= swap 'k' <= and if a u8@ 'i' - hab-loop end ret end
        a n + 1 - u8@ dup '!' == swap '@' == or if hab-local ret end
        hb-def @ cur-def @ == hb-end @ and if ret end
        a n hab-ends 2drop nip if
            a hb-end! n hb-endn! tok-line @ hb-line! tok-column hb-col! file @ hb-file! cur-def @ hb-def!
        end
    end
end

# ---- The words

#hab-ends [*, a:ptr | n:int] -> [*, help:str | fix:str]
# A word that ends or continues a block elsewhere: what to write (no texts for
# another; the fix may be none).
word hab-ends
    let a n in
        a u8@ dup 't' == over 'f' == or over 'e' == or over 'r' == or over 'u' == or over 'l' == or over '+' == or swap ';' == or not if "" "" ret end
        a n match
            [";"] => "a word ends with `end`" "end"
            ["then"] => "an `if` ends with `end`" "end"
            ["endif"] => "an `if` ends with `end`" "end"
            ["fi"] => "an `if` ends with `end`" "end"
            ["repeat"] => "`begin ... while ... repeat` is `while CONDITION do ... end`" ""
            ["until"] => "a `begin` loop ends with `again`, and `if break end` leaves it" ""
            ["loop"] => "a loop that counts is `N for i in ... end`" ""
            ["+loop"] => "a loop that counts is `N for i in ... end`" ""
            [_] => "" ""
        end
    end
end

#hab-effect? [* | a:ptr] -> [* | flag]
# The , or | at a is in an effect written after the word's name, not above it:
# `word get [*, a | b] -> [* | n]`.
word hab-effect?
    let a in
        a addr-file dup 0 == if ret end
        File.start@ let from in
            a while dup from > if dup 1 - u8@ '\n' != else 0 end do 1 - end
            from!
            from a over - "word " text-starts? not if 0 ret end
            # (the [ right after the name, and a -> before its ])
            from 5 + from!
            while from a < if from u8@ ' ' != else 0 end do from 1 + from! end
            while from a < if from u8@ ' ' == else 0 end do from 1 + from! end
            from a < if from u8@ '[' == else 0 end not if 0 ret end
            from 1 +
            while dup u8@ dup ']' != swap dup '\n' != swap 0 != and and do
                dup u8@ '-' == if dup 1 + u8@ '>' == if drop 1 ret end end
                1 +
            end
            drop from 1 + u8@ '*' ==
        end
    end
end

#hab-word [*, a:ptr | n:int] -> [*, help:str | fix:str]
# What a word of Forth or C is here: the help (none: "write `FIX`") and the
# text to write (either may be none; both: it is no such word).
word hab-word
    let a n in
        n 1 == if a u8@ dup ',' == swap '|' == or else a n ':' index_of_byte 0 >= a n "->" s= or kd-init a n kd-find-last-exact 0 >= or end if
            a hab-effect? if
                "an effect stands on the line above the word: `[*, a:int | b:int] -> [* | int]`" "" ret
            end
        end
        a n match
            ["="] => "" "=="
            ["==="] => "" "=="
            ["<>"] => "" "!="
            ["/="] => "" "!="
            ["=/="] => "" "!="
            ["~="] => "" "!="
            ["!=="] => "" "!="
            ["0="] => "" "0 =="
            ["0<"] => "" "0 <"
            ["0>"] => "" "0 >"
            ["0<>"] => "" "0 !="
            ["1+"] => "" "1 +"
            ["1-"] => "" "1 -"
            ["2*"] => "" "2 *"
            ["2/"] => "" "2 /"
            ["||"] => "" "or"
            [">>"] => "" "shr"
            ["<<"] => "" "shl"
            ["&"] => "" "band"
            ["|"] => "" "bor"
            ["^"] => "" "bxor"
            ["~"] => "" "bnot"
            ["mod"] => "" "%"
            ["negate"] => "" "neg"
            ["invert"] => "" "bnot"
            ["xor"] => "" "bxor"
            ["lshift"] => "" "shl"
            ["rshift"] => "" "shr"
            ["return"] => "" "ret"
            ["elseif"] => "" "elif"
            ["elsif"] => "" "elif"
            ["true"] => "true is 1, any number but 0" "1"
            ["false"] => "false is 0" "0"
            ["null"] => "no address is 0" "0"
            ["NULL"] => "no address is 0" "0"
            ["nil"] => "no address is 0" "0"
            ["."] => "`puti` writes a number, `cr` a new line" "puti"
            ["emit"] => "`putc` writes a character" "putc"
            ["type"] => "`write_buf` writes a text" "write_buf"
            ["recurse"] => "a word calls itself by its name" ""
            [";"] => "a word ends with `end`" ""
            ["("] => "a comment goes from `#` to the end of its line" ""
            ["//"] => "a comment goes from `#` to the end of its line" "#"
            ["\\"] => "a comment goes from `#` to the end of its line" "#"
            [_] => a n hab-ends
        end
    end
end

#hab-semi [* | p:ptr] -> [*]
# The fix of the ; that ends the `:` definition at p, in the text of the token's
# file: an end.
word hab-semi
    tl-file @ File.end@ tl-line @
    let p e line in
        p 1 +
        while dup e < do
            dup u8@
            let q c in
                c '\n' == if line 1 + line! end
                # (the next one: this has none)
                c ':' == c ';' == or q 1 - u8@ 33 < and q 1 + e < if q 1 + u8@ 33 < else 1 end and if
                    c ';' == if line q col-of 1 "end" fix+ end
                    ret
                end
                q 1 +
            end
        end
        drop
    end
end

#hab-constant [*] -> [*]
# A number outside a definition (the token): Forth's `5 constant five`.
word hab-constant
    tl-file @ File.end@ tok @ tok-len @ + let e p in
        p e hint-token let a z in
            a z over - "constant" s= not if ret end
            z e hint-token over - let na nn in
                nn 0 == if ret end
                ct-tb-n @ let s in
                    "const " tb-append na nn tb-append ' ' tb-byte tok @ tok-len @ tb-append
                    s tb-take str-text let r rn in
                        "" r rn tl-line @ tl-col @ tok @ na nn + over - cp-count hab-tell drop
                    end
                end
            end
        end
    end
end

#hab-global [*] -> [*, help:str]
word hab-global
    "global" find-name if "" else "a variable is written `global NAME`: add `import gvars.sl`" end
end

#hab-form [*, a:ptr | n:int] -> [*, help:str | fix:str]
# The same for what stands outside a definition.
word hab-form
    let a n in
        a n match
            [":"] => a hab-semi "a word is written `word NAME ... end`" "word"
            ["def"] => "a word is written `word NAME ... end`" "word"
            ["fn"] => "a word is written `word NAME ... end`" "word"
            ["func"] => "a word is written `word NAME ... end`" "word"
            ["function"] => "a word is written `word NAME ... end`" "word"
            ["variable"] => hab-global "global"
            ["var"] => hab-global "global"
            ["constant"] => "a constant is written `const NAME VALUE`" ""
            ["include"] => "" "import"
            ["require"] => "" "import"
            ["//"] => "a comment goes from `#` to the end of its line" "#"
            ["\\"] => "a comment goes from `#` to the end of its line" "#"
            [_] => "" ""
        end
    end
end

#hab-tell [*, help:str, fix:str, line:int, col:int | len:int] -> [* | told:flag]
# The help and the fix of a word at that place (line 0: not in the message's
# file).
word hab-tell
    let h hn r rn line col len in
        hn rn or 0 == if 0 ret end
        ct-tb-n @ let s in
            hn if h hn tb-append else "write `" tb-append r rn tb-append '`' tb-byte end
            s tb-take str-text help+
        end
        rn line 0 > and col 0 > and if line col len r rn fix+ end
        1
    end
end

# ---- Words of the library that have another name now

#hab-old [*, a:ptr | n:int] -> [*, new:str, before:str, after:str | note:str]
# The name of a word that was called so (no name: it is no such word); what a
# call gets before and after it to do as it did, and what else has changed ("":
# nothing).
word hab-old
    let a n in
        a n match
            ["c@"] => "u8@" "" "" ""
            ["c!"] => "u8!" "" "" ""
            ["da_set"] => "da_set_at" "[*, arr, i | x]" hab-turned
            ["arr_set"] => "arr_set_at" "[*, arr, i | x]" hab-turned
            ["arr_item_ptr"] => "arr_addr" "[*, arr | i]" hab-turned
            ["dq_set"] => "dq_set_at" "" "" ""
            ["v2f_set"] => "v2f_set_lane" "[*, v, i | x]" hab-turned
            ["v4f_set"] => "v4f_set_lane" "[*, v, i | x]" hab-turned
            ["v2i_set"] => "v2i_set_lane" "[*, v, i | x]" hab-turned
            ["v4i_set"] => "v4i_set_lane" "[*, v, i | x]" hab-turned
            ["v16b_set"] => "v16b_set_lane" "[*, v, i | x]" hab-turned
            ["hm_get"] => "hm_find" 2 hab-takes
            ["hm_has?"] => "hm_contains?" 2 hab-takes
            ["sm_get"] => "sm_find" 2 hab-takes
            ["sm_has?"] => "sm_contains?" 2 hab-takes
            ["smap_get"] => "smap_find" 3 hab-takes
            ["smap_has?"] => "smap_contains?" 3 hab-takes
            ["iset_has?"] => "iset_contains?" 2 hab-takes
            ["sset_has?"] => "sset_contains?" 3 hab-takes
            ["sset_find"] => "sset_slot" 3 hab-takes
            ["intern_find"] => "intern_id" 3 hab-takes
            ["bitset_set"] => "bitset_add" " drop" hab-keeps
            ["bitset_clear"] => "bitset_remove" " drop" hab-keeps
            ["bitset_flip"] => "bitset_toggle" " drop" hab-keeps
            ["ring_push"] => "ring_add" " drop" hab-keeps
            ["ring_clear"] => "ring_reset" " drop" hab-keeps
            ["strs_clear"] => "strs_reset" " drop" hab-keeps
            ["strs_remove"] => "strs_remove_at" " drop" hab-keeps
            ["strs_take"] => "strs_take_at" " rot drop" hab-keeps
            ["bitset_has?"] => "bitset_contains?" "" "" ""
            ["strlist_has?"] => "strlist_contains?" "" "" ""
            [_] => a n hab-old-made
        end
    end
end

#hab-turned [* | order:str] -> [*, before:str, after:str | note:str]
# Of a word whose last two inputs have changed places.
word hab-turned
    ct-tb-n @ let order ordern s in
        ", and its last two inputs have changed places: " tb-append order ordern tb-append
        "swap " "" s tb-take str-text
    end
end

#hab-takes [* | inputs:int] -> [*, before:str, after:str | note:str]
# Of a word that left its container under what it gives.
word hab-takes 2 == if "over swap " else "2 pick -rot " end "" ", and takes its container" end

#hab-keeps [* | after:str] -> [*, before:str, after:str | note:str]
# Of a word that took its container.
word hab-keeps let a n in "" a n ", and leaves its container" end end

#hab-old-made [*, a:ptr | n:int] -> [*, new:str, before:str, after:str | note:str]
# The same for the words of a container that is made (`make NAME Vec(int)`): it
# has the new one then.  A Queue's NAME.set (it has a push_front) takes the
# index first since ever; a StrMap (it has no __in?) has a key of two cells.
word hab-old-made
    let a n in
        n 5 < if "" "" "" "" ret end
        a n + 4 - 4 ".set" s= if
            a n "_at" hab-joined 2dup find-name not if 2drop "" "" "" "" ret end
            a n 3 - "push_front" hab-joined find-name if "" "" "" else "[*, container, i | x]" hab-turned end ret
        end
        a n + 4 - 4 ".get" s= if n 3 -
        elif a n + 5 - 5 ".has?" s= if n 4 -
        else "" "" "" "" ret end
        let k in
            a k k n 3 - == if "find" else "contains?" end hab-joined 2dup find-name not if 2drop "" "" "" "" ret end
            a k "__in?" hab-joined find-name if 2 else 3 end hab-takes
        end
    end
end

#hab-joined [*, a:ptr, n:int, tail:str] -> [*, joined:str]
word hab-joined
    ct-tb-n @ let a n t tn s in
        a n tb-append t tn tb-append
        s tb-take str-text
    end
end

#hab-there? [*, a:ptr, n:int, line:int | col:int] -> [* | found:int]
# What stands at that place of the file: 1 the word, 2 the word after an & (its
# address), 0 another text (a macro made the word).
word hab-there?
    let a n line col in
        line 0 <= if 0 ret end
        file @ 0 == if 0 ret end
        file @ File.path@ file @ File.path_len@ line source-line not if 2drop 0 ret end
        2dup col 1 - cp-offset let t tn i in
            i 0 < if 0 ret end
            0 i tn < if t i + u8@ '&' == else 0 end if drop 1 end
            let amp in
                i amp + n + tn > if 0 ret end
                t i amp + + n a n s= not if 0 ret end
                amp i 0 > if t i + 1 - u8@ '&' == else 0 end or if 2 else 1 end
            end
        end
    end
end

#hab-old-tell [*, a:ptr, n:int, line:int | col:int] -> [* | told:flag]
# The help for a word's older name, with the fix where a call of it stands.
word hab-old-tell
    let a n line col in
        a n hab-old let new:str before:str after:str note:str in
            new.len 0 == if 0 ret end
            before new hab-joined after hab-joined let call_:str in
                a n line col hab-there? ct-tb-n @ let there s in
                    "`" tb-append a n tb-append "` is now called `" tb-append new tb-append '`' tb-byte
                    note tb-append
                    note.len there 1 == and if
                        " (`" tb-append call_ tb-append
                        before "swap " s= if "` takes them as they are)"
                        elif before.len if "` leaves it there, as before)"
                        else "` takes it, as before)" end tb-append
                    end
                    s tb-take str-text help+
                    there 1 == if line col a n cp-count call_ fix+
                    elif there 2 == note.len 0 == and if
                        ct-tb-n @ let s2 in
                            '&' tb-byte new tb-append
                            s2 tb-take str-text let r rn in
                                line col n 1 + r rn fix+
                            end
                        end
                    end
                end
            end
        end
        1
    end
end

# ---- The help

#hab-find [*, a:ptr | n:int] -> [* | note:HabitNote]
# What was noted of the word: at that place in the text, else the last of the
# name (0: nothing).
word hab-find
    0 let a n found in
        hb-n @ for i in
            hb-tab @ i HabitNote.[] let h:HabitNote in
                h.tok@ a == if h ret end
                h.tok@ h.len@ a n s= if h found! end
            end
        end
        found
    end
end

#hab-for-tell [*, h:HabitNote | line:int] -> [*]
# The help for i in a `for` without a name.
word hab-for-tell
    let h:HabitNote line in
        ct-tb-n @ let s in
            "the `for` at " tb-append h.line@ tb-dec ":" tb-append h.col@ tb-dec
            " has no counter: write `for " tb-append h.tok@ h.len@ tb-append " in`" tb-append
            s tb-take str-text help+
        end
        line if
            ct-tb-n @ let s in
                ' ' tb-byte h.tok@ h.len@ tb-append " in" tb-append
                h.line@ h.col@ 3 + 0 s tb-take str-text fix+
            end
        end
    end
end

#hab-leaves [* | e:Entry] -> [* | kind:int]
# The kind of the top cell the word leaves, by its effect (0: not known).
word hab-leaves
    let e:Entry in
        kd-init
        e fx-read
        fx-ok @ fx-out @ 0 > and not if 0 ret end
        fx-outa @ if
            fx-outa @ dup fx-outn @ + let from to in
                to
                while dup from > if dup 1 - u8@ dup '|' == swap ',' == or not else 0 end do 1 - end
                while dup to < if dup u8@ ':' != else 0 end do 1 + end
                # (NAME:KIND, an :asm word's NAME:KIND:REGISTER)
                dup to >= if drop 0 ret end
                1 + dup
                while dup to < if dup u8@ dup 32 > swap ':' != and else 0 end do 1 + end
                over -
            end
        else
            e ad-rec dup 0 == if ret end
            0 swap ad-out let it:OperandOut in it.kind@ it.kind_len@ end
        end
        dup 0 <= if 2drop 0 ret end
        e lw-rec Def.file@ kd-resolve 0 max
    end
end

#hab-word-access [*, a:ptr, n:int, e:Entry, line:int | col:int] -> [* | told:flag]
# The same where NAME is a word.  What a word gives may be no address: a guess.
word hab-word-access
    let a n e:Entry line col in
        e.kind@ dup 1 == swap 4 == or if
            ct-tb-n @ let s in
                "'" tb-append e.name@ e.name_len@ tb-append "' is a const: " tb-append
                a n + 1 - u8@ '@' == if
                    "write `" tb-append e.name@ e.name_len@ tb-append '`' tb-byte
                    line if line col a n cp-count e.name@ e.name_len@ fix+ end
                else "a variable is written `global NAME`" tb-append end
                s tb-take str-text help+
            end
            1 ret
        end
        e.kind@ dup 0 == swap 2 == or not if 0 ret end
        e hab-leaves let k in
            k if k kc-root kd-form dup 0 == over 2 == or swap 5 == or else 1 end not if
                # (a number is at no address: nothing to read there)
                a n + 1 - u8@ '@' == k kd-cells 1 == and not if 0 ret end
                ct-tb-n @ let s in
                    "'" tb-append e.name@ e.name_len@ tb-append "' leaves " tb-append
                    k kd-name let ka kn in
                        ka u8@ dup 'a' == over 'e' == or over 'i' == or over 'o' == or swap 'u' == or if "an " else "a " end tb-append
                        ka kn tb-append
                    end
                    ", not an address: write `" tb-append e.name@ e.name_len@ tb-append '`' tb-byte
                    s tb-take str-text let h hn in
                        h hn e.name@ e.name_len@ line col a n cp-count hab-tell drop fix-guess!
                    end
                end
                1 ret
            end
        end
        a n line col hab-access fix-guess!
        1
    end
end

#hab-access [*, a:ptr, n:int, line:int | col:int] -> [*]
# NAME@ of a let name: what to write.
word hab-access
    let a n line col in
        a n hab-base ct-tb-n @ let b s in
            a b tb-append
            " @" tb-append
            s tb-take str-text let r rn in
                "" r rn line col a n cp-count hab-tell drop
            end
        end
    end
end

#hab-dot [*, line:int | col:int] -> [* | told:flag]
# `."` of Forth: the text and a word that writes it, when it stands there.
word hab-dot
    let line col in
        line 0 <= if 0 ret end
        file @ File.path@ file @ File.path_len@ line source-line not if 2drop 0 ret end
        2dup col 1 - cp-offset let a n i in
            a i + a! n i - n!
            n 3 < if 0 ret end
            a 2 ".\"" s= not if 0 ret end
            2 while dup n < if a over + u8@ '"' != else 0 end do 1 + end
            let e in
                e n >= if 0 ret end
                ct-tb-n @ let s in
                    '"' tb-byte
                    # (the blank after ." is not the text's)
                    a 2 + e 2 - dup 0 > if over u8@ ' ' == if 1 - swap 1 + swap end end tb-append
                    "\" write_buf" tb-append
                    s tb-take str-text let r rn in
                        "" r rn line col a e 1 + cp-count hab-tell
                    end
                end
            end
        end
    end
end

#hab-and? [*, line:int | col:int] -> [* | flag:flag]
# `&&` is there (it is read as the address of `&`).
word hab-and?
    let line col in
        line 0 <= if 0 ret end
        file @ File.path@ file @ File.path_len@ line source-line not if 2drop 0 ret end
        2dup col 1 - cp-offset let a n i in
            n i - 2 < if 0 else a i + 2 "&&" s= end
        end
    end
end

#hab-help [*, a:ptr, n:int, line:int | col:int] -> [* | told:flag]
# The help for an unknown word at that place of the file (line 0: run by
# compile-time code), if it is one of those here.
word hab-help
    let a n line col in
        # (also `c@` where a c is in scope: it was the byte's)
        a n line col hab-old-tell if 1 ret end
        a n hab-find let h:HabitNote in
            h if
                h.kind@ 1 == if h line hab-for-tell else a n line col hab-access end
                1 ret
            end
        end
        a n "." s= if line col hab-dot if 1 ret end end
        a n "&" s= if line col hab-and? if "" "and" line col 2 hab-tell ret end end
        a n hab-base dup if a swap find-name end let e in
            e if a n e line col hab-word-access if 1 ret end end
        end
        a n hab-word line col a n cp-count hab-tell
    end
end

# ---- An import that is not found

global in-name              # the file's name looked for (its `.sl` added when it has none)
global in-namen
global in-best              # the nearest one, its length and distance, and whether
global in-bestn             # another is as near
global in-dist
global in-tie

#in-dir [*, da:ptr, dn:int, sub:ptr | subn:int] -> [*]
# The files of the directory da/sub.
word in-dir
    ct-tb-n @ let da dn sa sn s in
        da dn tb-append
        dn if da dn + 1 - u8@ '/' != if '/' tb-byte end end
        sa sn tb-append
        ct-tb-n @ s == if '.' tb-byte end
        0 tb-byte
        s tb-take str-text drop 0x10000 0 syscall.open
        let fd in
            fd 0 < if ret end
            src-scr 0x800000 + let buf in
                begin
                    fd buf 0x100000 syscall.getdents64 0
                    let got off in
                        got 0 <= if break end
                        while off got < do
                            buf off + let d:DirEntry in
                                d.name.addr dup strlen in-file
                                off d.size@ + off!
                            end
                        end
                    end
                again
            end
            fd syscall.close drop
        end
    end
end

#in-file [*, a:ptr | n:int] -> [*]
# A file there: the nearest so far, if it is one.
word in-file
    let a n in
        n 4 < if ret end
        a n + 3 - 3 ".sl" s= not if ret end
        in-name @ in-namen @ a n in-dist @ osa let d in
            d in-dist @ > if ret end
            d in-dist @ == in-bestn @ 0 != and if
                a n in-best @ in-bestn @ s= if ret end
                1 in-tie!
                a n in-best @ in-bestn @ strcmp 0 >= if ret end
            elif d in-dist @ < if 0 in-tie! end
            a n in-best @ swap copy-bytes n in-bestn! d in-dist!
        end
    end
end

#import-near [*] -> [*]
# The help for an import (the token) that is found nowhere: the file of the
# places looked in whose name is nearest.
word import-near
    tok @ tok-len @ 2dup dir-length
    let a n d in
        n d == n d - 60 > or if ret end
        512 halloc in-best! 0 in-bestn! 0 in-tie!
        ct-tb-n @ let s in
            a d + n d - tb-append
            n 3 > if a n + 3 - 3 ".sl" s= else 0 end not if ".sl" tb-append end
            s tb-take str-text in-namen! in-name!
        end
        in-namen @ 3 - 3 / 1 max 3 min in-dist!
        a u8@ '/' == if "" a d in-dir
        else
            file @ if file @ File.path@ dup file @ File.path_len@ dir-length a d in-dir end
            "" a d in-dir "stdlib/" a d in-dir
            nincs @ for i in i incs entry dup Text.at@ swap Text.len@ a d in-dir end
        end
        in-bestn @ if
            in-dist @ 0 == in-dist @ 1 == in-namen @ 6 > and or in-tie @ not and near-sure!
            ct-tb-n @ let s in
                "did you mean '" tb-append a d tb-append in-best @ in-bestn @ tb-append "'?" tb-append
                s tb-take str-text help+
            end
        end
        in-best @ hfree
    end
end

#option-near [*, a:ptr | n:int] -> [*, b:ptr | m:int]
# The option nearest to an unknown one (its name, up to a =), "" for none or
# for two as near.  Those of --help's texts, their lines "~~~ NAMES".
word option-near
    2dup '=' index_of_byte dup 0 >= if nip else drop end
    oh-texts-all
    let a n ta tn in
        n 4 < if "" ret end
        n 3 / 3 min 1 + "" 0
        let best ba bn tie in
            while tn 0 > do
                0 while dup tn < if ta over + u8@ '\n' != else 0 end do 1 + end
                let k in
                    k 4 > if ta 4 "~~~ " s= else 0 end if
                        ta 4 + ta k + let p e in
                            begin
                                p e hint-token let s t in
                                    s t == if break end
                                    t p!
                                    a n s t over - best osa let d in
                                        d best < if d best! s ba! t s - bn! 0 tie!
                                        elif d best == bn 0 != and if 1 tie! end
                                    end
                                end
                            again
                        end
                    end
                    ta k + 1 + ta! tn k - 1 - tn!
                end
            end
            tie if "" else ba bn end
        end
    end
end

#hab-end-fail [*] -> [*]
# A definition whose blocks do not close, or a word in it that is none: when
# the definition has a word that ends a block elsewhere (`then`), and it is
# unknown, that is the error.
word hab-end-fail
    hb-end @ 0 == if ret end
    hb-def @ cur-def @ != if ret end
    hb-end @ hb-endn @ let a n in
        0 hb-end!
        a n find-name if ret end
        ct-tb-n @ let s in
            "[emission-unknown-word] unknown word '" tb-append a n tb-append "'" tb-append
            a n hab-ends hb-line @ hb-col @ n hab-tell drop
            dg-col hb-col @ ! dg-len n ! dg-line hb-line @ !
            s tb-take str-text 0 0 hb-file @ hb-line @ fail-at
        end
    end
end

# ---- A pointer read beside its own test (null-read)
#
# `p 0 != p Node.next@ 0 != and` reads p when it is 0 too: `and` and `or` run
# both their sides.  Found in the operations of the program's definitions: the
# two sides are followed back from the `and`, each a run of operations without a
# branch that leaves one cell and takes none.

#nr-effect [* | op:LogOp] -> [*, in:int | out:int]
# The cells the operation takes and leaves (in -1: not known).
word nr-effect
    let o:LogOp in
        o.kind@
        match
            [1] => 0 1 [16] => 0 1 [12] => 0 1 [2] => 0 2
            [3] =>
                o.a@ o.n@ let a n in
                    a u8@ '_' == if n 5 > if a 5 "__wl_" s= else 0 end if 0 1 else -1 0 end ret end
                    a u8@ '`' == if -1 0 ret end
                    a n fx-effect-of let k net needs taint in
                        k 1 == needs 0 >= and if needs needs net + else -1 0 end
                    end
                end
            [_] => -1 0
        end
    end
end

#nr-start [*, lo:LogOp, last:LogOp | copy:flag] -> [* | first:LogOp]
# The first operation of the side that ends with last (0: it is no such run);
# it may begin with a `dup` (or, with copy, an `over`) of a cell it leaves alone.
word nr-start
    let lo last copy in
        last 1 let o need in
            while o lo >= do
                need 1 == if
                    copy if o "over" kw-named? else o "dup" kw-named? end if o ret end
                end
                o nr-effect let in_ out in
                    in_ 0 < out need > or if 0 ret end
                    need out - in_ + need!
                end
                need 0 == if o ret end
                o LogOp.size - o!
            end
        end
        0
    end
end

#nr-global? [*, addr:ptr | n:int] -> [* | flag:flag]
# The word is a global of gvars.sl (see sw-global).
word nr-global?
    2dup find-name dup if Entry.flags@ 16 band end if "+!" sf-word? 0 != else 2drop 0 end
end

#nr-value [*, op:LogOp | hi:LogOp] -> [*, name:ptr, name_n:int | ops:int]
# The variable read there: a let name or a global (its name in the operations,
# 0 0 0: it is none), in how many operations.  A copy of the cell below both
# sides is the variable "".
word nr-value
    let o:LogOp hi in
        o.kind@ 3 != if 0 0 0 ret end
        o "dup" kw-named? o "over" kw-named? or if "" 1 ret end
        o.a@ o.n@ let a n in
            n 5 > if a 5 "__wl_" s= else 0 end
            if 1 else a n nr-global? end if
                o hi < if o LogOp.size + "@" kw-named? if a n 2 ret end end
                0 0 0 ret
            end
            n 1 > if a n sw-global if a n 1 - 1 ret end end
        end
        0 0 0
    end
end

#nr-tests? [*, lo:LogOp, hi:LogOp, a:ptr, n:int | or:flag] -> [* | flag:flag]
# The side tests the variable: it is `v`, `v 0 !=` (for an `or`: `v 0 ==`,
# `v not`), or several with the same `and` or `or`.
word nr-tests?
    let lo hi a n isor in
        hi isor if "or" else "and" end kw-named? if
            lo hi LogOp.size - 0 nr-start let b in
                b lo <= if 0 ret end
                b hi LogOp.size - a n isor nr-tests? if 1 ret end
                lo b LogOp.size - 0 nr-start let c in
                    c 0 == if 0 ret end
                    c b LogOp.size - a n isor nr-tests? ret
                end
            end
        end
        lo hi nr-value let va vn k in
            k 0 == if 0 ret end
            va vn a n s= not if 0 ret end
            lo k LogOp.size * + let o:LogOp in
                hi o - LogOp.size / 1 + match
                    [0] => isor not
                    [1] => isor if o "not" kw-named? else 0 end
                    [2] =>
                        o.kind@ 1 == o.a@ 0 == and if hi isor if "==" else "!=" end kw-named? else 0 end
                    [_] => 0
                end
            end
        end
    end
end

#nr-reads? [*, op:LogOp | hi:LogOp] -> [* | flag:flag]
# The operations read memory at the address before them: a field or `@` and the
# like, also some bytes after it (`8 + @`).
word nr-reads?
    let o:LogOp hi in
        while o hi <= do
            o.kind@ 1 == if
                o hi < if o LogOp.size + "+" kw-named? else 0 end not if 0 ret end
                o LogOp.size 2 * + o!
            elif o.kind@ 3 == if
                o.a@ o.n@ let a n in
                    a n match
                        ["@" | "c@" | "u8@" | "i8@" | "u16@" | "i16@" | "u32@" | "i32@" | "f32@"] => 1 ret
                        [_] =>
                    end
                    a n sw-read dup SW-GET == over SW-ELEM-GET == or if drop 1 ret end
                    # (a field's address: what follows may read there)
                    SW-ADDR == not if 0 ret end
                    o LogOp.size + o!
                end
            else 0 ret end
        end
        0
    end
end

#nr-pair [*, tlo:LogOp, thi:LogOp, rlo:LogOp, rhi:LogOp | or:flag] -> [* | op:LogOp]
# The first operation of one side (r) that has a variable the other (t) tests,
# and is read through (0: none).
word nr-pair
    let tlo thi rlo rhi isor in
        rlo let o:LogOp in
            while o rhi <= do
                o rhi nr-value let a n k in
                    k if
                        o k LogOp.size * + rhi nr-reads? if tlo thi a n isor nr-tests? if o ret end end
                    end
                end
                o LogOp.size + o!
            end
        end
        0
    end
end

#nr-token [* | op:LogOp] -> [*, addr:ptr | n:int]
# Its token in the source.
word nr-token
    let o:LogOp in o.file@ o.line@ o.col@ place-token end
end

#nr-before? [*, a:LogOp | b:LogOp] -> [* | flag:flag]
# a stands before b in the source, in the same file.
word nr-before?
    let a:LogOp b:LogOp in
        a.file@ b.file@ != if 0 ret end
        a.line@ b.line@ != if a.line@ b.line@ < ret end
        a.col@ b.col@ <
    end
end

#nr-fix [*, lo:LogOp, a-last:LogOp, b-first:LogOp, op:LogOp, end:LogOp | or:flag] -> [*]
# The fix: `A B and` as `A and-if B end`.  Certain when B's cell is a flag or
# is only tested: `and` makes a 1 of any other.
word nr-fix
    let lo al:LogOp bf o:LogOp last isor in
        # (what the operations are not written as: a macro's text)
        al bf nr-before? bf o nr-before? and not if ret end
        o nr-token isor if "or" else "and" end s= not if ret end
        al nr-token let ta tn in
            tn 0 == if ret end
            al.kind@ 3 == if
                al.n@ tn == if ta tn al.a@ tn s= else 0 end
                # (a let name's `@`, a field's by its name)
                al "@" kw-named? al.n@ 1 > if al.a@ al.n@ + 1 - u8@ '@' == else 0 end or or
                not if ret end
            end
            al.line@ al.col@ ta tn cp-count + 0 isor if " or-if" else " and-if" end fix+
            o LogOp.size - nr-flag? o last < if o LogOp.size + dup LogOp.kind@ 4 == swap nr-flag-in? or else 0 end or
            let sure in
                sure not if fix-guess! end
                o.line@ o.col@ isor if 2 else 3 end "end" sure fix-as+
                "and-if" fx-entry 0 == if
                    o.file@ file-abs-path str-text import-place 1 0 "import short_circuit.sl\n" sure fix-as+
                end
            end
        end
    end
end

#nr-flag? [* | op:LogOp] -> [* | flag:flag]
# It leaves 0 or 1.
word nr-flag?
    let o:LogOp in
        o.kind@ 3 != if 0 ret end
        o.a@ o.n@ match
            ["=="] => 1 ["!="] => 1 ["<"] => 1 [">"] => 1 ["<="] => 1 [">="] => 1
            ["and"] => 1 ["or"] => 1 ["not"] => 1 [_] => 0
        end
    end
end

#nr-flag-in? [* | op:LogOp] -> [* | flag:flag]
# It takes any cell but 0 as a 1.
word nr-flag-in?
    let o in o "not" kw-named? o "and" kw-named? or o "or" kw-named? or end
end

#nr-check [*, lo:LogOp, op:LogOp | last:LogOp] -> [*]
# The `and` or `or` at op, of a definition whose operations are lo to last.
word nr-check
    let lo o:LogOp last in
        o.n@ 2 == let isor in
            o LogOp.size - let bl in
                # (the least a read takes: two operations)
                bl lo <= if ret end
                lo bl 1 nr-start let bf in
                    bf 0 == bf lo <= or if ret end
                    bf LogOp.size - let al in
                        lo al 0 nr-start let af in
                            af 0 == if ret end
                            af al bf bl isor nr-pair let r:LogOp in
                                r if
                                    r "over" kw-named? not if lo al bf o last isor nr-fix end
                                    0
                                else
                                    # (the other way round: read first, tested then)
                                    af "dup" kw-named? if ret end
                                    bf bl af al isor nr-pair r!
                                    r 0 == if ret end
                                    1
                                end
                                let late in r isor late nr-tell end
                            end
                        end
                    end
                end
            end
        end
    end
end

#nr-tell [*, read:LogOp, or:flag | late:flag] -> [*]
word nr-tell
    let r isor late in
        r nr-token let ta tn in
            ct-tb-n @ lint-s swap !
            r "over" kw-named? r "dup" kw-named? or if "the pointer" tb-append
            else
                # (the variable of `p.next@`, of `head@`)
                0 let k in
                    while k tn < if ta k + u8@ dup '.' != swap '@' != and else 0 end do k 1 + k! end
                    '`' tb-byte ta k tb-append '`' tb-byte
                end
            end
            " is read here also when it is 0: `" tb-append
            isor if "or" else "and" end tb-append "` runs both its sides. " tb-append
            late if "Test it first: " tb-append end
            isor if "`A or-if B end` runs B only when A is 0" else "`A and-if B end` runs B only when A is not 0" end tb-append
            " (short_circuit.sl)" tb-append
            "null-read" r ta tn cp-count lint-at-op
        end
    end
end
