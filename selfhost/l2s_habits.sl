# What an unknown word was meant to be: the counter of a `for` without a name,
# NAME@ of a name that has none, and the words of Forth and C that are written
# otherwise here (`=`, `then`, `return`).  Told only where the word is unknown,
# so a program's own word of such a name is never touched.
#
# A message that knows the text that is right gives it with fix+ beside its
# help: --diagnostics-format's "fixes", which editors apply.

# ---- The fixes a message gives

import lang/short_circuit.sl
global fg-buf:Fix           # them, how many, and the room
global fg-n
global fg-cap

global hb-near              # the name `did you mean` gives is what was meant: one letter
                            # off, and no other is as near

global fx-imports           # the imports among the fixes made from the helps

[* | bool] -> [*]
word near-sure! hb-near! end

[*] -> [* | bool]
word near-sure? hb-near @ end

# A fix of the message about to be reported, in its file: the text for the len
# characters at line and column (len 0: put in there; no text: taken out).
# Those of one message are applied together.
[*, line:int, col:int, len:int, text:ptr | text_len:int] -> [*]
word fix+ 1 fix-as+ end

# The same, told whether it is what was meant: editors make a certain one at
# once and ask for another.
[*, line:int, col:int, len:int, text:ptr, text_len:int | certain:bool] -> [*]
word fix-as+
    let line col len a n sure in
        fg-buf fg-n fg-cap Fix.size sr-room
        fg-buf@ fg-n @ Fix.[] let f:Fix in
            line f.line! col f.col! len f.len! n f.text_len! sure f.certain!
            n 1 max halloc f.text! a f.text@ n copy-bytes
        end
        1 fg-n+!
    end
end

# The fix just given is a guess.
[*] -> [*]
word fix-guess! fg-n @ if 0 fg-buf@ fg-n @ 1 - Fix.[] swap Fix.certain! end end

# Those of the message, for its record (fx-buf).
[*] -> [*]
word fixes-given
    fg-n @ for i in
        fg-buf@ i Fix.[] fx-buf fx-n @ + Fix.size copy-bytes
        fx-n fx-n @ Fix.size + !
    end
end

# None (the message was reported).
[*] -> [*]
word fixes-drop
    0 hb-near!
    fg-n @ if
        fg-n @ for i in fg-buf@ i Fix.[] Fix.text@ hfree end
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

global hb-tab:HabitNote
global hb-n
global hb-cap
global hb-end               # a word that ends a block elsewhere (then), the first of
global hb-endn              # the definition hb-def
global hb-line
global hb-col
global hb-file
global hb-def

# The token noted.
[*, kind:int, line:int | col:int] -> [*]
word hab-note
    let k l c in
        hb-tab hb-n hb-cap HabitNote.size sr-room
        hb-tab@ hb-n @ HabitNote.[] let h:HabitNote in
            tok @ h.tok! tok-len @ h.len! k h.kind! l h.line! c h.col!
        end
        1 hb-n+!
    end
end

# i, j or k: the open `for` without a name that is so many out from the
# innermost one (the outermost, when there are fewer) noted.
[* | outer:int] -> [*]
word hab-loop
    0 li-n @ 1 - ctl-n @ 1 -
    let k found l i in
        while i ctl-base @ >= do
            ctl-fr i BlockFrame.[] let b:BlockFrame in
                b.type@ 2 == b.frame@ 0 == and or-if b.w.addr WordFrame.def@ dup if BlockWord.isfor@ end end l li-floor @ >= and if
                    l li-rec Loop.name_len@ 0 == if
                        b found!
                        k 0 == if break end
                        -1 k+!
                    end
                    -1 l+!
                end
            end
            -1 i+!
        end
        found if 1 found BlockFrame.line@ found BlockFrame.col@ hab-note end
    end
end

# What took the place of a form of an older L2 ("": none).
[* | name:str] -> [* | now:str]
word gone-now
    let a n in
        a n match
            ["with"] => "`let NAMES in ... end`: `NAME` is the value (`NAME @` before), `V NAME!` sets it (`NAME V !` before), `&NAME` is its address"
            ["upto"] => "`N for NAME in ... end`, NAME the index"
            ["foreachwith"] => "`LIST foreach let NAME in ... end end`"
            ["da_foreach"] => "`foreach`, for a List and all else (`xs as List foreach` where its type is not known)"
            ["strlist_foreach"] => "`foreach`, for a List(str) and all else (`xs as List(str) foreach` where its type is not known)"
            ["foreach_gen"] => "`foreach`, which takes the generator: `dup foreach` when it is used after the loop (`dup as Gen foreach` where its type is not known)"
            [_] => ""
        end
    end
end

# The rest of the file (which starts at the name) defines a word of that name.
[*, name:ptr | n:int] -> [* | bool]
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
                    a left + at n + > and-if at n + u8@ 33 u< end and if drop 1 ret end
                end
                n +
            end
            2drop 0
        end
    end
end

# An unknown word (the token) that is a form of an older L2: an error that
# says what to write.
[*] -> [*]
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

# An unknown word (the token) was read in compile-time code: i, j and k as
# hab-loop has them.
[*] -> [*]
word hab-read-ct
    form-gone
    tok-len @ 1 != if ret end
    tok @ u8@ dup 'i' < over 'k' > or if drop ret end
    'i' - 0 cli-n @ 1 - cgf-n @ 1 -
    let k found l i in
        while i cgf-floor @ >= do
            cgf i CtFrame.[] let b:CtFrame in
                b.w.addr WordFrame.def@ dup if BlockWord.isfor@ end l cli-floor @ >= and if
                    cli-stk@ l CtLoop.[] CtLoop.name_len@ 0 == if
                        b found!
                        k 0 == if break end
                        -1 k+!
                    end
                    -1 l+!
                end
            end
            -1 i+!
        end
        found if 1 found CtFrame.line@ found CtFrame.col@ hab-note end
    end
end

# The length of NAME in NAME@, NAME!, NAME+! or NAME-! (0: it is none).
[*, a:ptr | n:int] -> [* | len:int]
word hab-base
    let a n in
        n 2 < if 0 ret end
        a n + 1 - u8@ dup '@' == if drop n 1 - ret end
        '!' != if 0 ret end
        n 2 > and-if a n + 2 - u8@ is? ['+' | '-'] end if n 2 - else n 1 - end
    end
end

[* | n:int] -> [*]
word set-tok-len tok-len swap ! end

# NAME@, NAME!, NAME+! or NAME-! of a let name noted.
[*] -> [*]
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

# An unknown word (the token) was read in a definition.
[*] -> [*]
word hab-read
    form-gone
    tok @ tok-len @ let a n in
        n 1 == a u8@ ';' != and if a u8@ dup 'i' >= swap 'k' <= and if a u8@ 'i' - hab-loop end ret end
        a n + 1 - u8@ dup '!' == swap '@' == or if hab-local ret end
        hb-def @ cur-def@ == hb-end @ and if ret end
        a n hab-ends 2drop nip if
            a hb-end! n hb-endn! tok-line @ hb-line! tok-column hb-col! file@ hb-file! cur-def@ hb-def!
        end
    end
end

# ---- The words

# A word that writes a text, which is two cells.
[*, a:ptr | n:int] -> [* | bool]
word hab-writes-text? is? ["puts" | "eputs" | "write_buf" | "ewrite_buf"] end

# A word of fmt.sl that takes a text with % last.
[*, a:ptr | n:int] -> [* | bool]
word hab-formats? is? ["printf" | "sprintf" | "eprintf" | "dief"] end

# A word that ends or continues a block elsewhere: what to write (no texts for
# another; the fix may be none).
[*, a:ptr | n:int] -> [*, help:str | fix:str]
word hab-ends
    let a n in
        a u8@ dup 't' == over 'f' == or over 'e' == or over 'r' == or over 'u' == or over 'l' == or over '+' == or over 'a' == or over 's' == or swap ';' == or not if "" "" ret end
        a n match
            [";"] => "a word ends with `end`" "end"
            ["arena-scope"] => "'arena-scope' is defined in arena.sl: add `import arena.sl`" ""
            ["then"] => "an `if` ends with `end`" "end"
            ["switch"] => "a choice by a value is `5 match [1] => CODE [_] => CODE end`" ""
            ["endif"] => "an `if` ends with `end`" "end"
            ["fi"] => "an `if` ends with `end`" "end"
            ["except" | "rescue"] => "what is to be done with an error stands after the `catch` of a `try`: `try ... catch let e in e err_free end end`" ""
            ["finally"] => "what is to be done in any case is a `defer ... end` at the block's start" ""
            ["repeat"] => "`begin ... while ... repeat` is `while CONDITION do ... end`" ""
            ["until"] => "a `begin` loop ends with `again`, and `if break end` leaves it" ""
            ["loop"] => "a loop that counts is `N for i in ... end`" ""
            ["+loop"] => "a loop that counts is `N for i in ... end`" ""
            [_] => "" ""
        end
    end
end

# The , or | at a is in an effect written after the word's name, not above it:
# `word get [*, a:any | b:any] -> [* | n:int]`.
[* | a:ptr] -> [* | bool]
word hab-effect?
    let a in
        a addr-file dup 0 == if ret end
        File.start@ let from in
            a while dup from > and-if dup 1 - u8@ '\n' != end do 1 - end
            from!
            from a over - "word " text-starts? not if 0 ret end
            # (the [ right after the name, and a -> before its ])
            5 from+!
            while from a < and-if from u8@ ' ' != end do 1 from+! end
            while from a < and-if from u8@ ' ' == end do 1 from+! end
            from a < and-if from u8@ '[' == end not if 0 ret end
            from 1 +
            while dup u8@ dup ']' != swap dup '\n' != swap 0 != and and do
                dup u8@ '-' == if dup 1 + u8@ '>' == if drop 1 ret end end
                1 +
            end
            drop from 1 + u8@ '*' ==
        end
    end
end

# The ( at a begins `( a b -- c )`, as Forth has it: a -- before the ) on its line.
[* | a:ptr] -> [* | bool]
word hab-stack-comment?
    let a in
        a addr-file 0 == if 0 ret end
        while a u8@ is? [0 | '\n' | ')'] not do a u8@ '-' == and-if a 1 + u8@ '-' == end if 1 ret end 1 a+! end
        0
    end
end

# The help for a token that is no name, in the place of one after a `let`.
[*] -> [*]
word let-help
    "=" tok= if "the value stands before the `let`: `5 let x in ... end`" help+
    else "a name has letters, digits and `_`, and is none of the language's words; `in` ends the names" help+ end
end

# What a word of Forth or C is here: the help (none: "write `FIX`") and the
# text to write (either may be none; both: it is no such word).
[*, a:ptr | n:int] -> [*, help:str | fix:str]
word hab-word
    let a n in
        n 1 == if a u8@ dup ',' == swap '|' == or else a n ':' index_of_byte 0 >= a n "->" s= or kd-init a n kd-find-last-exact 0 >= or end if
            a hab-effect? if
                "an effect stands on the line above the word: `[*, a:int | b:int] -> [* | int]`" "" ret
            end
        end
        a n match
            ["->"] => "a value gets a name by a `let`: `5 let x in ... end`" ""
            ["="] => "`==` compares two values; a local or a global is set with its name and a `!`: `5 n!`" "=="
            ["==="] => "" "=="
            ["<>"] => "" "!="
            ["/="] => "`!=` asks whether two values differ; a local or a global is divided by `n 2 / n!`" "!="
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
            ["_"] => "in a `match`, a clause is `[_] => CODE`" ""
            ["=>"] => "`=>` stands after a clause's pattern in a `match`: `[1] => CODE`" ""
            ["execute"] => "" "call"
            ["div"] => "" "/"
            ["+="] => "a local or a global is added to by its name and `+!`: `1 n+!`" ""
            ["-="] => "a local or a global is taken from by its name and `-!`: `1 n-!`" ""
            ["--"] => "a comment goes from `#` to the end of its line; a local or a global goes down by one with `1 n-!`" "#"
            ["++"] => "a local or a global goes up by one with `1 n+!`" ""
            ["*=" | "%=" | "|=" | "&=" | "^=" | "<<=" | ">>="] => "a local or a global is read, changed and set again: `n 2 * n!`" ""
            ["concat" | "strcat" | "str_concat"] => "`str_cat` joins two texts (`import str.sl`)" "str_cat"
            ["len" | "length" | "size"] => "a text has its length on top (`\"abc\" nip`); `arr_len` is a list's, `da_len` a growing one's, `strlen` that of a text which ends with a 0" ""
            ["read_file" | "readfile" | "file_get_contents"] => "`\"a.txt\" file_read` gives the text and an error (`import fs.sl`)" "file_read"
            ["write_file" | "writefile"] => "`\"a.txt\" \"text\" file_write` gives an error, 0 for none (`import fs.sl`)" "file_write"
            ["append" | "push"] => "`l 5 da_push l!` puts a value at the end of a growing list (`import dyn_arr.sl`)" "da_push"
            ["to_string" | "to_str" | "tostring" | "itoa" | "str"] => "`int>str` makes a text of a number (`import str.sl`), `puti` writes one" "int>str"
            ["atoi" | "to_int" | "str>int" | "int"] => "`parse_int` reads the number in a text (`import str.sl`)" "parse_int"
            ["malloc"] => "`100 alloc` gives memory, `ADDRESS 100 free` gives it back" "alloc"
            ["open" | "fopen"] => "`file_read` and `file_write` read and write a whole file (`import fs.sl`)" ""
            ["file_exists" | "file_exists?" | "path_exists?" | "file?"] => "`exists?` says whether a file or a directory is there (`import fs.sl`)" ""
            ["putf" | "putfloat" | "print_float" | "f."] => "`fput` writes a float (`import float.sl`)" "fput"
            ["case"] => "a choice by a value is `5 match [1] => CODE [_] => CODE end`" ""
            ["negate"] => "" "neg"
            ["invert"] => "" "bnot"
            ["xor"] => "" "bxor"
            ["not=" | "ne"] => "" "!="
            ["char" | "[char]"] => "a character's number is written `'a'`" ""
            ["/mod" | "divmod"] => "`2dup / -rot %` leaves the quotient, and what is left over on top" ""
            ["?"] => "`COND if A else B end` leaves one of two values" ""
            ["lshift"] => "" "shl"
            ["rshift"] => "" "shr"
            ["return"] => "" "ret"
            ["elseif"] => "" "elif"
            ["elsif"] => "" "elif"
            ["True" | "TRUE"] => "true is 1, any number but 0" "1"
            ["False" | "FALSE"] => "false is 0" "0"
            ["true"] => "true is 1, any number but 0" "1"
            ["false"] => "false is 0" "0"
            ["null"] => "no address is 0" "0"
            ["NULL"] => "no address is 0" "0"
            ["nil"] => "no address is 0" "0"
            ["."] => "`puti` writes a number, `cr` a new line" "puti"
            ["emit"] => "`putc` writes a character" "putc"
            ["type"] => "`write_buf` writes a text" "write_buf"
            ["print" | "println" | "echo"] => "`\"text\" puts` writes a text and ends the line, `5 puti cr` a number" ""
            ["readline" | "read_line" | "readln" | "getline" | "gets" | "scanf" | "cin"] =>
                "a reader of bufio.sl gives the lines of the input: `0 4096 br_new let r in r br_line if puts else 2drop end r br_free end`" ""
            ["get"] => "`l 2 da_get` is a list's element, `1 arg` the program's first argument" ""
            ["println!" | "printf!" | "cout" | "console.log"] => "`\"text\" puts` writes a text and ends the line, `5 puti cr` a number" ""
            ["raise"] => "`-1 \"what is wrong\" err_new throw` ends the word with an error" ""
            ["import"] => "an import stands outside the words: at the start of the file" ""
            ["recurse"] => "a word calls itself by its name" ""
            [";"] => "nothing stands between words but a blank; a definition ends with `end`" ""
            [","] => "values stand beside each other with a blank between them: `[ 1 2 3 ]`" ""
            ["("] =>
                a hab-stack-comment? if "what a word takes and leaves stands above it: `[* | n:int] -> [* | int]`" else "a comment goes from `#` to the end of its line" end ""
            ["//"] => "a comment goes from `#` to the end of its line" "#"
            ["\\"] => "a comment goes from `#` to the end of its line" "#"
            ["/*"] => "a comment goes from `#` to the end of its line" ""
            [_] => a n hab-ends
        end
    end
end

# The fix of the ; that ends the `:` definition at p, in the text of the token's
# file: an end.
[* | p:ptr] -> [*]
word hab-semi
    tl-file@ File.end@ tl-line @
    let p e line in
        p 1 +
        while dup e < do
            dup u8@
            let q c in
                c '\n' == if 1 line+! end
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

# A number outside a definition (the token): Forth's `5 constant five`.
[*] -> [*]
word hab-constant
    tl-file@ File.end@ tok @ tok-len @ + let e p in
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

# `const N = 5` (the token is the 5): no = there.
[*] -> [*]
word hab-const-is
    tok @ tl-file@ File.start@ let p from in
        while p from > and-if p 1 - u8@ '\n' != end do -1 p+! end
        p tok @ hint-token let a z in
            a z over - "const" s= not if ret end
            z tok @ hint-token let na nz in
                nz tok @ hint-token let ea ez in
                    ea ez over - "=" s= ez tok @ hint-token nip tok @ == and not if ret end
                    ct-tb-n @ let s in
                        "a constant is written without a `=`: `const " tb-append na nz over - tb-append ' ' tb-byte tok @ tok-len @ tb-append '`' tb-byte
                        s tb-take str-text help+
                    end
                    tl-line @ ea col-of tok @ ea - "" fix+
                end
            end
        end
    end
end

[*] -> [* | help:str]
word hab-global
    "global" find-name if "" else "a variable is written `global NAME`: add `import lang/gvars.sl`" end
end

# The language's word that this one is in capitals ("": none).
[*, a:ptr | n:int] -> [*, word:ptr | n:int]
word hab-small
    let a n in
        n 1 < if "" ret end
        a u8@ is? ['A'..'Z'] not if "" ret end
        "word inline import const struct macro global end if else elif for while do begin again let in match ret break continue try catch defer "
        let w wn in
            while wn 0 > do
                w wn ' ' index_of_byte let k in
                    a n w k lc-is? if w k ret end
                    k 1 + w+! k 1 + neg wn+!
                end
            end
        end
        ""
    end
end

# The same for what stands outside a definition.
[*, a:ptr | n:int] -> [*, help:str | fix:str]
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
            ["create" | "buffer:" | "allot"] => "room for bytes is `sized_global NAME BYTES`, for one value `global NAME` (`import lang/gvars.sl`)" ""
            ["="] => "a constant is written `const N 5`; a global is 0 at first, and is set in a word: `5 n!`" ""
            ["print" | "println" | "echo" | "if" | "while" | "return"] => "what a program does stands in a word, and it starts in `main`: `word main ... end`" ""
            ["include" | "use" | "using" | "from"] => "" "import"
            [";"] => "an import, a const and a global end with their line: no `;` there" ""
            ["require"] => "" "import"
            ["("] => "a comment goes from `#` to the end of its line; what a word takes and leaves is written above it: `[* | n:int] -> [* | r:int]`" ""
            ["//"] => "a comment goes from `#` to the end of its line" "#"
            ["\\"] => "a comment goes from `#` to the end of its line" "#"
            ["--"] => "a comment goes from `#` to the end of its line" "#"
            ["/*"] => "a comment goes from `#` to the end of its line" ""
            [_] => a n hab-small dup if "L2's words are written in small letters" 2swap else 2drop "" "" end
        end
    end
end

# The help and the fix of a word at that place (line 0: not in the message's
# file).
[*, help:str, fix:str, line:int, col:int | len:int] -> [* | told:bool]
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

# The name of a word that was called so (no name: it is no such word); what a
# call gets before and after it to do as it did, and what else has changed ("":
# nothing).
[*, a:ptr | n:int] -> [*, new:str, before:str, after:str | note:str]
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

# Of a word whose last two inputs have changed places.
[* | order:str] -> [*, before:str, after:str | note:str]
word hab-turned
    ct-tb-n @ let order ordern s in
        ", and its last two inputs have changed places: " tb-append order ordern tb-append
        "swap " "" s tb-take str-text
    end
end

# Of a word that left its container under what it gives.
[* | inputs:int] -> [*, before:str, after:str | note:str]
word hab-takes 2 == if "over swap " else "2 pick -rot " end "" ", and takes its container" end

# Of a word that took its container.
[* | after:str] -> [*, before:str, after:str | note:str]
word hab-keeps let a n in "" a n ", and leaves its container" end end

# The same for the words of a container that is made (`make NAME Vec(int)`): it
# has the new one then.  A Queue's NAME.set (it has a push_front) takes the
# index first since ever; a StrMap (it has no __in?) has a key of two cells.
[*, a:ptr | n:int] -> [*, new:str, before:str, after:str | note:str]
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

[*, a:ptr, n:int | tail:str] -> [* | joined:str]
word hab-joined
    ct-tb-n @ let a n t tn s in
        a n tb-append t tn tb-append
        s tb-take str-text
    end
end

# What stands at that place of the file: 1 the word, 2 the word after an & (its
# address), 0 another text (a macro made the word).
[*, a:ptr, n:int, line:int | col:int] -> [* | found:int]
word hab-there?
    let a n line col in
        line 0 <= if 0 ret end
        file@ 0 == if 0 ret end
        file@ File.path@ file@ File.path_len@ line source-line not if 2drop 0 ret end
        2dup col 1 - cp-offset let t tn i in
            i 0 < if 0 ret end
            0 i tn < and-if t i + u8@ '&' == end if drop 1 end
            let amp in
                i amp + n + tn > if 0 ret end
                t i amp + + n a n s= not if 0 ret end
                amp i 0 > and-if t i + 1 - u8@ '&' == end or if 2 else 1 end
            end
        end
    end
end

# The help for a word's older name, with the fix where a call of it stands.
[*, a:ptr, n:int, line:int | col:int] -> [* | told:bool]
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

# What was noted of the word: at that place in the text, else the last of the
# name (0: nothing).
[*, a:ptr | n:int] -> [* | note:HabitNote]
word hab-find
    0 let a n found in
        hb-n @ for i in
            hb-tab@ i HabitNote.[] let h:HabitNote in
                h.tok@ a == if h ret end
                h.tok@ h.len@ a n s= if h found! end
            end
        end
        found
    end
end

# The help for i in a `for` without a name.
[*, h:HabitNote | line:int] -> [*]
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

# The kind of the top cell the word leaves, by its effect (0: not known).
[* | e:Entry] -> [* | kind:int]
word hab-leaves
    let e:Entry in
        kd-init
        e fx-read
        fx-ok @ fx-out @ 0 > and not if 0 ret end
        fx-outa @ if
            fx-outa @ dup fx-outn @ + let from to in
                to
                while dup from > and-if dup 1 - u8@ dup '|' == swap ',' == or not end do 1 - end
                while dup to < and-if dup u8@ ':' != end do 1 + end
                # (NAME:KIND, an :asm word's NAME:KIND:REGISTER)
                dup to >= if drop 0 ret end
                1 + dup
                while dup to < and-if dup u8@ dup 32 > swap ':' != and end do 1 + end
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

# The same where NAME is a word.  What a word gives may be no address: a guess.
[*, a:ptr, n:int, e:Entry, line:int | col:int] -> [* | told:bool]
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

# The word NAME! of a global (0: none).
[*, a:ptr | n:int] -> [* | set:Entry]
word hab-setter
    ct-tb-n @ let a n s in
        a n tb-append '!' tb-byte
        s tb-take str-text find-name
    end
end

# Whether the struct has the field that the path (`at`, `at.x`, `[i].x`) begins with.
[*, struct:int, path:ptr | n:int] -> [* | bool]
word hab-has-field?
    let st p n in
        0 let m in
            while m n < and-if p m + u8@ dup '.' == swap '[' == or not end do 1 m+! end
            m not if 1 ret end
            st sr-ent StructRec.count@ for i in
                st sr-ent StructRec.first@ i + sf-ent let f:FieldRec in f.name@ f.name_len@ p m s= if 1 ret end end
            end
        end
        0
    end
end

# NAME.field@ of a global, a const or a word that gives a struct's address: only a let
# name has its fields after a dot.
[*, a:ptr, n:int, line:int | col:int] -> [* | told:bool]
word hab-field
    0 0 let a n line col e:Entry k in
        a n '.' index_of_byte let dot in
            dot 1 < dot n 2 - > or if 0 ret end
            a dot find-name e!
            e not if 0 ret end
            a dot hab-setter let set:Entry in
                set if
                    # (the kind it takes: untyped ones have none)
                    set kf-of dup 100 < if drop else as Sig let g:Sig in g.ins@ 1 == if g 0 kf-cell SigCell.kind@ k! end end end
                else e hab-leaves k! end
                k if k kc-root k! end
                k and-if k kd-ent Kind.struct@ end not if 0 ret end
                k kd-name sr-find let st in
                    st 0 >= if
                        a dot + 1 + a n hab-base dup not if drop n end dot - 1 - let f fn in
                            st f fn hab-has-field? not if
                                ct-tb-n @ let s in
                                    "the struct '" tb-append k kd-name tb-append "' has no field '" tb-append f fn tb-append "'" tb-append
                                    st sr-tb-fields
                                    s tb-take str-text help+
                                end
                                1 ret
                            end
                        end
                    end
                end
                ct-tb-n @ let s in
                    a dot tb-append set if '@' tb-byte end ' ' tb-byte k kd-name tb-append a dot + n dot - tb-append
                    s tb-take str-text
                end
                let r rn in
                    ct-tb-n @ let s in
                        "only a `let` name has its fields after a dot: write `" tb-append r rn tb-append '`' tb-byte
                        s tb-take str-text
                    end
                    r rn line col n hab-tell
                end
            end
        end
    end
end

# NAME@ of a let name: what to write.
[*, a:ptr, n:int, line:int | col:int] -> [*]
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

# `."` of Forth: the text and a word that writes it, when it stands there.
[*, line:int | col:int] -> [* | told:bool]
word hab-dot
    let line col in
        line 0 <= if 0 ret end
        file@ File.path@ file@ File.path_len@ line source-line not if 2drop 0 ret end
        2dup col 1 - cp-offset let a n i in
            i a+! n i - n!
            n 3 < if 0 ret end
            a 2 ".\"" s= not if 0 ret end
            2 while dup n < and-if a over + u8@ '"' != end do 1 + end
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

# `&&` is there (it is read as the address of `&`).
[*, line:int | col:int] -> [* | bool]
word hab-and?
    let line col in
        line 0 <= if 0 ret end
        file@ File.path@ file@ File.path_len@ line source-line not if 2drop 0 ret end
        2dup col 1 - cp-offset let a n i in
            n i - 2 < if 0 else a i + 2 "&&" s= end
        end
    end
end

# A `(` right after a name: a call as other languages write it.
[*, line:int | col:int] -> [* | bool]
word hab-call?
    let line col in
        line 0 <= col 2 < or if 0 ret end
        file@ File.path@ file@ File.path_len@ line source-line not if 2drop 0 ret end
        2dup col 1 - cp-offset let a n i in
            i 1 < i n >= or if 0 else a i + 1 - u8@ dup is_alnum? swap is? ['_' | '?' | '!'] or end
        end
    end
end

# A `=` right after the name that begins the line: `x = 5`, as other languages write it.
[*, line:int, col:int | n:int] -> [* | bool]
word hab-set?
    let line col len in
        line 0 <= col 1 < or if 0 ret end
        file@ File.path@ file@ File.path_len@ line source-line not if 2drop 0 ret end
        2dup col cp-offset let a n i in
            a n + let e in
                a e hint-token drop a i + 1 - != if 0 ret end
                a i + 1 - len + e hint-token over - "=" s=
            end
        end
    end
end

# The start of the line that starts the word the text at a is in (the file's, when none does).
[*, a:ptr | from:ptr] -> [* | p:ptr]
word hab-word-start
    let a from in
        a let p in
            begin
                while p from > and-if p 1 - u8@ '\n' != end do -1 p+! end
                p a over - "word " text-starts? or-if p from <= end if p ret end
                -1 p+!
            again
        end
    end
end

# A name that stands after the word's own on its line, as parameters do elsewhere:
# `word add a b`.
[*, a:ptr | n:int] -> [* | bool]
word hab-parameter
    let a n in
        a addr-file dup 0 == if ret end
        File.start@ let from in
            a from hab-word-start let p in
                p a over - "word " text-starts? not if 0 ret end
                p while dup u8@ dup '\n' != swap 0 != and do 1 + end
                let e in
                    p 5 + e hint-token nip p!
                    0 let there in
                        begin
                            p e hint-token p! let t in
                                p t == if there ret end
                                # (code on that line: it is no list of names)
                                t u8@ dup is_alpha? swap '_' == or not if 0 ret end
                                t p over - "end" s= if 0 ret end
                                a n t p over - s= if 1 there! end
                            end
                        again
                    end
                end
            end
        end
    end
end

# The help for an `else` (the token) with no `if` before it, after a `then`.
[*] -> [*]
word hab-then
    tok @ addr-file dup if
        File.start@ let from in
            tok @ dup from hab-word-start let e p in
                while p e < do
                    p e hint-token let t z in
                        t z over - "then" s= if "`then` is no word here, what an `if` asks stands before it: `5 3 > if ... else ... end`" help+ ret end
                        z t == if 1 p+! else z p! end
                    end
                end
            end
        end
    else drop end
end

# The name of a `for` or a `let` of the same word that ended before the name at a
# in the file's text: where that `for` or `let` stands (0: there is none).
[*, a:ptr | n:int] -> [* | at:ptr]
word hab-ended
    let a n in
        a addr-file dup 0 == if ret end
        File.start@ let from in
            a from hab-word-start 0 0 0 let p found at names in
                while p a < do
                    p u8@ let c in
                        c '#' == if while p a < and-if p u8@ '\n' != end do 1 p+! end
                        elif c '"' == if 1 p+! while p a < and-if p u8@ '"' != end do p u8@ '\\' == if 2 else 1 end p+! end 1 p+!
                        elif c 33 < if 1 p+!
                        else
                            p a hint-token let t e in
                                t e over - let w:str in
                                    w "let" s= w "for" s= or if t at! 0 names!
                                    elif w "in" s= if names if at found! end 0 at! 0 names!
                                    elif at if
                                        w w ':' index_of_byte dup 0 < if drop w.len end nip a n s= if 1 names! end
                                    end
                                end
                                e p!
                            end
                        end
                    end
                end
                found
            end
        end
    end
end

# `p.x@` of a let name without a type, where a struct has such a field.
[*, a:ptr | n:int] -> [* | told:bool]
word hab-untyped
    let a n in
        a n '.' index_of_byte let dot in
            dot 1 < dot n 2 - > or if 0 ret end
            a dot hab-ended not if 0 ret end
            a dot + 1 + a n hab-base dup not if drop n end dot - 1 - let f fn in
                sr-n @ let st in
                    while st 0 > do
                        -1 st+!
                        st f fn hab-has-field? if
                            ct-tb-n @ let s in
                                st sr-ent let r:StructRec in
                                    "'" tb-append a dot tb-append "' has no type here, and so no fields: `let " tb-append a dot tb-append ":" tb-append
                                    r.name@ r.name_len@ tb-append " in` makes it a " tb-append r.name@ r.name_len@ tb-append
                                end
                                s tb-take str-text help+
                            end
                            1 ret
                        end
                    end
                end
            end
        end
        0
    end
end

# The help for a name that is known no more.
[*, a:ptr, n:int | at:ptr] -> [*]
word hab-ended-tell
    let a n at in
        ct-tb-n @ let s in
            "'" tb-append a n tb-append "' is a name of the `" tb-append at 3 tb-append "` at " tb-append
            at addr-file at file-line-of tb-dec ":" tb-append at col-of tb-dec
            ", known up to that one's `end`" tb-append
            s tb-take str-text help+
        end
    end
end

[*, a:ptr | n:int] -> [* | bool]
word hab-hex?
    let a n in
        n for i in a i + u8@ dup is_digit? swap 32 bor 'a' - 6 u< or not if 0 ret end end
        n 0 >
    end
end

# `s.length` where s is a name here.
[*, a:ptr | n:int] -> [* | told:bool]
word hab-length
    let a n in
        a n '.' index_of_byte let dot in
            dot 1 < if 0 ret end
            a dot + 1 + n dot - 1 - match ["length" | "size" | "count" | "length()" | "len()"] => [_] => 0 ret end
            a dot find-name if 0 ret end
            ct-tb-n @ let s in
                "`" tb-append a dot tb-append ".len` is a text's length, `" tb-append a dot tb-append " arr_len` a list's, `" tb-append
                a dot tb-append " da_len` a growing one's" tb-append
                s tb-take str-text help+
            end
        end
        1
    end
end

# The operator another language writes between its two values that begins there: its length
# (0: none) and what it is here.
[*, a:ptr | n:int] -> [*, n:int, op:ptr | op-n:int]
word hab-operator
    let a n in
        n 1 > if
            a 2 match
                ["=="] => 2 "==" ret  ["!="] => 2 "!=" ret  ["<="] => 2 "<=" ret  [">="] => 2 ">=" ret
                ["&&"] => 2 "and" ret  ["||"] => 2 "or" ret  ["<<"] => 2 "shl" ret  [">>"] => 2 "shr" ret
                ["**"] => 2 "ipow" ret  ["//"] => 2 "/" ret
                [_] =>
            end
        end
        a 1 match
            ["+"] => 1 "+" ["-"] => 1 "-" ["*"] => 1 "*" ["/"] => 1 "/" ["%"] => 1 "%" ["<"] => 1 "<" [">"] => 1 ">"
            ["&"] => 1 "band" ["|"] => 1 "bor" ["^"] => 1 "bxor" ["="] => 1 "=" [_] => 0 ""
        end
    end
end

# A number, a word or a name of a `let`.
[*, a:ptr | n:int] -> [* | bool]
word hab-value?
    let a n in n 0 <= if 0 elif a n num-text? if 1 elif a n find-name if 1 else a n hab-ended 0 != end end
end

# `x*2`: what stands between blanks is one word here.
[*, a:ptr, n:int, line:int | col:int] -> [* | told:bool]
word hab-infix
    let a n line col in
        n 1 - for i in
            i 0 == if continue end
            a i + n i - hab-operator let on op opn in
                on 0 == or-if a i hab-value? not end or-if a i + on + n i - on - hab-value? not end if continue end
                a i + on + n i - on - let b bn in
                    ct-tb-n @ let s in
                        op opn "=" s= if b bn tb-append ' ' tb-byte a i tb-append '!' tb-byte
                        else a i tb-append ' ' tb-byte b bn tb-append ' ' tb-byte op opn tb-append end
                        s tb-take str-text
                    end
                end
                let r rn in
                    ct-tb-n @ let s in
                        "words have blanks between them, and what one takes stands before it: `" tb-append r rn tb-append '`' tb-byte
                        s tb-take str-text r rn line col a n cp-count hab-tell ret
                    end
                end
            end
        end
        0
    end
end

# A name that was defined with a `:` or the like at its end: `const N: 5`.
[*, a:ptr | n:int] -> [* | told:bool]
word hab-glued
    let a n in
        ct-tb-n @ let s in
            a n tb-append ':' tb-byte
            s tb-take str-text let w:str in
                w find-name 0 == if 0 ret end
                "the name is defined as '" tb-append w tb-append "': a name goes up to the next blank, so nothing may stand at its end" tb-append
                s tb-take str-text help+
            end
        end
        1
    end
end

# The help for an unknown word at that place of the file (line 0: run by
# compile-time code), if it is one of those here.
[*, a:ptr, n:int, line:int | col:int] -> [* | told:bool]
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
        a n "(" s= and-if line col hab-call? end if "what a word takes stands before it, without brackets: `\"hi\" puts`, `1 2 add`" "" line col 1 hab-tell ret end
        n 3 > and-if a u8@ is_digit? a n ".." has-text? and end if "`10 for i in ... end` counts from 0 to 9, `2 5 range i in ... end` from 2 to 4" "" line col n hab-tell ret end
        n 2 > and-if a n + 2 - 2 2dup "++" s= -rot "--" s= or end if
            ct-tb-n @ let s in
                "`1 " tb-append a n 2 - tb-append a n + 1 - u8@ tb-byte "!` " tb-append
                a n + 1 - u8@ '+' == if "adds one to " else "takes one from " end tb-append a n 2 - tb-append
                s tb-take str-text "" line col 1 hab-tell ret
            end
        end
        line col n hab-set? if "a value gets a name by a `let`, and stands before it: `5 let x in ... end`; `6 x!` changes it" "" line col n hab-tell ret end
        line and-if a n hab-parameter end if "what a word takes is on the stack: its effect stands on the line above, `[*, a:int | b:int] -> [* | int]`, and `let a b in ... end` names it" help+ 1 ret end
        n 1 > and-if a u8@ '$' == end and-if a 1 + n 1 - hab-hex? end if
            ct-tb-n @ let s in "0x" tb-append a 1 + n 1 - tb-append s tb-take str-text "" 2swap line col n hab-tell ret end
        end
        a n hab-length if 1 ret end
        a n hab-glued if 1 ret end
        a n line col hab-infix if 1 ret end
        # (typographic quotes)
        n 2 > and-if a u8@ 0xe2 == end and-if a 1 + u8@ 0x80 == end and-if a 2 + u8@ is? [0x98..0x9f] end if "a text stands in plain quotes: `\"text\"`" help+ 1 ret end
        n 1 > and-if a u8@ '!' == end and-if a 1 + n 1 - hab-value? end if
            ct-tb-n @ let s in a 1 + n 1 - tb-append " not" tb-append s tb-take str-text "" 2swap line col n hab-tell ret end
        end
        a n hab-small dup if "L2's words are written in small letters" 2swap line col n hab-tell ret end 2drop
        a n "." s= if line col hab-dot if 1 ret end end
        a n "&" s= if line col hab-and? if "" "and" line col 2 hab-tell ret end end
        a n "-!" s= if "`+!` adds to the cell at an address: `ADDR n neg +!` takes from it; a local or a global is taken from by its name, `1 n-!`" "" line col 2 hab-tell ret end
        # (`+!` of something else is no access of a `+`)
        a u8@ dup is_alpha? swap '_' == or if a n hab-base else 0 end dup if a swap find-name end let e in
            e if a n e line col hab-word-access if 1 ret end end
        end
        a n hab-word line col a n cp-count hab-tell if 1 ret end
        a n line col hab-field if 1 ret end
        line if a n hab-untyped if 1 ret end end
        line if a n hab-ended dup if a n rot hab-ended-tell 1 ret end drop end
        kd-init
        a n kd-find-last-exact let k in
            k 0 >= and-if k kd-ent Kind.struct@ end if
                ct-tb-n @ let s in
                    "'" tb-append a n tb-append "' is a struct, and no word: `" tb-append a n tb-append ".size alloc` gives the memory for one, and `let p:" tb-append
                    a n tb-append " in` says that an address is one's" tb-append
                    s tb-take str-text help+
                end
                1 ret
            end
        end
        a n line col hab-elsewhere
    end
end

# The name another language has for what a word does here.
[*, a:ptr, n:int, line:int | col:int] -> [* | told:bool]
word hab-elsewhere
    let a n line col in a n habit-of let w:str file:str what:str in
        what nip 0 == if 0 ret end
        ct-tb-n @ let s in
            w nip if "`" tb-append w tb-append "` " tb-append end
            what tb-append
            # (not when it is there already)
            file nip if w find-name 0 == else 0 end if " (`import " tb-append file tb-append "`)" tb-append end
            s tb-take str-text help+
        end
        # (a guess: what the word takes may stand in another order there)
        w nip line 0 > and col 0 > and if line col a n cp-count w 0 fix-as+ end
        1
    end end
end

# A word an enum, bits or variant type has beside its members'.
[*, a:ptr | n:int] -> [* | bool]
word hab-enum-own?
    match ["count" | "name" | "all" | "bit" | "size" | "free" | "tag"] => 1 [_] => 0 end
end

# A name of letters, digits and `_` only (no `NAME@`, no `NAME.size`).
[*, a:ptr | n:int] -> [* | bool]
word hab-plain?
    let a n in
        n for i in a i + u8@ dup is_alnum? swap '_' == or not if 0 ret end end
        n 0 >
    end
end

# TYPE.NAME of an enum, bits or variant type (lang/enum.sl) that has no such member:
# those it has.
[*, a:ptr | n:int] -> [* | told:bool]
word hab-member
    let a n in
        a n '.' index_of_byte let dot in
            dot 1 < dot n 2 - > or if 0 ret end
            kd-init
            a dot kd-find-last-exact dup 0 < if drop 0 ret end
            kd-ent Kind.struct@ if 0 ret end
            ct-tb-n @ let s in
                a dot tb-append ".count" tb-append
                s tb-take str-text find-name not if 0 ret end
            end
            ct-tb-n @ 0 let s k in
                "'" tb-append a dot tb-append "' has no '" tb-append a dot + 1 + n dot - 1 - tb-append "': it has " tb-append
                nwords @ for i in
                    dict i Entry.[] let e:Entry in
                        e.name_len@ dot 1 + > and-if e.name@ a dot 1 + memcmp 0 == end if
                            e.name@ dot + 1 + e.name_len@ dot - 1 - let m mn in
                                m mn hab-plain? and-if m mn hab-enum-own? not end if
                                    k 12 == if ", ..." tb-append elif k 12 < if k if ", " tb-append end m mn tb-append end
                                    1 k+!
                                end
                            end
                        end
                    end
                end
                s tb-take str-text k if help+ 1 else 2drop 0 end
            end
        end
    end
end

# What is left to say of an unknown name that is like none: one that begins as a number,
# and one that is read or written as a variable (`5 x !`).
[*, a:ptr | n:int] -> [*]
word hab-last
    let a n in
        n 1 > and-if a u8@ is_digit? end if
            "a number is written `10`, `0xff`, `0b101` or `0o17`, a float `1.5`; a name begins with no digit" help+ ret
        end
        a addr-file let f:File in
            f 0 == or-if a u8@ dup is_alpha? swap '_' == or not end if ret end
            a n + f.end@ hint-token over - let op:str in
                op "!" s= op "+!" s= or op "@" s= or not if ret end
                ct-tb-n @ let s in
                    "there is no variable '" tb-append a n tb-append "': a local gets its name by a `let` (`5 let " tb-append a n tb-append
                    " in ... end`, set by `6 " tb-append a n tb-append "!`), a global is written `global " tb-append a n tb-append
                    "` (lang/gvars.sl)" tb-append
                    s tb-take str-text help+
                end
            end
        end
    end
end

# The word an unknown name is near to, or what is left to say of it.
[*, a:ptr | n:int] -> [*]
word hab-near
    2dup hab-member if 2drop ret end
    hp-n @ let a n helps in a n did-you-mean hp-n @ helps == if a n hab-last end end
end

# ---- An import that is not found

global in-name              # the file's name looked for (its `.sl` added when it has none)
global in-namen
global in-best              # the nearest one, its length and distance, and whether
global in-bestn             # another is as near
global in-dist
global in-tie

# The files of the directory da/sub.
[*, da:ptr, dn:int, sub:ptr | subn:int] -> [*]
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

# A file there: the nearest so far, if it is one.
[*, a:ptr | n:int] -> [*]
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

# The library's file for what other languages call a file so ("": none).
[*, a:ptr | n:int] -> [* | file:str]
word import-other
    match
        ["string.sl" | "strings.sl" | "string" | "strings"] => "str.sl"
        ["stdio.sl" | "stdio" | "io.sl" | "io" | "console.sl"] => "stdlib.sl"
        ["vector.sl" | "vector" | "vec.sl" | "array.sl" | "list.sl"] => "dyn_arr.sl"
        ["map.sl" | "map" | "dict.sl" | "hash_map.sl"] => "hashmap.sl"
        ["thread.sl" | "thread"] => "threads.sl"
        ["random.sl" | "random"] => "rand.sl"
        ["http.sl" | "http" | "web.sl" | "web"] => "web/server.sl"
        ["args.sl" | "getopt.sl"] => "argparse.sl"
        [_] => ""
    end
end

# The help for an import (the token) that is found nowhere: the file of the
# places looked in whose name is nearest.
[*] -> [*]
word import-near
    tok @ tok-len @ 2dup dir-length
    let a n d in
        n d == n d - 60 > or if ret end
        a n import-other let other:str in
            other.len if
                ct-tb-n @ let s in
                    "the library has that in '" tb-append other tb-append "': `import " tb-append other tb-append '`' tb-byte
                    s tb-take str-text help+
                end
                ret
            end
        end
        512 halloc in-best! 0 in-bestn! 0 in-tie!
        ct-tb-n @ let s in
            a d + n d - tb-append
            n 3 > and-if a n + 3 - 3 ".sl" s= end not if ".sl" tb-append end
            s tb-take str-text in-namen! in-name!
        end
        in-namen @ 3 - 3 / 1 max 3 min in-dist!
        a u8@ '/' == if "" a d in-dir
        else
            file@ if file@ File.path@ dup file@ File.path_len@ dir-length a d in-dir end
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

# The option nearest to an unknown one (its name, up to a =), "" for none or
# for two as near.
[*, a:ptr | n:int] -> [*, b:ptr | m:int]
word option-near
    2dup '=' index_of_byte dup 0 >= if nip else drop end
    options_names
    let a n names in
        n 4 < if "" ret end
        n 3 / 3 min 1 + "" 0
        let best ba bn tie in
            names strlist_len for i in
                names i strlist_get let s t in
                    a n s t best osa let d in
                        d best < if d best! s ba! t bn! 0 tie!
                        elif d best == bn 0 != and if 1 tie! end
                    end
                end
            end
            tie if "" else ba bn end
        end
    end
end

# A definition whose blocks do not close, or a word in it that is none: when
# the definition has a word that ends a block elsewhere (`then`), and it is
# unknown, that is the error.
[*] -> [*]
word hab-end-fail cur-def@ hab-end-fail-in end

[* | def:ptr] -> [*]
word hab-end-fail-in
    hb-end @ 0 == if drop ret end
    hb-def @ != if ret end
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
