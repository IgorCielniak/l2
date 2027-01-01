# Of l2s.sl, the compiler: the places of the program its operations keep: --coverage's
# points, the lines of --annotate-asm and the sites --crash-handler tells of.

# ---- The points of --coverage

var cv-gmode                    # --coverage: in a match's guard
var cv-gbase                    # the match's place in the points
var cv-gk                       # its guards' points so far
var cv-ord                      # the points in order (indexes)
var cv-mbody                    # a clause's body made
var cv-gkey                     # a match's guards' points: after this key
var cv-gk2                      # how many so far
var cv-ddef                     # the match's tests' place: the word
var cv-dfile                    # the file
var cv-dline                    # the line
var cv-n                        # (path, line, word: 24 bytes each),
var cv-tab                      # and the place recorded last (word,
var cv-def                      # file, line)
var cv-file
var cv-line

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

# Each point's number: in order, those of the words main reaches (the
# others, which ct-program-points leaves out, share the number after them).
[*] -> [*]
word cov-number
    pt-numbered @ if ret end
    pt-numbered 1 !
    mark-reached
    # (the points in their keys' order: an insertion sort, as only a
    # match's guards are out of it)
    cv-n @ 1 max 8 * ct-alloc cv-ord swap !
    0
    let i in
        while i cv-n @ < do
            i
            let j in
                while j 0 > and-if
                    cv-tab @ cv-ord @ j 1 - 8 * + @ CoverPoint.[] CoverPoint.key@
                    cv-tab @ i CoverPoint.[] CoverPoint.key@ >
                end do
                    cv-ord @ j 8 * + cv-ord @ j 1 - 8 * + @ !
                    -1 j+!
                end
                cv-ord @ j 8 * + i !
            end
            1 i+!
        end
    end
    0
    let k in
        cv-n @ for
            cv-tab @ cv-ord @ cv-n @ r@ - 8 * + @ CoverPoint.[]
            let t:CoverPoint in
                t.entry@ dict - Entry.size / reached + u8@ if
                    k t.key! 1 k+!
                else
                    -1 t.key!
                end
            end
        end
        cv-kept k !
    end
end

# The points' numbers in the program's text.
[*] -> [*]
word cov-places
    cov-number
    cv-n @ for
        cv-n @ r@ -
        let i in
            "__l2_cv" put i put-dec " equ " put
            cv-tab @ i CoverPoint.[] CoverPoint.key@ dup 0 < if drop cv-kept @ end put-dec nl
        end
    end
    "__l2_points_size equ " put cov-size put-dec nl
end

# The bytes of the points' room (whole pages; one point more for those of
# the words main does not reach).
[*] -> [* | n:int]
word cov-size cv-kept @ 1 + pt-size @ * 4095 + 4096 / 1 max 4096 * end

# ---- The lines of --annotate-asm

var an-file                     # the place annotated last (file entry,
var an-line                     # line)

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

# ---- The sites of --crash-handler

global crl-defs         # the program's words' places, in the order of the
global crl-defs-n       # crash handler's table (__l2_crash_nK)

# A copied word: what it is called, where, and the site it was called in.
struct CrashSite
    field name ptr
    field len int
    field call int          # the call's place (file << 22 | line)
    field up int            # (an id, 0: in the word the code belongs to)
end

global crl-tab           # the sites (a buffer of CrashSite), ids from 1
global crl-len
global crl-cap
global crl-heads         # their chains by hash (ids), and each one's next
global crl-next
global crl-next-cap
global crl-site          # the site of the ops being written
global crl-call          # the place of the op being written
global crl-asm-at        # where the :asm word being read is defined
global crl-last          # the last note's key
global crl-memo-from     # crl-nest's last answer: the site,
global crl-memo-name     # the word's name,
global crl-memo-call     # the call's place,
global crl-memo-to       # and the site made of them

const CRL_HASHES 4096
# (a place of no file)
const CRL_NOWHERE 0xffc00000

# The ops' places are written as notes for the table.
[*] -> [* | bool]
word crl-on? opt-annot @ 8 band end

# --crash-handler without --debug: the notes are wanted (not with the options
# that write notes of their own).
[*] -> [*]
word crl-begin
    opt-ch @ opt-debug @ opt-lib @ or opt-annot @ or opt-pgo @ or opt-prof @ or not and if opt-annot 8 ! end
end

[* | id:int] -> [* | s:CrashSite]
word crl-rec 1 - crl-tab @ as CrashSite swap CrashSite.[] end

# The site's id, made when there is none.
[*, name:ptr, len:int, call:int | up:int] -> [* | id:int]
word crl-make
    let a n call up in
        crl-heads @ 0 == if CRL_HASHES 8 * halloc crl-heads! crl-heads @ CRL_HASHES 8 * 0 fill-bytes end
        a 4 shr call 31 * + up 131 * + CRL_HASHES 1 - band 8 * crl-heads @ +
        let head in
            head @
            while dup do
                dup crl-rec
                let s:CrashSite in
                    s.name@ a == s.call@ call == and s.up@ up == and s.len@ n == and if ret end
                end
                crl-next @ swap 8 * + @
            end
            drop
            crl-tab CrashSite.size oa-room
            crl-tab @ crl-len @ +
            let s:CrashSite in a s.name! n s.len! call s.call! up s.up! end
            CrashSite.size crl-len+!
            crl-len @ CrashSite.size /
            let id in
                id crl-next-cap @ >= if
                    id 2 * 1024 max crl-next-cap!
                    crl-next @ if crl-next @ crl-next-cap @ 8 * hrealloc else crl-next-cap @ 8 * halloc end crl-next!
                end
                crl-next @ id 8 * + head @ !
                head id !
                id
            end
        end
    end
end

# An op's place (see cfg-place) as the table has it: file << 22 | line
# (CRL_NOWHERE for one the parser hid).
[* | place:int] -> [* | p:int]
word crl-place
    let pl in
        pl 7 band dup 1 == swap 4 == or if CRL_NOWHERE ret end
        pl 1 47 shl 1 - band -8 band as File
        let f in
            f 0 == if CRL_NOWHERE ret end
            f files - File.size / 1022 min 22 shl pl 47 shr 0x3fffff min bor
        end
    end
end

# The place and the site in one number, its low three bits free (0: no
# place).
[*, place:int | site:int] -> [* | key:int]
word crl-pack
    let pl site in
        pl 0 == if 0 ret end
        site 35 shl pl crl-place 3 shl bor
    end
end

# The site when the word its code is in is itself copied, called at the
# place.
[*, site:int, name:ptr, len:int | call:int] -> [* | site:int]
word crl-nest-site
    let s a n call in
        s 0 == if a n call 0 crl-make ret end
        s crl-rec
        let r:CrashSite in
            r.name@ r.len@ r.call@ r.up@ a n call crl-nest-site crl-make
        end
    end
end

# An op's key in the copy of the word it is of, called at the other key's
# place (an op with none is at the call).
[*, key:int, entry:Entry | call-key:int] -> [* | key:int]
word crl-nest
    let k e:Entry c in
        k 0 == if c ret end
        c 3 shr 0xffffffff band c!
        k 35 shr
        let s in
            s crl-memo-from @ == e.name@ crl-memo-name @ == and c crl-memo-call @ == and crl-memo-to @ 0 != and not if
                s crl-memo-from! e.name@ crl-memo-name! c crl-memo-call!
                s e.name@ e.name_len@ c crl-nest-site crl-memo-to!
            end
        end
        crl-memo-to @ 35 shl k 1 35 shl 1 - band bor
    end
end

# The ops written next are the word's, copied at the op being written.
[* | entry:Entry] -> [*]
word crl-enter
    let e:Entry in
        e.name@ e.name_len@ crl-call @ 0 == if CRL_NOWHERE else crl-call @ crl-place end crl-site @ crl-make crl-site!
    end
end

[* | n:int] -> [*]
word crl-defs-begin
    crl-defs @ if crl-defs @ hfree end
    dup crl-defs-n! 1 + 8 * halloc crl-defs!
end

# Where the i-th word of the table is defined.
[*, i:int | entry:Entry] -> [*]
word crl-def
    def-name-at
    let i a in
        a if a addr-file else 0 end
        let f in
            f if f files - File.size / 1022 min 22 shl f a file-line-of 0x3fffff min bor else CRL_NOWHERE end
            crl-defs @ i 8 * + swap !
        end
    end
end

# An :asm word's ops are at its definition (they were made at its end).
[*] -> [*]
word crl-asm-placed
    rc-st? opt-cfg @ and not if ret end
    rc-flush
    rc-n @ for i in rc-ln @ i 8 * + crl-asm-at @ ! end
end

# In a build written from the tokens (--check-dstack's, --check-rstack's): the
# token's note.
[*] -> [*]
word crl-note-token
    ov-place 0 crl-pack
    let key in
        key 0 == key crl-last @ == or if ret end
        key crl-last!
        "    ;%l2ln " put key 3 shr put-dec nl
    end
end
