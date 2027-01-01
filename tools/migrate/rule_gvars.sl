# tools/migrate/rule_gvars - the rule gvars: a global's stores as its NAME! and NAME+!
# words (a part of tools/migrate/main.sl).

#
# gvars.sl gives each `global NAME` and `sized_global NAME BYTES` the words
# NAME! ([* | v:any] -> [*], stores v) and NAME+! ([* | n:int] -> [*], adds n).
# The rule writes
#
#   NAME swap !               as  NAME!
#   NAME NAME @ N + !         as  N NAME+!     (N a number; with -, -N)
#   NAME @ N + NAME swap !    as  N NAME+!
#   NAME CODE !               as  CODE NAME!
#
# CODE pushes one cell and takes none: numbers, character literals, G @ for
# such a global G, and + - * band bor bxor shl shr between them.  NAME is
# one the file declares, outside quotations and macro bodies, that nothing
# else in it defines or binds (a word, a local, a parameter), and whose
# NAME! and NAME+! the file does not define; a file that defines swap, !,
# @, + or - is left as it is.  The tokens of a pattern have only white
# space between them.

global g_ok         # the file's globals the rule takes (a smap)
global g_bad        # the names the file defines or binds (a smap)
global g_mac        # per token: 1 in a macro's body or parameters

# tok=, and 0 past the last token.
[*, i:int, addr:ptr | len:int] -> [* | bool]
word gv=
    let i a n in
        i ntoks < if i a n tok= else 0 end
    end
end

# Token i's text is a name the file defines or binds.
[* | i:int] -> [*]
word gv-bad
    dup tok-code? if g_bad @ swap tok-text 1 smap_set g_bad! else drop end
end

# g_mac: the tokens from each `macro` to its `;`, its name and parameters
# bound (g_bad).
[*] -> [*]
word gv-mark-macros
    ntoks 1 + da_new
    ntoks for 0 da_push end
    g_mac!
    0
    let i in
        while i ntoks < do
            i "macro" tok= if
                i 1 + ntoks < if i 1 + gv-bad end
                i 2 + "(" gv= if
                    i 3 +
                    let j in
                        while j ntoks < and-if j ")" tok= not end do
                            j gv-bad 1 j+!
                        end
                    end
                end
                begin
                    i ntoks >= if break end
                    g_mac @ i 1 da_set_at
                    i ";" tok= if break end
                    1 i+!
                again
            end
            1 i+!
        end
    end
end

# g_ok and g_bad from the file's tokens.
[*] -> [*]
word gv-scan
    64 smap_new g_ok! 64 smap_new g_bad!
    gv-mark-macros
    0
    let inwith in
        ntoks for i in
            i tok-code? g_mac @ i da_get 0 == and if
                i "with" tok= if 1 inwith! end
                i "in" tok= if
                    0 inwith!
                    i 0 > if i 1 - gv-bad end
                else
                    inwith if i "with" tok= not if i gv-bad end end
                end
                i 1 + ntoks < if
                    i "word" tok= i ":asm" tok= or i "const" tok= or
                    i "let" tok= or i "struct" tok= or i "extern" tok= or
                    i "enum" tok= or i "field" tok= or
                    if i 1 + gv-bad end
                    i "global" tok= i "sized_global" tok= or if
                        i 1 + tok-kind Kind.plain == if
                            g_ok @ i 1 + tok-text 1 smap_set g_ok!
                        end
                    end
                end
            end
        end
    end
end

# Whether token i names a global the rule takes.
[* | i:int] -> [* | bool]
word gv-global?
    let i in
        i ntoks >= if 0 ret end
        i tok-kind Kind.plain == not if 0 ret end
        g_mac @ i da_get if 0 ret end
        g_ok @ i tok-text smap_contains? not if 0 ret end
        g_bad @ i tok-text smap_contains? if 0 ret end
        64 strbuf_new i tok-text strbuf_append "!" strbuf_append
        let sb in
            g_bad @ sb strbuf_data sb strbuf_len smap_contains?
            sb "+" strbuf_append drop
            g_bad @ sb strbuf_data sb strbuf_len smap_contains? or
            sb strbuf_free
        end
        not
    end
end

# Whether token i is a number (decimal or 0x hex, maybe negative).
[* | i:int] -> [* | bool]
word gv-number?
    let i in
        i ntoks >= if 0 ret end
        i tok-kind Kind.plain == not if 0 ret end
        i tok-text
        let a n in
            n 0 > and-if a u8@ '-' == end if 1 a+! -1 n+! end
            n 0 == if 0 ret end
            n 2 > and-if a n "0x" starts_with? end if
                2
                let k in
                    while k n < do
                        a k + u8@
                        let c in
                            c is? ['0'..'9' | 'a'..'f' | 'A'..'F']
                            not if 0 ret end
                        end
                        1 k+!
                    end
                end
                1 ret
            end
            n for j in j a swap + u8@ dup '0' < swap '9' > or if 0 ret end end
            1
        end
    end
end

# Whether only white space is between tokens i and j (i < j), no comment.
[*, i:int | j:int] -> [* | bool]
word gv-tight?
    let i j in
        i tok-off i tok-len + j tok-off
        let s e in
            while s e < do
                cur_text @ s + u8@ lx-space? not if
                    cur_text @ s + u8@ 10 != if 0 ret end
                end
                1 s+!
            end
        end
        1
    end
end

# Whether tokens i to j are each code, outside macros, and tight.
[*, i:int | j:int] -> [* | bool]
word gv-run-tight?
    let i j in
        i
        let k in
            while k j <= do
                k ntoks >= if 0 ret end
                k tok-code? k tok-kind Kind.char == or not if 0 ret end
                g_mac @ k da_get if 0 ret end
                k j < if k k 1 + gv-tight? not if 0 ret end end
                1 k+!
            end
        end
        1
    end
end

# Whether token i is one of the two-cell operators CODE may hold.
[* | i:int] -> [* | bool]
word gv-binop?
    let i in
        i "+" gv= i "-" gv= or i "*" gv= or i "band" gv= or
        i "bor" gv= or i "bxor" gv= or i "shl" gv= or i "shr" gv= or
    end
end

# The `!` that ends the CODE starting at token i (it pushes one cell, takes
# none), or -1.
[* | i:int] -> [* | j:int]
word gv-code-end
    let i in
        0 i
        let d k in
            while k ntoks < k i 12 + < and do
                k "!" gv= if d 1 == k i > and if k else -1 end ret end
                k gv-number? k tok-kind Kind.char == or if
                    1 d+! 1 k+!
                elif k gv-global? and-if k 1 + "@" gv= end if
                    1 d+! 2 k+!
                elif k gv-binop? if
                    d 2 < if -1 ret end
                    -1 d+! 1 k+!
                else
                    -1 ret
                end
            end
            -1
        end
    end
end

# The number's text negated (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word gv-neg
    let a n in
        n 0 > and-if a u8@ '-' == end if
            a 1 + n 1 - str_copy
        else
            "-" a n str_cat
        end
    end
end

# The tokens from i to the `!` after op (the + or - after the number, the
# global at token name) made `N NAME+!`.
[*, i:int, name:int | op:int] -> [*]
word gv-incr
    let i nm op in
        op 1 - tok-text op "-" gv= if gv-neg else str_copy end
        let na nn in
            64 strbuf_new na nn strbuf_append " " strbuf_append
            nm tok-text strbuf_append "+!" strbuf_append strbuf_detach
            let ta tn in
                i tok-off
                op 1 + dup tok-off swap tok-len + i tok-off -
                ta tn "NAME NAME @ N + ! -> N NAME+!" edit
                ta tn str_free
            end
            na nn str_free
        end
    end
end

# The patterns tried at token i: an edit made, the token after it; else
# i + 1.
[* | i:int] -> [* | next:int]
word gv-at
    let i in
        i gv-global? not if i 1 + ret end
        # NAME @ N + NAME swap !
        i 1 + "@" gv= i 2 + gv-number? and
        i 3 + "+" gv= i 3 + "-" gv= or and
        i 4 + ntoks < and if
            i 4 + tok-text i tok-text streq
            i 5 + "swap" gv= and i 6 + "!" gv= and
            i i 6 + gv-run-tight? and
            if
                64 strbuf_new i 2 + tok-text i 3 + "-" gv= if gv-neg else str_copy end
                let na nn in na nn strbuf_append na nn str_free end
                " " strbuf_append i tok-text strbuf_append "+!" strbuf_append strbuf_detach
                let ta tn in
                    i tok-off i 6 + tok-off 1 + i tok-off -
                    ta tn "NAME @ N + NAME swap ! -> N NAME+!" edit
                    ta tn str_free
                end
                i 7 + ret
            end
        end
        # NAME swap !
        i 1 + "swap" gv= i 2 + "!" gv= and i i 2 + gv-run-tight? and if
            64 strbuf_new i tok-text strbuf_append "!" strbuf_append strbuf_detach
            let ta tn in
                i tok-off i 2 + tok-off 1 + i tok-off - ta tn "NAME swap ! -> NAME!" edit
                ta tn str_free
            end
            i 3 + ret
        end
        # NAME NAME @ N + !
        i 5 + ntoks < if
            i 1 + tok-text i tok-text streq i 1 + tok-code? and
            i 2 + "@" gv= and i 3 + gv-number? and
            i 4 + "+" gv= i 4 + "-" gv= or and i 5 + "!" gv= and
            i i 5 + gv-run-tight? and
            if i i i 4 + gv-incr i 6 + ret end
        end
        # NAME CODE !
        i 1 + gv-code-end
        let j in
            j 0 > and-if i j gv-run-tight? end if
                i tok-off i 1 + tok-off i tok-off - "" "NAME CODE ! -> CODE NAME!" edit
                64 strbuf_new i tok-text strbuf_append "!" strbuf_append strbuf_detach
                let ta tn in
                    j tok-off 1 ta tn "NAME CODE ! -> CODE NAME!" edit
                    ta tn str_free
                end
                j 1 + ret
            end
        end
        i 1 +
    end
end

[*] -> [*]
word gv-prepare end

# The rule gvars on the file being migrated.
[*] -> [*]
word gv-file
    gv-scan
    g_bad @ "swap" smap_contains? g_bad @ "!" smap_contains? or
    g_bad @ "@" smap_contains? or g_bad @ "+" smap_contains? or g_bad @ "-" smap_contains? or
    g_ok @ smap_len 0 == or
    not if
        0
        let i in
            while i ntoks < do i gv-at i! end
        end
    end
    g_ok @ smap_free g_bad @ smap_free g_mac @ da_free
end
