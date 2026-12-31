# The rule "types" of tools/migrate/main.sl: the built-in types' names of today, and `type`
# in place of `kind`.  flag is bool; a byte in a cell is an int; a word's address
# (WordAddr) is a ptr.
#
# The names are looked for where a type stands: `NAME:flag`, `as flag`,
# `field NAME flag`, `kind NAME flag`, in the code, in strings (code a program
# makes) and in Markdown files.  The effects are the rule "effects"'s.

# A byte of a name.
import lang/short_circuit.sl
[* | c:int] -> [* | bool]
word ty-name?
    let c in c is_alnum? c '_' == or c '-' == or c '?' == or c '!' == or c '.' == or c '$' == or c ')' == or end
end

# The file's byte at o; 0 outside of it.
[* | o:int] -> [* | c:int]
word ty-at let o in o cur_text_n @ u< if cur_text @ o + u8@ else 0 end end end

[* | o:int] -> [* | o:int]
word ty-blanks let o in while o ty-at ' ' == do 1 o+! end o end end

# Where the blanks before o start.
[* | o:int] -> [* | o:int]
word ty-back let o in while o 1 - ty-at ' ' == do -1 o+! end o end end

# Where the name that ends at o starts.
[* | o:int] -> [* | o:int]
word ty-start let o in while o 1 - ty-at ty-name? do -1 o+! end o end end

[* | o:int] -> [* | o:int]
word ty-end let o in while o ty-at ty-name? do 1 o+! end o end end

[*, from:int, to:int | s:str] -> [* | bool]
word ty-is? let from to s:str in cur_text @ from + to from - s streq end end

# It is a field's type: `field NAME TYPE`.
[* | from:int] -> [* | bool]
word ty-field?
    ty-back dup ty-start let to s in
        s ty-back dup ty-start let to2 s2 in
            s to < s2 to2 < and and-if s2 to2 "field" ty-is? end
        end
    end
end

# The name of today for the old name of a type; "" for another word.
[*, from:int | to:int] -> [* | now:str]
word ty-now
    let from to in
        cur_text @ from + to from -
        match ["flag"] => "bool" ["byte"] => "int" ["WordAddr"] => from ty-field? if "ptr(... -> ...)" else "ptr" end [_] => "" end
    end
end

# The ( at i starts code with its effect: `NAME:(`, `ptr(`, `field NAME (`.
[* | i:int] -> [* | bool]
word ty-code-bracket?
    let i in
        i 1 - ty-at ':' == i 1 - ty-at 'r' == or if 1 ret end
        i ty-field?
    end
end

# It stands in an effect, `[* | flag]`, or in code of one, `(int -> flag)` (on one line).
[* | at:int] -> [* | bool]
word ty-in-effect?
    let at in
        0 let depth in
            at 1 - let i in
                begin
                    i ty-at let c in
                        c 0 == c '\n' == or c '"' == or if 0 ret end
                        c ']' == c ')' == or if 1 depth+! end
                        c '[' == c '(' == or if
                            depth 0 != if -1 depth+!
                            # (a round bracket of prose is none)
                            # (a side: `[*, a | b]`)
                            elif c '[' == i 1 + ty-at '*' == and if 1 ret
                            elif c '[' == i ty-code-bracket? or if break end
                        end
                    end
                    -1 i+!
                again
                # (from the bracket to the one that closes it)
                0 depth!
                begin
                    i ty-at let c in
                        c 0 == c '\n' == or if 0 ret end
                        c '-' == i 1 + ty-at '>' == and depth 1 == and if 1 ret end
                        c '[' == c '(' == or if 1 depth+! end
                        c ']' == c ')' == or if -1 depth+! end
                        depth 0 == if 0 ret end
                    end
                    1 i+!
                again
            end
        end
    end
end

# It is a cell's type in `kind NAME (int int)`.
[* | from:int] -> [* | bool]
word ty-in-cells?
    1 -
    let i in
        while i ty-at let c in c ty-name? c ' ' == or end do -1 i+! end
        i ty-at '(' == not if 0 ret end
        i ty-back dup ty-start let to s in
            s to < not if 0 ret end
            s ty-back dup ty-start let to2 s2 in s2 to2 "kind" ty-is? s2 to2 "type" ty-is? or end
        end
    end
end

# What stands after a field's type stands there: `*`, a count, a comment, the next
# field, the end.
[* | o:int] -> [* | bool]
word ty-field-end?
    let o in
        o ty-at '*' == if 1 ret end
        o ty-blanks let p in
            p ty-line-end? if 1 ret end
            p ty-at '0' - 10 u< if 1 ret end
            p p ty-end "end" ty-is? p p ty-end "field" ty-is? or p p ty-end "at" ty-is? or
        end
    end
end

# A type stands there.
[* | from:int] -> [* | bool]
word ty-place?
    let from in
        from 1 - ty-at ':' == if from 2 - ty-at ty-name? ret end
        from ty-end let e in
            # (a name before its type, `flag:ptr`, and not a type before its register)
            e ty-at ':' == and-if e 1 + dup ty-end over - swap cur_text @ + swap me-register? not end if 0 ret end
        end
        from ty-in-effect? if 1 ret end
        from ty-in-cells? if 1 ret end
        from ty-back from == if 0 ret end
        from ty-back dup ty-start let to s in
            s to "as" ty-is? if 1 ret end
            s ty-back dup ty-start let to2 s2 in
                s to < s2 to2 < and and-if
                    s2 to2 "field" ty-is? if from ty-end ty-field-end? ret end
                    s2 to2 "kind" ty-is? s2 to2 "type" ty-is? or
                end
            end
        end
    end
end

# The code on the line ends at o (in a string: of the line, or with the string).
[* | o:int] -> [* | bool]
word ty-line-end?
    ty-blanks let o in
        o ty-at let c in
            c 0 == c '\n' == or c '#' == or c '"' == or c '`' == or c '\\' == or
        end
    end
end

# The word kind there defines a type: `kind NAME BASE`, at the end of its line.
[*, from:int | to:int] -> [* | bool]
word ty-kind?
    let from to in
        from to "kind" ty-is? not if 0 ret end
        # (a local or a field of this name)
        from ty-back from 1 - ty-at let b c in
            c ' ' == c '\n' == or c '"' == or c '`' == or c 0 == or c 'n' == or not if 0 ret end
            b ty-start b "field" ty-is? b ty-start b "as" ty-is? or if 0 ret end
        end
        to ty-blanks dup to == if drop 0 ret end
        dup ty-end let n ne in
            n ne == if 0 ret end
            n ty-at '0' - 10 u< if 0 ret end
            ne ty-blanks let p in
                p ne == if 0 ret end
                p ty-at '(' == if
                    while p ty-at dup ')' != swap 0 != and do 1 p+! end
                    p 1 + ty-line-end? ret
                end
                p ty-end let e in
                    p e == if 0 ret end
                    # (`error` may follow)
                    e ty-blanks dup ty-end let q qe in q qe "error" ty-is? if qe e! end end
                    e ty-line-end? not if 0 ret end
                    # (a program's own word may stand there too: kind X puts)
                    p ty-at is_upper?
                    cur_text @ p + p ty-end p - match
                        ["int" | "ptr" | "str" | "float" | "any" | "flag" | "byte" | "WordAddr" | "bool"] => 1
                        [_] => 0
                    end or
                end
            end
        end
    end
end

[*] -> [*]
word types-prepare end

[*] -> [*]
word types-file
    0 let o in
        while o cur_text_n @ < do
            o ty-at is_alpha? if
                o ty-end let e in
                    # (`flag?`, `a.flag` are other words; a point may end a sentence)
                    while e o > and-if e 1 - ty-at dup '.' == swap ')' == or end do -1 e+! end
                    o e ty-now let now:str in
                        now.len and-if o ty-place? end if
                            64 strbuf_new cur_text @ o + e o - strbuf_append " -> " strbuf_append now strbuf_append let what in
                                o e o - now what strbuf_str edit
                                what strbuf_free
                            end
                        elif o e ty-kind? if
                            o 4 "type" "kind -> type" edit
                        end
                    end
                    e o 1 + max o!
                end
            # (an escape's letter in a string starts no word)
            else o ty-at '\\' == if 2 else 1 end o+! end
        end
    end
end
