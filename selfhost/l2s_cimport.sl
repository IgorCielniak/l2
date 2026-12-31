# Of l2s.sl, the compiler, which imports this file in its place: cimport: C headers.

# ---- C headers (cimport) ---------------------------------------------------
#
# cimport "header.h" [as P], the header through the C preprocessor (cc -E,
# run by sh), then read: its functions as C-form externs, its structs and
# unions as cstruct and cunion, the values of its enums and of its own integer
# #defines as consts; the externs and consts of priority -1. The declarations
# are read in place of the line. Strings here are addresses and lengths in a
# scratch area; maps are tables of 32-byte entries (key, key length, value,
# value length), the newest first.

[* | c:int] -> [*]
word cs-byte
    cs-free @ swap u8!
    cs-free cs-free @ 1 + !
end

[*, addr:ptr | n:int] -> [*]
word cs-str
    let a n in
        n for
            a n + r@ - u8@ cs-byte
        end
    end
end

# Signed, in decimal.
[* | n:int] -> [*]
word cs-dec
    dup 0 < if
        '-' cs-byte
        dup 1 63 shl == if
            drop "9223372036854775808" cs-str ret
        end
        0 swap -
    end
    dup 9 > if
        dup 10 / cs-dec
    end
    10 % '0' + cs-byte
end

# The string from start to the scratch's end.
[* | start:ptr] -> [*, addr:ptr | n:int]
word cs-done cs-free @ over - end

[* | c:int] -> [* | bool]
word c-space?
    is? [32 | 9..13]
end

# A letter, digit or _ (ASCII).
[* | c:int] -> [* | bool]
word c-word?
    dup is_alnum? swap '_' == or
end

# A letter or _.
[* | c:int] -> [* | bool]
word c-alpha?
    dup is_alnum? over is_digit? not and swap '_' == or
end

# 0 past the end.
[*, addr:ptr, n:int | i:int] -> [* | byte:int]
word byte-at
    let a n i in
        i n < i 0 >= and if a i + u8@ else 0 end
    end
end

# The first c at i or after (-1: none).
[*, addr:ptr, n:int, i:int | c:int] -> [* | pos:int]
word find-byte
    let a n i c in
        a i + n i - c index_of_byte
        dup 0 >= if i + end
    end
end

# The first pa at i or after (-1: none).
[*, addr:ptr, n:int, i:int, pa:ptr | pn:int] -> [* | pos:int]
word find-str
    let a n i pa pn in
        a n pa pn i index_of_from
    end
end

# addr starts with pa.
[*, addr:ptr, n:int, pa:ptr | pn:int] -> [* | bool]
word starts?
    let a n pa pn in
        n pn >= and-if a pn pa pn s= end
    end
end

# Without white space around it.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-trim
    let a n in
        while n 0 > and-if a u8@ c-space? end do
            1 a+! -1 n+!
        end
        while n 0 > and-if a n + 1 - u8@ c-space? end do
            -1 n+!
        end
        a n
    end
end

# A C identifier (ASCII).
[*, addr:ptr | n:int] -> [* | bool]
word c-ident?
    let a n in
        n 0 == if 0 ret end
        a u8@ c-alpha? not if 0 ret end
        n for
            a n + r@ - u8@ c-word? not if 0 ret end
        end
        1
    end
end

# A map: a table of 32-byte entries and the address of its count.

# Added (found before the older ones).
[*, table:ptr, count-addr:ptr, ka:ptr, kn:int, va:any | vn:any] -> [*]
word map-set
    let tb cnt ka kn va vn in
        tb cnt @ NameTo.[]
        let e:NameTo in
            ka e.name! kn e.name_len! va e.to! vn e.to_len!
        end
        cnt cnt @ 1 + !
    end
end

# The newest of that key (0: none).
[*, table:NameTo, count:ptr, ka:ptr | kn:int] -> [* | entry:NameTo]
word map-get
    let tb cnt ka kn in
        cnt @
        while dup 0 > do
            1 -
            tb over NameTo.[]
            let e:NameTo in
                e.name@ e.name_len@ ka kn s= if
                    drop e ret
                end
            end
        end
        drop 0
    end
end

# The words of a string split at spaces (and tabs), in the table cwords:
# address and length each.
[*, addr:ptr | n:int] -> [* | count:int]
word split-words
    0
    let a n cnt in
        0
        let i in
            while i n < do
                while i n < and-if a i + u8@ is? [32 | 9] end do
                    1 i+!
                end
                i n < if
                    i
                    while i n < and-if a i + u8@ dup 32 != swap 9 != and end do
                        1 i+!
                    end
                    let s0 in
                        cwords cnt Text.[] a s0 + Text.at!
                        cwords cnt Text.[] i s0 - Text.len!
                        1 cnt+!
                    end
                end
            end
        end
        cnt
    end
end

# The k-th word split.
[* | k:int] -> [*, addr:ptr | n:int]
word cword cwords swap Text.[] dup Text.at@ swap Text.len@ end

# Comments taken out, the lines that start
# with # (with dirlines; else every # to the end of its line), lines
# joined at a \ before their end, white space as single spaces.
[*, addr:ptr, n:int | dirlines:int] -> [*, addr:ptr | n:int]
word c-clean
    cs-free @ 1 0
    let a n dl start ls i in
        while i n < do
            a n i byte-at a n i 1 + byte-at
            let c c2 in
                c '/' == c2 '*' == and if
                    a n i 2 + "*/" find-str
                    dup 0 < if drop n else 2 + end i!
                    ' ' cs-byte
                    continue
                end
                c '/' == c2 '/' == and if
                    while i n < and-if a i + u8@ '\n' != end do
                        1 i+!
                    end
                    continue
                end
                c '#' == dl not ls or and if
                    while i n < and-if a i + u8@ '\n' != end do
                        1 i+!
                    end
                    continue
                end
                c '\\' == c2 '\n' == and if
                    ' ' cs-byte
                    2 i+!
                    continue
                end
                c '\n' == if
                    1 ls!
                else
                    c c-space? not if
                        0 ls!
                    end
                end
                c cs-byte
                1 i+!
            end
        end
        start cs-done
        cs-free @ 0
        let b bn out space in
            bn for
                b bn + r@ - u8@
                let c in
                    c c-space? if
                        1 space!
                    else
                        space cs-free @ out > and if
                            ' ' cs-byte
                        end
                        0 space!
                        c cs-byte
                    end
                end
            end
            space if
                ' ' cs-byte
            end
            out cs-done
        end
    end
end

# The typedefs of cleaned header text, in tdefs: `typedef TYPE
# NAME;` (words and stars), `typedef struct ... { ... } NAME;` (struct
# NAME) and `typedef R (*NAME)(...);` (void *).
[*, addr:ptr | n:int] -> [*]
word c-typedefs
    ntdefs 0 !
    let a n in
        a n 0 "typedef " find-str
        let t in
            while t 0 >= do
                a n t ';' find-byte
                t 8 +
                let semi body in
                    semi 0 < if
                        break
                    end
                    # (a struct's body holds ;s: the typedef ends after its })
                    a n body '{' find-byte
                    let brace in
                        brace 0 >= brace semi < and
                        a body + n body - "struct" starts? a body + n body - "union" starts? or and if
                            a n brace 1 + '}' find-byte
                            a n brace 1 + '{' find-byte
                            let close inner in
                                close 0 >= inner 0 < inner close > or and if
                                    a n close ';' find-byte
                                    dup 0 >= if semi! else drop end
                                end
                            end
                        end
                    end
                    a body + semi body -
                    let d dl in
                        while dl 0 > and-if d dl + 1 - u8@ ' ' == end do
                            -1 dl+!
                        end
                        d dl 0 '{' find-byte 0 >=
                        d dl 0 '(' find-byte 0 >=
                        let hb hp in
                            # (typedef enum ... { ... } NAME: an int)
                            d dl "enum" starts? hb and and-if d dl 4 byte-at c-word? not end if
                                d dl c-enum-typedef
                            end
                            d dl "struct" starts? d dl "union" starts? or hb and if
                                d dl 0 '{' find-byte
                                let op in
                                    d dl op 1 + '}' find-byte
                                    let close in
                                        close 0 >= if
                                            d op + 1 + close op - 1 - 0 '{' find-byte 0 >=
                                            d dl close 1 + '{' find-byte 0 >= or not if
                                                close 1 +
                                                while d dl 2 pick byte-at ' ' == do 1 + end
                                                dup
                                                while d dl 2 pick byte-at c-word? do 1 + end
                                                let nm nmend in
                                                    nmend
                                                    while d dl 2 pick byte-at ' ' == do 1 + end
                                                    dl ==
                                                    nmend nm > and
                                                    d dl nm byte-at c-alpha? and if
                                                        tdefs ntdefs d nm + nmend nm - map-get 0 == if
                                                            cs-free @
                                                            "struct " cs-str d nm + nmend nm - cs-str
                                                            cs-done
                                                            let va vn in
                                                                tdefs ntdefs d nm + nmend nm - va vn map-set
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            elif hp hb not and if
                                # typedef R (*NAME)(params);
                                d dl 0 '(' find-byte 1 +
                                while d dl 2 pick byte-at ' ' == do 1 + end
                                d dl 2 pick byte-at '*' == if
                                    1 +
                                    while d dl 2 pick byte-at ' ' == do 1 + end
                                    dup
                                    while d dl 2 pick byte-at c-word? do 1 + end
                                    let q qe in
                                        qe
                                        while d dl 2 pick byte-at ' ' == do 1 + end
                                        let r in
                                            qe q > d dl r byte-at ')' == and if
                                                1 r+!
                                                while d dl r byte-at ' ' == do 1 r+! end
                                                d dl r byte-at '(' == dl r > and
                                                d dl dl 1 - byte-at ')' == and if
                                                    tdefs ntdefs d q + qe q - map-get 0 == if
                                                        tdefs ntdefs d q + qe q - "void *" map-set
                                                    end
                                                end
                                            end
                                        end
                                    end
                                else
                                    drop
                                end
                            elif hb not hp not and if
                                # typedef TYPE NAME; : the last word is the name
                                dl
                                while dup 0 > and-if d over + 1 - u8@ c-word? end do 1 - end
                                let ns in
                                    ns dl < ns 0 > and and-if d ns + u8@ c-alpha? end if
                                        d u8@ c-alpha?
                                        let ok in
                                            ns for
                                                d ns + r@ - u8@
                                                dup c-word? over ' ' == or swap '*' == or not if
                                                    0 ok!
                                                end
                                            end
                                            ns
                                            while dup 0 > and-if d over + 1 - u8@ ' ' == end do 1 - end
                                            dup
                                            while dup 0 > and-if d over + 1 - u8@ '*' == end do 1 - end
                                            let tl stars in
                                                stars for
                                                    d stars + r@ - u8@ '*' == if
                                                        0 ok!
                                                    end
                                                end
                                                ok tl 0 > and if
                                                    tdefs ntdefs d ns + dl ns - d tl c-trim map-set
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                a n t 1 + "typedef " find-str t!
            end
        end
    end
end

# `enum ... { ... } NAME`: NAME an int, in tdefs.
[*, addr:ptr | n:int] -> [*]
word c-enum-typedef
    let d dl in
        dl
        while dup 0 > and-if d over + 1 - u8@ '}' != end do 1 - end
        dup 0 == if drop ret end
        while d dl 2 pick byte-at ' ' == do 1 + end
        dup
        while d dl 2 pick byte-at c-word? do 1 + end
        let nm nmend in
            nmend dl == nmend nm > and d dl nm byte-at c-alpha? and if
                tdefs ntdefs d nm + nmend nm - map-get 0 == if
                    ce-int @ 0 == if "int" c-copy ce-int! end
                    tdefs ntdefs d nm + nmend nm - ce-int @ 3 map-set
                end
            end
        end
    end
end

# Each word tdefs has stands for its type (followed through other
# typedefs), as the C compiler reads it: a `real` parameter is a double, a
# `byte` field one byte.  Kept: a typedef of a struct or union (its cstruct
# has the typedef's name), a function's name before its (, a tag after
# struct, union or enum, and a name declared (before ; [ : or =).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-typedef-words
    cs-free @ 0
    let t m start i in
        while i m < do
            t m i byte-at
            let c in
                c c-alpha? i 0 == or-if t i + 1 - u8@ c-word? not end and if
                    i
                    while dup m < and-if t over + u8@ c-word? end do 1 + end
                    dup
                    while dup m < and-if t over + u8@ ' ' == end do 1 + end
                    let j k in
                        t i + j i - t m k byte-at i t
                        c-typedef-word
                        cs-str
                        j i!
                    end
                    continue
                end
                c cs-byte
                1 i+!
            end
        end
        start cs-done
    end
end

# What c-typedef-words writes for the word wa wn at t + at (next: the
# byte after it and its spaces).
[*, wa:ptr, wn:int, next:int, at:int | t:ptr] -> [*, addr:ptr | n:int]
word c-typedef-word
    let wa wn next at t in
        tdefs ntdefs wa wn map-get 0 == if wa wn ret end
        "(;[:=" next byte-in? if wa wn ret end
        at 7 >= and-if t at + 7 - 7 "struct " s= end
        at 6 >= and-if t at + 6 - 6 "union " s= end or
        at 5 >= and-if t at + 5 - 5 "enum " s= end or
        if wa wn ret end
        wa wn c-resolve not if drop drop wa wn ret end
        let ra rn in
            ce-keep @ if
                rn 5 >= and-if ra 5 "enum " s= end if ra rn ret end
                tdefs ntdefs wa wn map-get NameTo.to@ ce-int @ == if "enum " cs-str wa wn ret end
            end
            rn 7 >= and-if ra 7 "struct " s= end
            rn 6 >= and-if ra 6 "union " s= end or
            if wa wn ret end
            rn 5 >= and-if ra 5 "enum " s= end if "int" ret end
            ra rn
        end
    end
end

# addr' n' 1, or 0 0 0: a __name the header typedefs: its type
# (followed through other typedefs; void * for a built-in like
# __builtin_va_list); another __name is left out (0).
[*, addr:ptr | n:int] -> [*, addr:ptr, n:int | ok:bool]
word c-resolve
    0
    let a n seen in
        while seen 16 < if tdefs ntdefs a n map-get else 0 end dup do
            dup NameTo.to@ a! NameTo.to_len@ n!
            1 seen+!
        end
        drop
        seen 0 == if 0 0 0 ret end
        a n "__" starts? if "void *" 1 ret end
        a n 1
    end
end

# GCC's extensions taken out: `__name((...))`, then
# each `__name` (also in a word) but one the header typedefs, which
# stands for its type.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-strip
    cs-free @ 0
    let a n start i in
        while i n < do
            a n i byte-at '_' == a n i 1 + byte-at '_' == and if
                i 2 +
                while dup n < and-if a over + u8@ c-word? end do 1 + end
                dup
                while dup n < and-if a over + u8@ ' ' == end do 1 + end
                let j k in
                    a n k byte-at '(' == a n k 1 + byte-at '(' == and if
                        a n k 2 + ')' find-byte
                        dup 0 >= and-if a n 2 pick 1 + byte-at ')' == end if
                            2 + i!
                            continue
                        end
                        drop
                    end
                    a i + j i - cs-str
                    j i!
                end
                continue
            end
            a i + u8@ cs-byte
            1 i+!
        end
        start cs-done
    end
    over over c-typedefs
    cs-free @ 0
    let t m start i in
        while i m < do
            t m i byte-at '_' == t m i 1 + byte-at '_' == and if
                i 2 +
                while dup m < and-if t over + u8@ c-word? end do 1 + end
                dup
                while dup m < and-if t over + u8@ ' ' == end do 1 + end
                let j k in
                    t i + j i -
                    let na nn in
                        t m k byte-at '(' == tdefs ntdefs na nn map-get 0 == and if
                            # (a function's name, __asprintf)
                            na nn cs-str
                        else
                            na nn c-resolve if
                                cs-str
                            else
                                drop drop
                            end
                        end
                    end
                    j i!
                end
                continue
            end
            t i + u8@ cs-byte
            1 i+!
        end
        start cs-done
    end
    c-typedef-words
end

# An API macro (as RLAPI: 3 or more uppercase letters,
# digits and _), but FILE, DIR, EOF, NULL and BOOL.
[*, addr:ptr | n:int] -> [* | bool]
word c-api-macro?
    let a n in
        n 3 < if 0 ret end
        a u8@ is? ['A'..'Z'] a u8@ '_' == or not if 0 ret end
        n 1 - for
            a n + r@ - u8@
            let c in
                c is? ['A'..'Z'] c is_digit? or c '_' == or not if 0 ret end
            end
        end
        a n "FILE" s= a n "DIR" s= or a n "EOF" s= or a n "NULL" s= or
        a n "BOOL" s= or not
    end
end

# A declaration's return type: its words but the
# last (and extern, static, inline and API macros), the stars after them;
# int for none.
[*, ntoks:int | stars:int] -> [*, addr:ptr | n:int]
word c-ret-type
    cs-free @
    let nt stars start in
        nt 1 - 0 max
        let cnt in
            cnt for
                cnt r@ - cword
                let w wn in
                    w wn "extern" s= w wn "static" s= or w wn "inline" s= or
                    w wn c-api-macro? or not if
                        cs-free @ start > if ' ' cs-byte end
                        w wn cs-str
                    end
                end
            end
        end
        stars 0 > if
            ' ' cs-byte
            stars for '*' cs-byte end
        end
        start cs-done c-trim
        dup 0 == if
            drop drop "int"
        end
    end
end

# The declarations are written at co-free.

[* | c:int] -> [*]
word co-byte
    co-free @ swap u8!
    co-free co-free @ 1 + !
end

[*, addr:ptr | n:int] -> [*]
word co-str
    let a n in
        n for
            a n + r@ - u8@ co-byte
        end
    end
end

# Signed, in decimal.
[* | n:int] -> [*]
word co-dec
    dup 0 < if
        '-' co-byte
        dup 1 63 shl == if
            drop "9223372036854775808" co-str ret
        end
        0 swap -
    end
    dup 9 > if
        dup 10 / co-dec
    end
    10 % '0' + co-byte
end

# "extern RET NAME(PARAMS[, ...])" for the declarations of
# preprocessed header text: `RET NAME(PARAMS);`, then those with a
# function-pointer parameter (see c-fnptr-externs).
[*, addr:ptr | n:int] -> [*]
word c-externs
    1 ce-keep!
    1 c-clean c-strip
    0 ce-keep!
    0 0
    let t n last p in
        while p n < do
            begin
                t p + u8@ '(' != if break end
                t n p 1 + ')' find-byte
                dup 0 < if
                    drop n p! break
                end
                dup 1 +
                while t n 2 pick byte-at ' ' == do 1 + end
                let q k in
                    t n k byte-at ';' != if break end
                    # (the run of word characters, spaces and stars before it)
                    p
                    while dup last > and-if t over + 1 - u8@ dup c-word? over ' ' == or swap '*' == or end do
                        1 -
                    end
                    while dup p < and-if t over + u8@ c-word? not end do 1 + end
                    let s0 in
                        p s0 - 2 < if break end
                        k 1 + last!
                        t s0 + p s0 - c-trim
                        t p + 1 + q p - 1 - c-trim
                        k p!
                        let pa pn ra rn in
                            ra rn 0 "..." find-str
                            let dots in
                                dots 0 >= if
                                    dots
                                    let cut in
                                        begin
                                            cut 0 > and-if ra cut + 1 - u8@ is? [' ' | ','] end
                                            not if break end
                                            ra cut + 1 - u8@ ',' == if
                                                -1 cut+! break
                                            end
                                            -1 cut+!
                                        again
                                        while cut 0 > and-if ra cut + 1 - u8@ ' ' == end do
                                            -1 cut+!
                                        end
                                        cut rn!
                                    end
                                end
                                pa pn split-words
                                let nt in
                                    nt 2 >= and-if 0 cword "typedef" s= not end if
                                        nt 1 - cword 0
                                        let la ln stars in
                                            while stars ln < and-if la stars + u8@ '*' == end do
                                                1 stars+!
                                            end
                                            la stars + ln stars - c-ident? if
                                                "extern " co-str
                                                nt stars c-ret-type co-str
                                                ' ' co-byte
                                                la stars + ln stars - co-str
                                                '(' co-byte
                                                rn 0 == ra rn "void" s= or if
                                                    "void" co-str
                                                else
                                                    ra rn co-str
                                                end
                                                dots 0 >= if ", ..." co-str end
                                                ")\n" co-str
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                break
            again
            1 p+!
        end
        t n c-fnptr-externs
    end
end

# The declarations with a function-pointer parameter (`void
# qsort(void *, size_t, size_t, int (*)(const void *, const void *))`),
# such a parameter a void *.
[*, addr:ptr | n:int] -> [*]
word c-fnptr-externs
    0 0 0 0
    let t n start paren brace i in
        while i n < do
            t i + u8@
            let ch in
                ch '{' == if
                    1 brace+!
                elif ch '}' == if
                    brace 1 - 0 max brace!
                    brace 0 == if
                        t start + i 1 + start - c-fnptr-decl
                        i 1 + start!
                    end
                elif ch '(' == if
                    1 paren+!
                elif ch ')' == if
                    paren 1 - 0 max paren!
                elif ch ';' == paren 0 == and brace 0 == and if
                    t start + i start - c-fnptr-decl
                    i 1 + start!
                end
            end
            1 i+!
        end
    end
end

# One declaration, for c-fnptr-externs.
[*, addr:ptr | n:int] -> [*]
word c-fnptr-decl
    c-trim
    let d dn in
        d dn 0 '{' find-byte 0 >= d dn 0 '}' find-byte 0 >= or if ret end
        d dn 0 '(' find-byte
        let op in
            op 0 < if ret end
            op 1 +
            while d dn 2 pick byte-at ' ' == do 1 + end
            d dn rot byte-at '*' == if ret end
            0 -1 op
            let depth close q in
                while q dn < do
                    d q + u8@
                    dup '(' == if
                        1 depth+!
                    end
                    ')' == if
                        -1 depth+!
                        depth 0 == if
                            q close! break
                        end
                    end
                    1 q+!
                end
                close 0 < if ret end
                close 1 +
                let r in
                    while r dn < do
                        d r + u8@ c-space? not if ret end
                        1 r+!
                    end
                end
                d op + 1 + close op - 1 -
                let pa pn in
                    pa pn 0 '(' find-byte 0 < if ret end
                    d op split-words
                    let nt in
                        nt 2 < if ret end
                        0 cword "typedef" s= if ret end
                        nt 1 - cword 0
                        let la ln stars in
                            while stars ln < and-if la stars + u8@ '*' == end do
                                1 stars+!
                            end
                            la stars + ln stars - c-ident? not if ret end
                            # (the parameters, split at the commas outside parentheses)
                            nt stars c-ret-type
                            0 0 0 0
                            let rta rtn pd ps np variadic in
                                pn for
                                    pn r@ - 
                                    let j in
                                        pa j + u8@
                                        dup '(' == if 1 pd+! end
                                        dup ')' == if -1 pd+! end
                                        ',' == pd 0 == and if
                                            pa ps + j ps - c-trim cparts np Text.[] dup Text.len.addr rot ! swap Text.at!
                                            1 np+!
                                            j 1 + ps!
                                        end
                                    end
                                end
                                pa ps + pn ps - c-trim cparts np Text.[] dup Text.len.addr rot ! swap Text.at!
                                1 np+!
                                cparts np 1 - Text.[] dup Text.at@ swap Text.len@ "..." s= if
                                    1 variadic! -1 np+!
                                end
                                "extern " co-str rta rtn co-str ' ' co-byte
                                la stars + ln stars - co-str '(' co-byte
                                co-free @
                                np for
                                    np r@ -
                                    let j in
                                        j 0 > if ", " co-str end
                                        cparts j Text.[] dup Text.at@ swap Text.len@
                                        over over 0 '(' find-byte 0 >= if
                                            drop drop "void *"
                                        end
                                        co-str
                                    end
                                end
                                co-free @ == if "void" co-str end
                                variadic if ", ..." co-str end
                                ")\n" co-str
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---- C constant expressions (enums and #defines): literals
# (decimal, 0x, 0b, 0 octal, u/l suffixes, characters), names with known
# values, unary - + ~ !, the binary operators, parentheses and integer
# casts; 64-bit arithmetic.  The tokens are in ctoks (kind 0 number, 1
# name, 2 operator; its value, or its text's address and length).

# value 1, or 0 0.
[*, addr:ptr | n:int] -> [*, value:int | ok:bool]
word c-int-literal
    let a n in
        while n 0 > and-if a n + 1 - u8@ is? ['u' | 'U' | 'l' | 'L'] end do
            -1 n+!
        end
        n 0 == if 0 0 ret end
        10 a n
        let base da dn in
            n 2 >= and-if a u8@ '0' == end
            n 2 >= if a 1 + u8@ else 0 end
            let z c1 in
                z c1 is? ['x' | 'X'] and if
                    16 base! a 2 + da! n 2 - dn!
                elif z c1 is? ['b' | 'B'] and if
                    2 base! a 2 + da! n 2 - dn!
                elif n 1 > a u8@ '0' == and if
                    8 base! a 1 + da! n 1 - dn!
                end
            end
            dn 0 == if 0 0 ret end
            0
            let v in
                dn for
                    da dn + r@ - u8@ digit-value
                    dup base >= if
                        drop 0 0 ret
                    end
                    dup v base fits? not if
                        drop 0 0 ret
                    end
                    v base * + v!
                end
                v 1
            end
        end
    end
end

[*, kind:int, value:int, addr:ptr | n:int] -> [*]
word ctok-push
    ctoks nctoks @ CToken.[]
    let k v a n e:CToken in
        k e.kind! v e.value! a e.at! n e.len!
    end
    nctoks nctoks @ 1 + !
end

# The expression's tokens.
[*, addr:ptr | n:int] -> [* | bool]
word c-tokens
    nctoks 0 !
    0
    let x len i in
        while i len < do
            x len i byte-at
            let ch in
                ch c-space? ch 0 != and if
                    1 i+! continue
                end
                ch is_digit? if
                    i
                    while dup len < and-if x over + u8@ c-word? end do 1 + end
                    let j in
                        x len j byte-at '.' == if 0 ret end
                        x i + j i - c-int-literal not if drop 0 ret end
                        0 swap 0 0 ctok-push
                        j i!
                    end
                    continue
                end
                ch '\'' == if
                    x len i 1 + byte-at '\\' == i 2 + len < and if
                        x len i 2 + byte-at
                        let esc in
                            esc 'x' == if
                                i 3 +
                                while dup len < and-if x over + u8@ digit-value 16 < end do 1 + end
                                let j in
                                    j i 3 + == j len >= or if 0 ret end
                                    x j + u8@ '\'' != if 0 ret end
                                    0
                                    j i 3 + - for
                                        16 * x j + r@ - u8@ digit-value +
                                    end
                                    0xff band
                                    0 swap 0 0 ctok-push
                                    j 1 + i!
                                end
                                continue
                            end
                            -1
                            esc 'n' == if drop 10 end
                            esc 't' == if drop 9 end
                            esc 'r' == if drop 13 end
                            esc '0' == if drop 0 end
                            esc '\\' == if drop 92 end
                            esc '\'' == if drop 39 end
                            esc '"' == if drop 34 end
                            esc 'a' == if drop 7 end
                            esc 'b' == if drop 8 end
                            esc 'f' == if drop 12 end
                            esc 'v' == if drop 11 end
                            let v in
                                v 0 < if 0 ret end
                                i 3 + len >= if 0 ret end
                                x i 3 + + u8@ '\'' != if 0 ret end
                                0 v 0 0 ctok-push
                                4 i+!
                            end
                        end
                        continue
                    end
                    i 2 + len < and-if x i 2 + + u8@ '\'' == x i 1 + + u8@ 0x80 < and end if
                        0 x i 1 + + u8@ 0 0 ctok-push
                        3 i+!
                        continue
                    end
                    0 ret
                end
                ch c-alpha? if
                    i
                    while dup len < and-if x over + u8@ c-word? end do 1 + end
                    let j in
                        1 0 x i + j i - ctok-push
                        j i!
                    end
                    continue
                end
                i 1 + len < if
                    x i + 2
                    let oa on2 in
                        oa 2 "<<" s= oa 2 ">>" s= or oa 2 "<=" s= or oa 2 ">=" s= or
                        oa 2 "==" s= or oa 2 "!=" s= or oa 2 "&&" s= or oa 2 "||" s= or if
                            2 0 oa 2 ctok-push
                            2 i+!
                            continue
                        end
                    end
                end
                "+-*/%&|^~!()<>" 0 ch find-byte 0 >= ch 0 != and if
                    2 0 x i + 1 ctok-push
                    1 i+!
                    continue
                end
                0 ret
            end
        end
        1
    end
end

# A binary operator's (0: none).
[*, addr:ptr | n:int] -> [* | prec:int]
word c-prec
    let a n in
        a n "||" s= if 1 ret end
        a n "&&" s= if 2 ret end
        a n "|" s= if 3 ret end
        a n "^" s= if 4 ret end
        a n "&" s= if 5 ret end
        a n "==" s= a n "!=" s= or if 6 ret end
        a n "<" s= a n ">" s= or a n "<=" s= or a n ">=" s= or if 7 ret end
        a n "<<" s= a n ">>" s= or if 8 ret end
        a n "+" s= a n "-" s= or if 9 ret end
        a n "*" s= a n "/" s= or a n "%" s= or if 10 ret end
        0
    end
end

[* | i:int] -> [* | token:CToken]
word ctok ctoks swap CToken.[] end

# The operator at cpos is this one.
[*, addr:ptr | n:int] -> [* | bool]
word c-op-is?
    let a n in
        cpos @ nctoks @ < and-if
            cpos @ ctok
            let e:CToken in
                e.kind@ 2 == e.at@ e.len@ a n s= and
            end
        end
    end
end

# A word of an integer cast.
[*, addr:ptr | n:int] -> [* | bool]
word c-cast-word?
    let a n in
        a n "int" s= a n "long" s= or a n "short" s= or a n "char" s= or
        a n "unsigned" s= or a n "signed" s= or a n "const" s= or a n "volatile" s= or
        a n "float" s= or a n "double" s= or a n "void" s= or a n "_Bool" s= or
        a n "bool" s= or
        n 2 >= and-if a n + 2 - 2 "_t" s= end or
    end
end

[*] -> [* | value:any]
word c-unary
    cfail @ cpos @ nctoks @ >= or if
        cfail 1 ! 0 ret
    end
    cpos @ ctok
    cpos cpos @ 1 + !
    let e:CToken in
        e.kind@ 0 == if e.value@ ret end
        e.kind@ 1 == if
            cenv ncenv e.at@ e.len@ map-get
            dup 0 == if
                cfail 1 ! ret
            end
            NameTo.to@ ret
        end
        e.at@ e.len@
        let oa on2 in
            oa on2 "-" s= if 0 c-unary - ret end
            oa on2 "+" s= if c-unary ret end
            oa on2 "~" s= if c-unary -1 swap - ret end
            oa on2 "!" s= if c-unary 0 == ret end
            oa on2 "(" s= if
                cpos @
                while dup nctoks @ < and-if dup ctok dup CToken.kind@ 1 == if dup CToken.at@ swap CToken.len@ c-cast-word? else drop 0 end end do
                    1 +
                end
                let close in
                    close cpos @ > close nctoks @ < and if
                        close ctok dup CToken.kind@ 2 == swap dup CToken.at@ swap CToken.len@ ")" s= and if
                            cpos close 1 + !
                            c-unary ret
                        end
                    end
                end
                1 c-binary
                ")" c-op-is? not if
                    cfail 1 ! drop 0 ret
                end
                cpos cpos @ 1 + !
                ret
            end
        end
        cfail 1 !
        0
    end
end

# a>>b, arithmetic.
[*, a:int | b:int] -> [* | r:int]
word c-sar
    let a b in
        a 0 < if
            -1 a - b shr -1 swap -
        else
            a b shr
        end
    end
end

[* | min:int] -> [* | value:any]
word c-binary
    c-unary
    let minp left in
        begin
            cfail @ not cpos @ nctoks @ < and and-if cpos @ ctok CToken.kind@ 2 == end not if break end
            cpos @ ctok dup CToken.at@ swap CToken.len@
            let oa on2 in
                oa on2 c-prec
                let prec in
                    prec 0 == prec minp < or if break end
                    cpos cpos @ 1 + !
                    prec 1 + c-binary
                    cfail @ if drop 0 ret end
                    left
                    let b a in
                        oa on2 "/" s= oa on2 "%" s= or if
                            b 0 == if cfail 1 ! 0 ret end
                            a 1 63 shl == b -1 == and if
                                oa u8@ '/' == if a else 0 end
                            else
                                oa u8@ '/' == if a b / else a b % end
                            end
                            left!
                        elif oa on2 "<<" s= oa on2 ">>" s= or if
                            b 0 < b 63 > or if cfail 1 ! 0 ret end
                            oa u8@ '<' == if a b shl else a b c-sar end
                            left!
                        else
                            # (one of them matches: its value replaces the 0)
                            0
                            oa on2 "+" s= if drop a b + end
                            oa on2 "-" s= if drop a b - end
                            oa on2 "*" s= if drop a b * end
                            oa on2 "&" s= if drop a b band end
                            oa on2 "|" s= if drop a b bor end
                            oa on2 "^" s= if drop a b bor a b band - end
                            oa on2 "==" s= if drop a b == end
                            oa on2 "!=" s= if drop a b != end
                            oa on2 "<" s= if drop a b < end
                            oa on2 ">" s= if drop a b > end
                            oa on2 "<=" s= if drop a b <= end
                            oa on2 ">=" s= if drop a b >= end
                            oa on2 "&&" s= if drop a 0 != b 0 != and end
                            oa on2 "||" s= if drop a 0 != b 0 != or end
                            left!
                        end
                    end
                end
            end
        again
        left
    end
end

# value 1, or 0 0: the expression's value (names from cenv).
[*, addr:ptr | n:int] -> [*, value:any | ok:bool]
word c-eval
    c-tokens not if 0 0 ret end
    cpos 0 ! cfail 0 !
    1 c-binary
    cfail @ not cpos @ nctoks @ == and or-if
        drop 0 0
    end
end
wrapping

# The header's own object-like `#define NAME VALUE`s
# with an integer value: in cenv, their names in order in dnames.
[*, raw-addr:ptr | raw-n:int] -> [*]
word c-define-values
    ndnames 0 !
    cs-free @ 0
    let a n start i in
        # (lines joined at a \ before their end)
        while i n < do
            a n i byte-at '\\' == a n i 1 + byte-at '\r' == and a n i 2 + byte-at '\n' == and if
                ' ' cs-byte 3 i+! continue
            end
            a n i byte-at '\\' == a n i 1 + byte-at '\n' == and if
                ' ' cs-byte 2 i+! continue
            end
            a i + u8@ cs-byte
            1 i+!
        end
        start cs-done
        cs-free @ 0
        let j jn start2 k in
            # (comments taken out)
            while k jn < do
                j jn k byte-at '/' == j jn k 1 + byte-at '*' == and if
                    j jn k 2 + "*/" find-str
                    dup 0 >= if
                        ' ' cs-byte 2 + k! continue
                    end
                    drop
                end
                j k + u8@ cs-byte
                1 k+!
            end
            start2 cs-done
            0
            let t tn p in
                while p tn <= do
                    t tn p '\n' find-byte
                    dup 0 < if drop tn end
                    let eol in
                        t p + eol p - c-define-line
                        eol 1 + p!
                    end
                end
            end
        end
    end
end

# One line, for c-define-values.
[*, addr:ptr | n:int] -> [*]
word c-define-line
    0
    let a n q in
        while a n q byte-at is? [' ' | 9] do 1 q+! end
        a n q byte-at '#' != if ret end
        1 q+!
        while a n q byte-at is? [' ' | 9] do 1 q+! end
        a q + n q - "define" starts? not if ret end
        a n q 6 + byte-at is? [' ' | 9] not if ret end
        6 q+!
        while a n q byte-at is? [' ' | 9] do 1 q+! end
        a n q byte-at c-alpha? not if ret end
        q
        while a n q byte-at c-word? do 1 q+! end
        a over + q rot -
        let na nn in
            a n q byte-at '(' == if ret end
            a q + n q -
            let ra rn in
                ra rn 0 "//" find-str
                dup 0 >= if rn! else drop end
                ra rn c-trim
                let va vn in
                    vn 0 > and-if cenv ncenv na nn map-get 0 == end if
                        va vn c-eval if
                            let v in
                                cenv ncenv na nn v 0 map-set
                                dnames ndnames @ Text.[] dup nn Text.len! na Text.at!
                                ndnames ndnames @ 1 + !
                            end
                        else
                            drop
                        end
                    end
                end
            end
        end
    end
end

# A name cimport may make a const: not _x, not an L2
# keyword or control word.
[*, addr:ptr | n:int] -> [* | bool]
word c-const-name?
    let a n in
        a u8@ '_' == if 0 ret end
        a n ":asm" s= a n ":py" s= or a n "[" s= or a n "]" s= or
        a n "callback" s= or a n "const" s= or a n "end" s= or a n "extern" s= or
        a n "import" s= or a n "priority" s= or a n "ret" s= or a n "word" s= or
        a n "{" s= or
        a n "if" s= or a n "else" s= or a n "for" s= or a n "while" s= or
        a n "elif" s= or
        a n "do" s= or a n "begin" s= or a n "again" s= or a n "break" s= or
        a n "continue" s= or a n "match" s= or
        not
    end
end

# "priority -1 const NAME VALUE", once a name.
[*, addr:ptr, n:int | value:any] -> [*]
word c-put-const
    let a n v in
        a n c-const-name? if
            cemitted ncemitted a n map-get 0 == if
                cemitted ncemitted a n ce-kind @ 0 map-set
                "priority -1 const " co-str a n co-str ' ' co-byte v co-dec '\n' co-byte
            end
        end
    end
end

# The consts: the enums' values
# (in the header and what it includes), then the header's own #defines.
[*, raw-addr:ptr, raw-n:int, header-addr:ptr | header-n:int] -> [*]
word c-consts
    ncenv 0 ! ncemitted 0 !
    let ra rn ha hn in
        ra rn c-define-values
        ha hn 1 c-clean
    end
    0
    let t n i in
        while i 4 + n <= do
            begin
                t i + 4 "enum" s= not if break end
                i 0 > and-if t i + 1 - u8@ c-word? end if break end
                i 4 +
                let k in
                    t n k byte-at ' ' == if 1 k+! end
                    t n k byte-at c-alpha? if
                        while t n k byte-at c-word? do 1 k+! end
                    end
                    t n k byte-at ' ' == if 1 k+! end
                    t n k byte-at '{' != if break end
                    t n i k c-enum-kind
                    k 1 +
                    while t n 2 pick byte-at dup '}' != swap '{' != and over n < and do 1 + end
                    let close in
                        t n close byte-at '}' != if break end
                        close i!
                        t k + 1 + close k - 1 - c-enum-body
                    end
                end
                break
            again
            1 i+!
        end
    end
    0 ce-kind!
    ndnames @ for
        dnames ndnames @ r@ - Text.[] dup Text.at@ swap Text.len@
        let na nn in
            na nn cenv ncenv na nn map-get NameTo.to@ c-put-const
        end
    end
end

# The kind of the enum at `at`, its { at brace: its tag, and its name when
# a typedef names it.
[*, addr:ptr, n:int, at:int | brace:int] -> [*]
word c-enum-kind
    let t n at b in
        t at + 5 + b at - 5 - 0 max c-trim
        while t n b byte-at dup '}' != swap 0 != and do 1 b+! end
        1 b+!
        while t n b byte-at ' ' == do 1 b+! end
        b
        while t n 2 pick byte-at c-word? do 1 + end
        at 8 >= and-if t at + 8 - 8 "typedef " s= end
        let e typed in t b + typed if e b - else 0 end end
        ce-define
    end
end

# An enum's body: its names and values.
[*, addr:ptr | n:int] -> [*]
word c-enum-body
    1 0 0 0
    let a n first known prev p in
        begin
            a n p ',' find-byte
            dup 0 < if drop n end
            let comma in
                a p + comma p - c-trim
                let ia in2 in
                    in2 0 > if
                        ia in2 0 '=' find-byte
                        0
                        let eq value in
                            eq 0 >= if
                                ia eq c-trim
                                ia eq + 1 + in2 eq - 1 - c-eval
                                if value! 1 else drop 0 end known!
                            else
                                ia in2
                                first if
                                    1 known! 0 value!
                                elif known if
                                    prev 1 + value!
                                end
                            end
                            0 first!
                            value prev!
                            let na nn in
                                na nn c-ident? not if
                                    0 known!
                                elif known if
                                    cenv ncenv na nn map-get 0 == if
                                        cenv ncenv na nn value 0 map-set
                                    end
                                    na nn value c-put-const
                                end
                            end
                        end
                    end
                end
                comma n >= if break end
                comma 1 + p!
            end
        again
    end
end

# The cfield type of a C type ("ptr" for another).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-field-type
    let a n in
        a n "char" s= a n "signed char" s= or a n "int8_t" s= or if "i8" ret end
        a n "unsigned char" s= a n "uint8_t" s= or if "u8" ret end
        a n "short" s= a n "short int" s= or a n "int16_t" s= or if "i16" ret end
        a n "unsigned short" s= a n "uint16_t" s= or if "u16" ret end
        a n "int" s= a n "int32_t" s= or if "i32" ret end
        a n "unsigned int" s= a n "unsigned" s= or a n "uint32_t" s= or if "u32" ret end
        a n "long" s= a n "long int" s= or a n "long long" s= or
        a n "ssize_t" s= or a n "int64_t" s= or if "i64" ret end
        a n "unsigned long" s= a n "unsigned long long" s= or a n "size_t" s= or
        a n "uint64_t" s= or if "u64" ret end
        a n "float" s= if "f32" ret end
        a n "double" s= if "f64" ret end
        a n c-field-type-more
    end
end

# The spellings typedefs resolve to (glibc's __uint16_t is an unsigned
# short int), as c-field-type's.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-field-type-more
    let a n in
        a n "short unsigned int" s= a n "unsigned short int" s= or if "u16" ret end
        a n "short signed int" s= a n "signed short" s= or a n "signed short int" s= or if "i16" ret end
        a n "signed" s= a n "signed int" s= or if "i32" ret end
        a n "long unsigned int" s= a n "unsigned long int" s= or
        a n "long long unsigned int" s= or a n "unsigned long long int" s= or
        a n "uintptr_t" s= or if "u64" ret end
        a n "long signed int" s= a n "signed long" s= or a n "signed long int" s= or
        a n "long long int" s= or a n "intptr_t" s= or a n "ptrdiff_t" s= or if "i64" ret end
        a n "_Bool" s= a n "bool" s= or if "u8" ret end
        "ptr"
    end
end

[*, addr:ptr | n:int] -> [* | bool]
word c-field-qualifier?
    let a n in
        a n "const" s= a n "volatile" s= or a n "static" s= or
        a n "register" s= or a n "restrict" s= or a n "_Atomic" s= or
    end
end

# Words from..count-1 split, their qualifiers left
# out, joined by spaces (in the scratch).
[*, from:int | count:int] -> [*, addr:ptr | n:int]
word c-join-type
    cs-free @
    let from cnt start in
        cnt from - 0 max for
            cnt r@ - cword
            let w wn in
                w wn c-field-qualifier? not if
                    cs-free @ start > if ' ' cs-byte end
                    w wn cs-str
                end
            end
        end
        start cs-done
    end
end

# name-addr name-len 1, or 0 0 0: `( * name )` in a declaration
# (a function pointer).
[*, addr:ptr | n:int] -> [*, name-addr:ptr, name-len:int | ok:bool]
word c-fnptr-name
    0
    let d n p in
        begin
            d n p '(' find-byte
            dup 0 < if drop 0 0 0 ret end
            dup 1 + p!
            1 +
            d n 2 pick byte-at ' ' == if 1 + end
            d n 2 pick byte-at '*' != if drop continue end
            1 +
            d n 2 pick byte-at ' ' == if 1 + end
            d n 2 pick byte-at c-alpha? not if drop continue end
            dup
            while d n 2 pick byte-at c-word? do 1 + end
            let ns ne in
                ne
                d n 2 pick byte-at ' ' == if 1 + end
                d n rot byte-at ')' == if
                    d ns + ne ns - 1 ret
                end
            end
        again
    end
end

# Where a trailing run of [N] groups starts (-1: none).
[*, addr:ptr | n:int] -> [* | pos:int]
word c-array-suffix
    0
    let d n f in
        begin
            d n f '[' find-byte
            ?ret
            dup 1 + f!
            dup 1 0
            let first p ok groups in
                while p n < do
                    d p + u8@ '[' != if 0 ok! break end
                    p 1 +
                    while dup n < and-if d over + u8@ dup '[' != swap ']' != and end do 1 + end
                    dup n >= if drop 0 ok! break end
                    d over + u8@ ']' != if drop 0 ok! break end
                    1 groups+!
                    1 + p!
                    d n p byte-at ' ' == if 1 p+! end
                end
                ok groups 0 > and if first ret end
            end
        again
    end
end

# The declarations of a declaration with commas (int x, *y),
# one each, in cdecls (Text).
[*, addr:ptr | n:int] -> [* | count:int]
word c-split-declarators
    let d n in
        d n 0 ',' find-byte 0 < d n 0 '(' find-byte 0 >= or if
            cdecls d Text.at! cdecls n Text.len! 1 ret
        end
        # (the parts, trimmed)
        0 0
        let np p in
            begin
                d n p ',' find-byte
                dup 0 < if drop n end
                let comma in
                    d p + comma p - c-trim
                    cparts np Text.[] dup Text.len.addr rot ! swap Text.at!
                    1 np+!
                    comma n >= if break end
                    comma 1 + p!
                end
            again
            cparts Text.at@ cparts Text.len@
            let fa fn in
                fa fn split-words
                dup 2 < if
                    drop cdecls d Text.at! cdecls n Text.len! 1 ret
                end
                0 swap 1 - c-join-words
                let ba bn in
                    cdecls fa Text.at! cdecls fn Text.len!
                    1
                    np 1 - for
                        np r@ -
                        cparts swap Text.[] dup Text.at@ swap Text.len@
                        let pa pn in
                            pn 0 > if
                                cs-free @
                                ba bn cs-str ' ' cs-byte pa pn cs-str
                                cs-done
                                let ca cn in
                                    dup cdecls swap Text.[] dup ca Text.at! cn Text.len!
                                    1 +
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# Words from..count-1 split, joined by spaces.
[*, from:int | count:int] -> [*, addr:ptr | n:int]
word c-join-words
    cs-free @
    let from cnt start in
        cnt from - 0 max for
            cnt r@ - cword
            cs-free @ start > if ' ' cs-byte end
            cs-str
        end
        start cs-done
    end
end

[*] -> [* | p:ptr:rax]
inline :asm csl-tab { lea rax, [rel l2s_vars + 0x4540] } ;      # the header's structs' sizes and alignments (map-set entries:
         # the name, the size, the alignment)
[*] -> [* | p:ptr:rax]
inline :asm csl-n { lea rax, [rel l2s_vars + 0x4550] } ;
[*] -> [* | p:ptr:rax]
inline :asm csl-off { lea rax, [rel l2s_vars + 0x4560] } ;      # the fields written so far, laid out as gcc does: the offset
         # after them (a union's size),
[*] -> [* | p:ptr:rax]
inline :asm csl-al { lea rax, [rel l2s_vars + 0x4570] } ;      # their alignment, the one of the fields written,
[*] -> [* | p:ptr:rax]
inline :asm csl-wal { lea rax, [rel l2s_vars + 0x4578] } ;
[*] -> [* | p:ptr:rax]
inline :asm csl-bit { lea rax, [rel l2s_vars + 0x4580] } ;      # a run of bit-fields being placed (its bit position; -1: none)
[*] -> [* | p:ptr:rax]
inline :asm csl-union { lea rax, [rel l2s_vars + 0x4588] } ;      # and whether they are a union's

# Of a field type c-field-decl writes (a struct's: the name after
# "struct ").
[*, addr:ptr | n:int] -> [*, size:int | align:int]
word csl-size-align
    let a n in
        n 7 > and-if a 7 "struct " s= end if
            csl-tab @ csl-n a 7 + n 7 - map-get
            dup if dup NameTo.to@ swap NameTo.to_len@ else drop 8 8 end
            ret
        end
        a n "i8" s= a n "u8" s= or if 1 1 ret end
        a n "i16" s= a n "u16" s= or if 2 2 ret end
        a n "i32" s= a n "u32" s= or a n "f32" s= or if 4 4 ret end
        8 8
    end
end

# A field written: the layout after it.
[*, type-addr:ptr, type-n:int | count:int] -> [*]
word csl-field
    let count in
        csl-size-align count csl-raw-field
    end
end

# A field of that size and alignment written: the layout after it.
[*, size:int, align:int | count:int] -> [*]
word csl-raw-field
    let size al count in
        al csl-al @ > if csl-al al ! end
        al csl-wal @ > if csl-wal al ! end
        csl-union @ if
            size count * csl-off @ > if csl-off size count * ! end
        else
            csl-off @ al + 1 - al / al * size count * + csl-off swap !
        end
    end
end

# A run of bit-fields ended: the bytes it took (from the end of the field
# before it, so that the next field is where gcc puts it) written as bytes.
[*] -> [*]
word csl-close-bits
    csl-bit @ 0 < if ret end
    csl-bit @ 7 + 8 / csl-off @ -
    let k in
        k 0 > if
            " cfield _bits" co-str cbits-no @ co-dec " u8" co-str
            cbits-no cbits-no @ 1 + !
            k 1 > if ' ' co-byte k co-dec end
            "u8" k csl-field
        end
    end
    csl-bit -1 !
end

# A bit-field of the type (size bytes) placed: a union's at 0, a cfield
# of its type; a struct's in the unit of its type it starts in when it
# fits there, else the next one (a zero-width one ends that unit), and a
# named one aligns the struct as its type, as gcc lays them out.
[*, type-addr:ptr, type-n:int, size:int, width:int | named:bool] -> [*]
word csl-bit-field
    let ta tn size width named in
        csl-union @ if
            width 0 != named and if
                " cfield _bits" co-str cbits-no @ co-dec ' ' co-byte ta tn co-str
                cbits-no cbits-no @ 1 + !
                ta tn 1 csl-field
            end
            ret
        end
        csl-bit @ 0 < if csl-bit csl-off @ 8 * ! end
        size 8 *
        let unit in
            width 0 == if
                csl-bit @ unit + 1 - unit / unit * csl-bit swap !
                ret
            end
            csl-bit @ unit / csl-bit @ width + 1 - unit / != if
                csl-bit @ unit + 1 - unit / unit * csl-bit swap !
            end
            csl-bit csl-bit @ width + !
            named size csl-al @ > and if csl-al size ! end
        end
    end
end

# A struct's or union's fields as " cfield NAME TYPE" text (at
# co-free), laid out as gcc lays them out (a run of bit-fields as the
# bytes it takes), and its size and alignment.
[*, addr:ptr, n:int | union:bool] -> [*, size:int | align:any]
word c-struct-fields
    csl-union swap ! csl-off 0 ! csl-al 1 ! csl-wal 1 ! csl-bit -1 !
    cbits-no 0 !
    co-free @ 0
    let b n mark p in
        begin
            b n p ';' find-byte
            dup 0 < if drop n end
            let semi in
                b p + semi p - c-trim
                c-split-declarators
                # (cdecls is overwritten by nested calls: copied first)
                let nd in
                    nd for
                        cdecls nd r@ - Text.[] dup Text.at@ swap Text.len@
                        cdecls2 nd r@ - Text.[] dup Text.len.addr rot ! swap Text.at!
                    end
                    nd for
                        cdecls2 nd r@ - Text.[] dup Text.at@ swap Text.len@
                        let d dn in
                            dn 0 > if
                                d dn c-field-decl
                            end
                        end
                    end
                end
                semi n >= if break end
                semi 1 + p!
            end
        again
        csl-close-bits
        # (the bit-fields' alignment where their bytes did not give it: a
        # field of none at the end)
        csl-al @ csl-wal @ > co-free @ mark > and if
            csl-al @ 2 == if "u16" elif csl-al @ 4 == if "u32" else "u64" end
            let ta tn in
                " cfield _bits" co-str cbits-no @ co-dec ' ' co-byte ta tn co-str " 0" co-str
                cbits-no cbits-no @ 1 + !
                ta tn 0 csl-field
            end
        end
        csl-off @ csl-al @ + 1 - csl-al @ / csl-al @ * csl-al @
    end
end

# One field's declaration, for c-struct-fields: bit-fields (see
# csl-bit-field), function pointers (ptr), arrays (a count; none for [] and
# [0]), pointers, nested structs and scalars.
[*, addr:ptr | n:int] -> [*]
word c-field-decl
    let d dn in
        d dn c-fnptr-name if
            csl-close-bits
            " cfield " co-str co-str " ptr" co-str
            "ptr" 1 csl-field
            ret
        end
        drop drop
        d dn 0 ':' find-byte
        let colon in
            colon 0 >= if
                d colon + 1 + dn colon - 1 - c-trim
                let wa wn in
                    wn 0 == if ret end
                    0
                    wn for
                        wa wn + r@ - u8@
                        dup is_digit? not if
                            drop drop ret
                        end
                        '0' - swap 10 * +
                    end
                end
                d colon split-words
                let width nt in
                    nt 1 > and-if nt 1 - cword c-ident? end
                    let named in
                        nt named if 1 - end
                        0 swap c-join-type c-field-type
                        over over "ptr" s= if drop drop "u32" end
                        let la ln in
                            4
                            la ln "i8" s= la ln "u8" s= or if drop 1 end
                            la ln "i16" s= la ln "u16" s= or if drop 2 end
                            la ln "i64" s= la ln "u64" s= or if drop 8 end
                            let size in
                                size 4 == la ln "i32" s= not and la ln "u32" s= not and if
                                    "u32" ln! la!
                                end
                                la ln size width named csl-bit-field
                                ret
                            end
                        end
                    end
                end
            end
        end
        1 d dn
        let cnt da dl in
            da dl c-array-suffix
            let arr in
                arr 0 >= if
                    da arr + dl arr -
                    da arr c-trim dl! da!
                    0 ncenv @
                    let xa xn p saved in
                        ncenv 0 !
                        begin
                            xa xn p '[' find-byte
                            dup 0 < if drop break end
                            xa xn 2 pick ']' find-byte
                            let op close in
                                # (`[]`, a flexible array member, and `[0]`:
                                # no elements, the type's alignment)
                                xa op + 1 + close op - 1 - c-trim
                                dup 0 == if
                                    drop drop 0 1
                                else
                                    c-eval
                                end
                                swap dup 0 < rot not or if
                                    drop ncenv saved ! ret
                                end
                                cnt * cnt!
                                op 1 + p!
                            end
                        again
                        ncenv saved !
                    end
                end
            end
            da dl split-words
            let nt in
                nt 2 < if ret end
                nt 1 - cword
                while dup 0 > and-if over u8@ '*' == end do 1 - swap 1 + swap end
                let fa fn in
                    fa fn c-ident? not if ret end
                    da dl 0 '*' find-byte 0 >= if
                        csl-close-bits
                        " cfield " co-str fa fn co-str " ptr" co-str
                        cnt 1 != if ' ' co-byte cnt co-dec end
                        "ptr" cnt csl-field
                        ret
                    end
                    0 nt 1 - c-join-type
                    # (its first word, but qualifiers)
                    0 0
                    let ta tn in
                        nt 1 - for
                            nt 1 - r@ - cword
                            let w wn in
                                ta 0 == w wn c-field-qualifier? not and if
                                    w ta! wn tn!
                                end
                            end
                        end
                        ta tn
                    end
                    let ca cn ta tn in
                        cknown ncknown ca cn map-get
                        dup 0 != if
                            csl-close-bits
                            dup NameTo.to@ swap NameTo.to_len@
                            let sa sn in
                                " cfield " co-str fa fn co-str " struct " co-str sa sn co-str
                                cnt 1 != if ' ' co-byte cnt co-dec end
                                csl-tab @ csl-n sa sn map-get
                                dup if dup NameTo.to@ swap NameTo.to_len@ else drop 8 8 end
                                let size al in
                                    size al cnt csl-raw-field
                                end
                            end
                            ret
                        end
                        drop
                        ta tn "struct" s= ta tn "union" s= or if ret end
                        csl-close-bits
                        " cfield " co-str fa fn co-str ' ' co-byte
                        ca cn c-field-type
                        let la ln in
                            la ln co-str
                            cnt 1 != if ' ' co-byte cnt co-dec end
                            la ln cnt csl-field
                        end
                    end
                end
            end
        end
    end
end

# Cstruct and cunion definitions for the header's structs and
# unions with a body and a name (its typedef's, else its tag).
[*, addr:ptr | n:int] -> [*]
word c-structs
    0 c-clean
    # (a field of a type the header typedefs: that type)
    over over c-typedefs c-typedef-words
    ncknown 0 !
    csl-tab @ 0 == if "csl-tab" grow-table csl-tab swap ! end
    csl-n 0 !
    0
    let t n i in
        while i 5 + n <= do
            begin
                i 6 + n <= and-if t i + 6 "struct" s= end
                dup not and-if t i + 5 "union" s= end
                let st un in
                    st un or not if break end
                    i st if 6 else 5 end +
                    while t n 2 pick byte-at ' ' == do 1 + end
                    dup
                    while t n 2 pick byte-at c-word? do 1 + end
                    let ts te in
                        te
                        while t n 2 pick byte-at ' ' == do 1 + end
                        let k in
                            t n k byte-at '{' != if break end
                            t n k 1 + '}' find-byte
                            let close in
                                close 0 < if break end
                                close 1 +
                                while t n 2 pick byte-at ' ' == do 1 + end
                                dup
                                while t n 2 pick byte-at c-word? do 1 + end
                                let als ale in
                                    ale
                                    while t n 2 pick byte-at ' ' == do 1 + end
                                    let m in
                                        t n m byte-at ';' != if break end
                                        m i!
                                        ale als > if t als + ale als - else t ts + te ts - end
                                        let na nn in
                                            nn 0 == if break end
                                            na u8@ '_' == if break end
                                            co-free @
                                            st if "cstruct " else "cunion " end co-str na nn co-str
                                            co-free @
                                            t k + 1 + close k - 1 - un c-struct-fields
                                            let mark fmark lsize lal in
                                                co-free @ fmark == if
                                                    co-free mark !
                                                else
                                                    " end\n" co-str
                                                    te ts > if
                                                        cs-free @
                                                        st if "struct " else "union " end cs-str
                                                        t ts + te ts - cs-str
                                                        cs-done
                                                        let ka kn in
                                                            cknown ncknown ka kn na nn map-set
                                                        end
                                                    end
                                                    cknown ncknown na nn na nn map-set
                                                    csl-tab @ csl-n na nn lsize lal map-set
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                break
            again
            1 i+!
        end
    end
end

# The command (a C string in the scratch) run by /bin/sh -c: its output
# (in the scratch) and exit status (-1: it could not be run).
[* | cmd:ptr] -> [*, addr:ptr, n:int | status:int]
word sh-out
    cs-free @ "sh" cs-str 0 cs-byte
    cs-free @ "-c" cs-str 0 cs-byte
    cs-free @ "/bin/sh" cs-str 0 cs-byte
    cs-free @ 7 + -8 band cs-free swap !
    cs-free @
    let cmd sh0 c0 path args:ShellArgs in
        sh0 args.sh!
        c0 args.flag!
        cmd args.command!
        0 args.none!
        cs-free args ShellArgs.size + !
        cs-free @ syscall.pipe 0 < if 0 0 -1 ret end
        cs-free @ @ dup 0xffffffff band swap 32 shr
        cs-free cs-free @ 8 + !
        let rfd wfd in
            syscall.fork
            dup 0 == if
                drop
                wfd 1 syscall.dup2 drop
                rfd syscall.close drop
                wfd syscall.close drop
                path args envp syscall.execve drop
                127 syscall.exit
            end
            let pid in
                wfd syscall.close drop
                pid 0 < if
                    rfd syscall.close drop
                    0 0 -1 ret
                end
                cs-free @
                let start in
                    begin
                        rfd cs-free @ 1048576 syscall.read
                        dup 0 <= if drop break end
                        cs-free @ + cs-free swap !
                    again
                    rfd syscall.close drop
                    cs-free @ 8 + -8 band
                    dup 0 !
                    pid swap 0 0 syscall.wait4 drop
                    start cs-done
                    cs-free @ 8 + -8 band @ 0xffffffff band
                    dup 0x7f band if drop -1 else 8 shr 255 band end
                end
            end
        end
    end
end

# --version: the commit an install wrote beside l2s (its directory may be
# in some other repository), else that of the tree l2s's executable is in
# (git's; -dirty with changes to tracked files).
[*] -> [*]
word print-version
    cs-free @ 0 == if cs-free cs-base ! end
    l2s-exe pool-free @ 4096 syscall.readlink
    # (not a link: the path itself)
    dup 0 <= if drop l2s-exe pool-free @ over strlen dup >r copy-bytes r> end
    pool-free @ swap dir-of
    let da dn in
        cs-free @ "cat '" cs-str da dn cs-str "/COMMIT' 2>/dev/null" cs-str 0 cs-byte
        sh-out
        let ca cn st in
            while cn 0 > and-if ca cn + 1 - u8@ c-space? end do -1 cn+! end
            st 0 == cn 0 > and
            let written in
                written not if
                    cs-free @ "git -C '" cs-str da dn cs-str "' rev-parse --short=12 HEAD 2>/dev/null" cs-str 0 cs-byte
                    sh-out drop cn! ca!
                    while cn 0 > and-if ca cn + 1 - u8@ c-space? end do -1 cn+! end
                end
                ct-tb-n @
                let s in
                    "l2 " tb-append
                    cn if ca cn else "unknown" end tb-append
                    written not cn 0 > and if
                        cs-free @ "git -C '" cs-str da dn cs-str
                        "' status --porcelain --untracked-files=no 2>/dev/null" cs-str 0 cs-byte
                        sh-out
                        let oa on st2 in
                            st2 0 == on 0 > and if "-dirty" tb-append end
                        end
                    end
                    " (l2s)\n" tb-append
                    1 ct-tb s + ct-tb-n @ s - write-all
                    ct-tb-n s !
                end
            end
        end
    end
end

# The header through the C
# preprocessor (cc -E, by sh -c); the raw text when that fails or gives
# nothing.
[*, path-addr:ptr, path-len:int, raw-addr:ptr | raw-n:int] -> [*, addr:ptr | n:int]
word c-preprocess
    # (for the build cache: the headers it includes, from cc's make rule)
    bc-on @ if
        ct-tb-n @
        let s in "/tmp/l2s-deps-" tb-append syscall.getpid tb-dec s tb-cstr end
        # (where cc is found, and where it looks)
        "PATH" bc-note-env "CPATH" bc-note-env "C_INCLUDE_PATH" bc-note-env
    else 0 end
    let pa pn ra rn dp in
        # (the command, then sh's arguments, in the scratch)
        cs-free @
        "cc -E -P '-D__attribute__(x)=' -D__extension__= -D__restrict= '-D__asm__(x)=' " cs-str
        dp if "-MD -MF '" cs-str dp dup strlen cs-str "' " cs-str end
        "'" cs-str
        pa pn cs-str "' 2>/dev/null" cs-str 0 cs-byte
        cs-free @ "sh" cs-str 0 cs-byte
        cs-free @ "-c" cs-str 0 cs-byte
        cs-free @ "/bin/sh" cs-str 0 cs-byte
        cs-free @ 7 + -8 band cs-free swap !
        cs-free @
        let cmd sh0 c0 path args:ShellArgs in
            sh0 args.sh!
            c0 args.flag!
            cmd args.command!
            0 args.none!
            cs-free args ShellArgs.size + !
            # pipe, fork; the child's output into the pipe
            cs-free @ syscall.pipe 0 < if ra rn ret end
            cs-free @ @ dup 0xffffffff band swap 32 shr
            cs-free cs-free @ 8 + !
            let rfd wfd in
                syscall.fork
                dup 0 == if
                    drop
                    wfd 1 syscall.dup2 drop
                    rfd syscall.close drop
                    wfd syscall.close drop
                    path args envp syscall.execve drop
                    127 syscall.exit
                end
                let pid in
                    wfd syscall.close drop
                    pid 0 < if
                        rfd syscall.close drop
                        ra rn ret
                    end
                    cs-free @
                    let start in
                        begin
                            rfd cs-free @ 1048576 syscall.read
                            dup 0 <= if drop break end
                            cs-free @ + cs-free swap !
                        again
                        rfd syscall.close drop
                        cs-free @ 8 + -8 band
                        dup 0 !
                        pid swap 0 0 syscall.wait4 drop
                        dp if dp bc-note-deps dp syscall.unlink drop end
                        cs-free @ 8 + -8 band @ 0xffffffff band
                        start cs-done
                        let status oa on in
                            1
                            on for
                                oa on + r@ - u8@ c-space? and
                            end
                            status 0 != or if
                                ra rn
                            else
                                oa on
                            end
                        end
                    end
                end
            end
        end
    end
end

# The file to import or cimport (the token): path-addr path-len fd (fd
# < 0 when it cannot be opened); looked for next to the importing file,
# then as the path says, in stdlib/, in the -I directories, and next to
# l2s and in its stdlib/; never the importing file itself: an import of
# io.sl in a file io.sl means a library's, further along, so the working
# directory and the one of l2s, where another project's file of that name
# may be (build.sl), come last for it; and never a program where the stdlib
# has a file of that name (see not-program).
[*] -> [*, path-addr:ptr, path-len:int | fd:int]
word find-import
    # (in source a program.parsed handler added: next to the input)
    file @ dup pg-added if drop input-file end
    dup File.path@ swap dup File.path@ swap File.path_len@ dir-length open-at
    dup 0 >= let found in not-self dup 0 < found and end
    let self in
        dup 0 >= if not-program if dup shadow-check end end
        dup 0 < self not and if
            drop drop drop "" open-at not-self not-program drop
        end
        dup 0 < if
            drop drop drop "stdlib/" open-at not-self
        end
        nincs @ 2 - for i in
            dup 0 < if
                drop drop drop
                i 2 + incs entry dup Text.at@ swap Text.len@ open-at not-self
            end
        end
        dup 0 < self not and if
            drop drop drop 0 incs entry dup Text.at@ swap Text.len@ open-at not-self not-program drop
        end
        dup 0 < if
            drop drop drop 1 incs entry dup Text.at@ swap Text.len@ open-at not-self
        end
        dup 0 < self and if
            drop drop drop "" open-at not-self not-program drop
        end
        dup 0 < self and if
            drop drop drop 0 incs entry dup Text.at@ swap Text.len@ open-at not-self not-program drop
        end
    end
end

# The file opened for the import (the token); but when it is a program (it
# defines main) and l2s's stdlib has another file of that name, that one,
# and kept 0: in a project with a build script, `import build.sl` is the
# stdlib's in every file, as it is in the script itself.  `./build.sl`
# names the script; an embed takes the file it finds.
[*, path-addr:ptr, path-len:int | fd:int] -> [*, path-addr:ptr, path-len:int, fd:int | kept:bool]
word not-program
    dup 0 < tok-at-path? or dsp @ dsp-len @ "embed" s= or if 1 ret end
    dup statbuf syscall.fstat drop
    statbuf Stat.dev@ statbuf Stat.ino@ 1 incs entry text-of open-at
    let dev ino la ln lfd in
        lfd 0 < if 1 ret end
        lfd statbuf syscall.fstat drop
        statbuf Stat.dev@ dev == statbuf Stat.ino@ ino == and or-if dup defines-main? not end if
            lfd syscall.close drop
            1 ret
        end
        syscall.close drop 2drop
        la ln lfd 0
    end
end

# The import's path (the token) says where the file is: /..., ./... or
# ../....
[*] -> [* | bool]
word tok-at-path?
    tok @ u8@ '/' == if 1 ret end
    tok-len @ 2 >= if tok @ 2 "./" s= if 1 ret end end
    tok-len @ 3 >= if tok @ 3 "../" s= if 1 ret end end
    0
end

# The file's text has a `word main` (in no comment or string).
[* | fd:int] -> [* | bool]
word defines-main?
    dup statbuf syscall.fstat drop
    statbuf Stat.size@
    let fd n in
        n 0 <= if 0 ret end
        0 n 1 2 fd 0 syscall.mmap
        let a in
            a -4096 u> if 0 ret end
            a n text-defines-main? a n syscall.munmap drop
        end
    end
end

[*, addr:ptr | n:int] -> [* | bool]
word text-defines-main?
    0 0
    let a n i after in
        while i n < do
            a i + u8@
            let c in
                c 32 <= if
                    1 i+!
                elif c '#' == if
                    while i n < and-if a i + u8@ '\n' != end do 1 i+! end
                elif c '"' == if
                    1 i+!
                    while i n < and-if a i + u8@ '"' != end do
                        a i + u8@ '\\' == if 2 else 1 end i+!
                    end
                    1 i+! 0 after!
                elif c '\'' == if
                    # (a character: '"' or '#' begins nothing)
                    i 1 + n < and-if a i + 1 + u8@ '\\' == end if 4 else 3 end i+! 0 after!
                else
                    i
                    while i n < and-if a i + u8@ 32 > end do 1 i+! end
                    let from in
                        after if a from + i from - "main" s= if 1 ret end end
                        a from + i from - "word" s= after!
                    end
                end
            end
        end
        0
    end
end

# The file is there, its path as from the one being read.
[*, path:ptr | len:int] -> [* | bool]
word beside-there?
    ct-tb-n @
    let a n s in
        file @ dup File.path@ swap dup File.path@ swap File.path_len@ dir-length tb-append a n tb-append 0 tb-byte
        ct-tb s + 0 syscall.access 0 ==
        ct-tb-n s !
    end
end

# The file being read is in a stdlib, l2s's own or another (a checkout's
# while an installed l2s compiles in it): its imports mean the files beside it.
[*] -> [* | bool]
word in-stdlib-copy?
    "core/linux.sl" beside-there? or-if "../core/linux.sl" beside-there? end
end

# The import (the token) found next to its file: an include
# directory's file of that name, another, is hidden by it, told once for
# each file and name.
[* | fd:int] -> [*]
word shadow-check
    # (a look ahead: told when the import is read)
    form-looks @ if drop ret end
    tok-at-path? if drop ret end
    file @ 0 == if drop ret end
    file @ File.path@ u8@ '<' == if drop ret end
    dup statbuf syscall.fstat drop
    statbuf Stat.dev@ statbuf Stat.ino@
    let fd dev ino in
        # (told before)
        nshadows @ for
            shadows nshadows @ r@ - Shadow.[]
            let h:Shadow in
                h.file@ file @ == h.name@ h.name_len@ tok @ tok-len @ s= and if ret end
            end
        end
        0
        let i in
            # (nincs and l2s's own two: shadow-dir names the last two)
            while i nincs @ 2 + < do
                i 0 == if "" elif i 1 == if "stdlib/" else
                    i nincs @ < if i incs entry dup Text.at@ swap Text.len@ else 0 0 end
                end
                # (the include directories as find-import looks in them: "",
                # stdlib/, the -I ones, then l2s's own two)
                i 2 >= if drop drop i shadow-dir end
                open-at nip nip
                let fd2 in
                    fd2 0 >= if
                        fd2 statbuf syscall.fstat drop
                        statbuf Stat.dev@ dev != statbuf Stat.ino@ ino != or if
                            in-stdlib-copy? if fd2 syscall.close drop ret end
                            shadows nshadows @ Shadow.[]
                            let h:Shadow in
                                file @ h.file! tok @ h.name! tok-len @ h.name_len!
                            end
                            nshadows nshadows @ 1 + !
                            ct-tb-n @
                            let s in
                                "[warn] " tb-append
                                file @ File.path@ u8@ '/' != input-dirless @ and file @ main-file @ != and if "./" tb-append end
                                file @ File.path@ file @ File.path_len@ tb-shown
                                dsp @ dsp-len @ "embed" s= if ": `embed " else ": `import " end tb-append tok @ tok-len @ tb-append "` finds " tb-append
                                fd tb-real-path ", next to it, which hides " tb-append
                                fd2 tb-real-path "; rename the local file, or write `import ./" tb-append
                                tok @ tok-len @ tb-append "` if it is the one meant\n" tb-append
                                ct-tb s + ct-tb-n @ s - notice-out
                                ct-tb-n s !
                            end
                            fd2 syscall.close drop
                            ret
                        end
                        fd2 syscall.close drop
                    end
                end
                1 i+!
            end
        end
    end
end

# The i-th include directory find-import looks in after ""
# and stdlib/ (the -I ones, then l2s's own two).
[* | i:int] -> [*, addr:ptr | n:int]
word shadow-dir
    dup nincs @ < if
        incs entry dup Text.at@ swap Text.len@
    else
        nincs @ - incs entry dup Text.at@ swap Text.len@
    end
end

[*] -> [* | p:ptr:rax]
inline :asm nshadows { lea rax, [rel l2s_vars + 0xb10] } ;     # the imports told hiding another file
[*] -> [* | p:ptr:rax]
inline :asm shadows { mov rax, [rel l2s_vars + 0x32f0] } ;      # (file, name address, length)
[*] -> [* | p:ptr:rax]
inline :asm input-dirless { lea rax, [rel l2s_vars + 0xb18] } ; # the input file's path has no /
[*] -> [* | p:ptr:rax]
inline :asm main-file { lea rax, [rel l2s_vars + 0xb20] } ;    # the input file's entry

# The real path of the open file (relative to the working directory when it is
# in it), into ct-tb.
[* | fd:int] -> [*]
word tb-real-path
    ct-tb-n @
    let fd s in
        "/proc/self/fd/" tb-append fd tb-dec 0 tb-byte
        ct-tb s + ct-tb s + 8192 + 4096 syscall.readlink
        let n in
            ct-tb-n s !
            n 0 > if ct-tb s + 8192 + n tb-shown end
        end
    end
end

# A path, relative to the working directory when it is in it,
# into ct-tb.
[*, addr:ptr | n:int] -> [*]
word tb-shown
    let a n in
        ct-tb ct-tb-n @ + 16384 +
        let c in
            c 4096 syscall.getcwd 0 > if
                0
                let k in
                    while c k + u8@ 0 != do 1 k+! end
                    n k > and-if a k c k s= a k + u8@ '/' == and end if
                        a k + 1 + n k - 1 - tb-append ret
                    end
                end
            end
        end
        a n tb-append
    end
end

# The file opened, unless it
# is the importing file (then closed: -1).
[*, path-addr:ptr, path-len:int | fd:int] -> [*, path-addr:ptr, path-len:int | fd:int]
word not-self
    ?ret
    file @ 0 == if
        ret
    end
    dup statbuf syscall.fstat drop
    statbuf Stat.dev@ file @ File.dev@ == statbuf Stat.ino@ file @ File.ino@ == and if
        syscall.close drop -1
    end
end

# cimport "header.h" [as P]
[*] -> [*]
word compile-cimport
    "cimport" sandbox-check
    token
    tok-len @ 0 == if
        "cimport without a header" fail
    end
    # (what it declares is made at the header's name; a union at the byte
    # before it)
    gen-at tok @ GenAt.at! gen-at file @ GenAt.file! gen-at tok-line @ GenAt.line! cimp-q tok @ !
    tok @ u8@ '"' == if
        tok tok @ 1 + !
        tok-len tok-len @ 2 - !
    end
    find-import
    dup 0 < if
        import-unresolved
    end
    kd-init kd-n @ ce-from!
    cs-free cs-base !
    co-free co-base !
    let pa pn fd in
        # (the header's text, read into the scratch)
        cs-free @
        begin
            fd cs-free @ 1048576 syscall.read
            dup 0 <= if drop break end
            cs-free @ + cs-free swap !
        again
        fd syscall.close drop
        cs-done
        let ra rn in
            pa pn ra rn c-preprocess
            let ta tn in
                ta tn c-externs
                ta tn c-structs
                ra rn ta tn c-consts
                ce-others
                '\n' co-byte
            end
        end
    end
    # (the declarations, with the externs of priority -1, read next)
    src-free @ co-base
    let start p in
        while p co-free @ < do
            co-base co-free @ co-base - p co-base - '\n' find-byte
            dup 0 < if drop co-free @ else co-base + 1 + end
            let e in
                p e p - "extern " starts? if
                    "priority -1 " src-append
                end
                p e p - src-append
                e p!
            end
        end
        tok-line @ as-on-line? if
            alias-read
            ce-aliases
            start src-free @ alias-rename
            alias-len 0 !
        else
            start src-free @
        end
        # (where its words are: on the cimport's line, at their columns in the
        # declarations)
        over cimp-a swap ! dup cimp-e swap !
        file @ cimp-f swap !
        gen-at GenAt.at@
        let q in
            while q file @ File.start@ > and-if q 1 - u8@ '\n' != end do -1 q+! end
            cimp-ls q !
        end
        cimp-tab @ 0 == if "cimp-tab" grow-table cimp-tab swap ! end
        cimp-tab @ cimp-n @ CImport.[]
        dup cimp-a @ CImport.start! dup cimp-e @ CImport.end! dup cimp-ls @ CImport.line_start! cimp-f @ CImport.file!
        cimp-n cimp-n @ 1 + !
        push-input
    end
end
