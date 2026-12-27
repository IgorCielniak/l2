# An inline :asm word with labels of its own can be used any number of times
# in a word: each copy after the first has names of its own for them.
import stdlib.sl

# (.turn: in a comment and in a string stays)
[* | a:any:rax] -> [* | z:any:rax]
inline :asm turns {
    mov rcx, 3          ; .turn: three times
.turn:
    add rax, 2
    dec rcx
    jnz .turn
} ;

# The same label's name in another word.
[* | a:any] -> [* | z:any]
inline :asm others {
    mov rax, [r12]
.turn: add rax, 100
    cmp rax, 1000
    jl near .turn
    mov [r12], rax
} ;

# Data, a string with a label's name in it, a label without a colon, an
# escaped name and a label of a label.
[* | k:any] -> [* | c:any]
inline :asm text {
    mov rax, [r12]
    jmp own_label.go
own_label:
    db ".go: 'x' own_label", 0
.wide dq 5
.go:
    lea rcx, [rel own_label]
    movzx eax, byte [rcx + rax]
    add rax, [rel $own_label.wide]
    mov [r12], rax
} ;

:asm place { lea rax, [rel place_mark]
 sub r12, 8
 mov qword [r12], 7
 ret
place_mark:
 dq 9
} ;

# A name it only refers to is another word's.
[*] -> [* | n:int]
inline :asm mark {
    mov rcx, 2
.turn:
    dec rcx
    jnz .turn
    mov rax, [rel place_mark]
    sub r12, 8
    mov [r12], rax
} ;

# Copies in a copy, a loop, the arms of an if and a small word's copies.
[* | a:any] -> [* | z:any]
inline word both turns others turns end
word small turns end

word f
    let n in
        0
        n for r@ turns + r@ both + end
        n 2 > if n turns else n others end +
        n small small +
    end
end

# n put in the program where the immediate word calling it stands.
[* | n:int] -> [*]
word literal
    ct-parser-current swap int>string token-with-lexeme
    list-new swap list-append ct-parser-inject
end compile-only

[* | a:any] -> [* | z:any]
word twice turns turns end

# Copies in code run while the program is compiled.
[*] -> [*]
word at-compile-time 1 twice turns twice literal end
immediate compile-only

# The first copy's labels keep their names.
[*] -> [* | n:int]
:asm outside {
    mov rax, [rel own_label.wide]
    sub r12, 8
    mov [r12], rax
} ;

# Labels of the program's in a word's own body, which is written too (its
# address is taken), and in its copies; code outside reads the data.
[* | n:int] -> [*, p:any | c:any]
inline :asm at_cell {
    lea rcx, [rel cells_at]
    jmp cells_end
cells_at:
    dq 70, 71, 72
.last:
    dq 73
cells_end:
    mov rax, [r12]
    mov [r12], rcx
    sub r12, 8
    mov rax, [rcx + rax*8]
    mov [r12], rax
} ;

:asm cells_outside {
    mov rax, [rel cells_at + 8]
    add rax, [rel cells_at.last]
    sub r12, 8
    mov [r12], rax
} ;

# Its first copy is in a word the program does not use.
[*] -> [* | n:int]
inline :asm gone_mark {
    jmp gone_end
gone_at:
    dq 33
gone_end:
    mov rax, [rel gone_at]
    sub r12, 8
    mov [r12], rax
} ;
word not-used gone_mark gone_mark + end
:asm gone_outside { mov rax, [rel gone_at]
    sub r12, 8
    mov [r12], rax
} ;

word main
    0 at_cell nip puti cr 2 at_cell nip puti cr 3 &at_cell call nip puti cr
    cells_outside puti cr
    gone_mark puti cr gone_outside puti cr
    0 &text call puti cr
    1 turns puti cr
    1 turns turns turns puti cr
    1 others others puti cr
    0 text puti cr 1 text puti cr 6 text puti cr
    place puti mark puti mark puti cr
    3 f puti cr 1 f puti cr
    outside puti cr
    at-compile-time puti cr
    # called too
    5 &turns call puti cr
    0
end
