# The language's modifiers (inline, priority, noinline, must-use, ...) as a library names
# them: stdlib/core/marks.sl, whose text is read before a program (bw-load).
#
#   modifier-word NAME [before [NEXT...] | after] sets FLAG... ;
#   modifier-word NAME before number priority ;
#   modifier-word NAME after name allocator ;
#   modifier-word NAME after name known-as ;
#
#   before        written before a definition; one of the NEXT, when given, follows it
#   after         written after a definition's end (neither: both, for one of a program's own)
#   sets FLAG...  the flags given to the definition (ct-def-set-flag's)
#   name FACT     a name follows it: what the definition is told by it
#
# A program's own are modifiers as ct-modifier-define's (md-tab), without a handler.

const MW_MAX 32
const MW_NEXTS 4
global known-marks          # a definition is marked `known-as`
global mw-tab               # the language's (Modifier), MW_MAX at most
global mw-n
global mw-bit               # a bit for the first byte and length of each name (bw-bit-of)

# The language's modifier of the name (0: none).
[*, a:ptr | n:int] -> [* | m:Modifier|0]
word mw-find
    let a n in
        n 0 == or-if a n bw-bit-of mw-bit @ band 0 == end if 0 ret end
        mw-n @ for i in
            mw-tab @ i Modifier.[] dup Modifier.name@ str-text a n s= if ret end drop
        end
        0
    end
end

[*] -> [* | bool]
word mw-tok? tok @ tok-len @ mw-find 0 != end

# What has to be before a suffix one: see decl-check.
[* | sets:int] -> [* | how:int]
word mw-how
    let b in
        b 0x40000805 band if 0 elif b 0x2000000000000 band if 2 else 1 end
    end
end

# An error at a part of a modifier's definition.
[*, a:ptr | n:int] -> [*]
word mw-fail
    ct-tb-n @ let a n s in
        "[definition-modifier-invalid] modifier-word: " tb-append a n tb-append
        s tb-take str-text fail-here
    end
end

[*] -> [*]
word mw-token token tok-len @ 0 == if "a modifier's definition has no closing ';'" mw-fail end end

# ct-modifier-word: the definition after it in the text, to its `;`.
[*] -> [*]
word b-modifier-word
    bw-loading @ if
        mw-tab @ 0 == if MW_MAX Modifier.size * halloc dup MW_MAX Modifier.size * 0 fill-bytes mw-tab! end
        mw-tab @ mw-n @ Modifier.[]
    else mw-own dup Modifier.size 0 fill-bytes end
    0 let m:Modifier part in
        mw-token tok @ tok-len @ ct-str m.name! 3 m.places!
        tok @ tok-len @ md-keyword? if
            ct-tb-n @ let s in "'" tb-append tok @ tok-len @ tb-append "' is a keyword" tb-append s tb-take str-text mw-fail end
        end
        begin
            mw-token
            ";" tok= if break end
            part 0 == m.places@ 3 == and "before" tok= and if 1 m.places! continue end
            part 0 == m.places@ 3 == and "after" tok= and if 2 m.places! 2 part! continue end
            part 1 != "sets" tok= and if 1 part! continue end
            m.places@ 1 == part 0 == and "number" tok= and if
                mw-token "priority" tok= not if "'number' is followed by 'priority'" mw-fail end
                1 m.number! 2 part! continue
            end
            m.places@ 2 == part 2 == and m.number@ 0 == and m.sets@ 0 == and "name" tok= and if
                mw-token
                "allocator" tok= if 2 elif "known-as" tok= if 3 else "'name' is followed by 'allocator' or 'known-as'" mw-fail end m.number!
                continue
            end
            part 1 == if
                tok @ tok-len @ md-flag-bit let b in
                    b 0 == b 0x8000000 == or if
                        ct-tb-n @ let s in
                            "'" tb-append tok @ tok-len @ tb-append "' is no flag of a definition: is a ';' missing before it?" tb-append
                            s tb-take str-text mw-fail
                        end
                    end
                    m.sets@ b bor m.sets!
                end
                continue
            end
            m.places@ 1 == part 0 == and m.nnexts@ MW_NEXTS < and if
                m.nexts.addr m.nnexts@ 8 * + tok @ tok-len @ ct-str as int ! 1 m.nnexts+! continue
            end
            "write 'modifier-word NAME [before [WORD...] | after] sets FLAG... ;'" mw-fail
        again
        m.sets@ m.number@ or 0 == if "no flag is given: write 'sets FLAG...'" mw-fail end
        bw-loading @ if
            1 mw-n+! mw-bit @ m.name@ str-text bw-bit-of bor mw-bit!
        else m mw-own-add end
    end
end

sized_global mw-own-room 128
[*] -> [* | m:Modifier]
word mw-own mw-own-room as Modifier end

# A program's own put among its modifiers, in place of one of that name.
[* | m:Modifier] -> [*]
word mw-own-add
    let m:Modifier in
        m.name@ md-new let to:Modifier in
            m.name@ to.name! 0 to.handler! m.places@ to.places! 0 to.kinds!
            m.sets@ to.sets! m.number@ to.number! m.nnexts@ to.nnexts!
            m.nexts.addr to.nexts.addr MW_NEXTS 8 * copy-bytes
        end
    end
end

# The word after it is one of those that may be.
[* | m:Modifier] -> [*]
word mw-next-check
    let m:Modifier in
        m.nnexts@ 0 == if ret end
        peek-token let a n in
            m.nnexts@ for i in m.nexts.addr i 8 * + @ as StrRec str-text a n s= if ret end end
        end
        ct-tb-n @ let s in
            "[definition-modifier-invalid] '" tb-append m.name@ str-text tb-append "' must be followed by " tb-append
            m.nnexts@ for i in
                i 0 > if
                    i m.nnexts@ 1 - < if ", " elif m.nnexts@ 2 > if ", or " else " or " end tb-append
                end
                "'" tb-append m.nexts.addr i 8 * + @ as StrRec str-text tb-append "'" tb-append
            end
            s tb-take str-text tok-fail
        end
    end
end

# The token is a modifier after a definition: one that there is, in this file, right before it.
[*, m:Modifier | how:int] -> [*]
word mw-def-check
    let m:Modifier how in
        last-def @ 0 == if m "" mw-no-def tok-fail end
        last-def-elsewhere? if m " in this file" mw-no-def tok-fail end
        how decl-check
    end
end

[*, m:Modifier, where:ptr | where-n:int] -> [*, msg:ptr | n:int]
word mw-no-def
    ct-tb-n @ let m:Modifier a n s in
        "[definition-modifier-invalid] '" tb-append m.name@ str-text tb-append "' must follow a definition" tb-append a n tb-append
        s tb-take str-text
    end
end

# The flags set on the definition, one by one (-1: the one not read yet).
[*, sets:int | entry:Entry] -> [*]
word mw-set
    let sets e in
        while sets do
            sets sets 0 swap - band let b in
                sets b bxor sets!
                e as int -1 == if
                    b 128 == if md-inl 1 ! elif b 512 == if pres 1 ! else 1000 0 b as StrRec 0 1 md-queue end
                else e b 1 md-set-flag end
            end
        end
    end
end

# The language's modifier at the token.
[* | m:Modifier] -> [*]
word mw-run
    let m:Modifier in
        m.number@ 2 >= if m 1 mw-def-check m mw-name ret end
        m.places@ 2 == if
            m m.sets@ mw-how mw-def-check
            m.sets@ dup 0x40000805 band if last-entry @ else last-def @ end mw-set
            ret
        end
        m.number@ if last-entry 0 ! mw-priority ret end
        m.sets@ 512 band if
            pres @ if "[definition-modifier-invalid] duplicate 'preserve' before definition" tok-fail end
            m mw-next-check pres 1 !
        end
        m.sets@ 128 band if last-entry 0 ! m mw-inline end
    end
end

# Past `inline` (the token), and a `preserve` after it: the token is what they are of.
[* | m:Modifier|0] -> [*]
word mw-inline-of
    dup 0 == if drop ret end
    mw-next-check token
    tok @ tok-len @ mw-find let m:Modifier in m if m mw-run token end end
end

# The definition after `inline` read as one.
[* | m:Modifier] -> [*]
word mw-inline
    mw-inline-of
    ":asm" tok= if
        force-inline 1 !
        compile-asm
        force-inline 0 !
    elif "word" tok= if compile-inline
    else "[definition-modifier-invalid] 'inline' must be followed by 'word', ':asm', or 'preserve'" fail
    end
    md-after-def
end

# The name after the modifier, told of the definition before it.
[* | m:Modifier] -> [*]
word mw-name
    let m:Modifier in
        token tok-len @ 0 == if "a name follows it" mw-fail end
        last-def @ lw-rec let r:Def in tok @ tok-len @ ct-str m.number@ 2 == if r.allocator! else r.known_as! 1 known-marks! end end
    end
end

# The number after `priority`, the next definition's.
[*] -> [*]
word mw-priority
    pr-tok dsp @ ! pr-len dsp-len @ ! pr-line dsp-line @ ! pr-file dsp-file @ !
    token parse-number? not if
        ct-tb-n @
        let s in
            "[parser-priority-invalid] invalid priority '" tb-append tok @ tok-len @ tb-append "' at " tb-append
            tb-tok-at
            s tb-take str-text fail
        end
    end
    prio swap ! prio-set 1 !
end
