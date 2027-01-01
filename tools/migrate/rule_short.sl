# tools/migrate/rule_short - the rules short, else-if and foreach (a part of
# tools/migrate/main.sl).

# ---------------------------------------------------------------------------
#  The rule short: `A if B else 0 end` as `A and-if B end`
# ---------------------------------------------------------------------------
#
# short_circuit.sl's and-if and or-if name what `A if B else 0 end` and
# `A if 1 else B end` do: B runs only when A holds, or only when it does not.
# The code made is the same.  The rule rewrites those that are conditions;
# one that gives a value (`n if n 1 - else 0 end`) stays an if.  It is a
# condition when
#
#   - what follows its `end` asks only whether it is 0: `if`, `do`, `not`,
#     `and`, `or`, `and-if`, `or-if`, `0 ==`, `0 !=`; or an `else`, `elif` or `end` of an if or
#     a let or with block around it that is itself followed so; or
#   - B ends with a word that leaves a flag: a comparison, `not`, `and`, `or`, a
#     name that ends with `?`, a word whose effect calls its one result
#     a flag (`-> [* | found:flag]`; the comments of the files and of the
#     stdlib are read), a 0 or 1 after other code, or a block that is such a
#     condition.
#
# Those followed by neither are listed with -v.  An elif's if and a chain
# stay, and so does one with a comment between `else`, `0` and `end`.  A file
# changed gets `import lang/short_circuit.sl` after its imports, when it has none.

global sc_flags:Map(str int)    # the words whose result is a flag
global sc_close:List(int)       # per token: the token that ends its block (an if's end), -1
global sc_else:List(int)        # per if: its one else, -1: none, -2: it has an elif
global sc_open:List(int)        # per end: the token that opened its block, -1
global sc_in:List(int)          # per token: the opener of the block around it, -1
global sc_openers:Map(str int)  # the words that open blocks, the files' and the stdlib's

# The line is neither empty nor a comment.
[* | line:str] -> [* | bool]
word sc-code? dup 0 > if drop u8@ '#' != else 2drop 0 end end

# The words whose comment `#NAME [...] -> [* | X:flag]`, or whose effect
# `[...] -> [* | bool]`, gives one result, a flag.
[* | text:str] -> [*]
word sc-comments
    let a n in
        # (an effect that leaves one flag: the next word's)
        0 0 let i flag in
            while i n < do
                i let j in
                    while j n < and-if a j + u8@ 10 != end do 1 j+! end
                    a i + j i - trim let la ln in
                        ln 0 > and-if la u8@ '[' == end if
                            la ln "-> " last_index_of let k in
                                k 0 >= if la k + 3 + ln k - 3 - let ra rn in
                                    ra rn "[* | " starts_with? ra rn "bool]" ends_with? and flag!
                                end else 0 flag! end
                            end
                        elif flag la ln sc-code? and if
                            la ln split_ws let ws in
                                0 let k in
                                    while k ws strlist_len < do
                                        ws k strlist_get let w wn in
                                            w wn is? ["word" | ":asm"] if
                                                k 1 + ws strlist_len < if sc_flags@ ws k 1 + strlist_get 1 smap_set sc_flags! end
                                                0 flag! break
                                            end
                                        end
                                        1 k+!
                                    end
                                end
                                ws strlist_free
                            end
                        end
                    end
                    i n < and-if a i + u8@ '#' == end if
                        a i + 1 + j i - 1 - let la ln in
                            0 let k in
                                while k ln < and-if la k + u8@ 32 > end do 1 k+! end
                                k 0 > if
                                    la ln "-> [* | " index_of let r in
                                        r 0 > if
                                            la r + 8 + ln r - 8 - let ra rn in
                                                ra rn ":flag]" index_of 0 > ra rn ',' index_of_byte 0 < and ra rn "flag" streq or if
                                                    sc_flags@ la k 1 smap_set sc_flags!
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    j 1 + i!
                end
            end
        end
    end
end

[* | path:str] -> [*]
word sc-scan-file file_read 0 == if 2dup sc-comments str_free else 2drop end end

[*, path:str | type:int] -> [*]
word sc-walked
    drop 2dup ".sl" ends_with? if sc-scan-file else 2drop end
end

# The block openers, and the words that leave a flag: the files' and those of
# the stdlib (of L2_ROOT, else of the installation this program is in).
[*] -> [*]
word sc-prepare
    lt-prepare lt_open@ sc_openers!
    64 smap_new sc_flags!
    in_reals@ strlist_len for i in in_reals@ i strlist_get sc-scan-file end
    "L2_ROOT" getenv over 0 > and not if 2drop "/proc/self/exe" realpath ignore path_dir path_dir end "stdlib" path_join
    q( sc-walked ) walk ignore
end

# A cell for each token.
[* | value:int] -> [* | table:ptr]
word sc-table ntoks 1 + da_new ntoks 1 + for 1 pick da_push end nip end

# The blocks of the file: sc_close, sc_else, sc_open, sc_in.
[*] -> [*]
word sc-blocks
    -1 sc-table sc_close! -1 sc-table sc_else! -1 sc-table sc_open! -1 sc-table sc_in!
    # (pend: per block, an elif whose if comes next; the last cell: outside all)
    64 da_new 0 sc-table -1 let st pend top in
        ntoks for i in
            sc_in@ i top da_set_at
            i tok-code? if
                i "word" tok= i ":asm" tok= or if st da_clear drop -1 top!
                elif i "end" tok= i "again" tok= or if
                    top 0 >= if
                        sc_close@ top i da_set_at
                        sc_open@ i top da_set_at
                        st da_pop top! drop
                    end
                elif i "elif" tok= if
                    top 0 >= if sc_else@ top -2 da_set_at pend top 1 da_set_at end
                elif i "else" tok= if
                    top 0 >= if sc_else@ top da_get -1 == if sc_else@ top i da_set_at end end
                elif i "if" tok= if
                    top 0 >= and-if pend top da_get end if pend top 0 da_set_at
                    else st top da_push st! i top! end
                elif i lt-opener? i "and-if" tok= or i "or-if" tok= or if
                    st top da_push st! i top!
                end
            end
        end
        st da_free pend da_free
    end
end

# Token i is one of the names (a blank between two).
[*, i:int | names:str] -> [* | bool]
word sc-word-in?
    let i a n in
        i ntoks < and-if i tok-code? end not if 0 ret end
        i tok-text let t tn in
            0 let k in
                while k n < do
                    k let j in
                        while j n < and-if a j + u8@ 32 != end do 1 j+! end
                        a k + j k - t tn streq if 1 ret end
                        j 1 + k!
                    end
                end
            end
        end
        0
    end
end

# What follows the `end` at token e asks only whether the cell is 0.
[* | e:int] -> [* | bool]
word sc-tested?
    1 + let n in
        n "if do not and or and-if or-if" sc-word-in? if 1 ret end
        n "0" gv= n 1 + "== !=" sc-word-in? and if 1 ret end
        n "else elif end" sc-word-in? not if 0 ret end
        sc_in@ n da_get let o in
            o 0 < if 0 ret end
            o "and-if or-if" sc-word-in? if 1 ret end
            o "if" tok= n "end" tok= o "let with" sc-word-in? and or if
                sc_close@ o da_get dup 0 >= if sc-tested? else drop 0 end
            else 0 end
        end
    end
end

[* | i:int] -> [* | bool]
word sc-literal? "0 1" sc-word-in? end

# The code from token from to last leaves a flag.
[*, from:int | last:int] -> [* | bool]
word sc-flag?
    let from last in
        last from < if 0 ret end
        last tok-code? not if 0 ret end
        last sc-literal? if last from > ret end
        last "== != < > <= >= u< u> u<= u>= f== f!= f< f> f<= f>= not and or" sc-word-in? if 1 ret end
        last "end" tok= if
            sc_open@ last da_get let o in
                o from < if 0 ret end
                o "and-if or-if" sc-word-in? if 1 ret end
                o "let with" sc-word-in? if o last 1 - sc-flag? ret end
                o "if" tok= not if 0 ret end
                sc_else@ o da_get let el in
                    el 0 < if 0 ret end
                    # (each way: a flag, or a 0 or 1 alone)
                    o 1 + el 1 - 2dup == if drop sc-literal? else sc-flag? end
                    and-if el 1 + last 1 - 2dup == over sc-literal? and if 2drop 1 else sc-flag? end end
                end
            end
            ret
        end
        last tok-text let a n in
            n 1 > if a n + 1 - u8@ '?' == if 1 ret end end
            sc_flags@ a n smap_contains?
        end
    end
end

# The if at token i, rewritten when it is a condition of either form.
[* | i:int] -> [*]
word sc-if
    let i in
        sc_close@ i da_get sc_else@ i da_get let e el in
            e 0 < el 0 < or if ret end
            i 1 + el 1 - el 1 + e 1 - let b be c ce in
                c ce == c "0" tok= and b be <= and b be == b sc-literal? and not and if
                    el c gv-tight? c e gv-tight? and not if i "a comment beside its `else 0 end`" sc-note ret end
                    b be sc-flag? e sc-tested? or if
                        i tok-off 2 "and-if" "A if B else 0 end -> A and-if B end" edit
                        el tok-off e tok-off over - "" "(its else 0)" edit
                    else i "a value, or no flag that is known: `if ... else 0 end` stays" sc-note end
                elif b be == b "1" tok= and c ce <= and c ce == c sc-literal? and not and if
                    i b gv-tight? b el gv-tight? and not if i "a comment beside its `if 1 else`" sc-note ret end
                    c ce sc-flag? e sc-tested? or if
                        i tok-off el tok-off 4 + over - "or-if" "A if 1 else B end -> A or-if B end" edit
                    else i "a value, or no flag that is known: `if 1 else ... end` stays" sc-note end
                end
            end
        end
    end
end

# One left as it is (told with -v).
[*, i:int | why:str] -> [*]
word sc-note
    o_verbose @ if rot tok-off -rot undecided else 2drop drop end
end

# The import, when the file has none: after the imports it begins with, else
# above its first code.
[*] -> [*]
word sc-import
    -1 let at in
        ntoks for i in
            i "import cimport" sc-word-in? if
                i 1 + ntoks < if i 1 + tok-text "short_circuit.sl" ends_with? if ret end end
                i in-ifdef? not if i at! end
            elif i "word :asm const macro inline struct" sc-word-in? at 0 >= and if
                # (the ones further down are not where a reader looks)
                at tok-off sc-line-after "import lang/short_circuit.sl
" "import lang/short_circuit.sl" edit-at-line
                ret
            end
        end
        at 0 >= if at tok-off sc-line-after else cur_lines@ 0 tok-off line-of 1 - da_get end
        "import lang/short_circuit.sl
" "import lang/short_circuit.sl" edit-at-line
    end
end

# Where the line after the offset's starts.
[* | offset:int] -> [* | offset:int]
word sc-line-after
    cur-text let o a n in
        while o n < and-if a o + u8@ 10 != end do 1 o+! end
        o 1 + n min
    end
end

# The text put in there.
[*, offset:int, text:str | what:str] -> [*]
word edit-at-line let o t tn w wn in o 0 t tn w wn edit end end

# The rule short on the file being migrated.
[*] -> [*]
word sc-file
    ntoks 0 == if ret end
    # (its own if or its own and-if, or a program without the stdlib, whose
    # words short_circuit.sl needs)
    ntoks for i in
        i "control-override" tok= i "control.sl" tok= or i "core/control.sl" tok= or if ret end
        i 0 > if i 1 - "word macro :asm" sc-word-in? i "if else end and-if or-if dup swap @ !" sc-word-in? and if ret end end
    end
    sc_openers@ lt_open! sc-blocks
    nedits ntoks for i in i "if" tok= if i sc-if end end
    nedits < if sc-import end
    sc_close@ da_free sc_else@ da_free sc_open@ da_free sc_in@ da_free
end

# ---------------------------------------------------------------------------
#  The rule else-if: else A if ... end end as elif A if ... end
# ---------------------------------------------------------------------------
#
# What the lint else-if tells: `else A if B end end` is `elif A if B end`, when
# the if and its end are the last of the else's code and A has no if in it (an
# elif's own is the first).  The rule short leaves many: before it, A had one.
# The `end` that goes is the outer if's.  An if on a later line than its else
# stays, as the lint lets it.

# The else at token j.
[* | j:int] -> [*]
word ei-else
    let j in
        sc_in@ j da_get let x in
            x 0 < or-if x "if" tok= not end if ret end
            sc_close@ x da_get j 1 + let e k in
                e 0 < if ret end
                while k e < and-if k tok-code? not or-if k "if" tok= not end end do 1 k+! end
                k e == or-if sc_in@ k da_get x != sc_close@ k da_get 1 + e != or end if ret end
                cur_text @ j tok-off + k tok-off j tok-off - 10 index_of_byte 0 >= if ret end
                j tok-off 4 "elif" "else A if B end end -> elif A if B end" edit
                e tok-off e tok-off 3 + let from to in
                    while from 0 > and-if cur_text @ from + 1 - u8@ ' ' == end do -1 from+! end
                    # (alone on its line: the line; the first of it: the blanks after it)
                    from 0 > and-if cur_text @ from + 1 - u8@ 10 == end if
                        to cur_text_n @ >= or-if cur_text @ to + u8@ 10 == end if 1 to+!
                        else
                            e tok-off from!
                            while to cur_text_n @ < and-if cur_text @ to + u8@ ' ' == end do 1 to+! end
                        end
                    end
                    from to cur_text_n @ min over - "" "(the outer if's end)" edit
                end
            end
        end
    end
end

[*] -> [*]
word ei-prepare sc_openers@ 0 == if lt-prepare lt_open@ sc_openers! end end

[*] -> [*]
word ei-file
    ntoks 0 == if ret end
    sc_openers@ lt_open! sc-blocks
    ntoks for j in j "else" tok= if j ei-else end end
    sc_close@ da_free sc_else@ da_free sc_open@ da_free sc_in@ da_free
end

# ---------------------------------------------------------------------------
#  The rule foreach: one loop for every list
# ---------------------------------------------------------------------------

[*] -> [*]
word fe-prepare end

# What the loop word was for, as code before `foreach` ("": another word).
[* | word:str] -> [* | type:str]
word fe-before
    let w:str in
        w match
            ["da_foreach"] => "as List "
            ["strlist_foreach"] => "as List(str) "
            ["foreach_gen"] => "dup as Gen "
            [_] =>
                # (`Points.foreach`)
                w ".foreach" ends_with? and-if w.ptr u8@ is? ['A'..'Z'] end if
                    "as " w.ptr w.len 8 - str_cat " " str_cat
                else "" end
        end
    end
end

[*] -> [*]
word fe-file
    ntoks for i in
        i tok-text fe-before let before:str in
            before.len and-if i fe-code? end if
                before "foreach" str_cat i tok-text " as foreach" str_cat let new:str what:str in
                    i tok-off i tok-len new what edit
                    new str_free what str_free
                end
            end
        end
    end
end

# The token is code, and no word is defined under its name there.
[* | i:int] -> [* | bool]
word fe-code?
    let i in
        i i tok-text tok= and-if i 0 == or-if i 1 - "word" tok= i 1 - "macro" tok= or not end end
    end
end
