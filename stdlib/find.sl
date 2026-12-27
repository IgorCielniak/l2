# find - finds the words, and the short programs of two or three, that do what
# an example says: `3 4 -> 7`
#
# This is the part of `l2 find` that runs in the program it builds: the plugin
# (plugins/find.sl) lists the words that can do no harm (find_words), and
# find_main reads the examples, tries the words and prints those that fit.
# See docs/reference/find.md.
#
# The words run in a child process.  What it found is in memory shared with
# the parent: the values each step gives (a state), and where the search is.
# So when a word ends the child, the next child goes on after that try; most
# failures cost less, as a signal's handler goes back to the search.
#
# A state is what one program leaves for each of the examples.  The search
# goes from the examples' inputs, a word at a time; a state met before is
# not kept again, so that each has the simplest program that gives it.
#
# What fits the examples may fit them by accident.  So each program that is found
# runs twice, the second time in other memory (other addresses, lists with more
# room): one that then does something else is left out.  Then it gets values
# changed a little (_find_vary), and the programs that do not agree on those are
# shown apart.
#
# The child cannot do harm: a seccomp filter leaves it the system calls for
# its own memory; any other ends the try.  A text or a list given to a word is a copy,
# with a page after it that no access is allowed to.

import stdlib.sl
import linux.sl
import mem.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import quot.sl
import float.sl
import process.sl
import time.sl
import fs.sl

const _FD_EXAMPLES 16           # the most examples
const _FD_VALUES 6              # the most values a state has
const _FD_TEXT 4096             # the most bytes of a text, and cells of a list times 8
const _FD_BLOBS 0x10000000      # the bytes for the states' values
const _FD_STATES 400000
const _FD_HITS 4000
const _FD_BUCKETS 0x100000
const _FD_PAGE 4096

const _FD_WORD 0
const _FD_CONST 1
const _FD_STACK 2               # a stack word, done here

const _FD_VARIED 14             # the most changed examples a program is tried on
const _FD_SLOT 0x2000           # the bytes for what a program makes of one of them

# what became of a program on a changed example
const _FD_UNKNOWN 0             # not tried
const _FD_GAVE 1
const _FD_CRASHED 2
const _FD_NOTHING 3             # it left something that is no value
const _FD_SLOW 4                # it was stopped

const _FD_AGAIN 91              # how the child ends itself
const _FD_DONE 92

# A word, a constant or a stack word to try.
struct FindStep
    field kind int
    field name ptr
    field name_len int
    field addr ptr
    # (a letter for each input: i an integer, f a float, s a text, two cells, l a list,
    # a the address of cells and their count, b as s or as a, d a dyn_arr.sl's)
    field takes ptr
    field takes_len int
    field leaves ptr            # the same for what it leaves; alternatives are separated by a |
    field leaves_len int
    field module ptr
    field module_len int
    field effect ptr
    field effect_len int
    field about ptr
    field about_len int
    field used int              # how many words call it
    field basic int             # tried in the middle of a program too
    field cost int
    field flag int              # it leaves a flag
    field value ptr             # where a constant's value is
    field what int              # which stack word
end

# What a program leaves.
struct FindState
    field at int                # its values, in the blobs
    field size int
    field types int             # a letter each, the lowest byte the first
    field count int
    field depends int           # a bit for each value that comes from an input
    field parent int
    field step int
    field cost int
    field next int              # in its bucket (-1: none)
    field hash int
end

struct FindHit
    field state int             # what the last step is given
    field step int
    field cost int
    field in_place int
    field checked int           # 0: not yet, 1: it does it again, 2: it does not
end

# What a program made of a changed example (after it the values, each as
# _find_size has it).
struct FindSlot
    field how int               # _FD_UNKNOWN ...
    field types int
    field count int
    field size int
end

# A program that is shown.
struct FindFound
    field path ptr              # its steps (dyn_arr.sl)
    field text ptr
    field text_len int
    field first int             # its slots: this one and those after it
    field group int
end

# Shared with the child.
struct FindShared
    field states_n int
    field blob_n int
    field hits_n int
    field state int             # where the search is
    field step int
    field tries int
    field confirmed int         # the program run alone did it: 1 once, 2 in other memory too
    field at int                # the changed example it goes on with
    field full int
end

struct Find
    field sh FindShared*
    field states FindState*
    field blobs ptr
    field hits FindHit*
    field buckets ptr           # shared: the first state of each, + 1
    field bad ptr               # shared, a byte for each step: how often it ended a child
    field steps ptr             # dyn_arr.sl
    field examples int
    field goal_types int
    field goal_count int
    field goal ptr              # a cell for each example and value: where it is
    field top ptr               # of the words' data stack
    field bufs ptr              # a buffer for each value a word takes
    field out ptr               # what a word left, for all examples
    field out_n int
    field vals ptr              # the state tried: where each example's values are
    field new ptr               # the state it gives
    field in ptr                # the examples' inputs
    field got_types int
    field got_count int
    field got_depends int
    field left_types int        # what the word left, for the first example
    field left_count int
    field types int             # the state tried
    field count int
    field depends int
    field low int               # how many of its first values are the goal's
    field ex int                # the example being run
    field now FindStep*
    field single int            # confirming a hit
    field elsewhere int         # its second run, in other memory
    field varying int           # its runs on the changed examples
    field varied ptr            # those: cells as f.goal@
    field varied_n int
    field slots ptr             # shared: what became of them
    field first int             # the first slot of the program run
    field told int              # how to choose was said
    field asked ptr             # the examples as they were typed
    field asked_len int
    field until int             # when the time is over
    field cpu int               # the memory a child began with
    # the pass
    field from int              # its states
    field to int
    field basic int             # only the steps tried in the middle of a program
    field goal_only int         # nothing new is kept
    # the options
    field seconds int
    field most int              # the most steps of a program
    field show int              # how many are shown
end

global _find
global _find_in                 # in a word (the signal handler's)
global _find_ticks              # the timer's, since the word began
sized_global _find_regs 64

#_find_f [*] -> [* | f:Find]
word _find_f _find @ as Find end

# ---------------------------------------------------------------------------
#  What is near the machine
# ---------------------------------------------------------------------------

#_find_call [*, fn:ptr | sp:ptr] -> [*, sp:ptr | sig:int]  R: [*] -> [*]
# Calls the word with sp as its data stack pointer: the pointer after it, and 0, or
# the signal that ended it.
:asm _find_call {
    mov rsi, [r12]
    mov rax, [r12 + 8]
    push rbp
    push rbx
    push r14
    push r15
    lea rcx, [rel _find_regs_global]
    mov [rcx], rsp
    mov [rcx + 8], r12
    mov [rcx + 16], r13
    stmxcsr [rcx + 24]
    lea rdx, [rel .stopped]
    mov [rcx + 32], rdx
    mov qword [rel _find_ticks_global], 0
    mov qword [rel _find_in_global], 1
    mov r12, rsi
    call rax
    mov qword [rel _find_in_global], 0
    mov rsi, r12
    xor edi, edi
    jmp .back
.stopped:
    xor esi, esi
.back:
    cld
    lea rcx, [rel _find_regs_global]
    mov rsp, [rcx]
    mov r12, [rcx + 8]
    mov r13, [rcx + 16]
    ldmxcsr [rcx + 24]
    pop r15
    pop r14
    pop rbx
    pop rbp
    mov [r12 + 8], rsi
    mov [r12], rdi
}
;

#_find_on_signal [*] -> [*, handler:ptr | restorer:ptr]
# The signal handler: from a word back to _find_call.  The timer's signal does
# so when it is the third since the word began.
:asm _find_on_signal {
    lea rax, [rel .handler]
    lea rcx, [rel .restorer]
    sub r12, 16
    mov [r12 + 8], rax
    mov [r12], rcx
    jmp .end
.handler:
    cmp qword [rel _find_in_global], 0
    je .outside
    cmp edi, 26
    jne .leave
    inc qword [rel _find_ticks_global]
    cmp qword [rel _find_ticks_global], 3
    jb .return
.leave:
    mov qword [rel _find_in_global], 0
    movsxd rdi, edi
    lea rcx, [rel _find_regs_global]
    mov rsp, [rcx]
    jmp [rcx + 32]
.outside:
    cmp edi, 26
    je .return
    ; (a mistake of the search itself: the child ends)
    mov edi, 91
    mov eax, 231
    syscall
.return:
    ret
.restorer:
    mov eax, 15
    syscall
.end:
}
;

#_find_signals [*] -> [*]
# The handler for the signals of a crash, of a refused system call and of the timer.
word _find_signals
    64 halloc _find_on_signal let act handler restorer in
        act handler !
        # (SA_SIGINFO, SA_ONSTACK, SA_RESTORER, SA_NODEFER)
        act 8 + 0x4c000004 !
        act 16 + restorer !
        act 24 + 0 !
        7 for i in
            i match [0] => 11 [1] => 7 [2] => 8 [3] => 4 [4] => 5 [5] => 31 [_] => 26 end
            act 0 8 syscall.rt_sigaction ignore
        end
    end
    # (a stack for it: a word may have used up its own)
    24 halloc 0 0x10000 3 0x22 -1 0 mmap let ss at in
        ss at ! ss 8 + 0 ! ss 16 + 0x10000 !
        ss 0 syscall.sigaltstack ignore
    end
    # (ITIMER_VIRTUAL: every 20 ms of the child's own time)
    32 halloc let it in
        it 0 ! it 8 + 20000 ! it 16 + 0 ! it 24 + 20000 !
        1 it 0 syscall.setitimer ignore
    end
end

#_find_bpf [*, sb:ptr, code:int, jt:int, jf:int | k:int] -> [* | sb:ptr]
# One instruction of the filter.
word _find_bpf
    let sb code jt jf k in
        sb code 2 strbuf_append_le jt 1 strbuf_append_le jf 1 strbuf_append_le k 4 strbuf_append_le
    end
end

#_find_allow [*, sb:ptr | nr:int] -> [* | sb:ptr]
# The system call is allowed.
word _find_allow
    let sb nr in sb 0x15 0 1 nr _find_bpf 6 0 0 0x7fff0000 _find_bpf end
end

#_find_sandbox [*] -> [* | res:int]
# From here on no system call but those for the process's own memory: 0, or a negative
# errno when the kernel has no filters.
word _find_sandbox
    256 strbuf_new let sb in
        # (another architecture's calls: no)
        sb 0x20 0 0 4 _find_bpf 0x15 1 0 0xc000003e _find_bpf 6 0 0 0x00030000 _find_bpf 0x20 0 0 0 _find_bpf
        # (munmap, brk, rt_sigreturn, mremap, madvise, getrusage)
        11 _find_allow 12 _find_allow 15 _find_allow 25 _find_allow 28 _find_allow 98 _find_allow
        # (mmap: only of no file, private)
        0x15 0 4 9 _find_bpf 0x20 0 0 40 _find_bpf 0x54 0 0 0x23 _find_bpf 0x15 0 7 0x22 _find_bpf 6 0 0 0x7fff0000 _find_bpf
        # (exit_group: only as the search itself ends)
        0x15 0 5 231 _find_bpf 0x20 0 0 16 _find_bpf 0x15 1 0 _FD_AGAIN _find_bpf 0x15 0 2 _FD_DONE _find_bpf
        6 0 0 0x7fff0000 _find_bpf 0 0 0 0 _find_bpf
        6 0 0 0x00030000 _find_bpf drop
        16 halloc let prog in
            prog sb strbuf_len 8 / !
            prog 8 + sb strbuf_data !
            # (PR_SET_NO_NEW_PRIVS, PR_SET_SECCOMP)
            38 1 0 0 0 syscall.prctl ?ret drop
            22 2 prog 0 0 syscall.prctl
        end
    end
end

#_find_end [* | status:int] -> [*]
# Ends the child.
:asm _find_end [* | status:int:rdi] -> [*] {
    mov eax, 231
    syscall
}
;
noreturn

# ---------------------------------------------------------------------------
#  Values
# ---------------------------------------------------------------------------
#
# A value is a type (a letter) and where it is: i and f a cell; s a length and
# the bytes; l a count and the cells.

#_find_size [*, type:int | at:ptr] -> [* | bytes:int]
# How much room it takes, a multiple of 8.
word _find_size
    let t p in
        t 's' == if p @ 7 + 8 / 8 * 8 + elif t 'l' == if p @ 8 * 8 + else 8 end
    end
end

#_find_type [*, types:int | i:int] -> [* | type:int]
word _find_type 8 * shr 255 band end

#_find_same? [*, type:int, a:ptr | b:ptr] -> [* | flag:flag]
# Whether the values are the same (floats: up to the last digits).
word _find_same?
    let t a b in
        t 'f' == if
            a @ b @ == if 1 ret end
            a @ as float b @ as float let x:float y:float in
                x y f- fabs x fabs y fabs fmax 0.000000000001 f* f<=
            end
        else t a _find_size let n in t b _find_size n == if a n b n streq else 0 end end end
    end
end

#_find_val [*, f:Find, example:int | i:int] -> [* | at:ptr]
# Where value i of the state tried is.
word _find_val let f:Find ex i in f.vals@ ex _FD_VALUES * i + 8 * + @ end end

# ---------------------------------------------------------------------------
#  One try
# ---------------------------------------------------------------------------

#_find_buf [*, f:Find | i:int] -> [* | end:ptr]
# The end of buffer i, where the page no access is allowed to begins.
word _find_buf let f:Find i in f.bufs@ i 1 + _FD_TEXT _FD_PAGE 2 * + * + _FD_PAGE - end end

#_find_place [*, f:Find | i:int] -> [* | end:ptr]
# Where the text or the list in buffer i ends: at that page, or some bytes before it.
word _find_place let f:Find i in f i _find_buf f.elsewhere@ if 48 - end end end

#_find_pair? [* | letter:int] -> [* | flag:flag]
# An address and a length.
word _find_pair? let l in l 's' == l 'a' == or l 'b' == or end end

#_find_cells [*, letters:ptr, n:int | i:int] -> [* | cells:int]
# The cells a side takes: a text is two.  (Up to a |, from i on.)
word _find_cells
    0 let a n i c in
        while i n < if a i + u8@ '|' != else 0 end do
            a i + u8@ _find_pair? if 2 else 1 end c + c!
            i 1 + i!
        end
        c
    end
end

#_find_push [*, f:Find, letter:int, type:int, at:ptr, buf:int | sp:ptr] -> [* | sp:ptr]
# The value on the word's stack, a text or a list as a copy.
word _find_push
    let f:Find letter t p k sp in
        t 's' == if
            # (the NUL a literal has after it is there too)
            f k _find_place p @ - 1 - let to in
                to p 8 + p @ memcpy 2drop to p @ + 0 u8!
                sp 8 - to ! sp 16 - p @ ! sp 16 -
            end
        elif t 'l' == if
            f k _find_place p @ 8 * - 8 - let to in
                to p p @ 8 * 8 + memcpy 2drop
                letter 'd' == if sp 8 - p arr>da f.elsewhere@ if p @ 3 * 5 + da_reserve end ! sp 8 -
                elif letter 'l' != if sp 8 - to 8 + ! sp 16 - p @ ! sp 16 - else sp 8 - to ! sp 8 - end
            end
        else sp 8 - p @ ! sp 8 - end
    end
end

#_find_fits? [*, letter:int | type:int] -> [* | flag:flag]
# A word that takes the letter can have a value of the type.
word _find_fits?
    let l t in l t == l 'a' == l 'd' == or t 'l' == and or l 'b' == t 's' == t 'l' == or and or end
end

#_find_goal_cells [* | f:Find] -> [* | n:int]
# How many cells the goal has; for a changed example the list that is given in its
# place, when the two had as many.
word _find_goal_cells
    let f:Find in
        f.goal@ f.ex@ _FD_VALUES * 8 * + @ @ let n in
            f.varying@ if
                f _find_state0 let types count in
                    count for i in
                        types i _find_type 'l' == if f.in@ i 8 * + @ @ n == else 0 end if
                            f.varied@ f.sh@ FindShared.at@ 1 - _FD_VALUES * i + 8 * + @ @ ret
                        end
                    end
                end
            end
            n
        end
    end
end

#_find_take [*, f:Find | sp:ptr] -> [* | ok:flag]
# What the word left, from sp to f.top@, as values of the types it says:
# f.new@'s for the example, and f.got_types@.  (It runs as a word does: what it left may
# be no address.)
word _find_take
    let f:Find sp in
        f.now@ let s:FindStep in
            f.top@ sp - 8 / s.leaves@ s.leaves_len@ 0 let cells a n i in
                # (the alternative with that many)
                begin
                    a n i _find_cells cells == if break end
                    while i n < if a i + u8@ '|' != else 0 end do i 1 + i! end
                    i n >= if 0 ret end
                    i 1 + i!
                again
                0 f.top@ 8 - 0 let types p k in
                    while i n < if a i + u8@ '|' != else 0 end do
                        a i + u8@ let l in
                            f.out@ f.out_n@ + let to in
                                l 'a' == if
                                    p 8 - @ let m in
                                        m 0 < m _FD_TEXT 8 / >= or p @ 7 band or if 0 ret end
                                        to m ! to 8 + p @ m 8 * memcpy 2drop
                                    end
                                    p 16 - p! 'l' l!
                                elif l 's' == l 'b' == or if
                                    's' l!
                                    p 8 - @ let m in
                                        m 0 < m _FD_TEXT > or if 0 ret end
                                        to m !
                                        m 0 > if to m 8 / 8 * + 8 + 0 ! to 8 + p @ m memcpy 2drop end
                                    end
                                    p 16 - p!
                                elif l 'd' == if
                                    p @ p 8 - p! let from in
                                        from 7 band from 4096 < or if 0 ret end
                                        from @ let m in
                                            m 0 < m _FD_TEXT 8 / >= or if 0 ret end
                                            to m ! to 8 + from da_data m 8 * memcpy 2drop
                                        end
                                    end
                                    'l' l!
                                elif l 'l' == l 'q' == or if
                                    p @ p 8 - p! let from in
                                        from 7 band from 4096 < or if 0 ret end
                                        # (q: the cells of a list without their count, compared with the goal's)
                                        l 'q' == if
                                            f.goal_count@ 1 == f.goal_types@ 'l' == and not if 0 ret end
                                            f _find_goal_cells to over !
                                            to 8 + from rot 8 * memcpy 2drop
                                        else
                                            from @ let m in
                                                m 0 < m _FD_TEXT 8 / > or if 0 ret end
                                                to from m 8 * 8 + memcpy 2drop
                                            end
                                        end
                                    end
                                    'l' l!
                                elif l 'i' == l 'f' == or if to p @ ! p 8 - p!
                                else 0 ret end
                                f.new@ f.ex@ _FD_VALUES * f.got_count@ + k + 8 * + to !
                                f.out_n@ l to _find_size + f.out_n!
                                types l k 8 * shl bor types!
                                k 1 + k!
                                k f.got_count@ + _FD_VALUES > if 0 ret end
                            end
                        end
                        i 1 + i!
                    end
                    # (the same for each example)
                    f.ex@ 0 == if types f.left_types! k f.left_count! 1
                    else types f.left_types@ == k f.left_count@ == and end
                end
            end
        end
    end
end

#_find_nip [* | f:Find] -> [* | ok:flag]
# A text on top becomes its length; of two values that are none, the second goes.
word _find_nip
    let f:Find in
        f.count@ 1 - f.types@ let k t in
            t k _find_type 's' == let text in
                text not if
                    k 0 == if 0 ret end
                    t k 1 - _find_type 's' == if 0 ret end
                    k 1 - k!
                end
                f.examples@ for ex in
                    f.new@ ex _FD_VALUES * 8 * + let to in
                        k for i in to i 8 * + f ex i _find_val ! end
                        # (a text's length is its first cell)
                        to k 8 * + f ex k text if else 1 + end _find_val !
                    end
                end
                t 1 k 8 * shl 1 - band text if 'i' else t k 1 + _find_type end k 8 * shl bor f.got_types!
                f.depends@ let d in d 1 k shl 1 - band d k text if else 1 + end shr 1 band k shl bor f.got_depends! end
                k 1 + f.got_count!
                1
            end
        end
    end
end

#_find_turn [*, f:Find, a:int, b:int | c:int] -> [* | ok:flag]
# rot and -rot: the three top values, none a text, in another order (each by its place from
# the top).
word _find_turn
    let f:Find a b c in
        f.count@ f.types@ f.depends@ let n t d in
            n 3 < if 0 ret end
            3 for i in t n 1 - i - _find_type 's' == if 0 ret end end
            f.examples@ for ex in
                f.new@ ex _FD_VALUES * 8 * + let to in
                    n 3 - for i in to i 8 * + f ex i _find_val ! end
                    to n 3 - 8 * + f ex n a - _find_val !
                    to n 2 - 8 * + f ex n b - _find_val !
                    to n 1 - 8 * + f ex n c - _find_val !
                end
            end
            t 1 n 3 - 8 * shl 1 - band t n a - _find_type n 3 - 8 * shl bor
            t n b - _find_type n 2 - 8 * shl bor t n c - _find_type n 1 - 8 * shl bor f.got_types!
            d 1 n 3 - shl 1 - band d n a - shr 1 band n 3 - shl bor
            d n b - shr 1 band n 2 - shl bor d n c - shr 1 band n 1 - shl bor f.got_depends!
            n f.got_count!
            1
        end
    end
end

#_find_stack_step [*, f:Find | what:int] -> [* | ok:flag]
# dup, swap, drop, over or nip, on values.  (nip of a text is its length.)
word _find_stack_step
    let f:Find what in
        f.count@ let n in
            what match [0] => 1 [1] => 2 [2] => 1 [3] => 2 [_] => 1 end n > if 0 ret end
            what 4 == if f _find_nip ret end
            what 5 == if f 2 1 3 _find_turn ret end
            what 6 == if f 1 3 2 _find_turn ret end
            f.examples@ for ex in
                f.new@ ex _FD_VALUES * 8 * + let to in
                    n for i in to i 8 * + f ex i _find_val ! end
                    what match
                        [0] => to n 8 * + f ex n 1 - _find_val !
                        [1] => to n 1 - 8 * + f ex n 2 - _find_val ! to n 2 - 8 * + f ex n 1 - _find_val !
                        [2] => 0 drop
                        [_] => to n 8 * + f ex n 2 - _find_val !
                    end
                end
            end
            f.types@ f.depends@ let t d in
                n 1 - 8 * let at in
                    what match
                        [0] =>
                            t t n 1 - _find_type n 8 * shl bor f.got_types!
                            d d n 1 - shr 1 band n shl bor f.got_depends! n 1 + f.got_count!
                        [1] =>
                            t n 1 - _find_type t n 2 - _find_type let b a in
                                t 1 at 8 - shl 1 - band b at 8 - shl bor a at shl bor f.got_types!
                            end
                            d n 1 - shr 1 band d n 2 - shr 1 band let b a in
                                d 1 n 2 - shl 1 - band b n 2 - shl bor a n 1 - shl bor f.got_depends!
                            end
                            n f.got_count!
                        [2] =>
                            t 1 at shl 1 - band f.got_types! d 1 n 1 - shl 1 - band f.got_depends! n 1 - f.got_count!
                        [_] =>
                            t t n 2 - _find_type n 8 * shl bor f.got_types!
                            d d n 2 - shr 1 band n shl bor f.got_depends! n 1 + f.got_count!
                    end
                end
            end
            f.got_count@ _FD_VALUES <=
        end
    end
end

#_find_slot [*, f:Find | v:int] -> [* | slot:FindSlot]
# The place for what the program run makes of changed example v.
word _find_slot over Find.first@ + _FD_SLOT * swap Find.slots@ + as FindSlot end

#_find_failed [*, f:Find, s:FindStep, k:int | sig:int] -> [*]
# A signal ended the word, step k: after one that may have left the memory in disorder the
# child ends, and a word that did it often is not tried again.
word _find_failed
    let f:Find s:FindStep k sig in
        f.varying@ if
            f.sh@ let sh:FindShared in
                sig 26 == if _FD_SLOW else _FD_CRASHED end f sh.at@ 1 - _find_slot swap FindSlot.how!
                # (one that is slow is not tried on the rest)
                sig 26 == if f.varied_n@ sh.at! end
            end
            sig 8 == if ret end
            _FD_AGAIN _find_end
        end
        sig 8 == if ret end
        f.bad@ k + dup u8@ 1 + 200 min u8!
        f.single@ if _FD_AGAIN _find_end end
        # (the next child goes on after this try)
        f.sh@ let sh:FindShared in sh.step@ 1 + sh.step! end
        _FD_AGAIN _find_end
    end
end

#_find_word_step [*, f:Find, s:FindStep | k:int] -> [* | ok:flag]
# The word tried on the state's last values, for each example.
word _find_word_step
    let f:Find s:FindStep k in
        s.takes_len@ f.count@ over - let n base in
            base 0 < if 0 ret end
            n for i in s.takes@ i + u8@ f.types@ base i + _find_type _find_fits? not if 0 ret end end
            f.goal_only@ if f s base _find_could? not if 0 ret end end
            base f.got_count! s f.now!
            f.examples@ for ex in
                ex f.ex!
                base for i in f.new@ ex _FD_VALUES * i + 8 * + f ex i _find_val ! end
                4 for i in f.top@ i 8 * + 0x5ca1ab1e5ca1ab1e ! end
                f.top@ let sp in
                    n for i in f s.takes@ i + u8@ f.types@ base i + _find_type f ex base i + _find_val i sp _find_push sp! end
                    s.addr@ sp _find_call let left sig in
                        sig if f s k sig _find_failed 0 ret end
                        left f.top@ > left f.top@ 512 - < or left 7 band or if 0 ret end
                        4 for i in f.top@ i 8 * + @ 0x5ca1ab1e5ca1ab1e != if 0 ret end end
                        s.leaves_len@ 0 == if
                            # (it leaves nothing: what it was given, changed)
                            left f.top@ != if 0 ret end
                            f _find_back
                        else
                            # (what it left is read as if by a word: it may be no address)
                            f.top@ 4088 + f ! f.top@ 4080 + left !
                            &_find_take f.top@ 4080 + _find_call swap let sig2 r in
                                sig2 if 0 ret end
                                r @ not if 0 ret end
                            end
                        end
                    end
                end
                f.goal_only@ if
                    f.left_count@ base + f.goal_count@ != if 0 ret end
                    f ex _find_goal_for? not if 0 ret end
                end
            end
            f.types@ 1 base 8 * shl 1 - band f.left_types@ base 8 * shl bor f.got_types!
            base f.left_count@ + f.got_count!
            f.depends@ 1 base shl 1 - band let low in
                f.depends@ base shr if 1 f.left_count@ shl 1 - base shl else 0 end low bor f.got_depends!
            end
            1
        end
    end
end

#_find_back [* | f:Find] -> [*]
# The only value a word was given, as it is now, for what it leaves.
word _find_back
    let f:Find in
        f f.ex@ 0 _find_val f.types@ let was t in
            f.out@ f.out_n@ + let to in
                f 0 _find_place t 's' == if was @ - 1 - else was @ 8 * - end let from in
                    to was @ ! to 8 + was _find_pad
                    to 8 + from t 's' == if was @ else was @ 8 * end memcpy 2drop
                end
                f.new@ f.ex@ _FD_VALUES * 8 * + to !
                f.out_n@ t to _find_size + f.out_n!
            end
            t f.left_types! 1 f.left_count!
        end
    end
end

#_find_pad [*, to:ptr | was:ptr] -> [*]
# The last cell of a text's room cleared.
word _find_pad @ 8 / 8 * + 0 ! end

#_find_could? [*, f:Find, s:FindStep | base:int] -> [* | flag:flag]
# Whether the word can leave the goal, with the first BASE values left as they are.
word _find_could?
    let f:Find s:FindStep base in
        base f.low@ > if 0 ret end
        s.leaves_len@ 0 == if 0 ret end
        s.leaves@ s.leaves_len@ 0 base 1 let a n i k ok in
            while i n < do
                a i + u8@ let l in
                    l '|' == if
                        ok k f.goal_count@ == and if 1 ret end
                        base k! 1 ok!
                    else
                        k f.goal_count@ >= if 0 else f.goal_types@ k _find_type let g in l g == l 'q' == l 'a' == or l 'd' == or g 'l' == and or l 'b' == g 's' == and or end end
                        ok and ok! k 1 + k!
                    end
                end
                i 1 + i!
            end
            ok k f.goal_count@ == and
        end
    end
end

#_find_goal_for? [*, f:Find | ex:int] -> [* | flag:flag]
# Whether what the step gave the example is what it should (as many values: the caller's to check).
word _find_goal_for?
    let f:Find ex in
        f.goal_count@ for i in
            f.goal_types@ i _find_type f.new@ ex _FD_VALUES * i + 8 * + @ f.goal@ ex _FD_VALUES * i + 8 * + @ _find_same? not if 0 ret end
        end
        1
    end
end

#_find_goal? [* | f:Find] -> [* | flag:flag]
# Whether the step gave the goal, for each example, and not by a constant alone.
word _find_goal?
    let f:Find in
        f.got_types@ f.goal_types@ == f.got_count@ f.goal_count@ == and f.got_depends@ and not if 0 ret end
        f.examples@ for ex in f ex _find_goal_for? not if 0 ret end end
        1
    end
end

#_find_step_at [*, f:Find | k:int] -> [* | step:FindStep]
word _find_step_at swap Find.steps@ swap da_get as FindStep end

#_find_try [*, f:Find | k:int] -> [* | ok:flag]
# Step k on the state tried: whether it gave something.
word _find_try
    let f:Find k in
        f k _find_step_at let s:FindStep in
            s.kind@ _FD_WORD == if f.bad@ k + u8@ 5 > f.single@ not and if 0 ret end f s k _find_word_step ret end
            s.kind@ _FD_STACK == if f s.what@ _find_stack_step ret end
            # (a constant)
            f.count@ _FD_VALUES >= if 0 ret end
            f.examples@ for ex in
                f.count@ for i in f.new@ ex _FD_VALUES * i + 8 * + f ex i _find_val ! end
                f.new@ ex _FD_VALUES * f.count@ + 8 * + s.value@ !
            end
            f.types@ s.leaves@ u8@ f.count@ 8 * shl bor f.got_types! f.count@ 1 + f.got_count! f.depends@ f.got_depends!
            1
        end
    end
end

# ---------------------------------------------------------------------------
#  The search, in the child
# ---------------------------------------------------------------------------

#_find_state [*, f:Find | i:int] -> [* | state:FindState]
word _find_state FindState.size * swap Find.states@ + as FindState end

#_find_open [*, f:Find | i:int] -> [*]
# State i is the one tried.
word _find_open
    let f:Find i in
        f i _find_state let st:FindState in
            st.types@ f.types! st.count@ f.count! st.depends@ f.depends!
            f.blobs@ st.at@ + let p in
                f.examples@ for ex in
                    st.count@ for k in
                        f.vals@ ex _FD_VALUES * k + 8 * + p !
                        p f.types@ k _find_type p _find_size + p!
                    end
                end
            end
        end
        f _find_low
    end
end

#_find_low [* | f:Find] -> [*]
# How many of the first values are the goal's.
word _find_low
    let f:Find in
        0 f.low!
        begin
            f.low@ let i in
                i f.count@ >= i f.goal_count@ >= or if ret end
                f.types@ i _find_type dup f.goal_types@ i _find_type == not if drop ret end
                let t in
                    f.examples@ for ex in t f ex i _find_val f.goal@ ex _FD_VALUES * i + 8 * + @ _find_same? not if ret end end
                end
                i 1 + f.low!
            end
        again
    end
end

#_find_hash [*, h:int, at:ptr | bytes:int] -> [* | h:int]
word _find_hash
    let h p n in
        n 8 / for i in h p i 8 * + @ bxor 0x9e3779b97f4a7c15 * dup 29 shr bxor h! end
        h
    end
end

#_find_keep [*, f:Find, from:int, k:int | cost:int] -> [*]
# What step k gave state FROM, kept as a new state unless there is one the same.
word _find_keep
    let f:Find from k cost in
        f.sh@ let sh:FindShared in
            f.got_count@ 0 == if ret end
            sh.states_n@ 1 + _FD_STATES > sh.blob_n@ 0x100000 + _FD_BLOBS > or if 1 sh.full! ret end
            f.blobs@ sh.blob_n@ + dup f.got_types@ f.got_depends@ 1000003 * bxor let at p h in
                f.examples@ for ex in
                    f.got_count@ for i in
                        f.new@ ex _FD_VALUES * i + 8 * + @ let v in
                            f.got_types@ i _find_type v _find_size let n in
                                p v n memcpy 2drop h v n _find_hash h! p n + p!
                            end
                        end
                    end
                end
                f.buckets@ h 0 max 0x7fffffffffffffff band h 40 shr bxor _FD_BUCKETS 1 - band 8 * + p at - let bucket size in
                    bucket @ 1 - let i in
                        while i 0 >= do
                            f i _find_state let st:FindState in
                                st.hash@ h == st.size@ size == and st.types@ f.got_types@ == and st.depends@ f.got_depends@ == and if
                                    f.blobs@ st.at@ + size at size streq if ret end
                                end
                                st.next@ i!
                            end
                        end
                    end
                    f sh.states_n@ _find_state let st:FindState in
                        sh.blob_n@ st.at! size st.size! f.got_types@ st.types! f.got_count@ st.count! f.got_depends@ st.depends!
                        from st.parent! k st.step! cost st.cost! h st.hash! bucket @ 1 - st.next!
                    end
                    sh.blob_n@ size + sh.blob_n! sh.states_n@ 1 + sh.states_n! bucket sh.states_n@ !
                end
            end
        end
    end
end

#_find_hit [*, f:Find, from:int, k:int | cost:int] -> [*]
# Step k gave the goal.
word _find_hit
    let f:Find from k cost in
        f.sh@ let sh:FindShared in
            sh.hits_n@ _FD_HITS >= if 1 sh.full! ret end
            f.hits@ sh.hits_n@ FindHit.size * + as FindHit let h:FindHit in
                from h.state! k h.step! cost h.cost!
            end
            sh.hits_n@ 1 + sh.hits_n!
        end
    end
end

#_find_grown [*] -> [* | kb:int]
# The most memory the process had.
word _find_grown
    144 halloc let ru in 0 ru syscall.getrusage ignore ru 32 + @ ru hfree end
end

#_find_unused [*, f:Find | s:FindStep] -> [* | cost:int]
# More for a step that drops an input nothing has used: the program is right by accident.
word _find_unused
    let f:Find s:FindStep in
        s.kind@ _FD_STACK == not if 0 ret end
        f.count@ s.what@ match [2] => 1 - [4] => 2 - [_] => drop 0 ret end let k in
            f 0 _find_state let st:FindState in
                k 0 < k st.count@ >= or if 0 ret end
                f.types@ k _find_type let t in
                    # (nip of a text is its length)
                    s.what@ 4 == f.types@ k 1 + _find_type 's' == and if 0 ret end
                    t st.types@ k _find_type == not if 0 ret end
                    t f 0 k _find_val f.in@ k 8 * + @ _find_same? if 14 else 0 end
                end
            end
        end
    end
end

#_find_pass [* | f:Find] -> [*]
# The states of the pass and the steps, from where the search is.
word _find_pass
    let f:Find in
        f.sh@ f.steps@ da_len _find_grown 0 let sh:FindShared n first tries in
            while sh.state@ f.to@ < do
                f sh.state@ _find_state let st:FindState in
                    # (the middle of a program is of the basic steps)
                    st.step@ 0 < f.basic@ not or if 1 else f st.step@ _find_step_at FindStep.basic@ end if
                        f sh.state@ _find_open
                        # (a flag that is counted with: mostly by accident)
                        st.cost@ st.step@ 0 < if 0 else f st.step@ _find_step_at FindStep.flag@ 16 * end + let spent in
                            while sh.step@ n < do
                                sh.step@ let k in
                                    f k _find_step_at let s:FindStep in
                                        s.basic@ f.basic@ not or if
                                            0 f.out_n!
                                            sh.tries@ 1 + sh.tries!
                                            f k _find_try if
                                                f _find_goal? if f sh.state@ k spent s.cost@ + f s _find_unused + _find_hit
                                                elif f.goal_only@ not s.basic@ and s.leaves_len@ s.kind@ _FD_STACK == or and if f sh.state@ k spent s.cost@ + f s _find_unused + _find_keep end
                                            end
                                            tries 1 + tries!
                                            tries 255 band 0 == if _find_grown first - 100000 > if sh.step@ 1 + sh.step! _FD_AGAIN _find_end end end
                                        end
                                    end
                                end
                                sh.step@ 1 + sh.step!
                            end
                        end
                    end
                end
                0 sh.step! sh.state@ 1 + sh.state!
            end
        end
    end
end

#_find_path [*, f:Find | h:FindHit] -> [* | steps:ptr]
# The numbers of the hit's steps, the first one first (dyn_arr.sl).
word _find_path
    let f:Find h:FindHit in
        4 da_new h.step@ da_push h.state@ let l i in
            while f i _find_state FindState.step@ 0 >= do
                l f i _find_state FindState.step@ da_push l!
                f i _find_state FindState.parent@ i!
            end
            4 da_new let out in
                l da_len for k in out l l da_len 1 - k - da_get da_push out! end
                out
            end
        end
    end
end

#_find_through [*, f:Find | path:ptr] -> [* | ok:flag]
# The program run on the values that are open: whether it gave something.
word _find_through
    let f:Find path in
        0 f.out_n!
        path da_len for i in
            f path i da_get _find_try not if 0 ret end
            i 1 + path da_len == if 1 ret end
            f.vals@ f.new@ f.examples@ _FD_VALUES * 8 * memcpy 2drop
            f.got_types@ f.types! f.got_count@ f.count! f.got_depends@ f.depends!
        end
        0
    end
end

#_find_again? [*, f:Find | path:ptr] -> [* | flag:flag]
# Whether the program gives the goal, from the start.
word _find_again?
    let f:Find path in f 0 _find_open f path _find_through if f _find_goal? else 0 end end
end

#_find_vary_run [*, f:Find | path:ptr] -> [*]
# The program on the changed examples, from the one it is at.
word _find_vary_run
    let f:Find path in
        f 0 _find_open
        f.sh@ f.types@ f.count@ f.depends@ let sh:FindShared types count depends in
            1 f.examples! 1 f.varying!
            while sh.at@ f.varied_n@ < do
                sh.at@ let v in
                    v 1 + sh.at!
                    f v _find_slot let slot:FindSlot in
                        _FD_NOTHING slot.how!
                        f.vals@ f.varied@ v _FD_VALUES * 8 * + _FD_VALUES 8 * memcpy 2drop
                        types f.types! count f.count! depends f.depends!
                        f path _find_through if f slot _find_vary_keep end
                    end
                end
            end
        end
    end
end

#_find_vary_keep [*, f:Find | slot:FindSlot] -> [*]
# What the program left, kept in the slot.
word _find_vary_keep
    let f:Find slot:FindSlot in
        slot FindSlot.size + 0 let to n in
            f.got_count@ for i in
                f.new@ i 8 * + @ f.got_types@ i _find_type over _find_size let v size in
                    # (too long: not compared)
                    n size + _FD_SLOT FindSlot.size - > if _FD_UNKNOWN slot.how! ret end
                    to n + v size memcpy 2drop n size + n!
                end
            end
            n slot.size! f.got_types@ slot.types! f.got_count@ slot.count! _FD_GAVE slot.how!
        end
    end
end

#_find_child [*, f:Find | path:ptr] -> [*]
# What a child does (path 0: the pass; else it confirms that hit); it does not come back.
word _find_child
    let f:Find path in
        # (ends with its parent)
        1 9 0 0 0 syscall.prctl ignore
        16 halloc let lim in
            lim 0x60000000 ! lim 8 + lim @ ! 9 lim syscall.setrlimit ignore
            lim 0 ! lim 8 + 0 ! 4 lim syscall.setrlimit ignore
        end
        _find_signals
        _find_sandbox 0 < if _FD_DONE 1 + syscall.exit drop end
        path if
            1 f.single! 0 f.goal_only!
            f.sh@ let sh:FindShared in
                sh.confirmed@ 2 < if
                    f path _find_again? not if _FD_DONE _find_end end
                    1 sh.confirmed!
                    # (other addresses, other bytes after what is given)
                    1 f.elsewhere! 5000 halloc drop
                    _FD_VALUES for i in f i _find_place 48 0xa5 memset end
                    f path _find_again? not if _FD_DONE _find_end end
                    0 f.elsewhere! 2 sh.confirmed!
                end
                f.slots@ if f path _find_vary_run end
            end
            _FD_DONE _find_end
        end
        f _find_pass
        _FD_DONE _find_end
    end
end

# ---------------------------------------------------------------------------
#  The parent
# ---------------------------------------------------------------------------

#_find_shared [* | size:int] -> [* | p:ptr]
# Memory the children share.
word _find_shared
    0 swap 3 0x4021 -1 0 mmap dup 0 < if "l2 find: no memory\n" ewrite_buf 2 exit end
end

#_find_wait [*, pid:Pid | until:int] -> [* | status:int]
# The child's exit status; -1 when a signal ended it, -2 when the time was over.
word _find_wait
    let pid until in
        pid pidfd_open 16 halloc let fd p in
            p 0x100000000 fd bor !
            begin
                pid 1 waitpid let got status in
                    got pid == if
                        fd close ignore p hfree
                        status wifexited if status wexitstatus else -1 end ret
                    end
                end
                until monotonic_ns - 1000000 / let left in
                    left 0 <= if pid 9 kill ignore pid 0 waitpid ignore ignore fd close ignore p hfree -2 ret end
                    p 1 left 100 min syscall.poll ignore
                end
            again
        end
    end
end

#_find_run [*, f:Find | path:ptr] -> [* | status:int]
# A child, until it ends.
word _find_run
    let f:Find path in
        fork let pid in
            pid 0 == if f path _find_child end
            pid 0 < if "l2 find: fork failed\n" ewrite_buf 2 exit end
            pid f.until@ _find_wait dup _FD_DONE 1 + == if
                "l2 find: this kernel has no seccomp filters, so the words cannot be kept from doing harm\n" ewrite_buf 2 exit
            end
        end
    end
end

#_find_check [*, f:Find, h:FindHit, path:ptr | vary:flag] -> [* | ok:flag]
# Whether the program does what the examples say each time, also in other memory;
# with VARY it goes on to the changed examples, and what became of them is in its
# slots, from f.first@ on.  As many children as it takes.
word _find_check
    let f:Find h:FindHit path vary in
        h.checked@ 2 == if 0 ret end
        h.checked@ 1 == vary not and if 1 ret end
        f.sh@ f.slots@ let sh:FindShared slots in
            h.checked@ if 2 else 0 end sh.confirmed! 0 sh.at!
            vary if f.varied_n@ for v in _FD_UNKNOWN f v _find_slot swap FindSlot.how! end else 0 f.slots! end
            begin
                f path _find_run let status in
                    status _FD_DONE == status -2 == or sh.confirmed@ 2 < or f.slots@ not or sh.at@ f.varied_n@ >= or if break end
                end
            again
            slots f.slots!
            sh.confirmed@ 2 == if 1 h.checked! 1 ret end
            2 h.checked!
            sh.confirmed@ 1 == if f path _find_odd end
            0
        end
    end
end

global _find_odds               # the programs left out: their texts (a string list)

#_find_odd [*, f:Find | path:ptr] -> [*]
# The program does something else each time.
word _find_odd
    _find_odds @ 0 == if strlist_new _find_odds! end
    _find_program _find_odds @ -rot strlist_push _find_odds!
end

#_find_go [*, f:Find, from:int, to:int, basic:flag | goal_only:flag] -> [*]
# A pass, with as many children as it takes.
word _find_go
    let f:Find from to basic goal in
        f.sh@ let sh:FindShared in
            from f.from! to f.to! basic f.basic! goal f.goal_only! from sh.state! 0 sh.step!
            begin
                f 0 _find_run let status in
                    status _FD_DONE == status -2 == or if break end
                    # (it ended at a try: that one is left out)
                    status _FD_AGAIN != if sh.step@ let k in k f.steps@ da_len < if f.bad@ k + dup u8@ 1 + 200 min u8! end end sh.step@ 1 + sh.step! end
                end
            again
        end
    end
end

#_find_search [* | f:Find] -> [*]
# The programs of one word, then those of more until some are found, and those of
# one more, for a fifth of the time: `parse_int drop` is better than a rare word that does it by accident.
word _find_search
    let f:Find in
        f.sh@ let sh:FindShared in
            f 0 1 0 0 _find_go
            f _find_sift
            1 sh.states_n@ 2 0 let from to steps last in
                while steps f.most@ <= last not and monotonic_ns f.until@ < and do
                    sh.hits_n@ last! f.until@ let until in
                        last if monotonic_ns f.seconds@ 200000000 * + until min f.until! end
                        steps 2 > if f from to 1 0 _find_go to from! sh.states_n@ to! end
                        f from to 0 1 _find_go
                        until f.until!
                    end
                    last if f last _find_better end
                    steps 1 + steps!
                end
            end
        end
    end
end

#_find_sift [* | f:Find] -> [*]
# The words found are run alone, so that programs are looked for when all are
# accidents.  (Of many the first ones: some are none.)
word _find_sift
    0 let f:Find to in
        f.sh@ let sh:FindShared in
            sh.hits_n@ 30 > if ret end
            sh.hits_n@ for i in
                f i _find_hit_at let h:FindHit in
                    f h _find_path let path in
                        f h path 0 _find_check if f to _find_hit_at h FindHit.size memcpy 2drop to 1 + to! end
                        path da_free
                    end
                end
            end
            to sh.hits_n!
        end
    end
end

#_find_better [*, f:Find | n:int] -> [*]
# Of the hits after the first n only those that are simpler than all of these stay.
word _find_better
    0x7fffffff let f:Find n best in
        f.sh@ let sh:FindShared in
            n for i in f i _find_hit_at FindHit.cost@ best min best! end
            n let to in
                while n sh.hits_n@ < do
                    f n _find_hit_at let h:FindHit in
                        h.cost@ best < if f to _find_hit_at h FindHit.size memcpy 2drop to 1 + to! end
                    end
                    n 1 + n!
                end
                to sh.hits_n!
            end
        end
    end
end

#_find_hit_at [*, f:Find | i:int] -> [* | h:FindHit]
word _find_hit_at FindHit.size * swap Find.hits@ + as FindHit end

# ---------------------------------------------------------------------------
#  The examples
# ---------------------------------------------------------------------------

#_find_bad [* | why:str] -> [*]
# The example cannot be read: exit status 2.
word _find_bad
    "l2 find: " ewrite_buf ewrite_buf
    "\n  l2 find '3 4 -> 7'\n  l2 find '\"hello\" -> \"HELLO\"'\n  l2 find '3 4 -> 7 ; 5 5 -> 10'\n" ewrite_buf 2 exit
end

#_find_text_end [*, s:str | i:int] -> [* | end:int]
# Where the quoted text that begins at i ends (after its quote; -1: nowhere).
word _find_text_end
    let a n i in
        a i + u8@ let q in
            i 1 + let k in
                while k n < do
                    a k + u8@ let b in
                        b '\\' == if k 1 + k! elif b q == if k 1 + ret end
                    end
                    k 1 + k!
                end
            end
        end
        -1
    end
end

#_find_word_end [*, s:str | i:int] -> [* | end:int]
# Where the word that begins at i ends: at a space, a ; or a ].
word _find_word_end
    let a n i in
        while i n < if a i + u8@ dup is_space? over ';' == or swap ']' == or not else 0 end do i 1 + i! end
        i
    end
end

#_find_number [* | s:str] -> [*, value:int, type:int | ok:flag]
# An integer (12, -3, 0xff) or a float (1.5, 2e3).
word _find_number
    let a n in
        a n parse_int if 'i' 1 ret end drop
        a n str>float if as int 'f' 1 ret end drop
        0 0 0
    end
end

# What the examples say so far: each value of each side.
struct FindRead
    field f Find*
    field right int             # after the ->
    field in_types int          # of the example read
    field in_count int
    field out_types int
    field out_count int
    field in ptr                # the inputs: cells as f.goal@
    field all_types int         # of the first example
    field all_count int
end

#_find_put [*, r:FindRead, type:int | at:ptr] -> [*]
# A value of the example read.
word _find_put
    let r:FindRead t p in
        r.f@ let f:Find in
            r.right@ if r.out_count@ else r.in_count@ end let k in
                k _FD_VALUES >= if "an example has too many values" _find_bad end
                r.right@ if f.goal@ else r.in@ end f.examples@ _FD_VALUES * k + 8 * + p !
                r.right@ if r.out_types@ t k 8 * shl bor r.out_types! k 1 + r.out_count!
                else r.in_types@ t k 8 * shl bor r.in_types! k 1 + r.in_count! end
            end
        end
    end
end

#_find_example_end [* | r:FindRead] -> [*]
# The example is complete: as the first one?
word _find_example_end
    let r:FindRead in
        r.f@ let f:Find in
            r.in_count@ 0 == r.out_count@ 0 == and r.right@ not and if ret end
            r.right@ not if "an example has no `->`" _find_bad end
            r.in_count@ 0 == if "an example has nothing before the `->`" _find_bad end
            r.out_count@ 0 == if "an example has nothing after the `->`" _find_bad end
            f.examples@ 0 == if
                r.in_types@ r.all_types! r.in_count@ r.all_count! r.out_types@ f.goal_types! r.out_count@ f.goal_count!
            elif r.in_types@ r.all_types@ == r.out_types@ f.goal_types@ == and not if
                "the examples are not of the same kinds of values" _find_bad
            end
            f.examples@ 1 + f.examples!
            f.examples@ _FD_EXAMPLES >= if "too many examples" _find_bad end
            0 r.right! 0 r.in_types! 0 r.in_count! 0 r.out_types! 0 r.out_count!
        end
    end
end

#_find_list [*, r:FindRead, s:str | i:int] -> [* | end:int]
# The list `[1 2 3]` that begins at i.
word _find_list
    8 da_new let r:FindRead a n i l in
        i 1 + i!
        begin
            while i n < if a i + u8@ dup is_space? swap ',' == or else 0 end do i 1 + i! end
            i n >= if "a `[` has no `]`" _find_bad end
            a i + u8@ ']' == if break end
            i a n i _find_word_end let from to in
                from to == if "a list has integers in it: [3 1 2]" _find_bad end
                a to 1 - + u8@ ',' == if to 1 - to! end
                a from + to from - parse_int not if "a list has integers in it: [3 1 2]" _find_bad end
                l swap da_push l! to i!
            end
        again
        l da_len 8 * _FD_TEXT 8 - > if "a list is too long" _find_bad end
        l da_len 1 + 8 * halloc let p in
            p l da_len ! l da_len for k in p k 1 + 8 * + l k da_get ! end
            r 'l' p _find_put
        end
        i 1 +
    end
end

#_find_read [*, f:Find, in:ptr | s:str] -> [*, types:int | count:int]
# The examples of the text.
word _find_read
    FindRead.size halloc dup FindRead.size memzero 0 let f in_ a n r:FindRead i in
        f r.f! in_ r.in!
        while i n < do
            a i + u8@ let c in
                c is_space? c ',' == or if i 1 + i!
                elif c ';' == if r _find_example_end i 1 + i!
                elif c '"' == if
                    a n i _find_text_end let to in
                        to 0 < if "a text has no closing quote" _find_bad end
                        a i 1 + + to i - 2 - str_unescape not if "a text has an escape that is none" _find_bad end
                        let ta tn in
                            tn _FD_TEXT > if "a text is too long" _find_bad end
                            tn 24 + halloc let p in p tn 24 + memzero p tn ! p 8 + ta tn memcpy 2drop r 's' p _find_put end
                            ta tn str_free
                        end
                        to i!
                    end
                elif c '\'' == if
                    a n i _find_text_end let to in
                        to 0 < if "a character has no closing quote" _find_bad end
                        a i 1 + + to i - 2 - str_unescape not if "a character has an escape that is none" _find_bad end
                        let ta tn in
                            tn 1 != if "a character is one byte: 'a'" _find_bad end
                            8 halloc let p in p ta u8@ ! r 'i' p _find_put end
                            ta tn str_free
                        end
                        to i!
                    end
                elif c '[' == if r a n i _find_list i!
                else
                    a n i _find_word_end let to in
                        a i + to i - let wa wn in
                            wa wn "->" streq wa wn "=" streq or wa wn "=>" streq or if
                                r.right@ if "an example has more than one `->`" _find_bad end
                                1 r.right!
                            else
                                wa wn _find_number not if
                                    "`" wa wn str_cat "` is no value: an example has numbers, \"texts\", 'c' and [1 2 3]" str_cat _find_bad
                                end
                                let v t in 8 halloc let p in p v ! r t p _find_put end end
                            end
                        end
                        to i 1 + max i!
                    end
                end
            end
        end
        r _find_example_end
        f Find.examples@ 0 == if "no example" _find_bad end
        r.all_types@ r.all_count@
    end
end

# ---------------------------------------------------------------------------
#  The words
# ---------------------------------------------------------------------------

global _find_rows               # the lines about the words, and the addresses (dyn_arr.sl)
global _find_addrs
global _find_files              # the files the program was made of, a line each
global _find_files_n

#find_rows [* | s:str] -> [*]
# Lines about words: the name, what it takes and leaves (letters), the module, the
# effect, the comment, how many words call it, whether it is a basic one; tabs between them.
word find_rows
    _find_rows @ 0 == if strlist_new _find_rows! end
    '\n' split_char let l in l strlist_len for i in l i strlist_get dup if let a n in _find_rows @ a n strlist_push _find_rows! end else 2drop end end end
end

#find_addr [* | word:ptr] -> [*]
# The address of the next of them.
word find_addr
    _find_addrs @ 0 == if 64 da_new _find_addrs! end
    _find_addrs @ swap da_push _find_addrs!
end

#find_files [* | s:str] -> [*]
# The files the program was made of, a line each.
word find_files _find_files_n! _find_files! end

#_find_fresh? [*] -> [* | flag:flag]
# Whether none of these files changed since the program was made.
word _find_fresh?
    "/proc/self/exe" file_mtime_ns _find_files @ _find_files_n @ '\n' split_char let made l in
        l strlist_len for i in
            l i strlist_get dup if file_mtime_ns let t in t 0 < t made >= or if 0 ret end end else 2drop end
        end
        1
    end
end

#_find_log2 [* | n:int] -> [* | bits:int]
word _find_log2 0 let n b in while n 1 > do n 1 shr n! b 1 + b! end b end end

#_find_step_new [*, f:Find | kind:int] -> [* | s:FindStep]
word _find_step_new
    FindStep.size halloc dup FindStep.size memzero as FindStep let f:Find kind s:FindStep in
        kind s.kind! "" s.takes_len! s.takes! "" s.leaves_len! s.leaves! 1 s.basic!
        f.steps@ s da_push f.steps!
        s
    end
end

#_find_const [*, f:Find, letter:int, at:ptr, cost:int | shown:str] -> [*]
word _find_const
    let f l at cost a n in
        f _FD_CONST _find_step_new let s:FindStep in
            a s.name! n s.name_len! at s.value! cost s.cost! 1 halloc dup l u8! s.leaves! 1 s.leaves_len!
        end
    end
end

#_find_consts [* | f:Find] -> [*]
# The constants and the stack words.
word _find_consts
    let f in
        "2 1 0 10 3 4 -1 8 100 16 5 6 7 9 32 64 255 1000 256 1024 60" split_ws let l in
            l strlist_len for i in
                l i strlist_get let a n in
                    8 halloc dup a n parse_int drop ! let p in f 'i' p i 3 < if 15 else 26 i 3 / + end a n _find_const end
                end
            end
        end
        "2.0 1.0 0.5 10.0 0.0 100.0" split_ws let l in
            l strlist_len for i in
                l i strlist_get let a n in
                    8 halloc dup a n str>float drop ! let p in f 'f' p 24 i + a n _find_const end
                end
            end
        end
        "  ,.-_/:\n" let a n in
            n 1 - for i in
                24 halloc dup 24 memzero let p in
                    p 1 ! p 8 + a i 1 + + u8@ u8!
                    a i 1 + + 1 str_escape let shown shown_n in
                        "\"" shown shown_n str_cat let open open_n in
                            f 's' p 26 i + open open_n "\"" str_cat _find_const
                            open open_n str_free
                        end
                        shown shown_n str_free
                    end
                end
            end
        end
        7 for i in f _FD_STACK _find_step_new let s:FindStep in
            i s.what! i match [0] => 23 [2] => 8 [4] => 8 [1] => 15 [_] => 20 i + end s.cost! "import stdlib.sl" s.module_len! s.module!
            i match
                [0] => "[* | x] -> [*, x | x]" "x twice."
                [1] => "[*, a | b] -> [*, b | a]" "The two values change places (a text is two cells)."
                [2] => "[* | x] -> [*]" "x goes."
                [3] => "[*, a | b] -> [*, a, b | a]" "The value below the top one, once more on top."
                [5] => "[*, a, b | c] -> [*, b, c | a]" "The third value comes to the top."
                [6] => "[*, a, b | c] -> [*, c, a | b]" "The top value goes below the two others."
                [_] => "[*, a | b] -> [* | b]" "The value below the top one goes; of a text (address and length) the length stays."
            end s.about_len! s.about! s.effect_len! s.effect!
        end end
    end
end

#_find_words [* | f:Find] -> [*]
# The words of the rows.
word _find_words
    0 let f:Find most in
        _find_rows @ 0 == if ret end
        _find_rows @ strlist_len for i in
            _find_rows @ i strlist_get '\t' split_char let c in
                f _FD_WORD _find_step_new let s:FindStep in
                    _find_addrs @ i da_get s.addr!
                    c 0 strlist_get s.name_len! s.name! c 1 strlist_get s.takes_len! s.takes!
                    c 2 strlist_get s.leaves_len! s.leaves! c 3 strlist_get s.module_len! s.module!
                    c 4 strlist_get s.effect_len! s.effect! c 5 strlist_get s.about_len! s.about!
                    c 6 strlist_get parse_int drop s.used! c 7 strlist_get "1" streq s.basic!
                    s.leaves@ s.leaves_len@ "i" streq s.effect@ s.effect_len@ ":flag]" ends_with? and s.flag!
                    s.used@ most max most!
                end
                c strlist_free
            end
        end
        most _find_log2 let top in
            f.steps@ da_len for i in
                f i _find_step_at let s:FindStep in
                    s.kind@ _FD_WORD == if
                        s.used@ 1 + _find_log2 let b in
                            10 top b - 4 * + s.basic@ if 0 else 12 end + s.name_len@ 8 / + s.cost!
                        end
                    end
                end
            end
        end
        f.steps@ q( _find_by_cost ) da_sort_by drop
    end
end

#_find_by_cost [*, a:FindStep | b:FindStep] -> [* | order:int]
word _find_by_cost FindStep.cost@ swap FindStep.cost@ swap - end

# ---------------------------------------------------------------------------
#  What is shown
# ---------------------------------------------------------------------------

#_find_stack_name [*, what:int | types:int, count:int] -> [* | s:str]
# How a stack word is written for the values there: a text is two cells.
word _find_stack_name
    let what t n in
        t n 1 - _find_type 's' == n 1 > if t n 2 - _find_type 's' == else 0 end let top below in
            what match
                [0] => top if "2dup" else "dup" end
                [1] => top below and if "2swap" elif top if "rot" elif below if "-rot" else "swap" end
                [2] => top if "2drop" else "drop" end
                [4] => "nip"
                [5] => "rot"
                [6] => "-rot"
                [_] => top below and if "2over" elif top below or not if "over" elif below if "2 pick 2 pick" else "2 pick" end
            end
        end
    end
end

#_find_program [*, f:Find | path:ptr] -> [* | s:str]
# The program as it is written.
word _find_program
    64 strbuf_new let f:Find path sb in
        0 f.out_n! f 0 _find_open
        path da_len for i in
            f path i da_get _find_step_at let s:FindStep in
                i if sb " " strbuf_append drop end
                sb s.kind@ _FD_STACK == if s.what@ f.types@ f.count@ _find_stack_name else s.name@ s.name_len@ end strbuf_append drop
                # (the types for the next one: from the state it leads to)
                f s f.types@ f.count@ _find_types_after f.count! f.types!
            end
        end
        sb strbuf_detach
    end
end

#_find_types_after [*, f:Find, s:FindStep, types:int | count:int] -> [*, types:int | count:int]
# The types a step makes of the types there.
word _find_types_after
    let f s:FindStep t n in
        s.kind@ _FD_STACK == if
            n 1 - 8 * let at in
                s.what@ match
                    [0] => t t n 1 - _find_type n 8 * shl bor n 1 +
                    [1] =>
                        t n 1 - _find_type t n 2 - _find_type let b a in
                            t 1 at 8 - shl 1 - band b at 8 - shl bor a at shl bor n
                        end
                    [2] => t 1 at shl 1 - band n 1 -
                    [5] => t 1 at 16 - shl 1 - band t at 8 - 8 / _find_type at 16 - shl bor t at 8 / _find_type at 8 - shl bor t at 16 - 8 / _find_type at shl bor n
                    [6] => t 1 at 16 - shl 1 - band t at 8 / _find_type at 16 - shl bor t at 16 - 8 / _find_type at 8 - shl bor t at 8 - 8 / _find_type at shl bor n
                    [4] => t n 1 - _find_type 's' == if t 1 at shl 1 - band 'i' at shl bor n else t 1 at 8 - shl 1 - band t n 1 - _find_type at 8 - shl bor n 1 - end
                    [_] => t t n 2 - _find_type n 8 * shl bor n 1 +
                end
            end
            ret
        end
        n s.takes_len@ - t over 8 * 1 swap shl 1 - band let k u in
            # (the first alternative: what the next stack word needs is mostly the same in all)
            s.leaves_len@ for i in
                s.leaves@ i + u8@ let l in
                    l '|' == if break end
                    u l match ['q'] => 'l' ['a'] => 'l' ['d'] => 'l' ['b'] => 's' [_] => l end k 8 * shl bor u! k 1 + k!
                end
            end
            u k
        end
    end
end

#_find_said [*, s:FindStep, name:str | deep:flag] -> [*]
# A word: its name, module, effect and comment.
word _find_said
    let s:FindStep a n deep in
        256 strbuf_new let sb in
            deep if sb "    " strbuf_append drop end
            s.kind@ _FD_CONST == if sb a n strbuf_append drop sb strbuf_str puts sb strbuf_free ret end
            sb a n strbuf_append "  " strbuf_append
            s.effect@ s.effect_len@ strbuf_append "  " strbuf_append s.module@ s.module_len@ strbuf_append
            s.kind@ _FD_WORD == s.leaves_len@ 0 == and if "  (changes what it is given)" strbuf_append end
            strbuf_str puts
            s.about_len@ if
                sb strbuf_reset deep if "    " strbuf_append end "    " strbuf_append s.about@ s.about_len@ strbuf_append strbuf_str puts
            end
            sb strbuf_free
        end
    end
end

#_find_by_hit [*, a:FindHit | b:FindHit] -> [* | order:int]
word _find_by_hit FindHit.cost@ swap FindHit.cost@ swap - end

# ---- Changed examples -------------------------------------------------------

#_find_change_int [*, x:int | m:int] -> [* | y:int]
word _find_change_int
    let x m in m match [0] => x 1 + [1] => x neg [2] => 0 [3] => x 2 * 1 + [4] => 100 [_] => x end end
end
wrapping

#_find_change_list [*, l:ptr | m:int] -> [* | l:ptr]
# Another list (a count and the cells): one more, turned around, one less, the first
# one again at the end, the first one negative, none.
word _find_change_list
    let l m in
        l @ let n in
            n 2 + 8 * halloc let to in
                to l n 1 + 8 * memcpy 2drop
                n 0 == if m 0 == if to 1 ! to 8 + 7 ! end to ret end
                m match
                    [0] => to n 1 + ! to n 1 + 8 * + l n 8 * + @ 1 + !
                    [1] => n for i in to i 1 + 8 * + l n i - 8 * + @ ! end
                    [2] => to n 1 - !
                    [3] => to n 1 + ! to n 1 + 8 * + l 8 + @ !
                    [4] => to 8 + l 8 + @ neg !
                    [_] => to 0 !
                end
                to
            end
        end
    end
end
wrapping

#_find_next_char [* | c:int] -> [* | c:int]
# Another one of the same kind.
word _find_next_char
    let c in
        c match
            ['a'..'y' | 'A'..'Y' | '0'..'8'] => c 1 +
            ['z' | 'Z'] => c 25 -
            ['9'] => '1'
            [_] => 'x'
        end
    end
end

#_find_change_text [*, p:ptr | m:int] -> [* | p:ptr]
# Another text (a length and the bytes): turned around, with one more, with letters
# of more bytes (and a wide one), without the first, in the other case, twice, none.
word _find_change_text
    let p m in
        p @ p 8 + let n a in
            n 2 * 24 + halloc dup n 2 * 24 + memzero let to in
                to n ! to 8 + a n memcpy 2drop
                m match
                    # (only of ASCII, or it is no text any more)
                    [0] =>
                        n for i in a i + u8@ 127 > if to ret end end
                        n for i in to 8 + i + a n 1 - i - + u8@ u8! end
                    [1] => n if to n 1 + ! to 8 + n + a n 1 - + u8@ _find_next_char u8! else to 1 ! to 8 + 'a' u8! end
                    [2] => to n 5 + ! to 8 + n + "é語" memcpy 2drop
                    [3] => n if a u8@ 128 < if to n 1 - ! to 8 + a 1 + n 1 - memcpy 2drop to 8 + n 1 - + 0 u8! end end
                    [4] => n for i in to 8 + i + a i + u8@ dup is_alpha? if 32 bxor end u8! end
                    [5] => n 2 * _FD_TEXT < if to n 2 * ! to 8 + n + a n memcpy 2drop end
                    [_] => to 0 ! to 8 + 0 u8!
                end
                to
            end
        end
    end
end

#_find_change [*, type:int, at:ptr | m:int] -> [* | at:ptr]
# The value changed in way m.
word _find_change
    let t at m in
        t match
            ['s'] => at m _find_change_text
            ['l'] => at m _find_change_list
            ['f'] => 8 halloc dup at @ as float m match [0] => 1.0 f+ [1] => fneg [2] => drop 0.0 [3] => 2.0 f* [4] => drop 0.5 [_] => end as int !
            [_] => 8 halloc dup at @ m _find_change_int !
        end
    end
end

#_find_vary [* | f:Find] -> [*]
# The changed examples: one value of the first example changed, in each way.
word _find_vary
    dup _find_state0
    _FD_VARIED _FD_VALUES * 8 * halloc let f:Find types count all in
        all f.varied! 0 f.varied_n!
        7 for m in count for k in
            f.varied_n@ _FD_VARIED >= if ret end
            types k _find_type f.in@ k 8 * + @ let t was in
                t was m _find_change let at in
                    t at was _find_same? if continue end
                    # (the same change by two ways)
                    0 f.varied_n@ for v in
                        t all v _FD_VALUES * k + 8 * + @ at _find_same? if
                            all v _FD_VALUES * k + 8 * + @ was != or
                        end
                    end
                    if continue end
                    all f.varied_n@ _FD_VALUES * 8 * + let to in
                        to f.in@ _FD_VALUES 8 * memcpy 2drop
                        to k 8 * + at !
                    end
                    f.varied_n@ 1 + f.varied_n!
                end
            end
        end end
    end
end

#_find_slot_of [*, f:Find, d:FindFound | v:int] -> [* | slot:FindSlot]
word _find_slot_of
    let f:Find d:FindFound v in f.slots@ d.first@ v + _FD_SLOT * + as FindSlot end
end

#_find_agree? [*, a:FindSlot | b:FindSlot] -> [* | flag:flag]
# Whether two programs did the same with a changed example (one that was not tried agrees
# with all).
word _find_agree?
    let a:FindSlot b:FindSlot in
        a.how@ _FD_UNKNOWN == b.how@ _FD_UNKNOWN == or if 1 ret end
        a.how@ b.how@ != if 0 ret end
        a.how@ _FD_GAVE != if 1 ret end
        a.types@ b.types@ == a.count@ b.count@ == and not if 0 ret end
        a FindSlot.size + b FindSlot.size + let p q in
            a.count@ for i in
                a.types@ i _find_type let t in
                    t p q _find_same? not if 0 ret end
                    p t p _find_size + p! q t q _find_size + q!
                end
            end
        end
        1
    end
end

#_find_tried? [*, f:Find | d:FindFound] -> [* | flag:flag]
# Whether the program ran on a changed example (there may have been no time).
word _find_tried?
    let f d in
        f Find.varied_n@ for v in f d v _find_slot_of FindSlot.how@ _FD_UNKNOWN != if 1 ret end end
        0
    end
end

#_find_agree_all? [*, f:Find, a:FindFound | b:FindFound] -> [* | flag:flag]
word _find_agree_all?
    let f a b in
        f a _find_tried? f b _find_tried? != if 0 ret end
        f Find.varied_n@ for v in f a v _find_slot_of f b v _find_slot_of _find_agree? not if 0 ret end end
        1
    end
end

#_find_doubt [*, f:Find | d:FindFound] -> [* | doubt:int]
# Why a program may be an accident: 1, it leaves the same whatever it is given; 2, it
# has no result for most other values; 3, it was not tried; else 0.
word _find_doubt
    0 0 1 let f:Find d:FindFound gave none same in
        f.varied_n@ for v in
            f d v _find_slot_of let slot:FindSlot in
                slot.how@ match
                    [_FD_GAVE] =>
                        gave 1 + gave!
                        slot.types@ f.goal_types@ == slot.count@ f.goal_count@ == and if
                            slot FindSlot.size + let p in
                                f.goal_count@ for i in
                                    f.goal_types@ i _find_type let t in
                                        t p f.goal@ i 8 * + @ _find_same? same and same!
                                        p t p _find_size + p!
                                    end
                                end
                            end
                        else 0 same! end
                    [_FD_UNKNOWN | _FD_SLOW] =>
                    [_] => none 1 + none!
                end
            end
        end
        f.varied_n@ if f d _find_tried? not if 3 ret end end
        none gave > if 2 elif same gave 3 > and if 1 else 0 end
    end
end

# ---- The list ---------------------------------------------------------------

#_find_put_values [*, sb:ptr, types:int, count:int, p:ptr | cells:flag] -> [* | sb:ptr]
# Values as an example has them.  p: one after the other, or a cell each (cells: 1).
word _find_put_values
    let sb types count p cells_ in
        count for i in
            i if sb " " strbuf_append drop end
            types i _find_type cells_ if p i 8 * + @ else p end let t at in
                t match
                    ['s'] =>
                        at @ 40 > if sb "\"" strbuf_append at 8 + 37 str_escape strbuf_append "...\"" strbuf_append
                        else sb "\"" strbuf_append at 8 + at @ str_escape strbuf_append "\"" strbuf_append end
                    ['l'] =>
                        sb "[" strbuf_append
                        at @ 12 min for k in k if " " strbuf_append end at k 1 + 8 * + @ strbuf_append_int end
                        at @ 12 > if " ..." strbuf_append end "]" strbuf_append
                    ['f'] => sb at @ as float f>str strbuf_append
                    [_] => sb at @ strbuf_append_int
                end
                sb!
                cells_ not if p t at _find_size + p! end
            end
        end
        sb
    end
end

#_find_put_varied [*, sb:ptr, f:Find | v:int] -> [* | sb:ptr]
word _find_put_varied
    let sb f:Find v in
        f _find_state0 let types count in sb types count f.varied@ v _FD_VALUES * 8 * + 1 _find_put_values end
    end
end

#_find_state0 [* | f:Find] -> [*, types:int | count:int]
# What kinds of values an example has.
word _find_state0 0 _find_state let st:FindState in st.types@ st.count@ end end

#_find_tell [*, f:Find, found:ptr, groups:int | picks:ptr] -> [* | picks:ptr]
# The changed examples that tell the groups apart, added to picks: each time the one
# that parts the most, until each group is alone.
word _find_tell
    let f:Find found groups picks in
        begin
            f found groups picks -1 _find_kinds let most in
                -1 let best in
                    f.varied_n@ for v in
                        f found groups picks v _find_kinds let n in n most > if n most! v best! end end
                    end
                    best 0 < if picks ret end
                    picks best da_push picks!
                    most groups >= picks da_len 3 >= or if picks ret end
                end
            end
        again
    end
end

#_find_kinds [*, f:Find, found:ptr, groups:int, picks:ptr | v:int] -> [* | n:int]
# How many kinds of groups the picks, and v unless it is -1, tell apart.
word _find_kinds
    0 let f found groups picks v n in
        groups for g in
            0 g for h in f found g da_get found h da_get picks v _find_alike? or end
            not if n 1 + n! end
        end
        n
    end
end

#_find_alike? [*, f:Find, a:FindFound, b:FindFound, picks:ptr | v:int] -> [* | flag:flag]
# Whether two programs did the same with the examples picked and with v.
word _find_alike?
    let f a b picks v in
        picks da_len for i in
            picks i da_get let k in f a k _find_slot_of f b k _find_slot_of _find_agree? not if 0 ret end end
        end
        v 0 < if 1 else f a v _find_slot_of f b v _find_slot_of _find_agree? end
    end
end

#_find_put_told [*, sb:ptr, f:Find, d:FindFound, v:int | said:flag] -> [* | sb:ptr]
# `do 1 5 -> 6`: what the program does with a changed example (said: "do" was said).
word _find_put_told
    let sb f:Find d:FindFound v said in
        f d v _find_slot_of let slot:FindSlot in
            slot.how@ _FD_CRASHED == if sb "stop with an error for " strbuf_append f v _find_put_varied ret end
            slot.how@ _FD_NOTHING == if sb "have no result for " strbuf_append f v _find_put_varied ret end
            slot.how@ _FD_SLOW == if sb "take long for " strbuf_append f v _find_put_varied ret end
            sb said if "" else "do " end strbuf_append f v _find_put_varied " -> " strbuf_append
            slot.types@ slot.count@ slot FindSlot.size + 0 _find_put_values
        end
    end
end

#_find_head [*, f:Find, d:FindFound, picks:ptr | parts:flag] -> [*]
# The line over a group: what its programs do and the others do not, and what
# speaks against it.
word _find_head
    256 strbuf_new let f:Find d:FindFound picks parts sb in
        f d _find_doubt let doubt in
            parts doubt or not if sb strbuf_free ret end
            sb "(these " strbuf_append sb!
            parts if
                # (what it was not tried on says nothing of it)
                8 da_new 0 0 let known said n in
                    picks da_foreach let v in f d v _find_slot_of FindSlot.how@ _FD_UNKNOWN != if known v da_push known! end end end
                    known da_len n!
                    n for i in
                        i if sb i 1 + n == if " and " else ", " end strbuf_append sb! end
                        sb f d known i da_get said _find_put_told sb!
                        f d known i da_get _find_slot_of FindSlot.how@ _FD_GAVE == said!
                    end
                    known da_free
                    n 0 != doubt 0 != and if sb "; " strbuf_append sb! end
                end
            end
            sb doubt match
                [1] => "leave the same whatever they are given" strbuf_append
                [2] => "have no result for most other values" strbuf_append
                [3] => "were not tried with other values: there was no time" strbuf_append
                [_] =>
            end
            ")" strbuf_append sb!
        end
        sb strbuf_str puts sb strbuf_free
    end
end

#_find_put_found [*, f:Find | d:FindFound] -> [*]
# A program, and its words.
word _find_put_found
    let f:Find d:FindFound in
        d.path@ let path in
            path da_len 1 == if f path 0 da_get _find_step_at d.text@ d.text_len@ 0 _find_said ret end
            d.text@ d.text_len@ puts
            path da_len for k in
                f path k da_get _find_step_at let s:FindStep in
                    s.kind@ _FD_WORD == if
                        0 k for j in path j da_get path k da_get == or end
                        not if s s.name@ s.name_len@ 1 _find_said end
                    end
                end
            end
        end
    end
end

#_find_groups [*, f:Find | found:ptr] -> [* | firsts:ptr]
# Puts the programs that do the same into groups (the numbers from 0 on): the
# first one of each.  Those that may be an accident come last.
word _find_groups
    8 da_new let f:Find found firsts in
        found da_len for i in
            found i da_get as FindFound -1 let d:FindFound at in
                firsts da_len for g in at 0 < if f firsts g da_get d _find_agree_all? if g at! end end end
                at 0 < if firsts da_len at! firsts d da_push firsts! end
                at d.group!
            end
        end
        8 da_new let sorted_ in
            4 for doubt in
                doubt match [0] => 0 [1] => 3 [2] => 2 [_] => 1 end let kind in
                    firsts da_foreach let d in f d _find_doubt kind == if sorted_ d da_push sorted_! end end end
                end
            end
            firsts da_free
            sorted_
        end
    end
end

#_find_say_odd [*] -> [*]
# The programs that were left out.
word _find_say_odd
    _find_odds @ 0 == if ret end
    "(left out, as what they leave changes with the memory they run in: " ewrite_buf
    _find_odds @ strlist_len 5 min for i in i if ", " ewrite_buf end _find_odds @ i strlist_get ewrite_buf end
    _find_odds @ strlist_len 5 > if " ..." ewrite_buf end
    ")\n" ewrite_buf
end

#_find_say_more [*, f:Find, d:FindFound | v:int] -> [*]
# How one more example, what d does with changed example v, chooses.
word _find_say_more
    let f:Find d:FindFound v in
        f d v _find_slot_of FindSlot.how@ _FD_GAVE != if ret end
        256 strbuf_new f.asked@ f.asked_len@ trim strbuf_append " ; " strbuf_append
        f v _find_put_varied " -> " strbuf_append
        f d v _find_slot_of let slot:FindSlot in slot.types@ slot.count@ slot FindSlot.size + 0 _find_put_values end
        let sb in
            "(one more example chooses: l2 find " ewrite_buf sb strbuf_str shell_quote ewrite_buf ")\n" ewrite_buf
            sb strbuf_free
        end
        1 f.told!
    end
end

#_find_show [* | f:Find] -> [* | shown:int]
# The hits, the simplest first, each confirmed in a process of its own; those
# that do not agree on changed examples in groups.
word _find_show
    16 da_new 16 da_new strlist_new let f:Find hits found said in
        f _find_vary
        f.show@ 200 min f.varied_n@ * _FD_SLOT * 1 max _find_shared f.slots!
        f.sh@ let sh:FindShared in
            sh.hits_n@ for i in hits f.hits@ i FindHit.size * + da_push hits! end
            hits q( _find_by_hit ) da_sort_by drop
            # (a second more for them, at least; on other values they need a few ms each,
            # but one that is slow 60 ms)
            f.until@ monotonic_ns 1000000000 + max f.until!
            monotonic_ns 2000000000 + let vary_until in
                hits da_len for i in
                    found da_len f.show@ >= monotonic_ns f.until@ >= or if break end
                    f hits i da_get _find_path let path in
                        f path _find_program let pa pn in
                            said pa pn strlist_contains? if continue end
                            found da_len let n in
                                n f.varied_n@ * f.first!
                                f hits i da_get path n 200 < monotonic_ns vary_until < and _find_check not if continue end
                            end
                            said pa pn strlist_push said!
                            FindFound.size halloc as FindFound let d:FindFound in
                                path d.path! pa d.text! pn d.text_len! f.first@ d.first!
                                found d da_push found!
                            end
                        end
                    end
                end
            end
        end
        found da_len 0 == if 0 ret end
        f found _find_groups let firsts in
            f firsts firsts da_len 4 da_new _find_tell let picks in
                firsts da_len for g in
                    firsts g da_get as FindFound let first:FindFound in
                        g if "" puts end
                        f first picks firsts da_len 1 > _find_head
                        found da_foreach as FindFound let d:FindFound in d.group@ first.group@ == if f d _find_put_found end end end
                    end
                end
                picks da_len if f firsts 0 da_get picks 0 da_get _find_say_more end
            end
        end
        found da_len
    end
end

#find_example? [*, addr | len] -> [* | flag]
# An example for the search of words (3 4 -> 7), not a pattern of code: a value
# before an arrow and one after it.
word find_example?
    let a n in
        a n " -> " contains? not if 0 ret end
        a n ltrim let s sn in
            s u8@ is_digit? s u8@ '"' == or s u8@ '\'' == or if 1 ret end
            sn 2 < if 0 ret end
            s u8@ '-' == if s 1 + u8@ is_digit? ret end
            s u8@ '[' == not if 0 ret end
            # ([1 2] is a list, [* | x] a side of an effect)
            s 1 + sn 1 - ltrim if u8@ dup is_digit? over '-' == or swap ']' == or else drop 0 end
        end
    end
end

#_find_option [*, i:int | name:str] -> [* | value:int]
# The number after option i.
word _find_option
    let i a n in
        i 1 + argc >= if a n " needs a number" str_cat _find_bad end
        i 1 + arg parse_int not if a n " needs a number" str_cat _find_bad end
    end
end

#_find_tried [*] -> [*]
# A line for each word that is tried: its name, effect and module.
word _find_tried
    _find_rows @ 0 == if ret end
    _find_rows @ strlist_len for i in
        _find_rows @ i strlist_get '\t' split_char let c in
            c 0 strlist_get write_buf "  " write_buf c 4 strlist_get write_buf "  " write_buf c 3 strlist_get puts
            c strlist_free
        end
    end
end

#find_main [*] -> [* | status:int]
# Reads the arguments, searches and prints: 0 when something was found, else 1.
word find_main
    Find.size halloc dup Find.size memzero as Find 64 strbuf_new let f:Find text in
        f _find!
        5 f.seconds! 3 f.most! 10 f.show!
        1 0 let i given in
            while i argc < do
                i arg let a n in
                    given if text a n strbuf_append " " strbuf_append drop
                    elif a n "--" streq if 1 given!
                    elif a n "--words" streq if _find_tried 0 ret
                    elif a n "--fresh" streq if _find_fresh? not ret
                    elif a n "--time" streq if i a n _find_option f.seconds! i 1 + i!
                    elif a n "--most" streq if i a n _find_option 1 max 4 min f.most! i 1 + i!
                    elif a n "--show" streq if i a n _find_option f.show! i 1 + i!
                    else text a n strbuf_append " " strbuf_append drop end
                end
                i 1 + i!
            end
        end
        _FD_EXAMPLES _FD_VALUES * 8 * let table in
            table halloc f.goal! table halloc f.vals! table halloc f.new!
            FindShared.size _find_shared as FindShared f.sh!
            _FD_STATES FindState.size * _find_shared as FindState f.states!
            _FD_HITS FindHit.size * _find_shared as FindHit f.hits!
            _FD_BLOBS _find_shared f.blobs!
            _FD_BUCKETS 8 * _find_shared f.buckets!
            64 da_new f.steps!
            f _find_consts f _find_words
            f.steps@ da_len 8 + _find_shared f.bad!
            0x20000 _find_shared 0x18000 + f.top!
            _FD_TEXT _FD_PAGE 2 * + _FD_VALUES * _find_shared f.bufs!
            _FD_VALUES for i in f i _find_buf _FD_PAGE 0 syscall.mprotect ignore end
            _FD_EXAMPLES _FD_VALUES * _FD_TEXT 16 + * 5 * _find_shared f.out!
            # the state everything begins with
            table halloc let in_ in
                in_ f.in!
                f in_ text strbuf_str _find_read let types count in
                    f f.new@ in_ table memcpy 2drop drop
                    text strbuf_str f.asked_len! f.asked!
                    types f.got_types! count f.got_count! 1 count shl 1 - f.got_depends!
                    f -1 -1 0 _find_keep
                end
            end
        end
        monotonic_ns f.seconds@ 1000000000 * + f.until!
        f _find_search
        f _find_show let shown in
            _find_say_odd
            shown 0 == if
                "nothing does that: " ewrite_buf _find_rows @ strlist_len int>str ewrite_buf " words were tried, " ewrite_buf
                f.sh@ FindShared.tries@ int>str ewrite_buf " times\n" ewrite_buf 1 ret
            end
            shown f.show@ >= f.examples@ 1 == and f.told@ not and if "(more examples leave fewer: 3 4 -> 7 ; 5 5 -> 10)\n" ewrite_buf end
        end
        0
    end
end
