# lev_live - results as you type (a part of tools/lev.sl): an expression, a
# word or a test that was marked is run again after each pause in typing,
# and its result stands beside it.
#
# Nothing runs that was not marked, and the marks go with the editor (a
# session does not keep them): what a program does may be more than give a
# value.  The marks of a file make one program: the text as it is now, in a
# copy beside the file (its imports resolve as the file's), and after it a
# word for each expression and a main that runs the one it is told to.  It is
# built by the compiler and run once for each mark, both in the background,
# under a limit of time and memory; a change in the text ends them.
#
# The program leaves the expression's stack in a file (__lev_done below):
# how many cells there are, the cells, the top first, and for each pair that
# may be a text's address and length its bytes, which the kernel copies, or
# not when there is no such memory.  After them comes the memory the cells
# are the addresses of (__lev_done's .dump), so a struct can be shown as
# Point(x: 1, y: 2): the compiler says what kinds of values each expression
# leaves (--emit-model), and has the types in the program (--type-info).

import stdlib.sl
import json.sl
import float.sl
import typetable.sl
import ../libs/l2learn.sl

const LV_SEL 1                  # the text selected
const LV_EXPR 2                 # an expression given (:live EXPR), shown at its line
const LV_WORD 3                 # the word defined at its line
const LV_TEST 4                 # the test at its line
const LV_PROG 5                 # the word at its line (main) run as a program: whether it prints the text given

const LS_NONE 0
const LS_BUILD 1
const LS_RUN 2

const LV_PAUSE 300              # the pause in typing before anything runs, in milliseconds
const LV_CELLS 32               # the cells of a stack that are kept
const LV_TEXT 200               # and the bytes of a text
const LV_MEM 16384              # where the memory is in a run's file (after 33 texts' places)
const LV_OUT 1048576            # so much of an output is read
const LV_BUILD_MS 20000         # a build's CPU time
const LV_TEST_MS 180000         # a test's run (its limits are the test runner's)
const LV_SLOW 1000              # after so long a mark says what is awaited, in milliseconds

struct Lv
    field buf 8
    field kind 8
    field mark 8                # where it starts (a mark in the text)
    field to 8                  # where the text selected ends
    field multi 8               # it has more than one line
    field text 8                # the expression given, or what is to be printed (a string)
    field textn 8
    field res 8                 # its last result (a string)
    field resn 8
    field how 8                 # 0 a result, 1 a test that passed, 2 one that failed, 3 an error
    field seq 8                 # the change the text was at for it (-1: none yet)
    field line 8                # its first line in the program built, and its last
    field last 8
end

global g_lvs                    # the marks
global g_lv_seen                # the change seen last
global g_lv_timer               # the pause's timer (0: none)
global g_lv_due                 # the marks wait to be run
global g_lv_step                # LS_: what runs now
global g_lv_buf                 # the buffer it is for, and the change its text was at
global g_lv_seq
global g_lv_set                 # its marks
global g_lv_i                   # the one that runs
global g_lv_lines               # how many lines the file's own text has in the copy
global g_lv_copy                # the copy (a path), 0: none
global g_lv_copyn
global g_lv_pid                 # the compiler's or the program's process
global g_lv_o                   # what it writes: the pipes' ends and the texts read
global g_lv_e
global g_lv_ow                  # their watchers, the end's and the time's
global g_lv_ew
global g_lv_cw
global g_lv_tw
global g_lv_none                # (no watcher)
global g_lv_out
global g_lv_err
global g_lv_late                # its time ran out: process_late's why
global g_lv_from                # when it began (monotonic_ns)
global g_lv_told                # it takes long, and the marks said so
global g_lv_cpu                 # its limit of CPU time, in milliseconds
global g_lv_ms                  # the limits: milliseconds, and MB
global g_lv_mb
global g_lv_base                # the program's path (its other files' names start with it)
global g_lv_basen
global g_lv_sb                  # a note's text
global g_lv_tt                  # the program's types (typetable.sl's table, a copy), 0: none
global g_lv_ttn
global g_lv_leaves              # what each mark's expression leaves: a list of kinds (JSON), or 0
global g_lv_mem                 # the memory a run left, and how much
global g_lv_memn
global g_lv_show                # how values are shown (a TypeShow)
global g_lv_flags               # more options for the compiler, for a buffer (a string)
global g_lv_flagsn
global g_lv_flagsbuf
global g_lv_nolimit             # its tests may take any memory
global g_lv_input               # what its main reads and its arguments, when it is run as a program (views)
global g_lv_inputn
global g_lv_args
global g_lv_argsn
global g_lv_first               # runs before marks are (a quotation, 0: none): it may set them
global g_lv_then                # runs when a file's marks have their results (a quotation, 0: none)

#lv-init [*] -> [*]
word lv-init
    8 da_new g_lvs! 8 da_new g_lv_set! 256 strbuf_new g_lv_out! 256 strbuf_new g_lv_err! 64 strbuf_new g_lv_sb!
    2000 g_lv_ms! 1024 g_lv_mb! 8 da_new g_lv_leaves!
    TypeShow.size halloc as TypeShow dup g_lv_show!
    let h:TypeShow in &lv-mem h.read! 3 h.depth! 8 h.items! 200 h.width! 1 h.text! end
end

# ---------------------------------------------------------------------------
#  The marks
# ---------------------------------------------------------------------------

#lv-at [* | lv] -> [* | line]
# The line it is shown at: where the text selected ends, else its own.
word lv-at
    let v:Lv in
        v.buf@ Buf.tb@ v.kind@ LV_SEL == if v lv-range nip else v.mark@ tb_mark_pos end tb_line_of
    end
end

#lv-range [* | lv] -> [*, from | to]
# The text selected, as it is now: a selection in a line stays in it.
word lv-range
    let v:Lv in
        v.buf@ Buf.tb@ v.mark@ tb_mark_pos v.to@ tb_mark_pos
        let tb a b in
            v.multi@ not if
                tb tb a tb_line_of tb_line_end
                let e in b e > if e b! v.to@ b tb_mark_set end end
            end
            a b
        end
    end
end

#lv-new [*, buf, kind, pos, text | text_len] -> [* | lv]
# A mark at the position (the text taken).
word lv-new
    Lv.size halloc
    let b:Buf k p a n v:Lv in
        v Lv.size 0 memset
        b v.buf! k v.kind! a v.text! n v.textn! -1 v.seq!
        b.tb@ p k LV_SEL == if 0 else 1 end tb_mark_new v.mark!
        g_lvs v push
        v
    end
end

#lv-free [* | lv] -> [*]
word lv-free
    let v:Lv in
        v.buf@ Buf.tb@
        let tb in
            tb v.mark@ tb_mark_free
            v.to@ if tb v.to@ tb_mark_free end
        end
        v.text@ if v.text@ v.textn@ str_free end
        v.res@ if v.res@ v.resn@ str_free end
        v hfree
    end
end

#lv-drop [* | lv] -> [*]
# The mark taken away.
word lv-drop
    lv-stop
    let v in g_lvs @ dup v da_find da_remove 2drop v lv-free end
end

#lv-res! [*, lv, text, text_len | how] -> [*]
# Its result (the text copied, on one line).
word lv-res!
    let v:Lv a n how in
        v.res@ if v.res@ v.resn@ str_free end
        a n 400 min str_copy
        let ca cn in
            cn for i in ca i + u8@ 32 < if ca i + 32 u8! end end
            ca v.res! cn v.resn!
        end
        how v.how! g_lv_seq @ v.seq!
    end
end

#lv-fail [*, lv, text | text_len] -> [*]
# lv-res! of an error, the text freed.
word lv-fail let v a n in v a n 3 lv-res! a n str_free end end

#lv-drop-buf [* | buf] -> [*]
# A buffer goes away, its marks with it.
word lv-drop-buf
    let b in
        0
        let i in
            while i g_lvs @ da_len < do
                g_lvs @ i da_get dup Lv.buf@ b == if lv-drop else drop i 1 + i! end
            end
        end
    end
end

#lv-lines [* | buf] -> [* | list]
# Where the buffer's marks are, before its text is another (their marks let
# go), for lv-relist.
word lv-lines
    let b:Buf in
        8 da_new
        g_lvs @ da_len for i in
            g_lvs @ i da_get
            let v:Lv in
                v.buf@ b == if
                    lv-stop
                    v da_push
                    v.kind@ LV_SEL == if v lv-range over - swap else 0 b.tb@ v.mark@ tb_mark_pos tb_line_of end
                    let len at in at da_push len da_push end
                    b.tb@ v.mark@ tb_mark_free v.to@ if b.tb@ v.to@ tb_mark_free end
                end
            end
        end
    end
end

#lv-relist [*, buf | list] -> [*]
# The marks at the same lines (the same places) of the new text.
word lv-relist
    let b:Buf ls in
        b.tb@
        let tb in
            ls da_len 3 / for i in
                ls i 3 * da_get ls i 3 * 1 + da_get ls i 3 * 2 + da_get
                let v:Lv at len in
                    v.kind@ LV_SEL == if
                        tb at 0 tb_mark_new v.mark! tb at len + 1 tb_mark_new v.to!
                    else
                        tb dup at tb tb_line_count 1 - min tb_line_start 1 tb_mark_new v.mark!
                    end
                    -1 v.seq!
                end
            end
        end
        ls da_free
    end
end

#lv-here [*] -> [* | lv]
# A mark at the cursor's line, or 0.
word lv-here
    g_lvs @ da_len for i in
        g_lvs @ i da_get dup Lv.buf@ cbuf == if dup lv-at cline == if ret end end drop
    end
    0
end

# ---------------------------------------------------------------------------
#  When: after a pause
# ---------------------------------------------------------------------------

#lv-tick [*] -> [*]
# After each key: what runs is of an older text when there was a change; it
# is ended, and the marks run after a pause.
word lv-tick
    g_lvs @ da_len 0 == if ret end
    g_changes @ g_lv_seen @ == if ret end
    lv-stop LV_PAUSE lv-arm
end

#lv-arm [* | ms] -> [*]
# The marks whose text is another run in ms milliseconds.
word lv-arm
    g_changes @ g_lv_seen! 1 g_lv_due!
    g_lv_timer @ if g_lv_timer @ ev_cancel 0 g_lv_timer! end
    g_headless @ if drop ret end
    g_loop @ swap 0 q( drop 0 g_lv_timer! lv-next draw g_scr @ tui_render ) ev_timer g_lv_timer!
end

#lv-pump [*] -> [*]
# Without a terminal: what is due run, and waited for.
word lv-pump g_lv_due @ if lv-next end end

#lv-stale [*] -> [*]
# Another file of the programs was written: all are run again.
word lv-stale
    g_lvs @ da_len 0 == if ret end
    lv-stop g_lvs @ da_len for i in g_lvs @ i da_get -1 Lv.seq! end
    1 lv-arm
end

#lv-next [*] -> [*]
# The next file whose marks have results of an older text: built.
word lv-next
    0 g_lv_due!
    g_lv_step @ LS_NONE != if ret end
    g_lv_first @ if g_lv_first @ qcall end
    lv-drop-empty
    g_lvs @ da_len for i in
        g_lvs @ i da_get let v:Lv in v.seq@ v.buf@ buf-chgs != if v.buf@ lv-build ret end end
    end
end

#lv-empty? [* | lv] -> [* | flag]
# Whether it is a selection whose text is gone.
word lv-empty? let v:Lv in v.kind@ LV_SEL == if v lv-range >= else 0 end end end

#lv-drop-empty [*] -> [*]
word lv-drop-empty
    0
    let i in while i g_lvs @ da_len < do g_lvs @ i da_get dup lv-empty? if lv-drop else drop i 1 + i! end end end
end

# ---------------------------------------------------------------------------
#  A process in the background, its two outputs and its time
# ---------------------------------------------------------------------------

#lv-paths [*] -> [*]
# Where the programs are built: $TMPDIR (else /tmp)/lev-live-PID.
word lv-paths
    g_lv_base @ if ret end
    64 strbuf_new
    "TMPDIR" getenv drop dup 0 == if 2drop "/tmp" end strbuf_append
    "/lev-live-" strbuf_append getpid as int strbuf_append_int strbuf_detach g_lv_basen! g_lv_base!
end

#lv-path [*, end | end_len] -> [*, path | path_len]
# The program's path with the end (a new string).
word lv-path g_lv_base @ g_lv_basen @ 2swap str_cat end

#lv-unlink [*, end | end_len] -> [*]
word lv-unlink lv-path 2dup unlink ignore str_free end

#lv-clean [*] -> [*]
# The program's files removed, the copy too, and the directory of its own
# the compiler had for what it writes beside.
word lv-clean
    g_lv_copy @ if g_lv_copy @ g_lv_copyn @ 2dup unlink ignore str_free 0 g_lv_copy! end
    g_lv_base @ 0 == if ret end
    "" lv-unlink ".sel" lv-unlink ".res" lv-unlink ".json" lv-unlink
    ".d" lv-path 2dup rm_tree ignore str_free
end

#lv-end [*] -> [*]
# lev ends.
word lv-end lv-stop end

#lv-look [*] -> [* | ms]
# Ends what runs when its time is up (process_late: the CPU time it uses, so
# that a slow or busy machine stops nothing).  0 then, else when to look again.
word lv-look
    g_lv_pid @ g_lv_cpu @ g_lv_from @ process_late
    let why ms in
        why if why g_lv_late! g_lv_pid @ SIGKILL kill_tree ignore end
        ms
    end
end

#lv-passed [* | from] -> [* | ms]
word lv-passed monotonic_ns swap - 1000000 / end

#lv-watch [* | ms] -> [*]
# lv-look in ms milliseconds, and so on.  After the first second the marks
# say what is awaited (lv-note).
word lv-watch
    LV_SLOW min
    g_loop @ swap 1 max 0 q( drop
        0 g_lv_tw!
        lv-look dup if lv-watch else drop end
        # (however late this comes: until they were drawn with it)
        g_lv_told @ not if g_lv_from @ lv-passed LV_SLOW >= g_lv_told! draw g_scr @ tui_render end
    ) ev_timer g_lv_tw!
end

#lv-spawn [*, cmd, cpu | step] -> [* | ok]
# The command started (and freed), lv-ended called at its end; without a
# terminal it is waited for.  It may work CPU milliseconds.
word lv-spawn
    let cmd cpu step in
        cpu g_lv_cpu! monotonic_ns g_lv_from!
        cmd cmd_group cmd_tied cmd!
        open_pipe open_pipe
        let r1 w1 r2 w2 in
            cmd -1 w1 w2 cmd_spawn_fds cmd cmd_free w1 close ignore w2 close ignore
            let pid in
                pid 0 <= if r1 close ignore r2 close ignore 0 ret end
                pid g_lv_pid! r1 g_lv_o! r2 g_lv_e! step g_lv_step! 0 g_lv_late! 0 g_lv_told!
            end
            g_lv_out @ strbuf_reset drop g_lv_err @ strbuf_reset drop
            r1 fd-nonblock r2 fd-nonblock
        end
        g_headless @ if lv-wait 1 ret end
        g_loop @ g_lv_o @ EPOLLIN q( drop g_lv_o @ g_lv_out @ g_lv_ow lv-read ) ev_on_fd g_lv_ow!
        g_loop @ g_lv_e @ EPOLLIN q( drop g_lv_e @ g_lv_err @ g_lv_ew lv-read ) ev_on_fd g_lv_ew!
        g_loop @ g_lv_pid @ q( 0 g_lv_cw! lv-ended draw g_scr @ tui_render ) ev_child g_lv_cw!
        cpu lv-watch
        1
    end
end

#fd-nonblock [* | fd] -> [*]
word fd-nonblock dup F_GETFL 0 syscall.fcntl O_NONBLOCK bor F_SETFL swap syscall.fcntl drop end

#lv-read [*, fd, sb | watcher] -> [*]
# What there is to read of an output (64 KB are kept; one that ended is
# watched no more).
word lv-read
    4096 halloc
    let fd sb w buf in
        begin
            fd buf 4096 read
            let n in
                n 0 == w @ 0 != and if w @ ev_cancel w 0 ! end
                n 0 <= if break end
                sb strbuf_len LV_OUT < if sb buf n strbuf_append drop end
            end
        again
        buf hfree
    end
end

#lv-wait [*] -> [*]
# Without a terminal: the process waited for, its outputs read.
word lv-wait
    0
    let st in
        g_lv_pid @
        let pid in
            begin
                g_lv_o @ g_lv_out @ g_lv_none lv-read g_lv_e @ g_lv_err @ g_lv_none lv-read
                pid WNOHANG waitpid st!
                pid == if break end
                g_lv_late @ not if lv-look drop end
                2 sleep_ms
            again
            st exit_code lv-ended
        end
    end
end

#lv-unwatch [*] -> [*]
word lv-unwatch
    g_lv_ow @ if g_lv_ow @ ev_cancel 0 g_lv_ow! end
    g_lv_ew @ if g_lv_ew @ ev_cancel 0 g_lv_ew! end
    g_lv_cw @ if g_lv_cw @ ev_cancel 0 g_lv_cw! end
    g_lv_tw @ if g_lv_tw @ ev_cancel 0 g_lv_tw! end
end

#lv-stop [*] -> [*]
# What runs ended, its files removed.
word lv-stop
    g_lv_step @ LS_NONE == if ret end
    g_lv_pid @ SIGKILL kill_tree ignore
    lv-unwatch
    g_lv_pid @ wait_code ignore
    g_lv_o @ close ignore g_lv_e @ close ignore
    0 g_lv_pid! LS_NONE g_lv_step! g_lv_set @ da_clear drop
    lv-clean
    1 g_lv_due!
end

#lv-ended [* | code] -> [*]
# The process ended: the compiler, then each mark's run.
word lv-ended
    let code in
        # (what a process it left writes is not waited for)
        g_lv_pid @ SIGKILL kill_tree ignore
        lv-unwatch
        g_lv_o @ g_lv_out @ g_lv_none lv-read g_lv_e @ g_lv_err @ g_lv_none lv-read
        g_lv_o @ close ignore g_lv_e @ close ignore 0 g_lv_pid!
        g_lv_step @ LS_NONE g_lv_step!
        LS_BUILD == if
            g_lv_copy @ g_lv_copyn @ unlink ignore
            code if lv-build-failed lv-over ret end
            lv-types
            0 g_lv_i!
        else
            g_lv_set @ g_lv_i @ da_get code lv-result
            g_lv_i @ 1 + g_lv_i!
        end
        lv-run
    end
end

#lv-over [*] -> [*]
# A program's marks have their results: the files removed, the next one.
word lv-over g_lv_set @ da_clear drop lv-clean g_lv_then @ if g_lv_then @ qcall end lv-next end

# ---------------------------------------------------------------------------
#  The program
# ---------------------------------------------------------------------------

# What the program has after the file's text and the expressions: main
# asks __lev_which for the number of what to run (a byte in a file), and
# __lev_done writes the stack.  The two files' names go where %S and %R are.
const LV_RUNTIME ":asm __lev_which [*] -> [* | n:int:rax] {
section .bss
alignb 8
__lev_base: resq 1
section .text
    mov [rel __lev_base], r12
    lea rdi, [rel .sel]
    xor esi, esi
    mov eax, 2
    syscall
    push 0
    mov rdi, rax
    mov rsi, rsp
    mov edx, 1
    xor eax, eax
    syscall
    mov eax, 3
    syscall
    pop rax
    jmp .end
.sel: db \"%S\", 0
.end:
}
;
:asm __lev_done [*] -> [*] {
    push rbx
    push rbp
    mov rbx, [rel __lev_base]
    sub rbx, r12
    sar rbx, 3
    lea rdi, [rel .path]
    mov esi, 577
    mov edx, 384
    mov eax, 2
    syscall
    mov ebp, eax
    push rbx
    mov edi, ebp
    mov rsi, rsp
    mov edx, 8
    mov eax, 1
    syscall
    pop rax
    mov eax, 32
    cmp rbx, rax
    cmovg rbx, rax
    test rbx, rbx
    jle .close
    mov edi, ebp
    mov rsi, r12
    lea rdx, [rbx*8]
    mov eax, 1
    syscall
.pair:
    dec rbx
    jle .close
    mov rdx, [r12 + rbx*8 - 8]
    lea rax, [rdx - 1]
    cmp rax, 65536
    jae .pair
    mov eax, 200
    cmp rdx, rax
    cmova rdx, rax
    mov edi, ebp
    mov rsi, [r12 + rbx*8]
    lea r10, [rbx + 1]
    shl r10, 8
    mov eax, 18
    syscall
    jmp .pair
.close:
    mov rbx, [rel __lev_base]
    sub rbx, r12
    sar rbx, 3
    mov eax, 32
    cmp rbx, rax
    cmovg rbx, rax
    push r13
    push r14
    push r15
    mov r13d, 16384
    mov r15d, 20000
    xor r14d, r14d
.cell:
    cmp r14, rbx
    jge .dumped
    mov rdi, [r12 + r14*8]
    mov esi, 2
    call .dump
    inc r14
    jmp .cell
.dumped:
    pop r15
    pop r14
    pop r13
    mov edi, ebp
    mov eax, 3
    syscall
    pop rbp
    pop rbx
    mov r12, [rel __lev_base]
    jmp .end
.dump:
    lea rax, [rdi - 65536]
    mov rdx, 0x7ffffffe0000
    cmp rax, rdx
    jae .none
    cmp r13d, 1048576
    ja .none
    dec r15
    js .none
    push rbx
    push r14
    push rsi
    push rdi
    mov rsi, rdi
    mov edx, 1024
    lea r10, [r13 + 16]
    mov edi, ebp
    mov eax, 18
    syscall
    test rax, rax
    jle .out
    mov rbx, rax
    push rbx
    push qword [rsp + 8]
    mov edi, ebp
    mov rsi, rsp
    mov edx, 16
    mov r10, r13
    mov eax, 18
    syscall
    add rsp, 16
    lea r13, [r13 + rbx + 16]
    xor r14d, r14d
.scan:
    cmp dword [rsp + 8], 0
    je .out
    lea rax, [r14 + 8]
    cmp rax, rbx
    jg .out
    mov rax, [rsp]
    mov rdi, [rax + r14]
    mov esi, [rsp + 8]
    dec esi
    call .dump
    inc r14
    jmp .scan
.out:
    pop rdi
    pop rsi
    pop r14
    pop rbx
.none:
    ret
.path: db \"%R\", 0
.end:
}
;
"

#lv-runtime [* | sb] -> [* | sb]
# LV_RUNTIME with the files' names.  __lev_done's .dump copies 1 KB from the address rdi
# and then what its cells, at any byte, are the addresses of, esi deep, 1 MB
# in all, to the file from LV_MEM on: the address, how many bytes, the bytes.
word lv-runtime
    let sb in
        LV_RUNTIME
        let a n in
            begin
                a n 37 index_of_byte
                let k in
                    k 0 < if sb a n strbuf_append ret end
                    a k + 1 + u8@ 83 == if ".sel" else ".res" end lv-path
                    let pa pn in sb a k strbuf_append pa pn strbuf_append sb! pa pn str_free end
                    a k + 2 + a! n k - 2 - n!
                end
            again
        end
    end
end

#tb-part [*, tb, from | to] -> [*, addr | len]
# The text between two positions (a new string).
word tb-part over - 0 max tb_slice end

#lv-def-line [*, addr | len] -> [*, name, name_len | kind]
# def-line, and 4 for a test-each (its name as a test's, in its quotes).
word lv-def-line
    let a n in
        a n "test-each \"" starts_with? not if a n def-line ret end
        a 11 + n 11 - 34 index_of_byte
        let k in k 0 < if "" 0 else a 10 + k 2 + 4 end end
    end
end

#lv-def-name [* | lv] -> [*, name, name_len | kind]
# The definition at its line now: its name (a new string), 1 or 2 for a
# word, 3 for a test, 4 for a test-each, 0 for none.
word lv-def-name
    let v:Lv in
        v.buf@ Buf.tb@ v lv-at
        let tb l in
            tb dup l tb_line_start tb l tb_line_end tb-part
            let a n in
                a n lv-def-line
                let na nn k in na nn str_copy k a n str_free end
            end
        end
    end
end

#lv-expr [* | lv] -> [*, addr | len]
# What it runs: the expression (a new string; "" for a test, and for a word
# that is no more).
word lv-expr
    let v:Lv in
        v.kind@ LV_SEL == if v.buf@ Buf.tb@ v lv-range tb-part ret end
        v.kind@ LV_EXPR == if v.text@ v.textn@ str_copy ret end
        v.kind@ LV_TEST == if "" str_copy ret end
        v lv-def-name
        let a n k in
            k 1 == k 2 == or not if a n str_free "" str_copy ret end
            # (the file's main has another name in the copy)
            a n "main" streq if a n str_free "mai_" str_copy ret end
            a n
        end
    end
end

#lv-main-off [*, addr | len] -> [* | at]
# Where the name of the text's own main is, or -1.
word lv-main-off
    let a n in
        0
        let i in
            begin
                a i + n i - "word main" index_of
                let k in
                    k 0 < if -1 ret end
                    i k + i!
                    i 0 == if 1 else a i + 1 - u8@ 10 == end
                    i 9 + n >= if 1 else a i + 9 + u8@ 33 < end and if i 5 + ret end
                    i 9 + i!
                end
            again
        end
    end
end

#lv-build [* | buf] -> [*]
# The program of the buffer's marks written and built.
word lv-build
    find-compiler lv-paths
    let b:Buf in
        b g_lv_buf! b buf-chgs g_lv_seq! g_lv_set @ da_clear drop
        g_lvs @ da_len for i in g_lvs @ i da_get dup Lv.buf@ b == over Lv.seq@ g_lv_seq @ != and if g_lv_set swap push else drop end end
        4096 strbuf_new
        let sb in
            b.tb@ tb_text
            let ta tn in
                ta tn lv-main-off dup 0 >= if ta + dup 3 + 95 u8! end drop
                sb ta tn strbuf_append 10 strbuf_append_char sb!
                ta tn 10 count_byte 1 + g_lv_lines!
                ta tn str_free
            end
            # (each expression's lines: an error there is its own)
            g_lv_lines @ 0
            let l tests in
                g_lv_set @ da_len for i in
                    g_lv_set @ i da_get
                    let v:Lv in
                        v lv-expr
                        let a n in
                            v.kind@ LV_TEST == if 1 tests! end
                            l v.line!
                            n if
                                sb "word __lev_x" strbuf_append i strbuf_append_int 10 strbuf_append_char a n strbuf_append "\nend\n" strbuf_append sb!
                                l 3 + a n 10 count_byte + l!
                            end
                            l v.last!
                            a n str_free
                        end
                    end
                end
                sb lv-runtime "word main\n    __lev_which\n" strbuf_append sb!
                g_lv_set @ da_len for i in
                    g_lv_set @ i da_get
                    let v:Lv in
                        v.last@ v.line@ > if
                            sb "    dup " strbuf_append i 1 + strbuf_append_int " == if drop __lev_x" strbuf_append i strbuf_append_int
                            " __lev_done 0 ret end\n" strbuf_append sb!
                        end
                    end
                end
                tests if sb "    dup 255 == if drop run-tests ret end\n" strbuf_append sb! end
                sb "    drop 0\nend\n" strbuf_append sb!
            end
            b buf-abs
            let pa pn in
                64 strbuf_new ".lev-" strbuf_append getpid as int strbuf_append_int "-live-" strbuf_append pa pn path_base_of strbuf_append strbuf_detach
                2dup pa pn path_dir 2swap path_join g_lv_copyn! g_lv_copy! str_free
                g_lv_copy @ g_lv_copyn @ sb strbuf_str file_write sb strbuf_free
                0 < if
                    pa pn str_free "no copy can be written beside the file" lv-all-fail
                    g_lv_set @ da_clear drop lv-clean ret
                end
                g_compiler @ g_compiler_n @ cmd_new g_lv_copy @ g_lv_copyn @ cmd_arg "-o" cmd_arg g_lv_base @ g_lv_basen @ cmd_arg
                "--temp-dir" cmd_arg ".d" lv-path let da dn in da dn cmd_arg da dn str_free end
                "--emit-model" cmd_arg ".json" lv-path let ja jn in ja jn cmd_arg ja jn str_free end "--type-info" cmd_arg
                g_lv_flagsbuf @ b == if g_lv_flags @ g_lv_flagsn @ split_ws let fl in fl strlist_foreach cmd_arg end fl strlist_free end end
                "--crash-handler" cmd_arg "--no-cache" cmd_arg "--diagnostics-format" cmd_arg "json" cmd_arg "" cmd_stdin pa pn path_dir cmd_cwd
                pa pn str_free
                LV_BUILD_MS LS_BUILD lv-spawn not if "the compiler does not start" lv-all-fail g_lv_set @ da_clear drop lv-clean end
            end
        end
    end
end

#lv-all-fail [*, addr | len] -> [*]
# The error for each of the program's marks.
word lv-all-fail let a n in g_lv_set @ da_len for i in g_lv_set @ i da_get a n 3 lv-res! end end end

#lv-build-failed [*] -> [*]
# The program does not compile: the first error, for the expression it is
# in (the others are built again without it), else for all of them.
word lv-build-failed
    g_lv_late @ if
        g_lv_late @ 1 == if "the compiler worked for 20 seconds and had not ended: does compile-time code run for ever?" else "the build took too long" end lv-all-fail ret
    end
    2 for part in
        part if g_lv_err @ else g_lv_out @ end strbuf_str lines
        let ls in
            ls strlist_len for i in
                ls i strlist_get trim 2dup "{" starts_with? if json_parse else 2drop 0 end
                let r in
                    r if
                        r "severity" jstr "error" streq if
                            r lv-build-error r json_free ls strlist_free ret
                        end
                        r json_free
                    end
                end
            end
            ls strlist_free
        end
    end
    g_lv_err @ strbuf_str dup 0 == if 2drop g_lv_out @ strbuf_str end
    2dup 10 index_of_byte dup 0 < if drop else nip end
    dup 0 == if 2drop "it does not build" end lv-all-fail
end

#lv-build-error [* | record] -> [*]
word lv-build-error
    let r in
        r "message" jstr r "line" jint r "path" jstr
        let ma mn l pa pn in
            pa pn path_base_of g_lv_copy @ g_lv_copyn @ path_base_of streq
            let own in
                own l g_lv_lines @ > and if
                    # (no mark's: what the text leaves open ends there)
                    g_lv_set @ da_len for i in
                        g_lv_set @ i da_get
                        let v:Lv in
                            l v.line@ > l v.last@ <= and if v ma mn 3 lv-res! ret end
                        end
                    end
                    ma mn "run-tests" contains? if "the file has no tests (import test.sl)" lv-all-fail ret end
                    ma mn lv-all-fail ret
                end
                64 strbuf_new
                own if "line " strbuf_append l strbuf_append_int else pa pn path_base_of strbuf_append 58 strbuf_append_char l strbuf_append_int end
                ": " strbuf_append ma mn strbuf_append
                let sb in sb strbuf_str lv-all-fail sb strbuf_free end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The runs and their results
# ---------------------------------------------------------------------------

#lv-types [*] -> [*]
# What the program built says of its types and of what the expressions leave.
word lv-types
    g_lv_tt @ if g_lv_tt @ g_lv_ttn @ str_free 0 g_lv_tt! end
    "" lv-path 2dup file_read
    let pa pn a n ok in
        pa pn str_free
        a n tt_in_bytes let t in t if t t TypeTable.bytes@ str_copy g_lv_ttn! g_lv_tt! end end
        a n str_free
    end
    g_lv_leaves @ da_len for i in g_lv_leaves @ i da_get dup if json_free else drop end end
    g_lv_leaves @ da_clear g_lv_leaves!
    g_lv_set @ da_len for i in g_lv_leaves 0 push end
    ".json" lv-path 2dup file_read
    let pa pn a n ok in
        pa pn str_free
        # (a definition's record is a line)
        a n "\"name\":\"__lev_x" index_of
        let k in
            while k 0 >= do
                k a k lv-line-from a n k lv-line-to
                let k0 from to in
                    a from + to from - "," strip_suffix drop json_parse
                    let r in
                        r if
                            r "name" jstr 7 - swap 7 + swap parse_int if
                                let i in i g_lv_set @ da_len < if r "leaves" json_get if g_lv_leaves @ i r da_set_at 0 r! end end end
                            else drop end
                            r if r json_free end
                        end
                    end
                    a to + n to - "\"name\":\"__lev_x" index_of dup 0 >= if to + end k!
                end
            end
        end
        a n str_free
    end
end

#lv-line-from [*, addr | at] -> [* | at]
word lv-line-from let a k in while k 0 > if a k + 1 - u8@ 10 != else 0 end do k 1 - k! end k end end

#lv-line-to [*, addr, len | at] -> [* | at]
word lv-line-to let a n k in while k n < if a k + u8@ 10 != else 0 end do k 1 + k! end k end end

#lv-mem [*, address | len] -> [*, x | ok]
# The bytes there, from what the run left of its memory.
word lv-mem
    let p len in
        g_lv_mem @ g_lv_memn @
        let a n in
            while n 16 > do
                a @ a 8 + @
                let from k in
                    k 1 < k 16 + n > or if break end
                    p from >= p len + from k + <= and if
                        0 len for i in p from - i + a + 16 + u8@ i 8 * shl bor end 1 ret
                    end
                    a k + 16 + a! n k - 16 - n!
                end
            end
        end
        0 0
    end
end

#lv-typed [*, sb, x:any, i | cells] -> [*, sb | was]
# The cell i from the top of that many as its kind has it, when the kind is
# one of the program's types or a float.
word lv-typed
    let sb x i c in
        g_lv_leaves @ g_lv_i @ da_get dup if "leaves" json_get end
        let ls in
            ls if ls json_len c == else 0 end not if sb 0 ret end
            ls c 1 - i - json_at json_str
            let ka kn in
                ka kn "float" streq if sb x as float f>str_short strbuf_append 1 ret end
                g_lv_tt @ 0 == kn 0 == or if sb 0 ret end
                g_lv_tt @ ka kn tt_find
                let t in t if sb x t g_lv_show @ type_show 1 else sb 0 end end
            end
        end
    end
end

#lv-command [* | lesson:flag] -> [* | cmd]
# The program, started by a shell that sets its limits.  A lesson's test that
# prints without an end is stopped, and one that compiles does it with lev's
# compiler.
word lv-command
    let lesson in
        "sh" cmd_new "-c" cmd_arg
        lesson if learn_can_stop g_compiler @ g_compiler_n @ learn_compiler let c:str in "L2S" c cmd_env c str_free end end
        64 strbuf_new lesson if "ulimit -f " strbuf_append g_lv_nolimit @ learn_file_limit strbuf_append_int "; " strbuf_append end
        # (the CPU time is lv-look's and the test runner's to watch; this is for a
        # lev that was killed)
        "ulimit -c 0; ulimit -t 600; ulimit -v " strbuf_append
        lesson g_lv_nolimit @ and if "unlimited" strbuf_append else g_lv_mb @ 1024 * strbuf_append_int end
        "; exec \"$0\" \"$@\"" strbuf_append
        let sb in sb strbuf_str cmd_arg sb strbuf_free end
        g_lv_base @ g_lv_basen @ cmd_arg
    end
end

#lv-program [*, cmd | lv] -> [* | cmd]
# What the run reads, nothing but for a program that is given something.  A
# lesson's runs in a directory that goes away with it: it may write files.
word lv-program
    let cmd v:Lv in
        g_lv_flagsbuf @ v.buf@ == if ".d" lv-path let d:str in d mkdir_p ignore cmd d cmd_cwd drop d str_free end end
        v.kind@ LV_PROG == g_lv_flagsbuf @ v.buf@ == and not if cmd "" cmd_stdin ret end
        g_lv_args @ g_lv_argsn @ split_ws let ls in cmd ls strlist_foreach cmd_arg end cmd! ls strlist_free end
        g_lv_inputn @ if g_lv_input @ g_lv_inputn @ "\n" str_cat let s:str in cmd s cmd_stdin s str_free end else cmd "" cmd_stdin end
    end
end

#lv-run [*] -> [*]
# The program run for the mark whose turn it is, or done.
word lv-run
    g_lv_i @ g_lv_set @ da_len >= if lv-over ret end
    g_lv_set @ g_lv_i @ da_get
    let v:Lv in
        v.kind@ LV_TEST != v.last@ v.line@ == and if
            v "no word is defined here" 3 lv-res! g_lv_i @ 1 + g_lv_i! lv-run ret
        end
        ".res" lv-unlink
        8 halloc
        let which in
            which v.kind@ LV_TEST == if 255 else g_lv_i @ 1 + end u8!
            ".sel" lv-path 2dup which 1 file_write ignore str_free which hfree
        end
        v.kind@ LV_TEST == g_lv_flagsbuf @ v.buf@ == and lv-command
        v.kind@ LV_TEST == if
            "--format" cmd_arg "json" cmd_arg "--color" cmd_arg "never" cmd_arg "-j" cmd_arg "1" cmd_arg
            "--timeout" cmd_arg g_lv_ms @ int>str cmd_arg "--cpu-time" cmd_arg
            # (its name without the quotes; [ would start a class)
            v lv-def-name
            let a n k in
                n 2 > if a 1 + n 2 - "[" "?" replace k 4 == if " (*" str_cat end let pa pn in pa pn cmd_arg pa pn str_free end end
                a n str_free
            end
        end
        v lv-program
        # (a test's own @timeout is the runner's to keep)
        v.kind@ LV_TEST == if LV_TEST_MS else g_lv_ms @ end LS_RUN lv-spawn not if v "it does not start" 3 lv-res! g_lv_i @ 1 + g_lv_i! lv-run end
    end
end

#lv-result [*, lv | code] -> [*]
# What a run gave: its stack and its output's first line, how a test ended,
# or why there is neither.
word lv-result
    let v:Lv code in
        g_lv_late @ if
            v 64 strbuf_new
            g_lv_late @ 1 == if "stopped after " strbuf_append g_lv_cpu @ strbuf_append_int " ms"
            elif g_lv_late @ 2 == if "it had not ended after " strbuf_append g_lv_cpu @ PROCESS_WAITS * strbuf_append_int " ms, most of them spent waiting"
            else "it took far longer than its limit of " strbuf_append g_lv_cpu @ strbuf_append_int " ms" end strbuf_append
            strbuf_detach lv-fail ret
        end
        v.kind@ LV_TEST == if v lv-test-result ret end
        v.kind@ LV_PROG == if v code lv-prog-result ret end
        ".res" lv-path 2dup file_read
        let pa pn ra rn ok in
            pa pn str_free
            ok not rn 8 < or if ra rn str_free v code lv-ran-off ret end
            ra LV_MEM + g_lv_mem! rn LV_MEM - 0 max g_lv_memn!
            64 strbuf_new ra rn lv-cells
            let sb in
                g_lv_out @ strbuf_str
                let oa on in
                    on if
                        sb strbuf_len if sb "  " strbuf_append sb! end
                        oa on 10 index_of_byte dup 0 < if drop on end
                        let k in
                            sb "prints " strbuf_append oa k strbuf_append sb!
                            k 1 + on < if sb " ..." strbuf_append sb! end
                        end
                    end
                end
                sb strbuf_len 0 == if sb "done" strbuf_append sb! end
                v sb strbuf_str 0 lv-res! sb strbuf_free
            end
            ra rn str_free
        end
    end
end

#lv-prog-result [*, lv | code] -> [*]
# Whether the program printed what it shall, else how it differs.
word lv-prog-result
    let v:Lv code in
        g_lv_out @ strbuf_str v.text@ v.textn@ learn_compare
        let a n in
            n 0 == if v "it prints what it shall" 1 lv-res! a n str_free ret end
            # (a program that crashed before it came to its end)
            code 0 != if a n str_free v code lv-ran-off ret end
            a n "\n        " ", " replace let ra rn in v ra rn 2 lv-res! ra rn str_free end
            a n str_free
        end
    end
end

#lv-ran-off [*, lv | code] -> [*]
# A run that did not come to the expression's end: the error it said, or
# how it ended.
word lv-ran-off
    let v code in
        g_lv_err @ strbuf_str lines
        let ls in
            ls strlist_len for i in
                ls i strlist_get
                let a n in a n "error: " starts_with? if
                        # (the program's own words tell nothing)
                        a n crash_brief 7 + n! drop
                        a n " in word " index_of dup 0 >= if
                            dup 9 + a over + n rot - 2dup "main" streq -rot "__lev_x" starts_with? or if n! else drop end
                        else drop end
                        v a 7 + n 7 - 3 lv-res! ls strlist_free ret
                    end end
            end
            # (or its first line, when it says something else)
            code 0 != ls strlist_len 0 > and if v ls 0 strlist_get 3 lv-res! ls strlist_free ret end
            ls strlist_free
        end
        v 64 strbuf_new
        code 128 > if "ended by " strbuf_append code 128 - signal_name strbuf_append
        else "the program ended with exit code " strbuf_append code strbuf_append_int end
        strbuf_detach lv-fail
    end
end

#lv-cells [*, sb, res | res_len] -> [* | sb]
# The stack the program left, the deepest first: numbers, texts, floats, and
# structs, enums, bits and variants by their types.
word lv-cells
    let sb a n in
        a @
        let c in
            c 0 < if sb "takes " strbuf_append c neg strbuf_append_int " more from the stack than it has" strbuf_append ret end
            c LV_CELLS > if sb c LV_CELLS - strbuf_append_int " more, " strbuf_append sb! LV_CELLS c! end
            c 1 -
            let i in
                while i 0 >= do
                    i c 1 - < if sb 32 strbuf_append_char sb! end
                    sb a n i lv-text-at
                    if i 2 - else a 8 + i 8 * + @ let x in x i c lv-typed not if x lv-number end end i 1 - end i! sb!
                end
            end
            sb
        end
    end
end

#lv-text-at [*, sb, res, res_len | i] -> [*, sb | was]
# The text whose address cell i is and whose length is the cell above it,
# in quotes, when it is one: printable, all of it.
word lv-text-at
    let sb a n i in
        i 1 < if sb 0 ret end
        a 8 + i 1 - 8 * + @ i 1 + 256 *
        let len at in
            len 1 < len 65536 > or if sb 0 ret end
            len LV_TEXT min
            let k in
                at k + n > if sb 0 ret end
                k for j in a at + j + u8@ let c in c 32 < c 10 != and c 9 != and c 127 == or if sb 0 ret end end end
                a at + k utf8_valid? not len LV_TEXT <= and if sb 0 ret end
                sb 34 strbuf_append_char
                k for j in
                    a at + j + u8@
                    let c in c 10 == if "\\n" strbuf_append elif c 9 == if "\\t" strbuf_append else c strbuf_append_char end end
                end
                34 strbuf_append_char len k > if "..." strbuf_append end 1
            end
        end
    end
end

#lv-number [*, sb:ptr | x:int] -> [* | sb]
# A cell: as a float when only that makes sense (no integer or address one
# meets is as large as the bits of 1.0 are).
word lv-number
    let x in
        x 52 shr 2047 band
        let e in e 963 > e 1123 < and if x as float f>str_short strbuf_append ret end end
        x strbuf_append_int
    end
end

#lv-test-result [* | lv] -> [*]
# How the test ended, from the JSON report (a test-each: the first of its
# rows that failed).
word lv-test-result
    let v:Lv in
        v lv-def-name
        let na nn k in
            g_lv_out @ strbuf_str 2dup "{" starts_with? if json_parse else 2drop 0 end
            let r in
                r if r "tests" json_get else 0 end
                let ts in
                    ts nn 2 > and if
                        0 ts json_len for i in
                            ts i json_at
                            let t in
                                t "name" jstr na 1 + nn 2 - k 4 == if last_index_of else ends_with? 1 - end
                                let at in
                                    at 0 >= if
                                        1 +
                                        k 3 == t "status" jstr 2dup "passed" streq -rot "xfailed" streq or not or if
                                            drop v t at k 4 == if nn 1 - + end lv-test-said r json_free na nn str_free ret
                                        end
                                    end
                                end
                            end
                        end
                        if v "passed" 1 lv-res! r json_free na nn str_free ret end
                    end
                end
                r if r json_free end
            end
            na nn str_free
        end
        # (a report that is cut)
        g_lv_out @ strbuf_len LV_OUT >= if v "it printed more than 1 MB" 3 lv-res! ret end
        v 1 lv-ran-off
    end
end

#lv-test-said [*, lv, record | row] -> [*]
# (ROW: where the row of a test-each is in the test's name, 0: none.)
word lv-test-said
    let v t row in
        t "status" jstr "passed" streq if v "passed" 1 lv-res! ret end
        t "status" jstr "xfailed" streq if v "fails, as it should" 1 lv-res! ret end
        64 strbuf_new row if t "name" jstr row - swap row + swap strbuf_append " " strbuf_append end
        # (of a crash what the crash handler said, and in which word)
        t "message" jstr "the test crashed" contains? if t "stderr" jstr "error: " index_of else -1 end
        let at in
            at 0 >= if
                t "stderr" jstr at - swap at + swap crash_brief
                let xa xn in
                    xa xn " in word __l2t" index_of dup 0 >= if xn! else drop end
                    xa xn strbuf_append v over strbuf_str 3 lv-res! strbuf_free ret
                end
            end
        end
        t "message" jstr lines over strbuf_len
        let sb ls n0 in
            ls strlist_len 0 == if sb t "status" jstr strbuf_append sb! end
            ls strlist_len for i in
                ls i strlist_get trim
                let a n in
                    # (what was expected says it: "assert= failed" is left out)
                    i 0 == if t "message" jstr "\n    expected" contains? if continue end end
                    i 0 == if
                        # (its place is this one)
                        a n ": " index_of dup 0 >= if 2 + dup a + swap n swap - else drop a n end
                        let xa xn in sb xa xn strbuf_append sb! end
                    elif a n "expected" starts_with? a n "actual" starts_with? or if
                        sb strbuf_len n0 > if sb ", " strbuf_append sb! end sb a n strbuf_append sb!
                    end
                end
            end
            v sb strbuf_str 2 lv-res! sb strbuf_free ls strlist_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Beside the text
# ---------------------------------------------------------------------------

#lv-awaited [* | lv] -> [*, addr | len]
# What a mark waits for that has waited a while, or "".
word lv-awaited
    let v:Lv in
        g_lv_step @ LS_NONE == v.buf@ g_lv_buf @ != or if "" ret end
        g_lv_from @ lv-passed LV_SLOW < if "" ret end
        g_lv_step @ LS_BUILD == if "still compiling ..." ret end
        g_lv_set @ g_lv_i @ da_get v == if "still running ..." else "" end
    end
end

#lv-note [*, buf | line] -> [*, addr, len | colour]
# The results at the line: "=> 7", ".. 7" while it is of an older text.
word lv-note
    g_lvs @ da_len 0 == if 2drop "" 0 ret end
    g_lv_sb @ strbuf_reset 0
    let b l sb c in
        g_lvs @ da_len for i in
            g_lvs @ i da_get
            let v:Lv in
                v.buf@ b == if v lv-at l == v lv-empty? not and else 0 end if
                    sb strbuf_len if sb "  " strbuf_append sb! end
                    v lv-awaited let w:str in
                        w.len if sb ".. " strbuf_append w strbuf_append sb!
                        else
                            sb v.seq@ b buf-chgs == if v.how@ 3 == if "!! " else "=> " end else ".. " end strbuf_append v.res@ v.resn@ strbuf_append sb!
                        end
                    end
                    v.how@ 1 == if TUI_GREEN c! end v.how@ 2 == if TUI_RED c! end
                end
            end
        end
        sb strbuf_str c
    end
end

# ---------------------------------------------------------------------------
#  The commands
# ---------------------------------------------------------------------------

#lv-go [*] -> [*]
# The marks changed: run at once.
word lv-go lv-stop 1 lv-arm end

#lv-mark-sel [*] -> [*]
# gl in visual mode: the text selected.
word lv-mark-sel
    cbuf l2-file? not if visual-end "live: not an L2 file" say-err ret end
    sel-range
    let s e in
        visual-end
        # (a last newline is not of it)
        e s > if ctb e 1 - tb_byte 10 == if e 1 - e! end end
        e s <= if ret end
        cbuf LV_SEL s 0 0 lv-new
        let v:Lv in
            ctb e 1 tb_mark_new v.to!
            ctb s tb_line_of ctb e tb_line_of != v.multi!
        end
        s cpos! clamp-normal
    end
    lv-go
end

#lv-takes? [* | line] -> [* | flag]
# Whether the word defined at the line says it takes values from the stack.
word lv-takes?
    analyse not if drop 0 ret end
    let l in
        ll_ndefs for d in
            d 3 ll_def 0 == d 2 ll_def LD_WORD == and if ctb d 4 ll_def tb_line_of l == else 0 end if
                d ll_effect 2dup "->" index_of dup 0 < if drop 2drop 0 ret end nip
                let a n in n for i in a i + u8@ dup 32 > swap let c in c 91 != c 93 != and c 42 != and c 44 != and c 124 != and end and if 1 ret end end end
                0 ret
            end
        end
        0
    end
end

#lv-toggle [*] -> [*]
# gl, :live: the mark at the cursor's line taken away; else the test or the
# word at the cursor marked, one that takes values with the command line
# asking for them.
word lv-toggle
    cbuf l2-file? not if "live: not an L2 file" say-err ret end
    lv-here dup if lv-drop lv-go ret end drop
    cline
    let l in
        # (the definition the cursor is in)
        while l 0 >= if l line-def dup 0 == else 0 0 end do drop l 1 - l! end
        let k in
            k if l k def-last cline < if 0 k! end end
            k 0 == if "live: no word or test here: mark an expression in visual mode, or :live EXPR" say-err ret end
            k 3 >= if cbuf LV_TEST ctb l tb_line_start 0 0 lv-new drop lv-go ret end
            l lv-takes? if
                # (:live |NAME)
                ctb dup l tb_line_start ctb l tb_line_end tb-part
                let a n in
                    a n def-line drop
                    let na nn in
                        c-cmdline "live  " na nn str_cat 2dup g_cmd @ -rot tui_input_set str_free
                        g_cmd @ TUI_KEY_HOME tui_input_key drop 5 for g_cmd @ TUI_KEY_RIGHT tui_input_key drop end
                    end
                    a n str_free
                end
                ret
            end
            cbuf LV_WORD ctb l tb_line_start 0 0 lv-new drop lv-go
        end
    end
end

#def-last [*, line | kind] -> [* | line]
# The last line of the definition that starts at the line.
word def-last
    let l k in
        ctb dup l tb_line_start ctb l tb_line_end tb-part
        let a n in a n k def-line-ends? a n str_free end
        if l ret end
        while l 1 + ctb tb_line_count < do
            l 1 + l!
            ctb dup l tb_line_start ctb l tb_line_end tb-part
            let a n in a n k 2 == if "}" else "end" end starts_with? a n str_free end
            if break end
        end
        l
    end
end

#line-def [* | line] -> [* | kind]
# What the current buffer's line defines (def-line).
word line-def
    let l in
        ctb dup l tb_line_start ctb l tb_line_end tb-part
        let a n in a n lv-def-line nip nip a n str_free end
    end
end

#lv-off [*] -> [*]
word lv-off while g_lvs @ da_len do g_lvs @ 0 da_get lv-drop end end

#lv-limit [*, args | args_len] -> [*]
# :live limit MS [MB].
word lv-limit
    trim split_ws
    let ws in
        2 for i in
            i ws strlist_len < if
                ws i strlist_get parse_int
                let x ok in
                    ok not x 1 < or if "live: limit MILLISECONDS [MB]" say-err ws strlist_free ret end
                    i if x 16 max g_lv_mb! else x 600000 min g_lv_ms! end
                end
            end
        end
        ws strlist_free
        64 strbuf_new "live: " strbuf_append g_lv_ms @ strbuf_append_int " ms, " strbuf_append g_lv_mb @ strbuf_append_int " MB" strbuf_append strbuf_detach say-str
    end
end

#ex-live [*] -> [*]
# :live [EXPR|off|list|limit MS MB].
word ex-live
    ex-arg
    let a n in
        n 0 == if lv-toggle ret end
        a n "off" streq if lv-off ret end
        a n "limit" starts_with? n 5 == if 1 else n 5 > if a 5 + u8@ 32 == else 0 end end and if a 5 + n 5 - lv-limit ret end
        a n "list" streq if
            lv-drop-empty "live" qf-clear
            g_lvs @ da_len for i in
                g_lvs @ i da_get
                let v:Lv in
                    v.buf@ buf-abs let a n in a n v lv-at 1 + 1 v.res@ v.resn@ qf-add a n str_free end
                end
            end
            qf-refresh g_qf @ da_len if ex-copen else "nothing is marked (gl marks)" say end ret
        end
        cbuf l2-file? not if "live: not an L2 file" say-err ret end
        cbuf LV_EXPR ctb cline tb_line_start a n str_copy lv-new drop lv-go
    end
end command "live"

#lv-keys [*] -> [*]
word lv-keys
    KM_NORMAL "gl" q( lv-toggle ) key-map
    KM_VISUAL "gl" q( lv-mark-sel ) key-map
end

#lv-key-docs [*] -> [*]
word lv-key-docs
    KM_NORMAL "gl" "the result of the word or the test at the cursor beside it, run again as you type (:live); again: no more" doc-key
    KM_VISUAL "gl" "the same for the expression selected" doc-key
end

#lv-cmd-docs [*] -> [*]
word lv-cmd-docs
    "live" ":live [EXPR|off|list|limit MS [MB]]" "the test or the word at the cursor run after each pause in typing, its result beside it (or no more); EXPR: that expression, at the cursor's line; off: nothing any more; list: what is marked; limit: the time and the memory a run may take (2000 ms, 1024 MB)" doc-cmd
end

#help-live [* | sb] -> [* | sb]
# The topic's text.
word help-live
    "RESULTS AS YOU TYPE

gl on a test or a word, or on an expression selected in visual mode, marks
it: it is run after each pause in typing, and its result stands at the
line's end.  The text is as it is in the window, written or not; the files
it imports are as on the disk.

" strbuf_append
    "=> 7 \"abc\" 1.5" "the stack it leaves, the deepest first" help-row
    "=> 3  prints hello" "and its output's first line" help-row
    "=> passed" "a test; one that fails with what was expected" help-row
    "!! unknown word 'x'" "why there is no result: an error in it or in the file, a fault, a run that took too long" help-row
    ".. 7" "the result before, until the new one is there" help-row
    "
A word that takes values needs some: gl asks for them (:live 3 4 add), and
:live EXPR sets any expression at the cursor's line.  A comment's text can
be selected too.  gl on the line again takes the mark away, :live off all
of them, :live list shows them.

Only what is marked runs, and nothing is marked when lev starts: a mark on
a word that writes files writes them at every pause.  Each run is a process
of its own, in lev's working directory, with no input, 2 seconds and 1 GB
at most (:live limit MS MB); a change in the text ends it.

KEYS AND COMMANDS
" strbuf_append
    KM_NORMAL "gl" help-keys-of
    "live" help-cmds-of
end
