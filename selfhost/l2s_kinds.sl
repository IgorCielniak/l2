# l2s's kinds: names for what a stack cell holds (int, ptr, flag, float,
# byte, str, WordAddr, any, a struct's name, and those `kind` declares), written in
# effects (name:KIND), in let blocks (let p:Point in) and after a
# value (3 as Fd).  They make no code: the stack check reads them.
#
# A kind is an id into kd-tab (Kind).

import lang/short_circuit.sl
global kd-tab
global kd-n
global kd-cap
global kd-buckets       # 256 cells: each hash chain's first kind (an id + 1)
global kd-user          # some kind is not a built-in

# The built-in kinds' ids
[*] -> [* | int]
inline word K-ANY 0 end
[*] -> [* | int]
inline word K-INT 1 end
[*] -> [* | int]
inline word K-PTR 2 end
[*] -> [* | int]
inline word K-FLAG 3 end
[*] -> [* | int]
inline word K-FLOAT 4 end
[*] -> [* | int]
inline word K-STR 5 end
[*] -> [* | int]
inline word K-CODE 6 end      # `ptr()`: a word's address

[* | id:int] -> [* | kind:Kind]
inline word kd-ent Kind.size * kd-tab @ + end
[* | id:int] -> [* | form:int]
word kd-form kd-ent Kind.form@ end
[* | id:int] -> [* | id:int]
word kd-base kd-ent Kind.base@ end
[* | id:int] -> [* | n:int]
word kd-cells kd-ent Kind.cells@ end
[* | id:int] -> [* | addr:ptr]
word kd-parts kd-ent Kind.parts@ end
[* | id:int] -> [*, addr:ptr | n:int]
word kd-name kd-ent dup Kind.name@ swap Kind.name_len@ end
# The name in a message: `ptr` for a word's address too, whose own name is none
# that can be written.
[* | id:int] -> [*, addr:ptr | n:int]
word kd-shown dup K-CODE == if drop K-PTR end kd-name end

# The cell of the name's hash chain.
[*, addr:ptr | n:int] -> [* | addr:ptr]
word kd-bucket
    0xcbf29ce484222325 -rot fnv-bytes dup 32 shr bxor 255 band 8 * kd-buckets @ +
end

# A kind added (the name copied).
[*, addr:ptr, n:int, form:int, base:int, cells:int | parts:ptr] -> [* | id:any]
word kd-put
    let a n form base cells parts in
        kd-tab kd-n kd-cap Kind.size sr-room
        a n c-copy
        kd-n @ kd-ent a n kd-bucket
        let name e:Kind b in
            name e.name! n e.name_len! form e.form! base e.base! cells e.cells! parts e.parts! 0 e.struct! 0 e.access! 0 e.error! 0 e.params! 0 e.args! 0 e.open!
            b @ e.next!
            b kd-n @ 1 + !
        end
        kd-n @
        kd-n over 1 + !
    end
end

ifdef L2S_LIBRARY
# The kinds from the n-th on, of an eval that failed, undone.
[* | n:int] -> [*]
word kd-cut
    let n in
        while kd-n @ n > do
            kd-n @ 1 - kd-ent
            let e:Kind in e.name@ e.name_len@ kd-bucket e.next@ ! end
            kd-n kd-n @ 1 - !
        end
    end
end
endif

# The built-in kinds.
[*] -> [*]
word kd-init
    kd-n @ if ret end
    kd-buckets 256 8 * halloc !
    kd-buckets @ 256 8 * 0 fill-bytes
    "any" 0 0 1 0 kd-put drop
    "int" 1 1 1 0 kd-put drop
    "ptr" 2 2 1 0 kd-put drop
    "bool" 1 1 1 0 kd-put drop
    "float" 3 4 1 0 kd-put drop
    16 halloc
    let p in
        p K-PTR ! p 8 + K-INT !
        "str" 6 K-STR 2 p kd-put drop
    end
    # (what `ptr(int -> int)` is: no type to be written)
    "ptr()" 5 K-PTR 1 0 kd-put drop
end

# The kind an other name stands for.
[* | id:int] -> [* | id:int]
word kd-real dup kd-form 9 == if kd-base end end

# Another name of a kind (none when the name is taken).
[*, addr:ptr, n:int | id:int] -> [*]
word kd-alias
    let a n id in
        a n kd-find 0 < if a n 9 id 1 0 kd-put drop end
    end
end

# The kind of that name (-1: none).
[*, addr:ptr | n:int] -> [* | id:int]
word kd-find
    kd-init
    let a n in
        a n kd-bucket @
        while dup do
            dup 1 - kd-ent
            let e:Kind in
                e.name@ e.name_len@ a n s= if 1 - kd-real ret end
                drop e.next@
            end
        end
        drop -1
    end
end

# The kind named by the prefix, the byte sep and the name (-1: none).
[*, p:ptr, pn:int, sep:int, a:ptr | n:int] -> [* | id:int]
word kd-find-in
    ct-tb-n @
    let p pn sep a n s in
        p pn tb-append sep tb-byte a n tb-append
        ct-tb s + ct-tb-n @ s - kd-find
        ct-tb-n s !
    end
end

# The one kind whose name ends in the name after a prefix (ALIAS. or
# UNIT:, as import's as and only and a private block put before a name);
# -1 when there is none or several.
[*, a:ptr | n:int] -> [* | id:int]
word kd-find-last
    -1 kd-tab @ dup kd-n @ Kind.size * +
    let a n found e:Kind stop in
        while e stop < do
            e.name_len@ n - 1 -
            let k in
                # (the byte before it first: few names have a prefix)
                k 0 >= if
                    e.name@ k + u8@ dup '.' == swap ':' == or if
                        e.name@ k + 1 + n a n s= if
                            found 0 >= if -1 ret end
                            e kd-tab @ - Kind.size / found!
                        end
                    end
                end
            end
            Kind.size e+!
        end
        found
    end
end

# Where the text's first `(` is (n: nowhere).
[*, addr:ptr | n:int] -> [* | i:int]
word kd-bracket 2dup '(' index_of_byte dup 0 < if drop nip else nip nip end end

# How many types the kind takes in brackets (0: none).
[* | id:int] -> [* | n:int]
word kd-takes dup K-PTR == if drop 1 else kd-ent Kind.params@ end end

# The type in the text from i on, up to a blank or the bracket's end, and where
# that is.
[*, addr:ptr, n:int | i:int] -> [* | end:int]
word kd-part-end
    0 let a n i open in
        while i n < do
            a i + u8@
            match
                ['('] => 1 open+!
                [')'] => open 0 == if i ret end -1 open+!
                [' ' | '\t' | '\n' | ','] => open 0 == if i ret end
                [_] =>
            end
            1 i+!
        end
        n
    end
end

# `NAME(TYPE ...)`: the kind of that base with those types, made when it is new
# (-1: a name is none, or the base takes another number of types).
[*, addr:ptr, n:int | file:File] -> [* | id:int]
word kd-applied
    2 pick 2 pick kd-bracket
    let a n f:File i in
        i 0 == i n == or if -1 ret end
        a i f kd-resolve let base in
            base 0 < or-if base kd-takes 0 == end if -1 ret end
            base kd-takes let takes in
                takes 8 * ct-alloc 0 0
                let parts count open in
                    1 i+!
                    begin
                        while i n < and-if a i + u8@ dup c-space? swap ',' == or end do 1 i+! end
                        i n 1 - >= or-if a i + u8@ ')' == end if break end
                        a n i kd-part-end
                        let e in
                            count takes == if -1 ret end
                            a i + e i - let t tn in
                                tn 1 == and-if t u8@ 'a' - 26 u< end if t u8@ neg 1 open!
                                elif t tn f kd-resolve dup 0 < if ret end
                            end
                            let k in
                                k 0 > and-if k kd-ent Kind.open@ end if 1 open! end
                                parts count cells + k !
                            end
                            1 count+! e i!
                        end
                    again
                    count takes != if -1 ret end
                    base parts open kd-apply
                end
            end
        end
    end
end

# The kind of the base with those types in brackets (open: a letter is among them).
[*, base:int, parts:ptr | open:bool] -> [* | id:int]
word kd-apply
    ct-tb-n @
    let base parts open s in
        base kd-takes let takes in
            base kd-name tb-append '(' tb-byte
            takes for i in
                i if ' ' tb-byte end
                parts i cells + @ let k in k 0 < if k neg tb-byte else k kd-name tb-append end end
            end
            ')' tb-byte
            ct-tb s + ct-tb-n @ s - let a n in
                ct-tb-n s !
                a n kd-find dup 0 >= if ret end drop
                a n 5 base 1 parts kd-put
                dup kd-ent let e:Kind in takes e.args! open e.open! end
                kd-user 1 !
            end
        end
    end
end

# The kind with types in brackets that k is or is made over (0: none).
[* | k:int] -> [* | id:int]
word kd-held
    let k in
        while k 0 > do
            k kd-ent Kind.args@ if k ret end
            k kd-parent k!
        end
        0
    end
end

# What `[ ... ]` leaves: arr.sl's Arr.
[*] -> [* | id:int]
word kd-literal "Arr" kd-find dup 0 < if drop K-PTR elif dup kd-ent Kind.params@ 0 == if drop K-PTR end end

# What a pointer of that kind points to (0: not known).
[* | k:int] -> [* | id:int]
word kd-pointee
    kd-held let h in
        h and-if h kd-base K-PTR == end if
            h kd-parts @ 0 max dup kd-form 6 == if kd-parts @ end
        else 0 end
    end
end

# The types in brackets of the held k fit those of p, of the same base.
[*, k:int | p:int] -> [* | bool]
word kd-args-fit?
    let k p in
        p kd-ent Kind.args@ for i in
            k kd-parts i cells + @ p kd-parts i cells + @
            let x y in
                # (of a tuple the kind, not its first cell)
                x 0 <= y 0 <= or or-if x y kd-under? end or-if x kd-form 6 != and-if x y kc-fits? end end not if 0 ret end
            end
        end
        1
    end
end

# The file kd-units looked at last, the number of units then, and where the first of
# its units is and the last ends.
global ku-file
global ku-n
global ku-from
global ku-to

# Which of the units may be the file's (most have none, and each name of a type asks).
[* | file:File] -> [*]
word kd-units
    let f:File in
        ku-file @ f == ku-n @ ns-nunits @ == and if ret end
        f ku-file! ns-nunits @ ku-n! 0 ku-from! 0 ku-to!
        ns-nunits @ for i in
            ns-units @ i Unit.[] let e:Unit in
                e.dev@ f.dev@ == e.ino@ f.ino@ == and if
                    ku-to @ 0 == if i ku-from! end
                    i 1 + ku-to!
                end
            end
        end
    end
end

# The kind a name read in the file means (-1: none).  import's as and only
# and private rename the names of a file's code, not those in its comments
# and in NAME:KIND: the file's own under its alias or its unit first, then
# the name as it is, then the one kind of that name under a prefix.
[*, addr:ptr, n:int | file:File] -> [* | id:int]
word kd-resolve
    let a n f:File in
        n 3 > and-if a n + 1 - u8@ ')' == a n + 2 - u8@ '(' != and end if a n f kd-applied ret end
        kd-user @ not if a n kd-find ret end
        f if
            f.alias_len@ if f.alias@ f.alias_len@ '.' a n kd-find-in dup 0 >= if ret end drop end
            f kd-units
            ku-to @ ku-from @ - for k in
                ns-units @ ku-from @ k + Unit.[]
                let e:Unit in
                    e.dev@ f.dev@ == e.ino@ f.ino@ == and e.alias@ e.alias_len@ f.alias@ f.alias_len@ s= and if
                        e.text@ e.text_len@ ':' a n kd-find-in dup 0 >= if ret end drop
                    end
                end
            end
        end
        a n kd-find dup 0 >= if ret end
        drop a n kd-find-last
    end
end

[* | id:int] -> [*, addr:ptr | n:int]
word kd-form-name
    kd-form
    match
        [0] => "any" [1] => "int" [2] => "ptr" [3] => "float" [4] => "distinct"
        [5] => "pointer" [6] => "tuple" [7] => "enum" [_] => "bits"
    end
end

# A tuple's parts, "(ptr int)", appended to ct-tb.
[* | id:int] -> [*]
word kd-tb-parts
    let k in
        '(' tb-byte
        k kd-cells for i in
            i if ' ' tb-byte end
            k kd-parts i 8 * + @ kd-name tb-append
        end
        ')' tb-byte
    end
end

# What the kind was declared as, appended to ct-tb.
[* | id:int] -> [*]
word kd-tb-def
    let k in
        k kd-form
        match
            [4] => k kd-base kd-name tb-append
            [5] => k kd-base K-PTR == if "a pointer type" else k kd-base kd-name end tb-append
            [6] => k K-STR == if "a built-in type" tb-append else k kd-tb-parts end
            [7] => "an enum" tb-append
            [8] => "a set of bits" tb-append
            [_] => "a built-in type" tb-append
        end
    end
end

# The kind is what those give.
[*, id:int, form:int, base:int, cells:int | parts:ptr] -> [* | bool]
word kd-same?
    let k form base cells parts in
        k kd-form form == k kd-base base == and k kd-cells cells == and not if 0 ret end
        form 6 == if
            cells for i in
                k kd-parts i 8 * + @ parts i 8 * + @ != if 0 ret end
            end
        end
        1
    end
end

global ty-last      # the name of the kind, struct or enum.sl type read last
global ty-last-n
global ty-last-f     # and the file it is in

# The kind of that name declared: the same as it was declared before, or a
# new one; -1 when the name is another kind's.
[*, addr:ptr, n:int, form:int, base:int, cells:int | parts:any] -> [* | id:any]
word kd-define
    let a n form base cells parts in
        kd-init
        ty-last a ! ty-last-n n ! ty-last-f file @ !
        form 6 == base 0 == and if kd-n @ base! end
        a n kd-find
        let k in
            k 0 >= if
                form 6 == base 0 == and if k base! end
                k K-STR > if k form base cells parts kd-same? if k ret end end
                -1 ret
            end
        end
        kd-user 1 !
        a n form base cells parts kd-put
    end
end

# A struct's, cstruct's or cunion's name, a pointer type (a name that is
# another kind's stays that one's); struct: its record (an id + 1).
[*, addr:ptr, n:int | struct:int] -> [*]
word kd-struct
    let a n st in
        a n kd-find dup 0 < if drop a n 5 K-PTR 1 0 kd-define end
        # (an eval that fails gives it the struct it had)
        dup kd-form 5 == if kd-ent dup Kind.struct.addr ev-keep-cell st Kind.struct! else drop end
    end
end

# The message that the name is another kind's.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word kd-taken
    ct-tb-n @
    let a n s in
        "[parser-kind-invalid] type '" tb-append a n tb-append "' is already defined as " tb-append
        a n kd-find kd-tb-def
        s tb-take str-text
    end
end

# "; did you mean 'NAME'?" for the kind whose name is closest, if one is
# close, appended to ct-tb.
[*, addr:ptr | n:int] -> [*]
word kd-tb-near
    # (the names of before)
    2dup match
        ["flag"] => 2drop "; it is `bool`" tb-append ret
        ["byte"] => 2drop "; it is `int`" tb-append ret
        ["WordAddr"] => 2drop "; it is `ptr`, or `ptr(int -> int)` with what the word does" tb-append ret
        [_] =>
    end
    -1 99
    let a n best bd in
        n 3 / 1 max 3 min
        let lim in
            kd-n @ for i in
                a n i kd-name lim osa
                let d in d bd <= if d bd! i best! end end
            end
            bd lim <= if "; did you mean '" tb-append best kd-name tb-append "'?" tb-append end
        end
    end
end

# "unknown type 'NAME'" with the closest one's name, an error at the token.
[*, addr:ptr | n:int] -> [*]
word kd-unknown
    ct-tb-n @
    let a n s in
        a n kd-bracket let i in
            i n < if
                a i file @ kd-resolve let base in
                    base 0 >= if
                        base kd-takes let takes in
                            takes 0 == if
                                s "[parser-kind-invalid] the type '" tb-append a i tb-append "' takes no types in brackets" tb-append
                                tb-take str-text tok-fail ret
                            end
                            # (the first that is none, else their number is wrong)
                            i 1 + 0 let at count in
                                begin
                                    while at n < and-if a at + u8@ c-space? end do 1 at+! end
                                    at n 1 - >= if break end
                                    a n at kd-part-end let e in
                                        a at + e at - let t tn in
                                            tn 1 == and-if t u8@ 'a' - 26 u< end or-if t tn file @ kd-resolve 0 >= end not if t tn kd-unknown ret end
                                        end
                                        e at! 1 count+!
                                    end
                                again
                                s "[parser-kind-invalid] the type '" tb-append a i tb-append "' takes " tb-append takes tb-dec
                                takes 1 == if " type" else " types" end tb-append " in brackets, not " tb-append count tb-dec
                                tb-take str-text tok-fail ret
                            end
                        end
                    end
                    i n!
                end
            end
        end
        "[parser-kind-invalid] unknown type '" tb-append a n tb-append "'" tb-append
        a n kd-tb-near
        a n std-type-hint
        s tb-take str-text tok-fail
    end
end

# The kind the token names (an error when it is none; 0 then).
[*] -> [* | id:int]
word kd-token
    tok @ tok-len @ file @ kd-resolve
    dup 0 < if drop tok @ tok-len @ kd-unknown K-ANY end
end

# At the `kind`.
[*] -> [*]
word kind-form-error
    "[parser-kind-invalid] 'type' needs a name and a type: type NAME BASE or type NAME (T1 T2 ...)" fail-at-dsp
end

# `type NAME BASE`, a kind of its own over BASE, or `type NAME (K1 K2 ...)`,
# a tuple of cells.
[*] -> [*]
word compile-kind
    kd-init
    "kind" tok= if "[parser-kind-invalid] `kind` is `type` now: `type NAME BASE` (`l2 migrate` writes a file so)" fail-at-dsp end
    token
    '.' name? tok @ tok-len @ ":" has-text? or tok-len @ 0 > and not if kind-form-error ret end
    tok @ tok-len @ tok-line @
    kd-params
    let params in
    token
    let na nn nl in
        tok-len @ 0 == tok-line @ nl != or if kind-form-error ret end
        "(" tok= if
            64 8 * ct-alloc 0
            let parts cells in
                begin
                    token
                    tok-len @ 0 == if kind-form-error ret end
                    ")" tok= if break end
                    kd-token
                    let k in
                        k kd-cells cells + 64 > if
                            "[parser-kind-invalid] a type takes at most 64 cells" tok-fail ret
                        end
                        # (a tuple in a tuple: its own cells)
                        k kd-cells for i in
                            parts cells 8 * + k kd-form 6 == if k kd-parts i 8 * + @ else k end !
                            1 cells+!
                        end
                    end
                again
                cells 0 == if kind-form-error ret end
                na nn 6 0 cells parts
            end
        else
            0 kd-token-brackets
            kd-token
            let k in
                na nn
                k kd-form 6 == if
                    6 k k kd-cells k kd-parts
                else
                    k kd-form dup 2 == swap 5 == or if 5 else 4 end k 1 0
                end
            end
        end
        kd-define
        params if
            dup 0 >= and-if dup kd-form 5 == end if dup kd-ent params Kind.params!
            else "[parser-kind-invalid] a type that takes types is a pointer: `type NAME(a) ptr`" tok-fail end
        end
        # (`error` on its line: the kind of what says that it failed)
        dup 0 >= if
            tok-line @ lex-keep
            let l st in
                token
                "error" tok= tok-line @ l == and if dup kd-ent 1 Kind.error! else st lex-back end
            end
        end
        0 < if tok na ! tok-len nn ! tok-line nl ! na nn kd-taken tok-fail end
    end
    end
end

# `(a b)` after the name of a type declared: how many letters (0: no bracket).
[*] -> [* | n:int]
word kd-params
    # (`type Span (ptr int)` is a tuple)
    tok @ tok-len @ + cur @ == and-if cur @ src-end @ < end and-if cur @ u8@ '(' == end not if 0 ret end
    token 0
    let n in
        begin
            token
            ")" tok= if break end
            tok-len @ 1 == and-if tok @ u8@ 'a' - 26 u< end n 8 < and not if
                "[parser-kind-invalid] a type's brackets hold a letter for each type it takes: `type Map(k v) ptr`" tok-fail n ret
            end
            1 n+!
        again
        n 0 == if "[parser-kind-invalid] a type's brackets hold a letter for each type it takes: `type List(a) ptr`" tok-fail end
        n
    end
end

# The brackets after a type's name (the token; its type from the byte `from` on),
# read into the token: `List`, `(`, `Person`, `)` is `List(Person)`.
[* | from:int] -> [*]
word kd-token-brackets
    let from in
        peek-token "(" s= not if ret end
        tok @ from + tok-len @ from - let a n in
            # (one that takes none, or is none, is told of when the bracket is its)
            n 0 == if ret end
            a n "ptr" s= or-if a n file @ kd-resolve dup 0 > if kd-takes else drop 0 end end or-if peek-token drop a n + == end not if ret end
        end
        tok @ tok-len @ tok-line @ ct-tb-n @ 0
        let a n l s open in
            a n tb-append
            begin
                token
                tok-len @ 0 == if "[parser-kind-invalid] a type's `(` has no closing `)`" fail end
                "(" tok= if 1 open+!
                elif ")" tok= if -1 open+!
                elif ct-tb ct-tb-n @ + 1 - u8@ '(' != if ' ' tb-byte end
                tok @ tok-len @ tb-append
                open 0 == if break end
            again
            # (as it is written, when it is in one piece)
            tok @ tok-len @ + a - let whole in
                whole n > whole 200 < and and-if a addr-file dup 0 != swap tok @ addr-file == and end if
                    ct-tb-n s ! tok a ! tok-len whole !
                else ct-tb s + ct-tb-n @ s - c-copy-n tok-len swap ! tok swap ! ct-tb-n s ! end
            end
            tok-line l !
        end
    end
end

# What the kind is made of, a list of names: a tuple's parts, else its base.
[* | id:int] -> [* | list:CtList]
word kd-info-parts
    let k in
        list-make
        let l in
            k kd-form 6 == if
                k kd-cells for i in l 1 k kd-parts i 8 * + @ kd-name ct-str list-push end
            else
                l 1 k kd-base kd-name ct-str list-push
            end
            l
        end
    end
end

# ct-kind-define [*, name:any, form:any | parts:any] -> [*]: what `kind` does, for any
# form.
[*] -> [*]
word b-kind-define
    2 cpop-kind "ct-kind-define" cpop-string-for "ct-kind-define" cpop-string-for
    let parts form name in
        kd-init
        form str-text
        match
            ["distinct"] => 4 ["pointer"] => 5 ["tuple"] => 6 ["enum"] => 7 ["bits"] => 8
            [_] => "[ct-argument-type] ct-kind-define: a form is distinct, pointer, tuple, enum or bits" fail-tok
        end
        parts @ dup 0 == over 64 > or
        let f n bad in
            bad f 6 != n 1 != and or if
                "[ct-argument-type] ct-kind-define: a tuple takes 1 to 64 parts, another form its base" fail-tok
            end
            n 8 * ct-alloc
            let ids in
                n for i in
                    parts i list-at val@
                    let k v in
                        k 1 != if "[ct-argument-type] ct-kind-define: the parts are the names of kinds" fail-tok end
                        v str-text file @ kd-resolve
                        let id in
                            id 0 < if v str-text kd-unknown ret end
                            id kd-cells 1 != if
                                "[ct-argument-type] ct-kind-define: a part or base is a kind of one cell" fail-tok
                            end
                            ids i 8 * + id !
                        end
                    end
                end
                name str-text f
                f 6 == if 0 n ids else ids @ 1 0 end
                kd-define 0 < if name str-text kd-taken fail-tok end
            end
        end
    end
end

# ct-kind-fields [*, name:any | word:any] -> [*]: the word run for a field on a let
# name of the kind (see let-access-word).
[*] -> [*]
word b-kind-fields
    "ct-kind-fields" cpop-string-for "ct-kind-fields" cpop-string-for str-text
    let w a n in
        a n file @ kd-resolve
        let k in
            k 0 < if a n kd-unknown ret end
            k kd-ent w Kind.access!
        end
    end
end

# ct-kind-info [* | name:any] -> [* | map:any]: a map of the kind's name, form,
# base (a name), cells and parts (names); nil for no kind.
[*] -> [*]
word b-kind-info
    "ct-kind-info" cpop-string-for str-text file @ kd-resolve
    let k in
        k 0 < if 7 0 cpush ret end
        map-make
        let m in
            m 1 "name" ct-str 1 k kd-name ct-str map-put
            m 1 "form" ct-str 1 k kd-form-name ct-str map-put
            m 1 "base" ct-str 1 k kd-base kd-name ct-str map-put
            m 1 "cells" ct-str 0 k kd-cells map-put
            m 1 "parts" ct-str 2 k kd-info-parts map-put
            8 m cpush
        end
    end
end

# The kind after `as` (the token), read.
[*] -> [* | id:int]
word kd-as
    kd-init
    peek-token
    let a n in
        n 0 == or-if a n "end" s= a u8@ '"' == or end if
            "[parser-kind-invalid] 'as' needs a type after it" tok-fail K-ANY ret
        end
    end
    token
    0 kd-token-brackets
    kd-token
    dup kd-as-kind! tok-count @ kd-as-at!
end

global kd-as-kind       # the kind of the last `as`, and the number of its last token
global kd-as-at

# What the code says of kinds, for the stack check.
struct KindNote
    field pos int           # the place in the log of ops it comes before (the
                            # offset, ascending)
    field what int          # 1 a let name's kind, 2 `as`, 3 a call with a literal
                            # format; the definition's entry times 4 on top
    field kind int          # (3: its number in fv-tab)
    field cell int          # the let name's cell in its frame
    field name ptr          # (2: the kind's place in the text, 0 for none)
    field name_len int
end

global kd-nt
global kd-ntn
global kd-ntc
global kd-own           # the definition the log's ops are of now
global kd-last          # the kind of the let name read last

# A note at the end of the log.
[*, what:int, kind:int, cell:int, addr:ptr | n:int] -> [*]
word kd-note
    let what k cell a n in
        lg-on @ lg-mute @ 0 == and lg-n @ lg-guards >= and k 0 >= and not if ret end
        kd-nt kd-ntn kd-ntc KindNote.size sr-room
        kd-nt @ kd-ntn @ KindNote.[]
        let r:KindNote in
            lg-n @ r.pos! kd-own @ as int 4 * what + r.what! k r.kind! cell r.cell! a r.name! n r.name_len!
        end
        kd-ntn kd-ntn @ 1 + !
        k kd-cells 1 == if k ft-float? if ft-ev 2 ! end else ft-ev 2 ! end
    end
end

# The log's end was taken back: the notes past it go.
[*] -> [*]
word kd-notes-cut
    while kd-ntn @ dup if 1 - kd-nt @ swap KindNote.[] KindNote.pos@ lg-n @ > end do kd-ntn kd-ntn @ 1 - ! end
end

# A let name's kind (the text after its ':' in the token): the cells the
# local takes, 1 or 2.
[*, addr:ptr | n:int] -> [* | cells:int]
word kd-local
    kd-init
    let a n in
        n 0 == if 1 ret end
        a n file @ kd-resolve
        let k in
            kd-last k !
            k 0 < if tok a ! tok-len n ! a n kd-unknown 1 ret end
            k kd-cells
            dup 2 > if
                drop
                tok a ! tok-len n !
                ct-tb-n @
                let s in
                    "[parser-kind-invalid] a local holds one or two cells; a " tb-append a n tb-append " takes " tb-append
                    k kd-cells tb-dec
                    s tb-take str-text tok-fail 1
                end
            end
        end
    end
end

# The first `:` of an item (-1: it has none), but for the one in the full name of a
# file's private type, `FILE.sl:NAME`.
[*, addr:ptr | n:int] -> [* | i:int]
word kd-colon
    let a n in
        n for i in
            a i + u8@ ':' == if
                i 3 > and-if a i + 3 - 3 ".sl" s= end not if i ret end
            end
        end
        -1
    end
end

# The cells an item of an effect stands for, NAME or NAME:KIND
# (kd-file: the file the effect is in).
[*, addr:ptr | n:int] -> [* | cells:int]
word kd-item-cells
    let a n in
        a n kd-colon
        let i in
            i 0 < if 1 ret end
            a i + 1 + n i - 1 - fx-trim
        end
    end
    # (an :asm word's operand, KIND:REG: a cell, a vector two)
    2dup kd-colon
    let a n j in
        a j 0 < if n else j end kd-file @ kd-resolve
        dup 0 < if drop 1 ret end
        kd-cells
        j 0 >= if
            2 == n j - 5 >= and-if a j + 1 + 3 "xmm" s= end and if 2 else 1 end
        end
    end
end

global kd-file          # the file whose effect is read (a files entry, 0: none)

# --emit-kinds: each kind on a line, NAME FORM BASE CELLS PARTS (parts
# separated by commas, - when it is no tuple), on stdout.
[*] -> [*]
word kd-emit
    kd-init
    kd-n @ for i in
        i kd-form 9 == i K-CODE == or i kd-ent Kind.args@ 0 != or if continue end
        ct-tb-n @
        let s in
            i kd-name tb-append ' ' tb-byte
            i kd-form-name tb-append ' ' tb-byte
            i kd-base kd-name tb-append ' ' tb-byte
            i kd-cells tb-dec ' ' tb-byte
            i kd-form 6 == if
                i kd-cells for j in
                    j if ',' tb-byte end
                    i kd-parts j 8 * + @ kd-name tb-append
                end
            else '-' tb-byte end
            '\n' tb-byte
            1 ct-tb s + ct-tb-n @ s - write-all
            ct-tb-n s !
        end
    end
end

# ---------------------------------------------------------------------------
#  Signatures: the kinds a word takes and leaves
# ---------------------------------------------------------------------------
# A cell's kind: its id in bits 0-15 (0: any, or not known), its place in a
# tuple in 16-23 (from 0; a tuple's cell only), bit 24 a literal's, bit 25
# the literal 0's, bit 26 a word's address or quotation (the entry's number
# in bits 32-55, how many cells it captured in 56-61, bit 62 a `q( )`), bit 27 the address of a frame's cell (its frame's number
# from bit 32 on, the cell from 48 on), bit 28 a literal's that is as large
# as the bits of a float (0x3ff0000000000000 for 1.0), bit 29 a literal's
# under 65536 (as a mask it takes an address's offset in its page), bit 30
# a value's a test found to be none of its kind (that kind from bit 32 on),
# bit 31 an integer from where the program's kinds over int are not known, of
# a C function or given to a quotation: it fits them.

[*] -> [* | int]
inline word KC-LIT 0x1000000 end
[*] -> [* | int]
inline word KC-ZERO 0x2000000 end
[*] -> [* | int]
inline word KC-WORD 0x4000000 end
[*] -> [* | int]
inline word KC-CELL 0x8000000 end
[*] -> [* | int]
inline word KC-BITS 0x10000000 end
[*] -> [* | int]
inline word KC-SMALL 0x20000000 end
[*] -> [* | int]
inline word KC-NONE 0x40000000 end
[*] -> [* | int]
inline word KC-CINT 0x80000000 end

# (Sig.ins)
[*] -> [* | int]
inline word SIG-TAIL 0x200000000 end
[*] -> [* | int]
inline word SIG-QUOTE 0x800000000 end

# The word whose address or quotation the cell is.
[* | c:int] -> [* | entry:Entry]
word kc-word 32 shr 0xffffff band dict swap Entry.[] end

[* | c:int] -> [* | n:int]
word kc-captured 56 shr 63 band end

# A `q( )`, not a word of the program's.
[* | c:int] -> [* | bool]
word kc-quote? 62 shr 1 band end

global kf-tabn          # how many there were
global kf-tab           # by entry: 0 not made, 1 none, 2-99 an operator's rule, else its signature
global kf-quiet         # an unknown kind is not told (it may be defined further on)
global kf-ino           # an item's: whether a side has a kind or a name of the other's

[*, sig:Sig | i:int] -> [* | cell:SigCell]
inline word kf-cell SigCell.size * + Sig.size + end

[* | cells:int] -> [* | bytes:int]
inline word sig-size SigCell.size * Sig.size + end

[* | c:int] -> [* | id:int]
inline word kc-id 0xffff band end

# A side's items (its text) as the signature's cells from there on.
[*, cells:SigCell, addr:ptr, n:int, e:Entry | out:int] -> [*]
word kf-side
    let p a n e out in
        0
        let st in
            n 1 + for i in
                i n == or-if a i + u8@ dup ',' == swap '|' == or end if
                    a st + i st - fx-trim
                    let xa xn in
                        i 1 + st!
                        xn 0 > and-if xn 1 == and-if xa u8@ '*' == end not end if
                            p xa xn e kf-item p!
                        end
                    end
                end
            end
        end
    end
end

# An item, NAME or NAME:KIND, as its cells.
[*, cells:SigCell, addr:ptr, n:int | entry:Entry] -> [* | cells:SigCell]
word kf-item
    let p:SigCell a n e in
        a n fx-bare n! a!
        0
        while dup n < and-if a over + u8@ ':' != end do 1 + end
        let i in
            i n < if
                a i + 1 + n i - 1 - fx-trim
                let ka kn in
                    ka kn kd-file @ kd-resolve
                    let k in
                        k 0 < if
                            kn 0 > if e ka kn kw-unknown-kind end
                            0 k!
                        end
                        k if kf-ino 1 ! end
                        k kd-cells for j in
                            k k kd-form 6 == if j 16 shl bor end p.kind!
                            -1 p.like! 0 p.code! a p.item! n p.item_len!
                            SigCell.size p+!
                        end
                    end
                end
            else
                0 p.kind! -1 p.like! 0 p.code! a p.item! n p.item_len!
                SigCell.size p+!
            end
        end
        p
    end
end

# The name of the cell's item, without its kind.
[* | cell:SigCell] -> [*, addr:ptr | n:int]
word kf-name
    dup SigCell.item@ swap SigCell.item_len@
    let a n in
        n for i in a i + u8@ ':' == if a i fx-trim ret end end
        a n
    end
end

# Each output without a kind whose name one input has is that input.
[* | sig:Sig] -> [*]
word kf-carry
    let s:Sig in
        s.ins@ let nin in
            s.outs@ for i in
                s nin i + kf-cell
                let o:SigCell in
                    o.kind@ 0 == o.like@ 0 < and if
                        o kf-name -1
                        let a n at in
                            nin for j in
                                s j kf-cell kf-name a n s= if at -1 == if j else -2 end at! end
                            end
                            at 0 >= if s at kf-cell SigCell.kind@ 0xff0000 band 0 == if at o.like! kf-ino 1 ! end end
                        end
                    end
                end
            end
        end
    end
end

# The letter that is the type of a cell of an effect written as syntax (0: none).
[* | cell:SigCell] -> [* | c:int]
word kf-letter
    dup SigCell.kind@ if drop 0 ret end
    dup SigCell.item@ swap SigCell.item_len@
    let a n in
        # (`_2a`: a register's, see ef-letter-reg; `_2:any` is none)
        n 2 > and-if a u8@ '_' == a 1 + u8@ '0' - 10 u< and a n ':' index_of_byte 0 < and end if n 1 - a+! 1 n! end
        n 1 == if a u8@ dup 'a' - 26 u< not if drop 0 end else 0 end
    end
end

# The cells of one letter are of one type: each says which input has it first.
[*, sig:Sig | entry:Entry] -> [*]
word kf-letters
    lw-rec Def.effect@ 0 == if drop ret end
    let s:Sig in
        s.ins@ 0xffffffff band
        let nin in
            nin s.outs@ + for i in
                s i kf-cell SigCell.kind@ kc-id kd-ent Kind.open@ if 1 s.open! end
                s i kf-cell kf-letter
                let l in
                    l if
                        i nin min for j in
                            s j kf-cell kf-letter l == if s i kf-cell j SigCell.like! kf-ino 1 ! break end
                        end
                    end
                end
            end
        end
    end
end

# The rule of an operator or stack word of core.sl's (1: none), and that of
# a word of quot.sl's, which goes with its signature.
[*, addr:ptr | n:int] -> [* | rule:int]
word kf-rule
    match
        ["+"] => 2 ["-"] => 3 ["*"] => 4 ["/"] => 4 ["shl"] => 4 ["shr"] => 5 ["sal"] => 4 ["sar"] => 4
        ["%"] => 5 ["min"] => 6 ["max"] => 6 ["band"] => 7 ["bor"] => 7 ["bxor"] => 7
        ["=="] => 8 ["!="] => 8 ["<"] => 8 [">"] => 8 ["<="] => 8 [">="] => 8
        ["and"] => 9 ["or"] => 9 ["not"] => 10 ["neg"] => 11 ["abs"] => 11 ["bnot"] => 11
        ["inc"] => 12 ["dec"] => 12 ["@"] => 13 ["!"] => 14 ["quot"] => 15 ["_quot_static"] => 15
        ["qcall"] => 16 ["curry"] => 17 ["_quot_room"] => 17 ["_quot_put"] => 17
        [_] => 1
    end
end

# A signature, or a small number in place of one, let go of.
[* | sig:ptr] -> [*]
word sig-free dup 100 >= and-if dup Sig.shared@ not end if hfree else drop end end

[* | cells:int] -> [* | sig:Sig]
word sig-new sig-size halloc dup 0 Sig.shared! dup 0 Sig.open! end

# The word's signature (1: none has a kind or a name on both sides; 2-99:
# an operator's rule).
[* | entry:Entry] -> [* | sig:any]
word kf-of
    dup entry-no 8 * kf-tab @ +
    let e at in
        at @ dup if ret end drop
        at 1 !
        e kf-make
        dup at swap !
    end
end

# The cells of an :asm word that declares its operands: the declaration's
# names and kinds (the record has the top one first).
[*, sig:Sig | entry:Entry] -> [*]
word kf-operands
    dup ad-rec
    let s:Sig e d:AsmDecl in
        s.ins@ for i in
            s.ins@ 1 - i - d ad-in
            let it:OperandIn in s i kf-cell it it.kind@ it.kind_len@ e kf-operand end
        end
        s.outs@ for i in
            s.outs@ 1 - i - d ad-out
            let it:OperandOut in s s.ins@ i + kf-cell it it.kind@ it.kind_len@ e kf-operand end
        end
    end
end

[*, cell:SigCell, item:ptr, kind:ptr, kind_len:int | entry:Entry] -> [*]
word kf-operand
    let p:SigCell it:OperandIn ka kn e in
        0 p.kind! -1 p.like! 0 p.code! it.name@ p.item! it.name_len@ p.item_len!
        ka 0 == kn 0 == or if ret end
        ka kn kd-file @ kd-resolve
        let k in
            k 0 < if e ka kn kw-unknown-kind ret end
            # (a:any is no letter: see kf-letter)
            k 0 == if ka kn + it.name@ - p.item_len! end
            # (one register: a kind of one cell, but for a vector's)
            k kd-cells 1 == if k p.kind! kf-ino 1 !
            elif it.half@ if k 2 it.half@ - 16 shl bor p.kind! kf-ino 1 ! end
        end
    end
end

# known-name, for what is only told: a copy of the library's words is as good as the library's.
[* | entry:Entry] -> [*, a:ptr | n:int]
word library-name
    let e:Entry in
        e known-name dup 0 == and-if e lw-rec Def.file@ let f in f 0 != and-if f own-file? not end end end if 2drop e.name@ e.name_len@ end
    end
end

[* | entry:Entry] -> [* | sig:any]
word kf-make
    let e:Entry in
        e.kind@ 7 == if e kf-extern ret end
        e library-name kf-rule let r in
            r 15 >= if
                e kf-sig dup 100 >= if kf-alone dup dup Sig.ins@ r 40 shl bor Sig.ins! end ret
            end
            r 1 != if r ret end
        end
        e kf-sig
    end
end

# The word's signature by its effect (1: none).
[* | entry:Entry] -> [* | sig:any]
word kf-sig
    let e in
        e effect-of if 1 ret end
        e kf-build dup 0 == if
            drop
            e kf-tail dup 1 != if ret end
            drop e kf-field ret
        end
        kf-ino @ not if drop 1 end
    end
end

# That of a word whose effect varies, just read: the inputs after its `...`
# (1: none has a kind).
[* | entry:Entry] -> [* | sig:any]
word kf-tail
    fx-ok @ fx-in @ 0 < and fx-ina @ 0 != and not if drop 1 ret end
    fx-ina @ fx-inn @ 2dup cp-rest
    let e a n from in
        from 0 == from n >= or if 1 ret end
        from a+! n from - n!
        a n fx-count
        let k in
            k 0 <= if 1 ret end
            kf-ino 0 !
            k sig-new
            let s:Sig in
                k SIG-TAIL bor s.ins! 0 s.outs!
                s 0 kf-cell a n e 0 kf-side
                s e kf-letters
                kf-ino @ if s else s hfree 1 end
            end
        end
    end
end

# The signature as one that may be changed: words with the same effect share theirs.
[* | sig:Sig] -> [* | sig:Sig]
word kf-alone
    let s:Sig in
        s.ins@ 0xffffffff band s.outs@ + sig-size
        let size in size halloc dup s size memmove dup 0 Sig.shared! end
    end
end

# The signature its effect or its operands' declaration gives (0:
# it has none, or the effect varies); kf-ino is set when it says a kind or
# has a name on both sides.
[* | entry:Entry] -> [* | sig:any]
word kf-build
    let e:Entry in
        e.kind@ 7 == if e kf-extern ret end
        e fx-read
        fx-ok @ and-if fx-in @ 0 >= fx-out @ 0 >= and end not if 0 ret end
        # (another word's with the same effect)
        e lw-rec Def.effect@ dup if Effect.same@ end
        dup and-if dup EffectText.cells@ FxMemo.ina@ fx-ina @ == end not if drop 0 end
        let same:EffectText in
            same and-if same.sig@ end if same.sig_kinds@ kf-ino! same.sig@ ret end
            e fx-out @ kf-made let s:Sig in
                same if 1 s.shared! s same.sig! kf-ino @ same.sig_kinds! end
                s
            end
        end
    end
end

# The signature of the effect just read (fx-read), with so many outputs.
[*, e:Entry | outs:int] -> [* | sig:Sig]
word kf-made
    let e:Entry outs in
        kf-ino 0 !
        fx-in @ outs + sig-new
        let s:Sig in
            fx-in @ s.ins! outs s.outs!
            fx-outa @ fx-outn @
            let oa on in
                oa if
                    s 0 kf-cell fx-ina @ fx-inn @ e 0 kf-side
                    s s.ins@ kf-cell oa on e 1 kf-side
                else
                    s e kf-operands
                end
            end
            s e kf-letters
            s kf-carry
            s
        end
    end
end

# ---- C functions

# An extern's, read from its C declaration (1: it has none).
[* | entry:Entry] -> [* | sig:any]
word kf-extern
    let e:Entry in
        e.body@ e lw-rec Def.at@
        let g:ExternSig p in
            g 0 == if 1 ret end
            g.bare@ if 1 ret end
            e extern-c? not if 1 ret end
            g.count@ g.result@ 0 != g fnptr-extern?
            let nin nout fnptr in
                # (a variadic function pointer: its address is after the
                # extra arguments, not checked either)
                fnptr g.variadic@ 0 != and if -1 nin+! end
                nin nout + sig-new
                let s:Sig in
                    nin g.variadic@ if 0x100000000 bor end s.ins! nout s.outs!
                    while p u8@ '(' != do 1 p+! end
                    fnptr if
                        # (RET (*NAME)(...): the first `(` ends the result)
                        nout if s nin kf-cell p kc-type 0 kf-ctype end
                        g.variadic@ not if s nin 1 - kf-cell "ptr" 0 kf-ctype end
                        1 p+!
                        while p u8@ '(' != do 1 p+! end
                    else
                        nout if s nin kf-cell p kc-result 0 kf-ctype end
                    end
                    nin fnptr g.variadic@ 0 == and if 1 - end for i in
                        1 p+!
                        p kc-param-end
                        let q in
                            s i kf-cell p q p - 1 kf-ctype
                            q p!
                        end
                    end
                    s
                end
            end
        end
    end
end

# The result's type, before the function's name and its `(`.
[* | open:ptr] -> [*, addr:ptr | n:int]
word kc-result
    while dup 1 - u8@ c-space? do 1 - end
    while dup 1 - u8@ c-word? over 1 - u8@ dup '.' == swap ':' == or or do 1 - end
    kc-type
end

# The type before end, up to the extern.
[* | end:ptr] -> [*, addr:ptr | n:int]
word kc-type
    dup dup
    let e p q in
        begin
            while q 1 - u8@ dup c-space? swap '*' == or do -1 q+! end
            q
            while dup 1 - u8@ dup c-word? swap '.' == or do 1 - end
            let w in
                w q == if break end
                w q w - "extern" s= if break end
                w q! w p!
            end
        again
        p e p -
    end
end

# The `,` or `)` a parameter ends at.
[* | addr:ptr] -> [* | addr:ptr]
word kc-param-end
    0
    let q depth in
        begin
            q u8@
            let c in
                c 0 == if break end
                c '(' == if 1 depth+!
                elif c ')' == if depth 0 == if break end -1 depth+!
                elif c ',' == depth 0 == and if break end
            end
            1 q+!
        again
        q
    end
end

# A cell of the C type written there (with a parameter's name after it).
[*, cell:SigCell, addr:ptr, n:int | param:int] -> [*]
word kf-ctype
    0 0 0 0 0
    let cell:SigCell a n param stars w wn w2 wn2 in
        a n fx-trim n! a!
        0 cell.kind! -2 cell.like! 0 cell.code! a cell.item! n cell.item_len!
        0
        let i in
            while i n < do
                a i + u8@
                let c in
                    c '*' == c '[' == or c '(' == or if 1 stars+! end
                    c c-word? not if 1 i+! continue end
                end
                i
                while dup n < and-if a over + u8@ dup c-word? swap '.' == or end do 1 + end
                let j in
                    a i + j i - kc-qualifier? not if w w2! wn wn2! a i + w! j i - wn! end
                    j i!
                end
            end
        end
        # (the last of several is the parameter's name)
        param w2 0 != and if w2 w! wn2 wn! end
        w 0 == if ret end
        ce-namen @ if w wn ce-named wn! w! end
        w wn stars kd-type-kind
        let k in
            k K-INT == if w wn kc-int-type? not if ret end end
            k k K-INT == param 0 == and if KC-CINT bor end cell.kind!
        end
    end
end

# A word of a C type that says nothing of its kind.
[*, addr:ptr | n:int] -> [* | bool]
word kc-qualifier?
    match
        ["const"] => 1 ["volatile"] => 1 ["restrict"] => 1 ["register"] => 1
        ["struct"] => 1 ["union"] => 1 ["enum"] => 1 ["extern"] => 1
        [_] => 0
    end
end

# The name of one of C's integer types (one that holds addresses too is
# not told from them).
[*, addr:ptr | n:int] -> [* | bool]
word kc-int-type?
    let a n in
        a n
        match
            ["int"] => 1 ["long"] => 1 ["short"] => 1 ["char"] => 1 ["signed"] => 1 ["unsigned"] => 1
            ["i8"] => 1 ["i16"] => 1 ["i32"] => 1 ["i64"] => 1 ["u16"] => 1 ["u32"] => 1 ["u64"] => 1
            ["isize"] => 1 ["usize"] => 1
            ["intptr_t"] => 0 ["uintptr_t"] => 0
            [_] => n 2 > and-if a n + 2 - 2 "_t" s= end
        end
    end
end

# The consts made with a kind (a C enum's, or by compile-time code): by
# entry, the kind (0: none).

global kc-tab
global kc-tabc

[*, entry:Entry | id:any] -> [*]
word kc-set
    swap entry-no
    let id i in
        i kc-tabc @ >= if
            i 1024 + kc-tabc @ 2 * max
            let cap in
                cap 8 * halloc
                let m in
                    m cap 8 * 0 fill-bytes
                    kc-tabc @ if m kc-tab @ kc-tabc @ 8 * memmove kc-tab @ hfree end
                    kc-tab m !
                end
                kc-tabc cap !
            end
        end
        kc-tab @ i 8 * + id !
    end
end

[* | entry:Entry] -> [* | id:any]
word kc-get entry-no dup kc-tabc @ < if 8 * kc-tab @ + @ else drop 0 end end

# ---- Effects given by compile-time code (ct-def-set-kinds)

struct GivenEffect
    field name ptr
    field name_len int
    field text ptr
    field text_len int
    field next int          # the next of its hash chain (from 1, 0: none)
    field file File*        # where it was given: its kinds are named as there
    field codes ptr         # the code in it with an effect (GivenCode)
    field written ptr       # as it was given
    field written_len int
end

global ks-tab           # by name: GivenEffects
global ks-n
global ks-tabc
global ks-buckets       # 256 cells

# The name's (0: none).
[*, addr:ptr | n:int] -> [* | rec:GivenEffect]
word ks-find
    ks-n @ 0 == if 2drop 0 ret end
    over over ks-bucket @
    let a n i in
        while i do
            ks-tab @ i 1 - GivenEffect.[]
            let r:GivenEffect in
                r.name@ r.name_len@ a n s= if r ret end
                r.next@ i!
            end
        end
        0
    end
end

[*, addr:ptr | n:int] -> [* | addr:ptr]
word ks-bucket 0xcbf29ce484222325 -rot fnv-bytes dup 32 shr bxor 255 band 8 * ks-buckets @ + end

# The name's effect, instead of the one it had.
[*, addr:ptr, n:int, text:ptr | text_n:int] -> [*]
word ks-put
    c-copy-n
    let a n t tn in
        ks-buckets @ 0 == if ks-buckets 2048 halloc dup 2048 0 fill-bytes ! end
        a n ks-find dup if let r:GivenEffect in
            r.text.addr ev-keep-cell r.text_len.addr ev-keep-cell r.file.addr ev-keep-cell r.codes.addr ev-keep-cell r.written.addr ev-keep-cell r.written_len.addr ev-keep-cell
            t r.text! tn r.text_len! file @ r.file! 0 r.codes!
        end ret end drop
        ks-tab ks-n ks-tabc GivenEffect.size sr-room
        ks-tab @ ks-n @ GivenEffect.[] a n ks-bucket
        let r:GivenEffect b in
            a n c-copy r.name! n r.name_len! t r.text! tn r.text_len! b @ r.next!
            file @ r.file! 0 r.codes!
            ks-n ks-n @ 1 + !
            b ks-n @ !
        end
    end
end

ifdef L2S_LIBRARY
# The effects given from the n-th on, by an eval that failed, undone.
[* | n:int] -> [*]
word ks-cut
    let n in
        while ks-n @ n > do
            ks-tab @ ks-n @ 1 - GivenEffect.[]
            let r:GivenEffect in r.name@ r.name_len@ ks-bucket r.next@ ! end
            ks-n ks-n @ 1 - !
        end
    end
end
endif

# fx-read for a word whose effect compile-time code gave (0: it did not).
[* | entry:Entry] -> [* | bool]
word ks-read
    dup Entry.name@ over Entry.name_len@ ks-find
    let e r:GivenEffect in
        r 0 == if 0 ret end
        fx-clear
        kd-file r.file@ dup 0 == if drop e lw-rec Def.file@ end !
        r.text@ r.text_len@ 0 fx-line-from drop
        1
    end
end

# A const with an effect given: its value's kind.
[* | entry:Entry] -> [*]
word ks-const
    let e:Entry in
        e.name@ e.name_len@ ks-find 0 == if ret end
        e kf-build
        let s:Sig in
            s and-if s.outs@ 1 == s.ins@ 0 == and end if e s 0 kf-cell SigCell.kind@ kc-id kc-set end
            s sig-free
        end
    end
end

# ct-def-set-kinds [*, name:any | text:any] -> [* | ok:bool]: the word's effect is
# the text's, as if it stood above it (ok 0: no effect in it).
[*] -> [*]
word b-def-set-kinds
    "ct-def-set-kinds" cpop-string-for str-text
    "ct-def-set-kinds" cpop-string-for str-text
    let t tn a n in
        # (as it is written above a word; a name may stand alone)
        t tn c-copy-n
        let w wn in
            0 ef-codes!
            1 ef-loose! t tn ef-form 0 ef-loose!
            dup if tn! t! else 2drop end
            fx-clear
            t tn 0 fx-line-from drop
            fx-ok @ 0 == if 0 cpush-int ret end
            a n t tn ks-put a n ks-find
            let r:GivenEffect in ef-codes @ r.codes! w r.written! wn r.written_len! end
            a n find-name
            let e:Entry in
                e if
                    e ct-held-entry
                    # (what was known of it goes)
                    e fx-forget
                    e.flags@ 0xc00000000000 bnot band e.flags!
                    e entry-no dup ft-tabc @ < if ft-tab @ swap FloatSig.[] 0 FloatSig.key! else drop end
                    e.kind@ dup 1 == swap 4 == or if e ks-const end
                end
            end
        end
        1 cpush-int
    end
end

# NAME:TYPE, the type alone, or a letter for a value of any type; code with its
# effect, as it is written.
[*, entry:Entry | cell:SigCell] -> [*]
word kf-tb-item
    let e:Entry c:SigCell in
        c.like@ -2 != if c kf-name else c kf-short end
        let a n in
            c.kind@ kc-id
            let k in
                k 0 == and-if a n ef-letter? c SigCell.item@ c SigCell.item_len@ ":" has-text? not and end if a n tb-append ret end
                k kd-code? c.item@ 0 != and if e c.item@ ef-code-of else 0 end let g:GivenCode in
                    # (`_9` is what l2s_effect.sl calls one without a name)
                    g and-if n 1 > end if a u8@ '_' == a 1 + u8@ '0' - 10 u< and if 0 n! end end
                    # (whose the memory is: `own` and `tmp` stand before the item)
                    c.like@ -2 != c.item_len@ 0 != and and-if c.item@ 4 - 4 2dup "own " s= -rot "tmp " s= or end if c.item@ 4 - 4 tb-append end
                    n if a n tb-append a n "own" s= a n "tmp" s= or if ' ' else ':' end tb-byte end
                    g if k kd-name "Quot" s= not if "ptr" tb-append end g.src@ g.src_len@
                    elif k if k kd-shown else "any" end tb-append
                end
            end
        end
    end
end

# A side of a signature: "*, a:int | any", appended to ct-tb.
[*, entry:Entry, sig:Sig, from:int | n:int] -> [*]
word kf-tb-cells
    let e:Entry s from n in
        '*' tb-byte
        0
        let i in
            while i n < do
                s from i + kf-cell
                let c:SigCell in
                    c.kind@ kc-id dup if kd-cells else drop 1 end
                    let w in
                        i w + n >= if " | " else ", " end tb-append
                        e c kf-tb-item
                        w i+!
                    end
                end
            end
        end
    end
end

# The cell's name; a C parameter's, x for one without.
[* | cell:SigCell] -> [*, addr:ptr | n:int]
word kf-short
    dup SigCell.like@ -2 != if kf-name dup 0 == if 2drop "x" end ret end
    dup SigCell.item@ swap SigCell.item_len@
    let a n in
        n
        while dup 0 > and-if a over + 1 - u8@ c-word? end do 1 - end
        let at in
            0 at for i in a i + u8@ c-word? or end
            at n < and if a at + n at - else "x" end
        end
    end
end

# ct-def-kinds [* | name:any] -> [* | text:any]: the word's effect with its
# types, as it is written above a word (each way it may end when there are
# several); nil when it is not known.
[*] -> [*]
word b-def-kinds
    "ct-def-kinds" cpop-string-for str-text find-name
    let e:Entry in
        e 0 == if 7 0 cpush ret end
        ct-tb-n @
        let st in
            e lw-rec Def.effect@
            let f:Effect in
                f and-if f.text@ f.text_len@ "||" has-text? end if
                    1 f.text@ f.text_len@ ef-one-line ct-str cpush ret
                end
            end
            e.kind@ dup 1 == swap 4 == or if
                e kc-get 0 == if 7 0 cpush ret end
                "[*] -> [* | x:" tb-append e kc-get kd-shown tb-append
            else
                kf-quiet 1 !
                e kf-build dup 2 < if drop e kf-field end
                kf-quiet 0 !
                let s:Sig in
                    # (it takes or leaves any number of cells: as it is written)
                    s 2 < if
                        e lw-rec Def.effect@ let f:Effect in f if 1 f.text@ f.text_len@ ef-one-line ct-str else 7 0 end end
                        cpush ret
                    end
                    '[' tb-byte e s 0 s.ins@ 0xffffffff band kf-tb-cells
                    s.ins@ 32 shr if " ..." tb-append end
                    "] -> [" tb-append e s s.ins@ 0xffffffff band s.outs@ kf-tb-cells
                end
            end
            ']' tb-byte
            1 st tb-take cpush
        end
    end
end

# ---- The enums of C headers

global ce-int           # the type of a typedef of an enum in tdefs: this "int"
global ce-keep          # such a typedef's name is kept (`enum NAME`)
global ce-kind          # the kind of the enum whose values are read (0: none)
global ce-from          # how many kinds there were before the cimport

# An enum of a header with its tag, its typedef's name, or both.
[*, tag:ptr, tag_n:int, name:ptr | n:int] -> [*]
word ce-define
    let t tn a n in
        ce-kind 0 !
        n 0 == if t a! tn n! end
        n 0 == if ret end
        a n 7 K-INT 1 1 kd-define
        let k in
            k 0 < if ret end
            ce-kind k !
            tn if t tn k kd-alias end
        end
    end
end

# The other names of the headers' structs (a tag beside the typedef's name,
# a second typedef): NameTos.

global ce-names
global ce-namen
global ce-namec

[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-copy-n dup >r c-copy r> end

# The first name stands for the second.
[*, addr:ptr, n:int, addr:ptr | n:int] -> [*]
word ce-other
    let a n b bn in
        a n b bn s= n 0 == or if ret end
        ce-names @ ce-namen a n map-get if ret end
        ce-names ce-namen ce-namec NameTo.size sr-room
        ce-names @ ce-namen a n c-copy-n b bn c-copy-n map-set
    end
end

# Without a `struct ` or `union ` before it (0 0: neither is).
[*, addr:ptr | n:int] -> [*, addr:ptr|0 | n:int]
word ce-tagless
    let a n in
        n 7 > if a 7 "struct " s= if a 7 + n 7 - ret end end
        n 6 > if a 6 "union " s= if a 6 + n 6 - ret end end
        0 0
    end
end

# The cimport's (its maps of structs and typedefs).
[*] -> [*]
word ce-others
    ncknown @ for i in
        cknown i NameTo.[]
        let e:NameTo in e.name@ e.name_len@ ce-tagless dup if e.to@ e.to_len@ ce-other else 2drop end end
    end
    ntdefs @ for i in
        tdefs i NameTo.[]
        let e:NameTo in
            e.to@ e.to_len@ ce-tagless
            let b bn in bn if e.name@ e.name_len@ b bn ce-other end end
        end
    end
end

# The name of a struct's kind for one of its other names.
[*, addr:ptr | n:int] -> [*, addr:any | n:any]
word ce-named
    let a n in
        8 for
            a n kd-find-last-exact 0 >= if break end
            ce-names @ ce-namen a n map-get
            let e:NameTo in e 0 == if break end e.to@ a! e.to_len@ n! end
        end
        a n
    end
end

# The names of the cimport's enums under its `as` name.
[*] -> [*]
word ce-aliases
    kd-n @
    let n in
        while ce-from @ n < do
            ce-from @ kd-real dup kd-loose? if
                ct-tb-n @
                let k s in
                    alias @ alias-len @ tb-append '.' tb-byte ce-from @ kd-name tb-append
                    ct-tb s + ct-tb-n @ s - k kd-alias
                    ct-tb-n s !
                end
            else drop end
            ce-from ce-from @ 1 + !
        end
    end
end

# A const of a cimport's declarations: its enum's kind.
[* | entry:Entry] -> [*]
word ce-const
    let e:Entry in
        e.body@ dup cimp-a @ >= swap cimp-e @ < and not if ret end
        e.name@ e.name_len@
        let a n in
            n
            while dup 0 > and-if a over + 1 - u8@ '.' != end do 1 - end
            let d in cemitted ncemitted a d + n d - map-get end
            dup if NameTo.to@ dup if e swap kc-set else drop end else drop end
        end
    end
end

# ---- The fields of structs

# The kind of a value of a field's or a C parameter's type (star: a
# pointer to it).
[*, addr:ptr, n:int | star:int] -> [* | id:int]
word kd-type-kind
    let a n star in
        while n 0 > and-if a n + 1 - u8@ '*' == end do -1 n+! 1 star+! end
        star 1 > if K-PTR ret end
        n 0 == if K-ANY ret end
        a n kd-find-last-exact
        let k in
            star if k 0 >= if k kd-form 5 == if k ret end end K-PTR ret end
            a n
            match
                ["ptr"] => K-PTR
                ["f32"] => K-FLOAT ["f64"] => K-FLOAT ["float"] => K-FLOAT ["double"] => K-FLOAT
                ["u8"] => K-INT ["uint8_t"] => K-INT
                ["bool"] => K-FLAG ["_Bool"] => K-FLAG
                [_] =>
                    k K-STR > if k elif a u8@ digit-value 10 < if K-ANY else K-INT end
            end
        end
    end
end

# The kind of that name, or the one of that name under a prefix.
[*, addr:ptr | n:int] -> [* | id:int]
word kd-find-last-exact 2dup kd-find dup 0 >= if nip nip ret end drop kd-find-last end

# The signature of a struct's word, by its name (1: it is none, a size, an
# offset or a count, or a global's NAME@ or NAME-!).
[* | entry:Entry] -> [* | sig:Sig]
word kf-field
    dup Entry.name@ swap Entry.name_len@ sw-read
    dup SW-SIZE >= over SW-COUNT <= and over 0 == or over SW-GLOBAL == or over SW-LESS == or swap SW-ROOM == or if 1 else 5 sig-new dup kf-field-sig end
end

# The signature of the word sw-read read (no size, offset or count), made
# there.
[* | sig:Sig] -> [*]
word kf-field-sig
    sw-op @ match
        [1] => 1 1 [2] => 2 0 [3] => 1 1 [7] => 2 1 [8] => 2 1 [9] => 3 0
        [_] => 2 1
    end
    sw-op @ dup SW-GET == over SW-SET == or over SW-ELEM-GET == or swap SW-ELEM-SET == or
    and-if sw-f @ FieldRec.access@ 9 == end
    let s:Sig nin nout two in
        two if nin sw-op @ dup SW-SET == swap SW-ELEM-SET == or if 1 + end nin! end
        nin s.ins! nout two if nout + end s.outs!
        s 0 kf-cell sw-s @ sr-kind "p" kf-put
        sw-op @ SW-ELEM >= if s 1 kf-cell K-INT "i" kf-put end
        sw-f @
        let f:FieldRec in
            two if
                s.ins@ s.outs@ + 1 -
                let last in
                    s last 1 - kf-cell f sf-kind f.name@ f.name_len@ kf-put
                    s last kf-cell f sf-kind 1 16 shl bor f.name@ f.name_len@ kf-put
                end
                ret
            end
            s nin nout + 1 - kf-cell
            sw-op @ match
                [3] => f.struct@ if f sf-kind else K-PTR end "addr"
                [7] => f.struct@ if f sf-kind else K-PTR end "addr"
                [10] => sw-s @ sr-kind "p"
                [_] => f sf-kind f.name@ f.name_len@
            end
            kf-put
        end
    end
end

# A signature's cell of that kind and name.
[*, cell:SigCell, kind:int, name:ptr | name_n:int] -> [*]
word kf-put
    let c:SigCell k a n in k c.kind! -1 c.like! 0 c.code! a c.item! n c.item_len! end
end

# ---------------------------------------------------------------------------
#  What fits
# ---------------------------------------------------------------------------

# The kind of the cell taken alone: a tuple's part's own (of a string
# literal's too: its length is no literal number).
[* | c:int] -> [* | c:any]
word kc-one
    let c in
        c KC-CELL band if K-PTR ret end
        c kc-id dup if kd-form 6 == end not if c ret end
        c kc-id kd-parts c 16 shr 255 band 8 * + @
    end
end

# Whether the operator is band.
[* | op:LogOp] -> [* | bool]
word kc-band? dup LogOp.a@ swap LogOp.n@ "band" s= end

# An integer literal's kind.
[* | n:int] -> [* | c:int]
word kc-literal
    dup 0 == if drop K-INT KC-LIT bor KC-ZERO bor ret end
    dup 0 > over 65536 < and if drop K-INT KC-LIT bor KC-SMALL bor ret end
    dup 0 < if neg dup 0 > if 2 * end end
    dup 0 < swap 0x10000000000000 >= or if K-INT KC-LIT bor KC-BITS bor else K-INT KC-LIT bor end
end
wrapping

# What a kind of its own is made over in the end.
[* | id:int] -> [* | id:int]
word kc-root while dup kd-form 4 == do kd-base end end

# The program's kind that the kind is made over; 0 when there is none.
[* | id:int] -> [* | id:int]
word kd-parent
    dup kd-form
    match
        [4] => kd-base
        [5] => kd-base
        # (a tuple made of cells is its own base)
        [6] => dup kd-base tuck == if drop 0 end
        [_] => drop 0
    end
    dup K-STR <= if drop 0 end
end

# Whether k is p or is made over it, in any number of steps.
[*, k:int | p:int] -> [* | bool]
word kd-under?
    let k p in
        while k do
            k p == if 1 ret end
            k kd-parent k!
        end
        0
    end
end

# The nearest kind both are or are made over; 0 when there is none.
[*, i:int | j:int] -> [* | id:int]
word kd-common
    let i j in
        while i do
            j i kd-under? if i ret end
            i kd-parent i!
        end
        0
    end
end

# An enum of a C header.
[* | id:int] -> [* | bool]
word kd-loose? dup kd-form 7 == if kd-parts 0 != else drop 0 end end

# A text's address where a struct is asked for: most often a word took one of the text's two
# cells for all of it (`swap` for `rot`).
[*, c:int | id:int] -> [* | bool]
word kc-text-as? swap 0xffffff band K-STR == over kd-form 5 == and swap kd-ent Kind.args@ 0 == and end

# A cell of kind c fits where one of the kind is asked (a kind of one cell).
[*, c:int | id:int] -> [* | bool]
word kc-fits?
    2dup kc-text-as? if 2drop 0 ret end
    swap kc-one
    let p c in
        c kc-id
        let k in
            p 0 == k 0 == or k p == or if 1 ret end
            p K-STR > if
                k p kd-under? if 1 ret end
                p kd-ent Kind.args@ if
                    # (`List` and `ptr` alone do not say of what)
                    p kd-base let b in
                        k b == if b K-PTR != or-if c KC-WORD band 0 == end ret end
                        k kd-held let h in h and-if h kd-base b == end if h p kd-args-fit? ret end end
                        b K-PTR == and-if p kd-parts @ 0 <= end if k kd-form 5 == c KC-ZERO band 0 != or ret end
                    end
                end
            end
            p kd-form
            match
                [1] => k kd-form 1 == k kd-loose? or
                [2] => k kd-form 5 == c KC-ZERO band 0 != or
                [3] => c KC-ZERO KC-BITS bor band 0 !=
                [4] => c kc-flexible? p kc-root kd-form k kd-form == and
                [5] => k K-PTR == if c KC-WORD band 0 == p K-CODE == or else c KC-ZERO band 0 != end
                [7] => p kd-loose? c KC-CINT band 0 != or k kd-form 1 == and
                [8] => c KC-ZERO KC-CINT bor band 0 !=
                [_] => 0
            end
        end
    end
end

# A cell that fits a kind over its own: a literal, an integer of C's.
[* | c:int] -> [* | bool]
word kc-flexible? KC-LIT KC-CINT bor band 0 != end

# What a cell is where paths with these kinds meet.
[*, a:int | b:int] -> [* | c:any]
word kc-join
    let a b in
        a b == if a ret end
        # (none of its kind on one path, one on the other)
        a KC-NONE band if a 32 shr b kc-id == if b ret end end
        b KC-NONE band if b 32 shr a kc-id == if a ret end end
        a KC-CELL band b KC-CELL band or if
            a kc-one a! b kc-one b!
            a b == if a ret end
        end
        # (an integer of C's stays one, also with a literal on the other path)
        a b bor KC-CINT band if
            a kc-id b kc-id == a kc-flexible? and b kc-flexible? and if K-INT KC-CINT bor ret end
        end
        # (the same kind: a literal when both are)
        a 0xffffff band b 0xffffff band == if
            a b band 0x13ffffff band
            # (0 and a float's bits: both may be a float)
            a KC-ZERO KC-BITS bor band 0 != b KC-ZERO KC-BITS bor band 0 != and if KC-BITS bor end
            ret
        end
        a kc-one b kc-one
        let x y in
            x kc-id 0 == y kc-id 0 == or if 0 ret end
            x kc-id y kc-id
            let i j in
                i j == if i ret end
                x KC-LIT band 0 != if x j kc-fits? if j ret end end
                y KC-LIT band 0 != if y i kc-fits? if i ret end end
                x KC-CINT band j kd-form 4 == and if x j kc-fits? if j ret end end
                y KC-CINT band i kd-form 4 == and if y i kc-fits? if i ret end end
                i j kd-common dup if ret end drop
                i kd-form 1 == j kd-form 1 == and if K-INT ret end
                i kd-form dup 2 == swap 5 == or j kd-form dup 2 == swap 5 == or and if K-PTR ret end
                0
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Types in brackets
# ---------------------------------------------------------------------------
# `da_push [*, xs:List(a) | x:a]`: what the call's arguments have in their
# brackets says what each letter is.

sized_global kb-let 208 # by letter: the kind it is in the call looked at (0: not known)
sized_global kb-args 256 # what the inputs of such types are given (0: not known)
global kb-wide          # a letter's kind of more than one cell, found then (0: none)

[*] -> [*]
word kb-begin kb-let 208 0 fill-bytes 0 kb-wide! end

[* | letter:int] -> [* | addr:ptr]
inline word kb-at 'a' - 8 * kb-let + end

# The letters of p, a type of an effect's, by the argument's kind k.
[*, p:int | k:int] -> [*]
word kb-bind
    kd-held
    let p k in
        k 0 == or-if k kd-base p kd-base != end if ret end
        p kd-ent Kind.args@ for i in
            p kd-parts i cells + @ k kd-parts i cells + @
            let x y in
                y 0 > if
                    x 0 < if
                        x neg kb-at @ 0 == if x neg kb-at y ! end
                        y kd-cells 1 > if y kb-wide! end
                    elif x and-if x kd-ent Kind.open@ end if x y kb-bind end
                end
            end
        end
    end
end

# A letter that is two cells in this call is the type of a value, too.
[* | sig:Sig] -> [* | bool]
word kb-valued?
    let s:Sig in
        s.ins@ 0xffffffff band s.outs@ + for i in
            s i kf-cell kf-letter dup and-if dup kb-at @ kd-cells 1 > end if drop 1 ret end drop
        end
        0
    end
end

# The kind with what its letters are.
[* | k:int] -> [* | id:int]
word kb-made
    let k in
        k kd-ent Kind.open@ not if k ret end
        k kd-ent Kind.args@ cells ct-alloc 0
        let parts open in
            k kd-ent Kind.args@ for i in
                k kd-parts i cells + @
                let x in
                    x 0 < if x neg kb-at @ dup if x! else drop end
                    elif x if x kb-made x! end
                    x 0 < or-if x kd-ent Kind.open@ end if 1 open! end
                    parts i cells + x !
                end
            end
            k kd-base parts open kd-apply
        end
    end
end

# The kind the input i, of the type p, is given.
[*, p:int, i:int | k:int] -> [*]
word kb-given
    let p i k in
        i 32 < if
            k kd-held let h in kb-args i cells + h and-if h kd-base p kd-base == end or-if k p kd-base == end if k else 0 end ! end
        end
        p k kb-bind
    end
end

# What a call's output is by the letters (-1: they do not say).  An output of an
# input's name and type is what was given (a Points stays one).
[*, sig:Sig | cell:SigCell] -> [* | id:int]
word kb-out
    let s:Sig c:SigCell in
        c.kind@ dup if
            kc-id dup kd-ent Kind.open@ if
                s.ins@ 0xffffffff band 32 min for i in
                    s i kf-cell let in_:SigCell in
                        in_.kind@ kc-id over == and-if in_ kf-name c kf-name s= end and-if kb-args i cells + @ end if drop kb-args i cells + @ ret end
                    end
                end
                kb-made
            else drop -1 end
            ret
        end drop
        c kf-letter let l in
            l and-if l kb-at @ 0 != end if l kb-at @ dup kd-cells 1 > if drop 0 end else -1 end
        end
    end
end

# A pointer's kind that says what it points to (0: another kind).
[* | k:int] -> [* | id:int]
word kd-moves
    dup FT-CELL band if drop 0 end
    kd-held dup and-if dup kd-base K-PTR == end not if drop 0 end
end

# The kind of a pointer moved by some bytes: what it points to stays.
[* | k:int] -> [* | id:int]
word kd-moved kd-moves dup 0 == if drop K-PTR end end

# ---------------------------------------------------------------------------
#  The walk
# ---------------------------------------------------------------------------
# After the stack check followed a definition's paths (each op's depth and
# whether it is reached are known), its ops are gone through once in their
# order with the kinds of the cells: a jump forward leaves its kinds at its
# target, where they are joined; a jump back to a loop's head whose kinds
# differ from those the head started with widens them there, and the
# definition is gone through again (the warnings are the last round's).

# A local a test left none of its kind.
struct Narrowed
    field slot FrameCell*
    field from int          # the ops it holds in
    field end int
    field way int           # see kw-none; 0: it is not 0 there
end

# A frame the code enters.
struct KindFrame
    field outer int         # the one around it (its number, 0: none)
    field cells int
    field at FrameCell*
end

# What is kept of a frame's cell.
struct FrameCell
    field kind int          # -1: nothing stored yet
    field name ptr          # a let local's with a kind of its own (0 0: none)
    field name_len int
end

# The kinds kept at an op, their cells after it.
struct KindsAt
    field round int
    field frame int
end

global kd-off           # -W no-kinds
global kw-e             # the definition
global kw-ops
global kw-n
global kw-sdep          # the depth at each op (a cell each)
global kw-seen          # whether each op is reached (a byte each)
global kw-tgt           # where the branches go, as fx-follow-ops has it
global kw-lh            # which ops are loops' heads (a byte each)
global kw-end           # the depth at the end
global kw-nin           # how far below its start it reads the stack
global kw-st            # 64 cells: the kinds, from the lowest on
global kw-pc            # the op looked at
global kw-limn          # the locals a test left none of their kind, and
sized_global kw-lims 512 # each (Narrowed)
global kw-fr            # the innermost frame (its number, 0: none)
global kw-frs           # the frames (KindFrame), in the order the code enters them
global kw-frn
global kw-fwd           # by op: what the jumps to it left there (0: none)
global kw-heads         # by op: a loop's head's kinds
global kw-top           # the free scratch memory
global kw-round
global kw-again         # the round changed something it had used

# The warnings; kw-wn0 those of the definitions before this one.
struct KindWarning
    field entry Entry*
    field op LogOp*
    field what int
    field x                 # three values, by what
    field y
    field z
    field u                 # (a word's address or quotation: the kind it gets)
end

global kw-w
global kw-wn
global kw-wc
global kw-wn0

[*, op:LogOp, what:int, any, y:any | z:any] -> [*]
word kw-warn
    let o what x y z in
        kw-w kw-wn kw-wc KindWarning.size sr-room
        kw-w @ kw-wn @ KindWarning.[]
        let r:KindWarning in kw-e @ r.entry! o r.op! what r.what! x r.x! y r.y! z r.z! 0 r.u! end
        kw-wn kw-wn @ 1 + !
    end
end

# The word's effect names a kind there is none of.
[*, entry:Entry, addr:ptr | n:int] -> [*]
word kw-unknown-kind
    kf-quiet @ if 2drop drop ret end
    # (in a checkpoint)
    cp-now @ if ct-str let s in cp-now @ 14 0 s cp-warn end drop ret end
    kw-e @
    let e a n was in
        kw-e e !
        0 0 a n 0 kw-warn
        kw-e was !
    end
end

# The kind of the cell at that depth (0: none kept so deep or so high).
[* | depth:int] -> [* | addr:ptr]
word kw-at
    kw-nin @ + dup 0 < over 63 > or if drop 0 ret end
    8 * kw-st @ +
end

[* | depth:int] -> [* | c:int]
word kw@ kw-at dup if @ end end

[*, depth:int | c:int] -> [*]
word kw! swap kw-at dup if swap ! else drop kw-widen end end

[* | number:int] -> [* | frame:KindFrame]
inline word kw-frame KindFrame.size * kw-frs @ + end

# Where the kind of a frame's cell is kept, from the kind of its address.
[* | c:int] -> [* | cell:FrameCell]
word kw-slot
    let c in c 32 shr 0xffff band kw-frame KindFrame.at@ c 48 shr FrameCell.[] end
end

# A frame's cell whose address goes elsewhere: a local without a kind of
# its own may hold anything.
[* | c:int] -> [*]
word kw-widen
    let c in
        c KC-CELL band if
            c kw-slot
            let s:FrameCell in s.name_len@ 0 == s.kind@ 0 != and if 0 s.kind! kw-again 1 ! end end
        end
    end
end

# kc-join; an address of a local that is lost in it is one gone elsewhere.
[*, a:int | b:int] -> [* | c:any]
word kw-join
    let a b in
        a b kc-join
        let c in
            a c != if a kw-widen end
            b c != if b kw-widen end
            c
        end
    end
end

# A value of kind v in a let local of another (op 0: its first, told at the
# name).
[*, op:LogOp, slot:FrameCell | v:int] -> [*]
word kw-misfit
    let o s:FrameCell v in o 2 s.name@ s.name_len@ s.kind@ kc-id v s.kind@ kc-id kc-text-as? if K-STR else v kc-part-id end 16 shl bor v kc-word? if 1 32 shl bor end kw-warn end
end

# A word's address (no quotation of it).
[* | c:int] -> [* | bool]
word kc-word? let c in c KC-WORD band 0 != c kc-id K-PTR == and end end

# A value of kind v stored in the frame's cell whose address c is.
[*, op:LogOp, c:int | v:int] -> [*]
word kw-store
    let o c v in
        c kw-slot
        let s:FrameCell in
            s.name_len@ if
                kx-on @ if v s.kind@ kc-part-id 3 kx-used end
                v s.kind@ kc-part-id kc-fits? not if o s v kw-misfit end
                v kw-widen
                ret
            end
            s.kind@ -1 == if v s.kind! ret end
            s.kind@ v kw-join
            let j in j s.kind@ != if j s.kind! kw-again 1 ! end end
        end
    end
end

# The kind of the cell alone, without its flags.
[* | c:int] -> [* | id:int]
word kc-part-id kc-one kc-id end

# The cells kept at that depth.
[* | depth:int] -> [* | n:int]
word kw-cells kw-nin @ + 0 max 64 min end

# The kinds kept at an op: a cell of the round, the frame, then the cells.
[*, table:ptr, pc:int | depth:int] -> [* | rec:KindsAt]
word kw-rec
    let t pc d in
        t pc 8 * +
        let at in
            at @ dup if ret end drop
            d kw-cells 2 + 8 *
            let n in
                at kw-top @ !
                kw-top kw-top @ n + !
                at @ 0 !
            end
            at @
        end
    end
end

# The kinds now kept there.
[*, rec:KindsAt | depth:int] -> [*]
word kw-keep
    let r:KindsAt d in
        kw-round @ r.round! kw-fr @ r.frame!
        d kw-cells for i in r KindsAt.size + i 8 * + i 8 * kw-st @ + @ ! end
    end
end

# The kinds now joined into those kept there.
[*, rec:KindsAt | depth:int] -> [* | changed:int]
word kw-meet
    0
    let r:KindsAt d ch in
        d kw-cells for i in
            r KindsAt.size + i 8 * +
            let p in
                p @ i 8 * kw-st @ + @ kw-join
                let j in j p @ != if p j ! 1 ch! end end
            end
        end
        ch
    end
end

# The kinds kept there are those now.
[*, rec:KindsAt | depth:int] -> [*]
word kw-load
    let r:KindsAt d in
        kw-fr r.frame@ !
        d kw-cells for i in i 8 * kw-st @ + r KindsAt.size + i 8 * + @ ! end
    end
end

[* | pc:int] -> [* | depth:any]
word kw-depth-at dup kw-n @ >= if drop kw-end @ else 8 * kw-sdep @ + @ end end

# A path goes to the op `to`.
[*, from:int | to:int] -> [*]
word kw-jump
    let from to in
        to kw-depth-at
        let d in
            to from <= if
                kw-heads @ to 8 * + @
                let r in r if r d kw-meet if kw-again 1 ! end end end
                ret
            end
            kw-fwd @ to d kw-rec
            let r:KindsAt in
                r 0 == if ret end
                r.round@ kw-round @ != if r d kw-keep else r d kw-meet drop end
            end
        end
    end
end

# A loop's head: the kinds joined with those the round before found there.
[* | pc:int] -> [*]
word kw-head
    let pc in
        pc kw-depth-at
        let d in
            kw-heads @ pc d kw-rec
            let r:KindsAt in
                r 0 == if ret end
                r.round@ 0 == if r d kw-keep else r d kw-meet drop r d kw-load end
            end
        end
    end
end

# Nothing is known of the cells from a depth on, the depth being d before
# and nd now.
[*, from:int, d:int | nd:int] -> [*]
word kw-forget
    let from d nd in
        from kw-nin @ neg max from!
        from d min d min from!
        while from d < do from kw@ kw-widen from 0 kw! 1 from+! end
        nd 64 min nd!
        while from nd < do from 0 kw! 1 from+! end
    end
end

# ---- Operators

# The result of an arithmetic operator (rule 4: * / and shifts; 5: % and
# shr, which an address may be hashed with) or a
# bitwise one (7), or its warning.
[*, op:LogOp, a:int | b:int] -> [* | c:int]
word kw-op-kind
    kc-one swap kc-one swap 0
    let o:LogOp a b rule in
        o.a@ o.n@ find-name let e:Entry in e if e library-name else 0 0 end end let on onn in
            on onn kf-rule rule!
            b KC-ZERO band if
                onn 1 == a kc-id K-FLOAT != and if on u8@ dup '/' == swap '%' == or if o 22 0 0 0 kw-warn end end
            end
        end
        a kc-id b kc-id
        let i j in
            i K-FLOAT == j K-FLOAT == or if
                i 0 == j 0 == or if o 5 a b 0 kw-warn 0 ret end
                i j == if o 6 0 0 0 kw-warn K-FLOAT ret end
                a b bor KC-ZERO band if 0 ret end
                o 4 a b 0 kw-warn 0 ret
            end
            i kd-form dup 2 == swap 5 == or j kd-form dup 2 == swap 5 == or
            let ip jp in
                ip jp and if
                    rule 3 == if K-INT ret end
                    rule 6 == if i j == if i else K-PTR end ret end
                    rule 5 == if K-INT ret end
                    o 3 a b 0 kw-warn K-PTR ret
                end
                i 0 == j 0 == or if kx-on @ if o a b kx-op else 0 end ret end
                ip jp or if
                    # (an address and a number)
                    ip if j else i end kd-form
                    let f in
                        f 1 == ip if b else a end KC-LIT band 0 != or not if o 7 a b 0 kw-warn 0 ret end
                    end
                    rule 2 == if ip if i else j end kd-moved ret end
                    rule 3 == if ip if i kd-moved else o 7 a b 0 kw-warn 0 end ret end
                    rule 5 == if ip if K-INT else o 7 a b 0 kw-warn 0 end ret end
                    rule 7 == if a b bor KC-SMALL band o kc-band? and if K-INT else K-PTR end ret end
                    rule 6 == if K-PTR ret end
                    o 7 a b 0 kw-warn 0 ret
                end
            end
            a b band KC-LIT band
            let lit in
                i kd-form j kd-form
                let f g in
                    # (0 and an offset: an address when the 0 stands for one)
                    rule 2 == a b bor KC-ZERO band 0 != and if 0 ret end
                    f 1 == g 1 == and if K-INT lit bor ret end
                    # (a set of bits stays one of its kind under band, bor and
                    # bxor; an enum's value counts as a number in arithmetic)
                    rule 7 == if
                        f 8 == i j == b KC-LIT band 0 != or and if i ret end
                        g 8 == a KC-LIT band 0 != and if j ret end
                    end
                    f 7 >= g 1 == g 7 >= or and g 7 >= f 1 == and or if K-INT ret end
                    # (a kind of its own, with its like or a literal)
                    i j == if i lit bor ret end
                    i j kd-under? if j ret end
                    j i kd-under? if i ret end
                    f 4 == b KC-LIT band 0 != and if i ret end
                    g 4 == a KC-LIT band 0 != and if j ret end
                    o 7 a b 0 kw-warn 0
                end
            end
        end
    end
end

# A comparison's operands: of one family, or one a literal.
[*, op:LogOp, a:int | b:int] -> [*]
word kw-compare
    let o:LogOp a b in
        # (a text's address and its length)
        a 0xffffff band K-STR == b 0xffffff band K-STR 1 16 shl bor == and if
            o.a@ o.n@ "==" s= o.a@ o.n@ "!=" s= or if o 24 0 0 0 kw-warn ret end
        end
        a kc-one a! b kc-one b!
        a kc-id dup kd-loose? if drop K-INT end b kc-id dup kd-loose? if drop K-INT end
        let i j in
            i 0 == j 0 == or if
                i K-FLOAT == j K-FLOAT == or if o 5 a b 0 kw-warn end
                kx-on @ if o a b kx-compare end
                ret
            end
            i K-FLOAT == j K-FLOAT == or if
                i j == if o 6 0 0 0 kw-warn elif a b bor KC-ZERO KC-BITS bor band not if o 4 a b 0 kw-warn end
                ret
            end
            a i j kw-alike? b j i kw-alike? or not if o 7 a b 0 kw-warn end
        end
    end
end

# A cell c of kind i may be compared with one of kind j.
[*, c:int, i:int | j:int] -> [* | bool]
word kw-alike?
    let c i j in
        i j kd-under? c KC-LIT band 0 != or if 1 ret end
        c KC-CINT band if c j kc-fits? if 1 ret end end
        i kd-form j kd-form
        let f g in
            f 1 == g 1 == and
            f 2 == f 5 == or g 2 == g 5 == or and or
        end
    end
end

# ---- Calls

# A call of an operator (its rule) at that depth.
[*, op:LogOp, rule:int | d:int] -> [*]
word kw-known
    let o rule d in
        rule 7 <= if
            o d 2 - kw@ d 1 - kw@ kw-op-kind
            d 2 - kw@ kw-widen d 1 - kw@ kw-widen
            d 2 - swap kw!
            ret
        end
        rule
        match
            [8] => o d 2 - kw@ d 1 - kw@ kw-compare d 2 - K-FLAG kw!
            [9] => o d 2 - kw@ kw-truth o d 1 - kw@ kw-truth d 2 - K-FLAG kw!
            [10] => o d 1 - kw@ kw-truth d 1 - K-FLAG kw!
            [11] => d 1 - o d 1 - kw@ kw-unary kw!
            [12] => d 1 - o d 1 - kw@ kw-unary kw!
            [13] =>
                d 1 - kw@
                let a in
                    a KC-CELL band if
                        d 1 - a kw-slot kw-local-kind kw!
                    else
                        o a kw-address d 1 - a kc-part-id kd-pointee kw!
                    end
                end
            [14] =>
                d 2 - kw@
                let a in
                    a KC-CELL band if a kw-slot kw-lims-drop o a d 1 - kw@ kw-store
                    else
                        o a d 1 - kw@ kw-store-at
                        d 1 - kw@ kw-widen
                    end
                end
            [_] => 0 drop
        end
    end
end

# A value tested: anything but a float.
[*, op:LogOp | c:int] -> [*]
word kw-truth kc-part-id K-FLOAT == if 8 0 0 0 kw-warn else drop end end

# `&NAME` of a global given to a word that reads or writes there: that is the
# address of its code. (1 when it was told.)
[*, op:LogOp | c:int] -> [* | told:bool]
word kw-code-of-global
    let o c in
        c KC-WORD band 0 == c kc-quote? or c kc-captured or if 0 ret end
        c kc-word let e:Entry in
            e.name@ e.name_len@ gv-global? not if 0 ret end
            o 41 e 0 0 kw-warn 1
        end
    end
end

# What @ and ! are given: an address.
[*, op:LogOp | c:int] -> [*]
word kw-address
    let o c in
        o c kw-code-of-global if ret end
        kx-on @ if c K-PTR 2 kx-used end
        c KC-ZERO band if o 20 0 0 0 kw-warn elif c K-PTR kc-fits? not if o 9 c 0 0 kw-warn end
    end
end

# A global of gvars.sl: an :asm word NAME with a NAME+! beside it.
[*, addr:ptr | n:int] -> [* | bool]
word gv-global?
    let a n in
        n 1 < if 0 ret end
        a n find-name let e:Entry in
            e 0 == if 0 ret end
            e.flags@ 16 band 0 == if 0 ret end
        end
        a n "+!" sf-word? 0 !=
    end
end

# A value that is known to be an address.
[* | c:int] -> [* | bool]
word kc-address?
    kc-one
    let c in c KC-ZERO band if 0 else c kc-id kd-form dup 2 == swap 5 == or c KC-WORD band 0 != or end end
end

# The kind of the value a store is given: a global's name puts its address.
[*, op:LogOp | v:int] -> [* | v:int]
word kw-value-kind
    let o:LogOp v in
        o LogOp.size - o!
        v 0 == and-if o lg-buf >= and-if o.kind@ 3 == end end if o.a@ o.n@ gv-global? if K-PTR ret end end
        v
    end
end

# What ! is given: an address, and the value, which one that is swapped
# with the address is.
[*, op:LogOp, c:int | v:int] -> [*]
word kw-store-at
    let o:LogOp c v in
        c K-PTR kc-fits? not c KC-ZERO band or if o v kw-value-kind v! end
        c K-PTR kc-fits? not c KC-ZERO band or v kc-address? and if o 21 c v 0 kw-warn else o c kw-address end
        c kc-part-id kd-pointee let to in to and-if v to kc-fits? not end if o 28 v to c kc-part-id kw-warn end end
    end
end

# What the called word's text says it does with memory (0: nothing is known, or it is no :asm).
[*] -> [* | touch:AsmTouch|0]
word kw-callee-touch
    kw-callee @ let e:Entry in
        e 0 == if 0 ret end
        # (a word that is one call only: another name of it)
        e.flags@ 16 band 0 == if
            e lw-rec let r:Def in
                r.logged@ and-if r.ops_end@ r.ops@ - LogOp.size == end and-if r.ops@ LogOp.kind@ 3 == end not if 0 ret end
                r.ops@ let o:LogOp in o.a@ o.n@ find-name end e!
                e 0 == if 0 ret end
            end
        end
        e asm-touch
    end
end

# It only stores its second input at the first.
[*] -> [* | bool]
word kw-callee-stores?
    kw-callee-touch let t:AsmTouch in
        t and-if t.nin@ 2 == end and-if t.writes@ 1 == end and-if t.sure@ 1 band end and-if t.keeps@ 2 == end
    end
end

# It reads or writes at its first input alone, whatever else it is given.
[*] -> [* | bool]
word kw-callee-at-first?
    kw-callee-touch let t:AsmTouch in t and-if t.sure@ 1 band end and-if t.reads@ t.writes@ bor 1 == end end
end

# The literal 0 given as input i, a pointer, of a word with n of them: a
# word that surely reads or writes there. (Others may take a 0 for none.)
[*, op:LogOp, i:int, at:int | n:int] -> [*]
word kw-zero-given
    kw-callee-touch let o i at n t:AsmTouch in
        t 0 == if
            # (a struct's field at 0)
            i 0 == if
                kw-callee @ let e:Entry in
                    e 0 == if ret end
                    e.name@ e.name_len@ sw-read
                end
                dup SW-GET == over SW-SET == or over SW-ELEM-GET == or swap SW-ELEM-SET == or if o 20 0 0 0 kw-warn end
            end
            ret
        end
        t.sure@ i shr 1 band if
            i 0 == and-if kw-callee-stores? end if o 0 kc-literal at 1 + kw@ kw-store-at else o 20 0 0 0 kw-warn end ret
        end
        # (as many bytes as a number says: not where that is 0, or the word looks at the address)
        t.reads@ t.writes@ bor i shr 1 band 0 == t.asked@ i shr 1 band or if ret end
        0 let counts in
            n for k in
                t.reads@ t.writes@ bor k shr 1 band not if
                    1 counts! at k + kw@ KC-ZERO band if ret end
                end
            end
            counts if o 20 0 0 0 kw-warn end
        end
    end
end

# The words given a string literal's length alone, and how deep its address
# lies: 8 at most of a definition.
global kw-texts
global kw-textn

# A word of one input, a number, given the length of the string literal before it.
[*, op:LogOp | d:int] -> [*]
word kw-text-given
    let o d in
        kw-textn @ let n in
            n 8 >= o lg-buf <= or if ret end
            o LogOp.size - LogOp.kind@ 2 != if ret end
            kw-texts @ 0 == if 128 halloc kw-texts! end
            kw-texts @ n 16 * + dup o ! 8 + d 2 - !
            n 1 + kw-textn!
        end
    end
end

# Where the definition ends, d cells deep: such a text's address that is
# still there and that its effect does not name, or that main leaves.
[* | d:int] -> [*]
word kw-texts-left
    kw-textn @ 0 == if drop ret end
    let d in
        kw-e @ let e:Entry in
            e fx-decl
            fd-hi @ fd-ho @ and if fd-out @ fd-in @ - d == else e.name@ e.name_len@ "main" s= not end if ret end
        end
        kw-textn @ for i in
            kw-texts @ i 16 * + dup @ swap 8 + @ let o at in
                at d < if at kw@ else 0 end KC-LIT 0xffffff bor band K-STR KC-LIT bor == if o 23 0 0 0 kw-warn end
            end
        end
        kw-textn 0 !
    end
end

# A word given v on top, the literal 0 or a string literal's length: one
# that divides by it, or prints it as a number.
[*, op:LogOp, d:int | v:int] -> [*]
word kw-plain
    let o:LogOp d v in
        o.a@ o.n@
        match
            ["u/" | "u%" | "*/"] => v KC-ZERO band if 22 else 0 end
            ["puti" | "putu" | "putiln" | "putuln" | "putc"] =>
                v KC-ZERO band if 0 else 23 end
            [_] => 0
        end
        let what in
            what if
                o.a@ o.n@ fx-entry dup if lw-rec Def.file@ file-stdlib? end if
                    what 23 == if o d kw-text-given else o what 0 0 0 kw-warn end
                end
            end
        end
    end
end

# neg, abs, bnot, inc and dec: of a number.
[*, op:LogOp | c:int] -> [* | c:int]
word kw-unary
    kc-one
    let o:LogOp c in
        c kc-id
        match
            [0] => 0
            [4] => o 5 c 0 0 kw-warn 0
            [_] =>
                c kc-id kd-form
                match
                    [1] => K-INT c KC-LIT band bor
                    [2 | 5] => o.a@ u8@ dup 'i' == swap 'd' == or if K-PTR else o 10 c 0 0 kw-warn 0 end
                    [7] => K-INT
                    [_] => c 0xffff band
                end
        end
    end
end

# A call of a word with a signature, the depth before and after it.
[*, op:LogOp, sig:Sig, d:int | nd:int] -> [*]
word kw-call
    let o s:Sig d nd in
        s.ins@ 32 shr 3 band
        let more in
            more 2 == if o s d kw-tail kw-nin @ neg d nd kw-forget ret end
            more if o s d nd kw-variadic ret end
        end
        s.ins@ 0xffffffff band s.outs@
        let nin nout in
            nd d - nout nin - != nin 32 > or nout 32 > or if d nin - d nd kw-forget ret end
            o s d nin - nin kw-args
            # (the outputs, made before the inputs' cells go: a word's names
            # may carry them across)
            nout for i in
                s nin i + kf-cell
                let c:SigCell in
                    c.kind@
                    c.like@ dup 0 >= if
                        s over kf-cell SigCell.kind@ swap s swap d nin - kw-lettered
                        let dk a in
                            drop
                            dk 0 == if a elif a kc-id 0 == a KC-LIT band 0 != or if dk else a end
                        end
                    else drop end
                    # (what a list gives is not the literal given for when it has none)
                    s.open@ if
                        s c kb-out dup 0 >= if nip
                        elif drop c kf-letter and-if dup KC-CELL band 0 == end if dup KC-ZERO band if drop 0 else kc-id end end
                    end
                    kw-out i 8 * + swap !
                end
            end
            # (an address of a local that is no output goes elsewhere)
            nin for i in
                d nin - i + kw@
                let a in
                    a KC-CELL band if
                        0 nout for j in j 8 * kw-out + @ a == or end not if a kw-widen end
                    end
                end
            end
            nout for i in d nin - i + i 8 * kw-out + @ kw! end
        end
    end
end

# The arguments a word whose effect varies names after its `...`.
[*, op:LogOp, sig:Sig | d:int] -> [*]
word kw-tail
    let o s:Sig d in
        s.ins@ 0xffffffff band
        let n in d n - kw-nin @ neg >= n 32 <= and if o s d n - n kw-args end end
    end
end

# A call of a C function with `...`: the parameters it names, the first
# ones, and its result.
[*, op:LogOp, sig:Sig, d:int | nd:int] -> [*]
word kw-variadic
    let o s:Sig d nd in
        s.ins@ 0xffffffff band s.outs@
        let nin nout in
            nd nout -
            let at in
                at nin + d <= at kw-nin @ neg >= and if o s at nin kw-args end
                at d nd kw-forget
                nout if at s nin kf-cell SigCell.kind@ kw! end
            end
        end
    end
end

sized_global kw-out 256

# What the input j is, or another one that has its type by a letter; the
# inputs from depth at on.
[*, sig:Sig, j:int | at:int] -> [* | c:any]
word kw-lettered
    let s:Sig j at in
        at j + kw@
        s.ins@ 0xffffffff band for i in
            s i kf-cell SigCell.like@ j == if
                at i + kw@
                let c x in x kc-id if c kc-id if c x kc-join else x end else c end end
            end
        end
    end
end

# Two cells an effect gives one letter: they may be compared (kw-compare).
[*, a:int | b:int] -> [* | bool]
word kw-same?
    kc-one swap kc-one
    let b a in
        a kc-id dup kd-loose? if drop K-INT end b kc-id dup kd-loose? if drop K-INT end
        let i j in
            i 0 == j 0 == or i j == or if 1
            elif i K-FLOAT == j K-FLOAT == or if a b bor KC-ZERO KC-BITS bor band 0 !=
            else a i j kw-alike? b j i kw-alike? or end
        end
    end
end

# The address of a local that holds a struct of that kind, itself an
# address: `&p` where `p` is meant.
[*, c:int | id:int] -> [* | bool]
word kw-holds?
    let c id in
        c KC-CELL band and-if id kd-form 5 == end and-if c kw-slot FrameCell.kind@ dup -1 != swap kc-id id == and end
    end
end

# An argument of kind c fits a signature's cell.  A C function's integer
# parameter takes a kind over int too: C has none of its own.
[*, c:int | cell:SigCell] -> [* | bool]
word kw-arg-fits?
    let c p:SigCell in
        c p.kind@ kc-id kc-fits? if c p.kind@ kc-id kw-holds? not ret end
        p.like@ -2 == p.kind@ kc-id kd-form 1 == and if c kc-one kc-id kc-root kd-form 1 == ret end
        0
    end
end

# The arguments (n of them, the first at depth at) against the kinds the
# signature gives: a tuple's cells together.
[*, op:LogOp, sig:Sig, at:int | n:int] -> [*]
word kw-args
    let o s:Sig at n in
        s.open@ if
            kb-begin
            n for i in
                s i kf-cell SigCell.kind@ kc-id let p in
                    p kd-ent Kind.open@ if p i at i + kw@ kc-part-id kb-given end
                    kb-wide @ and-if s kb-valued? end if o 29 s i kf-cell kb-wide @ 0 kw-warn end
                    0 kb-wide!
                end
            end
        end
        0
        let i in
            while i n < do
                s i kf-cell
                let c:SigCell in
                    c.kind@ kc-id dup if kd-cells else drop 1 end
                    let w in
                        kx-on @ and-if c.kind@ 0 == or-if i kx-guess? end end if i at i + kw@ kx-given end
                        kx-on @ c.kind@ kc-id 0 != and if
                            w 1 == if at i + kw@ c.kind@ kc-id i kx-guess? if 1 else 3 end kx-used else at i + kw@ at i 1 + + kw@ c.kind@ kc-id kx-text end
                        end
                        w 1 == if
                            at i + kw@
                            let v in
                                s.open@ and-if c kf-letter dup if kb-at @ end dup and-if dup kd-cells 1 == end if v swap kc-fits? not else drop 0 end end if
                                    o 28 v c kf-letter kb-at @ 0 kw-warn
                                elif c.like@ 0 >= and-if at c.like@ + kw@ v kw-same? not end if o 26 c at c.like@ + kw@ v kw-warn
                                elif v c kw-arg-fits? not if
                                    i 0 == n 2 == and and-if o at 1 + kw@ kw-value-kind kc-address? kw-callee-stores? and end if
                                        o v at 1 + kw@ kw-store-at
                                        # (the second is told too)
                                        n i!
                                    else o 1 c v 0 kw-warn end
                                elif v KC-ZERO band if c.kind@ kc-id kd-form dup 2 == swap 5 == or if
                                        o i at n kw-zero-given
                                        # (a store's value is told with it)
                                        i n 2 - == if kw-callee-stores? if n i! end end
                                    end
                                elif v KC-WORD band if
                                    i 0 == kw-callee-at-first? and and-if o v kw-code-of-global end not if o c v kw-code end
                                elif n 1 == if
                                    v KC-LIT 0xffffff bor band K-STR KC-LIT bor 1 16 shl bor == c.kind@ kc-id K-INT == and if o at 1 + kw-text-given end
                                end
                            end
                        else
                            at i + c.kind@ kc-id kw-tuple-fits? not if o 1 c at i + kw@ at i 1 + + kw@ kw-warn end
                        end
                        w i+!
                    end
                end
            end
        end
    end
end

# The cells from depth at on are one value of that tuple's.
[*, at:int | id:int] -> [* | bool]
word kw-tuple-of?
    let at u in
        u kd-cells for i in at i + kw@ 0xffffff band u i 16 shl bor != if 0 ret end end
        1
    end
end

# The cells from depth at on are a tuple's: its own, or each one that
# fits (not another named tuple's; a string literal is any's it fits).
[*, at:int | id:int] -> [* | bool]
word kw-tuple-fits?
    let at t in
        at kw@ kc-id
        let u in
            u kd-form 6 == if u t kd-under? if at u kw-tuple-of? if 1 ret end end end
            u 0 != u t != and and-if u kd-form 6 == u kd-cells t kd-cells == and at kw@ KC-LIT band 0 == and end if
                1 u kd-cells for i in at i + kw@ 0xffffff band u i 16 shl bor == and end
                if 0 ret end
            end
        end
        t kd-cells for i in
            at i + kw@
            let c in
                c 0xffffff band t i 16 shl bor == not if
                    c t kd-parts i 8 * + @ kc-fits? not if 0 ret end
                end
            end
        end
        1
    end
end

# A call of a word without a signature: the cells it may change.
[*, entry:Entry, d:int | nd:int] -> [*]
word kw-unknown
    let e d nd in
        e if e fx-rec else 0 end
        let r:FxRec in
            r and-if r.known@ r.needs@ 0 >= and end if d r.needs@ - else kw-nin @ neg end
            nd min d nd kw-forget
        end
    end
end

# ---- The code's notes

[*, note:KindNote, op:LogOp | d:int] -> [*]
word kw-note
    let t:KindNote o d in
        t.what@ 3 band 3 == if t.kind@ d fv-see ret end
        t.kind@
        let k in
            t.what@ 3 band 2 == if
                k kd-cells
                let w in
                    w for i in d w - i + dup kw@ kw-widen k w 1 > if i 16 shl bor end kw! end
                end
                ret
            end
            kw-fr @ 0 == if ret end
            k kd-cells for i in
                kw-fr @ 32 shl t.cell@ i + 48 shl bor KC-CELL bor kw-slot
                let s:FrameCell in
                    s.name_len@ 0 == if
                        k k kd-cells 1 > if kd-parts i 8 * + @ end
                        let p in
                            s.kind@ k k kd-cells 1 > if i 16 shl bor end s.kind!
                            t.name@ s.name! t.name_len@ s.name_len!
                            kx-on @ if dup p 3 kx-used end
                            dup -1 == if drop elif dup p kc-fits? if drop else 0 swap s swap kw-misfit end
                        end
                    end
                end
            end
        end
    end
end

# A frame entered (its cells' kinds stay from round to round, those the
# code gives none).
[* | cells:int] -> [*]
word kw-enter
    let n in
        kw-frn kw-frn @ 1 + !
        kw-frn @ kw-frame
        let f:KindFrame in
            f.at@ 0 == if
                kw-top @ f.at! n f.cells!
                kw-top kw-top @ n FrameCell.[] !
                n for i in f KindFrame.at@ i FrameCell.[] let s:FrameCell in -1 s.kind! 0 s.name! 0 s.name_len! end end
            end
            n for i in
                f KindFrame.at@ i FrameCell.[]
                let s:FrameCell in s.name_len@ if -1 s.kind! 0 s.name_len! end end
            end
            kw-fr @ f.outer!
            kw-fr kw-frn @ !
        end
    end
end

# The kind of the address of the frame's cell an op names (__wl_D_K).
[*, addr:ptr | n:int] -> [* | c:int]
word kw-cell
    let a n in
        a 5 + u8@ is_digit? not if a 5 + u8@ 'i' == if K-INT else 0 end ret end
        a 5 + n 5 - kw-number
        let q m d in
            q 1 + m 1 - kw-number nip nip
            kw-fr @
            let k f in
                d for f if f kw-frame KindFrame.outer@ f! end end
                f 0 == if 0 ret end
                k f kw-frame KindFrame.cells@ >= if 0 ret end
                K-PTR KC-CELL bor f 32 shl bor k 48 shl bor
            end
        end
    end
end

# The digits there as a number, and the text after them.
[*, addr:ptr | n:int] -> [*, addr:ptr, n:int | value:int]
word kw-number
    0
    let a n v in
        while n 0 > and-if a u8@ is_digit? end do
            v 10 * a u8@ '0' - + v!
            1 a+! -1 n+!
        end
        a n v
    end
end

# The addresses of the innermost frame's cells that are left on the stack,
# of depth d, where the frame ends (a `ret` and a `break` end it too).
[*, op:LogOp | d:int] -> [*]
word kw-outlives
    let o d in
        d kw-cells for i in
            d 1 - i - kw@
            let c in
                c KC-CELL band and-if c 32 shr 0xffff band kw-fr @ == end if
                    o 25 0 0 0 kw-warn
                    d 1 - i - K-PTR kw!
                end
            end
        end
    end
end

[* | pc:int] -> [* | target:any]
inline word kw-target 8 * kw-tgt @ + @ end

# A word of quot.sl's that gives a quotation cells to push first (`x q
# curry`, `q n _quot_room`, `x q i _quot_put`): what it leaves runs the same
# word.
[*, op:LogOp, sig:Sig, pc:int, d:int | nd:int] -> [*]
word kw-capture
    let o:LogOp s pc d nd in
        o.a@ u8@ 'c' == if d 1 - d 2 - 1
        elif o.n@ 9 == if d 2 - d 3 - 0
        else
            d 2 - dup
            pc if o LogOp.size - let p:LogOp in p.kind@ 1 == if p.a@ else 64 end end else 64 end
        end
        let from to more in
            from kw@
            let w in
                o s d nd kw-call
                w kc-captured more+!
                w KC-WORD band 0 != more 63 <= and if
                    to dup kw@ kc-id KC-WORD bor w kc-word entry-no 32 shl bor w 62 shr 62 shl bor more 56 shl bor kw!
                end
            end
        end
    end
end

# A word's op.
[*, op:LogOp, pc:int, d:int | nd:int] -> [* | live:bool]
word kw-named
    let o:LogOp pc d nd in
        o.a@ o.n@
        let a n in
            a u8@
            let c in
                c '`' == if d 0 kw! 1 ret end
                c '_' == if
                    n 5 > and-if a 5 "__wl_" s= end if d a n kw-cell kw! 1 ret end
                    a n "__with_leave" s= if
                        kw-fr @ if o d kw-outlives kw-fr dup @ kw-frame KindFrame.outer@ ! end
                        1 ret
                    end
                    n 13 > and-if a 13 "__with_enter_" s= end if
                        a 13 + n 13 - kw-number nip nip kw-enter 1 ret
                    end
                end
            end
            kw-ents @ pc 8 * + @ dup if else drop a n fx-entry end
            let e:Entry in
                e 0 == if
                    kw-nin @ neg d nd kw-forget
                    a n fx-noret? not ret
                end
                kw-callee e !
                d 1 - kw@ let v in
                    v KC-ZERO band v 0xffffff band K-STR 1 16 shl bor == v KC-LIT band 0 != and or if o d v kw-plain end
                end
                fv-n @ if o kw-e @ fv-op dup if a n d nd o fv-called 1 ret end drop end
                e kf-of
                let sig in
                    sig 1 == if e d nd kw-unknown e d nd ko-called
                    elif sig 15 < if o sig d kw-known
                    elif sig @ 40 shr 15 == if
                        # (`&W quot`: W's; `&W &BODY _quot_static`)
                        n 4 == if 1 else 2 end
                        let k in
                            d k - kw@
                            let w in
                                o sig d nd kw-call
                                w KC-WORD band if
                                    d k - dup kw@ kc-id KC-WORD bor w 32 shr 32 shl bor
                                    k 2 == if 1 62 shl bor end kw!
                                end
                            end
                        end
                    elif sig @ 40 shr 17 == if o sig pc d nd kw-capture
                    elif sig @ 40 shr 16 == if
                        d 1 - kw@
                        o sig d kw-tail
                        let q in
                            q KC-WORD band 0 != q kc-captured 0 == and if q kc-word kf-of else 1 end
                            let qs in
                                qs 100 < if kw-nin @ neg d nd kw-forget else o qs d 1 - nd kw-call end
                            end
                        end
                    elif sig @ SIG-TAIL band if
                        o sig d kw-tail
                        e d nd kw-unknown
                    elif a n d kw-float-op not if
                        o sig d nd kw-call
                    end
                end
                e.flags@ 0x800000000 band 0 ==
            end
        end
    end
end

# A float word of an operator's on two of one kind made over float: that
# kind (a flag for a comparison).
[*, addr:ptr, n:int | d:int] -> [* | done:int]
word kw-float-op
    let a n d in
        n 3 > n 2 < or if 0 ret end
        a u8@ 'f' != if 0 ret end
        a 1 + u8@ "+-*/<>=!" rot byte-in? not if 0 ret end
        d 2 - kw@ kc-one d 1 - kw@ kc-one
        let x y in
            x kc-id kd-form 4 == if x kc-id else y kc-id end
            let k in
                k kd-form 4 != if 0 ret end
                x k kc-fits? y k kc-fits? and k kc-root K-FLOAT == and not if 0 ret end
                d 2 - a 1 + u8@ "+-*/" rot byte-in? if k else K-FLAG end kw!
                1
            end
        end
    end
end

# The types of the cells the word leaves, kept for the error of its effect
# (ef-left-types); not when none is known.
[*, ins:int | depth:int] -> [*]
word kw-left
    let nin d in
        kw-e @ lw-rec Def.effect@ 0 == nin d + dup 1 < swap 8 > or or ef-left-of @ kw-e @ == or if ret end
        0 ct-tb-n @
        let known s in
            "[*" tb-append
            nin d + for i in
                i 1 + nin d + == ef-tb-part
                i nin - kw@ kc-part-id let k in k if 1 known! k kd-name else "any" end tb-append end
            end
            ']' tb-byte
            known if s tb-take ef-left-text! kw-e @ ef-left-of! nin d + ef-left-n! else ct-tb-n s ! end
        end
    end
end

# A return at that depth: the outputs the definition's signature gives.
[*, op:LogOp | d:int] -> [*]
word kw-returns
    let o d in
        d ko-note
        d kw-texts-left
        kw-e @ kf-of
        let s:Sig in
            s 100 < if ret end
            s.ins@ SIG-TAIL band if ret end
            s.ins@ 0xffffffff band s.outs@
            let nin nout in
                nout nin - d != if nin d kw-left ret end
                kx-on @ if s d kx-returns end
                # (an output with an input's name is that input's kind)
                0
                let i in
                    while i nout < do
                        s nin i + kf-cell
                        let c:SigCell in
                            c.like@ 0 >= if s c.like@ kf-cell SigCell.kind@ else c.kind@ end kc-id
                            dup if dup kd-cells else 1 end
                            let k w in
                                k 0 == if
                                    c.like@ 0 >= and-if kw-e @ lw-rec Def.effect@ and-if c kf-letter end end if
                                        d nout - i + kw@
                                        let v in v kc-id if o 27 c v 0 kw-warn end end
                                    end
                                elif w 1 == if
                                    d nout - i + kw@ k kc-fits? not if o 11 c d nout - i + kw@ 0 kw-warn end
                                elif d nout - i + k kw-tuple-fits? not if
                                    o 11 c d nout - i + kw@ d nout - i 1 + + kw@ kw-warn
                                end
                                w i+!
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---- Code given to a word: what it is to take and leave
# A word that takes a quotation or a word's address says in its effect how it
# calls it, `cmp:(int int -> int)`, and a struct's field that holds one in its
# type, `field cells (a int int -> a)`.  Nothing written: nothing is checked.  With `...` on both sides the code may use the
# cells below too: only how many cells it takes or leaves is compared.

global kq-all
global kw-callee        # the word whose arguments are looked at
global cp-now           # the checkpoint whose items are read (0: none)

# Past the blanks from i on.
[*, addr:ptr, n:int | i:int] -> [* | i:int]
word kq-gap
    let a n i in
        while i n < and-if a i + u8@ c-space? end do 1 i+! end
        i
    end
end

# Whether an item ends right after the `...` (`..., x`; a name there without
# the comma would be lost).
[*, addr:ptr | n:int] -> [* | bool]
word kq-dots-end?
    let a n in
        a n "..." index_of 3 +
        let i in
            while i n < and-if a i + u8@ ' ' == end do 1 i+! end
            i n < if a i + u8@ dup ',' == swap '|' == or else 1 end
        end
    end
end

# A side's text (between its brackets): the items after a `...` when it has one.
[*, addr:ptr | n:int] -> [*, addr:ptr, n:int, open:bool | ok:bool]
word kq-side
    let a n in
        n 0 > and-if a u8@ '*' == end not if a n 0 0 ret end
        a n cp-rest dup if
            let from in a from + n from - 1 a n kq-dots-end? end
        else drop a n 0 1 end
    end
end

# The effect at the start of the text into q: 1, 2 when it has more than one
# (`||`: no effect that can be checked), 0 when it is none.
[*, q:CodeEffect, addr:ptr | n:int] -> [* | known:int]
word kq-read
    let q:CodeEffect a n in
        # (on one line: up to its second closing bracket)
        ct-tb-n @ 0 0
        let s i ends in
            begin
                i n >= i 600 > or if ct-tb-n s ! 0 ret end
                a i + u8@ c-space? if
                    a n i kq-gap i! ' ' tb-byte
                else
                    a i + u8@ dup tb-byte 1 i+!
                    ']' == if 1 ends+! ends 2 == if break end end
                end
            again
            a n i kq-gap let k in k 1 + n < and-if a k + 2 "||" s= end end
            s tb-take str-text
            let alts t tn in
                t q.text! tn q.text_len! a q.at!
                t tn ']' index_of_byte
                let k in
                    t k 1 + + tn k - 1 - "->" index_of
                    let ar in
                        ar 0 < if 0 ret end
                        k 1 + ar + 2 +
                        let j in
                            while j tn < and-if t j + u8@ ' ' == end do 1 j+! end
                            t k 1 + + ar fx-trim nip 0 != if 0 ret end
                            j tn < and-if t j + u8@ '[' == end not if 0 ret end
                            t 1 + k 1 - fx-trim kq-side
                            t j 1 + + tn j - 2 - fx-trim kq-side
                            let ia ik io iok oa ok oo ook in
                                iok ook and io oo == and not if 0 ret end
                                io q.open!
                                alts if 2 ret end
                                ia ik fx-count oa ok fx-count
                                let nin nout in
                                    nin 0 < nout 0 < or if 0 ret end
                                    nin nout + sig-new
                                    let sig:Sig in
                                        nin sig.ins! nout sig.outs!
                                        sig 0 kf-cell ia ik q.owner@ 0 kf-side
                                        sig nin kf-cell oa ok q.owner@ 1 kf-side
                                        sig kf-carry
                                        sig q.sig!
                                    end
                                end
                                1
                            end
                        end
                    end
                end
            end
        end
    end
end

# The effect a field's type gives the code in it, as kq-read has it (0 0: none).
[* | f:FieldRec] -> [*, addr:ptr | n:int]
word kq-field-code
    let f:FieldRec in
        f.type_len@ 5 > and-if f.type@ u8@ '(' == f.type@ 4 "ptr(" s= or end not if 0 0 ret end
        ct-tb-n @
        let s in
            "[* | code:" tb-append f.type@ f.type_len@ tb-append "] -> [*]" tb-append
            s tb-take str-text ef-form nip
            0 == ef-codes @ 0 == or if 0 0 ret end
        end
        ef-codes @ let g:GivenCode in g.text@ g.text_len@ end
    end
end

# What the effect of e says of its input c, which is code (1: nothing).
[*, e:Entry | c:SigCell] -> [* | code:any]
word kq-make
    let e:Entry c:SigCell in
        e fx-read
        0 0 0 0
        let a n f:FieldRec st in
            c.item@ e.name@ e.name_len@ sw-read if
                drop
                sw-f @ 0 == if 1 ret end
                sw-f @ f! sw-s @ st!
                f.file@ kd-file!
                f kq-field-code n! a!
                n 0 == if 1 ret end
            else
                e swap ef-code-of let g:GivenCode in
                    g 0 == if 1 ret end
                    g.text@ a! g.text_len@ n!
                end
            end
            CodeEffect.size halloc
            let q:CodeEffect in
                q CodeEffect.size 0 fill-bytes
                e q.owner! f q.field! st q.struct! c kf-name q.name_len! q.name!
                q a n kq-read 1 != if q hfree 1 ret end
                kq-all @ q.next! q kq-all!
                # (told as it is written)
                f if f.type@ q.text! f.type_len@ q.text_len!
                else e c.item@ ef-code-of let g:GivenCode in g.src@ q.text! g.src_len@ q.text_len! end end
                q
            end
        end
    end
end

# The code in the effect of the definition looked at read, for the types in it
# that there are none of.
[* | sig:Sig] -> [*]
word kq-own
    let s:Sig in
        s.ins@ SIG-QUOTE band if ret end
        s.ins@ 0xffffffff band for i in
            s i kf-cell
            let c:SigCell in
                c.code@ 0 == if c.kind@ kc-id kd-code? if kw-e @ c kq-make c.code! end end
            end
        end
    end
end

# A quotation or a word's address v given for the input: noted, to be
# compared once all is followed (kq-settle).
[*, op:LogOp, cell:SigCell | v:int] -> [*]
word kw-code
    let o:LogOp c:SigCell v in
        c.kind@ kc-id kd-code? not kw-callee @ 0 == or if ret end
        c.code@ 0 == if kw-callee @ c kq-make c.code! end
        c.code@ 1 == if ret end
        v kc-word
        let e:Entry in
            # (told where it is made)
            while o lg-buf > do
                o.kind@ 12 == if o.a@ o.n@ fx-entry e == if break end end
                o LogOp.size - o!
            end
            o lg-buf <= if ret end
            o 16 c v c.code@ kw-warn
        end
    end
end

# Some cell of the signature has a kind.
[* | sig:Sig] -> [* | bool]
word kq-kinds?
    let s:Sig in
        s.ins@ s.outs@ + for i in s i kf-cell SigCell.kind@ if 1 ret end end
        0
    end
end

# The word of a `q( )` has the signature the one who takes it says, the cells
# it captured on top of the inputs: its kinds are checked once more, with these
# (what was found without them goes; an output's cell keeps who asks for it).
[*, e:Entry, captured:int | q:CodeEffect] -> [*]
word kq-give
    let e n q:CodeEffect in
        kf-tab @ e entry-no 8 * +
        let at in
            at @ 1 > if ret end
            q.sig@ kq-kinds? not if ret end
            q.sig@
            let g:Sig in
                g.ins@ g.outs@
                let nin nout in
                    n nin + nout + sig-new
                    let s:Sig in
                        n nin + SIG-QUOTE bor s.ins! nout s.outs!
                        s 0 kf-cell g 0 kf-cell nin SigCell.size * memcpy 2drop
                        n for i in s nin i + kf-cell 0 "" kf-put end
                        s n nin + kf-cell g nin kf-cell nout SigCell.size * memcpy 2drop
                        nin nout + for i in
                            s i nin < if i else n i + end kf-cell
                            let c:SigCell in
                                i nin < if 0 else q as int end c.code!
                                # (an int that a library gives may be the program's own enum: it fits
                                # the kinds over int, as C's does)
                                i nin < c.kind@ kc-id K-INT == and if c.kind@ KC-CINT bor c.kind! end
                            end
                        end
                        at s !
                    end
                end
            end
        end
        kw-wn @ for i in kw-w @ i KindWarning.[] let w:KindWarning in w.entry@ e == if -1 w.what! end end end
        e fx-follow 2drop drop
    end
end

# Whether the op is that word.
[*, op:LogOp, addr:ptr | n:int] -> [* | bool]
word kw-named?
    let o:LogOp a n in o.kind@ 3 == and-if o.a@ o.n@ a n s= end end
end

# What an `if` asks of a value: way 1 whether it is 0 (`X 0 == if`,
# `X not if`), 2 whether it is below 0 (`X 0 < if`), negated when that is
# in the `else` (`X if`, `X 0 != if`, `X 0 >= if`), 0 for others; and how
# many ops back X's last one is.
[*, op:LogOp | pc:int] -> [*, way:int | back:int]
word kw-tested
    let o pc in
        pc 1 < if 0 0 ret end
        o 48 - "not" kw-named? if 1 2 ret end
        pc 2 > and-if o 96 - @ 1 == o 88 - @ 0 == and end if
            o 48 - "==" kw-named? if 1
            elif o 48 - "!=" kw-named? if -1
            elif o 48 - "<" kw-named? o 48 - "<=" kw-named? or if 2
            elif o 48 - ">=" kw-named? o 48 - ">" kw-named? or if -2
            else 0 end
            # (else the 0 is another's: `0 dup if`)
            dup if 3 ret end drop
        end
        -1 1
    end
end

# Where the kind of the value an `if` tested is kept, when the value is
# still on the stack, under the flag: a `dup`'s or `over`'s.  0 for others.
[*, op:LogOp, pc:int, d:int | back:int] -> [* | addr:ptr]
word kw-tested-at
    let o pc d back in
        back 0 == pc back < or if 0 ret end
        o back LogOp.size * - o!
        o "dup" kw-named? if d 2 - kw-at ret end
        o "over" kw-named? if d 3 - kw-at ret end
        0
    end
end

# The local is not 0 in the ops from..end, where it is a literal 0 or was
# found to be 0 around them.
[*, slot:FrameCell, from:int | end:int] -> [*]
word kw-not-zero-in
    let slot:FrameCell from end_ in
        end_ from <= kw-limn @ 14 > or if ret end
        slot.kind@ dup -1 != swap KC-ZERO band 0 != and
        kw-limn @ for i in kw-lims i Narrowed.[] Narrowed.slot@ slot == if drop 1 end end
        not if ret end
        kw-lims kw-limn @ Narrowed.[]
        let e:Narrowed in slot e.slot! from e.from! end_ e.end! 0 e.way! end
        kw-limn dup @ 1 + !
    end
end

# A local whose value an `if` tested is none of its kind in the branch
# (kw-lims): its frame's cell keeps the kind, one for the whole block.
[*, op:LogOp, pc:int, back:int | way:int] -> [*]
word kw-tested-local
    let o:LogOp pc back way in
        way 0 == pc back <= or kw-limn @ 15 > or if ret end
        o back LogOp.size * - o!
        o "@" kw-named? not if ret end
        -48 o+!
        o.kind@ 3 == and-if o.n@ 5 > and-if o.a@ 5 "__wl_" s= end end not if ret end
        o.a@ o.n@ kw-cell
        dup KC-CELL band 0 == if drop ret end
        kw-slot
        pc kw-target
        let slot to in
            to 0 == if ret end
            pc 1 + to 1 -
            let from end_ in
                # (where it is not 0: the `if`'s own part, or the `else`)
                way -1 == if slot from end_ kw-not-zero-in
                elif way 1 == if
                    kw-ops @ to 2 - LogOp.[] LogOp.kind@ 5 == if slot to 1 - to 2 - kw-target 1 - kw-not-zero-in end
                end
                way 0 < if
                    # (the `else`: after the jump over it)
                    kw-ops @ to 2 - LogOp.[] LogOp.kind@ 5 != if ret end
                    end_ from!
                    to 2 - kw-target 1 - end_!
                    way neg way!
                end
                end_ from <= if ret end
                kw-lims kw-limn @ Narrowed.[]
                let e:Narrowed in
                    slot e.slot! from e.from! end_ e.end! way e.way!
                end
                kw-limn dup @ 1 + !
            end
        end
    end
end

# The kind of a value a test found not to be 0: a literal 0 is not there at all.
[* | c:int] -> [* | c:int]
word kc-not-zero dup -1 != over KC-ZERO band 0 != and if drop 0 end end

# The kind of the local's value here: its cell's, or what a test left of it.
[* | slot:FrameCell] -> [* | c:int]
word kw-local-kind
    let slot:FrameCell in
        slot.kind@ dup -1 == if drop 0 end
        # (the innermost test's)
        kw-limn @ for i in
            kw-lims kw-limn @ 1 - i - Narrowed.[]
            let e:Narrowed in
                e.slot@ slot == e.from@ kw-pc @ <= and e.end@ kw-pc @ > and if
                    e.way@ if e.way@ kw-none else kc-not-zero end ret
                end
            end
        end
    end
end

# A store into the local: it may be of its kind again.
[* | slot:FrameCell] -> [*]
word kw-lims-drop
    let slot in
        kw-limn @ for i in
            kw-lims i Narrowed.[] dup Narrowed.slot@ slot == if 0 Narrowed.slot! else drop end
        end
    end
end

# The kind of a cell of kind c where it is 0 (way 1) or below 0 (2): of an
# address, no address there; of a kind over int (a descriptor), an errno.
[*, c:int | way:int] -> [* | c:int]
word kw-none
    let c way in
        c -1 == if c ret end
        c kc-id dup kd-form
        let k f in
            f 2 == f 5 == or if
                way 1 == if K-INT KC-LIT bor KC-ZERO bor else K-INT KC-NONE bor k 32 shl bor end ret
            end
            f 4 == way 2 == and if k kc-root K-INT == if KC-NONE k 32 shl bor ret end end
        end
        c
    end
end

# One op, the depth before and after it: whether the code goes on after it.
[*, op:LogOp, pc:int, d:int | nd:int] -> [* | live:bool]
word kw-op
    let o:LogOp pc d nd in
        kw-pc pc !
        while kw-limn @ and-if kw-lims kw-limn @ 1 - Narrowed.[] 16 + @ pc <= end do kw-limn kw-limn @ 1 - ! end
        o.kind@
        match
            [3] => o pc d nd kw-named
            [1] => d o.a@ kc-literal kw! 1
            [16] => d o.a@ if o.n@ if 0 else K-FLOAT KC-LIT bor end else kd-literal end kw! 1
            [2] => d K-STR KC-LIT bor kw! d 1 + K-STR KC-LIT bor 1 16 shl bor kw! 1
            [12] =>
                o.a@ o.n@ fx-entry
                # (no such word: an error of its own)
                let e in d e if K-PTR KC-WORD bor e entry-no 32 shl bor else 0 end kw! end
                1
            [4] =>
                o d 1 - kw@ kw-truth
                pc and-if o 48 - @ 1 == end
                if
                    o 40 - @ or-if pc pc kw-target kw-jump 0 end
                else
                    o pc kw-tested
                    let way back in
                        o pc back way kw-tested-local
                        o pc d back kw-tested-at
                        dup if dup @ else 0 end
                        let at was in
                            at way 0 < and if at was way neg kw-none ! end
                            at way 1 == and if at was kc-not-zero ! end
                            pc kw-target dup if pc swap 1 - kw-jump else drop end
                            at way 0 < and if at was way -1 == if kc-not-zero end ! end
                            at way 0 > and if at was way kw-none ! end
                        end
                    end
                    1
                end
            [5] => pc kw-target dup if pc swap 1 - kw-jump else drop end 0
            [7] =>
                d 1 - kw@ kc-part-id K-FLOAT == if o 8 0 0 0 kw-warn end
                kx-on @ if d 1 - kw@ K-INT 3 kx-used end
                pc kw-target dup if pc swap kw-jump else drop end
                1
            [8] => pc kw-target dup if pc swap kw-jump else drop end 1
            [9] => o.a@ 1 != if o d kw-returns end 0
            [17] =>
                d 1 - kw@ nd 1 - kw!
                err-exits o.a@ ErrorExit.[] ErrorExit.zeros@ for i in 0 nd 2 - i - kw! end
                1
            [14] => nd 1 - kd-literal kw! 1
            [10] =>
                o fx-match-empty? or-if
                    kw-ops @ kw-n @ pc 1 +
                    let ops n p in
                        begin
                            pc p kw-jump
                            ops n p fx-clause-next
                            let next last in next p! last if break end end
                        again
                        o.n@ 1 == if pc p kw-jump end
                    end
                    0
                end
            [_] => 1
        end
    end
end

# Before the definitions are gone through.
[*] -> [*]
word kw-begin
    kd-init
    # (the signatures found the last time, of the words there were)
    kf-tab @ if
        kf-tabn @ for i in kf-tab @ i 8 * + @ sig-free end
        kf-tab @ hfree
    end
    kq-all @ let q:CodeEffect in
        while q do q.next@ q.sig@ hfree q hfree q! end
    end
    kq-all 0 !
    # (room for 1024 words more or less: in the REPL each line makes a word, and
    # a table 8 bytes longer than the last fits nowhere that one was)
    kf-tab nwords @ 1023 + -1024 band 8 * halloc dup nwords @ 8 * 0 fill-bytes ! kf-tabn nwords @ !
    kw-wn 0 !
end

global kw-ents              # the entries fx-follow-ops found for its ops (0: not looked for, or none)

# The kinds checked in a definition fx-follow-ops followed: its ops, their
# count, the depth at each, whether it is reached, where the branches go,
# the loops' heads, the depth at its end and the lowest it reaches.
[*, entry:Entry, ops:LogOp, n:int, sdep:any, seen:any, tgt:any, heads:any, end:int | low:int] -> [*]
word kd-walk
    neg kw-nin swap ! kw-end swap ! kw-lh swap ! kw-tgt swap ! kw-seen swap ! kw-sdep swap ! kw-n swap ! kw-ops swap ! kw-e swap !
    mz-on @ and-if fv-seeing @ not end if kw-nin @ mz-walk may-on @ if kw-nin @ may-walk end mz-only @ kd-off @ cp-n @ 0 == and or if ret end end
    # (the words a struct makes: right as they are)
    kw-e @ sw-own? if ret end
    kw-e @ kf-of dup 100 >= if dup kq-own @ 0xffffffff band else drop 0 end kw-nin @ max kw-nin swap !
    kw-wn0 kw-wn @ !
    kw-n @
    let n in
        # (with the kinds kept at each branch: two records an op at most, of
        # 66 cells)
        n 1100 * 65536 + fx-room
        let p in
            kw-st p !
            kw-fwd p 512 + !
            kw-heads kw-fwd @ n 1 + 8 * + !
            kw-frs kw-heads @ n 1 + 8 * + !
            # (frame 0 is none)
            0 n for i in kw-ops @ i LogOp.[] let o:LogOp in o.kind@ 3 == if o.n@ 13 > if o.a@ 13 "__with_enter_" s= if 1 + end end end end end
            let frames in
                kw-top kw-frs @ frames 1 + KindFrame.[] !
                p kw-top @ p - 0 fill-bytes
            end
        end
    end
    cp-any 0 !
    cp-n @ if cp-begin end
    kw-round 0 !
    begin
        kw-round kw-round @ 1 + !
        kw-again 0 ! kw-wn kw-wn0 @ ! kw-textn 0 !
        kw-ops-round
        kw-again @ 0 == if break end
        # (not settled: nothing is told)
        kw-round @ 8 == if kw-wn kw-wn0 @ ! break end
    again
end

# A definition whose paths could not be followed (it runs an address or a
# quotation of an effect not known): what is seen without them, a word's
# top argument that is to be code and that the op just before it makes.
[*, entry:Entry, ops:LogOp | n:int] -> [*]
word kw-beside
    kw-e @
    let e ops n was in
        kw-e e !
        e if e kf-of dup 100 >= if kq-own else drop end end
        0
        let c in
            n for i in
                ops i LogOp.[]
                let o:LogOp in
                    0
                    o.kind@
                    match
                        [1] => drop o.a@ kc-literal
                        [2] => drop K-STR KC-LIT bor 1 16 shl bor
                        [3] =>
                            drop
                            # (`q( )`: `&W W_qb _quot_static`)
                            i 2 >= and-if o.a@ o.n@ "_quot_static" s= end if
                                o 2 LogOp.size * -
                                let w:LogOp in
                                    w.kind@ 12 == if w.a@ w.n@ fx-entry else 0 end
                                    dup if entry-no 32 shl 1 62 shl bor KC-WORD bor o 0 kw-beside-word bor end
                                end
                            else o c kw-beside-word end
                        [12] => drop o.a@ o.n@ fx-entry dup if entry-no 32 shl K-PTR bor KC-WORD bor end
                        [_] =>
                    end
                    c!
                end
            end
        end
        kw-e was !
    end
end

# A word's op, c what the op before it leaves on top (0: not known): what
# it leaves there.
[*, op:LogOp | c:int] -> [* | c:int]
word kw-beside-word
    let o:LogOp c in
        o.a@ o.n@ fx-entry dup if kf-of end
        let s:Sig in
            s 100 < if 0 ret end
            o.a@ o.n@ fx-entry kw-callee!
            s.ins@ 0xffffffff band
            let nin in
                c nin and if
                    s nin 1 - kf-cell
                    let p:SigCell in
                        p.kind@ kc-id kd-code? if
                            c p kw-arg-fits? not if o 1 p c 0 kw-warn elif c KC-WORD band if o p c kw-code end
                        end
                    end
                end
                s.outs@ if
                    s nin s.outs@ + 1 - kf-cell let p:SigCell in p.like@ 0 >= if 0 else p.kind@ end end
                else 0 end
            end
        end
    end
end

# The definition's ops gone through once.
[*] -> [*]
word kw-ops-round
    kw-frn 0 ! kw-fr 0 ! kw-limn 0 !
    kw-st @ 512 0 fill-bytes
    kw-e @ kf-of
    let s in
        s 100 >= if s @ 0xffffffff band let n in n for i in i n - s i kf-cell SigCell.kind@ kw! end end end
    end
    kx-on @ if kx-start end
    ko-start
    kw-ops @ lg-buf - kw-note-from
    1
    let nt live in
        kw-n @ 1 + for pc in
            kw-ops @ pc LogOp.[]
            let o:LogOp in
                cp-from 0 !
                while nt kd-ntn @ < and-if kd-nt @ nt KindNote.[] KindNote.pos@ o lg-buf - <= end do
                    kd-nt @ nt KindNote.[]
                    # (one at its end is before the next one's first op too)
                    let t:KindNote in
                        live t.what@ 4 / as Entry kw-e @ == and if
                            # (an `as` changes the cells the checkpoints after it see)
                            cp-any @ t.what@ 3 band 2 == and t.name@ and if pc pc kw-depth-at t.name@ cp-check end
                            t o pc kw-depth-at kw-note
                        end
                    end
                    1 nt+!
                end
                cp-any @ live and if pc pc kw-depth-at 0 cp-check end
                pc kw-n @ == or-if pc kw-seen @ + u8@ end if
                    pc kw-depth-at
                    let d in
                        kw-fwd @ pc 8 * + @
                        let r in
                            r and-if r @ kw-round @ == end if
                                live if r d kw-meet drop end
                                r d kw-load
                                1 live!
                            elif live not if
                                # (reached only from further on)
                                kw-st @ 512 0 fill-bytes kw-fr 0 !
                                pc kw-n @ < live!
                            end
                        end
                        pc kw-n @ == if
                            live if 0 d kw-returns end
                        else
                            pc kw-lh @ + u8@ if pc kw-head end
                            o pc d pc 1 + kw-depth-at kw-op live!
                        end
                    end
                else
                    0 live!
                    # (a frame no path enters has its number too)
                    o.kind@ 3 == if o.n@ 13 > if o.a@ 13 "__with_enter_" s= if kw-frn kw-frn @ 1 + ! end end end
                end
            end
        end
    end
end

# The first note at or after that place in the log.
[* | place:int] -> [* | i:int]
word kw-note-from
    0 kd-ntn @
    let at lo hi in
        while lo hi < do
            lo hi + 2 /
            let mid in kd-nt @ mid KindNote.[] KindNote.pos@ at < if mid 1 + lo! else mid hi! end end
        end
        lo
    end
end

# ---- Code given to a word, compared

# Each quotation and address noted (kw-code) against what the word that takes
# it says: what is wrong stays to be told, the rest goes (-1).
[*] -> [*]
word kq-settle
    0
    let i in
        while i kw-wn @ < do
            kw-w @ i KindWarning.[] KindWarning.what@ 16 == if
                kw-w @ i KindWarning.[] let w:KindWarning in w.y@ w.z@ end
                kq-compare
                let what cell kind in
                    # (the list may have moved: a definition was followed)
                    kw-w @ i KindWarning.[]
                    let w:KindWarning in
                        what w.what! cell w.x! kind w.u!
                        what -1 == w.y@ kc-quote? and if w.y@ kc-word w.y@ kc-captured w.z@ as CodeEffect kq-give end
                    end
                end
            end
            1 i+!
        end
    end
end

# What running the quotation or word does, its captured cells pushed.
[* | v:int] -> [*, takes:int, net:int | known:bool]
word kq-does
    let v in
        v kc-word let e:Entry in e.name@ e.name_len@ end fx-effect-of
        drop
        let k net needs in
            k 1 != if 0 0 0 ret end
            # (what its effect says it takes, else the cells it reads and drops)
            v kc-quote? if 0 else v kc-word kf-of end
            let s:Sig in
                s 100 >= and-if s.ins@ SIG-TAIL band 0 == s.ins@ 0xffffffff band net + s.outs@ == and end if
                    s.ins@ 0xffffffff band
                else needs v kc-word fx-rec FxRec.drops@ max end
            end
            v kc-captured - 0 max net v kc-captured + 1
        end
    end
end

# -1: it fits, or is not known; 16: its cells do not; 17 and 19: a kind does
# not, of an input and of an output (the cell of the word's own effect, and
# what comes or is asked there).
[*, v:int | q:CodeEffect] -> [*, what:int, cell:SigCell | kind:any]
word kq-compare
    let v q:CodeEffect in
        v kq-does
        q.sig@
        let takes net known g:Sig in
            known not if -1 0 0 ret end
            # (`(... -> ...)`: any code)
            q.open@ g.ins@ 0 == and g.outs@ 0 == and if -1 0 0 ret end
            net g.outs@ g.ins@ - != if 16 0 0 ret end
            q.open@ not takes g.ins@ > and if 16 0 0 ret end
            v kc-quote? if -1 0 0 ret end
            v kc-word kf-of
            let s:Sig in
                s 100 < if -1 0 0 ret end
                s.ins@ SIG-TAIL band if -1 0 0 ret end
                s.ins@ 0xffffffff band v kc-captured - 0 max
                let nin in
                    nin g.ins@ min for i in
                        s nin 1 - i - kf-cell g g.ins@ 1 - i - kf-cell
                        let mine:SigCell its:SigCell in
                            its.kind@ kc-one dup kc-id K-INT == if KC-CINT bor end mine.kind@ kc-one kc-id kc-fits? not if
                                17 mine its.kind@ kc-one ret
                            end
                        end
                    end
                    s.outs@ g.outs@ min for i in
                        s s.ins@ 0xffffffff band s.outs@ + 1 - i - kf-cell g g.ins@ g.outs@ + 1 - i - kf-cell
                        let mine:SigCell its:SigCell in
                            s mine kq-kind g its kq-kind
                            let have want in
                                have kc-id want kc-id kc-fits? not if 19 mine want ret end
                            end
                        end
                    end
                end
            end
            -1 0 0
        end
    end
end

# The kind of a signature's cell taken alone, an output's by its name's input.
[*, sig:Sig | cell:SigCell] -> [* | c:any]
word kq-kind
    let s c:SigCell in
        c.like@ 0 >= if s c.like@ kf-cell SigCell.kind@ else c.kind@ end kc-one
    end
end

# "the quotation", or the word given.
[* | w:KindWarning] -> [*]
word kq-tb-who
    KindWarning.y@
    let v in
        v kc-quote? if "the quotation" tb-append else '\'' tb-byte v kc-tb-word tb-append '\'' tb-byte end
    end
end

# A path's last part.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word file-base
    let a n in
        n
        while dup 0 > and-if a over + 1 - u8@ '/' != end do 1 - end
        let k in a k + n k - end
    end
end

# "'sort_by' calls its `cmp` as [*, a:any | b:any] -> [* | order:any] (arr.sl:955)".
[* | q:CodeEffect] -> [*]
word kq-tb-asked
    let q:CodeEffect in
        q.owner@
        let e:Entry in
            q.field@ if
                "the field `" tb-append q.name@ q.name_len@ tb-append "` of " tb-append
                q.struct@ sr-kind kd-shown tb-append " is called as " tb-append
            else
                '\'' tb-byte e.name@ e.name_len@ fx-source-name tb-append
                "' calls its `" tb-append q.name@ q.name_len@ tb-append "` as " tb-append
            end
            q.text@ q.text_len@ tb-append
            q.at@ addr-place
            let f at in
                f if " (" tb-append f file-abs-path str-text file-base tb-append ':' tb-byte f at file-line-of tb-dec ')' tb-byte end
            end
        end
    end
end

[* | n:int] -> [*]
word kq-tb-count dup tb-dec 1 == if " cell" else " cells" end tb-append end

# "'f' takes 1 cell and leaves 2, but ...".  A quotation has no effect to
# compare with: what it leaves counts the given cells it does not touch.
[* | w:KindWarning] -> [*]
word kq-tb-cells
    let w:KindWarning in
        w kq-tb-who
        w.y@ kq-does drop
        w.z@ as CodeEffect CodeEffect.sig@ Sig.ins@
        let takes net given in
            w.y@ kc-quote? if given takes max net neg max else takes net neg max end takes!
            " takes " tb-append takes kq-tb-count
            " and leaves " tb-append takes net + tb-dec
            # (one that nobody asks for: where it is from)
            w.y@ kc-quote? takes net + 1 == and w.z@ as CodeEffect CodeEffect.sig@ Sig.outs@ 0 == and if
                w.y@ kc-word fx-rec let r:FxRec in
                    r.note@ 0 == r.line@ 0 > and if " (from line " tb-append r.line@ tb-dec ')' tb-byte end
                end
            end
        end
        ", but " tb-append w.z@ as CodeEffect kq-tb-asked
    end
end

[* | w:KindWarning] -> [*]
word kq-tb-kind
    let w:KindWarning in
        w.x@
        let c:SigCell in
            w kq-tb-who
            w.what@ 17 == if
                " takes " tb-append c kw-tb-item ", but gets " tb-append w.u@ kw-tb-kind
            else
                " leaves " tb-append c kw-tb-item
                # (an output that is an input by its name: its kind is written there)
                c.kind@ kc-id 0 == if " (" tb-append w.y@ kc-word kf-of c kq-kind kw-tb-kind ')' tb-byte end
                ", but " tb-append w.u@ kw-tb-kind " is asked" tb-append
            end
            ": " tb-append w.z@ as CodeEffect kq-tb-asked
        end
    end
end

# ---- The warnings told

# "an int", "a Point": the cell's kind appended to ct-tb.
[* | c:any] -> [*]
word kw-tb-kind kc-part-id kw-tb-id end

[* | c:int] -> [* | bool]
word vowel?
    32 bor
    let c in c 'a' == c 'e' == or c 'i' == or c 'o' == or c 'u' == or end
end

# (u, a letter and a vowel sounds as in "a User", "a Unit")
[* | id:int] -> [*]
word kw-tb-id
    kd-name
    let a n in
        a u8@ vowel?
        a u8@ 32 bor 'u' == n 2 > and if a 1 + u8@ vowel? a 2 + u8@ vowel? not or and end
        if "an " else "a " end tb-append a n tb-append
    end
end

# The item of the signature's cell, as the effect writes it.
[* | cell:SigCell] -> [*]
word kw-tb-item
    let c:SigCell in
        c.item@ c.item_len@
        let a n in
            # (an item without a name: its type; `_1` is what l2s_effect.sl calls one)
            n 1 > and-if a u8@ '_' == a 1 + u8@ '0' - 10 u< and end if
                a n ':' index_of_byte dup 0 < if
                    drop c.kind@ kc-id dup if kd-shown tb-append ret end drop 0
                end
                dup a+! n swap - n!
            end
            n if a u8@ ':' == if 1 a+! -1 n+! end end
            # (`ptr(int -> int)`)
            n 5 >= if a n + 5 - 5 "ptr()" s= if -2 n+! end end
            a n tb-append
            c.kind@ kc-id 0 != c.like@ -2 != and if c kf-name nip c.item_len@ == if ':' tb-byte c.kind@ kc-id kd-shown tb-append end end
        end
    end
end

# The op's word, in quotes.
[* | op:LogOp] -> [*]
word kw-tb-op '\'' tb-byte dup LogOp.a@ swap LogOp.n@ fx-source-name tb-append '\'' tb-byte end

# "(int ptr)", or "a Span" for the two cells of one.
[*, a:int | b:int] -> [*]
word kw-tb-pair
    let a b in
        a kc-id b kc-id == and-if a kc-id kd-form 6 == end and-if
            a 0xffffff band a kc-id == b 0xffffff band a kc-id 0x10000 bor == and
        end if
            "a " tb-append a kc-id kd-shown tb-append
        else
            '(' tb-byte a kc-part-id kd-shown tb-append ' ' tb-byte b kc-part-id kd-shown tb-append ')' tb-byte
        end
    end
end

# The name of the word whose address the cell is.
[* | c:int] -> [*, addr:ptr | n:int]
word kc-tb-word kc-word dup Entry.name@ swap Entry.name_len@ fx-source-name end

# The cell's kind where the kind id is asked: a word's address is said to
# be one where it does not fit for that.
[*, id:int | c:int] -> [*]
word kw-tb-value
    let k c in
        k kd-form 5 == c kc-word? and if
            "the address of the word '" tb-append c kc-tb-word tb-append '\'' tb-byte
        elif k kd-form 5 == c KC-CELL band 0 != and if
            # (see kw-holds?: another address fits)
            "the address of a local that holds one (write its name without the '&')" tb-append
        elif c k kc-text-as? if "a text's address (a text is two cells: `rot` moves what is below it up)" tb-append
        else c kw-tb-kind end
    end
end

# quot.sl's kind for a quotation, by its name (`Quot`, `m.Quot`).
[*, addr:ptr | n:int] -> [* | bool]
word kd-quot?
    let a n in
        n 4 < if 0 ret end
        a n + 4 - 4 "Quot" s= n 4 == or-if a n + 5 - u8@ '.' == end and
    end
end

# A quotation's kind, or a word's address's.
[* | id:int] -> [* | bool]
word kd-code? dup K-CODE == swap kd-name kd-quot? or end

# What to write where one of the two kinds is a quotation's.
[*, asked:int | got:int] -> [*]
word kw-tb-hint
    let k g in
        k kd-name kd-quot? if
            "; a quotation is `q( CODE )` or `&WORD quot`" tb-append
        elif g kd-name kd-quot? k K-CODE == and if
            "; it wants a word's address (`&WORD`), and qcall runs a quotation" tb-append
        end
    end
end

# What came where the signature's cell is asked: one kind, or a pair for a
# tuple of two; with how to say it is one.
[*, cell:SigCell, a:int | b:int] -> [*]
word kw-tb-got
    let c:SigCell a b in
        c.kind@ kc-id
        let k in
            k kd-form 6 == if
                ' ' tb-byte k kd-tb-parts ", but gets " tb-append a b kw-tb-pair
            else
                ", but gets " tb-append k a kw-tb-value
                k err-kind? if "; `checked` takes a value that is negative for an error apart, and `as " tb-append k kd-shown tb-append "` says that it is an error" tb-append
                elif k kd-form 4 == if "; write `as " tb-append k kd-shown tb-append "` if it is one" tb-append end
                a kc-word? k kd-name kd-quot? and if
                    a kc-tb-word
                    let w wn in "; write `q( " tb-append w wn tb-append " )` or `&" tb-append w wn tb-append " quot`" tb-append end
                else k a kc-part-id kw-tb-hint end
            end
        end
    end
end

# The word of a line that ends before `end`, when op (or the two that read a
# local) is what it was read as and it only puts one cell on the stack: a
# number, a local, a global. Then the op before it (0: it is not).
[*, line:ptr, end:int | op:LogOp] -> [*, start:int, len:int | op:LogOp]
word kw-word-before
    let line end_ o:LogOp in
        while end_ 0 > and-if line end_ + 1 - u8@ c-space? end do -1 end_+! end
        end_
        let from in
            while from 0 > and-if line from + 1 - u8@ c-space? not end do -1 from+! end
            o lg-buf <= from end_ == or if 0 0 0 ret end
            o.kind@ 3 == and-if o.a@ o.n@ "@" s= end if o LogOp.size - o! end
            o.col@ from 1 + != if 0 0 0 ret end
            o.kind@ 3 == if
                o.n@ 5 > and-if o.a@ 5 "__wl_" s= end
                line from + end_ from - gv-global? or
            else o.kind@ 1 == end not if 0 0 0 ret end
            from end_ from - o LogOp.size -
        end
    end
end

# The value and the address given to a store the wrong way round, where they
# are single words on the store's line.
[* | op:LogOp] -> [*, line:ptr, value:int, vlen:int, addr:int, alen:int | ok:bool]
word kw-swapped
    let o:LogOp in
        o.file@ file-abs-path str-text o.line@ source-line not if 2drop 0 0 0 0 0 0 ret end
        let line n in
            o.col@ 1 - n >= if 0 0 0 0 0 0 ret end
            line o.col@ 1 - o LogOp.size - kw-word-before
            let v vn p:LogOp in
                p 0 == if 0 0 0 0 0 0 ret end
                line v p kw-word-before
                let a an q in line v vn a an q 0 != end
            end
        end
    end
end

# ": write `gh 0 !` or `0 gh!`", when both are single words on the store's line.
[* | op:LogOp] -> [*]
word kw-tb-swapped
    let o:LogOp in
        o kw-swapped let line v vn a an ok in
            ok not if ret end
            ": write `" tb-append line v + vn tb-append ' ' tb-byte line a + an tb-append ' ' tb-byte o.a@ o.n@ tb-append '`' tb-byte
            o.n@ 1 == and-if line v + vn gv-global? end if
                " or `" tb-append line a + an tb-append ' ' tb-byte line v + vn tb-append "!`" tb-append
            end
        end
    end
end

# What is to be written instead, where that is known.
[* | w:KindWarning] -> [*]
word kw-fix
    let w:KindWarning in
        w.op@ let o:LogOp in
            w.what@
            match
                [21] =>
                    o kw-swapped let line v vn a an ok in
                        ok not if ret end
                        ct-tb-n @ let s in
                            line v + vn tb-append ' ' tb-byte line a + an tb-append ' ' tb-byte o.a@ o.n@ tb-append
                            o.line@ line a cp-count 1 + line a + o.col@ 1 - o.n@ + a - cp-count s tb-take str-text fix+
                        end
                    end
                [23] =>
                    o.a@ o.n@
                    match
                        ["puti" | "putu" | "putc"] => "puts"
                        ["putiln" | "putuln"] => "putsln"
                        [_] => ret
                    end
                    let a n in o.line@ o.col@ o.n@ a n fix+ fix-guess! end
                [24] => o.line@ o.col@ o.n@ o.a@ u8@ '!' == if "streq not" else "streq" end fix+
                [_] =>
            end
        end
    end
end

[* | warning:KindWarning] -> [*]
word kw-tb-message
    let w:KindWarning in
        w.op@ w.x@ w.y@ w.z@
        let o:LogOp x y z in
            w.what@
            match
                [0] => w.entry@ lw-rec Def.effect@ if x y ef-tb-unknown ret end
                    "the effect of '" tb-append w.entry@ Entry.name@ w.entry@ Entry.name_len@ fx-source-name tb-append
                    "' names the type '" tb-append x y tb-append "', which is not defined" tb-append
                    x y kd-tb-near
                [1] => o kw-tb-op " takes " tb-append x kw-tb-item x y z kw-tb-got
                [2] =>
                    '\'' tb-byte x y tb-append "' is " tb-append z 0xffff band kw-tb-id
                    "; " tb-append z 32 shr if "a word's address" tb-append
                    elif z 16 shr z 0xffff band kc-text-as? if "a text's address" tb-append
                    else z 16 shr kw-tb-id end " is stored in it" tb-append
                    z 0xffff band z 16 shr 0xffff band kw-tb-hint
                [3] => o kw-tb-op " has two addresses" tb-append
                [4] => o kw-tb-op " has a float and an int: convert the int with int>float" tb-append
                [5] =>
                    o kw-tb-op " works on integers, and one side is a float" tb-append
                [6] =>
                    o.a@ o.n@ ft-name
                    let fa fn in
                        o kw-tb-op
                        fa fn find-name if
                            " on two floats was compiled as the integer '" tb-append o.a@ o.n@ tb-append
                            "': the operator is read before both sides are known to be floats; use " tb-append
                            fa fn tb-append ", or give them the kind float before it" tb-append
                        else
                            " on two floats needs " tb-append fa fn tb-append ": import float.sl" tb-append
                        end
                    end
                [7] => o kw-tb-op " has " tb-append x kw-tb-kind " and " tb-append y kw-tb-kind
                [8] => "a float is tested: compare it with f== or the like" tb-append
                [9] =>
                    o kw-tb-op " takes an address, but gets " tb-append x kw-tb-kind
                    x kc-part-id K-INT == if " (`as ptr` when it is one)" tb-append end
                [10] => o kw-tb-op " takes a number, but gets " tb-append x kw-tb-kind
                [16] => w kq-tb-cells
                [17 | 19] => w kq-tb-kind
                [20] =>
                    o kw-tb-op " at address 0, where nothing is: the program stops there (`0 as ptr` is not checked)" tb-append
                [21] =>
                    "address and value look swapped: " tb-append o kw-tb-op " takes [addr value], but gets " tb-append
                    x kw-tb-kind " and " tb-append y kw-tb-kind
                    o kw-tb-swapped
                [40] =>
                    o kw-tb-op ": the " tb-append z tb-dec z match [1] => "st" [2] => "nd" [3] => "rd" [_] => "th" end tb-append
                    " value of the format, for %" tb-append y tb-byte ", is " tb-append
                    y 's' == if "a text" elif y is? ['f' | 'e' | 'g' | 'F' | 'E' | 'G'] if "a float" elif y 'c' == if "a character" else "a number" end tb-append
                    ", but gets " tb-append x kw-tb-kind
                [41] =>
                    x as Entry let e:Entry in e.name@ e.name_len@ fx-source-name end let a n in
                        "`&" tb-append a n tb-append "` is the address of the code of the word '" tb-append a n tb-append
                        "': `" tb-append a n tb-append "` alone is the address of the global's value" tb-append
                    end
                [22] => o kw-tb-op " divides by 0: the program stops there (`0 as int` is not checked)" tb-append
                [23] =>
                    o kw-tb-op " takes a number, and this is a text: its length is taken, its address stays on the stack" tb-append
                    o.a@ o.n@
                    match
                        ["puti" | "putu" | "putc"] => ": use `puts`" tb-append
                        ["putiln" | "putuln"] => ": use `putsln`" tb-append
                        [_] =>
                    end
                [24] =>
                    o kw-tb-op " has the address and the length of one text: to compare texts use `" tb-append
                    o.a@ u8@ '!' == if "streq not" else "streq" end tb-append '`' tb-byte
                [27] =>
                    '\'' tb-byte w.entry@ Entry.name@ w.entry@ Entry.name_len@ fx-source-name tb-append
                    "' leaves " tb-append y kw-tb-kind " for its output '" tb-append x as SigCell kf-letter tb-byte
                    "', the type of an input, whatever that is" tb-append
                [28] =>
                    o kw-tb-op " puts " tb-append x kw-tb-kind " where " tb-append y kd-shown tb-append " belongs" tb-append
                    z if " (it is given " tb-append z kw-tb-id ')' tb-byte end
                    y kd-form 4 == if "; write `as " tb-append y kd-shown tb-append "` if it is one" tb-append end
                [29] =>
                    o kw-tb-op " takes " tb-append x kw-tb-item ", elements of one cell, and a '" tb-append y kd-shown tb-append
                    "' is " tb-append y kd-cells tb-dec " cells" tb-append
                    y K-STR == if ": a list of texts has the `strlist_` words" tb-append end
                [26] =>
                    o kw-tb-op " takes values of one type for each '" tb-append x as SigCell kf-letter tb-byte
                    "', but gets " tb-append y kw-tb-kind " and " tb-append z kw-tb-kind
                [12] => w cp-tb-message
                [13] => w cp-tb-message
                [14] => w cp-tb-message
                [15] => w cp-tb-message
                [25] =>
                    "the address of a local is left on the stack where its block ends: the local's cell is used for something else after that" tb-append
                [_] =>
                    w.entry@ kf-of dup 100 >= if @ SIG-QUOTE band else drop 0 end if "the quotation"
                    else '\'' tb-byte w.entry@ Entry.name@ w.entry@ Entry.name_len@ fx-source-name tb-append "'" end tb-append
                    " leaves " tb-append
                    x @ kc-id kd-form 6 == if y z kw-tb-pair else x @ kc-id y kw-tb-value end
                    " for its output " tb-append x kw-tb-item
                    # (a `q( )`'s: who says so)
                    x as SigCell SigCell.code@ dup 1 > if ": " tb-append as CodeEffect kq-tb-asked else drop end
            end
        end
    end
end

# How long the op's word is where it is written (compile-time code may have
# given it another name).
[* | op:LogOp] -> [* | n:int]
word kw-op-length
    let o:LogOp in
        xi-used @ not if o.n@ ret end
        o.file@ file-abs-path str-text o.line@ source-line not if 2drop o.n@ ret end
        o.n@ let a n k in
            o.col@ 1 - dup a+! n swap - n!
            n k < not if a k o.a@ k s= if k ret end end
            0 k!
            while k n < and-if a k + u8@ c-space? not end do 1 k+! end
            k 0 == if o.n@ else k end
        end
    end
end

# Where the warning is: its op, a name in the text, or the definition.
[* | warning:KindWarning] -> [*, file:File, line:int, column:int | length:any]
word kw-place
    let w:KindWarning in
        w.op@
        let o:LogOp in
            o if
                # (a quotation's op is its `q`, a word's address its `&`)
                o.file@ o.line@ o.col@
                o.kind@ 3 == w.what@ 25 != and if o kw-op-length elif o.kind@ 12 == if w.y@ kc-quote? if 2 else o.n@ 1 + end else 1 end
                ret
            end
            w kw-checkpoint? if w.what@ 13 == if w cp-item-place else w cp-msg-place end ret end
            w kw-effect? if
                w.entry@ w.what@ if w.x@ let c:SigCell in c.item@ c.item_len@ end else w.x@ w.y@ end ef-type-place ret
            end
            w.what@ is? [0 | 2] if
                w.x@ w.y@
            else
                w.entry@ lw-rec
                let r:Def in r.file@ r.line@ r lw-col 4 ret end
            end
            let a n in
                a addr-place
                let f at in
                    f if f f at file-line-of at col-of n ret end
                end
                # (a text of compile-time code, in no file: the definition)
                w.entry@ lw-rec
                let r:Def in r.file@ r.line@ r lw-col 4 end
            end
        end
    end
end

# Two floats and an integer operator: an error, as it adds their bits.
[*, warning:KindWarning, addr:ptr | n:int] -> [*]
word kw-float-error
    let w:KindWarning a n in
        w kw-place
        let f l c len in
            "error"
            w.op@ dup LogOp.a@ swap LogOp.n@ ft-name find-name if "kind-float-late" else "kind-float-word" end
            a n f file-abs-path str-text l c len dg-render
        end
        dg-errs dg-errs @ 1 + !
    end
end

# About a checkpoint, not a kind.
[* | warning:KindWarning] -> [* | bool]
word kw-checkpoint? 16 + @ dup 12 >= swap 15 <= and end

# About the effect written above the word.
[* | warning:KindWarning] -> [* | bool]
word kw-effect?
    let w:KindWarning in w.what@ match [0 | 11 | 27] => 1 [_] => 0 end and-if w.entry@ lw-rec Def.effect@ 0 != end end
end

# The effect written above a word is wrong, or what a call gives a word: an
# error.
[* | warning:KindWarning] -> [* | bool]
word kw-wrong?
    let w:KindWarning in
        # (in the standard library a warning, as ef-tell's)
        w.entry@ lw-rec Def.file@ own-file? if
            w kw-effect? if 1 elif w kw-call? if opt-repl @ 0 == else 0 end
        else 0 end
    end
end

# An argument that its word cannot take: a cell of another type, an address that
# is none, code with another effect. (What an operator makes of its two values,
# and what may be meant so, stays a warning.)
[* | warning:KindWarning] -> [* | bool]
word kw-call?
    let w:KindWarning in w.op@ 0 != w.what@ is? [1 | 9 | 10 | 16 | 17 | 19 | 21 | 26 | 28 | 29] and end
end

global kw-told          # the first definition warnings are told of (the prompt: the input's)

# The warnings, in the order of the definitions.
[*] -> [*]
word kw-report
    cp-unseen
    kq-settle
    kw-wn @ 0 == ef-errors @ 0 == and if ret end
    opt-werror @
    let was in
        mu-err @ if opt-werror 1 ! end
        # (each definition's are together: the entries in ascending order)
        kw-told @ dup if dict swap Entry.[] end 1 -
        let last in
            begin
                last ef-errors-after
                let next in
                    kw-wn @ for i in
                        kw-w @ i KindWarning.[] KindWarning.entry@
                        let e in e last > next 0 == e next < or and if e next! end end
                    end
                    next 0 == if break end
                    next ef-tell-of
                    kw-wn @ for i in
                        kw-w @ i KindWarning.[]
                        let w:KindWarning in
                            w.entry@ next == w.what@ 0 >= and w kw-checkpoint? kd-off @ 0 == or and if
                                ct-tb-n @
                                let s in
                                    w kw-tb-message
                                    was mu-err @ or w kw-wrong? or opt-werror swap !
                                    w.what@ 6 == if
                                        w s tb-take str-text kw-float-error
                                    else
                                        w kw-fix
                                        w.entry@ xi-def-notes
                                        w.what@ 0 == if w.x@ w.y@ std-type-hint end
                                        w kw-checkpoint? if "stack-checkpoint" else w.what@ match [16] => "stack-effect" [20] => "address-zero" [22] => "divide-by-zero" [25] => "local-address" [41] => "global-code" [_] => w kw-effect? if "effect-wrong" else "kinds" end end end s tb-take str-text w kw-place lint-report
                                    end
                                end
                            end
                        end
                    end
                    next last!
                end
            again
        end
        0 ef-errors!
        opt-werror was !
    end
end

# ---- Checkpoints

# The `#: [*, a | b]` comments of the texts read, ascending in a file.
struct Checkpoint
    field at ptr            # the address of the '#'
    field file File*
    field own Entry*        # the definition it is in
    field op int            # the op it stands before (from 1; 0: not known)
    field seen int          # the walk came by
end

global cp-tab
global cp-n
global cp-c
global cp-any           # the definition being walked has some

[* | i:int] -> [* | rec:Checkpoint]
inline word cp-at Checkpoint.size * cp-tab @ + end

# A checkpoint at addr of the file read, unless it was read before (a look
# ahead reads a text twice).
[* | addr:ptr] -> [*]
word cp-note
    let at in
        file @ 0 == if ret end
        at file @ File.start@ < at file @ File.end@ >= or if ret end
        cp-n @ let i in
            while i 0 > do
                -1 i+!
                i cp-at Checkpoint.file@ file @ == if i cp-at Checkpoint.at@ at >= if ret end break end
            end
        end
        cp-tab cp-n cp-c Checkpoint.size sr-room
        cp-n @ cp-at
        let r:Checkpoint in at r.at! file @ r.file! 0 r.own! 0 r.op! 0 r.seen! end
        cp-n cp-n @ 1 + !
    end
end

# The definition's end was read: the checkpoints in it are its.
[* | entry:Entry] -> [*]
word cp-own
    let e in
        e lw-rec dup Def.shown@ swap Def.file@
        let from f in
            from 0 == if ret end
            cp-n @ for i in
                i cp-at
                let r:Checkpoint in
                    r.file@ f == r.at@ from > and r.at@ cur @ < and r.own@ 0 == and if e r.own! end
                end
            end
        end
    end
end

[* | rec:Checkpoint] -> [*, file:File, line:int | column:int]
word cp-place dup Checkpoint.file@ swap Checkpoint.at@ over over file-line-of swap col-of end

# The op each checkpoint of the definition walked stands before: the first
# one whose place in its file is after it, or its end.
[*] -> [*]
word cp-begin
    cp-any 0 !
    cp-n @ for i in
        i cp-at
        let r:Checkpoint in
            r.own@ kw-e @ == if
                cp-any 1 !
                r cp-place
                let f l c in
                    0
                    let pc in
                        while pc kw-n @ < do
                            kw-ops @ pc LogOp.[]
                            let o:LogOp in
                                o.file@ f == if
                                    o.line@ l > o.line@ l == o.col@ c > and or if break end
                                end
                            end
                            1 pc+!
                        end
                        pc 1 + r.op!
                    end
                end
            end
        end
    end
end

# The cells below its start that are the walked definition's own: its effect
# effect's inputs, or those it reads.
[*] -> [* | n:int]
word cp-inputs
    kw-e @ fx-read
    fx-ok @ and-if fx-in @ 0 >= end if fx-in @ else kw-nin @ end
end

# What is between its brackets (n -1: no '[' after "#:", a plain comment;
# -2: no ']').
[* | rec:Checkpoint] -> [*, addr:ptr | n:int]
word cp-text
    @ 2 +
    let a in
        while a u8@ dup ' ' == swap '\t' == or do 1 a+! end
        a u8@ '[' != if 0 -1 ret end
        1 a+!
        a
        let p in
            begin
                p u8@
                match
                    [']'] => a p a - ret
                    [0] => 0 -2 ret
                    ['\n'] => 0 -2 ret
                    [_] => 1 p+!
                end
            again
        end
    end
end

global cp-from          # those of the op before this place are checked

# Whether it stands before a place of its own file.
[*, rec:Checkpoint | place:ptr] -> [* | bool]
word cp-before?
    let r:Checkpoint place in
        r.file@
        let f:File in r.at@ place < place f.start@ >= place f.end@ < and and end
    end
end

# A checkpoint's items with names for the types that stand alone (n -1: it is
# not written so, or one is no type).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word cp-form
    # (with its brackets)
    2 + swap 1 - swap ef-list-form
end

# The checkpoints before that op not checked yet, the depth being d there:
# those before the place `to`, or all of them (0).
[*, pc:int, d:int | to:ptr] -> [*]
word cp-check
    let pc d to in
        cp-n @ for i in
            i cp-at
            let r:Checkpoint in
                r.own@ kw-e @ == r.op@ pc 1 + == and
                and-if r cp-from @ cp-before? not to 0 == r to cp-before? or and end if
                    1 r.seen!
                    r cp-text
                    let a n in
                        n 0 >= if
                            a n cp-form dup -1 == if 2drop r 14 1 0 cp-warn else r -rot d cp-compare end
                        elif n -2 == if r 14 0 0 cp-warn end
                    end
                end
            end
        end
        to if cp-from to ! end
    end
end

[*, rec:Checkpoint, what:int, int | y:StrRec] -> [*]
word cp-warn let r what x y in 0 what r x y kw-warn end end

# Where the items after a `...` start (0: there is none).
[*, addr:ptr | n:int] -> [* | from:int]
word cp-rest
    let a n in
        0
        let i in
            while i 3 + n <= do
                a i + 3 "..." s= if
                    3 i+!
                    while i n < and-if a i + u8@ dup ',' == swap '|' == or not end do 1 i+! end
                    i 1 + n min ret
                end
                1 i+!
            end
        end
        0
    end
end

# The stack at depth d against the items (after a `...`, only the cells on
# top of it), whose kinds the cells not known take.
[*, rec:Checkpoint, addr:ptr, n:int | d:int] -> [*]
word cp-compare
    let r a n d in
        a n cp-rest cp-inputs d + 0 max
        let from have in
            from a+! n from - n!
            a n fx-count
            let want in
                from if have want < else have want != end if
                    r 12 have want 16 shl bor d have cp-stack cp-warn ret
                end
                r cp-now!
                kw-top @ a n kw-e @ 0 kf-side
                0 cp-now!
                # (from the top one down; nth: the item, of the cells of a str the same)
                0 0
                let nth last in
                    want for j in
                        want 1 - j -
                        let i in
                            kw-top @ i SigCell.[]
                            let c:SigCell in
                                c.item@ last == not if 1 nth+! c.item@ last! end
                                r c d want - i + j 1 + nth cp-cell
                            end
                        end
                    end
                end
            end
        end
    end
end

# One cell a checkpoint asks for and the cell at that depth; which cell and which
# item of the checkpoint it is, counted from the top.
[*, rec:Checkpoint, cell:SigCell, at:int, cell_no:int | item_no:int] -> [*]
word cp-cell
    let r c:SigCell at nth item in
        c.kind@ at kw@ kc-one
        let k got in
            k kc-id 0 == if ret end
            got kc-id 0 == if at k kw! ret end
            k 0xffffff band at kw@ 0xffffff band == if ret end
            got k kc-part-id kc-fits? if ret end
            0 13 c kf-name k kc-part-id got kc-part-id 16 shl bor nth 32 shl bor item 48 shl bor kw-warn
            kw-w @ kw-wn @ 1 - KindWarning.[] r KindWarning.u!
        end
    end
end

# The definition's own cells at that depth as `[*, ptr, ? | int]`.
[*, d:int | have:int] -> [* | string:StrRec]
word cp-stack
    ct-tb-n @
    let d have s in
        "[*" tb-append
        have 12 > if ", ..." tb-append end
        have 12 - 0 max
        let i in
            while i have < do
                i 1 + have == if " | " else ", " end tb-append
                d have - i + kw@ kc-part-id
                let k in k if k kd-shown tb-append else '?' tb-byte end end
                1 i+!
            end
        end
        ']' tb-byte
        s tb-take
    end
end

# A warning for each checkpoint of a definition the walk did not come by:
# the stack's depth is not known there.
[*] -> [*]
word cp-unseen
    cp-n @ for i in
        i cp-at
        let r:Checkpoint in
            r.op@ 0 == r.own@ 0 != and if
                r.own@ dup Entry.name@ over Entry.name_len@ find-name ==
                r cp-text nip -1 != and if kw-e r.own@ ! r 15 0 0 cp-warn end
            end
        end
    end
end

[* | warning:KindWarning] -> [*]
word cp-tb-message
    let w:KindWarning in
        w.x@ w.y@ w.z@
        let x y z in
            w.what@
            match
                [12] =>
                    "the stack has " tb-append y 0xffff band cp-tb-cells
                    " here, not " tb-append y 16 shr tb-dec ": " tb-append z str-text tb-append
                [13] =>
                    y if '\'' tb-byte x y tb-append '\'' tb-byte
                    elif z 32 shr 0xffff band 1 == if "the top cell" tb-append
                    else "cell " tb-append z 32 shr 0xffff band tb-dec " from the top" tb-append end
                    " is " tb-append z 16 shr 0xffff band kw-tb-id
                    " here, not " tb-append z 0xffff band kw-tb-id
                [14] =>
                    z if "the checkpoint names the type '" tb-append z str-text tb-append "', which is not defined" tb-append
                    else y if "a checkpoint has types: `#: [*, int | name:ptr]`" else "the checkpoint has no closing ']' on its line" end tb-append end
                [_] => "the checkpoint cannot be checked: the stack's depth is not known here" tb-append
            end
        end
    end
end

[* | n:int] -> [*]
word cp-tb-cells dup tb-dec 1 == if " cell" else " cells" end tb-append end

# Where the item is that the cell under it does not fit: the so many-th from the end
# of the checkpoint.
[* | warning:KindWarning] -> [*, file:File, line:int, column:int | length:any]
word cp-item-place
    let w:KindWarning in
        w.u@ cp-text w.z@ 48 shr
        let a n left in
            n 0
            let i depth in
                while i 0 > do
                    # (back over the blanks, then over an item)
                    while i 0 > and-if a i + 1 - u8@ dup c-space? swap ',' == or a i + 1 - u8@ '|' == or end do -1 i+! end
                    i
                    let stop in
                        while i 0 > and-if depth 0 > or-if a i + 1 - u8@ dup c-space? swap dup ',' == swap '|' == or or not end end do
                            -1 i+!
                            a i + u8@ ')' == if 1 depth+! end
                            a i + u8@ '(' == if -1 depth+! end
                        end
                        -1 left+!
                        left 0 <= if
                            w.u@ Checkpoint.file@ let f in f f a i + file-line-of a i + col-of stop i - end ret
                        end
                    end
                end
            end
            w cp-msg-place
        end
    end
end

[* | warning:KindWarning] -> [*, file:File, line:int, column:int | length:any]
word cp-msg-place
    24 + @
    let r in
        r cp-place r cp-text
        let a n in n 0 >= if a n + 1 + r @ - else 2 end end
    end
end

# ---- Floats at the token
#
# `+` and the like of two floats is the float word (f+): chosen where the
# operator is read, from the ops logged of its definition so far.  They are
# gone through only when there is an operator in a definition with a float in
# it: a literal, a kind given by `let` or `as`, a word that leaves one, or an
# input.  What is read again without a log (an inline word where it is
# called, a word for compile-time use) takes the choice made at the token.

struct Expansion
    field start ptr
    field end ptr
    field tok ptr           # the token expanded
end

struct FloatFrame
    field outer int         # the one around it (its number, 0: none)
    field cells int
    field at ptr            # what each cell is, as ft-st's
end

struct FloatWay
    field op LogOp*
    field frame int
    field cells int 32      # those on top, the top one first
end

struct FloatSig
    field key int           # what tells its definition
    field sig Sig*          # 0: not made, 1: none
end

global ft-ev            # the definition read: 0 not looked at, 1 has no float, 2 has one
global ft-pos           # where in the log the ops not gone through start
global ft-nt            # and the first of kd-nt's notes not seen
global ft-made          # the state below is this definition's
global ft-live          # the code goes on here
global ft-left          # the names left by the ops just before (a `ret` leaves them: they are
                        # there again for the code after it)
global ft-st            # what each cell is: 0 not known, a kind, else a frame's cell's
global ft-sp            # address (FT-CELL, the frame from bit 16, the cell); 1024 of them, and
                        # how many
global ft-frs           # the frames entered (FloatFrame; from 1 on)
global ft-frn
global ft-frc
global ft-fr            # the innermost one
global ft-pnd           # the ways to a label not placed (FloatWay)
global ft-pndn
global ft-pndc
global ft-tab           # by entry (FloatSig)
global ft-tabc
global ft-set           # the tokens a float word was chosen at (keys, hashed)
global ft-setn
global ft-setc
global ft-exp           # the macros' expansions (Expansion)
global ft-expn
global ft-expc
global ft-two           # the word called last leaves that many cells only when its top one is not
                        # 0 (`[*, value | more] || [* | more]`), and nothing came after it

[*] -> [* | int]
inline word FT-CELL 0x4000000000000000 end

# Room for one more in the table of items of that size (its three globals'
# addresses).
[*, table:ptr, count:ptr, cap:ptr, size:int | first:int] -> [*]
word ft-grow
    let t n c size first in
        n @ c @ < if ret end
        c @ 2 * first max
        let cap in
            cap size * halloc
            let m in
                n @ if m t @ n @ size * memmove t @ hfree end
                t m !
            end
            c cap !
        end
    end
end

# A definition's ops start here.
[*] -> [*]
word ft-begin ft-ev 0 ! ft-made 0 ! ft-pos lg-n @ ! ft-nt kd-ntn @ ! end

# A kind of floats (float, or one made over it).
[* | kind:int] -> [* | bool]
word ft-float? dup 0 <= if drop 0 ret end kc-root K-FLOAT == end

# The word's inputs and outputs with their kinds, as far as they are known
# where it is called (1: not known).
[* | entry:Entry] -> [* | sig:any]
word ft-sig
    let e:Entry in
        e entry-no
        let i in
            i ft-tabc @ >= if
                i 1024 + ft-tabc @ 2 * max
                let cap in
                    cap FloatSig.size * halloc
                    let m in
                        m cap FloatSig.size * 0 fill-bytes
                        ft-tabc @ if m ft-tab @ ft-tabc @ FloatSig.size * memmove ft-tab @ hfree end
                        ft-tab m !
                    end
                    ft-tabc cap !
                end
            end
            ft-tab @ i FloatSig.[]
            let r:FloatSig in
                # (an eval's entries and names give their places to the next)
                r.key@ e.name@ e.body@ 31 * + == if r.sig@ dup if ret end drop end
                e.name@ e.body@ 31 * + r.key! r.sig@ sig-free 0 r.sig!
                kf-quiet 1 !
                e effect-of if 1 elif e kf-build dup 0 == if drop e kf-field end
                kf-quiet 0 !
                dup r.sig!
            end
        end
    end
end

# Whether the word leaves a float, found at its first call (flags
# 0x800000000000: looked at, 0x400000000000: it does).
[* | entry:Entry] -> [*]
word ft-look
    let e:Entry in
        e.flags@ 0x800000000000 bor e.flags!
        e.kind@ dup 1 == over 4 >= or swap 7 != and if ret end
        # (most words' effects name no kind)
        e.kind@ 7 == if fx-ok 0 ! else e fx-read end
        fx-ok @ fx-outa @ 0 != and if fx-outa @ fx-outn @ ':' index_of_byte 0 < if ret end end
        e ft-sig
        let s:Sig in
            s 1 == if ret end
            s.outs@ for i in
                s s.ins@ 0xffffffff band i + kf-cell SigCell.kind@ kc-id ft-float? if e.flags@ 0x400000000000 bor e.flags! ret end
            end
        end
    end
end

# A word called in the definition read.
[* | entry:Entry] -> [*]
word ft-called
    dup Entry.flags@ dup 0x800000000000 band 0 == if drop dup ft-look dup Entry.flags@ end
    0x400000000000 band if ft-ev 2 ! end
    drop
end

# An operator in a definition with no float so far: whether an input is one.
[*] -> [*]
word ft-own
    ft-ev 1 !
    kd-own @ dup 0 == if drop ret end
    # (most words' effects name no kind)
    dup fx-read
    fx-ok @ fx-ina @ 0 != and if fx-ina @ fx-inn @ ':' index_of_byte 0 < if drop ret end end
    ft-sig
    let s in
        s 1 == if ret end
        s @ for i in s i kf-cell SigCell.kind@ kc-id ft-float? if ft-ev 2 ! ret end end
    end
end

# ---- The cells

[* | c:int] -> [*]
word ft-push
    ft-sp @ 1024 >= if
        # (the lower half goes)
        ft-st @ dup 4096 + 4096 memmove ft-sp 512 !
    end
    ft-st @ ft-sp @ 8 * + swap !
    ft-sp ft-sp @ 1 + !
end

[*] -> [* | c:any]
word ft-pop
    ft-sp @ 0 == if 0 ret end
    ft-sp ft-sp @ 1 - !
    ft-st @ ft-sp @ 8 * + @
end

# The cell i below the top one.
[* | i:int] -> [* | c:any]
word ft-top ft-sp @ 1 - swap - dup 0 < if drop 0 else 8 * ft-st @ + @ end end

# The state at the definition's start: its inputs.  The frames of the
# definition before are given back.
[*] -> [*]
word ft-start
    ft-frn @ for i in i 1 + ft-frame FloatFrame.at@ hfree end
    ft-two 0 ! ft-made 1 ! ft-live 1 ! ft-frn 0 ! ft-fr 0 ! ft-pndn 0 ! ft-sp 0 !
    ft-st @ 0 == if ft-st 8192 halloc ! end
    kd-own @ dup if ft-sig else drop 1 end
    let s in
        s 1 == if ret end
        s @ for i in s i kf-cell SigCell.kind@ kc-part-id ft-push end
    end
end

[*] -> [* | int]
inline word FT-GIVEN 0x100000 end

[* | number:int] -> [* | frame:FloatFrame]
inline word ft-frame FloatFrame.size * ft-frs @ + end

[* | cells:int] -> [*]
word ft-enter
    ft-frs ft-frn ft-frc FloatFrame.size 16 ft-grow
    # (0 is none: one more place)
    ft-frn @ 1 + ft-frc @ >= if ft-frn ft-frn @ 1 + ! ft-frs ft-frn ft-frc FloatFrame.size 16 ft-grow ft-frn ft-frn @ 1 - ! end
    ft-frn ft-frn @ 1 + !
    ft-frn @ ft-frame
    let n f:FloatFrame in
        ft-fr @ f.outer! n f.cells! n 1 max 8 * halloc f.at!
        n for i in f.at@ i 8 * + -1 ! end
        ft-fr ft-frn @ !
    end
end

# Where it is kept what a frame's cell holds: -1 nothing yet, a kind (0: not
# known), and FT-GIVEN with it when its name was given it.
[* | c:int] -> [* | addr:ptr]
word ft-slot dup 16 shr 0xffffffff band ft-frame FloatFrame.at@ swap 0xffff band 8 * + end

# The address of the frame's cell an op names (__wl_D_K).
[*, addr:ptr | n:int] -> [* | c:int]
word ft-cell
    let a n in
        a 5 + u8@ is_digit? not if 0 ret end
        a 5 + n 5 - kw-number
        let q m d in
            q 1 + m 1 - kw-number nip nip
            ft-fr @
            let k f in
                d for f if f ft-frame FloatFrame.outer@ f! end end
                f 0 == if 0 ret end
                k f ft-frame FloatFrame.cells@ >= if 0 ret end
                FT-CELL f 16 shl bor k bor
            end
        end
    end
end

# ---- The ways

# A way from the op to a label further on.
[* | op:LogOp] -> [*]
word ft-way
    ft-pnd ft-pndn ft-pndc FloatWay.size 32 ft-grow
    ft-pnd @ ft-pndn @ FloatWay.[]
    let o r:FloatWay in
        o r.op! ft-fr @ r.frame!
        32 for i in i i ft-top r.cells![] end
    end
    ft-pndn ft-pndn @ 1 + !
end

# The label op placed: what is the same on all ways to it (those of a kind,
# 0: a jump's or a branch's).
[*, op:LogOp | kind:int] -> [*]
word ft-meet
    let o kind in
        0
        let i in
            while i ft-pndn @ < do
                ft-pnd @ i FloatWay.[]
                let r:FloatWay in
                    r.op@
                    let w in
                        w o ft-same-label?
                        kind if w @ kind == else w @ dup 4 == swap 5 == or end and
                    end
                    if
                        r ft-join
                        ft-pndn ft-pndn @ 1 - !
                        i ft-pndn @ < if r ft-pnd @ ft-pndn @ FloatWay.[] FloatWay.size memmove end
                    else
                        1 i+!
                    end
                end
            end
        end
    end
end

# Two ops of one label: its number, or its name.
[*, op:LogOp | op:LogOp] -> [* | bool]
word ft-same-label?
    let o:LogOp w:LogOp in
        o.n@ w.n@ != if 0 ret end
        o.a@ w.a@ == if 1 ret end
        o.n@ and-if o.a@ w.a@ o.n@ memeq end
    end
end

[* | way:FloatWay] -> [*]
word ft-join
    let r:FloatWay in
        ft-live @ not if
            ft-live 1 ! ft-sp 0 ! ft-fr r.frame@ !
            32 for i in 31 i - r.cells@[] ft-push end
            ret
        end
        # (the cells further down are known no more)
        ft-sp @ 32 - 0 max for i in ft-st @ i 8 * + 0 ! end
        ft-sp @ 32 min for i in
            ft-st @ ft-sp @ 1 - i - 8 * +
            let c in c @ i r.cells@[] != if c c @ i r.cells@[] ft-both ! end end
        end
    end
end

# The way joined without its cells on top.
[*, way:FloatWay | cells:int] -> [*]
word ft-join-under
    let r:FloatWay cells in
        32 cells - for i in i i cells + r.cells@[] r.cells![] end
        cells for i in 31 i - 0 r.cells![] end
        r ft-join
    end
end

# ---- The ops

# Nothing is known of the stack.
[*] -> [*]
word ft-forget ft-sp 0 ! end

# A let name's kind or an `as`.
[* | note:KindNote] -> [*]
word ft-note
    let t:KindNote in
        t.what@ 3 band 3 == if ret end
        t.kind@
        let k in
            t.what@ 3 band 2 == if
                k kd-cells
                let w in
                    w for ft-pop drop end
                    w for i in w 1 == if k else k kd-parts i 8 * + @ end ft-push end
                end
                ret
            end
            ft-fr @ 0 == if ret end
            k kd-cells for i in
                t.cell@ i +
                let c in
                    c ft-fr @ ft-frame FloatFrame.cells@ < if
                        ft-fr @ ft-frame FloatFrame.at@ c 8 * +
                        k kd-cells 1 == if k else k kd-parts i 8 * + @ end FT-GIVEN bor !
                    end
                end
            end
        end
    end
end

sized_global ft-field 224     # (5 sig-size: an element of two cells set)

# The struct's word sw-read read is called in the definition read.
[*] -> [*]
word ft-struct
    lg-mute @ ft-ev @ 2 == or if ret end
    sw-op @ dup SW-GET == swap SW-ELEM-GET == or if sw-f @ sf-kind ft-float? if ft-ev 2 ! end end
end

# A word without a signature: of an :asm word (a global's) it is known how many cells
# it takes and leaves, and those below stay as they are.
[* | entry:Entry] -> [*]
word ft-asm
    let e:Entry in
        e.flags@ 16 band 0 == if ft-forget ret end
        e.name@ e.name_len@ fx-effect-of drop let how net needs in
            how 1 != or-if needs 0 < or-if needs ft-sp @ > or-if needs net + 0 < end end end if ft-forget ret end
            needs for ft-pop drop end
            needs net + for 0 ft-push end
        end
    end
end

# A word that leaves values and a flag, or only the flag (`[*, value | more] || [* | more]`):
# the stack is that of the first, and the branch after it takes the values off where the
# flag is 0.
[* | entry:Entry] -> [* | done:bool]
word ft-two-ways
    let e:Entry in
        e.kind@ if 0 ret end
        e lw-rec Def.effect@ let f:Effect in
            f and-if f.text@ f.text_len@ "||" index_of 0 >= end not if 0 ret end
            e fx-read
            fx-ok @ and-if fx-in @ 0 >= fx-out @ 0 < and fx-outa @ 0 != and end not if 0 ret end
            f.text@ f.text_len@ 2dup "||" index_of let a n at in
                while at n < and-if a at + u8@ '[' != end do 1 at+! end
                at 1 + at! at
                while dup n < and-if dup a + u8@ ']' != end do 1 + end
                let end_ in
                    fx-outa @ fx-outn @ fx-count
                    a at + end_ at - 0 max fx-count
                    let most least in
                        least 1 != most 2 < or if 0 ret end
                        kf-quiet 1 !
                        e most kf-made let s in s ft-call s sig-free end
                        kf-quiet 0 !
                        most least - ft-two!
                    end
                end
            end
        end
        1
    end
end

# The branch after such a word: on the way where the flag is 0 the values are not there.
[* | op:LogOp] -> [*]
word ft-two-branch
    let o in
        ft-pop drop
        ft-sp @ let was in
            was ft-two @ - 0 max ft-sp!
            o ft-way
            was ft-sp!
        end
        0 ft-two!
    end
end

# A word's op.
[* | op:LogOp] -> [*]
word ft-word
    let o:LogOp in
        o.a@ o.n@
        let a n in
            n 5 > and-if a 5 "__wl_" s= end if
                # (a for loop's number)
                a n "__wl_idx" s= if K-INT else a n ft-cell end ft-push ret
            end
            n 1 == if
                a u8@ '@' == if
                    ft-pop
                    let c in c FT-CELL band if c ft-slot @ dup 0 < if drop 0 else 0xffff band end else c kd-pointee end ft-push end
                    ret
                end
                a u8@ '!' == if o ft-null? if ft-pop ft-pop 2drop else ft-store end ret end
                # (a pointer to floats and an offset is one)
                a u8@ dup '+' == swap '-' == or if
                    1 ft-top kd-moves a u8@ '+' == and-if dup 0 == end if drop 0 ft-top kd-moves end
                    let k in k if ft-pop ft-pop 2drop k ft-push ret end end
                end
                # (a number and a number of the program's text is a number)
                a u8@ is? ['+' | '-' | '*' | '/' | '%'] and-if
                    1 ft-top K-INT == 0 ft-top K-INT == or-if o LogOp.size - lg-buf >= and-if o LogOp.size - LogOp.kind@ 1 == end end and
                end if ft-pop ft-pop 2drop K-INT ft-push ret end
            end
            a u8@ '_' == if
                a n "__with_leave" s= if ft-fr @ if
                    ft-left @ 0 == if ft-left ft-fr @ ! end
                    ft-fr dup @ ft-frame FloatFrame.outer@ !
                end ret end
                n 13 > and-if a 13 "__with_enter_" s= end if
                    a 13 + n 13 - kw-number nip nip ft-enter ret
                end
            end
            a u8@ '`' == if 0 ft-push ret end
            a n fx-entry
            let e:Entry in
                e 0 == if
                    # (a struct's word, not made yet)
                    a n sw-read dup if
                        dup SW-GLOBAL == if drop 0 ft-push ret end
                        dup SW-LESS == if drop ft-pop drop ret end
                        dup SW-ROOM == if drop ft-pop drop 0 ft-push ret end
                        dup SW-SIZE >= swap SW-COUNT <= and if 0 ft-push else ft-field kf-field-sig ft-field ft-call end ret
                    end
                    drop
                    ft-forget
                    a n fx-noret? if ft-live 0 ! end
                    ret
                end
                e.flags@ 0x800000000 band if ft-live 0 ! ret end
                # (a const or a global: one cell more, and those below stay)
                e.kind@ is? [1 | 4] if e kc-get 0 max ft-push ret end
                e ft-sig dup 1 == if drop e ft-two-ways not if e ft-asm end else ft-call end
            end
        end
    end
end

# What a cell is that is one or the other kind (0: not known).
[*, a:int | b:int] -> [* | c:int]
word ft-both
    let a b in
        a b == if a ret end
        a 0 <= b 0 <= or or-if a b bor FT-CELL band 0 != end if 0 ret end
        a ft-float? b ft-float? and if K-FLOAT else a b kd-common end
    end
end

# What the `!` stores in a frame's cell is the number 0: none of any kind.
# (`0 NAME!` is the 0, the cell, a swap and it.)
[* | op:LogOp] -> [* | bool]
word ft-null?
    let o:LogOp in
        o LogOp.size 3 * - lg-buf < if 0 ret end
        o LogOp.size - o LogOp.size 3 * - let s:LogOp z:LogOp in
            s.kind@ 3 == and-if s.a@ s.n@ "swap" streq and-if z.kind@ 1 == and-if z.a@ 0 == end end end
        end
    end
end

# `!`: a frame's cell is what is stored in it.
[*] -> [*]
word ft-store
    ft-pop ft-pop
    let v c in
        c FT-CELL band if
            c ft-slot
            let s in
                s @ -1 == if s v FT-CELL band if 0 else v end !
                # (another kind later: it may be either)
                elif s @ FT-GIVEN band 0 == and-if s @ v != end if s s @ v ft-both ! end
            end
        end
    end
end

# A word's inputs taken and its outputs left: a float by its kind, or the
# input of the same name.
[* | sig:Sig] -> [*]
word ft-call
    let s:Sig in
        s.ins@ 32 shr if
            ft-forget
            s.outs@ if s s.ins@ 0xffffffff band kf-cell SigCell.kind@ kc-part-id ft-push end
            ret
        end
        s.ins@ s.outs@
        let nin nout in
            ft-sp @ nout + 1024 > if ft-forget end
            s.open@ if
                kb-begin
                nin for i in
                    s i kf-cell SigCell.kind@ kc-id let p in
                        p kd-ent Kind.open@ if nin 1 - i - ft-top dup FT-CELL band if drop 0 end p i rot kb-given end
                    end
                end
            end
            ft-sp @
            let was in
                nout for i in
                    s nin i + kf-cell
                    let c:SigCell in
                        ft-st @ was i + 8 * +
                        c.like@ 0 < if c.kind@ kc-part-id
                        elif s c.like@ kf-cell SigCell.kind@ kc-part-id dup if else drop nin 1 - c.like@ - ft-top end
                        s.open@ if s c kb-out dup 0 >= if swap end drop end
                        !
                    end
                end
                was nin - 0 max
                let to in
                    ft-st @ to 8 * + ft-st @ was 8 * + nout 8 * memmove
                    ft-sp to nout + !
                end
            end
        end
    end
end

# The code does not go on; the names left on the way out are there again.
[*] -> [*]
word ft-ends ft-live 0 ! ft-left @ if ft-fr ft-left @ ! end end

# One op of the log.
[* | op:LogOp] -> [*]
word ft-op
    let o:LogOp in
        o.kind@ is? [3 | 5 | 9 | 10 | 11 | 15] not if ft-left 0 ! end
        o.kind@ 3 == and-if o.a@ o.n@ "__with_leave" streq not end if ft-left 0 ! end
        ft-two @ if
            o.kind@ 15 == if ret end
            o.kind@ 4 == ft-live @ and if o ft-two-branch ret end
            0 ft-two! ft-forget
        end
        o.kind@ 6 == if
            o ft-clause if ret end
            o 0 ft-meet
            # (a label of the program's own: any way may come to it)
            o.n@ if o.a@ 2 "L_" s= not if ft-forget ft-live 1 ! end end
            ret
        end
        o.kind@ 8 == if o 7 ft-meet ret end
        # (code that is never reached, after a `break` or a `ret`: what it leaves is
        # followed, for a `foreach` in it, but it is no way to anywhere)
        ft-live @ not if
            o.kind@ match
                [3] => o ft-word ft-live 0 !
                [1] => 0 ft-push
                [16] => o.a@ 1 == if K-FLOAT elif o.a@ 0 == if kd-literal else 0 end ft-push
                [2] => 0 ft-push 0 ft-push
                [12] => 0 ft-push
                [4 | 7] => ft-pop drop
                [14] => kd-literal ft-push
                [_] =>
            end
            ret
        end
        o.kind@
        match
            [3] => o ft-word
            [1] => 0 ft-push
            [16] => o.a@ 1 == if K-FLOAT elif o.a@ 0 == if kd-literal else 0 end ft-push
            [2] => 0 ft-push 0 ft-push
            [12] => 0 ft-push
            [4] => ft-pop drop o ft-way
            [5] => o ft-way ft-ends
            [7] => ft-pop drop o ft-way
            [9] => o.a@ 1 == if ft-forget else ft-ends end
            [10] => o ft-way
            [11] =>
            [13] => o ft-way
            [14] => o ft-list
            [15] =>
            [17] => ft-pop drop 0 ft-push
            [_] => ft-forget
        end
    end
end

# The type of the list between two ops: `["a" "b"]`, of texts alone, is an Arr(str).
[*, start:LogOp | end:LogOp] -> [* | k:int]
word ft-list-kind
    let o:LogOp last:LogOp in
        LogOp.size o+!
        o last == if kd-literal ret end
        while o last < do
            o.kind@ 2 == not if kd-literal ret end
            LogOp.size o+!
        end
        "Arr(str)" kd-file @ kd-resolve dup 0 <= if drop kd-literal end
    end
end

# A list's end: the stack is that of its start, and the list.
[* | op:LogOp] -> [*]
word ft-list
    13 ft-last
    let i in
        i 0 < if drop ft-forget ret end
        ft-pnd @ i FloatWay.[] FloatWay.op@ swap ft-list-kind
        ft-live 0 ! ft-pnd @ i FloatWay.[] ft-join ft-push
        ft-pndn i !
    end
end

# The last way an op of that kind left (-1: none).
[* | kind:int] -> [* | i:int]
word ft-last
    ft-pndn @
    let k i in
        while i 0 > do
            -1 i+!
            ft-pnd @ i FloatWay.[] FloatWay.op@ LogOp.kind@ k == if i ret end
        end
        -1
    end
end

# A label of a match: a clause's start (the stack at the match, the value
# taken), or its end, which is left to ft-meet.  The op before is the
# match's own, or the jump at a clause's end.
[* | op:LogOp] -> [* | done:int]
word ft-clause
    let o:LogOp in
        o LogOp.size - LogOp.kind@ dup 10 == swap 5 == and-if o LogOp.size 2 * - LogOp.kind@ 11 == end or not if 0 ret end
        10 ft-last
        let i in
            i 0 < if 0 ret end
            ft-pnd @ i FloatWay.[]
            let r:FloatWay in
                r.op@ LogOp.a@ @ r.op@ LogOp.n@
                let cells nodef in
                    o LogOp.size - LogOp.kind@ 5 == and-if o LogOp.size - LogOp.a@ o.a@ == end
                    let ends in
                        ends if
                            # (no clause may match without a default)
                            nodef if r cells ft-join-under end
                        else
                            ft-live 0 ! r ft-join cells for ft-pop drop end
                            1 ret
                        end
                    end
                end
            end
            ft-pndn @ 1 - i - 0 max
            let m in
                ft-pnd @ i FloatWay.[] dup FloatWay.size + m FloatWay.size * memmove
                ft-pndn ft-pndn @ 1 - !
            end
        end
        0
    end
end

# The ops not gone through yet, up to here.
[*] -> [*]
word ft-follow
    ft-made @ not if ft-start end
    lg-n @
    let last in
        begin
            while ft-nt @ kd-ntn @ < and-if kd-nt @ ft-nt @ KindNote.[] KindNote.pos@ ft-pos @ <= end do
                kd-nt @ ft-nt @ KindNote.[] ft-note
                ft-nt ft-nt @ 1 + !
            end
            ft-pos @ last >= if break end
            lg-buf ft-pos @ + ft-op
            ft-pos ft-pos @ LogOp.size + !
        again
    end
end

# ---- The choice

# The float word of an operator ("" for another word).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word ft-name
    match
        ["+"] => "f+" ["-"] => "f-" ["*"] => "f*" ["/"] => "f/"
        ["=="] => "f==" ["!="] => "f!=" ["<"] => "f<" [">"] => "f>" ["<="] => "f<=" [">="] => "f>="
        [_] => "" 
    end
end

# A macro's text, given for the token.
[*, start:ptr, end:ptr | tok:ptr] -> [*]
word ft-expanded
    ft-exp ft-expn ft-expc Expansion.size 256 ft-grow
    ft-exp @ ft-expn @ Expansion.[]
    let s e t r:Expansion in s r.start! e r.end! t r.tok! end
    ft-expn ft-expn @ 1 + !
end

# A token's key, the same each time its text is read (0: it has none): its
# place in a file, or in the text of a macro whose token has a key.
[* | addr:ptr] -> [* | key:any]
word ft-key
    let a in
        a addr-file if a ret end
        ft-expn @
        let i in
            while i 0 > do
                -1 i+!
                ft-exp @ i Expansion.[]
                let r:Expansion in
                    r.start@ a <= r.end@ a > and if
                        r.tok@ ft-key
                        dup if 0x100000001b3 * a r.start@ - 1 + + 0x7fffffffffffffff band end
                        ret
                    end
                end
            end
        end
        # (one compile-time code put back: where its text came from)
        a addr-place nip
    end
end
wrapping

# The key's slot, or the empty one where it goes.
[* | key:int] -> [* | slot:any]
word ft-find
    dup 0x9E3779B97F4A7C15 * 32 shr
    let k h in
        begin
            h ft-setc @ 1 - band h!
            ft-set @ h 8 * + dup @ dup 0 == swap k == or if ret end drop
            1 h+!
        again
    end
end

[* | key:int] -> [*]
word ft-add
    ft-setn @ 2 * ft-setc @ >= if
        ft-set @ ft-setc @
        let old c in
            ft-setc c 2 * 256 max !
            ft-set ft-setc @ 8 * halloc dup ft-setc @ 8 * 0 fill-bytes !
            c for i in old i 8 * + @ let k in k 1 > if k ft-find k ! end end end
            c if old hfree end
        end
    end
    let k in
        k ft-find
        let s in s @ 0 == if s k ! ft-setn ft-setn @ 1 + ! end end
    end
end

# The float word the operator read stands for (0: the operator itself is
# meant, or another word was read), chosen from the ops logged, or as it was
# the first time.
[* | logged:bool] -> [* | entry:Entry]
word ft-pick
    tok-len @ 2 > if drop 0 ret end
    tok @ u8@
    let c in
        # (! * + - / < = >)
        c 63 > if drop 0 ret end
        0x7000ac0200000000 c shr 1 band 0 == if drop 0 ret end
    end
    tok @ tok-len @ ft-pick-of
end

# As ft-pick, for an operator the token stands for (NAME+!: its +).
[*, logged:bool, op-addr:ptr | op-n:int] -> [* | entry:Entry]
word ft-pick-of
    let logged oa on in
        logged if ft-ev @ 0 == if ft-own end end
        ft-setn @ 0 == if logged if ft-ev @ 1 == else 1 end if 0 ret end end
        oa on ft-name
        let a n in
            n 0 == if 0 ret end
            # (the stdlib's operator and the stdlib's float word)
            oa on find-name dup if lw-rec Def.file@ own-file? end if 0 ret end
            a n find-name dup if dup lw-rec Def.file@ own-file? if drop 0 end end
            let e in
                e 0 == if 0 ret end
                logged if
                    ft-floats? tok @ ft-key ft-choose if e else 0 end
                else
                    tok @ ft-key dup if ft-find @ 0 != end if e else 0 end
                end
            end
        end
    end
end

# The two cells on top are floats here.
[*] -> [* | bool]
word ft-floats?
    ft-ev @ 1 == if 0 ret end
    ft-follow
    ft-live @ and-if 0 ft-top dup FT-CELL band if drop 0 end ft-float? end and-if 1 ft-top dup FT-CELL band if drop 0 end ft-float? end
end

# ---- The type on the stack, for a word run while the code is read

struct KindAsked
    field key int           # the word's token's key
    field kind int
end
global ka-tab           # (KindAsked) what was told the first time a definition was read
global ka-n
global ka-c

# The kind found at the token (-1: nothing was followed): kept for the next time
# the definition is read, or the one kept.
[* | k:int] -> [* | k:int]
word ka-told tok @ ft-key ka-told-of end

# The same for what that key stands for.
[*, k:int | key:int] -> [* | k:int]
word ka-told-of
    let k key in
        k 0 > and-if key end if
            ka-tab ka-n ka-c KindAsked.size sr-room
            ka-tab @ ka-n @ KindAsked.[] let r:KindAsked in key r.key! k r.kind! end
            1 ka-n+!
        elif k -1 == key 0 != and if
            ka-n @ let i in
                while i do
                    -1 i+!
                    ka-tab @ i KindAsked.[] KindAsked.key@ key == if ka-tab @ i KindAsked.[] KindAsked.kind@ k! break end
                end
            end
        end
        k
    end
end

# What is followed is this read's (it is not when a definition is read again).
[*] -> [* | bool]
word ft-here? lg-on @ lg-mute @ 0 == and end

# The kind of all that was put in the let local until here (0: not known).
[* | local:int] -> [* | k:int]
word ft-local
    ft-follow local-wl ft-cell dup if ft-slot @ dup 0 > if 0xffff band else drop 0 end end
end

# The kind of what a let local without one of its own holds, where a field of it
# is named (-1: not known).
[* | local:int] -> [* | k:int]
word ft-local-told
    let i in
        ft-here? if i ft-local else -1 end ka-told
        dup 0 <= if drop -1 ret end
        i locals entry over -2 swap - Local.kind_id!
    end
end

# The local, set by the code just made, is still of the kind it was where a field
# of it was named: the code may be a loop's.
[* | local:int] -> [*]
word let-told-check
    let i in
        -2 i locals entry Local.kind_id@ - dup 0 <= ft-here? not or if drop ret end
        let k in
            i ft-local k == if ret end
            ct-tb-n @ let s in
                "[parser-let-invalid] '" tb-append i locals entry dup Local.name@ swap Local.name_len@ let a n in
                    a n tb-append "' holds a " tb-append k kd-name tb-append " where a field of it is named, and may hold another here: write `let " tb-append
                    a n tb-append ':' tb-byte k kd-name tb-append "`" tb-append
                end
                s tb-take str-text fail-tok
            end
        end
    end
end

# ct-kind-top [* | depth:int] -> [* | name:any]: the type of the cell so far below the top one,
# at the word that is run; nil when it is not known.
[*] -> [*]
word b-kind-top
    "[ct-argument-type] ct-kind-top: the depth must be an integer" 0 cpop-int-as let depth in
        -1
        # (`xs as CtList foreach`: also where nothing is followed)
        depth 0 == and-if kd-as-at @ 0 != tok-count @ kd-as-at @ 1 + == and end if drop kd-as-kind @
        elif ft-here? if
            drop ft-follow
            depth 1024 u< if depth ft-top dup FT-CELL band if drop 0 end else 0 end
        end
        let k in
            k ka-told k!
            k 0 > if 1 k kd-name ct-str cpush else 7 0 cpush end
        end
    end
end

# ct-parser-local-type [* | name:any] -> [* | type:any]: the type of the let local as a `let`
# gives it, or that of what it holds here; nil when it is not known (or no let local).
[*] -> [*]
word b-local-type
    "ct-parser-local-type" cpop-string-for str-text
    tok @ ft-key tok @ tok-len @ let a n key t tn in
        tok a ! tok-len n !
        ct-target @ if -1 else find-local end
        tok t ! tok-len tn !
        dup 0 < if drop 7 0 cpush ret end
        let i in
            i locals entry let l:Local in
                l.kind@ if 1 l.kind@ l.kind_len@ ct-str cpush ret end
            end
            ft-here? if i ft-local else -1 end
            key if key 31 * a n sr-hash + 1 bor ka-told-of end
            dup 0 > if kd-name ct-str 1 swap cpush else drop 7 0 cpush end
        end
    end
end

# The choice kept for the token's key (one the text there before had, an
# eval's, taken back).
[*, floats:bool | key:int] -> [* | bool]
word ft-choose
    let f k in
        k 0 == if 0 ret end
        f if k ft-add 1 ret end
        ft-setn @ if k ft-find let s in s @ if s 1 ! end end end
        0
    end
end
