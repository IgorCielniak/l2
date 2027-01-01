# map_guard.sl: mapped files that may be cut shorter while they are read.
#
#   map_guard ignore                       # once, early in main
#   0 size PROT_READ MAP_PRIVATE fd 0 mmap
#   checked ?fail "mmap"                   # except.sl
#   let at in
#       at size map_watch                  # a cut no longer ends the program
#       ...
#       at map_cut? if "the file was cut" eputs end
#       at map_unwatch  at size munmap drop
#   end
#
# When another program makes a mapped file shorter, the pages past its new
# end are gone, and to read one is a SIGBUS, which ends the program.  With
# map_guard the bytes that are gone read as zeros from then on, in a mapping
# watched (map_watch), and map_cut? says that it came to that.  It is for the
# moment between a look at the file's size and the reading: a program still
# compares the size (fstat) before longer work.  A system call that reads
# from the mapping gives -14 (EFAULT) there and no signal.
#
# The mappings watched are the process's (64 at once; one more is left as it
# is), read-only ones; watch and unwatch from one thread at a time.  A SIGBUS
# anywhere else goes to the handler there was before map_guard, so call it
# after signal_handle_fault or tui_init.

import stdlib.sl
import core/linux.sl
import process.sl

const __MG_MAX 64

# Compile time: the table (start, end, cut: 3 cells for each mapping), the
# handler before ours, and the struct for the default action.
[*] -> [*]
word __mg_reserve
    "alignb 8\nl2_map_guard: resq 192\nl2_map_guard_old: resq 1\nl2_map_guard_on: resq 1\nl2_map_guard_dfl: resq 4" ct-output-append-bss
end
immediate compile-only
__mg_reserve

[*] -> [* | table:ptr:rax]
:asm __mg_table { lea rax, [rel l2_map_guard] } ;

[*] -> [* | cell:ptr:rax]
:asm __mg_old { lea rax, [rel l2_map_guard_old] } ;

[*] -> [* | cell:ptr:rax]
:asm __mg_on { lea rax, [rel l2_map_guard_on] } ;

# What the kernel calls for SIGBUS (its address is taken; no word calls it):
# the signal in edi, its siginfo in rsi.  Zero pages from the address to the
# mapping's end, and the instruction runs again.
[*] -> [*]
:asm __mg_entry {
    mov rax, [rsi + 16]         ; the address
    lea r8, [rel l2_map_guard]
    mov ecx, 64
.look:
    cmp rax, [r8]
    jb .next
    cmp rax, [r8 + 8]
    jb .found
.next:
    add r8, 24
    dec ecx
    jnz .look
.other:
    mov rax, [rel l2_map_guard_old]
    cmp rax, 1
    ja .chain
.default:                       ; the default action, when it faults again
    mov eax, 13                 ; rt_sigaction
    mov edi, 7
    lea rsi, [rel l2_map_guard_dfl]
    xor edx, edx
    mov r10d, 8
    syscall
    jmp .done
.chain:
    jmp rax
.found:
    mov qword [r8 + 16], 1
    and rax, -4096
    mov rdi, rax
    mov rsi, [r8 + 8]
    sub rsi, rdi
    mov edx, 1                  ; PROT_READ
    mov r10d, 50                ; MAP_PRIVATE MAP_FIXED MAP_ANONYMOUS
    mov r8, -1
    xor r9d, r9d
    mov eax, 9                  ; mmap
    syscall
    cmp rax, -4095
    jae .default
.done:
}
;

# The SIGBUS handler installed (again: after another took its place).
[*] -> [* | err:Err]
word map_guard
    signal_stack ?ret
    32 alloc
    let act in
        7 0 act 8 syscall.rt_sigaction
        dup 0 >= act @ &__mg_entry != and if __mg_old act @ ! end
        act 32 free
        dup 0 < if ret end drop
    end
    1 __mg_on swap !
    # (SA_ONSTACK, SA_SIGINFO)
    7 &__mg_entry 134217732 _sig_action_flags
end
must-use

# The table's entry of the mapping that starts there (0: an entry not used
# when at is 0), 0 for none.
[* | at:ptr] -> [* | entry:ptr|0]
word __mg_find
    let at in
        __MG_MAX for i in __mg_table i 24 * + dup @ at == if ret end drop end
        0
    end
end

# The mapping is watched: whether there was room for it.
[*, at:ptr | len:int] -> [* | ok:bool]
word map_watch
    let at n in
        0 __mg_find dup 0 == if ret end
        let e in e 16 + 0 ! e 8 + at n + ! e at ! end
        1
    end
end

# No longer (before it is unmapped).
[* | at:ptr] -> [*]
word map_unwatch
    dup 0 == if drop ret end
    __mg_find dup if let e in e 0 ! e 8 + 0 ! end else drop end
end

# Whether bytes of the mapping were gone when they were read.
[* | at:ptr] -> [* | bool]
word map_cut?
    dup 0 == if ret end
    __mg_find dup if 16 + @ end
end
