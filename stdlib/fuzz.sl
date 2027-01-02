# fuzz - runs a word with many inputs and tells which make it fail
#
# This is the part of `l2 fuzz` that runs in the program it builds: the
# plugin (plugins/fuzz.sl) describes the word (`fuzz_word`), its inputs and
# results (values.sl) and calls fuzz_main.  See docs/reference/fuzz.md for what
# it finds and its options.
#
# The process started keeps watch; a child runs the word again and again.
# What both need is in shared memory: the case being tried, the cases kept
# because they reached new code, the counts.  When the child ends or stops,
# the watcher has the case that did it, and starts another child; only a
# failure costs a fork.
#
# One run: the case's memory is made again (at the same addresses), the
# counters of the code's places are cleared, and the word is called with a
# data stack of its own, whose bounds are two pages no access is allowed to.
# After it: how many cells it left, what is next to its inputs, the blocks
# --check-memory guards, whether its texts can be read.  Code that ran for the
# first time (or more often than before) makes the case one to go on from.
#
# The child cannot do harm: a seccomp filter lets it use memory, its own
# descriptors, clocks and files opened for reading; any other system call
# ends it, and the word is not fuzzed further (--allow-system: no filter).

import stdlib.sl
import core/linux.sl
import lang/gvars.sl
import errno.sl
import core/io.sl
import core/mem.sl
import except.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import rand.sl
import process.sl
import time.sl
import lang/values.sl
import fuzz_state.sl
import fs.sl
import termios.sl
import lang/short_circuit.sl
import lang/is.sl

# What a failure is.
const FUZZ_CRASH 1          # a signal
const FUZZ_EXIT 2           # the process ended
const FUZZ_HANG 3
const FUZZ_EFFECT 4         # another number of cells than the effect says
const FUZZ_BELOW 5          # cells below its inputs changed
const FUZZ_RSTACK 6
const FUZZ_BEFORE 7         # written before the start of an input
const FUZZ_MEMORY 8         # --check-memory's
const FUZZ_THROW 9          # with --throws-fail
const FUZZ_SYSTEM 10        # a system call it may not make
const FUZZ_LEAK 11          # with --leaks
const FUZZ_DIFFER 12        # --same: the two words did not do the same
const FUZZ_RESULT 13        # a text it left cannot be read

const FUZZ_IDLE 0
const FUZZ_RUNNING 1        # in the word
const FUZZ_READING 2        # reading what it left

# How the child ends itself: a failure noted, it wants to start anew, all done.
const FUZZ_NOTED 90
const FUZZ_AGAIN 91
const FUZZ_DONE 92

const FUZZ_TEXT 8192        # the longest result text kept
const FUZZ_KEPT 0x2000000   # the bytes of the cases kept

struct FuzzShared
    field state i64
    field runs i64
    field throws i64
    field kept i64          # cases kept
    field places i64        # places of the code reached
    field kind i64          # the failure
    field which i64         # --same: the second word
    field detail i64        # cells left, a part's number ...
    field sig i64           # the signal
    field at ptr            # the address that faulted, and whether it was written
    field wrote i64
    field from_kill i64     # the signal was sent (a hang)
    field sysno i64
    field rng 24
    field slowest i64       # ns of the slowest run
    field text_len i64      # what it threw, or the first word's results
    field text 8192
    field text2_len i64
    field text2 8192
end

struct Fuzz
    field sh FuzzShared*
    field words ptr         # name, its length, address: of each word
    field calls ptr         # the code of each word's call, when it is not its name (dyn_arr.sl)
    field vs Vals*          # the inputs
    field shown_vs Vals*    # the same, to read them after the word
    field results ptr       # what it may leave: values, how many cells (dyn_arr.sl)
    field throws? i64       # it may throw
    field same i64          # two words that should do the same
    field has_main i64      # the program has a main (a test saved needs another)
    field map ptr           # the counters of the code's places
    field map_len i64
    field seen ptr          # shared: how often each was reached, a bit for each range
    field cur ptr           # shared: the case tried
    field slow ptr          # shared: the case of the slowest run
    field kept ptr          # shared: the cases kept, kept_size bytes each
    field kept_size i64
    field kept_max i64
    field stack ptr         # the word's data stack
    field top ptr
    field found ptr         # the case that failed, made smaller
    field lost ptr          # one that failed once, and not again
    field sb ptr
    field roots ptr         # what the word leaves: where the addresses of its blocks may be
    field errs i64          # the child's stderr
    field out i64           # its stdout
    field err_text ptr      # what it wrote there
    field err_len i64
    field single i64        # the child runs only the case cur
    field pid Pid
    # the options
    field seed i64
    field seeded i64
    field seconds i64
    field max_runs i64
    field limit i64         # ms a run may take
    field memory i64        # MB
    field max_text i64
    field throws_fail i64
    field leaks i64
    field all i64
    field system i64
    field save ptr          # the directory a test is written to (0: none)
    field save_len i64
    field file ptr          # the program's file, for the test
    field file_len i64
    # the run's
    field sp ptr
    field null i64          # /dev/null
    field tty i64
    field pollfd ptr
    field until i64         # when the time is over
    field target i64        # the failure being made smaller
    field rdiff i64
    field err i64
    field threw i64
    field list i64          # --same: where the changes of the program's cells are noted (fuzz_state.sl)
    field began i64
    field deadline i64      # of making a case smaller
    field failures i64
    field known ptr         # signatures of the failures told (--all)
    field odd i64           # failures that did not come again
    field late i64          # runs that took too long, once only
    field shown i64         # when the last line about the progress was written
end

const _FZ_STACK 65536
const _FZ_CANARY 0x5ca1ab1e5ca1ab1e

global _fz:Fuzz
global _fz_rax            # where a point's code keeps rax (plugins/fuzz.sl)
global _fz_sh:FuzzShared  # its shared part (the signal handler's)
sized_global _fz_old 512  # the handlers there were, by signal

[*] -> [* | f:Fuzz]
word _fz_f _fz@ end

# ---------------------------------------------------------------------------
#  What is near the machine
# ---------------------------------------------------------------------------

# Calls the word with sp as its data stack pointer: the pointer after it, and by how
# many bytes it moved the return stack's.
[*, fn:ptr | sp:ptr] -> [*, sp:ptr | moved:int]
:asm _fz_switch {
    mov rsi, [r12]
    mov rax, [r12 + 8]
    push rbp
    push rbx
    push r14
    push r15
    push r13
    push r12
    mov r12, rsi
    call rax
    mov rdx, r12
    mov rcx, r13
    pop r12
    pop r13
    pop r15
    pop r14
    pop rbx
    pop rbp
    sub rcx, r13
    mov [r12 + 8], rdx
    mov [r12], rcx
}
;

# n bytes (a multiple of 8) of 0.
[*, map:ptr:rdi | n:int:rcx] -> [*]
:asm _fz_clear {
    shr rcx, 3
    xor eax, eax
    rep stosq
}
;

# The counters against those seen: how many places were reached for the first
# time, and how many another number of times than before (1, 2, 3, 4 to 7, 8
# to 15, 16 to 31, 32 to 127, more).
[*, map:ptr:rdi, seen:ptr:rsi | n:int:rcx] -> [*, places:int:rax | ranges:int:rdx]
:asm _fz_news {
    push rbx
    push rbp
    xor ebp, ebp                ; up to there, 8 at a time
    xor eax, eax
    xor edx, edx
    xor r8d, r8d
    lea r11, [rel .class]
    pxor xmm4, xmm4
.eight:
    cmp r8, rbp
    jb .some
    lea r9, [r8 + 64]           ; 64 at a time while none of them ran
    cmp r9, rcx
    ja .few
    movdqu xmm0, [rdi + r8]
    movdqu xmm1, [rdi + r8 + 16]
    movdqu xmm2, [rdi + r8 + 32]
    movdqu xmm3, [rdi + r8 + 48]
    por xmm0, xmm1
    por xmm2, xmm3
    por xmm0, xmm2
    pcmpeqb xmm0, xmm4
    pmovmskb r10d, xmm0
    cmp r10d, 0xffff
    mov rbp, r9
    jne .some
    mov r8, r9
    jmp .eight
.few:
    cmp r8, rcx
    jae .done
.some:
    mov r9, [rdi + r8]
    test r9, r9
    jz .next
.byte:
    movzx r10d, r9b
    test r10d, r10d
    jz .skip
    movzx r10d, byte [r11 + r10]
    movzx ebx, byte [rsi + r8]
    test r10d, ebx
    jnz .skip
    cmp ebx, 1
    adc rax, 0
    inc rdx
    or [rsi + r8], r10b
.skip:
    inc r8
    shr r9, 8
    jnz .byte
    add r8, 7
    and r8, -8
    jmp .eight
.next:
    add r8, 8
    jmp .eight
.class:
    db 0, 1, 2, 4
    times 4 db 8
    times 8 db 16
    times 16 db 32
    times 96 db 64
    times 128 db 128
.done:
    pop rbp
    pop rbx
}
;

# Ends the child, with none of --check-memory's last checks.
[* | status:int:rdi] -> [*]
:asm _fz_exit {
    mov eax, 231
    syscall
}
;
noreturn

# The signal handler: notes the address, whether it was written, who sent the
# signal and the system call that was refused, then goes to the handler there
# was (--crash-handler's, which tells the words and ends the process).
[*] -> [* | handler:ptr]
:asm _fz_on_fault {
    lea rax, [rel .handler]
    sub r12, 8
    mov [r12], rax
    jmp .end
.handler:
    mov rax, [rel _fz_sh_global]
    movsxd rcx, edi
    mov [rax + 64], rcx
    mov rcx, [rsi + 16]
    mov [rax + 72], rcx
    mov rcx, [rdx + 192]
    shr rcx, 1
    and ecx, 1
    mov [rax + 80], rcx
    movsxd rcx, dword [rsi + 24]
    mov [rax + 96], rcx
    lea rax, [rel _fz_old_global]
    movsxd rcx, edi
    jmp [rax + rcx * 8]
.end:
}
;

# The handler for the signals of a crash and of a refused system call (told
# as --crash-handler tells a crash).
[*] -> [*]
word _fz_faults
    64 halloc 0 let act restorer in
        5 for i in
            i match [0] => 11 [1] => 7 [2] => 8 [3] => 4 [_] => 31 end let sig in
                sig 0 act 8 syscall.rt_sigaction ignore
                sig 31 == if act _fz_old 88 + @ ! act 16 + restorer ! else act 16 + @ restorer! end
                _fz_old sig 8 * + act @ !
                act _fz_on_fault !
                # (SA_SIGINFO, SA_ONSTACK, SA_RESTORER, SA_NODEFER, SA_RESETHAND)
                act 8 + 0xcc000004 !
                act 24 + 0 !
                sig act 0 8 syscall.rt_sigaction ignore
            end
        end
        act hfree
    end
end

# The system calls the word may make, whatever they are given.
[*] -> [* | s:str]
word _fz_calls
    "0 1 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 32 33 35 36 37 38 39 60 63 72 77 78 79 80 89 96 97 98 99 100 102 104 107 108 110 111 131 158 186 201 202 204 213 217 228 229 230 231 232 233 262 267 269 270 271 273 281 283 286 287 290 291 292 293 295 296 302 318 319 324 332 334 436 439"
end

# One instruction of the filter.
[*, sb:ptr, code:int, jt:int, jf:int | k:int] -> [* | sb:ptr]
word _fz_bpf
    let sb code jt jf k in
        sb code 2 strbuf_append_le jt 1 strbuf_append_le jf 1 strbuf_append_le k 4 strbuf_append_le
    end
end

const _FZ_LOAD 0x20
const _FZ_EQ 0x15
const _FZ_SET 0x45
const _FZ_RET 6
const _FZ_ALLOW 0x7fff0000
const _FZ_TRAP 0x00030000

# No system call from here on that changes anything outside the process.  (The
# error: the kernel has no filters.)
[*] -> [* | err:Err]
word _fz_sandbox
    1024 strbuf_new getpid let sb me in
        # (another architecture's calls: no)
        sb _FZ_LOAD 0 0 4 _fz_bpf _FZ_EQ 1 0 0xc000003e _fz_bpf _FZ_RET 0 0 _FZ_TRAP _fz_bpf
        _FZ_LOAD 0 0 0 _fz_bpf drop
        _fz_calls let a n in
            0 let v in
                n for i in
                    a i + u8@ dup ' ' == if drop else '0' - v 10 * + v! end
                    i 1 + n == or-if a i + 1 + u8@ ' ' == end if
                        a i + u8@ ' ' != if sb _FZ_EQ 0 1 v _fz_bpf _FZ_RET 0 0 _FZ_ALLOW _fz_bpf drop end
                        0 v!
                    end
                end
            end
        end
        # (open, openat: not for writing, nor a new file)
        sb _FZ_EQ 0 4 2 _fz_bpf _FZ_LOAD 0 0 24 _fz_bpf _FZ_SET 1 0 0x410243 _fz_bpf _FZ_RET 0 0 _FZ_ALLOW _fz_bpf _FZ_RET 0 0 _FZ_TRAP _fz_bpf
        _FZ_EQ 0 4 257 _fz_bpf _FZ_LOAD 0 0 32 _fz_bpf _FZ_SET 1 0 0x410243 _fz_bpf _FZ_RET 0 0 _FZ_ALLOW _fz_bpf _FZ_RET 0 0 _FZ_TRAP _fz_bpf
        # (kill, tgkill: itself)
        _FZ_EQ 1 0 62 _fz_bpf _FZ_EQ 0 4 234 _fz_bpf _FZ_LOAD 0 0 16 _fz_bpf _FZ_EQ 0 1 me as int _fz_bpf _FZ_RET 0 0 _FZ_ALLOW _fz_bpf _FZ_RET 0 0 _FZ_TRAP _fz_bpf
        _FZ_RET 0 0 _FZ_TRAP _fz_bpf drop
        16 halloc let prog in
            prog sb strbuf_len 8 / !
            prog 8 + sb strbuf_data !
            # (PR_SET_NO_NEW_PRIVS, PR_SET_SECCOMP)
            38 1 0 0 0 syscall.prctl ?ret
            22 2 prog 0 0 syscall.prctl
        end
    end
end

# ---------------------------------------------------------------------------
#  One run, in the child
# ---------------------------------------------------------------------------

# The failure noted, unless there is one.
[*, kind:int | detail:int] -> [* | kind:int]
word _fz_fail
    _fz_f let kind detail f:Fuzz in
        f.sh@ let sh:FuzzShared in
            sh.kind@ 0 == if kind sh.kind! detail sh.detail! end
            sh.kind@
        end
    end
end

# The text the watcher is told: what was thrown, or a word's results.
[*, s:str | second:bool] -> [*]
word _fz_keep_text
    _fz_f let a n second f:Fuzz in
        n FUZZ_TEXT min let k in
            f.sh@ let sh:FuzzShared in
                second if sh.text2.addr k sh.text2_len! else sh.text.addr k sh.text_len! end
                a k memcpy 2drop
            end
        end
    end
end

# How many cells the word left (below 0: it took that many more than its
# inputs).
[* | f:Fuzz] -> [* | n:int]
word _fz_cells let f:Fuzz in f.top@ f.sp@ - 8 / end end

# What describes the cells it left: the alternative of the comment with that
# many (0: none).
[* | f:Fuzz] -> [* | vs:ptr]
word _fz_result
    let f:Fuzz in
        f _fz_cells let n in
            f.results@ da_len 2 / for i in
                f.results@ i 2 * 1 + da_get n == if f.results@ i 2 * da_get ret end
            end
        end
        0
    end
end

# The cells left, the first one first.
[*, f:Fuzz | to:ptr] -> [*]
word _fz_ordered
    let f:Fuzz to in f _fz_cells for i in to i 8 * + f.top@ i 1 + 8 * - @ ! end end
end

# Calls word w with the case's values: f.sp@, f.threw@, f.err@ after it.
[*, f:Fuzz, w:int | c:ptr] -> [*]
word _fz_call
    let f:Fuzz w c in
        f.sh@ let sh:FuzzShared in
            f.vs@ c vals_build
            f.top@ let top in
                8 for i in top i 8 * + _FZ_CANARY ! end
                f.vs@ Vals.args@ f.vs@ Vals.cells@ let args n in
                    n for i in top i 1 + 8 * - args i 8 * + @ ! end
                    top n 8 * - f.sp!
                end
                0 f.threw! 0 f.rdiff!
ifdef __L2_CHECK_MEMORY
                _mc_run_begin
endif
                w sh.which!
                FUZZ_RUNNING sh.state!
                f.stack@ top stack_bounds_set
                try
                    f.words@ da_data w 24 * + 16 + @ f.sp@ _fz_switch f.rdiff! f.sp!
                catch
                    f.err! 1 f.threw!
                end
                0 0 stack_bounds_set
                FUZZ_IDLE sh.state!
                f.same@ if f.list@ _fs_take end
            end
        end
    end
end

# Reads the texts left: a crash here is their fault.  When the last cell says
# no (0 or below), they need not be there.
[*, f:Fuzz | vs:Vals] -> [*]
word _fz_readable
    let f:Fuzz vs:Vals in
        vs vals_len 0 == if ret end
        vs vs vals_len 1 - vals_part let last:ValPart in
            last.kind@ is? [VAL_INT | VAL_ANY] if f.sp@ @ 0 <= if ret end end
        end
        f.sh@ FUZZ_READING FuzzShared.state!
        f.top@ let p in
            vs vals_len for i in
                vs i vals_part let t:ValPart in
                    t.owner@ 0 < if
                        -8 p+!
                        t.kind@ VAL_TEXT == if
                            -8 p+!
                            p 8 + @ p @ 0x100000 min let a n in
                                0 n for k in a k + u8@ + end drop
                                n 0 > if f.sh@ a u8@ a n + 1 - u8@ + FuzzShared.detail! f.sh@ 0 FuzzShared.detail! end
                            end
                        end
                    end
                end
            end
        end
        f.sh@ FUZZ_IDLE FuzzShared.state!
    end
end

# Blocks nothing that is left leads to.  A word may keep one for its next call: it leaks only
# when each of three more runs leaves more blocks.
[*, f:Fuzz, w:int | c:ptr] -> [* | leaks:int]
word _fz_leaks
ifdef __L2_CHECK_MEMORY
    let f:Fuzz w c in
        f _fz_leaked dup 0 == if ret end drop
        # (what it says the first time is enough)
        0 2 as Fd 0 1 seek ignore let n said in
            3 for
                _mc_live f w c _fz_call let before in
                    f _fz_leaked n!
                    2 said syscall.ftruncate ignore 2 as Fd said 0 seek ignore drop
                    n 0 == _mc_live before <= or if 2 0 syscall.ftruncate ignore 2 as Fd 0 0 seek ignore drop 0 ret end
                end
            end
            n
        end
    end
elsedef
    drop 2drop 0
endif
end

ifdef __L2_CHECK_MEMORY
# The run's blocks that neither the cells left nor the inputs lead to.
[* | f:Fuzz] -> [* | leaks:int]
word _fz_leaked
    let f:Fuzz in
        f.roots@ strbuf_reset let sb in
            f _fz_cells 0 max for i in sb f.top@ i 1 + 8 * - @ 8 strbuf_append_le drop end
            f.vs@ let vs:Vals in
                vs vals_len for i in
                    vs i vals_part let t:ValPart in
                        t.kind@ VAL_STRUCT == t.at@ 0 != and if sb t.at@ t.room@ 8 / 8 * strbuf_append drop end
                        t.kind@ VAL_LIST == t.at@ 0 != and if sb t.at@ t.slot@ t.at@ - strbuf_append drop end
                    end
                end
                # (and what the lists have grown into)
                vs.more@ dup if as __VlMore let m:__VlMore in sb m.from@ m.at@ m.from@ - m.end_@ m.from@ - min strbuf_append drop end else drop end
            end
            # (what it put into the program's globals)
            f.same@ if f.list@ let k in k _fs_count for i in sb k i _fs_note nip 8 strbuf_append_le drop end end end
            sb strbuf_data sb strbuf_len 8 / _mc_run_leaks
        end
    end
end
endif

# A law: which texts left are a part of an input.  One side's may be new
# memory, which its caller frees, only when the other's is too.
[*, f:Fuzz, vs:Vals | cells:ptr] -> [*]
word _fz_owners
    let f:Fuzz vs:Vals cells in
        vs vals_len for i in
            vs i vals_part let t:ValPart in
                t.owner@ 0 >= if continue end
                cells @ let a in
                    t.kind@ VAL_TEXT == if
                        cells 8 + @ 0 > if f.vs@ a vals_owner else -1 end let o in
                            o 0 >= if
                                f.sb@ "\n" strbuf_append t.name@ t.name_len@ strbuf_append " is a part of the input " strbuf_append
                                f.vs@ o vals_part let p:ValPart in p.name@ p.name_len@ strbuf_append drop end
                            end
                        end
                        8 cells+!
                    end
                end
                8 cells+!
            end
        end
    end
end

# --same: what the word did, as text.
[*, f:Fuzz | w:int] -> [*]
word _fz_told
    let f:Fuzz w in
        f.sb@ strbuf_reset let sb in
            f.threw@ if
                sb "throws " strbuf_append f.err@ err_msg strbuf_append drop
            else
                f _fz_result let vs in
                    vs and-if f _fz_cells 0 == end if
                        sb "nothing" strbuf_append drop
                    elif vs if
                        f _fz_cells 1 + 8 * halloc let cells in
                            f cells _fz_ordered
                            f.sh@ FUZZ_READING FuzzShared.state!
                            sb vs as Vals cells f.vs@ vals_show drop
                            f.calls@ da_len 0 != if f vs as Vals cells _fz_owners end
                            f.sh@ FUZZ_IDLE FuzzShared.state!
                            cells hfree
                        end
                    else
                        sb f _fz_cells strbuf_append_int " cells" strbuf_append drop
                    end
                end
            end
            f.vs@ vals_memory? if sb "\ninputs after it: " strbuf_append f.shown_vs@ f.vs@ Vals.args@ f.vs@ vals_show drop end
            f.out@ as Fd 0 1 seek ignore let n in
                n 0 > if
                    n FUZZ_TEXT min let k in
                        k halloc let b in
                            f.out@ b k 0 syscall.pread64 0 max let got in
                                sb "\nwrites " strbuf_append b got vals_quote drop
                            end
                            b hfree
                        end
                    end
                    f.out@ 0 syscall.ftruncate ignore
                    f.out@ as Fd 0 0 seek ignore drop
                end
            end
            sb strbuf_str w _fz_keep_text
        end
    end
end

# What the run did wrong (0: nothing).
[*, f:Fuzz, w:int | c:ptr] -> [* | kind:int]
word _fz_check
    let f:Fuzz w c in
        f.sh@ let sh:FuzzShared in
            f.threw@ if
                1 sh.throws+!
                f.throws_fail@ if f.err@ err_msg 0 _fz_keep_text FUZZ_THROW 0 _fz_fail ret end
            else
                f.rdiff@ if FUZZ_RSTACK f.rdiff@ 8 / _fz_fail ret end
                f.results@ da_len 0 != f _fz_result 0 == and if FUZZ_EFFECT f _fz_cells _fz_fail ret end
                8 for i in f.top@ i 8 * + @ _FZ_CANARY != if FUZZ_BELOW i 1 + _fz_fail ret end end
            end
            f.vs@ vals_damage let i in i 0 >= if FUZZ_BEFORE i _fz_fail ret end end
ifdef __L2_CHECK_MEMORY
            _mc_run_end 0 != if FUZZ_MEMORY 0 _fz_fail ret end
endif
            f.threw@ not if
                f _fz_result dup if f swap as Vals _fz_readable else drop end
            end
            f.leaks@ if f w c _fz_leaks let n in n if FUZZ_LEAK n _fz_fail ret end end end
            0
        end
    end
end

# How many blocks a law's right side has just left that nothing leads to, when the left one
# leaves fewer (else 0).
[*, f:Fuzz | c:ptr] -> [* | leaks:int]
word _fz_loses
ifdef __L2_CHECK_MEMORY
    let f:Fuzz c in
        f _fz_leaked let n in
            n 0 == if 0 ret end
            2 0 syscall.ftruncate ignore 2 as Fd 0 0 seek ignore drop
            f 0 c _fz_call f _fz_leaked n >= if 0 ret end
            f 1 c _fz_call
            f 1 c _fz_leaks
        end
    end
elsedef
    2drop 0
endif
end

# Side w once more, for the changes it makes: nobody looks at the rest.
[*, f:Fuzz, w:int, c:ptr | list:int] -> [*]
word _fz_quiet_call
    let f:Fuzz w c k in
        f.vs@ vals_close
        k f.list! f w c _fz_call
        f.threw@ if f.err@ err_free end
        f.out@ 0 syscall.ftruncate ignore f.out@ as Fd 0 0 seek ignore drop
    end
end

# Whether the sides leave the program's globals differently (their changes are in the
# lists 0 and 1), each time they run; then the texts the watcher tells say how.
[*, f:Fuzz | c:ptr] -> [* | bool]
word _fz_state_differs
    let f:Fuzz c in
        begin
            0 1 _fs_diff let n in
                n 0 == if 0 ret end
                # (three times: a clock goes on between two runs only now and then)
                3 for i in
                    f 0 c 2 _fz_quiet_call f 1 c 3 _fz_quiet_call
                    n _fs_sure n!
                    n 0 == if break end
                end
                n 0 == if continue end
                f.sh@ let sh:FuzzShared in
                    2 for i in
                        i if sh.text2.addr sh.text2_len@ else sh.text.addr sh.text_len@ end let a k in
                            f.sb@ strbuf_reset a k strbuf_append n i _fs_tell strbuf_str i _fz_keep_text
                        end
                    end
                end
                1 ret
            end
        again
    end
end

# The case run, by both words when there are two (0: nothing wrong).
[*, f:Fuzz | c:ptr] -> [* | kind:int]
word _fz_run
    let f:Fuzz c in
        f.sh@ let sh:FuzzShared in
            f.map@ f.map_len@ _fz_clear
            0 f.list! f 0 c _fz_call
            f.same@ if f 0 _fz_told end
            f 0 c _fz_check let kind in
                f.threw@ if f.err@ err_free end
                kind if kind ret end
            end
            f.same@ if
                f.vs@ vals_close
                1 f.list! f 1 c _fz_call
                f 1 _fz_told
                f 1 c _fz_check let kind in
                    f.threw@ if f.err@ err_free end
                    kind if kind ret end
                end
                sh.text.addr sh.text_len@ sh.text2.addr sh.text2_len@ streq not if FUZZ_DIFFER 0 _fz_fail ret end
                f c _fz_state_differs if FUZZ_DIFFER 0 _fz_fail ret end
                # (a law: its right side may not lose more memory than the left one)
                f.calls@ da_len 0 != f.threw@ not and if f c _fz_loses let n in n if FUZZ_LEAK n _fz_fail ret end end end
            end
            f.vs@ vals_close
            0
        end
    end
end

# ---------------------------------------------------------------------------
#  The child
# ---------------------------------------------------------------------------

# The next case to try, in f.cur@: a new one, or a kept one changed.
[* | f:Fuzz] -> [*]
word _fz_next
    let f:Fuzz in
        f.sh@ let sh:FuzzShared in
            sh.rng.addr f.vs@ sh.kept@ f.kept_max@ min let rng vs n in
                n 0 == or-if rng 20 rng_below 0 == end if vs f.cur@ rng vals_draw ret end
                # (the later ones more often: they got further)
                rng n rng_below rng 2 rng_below if rng n rng_below max end let k in
                    f.kept@ k f.kept_size@ * + f.kept@ rng n rng_below f.kept_size@ * + let from other in
                        vs f.cur@ from vals_copy
                        vs f.cur@ rng other vals_mutate
                    end
                end
            end
        end
    end
end

# Keeps the case when it reached code none did before.
[* | f:Fuzz] -> [*]
word _fz_keep
    let f:Fuzz in
        f.sh@ let sh:FuzzShared in
            f.map@ f.seen@ f.map_len@ _fz_news let places ranges in
                places sh.places+!
                ranges if
                    # (full: in place of any)
                    sh.kept@ f.kept_max@ < if sh.kept@ else sh.rng.addr f.kept_max@ rng_below end let k in
                        f.vs@ f.kept@ k f.kept_size@ * + f.cur@ vals_copy
                    end
                    1 sh.kept+!
                end
            end
        end
    end
end

# The most memory the process had.
[*] -> [* | kb:int]
word _fz_grown
    144 halloc let ru in
        0 ru syscall.getrusage ignore
        ru 32 + @ ru hfree
    end
end

# What a child does first: its descriptors, the handlers, and the limits of what it may do.
[* | f:Fuzz] -> [*]
word _fz_locked_in
    let f:Fuzz in
        # (ends with its parent)
        1 9 0 0 0 syscall.prctl ignore
        f.errs@ 2 syscall.dup2 ignore
        f.out@ dup 0 < if drop f.null@ end 1 syscall.dup2 ignore
        f.null@ 0 syscall.dup2 ignore
        _fs_begin
        # (SIGXFSZ, SIGPIPE, SIGINT)
        25 signal_ignore ignore 13 signal_ignore ignore
        _fz_faults
        16 halloc let lim in
            lim 0x1000000 ! lim 8 + 0x1000000 ! 1 lim syscall.setrlimit ignore
            lim f.memory@ 0x100000 * ! lim 8 + lim @ ! 9 lim syscall.setrlimit ignore
            lim 0 ! lim 8 + 0 ! 4 lim syscall.setrlimit ignore
        end
        f.system@ not if
            _fz_sandbox if "l2 fuzz: this kernel has no seccomp filters, so the word cannot be kept from changing files and starting programs: --allow-system runs it anyway\n" ewrite_buf FUZZ_NOTED _fz_exit end
        end
    end
end

# What the child does; it does not come back.
[* | f:Fuzz] -> [*]
word _fz_child
    let f:Fuzz in
        f _fz_locked_in
        f.sh@ let sh:FuzzShared in
            f.single@ if f f.cur@ _fz_run if FUZZ_NOTED else FUZZ_DONE end _fz_exit end
            0 _fz_grown monotonic_ns let i first t0 in
                begin
                    sh.runs@ f.max_runs@ >= t0 f.until@ >= or if FUZZ_DONE _fz_exit end
                    i 255 band 255 == if
                        _fz_grown first - 131072 > if FUZZ_AGAIN _fz_exit end
                        2 as Fd 0 1 seek ignore 65536 > if 2 0 syscall.ftruncate ignore 2 as Fd 0 0 seek ignore drop end
                    end
                    1 i+!
                    f _fz_next
                    f f.cur@ _fz_run if FUZZ_NOTED _fz_exit end
                    1 sh.runs+!
                    monotonic_ns let t1 in
                        t1 t0 - t1 t0! let ns in
                            # (one that is slow is not gone on from: it would take the time of many)
                            ns 20000000 < if f _fz_keep end
                            # (after it: what runs here depends on the time, and has counters too)
                            ns 20000000 > if
                                # (twice more: a machine that is busy with other programs is slow too)
                                2 for j in
                                    monotonic_ns f f.cur@ _fz_run if drop FUZZ_NOTED _fz_exit end
                                    monotonic_ns swap - ns min ns!
                                end
                                monotonic_ns t0!
                                ns sh.slowest@ > if ns sh.slowest! f.vs@ f.slow@ f.cur@ vals_copy end
                            end
                        end
                    end
                again
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The watcher
# ---------------------------------------------------------------------------

# A line about how it goes, once a second, when stderr is a terminal.
[* | f:Fuzz] -> [*]
word _fz_progress
    let f:Fuzz in
        f.tty@ not if ret end
        monotonic_ns let now in
            now f.shown@ - 1000000000 < if ret end
            now f.shown!
            f.sh@ let sh:FuzzShared in
                f.sb@ strbuf_reset
                "\r" strbuf_append sh.runs@ strbuf_append_int " runs, " strbuf_append sh.places@ strbuf_append_int " places reached, " strbuf_append
                sh.kept@ strbuf_append_int " inputs kept  " strbuf_append strbuf_str ewrite_buf
            end
        end
    end
end

# Waits for the child, and ends it when a run takes too long.
[* | f:Fuzz] -> [* | status:int]
word _fz_wait
    let f:Fuzz in
        f.sh@ let sh:FuzzShared in
            f.pid@ pidfd_open ignore sh.runs@ sh.which@ monotonic_ns let fd runs which since in
                begin
                    f.pid@ 1 waitpid ignore let got status in
                        got f.pid@ == if fd if fd close ignore end status ret end
                    end
                    fd f _fz_poll
                    f _fz_progress
                    monotonic_ns let now in
                        sh.state@ FUZZ_IDLE == sh.runs@ runs != or sh.which@ which != or if
                            sh.runs@ runs! sh.which@ which! now since!
                        elif now since - f.limit@ 1000000 * > if
                            # (the crash handler tells where it is)
                            1 sh.from_kill!
                            f.pid@ 11 kill ignore
                            300 f _fz_give
                            f.pid@ 9 kill ignore
                        end
                    end
                again
            end
        end
    end
end

# Until the child ends, 20 ms at most.
[*, fd:Fd | f:Fuzz] -> [*]
word _fz_poll
    let fd f:Fuzz in
        fd 0 == if 1 sleep_ms ret end
        f.pollfd@ let p in
            p 0x100000000 fd bor ! 
            p 1 f.limit@ 5 / 1 max 20 min syscall.poll ignore
        end
    end
end

# Lets the child end by itself.
[*, ms:int | f:Fuzz] -> [*]
word _fz_give
    let ms f:Fuzz in
        f.pid@ pidfd_open let fd err in
            err if ms sleep_ms ret end
            f.pollfd@ 0x100000000 fd bor !
            f.pollfd@ 1 ms syscall.poll ignore
            fd close ignore
        end
    end
end

# A child, until it ends; what it does is the word's ([* | f:Fuzz] -> [*]).
[* | f:Fuzz] -> [* | status:int]
word _fz_start &_fz_child _fz_start_child end

[*, f:Fuzz | child:ptr] -> [* | status:int]
word _fz_start_child
    let f:Fuzz child in
        f.sh@ let sh:FuzzShared in
            FUZZ_IDLE sh.state! 0 sh.kind! 0 sh.which! 0 sh.detail! 0 sh.sig! 0 sh.at! 0 sh.from_kill! 0 sh.sysno! 0 sh.text_len! 0 sh.text2_len!
            f.errs@ 0 syscall.ftruncate ignore f.errs@ as Fd 0 0 seek ignore drop
            f.out@ 0 >= if f.out@ 0 syscall.ftruncate ignore f.out@ as Fd 0 0 seek ignore drop end
            fork let pid err in
                err 0 == pid 0 == and if f child call end
                err if "l2 fuzz: fork failed\n" ewrite_buf 2 exit end
                pid f.pid!
                f _fz_wait
            end
        end
    end
end

# The crash handler's first line without what it says of the address.
[* | f:Fuzz] -> [*]
word _fz_no_address
    let f:Fuzz in
        f.err_text@ f.err_len@ let a n in
            a n '\n' index_of_byte dup 0 < if drop n end
            a over " address " index_of let line at in
                a n "error: " starts_with? not at 0 < or if ret end
                a at 16 - 0 max + line at 16 - 0 max - ": " index_of at 16 - 0 max + let from in
                    a from + a line + n line - memmove
                    n line from - - f.err_len!
                end
            end
        end
    end
end

# What made the child end that way, in the shared part: 0 when nothing did,
# or a number that is the same for the same failure of another input.
[*, f:Fuzz | status:int] -> [* | sig:int]
word _fz_failed
    let f:Fuzz status in
        f.sh@ let sh:FuzzShared in
            f.errs@ f.err_text@ FUZZ_TEXT 0 syscall.pread64 0 max f.err_len!
            # (the address is told by the report, and is another each time)
            f _fz_no_address
            status wifexited if
                status wexitstatus let code in
                    code FUZZ_NOTED == sh.kind@ 0 != and if
                    elif sh.state@ FUZZ_RUNNING == if FUZZ_EXIT sh.kind! code sh.detail!
                        # (--check-dstack's stop)
                        f.err_text@ f.err_len@ "data stack underflow" contains? if FUZZ_CRASH sh.kind! end
                    elif code FUZZ_NOTED == if f.err_text@ f.err_len@ ewrite_buf 2 exit
                    else 0 ret end
                end
            else
                sh.from_kill@ if FUZZ_HANG
                elif sh.state@ FUZZ_READING == if FUZZ_RESULT
                elif sh.sig@ 31 == if FUZZ_SYSTEM
                elif status wtermsig 9 == sh.sig@ 0 == and sh.state@ FUZZ_IDLE == and if "l2 fuzz: the child was killed\n" ewrite_buf 2 exit 0
                else FUZZ_CRASH end sh.kind!
                sh.sig@ 0 == if status wtermsig sh.sig! end
            end
            sh.kind@ 31 * sh.which@ + let h in
                sh.kind@ match
                    [1] => h 31 * sh.sig@ + h!
                    [2] => h 31 * sh.detail@ + h!
                    [10] => h 31 * sh.sysno@ + h!
                    [_] => h h!
                end
                sh.kind@ is? [FUZZ_CRASH | FUZZ_MEMORY | FUZZ_LEAK] if
                    # (the first line, without its numbers and a plural's s: 1 element, 0 elements)
                    f.err_len@ for i in
                        f.err_text@ i + u8@ let b in
                            b '\n' == if break end
                            b '0' < b '9' > or b 's' != and if h 31 * b + h! end
                        end
                    end
                end
                h 0x7fffffffffffffff band 1 max
            end
        end
    end
end

# The case run in a child of its own.
[*, f:Fuzz | c:ptr] -> [* | sig:int]
word _fz_try
    let f:Fuzz c in
        f.vs@ f.cur@ c vals_copy
        1 f.single!
        f dup _fz_start _fz_failed
        0 f.single!
    end
end

# Whether the case fails as the one found (vals_shrink's question).
[* | c:ptr] -> [* | bool]
word _fz_fails?
    _fz_f let c f:Fuzz in
        monotonic_ns f.deadline@ > if 0 ret end
        f c _fz_try f.target@ ==
    end
end

# ---------------------------------------------------------------------------
#  The report
# ---------------------------------------------------------------------------

[*, f:Fuzz | w:int] -> [* | s:str]
word _fz_name let f:Fuzz w in f.words@ da_data w 24 * + dup @ swap 8 + @ end end

# What calls the word, in source: its name, or a law's side.
[*, f:Fuzz | w:int] -> [* | s:str]
word _fz_code
    let f:Fuzz w in
        f.calls@ da_len 0 == if f w _fz_name ret end
        f.calls@ w 2 * da_get f.calls@ w 2 * 1 + da_get
    end
end

# "1 cell", "3 cells".
[*, sb:ptr, n:int, one:str | more:str] -> [* | sb:ptr]
word _fz_count
    let sb n a an b bn in
        sb n strbuf_append_int " " strbuf_append n 1 == if a an else b bn end strbuf_append
    end
end

# What the run wrote to stderr first, without "error: ".
[*, f:Fuzz | sb:ptr] -> [* | sb:ptr]
word _fz_first_line
    let f:Fuzz sb in
        f.err_text@ f.err_len@ 2dup '\n' index_of_byte dup 0 >= if swap drop else drop end
        2dup "error: " starts_with? if swap 7 + swap 7 - end
        2dup "memcheck: " starts_with? if swap 10 + swap 10 - end
        sb -rot strbuf_append
    end
end

# The address a crash was about, when it is near an input.
[*, f:Fuzz | sb:ptr] -> [* | sb:ptr]
word _fz_where
    let f:Fuzz sb in
        f.sh@ let sh:FuzzShared in
            f.vs@ f.found@ vals_place
            f.vs@ sh.at@ vals_owner let i in
                i 0 < if sb ret end
                f.vs@ i vals_part let t:ValPart in
                    f.vs@ f.found@ i vals_bytes_of let n in
                        sb sh.wrote@ if "\n  it writes " else "\n  it reads " end strbuf_append
                        sh.at@ t.at@ n + >= if
                            sh.at@ t.at@ n + - 1 + "byte" "bytes" _fz_count " past the end of " strbuf_append
                            1 t.edge!
                        elif sh.at@ t.at@ < if
                            t.at@ sh.at@ - "byte" "bytes" _fz_count " before the start of " strbuf_append
                        else sh.at@ t.at@ - strbuf_append_int " bytes into " strbuf_append end
                        t.name@ t.name_len@ strbuf_append
                    end
                end
            end
        end
    end
end

# The failure in words.
[*, f:Fuzz | sb:ptr] -> [* | sb:ptr]
word _fz_what
    let f:Fuzz sb in
        f.sh@ let sh:FuzzShared in
            sb f sh.which@ _fz_name strbuf_append ": " strbuf_append
            sh.kind@ match
                [1] => f swap _fz_first_line f swap _fz_where
                [2] => "ends the program (exit " strbuf_append sh.detail@ strbuf_append_int ")" strbuf_append
                [3] => "still runs after " strbuf_append f.limit@ strbuf_append_int " ms" strbuf_append
                [4] => sh.detail@ 0 < if
                        "takes " strbuf_append sh.detail@ neg "cell" "cells" _fz_count " more than its inputs" strbuf_append
                    else
                        "leaves " strbuf_append sh.detail@ "cell" "cells" _fz_count ", and its effect says " strbuf_append
                        f.results@ da_len 2 / for i in i if " or " strbuf_append end f.results@ i 2 * 1 + da_get strbuf_append_int end
                    end
                [5] => "changes the stack below its inputs (cell " strbuf_append sh.detail@ strbuf_append_int " under them)" strbuf_append
                [6] => sh.detail@ 0 < if "leaves " else "takes " end strbuf_append sh.detail@ abs "cell" "cells" _fz_count
                    sh.detail@ 0 < if " on the return stack" else " too many from the return stack" end strbuf_append
                [7] => "writes just before the start of " strbuf_append f.vs@ sh.detail@ vals_part let t:ValPart in t.name@ t.name_len@ end strbuf_append
                [8] => f swap _fz_first_line
                [9] => "throws: " strbuf_append sh.text.addr sh.text_len@ strbuf_append
                [10] => "makes a system call that is not allowed here: " strbuf_append sh.sysno@ _fz_call_name strbuf_append
                [11] => f swap _fz_first_line
                [12] => "does not do what " strbuf_append f 0 _fz_name strbuf_append " does" strbuf_append
                [_] => "leaves a text that cannot be read" strbuf_append
            end
        end
    end
end

# The system calls that are worth a name.
[* | n:int] -> [* | s:str]
word _fz_call_name
    dup match
        [2] => "open, for writing" [257] => "openat, for writing"
        [41] => "socket" [42] => "connect" [44] => "sendto" [53] => "socketpair" [49] => "bind"
        [56] => "clone (a thread or a process)" [57] => "fork" [58] => "vfork" [59] => "execve" [435] => "clone3 (a thread or a process)"
        [62] => "kill, of another process" [200] => "tkill" [234] => "tgkill, of another process"
        [82] => "rename" [83] => "mkdir" [84] => "rmdir" [85] => "creat" [86] => "link" [87] => "unlink" [88] => "symlink"
        [90] => "chmod" [91] => "fchmod" [92] => "chown" [76] => "truncate" [81] => "fchdir" [258] => "mkdirat" [263] => "unlinkat" [264] => "renameat" [316] => "renameat2"
        [157] => "prctl" [160] => "setrlimit" [280] => "utimensat" [425] => "io_uring_setup" [321] => "bpf" [101] => "ptrace" [165] => "mount"
        [_] => dup 32 strbuf_new "number " strbuf_append swap strbuf_append_int strbuf_str
    end
    rot drop
end

# The call that repeats the failure, as source.
[* | f:Fuzz] -> [* | s:str]
word _fz_source
    let f:Fuzz in
        256 strbuf_new let sb in
            # (built: a text the word changed is told)
            f.vs@ f.found@ vals_place
            # (a law's: the side that is replaced, unless the other one fails by itself)
            sb f.vs@ f.found@ f f.sh@ FuzzShared.kind@ FUZZ_DIFFER == f.calls@ da_len 0 != and if 0 else f.sh@ FuzzShared.which@ end _fz_code vals_source strbuf_str
        end
    end
end

# A file for the test that is not there yet: DIR/fuzz_WORD.sl, _2.sl ...
[*, f:Fuzz | w:int] -> [* | path:str]
word _fz_test_path
    let f:Fuzz w in
        64 strbuf_new "fuzz_" strbuf_append let sb in
            f w _fz_name let a n in
                n for i in
                    a i + u8@ let b in
                        sb b is? ['0'..'9' | 'a'..'z' | 'A'..'Z'] if b else '_' end strbuf_append_char drop
                    end
                end
            end
            sb strbuf_len 1 let base k in
                begin
                    sb base strbuf_truncate k 1 > if "_" strbuf_append k strbuf_append_int end ".sl" strbuf_append drop
                    f.save@ f.save_len@ sb strbuf_str path_join
                    2dup exists? not if ret end
                    str_free 1 k+!
                again
            end
        end
    end
end

# The failure as a test of the project.
[*, f:Fuzz, what:str | call:str] -> [*]
word _fz_save
    let f:Fuzz wa wn ca cn in
        f.sh@ let sh:FuzzShared in
            f.save@ f.save_len@ mkdir_p ignore
            512 strbuf_new f sh.which@ _fz_test_path let sb pa pn in
                # (made absolute first: relative to the directory)
                f.file@ f.file_len@ path_abs f.save@ f.save_len@ path_abs path_relative let ia in_ in
                    sb "# What `l2 fuzz` found: " strbuf_append
                    wa wn 2dup '\n' index_of_byte dup 0 >= if swap drop else drop end strbuf_append
                    sh.kind@ FUZZ_MEMORY == if "\nflags \"--check-memory=full\"" strbuf_append end
                    "\n\nimport test.sl\n" strbuf_append
                    f.vs@ vals_len 0 > if "import lang/values.sl\n" strbuf_append end
                    "import " strbuf_append ia in_ "." starts_with? not if "./" strbuf_append end
                    ia in_ strbuf_append "\n\n" strbuf_append
                    sh.kind@ FUZZ_HANG == if "@timeout " strbuf_append f.limit@ 5 * strbuf_append_int "\n" strbuf_append end
                    "test \"" strbuf_append f sh.which@ _fz_name strbuf_append ": an input l2 fuzz found\"\n" strbuf_append
                    f.throws?@ f.sh@ FuzzShared.throws@ 0 != or sh.kind@ FUZZ_THROW != and let tries in
                        tries if "    try\n    " strbuf_append end
                        "    " strbuf_append ca cn strbuf_append
                        f.results@ da_len if
                            f.results@ 1 da_get for i in " drop" strbuf_append end
                        end
                        tries if "\n    end" strbuf_append end
                    end
                    "\nend\n" strbuf_append
                    f.has_main@ if "\n# (in place of the program's)\nword main run-tests end\n" strbuf_append end drop
                    pa pn sb strbuf_str file_write 0 < if
                        "l2 fuzz: cannot write " ewrite_buf pa pn ewrite_buf ecr
                    else
                        "  saved as " write_buf pa pn puts
                        sh.kind@ FUZZ_CRASH == if
                            "  a small program of it: l2 reduce " write_buf pa pn write_buf " -- 'l2 run {} 2>&1 | grep -q \"the test crashed\"'" puts
                        end
                    end
                end
            end
        end
    end
end

# Tells the failure of f.found@ (the shared part is its last run's).
[*, f:Fuzz | tries:int] -> [*]
word _fz_report
    let f:Fuzz tries in
        f.sh@ let sh:FuzzShared in
            f.vs@ vals_len for i in f.vs@ i vals_part 0 ValPart.edge! end
            f 256 strbuf_new _fz_what strbuf_str f _fz_source let wa wn ca cn in
                f.tty@ if "\r\e[K" ewrite_buf end
                wa wn puts
                sh.kind@ is? [FUZZ_HANG | FUZZ_SYSTEM] if f _fz_trace end
                sh.kind@ FUZZ_EXIT == if
                    f _fz_said
                    f.err_text@ f.err_len@ "out of memory" starts_with? if "  (when it may take that much: --range NAME=0..1000 keeps a number small, --memory MB gives more)" puts end
                end
                sh.kind@ is? [FUZZ_CRASH | FUZZ_MEMORY | FUZZ_LEAK] if f _fz_rest end
                sh.kind@ FUZZ_DIFFER == if
                    f 0 _fz_name write_buf ": " write_buf sh.text.addr sh.text_len@ _fz_indented
                    f 1 _fz_name write_buf ": " write_buf sh.text2.addr sh.text2_len@ _fz_indented
                end
                "\n    " write_buf ca cn puts "" puts
                f.calls@ da_len 0 != if
                    "  found after " write_buf f.sb@ strbuf_reset sh.runs@ 1 max "run" "runs" _fz_count strbuf_str write_buf "; seed " write_buf f.seed@ puti "" puts ret
                end
                "  found after " write_buf f.sb@ strbuf_reset sh.runs@ 1 max "run" "runs" _fz_count strbuf_str write_buf
                tries 0 > if ", made smaller in " write_buf f.sb@ strbuf_reset tries "try" "tries" _fz_count strbuf_str write_buf end
                f.seeded@ if else "; --seed " write_buf f.seed@ puti " finds it again" write_buf end
                "" puts
                f.save@ if f wa wn ca cn _fz_save end
            end
        end
    end
end

[* | s:str] -> [*]
word _fz_indented
    let a n in
        n for i in a i + u8@ dup '\n' == if drop "\n    " write_buf else drop a i + 1 write_buf end end
        "" puts
    end
end

# What it wrote to stderr, some of it.
[* | f:Fuzz] -> [*]
word _fz_said
    let f:Fuzz in
        f.err_text@ f.err_len@ 400 min let a n in
            while n 0 > and-if a n + 1 - u8@ '\n' == end do -1 n+! end
            n 0 > if "  " write_buf a n write_buf "\n" write_buf end
        end
    end
end

# The lines of stderr after the first one, but those about what called the
# word.
[* | f:Fuzz] -> [*]
word _fz_rest
    let f:Fuzz in
        f.err_text@ f.err_len@ 0 let a n line in
            while n 0 > do
                a n '\n' index_of_byte dup 0 < if drop n else 1 + end let k in
                    a k "_fz_switch" contains? if
                        # (a memcheck line: `allocated by halloc in f <- _fz_switch <- ...`)
                        a k " <- _fz_switch" index_of let e in e 0 > if a e write_buf "\n" write_buf else break end end
                    elif line 0 > a k "data stack: " starts_with? not and a k "error: " starts_with? not and if a k write_buf end
                    k a+! n k - n! 1 line+!
                end
            end
        end
    end
end

# Where it was when it was stopped, and what called that.
[* | f:Fuzz] -> [*]
word _fz_trace
    let f:Fuzz in
        f.err_text@ f.err_len@ " in word " let a n b bn in
            a n b bn index_of 0 < if ret end
            a n b bn index_of bn + let i in
                "  in " write_buf a i + n i - let b k in b b k '\n' index_of_byte 1 + write_buf end
            end
        end
        f _fz_rest
    end
end

# ---------------------------------------------------------------------------
#  The program
# ---------------------------------------------------------------------------

# Zeroed memory the child shares.
[* | size:int] -> [* | p:ptr]
word _fz_shared
    0 swap 3 33 -1 0 mmap dup 0 < if drop "l2 fuzz: no memory\n" ewrite_buf 2 exit end
end

[*, option:str | s:str] -> [* | n:int]
word _fz_number
    let a n b bn in
        b bn parse_int not if drop "l2 fuzz: " ewrite_buf a n ewrite_buf " needs a number\n" ewrite_buf 2 exit 0 end
    end
end

# --range NAME=LO..HI
[*, f:Fuzz | s:str] -> [*]
word _fz_range
    let f:Fuzz a n in
        a n '=' index_of_byte a n ".." index_of let e d in
            e 0 < d e < or if "l2 fuzz: --range takes NAME=LO..HI\n" ewrite_buf 2 exit end
            f.vs@ a e vals_find let i in
                i 0 < if "l2 fuzz: --range: no input is named " ewrite_buf a e ewrite_buf ecr 2 exit end
                f.vs@ i vals_part let t:ValPart in
                    t.kind@ VAL_INT != if "l2 fuzz: --range is for an integer\n" ewrite_buf 2 exit end
                    "--range" a e + 1 + d e - 1 - _fz_number t.lo!
                    "--range" a d + 2 + n d - 2 - _fz_number t.hi!
                end
            end
        end
    end
end

# Option i of the command line; how many arguments it was (0: not known).
[*, i:int | f:Fuzz] -> [* | taken:int]
word _fz_option
    let i f:Fuzz in
        i arg i 1 + argc < if i 1 + arg else "" end let a n v vn in
            a n "--throws-fail" streq if 1 f.throws_fail! 1 ret end
            a n "--leaks" streq if 1 f.leaks! 1 ret end
            a n "--all" streq if 1 f.all! 1 ret end
            a n "--allow-system" streq if 1 f.system! 1 ret end
            a n "--range" streq if 2 ret end
            a n "--save" streq if v f.save! vn f.save_len! 2 ret end
            a n "--file" streq if v f.file! vn f.file_len! 2 ret end
            a n "--seed" streq if a n v vn _fz_number f.seed! 1 f.seeded! 2 ret end
            a n "--time" streq if a n v vn _fz_number f.seconds! 2 ret end
            a n "--runs" streq if a n v vn _fz_number f.max_runs! 2 ret end
            a n "--limit" streq if a n v vn _fz_number 1 max f.limit! 2 ret end
            a n "--memory" streq if a n v vn _fz_number 64 max f.memory! 2 ret end
            a n "--max-text" streq if a n v vn _fz_number 1 max 60000 min f.max_text! 2 ret end
            # (`l2 compare`'s, which looks for them itself)
            a n is? ["--lines" | "--bytes"] if 1 ret end
            0
        end
    end
end

# Addresses that are the same in each run of the program (it starts itself
# again so): with them --seed repeats a run exactly.
[*] -> [*]
word _fz_fixed
    0xffffffff syscall.personality let p in
        p 0 < p 0x40000 band 0 != or if ret end
        p 0x40000 bor syscall.personality 0 < if ret end
        # (refused by some containers: then it goes on as it is)
        "/proc/self/exe\0" drop argv envp execve drop
    end
end

# Starts: the counters of the program's places (n bytes), then the options.
# fuzz_word, fuzz_inputs and fuzz_result say what is fuzzed, fuzz_main does it.
[*, map:ptr | n:int] -> [*]
word fuzz_start
    _fz_fixed
    let map n in
        Fuzz.size halloc dup Fuzz.size memzero dup _fz! as Fuzz let f:Fuzz in
            0 _fz_rax!
            map f.map! n 7 + -8 band f.map_len!
            f.map_len@ _fz_shared f.seen!
            FuzzShared.size _fz_shared dup _fz_sh! as FuzzShared f.sh!
            8 da_new f.words! 8 da_new f.calls! 8 da_new f.results! 8 da_new f.known!
            1024 strbuf_new f.sb! 0x20000 strbuf_new f.roots! FUZZ_TEXT halloc f.err_text! 8 halloc f.pollfd!
            rng_entropy 0x7fffffff band f.seed!
            10 f.seconds! 0x7fffffffffffffff f.max_runs! 1000 f.limit! 1024 f.memory! 256 f.max_text!
            1 let i in
                while i argc < and-if i arg "--" streq not end do
                    i f _fz_option dup 0 == if drop "l2 fuzz: unknown option " ewrite_buf i arg ewrite_buf ecr 2 exit end
                    i+!
                end
            end
        end
    end
end

# The most bytes of a text (--max-text).
[*] -> [* | n:int]
word fuzz_max_text _fz_f Fuzz.max_text@ end

# The word to run; a second one must do the same.
[*, name:str | fn:ptr] -> [*]
word fuzz_word
    _fz_f let a n fn f:Fuzz in
        f.words@ da_len 3 / f.same!
        f.words@ a da_push n da_push fn da_push f.words!
    end
end

# The two sides of a law (law.sl), the left one first; code is what the side is in
# source.
[*, code:str | fn:ptr] -> [*]
word fuzz_side
    _fz_f let a n fn f:Fuzz in
        f.words@ da_len 0 == if "the left side" else "the right side" end fn fuzz_word
        f.calls@ a da_push n da_push f.calls!
    end
end

# A line about the inputs.
[* | s:str] -> [*]
word fuzz_note "note: " write_buf puts end

# The program has a main of its own.
[*] -> [*]
word fuzz_has_main 1 _fz_f swap Fuzz.has_main! end

[* | vs:Vals] -> [*]
word fuzz_inputs let vs:Vals in _fz_f vs Fuzz.vs! end end

# What the word may leave: one way of its effect.
[*, vs:Vals | cells:int] -> [*]
word fuzz_result
    _fz_f let vs n f:Fuzz in f.results@ vs da_push n da_push f.results! end
end

# The same description, to read the values with.
[* | vs:Vals] -> [* | vs:Vals]
word _fz_shadow
    let vs:Vals in
        Vals.size halloc as Vals let to:Vals in
            to vs Vals.size memcpy 2drop
            vs vals_len da_new to.parts!
            vs vals_len for i in
                ValPart.size halloc let t in
                    t vs i vals_part ValPart.size memcpy 2drop
                    to.parts@ t da_push to.parts!
                end
            end
            to
        end
    end
end

[*, f:Fuzz | sig:int] -> [* | bool]
word _fz_seen_before?
    let f:Fuzz sig in
        f.known@ da_len for i in f.known@ i da_get sig == if 1 ret end end
        0
    end
end

# Runs f.found@ again: whether it fails as it did.  (One at the edge of the
# time limit does so only now and then.)
[* | f:Fuzz] -> [* | bool]
word _fz_again?
    let f:Fuzz in
        3 for f f.found@ _fz_try f.target@ == if 1 ret end end
        0
    end
end

# A case failed (f.cur@): once more, made smaller, told.
[*, f:Fuzz | sig:int] -> [*]
word _fz_take
    let f:Fuzz sig in
        f sig _fz_seen_before? if ret end
        f.vs@ f.found@ f.cur@ vals_copy
        # (_fz_failed wrote what this one was)
        f.sh@ FuzzShared.kind@ FUZZ_HANG == f.sh@ FuzzShared.throws@ f.limit@ monotonic_ns 0 let late throws limit t0 hang in
            f f.found@ _fz_try let sig2 in
                # (the time is real time: another program may have had the processor)
                sig2 0 == late and if 1 f.late+! ret end
                sig2 0 == if
                    f.vs@ f.lost@ f.found@ vals_copy 1 f.odd+! ret
                end
                sig2 f.target!
            end
            f.target@ sig != if f f.target@ _fz_seen_before? if ret end end
            f.sh@ FuzzShared.kind@ FUZZ_HANG == hang!
            hang if limit 100 max 200 min limit min f.limit! end
            monotonic_ns 10000000000 + f.deadline!
            f.vs@ vals_case f.vs@ over f.found@ vals_copy
            f.vs@ f.found@ &_fz_fails? vals_shrink let whole tries in
                # (its last run is told: the smallest once more; one that only
                # took longer than the short limit is made small with the real one)
                f.limit@ limit != let short in
                    limit f.limit!
                    f _fz_again? dup not short and if
                        drop
                        f.vs@ f.found@ whole vals_copy
                        monotonic_ns 20000000000 + f.deadline!
                        f.vs@ f.found@ &_fz_fails? vals_shrink tries+!
                        f _fz_again?
                    end
                    not hang and if f.sh@ FUZZ_HANG FuzzShared.kind! end
                end
                whole hfree
                1 f.failures+!
                f.known@ f.target@ da_push f.known!
                f.known@ sig da_push f.known!
                f tries _fz_report
            end
            f.sh@ throws FuzzShared.throws!
            # (the time that took is not the search's)
            monotonic_ns t0 - f.until+!
        end
    end
end

[*, f:Fuzz | ns:int] -> [*]
word _fz_summary
    let f:Fuzz ns in
        f.calls@ da_len 0 != f.failures@ 0 != and if ret end
        f.sh@ let sh:FuzzShared in
            f.tty@ if "\r\e[K" ewrite_buf end
            f.failures@ 0 == if
                f 0 _fz_name write_buf
                f.same@ if " and " write_buf f 1 _fz_name write_buf ": no difference found" else ": nothing found" end puts
            end
            f.same@ if _fs_summary end
            "  " write_buf sh.runs@ puti " runs in " write_buf ns 1000000000 / puti "." write_buf ns 100000000 / 10 % puti " s" write_buf
            # (too few say nothing about the speed)
            ns 100000000 > if " (" write_buf sh.runs@ 1000 * ns 1000000 / / puti " a second)" write_buf end
            ", " write_buf sh.places@ puti " places of the code reached, " write_buf sh.kept@ puti " inputs kept" write_buf
            sh.throws@ if ", " write_buf sh.throws@ puti " threw" write_buf end
            "; seed " write_buf f.seed@ puti "" puts
            # (far from the others: it may be what someone sends to keep the program busy)
            sh.slowest@ 20000000 > if
                "  the slowest run took " write_buf sh.slowest@ 1000000 / puti " ms:\n\n    " write_buf
                f.vs@ f.found@ f.slow@ vals_copy f.vs@ f.found@ vals_build f _fz_source f.vs@ vals_close puts "" puts
            end
            f.late@ if
                "  " write_buf f.late@ puti " of the runs took longer than " write_buf f.limit@ puti " ms, and the same input once more did not (is the machine busy? --limit MS gives more time)" puts
            end
            f.odd@ if
                "  " write_buf f.odd@ puti " of the runs failed, and the same input alone did not: the word keeps something from call to call. One of them:\n" write_buf
                f.vs@ f.found@ f.lost@ vals_copy f.vs@ f.found@ vals_build f.vs@ vals_close
                "\n    " write_buf f _fz_source puts "" puts
            end
        end
    end
end

# Makes ready what fuzz_start was told: the room for the cases, the word's stack.
[* | f:Fuzz] -> [*]
word _fz_prepare
    let f:Fuzz in
        f.sh@ let sh:FuzzShared in
            f.vs@ vals_case_size 8 max f.kept_size!
            0x2000000 f.kept_size@ / 1 max 4096 min f.kept_max!
            f.kept_size@ f.kept_max@ * _fz_shared f.kept!
            f.kept_size@ _fz_shared f.cur! f.kept_size@ _fz_shared f.slow!
            f.kept_size@ halloc f.found! f.kept_size@ halloc f.lost!
            f.vs@ _fz_shadow f.shown_vs!
            sh.rng.addr f.seed@ xs64_init drop
            1 let i in
                while i argc < and-if i arg "--" streq not end do
                    i arg "--range" streq if f i 1 + arg _fz_range end
                    i f _fz_option i+!
                end
            end
            # (the stack: a page no access is allowed to at both ends)
            0 _FZ_STACK 8192 + 3 34 -1 0 mmap let st in
                st 0 < if "l2 fuzz: no memory\n" ewrite_buf 2 exit end
                st 4096 0 syscall.mprotect ignore
                st 4096 + _FZ_STACK + 4096 0 syscall.mprotect ignore
                st 4096 + f.stack!
                st 4096 + _FZ_STACK + 64 - f.top!
            end
            f.vs@ _vals_map
            f.vs@ vals_len 0 == if f.max_runs@ 3 min f.max_runs! end
            "l2fuzz\0" drop 0 syscall.memfd_create f.errs!
            f.same@ if "l2fuzz\0" drop 0 syscall.memfd_create else -1 end f.out!
            f.same@ if _fs_all @ _fz_shared _fs_keep end
            "/dev/null" 2 0 open_file ?fail "no /dev/null" as int f.null!
            2 as Fd isatty f.tty!
        end
    end
end

# Runs the word until something fails or the time is over: 0 when nothing
# did, 1 when something did.
[*] -> [* | status:int]
word fuzz_main
    _fz_f let f:Fuzz in
        f _fz_prepare
        f.sh@ let sh:FuzzShared in
            monotonic_ns let t0 in
                t0 f.shown! t0 f.seconds@ 1000000000 * + f.until!
                begin
                    f dup _fz_start _fz_failed let sig in
                        sig if
                            1 sh.runs+!
                            f sig _fz_take
                            f.failures@ 0 != f.all@ not and if break end
                            f.odd@ 20 > if break end
                        end
                    end
                    sh.runs@ f.max_runs@ >= monotonic_ns f.until@ >= or if break end
                again
                # (until@ moved by what the failures took)
                f monotonic_ns t0 - f.until@ t0 - f.seconds@ 1000000000 * - - _fz_summary
            end
            f.failures@ 0 != f.odd@ 0 != or if 1 else 0 end
        end
    end
end

# ---------------------------------------------------------------------------
#  Laws (`l2 fuzz --laws`)
# ---------------------------------------------------------------------------

global _fz_laws_map         # the counters of the program's places, for each law
global _fz_laws_len
global _fz_laws_bad         # one did not hold

[*, map:ptr | n:int] -> [*]
word fuzz_laws_start _fz_fixed _fz_laws_len! _fz_laws_map! end

# "FAIL law swap swap =>  (app.sl:3)"
[*, what:str, law:str | place:str] -> [*]
word _fz_law_says
    let w wn a n p pn in
        w wn write_buf " law " write_buf a n write_buf "  (" write_buf p pn write_buf
    end
end

# Runs the law's sides with many inputs; fn says what they are, as main does
# for a word.  In a process of its own, since each has other inputs.
[*, law:str, place:str | fn:ptr] -> [*]
word fuzz_law
    "l2fuzz\0" drop 0 syscall.memfd_create let a n p pn fn out in
        fork ?fail "cannot start a process for a law" let pid in
            pid 0 == if
                out 1 syscall.dup2 ignore
                _fz_laws_map @ _fz_laws_len @ fuzz_start fn call fuzz_main exit
            end
            pid 0 waitpid ignore let got status in
                FUZZ_TEXT 4 * halloc let b in
                    out b FUZZ_TEXT 4 * 0 syscall.pread64 0 max let k in
                        status wifexited if status wexitstatus else 2 end 0 == if
                            "PASS" a n p pn _fz_law_says
                            # (its last lines: `N runs in ...`)
                            b k " runs in" index_of let e in
                                e 0 > if
                                    e while dup 0 > and-if dup 1 - b + u8@ ' ' != end do 1 - end
                                    let s in ", " write_buf b s + e s - write_buf " runs" write_buf end
                                end
                            end
                            ")" puts
                            b k _fz_left_out
                        else
                            1 _fz_laws_bad!
                            "FAIL" a n p pn _fz_law_says ")" puts
                            b k _fz_shifted
                        end
                    end
                    b hfree
                end
            end
            out as Fd close ignore
        end
    end
end

# The lines of a summary that say which globals were not compared.
[* | s:str] -> [*]
word _fz_left_out
    "\n" split let ls in
        ls strlist_len for i in
            ls i strlist_get let a n in
                a n "  left out: " starts_with? a n "  compared in part: " starts_with? or if a n puts end
            end
        end
        ls strlist_free
    end
end

# The lines two columns further in.
[* | s:str] -> [*]
word _fz_shifted
    let a n in
        1 let start in
            n for i in
                a i + u8@ let b in
                    start b '\n' != and if "  " write_buf end
                    a i + 1 write_buf
                    b '\n' == start!
                end
            end
        end
    end
end

# A law no values can be made for: a failure, but for a trusted one.
[*, law:str, place:str, why:str | trusted:bool] -> [*]
word fuzz_law_untested
    let a n p pn w wn trusted in
        trusted if "SKIP" else 1 _fz_laws_bad! "FAIL" end a n p pn _fz_law_says ")" puts
        trusted if "  trusted, not tested: " else "  not tested: " end write_buf w wn puts
    end
end

[*] -> [* | status:int]
word fuzz_laws_end _fz_laws_bad @ if 1 else 0 end end
