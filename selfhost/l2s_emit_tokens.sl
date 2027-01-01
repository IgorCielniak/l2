# Of l2s.sl, the compiler: --emit-tokens: the source file's tokens.

# ---- --emit-tokens: the source file's tokens

var et-line                     # the line of the place being read
var et-start                    # and the text's start

# Each token of the text printed (LINE:COLUMN, a tab, the
# token: in double quotes, escaped, when it has control characters), and
# exit; an :asm or :py body is one token.
[*, start:ptr | end:ptr] -> [*]
word emit-tokens
    obuf errbuf ! on 0 ! et-line 1 !
    over et-start swap !
    0 0 0
    let p e st py inq in
        begin
            # (an :asm or :py body: from its first non-space to its `}`)
            st 4 == if
                0 st!
                p e py if et-py-end else et-asm-end end
                dup 0 != if
                    let c in
                        while p c < and-if p u8@ c-space? end do
                            p et-step 1 p+!
                        end
                        p c < if
                            p c p - et-put
                            while p c < do p et-step 1 p+! end
                        end
                    end
                else
                    drop
                end
            end
            # (in a quotation, an :asm body's `;` comment is one token)
            st 5 == if
                p
                let i in
                    while i e < and-if i u8@ c-space? end do i et-step 1 i+! end
                    i e < and-if i u8@ ';' == end if
                        i
                        let j in
                            while j e < and-if j u8@ '\n' != end do 1 j+! end
                            i j i - et-put
                            j p!
                        end
                    else
                        i p!
                    end
                end
            end
            p e et-next
            dup 0 == if
                2drop break
            end
            let a n in
                a n et-put
                n for a n + r@ - et-step end
                # (written as the buffer fills)
                on @ 0xc0000 > if
                    1 errbuf on @ write-all on 0 !
                end
                a n "`" s= if
                    inq not inq! st 5 == if 0 st! end
                elif st 5 == if
                    a n "}" s= if 0 st! end
                else
                    a n ":asm" s= a n ":py" s= or
                    let hd in
                        st 0 == if
                            hd if 1 st! a 1 + u8@ 'p' == py! end
                        elif st 1 == if
                            2 st!
                        elif st 2 == if
                            a n "(" s= py not and if
                                3 st!
                            elif a n "[" s= py not and if
                                6 st!
                            elif hd if
                                1 st! a 1 + u8@ 'p' == py!
                            else
                                0 st!
                                a n "{" s= if
                                    inq if py not if 5 st! end else 4 st! end
                                end
                            end
                        elif st 6 == if
                            # (an :asm word's declaration of its operands)
                            a n "(" s= if 3 st! end
                            a n "{" s= if
                                0 st!
                                inq if py not if 5 st! end else 4 st! end
                            end
                        else
                            a n ")" s= if 2 st! end
                        end
                    end
                end
                a n + p!
            end
        again
    end
    1 errbuf on @ write-all
    0 exit
end

# et-line past the byte at addr.
[* | addr:ptr] -> [*]
word et-step
    u8@ '\n' == if et-line et-line @ 1 + ! end
end

# A token printed, at its place.
[*, addr:ptr | n:int] -> [*]
word et-put
    let a n in
        et-line @ put-dec ":" put
        # (the column in code points, from the line's start)
        a 0
        let b c in
            while b et-start @ > and-if b 1 - u8@ dup '\n' != swap '\r' != and end do -1 b+! end
            while b a < do
                b u8@ 0xc0 band 0x80 != if 1 c+! end
                1 b+!
            end
            c 1 + put-dec
        end
        "\t" put
        0
        let k in
            n for
                a n + r@ - u8@ dup 32 < swap 127 == or if 1 k! end
            end
            k if
                '"' emit
                n for
                    a n + r@ - u8@
                    let c in
                        c is? ['\\' | '"'] if '\\' emit c emit
                        elif c '\n' == if "\\n" put
                        elif c '\t' == if "\\t" put
                        elif c '\r' == if "\\r" put
                        elif c 32 < c 127 == or if
                            "\\x" put c 4 shr et-hex emit c 15 band et-hex emit
                        else
                            c emit
                        end
                    end
                end
                '"' emit
            else
                a n put
            end
        end
        nl
    end
end

# The `}` ending an :asm body (0: none); `;` comments
# and quotes cannot end it.
[*, start:ptr | end:ptr] -> [* | close:ptr]
word et-asm-end
    let i e in
        while i e < do
            i u8@
            let c in
                c '}' == if i ret end
                c ';' == if
                    while i e < and-if i u8@ '\n' != end do 1 i+! end
                elif c is? ['\'' | '"' | '`'] if
                    i 1 +
                    let j in
                        while j e < and-if j u8@ dup '\n' != swap c != and end do 1 j+! end
                        j e < and-if j u8@ c == end if j 1 + else j end
                        i!
                    end
                else
                    1 i+!
                end
            end
        end
        0
    end
end

# The `}` ending a :py body (0: none): raw Python, its
# comments, strings (triple-quoted too) and braces.
[*, start:ptr | end:ptr] -> [* | close:ptr]
word et-py-end
    0
    let i e d in
        while i e < do
            i u8@
            let c in
                c '}' == if
                    d 0 == if i ret end
                    -1 d+! 1 i+!
                elif c '{' == if
                    1 d+! 1 i+!
                elif c '#' == if
                    while i e < and-if i u8@ '\n' != end do 1 i+! end
                elif c is? ['\'' | '"'] if
                    i 2 + e < and-if i 1 + u8@ c == i 2 + u8@ c == and end if
                        i 3 + 0
                        let from found in
                            from
                            let k in
                                while k 2 + e < found not and do
                                    k u8@ c == k 1 + u8@ c == and k 2 + u8@ c == and
                                    k from odd-backslashes? not and if
                                        1 found!
                                    else
                                        1 k+!
                                    end
                                end
                                found if k 3 + else e end i!
                            end
                        end
                    else
                        i 1 +
                        let j in
                            while j e < and-if j u8@ dup c != swap '\n' != and end do
                                j u8@ '\\' == if 2 j+! else 1 j+! end
                            end
                            j e < and-if j u8@ c == end if j 1 + else j end
                            i!
                        end
                    end
                else
                    1 i+!
                end
            end
        end
        0
    end
end

# An odd run of backslashes before addr (from floor on).
[*, addr:ptr | floor:ptr] -> [* | bool]
word odd-backslashes?
    0
    let a f k in
        while a f > and-if a 1 - u8@ '\\' == end do
            1 k+! -1 a+!
        end
        k 1 band
    end
end

# One of the reader's tokens of one character.
[* | c:int] -> [* | bool]
word et-single?
    is? ['(' | ')' | '{' | '}' | ';' | ',' | '[' | ']']
end

# The next token (0 0 at the end), et-line its line.
[*, p:ptr | end:ptr] -> [*, addr:ptr | n:int]
word et-next
    let p e in
        while p e < do
            p u8@
            let c in
                c '"' == if
                    p 1 + 0
                    let i esc in
                        while i e < do
                            i u8@
                            let d in
                                esc if
                                    0 esc!
                                elif d '\\' == if
                                    1 esc!
                                elif d '"' == if
                                    p i 1 + p - ret
                                end
                            end
                            1 i+!
                        end
                        2 "[error] unterminated string literal\n" syscall.write drop 1 exit
                    end
                end
                c '\'' == if
                    p 1 + 0
                    let j closed in
                        while j e < closed not and do
                            j u8@ '\\' == j 1 + e < and if
                                2 j+!
                            else
                                j u8@ '\'' == if 1 closed! end
                                1 j+!
                            end
                        end
                        closed not if
                            2 "[error] [lexer-unterminated-char] unterminated character literal\n" syscall.write drop 1 exit
                        end
                        p j p - ret
                    end
                end
                c '#' == if
                    while p e < and-if p u8@ dup '\n' != swap '\r' != and end do 1 p+! end
                    continue
                end
                c '`' == if p 1 ret end
                c '\\' == p 1 + e < and and-if p 1 + u8@ '`' == end if p 2 ret end
                c et-single? if p 1 ret end
                c c-space? if
                    p et-step 1 p+!
                    continue
                end
                p
                let i in
                    while i e < and-if i et-sep? not end do
                        1 i+!
                    end
                    i 1 + e < and-if i u8@ '[' == end if i 1 + u8@ ']' == if 2 i+! end end
                    p i p - ret
                end
            end
        end
        0 0
    end
end

# A word ends before the byte at addr.
[* | addr:ptr] -> [* | bool]
word et-sep?
    dup u8@
    let a c in
        c c-space? c '"' == or c '\'' == or c '#' == or c '`' == or
        c et-single? or
        c '\\' == and-if a 1 + u8@ '`' == end or
    end
end
