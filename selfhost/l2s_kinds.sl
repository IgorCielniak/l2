# l2s's kinds: names for what a stack cell holds (int, ptr, flag, float,
# byte, str, WordAddr, any, a struct's name, and those `kind` declares), written in
# effects (name:KIND), in let blocks (let p:Point in) and after a
# value (3 as Fd).  They make no code: the checks read them.
#
# A kind is an id into kd-tab (Kind).  Here are the kinds themselves, what a word
# takes and leaves (its signature) and which kinds fit which; the code is
# followed with them in l2s_follow.sl (while it is read) and l2s_kind_check.sl.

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
global ku-file:File
global ku-n
global ku-from
global ku-to

# Which of the units may be the file's (most have none, and each name of a type asks).
[* | file:File] -> [*]
word kd-units
    let f:File in
        ku-file@ f == ku-n @ ns-nunits @ == and if ret end
        f ku-file! ns-nunits @ ku-n! 0 ku-from! 0 ku-to!
        ns-nunits @ for i in
            ns-units@ i Unit.[] let e:Unit in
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
                ns-units@ ku-from @ k + Unit.[]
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
        ty-last a ! ty-last-n n ! ty-last-f file@ !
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
        ["byte" | "integer" | "Int" | "long" | "i64" | "u64" | "number"] => 2drop "; it is `int`" tb-append ret
        ["boolean" | "Bool"] => 2drop "; it is `bool`" tb-append ret
        ["string" | "String" | "text"] => 2drop "; it is `str`, two cells: the address and the length" tb-append ret
        ["double" | "Float" | "f64"] => 2drop "; it is `float`" tb-append ret
        ["pointer" | "addr"] => 2drop "; it is `ptr`" tb-append ret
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

# `T|0`, or code with its effect, where a type stands that no effect has: how it is
# written, appended.
[*, type:ptr | n:int] -> [* | told:bool]
word kd-tb-zero
    let a n in
        n 6 > and-if a 4 "ptr(" s= a n "->" text-find 0 >= and end if
            ": code says what it takes and leaves in an effect and in a struct's field; write `ptr`" tb-append 1 ret
        end
        n 2 > and-if a n + 2 - 2 "|0" s= end dup if
            ": only an effect says `|0`, that there may be nothing; write `" tb-append a n 2 - tb-append "`" tb-append
        end
    end
end

# "unknown type 'NAME'" with the closest one's name, an error at the token.
[*, addr:ptr | n:int] -> [*]
word kd-unknown
    ct-tb-n @
    let a n s in
        a n "->" text-find 0 >= if
            "[parser-kind-invalid] unknown type '" tb-append a n tb-append "'" tb-append
            a n kd-tb-zero drop s tb-take str-text tok-fail ret
        end
        a n kd-bracket let i in
            i n < if
                a i file@ kd-resolve let base in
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
                                            tn 1 == and-if t u8@ 'a' - 26 u< end or-if t tn file@ kd-resolve 0 >= end not if t tn kd-unknown ret end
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
        a n kd-tb-zero if s tb-take str-text tok-fail ret end
        a n match
            ["string" | "String" | "text"] => "; a text's type is `str`" tb-append
            ["integer" | "Int" | "i64" | "u64" | "long" | "number" | "char" | "byte" | "u8"] => "; a number's type is `int`" tb-append
            ["double" | "Float" | "f64" | "real"] => "; it is called `float`" tb-append
            ["boolean" | "Bool"] => "; it is called `bool`" tb-append
            ["pointer" | "void*" | "addr" | "address"] => "; an address's type is `ptr`" tb-append
            [_] => a n kd-tb-near
        end
        a n std-type-hint
        s tb-take str-text tok-fail
    end
end

# The kind the token names (an error when it is none; 0 then).
[*] -> [* | id:int]
word kd-token
    tok @ tok-len @ file@ kd-resolve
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
            a n "ptr" s= or-if a n file@ kd-resolve dup 0 > if kd-takes else drop 0 end end or-if peek-token drop a n + == end not if ret end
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
                        v str-text file@ kd-resolve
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
        a n file@ kd-resolve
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
    "ct-kind-info" cpop-string-for str-text file@ kd-resolve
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

global kd-nt:KindNote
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
        kd-nt@ kd-ntn @ KindNote.[]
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
    while kd-ntn @ dup if 1 - kd-nt@ swap KindNote.[] KindNote.pos@ lg-n @ > end do kd-ntn kd-ntn @ 1 - ! end
end

# A let name's kind (the text after its ':' in the token): the cells the
# local takes, 1 or 2.
[*, addr:ptr | n:int] -> [* | cells:int]
word kd-local
    kd-init
    let a n in
        n 0 == if 1 ret end
        a n file@ kd-resolve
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

# A word that leaves values and a flag, or only the flag (`[*, value | more] || [* | more]`):
# how many cells with the values (0: it is no such word).  A branch right after it goes the
# first way for 1 and the other one for 0.  Its effect is the one just read (fx-read) then.
[* | entry:Entry] -> [* | most:int]
word fx-two-ways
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
                    let most least in least 1 == most 2 >= and if most else 0 end end
                end
            end
        end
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
        fx-ok @ and-if fx-in @ 0 >= end not if 0 ret end
        # (one that leaves values and a flag, or the flag alone: as with the values)
        fx-out @ 0 < if e fx-two-ways let most in most if e most kf-made else 0 end ret end end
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

global ks-tab:GivenEffect  # by name: GivenEffects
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
            ks-tab@ i 1 - GivenEffect.[]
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
            t r.text! tn r.text_len! file@ r.file! 0 r.codes!
        end ret end drop
        ks-tab ks-n ks-tabc GivenEffect.size sr-room
        ks-tab@ ks-n @ GivenEffect.[] a n ks-bucket
        let r:GivenEffect b in
            a n c-copy r.name! n r.name_len! t r.text! tn r.text_len! b @ r.next!
            file@ r.file! 0 r.codes!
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
            ks-tab@ ks-n @ 1 - GivenEffect.[]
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
            let r:GivenEffect in ef-codes@ r.codes! w r.written! wn r.written_len! end
            a n find-name
            let e:Entry in
                e if
                    e ct-held-entry
                    # (what was known of it goes)
                    e fx-forget
                    e.flags@ 0xc00000000000 bnot band e.flags!
                    e entry-no dup ft-tabc @ < if ft-tab@ swap FloatSig.[] 0 FloatSig.key! else drop end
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

# The word NAME! of the global (0: none).
[* | global:Entry] -> [* | entry:Entry|0]
word global-store
    ct-tb-n @ swap
    dup Entry.name@ swap Entry.name_len@ tb-append "!" tb-append tb-take str-text find-name
end

# What NAME! takes, by its signature, where the global was given a type (gvars.sl's
# `global NAME:TYPE`; 0: none was).
[* | sig:any] -> [* | cell:SigCell|0]
word global-cell
    let s:Sig in
        s 100 < if 0 ret end
        s.ins@ 1 == s.outs@ 0 == and if s 0 kf-cell else 0 end
    end
end

# The signature of a global's NAME@ or NAME-! (1: the global has no type).
[* | less:bool] -> [* | sig:any]
word kf-global
    # (kf-quiet: a text being read, when the checks' table is not made)
    sw-g@ global-store dup if kf-quiet @ if kf-build else kf-of end global-cell end let less from in
        from 0 == if 1 ret end
        5 sig-new let s:Sig in
            less s.ins! less not s.outs!
            less if s 0 kf-cell K-INT "n" kf-put else from s 0 kf-cell SigCell.size copy-bytes end
            s
        end
    end
end

# The signature of a struct's word, by its name (1: it is none, a size, an
# offset or a count, or a word of a global without a type).
[* | entry:Entry] -> [* | sig:Sig]
word kf-field
    dup Entry.name@ swap Entry.name_len@ sw-read
    dup SW-GLOBAL == if drop 0 kf-global ret end
    dup SW-LESS == if drop 1 kf-global ret end
    dup SW-SIZE >= over SW-COUNT <= and over 0 == or swap SW-ROOM == or if 1 else 5 sig-new dup kf-field-sig end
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
    and-if sw-f@ FieldRec.access@ 9 == end
    let s:Sig nin nout two in
        two if nin sw-op @ dup SW-SET == swap SW-ELEM-SET == or if 1 + end nin! end
        nin s.ins! nout two if nout + end s.outs!
        s 0 kf-cell sw-s @ sr-kind "p" kf-put
        sw-op @ SW-ELEM >= if s 1 kf-cell K-INT "i" kf-put end
        sw-f@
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

# The kind of the cell alone, without its flags.
[* | c:int] -> [* | id:int]
word kc-part-id kc-one kc-id end

# A word's address (no quotation of it).
[* | c:int] -> [* | bool]
word kc-word? let c in c KC-WORD band 0 != c kc-id K-PTR == and end end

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
