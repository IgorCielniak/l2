# What a library that makes definitions from others needs of l2s (template.sl):
# the definitions of a block, the comment above a token, the
# definition being read, tokens put in the input as an expansion of a name,
# and a documentation for a word compile-time code makes.

# ---- The definition being read ----------------------------------------------

# ct-parser-definition [*] -> [* | name:any]: the definition the parser is in, nil
# at the top level.
import lang/short_circuit.sl
[*] -> [*]
word b-parser-definition
    cur-def@
    let d:Entry in
        d 0 == d top-entry @ == or if 7 0 cpush ret end
        d.name@ d.name_len@
        let a n in
            a n "__l2s_top_" starts? if 7 0 else 1 a n ct-str end cpush
        end
    end
end

# ---- The tokens of a block of definitions -----------------------------------

# The forms ct-parser-register-definition-form declared: a smap from the word
# a form starts with to four cells, its declaration and that one's length (0:
# an eval that failed declared it), and the text last made for it and its
# length (declared again after such an eval, it is that one), "enum", "enum NAME end" or
# "stack NAME:KIND >NAME NAME>".
global df-names

# The declaration of the form that starts with that word (len 0: none).
[*, addr:ptr | n:int] -> [*, decl:ptr | len:int]
word form-of
    let a n in
        # (the compiler's own that is one)
        a n "type" s= if "type NAME" ret end
        df-names @ 0 == if 0 0 ret end
        df-names @ a n smap_find if dup @ swap 8 + @ ret end drop
        # (ALIAS.stack, of a library imported as ALIAS)
        n while dup 0 > and-if dup 1 - a + u8@ '.' != end do 1 - end
        let k in
            k 0 > k n < and if df-names @ a k + n k - smap_find if dup @ swap 8 + @ ret end drop end
        end
        0 0
    end
end

# The first of the words the text starts with.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word form-word
    let a n in
        a n 32 index_of_byte dup 0 < if drop n end
        a swap
    end
end

# A form's declaration noted (keep?: an eval that fails takes it back).
[*, addr:ptr, n:int | keep?:bool] -> [*]
word form-declare
    let a n keep in
        df-names @ 0 == if 8 smap_new df-names! end
        df-names @ a n form-word smap_find not if
            drop 32 halloc dup 32 0 fill-bytes
            df-names @ a n form-word 3 pick smap_set drop
        end
        let cell in
            keep if cell ev-keep-cell cell 8 + ev-keep-cell end
            cell @ cell 8 + @ a n s= not if
                cell 16 + @ cell 24 + @ a n s= not if
                    n halloc dup a swap n copy-bytes
                    cell 16 + swap ! cell 24 + n !
                end
                cell cell 16 + @ ! cell 8 + n !
            end
        end
    end
end

# The token starts a definition that lists names up to its first `end`.
[*] -> [* | bool]
word df-lists?
    "struct" tok= "cstruct" tok= or "cunion" tok= or if 1 ret end
    tok @ tok-len @ form-of
    let a n in
        n 0 == if 0 ret end
        a n 32 index_of_byte 0 < if 1 ret end
        n 4 > and-if a n + 4 - 4 " end" s= end
    end
end

# ct-parser-register-definition-form [* | form:any] -> [*]
[*] -> [*]
word b-definition-form
    "ct-parser-register-definition-form" "form" cpop-nonempty str-text
    let a n in
        a n 32 index_of_byte 0 >= if
            a n " NAME" text-find 0 < a u8@ 32 == or if
                "[ct-argument-invalid] ct-parser-register-definition-form: a form is its word alone or its word, NAME and the names it makes: \"stack NAME >NAME NAME>\"" fail-tok
            end
        end
        a n 1 form-declare
    end
end

# ---- The names those forms define -------------------------------------------
#
# A file's names get their prefixes (private names, import ... as and only: see
# ns-names) in its text, before it is read: so before the libraries it imports
# are, and the forms these declare are looked for in their texts when a name
# depends on it, each text once.

global form-all     # the names not private count too (the text has an import ... only)
global form-looks   # looking for declarations in the texts to be imported
global form-seen    # those looked at (a smap, by device and inode)
global form-text    # the last text whose imports were looked at

# The declarations written in the text: a string right before the word that
# takes it.
[*, start:ptr | end:ptr] -> [*]
word form-texts
    "ct-parser-register-definition-form"
    3 pick
    let p e wa wn lo in
        begin
            p e over - wa wn text-find dup 0 < if drop break end
            p +
            let k in
                k wn + p!
                k 3 - lo >= and-if k 1 - u8@ 32 == k 2 - u8@ '"' == and end if
                    k 2 -
                    let q in
                        while q lo > and-if q 1 - u8@ dup '"' != swap '\n' != and end do -1 q+! end
                        k 2 - q > q lo > and and-if q 1 - u8@ '"' == end if q k 2 - q - 0 form-declare end
                    end
                end
            end
        again
    end
end

# That file was read, or is being read.
[*, dev:int | ino:int] -> [* | bool]
word form-imported?
    let dev ino in
        nfiles @ for
            nfiles @ r@ - files entry
            let f:File in f.dev@ dev == f.ino@ ino == and if 1 ret end end
        end
        0
    end
end

# The word run on the text of the open file, with it as the file (start and
# end given): its text is after the others' only then.  Closes it.
[*, path:ptr, n:int, fd:int | what:ptr] -> [*]
word form-read
    src-free @ file@
    let a n fd what start of in
        begin
            fd src-free @ 1048576 syscall.read
            dup 0 > if src-free @ + src-free swap ! else drop break end
        again
        fd syscall.close drop
        File.size ct-alloc
        let f:File in
            f File.size 0 fill-bytes
            a f.path! n f.path_len! start f.start! f file-raw-none src-free @ f.end!
            file f !
        end
        start src-free @ what call
        file of ! src-free start !
    end
end

# The declarations in the text and in the files it imports, those that were
# not read, and theirs.
[*, start:ptr | end:ptr] -> [*]
word form-ahead
    let p e in
        p e form-texts
        while p e < do
            p e over - '\n' index_of_byte dup 0 < if drop e else p + 1 + end
            let nl in
                while p nl < and-if p u8@ dup ' ' == swap '\t' == or end do 1 p+! end
                p 7 + nl < and-if p 6 "import" s= p 6 + u8@ 33 < and end if p 6 + nl form-import end
                nl p!
            end
        end
    end
end

# form-ahead of the file the import whose path is after p reads.
[*, p:ptr | e:ptr] -> [*]
word form-import
    alias-next drop over - tok @ tok-len @
    let a n ot on in
        n 2 > and-if a u8@ '"' == end if 1 a+! -2 n+! end
        n 0 <= if ret end
        tok a ! tok-len n !
        find-import
        tok ot ! tok-len on !
        16 ct-alloc
        let pa pn fd key in
            fd 0 < if ret end
            fd statbuf syscall.fstat drop
            key statbuf Stat.dev@ ! key 8 + statbuf Stat.ino@ !
            form-seen @ key 16 smap_find nip key @ key 8 + @ form-imported? or if
                fd syscall.close drop ret
            end
            form-seen @ key 16 1 smap_set drop
            pa pn fd &form-ahead form-read
        end
    end
end

# The declaration of the form that starts with that word, looked for in the
# files the text imports, once for the text (len 0: none).
[*, start:ptr, end:ptr, a:ptr | n:int] -> [*, decl:ptr | len:int]
word form-look
    let s e a n in
        s form-text @ == if 0 0 ret end
        # (not a word there is, a form of the compiler's or the preprocessor's)
        a n find-name if 0 0 ret end
        tok @ tok-len @
        let ot on in
            tok a ! tok-len n !
            top-stop? "define" tok= or "ifdef" tok= or "ifndef" tok= or
            tok ot ! tok-len on !
        end
        if 0 0 ret end
        s form-text!
        form-seen @ 0 == if 8 smap_new form-seen! end
        form-looks @ 1 form-looks!
        s e form-ahead
        form-looks!
        a n form-of
    end
end

# The names the form at s..t of the text lo..e defines, added (private?: in a
# private block): the one its declaration has NAME for, a struct's name (its
# words are NAME.MEMBER), and those made from it.
[*, lo:ptr, e:ptr, s:ptr, t:ptr | private?:int] -> [*]
word form-names
    let lo e s t open in
        t e alias-next
        let s2 t2 nm in
            # (a string: `import-json "x.json" as NAME`)
            nm if 1 elif s2 e < if s2 u8@ '"' == else 0 end not if ret end
            t s2 e ns-same-line? not if ret end
            s2 t2 over - "end" s= if ret end
            s t over - form-of
            dup 0 == if
                open alias-len @ or form-all @ or s2 t2 over - "__" starts? or if
                    2drop lo e s t over - form-look
                end
            end
            dup if t e open form-add else 2drop end
        end
    end
end

# form-names' for the declaration, the form's word ending at t.
[*, decl:ptr, len:int, t:ptr, e:ptr | private?:int] -> [*]
word form-add
    0 0
    let d dn t e open a n in
        # (the form's word)
        d dn form-word nip dup d+! dn swap - dn!
        begin
            while dn 0 > and-if d u8@ 32 == end do 1 d+! -1 dn+! end
            dn 0 <= if break end
            d dn form-word 2dup "NAME" text-find
            let w wn at in
                wn d+! dn wn - dn!
                n 0 == if
                    # (a token of the form before the name, or the name)
                    t e alias-next
                    let s2 t2 nm in
                        t s2 e ns-same-line? not if ret end
                        t2 t!
                        at 0 >= if
                            nm not if ret end
                            s2 a! t2 s2 - n!
                            wn 4 > and-if w 4 + u8@ ':' == end if
                                # (NAME:KIND, in the text one word)
                                a n ':' index_of_byte
                                let k in
                                    k 0 > if
                                        a n 0 add-aname a n "__" starts? open or ns-mark
                                        k n!
                                    end
                                end
                            end
                            a n "__" starts? open or open!
                            a n 1 add-aname open ns-mark
                        end
                    end
                elif at 0 >= if
                    ct-tb-n @
                    let b in
                        w at tb-append a n tb-append w at + 4 + wn at - 4 - tb-append
                        b tb-take str-text 0 add-aname open ns-mark at ns-derived
                    end
                end
            end
        again
    end
end

# A name an import's file makes from another (NAME!, >NAME).
struct FormName
    field of ptr            # the other
    field of_len int
    field name ptr
    field name_len int
    field at int            # the bytes of it before that one's prefix
end

struct FormNames
    field count int
    field items FormName*
end

# The names the file an import ... only of that path reads makes from others it
# defines, the private ones not.
[*, path:ptr | n:int] -> [* | made:FormNames]
word form-target
    tok @ tok-len @ FormNames.size ct-alloc nanames @
    let a n ot on made:FormNames own in
        0 made.count!
        tok a ! tok-len n !
        find-import
        tok ot ! tok-len on !
        let pa pn fd in fd 0 >= if form-all @ 1 form-all! pa pn fd &ns-names-more form-read form-all! end end
        nanames @ own - FormName.size * ct-alloc made.items!
        nanames @ own - for i in
            own i + anames entry
            let e:AliasName in
                e.derived@ e.private@ 0 == and if
                    made.items@ made.count@ FormName.[]
                    let m:FormName in
                        # (the name before it that is none itself; its text goes)
                        e
                        begin 64 - dup AliasName.derived@ 0 == if break end again
                        dup AliasName.name@ swap AliasName.name_len@
                        let oa on in
                            on ct-alloc dup m.of! oa swap on copy-bytes
                            on m.of_len!
                        end
                        e.name@ m.name! e.name_len@ m.name_len! e.derived@ 1 - m.at!
                    end
                    1 made.count+!
                end
            end
        end
        nanames own !
        made
    end
end

# A name the import ... only at s lists, added with the prefix xa (aa its
# alias, an 0: none), and the names its file makes from it.
[*, s:ptr, own:int, a:ptr, n:int, aa:ptr, an:int, xa:ptr, xn:int | made:FormNames] -> [*]
word form-only
    let s own a n aa an xa xn made:FormNames in
        made.count@ for i in
            made.items@ i FormName.[]
            let m:FormName in
                # (one of those itself)
                m.name@ m.name_len@ a n s= if
                    s own a n m.at@ aa an xa xn ns-only-add
                    m.at@ ns-derived ret
                end
            end
        end
        s own a n 0 aa an xa xn ns-only-add
        made.count@ for i in
            made.items@ i FormName.[]
            let m:FormName in
                m.of@ m.of_len@ a n s= and-if m.name@ m.name_len@ 0 ns-own-at? not end if
                    s own m.name@ m.name_len@ m.at@ aa an xa xn ns-only-add
                    m.at@ ns-derived
                end
            end
        end
    end
end

# ---- Text in a form's body --------------------------------------------------
#
# A form with `text` after its NAME (`"page NAME text"`) has text between the
# line it starts on and the `end` that stands alone at its column.  Before all
# else reads the file, that text is put in quotes, with a \ before a " and a \ in
# it, so to every reader it is strings: only bytes are put in (ains-tab), and
# places stay those of the file.  `{` with neither a blank, a brace nor a # after
# it starts code, up to its `}`: that stays outside of the strings, so
#   <a href="{r.name}">     is     "<a href=\"" {r.name} "\">"

# An error of the text at p.
[*, p:ptr, n:int, msg:ptr | len:int] -> [*]
word rt-fail
    let p n m mn in
        tok p ! tok-len n ! tok-line file@ p file-line-of !
        m mn fail-here
    end
end

# Past the code that starts at the { at p.
[*, p:ptr | e:ptr] -> [* | end:ptr]
word rt-code-end
    over 0
    let p e from depth in
        while p e < do
            p u8@
            let c in
                1 p+!
                c '{' == if 1 depth+!
                elif c '}' == if
                    -1 depth+!
                    depth 0 == if p ret end
                elif c '#' == if
                    while p e < and-if p u8@ '\n' != end do 1 p+! end
                elif c '"' == if
                    while p e < and-if p u8@ '"' != end do p u8@ '\\' == if 2 else 1 end p+! end
                    1 p+!
                elif c '\'' == if
                    p u8@ '\\' == if 1 p+! end
                    2 p+!
                end
            end
        end
        from 1 "[syntax-unterminated-text] the code that starts here has no `}`" rt-fail
        e
    end
end

# The text s..t of a body, its strings and code.
[*, s:ptr | t:ptr] -> [*]
word rt-body
    let s t in
        s t >= if ret end
        # (its last line's end stays outside)
        -1 t+!
        "\"" rt-insert
        s let p in
            while p t < do
                p u8@
                let c in
                    c is? ['"' | '\\'] if
                        s p over - src-append "\\" rt-insert p s! 1 p+!
                    elif c '{' == p 1 + t < and if
                        p 1 + u8@ let k in
                            k '{' == if 2 p+!
                            elif k is? ['}' | '#'] k is_space? or if 1 p+!
                            else
                                s p over - src-append "\" " rt-insert
                                p t rt-code-end let q in p q over - src-append q s! q p! end
                                " \"" rt-insert
                            end
                        end
                    else 1 p+! end
                end
            end
        end
        s t over - src-append
        "\"" rt-insert
        t 1 src-append
    end
end

# The start of the line that ends a body: `end` alone at that column (0: none).
[*, p:ptr, e:ptr | col:int] -> [* | line:ptr]
word rt-end-line
    let p e col in
        while p e < do
            p col + 3 + e <= and-if p col + 3 "end" s= end if
                0 while dup col < and-if p over + u8@ ' ' == end do 1 + end
                col == p col + 3 + e ns-alone? and if p ret end
            end
            p e line-end 1 + p!
        end
        0
    end
end

# The word at a line's start opens a text: a form's with `text`, a name after it.
[*, lo:ptr, e:ptr, s:ptr | t:ptr] -> [* | bool]
word rt-opens?
    let lo e s t in
        # (a name after it on the line, and nothing, its values or -> after that)
        t e < and-if t u8@ ' ' == end not if 0 ret end
        t let p in
            while p e < and-if p u8@ ' ' == end do 1 p+! end
            p e < and-if p u8@ dup is_alpha? swap '_' == or end not if 0 ret end
            while p e < and-if p u8@ dup 32 > swap '(' != and end do 1 p+! end
            p e < and-if p u8@ '(' != end and-if p e ns-alone? not end and-if p 4 + e >= or-if p 4 " -> " s= not end end if 0 ret end
        end
        s t over - form-of dup 0 == file@ 0 != and if 2drop lo e s t over - form-look end
        let d dn in dn 5 > and-if d dn + 5 - 5 " text" s= end end
    end
end

# The first token from p on that ends after s: where it starts (a string over
# more lines may have started before s, and s is in it).
[*, p:ptr, s:ptr | e:ptr] -> [* | start:ptr]
word rt-token-at
    let p s e in
        begin
            p e alias-next drop let a b in
                b s > a s >= or if a ret end
                b p!
                a u8@ ':' == and-if a b over - ":asm" s= end if p e plain-asm-end dup p > if p! else drop end end
            end
        again
    end
end

# The file's text with the texts of its forms in quotes, written after it; as it
# is when it has none.
[*, start:ptr | end:ptr] -> [*, start:ptr | end:ptr]
word raw-texts
    # (an eval's text may be where the text of one before it was)
    0 form-text!
    src-free @ 2 pick dup dup 0
    let lo e out p last seen priv in
        while p e < do
            p
            let s in
                priv if while s e < and-if s u8@ ' ' == end do 1 s+! end end
                s e < and-if s u8@ is_alpha? end if
                    s while dup e < and-if dup u8@ 32 > end do 1 + end
                    let t in
                        s p == if
                            s t over - "private" s= if 1 priv!
                            elif s t over - "end" s= if 0 priv! end
                        end
                        # (most lines that start with a word)
                        s t over - "word" s= not and-if lo e s t rt-opens? end and-if seen s e rt-token-at dup seen! s >= end if
                            # (its values may go on over lines)
                            t 0
                            let q depth in
                                while q e < and-if q u8@ '\n' != depth 0 > or end do
                                    q u8@ '#' == if q e line-end q! continue end
                                    q u8@ dup '(' == if 1 depth+! end ')' == if -1 depth+! end
                                    1 q+!
                                end
                                1 q+!
                                q e s p - rt-end-line
                                let z in
                                    z 0 == if
                                        s t over - "[syntax-unterminated-text] this text has no `end` alone on a line at its column" rt-fail
                                        lo e ret
                                    end
                                    last q over - src-append
                                    q z rt-body
                                    z last! z p! z seen!
                                end
                            end
                        end
                    end
                end
            end
            p e line-end 1 + p!
        end
        last lo == if lo e ret end
        last e over - src-append
        out src-free @
    end
end

# ---- The tokens of a definition ---------------------------------------------

# The next token added to the list (0: the input ended).
[* | list:CtList] -> [* | ok:bool]
word df-next
    token
    let l:CtList in
        tok-len @ 0 == if 0 ret end
        l 3 tok-value list-push
        1
    end
end

# The tokens of a body up to its `end`, that too.
[* | list:CtList] -> [* | ok:bool]
word df-body
    0 -1
    let l:CtList depth elm in
        begin
            l df-next not if 0 ret end
            depth elm blk-step elm! dup depth! 0 < if 1 ret end
        again
    end
    0
end

# The tokens up to the first one of that text outside a quotation, that too.
[*, list:CtList, addr:ptr | n:int] -> [* | ok:bool]
word df-until
    0
    let l:CtList a n quoted in
        begin
            l df-next not if 0 ret end
            "`" tok= if 1 quoted - quoted!
            elif quoted not tok @ tok-len @ a n s= and if 1 ret end
        again
    end
    0
end

# The tokens of an :asm definition up to the brace that closes its code.
[* | list:CtList] -> [* | ok:bool]
word df-asm
    0
    let l:CtList depth in
        begin
            l df-next not if 0 ret end
            "{" tok= if 1 depth+!
            elif "}" tok= if
                -1 depth+!
                depth 0 <= if 1 ret end
            end
        again
    end
    0
end

# The rest of the definition or block the token starts (its first token in the
# list already), 1 when it starts none.
[* | list:CtList] -> [* | ok:bool]
word df-form
    let l:CtList in
        "word" tok= if l df-next and-if l df-body end ret end
        ":asm" tok= if l df-asm ret end
        "macro" tok= if l ";" df-until ret end
        df-lists? if l "end" df-until ret end
        "static-assert" tok= or-if tok-role is? [ROLE_OPENS | ROLE_CHAINIF] end if l df-body ret end
        1
    end
end

# ct-parser-collect-definitions [*] -> [*, parts:any | found:any]
[*] -> [*]
word b-collect-definitions
    flush-direct
    list-make 0 0 0
    let parts:CtList private decl l:CtList in
        begin
            token
            tok-len @ 0 == if break end
            "end" tok= private 0 == and if 2 parts cpush 1 cpush-int ret end
            # (the rest of an extern's line: a C declaration)
            decl decl tok-line @ == and if l 3 tok-value list-push continue end
            0 decl!
            list-make l! l 3 tok-value list-push
            parts 2 l list-push
            "end" tok= if -1 private+!
            elif "private" tok= if 1 private+!
            elif "extern" tok= "callback" tok= or if tok-line @ decl!
            elif l df-form not if break end
        again
        2 parts cpush 0 cpush-int
    end
end

# ---- The comment above a token ----------------------------------------------

# The start of the line p is on.
[*, floor:ptr | p:ptr] -> [* | start:ptr]
word cm-line-start
    let fl p in
        while p fl > and-if p 1 - u8@ '\n' != end do -1 p+! end
        p
    end
end

# The comment lines just above the line of the text at that address (0 0:
# none); lines of modifiers alone may be between them.
[*, file:File | at:ptr] -> [*, addr:ptr | n:int]
word cm-above
    let f:File at in
        f at ef-above dup if at! else drop end
        f.start@ at cm-line-start 0
        let ls stop in
            begin
                ls f.start@ <= if break end
                ls 1 - f.start@ over cm-line-start
                let e s in
                    s
                    let t in
                        while t e < and-if t u8@ c-space? end do 1 t+! end
                        t e < and-if t u8@ '#' == end if
                            stop 0 == if e stop! end
                        else
                            stop if break end
                            s e s - fx-modifiers? not if break end
                        end
                        s ls!
                    end
                end
            again
            stop 0 == if 0 0 ret end
            # (modifiers' lines above the comment's first are not read)
            ls stop ls -
        end
    end
end

# token-effect [* | token:any] -> [* | text:any]
[*] -> [*]
word b-token-effect
    3 cpop-kind dup TokenValue.at@
    dup if nip addr-place else drop as TokenValue cm-origin-place end
    let f:File at in
        f if f at ef-above else 0 end
        let a in
            a 0 == if 7 0 cpush ret end
            # (the program's text is the word's to use now)
            ef-pend@ if ef-pend@ Effect.text@ a == if 0 ef-pend! end end
            a at over - ef-form 2drop
            1 a ef-p @ a - ef-one-line ct-str cpush
        end
    end
end

# The comment's lines into ct-tb, each without its indentation.
[*, addr:ptr | n:int] -> [*]
word cm-text
    let a n in
        begin
            while n 0 > and-if a u8@ dup ' ' == swap '\t' == or end do 1 a+! -1 n+! end
            a n '\n' index_of_byte dup 0 < if drop n end
            let k in
                a k
                while dup 0 > and-if 2dup + 1 - u8@ c-space? end do 1 - end
                tb-append
                k n >= if break end
                '\n' tb-byte
                k 1 + a+! n k - 1 - n!
            end
        again
    end
end

var cm-origin-last              # the number of the file cm-origin-place found last

# Where the line of a token made from an origin starts, in the text of the
# origin's file (0 0: no origin, or the file was not read).
[* | token:TokenValue] -> [*, file:File | at:ptr]
word cm-origin-place
    TokenValue.origin@ let o in
        o 0 == if 0 0 ret end
        o "path" map-lookup drop swap 1 == if str-text else drop 0 0 end
        o "start_line" map-lookup drop nip
        let a n line in
            n 0 == if 0 0 ret end
            # (tokens one after another are mostly of one file: the last one is looked at first)
            nfiles @ 1 + for k in
                k 0 == if cm-origin-last @ else k 1 - end files entry let f:File in
                    cm-origin-last @ nfiles @ < k 0 != or and-if f file-abs-path norm-path str-text a n s= end if
                        k 0 != if cm-origin-last k 1 - ! end
                        f.start@ let p in
                            line 1 - for
                                while p f.end@ < and-if p u8@ '\n' != end do 1 p+! end
                                1 p+!
                            end
                            p f.end@ < if f p else 0 0 end ret
                        end
                    end
                end
            end
            0 0
        end
    end
end

# token-comment [* | token:any] -> [* | text:any]
[*] -> [*]
word b-token-comment
    3 cpop-kind dup TokenValue.at@
    dup if nip addr-place else drop as TokenValue cm-origin-place end
    let f at in
        f 0 == if 7 0 cpush ret end
        f at cm-above
        let a n in
            n 0 == if 7 0 cpush ret end
            ct-tb-n @
            let s in
                a n cm-text
                1 s tb-take cpush
            end
        end
    end
end

# ---- A word's documentation -------------------------------------------------

global dc-tab       # the names' documentation compile-time code gave (a smap of Texts)

# What ct-def-set-doc gave the word (0 0: nothing).
[* | entry:Entry] -> [*, addr:ptr | n:int]
word dc-find
    let e:Entry in
        dc-tab @ 0 == if 0 0 ret end
        dc-tab @ e.name@ e.name_len@ smap_find
        if dup Text.at@ swap Text.len@ else drop 0 0 end
    end
end

# ct-def-set-doc [*, name:any | text:any] -> [*]
[*] -> [*]
word b-set-doc
    "ct-def-set-doc" cpop-string-for str-text c-copy-n
    "ct-def-set-doc" "name" cpop-nonempty str-text
    dc-tab @ 0 == if 16 smap_new dc-tab! end
    let t tn a n in
        dc-tab @ a n smap_find not if
            drop Text.size halloc dup 0 Text.at! dup 0 Text.len!
            dc-tab @ a n 3 pick smap_set drop
        end
        let d:Text in
            d.at.addr ev-keep-cell d.len.addr ev-keep-cell
            t d.at! tn d.len!
        end
    end
end

# The comment's lines into ct-tb without their `#` and the space after it.
[*, addr:ptr | n:int] -> [*]
word cm-doc
    0
    let a n any in
        begin
            while n 0 > and-if a u8@ dup ' ' == swap '\t' == or end do 1 a+! -1 n+! end
            a n '\n' index_of_byte dup 0 < if drop n end
            let k in
                any if '\n' tb-byte end 1 any!
                k 1 > and-if a 1 + u8@ ' ' == end if 2 else 1 end
                let skip in
                    a skip + k skip - 0 max
                    while dup 0 > and-if 2dup + 1 - u8@ c-space? end do 1 - end
                    tb-append
                end
                k n >= if break end
                k 1 + a+! n k - 1 - n!
            end
        again
    end
end

# The word's documentation: what ct-def-set-doc gave it, else the
# comment above it (cm-doc); 0 0 when it has none.
[* | entry:Entry] -> [*, addr:ptr | n:int]
word def-doc
    let e:Entry in
        e dc-find dup if ret end 2drop
        e def-keyword-place
        let f at in
            f 0 == if 0 0 ret end
            f at cm-above
            let a n in
                n 0 == if 0 0 ret end
                ct-tb-n @
                let s in
                    a n cm-doc
                    s tb-take str-text
                end
            end
        end
    end
end

# ct-def-doc [* | name:any] -> [* | text:any]
[*] -> [*]
word b-doc
    "ct-def-doc" cpop-string-for str-text find-name
    dup if def-doc else 0 end
    let a n in n if 1 a n ct-str else 7 0 end cpush end
end

# Where the word that defines it is, when a file has its definition as it is
# (0 0: compile-time code made it, or it is built in).
[* | entry:Entry] -> [*, file:File | at:ptr]
word def-keyword-place
    lw-rec
    let r:Def in
        r.at@ and-if r.intext@ end if r.file@ r.at@ else 0 0 end
    end
end

# ---- Tokens put in the input as an expansion --------------------------------

global xi-kind      # ct-parser-inject-as's running (Region's; xi-name 0: none)
global xi-kindn
global xi-name
global xi-namen
global xi-site
global xi-siten

# ct-parser-inject-as [*, tokens:any, kind:any, name:any | site:any] -> [*]
[*] -> [*]
word b-inject-as
    3 cpop-kind
    "ct-parser-inject-as" "name" cpop-nonempty str-text c-copy-n
    "ct-parser-inject-as" "kind" cpop-nonempty str-text c-copy-n
    let t:TokenValue na nn ka kn in
        ka xi-kind! kn xi-kindn! na xi-name! nn xi-namen!
        t.place@ xi-site! t.len@ xi-siten! 1 xi-used!
    end
    b-inject
    0 xi-name!
end

# The text of ct-parser-inject-as's tokens: a region whose tokens have the
# lines they were written at.
[*, start:ptr | end:ptr] -> [*]
word xi-region
    xi-kind @ xi-kindn @ xi-name @ xi-namen @ xi-site @ xi-siten @ 0 -1 xr-add
    xr-n @ xr-at 1 Region.lines!
end

global xi-used      # ct-parser-inject-as ran

# The token's line and column, where it was written (of one compile-time code
# put in the input).
[*] -> [*, line:any | col:int]
word tok-at
    xi-used @ or-if
        file@ and-if tok @ file@ File.start@ >= tok @ file@ File.end@ < and end if 0
        else tok @ addr-token 0 != end
    end if tok-place drop 1 + else tok-line @ tok-column end
end

# And of the token dispatched last.
[*] -> [*, line:any | col:int]
word dsp-at
    xi-used @ if dsp @ addr-place let f p in f if f p file-line-of p col-of ret end end end
    dsp-place drop
end

# An error at a token of such a text: where that was written.
[*, file:File | line:int] -> [*, file:File | line:int]
word xi-fail-place
    let f l in
        f file@ == l tok-line @ == and if tok @
        elif f dsp-file @ == l dsp-line @ == and if dsp @
        else f l ret end
        let a in
            a addr-file if f l ret end
            a xr-find dup if Region.lines@ end not if f l ret end
            # (from the token's start, a kind in it being named)
            0 let k in
                while k 256 < and-if a k - ao-find 0 == end do 1 k+! end
                a k - addr-place over if k + dup u8@ a u8@ != if k - end end
            end
            let g p in
                g 0 == if f l ret end
                dg-col @ if dg-col p col-of ! dg-line g p file-line-of ! end
                g g p file-line-of
            end
        end
    end
end

# The innermost of those texts the address is in, through the texts made in
# it (0: none).
[* | addr:ptr] -> [* | region:Region]
word xi-outer
    let a in
        64 for
            a 0 == if 0 ret end
            a addr-file if 0 ret end
            a xr-find
            let r:Region in
                r if
                    r.lines@ if r ret end
                    r.trig@ a!
                elif gen-at GenAt.at@ 0 != a gen-at GenAt.start@ >= and a gen-at GenAt.end@ < and if
                    gen-at GenAt.at@ a!
                else
                    a ao-template a!
                end
            end
        end
        0
    end
end

# "KIND 'NAME' at PATH:LINE" (where it was put in the input) into ct-tb.
[* | region:Region] -> [*]
word xi-tb
    let r:Region in
        r.kind@ r.kind_len@ tb-append " '" tb-append
        r.name@ r.name_len@ fx-source-name tb-append '\'' tb-byte
        r.trig@ addr-place
        let f a in
            f if " at " tb-append f f a file-line-of pg-place end
        end
    end
end

# A note for each expansion of the kind the text at the address is in, the
# innermost first.
[* | addr:ptr] -> [*]
word xi-notes
    let a in
        32 for
            a xi-outer
            let r:Region in
                r 0 == if ret end
                ct-tb-n @
                let s in
                    "in " tb-append r xi-tb
                    s tb-take str-text note+
                end
                r.trig@ a!
            end
        end
    end
end

# A store into a let local whose NAME! is a word too (`c!` where a local is
# called c): it is told with what is wrong in the definition, as the word may be
# what was meant.
struct HidingStore
    field def Entry*
    field name ptr          # NAME!, where it is written
    field name_len int
    field local_len int     # how much of it is the local's name
    field line int
    field pos int           # the log's end then
end
global hs-tab:HidingStore
global hs-n
global hs-c

# The token, NAME!, NAME+! or NAME-!, sets the let local NAME of that length: kept when
# a word has the token's name, once for each name in a definition.
[* | local-len:int] -> [*]
word hs-note
    lg-on @ 0 == if drop ret end
    tok @ tok-len @ find-name 0 == if drop ret end
    # (those of a log that was taken back go)
    while hs-n @ and-if hs-tab@ hs-n @ 1 - HidingStore.[] HidingStore.pos@ lg-n @ > end do -1 hs-n+! end
    hs-n @ for i in
        # (from the latest on)
        hs-tab@ hs-n @ 1 - i - HidingStore.[] let r:HidingStore in
            r.def@ kd-own @ != if break end
            r.name@ r.name_len@ tok @ tok-len @ s= if drop ret end
        end
    end
    hs-tab hs-n hs-c HidingStore.size sr-room
    hs-tab@ hs-n @ HidingStore.[] let r:HidingStore in
        r.local_len! kd-own @ r.def! tok @ r.name! tok-len @ r.name_len! tok-line @ r.line! lg-n @ r.pos!
    end
    1 hs-n+!
end

# "line 7: `c!` sets the local `c` here" into ct-tb.
[* | r:HidingStore] -> [*]
word hs-tb
    let r:HidingStore in
        r.name@ r.name_len@ let a n in
            "line " tb-append r.line@ tb-dec ": `" tb-append a n tb-append
            "` sets the local `" tb-append a r.local_len@ tb-append "` here" tb-append
        end
    end
end

# " (KIND 'NAME' at PATH:LINE)" into ct-tb, for a warning on a line of its own
# about a word such an expansion made; and the stores hs-note kept.
[* | entry:Entry] -> [*]
word xi-def-tb
    let e in
        hs-n @ for i in
            hs-tab@ i HidingStore.[] let r:HidingStore in
                r.def@ e == if " (" tb-append r hs-tb ')' tb-byte end
            end
        end
        e
    end
    xr-n @ 0 == if drop ret end
    def-name-at xi-outer
    let r in
        r if " (" tb-append r xi-tb ')' tb-byte end
    end
end

# The definition's xi-notes, and a note for each store hs-note kept.
[* | entry:Entry] -> [*]
word xi-def-notes
    let e in
        hs-n @ for i in
            hs-tab@ i HidingStore.[] let r:HidingStore in
                r.def@ e == if ct-tb-n @ let s in r hs-tb s tb-take str-text note+ end end
            end
        end
        e
    end
    xr-n @ 0 == if drop ret end
    def-name-at xi-notes
end

# ---- A part of a string -----------------------------------------------------

# string-slice [*, text:a, start:any | end:any] -> [* | text:a]: code points start to
# end, as list-slice takes them.
[*] -> [*]
word b-string-slice
    0 cpop-kind 0 cpop-kind cpop-text
    let en st a n in
        a n cp-count
        let k in
            en 0 < if k en+! end st 0 < if k st+! end
            en 0 max k min en! st 0 max en min st!
        end
        a n st cp-offset
        let from in
            1 a from + a n en cp-offset from - ct-str cpush
        end
    end
end

[* | op:int] -> [*]
word b-expand
    match
        [0] => b-parser-definition [1] => b-definition-form [2] => b-collect-definitions
        [3] => b-token-comment [8] => b-token-effect [4] => b-set-doc [5] => b-doc [6] => b-inject-as [_] => b-string-slice
    end
end
