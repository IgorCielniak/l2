# The compile's memory at a place of the source, in a file of the build cache (an
# image, see l2s_image.sl): the next compile of the program goes on from there
# instead of reading what is before it again.
#
# There are two places.  One is after the imports the source starts with.  The
# other is before the first thing that is not as it was in the compile before (a
# definition or another form at the top level that was edited, or the import
# whose file was, or a file that one imports): what is edited now is likely
# edited again (pi-choose).
#
# What l2s has done with the text after the place is only what it does with a
# file's text as a whole (file-text: the names private to the file, the
# preprocessor's lines, the unterminated literals), and done again for a new one.
# A definition before the place may have had the parser look ahead past it: then
# there is no image of that place (pi-look).
#
#   Writing (pi-here): when the parser is there, a process forked from l2s
#   writes its memory, while l2s goes on.  Only when what was read until there is
#   what the compile before read (its manifest tells).
#   Reading (pi-load, pi-enter): l2s starts as always, up to the point where it
#   would open the source.  When the text up to the place and everything read
#   until there are as they were, its memory becomes the image's, and file-text
#   is done again for the new text, which goes where the old one was; then the
#   parser goes on.
#
# So all of l2s's memory has to be at the same places each time: its mappings
# are made in a zone of their own (own-map), its arguments are copied to a
# fixed place (pi-begin).  Between the source's text and the imports' there is
# room for the text to grow.  The cells that hold the text's end are listed in
# the image by the process that writes it, which looks for them (pi-ends).
#
# What cannot be known before the memory is the image's (the new text has a
# preprocessor's line, say) makes l2s start again without images (pi-again).

struct PrefixHead
    field magic int
    field bytes int         # the file's length
    field sum int           # of all after it
    field rest int          # what is after the image starts here:
    field ends int          # the cells that hold the source's text's end,
    field nends int
    field args int          # the arguments,
    field args_len int
    field text int          # the source's start
    field text_len int
    field deps int          # and what the imports' compile read, a line each
    field deps_len int      # (bc-line-ok?)
    field rsp12 int         # the data stack and the return stack, when the source
    field rsp13 int         # is opened
    field zone int          # the zone's end
end

inline word PI-MAGIC 0x31584650324c0a49 end
inline word PI-AT 0x0ff000000000 end        # the arguments' place, and the zone after it
inline word PI-ARGS 0x1000000 end
inline word PI-ZONE 0x0ff001001000 end      # (a page between them: two mappings)
inline word PI-LEAST 200000 end             # less text than this is read again,
inline word PI-MORE 100000 end              # and so much more is worth another image
inline word PI-IMPORTS 1024 end             # imports of the source noted

global map-next             # where own-map maps next (0: anywhere)
global pi-off               # no images
global pi-out               # the assembly goes to this descriptor, and l2s is done
                            # (0: not; see pi-check)
global pi-argn              # the bytes of the arguments' texts
global pi-path              # the second place's image (a C string; 0: none is used)
global pi-path1             # and the first one's
global pi-s12               # as PrefixHead's
global pi-s13
global pi-at                # where in the text the next image may be made (0: not):
global pi-target            # before the code there
global pi-last              # whether it is the second place's image
global pi-at-last           # that one's pi-at and pi-target, when it comes after
global pi-target-last
global pi-far               # the end of the second place's line (0: none),
global pi-looked            # and whether the parser looked past it
global pi-looked0
global pi-line              # the second place's line,
global pi-place             # the hash of that line's text (0: no such place),
global pi-twice             # and whether the compile before chose it too
global pi-raw-len           # the source's text up to that line's end,
global pi-told-reading      # something was told before the source was read
global pi-first?            # the cache has nothing of a compile before
global pi-raw-len1          # and up to the first place,
global pi-copy              # as it was read (the preprocessor changes it)
global pi-changed           # how many of the things read are as they were (-1: all)
global pi-base              # the text read when the last image was made
global pi-sum-end           # pi-textsum is of the text up to there
global pi-imps              # for each import of the source: its line, and how many
global pi-nimps             # things were read before it
global pi-form              # the line of the source's form that is read,
global pi-shared            # and of the one that had the memory shared (0: none)
global pi-blocks            # the hashes of the text's 4096 byte blocks
global pi-nblocks
global pi-flags             # the hash of its preprocessor's lines,
global pi-flags0            # and the image's
sized_global pi-conds 512   # for each ifdef and ifndef of it whether the name was
global pi-condn             # defined, and how many were read
global pi-tells             # the reasons are told (see pi-tell)
global pi-dry               # -v: no image is used or written, only told of
global pi-why               # why the last image tried does not hold (a C string)
global pi-why-of            # and the file it names (0: none)
global pi-file              # the source's File
global pi-raw               # its text's place as it was read,
global pi-raw-end           # and its end,
global pi-raw-room          # and the room's
global pi-start             # the text that is parsed: with the names' prefixes
global pi-end
global pi-room
global pi-ains              # how many prefixes are in it (ains-tab)
global pi-units             # the units its names asked for, as a hash,
global pi-units0            # and the image's
global pi-lines             # it has too many ifdef, or a frontend
global pi-asked             # its names are being read
global pi-first             # the cells' values when the source was opened,
global pi-kept              # and when the image was made
global pi-log               # the log's entry there
global pi-textsum           # and the text's before it
global pi-fds               # the descriptors open at the start (a bit each)
global pi-on                # an image is gone on from
global pi-head              # its PrefixHead (mapped, 0: none was)
global pi-fd                # and the file
global pi-writes            # this process writes one

#own-map [* | n:int] -> [* | addr:ptr]
# n bytes of zeros in a mapping of l2s's own, one after another in the zone (a
# negative errno).
word own-map
    let n in
        map-next @ if
            map-next @ n 0x200000 >= if 0x1fffff + -0x200000 band end
            let at in
                at n 3 0x104022 -1 0 syscall.mmap
                dup at == if n 4095 + -4096 band at + map-next! ret end
                dup 0 > if n syscall.munmap end drop
                0 map-next!
            end
        end
        0 n 3 0x4022 -1 0 syscall.mmap
    end
end

#pi-stacks [*] -> [*, data:int | back:int]
# Where the data stack (before this) and the return stack are.
:asm pi-stacks [*] -> [*, data:int:rax | back:int:rcx] {
    mov rax, r12
    mov rcx, r13
}
;

# ---- The start -----------------------------------------------------------------

#pi-begin [*] -> [*]
# The arguments, the pointers to the environment and the auxiliary vector copied
# to their place, and the zone begun (not for --repl, whose memory is kept in
# another way).
word pi-begin
    argc for i in argv i 8 * + @ dup strlen "--repl" s= if ret end end
    PI-AT PI-ARGS 3 0x104022 -1 0 syscall.mmap PI-AT != if ret end
    PI-AT as ptr PI-AT 0x100000 + as ptr argv argc 1 + 8 * +
    let at text env in
        0 0
        let k na in
            while env k 8 * + @ do k 1 + k! end
            while env k 1 + 8 * + na 16 * + @ do na 1 + na! end
            argc k + na 2 * + 8 + 8 * 0x100000 > if ret end
            0
            argc for i in argv i 8 * + @ strlen 1 + + end
            dup PI-ARGS 0x100000 - > if drop ret end
            pi-argn!
            argc for i in
                argv i 8 * + @ dup strlen 1 +
                let a n in a text n copy-bytes at text ! at 8 + at! text n + text! end
            end
            at 8 + at!
            # (what l2s was started again with, see pi-again)
            env @ dup if dup strlen "L2S_NO_IMAGE=" starts_with? end if
                1 pi-off! env @ 13 + digits pi-out! env 8 + env! k 1 - k!
            end
            env at k 1 + 8 * na 1 + 16 * + copy-bytes
        end
    end
    argc PI-AT im-set-args
    PI-ZONE map-next!
end

#digits [* | a:ptr] -> [* | n:int]
# The number the C string starts with.
word digits
    0 swap
    while dup u8@ dup '0' >= swap '9' <= and do dup u8@ '0' - rot 10 * + swap 1 + end
    drop
end

#pi-run-self [* | out:int] -> [*]
# This process made another l2s with the same arguments, one without images
# (out: pi-out for it).
word pi-run-self
    argv argc 1 + 8 * +
    0
    let out env n in
        while env n 8 * + @ do n 1 + n! end
        0 n 2 + 8 * 8192 + 3 0x22 -1 0 syscall.mmap
        let mem in
            mem 0 < if "out of memory" l2s-die end
            ct-tb-n @
            let s in
                "L2S_NO_IMAGE=" tb-append out tb-dec 0 tb-byte
                ct-tb s + mem ct-tb-n @ s - copy-bytes
                ct-tb-n s !
            end
            mem 8192 + mem !
            env mem 8200 + n 8 * copy-bytes
            "/proc/self/exe\0" drop mem 4096 + 4000 syscall.readlink drop
            mem 4096 + argv mem 8192 + syscall.execve drop
            "/proc/self/exe\0" drop argv mem 8192 + syscall.execve drop
        end
    end
end

#pi-again [*] -> [*]
# l2s started again, without images.  (The one that does not hold after all is
# removed: else every compile would do this.)
word pi-again
    pi-path @ if pi-path @ syscall.unlink drop pi-path1 @ syscall.unlink drop end
    0 pi-run-self "cannot start again" l2s-die
end

#pi-check [*] -> [*]
# L2_PREFIX_IMAGE=check: the program is compiled from nothing too, by another
# l2s, and that must give the same assembly.  (In that one: it is given.)
word pi-check
    pi-out @ if pi-out @ code on @ write-all 0 syscall.exit_group drop end
    pi-head @ 0 == if ret end
    "L2_PREFIX_IMAGE" env-value dup if dup strlen "check" s= end not if ret end
    "l2s\0" drop 0 syscall.memfd_create
    let fd in
        fd 0 < if "L2_PREFIX_IMAGE=check: no memory for the other assembly" l2s-die end
        syscall.fork
        let pid in
            pid 0 == if
                "/dev/null\0" drop 0x1 0 syscall.open dup 1 syscall.dup2 drop 2 syscall.dup2 drop
                fd pi-run-self 127 syscall.exit_group drop
            end
            pid statbuf 0 0 syscall.wait4 drop
        end
        fd 0 2 syscall.lseek
        let n in
            n 0 > if 0 n 1 1 fd 0 syscall.mmap else 0 end
            let a in
                a 0 > if a n code on @ s= else 0 end not if
                    "the image of the program's start gives another assembly than a compile from nothing: an error of l2s's (L2_PREFIX_IMAGE=off does without images)" l2s-die
                end
                a n syscall.munmap drop
            end
        end
        fd syscall.close drop
    end
end

# ---- The source's start --------------------------------------------------------

#pi-directive-line? [*, a:ptr | n:int] -> [* | flag:flag]
word pi-directive-line?
    let a n in
        a n "flags " starts_with? a n "ifdef " starts_with? or a n "ifndef " starts_with? or
        a n "define " starts_with? or a n "elsedef" starts_with? or a n "endif" starts_with? or
    end
end

#pi-scan [*, a:ptr | n:int] -> [*, len:int | code:int]
# The text's start that is imports, preprocessor's lines, empty lines and comments (up to
# the end of the last import's line), and where the last import ends in it (0 0:
# none).
word pi-scan
    over + over 0 0
    let a e p len code in
        while p e < do
            p u8@
            let c in
                c 33 < if p 1 + p! continue end
                p e over - 10 index_of_byte dup 0 < if drop e else p + end
                let q in
                    c '#' == if q p! continue end
                    p q over - pi-directive-line? if q p! continue end
                    q p - 8 < if break end
                    p 6 "import" s= not if break end
                    p 6 + u8@ dup ' ' == swap '\t' == or not if break end
                    # (a comment after it; a # in a word is not followed)
                    p q over - '#' index_of_byte
                    let h in
                        h 0 >= if p h + 1 - u8@ 33 < not if break end end
                        h 0 >= if p h + else q end
                    end
                    while dup 1 - u8@ 33 < do 1 - end
                    a - code!
                    q e < if q 1 + else e end p!
                    p a - len!
                end
            end
        end
        len code
    end
end

#pi-skip [*, a:ptr | e:ptr] -> [* | a:ptr]
# Past blanks and comments.
word pi-skip
    let a e in
        while a e < if a u8@ 33 < a u8@ '#' == or else 0 end do
            a u8@ '#' == if while a e < if a u8@ '\n' != else 0 end do a 1 + a! end else a 1 + a! end
        end
        a
    end
end

#pi-line-start [*, a:ptr | floor:ptr] -> [* | a:ptr]
# The start of the line a is in, or of the one that ends at a.
word pi-line-start
    let a floor in
        while a floor > if a 1 - u8@ '\n' != else 0 end do a 1 - a! end
        a
    end
end

#pi-form-at? [*, a:ptr | n:int] -> [* | flag:flag]
# The line starts a form of the top level.
word pi-form-at?
    let a n in
        n 6 < if 0 ret end
        a n "word " starts_with? a n "import " starts_with? or a n ":asm " starts_with? or
        a n "inline " starts_with? or a n "struct " starts_with? or a n "const " starts_with? or
        a n "macro " starts_with? or a n "enum " starts_with? or a n "test " starts_with? or
    end
end

#pi-after-form? [*, q:ptr | floor:ptr] -> [* | flag:flag]
# The line before the one at q is empty, a comment or a form of one line: q is
# not in the middle of a text, as far as one can see.
word pi-after-form?
    let q floor in
        q floor <= if 1 ret end
        q 1 - floor pi-line-start
        let p in p u8@ '\n' == p u8@ '#' == or if 1 else p q p - pi-form-at? end end
    end
end

#pi-look [*] -> [*]
# The reader goes back to where it was (every look ahead ends so): whether it
# was past the second place.
inline word pi-look
    pi-far @ if cur @ pi-far @ u> cur @ pi-end @ u<= and if 1 pi-looked! end end
end

# ---- The parser's cells --------------------------------------------------------

#pi-cells [* | what] -> [*]
# what (a word) called with each cell compile-file and the words it calls for a
# source set before the parser goes on.
word pi-cells
    let w in
        cur w call src-end w call lineno w call file w call mfloor w call
        ct-tbase w call fe-unit w call fe-raw w call
        emit-src w call rw-snap w call
        pl-off w call pl-floor w call hk-name w call xr-ct w call xr-pend w call xp-n w call pv-lg w call
        pl-fr w call md-eb w call
        src-free w call tok-count w call nanames w call ns-nskip w call ns-onames w call ns-on w call
        alias w call alias-len w call tok-line w call lexscan w call
    end
end

#pi-catch-cells [* | what] -> [*]
# The same for where an error goes back to: a place in the process's own stack,
# so what an image has of it is good only before the parser goes on.
word pi-catch-cells
    let w in
        jb w call jb 8 + w call jb 16 + w call jb 24 + w call jb 32 + w call jb-on w call
    end
end

inline word PI-CELLS 40 end

global pi-to

#pi-note-cell [* | cell:ptr] -> [*]
word pi-note-cell @ pi-to @ swap ! pi-to @ 8 + pi-to! end

#pi-set-cell [* | cell:ptr] -> [*]
word pi-set-cell pi-to @ @ ! pi-to @ 8 + pi-to! end

# ---- Reading -------------------------------------------------------------------

#pi-want? [*] -> [* | flag:flag]
# This compile may use an image: the build cache is used, nothing is told as the
# program is read, and l2s's memory is at its places.
word pi-want?
    pi-off @ bc-on @ 0 == or map-next @ 0 == or mem-fd @ -2 != or if 0 ret end
    tr @ 0 != opt-live @ or live-open @ or opt-force @ or opt-tokens @ or if 0 ret end
    in-path @ u8@ '-' == if 0 ret end
    "L2_PREFIX_IMAGE" env-value dup if dup strlen "off" s= end not
end

#pi-name [*] -> [*]
# The images' files: the manifest's name with .image and .first.image.
word pi-name
    ct-tb-n @
    let s in
        bc-man @ dup strlen 9 - tb-append ".image" tb-append
        s tb-cstr pi-path!
        bc-man @ dup strlen 9 - tb-append ".first.image" tb-append
        s tb-cstr pi-path1!
    end
end

#pi-image [* | h:PrefixHead] -> [* | i:ImageHead]
inline word pi-image 4096 + end

#pi-hash [*, a:ptr | n:int] -> [* | h:int]
# n bytes' (whole cells') sum, four cells at a time: any cell that differs
# gives another one.
:asm pi-hash [*, a:ptr:rsi | n:int:rcx] -> [* | h:int:rax] {
    push rbx
    mov rdx, 0x9E3779B97F4A7C15
    mov rax, rcx
    lea r8, [rdx + 2]
    lea r9, [rdx + 4]
    lea r10, [rdx + 6]
    mov r11, rcx
    shr r11, 5
    jz .rest
.four:
    xor rax, [rsi]
    xor r8, [rsi + 8]
    xor r9, [rsi + 16]
    xor r10, [rsi + 24]
    imul rax, rdx
    imul r8, rdx
    imul r9, rdx
    imul r10, rdx
    rol rax, 29
    rol r8, 29
    rol r9, 29
    rol r10, 29
    add rsi, 32
    dec r11
    jnz .four
.rest:
    shr ecx, 3
    and ecx, 3
    jz .join
.one:
    xor rax, [rsi]
    imul rax, rdx
    rol rax, 29
    add rsi, 8
    dec ecx
    jnz .one
.join:
    xor rax, r8
    imul rax, rdx
    rol rax, 29
    xor rax, r9
    imul rax, rdx
    rol rax, 29
    xor rax, r10
    imul rax, rdx
    rol rax, 29
    pop rbx
}
;

#pi-sum [* | h:PrefixHead] -> [* | sum:int]
# Of all after the sum's cell.
word pi-sum
    let h:PrefixHead in h.sum.addr 8 + h h.bytes@ + over - pi-hash end
end

#pi-in? [*, h:PrefixHead, at:int | n:int] -> [* | flag:flag]
# The n bytes at at are in what is after the image.
word pi-in?
    let h:PrefixHead at n in at h.rest@ >= n 0 >= and at h.bytes@ <= and n h.bytes@ at - <= and end
end

#pi-head? [*, h:PrefixHead | got:int] -> [* | flag:flag]
# The file's head is one, of a file of that many bytes.
word pi-head?
    let h:PrefixHead got in
        got 12288 < if 0 ret end
        h.magic@ PI-MAGIC == h.bytes@ got == and h.rest@ 8192 >= and h.rest@ got <= and
        got 7 band 0 == and h.rest@ 7 band 0 == and not if 0 ret end
        h h.args@ h.args_len@ pi-in? h h.text@ h.text_len@ pi-in? and h h.deps@ h.deps_len@ pi-in? and
        h.nends@ got < and h.nends@ 0 >= and if h h.ends@ h.nends@ 8 * pi-in? else 0 end
    end
end

#pi-whole? [* | h:PrefixHead] -> [* | flag:flag]
# All of the file is as it was written.
word pi-whole?
    dup pi-image
    let h:PrefixHead i:ImageHead in
        h pi-sum h.sum@ == not if 0 ret end
        i.magic@ IM-MAGIC == i.version@ IM-VERSION == and i.kind@ 3 == and i.bytes@ h.rest@ 4096 - == and
    end
end

#pi-deps-same? [* | h:PrefixHead] -> [* | flag:flag]
# Everything the imports' compile read is as it was.
word pi-deps-same?
    dup PrefixHead.deps@ over + swap PrefixHead.deps_len@ over +
    let p e in
        while p e < do
            p e over - 10 index_of_byte
            let n in
                n 0 < if 0 ret end
                p n bc-line-ok? 1 == not if
                    # (file IDENTITY HASH PATH, env HASH NAME, absent PATH)
                    pi-tells @ if
                        0 p u8@ 'f' == if 3 elif p u8@ 'e' == if 2 else 1 end
                        let k left in
                            while left 0 > k n < and do p k + u8@ ' ' == if left 1 - left! end k 1 + k! end
                            p k + n k - ct-str pi-why-of!
                        end
                    end
                    0 ret
                end
                p n + 1 + p!
            end
        end
    end
    1
end

#pi-maps [* | h:PrefixHead] -> [* | flag:flag]
# The image's mappings that are not there yet made.
word pi-maps
    dup pi-image swap PrefixHead.zone@
    let i:ImageHead zone in
        i.nmaps@ for k in
            i k im-map@
            let m:ImageMap in
                m.own@ m.at@ l2s-base @ >= m.at@ l2s-base @ 0x79f800000 + < and or m.at@ PI-AT >= m.at@ zone < and or not if
                    m.at@ m.bytes@ m.prot@ 3 bor 0x104022 -1 0 syscall.mmap m.at@ != if 0 ret end
                end
            end
        end
        zone map-next @ > if
            map-next @ zone map-next @ - 3 0x104022 -1 0 syscall.mmap map-next @ != if 0 ret end
        end
        1
    end
end

#pi-set-tells [*] -> [*]
word pi-set-tells
    opt-verbose @ 0 != dup pi-dry! "L2_PREFIX_IMAGE" env-value dup if dup strlen "why" s= end or pi-tells!
end

#pi-tell [*, a:ptr | n:int] -> [*]
# A line about the images on stderr, for L2_PREFIX_IMAGE=why and -v 1.  (As all that
# start with [v1] it is not counted as a message of the compile, which the cache
# would not keep then.)
word pi-tell
    pi-tells @ not if 2drop ret end
    ct-tb-n @
    let a n s in
        "[v1] image: " tb-append a n tb-append '\n' tb-byte
        2 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end

#pi-tell-at [*, a:ptr, n:int | line:int] -> [*]
# The same, "LINE" after it.
word pi-tell-at
    pi-tells @ not if drop 2drop ret end
    ct-tb-n @
    let a n line s in
        a n tb-append line tb-dec
        ct-tb s + ct-tb-n @ s - pi-tell
        ct-tb-n s !
    end
end

#pi-no [*, a:ptr | n:int] -> [*]
# The next image is not written, for that reason.
word pi-no
    pi-tells @ not if 2drop ret end
    ct-tb-n @
    let a n s in
        "none written before line " tb-append lineno @ tb-dec ": " tb-append a n tb-append
        ct-tb s + ct-tb-n @ s - pi-tell
        ct-tb-n s !
    end
end

#pi-tell-why [*] -> [*]
# Why no image is gone on from.
word pi-tell-why
    pi-tells @ not if ret end
    ct-tb-n @
    let s in
        "none used: " tb-append pi-why-of @ if pi-why-of @ str-text tb-append ' ' tb-byte end
        pi-why @ dup strlen tb-append
        ct-tb s + ct-tb-n @ s - pi-tell
        ct-tb-n s !
    end
end

#pi-arg [*, p:ptr | e:ptr] -> [* | p:ptr]
# The next argument from p on that is not -v or its number.
word pi-arg
    let p e in
        while p e < do
            p p strlen
            let a n in
                a n "-v" s= a n "--verbose" s= or not if p ret end
                p n + 1 + p!
                p e < if p u8@ is_digit? if p p strlen + 1 + p! end end
            end
        end
        e
    end
end

#pi-args-same? [* | h:PrefixHead] -> [* | flag:flag]
# The image's arguments are this compile's.
word pi-args-same?
    dup PrefixHead.args@ over + swap PrefixHead.args_len@ over +
    PI-AT 0x100000 + dup pi-argn @ +
    let p e q f in
        begin
            p e pi-arg p! q f pi-arg q!
            p e >= q f >= or if p e >= q f >= and ret end
            p p strlen q q strlen s= not if 0 ret end
            p p strlen + 1 + p! q q strlen + 1 + q!
        again
    end
end

#pi-holds? [*, h:PrefixHead, n:int, a:ptr, an:int | len:int] -> [* | flag:flag]
# The image (a file of n bytes) is one for the text a (see pi-try): else pi-why
# says why not.
word pi-holds?
    0 pi-why-of!
    let h:PrefixHead n a an len in
        "is damaged, or of another l2s\0" drop pi-why!
        h n pi-head? not if 0 ret end
        "the program's text before its place is another\0" drop pi-why!
        len h.text_len@ == len 0 < h.text_len@ an <= and or if h h.text@ + h.text_len@ a h.text_len@ s= else 0 end not if 0 ret end
        "it was made with other arguments (options, or another path to l2s)\0" drop pi-why!
        h pi-args-same? not if 0 ret end
        "it was made with other stack sizes\0" drop pi-why!
        h.rsp12@ pi-s12 @ == h.rsp13@ pi-s13 @ == and h.zone@ map-next @ >= and not if 0 ret end
        "changed\0" drop pi-why!
        h pi-deps-same? not if 0 ret end
        # (MADV_POPULATE_READ: all of it is read now)
        0 pi-why-of!
        "is damaged\0" drop pi-why!
        h n 22 syscall.madvise drop h pi-whole? not if 0 ret end
        pi-dry @ if "-v (a compile without it goes on from an image)\0" drop pi-why! 0 ret end
        "its places in memory are taken\0" drop pi-why!
        h pi-maps
    end
end

#pi-try [*, path:ptr, a:ptr, n:int | len:int] -> [* | flag:flag]
# The image there is one of the text's start (of that length; -1: of any), and
# holds: it is in memory to be gone on from.
word pi-try
    0
    let path a an len h:PrefixHead in
        path 0x80000 0 syscall.open
        let fd in
            fd 0 < if 0 ret end
            fd 0 2 syscall.lseek
            let n in
                n 0 > if 0 n 1 2 fd 0 syscall.mmap else -1 end h!
                h 0 < if fd syscall.close drop 0 ret end
                h n a an len pi-holds? if h pi-head! fd pi-fd! -100 path 0 0 syscall.utimensat drop 1 ret end
                h n syscall.munmap drop fd syscall.close drop
                0
            end
        end
    end
end

#pi-note-fds [*] -> [*]
# The descriptors open now.
word pi-note-fds
    0
    61 for i in i 3 + 1 0 syscall.fcntl 0 >= if 1 i shl bor end end
    pi-fds!
end

#pi-load [* | input:ptr] -> [* | flag:flag]
# The source (at that path) has an image that holds: pi-enter is to go on in it.
# Else what an image of this compile needs is noted.
word pi-load
    0 pi-path!
    pi-set-tells
    pi-want? not if "none: these options, or L2_PREFIX_IMAGE=off, do without" pi-tell drop 0 ret end
    pi-stacks pi-s13! pi-s12!
    pi-name
    pi-note-fds
    # (none was written: the source is not read for it)
    pi-path @ 0 syscall.access 0 != pi-path1 @ 0 syscall.access 0 != and if "none used: none is written yet" pi-tell drop 0 ret end
    "none is written for the place\0" drop pi-why! 0 pi-why-of!
    bc-read
    let a an in
        a 0 == if 0 ret end
        pi-path @ a an -1 pi-try
        dup not if
            drop a an pi-scan drop
            let first in first if pi-path1 @ a an first pi-try else 0 end end
        end
        dup not if pi-tell-why end
        a hfree
    end
end noinline

#pi-restore [*, h:PrefixHead, zone:any, bytes:int | fd:int] -> [* | h:PrefixHead]
# l2s's memory made the image's: its .data and .bss, the region and the zone
# (that many bytes of it) emptied, then the pages mapped in their places, each
# read when it is used and l2s's own once it is written, and the mappings
# protected.  (The offsets are ImageHead's.)
:asm pi-restore [*, h:ptr:rdi, zone:any:rsi, bytes:int:rdx | fd:int:rcx] -> [* | h:ptr:rax] {
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    lea rbx, [rdi + 4096]
    mov r14, rsi
    mov r15, rdx
    mov r12, rcx
    mov eax, 9                  ; mmap(own, .., MAP_PRIVATE | MAP_FIXED | MAP_ANONYMOUS)
    mov rdi, [rbx + 72]
    mov rsi, [rbx + 80]
    sub rsi, rdi
    mov edx, 3
    mov r10d, 0x32
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, [rbx + 72]
    jne .lost
    mov eax, 28                 ; madvise(.., MADV_DONTNEED)
    mov edi, 0x20000000
    mov rsi, 0x39f800000
    mov edx, 4
    syscall
    test rax, rax
    jnz .lost
    test r15, r15
    jz .emptied
    mov eax, 28
    mov rdi, r14
    mov rsi, r15
    mov edx, 4
    syscall
    test rax, rax
    jz .emptied
    cmp rax, -12                ; (ENOMEM: there are holes in it)
    jne .lost
.emptied:
    mov r13d, 8192              ; where the pages are in the file
    mov rbp, [rbx + 64]
    lea rbp, [rbx + rbp + 4096] ; the runs
    mov r14, [rbx + 48]
.run:
    test r14, r14
    jz .mapped
    mov eax, 9                  ; mmap(.., MAP_PRIVATE | MAP_FIXED, fd, ..)
    mov rdi, [rbp]
    mov rsi, [rbp + 8]
    mov edx, 3
    mov r10d, 0x12
    mov r8, r12
    mov r9, r13
    syscall
    cmp rax, [rbp]
    jne .lost
    add r13, [rbp + 8]
    add rbp, 16
    dec r14
    jmp .run
.mapped:
    mov r14, [rbx + 56]         ; the maps, after them
.map:
    test r14, r14
    jz .out
    mov rdx, [rbp + 16]
    cmp edx, 3
    je .kept
    mov eax, 10                 ; mprotect
    mov rdi, [rbp]
    mov rsi, [rbp + 8]
    syscall
    test rax, rax
    jnz .lost
.kept:
    add rbp, 32
    dec r14
    jmp .map
.lost:
    mov eax, 60
    mov edi, 1
    syscall
.out:
    mov eax, 3                  ; close
    mov rdi, r12
    syscall
    lea rax, [rbx - 4096]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
}
;

#pi-paged [* | f] -> [*]
# f (a word [*, at:ptr | bytes:int] -> [*]) called with each run of pages of the
# image gone on from.
word pi-paged
    pi-head @ dup 0 == if 2drop ret end
    pi-image dup ImageHead.pages@ over + 4096 +
    let f i:ImageHead runs in
        i.nruns@ for k in
            runs k ImageRun.size * +
            let r:ImageRun in r.at@ as ptr r.bytes@ f call end
        end
    end
end

#pi-own-run [*, at:ptr | bytes:int] -> [*]
# The pages made this process's (MADV_POPULATE_WRITE).
word pi-own-run 23 syscall.madvise drop end

#pi-touch [*] -> [*]
# Those in the region (mem-share moves the pages that are there).
word pi-touch
    &pi-own-in-region pi-paged
end

#pi-own-in-region [*, at:ptr | bytes:int] -> [*]
word pi-own-in-region
    over l2s-base @ >= 2 pick l2s-base @ 0x39f800000 + < and if pi-own-run else 2drop end
end

global pi-zone              # map-next in the image (its writer maps more)
global pi-within            # the address pi-file-page? looks for (0: found)

#pi-own-pages [*] -> [*]
# All of them (a page only read is the file's: an image has none of those).
word pi-own-pages &pi-own-run pi-paged end

#pi-file-page? [* | at:ptr] -> [* | flag:flag]
# The address is in a page of the image gone on from.
word pi-file-page?
    pi-within!
    &pi-is-within pi-paged
    pi-within @ 0 ==
end

#pi-is-within [*, at:ptr | bytes:int] -> [*]
word pi-is-within
    over + pi-within @ u> swap pi-within @ u<= and if 0 pi-within! end
end

#pi-enter [* | h:PrefixHead] -> [*]
# The program read from the image on.
word pi-enter PI-ZONE map-next @ over - pi-fd @ pi-restore pi-resume end noinline

#pi-resume [* | h:PrefixHead] -> [*]
# In the image's memory: compile-file done again for the source, whose text goes
# where it was.  (The variables are the image's now: h is all there is of this
# process's.)
word pi-resume
    pi-head! 0 pi-writes!
    pi-set-tells
    pi-note-fds
    1 pi-on! pi-units @ pi-units0! 0 pi-units! 0 pi-lines! pi-flags @ pi-flags0! 0 pi-flags! 0 pi-condn!
    t-start now-ns !
    cth-pid @ if syscall.getpid cth-pid swap ! end
    pi-file @ dup File.path@ over File.path_len@ src-open
    let f:File fd in
        fd 0 < if pi-again end
        # (a file saved by a rename is another one)
        fd statbuf syscall.fstat drop
        ns-nunits @ for i in
            ns-units @ i Unit.[]
            let u:Unit in
                u.dev@ f.dev@ == u.ino@ f.ino@ == and if statbuf Stat.dev@ u.dev! statbuf Stat.ino@ u.ino! end
            end
        end
        statbuf Stat.dev@ f.dev! statbuf Stat.ino@ f.ino!
        pi-first @ pi-to! &pi-set-cell pi-cells &pi-set-cell pi-catch-cells
        src-free pi-raw @ !
        fd f file-text
    end
end

# ---- The source's text (compile-file and compile-source ask) -------------------

#pi-source? [* | f:File] -> [* | flag:flag]
# The file is the source of a compile that may use an image.
word pi-source? dup pi-file @ == swap 0 != and end

#pi-opens [*] -> [*]
# The source is opened next.
word pi-opens
    pi-path @ 0 == if ret end
    nfiles @ files entry pi-file!
    PI-CELLS 8 * ct-alloc dup pi-first! pi-to! &pi-note-cell pi-cells &pi-note-cell pi-catch-cells
    PI-CELLS 8 * ct-alloc pi-kept!
    ReadToken.size ct-alloc pi-log!
    PI-IMPORTS 16 * ct-alloc pi-imps! 0 pi-nimps!
end

#pi-import [*] -> [*]
# An import (compile-import tells, its first token read): noted when it is the
# source's.
word pi-import
    pi-file @ 0 == file @ pi-file @ != or pi-nimps @ PI-IMPORTS >= or if ret end
    pi-imps @ pi-nimps @ 16 * +
    dup tok-line @ ! 8 + bc-deps @ if bc-deps @ List.count@ else 0 end !
    pi-nimps 1 +!
end

#pi-directive [*, kind:int, a:ptr | n:int] -> [*]
# A preprocessor's line of the source noted: an image holds for those it was made
# with only, since what they do is in its memory and is not done again.  (A flags
# line: pi-flags-line.)
word pi-directive
    file @ pi-source? if 2 pick 6 != else 0 end if
        let k a n in pi-flags @ k + a n fnv-bytes 1 + pi-flags! end
    else
        drop 2drop
    end
end

#pi-define [*, a:ptr | n:int] -> [*]
# add-define, once.
word pi-define file @ pi-source? pi-on @ and if 2drop else add-define end end

#pi-defined? [*, a:ptr | n:int] -> [* | flag:flag]
# defined?; when an image is gone on from the answer the source's line had, as
# other files may have defined the name since.
word pi-defined?
    file @ pi-source? not if defined? ret end
    pi-condn @ dup 1 + pi-condn!
    let k in
        k 512 >= if 1 pi-lines! defined? ret end
        pi-on @ if 2drop pi-conds k + u8@ ret end
        defined? dup pi-conds k + swap u8!
    end
end

#pi-flags-line [*, a:ptr | n:int] -> [*]
# A flags line's text: its options taken, when an image that is gone on from has
# not taken them.
word pi-flags-line
    file @ pi-source? if
        2dup pi-flags @ -rot fnv-bytes 1 + pi-flags!
        pi-on @ if 2drop ret end
    end
    flags-text
end

#pi-room-after [*, start:ptr | end:ptr] -> [* | room:int]
# Room for the text to grow in: src-free past it.
word pi-room-after
    let s e in
        e s - 2 / 0x10000 max e + 4095 + -4096 band
        dup src-free swap ! s -
    end
end

#pi-text-again [*, start:ptr, end:ptr, old:ptr | room:int] -> [*]
# The new text is in the old one's place: nothing of that after it.
word pi-text-again
    let s e old room in
        e s - room 1 - >= if pi-again end
        e old < if e old e - 0 fill-bytes end
        src-free s room + !
    end
end

#pi-block-hash [*, a:ptr | n:int] -> [* | h:int]
word pi-block-hash
    let a n in
        a n pi-text-hash dup 32 shr bxor 0xffffffff band
    end
end

#pi-num [* | p:ptr] -> [*, n:int | p:ptr]
# The number there, and what is after it and a blank.
word pi-num
    0
    let p n in
        while p u8@ '0' >= p u8@ '9' <= and do n 10 * p u8@ '0' - + n! p 1 + p! end
        n p u8@ ' ' == if p 1 + else p end
    end
end

#tb-start-line [*] -> [*]
# The line of the manifest for the next compile's pi-choose: how much text was
# read, pi-place, pi-shared, the imports (how many, each its two numbers) and the blocks'
# hashes.  (None when no images are used.)
word tb-start-line
    pi-path @ 0 == pi-file @ 0 == or pi-blocks @ 0 == or if ret end
    "start " tb-append src-free @ pi-start @ pi-room @ + - 0 max pi-end @ pi-start @ - + tb-dec ' ' tb-byte
    pi-place @ tb-hex ' ' tb-byte pi-shared @ tb-dec ' ' tb-byte pi-nimps @ tb-dec ' ' tb-byte
    pi-nimps @ 2 * for i in pi-imps @ i 8 * + @ tb-dec ' ' tb-byte end
    pi-nblocks @ for i in pi-blocks @ i 8 * + @ tb-hex ' ' tb-byte end
    '\n' tb-byte
end

#pi-line-end [*, a:ptr, n:int | line:int] -> [* | len:int]
# The length of the text up to the line's end (all of it: it has fewer lines).
word pi-line-end
    let a n line in
        0
        let k in
            line for
                a k + n k - 10 index_of_byte
                dup 0 < if drop n ret end
                k + 1 + k!
            end
            k
        end
    end
end

#pi-choose [*, a:ptr | n:int] -> [*]
# The places for the images of this compile chosen, in the source's text as it was
# read: its blocks' hashes and the files are compared with the manifest that the
# compile before left.  Only the choice is made so: that an image holds is seen
# when it is read.
word pi-choose
    0 pi-place! 0 pi-twice! 0 pi-line! 0 pi-raw-len! 0 pi-raw-len1! -1 pi-changed!
    let a n in
        n 4095 + 12 shr dup pi-nblocks! 1 max 8 * halloc pi-blocks!
        pi-nblocks @ for i in
            a i 12 shl + n i 12 shl - 4096 min pi-block-hash pi-blocks @ i 8 * + swap !
        end
        ct-tb-n @ bc-man @ bc-read
        let s m mn in
            m 0 == dup pi-first?! if ret end
            m mn "\nstart " text-find
            let k in
                k 0 >= if a n m k + 7 + m mn + pi-choose-by end
            end
            m hfree
            ct-tb-n s !
        end
        # (the text kept for the image)
        pi-raw-len @ pi-raw-len1 @ max
        let len in
            len if len halloc pi-copy! a pi-copy @ len copy-bytes end
        end
    end
end

#pi-choose-by [*, a:ptr, n:int, p:ptr | e:ptr] -> [*]
# The same by the manifest's start line's text at p (e: the manifest's end).
word pi-choose-by
    let a n p e in
        p pi-num p!
        PI-LEAST < if ret end
        a n pi-scan drop pi-raw-len1!
        p
        while p e < if p u8@ ' ' > else 0 end do p 1 + p! end
        p over - p 1 + p!
        p pi-num p!
        p pi-num p!
        p 0 0
        let was wasn shared nimps imps same line in
            nimps 2 * for p pi-num p! drop end
            # (the first block that is another)
            while p e < if p u8@ '\n' != same pi-nblocks @ < and else 0 end do
                ct-tb-n @ pi-blocks @ same 8 * + @ tb-hex
                let s in
                    ct-tb-n @ s -
                    let w in
                        w e p - < if p w ct-tb s + w s= else 0 end
                        ct-tb-n s !
                        not if break end
                        p w + 1 + p!
                    end
                end
                same 1 + same!
            end
            same 12 shl n min same!
            while p e < if p u8@ '\n' != else 0 end do p 1 + p! end
            p 1 + e pi-first-changed pi-changed!
            # (the import that reads it)
            pi-changed @ 0 >= if
                1 line!
                imps
                let q in
                    nimps for
                        q pi-num pi-num q!
                        let l before in before pi-changed @ <= if l line! end end
                    end
                end
            end
            shared if line if line shared min else shared end line! end
            line if a n line pi-line-end same min same! end
            # (the last form that starts and has its first line before there)
            a same + a pi-line-start
            let l in
                # (l: a line's end)
                while l a > do
                    l 1 - a pi-line-start
                    let q in
                        q l over - pi-form-at? if q a pi-after-form? else 0 end if
                            l a - pi-raw-len!
                            a q a - count-lines 1 + pi-line!
                            q l over - pi-text-hash pi-place!
                            ct-tb-n @ pi-place @ tb-hex
                            let s in
                                was wasn ct-tb s + ct-tb-n @ s - s= pi-twice!
                                ct-tb-n s !
                            end
                            ret
                        end
                        q l!
                    end
                end
            end
        end
    end
end

#pi-first-changed [*, p:ptr | e:ptr] -> [* | n:int]
# Of the manifest's lines at p, all but the first (the source's): how many hold
# before the first that does not, and the source (-1: all hold).
word pi-first-changed
    0
    let p e i in
        while p e < do
            p e over - 10 index_of_byte
            let n in
                n 0 < if break end
                i if p n bc-line-ok? 1 == not if i ret end end
                p n + 1 + p!
            end
            i 1 + i!
        end
        -1
    end
end

global pi-raw-end1          # the new text's ends
global pi-end1
global pi-aside             # the imports' prefixes while the source's are made
global pi-naside

#pi-read [*, start:ptr | end:ptr] -> [*]
# The source's text is there.
word pi-read
    let s e in
        pi-on @ if
            s e pi-raw-end @ pi-raw-room @ pi-text-again
            e pi-raw-end1!
        else
            s pi-raw! e pi-raw-end! s e pi-room-after pi-raw-room!
        end
        # (the prefixes in the texts are in their order: the source's first)
        pi-on @ if
            ains-n @ pi-ains @ - pi-naside!
            pi-naside @ 1 max Text.size * halloc pi-aside!
            ains-tab @ if ains-tab @ pi-ains @ Text.[] pi-aside @ pi-naside @ Text.size * copy-bytes end
            ains-n 0 !
        end
        1 pi-asked!
        s e over - pi-choose
    end
end

#pi-named [*, start:ptr | end:ptr] -> [*]
# Its names have their prefixes.
word pi-named
    0 pi-asked!
    let s e in
        pi-on @ if
            pi-units @ pi-units0 @ != s pi-start @ != or if pi-again end
            s pi-raw @ != if s e pi-end @ pi-room @ pi-text-again end
            e pi-end1!
            ains-n @ pi-ains!
            pi-naside @ if pi-aside @ ains-tab @ ains-n @ Text.[] pi-naside @ Text.size * copy-bytes end
            ains-n pi-naside @ +!
            pi-aside @ hfree
        else
            s pi-start! e pi-end! ains-n @ pi-ains!
            told-n @ 0 != pi-told-reading!
            s pi-raw @ == if pi-raw-room @ else s e pi-room-after end pi-room!
        end
    end
end

#pi-lists? [*, from:int | to:int] -> [* | flag:flag]
# A mapping an image does not have (im-list-maps asks): the arguments, which are
# each process's own, and the image gone on from.
word pi-lists? drop dup PI-AT == swap pi-head @ == or pi-writes @ and end

#pi-unit [*, a:ptr | n:int] -> [*]
# A unit is asked for (ns-unit) by that path or alias.
word pi-unit pi-asked @ if pi-units @ rot rot fnv-bytes 1 + pi-units! else 2drop end end

#pi-parsed [*] -> [*]
# The source's text is what the parser is to read: where the images are made.
word pi-parsed
    0 pi-at! 0 pi-at-last! 0 pi-far! 0 pi-looked!
    pi-on @ if
        pi-lines @ pi-flags @ pi-flags0 @ != or if pi-again end
        # (where this one goes on is not known yet: places before it are passed)
    else
        0 pi-base!
    end
    pi-lines @ nseps @ 0 >= or if "none written: a frontend, a separator, or more than 512 ifdef lines" pi-tell ret end
    pi-line @ pi-raw-len1 @ or not if
        pi-first? @ if "none written: nothing was kept of a compile before this one (there was none, or it told something)"
        else "none written: the program has less than 200 KB of text" end pi-tell
    end
    cur @ src-end @ over -
    let a n in
        pi-line @ if
            a n pi-line @ pi-line-end a + pi-far!
            pi-far @ 1 - a pi-line-start pi-target-last!
            # (the code before it: from its line on)
            pi-target-last @
            let p in
                begin
                    p a <= if break end
                    p 1 - a pi-line-start p!
                    p pi-far @ pi-skip pi-target-last @ < if break end
                again
                p pi-at-last!
            end
        end
        # (the first place, unless something before it changed)
        pi-raw-len1 @ pi-on @ not and pi-line @ 0 == pi-raw-len @ pi-raw-len1 @ > or and if
            a n pi-scan nip a + dup pi-at! pi-target! 0 pi-last!
        else
            pi-next
        end
    end
end

#pi-next [*] -> [*]
# The second place is the next.
word pi-next
    pi-at-last @ pi-at! pi-target-last @ pi-target! 1 pi-last! 0 pi-at-last!
end

#pi-amount [*] -> [* | n:int]
# How much text has been read.
word pi-amount src-free @ pi-start @ pi-room @ + - cur @ pi-start @ - + end

# ---- Writing -------------------------------------------------------------------

#pi-here [*] -> [*]
# The parser is near or past the next place, between two forms.
word pi-here
    cur @ pi-end @ pi-skip pi-target @ pi-end @ pi-skip
    let at to in
        at to < if ret end
        at to == not if "the code before it does not end there" pi-no
        elif pi-last @ pi-twice @ not and if "the last edit is the first one there" pi-no
        elif pi-last @ pi-looked @ and if "compile-time code there looked at the text after it" pi-no
        else pi-save end
        pi-last @ if 0 pi-at! 0 pi-far! else pi-next end
    end
end

#pi-text-hash [*, a:ptr | n:int] -> [* | h:int]
word pi-text-hash
    let a n in
        n -8 band
        let whole in a whole pi-hash a whole + n whole - fnv-bytes end
    end
end

#pi-save [*] -> [*]
# The parser is at the source's start's end: the image made.
word pi-save
    # (enough to be worth it, and what was read is what the compile before read)
    pi-amount PI-LEAST < if "less than 200 KB of text is before it" pi-no ret end
    pi-amount pi-base @ == if ret end
    pi-amount pi-base @ - PI-MORE < if "less than 100 KB of text is between it and the last image" pi-no ret end
    pi-changed @ 0 >= if bc-deps @ List.count@ pi-changed @ > if "a file that is read before it changed" pi-no ret end end
    # (no errors, no effects, nothing half read, nothing of this process alone;
    # what was told is in the image, see pi-continue)
    bc-notes @ dg-errs @ or if "a message was told before it that the cache does not keep" pi-no ret end
    pi-told-reading @ if "reading the file told something before its first form" pi-no ret end
    bc-fx @ if "compile-time code before it did what an image does not have (files, the clock, processes)" pi-no ret end
    nseps @ 0 < mdepth @ 0 == and ct-pend-n @ 0 == and prio-set @ 0 == and md-pend-n @ 0 == and ctl-n @ 0 == and
    ns-popen @ 0 == and mem-fd @ -2 == and helper-in @ 0 == and map-next @ 0 != and
    not if "something is half read there, or compile-time code's memory is shared by then" pi-no ret end
    61 for i in pi-fds @ i shr 1 band 0 == if i 3 + 1 0 syscall.fcntl 0 >= if "a file is open there" pi-no ret end end end
    pi-dry @ if "-v (a compile without it writes one)" pi-no ret end
    "written: the program before line " lineno @ pi-tell-at
    pi-kept @ pi-to! &pi-note-cell pi-cells
    tok-count @ log-at pi-log @ ReadToken.size copy-bytes
    pi-last @ if pi-far @ else cur @ end pi-sum-end!
    pi-start @ pi-sum-end @ over - pi-text-hash pi-textsum!
    pi-amount pi-base!
    # (clone without a signal at its end: no wait of l2s's for another
    # process gets this one)
    0 0 0 0 0 syscall.clone
    dup 0 == if pi-child end
    # (L2_PREFIX_IMAGE=wait: for the tests; __WALL)
    dup 0 > "L2_PREFIX_IMAGE" env-value dup if dup strlen "wait" s= end and if 0 0x40000000 0 syscall.wait4 end
    drop
end

#pi-child [*] -> [*]
# This process, a copy of l2s, writes the image.
word pi-child
    # (close_range: nobody waits for what this process has open)
    0 0xffffffff 0 syscall.close_range drop
    0 0 10 syscall.setpriority drop
    map-next @ pi-zone!
    # (l2s's own memory is not its executable's any more)
    pi-head @ if pi-head @ pi-image dup ImageHead.own@ im-own! ImageHead.own_end@ im-own-end! end
    pi-own-pages
    0 IM-ROOM 3 0x4021 -1 0 syscall.mmap
    ct-tb-n @
    let o:ImageOut s in
        o 0 < if 1 syscall.exit_group drop end
        o im-out!
        o.head.addr
        let h:ImageHead in
            IM-MAGIC h.magic! IM-VERSION h.version! 3 h.kind! 4096 h.bytes!
            "/proc/self/exe\0" drop o.exe.addr 4096 syscall.readlink 0 max o.exe_len!
            "/proc/self/pagemap\0" drop 0x80000 0 syscall.open o.pagemap!
            "/proc/self/mem\0" drop 0x80000 0 syscall.open o.mem!
            o.pagemap@ 0 < o.mem@ 0 < or if 1 syscall.exit_group drop end
            pi-last @ if pi-path @ else pi-path1 @ end dup strlen tb-append '.' tb-byte syscall.getpid tb-dec s tb-cstr
            let new in
                # (a file without a name until it is whole: a build directory
                # can be removed meanwhile, and nothing is left when this
                # process is stopped; O_TMPFILE, which not every file system
                # has)
                bc-dir @ 0x490002 384 syscall.open
                dup 0 < if drop new 0x800c2 384 syscall.open 0 else 1 end
                let fd unnamed in
                    fd 0 < if 1 syscall.exit_group drop end
                    1 pi-writes!
                    fd 4096 im-write 0 == if fd h pi-rest else 0 end
                    if unnamed if fd new pi-give-name else 1 end else 0 end
                    if new pi-last @ if pi-path @ else pi-path1 @ end syscall.rename 0 == else 0 end
                    not if new syscall.unlink drop 1 syscall.exit_group drop end
                end
            end
        end
    end
    pi-prune
    0 syscall.exit_group drop
end

#pi-give-name [*, fd:int | path:ptr] -> [* | flag:flag]
# The open file without a name has that one.
word pi-give-name
    ct-tb-n @
    let fd path s in
        "/proc/self/fd/" tb-append fd tb-dec
        # (AT_SYMLINK_FOLLOW)
        -100 s tb-cstr -100 path 0x400 syscall.linkat 0 ==
    end
end

#pi-rest [*, fd:int | i:ImageHead] -> [* | flag:flag]
# The head, and what is after the image.
word pi-rest
    let fd i:ImageHead in
        ct-tb-n @ pi-ends-of
        let s ends nends in
            4096 halloc
            let h:PrefixHead in
                h 4096 0 fill-bytes
                PI-MAGIC h.magic!
                i.bytes@ 4096 + h.rest!
                h.rest@ h.ends! nends h.nends!
                ends nends 8 * tb-append
                h.rest@ ct-tb-n @ s - + h.args! pi-argn @ h.args_len!
                PI-AT 0x100000 + as ptr pi-argn @ tb-append
                h.rest@ ct-tb-n @ s - + h.text!
                pi-copy @ pi-last @ if pi-raw-len @ else pi-raw-len1 @ end dup h.text_len! tb-append
                h.rest@ ct-tb-n @ s - + h.deps!
                1 tb-dep-lines not if 0 ret end
                h.rest@ ct-tb-n @ s - + h.deps@ - h.deps_len!
                while ct-tb-n @ s - 7 band do 0 tb-byte end
                h.rest@ ct-tb-n @ s - + h.bytes!
                pi-s12 @ h.rsp12! pi-s13 @ h.rsp13! pi-zone @ h.zone!
                fd h.rest@ 0 syscall.lseek drop
                # (fd may be 2 here, all others are closed)
                fd ct-tb s + ct-tb-n @ s - write-plain
                fd h 4096 0 syscall.pwrite64 4096 == not if 0 ret end
                0 h.bytes@ 1 1 fd 0 syscall.mmap
                let all:PrefixHead in
                    all 0 < if 0 ret end
                    all.bytes@ h.bytes@ == not if 0 ret end
                    all pi-sum h.sum!
                end
                fd h 4096 0 syscall.pwrite64 4096 ==
            end
        end
    end
end

:asm pi-find [*, a:ptr:rsi, n:int:rcx, x:int:rdx, y:int:r8, out:ptr:rdi | k:int:rax] -> [* | k:int:rax] {
    ; (k more of the n bytes' cells that are x or y at out)
    lea rcx, [rsi + rcx]
.next:
    cmp rsi, rcx
    jae .done
    mov r9, [rsi]
    cmp r9, rdx
    je .one
    cmp r9, r8
    je .one
    add rsi, 8
    jmp .next
.one:
    cmp rax, 65536
    jae .done
    mov [rdi + rax*8], rsi
    inc rax
    add rsi, 8
    jmp .next
.done:
}
;

#pi-ends-of [*] -> [*, ends:ptr | n:int]
# The cells of the image that are the source's text's end, as it was read or as
# it is parsed.
word pi-ends-of
    im-out @ 65536 8 * zero-pages 0
    let o:ImageOut out k in
        o.head.addr ImageHead.nruns@ for i in
            o IM-RUNS + i ImageRun.size * +
            let r:ImageRun in r.at@ as ptr r.bytes@ pi-raw-end @ pi-end @ out k pi-find k! end
        end
        out k
    end
end

#pi-prune [*] -> [*]
# At most half of what the cache may hold is images: the ones used longest ago
# go first.  And what a writer that was stopped left (an hour old).
word pi-prune
    bc-max-mb
    dup 0 <= if drop ret end
    512 * 1024 *
    let limit in
        begin
            bc-dir @ dir-names 0 0 0
            let l total oldest at in
                l List.count@ for i in
                    l i list-text
                    let a n in
                        a n ".image" ends_with? not if a n ".image." text-find 0 >= else 0 end if
                            bc-dir @ a n path-in
                            let p in
                                p statbuf syscall.newlstat 0 == if
                                    0 syscall.time statbuf Stat.mtime@ - 3600 > if p syscall.unlink drop end
                                end
                            end
                        end
                        a n ".image" ends_with? if
                            bc-dir @ a n path-in
                            let p in
                                p statbuf syscall.newlstat 0 == if
                                    statbuf Stat.size@ total + total!
                                    statbuf Stat.mtime@ 1000000000 * statbuf Stat.mtime_ns@ +
                                    let t in oldest 0 == t at < or if p oldest! t at! end end
                                end
                            end
                        end
                    end
                end
                total limit <= oldest 0 == or if ret end
                oldest syscall.unlink 0 != if ret end
            end
        again
    end
end

# ---- Going on ------------------------------------------------------------------

#pi-dep-id [* | i:int] -> [*]
# The identity of the i-th file read is what the file has now.
word pi-dep-id
    let i in
        bc-deps @ i list-text 1 - swap 1 + swap bc-dep-id
        bc-ids @ i list-at bc-ids @ dup List.count@ 1 - list-at Value.payload@ Value.payload!
        bc-ids @ dup List.count@ 1 - List.count!
    end
end

#pi-renew-ids [*] -> [*]
# The files the image read that were written again since, with the text they had:
# their new times are taken (else bc-save would have them changed meanwhile, and
# keep nothing).
word pi-renew-ids
    pi-head @ bc-deps @ List.count@
    let h:PrefixHead n in
        1
        let i in
            while i n < do
                bc-ids @ i list-text
                let a an in
                    an if a u8@ '-' != else 0 end if
                        bc-deps @ i list-text drop 1 +
                        ct-tb-n @
                        let path s in
                            path tb-identity if ct-tb s + ct-tb-n @ s - a an s= else 0 end not if
                                # (its line in the image: IDENTITY HASH PATH; the
                                # new identity is from before its text is read)
                                ct-tb-n s ! i pi-dep-id
                                a an tb-append ' ' tb-byte path tb-file-hash not if pi-again end
                                ' ' tb-byte path dup strlen tb-append '\n' tb-byte
                                h h.deps@ + h.deps_len@ ct-tb s + ct-tb-n @ s - text-find 0 < if pi-again end
                            end
                            ct-tb-n s !
                        end
                    end
                end
                i 1 + i!
            end
        end
    end
end

#told-again [*] -> [*]
# Something is told.  While the source is read again, before pi-continue, what was
# told for it at first is not known apart: from nothing then.
word told-again
    pi-on @ if pi-again end
end

#pi-continue [*] -> [*]
# The new text is ready: the parser's state is the image's from here on.
word pi-continue
    0 pi-on!
    pi-head @ pi-raw-end @ pi-end @
    let h:PrefixHead e0 e1 in
        h.nends@ for i in
            h h.ends@ + i 8 * + @
            let c in c @ e1 == if c pi-end1 @ ! elif c @ e0 == if c pi-raw-end1 @ ! end end
        end
    end
    pi-kept @ pi-to! &pi-set-cell pi-cells
    pi-log @ tok-count @ log-at ReadToken.size copy-bytes
    "used: goes on from line " lineno @ pi-tell-at
    # (the names before it as they were)
    pi-start @ pi-sum-end @ over - pi-text-hash pi-textsum @ != if pi-again end
    pi-amount pi-base!
    pi-raw-end1 @ pi-raw-end! pi-end1 @ pi-end!
    # (what was noted of the text after it)
    dfr-tab8 @ if dfr-tab8 @ DeferText.size 8 * 0 fill-bytes end
    0 dfr-clear! 0 dfr-clear-to! 0 dfr-clear-in!
    # (the source read is this one)
    0 pi-dep-id
    pi-renew-ids
    # (what was told before is told again)
    told @ told-n @ told-out
end
