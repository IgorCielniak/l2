# prepared - a start that is already finished
#
#   global primes                       # a table that takes its time to make
#   [*] -> [*]
#   word make-primes 1000000 sieve primes ! end prepared
#
#   word main primes @ 17 prime? puti 0 end
#
# What a word marked `prepared` does is done while the program is compiled, and the memory
# it changed is saved in the executable: its globals, tables and variables, and what it
# took with halloc, alloc, an arena or mmap.  main finds all of it in place.  The words
# ([*] -> [*], any number) run in the order they are written, before main and after nothing
# else of the program.
#
# The saved memory is the program's own: it can be changed, made larger and freed like any.
# Pages of it that the program does not touch are never read from the disk.
#
# How it is done: the program is built, started, and stopped when those words are done; its
# memory is then written into the executable, for the place it was at.  This is done twice, to
# find what is not the same each time.  A --pie program is elsewhere each time it runs: the
# numbers that moved along with it are addresses, and get a relocation.
#
# Some things cannot be saved, and each is an error that says what it was: a file that is
# still open, another process or thread, the time, random numbers, the environment and the
# arguments, signal handlers, and what depends on where the memory is (a hash of an address).
# Files may be read: what was in them then is what the program has, and it is compiled again
# each time (the build cache is not used).  What the words print is seen when it is compiled.
#
# What a C library remembers is its own and stays behind: C functions that keep something
# (malloc is one, and is refused) are not for these words.
#
# It is for executables of this machine's kind.  Where the program is run without one being
# written (--ct-run-main, an eval) the words run at its start.

import ../core/core.sl
import ../core/mem.sl
import ../core/io.sl
import gvars.sl
import ct_store.sl
import meta.sl

const _PREP_MARK 0x50524550     # the number of the system call that tells the compiler where it is (there is none)

# ---- In the program ------------------------------------------------------------------------

global __prep_done              # 1: saved, the words have run

[*] -> [* | done:int]
word _prep-done? __prep_done @ end

# Says that the words begin (1) or are done (2) or which one is next (3 and on), and where the data stack is.
[* | what:int] -> [*]
:asm _prep-say {
    mov rdx, [r12]
    add r12, 8
    lea rdi, [rel dstack]
    lea rsi, [rel dstack_top]
    mov eax, 0x50524550
    push r11
    push rcx
    syscall
    pop rcx
    pop r11
} ;

[*] -> [*]
word _prep-mark-done 1 __prep_done! end

# ---- While it is compiled -------------------------------------------------------------------

# A string of compile-time code as two cells.
[*, a:ptr:rdi, n:int:rsi | to:ptr:rdx] -> [*]
:asm _prep-put-text {
    mov [rdx], rdi
    mov [rdx + 8], rsi
} ;

# Runs this compiler with the arguments; what it writes to its descriptor 3 comes into said (4096 bytes),
# len of them.  The status is wait4's.
[*, args:ptr:rdi, environment:ptr:rsi | said:ptr:rdx] -> [*, len:int:rax | status:int:rdx]
:asm _prep-run {
    push rbx
    push rbp
    push r12
    push r13
    push r14
    sub rsp, 16
    mov r12, rdi
    mov r13, rsi
    mov rbx, rdx
    mov eax, 22                 ; pipe
    mov rdi, rsp
    syscall
    mov eax, 57                 ; fork
    syscall
    test rax, rax
    jnz .parent
    mov eax, 157                ; prctl: it ends with the compiler
    mov edi, 1
    mov esi, 9
    syscall
    mov eax, 33                 ; dup2
    mov edi, [rsp + 4]
    mov esi, 1000
    syscall
    mov eax, 3                  ; close
    mov edi, [rsp]
    syscall
    mov eax, 3
    mov edi, [rsp + 4]
    syscall
    mov eax, 33
    mov edi, 1000
    mov esi, 3
    syscall
    mov eax, 3
    mov edi, 1000
    syscall
    mov eax, 2                  ; open: what it says of itself is not shown
    lea rdi, [rel .null]
    mov esi, 1
    xor edx, edx
    syscall
    mov edi, eax
    mov esi, 1
    mov eax, 33
    syscall
    mov eax, 59                 ; execve
    lea rdi, [rel .self]
    mov rsi, r12
    mov rdx, r13
    syscall
    mov edi, 127
    mov eax, 60
    syscall
.parent:
    mov rbp, rax
    mov eax, 3
    mov edi, [rsp + 4]
    syscall
    xor r14, r14
.read:
    xor eax, eax
    mov edi, [rsp]
    lea rsi, [rbx + r14]
    mov edx, 4096
    sub rdx, r14
    syscall
    cmp rax, -4
    je .read
    test rax, rax
    jle .done
    add r14, rax
    jmp .read
.done:
    mov eax, 3
    mov edi, [rsp]
    syscall
.wait:
    mov eax, 61                 ; wait4
    mov rdi, rbp
    lea rsi, [rsp + 8]
    xor edx, edx
    xor r10d, r10d
    syscall
    cmp rax, -4
    je .wait
    mov rax, r14
    mov edx, [rsp + 8]
    add rsp, 16
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    jmp .end
.self: db "/proc/self/exe", 0
.null: db "/dev/null", 0
.end:
} ;

# The directory of this file, with a / at the end.
[*] -> [* | dir:any]
word _prep-here
    "_prep-save" ct-def-find ct-def-place source-origin-path dup string-length let path n in
        while path n 1 - n string-slice "/" string-equal? not do -1 n+! end
        path 0 n string-slice
    end
end
compile-only

# The program's memory saved in its file: "", or the number of a word, a tab and why it cannot be.
[* | program:any] -> [* | why:any]
word _prep-save
    5000 alloc let program room in
        list-new "l2s" list-append _prep-here "../meta/save_start.sl" string-append list-append "--script" list-append "--" list-append program list-append let args in
            args list-length for i in
                args i list-get "\0" string-append room 4900 + _prep-put-text
                room i 8 * + 4200 + room 4900 + @ !
            end
            room args list-length 8 * + 4200 + 0 !
        end
        room 4200 + envp room _prep-run let len status in
            # (none is left that would do at its start what was to be done by now)
            status if room 4232 + @ as ptr syscall.unlink drop end
            room len cells>string
            len 0 == status 0 != and if drop "0\twhat saves them did not run" end
        end
        room 5000 free
    end
end
compile-only

# ---- The mark ----------------------------------------------------------------------------------------

# After the end of a word: it runs while the program is compiled.
[* | h:any] -> [*]
word _prep-marked
    let h in
        "prepared.words" dup list-new ct-store-get-or h ct-def-name list-append ct-store-set
    end
end
compile-only

# program.parsed, once: the word that runs them all.
[* | event:any] -> [*]
word _prep-parsed
    drop
    "prepared.made" ct-store-has? if ret end
    "prepared.words" list-new ct-store-get-or let words in
        words list-length 0 == if ret end
        "prepared.made" 1 ct-store-set
        "[*] -> [*]\nword _prep-start\n    _prep-done? if ret end\n    1 _prep-say\n" let text in
            words list-length for i in text "    " string-append i 3 + int>string string-append " _prep-say " string-append words i list-get string-append "\n" string-append text! end
            text "    _prep-mark-done\n    2 _prep-say\nend\n" string-append ct-program-add-source
        end
    end
end
compile-only

[* | event:any] -> [*]
word _prep-checked drop "prepared.made" ct-store-has? if "_prep-start" ct-program-at-start end end
compile-only

# program.emitted: the old program goes, for a new one to be written also when nothing it is made from
# has changed.  The words may read a file, and that may have.
[* | event:any] -> [*]
word _prep-emitted
    "prepared.made" ct-store-has? not if drop ret end
    dup "last" event-payload-get drop if drop ret end
    "artifact" event-payload-get if
        "\0" string-append 16 alloc let path room in
            path room _prep-put-text room @ as ptr syscall.unlink drop room 16 free
        end
    else drop end
end
compile-only

# program.built: what they made goes into it.
[* | event:any] -> [*]
word _prep-built
    "prepared.made" ct-store-has? not if drop ret end
    "artifact" event-payload-get drop _prep-save let why in
        why string-length 0 == if ret end
        0 while why over dup 1 + string-slice "\t" string-equal? not do 1 + end let tab in
            why 0 tab string-slice try-string>int drop let i in
                "error" "prepared" "ct_diagnostic" nil
                i if "what this word does cannot be saved: " else "what the words marked `prepared` did cannot be saved: " end why tab 1 + why string-length string-slice string-append
                "prepared.words" list-new ct-store-get-or i 1 - 0 max list-get ct-def-find ct-def-place list-new diagnostic-new ct-diagnostic-raise
            end
        end
    end
end
compile-only

[*] -> [*]
word _prep-init
    "prepared" "_prep-marked" "suffix" list-new "word" list-append ct-modifier-define
    "program.parsed" "_prep-parsed" nil ct-event-subscribe drop
    "program.checked" "_prep-checked" nil ct-event-subscribe drop
    "program.emitted" "_prep-emitted" nil ct-event-subscribe drop
    "program.built" "_prep-built" nil ct-event-subscribe drop
end
compile-only
compile-time _prep-init
