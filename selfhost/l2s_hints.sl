# Which file of the standard library defines a name the program does not know:
# the help under an "unknown word",
#
#   'halloc' is defined in hma.sl: add `import hma.sl`
#
# (dg-fixes makes the fix of it that editors offer).
#
# No list of it is kept with the compiler: when the first such error is
# reported, the files of stdlib/ are read and the definitions in them noted,
# those that begin their line.  What is in a `private` block or begins with `_`
# is not told.  A file of stdlib/plugins/ stands for the one of stdlib/ with its
# name (typeinfo.sl), one that stdlib.sl imports for stdlib.sl while the program
# does not import that.

const HINT_MOST 3           # the files told at most

# A definition of a file of stdlib/, its texts in memory of their own.
struct StdName
    field name ptr
    field name_len int
    field file ptr          # its file, as an import names it
    field file_len int
    field sort int          # what it is: 1 a type, 2 a global, 0 another
end

global hint-names           # them, the files in the directory's order (0: not read yet)
global hint-names-n
global hint-names-cap
global hint-text            # where the next text goes, and how much is left there
global hint-room

# A definition found.
struct StdHit
    field def StdName*
    field dist int          # how far its name is from the one looked for
end

global hint-hits            # HINT_MOST of them, the nearest first, then by the files' names
global hint-n
global hint-last            # what they are for: a name of at most 63 bytes, its length
global hint-last-n          # (-1: none), how far a name may be from it (0: the same),
global hint-lim             # only types
global hint-types

#hint-keep [*, a:ptr | n:int] -> [* | copy:ptr]
# A copy of a text.
word hint-keep
    let a n in
        hint-room @ n < if 32768 n max dup hint-room! halloc hint-text! end
        a hint-text @ n copy-bytes
        hint-text @
        hint-text @ n + hint-text! hint-room @ n - hint-room!
    end
end

#hint-hit [*, def:StdName | dist:int] -> [*]
# A definition found: put among those kept, if it is one of the nearest.
word hint-hit
    let e:StdName dist in
        # (its place)
        0
        while
            dup hint-n @ < if
                hint-hits @ over StdHit.[] let h:StdHit in
                    # (defined twice in one file, under ifdef)
                    h.def@ StdName.file@ e.file@ == if h.def@ dup StdName.name@ swap StdName.name_len@ e.name@ e.name_len@ s= if drop ret end end
                    h.dist@ dist < h.dist@ dist == if
                        h.def@ dup StdName.file@ swap StdName.file_len@ e.file@ e.file_len@ strcmp 0 <=
                    else 0 end or
                end
            else 0 end
        do 1 + end
        let at in
            at HINT_MOST >= if ret end
            hint-hits @ at StdHit.[]
            let h:StdHit in
                hint-n @ HINT_MOST 1 - min at - let more in
                    more 0 > if h StdHit.size + h more StdHit.size * memmove end
                end
                e h.def! dist h.dist!
            end
            hint-n @ 1 + HINT_MOST min hint-n!
        end
    end
end

#hint-token [*, p:ptr | e:ptr] -> [*, start:ptr | end:ptr]
# The next word of the line (start = end when there is none).
word hint-token
    let p e in
        while p e < if p u8@ dup ' ' == swap '\t' == or else 0 end do p 1 + p! end
        p
        while p e < if p u8@ 32 > else 0 end do p 1 + p! end
        p
    end
end

#hint-type? [*, a | n] -> [* | flag]
# A word that defines a type.
word hint-type?
    let a n in
        a n "struct" s= a n "cstruct" s= or a n "cunion" s= or a n "kind" s= or a n "type" s= or
        a n "enum" s= or a n "bits" s= or a n "variant" s= or a n "template" s= or
    end
end

#hint-definer? [*, a | n] -> [* | flag]
# A word that defines the name after it.
word hint-definer?
    let a n in
        a n "word" s= a n ":asm" s= or a n "macro" s= or a n "const" s= or a n "embed" s= or
        a n "global" s= or a n "sized_global" s= or a n hint-type? or
    end
end

#hint-name [*, a:ptr, n:int, sort:int, fa:ptr | fn:int] -> [*]
# A name the file defines (fa: its name, kept) noted.
word hint-name
    let a n sort fa fn in
        n 0 == if ret end
        a u8@ '_' == a u8@ '#' == or a u8@ '$' == or n 2 < if 0 else a n "$" has-text? end or
        a n "main" s= or a n "plugin-init" s= or if ret end
        hint-names-n @ hint-names-cap @ == if
            hint-names-cap @ 2 * 4096 max let cap in
                cap StdName.size * halloc let to in
                    hint-names-n @ 0 > if hint-names @ to hint-names-n @ StdName.size * copy-bytes hint-names @ hfree end
                    to hint-names! cap hint-names-cap!
                end
            end
        end
        hint-names @ hint-names-n @ StdName.[] let e:StdName in
            a n hint-keep e.name! n e.name_len! fa e.file! fn e.file_len! sort e.sort!
        end
        hint-names-n @ 1 + hint-names-n!
    end
end

#hint-modifier [*, p:ptr, e:ptr, fa:ptr | fn:int] -> [*]
# A line `"NAME" ... ct-modifier-define`: the modifier noted.
word hint-modifier
    let p e fa fn in
        " ct-modifier-define" let m k in
            e p - k > if e k - k m k s= else 0 end not if ret end
        end
        p 1 + p!
        p while dup e < if dup u8@ '"' != else 0 end do 1 + end
        p - let n in p n 0 fa fn hint-name end
    end
end

#hint-line [*, p:ptr, e:ptr, fa:ptr | fn:int] -> [*]
# A line of the file: the name it defines, if it does, noted.
word hint-line
    let p e fa fn in
        # (a word may have what it is before it: `inline word`, `priority 1 word`)
        4 for
            p e hint-token let s t in
                s t == if ret end
                t p!
                s t over - hint-definer? if
                    p e hint-token let a z in
                        # (a template's name goes to its parenthesis)
                        a while dup z < if dup u8@ '(' != else 0 end do 1 + end z!
                        a z a -
                        s t over - hint-type? if 1 elif s t over - "global" s= s t over - "sized_global" s= or if 2 else 0 end
                        fa fn hint-name
                    end
                    ret
                end
            end
        end
    end
end

#hint-read [* | path:ptr] -> [*, text:ptr | n:int]
# The file (n < 0: there is none), in src-scr.
word hint-read
    0 0 syscall.open
    let fd in
        fd 0 < if 0 -1 ret end
        0 begin
            fd over src-scr + 1048576 syscall.read
            dup 0 > if + else drop break end
            dup 0x700000 > if break end
        again
        fd syscall.close drop
        src-scr swap
    end
end

#hint-path [*, da:ptr, dn:int, fa:ptr | fn:int] -> [* | path:ptr]
# The file of the directory of stdlib/, its path with a 0 after it.
word hint-path
    ct-tb-n @
    let da dn fa fn s in
        1 incs entry text-of tb-append da dn tb-append fa fn tb-append 0 tb-byte
        s tb-take str-text drop
    end
end

#hint-imported? [*, fa:ptr | fn:int] -> [* | file]
# The file of stdlib/ the program has read (File, 0: it has not).
word hint-imported?
    "" 2swap hint-path statbuf syscall.newstat 0 < if 0 ret end
    statbuf Stat.dev@ statbuf Stat.ino@
    let dev ino in
        nfiles @ for i in
            i files entry let f:File in f.dev@ dev == f.ino@ ino == and if f ret end end
        end
        0
    end
end

#hint-file [*, da:ptr, dn:int, fa:ptr | fn:int] -> [*]
# The definitions of a file of stdlib/ noted.
word hint-file
    let da dn fa fn in
        fn 4 < if ret end
        fa fn + 3 - 3 ".sl" s= not if ret end
        # (a plugin's words come with the library of its name)
        dn if "" fa fn hint-path 0 syscall.access 0 != if ret end end
        da dn fa fn hint-path hint-read
        let p n in
            n 0 <= if ret end
            fa fn hint-keep fa!
            p n + let e in
                while p e < do
                    p
                    while dup e < if dup u8@ '\n' != else 0 end do 1 + end
                    let q in
                        q p > if
                            p u8@ dup 'a' >= over 'z' <= and swap ':' == or if p q fa fn hint-line end
                            p u8@ ' ' == if
                                p q hint-token drop p!
                                p q < if p u8@ '"' == else 0 end if p q fa fn hint-modifier end
                            end
                        end
                        q 1 + p!
                    end
                end
            end
        end
    end
end

#hint-dir [*, da:ptr | dn:int] -> [*]
# The files of a directory of stdlib/ ("" itself).
word hint-dir
    let da dn in
        da dn "" hint-path 0x10000 0 syscall.open
        let fd in
            fd 0 < if ret end
            src-scr 0x800000 +
            let buf in
                begin
                    fd buf 0x100000 syscall.getdents64 0
                    let got off in
                        got 0 <= if break end
                        while off got < do
                            buf off + let d:DirEntry in
                                da dn d.name.addr dup strlen hint-file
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

#hint-same? [*, e:StdName, a:ptr | n:int] -> [* | flag]
# The definition is one of the name, or a global's with the name NAME@, NAME! or
# NAME+!.
word hint-same?
    let e:StdName a n in
        e.name_len@ let m in
            n m < if 0 ret end
            a m e.name@ m s= not if 0 ret end
            n m == if 1 ret end
            e.sort@ 2 == if a m + n m - "!" s= a m + n m - "+!" s= or a m + n m - "@" s= or else 0 end
        end
    end
end

#hint-look [*, a:ptr, n:int, lim:int | types:flag] -> [*]
# hint-hits: the definitions of the name, or of those up to lim edits from it.
word hint-look
    let a n lim types in
        # (a library may be used where l2s's files are not)
        nincs @ 2 < n 63 > or if 0 hint-n! -1 hint-last-n! ret end
        hint-hits @ 0 == if
            HINT_MOST 1 + StdHit.size * halloc hint-hits! 64 halloc hint-last! -1 hint-last-n!
            "" hint-dir "plugins/" hint-dir
        end
        # (the one looked for before: evals that fail alike)
        hint-last-n @ n == if hint-last @ n a n s= lim hint-lim @ == and types hint-types @ == and if ret end end
        a hint-last @ n copy-bytes n hint-last-n! lim hint-lim! types hint-types! 0 hint-n!
        hint-names @ let e:StdName in
            hint-names-n @ for
                types not e.sort@ 1 == or if
                    lim 0 == if e a n hint-same? if e 0 hint-hit end
                    else
                        a n e.name@ e.name_len@ lim osa let d in d lim <= if e d hint-hit end end
                    end
                end
                e StdName.size + e!
            end
        end
    end
end

#hint-comes? [*, fa:ptr | fn:int] -> [* | flag]
# The file is one that stdlib.sl imports, and the program does not import that.
word hint-comes?
    let fa fn in
        "stdlib.sl" hint-imported? if 0 ret end
        fa fn "stdlib.sl" s= if 0 ret end
        ct-tb-n @ let s in
            "import " tb-append fa fn tb-append '\n' tb-byte
            s tb-take str-text
        end
        "" "stdlib.sl" hint-path hint-read
        let a n p m in m 0 > if p m a n has-text? else 0 end end
    end
end

#hint-said [* | hit:StdHit] -> [*]
# The help for one of them, as text in ct-tb: after "'NAME'".
word hint-said
    let h:StdHit in
        h.def@ dup StdName.file@ swap StdName.file_len@ let fa fn in
            fa fn hint-comes? if
                " comes with stdlib.sl: add `import stdlib.sl`" tb-append
            else
                " is defined in " tb-append fa fn tb-append ": add `import " tb-append fa fn tb-append '`' tb-byte
            end
        end
    end
end

#hint-here? [*, a:ptr, n:int, file:File, fa:ptr | fn:int] -> [* | told:flag]
# A help for a name of a file the program imports under an alias, or without
# the name (`only`).
word hint-here?
    let a n f:File fa fn in
        ct-tb-n @ let s in
            f.alias_len@ if
                f.alias@ f.alias_len@ tb-append '.' tb-byte a n tb-append
                s tb-take str-text let b m in
                    b m find-name 0 == if 0 ret end
                    ct-tb-n @ s!
                    "'" tb-append a n tb-append "' is '" tb-append b m tb-append "' here: " tb-append fa fn tb-append
                    " is imported as " tb-append f.alias@ f.alias_len@ tb-append
                end
            else
                fa fn tb-append '.' tb-byte a n tb-append
                s tb-take str-text find-name 0 == if 0 ret end
                ct-tb-n @ s!
                "'" tb-append a n tb-append "' is defined in " tb-append fa fn tb-append
                ", whose `import ... only` does not name it" tb-append
            end
            s tb-take str-text help+
        end
        1
    end
end

#hint-tell [*, a:ptr | n:int] -> [* | told:flag]
# The helps for the definitions found of the name, or of its type.
word hint-tell
    0
    let a n given in
        hint-n @ for i in
            hint-hits @ i StdHit.[] let h:StdHit in
                h.def@ dup StdName.file@ swap StdName.file_len@ hint-imported? let f in
                    f if
                        a n f h.def@ dup StdName.file@ swap StdName.file_len@ hint-here? if 1 given! end
                    else
                        ct-tb-n @ let s in
                            "'" tb-append h.def@ dup StdName.name@ swap StdName.name_len@ tb-append "'" tb-append h hint-said
                            s tb-take str-text help+
                        end
                        1 given!
                    end
                end
            end
        end
        given
    end
end

#std-hint [*, a:ptr | n:int] -> [* | told:flag]
# The helps that say which files of stdlib/ define the unknown word, or the
# type it is a word of (`Dec.size`).
word std-hint
    let a n in
        n 0 == if 0 ret end
        a n 0 0 hint-look a n hint-tell if 1 ret end
        a n '.' index_of_byte let k in
            k 0 > if a k 0 1 hint-look a k hint-tell else 0 end
        end
    end
end

#std-type-hint [*, a:ptr | n:int] -> [*]
# The same for a kind.
word std-type-hint
    let a n in
        n 0 > if a n 0 1 hint-look a n hint-tell drop end
    end
end

#std-near [*, a:ptr, n:int | lim:int] -> [* | told:flag]
# A help for the name of stdlib/ nearest to the unknown one, not further from
# it than lim: "did you mean 'NAME'? It ...".  Not for a short one, which is
# near to too much.
word std-near
    let a n lim in
        n 8 < if 1 else 2 end lim min lim!
        n 4 < lim 1 < or if 0 ret end
        a n lim 0 hint-look
        hint-n @ for i in
            hint-hits @ i StdHit.[] let h:StdHit in
                h.dist@ hint-hits @ StdHit.dist@ == if h.def@ dup StdName.file@ swap StdName.file_len@ hint-imported? 0 == else 0 end if
                    ct-tb-n @ let s in
                        "did you mean '" tb-append h.def@ dup StdName.name@ swap StdName.name_len@ tb-append "'? It" tb-append h hint-said
                        s tb-take str-text help+
                    end
                    1 ret
                end
            end
        end
        0
    end
end

#hint-swallowed [*, e:Entry | r:Def] -> [* | told:flag]
# The help for a definition that an import after it is in.
word hint-swallowed
    let e:Entry r:Def in
        r.ops@ let p:LogOp in
            while p r.ops_end@ < do
                p.kind@ dup 3 == swap 12 == or if p.a@ p.n@ "import" s= else 0 end if
                    ct-tb-n @ let s in
                        "'" tb-append e.name@ e.name_len@ tb-append "' has no `end`: the `import` at line " tb-append p.line@ tb-dec
                        " is in it" tb-append
                        s tb-take str-text help+
                    end
                    1 ret
                end
                p LogOp.size + p!
            end
        end
    end
    0
end

#top-end-hint [*] -> [*]
# An `end` that closes nothing: the word before it that would have opened a
# block may be one of a library that is not imported.  The first code outside a
# definition, else the unknown words of the definition before.  A definition
# with an import in it was not ended.
word top-end-hint
    last-def @ if last-def @ dup lw-rec hint-swallowed if ret end end
    tl-file @ if
        tl-tok @ tl-len @ find-name 0 == if tl-tok @ tl-len @ std-hint if ret end end
    end
    last-def @ dup 0 == if drop ret end
    lw-rec 8
    let r:Def left in
        r.ops@ let p:LogOp in
            while p r.ops_end@ < do
                p.kind@ dup 3 == swap 12 == or if
                    p.a@ p.n@ let a n in
                        n 0 > if a u8@ '`' != a n find-name 0 == and a n ct-builtin-id 0 == and else 0 end if
                            a n std-hint left 1 - left! left 0 == or if ret end
                        end
                    end
                end
                p LogOp.size + p!
            end
        end
    end
end
