# Of l2s.sl, the compiler: the forms that define: word, :asm's starters, const, embed,
# inline; and the labels a body names.

# ---- Definitions and files -------------------------------------------------

# The token is to be a word's name: one of a keyword could never be called.
[*] -> [*]
word callable-name
    tok @ tok-len @ let a n in
        # (these are read as more only at other places: such a word can be called)
        a n "struct" s= a n "cstruct" s= or a n "cunion" s= or a n "jmp" s= or not local-reserved? and
    end if
        ct-tb-n @
        let s in
            "[parser-definition-name-reserved] '" tb-append tok @ tok-len @ tb-append
            "' is a keyword and cannot be the name of a word: it could not be called" tb-append
            s tb-take str-text fail-tok
        end
    end
end

[*] -> [*]
word compile-word
    tok @ tok-line @ cur @ src-end @ lineno @ mdepth @ token
    let wa wl c0 e0 l0 d0 in
        tok-len @ 0 == if
            ct-tb-n @
            let s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append tb-dsp-at
                s tb-take str-text fail
            end
        end
        "import" tok= tok-line @ wl > and tok @ first-on-line? and if
            ct-tb-n @
            let s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append tb-dsp-at
                " (an import line follows it)" tb-append
                # (the import not read: the parser goes on at it)
                cur c0 ! src-end e0 ! lineno l0 ! mdepth d0 !
                s tb-take str-text fail
            end
        end
    end
    kw-addr tok @ !
    wordno nwords @ !
    last-on on @ !
    last-nrefs nrefs @ !
    add-word last-entry over ! last-def over !
    dup sbo-apply
    pres @ if dup Entry.flags.addr dup @ 512 bor ! pres 0 ! end
    dup "regular" publish-def
    dup ct-record
    # (a word followed by immediate or compile-only runs in the compiler:
    # its body is not compiled into the program; an error reading ahead is
    # in the definition)
    cur-def @ cur-def last-entry @ ! ct-word-ahead? swap cur-def swap !
    if
        6 Entry.kind!
        last-entry @ Entry.ct@ last-entry @ def-text-end CtBody.until!
        "regular" wce-n swap ! wce-a swap !
        # (its body read now: the immediate words in it run before the
        # definition ends)
        rd-tok @ rd-len @ rd-line @ ct-reading @
        ct-reading last-entry @ Entry.ct@ !
        # (read in the definition: its errors name it)
        cur-def @ cur-def last-entry @ !
        last-entry @ Entry.ct@ ct-eager-logged
        swap cur-def swap ! >r
        ct-reading swap ! rd-line swap ! rd-len swap ! rd-tok swap !
        last-entry @ r> pv-form
        last-entry @ publish rd-tok 0 !
        ret
    end
    # (a compile-time one can take the place of a keyword: ct-control-register-override)
    callable-name
    put-def-label
    last-entry @ checks-enter
    li-enter wdepth 0 ! floor 0 ! lab-n 0 ! lab-floor 0 ! lab-x 0 ! lst-n 0 !
    # (a definition read while another is, by compile-time code: that one
    # is the parser's again after it; the scan of its blocks is a part of
    # its parse)
    cur-def @
    cur-def last-entry @ !
    elif-hint 0 ! 0 end-noted!
    in-rword 1 ! ct-taint 0 !
    cur @ file @ >r >r
    last-entry @ lg-begin
    0 block-body expect-end
    tok-line @ def-ended! tok-column def-ended-col!
    r> r> last-entry @ word-literal-note
    # (a block compile-time code opened outside a definition is the innermost
    # still: the definition's end closes it, and the definition goes on to the
    # next end)
    while ctl-n @ ctl-base @ > and-if ctl-fr ctl-n @ 1 - BlockFrame.[] BlockFrame.frame@ 0 != end do
        # (its operations placed in the definition, the frame still open)
        ctl-top-frame as CtMap dup frame-check frame-close
        ctl-n ctl-n @ 1 - !
        0 block-body expect-end
    end
    last-entry @ swap lg-end
    cur-def swap !
    last-entry @ lab-check
    last-entry @ Entry.ct@ last-entry @ def-text-end CtBody.until!
    in-rword 0 !
    rc-st? if 15 0 0 rc-put else
        checks-ret
        "    ret" say
    end
    last-entry @ checks-leave
    li-leave
    rc-end
    # (a word that uses a compile-only word is compile-only too: rejected only
    # where the program would run it)
    ct-taint @ if
        taints last-entry @ dict - Entry.size / Taint.[]
        let t:Taint in
            taint-name @ t.name! taint-len @ t.name_len! taint-file @ t.file!
            taint-line @ t.line! taint-col @ t.col! 1 t.has! taint-via @ t.via!
        end
        on last-on @ !
        last-entry @ rc-drop
        taint-keep-refs
        pushed -1 !
        last-entry @ 6 Entry.kind!
        last-entry @ -1 Entry.label!
        # (0x8000000: compile-only by what it calls alone, a runtime word
        # to the effect checks)
        last-entry @ 4 0x8000000 bor Entry.flags!
    end
    "regular" wce-n swap ! wce-a swap !
    last-entry @ 0 pv-form
    last-entry @ publish
end

var embeds                      # the embedded files, the last first (see embed-add)
var embeds-n                    # how many

# An embedded file added: its number.
[*, addr:ptr, n:int | path:ptr] -> [* | k:int]
word embed-add
    Embed.size ct-alloc
    let a n p r:Embed in
        a r.at! n r.len! p r.path!
        embeds-n @ r.number!
        0 r.label! 0 r.used!
        embeds @ r.prev!
        embeds r !
        embeds-n embeds-n @ 1 + !
        r.number@
    end
end

# The embedded file whose bytes are at addr (0: none).
[* | addr:ptr] -> [* | rec:Embed]
word embed-of
    embeds @
    let a r:Embed in
        while r do
            r.at@ a == if r ret end
            r.prev@ r!
        end
        0
    end
end

# The embedded file the token stands for: the string literal of
# compile-embed's text (a \, a byte 1 and the file's number); 0: another
# literal.
[*] -> [* | rec:Embed]
word embed-lit
    embeds @ 0 == if 0 ret end
    tok-len @ 5 >= and-if tok @ 1 + u8@ '\\' == tok @ 2 + u8@ 1 == and end not if 0 ret end
    0
    tok-len @ 4 - for 10 * tok @ tok-len @ + 1 - r@ - u8@ '0' - + end
    embeds @
    let k r:Embed in
        while r do
            r.number@ k == if r ret end
            r.prev@ r!
        end
        0
    end
end

# The path made absolute (a string).
[*, addr:ptr | n:int] -> [* | path:ptr]
word embed-abs
    ct-tb-n @
    let a n s in
        a u8@ '/' != if
            ct-tb s + 4096 syscall.getcwd 0 > if
                while ct-tb ct-tb-n @ + u8@ do ct-tb-n ct-tb-n @ 1 + ! end
                '/' tb-byte
            end
        end
        a n tb-append
        s tb-take
    end
end

# Under --watch, the file embedded told to it (watch-fd's descriptor), as
# a snapshot of meta/watch.sl has it: it is followed too.
[* | path:ptr] -> [*]
word embed-watched
    watch-fd
    let p fd in
        fd 0 < if ret end
        256 strbuf_new p str-text watch_line let sb in fd sb strbuf_str write-all sb strbuf_free end
    end
end

# The file named by the token cannot be embedded: at the token.
[*, text:ptr | n:int] -> [*]
word embed-fail
    ct-tb-n @
    let a n s in
        "[embed-unresolved] cannot embed '" tb-append tok @ tok-len @ tb-append "'" tb-append a n tb-append
        # (a token compile-time code took from the file: where it is there)
        # (the quote is before the token)
        tok @ 1 - dup ao-find if addr-place else drop 0 0 end
        let f:File p in
            f file @ == f 0 != and if
                dg-col p col-of ! dg-len tok-len @ 2 + ! dg-line f p file-line-of !
                s tb-take str-text 0 0 f f p file-line-of fail-at
            end
        end
        s tb-take str-text tok-fail
    end
end noreturn

# The open file's bytes, a NUL after them.
[* | fd:int] -> [*, addr:ptr | n:int]
word embed-read
    dup statbuf syscall.fstat drop
    statbuf Stat.mode@ 0xf000 band
    let fd kind in
        kind 0x4000 == if fd syscall.close drop ": it is a directory" embed-fail end
        kind 0x8000 != if fd syscall.close drop ": it is not a regular file" embed-fail end
        statbuf Stat.size@
        let size in
            size 1 + ct-alloc 0
            let buf got in
                while got size < do
                    fd buf got + size got - syscall.read
                    dup 1 < if drop fd syscall.close drop ": it cannot be read" embed-fail end
                    got+!
                end
                fd syscall.close drop
                buf size + 0 u8!
                buf size
            end
        end
    end
end

# `embed NAME "path"`: a word leaving the address and the length of the
# file's bytes, which are in the program's read-only data (put-embeds). The
# word is made as text, `inline word NAME LITERAL end`, the literal standing
# for the file (embed-lit).
[*] -> [*]
word compile-embed
    token
    tok-len @ 0 == if '"' else tok @ u8@ end '"' == if
        "[parser-directive-invalid] 'embed' needs a name and a path: embed NAME \"path\"" fail-dsp
    end
    '.' name? tok @ tok-len @ ":" has-text? or aliased-name? or not if
        ct-tb-n @
        let s in
            "[parser-directive-invalid] invalid embed name '" tb-append tok @ tok-len @ tb-append "'" tb-append
            s tb-take str-text tok-fail
        end
    end
    gen-place
    tok @ tok-len @ tok-line @
    token
    tok-len @ 3 < or-if tok @ u8@ '"' != end if
        "[parser-directive-invalid] 'embed' needs a path after the name, a string literal: embed NAME \"path\"" fail-dsp
    end
    tok tok @ 1 + ! tok-len tok-len @ 2 - !
    let na nn nl in
        find-import
        # (find-import passes over the importing file itself)
        dup 0 < if 2drop drop file @ File.path@ file @ File.path@ file @ File.path_len@ dir-length open-at end
        dup 0 < if
            2drop drop
            # (its place next to the file: watched until it is there)
            tok @ u8@ '/' == if tok @ tok-len @ else file @ File.path@ file @ File.path@ file @ File.path_len@ dir-length open-at drop end
            embed-abs embed-watched
            ct-tb-n @
            let s in tb-tried s tb-take str-text embed-fail end
        end
        let pa pn fd in
            pa pn embed-abs dup embed-watched
            fd embed-read
            rot embed-add
        end
        pool-free @
        let k start in
            "inline word " pool-str na nn pool-str " \"\\" pool-str 1 pool-byte k pool-dec "\" end\n" pool-str
            gen-at GenAt.at@ if gen-at start GenAt.start! gen-at pool-free @ GenAt.end! end
            start pool-free @ push-input
        end
    end
end

# The embedded files the code names (used: str-used's, 0 all), in the
# read-only data: `incbin` of the file, a NUL after it.
[* | used:ptr] -> [*]
word put-embeds
    embeds @ 0
    let used r:Embed some in
        while r do
            r.label@ and-if used if used r.label@ 1 - + u8@ else 1 end end if
                some 0 == if "section .rodata" say 1 some! end
                "S" put r.label@ 1 - put-dec ":" say
                r.len@ if
                    r.path@ str-text
                    let p n in
                        p n "\"" has-text? p n "\n" has-text? or if
                            "    db " put r.at@ r.len@ put-embed-bytes
                        else
                            "    incbin \"" put p n put "\", 0, " put r.len@ put-dec
                            # (the file's bytes told in the assembly's text: a
                            # change of them alone is one of it)
                            " ; " put 0xcbf29ce484222325 r.at@ r.len@ fnv-bytes put-hex nl
                        end
                    end
                end
                "    db 0" say
            end
            r.prev@ r!
        end
    end
end

# The bytes of a db, a line's end after them.
[*, addr:ptr | n:int] -> [*]
word put-embed-bytes
    let a n in
        n for
            a n + r@ - u8@ put-dec
            r@ 1 > if ", " put end
        end
        nl
    end
end

[*] -> [*]
word compile-const
    ds-kw tok @ !
    token
    tok-len @ 0 == if
        "[definition-const-invalid] 'const' needs a name and a value: const NAME value" fail-dsp
    end
    '.' name? tok @ tok-len @ ":" has-text? or aliased-name? or not if
        ct-tb-n @
        let s in
            "[definition-const-invalid] invalid const name '" tb-append tok @ tok-len @ tb-append "'" tb-append
            s tb-take str-text fail-dsp
        end
    end
    type-const if ret end
    prio-set @ tok @ tok-len @ find-name 0 != or
    add-word
    token
    tok-len @ 0 == if
        "[definition-const-invalid] 'const' needs a name and a value: const NAME value" fail-dsp
    end
    let known e in
        # (a value of one token, not a form's keyword)
        tok @ tok-len @
        let va vn in
            va vn "`" s= va vn ";" s= or va vn "[" s= or va vn "]" s= or
            va vn "word" s= or va vn "end" s= or va vn ":asm" s= or va vn ":py" s= or
            va vn "extern" s= or va vn "priority" s= or va vn "ret" s= or va vn "{" s= or
            va vn "import" s= or va vn "const" s= or va vn "callback" s= or if
                ct-tb-n @
                let s in
                    "[definition-const-invalid] const '" tb-append e Entry.name@ e Entry.name_len@ tb-append
                    "' needs a single-token value, got '" tb-append va vn tb-append "'" tb-append
                    s tb-take str-text fail-dsp
                end
            end
        end
        e ds-kw @ tok @ tok-len @ + ds-note
        e 1 Entry.kind!
        e tok @ Entry.body!
        e tok-len @ Entry.body_n!
        # (the value's place: its file, line above bit 47)
        e tok-line @ 47 shl file @ bor Entry.body_x!
        # (registered at its first use; at once with a priority or when its
        # name has a definition: an earlier const of it first)
        e const-before or-if known end
        if
            e const-before dup if const-announce else drop end
            e Entry.flags.addr dup @ 0x40000 bor !
            e publish
        else
            pub-quiet 1 !
            e publish
        end
        ce-from @ if e ce-const end
        ks-n @ if e ks-const end
    end
end

# entry, or 0: an earlier const of its name, not registered yet.
[* | entry:Entry] -> [* | entry:Entry]
word const-before
    dup Entry.name@ over Entry.name_len@ bucket @ 0
    let e:Entry p:Entry found in
        while p 0 != do
            p e != p.name@ p.name_len@ e.name@ e.name_len@ s= and
            p.kind@ 1 == and p.flags@ 0x40000 band 0 == and if
                p found!
            end
            p.next@ p!
        end
        found
    end
end

# The body is compiled here as a word's, for the calls before its
# definition (which word a call means is known once the whole program is
# read); each call after it compiles the body again.
[*] -> [*]
word compile-inline
    tok @ tok-line @ cur @ src-end @ lineno @ mdepth @ token
    let wa wl c0 e0 l0 d0 in
        # (as compile-word's, at the `word` after `inline`)
        tok-len @ 0 == if
            ct-tb-n @
            let s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append
                wl tb-dec ":" tb-append wa col-of tb-dec
                dg-col wa col-of ! dg-len 4 ! dg-line wl !
                s tb-take str-text 0 0 file @ wl fail-at
            end
        end
        "import" tok= tok-line @ wl > and tok @ first-on-line? and if
            ct-tb-n @
            let s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append
                wl tb-dec ":" tb-append wa col-of tb-dec
                " (an import line follows it)" tb-append
                cur c0 ! src-end e0 ! lineno l0 ! mdepth d0 !
                dg-col wa col-of ! dg-len 4 ! dg-line wl !
                s tb-take str-text 0 0 file @ wl fail-at
            end
        end
    end
    callable-name
    wordno nwords @ !
    # (the definition a modifier after it (immediate, compile-only,
    # noinline, noreturn, ...) applies to, as a word's)
    last-on on @ !
    last-nrefs nrefs @ !
    add-word last-entry over ! last-def over !
    # (a struct's word is not inline)
    gen-at GenAt.at@ and-if tok @ gen-at GenAt.start@ >= tok @ gen-at GenAt.end@ < and end if
        dup Entry.flags.addr dup @ 0x800000 bor !
    end
    dup "regular" publish-def
    dup ct-record
    let e in
        pres @ if
            e e Entry.flags@ 512 bor Entry.flags!
            pres 0 !
        end
        e 2 Entry.kind!
        e cur @ Entry.body!
        e lineno @ Entry.body_n!
        e file @ Entry.body_x!
        e put-def-label
        li-enter wdepth 0 ! floor 0 ! lab-n 0 ! lab-floor 0 ! lab-x 0 ! lst-n 0 !
        defining e !
        cur-def @
        cur-def e !
        elif-hint 0 ! 0 end-noted!
        # (runtime code: a compile-only word it uses is an error where a
        # word the program runs copies it, see check-taints)
        in-rword @ ct-taint @ in-rword 1 ! ct-taint 0 !
        e lg-begin
        0 block-body expect-end
        e swap lg-end
        ct-taint @ if
            taints e dict - Entry.size / Taint.[]
            let t:Taint in
                taint-name @ t.name! taint-len @ t.name_len! taint-file @ t.file!
                taint-line @ t.line! taint-col @ t.col! 1 t.has! taint-via @ t.via!
            end
        end
        ct-taint swap ! in-rword swap !
        cur-def swap !
        e lab-check
        e Entry.ct@ e def-text-end CtBody.until!
        defining 0 !
        rc-st? if 15 0 0 rc-put else "    ret" say end
        li-leave
        rc-end
        "regular" wce-n swap ! wce-a swap !
        e 0 pv-form
        e publish
    end
end

# Only blanks before it on its line.
[* | addr:ptr] -> [* | bool]
word first-on-line?
    begin
        dup file @ File.start@ <= if
            drop 1 ret
        end
        dup 1 - u8@
        dup is? ['\n' | 0] if
            2drop 1 ret
        end
        is? [' ' | '\t'] not if
            drop 0 ret
        end
        1 -
    again
end

# The token as a label of the definition (of an inline word's
# expansion: one of its own).
[*] -> [*]
word put-user-label
    lab-x @ if
        "L_X" put lab-x @ put-dec
    else
        "L_" put wordno @ put-dec
    end
    "_" put tok @ tok-len @ put-mangled
end

# A plain build's label for the token's label name (its ops').
[*] -> [* | label:int]
word user-label-num
    ct-tb-n @
    let s in
        lab-x @ if "L_X" tb-append lab-x @ tb-dec else "L_" tb-append wordno @ tb-dec end
        "_" tb-append
        tok @ tok-len @
        let a n in
            n 0 == if
                'a' tb-byte
            else
                a u8@ is? ['0'..'9'] if '_' tb-byte end
                n for
                    a n + r@ - u8@
                    let c in
                        c is_alnum? c '_' == or if
                            c tb-byte
                        else
                            '_' tb-byte c 4 shr hex_char tb-byte c 15 band hex_char tb-byte
                        end
                    end
                end
            end
        end
        s tb-take str-text tok @ tok-len @ ct-str str-text cl-num-as
    end
end

# A label or a goto of the definition being read (labs).
struct GotoLabel
    field goto int
    field name ptr
    field name_len int
    field line int
end

# The token, a label's name or a goto's (a label once in the
# definition).
[* | goto?:bool] -> [*]
word lab-note
    let g in
        tok-len @ 0 == if
            g if
                "[parser-label-invalid] label name missing after 'goto'" fail
            end
            "[parser-label-invalid] label name missing after 'label'" fail
        end
        tok @ tok-len @ ident-text? not if
            ct-tb-n @
            let s in
                "[parser-label-invalid] invalid label name '" tb-append tok @ tok-len @ tb-append "'" tb-append
                s tb-take str-text fail-tok
            end
        end
        g not if
            lab-n @ lab-floor @ - for
                labs lab-n @ r@ - GotoLabel.[]
                let l:GotoLabel in
                    l.goto@ 0 == l.name@ l.name_len@ tok @ tok-len @ s= and if
                        ct-tb-n @
                        let s in
                            "[parser-label-invalid] duplicate label '" tb-append tok @ tok-len @ tb-append
                            "' in definition '" tb-append cur-def @ Entry.name@ cur-def @ Entry.name_len@ tb-append "'" tb-append
                            s tb-take str-text fail-tok
                        end
                    end
                end
            end
        end
        labs lab-n @ GotoLabel.[]
        dup g GotoLabel.goto! dup tok @ GotoLabel.name! dup tok-len @ GotoLabel.name_len! tok-line @ GotoLabel.line!
        lab-n lab-n @ 1 + !
    end
end

# (fails) a goto of the definition without its label.
[* | entry:Entry] -> [*]
word lab-check
    let e:Entry in
        lab-n @ lab-floor @ - for
            labs lab-n @ r@ - GotoLabel.[]
            let g:GotoLabel in
                g.goto@ 1 == if
                    0
                    lab-n @ lab-floor @ - for
                        labs lab-n @ r@ - GotoLabel.[]
                        let l:GotoLabel in
                            l.goto@ 0 == l.name@ l.name_len@ g.name@ g.name_len@ s= and or
                        end
                    end
                    not if
                        ct-tb-n @
                        let s in
                            "[parser-label-invalid] 'goto " tb-append g.name@ g.name_len@ tb-append
                            "' in '" tb-append e.name@ e.name_len@ tb-append "' has no 'label " tb-append
                            g.name@ g.name_len@ tb-append "' in the definition" tb-append
                            s tb-take str-text fail-here
                        end
                    end
                end
            end
        end
    end
end

# A struct in a definition: read, then the error of the definitions it makes
# there.
[*] -> [*]
word struct-in-def
    peek-token nip 0 == if
        "[parser-struct-invalid] struct name missing after 'struct'" fail
    end
    token
    struct-name tok @ ! struct-name-len tok-len @ ! sr-begin
    tok @ tok-len @ tok-line @ tok-column 0
    let na nn nl nc off in
        begin
            token
            tok-len @ 0 == if
                "[parser-struct-invalid] unterminated struct definition (missing 'end')" fail-at-dsp
            end
            "end" tok= if
                break
            end
            "field" tok= not if
                ct-tb-n @
                let s in
                    "[parser-struct-invalid] expected 'field' or 'end' in struct '" tb-append na nn tb-append
                    "' definition" tb-append
                    s tb-take str-text fail
                end
            end
            peek-token nip 0 == if
                "[parser-struct-invalid] field name missing in struct definition" fail
            end
            token
            off field-read off!
        again
        # (its words' definitions, at its name)
        tok na ! tok-len nn ! tok-line nl !
        # (the recovery from the error reads on at the words of its fields, at
        # the top level: they are made, and the definition's end has nothing
        # to close)
        sf-n @ sf-first @ > if
            # (the error's notes the parser's now, not those of the text
            # read next)
            context-notes nt-pre nt-n @ ! dg-noctx 1 !
            gen-place
            pool-free @
            let start in
                gen-fields
                gen-at start GenAt.start! gen-at pool-free @ GenAt.end!
                start pool-free @ push-input
            end
        end
        dg-col nc ! dg-len nn ! dg-line nl !
        wtop-use 1 !
        "struct" nested-def-error
    end
end

# A cstruct (0) or a cunion (1) in a definition: read (its words' definitions
# read next, at the top level, as the recovery from the error reads on), then
# the error of the definitions it makes there, at its name.
[* | union:bool] -> [*]
word cstruct-in-def
    lex-keep
    let u st in
        # (the name's place: the token after the keyword)
        token
        tok @ tok-len @ tok-line @ tok-column
        st lex-back
        let na nn nl nc in
            u 2 bor compile-cstruct
            tok na ! tok-len nn ! tok-line nl !
            dg-col nc ! dg-len nn ! dg-line nl !
            wtop-use 1 !
            u if "cunion" else "cstruct" end nested-def-error
        end
    end
end

# A definition in a definition (word, or a struct, cstruct or cunion,
# whose words are definitions): an error, naming the form.
[*, addr:ptr | n:int] -> [*]
word nested-def-error
    hab-end-fail
    ct-tb-n @ cur-def @
    let fa fn s d in
        "[parser-nested-definition] '" tb-append fa fn tb-append "' inside the definition of '" tb-append
        d Entry.name@ d Entry.name_len@ tb-append
        "': nested definitions are not supported" tb-append
        cur-mac-n @ 0 == if
            "; is an 'end' missing before it, to close '" tb-append d Entry.name@ d Entry.name_len@ tb-append "'?" tb-append
            elif-help
        end
        s tb-take str-text dg-col @ if 0 0 file @ tok-line @ fail-at else fail end
    end
end

# A const in a definition or a macro's body: an error, at the const.
[*] -> [*]
word const-in-def
    "[definition-const-invalid] 'const' must be a top-level form" fail
end

# A form of the top level read in a definition (which reads them anywhere): an
# error, after the form is read.
[*] -> [* | bool]
word body-form?
    # (most names begin with none of these)
    tok @ u8@ is? ['s' | 'c' | 'i' | 'w' | 'm' | ':'] not if 0 ret end
    # (a word of its name defined: a struct, cstruct or cunion is a call of
    # it)
    "struct" tok= "cstruct" tok= or "cunion" tok= or if
        find-word if 0 ret end
    end
    # (inline word, inline :asm: read on, the error the definition's)
    "inline" tok= if
        "inline" mw-find mw-inline-of
        # (a nested word's error at its word)
        "word" tok= if dg-col tok-column ! dg-len tok-len @ ! dg-line tok-line @ ! end
    end
    "struct" tok= if
        struct-in-def
    end
    "cstruct" tok= if 0 cstruct-in-def end
    "cunion" tok= if 1 cstruct-in-def end
    "word" tok= if
        peek-token nip 0 == if
            ct-tb-n @
            let s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append tb-tok-at
                s tb-take str-text fail
            end
        end
        "word" nested-def-error
    end
    "macro" tok= if
        "[macro-signature-invalid] macro definitions must be top-level forms" fail
    end
    ":py" tok= if
        ct-tb-n @
        let s in
            "[parser-py-invalid] `:py` definitions are not part of L2 at " tb-append tb-tok-at
            ": write the word in L2 (compile-only words, macros and the compile-time API)" tb-append
            s tb-take str-text fail
        end
    end
    "callback" tok= ":asm" tok= or if
        tok @ tok-len @ tok-line @ tok-column
        let ta tn tl tc in
            "callback" tok= if cb-only 1 ! compile-callback cb-only 0 ! else compile-asm end
            dg-col tc ! dg-len tn ! dg-line tl !
            ta tn "callback" s= if
                "[parser-extern-invalid] callback declarations must be top-level forms" 0 0 file @ tl fail-at
            end
            "[parser-asm-invalid] asm definitions must be top-level forms" 0 0 file @ tl fail-at
        end
    end
    0
end

# The same name, case and _ against - ignored.
[*, addr:ptr, n:int, addr2:ptr | n2:int] -> [* | bool]
word effect=
    let a n b m in
        n m != if
            0 ret
        end
        0
        let i in
            while i n < do
                a i + u8@ char_lower dup '_' == if drop '-' end
                b i + u8@ != if
                    0 ret
                end
                1 i+!
            end
        end
        1
    end
end

# Source text compiled as a file of that name.
[*, a:ptr, n:int, name-a:ptr | name-n:int] -> [*]
word compile-text
    let a n na nn in
        nfiles @ files entry
        dup na File.path! dup nn File.path_len! dup 0 File.dev! dup pg-file-rec @ as int File.ino! dup file-raw-none dup 0 File.alias! dup 0 File.alias_len!
        nfiles nfiles @ 1 + !
        # (a 0 before it: a column is counted from its own line's start, not
        # from the text before it, as a file's)
        src-free @ 0 u8! src-free src-free @ 1 + !
        src-free @
        let rec:File start in
            a start n copy-bytes
            src-free src-free @ n + !
            src-free @ rec.end!
            start rec.start!
            cur @ src-end @ lineno @ file @ mfloor @
            let oc oe ol of omf in
                file rec !
                alias-len @
                let oal in
                    alias-len 0 !
                    start src-free @ raw-texts ns-rename-file
                    drop start!
                    alias-len oal !
                end
                src-free @ rec.end!
                start rec.start!
                cur start ! src-end src-free @ ! lineno 1 ! file rec ! mfloor mdepth @ !
                start ow-forget
                rec start compile-source-nested
                cur oc ! src-end oe ! lineno ol ! file of ! mfloor omf !
                pl-base
            end
        end
        dg-errs @ 0 > if dg-finish end
    end
end
