# threadorder - what --check-threads=order puts into a program
#
#   l2s app.sl --check-threads=order --debug -o app
#   l2 db app
#   (l2db) record order 1:100
#
# With `record order` the debugger changes from one thread to another at system
# calls, locks and atomic words, which it finds in any build.  Two threads that
# change a variable with nothing between them (`n @ 1 + n!`) are never taken apart
# there: a load and a store look like any other instruction.  This build has a
# place to change before each: a counter goes down, and at 0 the program makes a
# system call that no kernel has.  The debugger answers it with the next count,
# from the seed, and lets another thread go on.  Without the debugger the kernel
# refuses the call, and the counter is never at 0 again.
#
# The compiler does the rest (selfhost/l2s_threads.sl): before each call of a word
# that loads or stores, atomic_load, atomic_store and atomic_xchg too, stands
# _tc_turn, and before that of __thread_clone _tc_ask.  Nothing is checked:
# --check-threads does that.

import stdlib.sl
import gvars.sl

global _tc_turns                # so many loads and stores until a thread may change

#_tc_turn [*] -> [*]
:asm _tc_turn {
    dec qword [rel _tc_turns_global]
    jnz .done
    call w__tc_ask
.done:
}
;

#_tc_ask [*] -> [*]
# The debugger is asked for the next count.
:asm _tc_ask {
    push rax
    push rcx
    push r11
    mov eax, 19506              ; (TURN_CALL of tools/l2db_rthreads.sl)
    syscall
    test rax, rax
    jg .told
    mov rax, 0x4000000000000000
.told:
    mov [rel _tc_turns_global], rax
    pop r11
    pop rcx
    pop rax
}
;
