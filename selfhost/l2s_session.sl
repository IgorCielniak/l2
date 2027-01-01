# Of l2s.sl, the compiler: a session of the REPL in a file, and a program made of one
# (:save, :open, :build), as an image of l2s's memory (l2s_image.sl).

# ---- The arguments and the environment ---------------------------------------

# argc, argv and envp in the session's code: the program's name, the arguments
# after --, the environment.
[* | env:ptr] -> [*]
word im-session-args
    asm-init
    ct-args-cells @
    let env cells in
        # (-- itself is where the name goes)
        run-from @ if argc run-from @ - 1 + argv run-from @ 1 - 8 * + else 1 argv end
        let n av in
            n av env im-args
            let block in
                run-from @ if argv @ block swap ! end
                cells n ! cells 8 + block !
            end
        end
    end
end

# The environment after those arguments, made by im-args, as zeros.
[*, n:int | av:ptr] -> [*]
word im-forget-env
    swap 1 + 8 * +
    let env in
        while env @ do
            env @ dup strlen 0 fill-bytes
            env 0 ! 8 env+!
        end
        8 env+!
        while env @ do env 0 ! env 8 + 0 ! 16 env+! end
    end
end

# In the image's memory: the session's prompt, or the program's word.
[* | head:ImageHead] -> [*]
word im-resume
    let h:ImageHead in
        h im-handlers-back
        h.own@ im-own! h.own_end@ im-own-end!
        h.argv@ h.argc@ 1 + 8 * +
        let env in
            h.kind@ 2 == if
                h.argc@ h.argv@ im-set-args
                ct-args-cells @ dup h.argc@ ! 8 + h.argv@ !
                h.entry@ h h.bytes@ syscall.munmap drop im-run
            end
            argc argc argv env im-args im-set-args
            env im-session-args
        end
        im-own-dirs
        im-prompt
        im-note-fds h im-hold-fds
        h.nfds@
        h h.bytes@ syscall.munmap drop
        im-told
    end
    repl-loop
end

# A program's word run on the stack the session left; what it leaves on it is
# the exit status, as a main's.
[* | entry:Entry] -> [*]
word im-run
    ct-sp@
    let e before in
        e repl-call
        ct-sp@ before > if ct-sp@ Value.size - Value.payload@ else 0 end exit
    end
end noreturn

# The standard library's directories, which are this l2s's: another machine may
# have them elsewhere, and the files read from there with them.
[*] -> [*]
word im-own-dirs
    nincs @ 0 incs entry
    let n own in
        own Text.at@ own Text.len@
        let a len in
            add-own-dirs
            nincs n !
            own Text.at@ own Text.len@ a len s= if ret end
            std-cache 8 im-blank
            nfiles @ for i in
                i files entry
                let f:File in
                    f.path_len@ len > and-if f.path@ len a len s= end if
                        ct-tb-n @
                        let s in
                            own Text.at@ own Text.len@ tb-append f.path@ len + f.path_len@ len - tb-append 0 tb-byte
                            s tb-take str-text 1 - f.path_len! f.path!
                        end
                        144 ct-alloc
                        let st in
                            f.path@ st syscall.newstat 0 == if st Stat.dev@ f.dev! st Stat.ino@ f.ino! end
                            st ct-give-back
                        end
                    end
                end
            end
        end
    end
end

# The session's record made again for this terminal, with what the session
# knows; the lines typed in it are the history when there is none here.
[*] -> [*]
word im-prompt
    rp@
    let old:ReplSession in
        rp-init
        rp@ old.line@
        let r:ReplSession lines in
            old.imports@ r.imports! old.loads@ r.loads! old.defs@ r.defs!
            old.editor@ r.editor! old.autostack@ r.autostack!
            r.line@ le_history_count 0 == if
                lines le_history_count for i in r.line@ lines i le_history_get le_history_add end
            end
            lines le_free
        end
    end
end

# What the session has, in words.
[*] -> [*, a:ptr | n:int]
word im-holds
    rp-defs-n @ rp-imports-n @ rp-loads-n @ rp-counts
    ct-sp@ ct-stack - 16 / ct-tb-n @
    let ca cn values s in
        ca cn tb-append
        s values "value" tb-rp-count
        values 0 > if " on the stack" tb-append end
        ct-tb-n @ s == if "nothing defined" tb-append end
        s tb-take str-text
    end
end

# The session goes on: what it has, and has not any more.
[* | nfds:int] -> [*]
word im-told
    let nfds in
        "\e[1m" "[repl] the saved session goes on: " im-holds "" rp-say-word
        nfds if "\e[2m" "[repl] the files it had open are closed: reading or writing them fails" rp-say end
    end
end

# An error before there is anything (exit 1).
[*, a:ptr, n:int, b:ptr, bn:int, c:ptr | cn:int] -> [*]
word im-die
    let a n b bn c cn in
        2 "l2s: " syscall.write drop
        2 a n syscall.write drop 2 b bn syscall.write drop 2 c cn syscall.write drop
        2 "\n" syscall.write drop
        1 exit
    end
end noreturn

# ---- :save, :open and :build -------------------------------------------------

# "[repl] cannot save FILE: WHY".
[*, what:ptr, wn:int, path:ptr, why:ptr | n:int] -> [*]
word im-cannot
    let wa wn p a n in
        ct-tb-n @
        let s in
            "[repl] cannot " tb-append wa wn tb-append ' ' tb-byte p dup strlen tb-append ": " tb-append a n tb-append
            "\e[31m" s tb-take str-text rp-say
        end
    end
end

# 2.4 MB, to ct-tb.
[* | bytes:int] -> [*]
word tb-im-size
    99999 + 100000 / dup 10 / tb-udec '.' tb-byte 10 % tb-udec " MB" tb-append
end

# A process that runs another program than l2s (the session's own do not, and
# one that has ended runs none).
[* | pid:int] -> [* | bool]
word im-other?
    ct-tb-n @ 8192 ct-alloc
    let pid s a in
        "/proc/" tb-append pid tb-udec "/exe" tb-append 0 tb-byte
        s tb-take str-text drop a 4096 syscall.readlink
        "/proc/self/exe\0" drop a 4096 + 4096 syscall.readlink
        let n k in n 0 > and-if a n a 4096 + k s= not end end
        a ct-give-back
    end
end

# How many programs that process, one of the session's, has started and that
# run.
[* | pid:int] -> [* | n:int]
word im-processes
    ct-tb-n @ 0
    let pid s n in
        "/proc/" tb-append pid tb-udec "/task/" tb-append pid tb-udec "/children" tb-append 0 tb-byte
        s tb-take str-text drop 0 0 syscall.open
        let fd in
            fd 0 < if 0 ret end
            4096 ct-alloc
            let buf in
                fd buf 4095 syscall.read drop fd syscall.close drop
                while buf u8@ do
                    buf 0
                    while over u8@ '0' >= do 10 * over u8@ + '0' - swap 1 + swap end
                    let next kid in
                        kid im-other? if 1 n+! end
                        next while dup u8@ ' ' == do 1 + end buf!
                    end
                end
            end
        end
        n
    end
end

# What of the session cannot be in a file.
[*] -> [*, a:ptr | n:int]
word im-lost
    ct-tb-n @ 0
    let s nfds in
        rp-mark@ if "the marks" tb-append end
        rp@ ReplSession.pid@ if ct-tb-n @ s > if ", " tb-append end "the program attached to" tb-append end
        syscall.getpid im-processes rp-top @ dup 0 != over syscall.getpid != and if im-processes else drop 0 end +
        ct-tb-n @ s > over 0 > and if ", " tb-append end
        dup 0 > if ct-tb-n @ swap "running program" tb-rp-count else drop end
        IM-MAX-FD for i in
            # (not one that holds the place of a file an image had)
            i im-fd-opened? and-if i 3 0 syscall.fcntl 0x200000 band 0 == end if
                nfds 0 == if ct-tb-n @ s > if ", " tb-append end "open files: " else ", " end tb-append
                1 nfds+!
                i tb-udec
                ct-tb-n @
                let q in
                    "/proc/self/fd/" tb-append i tb-udec 0 tb-byte
                    4096 ct-alloc
                    let buf in
                        ct-tb q + buf 4096 syscall.readlink
                        let n in
                            ct-tb-n q !
                            n 0 > if " (" tb-append buf n tb-append ')' tb-byte end
                        end
                    end
                end
            end
        end
        s tb-take str-text
    end
end

# This process, a copy of the prompt's, written to the file, under the name new
# until it is whole (0: done; else 1, and what is wrong is told).
[*, path:ptr, new:ptr, kind:int | entry:Entry] -> [*]
word im-child
    let path new kind e in
        kind 2 == if "build" else "save" end
        kind im-start
        let what wn o:ImageOut in
            o 0 == if what wn path "no memory" im-cannot 1 exit end
            new 0x800c1 kind 2 == if 511 else 384 end syscall.open
            let fd in
                fd 0 < if what wn path fd strerror im-cannot 1 exit end
                o.head.addr
                let h:ImageHead in
                    h im-handlers
                    e h.entry!
                    0 rp-top! 0 rp-head! 0 rp-prev! 0 rp-dying! 0 rp-back! 0 rp-mark!
                    cth-pid 0 !
                    rp@ 0 ReplSession.pid!
                    argc argv im-forget-env
                    ct-args-cells @ dup @ swap 8 + @ im-forget-env
                    kind 1 == if im-exe-sum h.exe! end
                end
                o.failed@ 0 == if
                    kind 2 == if fd im-put-exe im-strip else 0 end
                    o.failed@ 0 == if fd swap im-write else drop o.failed@ end
                else
                    o.failed@
                end
                let failed in
                    failed 0 == if fd syscall.fsync drop new path syscall.rename dup 0 < if 0 swap - else drop 0 end failed! end
                    failed if what wn path failed strerror im-cannot 1 exit end
                end
            end
        end
    end
    0 exit
end noreturn

# l2s's executable to the file, with where the image after it is.
[* | fd:int] -> [* | base:int]
word im-put-exe
    im-exe
    let fd a n in
        n 0 == if im-out@ 2 ImageOut.failed! 0 ret end
        n 4095 + -4096 band 0
        let base done in
            # (where l2s_image is in it: by the program headers)
            a 56 + u16@ for i in
                a a 32 + @ + i 56 * +
                let part in
                    im-at part 16 + @ -
                    let off in
                        part u32@ 1 == off 0 >= and off part 32 + @ < and if a part 8 + @ + off + base ! 1 done! end
                    end
                end
            end
            done 0 == if im-out@ 8 ImageOut.failed! 0 ret end
            0
            let at:int in
                while at n < do
                    fd a at + n at - syscall.write
                    dup 0 <= if 0 swap - 28 max im-out@ swap ImageOut.failed! 0 ret end
                    at+!
                end
            end
            a n 8 + syscall.munmap drop
            base
        end
    end
end

# The session written to the file by a copy of this process (0: it was not).
[*, path:ptr, kind:int | entry:Entry] -> [* | bytes:int]
word im-file
    let path kind e in
        ct-tb-n @
        let s in
            path dup strlen tb-append '.' tb-byte syscall.getpid tb-udec ".tmp" tb-append 0 tb-byte
            s tb-take str-text drop
        end
        syscall.fork
        let new pid in
            pid 0 == if path new kind e im-child end
            pid 0 < if kind 2 == if "build" else "save" end path pid strerror im-cannot 0 ret end
            pid rp-wait 0 != if new syscall.unlink drop 0 ret end
        end
        path im-size
    end
end

# A file's size (0: none).
[* | path:ptr] -> [* | bytes:int]
word im-size
    144 ct-alloc
    let p st in p st syscall.newstat 0 == if st Stat.size@ else 0 end st ct-give-back end
end

# :save FILE.
[*, a:ptr | n:int] -> [*]
word rp-save
    let a n in
        n 0 == if "\e[31m" "[repl] usage: :save <file>" rp-say ret end
        a n c-copy
        let p in
            a n im-source-name? if "save" p "a name ending in .sl is a source's" im-cannot ret end
            p im-size 0 > and-if p im-session? not end if
                "save" p "it is there already and is no saved session" im-cannot ret
            end
            im-lost
            let la ln in
                p 1 0 im-file
                let bytes in
                    bytes 0 == if ret end
                    ct-tb-n @
                    let s in
                        a n tb-append " (" tb-append bytes tb-im-size "): " tb-append im-holds tb-append
                        "\e[2m" "[repl] saved to " s tb-take str-text "" rp-say-word
                    end
                end
                ln if "\e[2m" "[repl] not in the file: " la ln "" rp-say-word end
            end
        end
    end
end

# :open FILE: l2s starts again with it, when it is whole and this l2s's.
[*, a:ptr | n:int] -> [*]
word rp-open
    let a n in
        n 0 == if "\e[31m" "[repl] usage: :open <file>" rp-say ret end
        a n c-copy
        let p in
            p 0 im-load
            let h:ImageHead why wn in
                h 0 == if "open" p why wn im-cannot ret end
                h h.bytes@ syscall.munmap drop
            end
        end
        "L2_REPL_OPEN" a n rp-restart
    end
end

# Every word the entry calls is defined, and those that it calls in turn: the
# program would find out only when it comes there.  Their code is made now, so
# an error in one is told here.  (The standard library's own are not followed.)
[*, path:ptr | entry:Entry] -> [* | ok:bool]
word im-complete?
    nwords @ zero-pages
    nwords @ 8 * zero-pages 0 1
    let p e:Entry seen list i n in
        list e !
        seen e entry-no + 1 u8!
        while i n < do
            list i 8 * + @ e!
            1 i+!
            e.asmtext@ 0 == e.ct@ 0 != and and-if e.ct@ CtBody.file@ file-stdlib? not end if
                e rw-freeze
                e.ct@ CtBody.code@
                let cd:CgCode in
                    cd if cd.count@ else 0 end for k in
                        k cd.ops[] op-val
                        let op arg in
                            op 26 == if
                                arg as StrRec str-text im-known? not if
                                    ct-tb-n @
                                    let s in
                                        e.name@ e.name_len@ tb-append " calls '" tb-append arg as StrRec str-text tb-append "', which is not defined" tb-append
                                        "build" p s tb-take str-text im-cannot
                                    end
                                    0 ret
                                end
                            end
                            op 3 == op 25 == or if
                                # (as ct-resolve: the one of its name now)
                                arg 0xffffffff band dict +
                                dup Entry.seen@ 0 == if dup Entry.name@ over Entry.name_len@ find-name dup if nip else drop end end
                                dict -
                                let at in
                                    at 0 >= at nwords @ Entry.size * < and if
                                        seen at Entry.size / + u8@ 0 == if
                                            seen at Entry.size / + 1 u8!
                                            list n 8 * + dict at + !
                                            1 n+!
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    1
end

# Compile-time code finds a word of that name (see ct-late).
[*, a:ptr | n:int] -> [* | bool]
word im-known?
    let a n in
        n 1 > and-if a u8@ '&' == end if 1 a+! -1 n+! end
        a n find-name 0 != a n ct-builtin-id 0 != or a n sw-late 0 != or a n tail-late or
    end
end

# :build FILE [WORD]: a program of the session as it is, that runs the word
# (main).
[*, a:ptr | n:int] -> [*]
word rp-build
    2dup rp-first-token
    let a n fa fn in
        fn 0 == if "\e[31m" "[repl] usage: :build <file> [word]" rp-say ret end
        fa fn + a n + fa fn + - rp-first-token
        dup 0 == if 2drop "main" end
        fa fn c-copy
        let wa wn p in
            fa fn im-source-name? if "build" p "a name ending in .sl is a source's" im-cannot ret end
            wa wn find-name
            let e:Entry in
                e 0 == if wa wn rp-not-found ret end
                e.kind@ 5 == e.kind@ 7 == or if "build" p "the program starts at a word, not a macro or an extern" im-cannot ret end
                p e im-complete? not if ret end
                p 2 e im-file
                let bytes in
                    bytes 0 == if ret end
                    ct-tb-n @
                    let s in
                        fa fn tb-append " (" tb-append bytes tb-im-size "): it starts at " tb-append wa wn tb-append
                        "\e[2m" "[repl] built " s tb-take str-text "" rp-say-word
                    end
                end
            end
        end
    end
end

# What a program does not need and nobody should find in it: the lines typed
# that define nothing, the session's record and history, this machine's
# directories.  (A definition's text stays: what compile-time code calls is
# compiled from it when it is first called.)
[*] -> [*]
word im-strip
    im-strip-lines
    im-strip-session
    im-strip-paths
    argc for i in argv i 8 * + @ dup strlen im-blank end
    ct-args-cells @
    let cells in cells @ for i in cells 8 + @ i 8 * + @ dup strlen im-blank end end
    # (texts being made: none)
    ct-tb 0x4000000 4095 - 4 syscall.madvise drop
end

[*, a:ptr | n:int] -> [*]
inline word im-blank 0 fill-bytes end

# The texts of the inputs that nothing is compiled from: not those a word, a
# quotation or a macro is in, but a line's own run word.
[*] -> [*]
word im-strip-lines
    nfiles @ zero-pages
    let kept in
        nwords @ for i in
            dict i Entry.[]
            let e:Entry in
                e.name@ e.name_len@ "__l2s_top_" starts_with? not if
                    kept e.name@ im-keep
                    kept e.asmtext@ dup if str-text drop end im-keep
                    e.kind@ 1 == e.kind@ 5 == or if kept e.body@ im-keep end
                    e.ct@ if kept e.ct@ CtBody.start@ im-keep end
                end
            end
        end
        nfiles @ for i in
            i files entry
            let f:File in
                f.path@ f.path_len@ "<repl>" s= kept i + u8@ 0 == and if f.start@ f.end@ f.start@ - im-blank end
            end
        end
    end
end

# The file whose text a is in is kept.
[*, kept:ptr | a:ptr] -> [*]
word im-keep
    let kept a in
        a srcbuf >= a src-free @ < and if
            a addr-file dup if files - File.size / kept + 1 u8! else drop end
        end
    end
end

# The session's record: the lines, the history, the editor's name.
[*] -> [*]
word im-strip-session
    rp@
    let r:ReplSession in
        3 for k in
            r k 8 * + @
            let l:CtList in
                l.count@ for i in l i list-text im-blank end
            end
        end
        r.editor@ str-text im-blank
        r.note@ dup if str-text im-blank else drop end
        r.path@ dup strlen im-blank
        r.line@
        let le in
            le le_history_count for i in le i le_history_get im-blank end
            le le_free
        end
    end
    # (of the input's table the pages it used, but its first, which says how
    # large it is)
    rp-input @ dup if
        dup 4095 + -4096 band
        let from page in from page from - im-blank page 0x200000 4 syscall.madvise drop end
    else
        drop
    end
end

# Files under the names they have in their directories (the standard library's:
# stdlib/NAME), and no directories to look in.
[*] -> [*]
word im-strip-paths
    in-path 0 !
    0 incs entry text-of
    let own on in
        nfiles @ for i in
            i files entry
            let f:File in
                f.path@ f.path_len@
                let a n in
                    # (what another file of that path left)
                    while n 0 > and-if a u8@ 0 == end do 1 a+! -1 n+! end
                    n on 7 + > and-if a on own on s= a on + 7 "stdlib/" s= and end if on else a n "/" last_index_of 1 + end
                    let k in
                        a k + f.path! n k - f.path_len!
                        k 0 > k on != and if a k a k + n k - im-hide end
                    end
                end
            end
        end
        nincs @ for i in
            i incs entry
            let t:Text in t.at@ own != if t.at@ t.len@ 0 0 im-hide end 0 t.len! end
        end
        own on 0 0 im-hide
    end
    nincs 0 !
    std-cache @ if std-cache @ str-text im-blank end
    std-cache 8 im-blank
end

# A directory taken out of the texts l2s keeps, where that name comes after it
# (none: wherever it is).
[*, dir:ptr, dn:int, name:ptr | n:int] -> [*]
word im-hide
    let a dn b n in
        dn 1 <= if ret end
        0 dn n + 3 0x22 -1 0 syscall.mmap
        let what in
            a what dn copy-bytes b what dn + n copy-bytes
            pool pool-free @ what dn n im-hide-in
            ct-heap ct-free @ what dn n im-hide-in
            what dn n + syscall.munmap drop
        end
    end
end

[*, from:ptr, to:ptr, what:ptr, dn:int | n:int] -> [*]
word im-hide-in
    let from to what dn n in
        dn n +
        let len in
            what u8@
            let first in
                while from len + to <= do
                    from u8@ first == and-if from len what len s= end if from dn im-blank end
                    1 from+!
                end
            end
        end
    end
end

# l2s starts: an image it has (a program), or that it is asked to open
# (--repl FILE, :open's L2_REPL_OPEN), taken before anything else is mapped.
[*] -> [*]
word im-begin
    im-at @ if
        im-tried
        "/proc/self/exe\0" drop im-at @ im-load
        let h why n in
            h if h im-enter im-again "its memory's place is taken" n! why! end
            "this program cannot start: " why n "" im-die
        end
    end
    0 0
    let repl source in
        argc 1 - 0 max for i in
            argv i 1 + 8 * + @
            let a in
                a dup strlen "--repl" s= if 1 repl! elif a u8@ '-' != if a source! end
            end
        end
        repl 0 == if ret end
        im-tried
        "L2_REPL_OPEN" oa-getenv
        let asked in
            asked if
                asked source!
            else
                source 0 == if ret end
                source dup strlen im-source-name? if ret end
                source im-session? not if ret end
                argc 3 != if
                    "a saved session has the options it was saved with: " source dup strlen " is opened with no others" im-die
                end
            end
            source 0 im-load
            let h why n in
                h if h im-enter im-again "its memory's place is taken" n! why! end
                asked not if source dup strlen ": " why n im-die end
                2 "l2s: " syscall.write drop 2 source dup strlen syscall.write drop 2 ": " syscall.write drop
                2 why n syscall.write drop 2 "\n" syscall.write drop
            end
        end
    end
end

# Goes on in the image; comes back when its addresses are not free.
[* | head:ImageHead] -> [*]
word im-enter
    im-aside
    dup 0 == if drop ret end
    dup argc ImageHead.argc! dup argv ImageHead.argv!
    dup im-maps not if drop ret end
    im-restore im-resume
end

# A file that cannot be a source's (a saved session, or bytes of 0 near its
# start), told with what to do.
[*, path:ptr | n:int] -> [* | bool]
word im-no-source?
    let a n in
        a n im-source-name? if 0 ret end
        a im-session? if
            "\e[31m" "[repl] " a n " is a saved session: :open goes on with it" rp-say-word 1 ret
        end
        a 0x80000 0 syscall.open
        let fd in
            fd 0 < if 0 ret end
            4096 ct-alloc
            let buf in
                buf fd buf 4096 syscall.read 0 max 0 index_of_byte 0 >=
                buf ct-give-back
            end
            fd syscall.close drop
        end
        dup if "\e[31m" "[repl] " a n " is no L2 source" rp-say-word end
    end
end
