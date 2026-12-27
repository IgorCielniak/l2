import stdlib.sl

# Register bodies (-O3) that call words on the stack: while those calls
# run, the arguments' cells are below the caller's (which stay as they
# were), and rbx and r14 are kept for the caller (the word called on the
# stack changes them).  The :asm word returns in the middle, so it is a
# call, not inlined; the words calling it are not inlined either.

[*, a:any | b:any] -> [* | c:any]
:asm mul_on_stack {
    mov rax, [r12]
    add r12, 8
    imul rax, [r12]
    mov [r12], rax
    mov rbx, 12345
    mov r14, 54321
    ret
    mov qword [r12], 0
} ;

[*, a:int, b:int | k:int] -> [* | s:any]
word scaled_sum let a b k in a k mul_on_stack b k mul_on_stack + end end noinline

[*, a:int | b:int] -> [*, any | y:int]
word pair 2dup mul_on_stack -rot + end noinline

[*, int | n:int] -> [* | p:any]
word power 1 swap for over mul_on_stack end nip end noinline

[*, a:int | b:int] -> [* | c:any]
word combo 2dup 3 scaled_sum >r 2dup pair + r> + -rot + + end noinline

# a call on one way only: the other way writes no cells (none read there),
# the cells the call reads are written on its way, the arguments' too
[*, a:int | b:int] -> [* | c:int]
word rare_call over 0 < if 2dup mul_on_stack puti 32 putc end + end noinline

# the cell of a written again before the call: what the call sees is the
# new value
[*, a:int | b:int] -> [* | c:any]
word overwritten dup 0 < if nip 5 swap mul_on_stack 1 + else + end end noinline

# a value kept across several calls in a row, read after the last one
# only, and between some of them
[*, a:int | b:int] -> [* | c:any]
word across_calls
    let a b in
        1 2 mul_on_stack 3 mul_on_stack 4 mul_on_stack
        a + 5 mul_on_stack 6 mul_on_stack b + a +
    end
end noinline

word main
    777 3 4 across_calls puti 32 putc -1 10 across_calls puti 32 putc puti cr
    777 -2 9 rare_call puti 32 putc 2 9 rare_call puti 32 putc puti cr
    777 4 -3 overwritten puti 32 putc 4 3 overwritten puti 32 putc puti cr
    777 3 4 5 scaled_sum puti 32 putc puti cr
    777 6 7 pair puti 32 putc puti 32 putc puti cr
    777 3 4 power puti 32 putc 2 0 power puti 32 putc puti cr
    777 5 -2 combo puti 32 putc puti cr
    0
end
