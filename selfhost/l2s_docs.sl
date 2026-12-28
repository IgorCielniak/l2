# Of l2s.sl, the compiler, which imports this file in its place: --clean, --watch, --docs.

# ---- --clean: the temp directory removed -----------------------------------

# "[error] failed to remove PATH: REASON", exit 1.
[*, path:ptr | err:int] -> [*]
word clean-fail
    ecap-end
    ct-tb-n @
    let p e s in
        "[error] failed to remove " tb-append p dup strlen tb-append ": " tb-append
        0 e - errno-text tb-append '\n' tb-byte
        2 ct-tb s + ct-tb-n @ s - write-all
        1 exit
    end
end

# The path of a name in a directory (a C
# string).
[*, dir-path:ptr, name-addr:ptr | name-n:int] -> [* | path:ptr]
word path-in
    let d a n in
        d strlen
        let dn in
            dn n + 2 + ct-alloc
            let p in
                d p dn copy-bytes
                p dn + '/' u8!
                a p dn + 1 + n copy-bytes
                p dn + 1 + n + 0 u8!
                p
            end
        end
    end
end

# A directory (not followed through a link).
[* | path:ptr] -> [* | bool]
word lstat-dir?
    Stat.size ct-alloc
    let p st:Stat in
        p st syscall.newlstat 0 < if 0 ret end
        st.mode@ 0xf000 band 0x4000 ==
    end
end

# The names in the directory (strings), but . and ..
[* | path:ptr] -> [* | list:CtList]
word dir-names
    list-make
    let p l in
        p 0x10000 0 syscall.open
        dup 0 < if p swap clean-fail end
        32768 ct-alloc
        let fd buf in
            begin
                fd buf 32768 syscall.getdents64
                dup 0 < if p swap clean-fail end
                dup 0 == if drop break end
                0
                let got off in
                    while off got < do
                        buf off +
                        let d:DirEntry in
                            d.name.addr dup strlen
                            let na nn in
                                na nn "." s= na nn ".." s= or not if
                                    l 1 na nn ct-str list-push
                                end
                            end
                            d.size@ off+!
                        end
                    end
                end
            again
            fd syscall.close drop
        end
        l
    end
end

# The token is a macro, constant or immediate word: what it expands to
# or does makes the code (no op is logged for the call).
[*] -> [* | bool]
word tok-makes-no-op?
    tok @ u8@ is? ['"' | '\''] if 0 ret end
    find-local -1 != if 0 ret end
    control-word? if 0 ret end
    find-word
    let e in
        e 0 == if 0 ret end
        e Entry.kind@ is? [1 | 5 | 4] e Entry.flags@ 2 band 0 != or
    end
end

# Where a new --coverage point goes in the .covmap: after the last one, or
# for a match's guard, after the points before the match and its earlier
# guards' (a match's tests, guards with them, come first).
[*] -> [* | key:any]
word cv-key
    cv-gmode @ if
        cv-gk cv-gk @ 1 + !
        cv-gbase @ 20 shl cv-gk @ +
    else
        cv-n @ 20 shl
    end
end

# The point cv-n's code, as ct-program-point-code was given it, its number
# for each %.
[*] -> [*]
word put-point
    pt-code @ str-text 0 0
    let a n from i in
        while i n < do
            a i + u8@ '%' == if a from + i from - put "__l2_cv" put cv-n @ put-dec i 1 + from! end
            1 i+!
        end
        a from + n from - put
    end
end

# With points: one at each place of a word's code (the token's,
# when it changes), the place recorded for the .covmap.
[*] -> [*]
word cov-here
    opt-cov @ 0 == if ret end
    rc-st? if ret end
    ct-target @ cur-def @ 0 == or defining @ or if ret end
    tok-makes-no-op? if ret end
    cov-mark-tok
end

# cov-here's point, at the token, whatever makes the code.
[*] -> [*]
word cov-mark-tok
    # (a token an expansion made: where its text came from)
    cfg-place
    let p in
        p 47 shr p 1 47 shl 1 - band
    end
    let ln f in
        f 0 == if ret end
        cur-def @ cv-def @ == f cv-file @ == and ln cv-line @ == and pt-block @ not and not if
            0 pt-block! cv-def cur-def @ ! cv-file f ! cv-line ln !
            cv-tab @ 0 == if "cv-tab" grow-table cv-tab swap ! end
            cv-tab @ cv-n @ CoverPoint.[]
            let t:CoverPoint in
                f file-abs-path norm-path t.file!
                ln t.line!
                cur-def @ t.entry!
                cv-key t.key!
            end
            # (its byte's place given once the words main reaches are known)
            put-point
            cv-n cv-n @ 1 + !
        end
    end
end

# annotate-here for a token of ct-scope-on-exit's: at the place its text
# came from, as a defer's own.
[*] -> [*]
word annotate-origin
    tok @ addr-place
    let f a in
        f 0 == if ret end
        tok @ tok-line @
        let t l in
            tok a ! tok-line f a file-line-of !
            annotate-here
            tok t ! tok-line l !
            # (a macro's text put off)
            opt-debug @ lg-mute @ not and if dw-token end
        end
    end
end

# --annotate-asm: the source line of the token, as a comment before the
# code it makes, when the place changes (its path from the working directory
# when it is under it; none for compile-time code or text an expansion made).
[*] -> [*]
word annotate-here
    ct-target @ cur-def @ 0 == or defining @ or if ret end
    tok @ addr-file
    dup 0 == dfr-rep @ and if drop annotate-origin ret end
    let f:File in
        f 0 == if
            # (--debug: a macro's expansion, the lines of its body)
            opt-debug @ lg-mute @ not and if dw-token end
            ret
        end
        # (an inline word's lines count for coverage where it is copied)
        cov-here
        lg-mute @ if ret end
        # (--debug: nasm's %line for the debug information, at each token)
        opt-debug @ if
            # (a token of the source a macro was given: read again from the
            # expansion, whose lines tok-line has)
            f dw-path
            cur @ f.start@ >= cur @ f.end@ <= and if tok-line @ else f tok @ file-line-of end
            0 dw-seen dw-line
        end
        crl-on? if rc-st? not if crl-note-token end ret end
        # (a plain build's from its ops' places)
        # (2: --profile's, whose code outside words has no lines)
        opt-annot @ 1 band 0 == rc-st? or if ret end
        f an-file @ == tok-line @ an-line @ == and if ret end
        an-file f ! an-line tok-line @ !
        # (the line: from the token back and on to its ends)
        tok @ tok @
        while dup f.start@ > and-if dup 1 - u8@ '\n' != end do 1 - end
        swap
        while dup f.end@ < and-if dup u8@ '\n' != end do 1 + end
        over -
        let la ln in
            while ln 0 > and-if la u8@ is? [32 | 9] end do 1 la+! -1 ln+! end
            while ln 0 > and-if la ln + 1 - u8@ is? [32 | 9 | 13] end do -1 ln+! end
            ct-tb-n @
            let s in
                "    ; " tb-append
                f file-abs-path norm-path str-text
                256 ct-alloc
                let pa pn cw in
                    cw 256 syscall.getcwd 0 > if
                        cw dup strlen
                        let ca cn in
                            pn cn > and-if pa cn ca cn s= pa cn + u8@ '/' == and end if
                                cn 1 + pa+! pn cn - 1 - pn!
                            end
                        end
                    end
                    pa pn tb-append
                end
                ':' tb-byte tok-line @ tb-dec
                ln if "  " tb-append la ln tb-append end
                ct-tb s + ct-tb-n @ s - say
                ct-tb-n s !
            end
        end
    end
end

# A string of a list.
[*, list:CtList | i:int] -> [*, addr:ptr | n:int]
word list-text Value.size * swap CtList.items@ + Value.payload@ str-text end

# What the directory holds removed, then it.
[* | path:ptr] -> [*]
word rm-tree
    let p in
        p dir-names
        let l in
            l @ for
                l l @ r@ - list-text p rot rot path-in
                let q in
                    q lstat-dir? if q rm-tree else
                        q syscall.unlink dup 0 < if q swap clean-fail end drop
                    end
                end
            end
        end
        p syscall.rmdir dup 0 < if p swap clean-fail end drop
    end
end

# --clean [SOURCE] (source: a C string, 0 for none): the files compiles wrote
# in the temp directory removed (SOURCE's only, when given), nothing else.
[* | source:ptr] -> [*]
word clean-temp
    opt-tmp @ dup 0 == if drop "build" else dup strlen end
    let src d dn in
        src if in-path src ! input-stem else "" end
        let st stn in d dn st stn clean_temp exit end
    end
end

# ---- --watch: build again each time a followed file changes ---------------

# A C string of the bytes.
[*, a:ptr | n:int] -> [* | p:ptr]
word c-copy
    let a n in
        n 1 + ct-alloc
        let p in
            a p n copy-bytes
            p n + 0 u8!
            p
        end
    end
end

# The descriptor --watch gave the build (L2S_WATCH_FD), where it tells the
# files it embeds; -1: none (or another file has the number by now).
[*] -> [* | fd:int]
word watch-fd
    "L2S_WATCH_FD" oa-getenv dup 0 == if drop -1 ret end
    dup strlen dec-of
    let fd in
        fd statbuf syscall.fstat 0 < if -1 ret end
        # (a file with no name: the memfd)
        statbuf Stat.mode@ 0xf000 band 0x8000 == statbuf Stat.nlink@ 0 == and if fd else -1 end
    end
end

# The l2s executable (a C string) that runs l2s again (--watch's builds,
# the REPL's), whose commit --version prints and whose identity the build
# cache keeps: l2s's own (libl2s's, in a host, the tree's).
[*] -> [* | path:ptr]
word l2s-exe "/proc/self/exe" drop end

# --watch: the build (l2s again, without --watch), then again each time
# a followed file changes, until interrupted.
[*] -> [*]
word watch-run
    strlist_new l2s-exe dup strlen strlist_push
    argc 1 - for i in
        argv i 1 + 8 * + @ dup strlen
        let args:List(str) a n in args a n "--watch" streq not if a n strlist_push end end
    end
    in-path @ dup strlen
    strlist_new
    nincs @ 2 - 0 max for i in i 2 + incs entry text-of strlist_push end
    watch_build
end

# ---- --docs: the stdlib's documented words listed --------------------------

# A file's text (0 0: it cannot be read).
[* | path:ptr] -> [*, addr:ptr | n:int]
word file-read
    let p in
        p 0 0 syscall.open
        dup 0 < if drop 0 0 ret end
        bc-on @ if 'f' p bc-note-c end
        dup statbuf syscall.fstat drop
        statbuf Stat.size@ dup 1 + ct-alloc 0
        let fd size buf got in
            while got size < do
                fd buf got + size got - syscall.read
                dup 1 < if drop got size! else got+! end
            end
            fd syscall.close drop
            buf got
        end
    end
end

# The n records of size bytes at recs sorted, stably (a merge sort; le the records' order, by address).
[*, recs:ptr, n:int, size:int | le:ptr(x:any y:any -> bool)] -> [*]
word np-msort
    let recs n size le in
        n 2 < if ret end
        n size * halloc
        recs 1
        let tmp src w in
            while w n < do
                0
                let lo in
                    while lo n < do
                        lo w + n min lo w 2 * + n min
                        let mid hi in
                            lo mid lo
                            let i j k in
                                while k hi < do
                                    j hi >= or-if
                                        i mid < and-if
                                            src i size * + src j size * + le call
                                        end
                                    end
                                    if
                                        tmp k size * + src i size * + size memcpy 2drop 1 i+!
                                    else
                                        tmp k size * + src j size * + size memcpy 2drop 1 j+!
                                    end
                                    1 k+!
                                end
                            end
                        end
                        w 2 * lo+!
                    end
                end
                # (the merged run back where the next merge reads it)
                src tmp n size * memcpy 2drop
                w 2 * w!
            end
            tmp hfree
        end
    end
end

# The strings sorted (byte order).
[* | list:CtList] -> [*]
word sort-strings
    let l in
        l @ for
            l @ r@ -
            let i in
                while i 0 > and-if
                    l i list-text l i 1 - list-text strcmp 0 <
                end do
                    l CtList.items@ i Value.[]
                    let b:Value in
                        b.payload@ b Value.size - Value.payload@
                        b.payload! b Value.size - swap Value.payload!
                    end
                    -1 i+!
                end
            end
        end
    end
end

# The .sl files under the directory (paths) added.
[*, dir:ptr | list:CtList] -> [*]
word sl-files
    let d l in
        d dir-names
        let names in
            names @ for
                names names @ r@ - list-text
                let a n in
                    d a n path-in
                    let q in
                        q lstat-dir? if
                            q l sl-files
                        elif n 3 >= and-if a n + 3 - 3 ".sl" s= end if
                            l 1 q dup strlen ct-str list-push
                        end
                    end
                end
            end
        end
    end
end

# The state of --docs as it reads a file.
struct Docs
    field effect ptr        # the effect above the word
    field effect_len int    # (0: none)
    field doc int           # where the comment's lines start in ct-tb
    field above int         # an effect's lines have begun
    field open int          # its brackets not closed yet
    field shown int         # the entries shown
    field path ptr          # the file's
    field line int
    field query ptr
    field query_len int
end

# The line, its indent gone, cannot go on with an effect: it is empty, a
# comment or a definition (a [ before it was no effect's: a list's or a '[').
[*, row-addr:ptr | row-n:int] -> [* | bool]
word docs-no-effect?
    let a n in
        n 0 == if 1 ret end
        a u8@ '#' == a n "word " starts_with? or a n ":asm " starts_with? or
        a n "inline " starts_with? or a n "macro " starts_with? or a n "end" s= or
    end
end

# The line is one of an effect above a word.
[*, state:Docs, row-addr:ptr | row-n:int] -> [* | bool]
word docs-effect?
    let st:Docs a n in
        0
        let i in
            while i n < and-if a i + u8@ c-space? end do 1 i+! end
            st.open@ and-if a i + n i - docs-no-effect? end if 0 st.open! 0 st.above! 0 st.effect_len! 0 ret end
            st.open@ 0 == if
                i n < and-if a i + u8@ '[' == end
                # (a line that goes on, and one for the return stack's)
                st.above@ i 1 + n < and if a i + 2 "->" s= a i + 2 "||" s= or a i + 2 "R:" s= or or end
                not if 0 ret end
                st.above@ 0 == if a i + st.effect! 1 st.above! end
            end
            while i n < and-if a i + u8@ '#' != end do
                a i + u8@ dup '[' == swap ']' == - st.open+!
                1 i+!
            end
            a n + st.effect@ - st.effect_len!
            1
        end
    end
end

# A line of a file read for --docs.
[*, row-addr:ptr, row-n:int | state:Docs] -> [*]
word docs-line
    let ra rn st:Docs in
        rn 0 > and-if ra u8@ '#' == end if
            st.open@ if 0 st.open! 0 st.above! 0 st.effect_len! end
            ra rn tb-append '\n' tb-byte
            ret
        end
        st ra rn docs-effect? if ret end
        # (a definition: inline word, inline :asm, word or :asm, then its name)
        ra rn
        while dup 0 > and-if over u8@ is? [32 | 9] end do 1 - swap 1 + swap end
        0 0
        let t tl ka kn in
            t tl "inline word " starts_with? if t 12 + ka! tl 12 - kn!
            elif t tl "inline :asm " starts_with? if t 12 + ka! tl 12 - kn!
            elif t tl "word " starts_with? if t 5 + ka! tl 5 - kn!
            elif t tl ":asm " starts_with? if t 5 + ka! tl 5 - kn! end
            ka if
                while kn 0 > and-if ka u8@ isc-space? end do 1 ka+! -1 kn+! end
                0
                while dup kn < and-if ka over + u8@ isc-space? not end do 1 + end
                kn!
            end
            kn 0 > st.effect_len@ 0 > and if
                st.query_len@ 0 ==
                ka kn st.query@ st.query_len@ has-text? or
                ct-tb st.doc@ + ct-tb-n @ st.doc@ - st.query@ st.query_len@ has-text? or
                # (a file's private words, __NAME, left out but for a query
                # starting with __)
                ka kn "__" starts_with? not
                st.query@ st.query_len@ "__" starts_with? or and
                if
                    ct-tb-n @
                    let s in
                        ka kn tb-append
                        24 kn - 0 max for ' ' tb-byte end
                        ' ' tb-byte st.effect@ st.effect_len@ ef-one-line tb-append
                        "  [" tb-append st.path@ dup strlen tb-append ':' tb-byte
                        st.line@ tb-dec "]\n" tb-append
                        1 ct-tb s + ct-tb-n @ s - write-all
                        ct-tb-n s !
                    end
                    1 st.shown+!
                end
            end
        end
        # (anything else ends the comment)
        0 st.effect_len! 0 st.above! 0 st.open! ct-tb-n st.doc@ !
    end
end

# The stdlib's .sl files (paths).
[*] -> [* | list:CtList]
word stdlib-files
    1 incs entry text-of
    list-make
    let da dn files in
        # (the directory without its / for its files' paths)
        dn ct-alloc
        let p in
            da p dn 1 - copy-bytes
            p dn + 1 - 0 u8!
            p files sl-files
        end
        files
    end
end

# A regular file (a link followed).
[* | path:ptr] -> [* | bool]
word reg-file?
    Stat.size ct-alloc
    let p st:Stat in
        p st syscall.newstat 0 < if 0 ret end
        st.mode@ 0xf000 band 0x8000 ==
    end
end

# DIR/NAME (NAME when dir_n is 0), a string.
[*, dir:ptr, dir_n:int, name:ptr | name_n:int] -> [* | str:StrRec]
word import-cand
    ct-tb-n @
    let da dn na nn s in
        dn if da dn tb-append '/' tb-byte end
        na nn tb-append
        ct-tb s + ct-tb-n @ s - ct-str
        ct-tb-n s !
    end
end

# A line of a file --docs FILE reads: an `import NAME` line's file (and
# what it imports) added to the files, NAME looked for in the importing file's
# directory, ., ./stdlib, the -I directories, the compiler's root and its
# stdlib.
[*, addr:ptr, n:int, files:CtList, includes:CtList, dir:ptr | dir_n:int] -> [*]
word docs-import-line
    let a n l il da dn in
        0 while dup n < and-if a over + u8@ is? [32 | 9] end do 1 + end
        let i in
            n i - 7 <= if ret end
            a i + 6 "import" s= not if ret end
            a i + 6 + u8@ is? [32 | 9] not if ret end
            6 i+!
            while i n < and-if a i + u8@ is? [32 | 9] end do 1 i+! end
            i while dup n < and-if a over + u8@ 32 > end do 1 + end
            a i + swap i -
        end
        list-make
        let na nn cl in
            nn 0 == if ret end
            na u8@ '/' == if
                cl 1 0 0 na nn import-cand list-push
            else
                cl 1 da dn na nn import-cand list-push
                cl 1 0 0 na nn import-cand list-push
                cl 1 "stdlib" na nn import-cand list-push
                0
                let k in
                    while k il @ < do
                        cl 1 il k list-text na nn import-cand list-push
                        1 k+!
                    end
                end
                cl 1 0 incs entry text-of na nn import-cand list-push
                cl 1 1 incs entry text-of na nn import-cand list-push
            end
            0 0
            let k found in
                while k cl @ < found not and do
                    cl k list-text drop
                    dup reg-file? if l il rot docs-imports 1 found! else drop end
                    1 k+!
                end
            end
        end
    end
end

# --docs FILE: the file (a C string) and what it imports added to the
# files, each once, as their real paths.
[*, files:CtList, includes:CtList | path:ptr] -> [*]
word docs-imports
    let l il p in
        p dup strlen real-path-of
        let ra rn in
            rn 0 == if ret end
            l ra rn list-index-text 0 >= if ret end
            ra rn ct-str
        end
        let rec in
            l 1 rec list-push
            rec str-text
            let ra rn in
                rn while dup 0 > and-if ra over + 1 - u8@ '/' != end do 1 - end
                1 - 0 max ra swap
                let da dn in
                    ra file-read 0
                    let ta tn i in
                        while i tn < do
                            i
                            while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
                            let e in
                                ta i + e i - l il da dn docs-import-line
                                e 1 + i!
                            end
                        end
                    end
                end
            end
        end
    end
end

# --docs: each word of the files with an effect above it, whose name or
# comment holds the query: its name, effect and place; then their count; exit.
[*, q-addr:ptr, q-n:int | files:CtList] -> [*]
word docs-list
    Docs.size ct-alloc
    let qa qn files st:Docs in
        st Docs.size 0 fill-bytes
        qa st.query! qn st.query_len!
        0 0
        let da dn in
            files sort-strings
            files @ for
                files files @ r@ - list-text drop
                let path in
                    # (the words of the lints are their own)
                    path dup strlen "/plugins/lint/" has-text? if continue end
                    path st.path! 0 st.line!
                    0 st.effect_len! 0 st.above! 0 st.open! ct-tb-n @ st.doc!
                    path file-read 0
                    let ta tn i in
                        while i tn < do
                            i
                            while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
                            let e in
                                1 st.line+!
                                ta i + e i - st docs-line
                                e 1 + i!
                            end
                        end
                    end
                    ct-tb-n st.doc@ !
                end
            end
        end
        ct-tb-n @
        let s in
            "[info] docs entries: " tb-append st.shown@ tb-dec '\n' tb-byte
            2 ct-tb s + ct-tb-n @ s - write-all
        end
        0 exit
    end
end

# --docs, with the query --docs-query gives (the last, before or after
# --docs).
[*] -> [*]
word docs-option
    0 0 1
    let qa qn i in
        while i argc < do
            argv i 8 * + @ dup strlen
            let xa xn in
                xa xn "--docs-query" s= i 1 + argc < and if
                    1 i+!
                    argv i 8 * + @ dup strlen qn! qa!
                end
                xa xn "--docs-query=" starts_with? if xa 13 + qa! xn 13 - qn! end
            end
            1 i+!
        end
        qa qn stdlib-files docs-list
    end
end

# The code of the first needle in the message
# (0 0: none).
[*, msg-a:ptr | msg-n:int] -> [*, code-a:ptr|0 | code-n:int]
word dg-code-of
    dg-needles
    let ma mn ta tn in
        begin
            tn 0 <= if
                0 0 ret
            end
            0
            let k in
                while k tn < and-if ta k + u8@ '\n' != end do
                    1 k+!
                end
                ma mn ta k 0 tab-field has-text? if
                    ta k 1 tab-field ret
                end
                k 1 + ta+!
                tn k - 1 - tn!
            end
        again
    end
end

# An error of compile-time code.
[*, code-addr:ptr | code-n:int] -> [* | bool]
word dg-ct-exec?
    let ca cn in
        dg-cats ca cn tab-find not if
            2drop 0 ret
        end
        1 tab-field "ct_execution_error" s=
    end
end

# A definition_error.
[*, code-a:ptr | code-n:int] -> [* | bool]
word dg-def-error?
    let ca cn in
        dg-cats ca cn tab-find not if
            2drop 0 ret
        end
        1 tab-field "definition_error" s=
    end
end

# An error parsing may go on after.
[*, code-a:ptr | code-n:int] -> [* | bool]
word dg-recoverable?
    let ca cn in
        dg-cats ca cn tab-find not if
            2drop 0 ret
        end
        1 tab-field
        let a n in
            a n "parser_error" s= a n "macro_error" s= or a n "definition_error" s= or
            a n "import_error" s= or a n "preprocessor_error" s= or
        end
    end
end

# A note of the error being made (one already there is not
# repeated).
[*, addr:ptr | n:int] -> [*]
word note+
    let a n in
        nt-buf nt-n @ a n has-text? if
            ret
        end
        a nt-buf nt-n @ + n copy-bytes
        nt-buf nt-n @ + n + '\n' u8!
        nt-n nt-n @ n + 1 + !
    end
end

[*, a:ptr | n:int] -> [*]
word help+
    let a n in
        a hp-buf hp-n @ + n copy-bytes
        hp-buf hp-n @ + n + '\n' u8!
        hp-n hp-n @ n + 1 + !
    end
end

# The notes or helps (lines in buf), each a line of the diagnostic: kind 0
# a note without the source line, 1 a help without it, 2 a note under it,
# 3 a help under it (pad: the width of its line number), in colours when they
# are on (dg-hue).
[*, buf:ptr, n:int, kind:int | pad:int] -> [*]
word dg-lines
    let b n kind pad in
        while n 0 > do
            0
            let k in
                while b k + u8@ '\n' != do
                    1 k+!
                end
                "  " put
                kind 2 >= if "\e[1;34m" dg-esc pad for ' ' emit end end
                kind 2 == if " |" put "\e[0m" dg-esc ' ' emit end
                kind 3 == if " = " put end
                kind 1 band if
                    "\e[1;36m" dg-esc "help" put "\e[0m" dg-esc ": " put b k put
                else
                    "\e[1;36m" dg-esc "= note: " put b k put "\e[0m" dg-esc
                end
                nl
                k 1 + b+!
                n k - 1 - n!
            end
        end
    end
end

# An escape of the diagnostic's colours (nothing when they are off; dg-hue 2: for
# told-out, which decides).
[*, addr:ptr | n:int] -> [*]
word dg-esc
    dg-hue @ 2 == if 0 emit 1 - swap 1 + swap put ret end
    dg-hue @ if put else 2drop end
end

# The level's colour: an error's red, a warning's yellow, another's blue.
[*, level-a:ptr | level-n:int] -> [*, addr:ptr | n:int]
word dg-level-color
    2dup "error" s= if 2drop "\e[1;31m" ret end
    "warning" s= if "\e[1;33m" else "\e[1;34m" end
end
