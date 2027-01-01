# libl2s-live: l2s's library with the words that take new definitions into a
# running program built with --live (see l2s_live.sl; stdlib/live.sl calls
# them from its thread).
#
# The definitions are compiled in a context of their own.  Its first text is
# the program's, read again from the texts l2_live_info holds, to know its
# words, macros, structs and constants; no code is made of it: a label the
# definitions name is the running program's, found in its executable's
# symbols.  So a word compiled here calls the program's words through their
# cells and uses its globals where they are.
#
# A text is taken whole or not at all.  Its words' new code is in memory
# before the first cell changes, and the code they replace stays there.
#
# Built with: l2s selfhost/libl2s_live.sl --artifact static
# (tools/scripts/build_libl2s.sh).

import libl2s.sl
import lang/short_circuit.sl

# (of the library, not of a context's)
global live-ctx         # the context (0: not made)
global live-dead        # its first text could not be read

# (what the calling thread's code needs on the way back from a fault)
# No error guard: the frame of the one a fault left is gone.
[*] -> [*]
:asm live-guard-clear {
    mov qword [rel lib_vars + 0], 0
    mov qword [rel lib_vars + 8], 0
    mov qword [rel lib_vars + 16], 0
    mov qword [rel lib_vars + 24], 0
}
;

# The program's l2_live_info (weak: a host without it)
[*] -> [*]
word live-ext-decl "align 8\nlive_ext: dq l2_live_info" ct-output-append-data end
compile-only
compile-time live-ext-decl

[*] -> [*]
preserve :asm live-ext-extern { extern l2_live_info:weak } ;

[*] -> [* | p:any:rax]
:asm live-info { mov rax, [rel live_ext] } ;

global live-xt          # what live-run runs
global live-stack       # and its data stack's top

[*] -> [* | bool]
word live-run-body live-xt @ lib-try nip end

# The word ([*] -> [* | any]) run: 0 when an error or a fault ended it (told
# on stderr).
[* | xt:any] -> [* | bool]
word live-run
    live-xt swap !
    live-stack @ 0 == if live-stack 0 0x100000 3 0x4022 -1 0 syscall.mmap 0x100000 + 64 - ! end
    1 lib-guard
    live-stack @ &live-run-body lib-run
    0 lib-guard
    lib-fault @ if drop live-guard-clear lib-fault-report 0 ret end
    @
end

# ---- The program's symbols -------------------------------------------------

# Each label of the program's its address in this process (the names stay
# where they are, in the file mapped).  The program's
# object is linked first: a name the library has too is the first one's.
[*] -> [*]
word live-symbols
    "/proc/self/exe" drop 0 0 syscall.open
    let fd in
        fd 0 < if "[error] live: the program's file cannot be read" l2s-die end
        fd statbuf syscall.fstat drop
        0 statbuf Stat.size@ 1 2 fd 0 syscall.mmap
        fd syscall.close drop
        let m:ElfHdr in
            m 0 < if "[error] live: the program's file cannot be read" l2s-die end
            m.shoff@ m + as ElfShdr
            let sh:ElfShdr in
                m.shnum@ for i in
                    sh i ElfShdr.[]
                    let s:ElfShdr in
                        s.type@ 2 == if
                            s.offset@ m + s.size@ ElfSym.size / sh s.link@ ElfShdr.[] ElfShdr.offset@ m +
                            live-symbols-of ret
                        end
                    end
                end
            end
        end
    end
    "[error] live: the program has no symbols (it is stripped)" l2s-die
end

[*, syms:ElfSym, n:int | strs:any] -> [*]
word live-symbols-of
    0
    let syms:ElfSym n strs base in
        n for i in
            syms i ElfSym.[] ElfSym.name@ strs + "l2_live_info\0" drop 13 memeq if
                live-info syms i ElfSym.[] ElfSym.value@ - base!
            end
        end
        n for i in
            syms i ElfSym.[]
            let s:ElfSym in
                s.shndx@ dup 0 != swap 0xfff1 != and if
                    s.name@ strs + dup strlen
                    let a k in
                        k 0 > and-if a k "." has-text? not end
                        and-if a 2 "L_" s= not end if
                            a k st-find nip not if a k s.value@ base + 0 st-put end
                        end
                    end
                end
            end
        end
    end
end

# ---- The program's text ----------------------------------------------------

# A file embedded in the program.
struct LiveFile
    field path ptr
    field path_len int
    field text ptr
    field text_len int
end

global live-files:LiveFile  # the files embedded: their table (its count first),
global live-fds         # and each one's descriptor + 1 (0: not made)

# The table after one of strings.
[* | table:any] -> [* | table:any]
word live-after dup @ Text.size * + 8 + end

# A string of the table.
[*, table:any | i:int] -> [*, addr:ptr | n:int]
word live-string swap 8 + swap Text.[] dup Text.at@ swap Text.len@ end

# A file embedded.
[* | i:int] -> [* | file:LiveFile]
word live-embed live-files@ 8 + swap LiveFile.[] end

# A path that opens the file again (this thread's: its descriptors are its
# own), a C string.
[* | fd:any] -> [* | path:any]
word live-fd-path
    ct-tb-n @
    let fd s in
        "/proc/thread-self/fd/" tb-append fd tb-dec
        s tb-cstr
    end
end

# The file embedded under the path, opened (-1: none).  Its descriptor is
# made once and kept: an import of a file read is told by its inode.
[*, path:any | n:int] -> [* | fd:any]
word live-embedded
    live-path str-text
    let a n in
        live-files@ @ for i in
            i live-embed
            let f:LiveFile in
                f.path@ f.path_len@ a n s= if
                    live-fds @ i 8 * +
                    let c in
                        c @ 0 == if
                            "l2-live-source" drop 1 syscall.memfd_create
                            dup 0 < if "[error] live: cannot hold the program's text" l2s-die end
                            c over 1 + !
                            f.text@ f.text_len@ write-all
                        end
                        c @ 1 - live-fd-path 0 0 syscall.open ret
                    end
                end
            end
        end
    end
    -1
end

# The text's line of that number (from 1).
[*, text:any, n:int | line:any] -> [*, addr:ptr, n:int | found:any]
word live-nth-line
    let t n k in
        0
        let i in
            while k 1 > do
                while i n < and-if t i + u8@ '\n' != end do 1 i+! end
                i n >= if 0 0 0 ret end
                1 i+! -1 k+!
            end
            i
            let e in
                while e n < and-if t e + u8@ '\n' != end do 1 e+! end
                t i + e i - 1
            end
        end
    end
end

# The line a diagnostic shows: of the text sent, else of the text embedded
# (what the file holds now is neither's).
[*, path:any, n:int | line:any] -> [*, addr:ptr, n:int | found:any]
word live-source-line
    let pa pn ln in
        live-path-n @ 0 > and-if pa pn live-path-a @ live-path-n @ s= end ln live-line @ >= and if
            live-text @ live-text-n @ ln live-line @ - 1 + live-nth-line
            dup if ret end drop 2drop
        end
        live-files@ @ for i in
            i live-embed
            let q:LiveFile in
                q.path@ q.path_len@ pa pn s= if q.text@ q.text_len@ ln live-nth-line ret end
            end
        end
    end
    0 0 0
end

# The options the program was compiled with.
[*] -> [*]
word live-setup
    live-info 8 +
    # (relative paths are as they were; the thread's directory is its own)
    dup 0 live-string drop syscall.chdir drop
    live-after
    let input in
        input live-after
        dup @ for i in dup i live-string add-define end
        # (for the libraries: a definition may come again)
        "L2_LIVE_SESSION" add-define
        live-after
        nincs 0 !
        dup @ for i in
            dup i live-string
            i incs entry
            let a n e:Text in a e.at! n e.len! end
        end
        nincs over @ !
        live-after
        dup @ for i in dup i live-string plg-add end
        live-after
        live-files over !
        @ 1 max 8 *
        let n in live-fds n halloc ! live-fds @ n 0 fill-bytes end
        base-ndefs ndefs @ !
        in-path input 0 live-string drop !
    end
    live-open &live-embedded !
    live-source &live-source-line !
end

# The program's text read: its definitions, none of their code.
[*] -> [* | any]
word live-first-body
    live-info dup 0 == if "[error] live: the program was not built with --live" l2s-die end
    # (the region's code and compile-time memory, its last 1.25 GB, in reach
    # of the program's code and data: 256 MB below it, and half of these are
    # for what compile-time code maps)
    cth-room 0x8000000 !
    -0x200000 band 0x10000000 - 0x39f800000 - heap-hint swap !
    lib-heap-init
    lib-begin
    l2s-base @ heap-hint @ != heap-hint 0 !
    if "[error] live: no memory near the program for the new code" l2s-die end
    # (built as the program is: a word is called, never copied)
    opt-noai 1 !
    live-symbols
    live-setup
    ev-mark
    pushed -1 !
    rc-ns 0 ! rc-from nwords @ !
    # (its names over the stdlib's were told when it was built)
    tail-quiet 1 !
    plg-list@ if plg-load else plg-files nfiles @ ! end
    in-path @ dup strlen
    let a n in
        main-file nfiles @ files entry !
        a n a n live-embedded compile-file
    end
    compile-tail
    fv-nv @ if fv-define end
    dg-errs @ 0 > if dg-finish end
    match-late-check
    eval-read
    stack-checks
    # (what it told was told when it was built)
    dg-n 0 ! dg-errs 0 ! dg-warns 0 ! nt-n 0 ! hp-n 0 !
    syscall-put "w_syscall" st-find nip !
    # (its data and bss placed in compile-time memory: a text that declares a
    # name again is assembled apart from them)
    asm-place
    # (its literals, for a text that has one of them too, or an inline word
    # with one: by the numbers they have here, which the program's may not)
    on m-on @ !
    "default rel" say
    "section .data" say
    ev-put-literals
    ev-place drop
    dg-emit 0 !
    ev-commit
    base-ndefs ndefs @ !
    ev-mark
    0
end

# ---- A text's definitions --------------------------------------------------

global live-text        # the text sent, its length, its file's path and
global live-text-n      # length, and the line of its first character
global live-path-a
global live-path-n
global live-line
global live-new:LiveWord  # the text's words that replace one or are new,
global live-new-n       # how many
global live-bad         # why the text is refused, so far (a count)

# A word of the text's.
struct LiveWord
    field entry Entry*
    field old Entry*        # the one it replaces (0: none)
    field ins int           # the cells that one takes and leaves
    field outs int
    field cell ptr          # the name of its cell's label, a string's record (0: it
                            # has none)
end

[* | i:int] -> [* | word:LiveWord]
word live-word live-new@ swap LiveWord.[] end

# The text put into ct-tb from there on, on stderr.
[* | from:any] -> [*]
word live-say
    let s in 2 ct-tb s + ct-tb-n @ s - write-all ct-tb-n s ! end
end

# A reason the text is refused (put into ct-tb from there on), and where: a
# definition's place, as the compiler's errors have it.
[* | from:any] -> [*]
word live-refuse
    live-bad live-bad @ 1 + !
    "\n" tb-append live-say
end

# "\n  --> FILE:LINE:COLUMN" of the definition.
[* | entry:Entry] -> [*]
word live-at
    lw-rec
    let r:Def in
        r.file@ if
            "\n  --> " tb-append r.file@ file-abs-path str-text tb-append
            ":" tb-append r.line@ tb-dec ":" tb-append r lw-col tb-dec
        end
    end
end

# The program's file of the path sent (0: none), its main one for a text
# that is not of a file (<repl>).
[*] -> [* | file:File]
word live-file-of
    live-path-n @ 1 > and-if live-path-a @ 1 + u8@ '<' == end if main-file @ ret end
    nfiles @ for i in
        i files entry
        let f:File in
            f.path_len@ if
                f.path@ u8@ '<' != if
                    f.path@ f.path_len@ live-path str-text live-path-a @ live-path-n @ s= if f ret end
                end
            end
        end
    end
    0
end

# The text of a file of the program's as it was embedded (0 0: none).
[* | file:File] -> [*, text:any | n:int]
word live-raw
    let f:File in
        live-files@ @ for i in
            i live-embed
            let q:LiveFile in
                q.path@ q.path_len@ f.path@ f.path_len@ live-path str-text s= if q.text@ q.text_len@ ret end
            end
        end
    end
    0 0
end

# ns-rename-file, the names of the program's file it is a part of (0: none)
# known too: the private words of the file it does not define itself.
[*, start:any, end:any | file:File] -> [*, start:any | end:any]
word live-rename-file
    let s e old in
        s e raw-texts e! s!
        old if old live-raw else 0 0 end
        let ra rn in
            rn 0 == if s e ns-rename-file ret end
            rn e s - + 1 + ct-alloc
            let b in
                ra b rn copy-bytes
                b rn + '\n' u8!
                s b rn + 1 + e s - copy-bytes
                b rn + 1 + e + s -
                let be in
                    ns-nskip 0 !
                    b be ns-names
                    file @ let f:File in f.dev@ f.ino@ f.path@ f.path_len@ end ns-prefixes
                    b be ns-only-scan or
                    ns-nskip 0 !
                    s e ns-only-scan drop
                    if s e ns-rename-text else s e end
                end
            end
        end
    end
end

# The text sent, compiled as a part of its file: the file's private names
# and its alias are the text's.
[*] -> [*]
word live-compile-text
    live-file-of nfiles @ files entry
    let old:File rec:File in
        live-path-a @ rec.path! live-path-n @ rec.path_len!
        old if old.dev@ else 0 end rec.dev!
        old if old.ino@ else 0 end rec.ino!
        old if old.alias@ else 0 end rec.alias!
        old if old.alias_len@ else 0 end rec.alias_len!
        own-c nfiles @ + 0 u8!
        nfiles nfiles @ 1 + !
        src-free @ 0 u8! src-free src-free @ 1 + !
        src-free @
        let start in
            # (its lines numbered as the file's)
            live-line @ 1 - 0 max for src-free @ '\n' u8! src-free src-free @ 1 + ! end
            live-text @ src-free @ live-text-n @ copy-bytes
            src-free src-free @ live-text-n @ + !
            src-free @ rec.end! start rec.start! rec file-raw-none
            file rec !
            alias rec.alias@ ! alias-len rec.alias_len@ !
            start src-free @ old live-rename-file drop
            alias-len 0 !
            let s2 in
                src-free @ rec.end! s2 rec.start!
                cur s2 ! src-end src-free @ ! lineno 1 ! mfloor mdepth @ !
                s2 ow-forget
                rec s2 compile-source-nested
            end
            file 0 !
            pl-base
        end
    end
    dg-errs @ 0 > if dg-finish end
end

# The definition of its name before the text (0: none).
[* | entry:Entry] -> [* | entry:Entry]
word live-older
    let e:Entry in
        e.next@
        let p:Entry in
            while p do
                p.name@ p.name_len@ e.name@ e.name_len@ s= if p entry-no text-floor @ < if p ret end end
                p.next@ p!
            end
        end
    end
    0
end

# The cells it takes and leaves, as the check found them, else as its
# comment says (-1 -1: not known).
[* | entry:Entry] -> [*, taken:any | left:any]
word live-cells
    let e in
        e fx-found over 0 < if
            2drop e fx-declared
            let k net needs in k 1 == if needs needs net + else -1 -1 end end
        end
    end
end

# The text's words in force, with what they replace.
[*] -> [*]
word live-collect
    live-new nwords @ text-floor @ - 1 max LiveWord.size * ct-alloc !
    live-new-n 0 !
    nwords @ text-floor @ - for i in
        dict text-floor @ i + Entry.[]
        let e:Entry in
            e.name@ e.name_len@ find-name e == if
                live-new-n @ live-word
                e live-older
                let q:LiveWord old in
                    e q.entry! old q.old! 0 q.cell!
                    old if old live-cells else 0 0 end q.outs! q.ins!
                    # (the checks take a name at its first definition, with
                    # none counted before it)
                    0 e.before!
                    live-new-n live-new-n @ 1 + !
                end
            end
        end
    end
end

# One side of an effect of n cells, a letter each: [*], [* | a], [*, a | b], ...
# (more than 26: `any` each).
[* | n:int] -> [*]
word tb-side
    let n in
        "[*" tb-append
        n for i in
            i n 1 - == if " | " else ", " end tb-append
            n 26 > if "any" tb-append else 'a' i + tb-byte end
        end
        ']' tb-byte
    end
end

[*, taken:any | left:any] -> [*]
word tb-effect
    let i o in
        i 0 < if "an effect that is not known" tb-append ret end
        i tb-side " -> " tb-append
        o 0 max tb-side
        o 0 < if " (does not return)" tb-append end
    end
end

# The word before the place (a text's, a NUL before it) is struct, cstruct
# or cunion: a struct's name is there.
[* | place:any] -> [* | bool]
word struct-name-at?
    let p in
        while p 1 - u8@ c-space? do -1 p+! end
        p 6 - 6 "struct" s= p 6 - 6 "cunion" s= or
    end
end

# A word a struct, cstruct or cunion made.
[* | entry:Entry] -> [* | bool]
word live-struct-made?
    lw-rec dup Def.at@ swap Def.shown@ dup rot == if drop 0 ret end
    dup if struct-name-at? end
end

# Its text is another one (one not known is, but a word made by a macro or
# compile-time code has none: 0).
[*, new:Entry | old:Entry] -> [* | bool]
word live-changed?
    over lw-rec dup Def.at@ swap Def.shown@ == -rot
    def-source swap def-source
    let written a b in
        a 0 == b 0 == or if written ret end
        a str-text b str-text s= not
    end
end

# The word takes and leaves what the one it replaces does: the code calling
# it was compiled for that.
[* | q:LiveWord] -> [*]
word live-check-effect
    let q:LiveWord in
        q.entry@ live-cells
        let i o in
            i q.ins@ == o q.outs@ == and not if
                ct-tb-n @
                "live: '" tb-append q.entry@ dup Entry.name@ swap Entry.name_len@ fx-source-name tb-append "' was " tb-append
                q.ins@ q.outs@ tb-effect ", not " tb-append i o tb-effect
                q.entry@ live-at
                live-refuse ret
            end
        end
        q.old@ fx-rdecl fx-rok @ fx-rin @ fx-rout @
        q.entry@ fx-rdecl
        let ok ri ro in
            fx-rok @ if ok if fx-rin @ ri == fx-rout @ ro == and else fx-rin @ fx-rout @ == end
            elif ok if ri ro == else 1 end
            not if
                ct-tb-n @
                "live: '" tb-append q.entry@ dup Entry.name@ swap Entry.name_len@ fx-source-name tb-append
                "' had another effect on the return stack" tb-append
                q.entry@ live-at
                live-refuse
            end
        end
    end
end

# A definition of the text that replaces one.
[* | q:LiveWord] -> [*]
word live-check-word
    dup LiveWord.old@
    let q:LiveWord old:Entry in
        old 0 == if ret end
        q.entry@ live-struct-made? if ret end
        old lw-rec Def.file@ dup if own-file? end not if
            # (the text of an enum, a macro of the stdlib's: its words too)
            q.entry@ lw-rec Def.file@ dup if own-file? end if
                ct-tb-n @
                "live: '" tb-append q.entry@ dup Entry.name@ swap Entry.name_len@ tb-append
                "' is not a word of the program's own files: only those can be replaced" tb-append
                q.entry@ live-at
                live-refuse
            end
            ret
        end
        # (compile-time code and constants have none)
        old ct-def? if ret end
        q.entry@ ct-def? if ret end
        old.kind@ 1 == if
            q.entry@ Entry.kind@ 1 == if
                old.body@ old.body_n@ q.entry@ dup Entry.body@ swap Entry.body_n@ s= not if
                    ct-tb-n @
                    "live: warning: the constant '" tb-append q.entry@ dup Entry.name@ swap Entry.name_len@ tb-append
                    "' has another value now: the words not sent keep the old one\n" tb-append
                    live-say
                end
            end
            ret
        end
        q live-check-effect
        q.entry@ old live-changed? if
            old.flags@ 128 band 0 != if
                ct-tb-n @
                "live: warning: '" tb-append q.entry@ dup Entry.name@ swap Entry.name_len@ fx-source-name tb-append
                "' was inline: the words it was copied into keep the old code\n" tb-append
                live-say
            end
            q.entry@ dup Entry.name@ swap Entry.name_len@ "main" s= if
                "live: warning: 'main' is running: its new code would run when it is called again\n" 2 -rot write-all
            end
        end
    end
end

# The text's words that differ from those they replace (same 0), or do not.
[* | same:any] -> [*]
word live-check-words
    let same in
        live-new-n @ for i in
            i live-word
            let q:LiveWord in
                q.old@ and-if q.entry@ q.old@ live-changed? not end same == if q live-check-word end
            end
        end
    end
end

[*, field:FieldRec | field:FieldRec] -> [* | bool]
word live-same-field?
    let a:FieldRec b:FieldRec in
        a.name@ a.name_len@ b.name@ b.name_len@ s=
        a.off@ b.off@ == and
        a.bytes@ b.bytes@ == and
        a.access@ b.access@ == and
        a.count@ b.count@ == and
        a.struct@ 0 != b.struct@ 0 != == and
    end
end

[*, struct:StructRec | struct:StructRec] -> [* | bool]
word live-same-layout?
    let a:StructRec b:StructRec in
        a.bytes@ b.bytes@ == a.align@ b.align@ == and a.form@ b.form@ == and a.count@ b.count@ == and
        not if 0 ret end
        a.count@ for i in
            a.first@ i + sf-ent b.first@ i + sf-ent live-same-field? not if 0 ret end
        end
        1
    end
end

# The text's structs (from the id on) that the program has: laid out as the
# running code reads them.
[* | from:any] -> [*]
word live-check-structs
    let from in
        sr-n @ from - 0 max for i in
            from i + sr-ent
            let s:StructRec in
                s.prev@
                let p in
                    while p do
                        p 1 - sr-ent
                        let o:StructRec in
                            o.name@ o.name_len@ s.name@ s.name_len@ s= if
                                o s live-same-layout? not if
                                    ct-tb-n @
                                    "live: the layout of struct '" tb-append s.name@ s.name_len@ tb-append
                                    "' is not the running program's: build it again" tb-append
                                    s.file@ if
                                        "\n  --> " tb-append s.file@ file-abs-path str-text tb-append
                                        ":" tb-append s.line@ tb-dec ":1" tb-append
                                    end
                                    live-refuse
                                end
                                break
                            end
                            o.prev@ p!
                        end
                    end
                end
            end
        end
    end
end

# The memory the text declares under a label the program has: as much as the
# program's (the program's is used, with what it holds).
[*] -> [*]
word live-check-room
    ct-bss ct-bss-n @
    let b n in
        m-ctbss @
        let i in
            while i n < do
                i
                let e in
                    while e n < and-if b e + u8@ '\n' != end do 1 e+! end
                    b i + e i -
                    let l k in
                        l k ':' index_of_byte
                        let c in
                            c 0 > if
                                b m-ctbss @ l c 1 + live-line-of
                                let ol ok in
                                    ok 0 > if
                                        ol ok l k s= not if
                                            ct-tb-n @
                                            "live: '" tb-append l c tb-append
                                            "' has another size in the running program: build it again" tb-append
                                            live-refuse
                                        end
                                    end
                                end
                            end
                        end
                    end
                    e 1 + i!
                end
            end
        end
    end
end

# The text's line that starts with the label (0 0: none).
[*, text:any, n:int, label:any | label_n:any] -> [*, line:any | line_n:any]
word live-line-of
    let t n a k in
        0
        let i in
            while i n < do
                i
                let e in
                    while e n < and-if t e + u8@ '\n' != end do 1 e+! end
                    e i - k >= if t i + k a k s= if t i + e i - ret end end
                    e 1 + i!
                end
            end
        end
    end
    0 0
end

# The words that replace one taken as reached, so that one using a
# compile-only word is an error.
[*] -> [*]
word live-reach
    top-cnt 0 !
    live-new-n @ for i in
        i live-word
        let q:LiveWord in
            q.entry@ ct-def? q.entry@ Entry.kind@ 1 == or q.old@ 0 == or if else
                top-list @ top-cnt @ 8 * + q.entry@ !
                top-cnt top-cnt @ 1 + !
            end
        end
    end
    ev-reach top-cnt 0 !
    ev-check-taints
end

# The text's words' code labels made v_NAME; one new to the program gets a
# cell of its own.
[*] -> [*]
word live-text-stubs
    live-new-n @ for i in
        i live-word
        let q:LiveWord in
            q.entry@ live-own? if
                ct-tb-n @
                let s in
                    "lv_" tb-append q.entry@ live-rename tb-append
                    s tb-take
                    let v in
                        v str-text st-find nip not if v str-text 3 - swap 3 + swap live-stub end
                        # (kept: its label is gone once the code is placed)
                        v q.cell!
                    end
                end
            end
        end
    end
end

# The text compiled, checked and in force: how many of its words are.
[*] -> [* | n:int]
word live-body
    live-bad 0 !
    top-cnt 0 !
    ndefs base-ndefs @ !
    pushed -1 !
    rc-ns 0 ! rc-from nwords @ !
    dg-emit 0 !
    sr-n @
    let structs in
        "default rel" say
        "section .text" say
        fv-done fv-n @ !
        live-compile-text
        tail-quiet 1 !
        compile-tail
        fv-nv @ if fv-define end
        dg-errs @ 0 > if dg-finish end
        top-form-check
        dg-errs @ 0 > if dg-finish end
        match-late-check
        # (the names nothing defines first: a word using one has no effect)
        0 ev-check-refs
        dg-errs @ 0 > if dg-finish end
        eval-read
        live-collect
        dg-n @ dg-errs @ dg-warns @
        let dn de dw in
            # (a word's callers are told of by the effect it had)
            fx-told rc-from @ !
            stack-checks
            fx-told 0 !
            # (those written otherwise first: a word that is as it was is
            # refused only for what it calls)
            0 live-check-words
            live-bad @ 0 == if 1 live-check-words end
            structs live-check-structs
            live-check-room
            # (a refusal says why; the callers' errors would only follow it)
            live-bad @ if dg-n dn ! dg-errs de ! dg-warns dw ! 1 exit end
        end
    end
    dg-errs @ 0 > if dg-finish end
    live-reach
    dg-errs @ 0 > if dg-finish end
    dg-n 0 ! dg-warns 0 !
    m-on @ rc-assemble-at rc-off 0 !
    text-floor @ rename-labels-from
    live-text-stubs
    put-err-exits
    ev-epilogue
    ev-place drop
    ev-commit
    live-apply
end

# The cells changed: each word's new code in force; told on stderr.
[*] -> [* | n:int]
word live-apply
    0
    live-new-n @ for i in
        i live-word
        let q:LiveWord in
            q.cell@ if
                q.cell@ str-text st-find
                q.cell@ str-text 1 - swap 1 + swap st-find
                let cell ok code ok2 in
                    ok ok2 and if
                        cell code !
                        1 +
                        q.old@ 0 == if "live: new word '" 1 elif q.entry@ q.old@ live-changed? if "live: replaced '" 1 else 0 0 0 end
                        if
                            ct-tb-n @ -rot tb-append
                            q.entry@ live-struct-made? if ct-tb-n swap ! else
                                q.entry@ dup Entry.name@ swap Entry.name_len@ fx-source-name tb-append "'\n" tb-append live-say
                            end
                        else 2drop end
                    end
                end
            end
        end
    end
end

[*] -> [* | any]
word live-again tl-file 0 ! stack-checks dg-n 0 ! dg-errs 0 ! dg-warns 0 ! 0 end

# What l2s_live_patch is given.
struct LiveRequest
    field text ptr
    field text_len int
    field path ptr
    field path_len int
    field line int          # the line of the text's first character
end

# The text of the request taken into the program: 0 when its words are in
# force.  What there is to say is on stderr.
[* | req:LiveRequest] -> [* | status:any]
word livepatch
    let req:LiveRequest in
        live-dead @ if "live: the program's own text could not be read: build it again\n" 2 -rot write-all 1 ret end
        live-ctx @ 0 == if
            live-ctx ctx-block-new !
            live-ctx @ ctx-switch
            &live-first-body live-run not if live-dead 1 ! 0 ctx-switch 1 ret end
        else
            live-ctx @ ctx-switch
        end
        live-text req.text@ ! live-text-n req.text_len@ !
        # (<repl> is no file: /<repl>, a name none has, taken as the program's
        # own)
        req.path@ req.path_len@ over u8@ '<' == if
            ct-tb-n @ -rot '/' tb-byte tb-append tb-take
        else live-path end
        str-text live-path-n swap ! live-path-a swap !
        live-line req.line@ !
        CtMarks.size halloc as CtMarks
        let marks:CtMarks in
        marks ct-marks
        ev-mark
        last-def 0 ! last-entry 0 !
        ev-before
        &live-body live-run
        let b ok in
            ok not if
                ev-rollback
                b ev-before-back
                # (the compile-time words an error left)
                marks ct-back
                # (the effects of the words in force, found again)
                &live-again live-run drop
            end
            b hfree marks hfree
            0 ctx-switch
            ok if 0 else 1 end
        end
        end
    end
end

# livepatch, from the entry (depth counted, as cevalc).
[*, req:any | any] -> [* | status:any]
word livepatchc
    drop
    ev-depth ev-depth @ 1 + !
    livepatch
    ev-depth ev-depth @ 1 - !
end

# l2s_live_patch: stdlib/live.sl's word: ( req -- status )
[*] -> [*]
preserve :asm live-entries-asm {
    ret
global l2s_live_patch:function
l2s_live_patch:
    mov rsi, [r12]
    xor edx, edx
    lea rdi, [rel w_livepatchc]
    call l2s_lcall
    mov [r12], rax
    ret
}
;
