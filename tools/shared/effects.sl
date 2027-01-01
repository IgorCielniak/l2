# tools/shared/effects - the stack effects written above words,
# `[*, dst:ptr, src:ptr | int] -> [* | ptr]`, for the tools: where one stands,
# its text on one line, and its items without what a tool does not count
# (`[*, dst:ptr, src:ptr | int] -> [* | ptr]`).
#
#   text len at _ll_effect_above      # start end found
#   text len _ll_one_line             # a new string
#   text len ll_effect_form           # a new string
#
# The compiler's own reader is selfhost/l2s_effect.sl.

import stdlib.sl
import str.sl
import strbuf.sl
import lang/short_circuit.sl
import lang/is.sl

# The line the offset is on (its start, and its end before the newline).
[*, text:ptr, text_len:int | at:int] -> [*, start:int | end:int]
word _ll_line_at
    let a n at in
        at
        while dup 0 > and-if a over + 1 - u8@ 10 != end do 1 - end
        at
        while dup n < and-if a over + u8@ 10 != end do 1 + end
    end
end

# A line of modifiers only (inline, preserve, runtime, priority N).
[*, addr:ptr | len:int] -> [* | bool]
word _ll_modifier_line?
    split_ws 0 0
    let ws i ok in
        ws strlist_len 0 == if ws strlist_free 0 ret end
        1 ok!
        while i ws strlist_len < do
            ws i strlist_get
            let t tn in
                t tn is? ["inline" | "preserve" | "runtime"] if
                    1 i+!
                else
                    t tn "priority" streq i 1 + ws strlist_len < and if
                        ws i 1 + strlist_get parse_int nip if 2 i+! else 0 ok! ws strlist_len i! end
                    else
                        0 ok! ws strlist_len i!
                    end
                end
            end
        end
        ws strlist_free
        ok
    end
end

# Whether the word is one of the list's (split at whitespace; nothing
# allocated: it is asked of every word of a file).
[*, list:ptr, list_len:int, word:ptr | word_len:int] -> [* | bool]
word _ll_word_in?
    0
    let la ln a n i in
        n 0 == if 0 ret end
        while i ln < do
            la i + u8@ 32 <= if
                1 i+!
            else
                i
                while dup ln < and-if la over + u8@ 32 > end do 1 + end
                let e in
                    e i - n == if la i + n a n streq if 1 ret end end
                    e i!
                end
            end
        end
        0
    end
end

# An item without the register an :asm word declares for it (a:rax: a;
# a:float:xmm0: a:float).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word _ll_no_register
    2dup
    while dup 0 > and-if 2dup + 1 - u8@ ':' != end do 1 - end
    nip 1 -
    let a n k in
        k 1 < if a n ret end
        "rax rbx rcx rdx rsi rdi r8 r9 r10 r11 r14 r15 xmm0 xmm1 xmm2 xmm3 xmm4 xmm5 xmm6 xmm7 xmm8 xmm9 xmm10 xmm11 xmm12 xmm13 xmm14 xmm15"
        a k + 1 + n k - 1 - _ll_word_in? if a k else a n end
    end
end

# The effect without the registers of its items (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word _ll_no_registers
    let a n in
        n 16 + strbuf_new 0
        let sb i in
            while i n < do
                # (an item goes up to a blank, a comma or a bracket)
                i
                let j in
                    while j n < and-if " ,|[]()" a j + u8@ index_of_byte 0 < end do 1 j+! end
                    j i > if sb a i + j i - _ll_no_register strbuf_append sb! j i!
                    else sb a i + u8@ strbuf_append_char sb! 1 i+! end
                end
            end
            sb strbuf_detach
        end
    end
end

# An effect written above a word, `[* | int] -> [* | int]` with its return stack's
# (`R: [* | int] -> [*]`) behind it, starts at the offset: where it ends (-1:
# none does).
[*, text:ptr, text_len:int | at:int] -> [* | end:any]
word _ll_effect_at
    let a n at in
        a n at __ll_sides_end
        let stop in
            stop 0 < if -1 ret end
            # (R: [...] or R: ? after it, a comment and lines between)
            a n stop __ll_blank_end
            let i in
                i 2 + n < and-if a i + 2 "R:" streq end not if stop ret end
                a n i 2 + __ll_blank_end i!
                i n < and-if a i + u8@ '?' == end if i 1 + ret end
                a n i __ll_sides_end dup 0 < if drop stop end
            end
        end
    end
end

# Where a side of an effect, `[*, a | b]`, ends (-1: none starts there).
[*, text:ptr, text_len:int | at:int] -> [* | end:any]
word __ll_side_end
    let a n i in
        i n < and-if a i + u8@ '[' == end not if -1 ret end
        a n i 1 + __ll_blank_end i!
        i n < and-if a i + u8@ '*' == end not if -1 ret end
        while i n < do
            a i + u8@
            let c in
                c '#' == if while i n < and-if a i + u8@ 10 != end do 1 i+! end
                elif c '[' == if -1 ret
                elif 1 i+! c ']' == if i ret end
            end
        end
        -1
    end
end

# Where `SIDE -> SIDE || SIDE ...` ends (-1: none starts there).
[*, text:ptr, text_len:int | at:int] -> [* | end:any]
word __ll_sides_end
    let a n at in
        a n at __ll_side_end
        let i in
            i 0 < if -1 ret end
            a n i __ll_blank_end i!
            i 2 + n < and-if a i + 2 "->" streq end not if -1 ret end
            begin
                a n a n i 2 + __ll_blank_end __ll_side_end
                let stop in
                    stop 0 < if -1 ret end
                    a n stop __ll_blank_end i!
                    i 2 + n < and-if a i + 2 "||" streq end not if stop ret end
                end
            again
        end
    end
end

# Past the blanks and comments at the offset.
[*, text:ptr, text_len:int | at:int] -> [* | end:any]
word __ll_blank_end
    let a n i in
        while i n < and-if a i + u8@ dup 32 <= swap '#' == or end do
            a i + u8@ '#' == if
                while i n < and-if a i + u8@ 10 != end do 1 i+! end
            else 1 i+! end
        end
        i
    end
end

# The effect on the lines above the definition whose line the offset is on
# (its modifiers may have lines of their own).
[*, text:ptr, text_len:int | at:int] -> [*, start:int, end:any | found:int]
word _ll_effect_above
    let a n at in
        a n at _ll_line_at drop 0 -1
        let line tries last in
            while line 0 > tries 80 < and do
                a n line 1 - _ll_line_at
                let s e in
                    s line! 1 tries+!
                    a s + e s - __ll_code_part trim
                    let ta tn in
                        last 0 < if
                            tn 0 == if
                                # (a comment may stand between, an empty line too)
                            elif ta tn "]" ends_with? ta tn "?" ends_with? or if e last!
                            elif ta tn _ll_modifier_line? not if 0 0 0 ret end
                        end
                        last 0 >= tn 0 > and if
                            # (a later line may start with a side too)
                            ta u8@ '[' == if a last ta a - _ll_effect_at else -1 end
                            dup 0 < if drop else
                                let stop in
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

# The line without its comment.
[*, line:ptr | len:int] -> [*, line:ptr | len:int]
word __ll_code_part
    2dup '#' index_of_byte dup 0 < if drop else nip end
end

# An effect on one line, without comments, one blank where some may be and two
# before `R:` (a new string).
[*, text:ptr | len:int] -> [*, addr:ptr | len:int]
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
                    sb strbuf_len if sb strbuf_data sb strbuf_len + 1 - u8@ else '[' end
                    let c d l in
                        # (a `|` alone, not in a `T|0`: blanks around it)
                        c '|' == gap l '*' == or d 33 < or d '|' == or and
                        if
                            sb 32 strbuf_append_char c strbuf_append_char sb! 1 i+!
                            d '|' == if sb d strbuf_append_char sb! 1 i+! end
                            1 gap!
                        elif c '-' == d '>' == and if
                            l '(' != if sb 32 strbuf_append_char sb! end
                            sb "->" strbuf_append sb! 2 i+! 1 gap!
                        else
                            l ']' == if
                                c 'R' == if sb "  " strbuf_append sb! else sb 32 strbuf_append_char sb! end
                            else
                                # (none before a comma and a closing bracket, nor after an opening one)
                                l '>' == if c ')' == not
                                elif l is? ['[' | '('] c ']' == or c ')' == or c ',' == or if 0
                                # (a blank behind `R:`)
                                else gap l ',' == or l ':' == c '[' == and or end
                                if sb 32 strbuf_append_char sb! end
                            end
                            sb c strbuf_append_char sb! 1 i+! 0 gap!
                        end
                    end
                end
            end
            sb strbuf_detach
        end
    end
end

# An effect whose items are NAME:TYPE, or :TYPE for a type alone (a new string):
# what reads the items of an effect reads this.
#
#   own T, tmp T    the item without its mark
#   T|OTHER         T
#   (int -> int)    :Quot, ptr(int -> int) :ptr
#   NAME ...        `...`, a side not known
[*, effect:ptr | len:int] -> [*, addr:ptr | len:int]
word ll_effect_form
    let a n in
        n 64 + strbuf_new 0
        let sb i in
            while i n < do
                a i + u8@
                let c in
                    c "[]*,|->?" rot index_of_byte 0 >= if sb c strbuf_append_char sb! 1 i+!
                    elif c 32 <= c '#' == or if sb 32 strbuf_append_char sb! a n i __ll_blank_end i!
                    elif a n i "R:" __ll_text_at? if sb "R:" strbuf_append sb! 2 i+!
                    else sb a n i __ll_form_item i! sb! end
                end
            end
            sb strbuf_detach
        end
    end
end

[*, text:ptr, text_len:int, at:int, word:ptr | word_len:int] -> [* | bool]
word __ll_text_at?
    let a n i w wn in i wn + n <= and-if a i + wn w wn streq end end
end

# Past a word of an item: up to a blank, a comma, a bracket, or a `|` that is not
# that of a `T|0` or `T|Err`.
[*, text:ptr, text_len:int | at:int] -> [* | end:int]
word __ll_item_end
    let a n i in
        while i n < and-if a i + u8@ dup 32 > swap ",[]()" rot index_of_byte 0 < and end do
            a i + u8@ '|' == if i 1 + n < and-if a i + 1 + u8@ dup '0' == swap is? ['A'..'Z'] or end not if i ret end end
            1 i+!
        end
        i
    end
end

# An item of an effect, to the buffer as NAME:TYPE, and past its `in NAME`.
[*, sb:ptr, text:ptr, text_len:int | at:int] -> [*, sb:ptr | end:any]
word __ll_form_item
    2 pick 2 pick let a n in
        __ll_form_marked let j in
            a n j __ll_blank_end let k in
                a n k "in" __ll_text_at? and-if a n k 2 + __ll_blank_end k 2 + > end if a n a n k 2 + __ll_blank_end __ll_item_end j! end
            end
            j
        end
    end
end

[*, sb:ptr, text:ptr, text_len:int | at:int] -> [*, sb:ptr | end:any]
word __ll_form_marked
    let sb a n i in
        a n i __ll_item_end
        # (what is no item goes as it is)
        dup i == if drop sb a i + u8@ strbuf_append_char i 1 + ret end
        let j in
            a i + j i -
            let t tn in
                # (own, tmp: an item may have that name)
                t tn is? ["own" | "tmp"] if
                    a n j __ll_blank_end
                    let k in
                        k n < and-if a k + u8@ ",]|" rot index_of_byte 0 < end
                        if sb a n k __ll_form_marked ret end
                    end
                end
                j n < and-if a j + u8@ '(' == end if
                    # (code, to its closing bracket)
                    0
                    let depth in
                        begin
                            a j + u8@ dup '(' == if 1 depth+! end ')' == if -1 depth+! end
                            1 j+!
                            depth 0 == j n >= or if break end
                        again
                    end
                    tn 0 == if sb ":Quot"
                    elif t tn "ptr" streq if sb ":ptr"
                    elif sb t tn strbuf_append t tn ":" ends_with? if "Quot" else "" end
                    strbuf_append j ret
                end
                # (any number of cells)
                t tn "..." ends_with? if sb "..." strbuf_append j ret end
                a n j __ll_blank_end
                let k in a n k "..." __ll_text_at? if sb "..." strbuf_append k 3 + ret end end
                # (T|OTHER)
                t tn '|' index_of_byte let k in k 0 > if k tn! end end
                # (a type alone, also with its register; a comment's may be a name)
                t tn __ll_type_alone? if sb ":" strbuf_append sb! end
                sb t tn strbuf_append j
            end
        end
    end
end

# The item is a type without a name: a built-in one, or one with a capital first.
[*, item:ptr | len:int] -> [* | bool]
word __ll_type_alone?
    _ll_no_register
    let a n in
        a n ':' index_of_byte 0 >= if 0 ret end
        n 0 > and-if a u8@ is? ['A'..'Z'] end if 1 ret end
        "int float bool str ptr any flag byte" a n _ll_word_in?
    end
end
