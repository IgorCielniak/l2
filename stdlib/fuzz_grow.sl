# fuzz_grow - how a word's time grows with its input (`l2 prof --grow`)
#
# The inputs come from the word's effect, as for `l2 fuzz` (fuzz.sl, lang/values.sl):
# texts of 16, 32, 64 ... bytes, lists of as many elements, and the same numbers for an
# integer.  A list is tried in order, backwards, mixed, with one number only ...  What a text is made
# of decides much (`((((` is hard for one word, a row of spaces for another), so each of many
# patterns is tried, those among them that the word's own code has as texts, and the one
# that grows the fastest is told.  Each row of sizes runs in a process of its own.

import fuzz.sl
import lang/gvars.sl
import float.sl
import fmt.sl
import math.sl

const _FG_MAX_TEXT 0x100000
const _FG_ROWS 64
const _FG_UNITS 24          # of the texts in the word's code, this many are tried
const _FG_KILL 1500         # ms a call may take before it is ended

# What a child measures, shared with it.
struct FgRow
    field n i64             # sizes measured
    field began i64         # when the call that runs was made (0: none runs)
    field began_cpu int     # and the processor time then
    field over i64          # the size whose call took too long (0: none)
    field threw i64         # how many of the sizes ended in a throw
    field crashed i64
    field size 512
    field ns 512
end

# One way to fill the texts.
struct FgShape
    field unit ptr          # repeated to fill a text
    field unit_len i64
    field way i64           # one of the FG_ below
    field order i64         # and the lists: one of the FL_
end

const FL_MIXED 0
const FL_UP 1
const FL_DOWN 2
const FL_SAME 3
const FL_PIPE 4             # up, then down again
const FL_FEW 5              # ten different numbers

const FG_REPEAT 0
const FG_LAST 1             # as FG_REPEAT, the last byte another
const FG_HALVES 2           # as FG_REPEAT; the second text half as long, its last byte another
const FG_WORDS 3            # words of random letters
const FG_BYTES 4            # random bytes

global _fg_shapes:List(FgShape)
global _fg_row:FgRow
global _fg_case             # the case the values are made from
global _fg_rng
global _fg_crashes         # rows that ended in a crash
global _fg_went            # rows with a size that did not throw

[*, unit:str | way:int] -> [*]
word _fg_shape
    FgShape.size halloc as FgShape let a n way s:FgShape in
        a s.unit! n s.unit_len! way s.way! FL_MIXED s.order!
        _fg_shapes@ s da_push _fg_shapes!
    end
end

# The patterns: the usual ones, then the texts of the word's code.
[* | f:Fuzz] -> [*]
word _fg_make_shapes
    64 da_new _fg_shapes!
    let f:Fuzz in
        0 0 let texts lists in
            f.vs@ vals_len for i in
                f.vs@ i vals_part ValPart.kind@ dup VAL_TEXT == if 1 texts+! end VAL_LIST == if 1 lists+! end
            end
            lists if
                6 for i in "a" FG_REPEAT _fg_shape _fg_shapes@ i da_get let s:FgShape in i s.order! end end
                texts 0 == if ret end
            end
            texts 0 == if "" FG_REPEAT _fg_shape ret end
            "a ab 1 0 ( [ { < \" \\ , a, 1, / . - # = ; : a. <a> [1, {\"a\": \xff" " " split let us in
                us strlist_len for i in us i strlist_get str_copy FG_REPEAT _fg_shape end
                us strlist_free
            end
            " " FG_REPEAT _fg_shape "\n" FG_REPEAT _fg_shape "a " FG_REPEAT _fg_shape "a\n" FG_REPEAT _fg_shape
            "a" FG_LAST _fg_shape "ab" FG_LAST _fg_shape " " FG_LAST _fg_shape "1" FG_LAST _fg_shape
            texts 1 > if "a" FG_HALVES _fg_shape "ab" FG_HALVES _fg_shape end
            "" FG_WORDS _fg_shape "" FG_BYTES _fg_shape
            f.vs@ Vals.words@ let ws in
                0 ws da_len 2 / for i in
                    ws i 2 * da_get ws i 2 * 1 + da_get let a n in
                        n 0 > n 40 <= and if a n FG_REPEAT _fg_shape 1 + end
                    end
                    dup _FG_UNITS >= if break end
                end drop
            end
            # (and the letters it compares with)
            f.vs@ Vals.numbers@ let ns in
                0 ns da_len for i in
                    ns i da_get let c in
                        c 32 > c 127 < and if
                            1 halloc dup c u8! 1 FG_REPEAT _fg_shape 1 +
                        end
                    end
                    dup _FG_UNITS >= if break end
                end drop
            end
        end
    end
end

# The text of n bytes at `to`; second: another text was filled before it.
[*, s:FgShape, to:ptr, n:int | second:bool] -> [*]
word _fg_fill
    let s:FgShape to n second in
        s.way@ match
            [FG_WORDS] => n for i in to i + _fg_rng @ 8 rng_below 0 == if ' ' else 'a' _fg_rng @ 26 rng_below + end u8! end
            [FG_BYTES] => n for i in to i + _fg_rng @ 256 rng_below u8! end
            [_] =>
                s.unit@ s.unit_len@ let u un in
                    n un min let k in
                        k for i in to i + u i + u8@ u8! end
                        # (what is there, once more behind it)
                        while k n < do to k + to k n k - min memcpy 2drop k n k - min k+! end
                    end
                end
                s.way@ FG_LAST == s.way@ FG_HALVES == second and or n 0 > and if to n + 1 - '!' u8! end
        end
    end
end

# A list of n elements at `to`, in a case: what its cell there holds.
[*, s:FgShape, t:ValPart, to:ptr | n:int] -> [* | cell:int]
word _fg_fill_list
    let s:FgShape t:ValPart to n in
        n for i in
            s.order@ match
                [FL_UP] => i
                [FL_DOWN] => n i -
                [FL_SAME] => 7
                [FL_PIPE] => i n i - min
                [FL_FEW] => i 7 * 10 %
                [_] => _fg_rng @ 10000000 rng_below
            end let v in
                to i 8 * + let p in
                    t.elem@ match
                        [VAL_TEXT] => 7 for k in p 6 + k - v 10 % '0' + u8! v 10 / v! end p 7 + '\n' u8!
                        [VAL_FLOAT] => p v int>float !
                        [_] => p v !
                    end
                end
            end
        end
        n t.elem@ VAL_TEXT == if 8 * end
    end
end

# The most elements a list can have.
[* | part:ValPart] -> [* | n:int]
word _fg_list_room let t:ValPart in t.room@ t.elem@ VAL_TEXT == if 8 / end end end

# The case for size n: what grows is part which, or every text and integer (-1).
[*, f:Fuzz, s:FgShape, which:int | n:int] -> [*]
word _fg_make
    let f:Fuzz s:FgShape which n in
        f.vs@ _fg_case @ 0 let vs:Vals c texts in
            vs vals_len for i in
                vs i vals_part c i _vals_cell let t:ValPart p in
                    which 0 < which i == or if n else n 10 min end let m in
                        t.kind@ VAL_TEXT == if
                            m t.room@ min m!
                            texts 0 > s.way@ FG_HALVES == and if m 2 / m! end
                            p m !
                            s vs c i vals_bytes_at texts _fg_fill
                            1 texts+!
                        elif t.kind@ VAL_LIST == if
                            p s t vs c i vals_bytes_at drop m t _fg_list_room min _fg_fill_list !
                        elif t.kind@ VAL_INT == if p m t.lo@ max t.hi@ min ! end
                    end
                end
            end
        end
    end
end

# The most that what grows can be.
[*, f:Fuzz | which:int] -> [* | n:int]
word _fg_most
    let f:Fuzz which in
        1 40 shl let most in
            f.vs@ vals_len for i in
                which 0 < which i == or if
                    f.vs@ i vals_part let t:ValPart in
                        t.kind@ VAL_TEXT == if most t.room@ min most! elif t.kind@ VAL_LIST == if most t _fg_list_room min most! elif t.kind@ VAL_INT == if most t.hi@ min most! end
                    end
                end
            end
            most
        end
    end
end

# The processor time of this process so far (a struct timespec).
sized_global _fg_cpu 16
[*] -> [* | ns:int]
word _fg_cpu_ns
    CLOCK_PROCESS_CPUTIME_ID _fg_cpu syscall.clock_gettime ignore
    _fg_cpu @ 1000000000 * _fg_cpu 8 + @ +
end

# How often this process has waited for something (ru_nvcsw of a struct rusage).
sized_global _fg_usage 144
[*] -> [* | n:int]
word _fg_waits
    0 _fg_usage syscall.getrusage ignore
    _fg_usage 128 + @
end

# The shortest of some calls with the case, in ns.
[* | f:Fuzz] -> [* | ns:int]
word _fg_measure
    let f:Fuzz in
        0x7fffffffffffffff 0 0 let best total calls in
            begin
                f.vs@ _fg_case @ vals_build
                f.top@ f.vs@ Vals.args@ f.vs@ Vals.cells@ let top args n in
                    n for i in top i 1 + 8 * - args i 8 * + @ ! end
                    f.words@ 2 da_get top n 8 * - let fn sp in
                        0 f.threw!
                        f.stack@ top stack_bounds_set
                        _fg_waits _fg_cpu_ns monotonic_ns let w0 c0 t0 in
                            c0 _fg_row@ swap FgRow.began_cpu!
                            t0 _fg_row@ swap FgRow.began!
                            try fn sp _fz_switch 2drop catch err_free 1 f.threw! end
                            monotonic_ns t0 - let t in
                                t total+!
                                # (on a busy machine a call is interrupted: what it computed
                                # counts, when it waited for nothing)
                                t 20000 > if _fg_cpu_ns c0 - _fg_waits w0 == if t min t! else drop end end
                                t best min best!
                            end
                            _fg_row@ 0 FgRow.began!
                        end
                        0 0 stack_bounds_set
                    end
                end
                f.vs@ vals_close
                1 calls+!
                calls 64 >= total 3000000 > calls 3 >= and or total 20000000 > or if break end
            again
            best
        end
    end
end

# The sizes of a row: doubled each time, or 1 more (step 1).
[*, f:Fuzz, s:FgShape, which:int, from:int, step:int | stop_ns:int] -> [*]
word _fg_child
    let f:Fuzz s:FgShape which n step stop in
        _fg_row@ f which _fg_most let r:FgRow most in
            1 9 0 0 0 syscall.prctl ignore
            f.null@ 0 syscall.dup2 ignore f.null@ 1 syscall.dup2 ignore f.null@ 2 syscall.dup2 ignore
            25 signal_ignore ignore 13 signal_ignore ignore
            16 halloc let lim in
                lim f.memory@ 0x100000 * ! lim 8 + lim @ ! 9 lim syscall.setrlimit ignore
                lim 0 ! lim 8 + 0 ! 4 lim syscall.setrlimit ignore
            end
            f.system@ not if _fz_sandbox if "l2 prof: this kernel has no seccomp filters, so the word cannot be kept from changing files and starting programs: --allow-system runs it anyway\n" ewrite_buf FUZZ_NOTED _fz_exit end end
            _fg_rng @ 1 xs64_init drop
            f.vs@ _fg_case @ _fg_rng @ vals_draw
            begin
                f s which n _fg_make
                f _fg_measure let t in
                    r.size.addr r.n@ 8 * + n !
                    r.ns.addr r.n@ 8 * + t !
                    f.threw@ r.threw@ + r.threw!
                    1 r.n+!
                    t stop > if break end
                end
                n most >= r.n@ _FG_ROWS >= or if break end
                step if n step + else n 2 * end most min n!
            again
            FUZZ_DONE _fz_exit
        end
    end
end

# A row measured: in _fg_row@.
[*, f:Fuzz, s:FgShape, which:int, from:int, step:int | stop_ns:int] -> [*]
word _fg_run
    let f:Fuzz s:FgShape which from step stop in
        _fg_row@ let r:FgRow in
            r FgRow.size memzero
            fork let pid err in
                err if "l2 prof: fork failed\n" ewrite_buf 2 exit end
                pid 0 == if f s which from step stop _fg_child end
                pid f.pid!
                begin
                    pid 1 waitpid ignore let got status in
                        got pid == if
                            status wifexited and-if status wexitstatus FUZZ_DONE == end not if
                                r.over@ 0 == if 1 r.crashed! end
                                status wifexited and-if status wexitstatus FUZZ_NOTED == end if 2 exit end
                            end
                            0 r.began!
                            ret
                        end
                    end
                    r.began@ let t in
                        # (too long: what it computed, or six times that on the clock)
                        t 0 != and-if
                            monotonic_ns t - let w in
                                w _FG_KILL 1000000 * >
                                and-if w _FG_KILL 6000000 * > or-if pid process_cpu_ns r.began_cpu@ - _FG_KILL 1000000 * > end end
                            end
                        end if
                            r.n@ if r.size.addr r.n@ 1 - 8 * + @ step if step + else 2 * end else from end r.over!
                            pid 9 kill ignore
                        end
                    end
                    0 f _fz_poll
                again
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  What the times say
# ---------------------------------------------------------------------------

# By which power of the size the time grew from step k - 1 to k.
[*, r:FgRow | k:int] -> [* | power:float]
word _fg_step
    let r:FgRow k in
        r.ns.addr k 8 * + @ int>float r.ns.addr k 1 - 8 * + @ 1 max int>float f/ flog2
        r.size.addr k 8 * + @ int>float r.size.addr k 1 - 8 * + @ int>float f/ flog2 f/
    end
end

# How the time grows: as the size to the power of this.  (The middle one of the last
# five steps: one step alone may be where a cache is full or memory comes from the system.)
[* | r:FgRow] -> [* | power:float]
word _fg_power
    let r:FgRow in
        r.n@ 1 - let k in
            k 0 < if r.over@ if 9.0 else 0.0 end ret end
            r.ns.addr k 8 * + @ let t in
                # (a call that took too long: at least that much more)
                r.over@ and-if t 1000 max 20 * _FG_KILL 1000000 * < end if 9.0 ret end
                # (too short to be told from the clock)
                t 400 < k 3 < or if 0.0 ret end
                r.ns.addr k 1 - 8 * + @ 1000 max 20 * t < if 9.0 ret end
            end
            k 5 < if 3 else 5 end let m in
                # (the one with as many below it as above)
                m for i in
                    r k i - _fg_step let x:float in
                        0 0 m for j in r k j - _fg_step let y:float in y x f< if swap 1 + swap elif y x f== if 1 + end end end
                        let below same in
                            m 2 / let half in below half <= below same + half > and if x ret end end
                        end
                    end
                end
            end
            0.0
        end
    end
end

# What the row would take for a million: to compare rows with.
[* | r:FgRow] -> [* | ns:float]
word _fg_weight
    let r:FgRow in
        r.n@ 0 == if r.over@ if 1.0e30 else 0.0 end ret end
        r.n@ 1 - 8 * let k in
            r.ns.addr k + @ int>float 1000000.0 r.size.addr k + @ int>float f/ r _fg_power 0.0 fmax fpow f*
        end
    end
end

[* | power:float] -> [* | s:str]
word _fg_class
    let p:float in
        p 0.25 f< if "the same for every size"
        elif p 0.75 f< if "slower than the input"
        elif p 1.35 f< if "linear, or n log n"
        elif p 1.7 f< if "more than linear, less than the square"
        elif p 2.35 f< if "the square: twice the input takes four times as long"
        elif p 2.7 f< if "more than the square"
        elif p 3.4 f< if "the cube: twice the input takes eight times as long"
        else "faster than the cube" end
    end
end

# 1,234 ns; 12.3 µs; 4.56 ms: three digits.
[* | ns:int] -> [* | s:str]
word _fg_time
    int>float let t:float in
        t 1000.0 f< if t float>int "%d ns" sprintf
        else
            "µs" t 1000.0 f/ let a n x:float in
                x 1000.0 f>= if "ms" n! a! x 1000.0 f/ x! end
                x 1000.0 f>= if "s" n! a! x 1000.0 f/ x! end
                x a n x 100.0 f>= if "%.0f %s" elif x 10.0 f>= if "%.1f %s" else "%.2f %s" end sprintf
            end
        end
    end
end

# 1048576 as 1,048,576.
[* | n:int] -> [* | s:str]
word _fg_number
    32 strbuf_new swap int>str let sb a n in
        n for i in
            i 0 > n i - 3 % 0 == and if sb ',' strbuf_append_char drop end
            sb a i + u8@ strbuf_append_char drop
        end
        sb strbuf_str
    end
end

# Text columns (UTF-8 counts its letters).
[*, s:str | width:int] -> [*]
word _fg_right
    let a n w in
        0 n for i in a i + u8@ 0xc0 band 0x80 != if 1 + end end let k in
            w k - 0 max for " " write_buf end
        end
        a n write_buf
    end
end

[*, f:Fuzz | which:int] -> [* | s:str]
word _fg_what
    let f:Fuzz which in
        which 0 < if "all of them" else f.vs@ which vals_part let t:ValPart in t.name@ t.name_len@ end end
    end
end

# What the texts of the row are, for the reader.
[*, f:Fuzz, s:FgShape | which:int] -> [*]
word _fg_tell_input
    let f:Fuzz s:FgShape which in
        _fg_rng @ 1 xs64_init drop
        f s which 4096 _fg_make
        f.vs@ vals_len for i in
            f.vs@ i vals_part let t:ValPart in
                t.kind@ VAL_TEXT == if
                    f.vs@ _fg_case @ i vals_bytes_at let a n in
                        128 strbuf_new let sb in
                            sb a n 24 min vals_quote drop
                            n 24 > if
                                sb " ... " strbuf_append
                                a n + 6 - 6 vals_quote drop
                            end
                            t.name@ t.name_len@ sb strbuf_str "  %s: %s\n" printf
                            sb strbuf_free
                        end
                    end
                elif t.kind@ VAL_LIST == if
                    t.name@ t.name_len@ "  %s: " printf
                    f.vs@ _fg_case @ i vals_bytes_at drop let a in
                        6 for k in
                            t.elem@ VAL_TEXT == if a k 8 * + 7 write_buf else a k 8 * + @ t.elem@ VAL_FLOAT == if float>int end puti end " " write_buf
                        end
                    end
                    s.order@ match
                        [FL_UP] => "... (in order)" [FL_DOWN] => "... (backwards)" [FL_SAME] => "... (one value)"
                        [FL_PIPE] => "... (up, then down)" [FL_FEW] => "... (ten values)" [_] => "... (mixed)"
                    end puts
                elif t.kind@ VAL_INT == which 0 >= and i which != and if
                    t.name@ t.name_len@ _fg_case @ i _vals_cell @ "  %s: %d\n" printf
                end
            end
        end
    end
end

# The row's table.
[* | r:FgRow] -> [*]
word _fg_table
    let r:FgRow in
        "size" 14 _fg_right "time" 12 _fg_right "  times the one before" puts
        r.n@ for i in
            # (the short ones say nothing when there are enough others)
            r.n@ i - 11 > if continue end
            r.size.addr i 8 * + @ r.ns.addr i 8 * + @ let n t in
                n _fg_number 14 _fg_right t _fg_time 12 _fg_right
                i if t int>float r.ns.addr i 1 - 8 * + @ 1 max int>float f/ "  %.1f" printf end
                "" puts
            end
        end
        r.over@ if r.over@ _fg_number 14 _fg_right "more than " _FG_KILL int>str str_cat " ms" str_cat 22 _fg_right "" puts end
    end
end

# Whether each size more takes some times as long (it starts at the last size that was done): the
# factor, or 0.0.  Its row is measured then.
[*, f:Fuzz, s:FgShape | which:int] -> [* | factor:float]
word _fg_factor
    let f:Fuzz s:FgShape which in
        _fg_row@ let r:FgRow in
            f s which r.n@ if r.size.addr r.n@ 1 - 8 * + @ else 1 end 1 200000000 _fg_run
            r.n@ 3 < if 0.0 ret end
            r.n@ 1 - let k in
                k 3 / let j in
                    r.ns.addr k 8 * + @ int>float r.ns.addr j 8 * + @ 1 max int>float f/ 1.0 k j - int>float f/ fpow let x:float in
                        x 1.15 f>= if x else 0.0 end
                    end
                end
            end
        end
    end
end

# The pattern with which the time grows the fastest (a million would take the longest).
[*, f:Fuzz | which:int] -> [* | s:FgShape]
word _fg_worst
    let f:Fuzz which in
        _fg_shapes@ 0 da_get -1.0 let best:FgShape most:float in
            _fg_shapes@ da_len for i in
                f _fg_shapes@ i da_get which f which _fg_first 0 4000000 _fg_run
                _fg_row@ _fg_weight let w:float in
                    _fg_row@ let r:FgRow in
                        r.crashed@ if 1 _fg_crashes+! end
                        r.n@ 0 > r.threw@ r.n@ < and if 1 _fg_went+! end
                    end
                    w most f> if w most! _fg_shapes@ i da_get best! end
                end
            end
            best
        end
    end
end

# A row's first size: an integer may be a count of calls that double each time.
[*, f:Fuzz | which:int] -> [* | n:int]
word _fg_first
    let f:Fuzz which in
        f.vs@ vals_len for i in
            which 0 < which i == or if f.vs@ i vals_part ValPart.kind@ VAL_INT == if 1 ret end end
        end
        16
    end
end

# (A bool, or a number with a few values, has no size.)
[* | part:ValPart] -> [* | bool]
word _fg_grows?
    let t:ValPart in
        t.kind@ is? [VAL_TEXT | VAL_LIST] if 1 ret end
        t.kind@ VAL_INT == and-if t.hi@ 16 - t.lo@ > t.hi@ 16 > and end
    end
end

# Starts as fuzz_start; the texts have room for a million bytes.
[*] -> [*]
word grow_start
    0 8 fuzz_start
    _fz_f _FG_MAX_TEXT Fuzz.max_text!
end

# Measures the word and tells how it grows: the program's exit status.
[*] -> [* | status:int]
word grow_main
    _fz_f let f:Fuzz in
        FgRow.size _fz_shared as FgRow _fg_row! 64 halloc _fg_rng!
        "/dev/null" 2 0 open_file ?fail "no /dev/null" as int f.null!
        0 _FZ_STACK 8192 + 3 34 -1 0 mmap let st in
            st 0 < if "l2 prof: no memory\n" ewrite_buf 2 exit end
            st 4096 0 syscall.mprotect ignore
            st 4096 + _FZ_STACK + 4096 0 syscall.mprotect ignore
            st 4096 + f.stack!
            st 4096 + _FZ_STACK + 64 - f.top!
        end
        f.vs@ vals_case _fg_case!
        f.vs@ _vals_map
        f _fg_make_shapes
        0 let grows in
            f.vs@ vals_len for i in f.vs@ i vals_part _fg_grows? if 1 grows+! end end
            grows 0 == if "l2 prof: nothing that `" ewrite_buf f 0 _fz_name ewrite_buf "` takes has a size: --grow needs a text (`s:str`), a list (`xs:List(int)`) or an integer\n" ewrite_buf 2 ret end
            # (each alone when there are several, and all together)
            -1 -1.0 0 let worst heavy:float shape in
                grows 1 > if
                    f.vs@ vals_len for i in
                        f.vs@ i vals_part _fg_grows? if
                            f i _fg_worst let s:FgShape in
                                f s i f i _fg_first 0 50000000 _fg_run
                                f i _fg_what _fg_row@ _fg_power _fg_class "`%s` grows: %s\n" printf
                            end
                        end
                    end
                end
                f -1 _fg_worst shape!
                f shape as FgShape -1 _fg_tell
            end
        end
        _fg_went @ 0 == if "  each of these inputs made it throw: how far it reads them decides. Write a word that takes `n:int`, makes an input of that size and calls this one" puts end
        _fg_crashes @ if "  it crashed with some of the inputs: `l2 fuzz` shows one" puts end
        0
    end
end

# The growth of all of it told, with its table.
[*, f:Fuzz, s:FgShape | which:int] -> [*]
word _fg_tell
    let f:Fuzz s:FgShape which in
        _fg_row@ let r:FgRow in
            f s which f which _fg_first 0 200000000 _fg_run
            r _fg_power let p:float in
                0.0 let x:float in
                    p 8.0 f> if
                        f s which _fg_factor x!
                        # (not by steps of 1 either: the doubled row again)
                        x 0.0 f== if f s which f which _fg_first 0 200000000 _fg_run end
                    end
                    f 0 _fz_name write_buf ": " write_buf
                    x 0.0 f> if x "each one more takes %.1f times as long" printf else p _fg_class write_buf end
                    "\n" puts
                    r _fg_table
                    "" puts
                    f s which _fg_tell_input
                end
            end
        end
    end
end
