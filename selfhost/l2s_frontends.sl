# Of l2s.sl, the compiler: a source compiled, the one a custom frontend gives or the file
# itself.

# ---- Custom frontends ------------------------------------------------------
#
# A file whose first nonblank line is `frontend "impl.sl" [entry]` is read by
# the entry word (frontend-parse by default) of the implementation file, [*, text:any | path:any] -> [* | tokens:any], run at compile time; the tokens it gives are
# read as they are (no reader rewrites or token hooks).  The implementation is
# read once, as an import.  In a frontend's tokens, `import "path"` reads a
# file with the same frontend, unless it names its own.  l2s reads the tokens
# as a text of its own (a file of the file's path): each token at its line and
# column (when that is past the last one), so their places are the file's.

var fe-unit:FrontUnit           # the unit whose tokens are read (0: none)
var fe-force                    # the unit the next file read is, without a header of its own
var fe-calling                  # the unit whose entry runs
var fe-raw                      # the input is a frontend's tokens
var fe-ia                       # a header's implementation path,
var fe-in
var fe-ea                       # its entry,
var fe-en
var fe-hl                       # its line and its width
var fe-hw

# An error the compilation ends at, a frontend's: at the place (none: line 0).
[*, msg-a:ptr, msg-n:int, file:File, line:int, column:int | width:int] -> [*]
word fe-die
    let ma mn f l c w in
        dg-nostack 1 ! dg-noctx 1 ! dg-xn 0 ! nt-n 0 !
        l 0 > if dg-col c ! dg-len w ! dg-line l ! end
        file f !
        ma mn 0 0 f l dg-error 2drop
        dg-finish
        1 exit
    end
end noreturn

# At the place the unit's frontend was selected.
[*, msg-a:ptr, msg-n:int | unit:FrontUnit] -> [*]
word fe-die-unit
    let u:FrontUnit in
        u.by@ u.line@ u.col@ u.width@ fe-die
    end
end noreturn

# The path, absolute.
[*, addr:ptr | n:int] -> [*]
word tb-abs-path
    let a n in
        a u8@ '/' != if
            ct-tb-n @
            let s in
                s ct-tb + 4096 syscall.getcwd 0 > if
                    0
                    let m in
                        while s ct-tb + m + u8@ 0 != do 1 m+! end
                        ct-tb-n s m + !
                        '/' tb-byte
                    end
                end
            end
        end
        a n tb-append
    end
end

# One of the reader's separators, a token of its own.
[* | c:int] -> [* | bool]
word fe-sep?
    let c in
        c is? ['(' | ')' | '{' | '}' | ';' | ',' | '[' | ']']
    end
end

# The text's first nonblank line is a frontend header (well formed or not).
[*, start:ptr | end:ptr] -> [* | bool]
word fe-header?
    let s e in
        1
        let more in
            while more do
                s
                while dup e < and-if dup u8@ dup '\n' != swap 33 < and end do 1 + end
                dup e < and-if dup u8@ '\n' == end if
                    1 + s!
                else
                    drop 0 more!
                end
            end
        end
        s
        while dup e < and-if dup u8@ dup '\n' != swap 33 < and end do 1 + end
        let p in
            e p - 8 < if 0 ret end
            p 8 "frontend" s= not if 0 ret end
            p 8 + e < if
                p 8 + u8@ dup is? ['"' | '#'] swap 33 < or not if 0 ret end
            end
            1
        end
    end
end

# The text starts with a frontend header (its implementation, entry, line
# and width at fe-ia ...); a malformed one is an error.
[*, file:File, start:ptr | end:ptr] -> [* | bool]
word fe-header
    1
    let f s e line in
        # (blank lines before it)
        1
        let more in
            while more do
                s
                while dup e < and-if dup u8@ dup '\n' != swap 33 < and end do 1 + end
                dup e < and-if dup u8@ '\n' == end if
                    1 + s! 1 line+!
                else
                    drop 0 more!
                end
            end
        end
        s
        while dup e < and-if dup u8@ dup '\n' != swap 33 < and end do 1 + end
        let p in
            e p - 8 < if 0 ret end
            p 8 "frontend" s= not if 0 ret end
            p 8 + e < if
                p 8 + u8@ dup is? ['"' | '#'] swap 33 < or not if 0 ret end
            end
            s
            while dup e < and-if dup u8@ '\n' != end do 1 + end
            while dup s > and-if dup 1 - u8@ 13 == end do 1 - end
            let stop in
                fe-hw s stop s - cp-count !
                fe-hl line !
                0 0 0 0 0 p 1
                let k a1 n1 a2 n2 q go in
                    while go do
                        while q stop < and-if q u8@ 33 < end do 1 q+! end
                        q stop >= or-if q u8@ '#' == end if
                            0 go!
                        else
                            q
                            let s0 in
                                q u8@ '"' == if
                                    1 q+!
                                    while q stop < and-if q u8@ '"' != end do
                                        q u8@ '\\' == q 1 + stop < and if 1 q+! end
                                        1 q+!
                                    end
                                    q stop >= if
                                        "[frontend-header-invalid] malformed frontend header (unterminated string literal)"
                                        f fe-hl @ 1 fe-hw @ fe-die
                                    end
                                    1 q+!
                                elif q u8@ fe-sep? if
                                    1 q+!
                                else
                                    while q stop < and-if
                                        q u8@ dup 33 >= over fe-sep? not and swap '"' != and
                                    end do
                                        1 q+!
                                    end
                                end
                                k 1 == if s0 a1! q s0 - n1! end
                                k 2 == if s0 a2! q s0 - n2! end
                                1 k+!
                            end
                        end
                    end
                    k 2 < k 3 > or if
                        "[frontend-header-invalid] expected: frontend \"path\" [entry]" f fe-hl @ 1 fe-hw @ fe-die
                    end
                    n1 3 < or-if a1 u8@ '"' != end if
                        ct-tb-n @
                        let s in
                            "[frontend-header-invalid] frontend path must be a non-empty string literal, got " tb-append
                            a1 n1 tb-append
                            s tb-take str-text f fe-hl @ 1 fe-hw @ fe-die
                        end
                    end
                    fe-ia a1 1 + ! fe-in n1 2 - !
                    k 3 == if
                        a2 u8@
                        let c in
                            c is? ['a'..'z' | 'A'..'Z' | '_'] c 0x80 >= or
                        end
                        not if
                            ct-tb-n @
                            let s in
                                "[frontend-header-invalid] frontend entry must be an identifier, got " tb-append
                                1 a2 n2 ct-str py-repr
                                s tb-take str-text f fe-hl @ 1 fe-hw @ fe-die
                            end
                        end
                        fe-ea a2 ! fe-en n2 !
                    else
                        "frontend-parse" fe-en swap ! fe-ea swap !
                    end
                end
            end
        end
        1
    end
end

# "\ntried:" and the places an import (the token) was looked for, from the
# file.
[*] -> [*]
word tb-tried
    "\ntried:" tb-append
    tok @ u8@ '/' == if
        "\n  - " tb-append tok @ tok-len @ tb-append
    else
        file@ File.path@ file@ File.path@ file@ File.path_len@ dir-length tried+
        "" tried+ "stdlib/" tried+
        2
        let i in
            while i nincs @ < do
                i incs entry dup Text.at@ swap Text.len@ tried+
                1 i+!
            end
        end
        0 incs entry dup Text.at@ swap Text.len@ tried+
        1 incs entry dup Text.at@ swap Text.len@ tried+
    end
end

# The implementation the header names (fe-ia, from the file's directory),
# read unless it was (a string: its path as found).
[*, file:File | from-tokens:bool] -> [* | impl:StrRec]
word fe-load
    file@ tok @ tok-len @ alias @ alias-len @
    let f ft of ot on oa on2 in
        file f ! tok fe-ia @ ! tok-len fe-in @ !
        find-import 0
        let a n fd imp in
            fd 0 < if
                ct-tb-n @
                let s in
                    ft if
                        "[frontend-implementation-unavailable] frontend implementation '" tb-append
                        fe-ia @ fe-in @ tb-append "' not found for " tb-append
                        f file-abs-path str-text tb-append ":" tb-append fe-hl @ tb-dec
                    else
                        "[frontend-implementation-unavailable] frontend implementation " tb-append
                        1 fe-ia @ fe-in @ ct-str py-repr " not found for " tb-append
                        f file-abs-path str-text tb-append ":" tb-append fe-hl @ tb-dec ":1" tb-append
                        "\ncannot import '" tb-append fe-ia @ fe-in @ tb-append "' from " tb-append
                        f file-abs-path str-text tb-append
                        tb-tried
                    end
                    s tb-take str-text 0 0 0 0 fe-die
                end
            end
            # (nothing kept on the data stack while a file is read)
            a n ct-str imp!
            fd imported? if
                fd syscall.close drop
            else
                # (its imports walked, one level in: import.begin and
                # import.end of each not walked yet)
                isc-tab@ if
                    "import.begin" evs-takes? "import.end" evs-takes? or if
                        isc-depth 1 ! isc-stop 0 !
                        a 0 0 syscall.open
                        dup 0 >= if a n rot isc-file else drop end
                    end
                end
                alias-len 0 !
                fe-force 0 !
                a n fd compile-file
            end
            file of ! tok ot ! tok-len on ! alias oa ! alias-len on2 !
            imp
        end
    end
end

# The unit the file is (0: none): its header's, or the one an import in a
# frontend's tokens gave it.
[*, file:File, start:ptr, end:ptr | forced:FrontUnit] -> [* | unit:FrontUnit]
word fe-unit-of
    let f:File s e fc:FrontUnit in
        f s e fe-header if
            FrontUnit.size ct-alloc
            let u:FrontUnit in
                fe-ea @ fe-en @ ct-str u.entry!
                f u.by! fe-hl @ u.line! 1 u.col! fe-hw @ u.width!
                # (the header's text: its frontend frames' call site)
                s 1
                let p l in
                    while l fe-hl @ < and-if p e < end do
                        p u8@ '\n' == if 1 l+! end
                        1 p+!
                    end
                    while p e < and-if p u8@ ws? end do 1 p+! end
                    p u.site!
                end
                fc 0 != u.imported!
                fc if fc.depth@ else 0 end u.depth!
                # (the implementation read last: its files may have headers)
                f fc 0 != fe-load u.impl!
                u
            end
        elif fc if
            FrontUnit.size ct-alloc
            let u:FrontUnit in
                fc u FrontUnit.size copy-bytes
                u
            end
        else
            0 ret
        end
        let u:FrontUnit in
            f.path@ f.path_len@ ct-str u.path!
            f u.file!
            s e s - ct-str u.text!
            u
        end
    end
end

# An error while the unit's entry ran: the frontend's.
[*, msg-a:ptr | msg-n:int] -> [*]
word fe-entry-failed
    fe-calling @ fe-calling 0 !
    let ma mn u:FrontUnit in
        ct-tb-n @
        let s in
            "[frontend-entry-failed] frontend entry point '" tb-append u.entry@ str-text tb-append
            "' failed on " tb-append u.file@ file-abs-path str-text tb-append ": " tb-append
            ma mn tb-append
            s tb-take str-text u fe-die-unit
        end
    end
end noreturn

# The tokens the unit's entry gives for its text.
[* | unit:FrontUnit] -> [* | list:CtList]
word fe-tokens
    let u:FrontUnit in
        u.entry@ str-text find-name
        let e in
            e 0 == or-if e Entry.flags@ 2048 band 0 != end if
                ct-tb-n @
                let s in
                    "[frontend-entry-unavailable] frontend entry point '" tb-append u.entry@ str-text tb-append
                    "' " tb-append e 0 == if "is not defined" else "is runtime-only" end tb-append
                    " (implementation " tb-append u.impl@ str-text tb-abs-path ", selected at " tb-append
                    u.by@ file-abs-path str-text tb-append ":" tb-append u.line@ tb-dec ":" tb-append
                    u.col@ tb-dec ")" tb-append
                    s tb-take str-text u fe-die-unit
                end
            end
            ct-sp@
            let base:Value in
                1 u.text@ cpush
                1 u.path@ cpush
                fe-calling u !
                e ct-call
                fe-calling 0 !
                ct-sp@ base - Value.size /
                let left in
                    left 1 != or-if base.kind@ 2 != end if
                        ct-tb-n @
                        let s in
                            "[frontend-invalid-result] frontend entry point '" tb-append u.entry@ str-text tb-append
                            "' must leave exactly one token list for " tb-append
                            u.file@ file-abs-path str-text tb-append ", left " tb-append left tb-dec
                            " value(s)" tb-append
                            s tb-take str-text u fe-die-unit
                        end
                    end
                end
                base.payload@
                ct-sp base !
                let l:CtList in
                    0
                    let i in
                        while i l.count@ < do
                            l i list-at val@ drop
                            dup 3 != if
                                ct-tb-n @
                                let k s in
                                    "[frontend-invalid-result] frontend entry point '" tb-append
                                    u.entry@ str-text tb-append "' returned a " tb-append k kind-text tb-append
                                    " at index " tb-append i tb-dec " for " tb-append
                                    u.file@ file-abs-path str-text tb-append "; expected tokens" tb-append
                                    s tb-take str-text u fe-die-unit
                                end
                            end
                            drop
                            1 i+!
                        end
                    end
                    l
                end
            end
        end
    end
end

# The tokens as a text (after a newline, at the free source space): each
# at its line and column when that is past the text so far, else after a
# space.
[* | list:CtList] -> [*, start:ptr | end:ptr]
word fe-render
    o-init
    src-free @ dup '\n' u8! 1 +
    let l:CtList p0 in
        p0 1 1 0
        let p rl rc i in
            while i l.count@ < do
                l i list-at val@ nip
                let t:TokenValue in
                    t.line@ t.col@
                    let tl tc in
                        tl rl > if
                            while rl tl < do p '\n' u8! 1 p+! 1 rl+! end
                            1 rc!
                        elif rc 1 > tc rc <= and if
                            p 32 u8! 1 p+! 1 rc+!
                        end
                        while rc tc < do p 32 u8! 1 p+! 1 rc+! end
                        t.text@ str-text
                        let la ln in
                            la p ln copy-bytes
                            # (its place: the token's, as the tokens compile-time
                            # code injects keep theirs)
                            p 0 t ln ao-add
                            ln p+!
                            la ln cp-count rc+!
                        end
                    end
                end
                1 i+!
            end
            p '\n' u8! 1 p+!
            src-free p !
            p0 p
        end
    end
end

# An import in a frontend's tokens (at the token): the file, read with the
# frontend (unless it names its own), once.
[*] -> [*]
word fe-import
    tok-line @ tok-column tok-len @ file@
    let il ic iw f in
        token
        tok-len @ 0 == tok-len @ 3 < or-if tok @ u8@ '"' != end or if
            ct-tb-n @
            let s in
                "[import-malformed] 'import' must be followed by a " tb-append
                tok-len @ if "non-empty " tb-append end
                "string literal path at " tb-append f file-abs-path str-text tb-append ":" tb-append
                il tb-dec ":" tb-append ic tb-dec
                tok-len @ if ", got '" tb-append tok @ tok-len @ tb-append "'" tb-append end
                # (at the import)
                s tb-take str-text f il ic iw fe-die
            end
        end
        tok tok @ 1 + ! tok-len tok-len @ 2 - !
        find-import
        let a n fd in
            fd 0 < if
                ct-tb-n @
                let s in
                    "[import-unresolved] cannot import '" tb-append tok @ tok-len @ tb-append "' from " tb-append
                    fe-unit@ FrontUnit.path@ str-text tb-append
                    s tb-take str-text 0 0 0 0 fe-die
                end
            end
            fd imported? if
                fd syscall.close drop ret
            end
            FrontUnit.size ct-alloc
            let u:FrontUnit in
                fe-unit@ u FrontUnit.size copy-bytes
                f u.by! il u.line! ic u.col! iw u.width! 1 u.imported!
                fe-unit@ FrontUnit.depth@ 1 + u.depth!
                fe-force u !
                # (import.begin and import.end as it is read)
                map-make
                let pl in
                    a n u.depth@ pl isc-payload
                    "import.begin" pl ev-publish
                end
                map-make
                let pl in
                    a n u.depth@ pl isc-payload
                    pl "resolved_path" 1 a n abs-path-str map-sput
                    "import.end" pl ev-publish
                end
            end
            alias-len 0 !
            a n fd compile-file
        end
    end
end

# The file's text (from start to the free source space, the reader there),
# compiled: its frontend's tokens when it has one.
[*, file:File | start:ptr] -> [*]
word compile-source
    rem-forget
    fe-unit@ fe-raw @ fe-force @
    let f:File start ou oraw forced in
        fe-force 0 !
        f start src-end @ forced fe-unit-of
        dup if
            # (a frontend's: its tokens read, as text after the file's)
            dup fe-tokens fe-render
            let u ra re in
                # (a file of its own, of the file's path: its places are the
                # tokens')
                nfiles @ files entry
                let g:File in
                    f.path@ g.path! f.path_len@ g.path_len! 0 g.dev! 0 g.ino! 0 g.alias! 0 g.alias_len!
                    re g.end! ra g.start! g file-raw-none
                    nfiles nfiles @ 1 + !
                    file g !
                end
                cur ra ! src-end re ! lineno 1 !
                fe-unit u ! fe-raw 1 !
                # (its text's tokens have the frontend's frame)
                fe-rg@ 0 == if "fe-rg" grow-table fe-rg! end
                fe-rg@ fe-rgn @ FrontText.[]
                dup ra FrontText.start! dup re FrontText.end! u FrontText.unit!
                fe-rgn fe-rgn @ 1 + !
            end
        else
            drop
            0 fe-unit! fe-raw 0 !
            start src-end @ preprocess
        end
        src-plain? not if lex-prescan end
        # (the position is the text's start, then the input's after it)
        f pi-source? if pi-parsed end
        pi-on @ not if pl-base end
        0 wa-text-end!
        compile-top
        # (a text read later may be where this one was)
        0 wa-text-end!
        fe-unit ou ! fe-raw oraw !
    end
end

# The cell of the importer's state after the file's import (0: none).
[* | file:File] -> [* | cell:ptr]
word imp-cont-at
    files - File.size /
    let i in
        i imp-conts 8 + @ >= if
            i 1 + 256 max imp-conts 8 + @ 2 * max
            let c in
                c 8 * halloc
                dup c 8 * 0 fill-bytes
                imp-conts @ if
                    imp-conts @ over imp-conts 8 + @ 8 * copy-bytes
                    imp-conts @ hfree
                end
                imp-conts swap ! imp-conts 8 + c !
            end
        end
        imp-conts @ i 8 * +
    end
end

# The reader, put back in an import's text the parse has finished
# (ct-parser-set-pos), made to go on in its importer after it when the
# text ends, and so on up: an import's tokens are among its importer's.
[*] -> [*]
word import-resume
    cur @ src-end @ lineno @ file@
    let pc pe pl pf in
        pf imp-cont-at @
        let k:ReaderPlace in
            cur k.cur@ ! src-end k.end@ ! lineno k.line@ ! file k.file@ !
            mdepth k.depth@ ! mfloor k.floor@ !
            # (the importer an import's too)
            mdepth @ mfloor @ == file@ 0 != and if
                file@ imp-cont-at @ if import-resume end
            end
            pc pe push-input
            mdepth @ 0x7fffffffffff band as InputFrame file@ InputFrame.file!
            file pf ! lineno pl !
        end
    end
end

# compile-source; when compile-time code compiles the text, its parse is
# not the code's time (--ct-time-limit counts the compile-time code it
# runs).
[*, file:File | start:ptr] -> [*]
word compile-source-nested
    ct-tbase @ >r ct-tbase ct-calls @ !
    compile-source
    r> ct-tbase swap !
end

# The file's text read and compiled.
[*, path-addr:ptr, path-len:int | fd:int] -> [*]
word compile-file
    let a n fd in
        a n tr-in
        fd statbuf syscall.fstat drop
        nfiles @ files entry
        dup a File.path!
        dup n File.path_len!
        dup statbuf Stat.dev@ File.dev!
        dup statbuf Stat.ino@ File.ino!
        0 ku-file!
        dup alias @ File.alias!
        dup alias-len @ File.alias_len!
        nfiles nfiles @ 1 + !
        fd swap file-text
        tr-out
    end
end

# The file's text read, and compiled.
[*, fd:int | file:File] -> [*]
word file-text
    src-free @ 0
    let fd rec:File start stop in
        begin
            fd src-free @ 1048576 syscall.read
            # (a file that cannot be read, a directory, is an empty
            # text)
            dup 0 > if
                src-free @ + src-free swap !
            else
                drop break
            end
        again
        fd syscall.close drop
        src-free @ stop!
        # (the mark that editors on Windows put before UTF-8 text is none of it)
        stop start - 3 >= and-if start u32@ 0xffffff band 0xbfbbef == end if
            start start 3 + stop start - 3 - memmove
            -3 stop+! src-free stop !
        end
        stop rec.end!
        start rec.start! rec start stop file-raw-is
        rec pi-source? if start stop pi-read end
        alias-len @ 0 > if
            rec start stop fe-header if
                ct-tb-n @
                let s in
                    "[import-malformed] import ... as " tb-append alias @ alias-len @ tb-append ": " tb-append
                    rec.path@ rec.path_len@ tb-append " has a custom frontend" tb-append
                    s tb-take str-text 0 0 0 0 fe-die
                end
            end
        end
        cur @ src-end @ lineno @ file@ mfloor @
        let oc oe ol of omf in
            # (--emit-tokens: the file's own tokens, before its names
            # are renamed)
            opt-tokens @ of 0 == and if
                start stop emit-tokens
            end
            # (its private names, an alias's, an only's: see ns-names)
            file rec !
            rec start stop fe-header not if
                start stop raw-texts ns-rename-file
                stop! start!
            else
                1 pi-lines!
            end
            alias-len 0 !
            rec pi-source? if start stop pi-named end
            stop rec.end!
            start rec.start!
            cur start ! src-end stop ! lineno 1 ! file rec ! mfloor mdepth @ !
            start ow-forget
            rec start compile-source-nested
            cur oc ! src-end oe ! lineno ol ! file of ! mfloor omf !
            # (the import's end is not the input's, see b-inject-end)
            at-end 0 !
            # (the importer's state after it: where a reader put back
            # in its text goes on, see import-resume)
            48 ct-alloc
            let k:ReaderPlace in
                cur @ k.cur! src-end @ k.end! lineno @ k.line! file@ k.file!
                mdepth @ k.depth! mfloor @ k.floor!
                rec imp-cont-at k !
            end
            pl-base
        end
    end
end

# The built-in syscall: [*, args ..., count:int | number:any] -> [* | result:any]
# The syscall word's body (the arguments, their count and the
# call's number on the data stack).
[*] -> [*, addr:ptr | n:int]
word syscall-body
    "    mov rax, [r12]\n    mov rcx, [r12 + 8]\n    add r12, 16\n    cmp rcx, 6\n    jle .args\n    mov rcx, 6\n.args:\n    cmp rcx, 6\n    jl .a5\n    mov r9, [r12]\n    add r12, 8\n.a5:\n    cmp rcx, 5\n    jl .a4\n    mov r8, [r12]\n    add r12, 8\n.a4:\n    cmp rcx, 4\n    jl .a3\n    mov r10, [r12]\n    add r12, 8\n.a3:\n    cmp rcx, 3\n    jl .a2\n    mov rdx, [r12]\n    add r12, 8\n.a2:\n    cmp rcx, 2\n    jl .a1\n    mov rsi, [r12]\n    add r12, 8\n.a1:\n    cmp rcx, 1\n    jl .call\n    mov rdi, [r12]\n    add r12, 8\n.call:\n    syscall\n    sub r12, 8\n    mov [r12], rax"
end

var fe-rg:FrontText             # the texts of frontends' tokens: start, end, unit (24 bytes each)
var fe-rgn                      # how many
