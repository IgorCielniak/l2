# Of l2s.sl, the compiler, which imports this file in its place: definitions by handle,
# parser positions, macro context, separators.

# ---- Definitions by handle --------------------------------------------------
#
# A definition's handle (kind 11) is its entry.  The words that take a handle
# or a name share their work: the flag given says which is popped.

# A definition word's string argument (the word the one running): another
# value is a definition argument type error, an empty name an invalid one.
[*, what-addr:ptr | what-n:int] -> [*, addr:ptr | n:int]
word cpop-def-text
    let wa wn in
        cpop
        let k v in
            k 1 != if
                ct-tb-n @
                let s in
                    "[definition-argument-type] " tb-append tb-top-frame " expects a string " tb-append
                    wa wn tb-append ", got " tb-append k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            v str-text
            # (a name, the one four-letter "n..." text given)
            wn 4 == wa u8@ 'n' == and
            over 0 == and if
                ct-tb-n @
                let s in
                    "[definition-argument-invalid] " tb-append tb-top-frame
                    ": definition name must not be empty" tb-append
                    s tb-take str-text fail-tok
                end
            end
        end
    end
end

# The target popped: a definition handle (the flag set) or
# a name (its definition seen; 0: none).
[* | bool] -> [* | entry:Entry]
word cpop-target
    if
        11 cpop-kind
        dup md-pend-h == if
            drop "[definition-modifier-invalid] the definition after the modifier is not read yet (read it in a word ct-modifier-later names)" md-ctx-fail
        end
    else
        "name" cpop-def-text find-name
    end
end

global af-file              # addr-file's last answer, and nfiles then
global af-n

# The file whose text the address is in (0: none).
[* | addr:ptr] -> [* | file:File]
word addr-file
    let a in
        # (most often the file of the last address asked about)
        af-n @ nfiles @ == if af-file @ let f:File in f.start@ a <= f.end@ a > and if f ret end end end
        nfiles @ for
            nfiles @ r@ - files entry
            dup File.start@ a <= over File.end@ a > and if
                dup af-file! nfiles @ af-n!
                ret
            end
            drop
        end
        0
    end
end

# The origin of the keyword before the name,
# a token compile-time code emitted (nil: none).
[* | name-addr:ptr] -> [*, kind:int | payload:any]
word emitted-def-origin
    1 -
    let q in
        256
        let k in
            while k 0 > and-if q u8@ 33 < end do -1 q+! -1 k+! end
        end
        # (the keyword's start)
        40
        let k in
            while k 0 > and-if q 1 - u8@ 32 > end do -1 q+! -1 k+! end
        end
        q ao-find dup if
            let r:Origin in
                r.kind@ 0 == if 8 r.from@ token-origin-map ret end
                # (in a source's text: the keyword there)
                r.from@ q r.at@ - + src-word-origin ret
            end
        end
        drop
        # (a macro of text's expansion: where its bytes came from)
        q pool >= q pool-free @ < and if
            q xm-src src-word-origin ret
        end
        7 0
    end
end

# The origin of the word of a source's text there
# (nil: none).
[* | addr:ptr] -> [*, kind:int | payload:any]
word src-word-origin
    dup addr-file
    let p f:File in
        f 0 == if 7 0 ret end
        p 0
        let q k in
            while q f.end@ < and-if q u8@ 32 > end do 1 q+! 1 k+! end
            f.start@ f file-abs-path norm-path p f.start@ - dup k + text-origin
        end
        8 swap
    end
end

# In a cimport's declarations (that cimport's then in
# cimp-a, cimp-e, cimp-ls and cimp-f).
[* | addr:ptr] -> [* | bool]
word in-cimp?
    let a in
        a cimp-a @ >= a cimp-e @ < and if 1 ret end
        cimp-n @
        let i in
            while i 0 > do
                -1 i+!
                cimp-tab @ i CimportText.[]
                let t:CimportText in
                    a t.start@ >= a t.end@ < and if
                        cimp-a t.start@ ! cimp-e t.end@ ! cimp-ls t.line_start@ ! cimp-f t.file@ !
                        1 ret
                    end
                end
            end
        end
        0
    end
end

# The place of the byte of a cimport's declarations: on the cimport's line, at
# its column in its own line.
[* | addr:ptr] -> [* | addr:ptr]
word cimp-place
    dup
    let a q in
        while q cimp-a @ > and-if q 1 - u8@ '\n' != end do -1 q+! end
        cimp-ls @ a q - +
    end
end

# The origin of the token there, in a cimport's
# declarations.
[* | addr:ptr] -> [*, kind:int | payload:any]
word cimp-origin
    0
    let a k in
        while a k + cimp-e @ < and-if a k + u8@ 32 > end do 1 k+! end
        cimp-f @ File.start@ cimp-f @ file-abs-path norm-path a cimp-place cimp-f @ File.start@ - dup k + text-origin
        8 swap
    end
end

# def-origin; of a struct's word once the struct is read: the struct's name.
[* | entry:Entry] -> [*, kind:int | payload:any]
word md-place
    dup def-origin
    let e k p in
        k 7 == if e lw-rec Def.shown@ dup if dup addr-file if src-word-origin ret end end drop end
        k p
    end
end

# The origin of the definition's name (nil: none).
[* | entry:Entry] -> [*, kind:int | payload:any]
word def-origin
    # (code outside of definitions: where it begins)
    dup dup Entry.name@ swap Entry.name_len@ "__l2s_top_" starts? if
        dup def-places drop src-place dup if nip src-word-origin ret end drop
    end
    dup Entry.flags@ 0x200000 band if
        so-get dup addr-file 1 rot rot
    else
        dup Entry.kind@ 7 == swap
        def-name-at
        dup addr-file
    end
    let ext p f:File in
        # (a frontend's tokens, read as a text after the file's: the token's
        # origin, as the tokens compile-time code emits)
        f 0 != and-if p f.start@ - f.end@ f.start@ - < p ao-find 0 != and end if
            p emitted-def-origin ret
        end
        # (a struct's word: at the struct's name)
        f 0 == gen-at GenAt.at@ 0 != and and-if p gen-at GenAt.start@ >= p gen-at GenAt.end@ < and end if
            gen-at GenAt.at@ in-cimp? if gen-at GenAt.at@ cimp-origin ret end
            gen-at GenAt.at@ src-word-origin ret
        end
        # (a cimport's declaration: its keyword's, extern or const)
        p in-cimp? if
            p
            let q in
                while q cimp-a @ > and-if q 1 - u8@ '\n' != end do -1 q+! end
                ext if
                    while q 7 + p < and-if q 7 "extern " s= not end do 1 q+! end
                else
                    p 1 -
                    let r in
                        while r q > and-if r u8@ 33 < end do -1 r+! end
                        while r q > and-if r 1 - u8@ 32 > end do -1 r+! end
                        r q!
                    end
                end
                q cimp-origin ret
            end
        end
        f 0 == if
            # (a source ct-definition-register-source read: its text's)
            p rs-region dup if
                "<ct-definition-register-source>" ct-str
            else
                # (read from what compile-time code emitted: its keyword's
                # token's origin)
                drop p emitted-def-origin ret
            end
        else
            f.start@ f file-abs-path norm-path
        end
        let b0 pth in
        # (the place of the keyword the name follows, word, :asm or macro; an
        # extern's, its line's first word)
        p 1 -
        let q in
            while q b0 >= and-if q u8@ 33 < end do -1 q+! end
            q b0 >= if
                while q b0 >= and-if q u8@ 32 > end do -1 q+! end
                q 1 + p!
                ext if
                    while q b0 >= and-if q u8@ '\n' != end do
                        q u8@ 32 > if q p! end
                        -1 q+!
                    end
                end
            end
        end
        b0 pth p b0 -
        let base path st in
            base st + 0
            let q k in
                while q base st + 4096 + < and-if q u8@ 32 > end do
                    1 q+! 1 k+!
                end
                base path st st k + text-origin
            end
        end
        8 swap
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm rs-regs { lea rax, [rel l2s_vars + 0xed8] } ;       # the texts ct-definition-register-source read
[*] -> [* | p:ptr:rax]
inline :asm rs-nregs { lea rax, [rel l2s_vars + 0xee0] } ;      # (ReadText)
global rs-src   # that word's record, of the text rs-region found last (0: none)

# A text ct-definition-register-source reads.
[*, addr:ptr | n:int] -> [*]
word rs-region-add
    rs-regs @ 0 == if "rs-regs" grow-table rs-regs swap ! end
    rs-regs @ rs-nregs @ ReadText.[]
    let a n q:ReadText in
        a q.at! n q.len! emit-src @ q.by!
        a ow-forget
    end
    rs-nregs rs-nregs @ 1 + !
end

# n bytes of text moved: the regions in them too.
[*, from:ptr, to:ptr | n:int] -> [*]
word rs-moved
    let f t n in
        rs-nregs @
        let k in
            0
            let i in
                while i k < do
                    rs-regs @ i ReadText.[]
                    let q:ReadText in
                        q.at@ f >= q.at@ f n + < and if
                            q.at@ f - t + q.len@ rs-region-add
                            rs-regs @ rs-nregs @ 1 - ReadText.[] q.by@ ReadText.by!
                        end
                    end
                    1 i+!
                end
            end
        end
    end
end

# A definition compile-time code registered, compiled
# again after the input (the first compile stands: no events of it again).
[* | entry:Entry] -> [* | bool]
word rs-again?
    dup Entry.name@ dup sb-pa @ >= swap sb-pe @ < and if drop 1 ret end
    tail-quiet @ if Entry.name@ rs-region 0 != else drop 0 end
end

# The text a body set by compile-time code is read again from (its
# definition's events published at the change)
[*] -> [* | p:ptr:rax]
inline :asm sb-pa { lea rax, [rel l2s_vars + 0xfb8] } ;
[*] -> [* | p:ptr:rax]
inline :asm sb-pe { lea rax, [rel l2s_vars + 0xfc0] } ;

# start, or 0: the start of the text ct-definition-register-source
# read that holds the address.
[* | addr:ptr] -> [* | start:ptr]
word rs-region
    rs-nregs @
    let a i in
        while i 0 > do
            -1 i+!
            rs-regs @ i ReadText.[]
            let q:ReadText in
                q.at@ a <= q.at@ q.len@ + a > and if q.by@ rs-src! q.at@ ret end
            end
        end
        0
    end
end

# The name of the definition's kind.
[* | entry:Entry] -> [*, addr:ptr | n:int]
word def-kind-text
    let e:Entry in
        e.kind@ 5 == e.flags@ 2 band or e.kind@ 1 == or if
            "macro" ret
        end
        e.kind@ 7 == if
            "external" ret
        end
        e.flags@ 0x200010 band if
            "assembly" ret
        end
        "l2"
    end
end

# The definition's record (as ct-definition-get's).
[* | entry:Entry] -> [* | map:CtMap]
word def-record
    map-make
    let e:Entry m in
        m "handle" 11 e map-sput
        m "name" 1 e.name@ e.name_len@ ct-str map-sput
        e own-of @ 0 > if
            m "owner" 1 e own-of @ @ map-sput
        else
            m "owner" 7 0 map-sput
        end
        m "eligible?" 0 e entry-eligible? 0 != map-sput
        m "priority" 0 e.prio@ map-sput
        m "selected?" 0 e.seen@ 0 != map-sput
        m "kind" 1 e def-kind-text ct-str map-sput
        m "immediate?" 0 e.flags@ 1 band 0 != map-sput
        m "compile-only?" 0 e.flags@ 4 band 0 != map-sput
        m "runtime-only?" 0 e.flags@ 2048 band 0 != map-sput
        m "inline?" 0 e.kind@ 2 == e.flags@ 0x800000 band 0 == and e.flags@ 0x80 band 0 != or map-sput
        m "preserve?" 0 e.flags@ 512 band 0 != map-sput
        m "prefer-l2?" 0 e.flags@ 8 band 0 != map-sput
        m "compile-time-intrinsic?" 0 0 map-sput
        m "runtime-intrinsic?" 0 0 map-sput
        m "emission-intrinsic?" 0 0 map-sput
        m "source-origin" e def-origin map-sput
        m
    end
end

# ct-definition-get(-by-name).
[* | bool] -> [*]
word b-def-get
    cpop-target
    dup 0 == if
        drop 7 0 cpush 0 cpush-int ret
    end
    def-record 8 swap cpush 1 cpush-int
end

[*] -> [* | p:ptr:rax]
inline :asm ds-tab { lea rax, [rel l2s_vars + 0x1e10] } ;      # the declarations' places (DefText; halloc'd)
[*] -> [* | p:ptr:rax]
inline :asm ds-n { lea rax, [rel l2s_vars + 0x1e18] } ;        # how many
[*] -> [* | p:ptr:rax]
inline :asm ds-cap { lea rax, [rel l2s_vars + 0x1e20] } ;      # and room for how many
[*] -> [* | p:ptr:rax]
inline :asm ds-kw { lea rax, [rel l2s_vars + 0x1e28] } ;       # the keyword of the declaration being read
[*] -> [* | p:ptr:rax]
inline :asm ds-end { lea rax, [rel l2s_vars + 0x1e30] } ;      # and its end, when read before its entry is made

[*] -> [* | p:ptr:rax]
inline :asm mt-tab { lea rax, [rel l2s_vars + 0x1e40] } ;      # the texts macros' expansions gave (MacroText; halloc'd)
[*] -> [* | p:ptr:rax]
inline :asm mt-n { lea rax, [rel l2s_vars + 0x1e48] } ;        # how many
[*] -> [* | p:ptr:rax]
inline :asm mt-cap { lea rax, [rel l2s_vars + 0x1e50] } ;      # and room for how many
[*] -> [* | p:ptr:rax]
inline :asm mt-on { lea rax, [rel l2s_vars + 0x1e58] } ;       # what is emitted now is a macro's expansion

# Text a macro's expansion gave, read as input.
[*, start:ptr | end:ptr] -> [*]
word mt-note
    mt-n @ mt-cap @ >= if
        mt-cap @ 2 * 256 max
        let c in
            c MacroText.size * halloc
            let t in
                mt-tab @ if
                    mt-tab @ t mt-n @ MacroText.size * copy-bytes
                    mt-tab @ hfree
                end
                mt-tab t ! mt-cap c !
            end
        end
    end
    mt-tab @ mt-n @ MacroText.[]
    let a n q:MacroText in
        a q.start! n q.end!
    end
    mt-n mt-n @ 1 + !
end

# In text a macro's expansion gave.
[* | addr:ptr] -> [* | bool]
word mt-in?
    mt-n @
    let a i in
        while i 0 > do
            -1 i+!
            mt-tab @ i MacroText.[]
            let q:MacroText in
                a q.start@ >= a q.end@ < and if 1 ret end
            end
        end
        0
    end
end

# The place of an :asm, const, extern or callback declaration
# (which has no body record), for its source.
[*, entry:Entry, start:ptr | end:ptr] -> [*]
word ds-note
    ds-n @ ds-cap @ >= if
        ds-cap @ 2 * 256 max
        let c in
            c DefText.size * halloc
            let t in
                ds-tab @ if
                    ds-tab @ t ds-n @ DefText.size * copy-bytes
                    ds-tab @ hfree
                end
                ds-tab t ! ds-cap c !
            end
        end
    end
    ds-tab @ ds-n @ DefText.[]
    let e a n q:DefText in
        e q.entry! a q.start! n q.end!
    end
    ds-n ds-n @ 1 + !
end

# Its declaration's place, the last one noted (0 0: none).
[* | entry:Entry] -> [*, start:ptr | end:ptr]
word ds-find
    ds-n @
    let e i in
        while i 0 > do
            -1 i+!
            ds-tab @ i DefText.[]
            let q:DefText in
                q.entry@ e == if q.start@ q.end@ ret end
            end
        end
        0 0
    end
end

# Where the byte at addr was written: addr in a file's text; in text
# compile-time code emitted, where its record says that text came from
# (0: neither, as a macro's expansion).
[* | addr:ptr] -> [* | addr:ptr]
word src-place
    dup addr-file if ret end
    dup in-cimp? if ret end
    dup rs-region if ret end
    dup ao-find
    let a r:Origin in
        r 0 == if 0 ret end
        r.kind@ 0 == if
            # (a token value's: where it was written, when its text is
            # there, as a quotation's tokens; not one made from a value)
            r.from@
            let tv:TokenValue in
                tv.origin@ if 0 ret end
                tv.file@ tv.at@
                let f:File p in
                    f 0 == p 0 == or if 0 ret end
                    p f.start@ < p f.end@ >= or if 0 ret end
                    r.at@ tv.len@ p tv.len@ s= not if 0 ret end
                    p a r.at@ - + ret
                end
            end
        end
        r.from@ a r.at@ - +
    end
end

# The text the address is in: a file's entry, the start of a text
# ct-definition-register-source read, or of a cimport's declarations
# (0: none).
[* | addr:ptr] -> [* | id:ptr]
word src-region
    dup addr-file dup if nip ret end
    drop dup rs-region dup if nip ret end
    drop in-cimp? if cimp-a @ else 0 end
end

# The text of a file imported `as NAME` as written: the text read is a copy
# with NAME. before the file's own names, but a definition's source is the
# file's.
[*, addr:ptr, n:int | region:ptr] -> [* | str:StrRec]
word unalias-text
    let a n f:File in
        f files < f files nfiles @ File.[] >= or if a n ct-str ret end
        f.alias_len@ 0 == if a n ct-str ret end
        f.alias@ f.alias_len@
        ct-tb-n @ 0
        let al ak s i in
            while i n < do
                # (NAME. at a token's start: left out)
                i 0 == or-if a i + 1 - u8@ dup 33 < swap '&' == or end
                i ak + n < and and-if
                    a i + ak al ak s= a i + ak + u8@ '.' == and
                end
                if
                    ak 1 + i+!
                else
                    a i + u8@ tb-byte
                    1 i+!
                end
            end
            s tb-take
        end
    end
end

# The start of the keyword before a definition's name.
[* | name-addr:ptr] -> [* | addr:ptr]
word def-keyword
    dup addr-file dup if File.start@ back-token ret end
    drop
    # (text compile-time code emitted: as emitted-def-origin reads it)
    1 -
    let q in
        256
        let k in
            while k 0 > and-if q u8@ 33 < end do -1 q+! -1 k+! end
        end
        40
        let k in
            while k 0 > and-if q 1 - u8@ 32 > end do -1 q+! -1 k+! end
        end
        q
    end
end

# Where the definition's text starts and ends, in what the parser read
# (0 0: not known).
[* | entry:Entry] -> [*, start:ptr | end:ptr]
word def-places
    dup ds-find
    let e:Entry s n in
        s 0 == if
            e.ct@ 0 == if 0 0 ret end
            e.ct@ CtBody.until@ 0 == if 0 0 ret end
            e.name@ def-keyword e.ct@ CtBody.until@ ret
        end
        s n
    end
end

[*] -> [* | p:ptr:rax]
inline :asm sbo-tab { lea rax, [rel l2s_vars + 0x1e60] } ;     # the places of definitions whose bodies were set (BodyText)
[*] -> [* | p:ptr:rax]
inline :asm sbo-n { lea rax, [rel l2s_vars + 0x1e68] } ;       # how many

# The places of from's definition noted as to's.
[*, to:Entry | from:Entry] -> [*]
word ds-copy
    def-places
    let t a n in
        a if t a n ds-note end
    end
end

# A body set (ct-definition-set-body): the definition read again from the
# new body keeps its source.
[* | entry:Entry] -> [*]
word sbo-add
    dup def-places
    let e:Entry a n in
        a 0 == if ret end
        sbo-tab @ 0 == if "sbo-tab" grow-table sbo-tab swap ! end
        sbo-tab @ sbo-n @ BodyText.[]
        let q:BodyText in
            e.name@ q.name! e.name_len@ q.name_len! a q.start! n q.end! e lw-rec Def.effect@ q.effect!
        end
        sbo-n sbo-n @ 1 + !
    end
end

# The token, a definition's name in the text a set body gave: the start of
# its declaration before (0: none).
[*] -> [* | start:ptr]
word sbo-decl
    sb-pa @ 0 == if 0 ret end
    tok @ sb-pa @ < tok @ sb-pe @ >= or if 0 ret end
    sbo-n @
    let i in
        while i 0 > do
            -1 i+!
            sbo-tab @ i BodyText.[]
            let q:BodyText in
                q.name@ q.name_len@ tok @ tok-len @ s= if q.start@ ret end
            end
        end
        0
    end
end

# A definition read from the text a set body gave: the places of the
# definition before it.
[* | entry:Entry] -> [*]
word sbo-apply
    let e:Entry in
        sb-pa @ 0 == if ret end
        tok @ sb-pa @ < tok @ sb-pe @ >= or if ret end
        sbo-n @
        let i in
            while i 0 > do
                -1 i+!
                sbo-tab @ i BodyText.[]
                let q:BodyText in
                    q.name@ q.name_len@ e.name@ e.name_len@ s= if
                        e q.start@ q.end@ ds-note
                        e lw-rec let r:Def in r.effect@ 0 == if q.effect@ r.effect! end end
                        ret
                    end
                end
            end
        end
    end
end

# The definition's text, its first token to its end, when both were
# written in one file (0: not known): a macro's expansion has none, and
# neither has a definition emitted by compile-time code whose keyword is in
# one file and end in another.
[* | entry:Entry] -> [* | str:StrRec]
word def-source
    def-span dup 0 == if 2drop 0 ret end
    2 pick src-region unalias-text
end

# def-source's text as l2s reads it: in a file imported `as NAME` (or in a
# private block) with what it put before the names (0 0: not known).
[* | entry:Entry] -> [*, addr:ptr | n:int]
word def-span
    def-places
    let s n in
        s 0 == if 0 0 ret end
        s mt-in? n 1 - mt-in? or if 0 0 ret end
        # (the last token's start placed, its end after it: a token value's
        # record is at its start)
        s src-place
        n dup 256 - back-token dup src-place
        dup if swap n swap - + 1 - else nip end
        let a b in
            a 0 == b 0 == or if 0 0 ret end
            a src-region
            let f in
                f 0 == if 0 0 ret end
                b src-region f != if 0 0 ret end
                b a < if 0 0 ret end
                a b 1 + a -
            end
        end
    end
end

# The start of the token before addr (not before floor).
[*, addr:ptr | floor:ptr] -> [* | addr:ptr]
word back-token
    let p fl in
        while p fl > and-if p 1 - u8@ 32 <= end do
            -1 p+!
        end
        while p fl > and-if p 1 - u8@ 32 > end do
            -1 p+!
        end
        p
    end
end

# ct-definition-source(-by-name).
[* | bool] -> [*]
word b-def-source
    cpop-target
    dup if
        def-source
    end
    dup 0 == if
        drop 7 0 cpush 0 cpush-int ret
    end
    1 swap cpush 1 cpush-int
end

# The definitions of the name not taken away.
[*, addr:ptr | n:int] -> [* | count:int]
word def-count
    over over bucket @ 0
    let a n e:Entry c in
        while e 0 != do
            e.name@ e.name_len@ a n s= e own-of @ -1 != and if
                1 c+!
            end
            e.next@ e!
        end
        c
    end
end

# An error when a pack owns the definition.
[*, word-addr:ptr, word-n:int | entry:Entry] -> [*]
word def-owned-check
    let wa wn e:Entry in
        e own-of @ 0 > if
            ct-tb-n @
            let s in
                wa wn tb-append ": definition '" tb-append e.name@ e.name_len@ tb-append
                "' is owned by language pack '" tb-append e own-of @ @ str-text tb-append
                "'; use that pack's operations" tb-append
                s tb-take str-text fail-tok
            end
        end
    end
end

# A setter's target (by name: 0 unless the name has
# one definition).
[*, bool | entry:Entry] -> [* | entry:Entry]
word setter-target
    let h e:Entry in
        h not e 0 != and if
            e.name@ e.name_len@ def-count 1 > if
                0 ret
            end
        end
        e
    end
end

# ct-definition-set-priority(-by-name).
[*, word-addr:ptr, word-n:int | bool] -> [*]
word b-def-set-priority
    let wa wn h in
        cpop
        let k v in
            k 0 != if
                ct-tb-n @
                let s in
                    "[definition-argument-type] " tb-append
                    wa wn tb-append " expects an integer priority, got " tb-append k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            h h cpop-target setter-target
            let e:Entry in
                e 0 == if
                    0 cpush-int ret
                end
                wa wn e def-owned-check
                e ct-held-entry
                v e.prio!
                e.name@ e.name_len@ reselect
                1 cpush-int
            end
        end
    end
end

# A definition flag's bit (0: not one).
[*, addr:ptr | n:int] -> [* | bit:int]
word def-flag-bit
    let a n in
        a n "immediate" s= if 1 ret end
        a n "compile-only" s= if 4 ret end
        a n "runtime-only" s= if 2048 ret end
        a n "inline" s= if 128 ret end
        a n "preserve" s= if 512 ret end
        0
    end
end

# ct-definition-set-flags(-by-name).
[*, word-addr:ptr, word-n:int | bool] -> [*]
word b-def-set-flags
    let wa wn h in
        cpop
        let k m:CtMap in
            k 8 != if
                ct-tb-n @
                let s in
                    "[definition-argument-type] " tb-append
                    wa wn tb-append " expects a flag map, got " tb-append k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            m.keys@ CtList.count@ for
                m.keys@ m.keys@ CtList.count@ r@ - list-at val@
                m.vals@ m.keys@ CtList.count@ r@ - list-at val@
                let yk yv xk xv in
                    yk 1 == and-if yv str-text def-flag-bit end 0 == if
                        ct-tb-n @
                        let s in
                            wa wn tb-append ": unknown definition flag '" tb-append
                            yk 1 == if yv str-text tb-append end
                            "'" tb-append
                            s tb-take str-text fail-tok
                        end
                    end
                    xk 0 != if
                        ct-tb-n @
                        let s in
                            wa wn tb-append ": flag '" tb-append yv str-text tb-append
                            "' expects an integer or boolean" tb-append
                            s tb-take str-text fail-tok
                        end
                    end
                end
            end
            h h cpop-target setter-target
            let e:Entry in
                e 0 == if
                    0 cpush-int ret
                end
                e ct-held-entry
                m.keys@ CtList.count@ for
                    m.keys@ m.keys@ CtList.count@ r@ - list-at val@ nip str-text def-flag-bit
                    m.vals@ m.keys@ CtList.count@ r@ - list-at val@ nip
                    let bit on in
                        on if
                            bit 4 == if e.flags@ 0x8000000 -1 bxor band e.flags! end
                            e.flags@ bit bor e.flags!
                        else
                            e.flags@ bit -1 bxor band e.flags!
                        end
                        bit 128 == if e on def-inline-set end
                    end
                end
                1 cpush-int
            end
        end
    end
end

# Its later calls copy it or call it: an inline word made a word is called
# (0x10000000000; 0x800000 its record's "not inline"); a word made inline is
# copied from its body's text (an inline word's place at 40, 48 and 56), when
# that is in a file.
[*, entry:Entry | on:int] -> [*]
word def-inline-set
    let e:Entry on in
        e.kind@ 2 == if
            on if
                e.flags@ 0x10000800000 -1 bxor band e.flags!
            else
                e.flags@ 0x10000800000 bor e.flags!
            end
            ret
        end
        on e.kind@ 0 == and e.flags@ 0x200010 band 0 == and not if ret end
        e.ct@ dup 0 == if drop ret end
        let r:CtBody in
            r.file@ 0 == if ret end
            r.start@ r.file@ File.start@ < r.start@ r.file@ File.end@ >= or if ret end
            r.start@ e.body! r.line@ e.body_n! r.file@ e.body_x!
            2 e.kind!
        end
    end
end

# ct-definition-set-asm(-by-name).
[*, word-addr:ptr, word-n:int | bool] -> [*]
word b-def-set-asm
    let wa wn h in
        "assembly source" cpop-def-text ct-str
        h h cpop-target setter-target
        let t e:Entry in
            e 0 == if
                0 cpush-int ret
            end
            e.flags@ 16 band not if
                ct-tb-n @
                let s in
                    wa wn tb-append ": '" tb-append e.name@ e.name_len@ tb-append "' is a " tb-append
                    e def-kind-text tb-append " definition, not assembly" tb-append
                    s tb-take str-text fail-tok
                end
            end
            e ct-held-entry
            t e.asmtext!
            e.asm@ if
                t str-text
                let ta tn in
                    ta e.asm! tn e.asm_len!
                end
            end
            # (its code at compile time made again)
            njit @ for
                asm-jit njit @ r@ - JitCode.[]
                dup JitCode.key@ e as int == if
                    -1 JitCode.key!
                else
                    drop
                end
            end
            1 cpush-int
        end
    end
end

# ct-definition-candidates [* | name:any] -> [* | records:any]: by priority, the
# newest first
[*] -> [*]
word b-def-candidates
    "name" cpop-def-text list-make
    let a n out in
        a n def-count
        dup 8 * ct-alloc
        let cnt arr in
            0 a n bucket @
            let i e:Entry in
                while e 0 != do
                    e.name@ e.name_len@ a n s= e own-of @ -1 != and if
                        arr i 8 * + e !
                        1 i+!
                    end
                    e.next@ e!
                end
            end
            cnt for
                -1 0
                let bi bp in
                    cnt for
                        cnt r@ -
                        let j in
                            arr j 8 * + @
                            dup if
                                Entry.prio@
                                bi 0 < or-if dup bp > end if
                                    bp! j bi!
                                else
                                    drop
                                end
                            else
                                drop
                            end
                        end
                    end
                    out 8 arr bi 8 * + @ def-record list-push
                    arr bi 8 * + 0 !
                end
            end
        end
        2 out cpush
    end
end

# Its declared effect (0: none).
[* | entry:Entry] -> [* | rec:SetEffect]
word effect-of
    let e in
        neffs @ for
            effs neffs @ r@ - SetEffect.[]
            dup SetEffect.key@ e as int == if
                ret
            end
            drop
        end
        0
    end
end

# An effect's count popped (nil: -1).
[*, word-addr:ptr | word-n:int] -> [* | n:int]
word cpop-effect-count
    let wa wn in
        cpop
        let k v in
            k 7 == if
                -1 ret
            end
            k 0 != or-if v 0 < end if
                ct-tb-n @
                let s in
                    "[ct-argument-type] " tb-append
                    wa wn tb-append ": a count must be a non-negative integer or nil, got " tb-append
                    k v py-repr
                    s tb-take str-text fail-tok
                end
            end
            v
        end
    end
end

# A word or an :asm word.
[* | entry:Entry] -> [* | bool]
word def-has-code?
    let e:Entry in
        e.kind@ is? [0 | 2] e.kind@ 6 == or e.flags@ 2 band not and
    end
end

[*] -> [*]
word b-def-set-effect
    "ct-definition-set-effect" cpop-effect-count
    "ct-definition-set-effect" cpop-effect-count
    cpop-text find-name
    let o i e in
        e 0 == or-if e def-has-code? not end if
            0 cpush-int ret
        end
        e effect-of
        dup 0 == if
            drop effs neffs @ SetEffect.[] neffs neffs @ 1 + !
        end
        let r:SetEffect in
            r.ins.addr ev-keep-cell r.outs.addr ev-keep-cell
            e as int r.key! i r.ins! o r.outs!
        end
        1 cpush-int
    end
end

[*] -> [*]
word b-def-set-rstack-effect
    "ct-definition-set-rstack-effect" cpop-effect-count
    "ct-definition-set-rstack-effect" cpop-effect-count
    cpop-text find-name
    let o i e:Entry in
        e 0 == or-if e def-has-code? not end if
            0 cpush-int ret
        end
        # (kept with the data stack's, under entry + 1)
        e 1 + effect-of
        dup 0 == if
            drop effs neffs @ SetEffect.[] neffs neffs @ 1 + !
        end
        let r:SetEffect in
            e 1 + as int r.key! i r.ins! o r.outs!
        end
        # (its code written already, with a check of no change: the check
        # made to allow it)
        opt-rs @ if e o i - i 0 < o 0 < or not rsw-patch end
        1 cpush-int
    end
end

[*] -> [*]
word b-def-effect
    "name" cpop-def-text find-name
    let e in
        e 0 == or-if e def-has-code? not end if
            7 0 cpush 7 0 cpush 0 cpush-int ret
        end
        e effect-of
        let r:SetEffect in
            r 0 == if
                7 0 cpush 7 0 cpush
            else
                r.ins@ dup 0 < if drop 7 0 cpush else cpush-int end
                r.outs@ dup 0 < if drop 7 0 cpush else cpush-int end
            end
        end
        1 cpush-int
    end
end

# ---- Parser positions, checkpoints and sessions -----------------------------
#
# A position is one of the token log's (see tok-log): the reader goes back
# to the state it had there, the latest (text injected there since read
# in it), and on reading the tokens up to it.

# The position is q's: the token before it the last read.
[* | pos:int] -> [*]
word pos-last
    let q in
        q 0 > and-if q 1 - log-read end if q 1 - log-tok else tok cur @ ! tok-len 0 ! tok-line lineno @ ! end
        tok-count q !
    end
end

# Compile-time code leaves the reader where it is, or puts text before it:
# at tokens the source does not have (see tok-log-made), they are read as
# text before the rest.
[*] -> [*]
word pos-settle
    tok-count @ dup pos-made? swap pl-top @ < and not if 0 pl-top! ret end
    ct-tb-n @ pl-off @ pl-off 1 ! tok-count @ dup
    let s off q v in
        while v pos-made? do v log-tok tok @ tok-len @ tb-token ' ' tb-byte 1 v+! end
        pl-off off !
        0 pl-top!
        s tb-take str-text over +
        v pos-state drop q pos-last
        # (as injected text, at the line of its first token)
        lineno @ lineno q log-at ReadToken.len_line@ 32 shr !
        let start stop line in
            start stop push-input
            mdepth @ 0x7fffffffffff band as InputFrame dup line InputFrame.line! 1 InputFrame.injected!
        end
    end
end

# The next token of compile-time code that went back is one the source does
# not have: taken from the log (the reader is already past them).
[*] -> [* | bool]
word made-next
    tok-count @ pl-top @ < and-if tok-count @ pos-made? end not if 0 ret end
    tok-count @ dup log-tok 1 +
    let q in
        # (the last of them: the reader as it was after them)
        q pos-made? if tok-count q ! else q pos-state drop end
    end
    1
end

# The reader put back in its state at the position (0: none is known).
[* | pos:int] -> [* | bool]
word pos-state
    pi-look
    let q in
        q own-text @ dup if OwnText.first@ end < if
            0 ret
        end
        q log-at
        let s:ReadToken in
            # (before tokens the source does not have: the reader as it
            # was after them, see made-next)
            q pos-made? if
                q while dup pos-made? do 1 + end pos-state dup if q pos-last end ret
            end
            s.cur@ 0 == if 0 ret end
            s.line@ 32 shr dup if
                ptop-at
                let t:InjectedAt in
                    cur t.cur@ ! src-end t.end@ ! lineno t.line@ !
                    mdepth t.depth@ ! mfloor t.floor@ ! file t.file@ !
                end
            else
                drop
                cur s.cur@ ! lineno s.line@ 0xffffffff band !
                s.rest@
                let r:ReadState in
                    src-end r.end@ ! mdepth r.depth@ ! mfloor r.floor@ ! file r.file@ !
                    # (in a quotation: ct-parser-consume takes its end alone)
                    r.close@ dup if bq-close! else drop end
                end
            end
        end
        q pos-last
        # (in a finished import's text: its importer's read after it, the
        # state kept at the position; not in a body of its read on its own, nor
        # in a text that is not the file's: one put at the input's end)
        mdepth @ mfloor @ == file @ 0 != and own-text @ 0 == and if
            cur @ file @ File.start@ >= cur @ file @ File.end@ <= and if
                file @ imp-cont-at @ if import-resume end
            end
        end
        at-end 0 !
        1
    end
end

# The reader moved on to the position, the tokens before it read (one
# read as one past it: 0, the reader where it was).
[* | pos:int] -> [* | bool]
word pos-ahead
    tok-count @ lex-state file @
    let q tc c e l d mf t n tl f in
        while tok-count @ q < do
            token
            tok-len @ 0 == if
                break
            end
        end
        tok-count @ q == if
            at-end 0 ! 1 ret
        end
        c e l d mf t n tl lex-leave
        file f ! tok-count tc !
        0
    end
end

# The reader moved to the position.
[*, word-addr:ptr, word-n:int | pos:int] -> [*]
word pos-move
    tok-count @
    let wa wn q old in
        q old == if
            # (the input's end when nothing is left of it)
            at-end remaining-count 0 == ! ret
        end
        q old < if
            q pos-state if
                pl-top @ old max pl-top!
                ret
            end
        else
            q pl-top @ <= if q pos-state if at-end 0 ! ret end end
            q old remaining-count + == if
                at-end 1 ! ret
            end
            # (read ahead; then its state there, kept)
            q pos-ahead if
                ret
            end
            q pos-state if
                ret
            end
        end
        ct-tb-n @
        let s in
            wa wn tb-append ": l2s cannot move to position " tb-append q tb-dec
            own-text @ dup if q swap OwnText.first@ < end if
                " (before the word that runs: it is in a text read on its own, and can go back only to where it began)" tb-append
                s tb-take str-text fail-tok
            end
            " (inside a token it reads as one: a quotation, an :asm body, a constant's value or a let's names)" tb-append
            s tb-take str-text fail-tok
        end
    end
end

[*] -> [*]
word b-get-pos
    flush-direct tok-count @ cpush-int
end

[*] -> [*]
word b-set-pos
    "ct-parser-set-pos" cpop-position tok-count @
    let p old in
        "ct-parser-set-pos" p pos-move
        old cpush-int
    end
end

# The token last read (nil: none).
[*] -> [*, kind:int | payload:any]
word last-token-value
    tok-len @ 0 == if
        7 0 ret
    end
    3 tok-value
end

[*] -> [*]
word b-checkpoint
    flush-direct
    map-make
    let m in
        m "parser-checkpoint" 0 tok-count @ map-sput
        m "last" last-token-value map-sput
        8 m cpush
    end
end

# The integer of a
# map's key, the map popped (else an error naming the word and the type).
[*, word-addr:ptr, word-n:int, key-addr:ptr, key-n:int, type-addr:ptr | type-n:int] -> [* | n:int]
word cpop-map-int
    let wa wn ka kn ta tn in
        cpop
        let k m in
            k 8 == if
                m ka kn map-lookup
                let vk vv vf in
                    vf vk 0 == and if
                        vv ret
                    end
                end
            end
            ct-tb-n @
            let s in
                wa wn tb-append " expects a " tb-append ta tn tb-append ", got " tb-append
                k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
    end
end

[*] -> [*]
word b-restore
    flush-direct
    "ct-parser-restore" "parser-checkpoint" "ParserCheckpoint" cpop-map-int
    let q in
        # (going back asks for no count of what is left: that reads all of it)
        q tok-count @ > if
            q tok-count @ remaining-count + > if 0 cpush-int ret end
        end
        "ct-parser-restore" q pos-move
        1 cpush-int
    end
end

# A session's (Session) rollback drops the text injected since and puts
# the reader back.

[*] -> [*]
word b-session-begin
    flush-direct
    sess-counter sess-counter @ 1 + !
    sessions nsess @ Session.[]
    dup sess-counter @ Session.id!
    dup tok-count @ Session.pos!
    ptop-n @ Session.injected!
    nsess nsess @ 1 + !
    map-make
    dup "parser-session" 0 sess-counter @ map-sput
    8 swap cpush
end

# The session popped, if it is the innermost
# (0: not).
[*, word-addr:ptr | word-n:int] -> [* | session:Session]
word cpop-session
    "parser-session" "ParserSession" cpop-map-int
    let id in
        nsess @ 0 == if
            0 ret
        end
        sessions nsess @ 1 - Session.[]
        dup Session.id@ id != if
            drop 0 ret
        end
        nsess nsess @ 1 - !
    end
end

[*] -> [*]
word b-session-commit
    "ct-parser-session-commit" cpop-session 0 != cpush-int
end

[*] -> [*]
word b-session-rollback
    flush-direct
    "ct-parser-session-rollback" cpop-session
    dup 0 == if
        cpush-int ret
    end
    dup Session.injected@ ptop-drop
    Session.pos@
    let q in
        0 pl-top!
        q pos-state not if
            "ct-parser-session-rollback" q pos-move
        end
    end
    1 cpush-int
end

# A position popped, inside the input.
[*, word-addr:ptr | word-n:int] -> [* | pos:int]
word cpop-position
    let wa wn in
        cpop
        let k v in
            k 0 != if
                ct-tb-n @
                let s in
                    "[ct-argument-type] " tb-append
                    wa wn tb-append " expects an integer position, got " tb-append k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            tok-count @ remaining-count +
            let total in
                v 0 < v total > or if
                    ct-tb-n @
                    let s in
                        "[ct-argument-invalid] " tb-append
                        wa wn tb-append ": position " tb-append v tb-dec
                        " is outside the token stream [0, " tb-append total tb-dec "]" tb-append
                        s tb-take str-text fail-tok
                    end
                end
            end
            v
        end
    end
end

# The tokens from position lo to hi (the reader left where
# it is): those read from the log, the rest read ahead.
[*, lo:int | hi:int] -> [* | list:CtList]
word tokens-between
    flush-direct
    over tok-logged? if
        list-make tok @ tok-len @ tok-line @ file @
        let lo hi out ot otl otln of in
            lo
            let i in
                while i hi < i tok-count @ < and do
                    i log-read
                    let e:ReadToken in
                        # (none was read there)
                        e 0 == if 1 i+! continue end
                        tok e.at@ ! tok-len e.len_line@ 0xffffffff band ! tok-line e.len_line@ 32 shr !
                        file e.file@ 0xffffffffffff band !
                        out 3 tok-value
                        list-push
                    end
                    1 i+!
                end
                tok ot ! tok-len otl ! tok-line otln ! file of !
                i hi < if
                    # (past the tokens read: read ahead)
                    i hi tokens-ahead
                    let more:CtList in
                        0
                        let j in
                            while j more.count@ < do
                                out more j list-at dup Value.kind@ swap Value.payload@ list-push
                                1 j+!
                            end
                        end
                    end
                end
            end
            out
        end
        ret
    end
    tokens-ahead
end

# The tokens from position lo to hi read again (from where
# the reader was at lo) or ahead.
[*, lo:int | hi:int] -> [* | list:CtList]
word tokens-ahead
    tok-count @ lex-state at-end @ list-make
    let lo hi tc c e l d mf t n tl ae out in
        "ct-parser-slice" lo lo tc < if pos-move else drop drop drop end
        # (past the tokens before lo)
        while tok-count @ lo < do
            token
            tok-len @ 0 == if
                break
            end
        end
        while tok-count @ hi < do
            token
            tok-len @ 0 == if
                break
            end
            out 3 tok-value list-push
        end
        c e l d mf t n tl lex-leave
        tok-count tc ! at-end ae !
        out
    end
end

[*] -> [*]
word b-parser-slice
    "ct-parser-slice" cpop-position "ct-parser-slice" cpop-position
    over over > if
        swap
    end
    tokens-between 2 swap cpush
end

[*] -> [*]
word b-parser-tail
    tok-count @ dup remaining-count + tokens-between 2 swap cpush
end

[*] -> [*]
word b-unregister-opener
    "ct-parser-unregister-block-opener" "name" cpop-nonempty str-text bo-find
    dup 0 < if drop ret end
    bo-names @ dup Names.count@ 1 -
    let i b last in
        b i Names.name[] Text.at@ hfree
        b i Names.name[] b last Names.name[] Text.size memcpy 2drop
        b last Names.count!
    end
end

# ---- Macro context ----------------------------------------------------------

# A macro starts: its name, definition and call site (the token).
[* | entry:Entry] -> [*]
word ctx-push
    map-make
    let e:Entry m in
        m "macro" 1 e.name@ e.name_len@ ct-str map-sput
        m "definition-origin" e def-origin map-sput
        m "call-site" 8 tok-value token-origin-map map-sput
        macro-ctx nctx @ 8 * + m !
        nctx nctx @ 1 + !
    end
end

[*] -> [*]
word b-macro-context
    nctx @ 0 == if
        "[macro-context-unavailable] ct-macro-context is only available while a macro body runs" fail-tok
    end
    list-make map-make
    let tr out in
        nctx @ for
            tr 8 macro-ctx nctx @ r@ - 8 * + @ list-push
        end
        macro-ctx nctx @ 1 - 8 * + @
        let cc in
            out "macro" cc "macro" map-lookup drop map-sput
            out "definition-origin" cc "definition-origin" map-lookup drop map-sput
            out "call-site" cc "call-site" map-lookup drop map-sput
        end
        out "expansion-trace" 2 tr map-sput
        8 out cpush
    end
end

# ---- The tokenizer's separators ---------------------------------------------
#
# Tokens of their own wherever they are (by default ( ) { } ; , [ ]), tried
# longest first.  nseps -1: the default ones.

global sep-firsts   # which bytes a separator set starts with (256 bytes)

# The length of the separator at the input (0: none).
[*] -> [* | n:int]
word sep-len
    nseps @ 0 < if
        peek single? ret
    end
    # (the let outside the loop: its frame, dropped at a ret, takes the
    # loop's counter with it)
    peek sep-firsts @ + u8@ 0 == if 0 ret end
    0 0
    let a n in
        nseps @ for
            sep-order nseps @ r@ - 8 * + @ str-text n! a!
            cur @ n + src-end @ <= if
                cur @ a n memeq if
                    n ret
                end
            end
        end
        0
    end
end

# The separators, as set.
[*] -> [* | list:CtList]
word seps-list
    list-make
    nseps @ 0 < if
        dup 1 "(" ct-str list-push dup 1 ")" ct-str list-push
        dup 1 "{" ct-str list-push dup 1 "}" ct-str list-push
        dup 1 ";" ct-str list-push dup 1 "," ct-str list-push
        dup 1 "[" ct-str list-push dup 1 "]" ct-str list-push
        ret
    end
    nseps @ for
        dup 1 seps nseps @ r@ - 8 * + @ list-push
    end
end

[*] -> [*]
word b-tokenizer-get-config
    map-make
    dup "separators" 2 seps-list map-sput
    8 swap cpush
end

# ct-tokenizer-set-config's error.
[*, addr:ptr | n:int] -> [*]
word tsc-fail
    let a n in
        ct-tb-n @
        let s in
            "[tokenizer-config-invalid] ct-tokenizer-set-config: " tb-append a n tb-append
            s tb-take str-text fail-tok
        end
    end
end

[*] -> [*]
word b-tokenizer-set-config
    cpop
    let k m in
        k 8 != if
            ct-tb-n @
            let s in
                "expected a map, got " tb-append k kind-text tb-append
                s tb-take str-text tsc-fail
            end
        end
        m @ @ for
            m @ m @ @ r@ - list-at val@
            let yk yv in
                yk 1 == and-if yv str-text "separators" s= end not if
                    ct-tb-n @
                    let s in
                        "unknown key " tb-append yk yv py-repr
                        s tb-take str-text tsc-fail
                    end
                end
            end
        end
        m "separators" map-lookup not if
            drop drop "missing required key 'separators'" tsc-fail
        end
        let lk lv in
            lk 2 != if
                ct-tb-n @
                let s in
                    "'separators' must be a list of strings, got " tb-append lk kind-text tb-append
                    s tb-take str-text tsc-fail
                end
            end
            0
            let cnt in
                lv @ for
                    lv lv @ r@ - list-at val@
                    lv @ r@ -
                    let ik iv idx in
                        ik 1 != or-if iv @ 0 == end if
                            ct-tb-n @
                            let s in
                                "separator " tb-append idx tb-dec
                                ik 1 != if
                                    " must be a string, got " tb-append ik kind-text tb-append
                                else
                                    " is empty" tb-append
                                end
                                s tb-take str-text tsc-fail
                            end
                        end
                        iv str-text
                        let a n in
                            # (the first character not allowed named)
                            0
                            let i in
                                while i n < do
                                    a i + u8@
                                    dup 32 <= over '"' == or over '\'' == or over '`' == or swap '#' == or if
                                        ct-tb-n @
                                        let s in
                                            "separator " tb-append 1 iv py-repr " contains " tb-append
                                            1 a i + 1 ct-str py-repr
                                            "; separators may not contain whitespace, quotes, backticks, or '#'" tb-append
                                            s tb-take str-text tsc-fail
                                        end
                                    end
                                    1 i+!
                                end
                            end
                            0
                            let seen in
                                cnt for
                                    seps cnt r@ - 8 * + @ str-text a n s= if
                                        1 seen!
                                    end
                                end
                                seen not if
                                    seps cnt 8 * + iv !
                                    1 cnt+!
                                end
                            end
                        end
                    end
                end
                nseps cnt ! rem-forget
                # (tried longest first: a stable sort)
                seps sep-order cnt 8 * copy-bytes
                sep-firsts @ 0 == if 256 halloc sep-firsts! end
                sep-firsts @ 256 0 fill-bytes
                cnt for i in seps i 8 * + @ str-text if u8@ sep-firsts @ + 1 u8! else drop end end
                1
                let i in
                    while i cnt < do
                        i
                        let j in
                            while j 0 > and-if
                                sep-order j 1 - 8 * + @ @ sep-order j 8 * + @ @ <
                            end
                            do
                                sep-order j 1 - 8 * + @ sep-order j 8 * + @
                                sep-order j 1 - 8 * + swap ! sep-order j 8 * + swap !
                                -1 j+!
                            end
                        end
                        1 i+!
                    end
                end
            end
        end
    end
end

# ct-tokenizer-run: [*, text:any | path:any] -> [* | tokens:any]
[*] -> [*]
word b-tokenizer-run-read
    "ct-tokenizer-run" cpop-string-for "ct-tokenizer-run" cpop-string-for
    tok-count @ lex-state list-make
    let path txt tc c e l d mf t n tl out in
        txt str-text over + cur rot ! src-end swap ! lineno 1 ! mfloor mdepth @ !
        # (the place reached, from token to token: the text is walked once,
        # not from its start for each.  A part of a file's text has marks.)
        txt str-text drop dup ow-marks not 0 1 1
        let at walk off ln col in
            begin
                token
                tok-len @ 0 == if
                    break
                end
                tok-value
                let tv:TokenValue in
                    # (a NUL ends the walk)
                    off ln col
                    let so sl sc in
                        walk if
                            at tok @ off ln col text-walk col! ln! off! at!
                            off so! ln sl! col sc!
                            at tok @ == walk!
                        end
                        walk if
                            tok @ tok-len @ +
                            let stop in
                                at stop off ln col text-walk col! ln! off! at!
                                at stop == walk!
                            end
                        end
                        tv.origin.addr
                        walk if path so sl sc off ln col origin-map
                        else txt str-text drop path tok @ txt str-text drop - dup tok-len @ + text-origin end
                    end
                    !
                    0 tv.at!
                    out 3 tv list-push
                end
            again
        end
        c e l d mf t n tl lex-leave
        tok-count tc !
        2 out cpush
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[*] -> [*]
word b-tokenizer-run
    pl-off @ pl-off 1 ! >r b-tokenizer-run-read r> pl-off swap !
end

# _meta-runtime-source [* | name:any] -> [*, source:ptr | length:int] ("" 0: none)
[*] -> [*]
word b-meta-source
    "[ct-argument-type] meta-runtime-get-source expects a name string" cpop-str-as str-text find-name
    let e in
        e 0 != if
            e def-has-code? if
                e def-source
                dup if
                    1 over cpush StrRec.len@ cpush-int ret
                end
                drop
            end
        end
        1 "" ct-str cpush 0 cpush-int
    end
end
