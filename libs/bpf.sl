# bpf - small programs that the kernel runs, written in L2
#
#   import libs/bpf.sl
#
#   bpf-license "GPL"
#   bpf-map calls hash u32 int 4096        # a table: name, kind, key, value, entries
#
#   #on_call [* | ctx:ptr] -> [* | n:int]
#   word on_call
#       drop
#       bpf_pid let pid in 1 &pid calls bpf_add_at end
#       0
#   end bpf-program "tracepoint/raw_syscalls/sys_enter"
#
#   #show [*, key:ptr | value:ptr] -> [*]
#   word show let key value in key u32@ value @ "%d made %d calls" sprintf 2dup puts str_free end end
#
#   word main
#       on_call_bpf bpf_attach if bpf_error eputs 1 ret end
#       1 sleep_seconds
#       calls q( show ) bpf_each
#       bpf_close
#       0
#   end
#
# The program runs in the kernel, at the place its section names, each time that
# is reached, for every process.  It leaves what it finds in maps, which the rest
# of the program reads.  Root (CAP_BPF and CAP_PERFMON) and a kernel of 5.12 or
# later are needed; `/`, `%` need 6.6, u/ and u% do not.
#
# Sections.  What ctx is:
#   "tracepoint/GROUP/NAME"  the event's record: /sys/kernel/tracing/events/
#                            GROUP/NAME/format says what is where (a cstruct)
#   "raw_tracepoint/NAME"    its arguments, 8 bytes each
#   "kprobe/FUNCTION"        a function of the kernel is called: bpf_arg1 to 5
#   "kretprobe/FUNCTION"     one returns: bpf_result
#   "cgroup/ingress", "cgroup/egress"   a packet (struct __sk_buff); the program
#                            leaves 1 to let it pass.  bpf_attach_cgroup
#
# What a program can use: numbers, locals (let), if, for, while and begin,
# structs, the words of core.sl for the stack, arithmetic, comparisons and
# memory, words of your own made of these, `N alloc` (N known at compile time; the
# bytes are 0, and `free` does nothing), atomic_add, atomic_xchg, and the words
# below.  Not: texts, floats, globals, lists, match, recursion, system calls,
# words in assembly.  Such a word is an error at compile time, at its line.
#
# What differs from the same word in a program: a number divided by 0 is 0 (and
# `x 0 %` is x), where the processor stops a program.  Everything else is the
# same: numbers have 64 bits and a sign, u< and u/ take them without one, a shift
# is by its count's low 6 bits, u32@ fills up with 0 and i32@ with the sign.
#
# The kernel checks a program before it runs: it has to end, and to read only
# memory that is there.  So a value bpf_find gave is tested for 0 before it is
# used, and a loop has a limit the kernel can see (`100 for`, or `n 100 min for`).
# When it refuses, bpf_error tells the line in the source and what it means;
# bpf_log is all it said.
#
# The same words read a map in the program and in the kernel (bpf_find, bpf_put,
# bpf_delete).  In the program bpf_find gives the address of a copy.
#
# When the program ends, however it ends, the kernel lets go of its BPF programs
# and maps.

import stdlib.sl
import linux.sl
import str.sl
import strbuf.sl
import fmt.sl
import fs.sl
import errno.sl
import gvars.sl
import quot.sl
import time.sl
import threads.sl
import bpf_code.sl
import short_circuit.sl
import is.sl

# What `bpf-map NAME ...` makes.
struct BpfMap
    field kind int              # the kernel's number for it
    field key int               # the bytes of a key and of a value
    field value int
    field entries int
    field index int
    field name ptr              # ends with a 0
    field fd int                # -1: the kernel has none yet
    field room ptr              # for a key and a value that are read
    field ring ptr              # a ring's positions, and its data behind them
    field next ptr              # the map opened before
    field __spare int
end

# What `bpf-program "SECTION"` makes of a word NAME: NAME_bpf.
struct BpfProg
    field name ptr
    field name_len int
    field code ptr
    field count int             # instructions of 8 bytes
    field section ptr
    field section_len int
    field license ptr
    field maps ptr              # an instruction and the map it names, 16 bytes each
    field maps_len int
    field places ptr            # "FILE\tLINE\tWORD" each
    field pos ptr               # for each instruction its place, 4 bytes
    field fd int                # -1: not loaded
    field link int              # what ties it to its event, or -1
end

# How often bpf_at and bpf_add_at found no room, by the map's index.
bpf-map bpf_lost_counts percpu-array int 64

global __bpf_maps               # the maps that are open
global __bpf_progs              # the programs: a cell each, the next one's before it
global __bpf_said               # bpf_error's text, and its length
global __bpf_said_len
global __bpf_logged             # bpf_log's
global __bpf_logged_len

# ---- Words of a BPF program ------------------------------------------------------
# In the program itself they do the same with a system call.

#__bpf_sys [*, cmd:int, attr:ptr | size:int] -> [* | res:int]
word __bpf_sys syscall.bpf end

#_bpf_pairs [* | m:BpfMap] -> [* | n:int]
# How many values a map has for each key: one for each processor, or 1.
word _bpf_pairs
    BpfMap.kind@ is? [5 | 6] if bpf_cpus else 1 end
end

#_bpf_room [* | m:BpfMap] -> [* | at:ptr]
# Room for a value and, after it, two keys.
word _bpf_room
    let m in
        m BpfMap.room@ 0 == if
            m m BpfMap.value@ 7 + -8 band m _bpf_pairs * m BpfMap.key@ 2 * + 16 + alloc BpfMap.room!
        end
        m BpfMap.room@
    end
end

#_bpf_item [*, cmd:int, m:BpfMap, key:ptr, value:ptr | flags:int] -> [* | res:int]
# A system call on one entry of a map.
word _bpf_item
    let cmd m key value flags in
        32 alloc let attr in
            attr 32 memzero
            attr m BpfMap.fd@ !
            attr 8 + key !
            attr 16 + value !
            attr 24 + flags !
            cmd attr 32 __bpf_sys
            attr 32 free
        end
    end
end

#bpf_find [*, key:ptr | m:BpfMap] -> [* | value:ptr]
# The address of the key's value, 0 when it has none.  In the program it is a
# copy, good until the map is read again; of a percpu- map it is one value for each
# of the bpf_cpus processors, each at a multiple of 8.
word bpf_find
    let key m in
        1 m key m _bpf_room 0 _bpf_item 0 == if m _bpf_room else 0 end
    end
end

#bpf_update [*, key:ptr, value:ptr, m:BpfMap | flags:int] -> [* | res:int]
# bpf_put with the kernel's flags: 1 only a new key, 2 only one that is there.
word bpf_update
    let key value m flags in 2 m key value flags _bpf_item end
end

#bpf_put [*, key:ptr, value:ptr | m:BpfMap] -> [* | res:int]
# Copies the key and its value to the map: 0, or a negative errno (E2BIG: full).
word bpf_put 0 bpf_update end

#bpf_delete [*, key:ptr | m:BpfMap] -> [* | res:int]
# Takes the key out: 0, or a negative errno (ENOENT: it was not there).
word bpf_delete
    let key m in 3 m key 0 0 _bpf_item end
end

#__bpf_only [*] -> [*]
word __bpf_only "bpf.sl: bpf_at and bpf_add_at are for BPF programs only" eputs 134 exit end

#bpf_at [*, key:ptr | m:BpfMap] -> [* | value:ptr]
# In a BPF program: the key's value, made of zeros when it has none.  0 when the
# map is full; bpf_lost has how often that was.  Two processors may do it at once
# with the same new key.  The map's name stands right before it.
word bpf_at __bpf_only drop end

#bpf_add_at [*, n:int, key:ptr | m:BpfMap] -> [*]
# In a BPF program: adds n to the key's value (its first 8 bytes), which begins
# at 0.  Nothing is lost when several processors do it at once.
inline word bpf_add_at bpf_at dup if swap atomic_add drop else 2drop end end

#bpf_ns [*] -> [* | nanoseconds:int]
# Since the machine began (not counting sleep).
word bpf_ns monotonic_ns end

#bpf_cpu [*] -> [* | n:int]
# The processor this runs on.
word bpf_cpu
    8 alloc let at in
        at 0 !
        at 0 0 syscall.getcpu drop
        at u32@
        at 8 free
    end
end

#bpf_pid_tgid [*] -> [* | n]
# The process's number in the high 32 bits, the thread's in the low ones.
word bpf_pid_tgid syscall.getpid 32 shl syscall.gettid bor end

#bpf_pid [*] -> [* | pid:Pid]
# The process this runs for.
word bpf_pid bpf_pid_tgid 32 shr as Pid end

#bpf_uid_gid [*] -> [* | n]
# Its group in the high 32 bits, its user in the low ones.
word bpf_uid_gid syscall.getgid 32 shl syscall.getuid bor end

#bpf_comm [*, addr:ptr | len:int] -> [* | res:int]
# Writes the thread's name (16 bytes at most, with a 0) to addr.
word bpf_comm
    let at n in
        16 alloc let name in
            name 16 memzero
            16 name 0 0 0 syscall.prctl drop
            at name n 16 min memcpy 2drop
            name 16 free
        end
        0
    end
end

#bpf_read_kernel [*, to:ptr, len:int | from:ptr] -> [* | res:int]
# Copies from memory of the kernel that a pointer names: 0, or a negative errno.
word bpf_read_kernel let to n from in to from n memcpy 2drop 0 end end

#bpf_read_user [*, to:ptr, len:int | from:ptr] -> [* | res:int]
# The same from the process's own memory.
word bpf_read_user bpf_read_kernel end

#bpf_output [*, data:ptr, len:int, ring:BpfMap | flags:int] -> [* | res:int]
word bpf_output __bpf_only 2drop drop end

#bpf_send [*, data:ptr, len:int | ring:BpfMap] -> [* | res:int]
# In a BPF program: copies the bytes to the ring, for bpf_receive.  A negative
# errno when the ring is full.
word bpf_send 0 bpf_output end

# The arguments of the function a kprobe is at, and what the one of a kretprobe
# returned (struct pt_regs of x86-64).

#bpf_arg1 [* | ctx:ptr] -> [* | x]
inline word bpf_arg1 112 + @ end
#bpf_arg2 [* | ctx:ptr] -> [* | x]
inline word bpf_arg2 104 + @ end
#bpf_arg3 [* | ctx:ptr] -> [* | x]
inline word bpf_arg3 96 + @ end
#bpf_arg4 [* | ctx:ptr] -> [* | x]
inline word bpf_arg4 88 + @ end
#bpf_arg5 [* | ctx:ptr] -> [* | x]
inline word bpf_arg5 72 + @ end
#bpf_result [* | ctx:ptr] -> [* | x]
inline word bpf_result 80 + @ end

# ---- What went wrong --------------------------------------------------------------

#bpf_error [*] -> [* | s:str]
# Why the last bpf_attach or bpf_open failed, in a few lines.
word bpf_error __bpf_said@ dup if __bpf_said_len@ else drop "" end end

#bpf_log [*] -> [* | s:str]
# All that the kernel said of the last program it refused.
word bpf_log __bpf_logged@ dup if __bpf_logged_len@ else drop "" end end

#__bpf_say [* | s:str] -> [*]
# Keeps the text, made by sprintf, for bpf_error.
word __bpf_say
    let s:str in
        __bpf_said@ if __bpf_said@ __bpf_said_len@ str_free end
        s.ptr __bpf_said! s.len __bpf_said_len!
    end
end

#_bpf_why [* | err:int] -> [* | s:str]
# What an errno means here.
word _bpf_why
    abs let e in
        e is? [EPERM | EACCES] if "that needs root (CAP_BPF and CAP_PERFMON), and a container may refuse it even so"
        elif e ENOSYS == if "this kernel has no BPF"
        elif e ENOENT == if "there is no such event or function in this kernel"
        elif e EINVAL == if "this kernel does not know it, or it is not allowed here"
        elif e E2BIG == if "it is too large"
        elif e ENOMEM == if "there is no memory for it"
        else e errno_name end
    end
end

# ---- What the verifier says, in plain words --------------------------------------------

#__bpf_meaning [* | m:str] -> [* | s:str]
word __bpf_meaning
    let m:str in
        m "_or_null'" contains? if "what bpf_find or bpf_at gave is used before it is known not to be 0: `dup if ... else drop end`" ret end
        m "invalid access to map value" contains? if "the address is outside of the map's value: an index or a length has no limit the kernel can see (`n 15 band`, `n 16 min`), or the value is smaller than what is read" ret end
        m "back-edge" contains? m "infinite loop" contains? or if "the kernel cannot see that the loop ends: give it a limit that is a number (`100 for ... break ... end`)" ret end
        m "too large" contains? m "too complex" contains? or if "there are too many ways through the program to look at: give its loops a smaller limit" ret end
        m "invalid read from stack" contains? m "invalid indirect read from stack" contains? or if "bytes of the program's own stack are read that nothing was written to" ret end
        m "invalid bpf_context access" contains? if "ctx has no field there, or it is read with the wrong size" ret end
        m "invalid mem access 'scalar'" contains? m "invalid mem access 'inv'" contains? or if "that is a number, not an address the kernel knows: memory of the kernel is read with bpf_read_kernel" ret end
        m "leaks addr" contains? if "an address of the kernel would be put where any program can read it" ret end
        m "unbounded" contains? m "min value is negative" contains? or if "the number has no limit the kernel can see: `255 band` or `100 umin` gives it one" ret end
        m "misaligned" contains? if "a field that is not at a multiple of its size: use a cstruct" ret end
        m "unknown func" contains? m "cannot use helper" contains? or m "program of this type" contains? or if "this kernel, or a program at this place, does not have that helper" ret end
        m "unknown opcode" contains? m "invalid BPF_ALU" contains? or m "reserved field" contains? or if "this kernel is older than the instruction (`/` and `%` need 6.6: u/ and u% do not)" ret end
        m "At program exit" contains? if "what the program leaves is not a number this place allows (a cgroup's program leaves 0 or 1)" ret end
        ""
    end
end

#__bpf_place [*, p:BpfProg | insn:int] -> [* | s:str]
# "FILE\tLINE\tWORD" of the instruction.
word __bpf_place
    let p i in
        i 0 < i p BpfProg.count@ >= or if "" ret end
        p BpfProg.places@ p BpfProg.pos@ i 4 * + u32@ cells + @ dup strlen
    end
end

#__digits [* | s:str] -> [* | n:int]
# How many digits it begins with.
word __digits
    let s:str in
        s.len for i in s.ptr i + u8@ dup '0' < swap '9' > or if i ret end end
        s.len
    end
end

#__number [* | s:str] -> [* | n:int]
# The number it begins with, -1 when it begins with none.
word __number
    let s:str in
        s __digits dup 0 == if drop -1 ret end
        s.ptr swap parse_int drop
    end
end

#__bpf_noise? [* | line:str] -> [* | flag:flag]
# Whether a line of the verifier's log is about its work, not about an error: what
# it knows of the registers ("R1=ctx() R10=fp0"), where it goes on, its counts.
word __bpf_noise?
    let s:str in
        s.len 0 == s __digits 0 > or if 1 ret end
        s "processed " starts_with? s "from " starts_with? or s "mark_precise" starts_with? or if 1 ret end
        s ";" starts_with? s "verification time" starts_with? or s "stack depth" starts_with? or if 1 ret end
        s.ptr s.len ' ' index_of_byte let n in
            s.ptr n 0 < if s.len else n end "=" contains?
        end
    end
end

#__bpf_verdict [* | log:str] -> [*, insn:int, code:str | msg:str]
# The last instruction the log shows ("N: (xx) ..."; -1: none), and the first line
# after it that says what is wrong.
word __bpf_verdict
    let log:str in
        -1 "" "" 0 let insn code:str msg:str at in
            while at log.len < do
                log.ptr at + log.len at - 10 index_of_byte dup 0 < if drop log.len at - end let n in
                    log.ptr at + n trim let line:str in
                        line __digits let d in
                            d 0 > and-if line.ptr d + line.len d - ": (" starts_with? end if
                                line __number insn!
                                line.ptr d + 2 + line.len d - 2 - code!
                                "" msg!
                            elif msg.len 0 == line __bpf_noise? not and if line msg! end
                        end
                    end
                    n 1 + at+!
                end
            end
            # ("back-edge from insn 9 to 4": said before it looks at any)
            insn 0 < if
                msg "insn " index_of dup 0 >= if
                    5 + let k in msg.ptr k + msg.len k - __number insn! end
                else drop end
            end
            insn code msg
        end
    end
end

#_bpf_refused [*, p:BpfProg, err:int | log:str] -> [*]
# Makes bpf_error's text of the verifier's log.
word _bpf_refused
    __bpf_verdict let p err insn code:str msg:str in
        msg.len 0 == if err _bpf_why msg! end
        96 strbuf_new let sb in
            sb p BpfProg.name@ p BpfProg.name_len@ msg "the kernel refuses the BPF program '%s': %s" strbuf_printf drop
            p insn __bpf_place let place:str in
                place.len if
                    # FILE \t LINE \t WORD
                    place.ptr place.len 9 index_of_byte place.ptr place.len 9 last_index_of_byte let a b in
                        sb place.ptr a place.ptr a + 1 + b a - 1 - place.ptr b + 1 + place.len b - 1 - "\n  --> %s:%s (in %s)" strbuf_printf drop
                    end
                end
            end
            msg __bpf_meaning let m:str in m.len if sb m "\n  = %s" strbuf_printf drop end end
            code.len if sb insn code "\n  = the instruction: %d: %s" strbuf_printf drop end
            sb strbuf_detach __bpf_say
        end
    end
end

# ---- Maps -----------------------------------------------------------------------------------

#bpf_cpus [*] -> [* | n:int]
# How many processors the kernel keeps values for in a percpu- map.
word bpf_cpus
    64 alloc let buf in
        # "0-7", "0"
        "/sys/devices/system/cpu/possible" buf 63 file_read_into let n in
            n 0 <= if 1 else
                buf n trim let s:str in
                    s.ptr s.len '-' last_index_of_byte s.ptr s.len ',' last_index_of_byte max let k in
                        s.ptr k 1 + + s.len k - 1 - __number 1 +
                    end
                end
            end
        end
        buf 64 free
    end
end

#bpf_open [* | m:BpfMap] -> [* | res:int]
# Makes the map in the kernel, when it is not there yet: 0, or a negative errno
# (bpf_error says more).  bpf_attach does it for the maps its program names.
word bpf_open
    let m in
        m BpfMap.fd@ 0 >= if 0 ret end
        72 alloc let attr in
            attr 72 memzero
            attr m BpfMap.kind@ u32!
            attr 4 + m BpfMap.key@ u32!
            attr 8 + m BpfMap.value@ u32!
            attr 12 + m BpfMap.entries@ u32!
            attr 28 + m BpfMap.name@ dup strlen 15 min memcpy 2drop
            0 attr 72 __bpf_sys
            attr 72 free
        end
        let fd in
            fd 0 < if
                m BpfMap.name@ dup strlen fd _bpf_why "the kernel refuses the map '%s': %s" sprintf __bpf_say
                fd ret
            end
            m fd BpfMap.fd!
            m __bpf_maps@ BpfMap.next!
            m __bpf_maps!
        end
        0
    end
end
must-use

#bpf_lost [* | m:BpfMap] -> [* | n:int]
# How often bpf_at and bpf_add_at found no room in the map.
word bpf_lost
    bpf_lost_counts BpfMap.fd@ 0 < if drop 0 ret end
    BpfMap.index@ let i in &i bpf_lost_counts bpf_sum end
end

#bpf_sum [*, key:ptr | m:BpfMap] -> [* | n:int]
# The sum of the key's values in a percpu- map (the first 8 bytes of each).
word bpf_sum
    let key m in
        key m bpf_find 0 let at n in
            at if m _bpf_pairs for i in at m BpfMap.value@ 7 + -8 band i * + @ n+! end end
            n
        end
    end
end

#bpf_each [*, m:BpfMap | body:Quot] -> [*]
# Calls body [*, key:ptr | value:ptr] -> [*] for each entry; it may delete that
# entry.  One that comes or goes meanwhile may be missed.
word bpf_each
    let m body in
        m _bpf_room m BpfMap.value@ 7 + -8 band m _bpf_pairs * + let key in
            key m BpfMap.key@ 7 + -8 band + let next in
                4 m 0 next 0 _bpf_item 0 == m BpfMap.entries@ 2 * let more left in
                    while more left 0 > and do
                        key next m BpfMap.key@ memcpy 2drop
                        # (looked for before the body can delete this one)
                        4 m key next 0 _bpf_item 0 == more!
                        key m bpf_find dup if key swap body qcall else drop end
                        -1 left+!
                    end
                end
            end
        end
    end
end

# ---- Rings ------------------------------------------------------------------------------------

#__bpf_ring [* | m:BpfMap] -> [* | at:ptr]
# Maps the ring's memory: a page with how far it was read, one with how far it was
# written, then the data, twice.  0 when that fails.
word __bpf_ring
    let m in
        m BpfMap.ring@ dup if ret end drop
        0 4096 3 1 m BpfMap.fd@ 0 mmap let own in
            own 0 < own -4096 > and if 0 ret end
            0 4096 m BpfMap.entries@ 2 * + 1 1 m BpfMap.fd@ 4096 mmap let kernels in
                kernels 0 < kernels -4096 > and if own 4096 munmap drop 0 ret end
                24 alloc let r in
                    r own ! r 8 + kernels ! r 16 + 0 !
                    m r BpfMap.ring!
                    r
                end
            end
        end
    end
end

#bpf_receive [*, ring:BpfMap | body:Quot] -> [* | n:int]
# Calls body [*, data:ptr | len:int] -> [*] for each record bpf_send wrote since
# the last time, the oldest first: how many there were.  The bytes are good until
# body returns.  A ring's descriptor (ring BpfMap.fd@) can be waited for with
# poll.sl.
word bpf_receive
    let m body in
        m __bpf_ring let r in
            r 0 == if 0 ret end
            r @ r 8 + @ m BpfMap.entries@ 0 let own kernels size n in
                own @ let at in
                    while at kernels atomic_load < do
                        kernels 4096 + at size 1 - band + let head in
                            head u32@ let len in
                                # (being written)
                                len 0x80000000 band if break end
                                len 0x40000000 band 0 == if
                                    head 8 + len body qcall
                                    1 n+!
                                end
                                len 0x3fffffff band 15 + -8 band at+!
                                own at atomic_store
                            end
                        end
                    end
                end
                n
            end
        end
    end
end

# ---- Programs ---------------------------------------------------------------------------------------

#_bpf_section [* | p:BpfProg] -> [* | s:str]
word _bpf_section dup BpfProg.section@ swap BpfProg.section_len@ end

#__bpf_type [* | section:str] -> [* | n:int]
# The kernel's number for the kind of program.
word __bpf_type
    let s:str in
        s "tracepoint/" starts_with? if 5 ret end
        s "raw_tracepoint/" starts_with? if 17 ret end
        s "cgroup/" starts_with? if 8 ret end
        2
    end
end

#__bpf_load [*, p:BpfProg, code:ptr, log:ptr | log_len:int] -> [* | fd:int]
word __bpf_load
    let p code log n in
        120 alloc let attr in
            attr 120 memzero
            attr p _bpf_section __bpf_type u32!
            attr 4 + p BpfProg.count@ u32!
            attr 8 + code !
            attr 16 + p BpfProg.license@ !
            n if attr 24 + 1 u32! attr 28 + n u32! attr 32 + log ! end
            attr 48 + p BpfProg.name@ p BpfProg.name_len@ 15 min memcpy 2drop
            # (a name has letters, digits, _ and . only)
            15 for i in attr 48 + i + let at in
                at u8@ if at u8@ is_alnum? at u8@ '.' == or not if at '_' u8! end end
            end end
            attr 68 + p _bpf_section "cgroup/egress" streq u32!
            5 attr 120 __bpf_sys
            attr 120 free
        end
    end
end

#bpf_load [* | p:BpfProg] -> [* | res:int]
# Makes the maps the program names and gives it to the kernel, which checks it: 0,
# or a negative errno (bpf_error says why, bpf_log all of it).
word bpf_load
    let p in
        p BpfProg.fd@ 0 >= if 0 ret end
        p BpfProg.count@ 8 * let bytes in
            bytes alloc let code in
                defer code bytes free end
                code p BpfProg.code@ bytes memcpy 2drop
                p BpfProg.maps_len@ for i in
                    p BpfProg.maps@ i 16 * + let at in
                        at 8 + @ as BpfMap let m in
                            m bpf_open dup 0 < if ret end drop
                            code at @ 8 * + 4 + m BpfMap.fd@ u32!
                        end
                    end
                end
                p code 0 0 __bpf_load let fd in
                    fd 0 < if
                        # once more, for what it has to say
                        1048576 map_alloc let log in
                            log 0 u8!
                            p code log 1048576 __bpf_load let twice in
                                twice 0 >= if twice syscall.close drop end
                            end
                            __bpf_logged@ if __bpf_logged@ __bpf_logged_len@ str_free end
                            log dup strlen str_copy __bpf_logged_len! __bpf_logged!
                            log 1048576 map_free
                        end
                        p fd bpf_log _bpf_refused
                        fd ret
                    end
                    p fd BpfProg.fd!
                    16 alloc let cell in
                        cell p ! cell 8 + __bpf_progs@ !
                        cell __bpf_progs!
                    end
                end
            end
        end
        0
    end
end
must-use

#__bpf_number_in [* | path:str] -> [* | n:int]
# The number a file of the kernel holds, or a negative errno.
word __bpf_number_in
    let path:str in
        32 alloc let buf in
            path buf 31 file_read_into let n in
                n 0 > if buf n __number dup 0 < if drop -22 end elif n 0 == if -2 else n end
            end
            buf 32 free
        end
    end
end

#__bpf_perf [*, p:BpfProg, type:int, config:int | name:ptr] -> [* | fd:int]
# An event of the kernel's with the program at it.
word __bpf_perf
    let p type config name in
        72 alloc let attr in
            attr 72 memzero
            attr type u32!
            attr 4 + 72 u32!
            attr 8 + config !
            attr 56 + name !
            # (one processor is named, and the program runs on all)
            attr -1 0 -1 8 syscall.perf_event_open
            attr 72 free
        end
        let fd in
            fd 0 < if fd ret end
            fd 0x40042408 p BpfProg.fd@ syscall.ioctl            # PERF_EVENT_IOC_SET_BPF
            dup 0 >= if drop fd 0x2400 0 syscall.ioctl end        # PERF_EVENT_IOC_ENABLE
            let res in
                res 0 < if fd syscall.close drop res else fd end
            end
        end
    end
end

#__bpf_at_event [*, p:BpfProg | name:str] -> [* | fd:int]
# A tracepoint's, by its number in tracefs.
word __bpf_at_event
    let p name:str in
        -2 let res in
            2 for i in
                res 0 >= if break end
                i 0 == if "/sys/kernel/tracing" else "/sys/kernel/debug/tracing" end
                name "%s/events/%s/id" sprintf let path:str in
                    path __bpf_number_in res!
                    path str_free
                end
            end
            res 0 < if res ret end
            p 2 res 0 __bpf_perf
        end
    end
end

#__bpf_at_probe [*, p:BpfProg, name:str | returns:flag] -> [* | fd:int]
word __bpf_at_probe
    let p name:str returns in
        "/sys/bus/event_source/devices/kprobe/type" __bpf_number_in let type in
            type 0 < if type ret end
            # (name ends the section, which has a 0 after it)
            p type returns name.ptr __bpf_perf
        end
    end
end

#__bpf_at_raw [*, p:BpfProg | name:str] -> [* | fd:int]
word __bpf_at_raw
    let p name:str in
        16 alloc let attr in
            attr name.ptr ! attr 8 + p BpfProg.fd@ !
            17 attr 16 __bpf_sys
            attr 16 free
        end
    end
end

#__bpf_attached [*, p:BpfProg | fd:int] -> [* | res:int]
# Keeps what ties the program to its event, or says why there is none.
word __bpf_attached
    let p fd in
        fd 0 >= if p fd BpfProg.link! 0 ret end
        p BpfProg.name@ p BpfProg.name_len@ p _bpf_section
        # (the kernel looks at how large the record is only now)
        fd EACCES neg == p _bpf_section "tracepoint/" starts_with? and if
            "it reads past the end of the event's record"
        else fd _bpf_why end
        "the BPF program '%s' cannot be put at \"%s\": %s" sprintf __bpf_say
        fd
    end
end

#bpf_attach [* | p:BpfProg] -> [* | res:int]
# Loads the program (bpf_load) and puts it at the place its section names: from
# now on it runs.  0, or a negative errno, and bpf_error says why.
word bpf_attach
    let p in
        p BpfProg.link@ 0 >= if 0 ret end
        p bpf_load dup 0 < if ret end drop
        p p _bpf_section let s:str in
            s '/' index_of_byte 1 + s.ptr over + s.len rot - let name:str in
                s "tracepoint/" starts_with? if p name __bpf_at_event
                elif s "raw_tracepoint/" starts_with? if p name __bpf_at_raw
                elif s "kprobe/" starts_with? if p name 0 __bpf_at_probe
                elif s "kretprobe/" starts_with? if p name 1 __bpf_at_probe
                else -22 end
            end
        end
        __bpf_attached
    end
end
must-use

#bpf_attach_cgroup [*, p:BpfProg | path:str] -> [* | res:int]
# The same for a program at "cgroup/...": it sees the packets of the processes in
# the control group whose directory path is, and in those below it
# (/sys/fs/cgroup: all).
word bpf_attach_cgroup
    let p path:str in
        p bpf_load dup 0 < if ret end drop
        path O_RDONLY 0 open_file let dir in
            p dir 0 < if dir else
                16 alloc let attr in
                    attr p BpfProg.fd@ u32! attr 4 + dir u32!
                    attr 8 + p _bpf_section "cgroup/egress" streq u32! attr 12 + 0 u32!
                    28 attr 16 __bpf_sys
                    attr 16 free
                end
                dir syscall.close drop
            end
            __bpf_attached
        end
    end
end
must-use

#bpf_detach [* | p:BpfProg] -> [*]
# The program runs no more.
word bpf_detach
    let p in
        p BpfProg.link@ 0 >= if p BpfProg.link@ syscall.close drop p -1 BpfProg.link! end
        p BpfProg.fd@ 0 >= if p BpfProg.fd@ syscall.close drop p -1 BpfProg.fd! end
    end
end

#bpf_close [*] -> [*]
# Takes all programs and maps away.
word bpf_close
    while __bpf_progs@ do
        __bpf_progs@ let cell in
            cell @ as BpfProg bpf_detach
            cell 8 + @ __bpf_progs!
            cell 16 free
        end
    end
    while __bpf_maps@ do
        __bpf_maps@ as BpfMap let m in
            m BpfMap.ring@ dup if
                let r in
                    r @ 4096 munmap drop
                    r 8 + @ 4096 m BpfMap.entries@ 2 * + munmap drop
                    r 24 free
                end
                m 0 BpfMap.ring!
            else drop end
            m BpfMap.room@ if
                m BpfMap.room@ m BpfMap.value@ 7 + -8 band m _bpf_pairs * m BpfMap.key@ 2 * + 16 + free
                m 0 BpfMap.room!
            end
            m BpfMap.fd@ syscall.close drop
            m -1 BpfMap.fd!
            m BpfMap.next@ __bpf_maps!
        end
    end
end
