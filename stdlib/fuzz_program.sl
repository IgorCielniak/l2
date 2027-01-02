# fuzz_program - a word against another program (`l2 compare`)
#
# The word gets inputs made from its effect, as for `l2 fuzz` (fuzz.sl, lang/values.sl), and
# the program gets the same ones: the values a line each on its standard input (a single text
# as it is), or where `{NAME}` stands in its arguments.  What the word writes, and then the
# values it leaves, a line each, must be what the program writes; where the word throws the
# program must end with another status than 0.  With --lines the program is started for many
# inputs at once: each line of its input is one (its values between tabs), and the same line
# of its output the answer, `error` where the word throws.
#
# A child runs the word for a batch of inputs and writes its answers down; the program is
# started by the watcher, which is not locked in.

import fuzz.sl
import lang/gvars.sl
import lang/short_circuit.sl
import lang/is.sl
import float.sl
import fs.sl

const _FP_BATCH 1024        # the most inputs answered at once
const _FP_SLOTS 16          # the most programs at once
const _FP_KILL 10000        # ms the program may take
const _FP_SHOWN 2000        # bytes of an answer that are told

# What one started program reads and writes.
struct FpSlot
    field in Fd
    field out Fd
    field err Fd
    field pid Pid
    field status i64        # waitpid's; -1: it took too long
    field text ptr          # what it wrote
    field len i64
end

global _fp_prog:List(str)   # the program and its arguments
global _fp_lines
global _fp_bytes            # texts need be no UTF-8
global _fp_cases            # shared: the batch's cases
global _fp_ends             # shared: where each answer ends in _fp_answers
global _fp_threw            # shared: a byte each
global _fp_n                # shared: how many there are
global _fp_answers          # a file in memory
global _fp_text             # the answers, read
global _fp_slots
global _fp_width            # so many programs at once
global _fp_started          # programs started

# The options of its own, and the program after `--`.
[*] -> [*]
word _fp_take_args
    strlist_new _fp_prog!
    0 let after in
        argc for i in
            i arg let a n in
                after if _fp_prog@ a n strlist_push _fp_prog!
                elif a n "--lines" streq if 1 _fp_lines!
                elif a n "--bytes" streq if 1 _fp_bytes!
                elif a n "--" streq if 1 after! end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The word's side, in the child
# ---------------------------------------------------------------------------

# The texts as the program can be given them.
[*, f:Fuzz | c:ptr] -> [*]
word _fp_clean
    let f:Fuzz c in
        0 let args in
            f.vs@ vals_len for i in f.vs@ i vals_part ValPart.owner@ 0 < if 1 args+! end end
            f.vs@ vals_len for i in
                # (a list is its elements with a blank between: none in them, and none empty)
                f.vs@ i vals_part let t:ValPart in
                    t.kind@ VAL_LIST == t.elem@ VAL_TEXT == and if
                        f.vs@ c i vals_bytes_at let a n in
                            n for k in
                                a k + u8@ let b in
                                    b 33 < b 126 > or if a k + b '\n' == if '\n' else '_' end u8! end
                                end
                                a k + u8@ '\n' == and-if k 0 == or-if a k + 1 - u8@ '\n' == end end if a k + 'a' u8! end
                            end
                        end
                    end
                end
                f.vs@ i vals_part ValPart.kind@ VAL_TEXT == if
                    f.vs@ c i vals_bytes_at let a n in
                        _fp_bytes @ 0 == and-if a n utf8_valid? not end if n for k in a k + u8@ 127 > if a k + '?' u8! end end end
                        args 1 > _fp_lines @ or _fp_named? or if
                            n for k in a k + u8@ is? [0 | '\n' | '\r' | '\t'] if a k + ' ' u8! end end
                        end
                    end
                end
            end
        end
    end
end

# An argument of the program names an input.
[*] -> [* | bool]
word _fp_named?
    _fp_prog@ strlist_len for i in _fp_prog@ i strlist_get "{" contains? if 1 ret end end
    0
end

# The elements of the list at x with a blank between.
[*, sb:ptr, t:ValPart | x:ptr] -> [*]
word _fp_list
    let sb t:ValPart x in
        x 0 == if ret end
        x @ t.elem@ VAL_TEXT == if 2 / end t.head@ 32 == if x 16 + @ else x 8 + end let n p in
            n for i in
                i if sb ' ' strbuf_append_char drop end
                sb t.elem@ match
                    [VAL_TEXT] => p i 16 * + @ p i 16 * + 8 + @ strbuf_append
                    [VAL_FLOAT] => p i 8 * + @ as float f>str_short strbuf_append
                    [_] => p i 8 * + @ strbuf_append_int
                end drop
            end
        end
    end
end

# The values the word left, in sb.
[*, f:Fuzz | sb:ptr] -> [*]
word _fp_values
    let f:Fuzz sb in
        f _fz_result as Vals f.top@ 0 let vs:Vals p k in
            # (no effect it could be told by: the cells)
            vs 0 == if f _fz_cells for i in sb p i 1 + 8 * - @ strbuf_append_int _fp_between strbuf_append_char drop end ret end
            vs vals_len for i in
                vs i vals_part let t:ValPart in
                    t.owner@ 0 < if
                        k if sb _fp_between strbuf_append_char drop end 1 k!
                        -8 p+!
                        t.kind@ match
                            [VAL_TEXT] => -8 p+! p @ 0 > if sb p 8 + @ p @ strbuf_append drop end
                            [VAL_FLOAT] => sb p @ as float f>str_short strbuf_append drop
                            [VAL_LIST] => sb t p @ _fp_list
                            [_] => sb p @ strbuf_append_int drop
                        end
                    end
                end
            end
        end
    end
end

[*] -> [* | c:int]
word _fp_between _fp_lines @ if '\t' else '\n' end end

# The word's answer to the case, the k-th one.
[*, f:Fuzz, c:ptr | k:int] -> [*]
word _fp_answer
    let f:Fuzz c k in
        f.map@ f.map_len@ _fz_clear
        f 0 c _fz_call
        f.sb@ strbuf_reset let sb in
            f.out@ as Fd 0 1 seek ignore let n in
                n 0 > if
                    n FUZZ_TEXT min strbuf_new let b in
                        b strbuf_data f.out@ swap n FUZZ_TEXT min 0 syscall.pread64 0 max let got in sb b strbuf_data got strbuf_append drop end
                        b strbuf_free
                    end
                    f.out@ 0 syscall.ftruncate ignore
                    f.out@ as Fd 0 0 seek ignore drop
                end
            end
            f.threw@ if sb strbuf_reset f.err@ err_msg strbuf_append drop f.err@ err_free
            else
                f.sh@ FUZZ_READING FuzzShared.state!
                f sb _fp_values
                f.sh@ FUZZ_IDLE FuzzShared.state!
            end
            f.vs@ vals_close
            _fp_ends @ k 8 * + let at in
                _fp_answers @ sb strbuf_data sb strbuf_len at @ syscall.pwrite64 ignore
                at 8 + at @ sb strbuf_len + !
            end
            _fp_threw @ k + f.threw@ u8!
            _fp_n @ k 1 + !
        end
    end
end

# A batch of answers, or the one for f.cur@; it does not come back.
[* | f:Fuzz] -> [*]
word _fp_child
    let f:Fuzz in
        f _fz_locked_in
        f.sh@ let sh:FuzzShared in
            f.single@ if f f.cur@ 0 _fp_answer FUZZ_DONE _fz_exit end
            _fp_batch for k in
                sh.runs@ f.max_runs@ >= monotonic_ns f.until@ >= or if break end
                f _fz_next
                f f.cur@ _fp_clean
                f.vs@ _fp_cases @ k f.kept_size@ * + f.cur@ vals_copy
                f f.cur@ k _fp_answer
                f _fz_keep
                1 sh.runs+!
            end
        end
        FUZZ_DONE _fz_exit
    end
end

# (Few while each needs a process: the time is looked at between two batches.)
[*] -> [* | n:int]
word _fp_batch _fp_lines @ if _FP_BATCH else _fp_width @ 8 * end end

# The word's answers, read: 0, or what ended the child (_fz_failed's).
[* | f:Fuzz] -> [* | sig:int]
word _fp_ask_word
    let f:Fuzz in
        _fp_n @ 0 !
        f &_fp_child _fz_start_child f swap _fz_failed let sig in
            _fp_n @ @ let n in
                _fp_ends @ n 8 * + @ let size in
                    _fp_text @ hfree
                    size 1 + halloc _fp_text!
                    _fp_answers @ _fp_text @ size 0 syscall.pread64 ignore
                end
            end
            sig
        end
    end
end

[* | k:int] -> [* | s:str]
word _fp_word_said _fp_ends @ swap 8 * + let at in _fp_text @ at @ + at 8 + @ at @ - end end

# ---------------------------------------------------------------------------
#  The program's side
# ---------------------------------------------------------------------------

# A value of the case as the program reads it.
[*, f:Fuzz, sb:ptr, c:ptr | i:int] -> [*]
word _fp_value
    let f:Fuzz sb c i in
        f.vs@ i vals_part c i _vals_cell @ let t:ValPart v in
            t.kind@ match
                [VAL_TEXT] => sb f.vs@ c i vals_bytes_at strbuf_append drop
                [VAL_FLOAT] => sb v as float f>str_short strbuf_append drop
                [VAL_LIST] =>
                    f.vs@ c i vals_bytes_at t.elem@ VAL_TEXT == if
                        2dup _vals_lines for k in k if sb ' ' strbuf_append_char drop end _vals_line sb -rot strbuf_append drop end 2drop
                    else
                        8 / let a n in
                            n for k in
                                k if sb ' ' strbuf_append_char drop end
                                sb a k 8 * + @ t.elem@ VAL_FLOAT == if as float f>str_short strbuf_append else strbuf_append_int end drop
                            end
                        end
                    end
                [_] => sb f.vs@ c i vals_value strbuf_append_int drop
            end
        end
    end
end

# The argument with the values in it: marks in `used` those that are.
[*, f:Fuzz, c:ptr, s:str | used:ptr] -> [* | own s:str]
word _fp_filled
    let f:Fuzz c a n used in
        n 16 + strbuf_new 0 let sb i in
            while i n < do
                0 let skip in
                    a i + u8@ '{' == if
                        f.vs@ vals_len for j in
                            f.vs@ j vals_part let t:ValPart in
                                t.owner@ 0 < and-if t.name_len@ 2 + n i - <= end and-if a i + 1 + t.name_len@ t.name@ t.name_len@ streq end and-if a i + 1 + t.name_len@ + u8@ '}' == end if
                                    f sb c j _fp_value
                                    used j + 1 u8!
                                    t.name_len@ 2 + skip! break
                                end
                            end
                        end
                    end
                    skip if skip i+! else sb a i + u8@ strbuf_append_char drop 1 i+! end
                end
            end
            sb strbuf_detach
        end
    end
end

# The program as a command for the case (0: with its arguments as they are), and its input in sb.
[*, f:Fuzz, c:ptr | sb:ptr] -> [* | own cmd:ptr]
word _fp_command
    let f:Fuzz c sb in
        _fp_prog@ 0 strlist_get cmd_new cmd_tied f.vs@ vals_len 1 + halloc 0 let cmd used k in
            used f.vs@ vals_len 1 + memzero
            _fp_prog@ strlist_len for i in
                i 0 == if continue end
                _fp_prog@ i strlist_get let a n in
                    c if f c a n used _fp_filled let b bn in cmd b bn cmd_arg drop b bn str_free end
                    else cmd a n cmd_arg drop end
                end
            end
            c if
                f.vs@ vals_len for i in
                    f.vs@ i vals_part ValPart.owner@ 0 < used i + u8@ not and if
                        k if sb _fp_between strbuf_append_char drop end
                        1 k+!
                        f sb c i _fp_value
                    end
                end
                # (a line has an end; a single text is given as it is)
                k 1 > _fp_lines @ or or-if k 1 == f.vs@ 0 vals_part ValPart.kind@ VAL_TEXT != and end if sb '\n' strbuf_append_char drop end
            end
            used hfree cmd
        end
    end
end

[* | i:int] -> [* | slot:FpSlot]
word _fp_slot FpSlot.size * _fp_slots @ + as FpSlot end

# Starts the program in the slot with the text as its input.
[*, slot:FpSlot, own cmd:ptr | sb:ptr] -> [*]
word _fp_start
    let s:FpSlot cmd sb in
        s.in@ as int 0 syscall.ftruncate ignore s.out@ as int 0 syscall.ftruncate ignore s.err@ as int 0 syscall.ftruncate ignore
        s.in@ as int sb strbuf_data sb strbuf_len 0 syscall.pwrite64 ignore
        s.in@ 0 0 seek ignore drop s.out@ 0 0 seek ignore drop s.err@ 0 0 seek ignore drop
        cmd s.in@ s.out@ s.err@ cmd_spawn_fds let pid err in
            err if
                "l2 compare: cannot start " ewrite_buf _fp_prog@ 0 strlist_get ewrite_buf ": " ewrite_buf err err_msg eputs 2 exit
            end
            pid s.pid!
        end
        1 _fp_started+!
        cmd cmd_free
    end
end

# Waits for it, and reads what it wrote.
[* | slot:FpSlot] -> [*]
word _fp_finish
    let s:FpSlot in
        s.pid@ pidfd_open let fd err in
            err 0 == if
                16 halloc let p in
                    p 0x100000000 fd as int bor !
                    p 1 _FP_KILL syscall.poll 0 == if s.pid@ 9 kill ignore s.pid@ 0 waitpid ignore 2drop -1 s.status! else s.pid@ 0 waitpid ignore s.status! drop end
                    p hfree
                end
                fd close ignore
            else s.pid@ 0 waitpid ignore s.status! drop end
        end
        s.out@ 0 2 seek ignore let n in
            s.text@ hfree n 1 + halloc s.text! n s.len!
            s.out@ as int s.text@ n 0 syscall.pread64 ignore
        end
    end
end

# The program's status as an exit code: 128 and the signal, -1 for too long.
[* | slot:FpSlot] -> [* | code:int]
word _fp_code FpSlot.status@ dup 0 < if ret end dup wifexited if wexitstatus else wtermsig 128 + end end

# ---------------------------------------------------------------------------
#  The comparison
# ---------------------------------------------------------------------------

# Without the spaces and line ends at its end.
[* | s:str] -> [* | s:str]
word _fp_trimmed
    while dup 0 > and-if 2dup + 1 - u8@ is? [' ' | '\n' | '\r' | '\t'] end do 1 - end
end

# The same text, or the same numbers where a float is written another way.
[*, a:str | b:str] -> [* | bool]
word _fp_equal?
    _fp_trimmed 2swap _fp_trimmed 2swap let a:str b:str in
        a b streq if 1 ret end
        a "\n" split b "\n" split let as_ bs in
            as_ strlist_len bs strlist_len == let same in
                same if
                    as_ strlist_len for i in
                        as_ i strlist_get _fp_trimmed bs i strlist_get _fp_trimmed let x:str y:str in
                            x y streq not and-if x y _fp_same_number? not end if 0 same! break end
                        end
                    end
                end
                as_ strlist_free bs strlist_free
                same
            end
        end
    end
end

# 1e3 and 1000.0, nan and NaN: a number with a point, an exponent or a name on one side.
[*, a:str | b:str] -> [* | bool]
word _fp_same_number?
    let a:str b:str in
        a _fp_integer? b _fp_integer? and if 0 ret end
        a str>float let x:float okx in
            b str>float let y:float oky in
                okx oky and and-if x y f== or-if x x f== not y y f== not and end end
            end
        end
    end
end

[* | s:str] -> [* | bool]
word _fp_integer? let a n in n for i in a i + u8@ is? ['0'..'9' | '-' | '+'] not if 0 ret end end n 0 > end end

# Whether the program said of the k-th case what the word did.
[*, k:int | slot:FpSlot] -> [* | bool]
word _fp_agrees?
    let k s:FpSlot in
        _fp_threw @ k + u8@ if s _fp_code dup 0 > swap 128 < and
        else s.status@ 0 == and-if k _fp_word_said s.text@ s.len@ _fp_equal? end end
    end
end

# The first case of the batch on which they differ (-1: none).
[* | f:Fuzz] -> [* | k:int]
word _fp_ask_program
    let f:Fuzz in
        _fp_n @ @ 0 1024 strbuf_new let n done sb in
            n 0 == if sb strbuf_free -1 ret end
            _fp_lines @ if
                0 let cmd in
                    n for k in
                        cmd if cmd cmd_free end
                        f _fp_cases @ k f.kept_size@ * + sb _fp_command cmd!
                    end
                    0 _fp_slot let s:FpSlot in
                        s cmd sb _fp_start s _fp_finish
                        sb strbuf_free
                        s.text@ s.len@ 0 let a left at in
                            n for k in
                                # (no line any more: nothing was said of it)
                                a at + left at - '\n' index_of_byte let e in
                                    e 0 < at left >= and if k ret end
                                    e 0 < if left at - e! end
                                    a at + e k _fp_line_agrees? not if k ret end
                                    e 1 + at+!
                                end
                            end
                        end
                    end
                end
                -1 ret
            end
            while done n < do
                n done - _fp_width @ min let m in
                    m for i in
                        sb strbuf_reset drop
                        i _fp_slot f _fp_cases @ done i + f.kept_size@ * + sb _fp_command sb _fp_start
                    end
                    -1 let bad in
                        m for i in
                            i _fp_slot dup _fp_finish
                            done i + swap _fp_agrees? not bad 0 < and if done i + bad! end
                        end
                        bad 0 >= if sb strbuf_free bad ret end
                    end
                    m done+!
                end
            end
            sb strbuf_free
            -1
        end
    end
end

# --lines: the line is the answer to the k-th case.
[*, line:str | k:int] -> [* | bool]
word _fp_line_agrees?
    let a n k in
        _fp_threw @ k + u8@ if a n _fp_trimmed "error" streq else k _fp_word_said a n _fp_equal? end
    end
end

# vals_shrink's question: they differ on this one too, and the word does not crash.
[* | c:ptr] -> [* | bool]
word _fp_differs?
    _fz_f let c f:Fuzz in
        monotonic_ns f.deadline@ > if 0 ret end
        f c _fp_clean
        f.vs@ f.cur@ c vals_copy f.vs@ _fp_cases @ c vals_copy
        1 f.single! f _fp_ask_word 0 f.single!
        0 != if 0 ret end
        f _fp_ask_program 0 >=
    end
end

# ---------------------------------------------------------------------------
#  The report
# ---------------------------------------------------------------------------

[*] -> [* | own s:str]
word _fp_prog_text
    64 strbuf_new let sb in
        _fp_prog@ strlist_len for i in i if sb ' ' strbuf_append_char drop end sb _fp_prog@ i strlist_get strbuf_append drop end
        sb strbuf_detach
    end
end

# An answer: on the line when it is one, else in lines below it.
[* | s:str] -> [*]
word _fp_tell_answer
    _fp_trimmed let a n in
        n 0 == if "nothing" puts ret end
        n _FP_SHOWN > let more in
            n _FP_SHOWN min n!
            a n utf8_valid? n for i in a i + u8@ dup 32 < swap '\n' != and if drop 0 break end end if
                a n "\n" contains? if
                    "" puts
                    a n "\n" split let ls in ls strlist_len for i in "    " write_buf ls i strlist_get puts end ls strlist_free end
                else a n puts end
            else
                n 2 * 8 + strbuf_new a n vals_quote dup strbuf_str puts strbuf_free
            end
            more if "    ... (cut)" puts end
        end
    end
end

[*, f:Fuzz | tries:int] -> [*]
word _fp_report
    let f:Fuzz tries in
        f 0 _fz_name write_buf " and " write_buf _fp_prog_text puts
        "do not do the same:\n" puts
        "    " write_buf
        f.vs@ f.found@ vals_place
        256 strbuf_new f.vs@ f.found@ f 0 _fz_name vals_source dup strbuf_str puts strbuf_free
        "" puts
        "  the word:    " write_buf
        _fp_threw @ u8@ if "throws " write_buf end
        0 _fp_word_said _fp_tell_answer
        "  the program: " write_buf
        0 _fp_slot let s:FpSlot in
            s _fp_code let code in
                code 0 < if "runs longer than " write_buf _FP_KILL 1000 / puti " seconds" puts
                elif code 128 > if "ended by signal " write_buf code 128 - puti "" puts
                elif code if "exit status " write_buf code puti "" puts s _fp_tell_errors
                else s.text@ s.len@ _fp_tell_answer end
            end
        end
        "\n  found after " write_buf f.sh@ FuzzShared.runs@ puti " inputs, made smaller in " write_buf tries puti " tries; --seed " write_buf f.seed@ puti " finds it again" puts
    end
end

# The last line the program wrote on stderr.
[* | slot:FpSlot] -> [*]
word _fp_tell_errors
    let s:FpSlot in
        s.err@ 0 2 seek ignore let n in
            n 0 == if ret end
            n 1000 min let k in
                k halloc let b in
                    s.err@ as int b k n k - syscall.pread64 ignore
                    b k _fp_trimmed let a m in
                        a m "\n" last_index_of let at in at 0 >= if at 1 + a+! at 1 + neg m+! end end
                        "    " write_buf a m puts
                    end
                    b hfree
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The run
# ---------------------------------------------------------------------------

[*] -> [* | fd:Fd]
word _fp_memory_file
    "l2compare\0" drop 0 syscall.memfd_create dup 0 < if drop "l2 compare: no file in memory\n" ewrite_buf 2 exit 0 end as Fd
end

# The program fails whatever it is given: it is not the word that is asked about then.
[* | f:Fuzz] -> [*]
word _fp_first_look
    let f:Fuzz in
        _fp_lines @ if ret end
        0 _fp_slot let s:FpSlot in
            s.status@ 0 == if ret end
            _fp_n @ @ _fp_width @ min 0 let m bad in
                m 2 < if ret end
                m for i in i _fp_slot _fp_code s _fp_code == _fp_threw @ i + u8@ not and if 1 bad+! end end
                bad m != if ret end
            end
            "l2 compare: the program fails with each input: " write_buf
            s _fp_code let code in
                code 0 < if "it does not end" puts
                elif code 128 > if "signal " write_buf code 128 - puti "" puts
                else "exit status " write_buf code puti "" puts end
            end
            s _fp_tell_errors
            2 exit
        end
    end
end

# The processors this process may use.
[*] -> [* | n:int]
word _fp_cpus
    128 halloc let set in
        0 128 set syscall.sched_getaffinity 0 max 0 let n count in
            n for i in set i + u8@ while dup do dup 1 band count+! 1 shr end drop end
            set hfree count
        end
    end
end

# Compares the word with the program until they differ or the time is over: the exit status.
[*] -> [* | status:int]
word program_main
    _fz_f let f:Fuzz in
        _fp_take_args
        _fp_prog@ strlist_len 0 == if "l2 compare: no program given" eputs 2 ret end
        _fp_prog@ 0 strlist_get which if str_free else 2drop "l2 compare: there is no program `" ewrite_buf _fp_prog@ 0 strlist_get ewrite_buf "`" eputs 2 ret end
        f _fz_prepare
        _fp_memory_file as int f.out! _fp_memory_file as int _fp_answers!
        _fp_cpus 1 max _FP_SLOTS min _fp_width!
        _FP_BATCH f.kept_size@ * _fz_shared _fp_cases! _FP_BATCH 1 + 8 * _fz_shared _fp_ends! _FP_BATCH _fz_shared _fp_threw! 8 _fz_shared _fp_n!
        8 halloc _fp_text!
        _FP_SLOTS FpSlot.size * halloc _fp_slots!
        _FP_SLOTS for i in
            i _fp_slot let s:FpSlot in _fp_memory_file s.in! _fp_memory_file s.out! _fp_memory_file s.err! 8 halloc s.text! 0 s.len! 0 s.status! end
        end
        monotonic_ns let t0 in
            t0 f.shown! t0 f.seconds@ 1000000000 * + f.until!
            1 let first in
                begin
                    f _fp_ask_word let sig in
                        sig if f sig _fz_take f.failures@ 0 != if 1 ret end end
                    end
                    f _fp_ask_program let k in
                        first if 0 first! f _fp_first_look end
                        k 0 >= if
                            f.vs@ f.found@ _fp_cases @ k f.kept_size@ * + vals_copy
                            monotonic_ns 20000000000 + f.deadline!
                            f.vs@ f.found@ &_fp_differs? vals_shrink let tries in
                                # (its last question was of another one)
                                monotonic_ns 20000000000 + f.deadline!
                                f.found@ _fp_differs? not if
                                    "l2 compare: they differed once, and not with the same input again (does one of them keep something, or tell the time?):\n" puts
                                end
                                f tries _fp_report
                            end
                            1 ret
                        end
                    end
                    f.sh@ FuzzShared.runs@ f.max_runs@ >= monotonic_ns f.until@ >= or if break end
                again
            end
            monotonic_ns t0 - let ns in
                f.tty@ if "\r\e[K" ewrite_buf end
                f 0 _fz_name write_buf " and " write_buf _fp_prog_text write_buf ": no difference found" puts
                "  " write_buf f.sh@ FuzzShared.runs@ puti " inputs in " write_buf ns 1000000000 / puti "." write_buf ns 100000000 / 10 % puti " s, " write_buf
                f.sh@ FuzzShared.places@ puti " places of the code reached" write_buf
                f.sh@ FuzzShared.throws@ if ", it threw for " write_buf f.sh@ FuzzShared.throws@ puti end
                "; seed " write_buf f.seed@ puti "" puts
            end
        end
        0
    end
end
