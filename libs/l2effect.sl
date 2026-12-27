# l2effect - the stack effects written above words, `[dst:ptr src:ptr int -> ptr]`,
# for the tools: where one stands, its text on one line, and its items in the
# form comments have them (`[*, dst:ptr, src:ptr | :int] -> [* | :ptr]`).
#
#   text len at _ll_effect_above      # start end found
#   text len _ll_one_line             # a new string
#   text len ll_effect_form           # a new string
#
# The compiler's own reader is selfhost/l2s_effect.sl.

import stdlib.sl
import str.sl
import strbuf.sl

#_ll_line_at [*, text, text_len | at] -> [*, start | end]
# The line the offset is on (its start, and its end before the newline).
word _ll_line_at
    let a n at in
        at
        while dup 0 > if a over + 1 - u8@ 10 != else 0 end do 1 - end
        at
        while dup n < if a over + u8@ 10 != else 0 end do 1 + end
    end
end

#_ll_modifier_line? [*, addr | len] -> [* | flag]
# A line of modifiers only (inline, preserve, runtime, priority N).
word _ll_modifier_line?
    split_ws 0 0
    with ws i ok in
        ws @ strlist_len 0 == if ws @ strlist_free 0 ret end
        ok 1 !
        while i @ ws @ strlist_len < do
            ws @ i @ strlist_get
            let t tn in
                t tn "inline" streq t tn "preserve" streq or t tn "runtime" streq or if
                    i i @ 1 + !
                else
                    t tn "priority" streq i @ 1 + ws @ strlist_len < and if
                        ws @ i @ 1 + strlist_get parse_int nip if i i @ 2 + ! else ok 0 ! i ws @ strlist_len ! end
                    else
                        ok 0 ! i ws @ strlist_len !
                    end
                end
            end
        end
        ws @ strlist_free
        ok @
    end
end

#_ll_word_in? [*, list, list_len, word | word_len] -> [* | flag]
# Whether the word is one of the list's (split at whitespace; nothing
# allocated: it is asked of every word of a file).
word _ll_word_in?
    0
    let la ln a n i in
        n 0 == if 0 ret end
        while i ln < do
            la i + u8@ 32 <= if
                i 1 + i!
            else
                i
                while dup ln < if la over + u8@ 32 > else 0 end do 1 + end
                let e in
                    e i - n == if la i + n a n streq if 1 ret end end
                    e i!
                end
            end
        end
        0
    end
end

#_ll_no_register [*, addr | len] -> [*, addr | len]
# An item without the register an :asm word declares for it (a:rax: a;
# a:float:xmm0: a:float).
word _ll_no_register
    2dup
    while dup 0 > if 2dup + 1 - u8@ ':' != else 0 end do 1 - end
    nip 1 -
    let a n k in
        k 1 < if a n ret end
        "rax rbx rcx rdx rsi rdi r8 r9 r10 r11 r14 r15 xmm0 xmm1 xmm2 xmm3 xmm4 xmm5 xmm6 xmm7 xmm8 xmm9 xmm10 xmm11 xmm12 xmm13 xmm14 xmm15"
        a k + 1 + n k - 1 - _ll_word_in? if a k else a n end
    end
end

#_ll_effect_at [*, text, text_len | at] -> [* | end]
# An effect written above a word, `[int -> int]` with its return stack's
# (`R:[int -> ]`) behind it, starts at the offset: where it ends (-1: none
# does).
word _ll_effect_at
    let a n at in
        at n < if a at + u8@ '[' == else 0 end not if -1 ret end
        # (a comment's starts with a *)
        at 1 + n < if a at + 1 + u8@ '*' == if -1 ret end end
        0 0 at 0 0
        let depth arrow i stop rpart in
            while i n < do
                a i + u8@
                let c in
                    c '#' == if
                        while i n < if a i + u8@ 10 != else 0 end do i 1 + i! end
                    else
                        c '[' == c '(' == or if depth 1 + depth! end
                        c ']' == c ')' == or if depth 1 - depth! end
                        c '>' == if depth 1 == a i + 1 - u8@ '-' == and if 1 arrow! end end
                        i 1 + i!
                        depth 0 == if
                            arrow not if -1 ret end
                            i stop!
                            rpart if i ret end
                            # (R:[...] or R:? after it, a comment and lines between)
                            a n i __ll_blank_end i!
                            i 2 + n < if a i + 2 "R:" streq else 0 end not if stop ret end
                            a n i 2 + __ll_blank_end i!
                            i n < if a i + u8@ '?' == else 0 end if i 1 + ret end
                            i n < if a i + u8@ '[' == else 0 end not if stop ret end
                            1 rpart! 0 arrow!
                        end
                    end
                end
            end
            -1
        end
    end
end

#__ll_blank_end [*, text, text_len | at] -> [* | end]
# Past the blanks and comments at the offset.
word __ll_blank_end
    let a n i in
        while i n < if a i + u8@ dup 32 <= swap '#' == or else 0 end do
            a i + u8@ '#' == if
                while i n < if a i + u8@ 10 != else 0 end do i 1 + i! end
            else i 1 + i! end
        end
        i
    end
end

#_ll_effect_above [*, text, text_len | at] -> [*, start, end | found]
# The effect on the lines above the definition whose line the offset is on
# (its modifiers may have lines of their own).
word _ll_effect_above
    let a n at in
        a n at _ll_line_at drop 0 -1
        let line tries last in
            while line 0 > tries 80 < and do
                a n line 1 - _ll_line_at
                let s e in
                    s line! tries 1 + tries!
                    a s + e s - __ll_code_part trim
                    let ta tn in
                        last 0 < if
                            tn 0 == if
                                # (a comment may stand between, an empty line too)
                            elif ta tn "]" ends_with? ta tn "?" ends_with? or if e last!
                            elif ta tn _ll_modifier_line? not if 0 0 0 ret end
                        end
                        last 0 >= tn 0 > and if
                            ta u8@ '[' == if
                                a last ta a - _ll_effect_at
                                let stop in
                                    stop 0 < if 0 0 0 ret end
                                    a last stop __ll_blank_end last < if 0 0 0 ret end
                                    ta a - stop 1 ret
                                end
                            end
                        end
                    end
                end
            end
            0 0 0
        end
    end
end

#__ll_code_part [*, line | len] -> [*, line | len]
# The line without its comment.
word __ll_code_part
    2dup '#' index_of_byte dup 0 < if drop else nip end
end

#_ll_one_line [*, text | len] -> [*, addr | len]
# An effect on one line, without comments, one blank where some may be (a new
# string).
word _ll_one_line
    let a n in
        n 8 + strbuf_new 0 0
        let sb i gap in
            while i n < do
                a n i __ll_blank_end
                let j in
                    j i > if 1 gap! end
                    j i!
                end
                i n < if
                    a i + u8@ i 1 + n < if a i + 1 + u8@ else 0 end
                    let c d in
                        c '-' == d '>' == and if
                            sb " ->" strbuf_append sb! i 2 + i! 1 gap!
                        else
                            # (none before a closing bracket, nor after an opening one)
                            sb strbuf_len if sb strbuf_data sb strbuf_len + 1 - u8@ else '[' end
                            let l in
                                c ']' == c ')' == or l '>' != and l '[' == or l '(' == or gap not or
                                not if sb 32 strbuf_append_char sb! end
                            end
                            sb c strbuf_append_char sb! i 1 + i! 0 gap!
                        end
                    end
                end
            end
            sb strbuf_detach
        end
    end
end

#ll_effect_form [*, effect | len] -> [*, addr | len]
# An effect as comments have it,
# (a new string): what reads the items of an effect reads this.
#
#   own T, tmp T    the item without its mark
#   T|OTHER         T
#   (int -> int)    :Quot, ptr(int -> int) :ptr
#   n...            `...`, a side not known
word ll_effect_form
    let a n in
        # (an extern's, `[long x] -> [long]`, has its arrow between two brackets)
        n 1 > if a u8@ '[' == a 1 + u8@ '*' != and else 0 end
        if a n "->" index_of let k in k 0 > if a k '(' index_of_byte 0 >= a k ']' index_of_byte 0 < or else 0 end end else 0 end
        not if a n str_copy ret end
        n 64 + strbuf_new 1
        let sb i in
            "[*" sb -rot strbuf_append sb!
            while i n < do
                a n i __ll_blank_end i!
                i n < if
                    a i + u8@
                    let c in
                        c ']' == if
                            sb __ll_side_top "]" strbuf_append sb!
                            i 1 + n i - 1 - a rot + swap trim
                            let ra rn in
                                ra rn "R:" starts_with? if
                                    ra 2 + rn 2 - trim ll_effect_form
                                    let fa fn in sb "  R: " strbuf_append fa fn strbuf_append sb! fa fn str_free end
                                end
                            end
                            n i!
                        elif c '-' == if
                            sb __ll_side_top "] -> [*" strbuf_append sb! i 2 + i!
                        elif c '|' == a i + 1 + u8@ '|' == and if
                            sb __ll_side_top "] || [*" strbuf_append sb! i 2 + i!
                        else
                            sb a n i __ll_form_item i! sb!
                        end
                    end
                end
            end
            sb strbuf_detach
        end
    end
end

#__ll_side_top [* | sb] -> [* | sb]
# The side's last item is the top of the stack: ` | ` before it.
word __ll_side_top
    let sb in
        sb strbuf_str 2dup ',' last_index_of_byte
        let a n k in
            a n '[' last_index_of_byte k > if sb ret end
            a k + 2 + n k - 2 - str_copy
            let t tn in
                sb k strbuf_truncate " | " strbuf_append t tn strbuf_append t tn str_free
            end
        end
    end
end

#__ll_form_item [*, sb, text, text_len | at] -> [*, sb | end]
# An item of an effect, to the buffer as `, NAME:TYPE`.
word __ll_form_item
    let sb a n i in
        i
        let j in
            while j n < if a j + u8@ dup 32 > swap dup '(' != swap dup ')' != swap ']' != and and and else 0 end do j 1 + j! end
            a i + j i -
            let t tn in
                # (own, tmp)
                t tn "own" streq t tn "tmp" streq or if sb a n a n j __ll_blank_end __ll_form_item ret end
                sb ", " strbuf_append sb!
                j n < if a j + u8@ '(' == else 0 end if
                    # (code, to its closing bracket)
                    0
                    let depth in
                        begin
                            a j + u8@ dup '(' == if depth 1 + depth! end ')' == if depth 1 - depth! end
                            j 1 + j!
                            depth 0 == j n >= or if break end
                        again
                    end
                    tn 0 == if sb ":Quot"
                    elif t tn "ptr" streq if sb ":ptr"
                    else sb t tn strbuf_append t tn ":" ends_with? if "Quot" else "" end end
                    strbuf_append j ret
                end
                t tn "..." ends_with? if sb "..." strbuf_append j ret end
                # (T|OTHER)
                t tn '|' index_of_byte let k in k 0 > if k tn! end end
                # (a type alone, also with its register; a letter and a number are
                # as they are)
                t tn _ll_no_register
                let u un in
                    u un ':' index_of_byte 0 < un 1 == u u8@ dup 'a' >= swap 'z' <= and and not and u un parse_int nip not and
                    if sb ":" strbuf_append sb! end
                end
                sb t tn strbuf_append j
            end
        end
    end
end
