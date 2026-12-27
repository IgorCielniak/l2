# fault.sl: a stack overflow a program can handle.
#
#   import fault.sl
#   word on-fault                 # [* | sig] -> [*]: save what can be saved
#       drop fault_stack ewrite_buf ecr 1 exit
#   end
#   callback void on-fault(int sig)
#   word main
#       stack_guard ignore                               # an overflow faults
#       SIGSEGV on-fault.cb signal_handle_fault ignore   # and comes here
#
# Without this an overflow ends the program with a line that names the
# stack (the compiler's guard page below each).  stack_guard makes the
# lowest page of each stack inaccessible too, for a program whose start is
# its own (:asm _start); signal_handle_fault runs the
# handler on stacks that have room (process.sl's signal_handle_onstack
# gives it a native stack of its own, but the L2 stacks of the code it
# interrupted, which are full).  Neither costs the program anything while it
# runs.

import stdlib.sl
import linux.sl
import process.sl

#__fault_reserve [*] -> [*]
# Compile time: the address of the handlers' mapping, in .bss.
word __fault_reserve
    "alignb 8\nl2_fault_area: resq 1" ct-output-append-bss
end
immediate compile-only
__fault_reserve

# The mapping: the signals' handlers (a cell each, 65), at 520 the stack
# that overflowed (1 data, 2 return, 3 native, 0 none), from 4096 a data
# stack and a return stack of 64 KiB each.
const FAULT_AREA 135168

#__fault_area [*] -> [* | addr:ptr]
:asm __fault_area [*] -> [* | addr:ptr:rax] { mov rax, [rel l2_fault_area] } ;

#__fault_area! [* | addr:ptr] -> [*]
:asm __fault_area! [* | addr:ptr:rax] -> [*] { mov [rel l2_fault_area], rax } ;

#__fault_static [*] -> [*, data:ptr, data_top:ptr, return:ptr | return_top:ptr]
# The main thread's stacks: their lowest addresses and their tops.
:asm __fault_static [*] -> [*, d:ptr:rax, dt:ptr:rcx, r:ptr:rdx | rt:ptr:rbx] {
    lea rax, [rel dstack]
    lea rcx, [rel dstack_top]
    lea rdx, [rel rstack]
    lea rbx, [rel rstack_top]
}
;

#__fault_regs [*] -> [*, data:ptr | return:ptr]
# The stacks' pointers now.
:asm __fault_regs [*] -> [*, d:ptr:rax | r:ptr:rcx] {
    mov rax, r12
    mov rcx, r13
}
;

#__fault_entry [*] -> [*]
# What the kernel calls for a fault (its address is taken; no word calls
# it): the signal in edi, its siginfo in rsi, the interrupted state in rdx,
# r12 and r13 as they were.  A fault next to one of the stacks' pointers
# is that stack's overflow: the handler then gets the mapping's stacks.
:asm __fault_entry {
    mov rax, [rel l2_fault_area]
    mov qword [rax + 520], 0
    cmp dword [rsi + 8], 0      ; si_code: from kill, not a fault
    jle .go
    cmp edi, 11                 ; SIGSEGV
    jne .go
    mov r8, [rsi + 16]          ; the address
    mov r9, r8
    sub r9, [rdx + 160]         ; from the native stack's pointer
    add r9, 65536
    cmp r9, 131072
    jae .own
    mov qword [rax + 520], 3
    jmp .go
.own:
    lea rcx, [rel l2_c_stacks]  ; the thread's record of its C calls
    cmp qword [rel l2_tls_on], 0
    je .record
    mov rcx, [gs:40]
.record:
    cmp qword [rcx], 0          ; in one: r12 and r13 are C's, and the
    jne .go                     ; handler takes the recorded ones
    mov r9, r8                  ; how far from each pointer
    sub r9, r12
    mov rcx, r9
    neg rcx
    cmovns r9, rcx
    sub r8, r13
    mov rcx, r8
    neg rcx
    cmovns r8, rcx
    mov ecx, 1
    cmp r8, r9
    jae .nearest
    mov r9, r8
    mov ecx, 2
.nearest:
    cmp r9, 65536
    jae .go
    mov [rax + 520], rcx
    lea r12, [rax + 69568]
    lea r13, [rax + 135104]
.go:
    jmp [rax + rdi * 8]
}
;

#signal_handle_fault [*, sig:int | handler:ptr] -> [* | res:int]
# signal_handle for a fault (SIGSEGV, SIGBUS, SIGFPE, SIGILL): the handler
# runs on an alternate signal stack (signal_stack, given to the calling
# thread; threads.sl's threads have one) and, when the fault is the
# overflow of a stack (stack_guard), on L2 stacks with room; fault_stack
# names the stack then.  The handler may end the program, or throw
# (except.sl, after sig_unblock).  0 or a negative errno.
word signal_handle_fault
    let sig handler in
        __fault_area 0 == if
            FAULT_AREA try_alloc dup 0 < if ret end
            __fault_area!
        end
        signal_stack ?ret drop
        __fault_area sig 8 * + handler !
        # (SA_ONSTACK, SA_SIGINFO)
        sig &__fault_entry 134217732 _sig_action_flags
    end
end
must-use

#fault_stack [*] -> [*, addr:ptr | len:int]
# In a signal_handle_fault handler: the stack whose overflow the fault is
# ("data stack", "return stack" or "native stack"), or "" for another
# fault.
word fault_stack
    __fault_area dup if 520 + @ end
    match
        [1] => "data stack"
        [2] => "return stack"
        [3] => "native stack"
        [_] => ""
    end
end

#__fault_page [*, low:ptr | top:ptr] -> [* | page:ptr]
# The page of a stack to give up: its lowest whole one (the cell above the
# next stack's top may be read ahead: not in it), 0 when that leaves less
# than a page of the stack.
word __fault_page
    swap 64 + 4095 + -4096 band
    dup 8192 + rot > if drop 0 end
end

#stack_guard [*] -> [* | res:int]
# Makes the lowest whole page of the main thread's data stack and of its
# return stack inaccessible, so an overflow faults there and overwrites
# nothing (threads.sl's threads have such a page below each stack, as have
# the stacks of a program with the compiler's start).  Of the default 64 KiB each keeps at
# least 56.  Call it early in main, once or again: 0 or a negative errno
# (-22 when a stack is too small, or in use down there now).
word stack_guard
    __fault_static __fault_page -rot __fault_page
    __fault_regs
    let r d dp rp in
        d 0 == r 0 == or if -22 ret end
        dp d >= dp d 4224 + < and rp r >= rp r 4224 + < and or if -22 ret end
        d 4096 PROT_NONE syscall.mprotect ?ret drop
        r 4096 PROT_NONE syscall.mprotect
    end
end
must-use
