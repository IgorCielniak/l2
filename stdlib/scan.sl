# scan - a text taken apart from its front: words, numbers, lines
#
#   "cpu0  1200 -7 rest of it" let s:str in
#       s scan_word s! puts                       # cpu0
#       s scan_int drop s! puti cr                # 1200
#       s scan_int drop s! puti cr                # -7
#       s scan_space puts                         # rest of it
#   end
#
# Each word takes a string and gives what stands at its front and, on top, what
# comes after it, so `s!` moves the cursor on.  Nothing is copied or allocated:
# the parts lie in the text.  This is for the simple texts that programs write
# for each other, a line of columns or of `name: value`.  See also str.sl's
# str_cut (up to a byte), strip_prefix (a text that must stand there) and split;
# bufio.sl for text that is still being read; peg.sl and regex.sl for grammars.
#
# A blank is a space, a tab, a carriage return, a newline or another byte below
# them; a word is what stands between blanks.

import stdlib.sl
import str.sl
import lang/short_circuit.sl
import lang/is.sl

# The text from its first byte that is no blank.
[* | s:str] -> [* | rest:str]
word scan_space
    let s:str in
        0 let i in
            while i s.len < and-if s.ptr i + u8@ ' ' <= end do 1 i+! end
            s.ptr i + s.len i -
        end
    end
end

# The first word ("" when there is none) and what follows it.
[* | s:str] -> [*, word:str | rest:str]
word scan_word
    scan_space let s:str in
        0 let i in
            while i s.len < and-if s.ptr i + u8@ ' ' > end do 1 i+! end
            s.ptr i s.ptr i + s.len i -
        end
    end
end

# The text after its first n words.
[*, s:str | n:int] -> [* | rest:str]
word scan_skip let s:str n in n for s.len 0 == if break end s scan_word s! 2drop end s end end

# The decimal number at the front, behind blanks and with an optional sign, and
# what follows its last digit.  Without one n is 0, the rest is the whole text
# and ok is 0.  More than 64 bits wrap around.
[* | s:str] -> [*, n:int, rest:str | ok:bool]
word scan_int
    let s:str in
        s scan_space 0 0 let t:str minus n in
            t.len if t.ptr u8@ let sign in
                sign is? ['-' | '+'] if sign '-' == minus! t.ptr 1 + t.len 1 - t! end
            end end
            t.len and-if t.ptr u8@ '0' - 10 u< end not if 0 s 0 ret end
            while t.len and-if t.ptr u8@ '0' - 10 u< end do
                n 10 * t.ptr u8@ '0' - + n!
                t.ptr 1 + t.len 1 - t!
            end
            minus if n neg else n end t 1
        end
    end
end
wrapping

# The first line, without its newline (nor a carriage return before it), and
# what follows it.
[* | s:str] -> [*, line:str | rest:str]
word scan_line
    '\n' str_cut drop let line:str rest:str in
        line.len and-if line.ptr line.len + 1 - u8@ '\r' == end if line.ptr line.len 1 - line! end
        line rest
    end
end

# How many bytes stand before the first that is one of stop's (all of them when there
# is none).
[*, s:ptr:rsi, len:int:rcx, stop:ptr:rdi | stop_len:int:rdx] -> [* | n:int:rax]
:asm __scan_head {
    ; a bit for each byte of stop, 256 on the stack
    sub rsp, 32
    pxor xmm0, xmm0
    movdqu [rsp], xmm0
    movdqu [rsp + 16], xmm0
    jmp .mark
.marks:
    movzx eax, byte [rdi + rdx]
    bts [rsp], eax
.mark:
    dec rdx
    jns .marks
    xor eax, eax
.byte:
    cmp rax, rcx
    jge .done
    movzx r8d, byte [rsi + rax]
    mov r9d, r8d
    shr r9d, 5
    mov r9d, [rsp + r9*4]
    bt r9d, r8d
    jc .done
    inc rax
    jmp .byte
.done:
    add rsp, 32
}
;

# What stands before the first byte that is one of stop's, and the rest, that
# byte first (the whole text and "" when there is none).
[*, s:str | stop:str] -> [*, head:str | rest:str]
word scan_until
    let s:str stop:str in
        s stop __scan_head let i in
            s.ptr i s.ptr i + s.len i -
        end
    end
end
