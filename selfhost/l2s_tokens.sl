# Of l2s.sl, the compiler, which imports this file in its place: tokens, integer and
# float literals.

# ---- Tokens ----------------------------------------------------------------

[*] -> [* | bool]
inline word more cur @ src-end @ < end

[*] -> [* | int]
inline word peek cur @ u8@ end

[*] -> [*]
word adv
    peek '\n' == if
        lineno lineno @ 1 + !
    end
    cur cur @ 1 + !
end

# A token of its own.
[* | c:int] -> [* | bool]
word single?
    let c in
        c is? ['(' | ')' | '[' | ']' | '{' | '}' | ';' | ',']
    end
end

# White space and comments.
[*] -> [*]
word skip
    begin
        more not if
            break
        end
        peek '#' == if
            cur @ 1 + u8@ ':' == if cur @ cp-note end
            while more and-if peek '\n' != end do
                adv
            end
        else
            peek is_space? not if
                break
            end
            adv
        end
    again
end

# What each byte is to the readers of tokens: '1' white space, '2' another
# control character, '3' a token of its own, '4' a quote, '5' #, '6' a
# backtick, '7' a backslash, '0' any other.
[*] -> [* | addr:ptr]
inline word char-classes
    "2222222221111122222222222222222210450004330030000000000000030000000000000000000000000000000373006000000000000000000000000003030000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000" drop
end

# Past the rest of a word: word-char?'s characters.
[*] -> [*]
word skip-word
    char-classes cur @ src-end @
    let cl p e in
        while p e < do
            cl p u8@ + u8@
            dup '0' != if
                dup '7' == p 1 + e < and if p 1 + u8@ '`' == else dup '7' != over '2' != and end if drop break end
            end
            drop
            1 p+!
        end
        cur p !
    end
end

# The next character goes on with a word (one ends at white space, a comment,
# a quote, a backtick, \` and the one-character tokens).
[*] -> [* | bool]
word word-char?
    peek is_space? if
        0 ret
    end
    peek '#' == peek '"' == or peek '\'' == or peek '`' == or if
        0 ret
    end
    sep-len if
        0 ret
    end
    peek '\\' == cur @ 1 + src-end @ < and if
        cur @ 1 + u8@ '`' != ret
    end
    1
end

# Past a [] right after a word's characters: part of it (S.tags[], an
# element of an array).
[*] -> [*]
inline word skip-brackets
    cur @ src-end @ 1 - < and-if cur @ u8@ '[' == end if
        cur @ 1 + u8@ ']' == if cur cur @ 2 + ! end
    end
end

# up to the closing quote q, past escapes
[* | q:int] -> [*]
word scan-quoted
    let q in
        adv
        while more and-if peek q != end do
            peek '\\' == if
                adv
            end
            more if
                adv
            end
        end
        more not if
            q '"' == if
                # (at its quote: the source is read whole first) (an error of
                # the tokenizer: no handler resumes it, and its place spans
                # the literal to the input's end)
                dg-col tok @ col-of ! dg-len 1 ! dg-line tok-line @ ! dg-noctx 1 !
                rec-f file @ ! rec-ln tok-line @ ! pe-a cur @ !
                "unterminated string literal" ct-str 1 "lexer-unterminated-string" "lexer_error" rec-terminal
                rec-f 0 ! pe-a 0 !
                dg-col tok @ col-of ! dg-len 1 ! dg-line tok-line @ ! dg-noctx 1 !
                "unterminated string literal" 0 0 file @ tok-line @ dg-error 2drop
                dg-finish
            end
            q '\'' == lexscan @ not and if
                # (a character literal: the same, at its quote)
                dg-col tok @ col-of ! dg-len 1 ! dg-line tok-line @ ! dg-noctx 1 !
                rec-f file @ ! rec-ln tok-line @ ! pe-a cur @ !
                "unterminated character literal" ct-str 1 "lexer-unterminated-char" "lexer_error" rec-terminal
                rec-f 0 ! pe-a 0 !
                dg-col tok @ col-of ! dg-len 1 ! dg-line tok-line @ ! dg-noctx 1 !
                "[lexer-unterminated-char] unterminated character literal" 0 0 file @ tok-line @ dg-error 2drop
                dg-finish
            end
            lexscan @ if
                ret
            end
            "unterminated literal" fail
        end
        adv
    end
end

# Past a quote in an :asm body's text and its text, up to its match or
# the line's end, when one is next (a `}` there does not close the body).
[*] -> [* | bool]
word asm-quote-skip
    peek is? ['\'' | '"' | '`'] not if 0 ret end
    peek
    let q in
        adv
        while more and-if peek q != peek 10 != and end do
            adv
        end
        more if peek q == if adv end end
    end
    1
end

# Past the rest of an :asm word's declaration of its operands, from after
# its [ (to past the outputs' ], and a return stack's effect after them).
[*] -> [*]
word asm-decl-skip
    2 for
        while more and-if peek ']' != end do adv end
        more if adv end
    end
    cur @ lineno @
    let c l in
        while more and-if peek 33 < end do adv end
        src-end @ cur @ - 2 >= and-if cur @ 2 "R:" s= end if
            adv adv
            while more and-if peek 33 < end do adv end
            more and-if peek '?' == end if
                adv
            else
                2 for
                    while more and-if peek ']' != end do adv end
                    more if adv end
                end
            end
        else
            cur c ! lineno l !
        end
    end
end

# Past an :asm (or :py) body's text, up to its `}` (`;` comments,
# or `#` ones, run to the line's end; an :asm body's quotes to their
# match).
[* | py?:bool] -> [*]
word raw-skip
    dup if '#' else ';' end
    let py c in
        while more and-if peek '}' != end do
            peek c == if
                while more and-if peek 10 != end do
                    adv
                end
            else
                py if 0 else asm-quote-skip end not if adv end
            end
        end
    end
end

# After an :asm word's declaration of its operands, from after its [, as
# asm-decl-skip goes past it.
[*, p:ptr | e:ptr] -> [* | end:ptr]
word plain-decl-end
    let p e in
        2 for
            while p e < and-if p u8@ ']' != end do 1 p+! end
            p e < if 1 p+! end
        end
        p
        let q in
            while q e < and-if q u8@ 33 < end do 1 q+! end
            q 2 + e <= and-if q 2 "R:" s= end not if p ret end
            q 2 + p!
        end
        while p e < and-if p u8@ 33 < end do 1 p+! end
        p e < and-if p u8@ '?' == end if p 1 + ret end
        2 for
            while p e < and-if p u8@ ']' != end do 1 p+! end
            p e < if 1 p+! end
        end
        p
    end
end

# After the :asm before p: past its name, its declaration or ( ... ) and its body's }, as
# raw-skip skips the body; 0 when it is not as plain as that.
[*, p:ptr | e:ptr] -> [* | end:ptr]
word plain-asm-end
    char-classes 0
    let p e cl paren in
        while p e < and-if cl p u8@ + u8@ '1' == end do 1 p+! end
        while p e < and-if cl p u8@ + u8@ '0' == end do 1 p+! end
        # (a [] right after the name is part of it, see skip-brackets)
        p 1 + e < if p u8@ '[' == p 1 + u8@ ']' == and if 2 p+! end end
        # (to the {)
        while p e < and-if p u8@ '{' != paren or end do
            cl p u8@ + u8@
            let k in
                k '3' == if
                    p u8@ '(' == paren not and if 1 paren!
                    elif p u8@ ')' == paren and if 0 paren!
                    elif p u8@ '[' == paren not and if p 1 + e plain-decl-end 1 - p!
                    elif paren not if 0 ret end
                elif k '1' == k '0' == paren and or not if 0 ret end
            end
            1 p+!
        end
        while p e < and-if p u8@ '}' != end do
            p u8@
            let c in
                c ';' == if
                    while p e < and-if p u8@ '\n' != end do 1 p+! end
                elif c is? ['"' | '\'' | '`'] if
                    1 p+!
                    while p e < and-if p u8@ c != p u8@ '\n' != and end do 1 p+! end
                    p e < if p u8@ c == if 1 p+! end end
                else
                    1 p+!
                end
            end
        end
        p e < if p 1 + else 0 end
    end
end

# The text to be read surely has no unterminated literal, so lex-prescan
# need not read its tokens (1); 0 when it has one, or has something this
# does not follow: a character literal of more than a plain character or an
# escape of one, a :py body, an escaped backtick, a quotation with a
# string, a comment, an escape or a $( ) in it.
[*] -> [* | bool]
word src-plain?
    nseps @ 0 >= if 0 ret end
    cur @ src-end @ char-classes
    let p e cl in
        while p e < do
            p u8@
            let c in
                cl c + u8@ '0' == if
                    # (a word)
                    p
                    let w in
                        while p 1 + e < and-if cl p 1 + u8@ + u8@ '0' == end do 1 p+! end
                        c ':' == p w - 3 <= and if
                            w p 1 + over - ":asm" s= if
                                p 1 + e plain-asm-end
                                dup 0 == if drop 0 ret end
                                1 - p!
                            elif w p 1 + over - ":py" s= if
                                0 ret
                            end
                        end
                    end
                elif c '"' == if
                    1 p+!
                    while p e < and-if p u8@ '"' != end do
                        p u8@ '\\' == if 2 else 1 end p+!
                    end
                    p e >= if 0 ret end
                elif c '#' == if
                    while p e < and-if p u8@ '\n' != end do 1 p+! end
                elif c '\'' == if
                    p 3 + e > if 0 ret end
                    p 1 + u8@ '\\' == if
                        1 p+! p 2 + e >= if 0 ret end
                    elif p 1 + u8@ '\'' == if
                        0 ret
                    end
                    p 1 + u8@ dup 32 < swap 126 > or p 2 + u8@ '\'' != or if 0 ret end
                    2 p+!
                elif c '`' == if
                    1 p+!
                    while p e < and-if p u8@ '`' != end do
                        p u8@
                        let q in
                            q is? ['"' | '\'' | '\\' | '$' | '#'] if 0 ret end
                        end
                        1 p+!
                    end
                    p e >= if 0 ret end
                elif c '\\' == cl c + u8@ '2' == or if
                    0 ret
                end
            end
            1 p+!
        end
        1
    end
end

# The file read whole once, before its code: an unterminated string is
# reported before the errors of the code before it.
[*] -> [*]
word lex-prescan
    cur @ lineno @ tok @ tok-len @ tok-line @ tok-count @ ltok @ ltok-len @ ltok-line @ ltok-file @
    let a b c d e f g h i j in
        lexscan 1 !
        0 0
        let st py in
        begin
            token
            tok-len @ 0 == if
                break
            end
            # (an :asm or :py body is text, not tokens: skipped)
            st 0 == if
                ":asm" tok= ":py" tok= or if
                    1 st! ":py" tok= py!
                    continue
                end
            end
            st 1 == if
                2 st!
                continue
            end
            st 2 == if
                "(" tok= py not and if
                    3 st!
                    continue
                end
                "[" tok= py not and if
                    asm-decl-skip
                    continue
                end
                0 st!
                "{" tok= if
                    py raw-skip
                    continue
                end
            end
            st 3 == if
                ")" tok= if
                    2 st!
                end
                continue
            end
            tok @ u8@ '\'' == tok-len @ 2 >= and if
                tok @ tok-len @ + 1 - u8@ '\'' == if
                    char-literal-ok? not if
                        lexscan 0 ! char-error
                    end
                end
            end
        again
        end
        lexscan 0 !
        cur a ! lineno b ! tok c ! tok-len d ! tok-line e ! tok-count f !
        ltok g ! ltok-len h ! ltok-line i ! ltok-file j !
    end
end

# The parse goes on after the quotation's opening backtick (an error
# in it is the parser's).
[*] -> [*]
word quote-resume
    cur tok @ 1 + ! lineno tok-line @ ! qerr 1 !
    mb-live @ if mb-live @ 1 - mb-note mb-live 0 ! end
    dg-col tok @ col-of ! dg-len 1 ! dg-line tok-line @ !
end

# A) closes the ( there, in the input after it.
[* | addr:ptr] -> [* | bool]
word paren-closes?
    0
    let p d in
        while p src-end @ < do
            p u8@
            let c in
                c '"' == if
                    1 p+!
                    while p src-end @ < and-if p u8@ '"' != end do
                        p u8@ '\\' == if 1 p+! end
                        1 p+!
                    end
                elif c '(' == if
                    1 d+!
                elif c ')' == if
                    -1 d+! d 0 == if 1 ret end
                end
            end
            1 p+!
        end
        0
    end
end

# No backtick closes the quotation at tok: the parse goes on after its opening
# one.
[*] -> [*]
word quote-unclosed
    ct-tb-n @
    let s in
        "[syntax-unterminated-quotation] unterminated quotation: no closing backtick before end of input (opened at " tb-append
        tok-line @ tb-dec ":" tb-append tok @ col-of tb-dec ")" tb-append
        # (at its backtick: the quotation is one token, which spans the input
        # to its last one)
        dsp tok @ ! dsp-len 1 ! dsp-line tok-line @ ! dsp-file file @ !
        src-end @
        let q in
            while q tok @ > and-if q 1 - u8@ 32 <= end do -1 q+! end
            pe-a q !
        end
        quote-resume
        s tb-take str-text fail
    end
end

# A quotation, up to its closing backtick: one inside its $( ) (with its
# strings and quotations) does not close it.  A $( no ) closes in the
# input is text: the quotation is an error then, at its backtick.
[*] -> [*]
word scan-quotation
    adv
    0 0 0 0 0
    let depth inner bad esc escn in
        begin
            more not if
                lexscan @ if
                    ret
                end
                # (with token hooks: its backtick a token of its own,
                # for a hook to take; the error when none does)
                bq-noalt @ bq-noalt 0 ! not hooks-live? and if
                    cur tok @ 1 + ! lineno tok-line @ ! bq-open 1 ! ret
                end
                quote-unclosed
            end
            peek '\\' == if
                # (a token \X: only \$name, \` and \\ are escapes; the first
                # other one an error)
                depth 0 == esc 0 == and cur @ 1 - u8@ dup 32 <= swap '`' == or and if
                    cur @ 1 +
                    let q in
                        while q src-end @ < and-if q u8@ 32 > q u8@ '`' != and end do 1 q+! end
                        q cur @ -
                        let l in
                            cur @ 1 + src-end @ < if cur @ 1 + u8@ else 0 end
                            let c in
                                c '`' == c '\\' == l 2 == and or c '$' == l 2 > and or not if
                                    cur @ esc! l escn!
                                end
                            end
                        end
                    end
                end
                adv
                more if
                    adv
                end
                continue
            end
            peek '`' == if
                adv
                depth 0 == if
                    esc bad 0 == and lexscan @ not and if
                        ct-tb-n @
                        let s in
                            "[syntax-escape-invalid] invalid escape '" tb-append esc escn tb-append
                            "' in quotation at " tb-append
                            tok @ 0
                            let q n in
                                while q esc < do q u8@ '\n' == if 1 n+! end 1 q+! end
                                tok-line @ n +
                                let el in
                                    el tb-dec ":" tb-append esc col-of tb-dec
                                    "; only \\$name, \\` and \\\\ are allowed" tb-append
                                    # (at the escape)
                                    dsp esc ! dsp-len escn ! dsp-line el ! dsp-file file @ !
                                end
                            end
                            s tb-take str-text fail
                        end
                    end
                    bad lexscan @ not and if
                        ct-tb-n @
                        let s in
                            "[syntax-splice-invalid] unterminated '$(' in quotation at " tb-append
                            bad lineno @ tok-line @
                            let b l0 l1 in
                                # (the line of the token the $ ends)
                                tok @ 0
                                let q n in
                                    while q b < do q u8@ '\n' == if 1 n+! end 1 q+! end
                                    l1 n + tb-dec
                                end
                                ":" tb-append b col-of tb-dec
                            end
                            # (at the quotation's token: its backtick)
                            dsp tok @ ! dsp-len 1 ! dsp-line tok-line @ ! dsp-file file @ !
                            pe-a tok @ 1 + !
                            quote-resume
                            s tb-take str-text fail
                        end
                    end
                    ret
                end
                inner not inner!
                continue
            end
            # (a string, a character literal and a comment in it are
            # tokens of the reader, or skipped by it: a backtick there closes
            # nothing)
            depth 0 == if
                peek '#' == if
                    while more and-if peek '\n' != end do adv end
                    continue
                end
                peek '"' == peek '\'' == or if
                    peek
                    let q in
                        adv
                        while more and-if peek q != end do
                            peek '\\' == if adv end
                            more if adv end
                        end
                        more if adv end
                    end
                    continue
                end
            end
            inner not depth 0 > and if
                peek '"' == if
                    adv
                    while more and-if peek '"' != end do
                        peek '\\' == if
                            adv
                        end
                        more if
                            adv
                        end
                    end
                end
                # (a character literal: its ( or ) counts for nothing)
                peek '\'' == cur @ 1 - u8@ dup 32 <= swap '(' == or and if
                    adv
                    while more and-if peek '\'' != end do
                        peek '\\' == if adv end
                        more if adv end
                    end
                end
                peek '(' == if
                    1 depth+!
                end
                peek ')' == if
                    -1 depth+!
                end
            end
            inner not peek '$' == and if
                cur @ 1 + src-end @ < if
                    cur @ 1 + u8@ '(' == if
                        depth 0 > cur @ 1 + paren-closes? or if
                            1 depth+!
                            adv
                        else
                            # (none closes it: text, the error once the
                            # quotation is read; at the token the $ ends)
                            bad 0 == if
                                cur @
                                let b in
                                    while b tok @ 1 + > and-if b 1 - u8@ dup 32 > swap '`' != and end do -1 b+! end
                                    b bad!
                                end
                            end
                        end
                    end
                end
            end
            more if
                adv
            end
        again
    end
end

# The next token: tok and tok-len (0 at the file's end).  A string or a
# character literal is one token, its quotes included.
# The inputs under the one read are frames (InputFrame), never changed once
# made:
# mdepth is the depth above its 47 bits (a user-space address's) and the
# frame of the input read (0: none), so a reader's state kept is all of
# it, frames included.

# Text read next, the input after it read when it ends.
[*, start:ptr | end:ptr] -> [*]
word push-input
    mdepth @ 47 shr 1000 >= if
        "macro expansion too deep" fail
    end
    InputFrame.size ct-alloc
    let start e m:InputFrame in
        cur @ m.cur!
        src-end @ m.end!
        lineno @ m.line!
        mdepth @ m.depth!
        # (the file read after it: none, the same; see import-resume)
        0 m.file!
        # (1: tokens compile-time code injected, see exp-depth)
        0 m.injected!
        # (the immediate word whose run pushed it: its text, see tok-emitter)
        emit-src @ m.emitter!
        # (the macro it expands and its name's token, see pm-frame)
        0 m.macro!
        cur start !
        src-end e !
        mdepth mdepth @ 47 shr 1 + 47 shl m bor !
    end
    pl-push
end

# The expansions the token read came from: the inputs pushed, not those
# of tokens compile-time code injected (those keep their own depth).
[*] -> [* | n:int]
word exp-depth
    mdepth @ 0
    let m n in
        while m 47 shr 0 > do
            m 0x7fffffffffff band as InputFrame
            let r:InputFrame in
                r.injected@ 0 == if 1 n+! end
                r.depth@ m!
            end
        end
        n
    end
end

[*] -> [*]
word pop-input
    mdepth @ 0x7fffffffffff band as InputFrame
    let m:InputFrame in
        cur m.cur@ !
        src-end m.end@ !
        lineno m.line@ !
        mdepth m.depth@ !
        m.file@ dup if file swap ! else drop end
    end
end

# The frame of the input at that depth (1 up to mdepth's) the reader is in.
[* | depth:int] -> [* | frame:InputFrame]
word in-frame
    mdepth @
    let d m in
        while m 47 shr d > do
            m 0x7fffffffffff band as InputFrame InputFrame.depth@ m!
        end
        m 0x7fffffffffff band
    end
end

# ---- --time-report: where the compile's time goes (the report: tr-report)
#
# The state (tr) is a TimeState, its phases TimeNodes.  Ticks are the time stamp
# counter's (rdtsc), milliseconds by the clock read at the start and at
# the report.

[*] -> [* | p:ptr:rax]
inline :asm tr { lea rax, [rel l2s_vars + 0x4720] } ;       # the time report's state (0: off)

# The time stamp counter.
[*] -> [* | ticks:int:rax]
:asm tr-tsc {
    rdtsc
    shl rdx, 32
    or rax, rdx
} ;

global esc-key      # the number in this run's escapes (0: none made)
global esc-tab      # the escapes read (EscToken)
global esc-n
global esc-cap

# A token esc-text read (esc-tab).
struct EscToken
    field at ptr            # the escape
    field text ptr          # and what it holds
    field len int
end

# Past the escape there, 0 when there is none: byte 1, byte 3, the key,
# byte 3, a token's bytes in hex, byte 2.  To all that reads text a byte at
# a time it is a word, whatever the token has in it; the key, the time it
# was made, is in no file.
[* | addr:ptr] -> [* | end:ptr]
word esc-end
    esc-key @ 0 == if drop 0 ret end
    let a in
        a 1 + u8@ 3 != if 0 ret end
        2 a+!
        0 while a u8@ is_digit? do 10 * a u8@ '0' - + 1 a+! end
        esc-key @ != a u8@ 3 != or if 0 ret end
        1 a+!
        while a u8@ is? ['0'..'f'] do 1 a+! end
        a u8@ 2 == if a 1 + else 0 end
    end
end

# The place and origin of a token's text made here: those at addr.
[*, text:ptr, n:int | addr:ptr] -> [*]
word ao-note
    o-init
    dup ao-find
    let m n a o:Origin in
        m
        o and-if o.kind@ 0 == end if 0 o.from@ else 1 a end
        n 1 max ao-add
    end
end

# The token the escape (addr to end) holds, its text kept: the same one
# each time it is read.
[*, addr:ptr | end:ptr] -> [*, text:ptr | n:int]
word esc-text
    let a e in
        a 2 + while dup u8@ 3 != do 1 + end 1 +
        let h in
            e 1 - h - 2 / dup 1 + halloc
            let n m in
                n for i in
                    0 2 for k in 16 * h i 2 * + k + u8@ dup '9' > if 'a' - 10 + else '0' - end + end
                    m i + swap u8!
                end
                esc-n @ 64 min for k in
                    esc-tab @ esc-n @ 1 - k - EscToken.[]
                    let t:EscToken in
                        t.at@ a == and-if t.text@ t.len@ m n s= end if
                            m hfree t.text@ t.len@ ret
                        end
                    end
                end
                esc-n @ esc-cap @ >= if
                    esc-cap esc-cap @ 2 * 16 max !
                    esc-tab esc-tab @ if esc-tab @ esc-cap @ EscToken.size * hrealloc else esc-cap @ EscToken.size * halloc end !
                end
                esc-tab @ esc-n @ EscToken.[] dup a EscToken.at! dup m EscToken.text! n EscToken.len!
                esc-n esc-n @ 1 + !
                m n a ao-note
                m n
            end
        end
    end
end

# The escape whose token's text the address is in (0: none).
[* | addr:ptr] -> [* | addr:ptr]
word esc-place
    let a in
        esc-n @ for k in
            esc-tab @ esc-n @ 1 - k - EscToken.[]
            let t:EscToken in a t.text@ >= a t.text@ t.len@ 1 max + < and if t.at@ ret end end
        end
        0
    end
end

# The escape next read as its token: any bytes at all, a token as they are
# (one that only starts as a string or a quotation does is a word).
[*] -> [* | bool]
word token-esc?
    cur @ esc-end
    let e in
        e 0 == if 0 ret end
        cur @ e esc-text tok-len swap ! tok swap !
        cur e !
        skip-brackets
        cur @ e != if
            # (a [] right after it: part of it, as of a word)
            tok-len @ 2 + dup ct-alloc
            let n m in
                tok @ m tok-len @ copy-bytes m tok-len @ + dup '[' u8! 1 + ']' u8!
                m n e ao-note
                tok m ! tok-len n !
            end
        end
        tok-count @ tok-log-put tok-count tok-count @ 1 + ! tok-pc swap !
        pl-off @ if pl-invalid else pl-base end
        1
    end
end

[*] -> [*]
word token-read
    tok-len @ 0 > if
        ltok tok @ ! ltok-len tok-len @ ! ltok-line tok-line @ ! ltok-file file @ !
        ltok-depth mdepth @ !
    end
    begin
        skip
        more if
            break
        end
        mdepth @ mfloor @ <= if
            break
        end
        pop-input
    again
    tok cur @ !
    tok-line lineno @ !
    more if
        # (a token that would not read back as itself, see esc-end)
        peek 1 == if token-esc? if ret end end
        peek '\\' == cur @ 1 + src-end @ < and and-if cur @ 1 + u8@ '`' == end if
            # (an escaped backtick: a token of its own)
            adv adv
        elif peek '`' == if
            raw-bq @ if adv else scan-quotation end
        elif peek '"' == peek '\'' == or if
            peek scan-quoted
        else
            sep-len dup if
                for
                    adv
                end
            else
                drop
                nseps @ 0 < if
                    skip-word
                else
                    while more and-if word-char? end do
                        adv
                    end
                end
                skip-brackets
            end
        end
    end
    tok-len cur @ tok @ - !
    tok-len @ if
        tok-count @
        tok @ u8@ '`' == tok-len @ 1 > and if
            quote-log
        else
            tok-log-put
            tok-count tok-count @ 1 + !
        end
        tok-pc swap !
        pl-off @ if pl-invalid else pl-base end
    end
end

# A token read (token-read), its time the lexing of the phase it is read in (not
# while compile-time code or a macro runs: theirs).
[*] -> [*]
word tr-token
    tr @ TimeState.busy@ if token-read ret end
    tr-tsc token-read tr-tsc swap -
    tr @ TimeState.at@ dup TimeNode.lexing@ rot + TimeNode.lexing!
end

# The token, a backtick its first byte, is a backtick alone or a whole
# quotation (not a word that starts with one, see token-esc).
[*] -> [* | bool]
word bq-tok? tok-len @ 1 == or-if tok @ tok-len @ + 1 - u8@ '`' == end end

# The token is a whole quotation.
[*] -> [* | bool]
word quote-tok?
    tok @ u8@ '`' == tok-len @ 1 > and and-if bq-tok? end
end

# The next token (see token-read).
[*] -> [*]
word token tr @ if tr-token ret end token-read end

# (the position before the last token read: it read again, the same)
[*] -> [* | p:ptr:rax]
inline :asm tok-pc { lea rax, [rel l2s_vars + 0x1cf8] } ;

# A quotation read as a token: the tokens in it (its backticks and the tokens
# between them, read as any) logged, each at its position.
[*] -> [*]
word quote-log
    tok @ tok-len @ tok-line @ lex-keep
    let t n l st in
        # (put at a position in it, the reader goes on past its end, in the
        # input it is in)
        pl-in @ pl-off @
        pl-in over if 0 else t n + 1 - pl-quote end !
        pl-off 1 !
        tok-len 1 ! tok-log-put tok-count tok-count @ 1 + !
        cur t 1 + ! src-end t n + 1 - ! lineno l ! mfloor mdepth @ !
        pl-invalid
        begin token tok-len @ 0 == if break end again
        tok t n + 1 - ! tok-len 1 ! tok-line lineno @ !
        tok-log-put tok-count tok-count @ 1 + !
        pl-off swap ! pl-in swap !
        # (its tokens stay counted)
        st lex-back-counted
    end
end

# The tokens read, by their position (ct-parser-get-pos's): a slice of
# those read is them, the tokens compile-time code emitted among them, and
# those not read one by one (a quotation's, an :asm body's, a
# constant's value), an import's not among them.  By 65536 entries
# (ReadToken), the table of them made as they are needed.
[*] -> [* | p:ptr:rax]
inline :asm tok-log { lea rax, [rel l2s_vars + 0x1cf0] } ;
[*] -> [* | p:ptr:rax]
inline :asm pl-off { lea rax, [rel l2s_vars + 0x1e88] } ;    # the tokens read are no place the reader can be put at
[*] -> [* | p:ptr:rax]
inline :asm ptop-tab { lea rax, [rel l2s_vars + 0x1e90] } ;    # the states with text injected (InjectedAt, by 4096)
[*] -> [* | p:ptr:rax]
inline :asm ptop-n { lea rax, [rel l2s_vars + 0x1e98] } ;    # how many (numbered from 1)

[*] -> [* | p:ptr:rax]
inline :asm zp-last { lea rax, [rel l2s_vars + 0x4ad0] } ;   # zero-pages' last mapping (0: none)

# n bytes of zeros in a mapping of their own (kept): a table's, whose pages
# cost nothing until they are used.  Before them the mapping's size and
# the one made before it, for libl2's contexts (ctxfree).
[* | n:int] -> [* | addr:ptr]
word zero-pages
    Mapping.size +
    let n in
        n own-map
        dup 0 < if "out of memory" l2s-die end
        dup n Mapping.bytes! dup zp-last @ Mapping.prev! dup zp-last swap !
        Mapping.size +
    end
end

# As zero-pages, given pages of 2 MiB as they are used, where the kernel
# has them: a mapping of whole ones, told so before its first use.
[* | n:int] -> [* | addr:ptr]
word huge-pages
    Mapping.size + 0x1fffff + -0x200000 band
    let n in
        n own-map
        dup 0 < if "out of memory" l2s-die end
        dup n 14 syscall.madvise drop
        dup n Mapping.bytes! dup zp-last @ Mapping.prev! dup zp-last swap !
        Mapping.size +
    end
end

[*] -> [* | p:ptr:rax]
inline :asm gt-last { lea rax, [rel l2s_vars + 0x4b00] } ;   # grow-table's last mapping (0: none)

# The room of a table that grows: zeros in a mapping of its own (kept), of
# 1 GiB, else 64 MiB, else 4 MiB, whose pages cost nothing until they are
# used.  Its last page is a guard: a table that fills it stops l2s with its
# name (on-fault).
[*, name:ptr | name-len:int] -> [* | addr:ptr]
word grow-table
    0x40000000 gt-map-try dup if nip nip ret end drop
    0x4000000 gt-map-try dup if nip nip ret end drop
    0x400000 gt-map-try dup if nip nip ret end drop
    2drop "out of memory" l2s-die
end

# grow-table with a mapping of that size (0: it cannot be mapped).  Before
# the table: zero-pages' cells, the mapping of the table made before it, its
# name.
[*, name:ptr, name-len:int | size:int] -> [*, name:ptr, name-len:int | addr:ptr]
word gt-map-try
    let a n size in
        a n
        size own-map
        dup 0 < if drop 0 ret end
        dup size + 4096 - 4096 0 syscall.mprotect drop
        # (left out of a core dump: a crash's dump walks none of it)
        dup size 16 syscall.madvise drop
        dup size Mapping.bytes! dup zp-last @ Mapping.prev! dup zp-last swap !
        dup gt-last @ TableMapping.prev! dup gt-last swap !
        dup a TableMapping.name! dup n TableMapping.name_len!
        TableMapping.size +
    end
end

# The table that grows whose guard page the address is in (0 0: none).
[* | addr:ptr] -> [*, name:any | name-len:int]
word gt-guard-name
    let at in
        gt-last @
        while dup 0 != do
            dup dup Mapping.bytes@ + 4096 - at swap - 4096 u< if dup TableMapping.name@ swap TableMapping.name_len@ ret end
            TableMapping.prev@
        end
        0
    end
end

# The entry of the position.
[* | pos:int] -> [* | e:ReadToken]
word log-at
    tok-log @ 0 == if
        # (all of it at once, its pages given as they are used: large ones
        # for a program, not for the few tokens of an eval or a prompt)
        536870912 ReadToken.size * mem-fd @ -2 == if huge-pages else zero-pages end
        tok-log swap !
    end
    dup 29 shr if "l2s reads at most 536870912 tokens" l2s-die end
    tok-log @ swap ReadToken.[]
end

# The n-th state with text injected.
[* | n:int] -> [* | state:InjectedAt]
word ptop-at
    let n in
        ptop-tab @ 0 == if
            ptop-tab 65536 8 * zero-pages !
        end
        n 12 shr 65536 >= if
            "l2s keeps at most 268435456 injections" l2s-die
        end
        ptop-tab @ n 12 shr 8 * +
        dup @ 0 == if 4096 InjectedAt.size * zero-pages over swap ! end
        @ n 4095 band InjectedAt.[]
    end
end

# The token read, at its position.
[*] -> [*]
word tok-log-put
    tok-count @ log-at
    dup tok @ ReadToken.at! dup tok-len @ tok-line @ 32 shl bor ReadToken.len_line! file @ ReadToken.file!
end

[*] -> [* | p:ptr:rax]
inline :asm pl-fr { lea rax, [rel l2s_vars + 0x1f38] } ;       # the record of the reader's state made last (see pl-frame)

global own-text     # a hook or an immediate word runs in a text read on its own (own-enter; 0: none does)

# The token read at the position (0: none was).  A word that runs in a text
# read on its own sees the tokens of that text before it at the positions
# before its first, as anywhere (own-enter).
[* | pos:int] -> [* | e:ReadToken]
word log-read
    own-text @
    let q o:OwnText in
        while o do
            q o.first@ < if q o.shift@ - q! end
            o.up@ o!
        end
        q 0 < if 0 ret end
        q log-at dup ReadToken.at@ 0 == if drop 0 end
    end
end

# The record is the reader's end, mdepth, mfloor and file.
[* | rec:ReadState] -> [* | bool]
word pl-frame?
    let r:ReadState in
        r 0 == if 0 ret end
        r.end@ src-end @ == r.depth@ mdepth @ == and
        r.floor@ mfloor @ == and r.file@ file @ == and
    end
end

# A record of the reader's end, mdepth, mfloor and file (the last one
# made, when they are its).
[*] -> [* | rec:ReadState]
word pl-frame
    pl-fr @ pl-frame? if pl-fr @ ret end
    ReadState.size ct-alloc dup 0 ReadState.close!
    let r:ReadState in
        src-end @ r.end! mdepth @ r.depth! mfloor @ r.floor! file @ r.file!
        pl-fr r !
        r
    end
end

global pl-top       # the log is of the input up to this position too (compile-time code went back; 0: no further than the reader)
global pl-floor     # the states with text injected (ptop-n) of a reading before this one of the text (see hook-call)
global pl-in        # in a quotation read as a token: its positions' record (0: none)

# The record of the positions in the quotation being read, whose closing
# backtick is at close: the reader's, and the backtick.
[* | close:ptr] -> [* | rec:ReadState]
word pl-quote
    pl-frame ReadState.size ct-alloc
    let c from m:ReadState in from m ReadState.size copy-bytes c m.close! m end
end

# The position is no place the reader can be put at (but one in a
# quotation, see pl-in).
[*] -> [*]
word pl-invalid
    tok-count @ log-at
    pl-in @ if dup cur @ ReadToken.cur! dup lineno @ ReadToken.line! pl-in @ ReadToken.rest! else 0 ReadToken.cur! end
end

# The position is where the reader is (unless none is noted).
[*] -> [*]
word pl-here pl-off @ if pl-invalid else pl-base end end

# The token read logged, one the source does not have there as it is read (a
# constant's value, an :asm body's text).
[*] -> [*]
word tok-log-made
    tok-log-put
    tok-count @ log-at dup ReadToken.file@ 1 48 shl bor ReadToken.file!
    tok-count tok-count @ 1 + !
end

# The log has such a token at the position.
[* | pos:int] -> [* | bool]
word pos-made?
    dup tok-count @ pl-top @ max < if log-at ReadToken.file@ 48 shr 0 != else drop 0 end
end

# The token of the log at the position (one that was read), as the reader's
# last.
[* | pos:int] -> [*]
word log-tok
    log-read
    let e:ReadToken in
        tok e.at@ ! tok-len e.len_line@ 0xffffffff band ! tok-line e.len_line@ 32 shr !
    end
end

# The position's state is the reader's.  The same as it was there
# before, with text injected there since: the reader goes on in that text.
[*] -> [*]
word pl-base
    tok-count @ log-at
    let s:ReadToken in
        s.cur@ cur @ == and-if s.line@ 32 shr pl-floor @ > end and-if s.rest@ pl-frame? end if
            s.line@ 32 shr ptop-at
            let t:InjectedAt in
                cur t.cur@ ! src-end t.end@ ! lineno t.line@ !
                mdepth t.depth@ ! mfloor t.floor@ ! file t.file@ !
            end
            ret
        end
        cur @ s.cur! lineno @ s.line! pl-frame s.rest!
    end
end

# Text injected at the position: the state there now (a session rolled
# back drops it, see ptop-drop).
[*] -> [*]
word pl-push
    pl-off @ if ret end
    tok-count @ log-at
    let s:ReadToken in
        s.cur@ 0 == if ret end
        tok-count @ pl-top @ < if pl-top 0 ! end
        ptop-n ptop-n @ 1 + !
        ptop-n @ ptop-at
        let t:InjectedAt in
            tok-count @ t.pos! s.line@ 32 shr t.before!
            cur @ t.cur! src-end @ t.end! lineno @ t.line!
            mdepth @ t.depth! mfloor @ t.floor! file @ t.file!
        end
        s.line@ 0xffffffff band ptop-n @ 32 shl bor s.line!
    end
end

# The text injected at the positions from..to forgotten: their tokens read
# again are the source's.
[*, from:int | to:int] -> [*]
word pl-forget
    let from to in
        while from to <= do
            from log-at dup ReadToken.line@ 0xffffffff band ReadToken.line!
            1 from+!
        end
    end
end

# The states with text injected after the n-th dropped (each position's
# state before it its latest again).
[* | n:int] -> [*]
word ptop-drop
    let n in
        while ptop-n @ n > do
            ptop-n @ ptop-at
            let t:InjectedAt in
                t.pos@ log-at
                dup ReadToken.line@ 32 shr ptop-n @ == if
                    dup ReadToken.line@ 0xffffffff band t.before@ 32 shl bor ReadToken.line!
                else
                    drop
                end
            end
            ptop-n ptop-n @ 1 - !
        end
    end
end

# A const's value read where it is named (the token its text is,
# at its definition's line and file: it is in the list of tokens after the
# name).
[* | entry:Entry] -> [*]
word const-log
    tok-line @ file @
    let e otl of in
        e lw-rec dup Def.line@ swap Def.file@
        let l f in
            f if tok-line l ! file f ! end
        end
        tok-log-made
        tok-line otl ! file of !
        pl-here
    end
end

# The log has the token read at the position.
[* | pos:int] -> [* | bool]
word tok-logged?
    let q in
        tok-log @ 0 != q 0 >= and q tok-count @ < and
    end
end

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
[*, a:ptr:rsi, n:int:rcx, b:ptr:rdi | m:int:rdx] -> [* | same:bool:rax]
:asm s= {
    xor eax, eax
    cmp rcx, rdx
    jne .done
    cmp rcx, 8
    jl .short
.cells:                     ; a cell at a time from the end, the last one at the start
    mov r8, [rsi + rdx - 8]
    cmp r8, [rdi + rdx - 8]
    jne .done
    sub rdx, 8
    cmp rdx, 8
    jg .cells
    mov r8, [rsi]
    cmp r8, [rdi]
    sete al
    jmp .done
.short:
    cmp rcx, 4
    jl .bytes
    mov r8d, [rsi]
    cmp r8d, [rdi]
    jne .done
    mov r8d, [rsi + rdx - 4]
    cmp r8d, [rdi + rdx - 4]
    sete al
    jmp .done
.bytes:                     ; the first, the last and the middle one of 1 to 3
    test rcx, rcx
    jle .same
    movzx r8d, byte [rsi]
    cmp r8b, [rdi]
    jne .done
    movzx r8d, byte [rsi + rdx - 1]
    cmp r8b, [rdi + rdx - 1]
    jne .done
    shr rdx, 1
    movzx r8d, byte [rsi + rdx]
    cmp r8b, [rdi + rdx]
    jne .done
.same:
    mov eax, 1
.done:
}
;

[*, ptr | int] -> [* | bool]
word tok= tok @ tok-len @ s= end

# ---- --time-report's phases (see tr)

# n bytes, zeros.
[* | n:int] -> [* | addr:ptr]
word tr-zalloc dup halloc dup rot 0 memset_bytes end

# The parent's child of that name, made when it has none (the parent
# itself once there are 4096 nodes).
[*, parent:TimeNode, addr:ptr | n:int] -> [* | node:TimeNode]
word tr-node
    let p:TimeNode a n in
        p.child@
        let c:TimeNode in
            while c do
                c.name_len@ n == if
                    c.name@ a == if c ret end
                    c.name@ n a n s= if c ret end
                end
                c.next@ c!
            end
        end
        tr @ TimeState.nodes@ tr @ TimeState.nnodes@ TimeNode.[]
        let nd:TimeNode in
            tr @ TimeState.nnodes.addr dup @ 1 + !
            a nd.name! n nd.name_len! p nd.parent!
            p.last@ if p.last@ nd TimeNode.next! else nd p.child! end
            nd p.last!
            nd
        end
    end
end

# The phase of that name begun, in the one the compile is in.
[*, addr:ptr | n:int] -> [*]
word tr-in
    tr @ dup 0 == if drop 2drop ret end
    let a n t:TimeState in
        t.at@ a n tr-node
        let nd in
            t.stack@ t.depth@ PhaseFrame.[]
            dup nd PhaseFrame.node! tr-tsc PhaseFrame.start!
            nd t.at!
        end
        1 t.depth+!
    end
end

# The phase begun last ended: its time counted.
[*] -> [*]
word tr-out
    tr @ dup 0 == if drop ret end
    tr-tsc swap
    let now t:TimeState in
        t.depth@ 0 == if ret end
        -1 t.depth+!
        t.depth@ 256 < if
            t.stack@ t.depth@ PhaseFrame.[]
            let f:PhaseFrame in
                f.node@
                let nd:TimeNode in
                    now f.start@ - nd.ticks+!
                    1 nd.runs+!
                    nd.parent@ t.at!
                end
            end
        end
    end
end

# A phase of that name that took ticks, in the one the compile is in.
[*, addr:ptr, n:int | ticks:int] -> [*]
word tr-took
    tr @ 0 == if drop 2drop ret end
    let a n k in
        tr @ TimeState.at@ a n tr-node
        dup dup TimeNode.ticks@ k + TimeNode.ticks! dup TimeNode.runs@ 1 + TimeNode.runs!
    end
end

# Where the phases and the compile-time calls are (for tr-restore).
[*] -> [*, node:TimeNode|0, depth:int, busy:int | calls:int]
word tr-save
    tr @ dup 0 == if drop 0 0 0 0 ret end
    let t:TimeState in t.at@ t.depth@ t.busy@ t.cdepth@ end
end

# As tr-save found them (after an error the parser goes on from: the
# phases and calls it left are not counted).
[*, node:TimeNode, depth:int, busy:int | calls:int] -> [*]
word tr-restore
    tr @ dup 0 == if drop 2drop 2drop ret end
    let nd d b c t:TimeState in
        nd t.at! d t.depth! b t.busy! c t.cdepth!
    end
end

# The compile-time calls are a tree (the call tree) of CallNodes, taken
# from blocks of 4096.

# A node of the call tree, the parent's last child (none for the root).
[*, parent:CallNode, entry:Entry, file:File | line:int] -> [* | node:CallNode]
word tr-cct-new
    tr @
    let p:CallNode e f l t:TimeState in
        t.cblock@ 0 == t.cused@ 4096 >= or if
            4096 CallNode.size * tr-zalloc t.cblock! 0 t.cused!
        end
        t.cblock@ t.cused@ CallNode.[]
        let nd:CallNode in
            1 t.cused+!
            e nd.entry! f nd.file! l nd.line! p nd.parent!
            p if
                p.last@ if p.last@ nd CallNode.next! else nd p.child! end
                nd p.last!
            end
            nd
        end
    end
end

# The parent's node of the word, made when it has none.
[*, parent:CallNode | entry:Entry] -> [* | node:CallNode]
word tr-cct-child
    let p:CallNode e in
        p.child@
        let c:CallNode in
            while c do
                c.entry@ e == if c ret end
                c.next@ c!
            end
        end
        p e 0 0 tr-cct-new
    end
end

# The call tree's node of the line the parser is at (the last one's when
# it is that line again).
[*] -> [* | node:CallNode]
word tr-site
    tr @
    let t:TimeState in
        t.last_line@
        dup if dup CallNode.file@ file @ == over CallNode.line@ tok-line @ == and if ret end end
        drop
        t.croot@ 0 file @ tok-line @ tr-cct-new
        dup t.last_line!
    end
end

# The time report's state made (what: tr's 64), or what added to it.
[* | what:int] -> [*]
word tr-init
    tr @ if tr @ dup TimeState.on@ rot bor TimeState.on! ret end
    TimeState.size tr-zalloc
    let what t:TimeState in
        what t.on!
        "tr-nodes" grow-table t.nodes!
        1 t.nnodes!
        t.nodes@ "compile" let nd:TimeNode na nn in na nd.name! nn nd.name_len! end
        t.nodes@ t.at!
        "tr-phases" grow-table t.stack!
        "tr-calls" grow-table t.cstack!
        20 t.shown!
        tr t !
        t.nodes@ "startup" tr-node drop
        0 0 0 0 tr-cct-new t.croot!
        now-ns t.clock0!
        tr-tsc t.tsc0!
    end
end

# The definition's times (parse and emission, ticks) in the report's table.
[* | entry:Entry] -> [* | times:DefTime]
word tr-def-slot
    entry-no tr @
    let i t:TimeState in
        t.defs_room@ i <= if
            i 2 * 4096 max
            let c in
                t.defs@ dup if c DefTime.size * hrealloc else drop c DefTime.size * halloc end
                dup t.defs_room@ DefTime.[] c t.defs_room@ - DefTime.size * 0 memset_bytes
                t.defs! c t.defs_room!
            end
        end
        t.defs@ i DefTime.[]
    end
end

# The definition just read (last-entry's) took the time since start.
[* | start:int] -> [*]
word tr-def-parsed
    tr-tsc swap - last-entry @ dup if tr-def-slot dup DefTime.parse@ rot + DefTime.parse! else 2drop end
end

# The token is a q of the text right before its `(` (`q(`).
[*] -> [* | bool]
word q-open?
    "q" tok= not if 0 ret end
    tok @ tok-len @ + cur @ != if 0 ret end
    cur @ src-end @ < and-if cur @ u8@ '(' == end
end

# The token after this one (read again by the next token).
[*] -> [*, addr:ptr | n:int]
word peek-token
    lex-keep
    let st in
        token
        tok @ tok-len @
        st lex-back
    end
end

# ---- Literals --------------------------------------------------------------

# Its value as a digit (36 when it is not one).
[* | c:int] -> [* | value:int]
word digit-value
    let c in
        c is? ['0'..'9'] if
            c '0' - ret
        end
        c is? ['a'..'z'] if
            c 'a' - 10 + ret
        end
        c is? ['A'..'Z'] if
            c 'A' - 10 + ret
        end
        36
    end
end

# v * radix + d fits in 64 bits (v unsigned).
[*, d:int, v:int | radix:int] -> [* | bool]
word fits?
    let d v radix in
        radix 10 == if
            v 0 < if 0 ret end
            v 1844674407370955161 < if 1 ret end
            v 1844674407370955161 == d 5 <= and ret
        end
        v 64 radix 2 == if 1 elif radix 8 == if 3 else 4 end - shr 0 ==
    end
end

# value 1 0, 0 0 0 when the token is not an integer (a '_' only between
# digits, or once after the base's prefix; a decimal with a leading zero is
# not one, "000" is), 0 0 1 when it is one past 64 bits.
[*] -> [*, value:int, ok:bool | range:int]
word int-literal
    tok @ tok-len @ 0 10 0 0 0 1 1 0
    let p n neg radix v digits big prev zero d0 in
        n 1 > if
            p u8@ '-' == if
                1 neg!
            end
            p u8@ '-' == p u8@ '+' == or if
                1 p+! -1 n+!
            end
        end
        n 2 > p u8@ '0' == and if
            p 1 + u8@ 32 bor
            let c in
                c 'x' == if
                    16 radix!
                end
                c 'b' == if
                    2 radix!
                end
                c 'o' == if
                    8 radix!
                end
            end
            radix 10 != if
                2 p+! -2 n+!
                n 0 > if
                    p u8@ '_' == if
                        1 p+! -1 n+!
                    end
                end
            end
        end
        p d0!
        n for
            p u8@
            dup '_' == if
                drop
                prev if
                    0 0 0 ret
                end
                1 prev!
            else
                digit-value dup radix < if
                    dup 0 != if
                        0 zero!
                    end
                    dup v radix fits? not if
                        1 big!
                    end
                    v radix * + v!
                    1 digits+!
                    0 prev!
                else
                    drop 0 0 0 ret
                end
            end
            1 p+!
        end
        digits 0 == prev or if
            0 0 0 ret
        end
        radix 10 == d0 u8@ '0' == and zero not and if
            0 0 0 ret
        end
        # (-2^63 .. 2^64 - 1)
        big neg v 0 < and v 1 63 shl != and or if
            0 0 1 ret
        end
        neg if
            0 v -
        else
            v
        end
        1 0
    end
end
wrapping

# value 1, or 0 0 when the token is not an integer; one past 64 bits an
# error.
[*] -> [*, value:int | ok:bool]
word parse-number
    int-literal if
        2drop
        ct-tb-n @
        let s in
            "[lexer-integer-out-of-range] integer literal '" tb-append tok @ tok-len @ tb-append
            "' does not fit in 64 bits (the range is -9223372036854775808 .. 18446744073709551615)" tb-append
            s tb-take str-text fail-tok
        end
    end
end

# As parse-number, one past 64 bits not an integer (where the only question is
# whether the token is one: a priority, a { } list's size, a pattern).
[*] -> [*, value:int | ok:bool]
word parse-number? int-literal drop end

# The token is a decimal integer with a leading zero ("007",
# "-0_12"), which is not one of the language.
[*] -> [* | bool]
word leading-zero?
    tok @ tok-len @ 0
    let p n i in
        n 0 > if
            p u8@ '-' == p u8@ '+' == or if
                1 i!
            end
        end
        i n < if
            p i + u8@ '0' != if
                0 ret
            end
        else
            0 ret
        end
        while i n < and-if p i + u8@ '0' == end do
            1 i+!
        end
        i n < if
            p i + u8@
            let c in
                c '1' < c '9' > or if
                    0 ret
                end
            end
        else
            0 ret
        end
        1 i+!
        while i n < do
            p i + u8@
            let c in
                c '_' != c '0' < c '9' > or and if
                    0 ret
                end
            end
            1 i+!
        end
        1
    end
end

# The escape whose backslash the n bytes at p follow: its byte, or with
# wide its code point (\u{...}: UTF-8 in a string), and how many of the
# bytes are its (0: the language has none such).
[*, p:ptr | n:int] -> [*, value:int, k:int | wide:bool]
word read-escape
    let p n in
        n 0 <= if 0 0 0 ret end
        p u8@ escape dup 0 >= if 1 0 ret end drop
        p u8@ 'x' == n 3 >= and if
            p 1 + u8@ digit-value p 2 + u8@ digit-value
            2dup 16 < swap 16 < and if swap 16 * + 3 0 ret end
            2drop
        end
        p u8@ 'u' == n 4 >= and and-if p 1 + u8@ '{' == end if
            0 2
            let v k in
                while k n < k 8 < and and-if p k + u8@ digit-value 16 < end do
                    v 16 * p k + u8@ digit-value + v! 1 k+!
                end
                k 2 > k n < and and-if p k + u8@ '}' == end
                v 0x10ffff <= and v 11 shr 27 != and if v k 1 + 1 ret end
            end
        end
        0 0 0
    end
end

# The character literal's body is one UTF-8 character or one escape
# (which one is not looked at here, but for \x and \u).
[*] -> [* | bool]
word char-literal-ok?
    tok @ 1 + tok-len @ 2 - 0
    let b n count in
        n 0 <= if
            0 ret
        end
        b u8@ '\\' == if
            n 2 == if
                1 ret
            end
            n 2 < if 0 ret end
            b 1 + n 1 - read-escape drop nip
            # (a wrong \x or \u: char-value says what is)
            dup 0 == if drop b 1 + u8@ is? ['x' | 'u'] ret end
            1 + n == ret
        end
        n for
            b n + r@ - u8@ 0xc0 band 0x80 != if
                1 count+!
            end
        end
        count 1 ==
    end
end

# ---- Float literals --------------------------------------------------------
#
# A float literal is read exactly (strtod's decimal form, a '_' only between
# digits) and rounded correctly, by float.sl's str>float.

# bits 1, or 0 0 when the token is not a float literal.
[*] -> [*, bits:float | ok:bool]
word parse-float
    tok @ tok-len @ 0
    let p n i in
        n 0 == if
            0 0 ret
        end
        p u8@ dup is_digit? over '-' == or over '+' == or swap '.' == or not if
            0 0 ret
        end
        p u8@ '-' == p u8@ '+' == or if
            1 i!
        end
        0 0 0 0 0
        let point inexp edig ndig under in
            while i n < do
                p i + u8@
                let c in
                    c is_digit? if
                        inexp if
                            1 edig+!
                        else
                            1 ndig+!
                        end
                    elif c '_' == if
                        i 0 > i 1 + n < and and-if
                            p i + 1 - u8@ is_digit? p i + 1 + u8@ is_digit? and
                        end
                        not if
                            0 0 ret
                        end
                        1 under!
                    elif c '.' == point not and inexp not and if
                        1 point!
                    elif c is? ['e' | 'E'] inexp not and ndig 0 > and if
                        1 inexp!
                        i 1 + n < if
                            p i + 1 + u8@ is? ['-' | '+'] if
                                1 i+!
                            end
                        end
                    else
                        0 0 ret
                    end
                end
                1 i+!
            end
            ndig 0 == point inexp or not or inexp edig 0 == and or if
                0 0 ret
            end
            under if
                # (the digits without their '_'s)
                n halloc 0
                let b k in
                    n for
                        p n + r@ - u8@ dup '_' == if
                            drop
                        else
                            b k + swap u8! 1 k+!
                        end
                    end
                    b k str>float
                    b hfree
                end
            else
                p n str>float
            end
            dup not if nip 0 swap end
        end
    end
end

# The byte of the escape \c of one character (-1 when there is none; see
# read-escape for \x and \u).
[* | c:int] -> [* | byte:int]
word escape
    let c in
        c 'n' == if 10 ret end
        c 't' == if 9 ret end
        c 'r' == if 13 ret end
        c '0' == if 0 ret end
        c 'e' == if 27 ret end
        c '"' == if 34 ret end
        c '\\' == if 92 ret end
        c 'a' == if 7 ret end
        c 'b' == if 8 ret end
        c 'f' == if 12 ret end
        c 'v' == if 11 ret end
        -1
    end
end

# The code point of the UTF-8 character there.
[* | addr:ptr] -> [* | code-point:int]
word utf8-value
    let p in
        p u8@
        let c in
            c 0x80 < if
                c ret
            end
            c 0xe0 < if
                c 0x1f band 1
            else
                c 0xf0 < if
                    c 0x0f band 2
                else
                    c 0x07 band 3
                end
            end
            for
                6 shl 1 p+! p u8@ 0x3f band bor
            end
        end
    end
end

# The character literal is not one character or one escape (found by the
# tokenizer: no context).
[*] -> [*]
word char-error
    ct-tb-n @
    let s in
        "[lexer-invalid-char-literal] character literal " tb-append tok @ tok-len @ tb-pystr
        " must contain exactly one character or one escape" tb-append
        dg-noctx 1 !
        s tb-take str-text tok-place fail-tok-origin
    end
end

# The escape at addr (n bytes left) is none of the language (in a character
# literal or a string).
[*, addr:ptr, n:int | char?:int] -> [*]
word escape-error
    1
    let a n ch k in
        while k n < a k + u8@ 0xc0 band 0x80 == and do
            1 k+!
        end
        ct-tb-n @
        let s in
            ch if
                "[lexer-invalid-escape] unsupported char escape '\\" tb-append a k tb-append "' at " tb-append
            else
                "[lexer-invalid-escape] unsupported escape sequence '\\" tb-append a k tb-append
                "' in string literal at " tb-append
            end
            tok-place
            let ln c f in
                ln tb-dec ":" tb-append c 1 + tb-dec
                n 0 > if
                    a u8@ 'x' == if ": \\x takes two hexadecimal digits" tb-append end
                    a u8@ 'u' == if ": \\u takes a code point, \\u{1F600}: one to six hexadecimal digits, at most 10FFFF, no surrogate" tb-append end
                end
                s tb-take str-text ln c f fail-tok-origin
            end
        end
    end
end

# A lexer's error of the token at its place (tok-place's): a token a
# macro's text made where its bytes came from.
[*, msg-addr:ptr, msg-len:int, line:int, column0:int | file:File] -> [*]
word fail-tok-origin
    let ma mn ln c f in
        f file @ != c 1 + tok-column != or ln tok-line @ != or ct-calls @ 0 == and if
            dg-col c 1 + ! dg-len tok-len @ ! dg-line ln !
            ma mn 0 0 f ln fail-at
        end
        ma mn fail-tok
    end
end noreturn

# The text as Python's repr shows a string.
[*, addr:ptr | n:int] -> [*]
word tb-pystr
    0 0
    let a n sq dq in
        n for
            a r@ + 1 - u8@
            dup '\'' == if 1 sq! end
            '"' == if 1 dq! end
        end
        sq dq not and if '"' else '\'' end
        let q in
            q tb-byte
            0
            let i in
                while i n < do
                    a i + u8@
                    let c in
                        c is? ['\\' | q] if
                            '\\' tb-byte c tb-byte
                        else
                            c 10 == if
                                "\\n" tb-append
                            else
                                c 9 == if
                                    "\\t" tb-append
                                else
                                    c tb-byte
                                end
                            end
                        end
                    end
                    1 i+!
                end
            end
            q tb-byte
        end
    end
end

# The value of the character literal.
[*] -> [* | value:int]
word char-value
    char-literal-ok? not if
        char-error
    end
    tok @ 1 + u8@ '\\' != if
        tok @ 1 + utf8-value ret
    end
    tok @ 2 + u8@ '\'' == if 39 ret end
    tok @ 2 + tok-len @ 3 - read-escape drop
    0 == if tok @ 2 + tok-len @ 3 - 1 escape-error end
end

[* | byte:int] -> [*]
word pool-byte
    pool-free @ swap u8!
    pool-free pool-free @ 1 + !
end

[*, addr:ptr | n:int] -> [*]
word pool-append
    let a n in
        n for
            a n + r@ - u8@ pool-byte
        end
    end
end

# The code point's bytes in UTF-8.
[* | v:int] -> [*]
word pool-code-point
    let v in
        v 0x80 < if v pool-byte ret end
        v 0x800 < if v 6 shr 0xc0 bor pool-byte 1
        elif v 0x10000 < if v 12 shr 0xe0 bor pool-byte 2
        else v 18 shr 0xf0 bor pool-byte 3 end
        for v r@ 1 - 6 * shr 63 band 0x80 bor pool-byte end
    end
end

# The string literal's bytes, NUL after them.
[*] -> [*, addr:ptr | n:int]
word decode-string
    # (an Embed starts with its text's place and length)
    embed-lit dup if as Text text-of ret end drop
    pool-free @ tok @ 1 + tok-len @ 2 -
    let start p n in
        while n 0 > do
            p u8@
            dup '\\' == if
                drop
                1 p+! -1 n+!
                p n read-escape
                let k wide in
                    k 0 == if p n 0 escape-error end
                    k p+! n k - n!
                    wide if pool-code-point else pool-byte end
                end
            else
                pool-byte
                1 p+! -1 n+!
            end
        end
        0 pool-byte
        start pool-free @ start - 1 -
    end
end
