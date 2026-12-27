# l2db_waits - what the threads of a program wait for (a part of tools/l2db.sl).
#
# A thread that waits stands in a word of threads.sl or of the C library, which says
# little: here is the place in the user's own files that led there, the lock,
# condition or thread it waits for, by the name of the global that has it, and
# who holds that lock since when.  Who does is not in a mutex, so with
# `record order` it is written down at the places (rt-places): each lock asked
# for, until it is given back.  A thread that waits has not got the last one.
#
# And another thread of a recorded program looked at (thread N): only the running
# one is a thread of the kernel in the past, the others are their registers, and
# those are enough to see its stack.

import fs.sl

const R_R14 8
const HELD_CELLS 20             # a lock asked for: the thread, the lock, what it is, where (rip and the
                                # stack's first HELD_STACK cells)
const HELD_STACK 16
const WAITS_CELLS 4             # a thread that waits: its number, for what (WT_...), which, and the
                                # mutex that waiting gave back (0: none)

# Words whose names say no more than what is waited for, and all of threads.sl's
# that a frame may be of when no line is known.
const WT_PLAIN "mutex_lock __mutex_lock mutex_trylock __mutex_trylock cond_wait cond_wait_ms __cond_wait sem_wait __sem_wait thread_join thread_free __thread_wait futex_wait __futex_wait syscall.futex syscall6"
const WT_LIB "mutex_unlock cond_signal cond_broadcast sem_post sem_trywait __thread_clone thread_spawn thread_spawn_sized _thread_spawn_flags chan_put chan_get chan_try_get chan_len chan_close wg_add wg_done wg_wait once rw_read_lock rw_read_unlock rw_write_lock rw_write_unlock heap_lock heap_unlock"

# What can be asked of a thread that is only looked at.
const WT_VIEWS "where bt stack .s rstack .r regs x list l frame fr locals lo print p threads th thread t watch w unwatch uw info i break b delete d help h"

global g_wt_held                # the locks asked for (a dyn_arr of HELD_CELLS each)
global g_wt_list                # the threads that wait (WAITS_CELLS each)
global g_wt_buf
global g_wt_via                 # the last library word before the user's place (wt-user-at)
global g_wt_vian
global g_wt_look                # the number of the thread looked at with thread N (0: the one that runs),
global g_wt_regs                # and the registers and g_hide of that one
global g_wt_hide

# ---------------------------------------------------------------------------
#  Who holds which lock
# ---------------------------------------------------------------------------

#wt-took [*, lock, what | rip] -> [*]
# The thread that runs asks for the lock.
word wt-took
    let m what at in
        g_wt_held @ not if 64 da_new g_wt_held! HELD_STACK 8 * alloc g_wt_buf! end
        g_wt_buf @ HELD_STACK 8 * memzero
        310 rsp g_wt_buf @ HELD_STACK 8 * rc-mem-move drop
        g_wt_held @ g_rt_cur @ da_push m da_push what da_push at da_push
        HELD_STACK for i in g_wt_buf @ i 8 * + @ da_push end
        g_wt_held!
    end
end

#wt-gave [* | lock] -> [*]
# It gives it back (one of another thread, when it has not got it itself).
word wt-gave
    let m in
        g_wt_held @ not if ret end
        g_wt_held @ da_len HELD_CELLS / -1
        let n at in
            n for i in
                g_wt_held @ i HELD_CELLS * 1 + da_get m == if
                    g_wt_held @ i HELD_CELLS * da_get g_rt_cur @ == if i at!
                    elif at 0 < if i at! else at HELD_CELLS * g_wt_held @ swap da_get g_rt_cur @ != if i at! end end
                end
            end
            at 0 < if ret end
            g_wt_held @ da_data at HELD_CELLS * 8 * +
            let p in p p HELD_CELLS 8 * + n at - 1 - HELD_CELLS * 8 * memmove end
            g_wt_held @ g_wt_held @ da_len HELD_CELLS - !
        end
    end
end

#wt-forget [*] -> [*]
word wt-forget g_wt_held @ if g_wt_held @ da_free 0 g_wt_held! g_wt_buf @ HELD_STACK 8 * free end 0 g_wt_look! end

# ---------------------------------------------------------------------------
#  The user's place
# ---------------------------------------------------------------------------

#wt-user? [* | file] -> [* | flag]
# The file is none of L2's own (stdlib/ and libs/, beside each other).
word wt-user?
    file-name
    let a n in
        a n "/stdlib/" last_index_of a n "/libs/" last_index_of max
        let k in
            k 0 < if 1 ret end
            a k "/stdlib/core.sl" str_cat 2dup is_file? -rot str_free not
        end
    end
end

#wt-lib? [*, name | len] -> [* | flag]
# The word is of threads.sl, as far as its name says.
word wt-lib?
    let a n in
        a n "threads.sl:" starts_with? a n "_tc_" starts_with? or if 1 ret end
        WT_PLAIN a n word-index 0 >= WT_LIB a n word-index 0 >= or
    end
end

#wt-user-at [*, rip, hide:int, stack:ptr, cells | live] -> [*, address, hide:int | ok]
# The first frame in the user's own files, from the code at rip on through
# the return addresses in the cells (live: they are in the program).
word wt-user-at
    let a h p n live in
        0 g_wt_vian!
        -1
        let i in
            begin
                a g_text_lo @ >= a g_text_hi @ < and if
                    begin
                        a h frame-line
                        let f l in
                            l if f wt-user? elif g_lines @ if 0 else a h frame-name wt-lib? not end
                            if a h 1 ret end
                        end
                        a h frame-name rt-plain g_wt_vian! g_wt_via!
                        a h inl-nth 0 < if break end
                        h 1 + h!
                    again
                end
                0 h!
                begin
                    i 1 + i!
                    i n >= if 0 0 0 ret end
                    p i 8 * + live if as int peek else @ end
                    let v in v g_text_lo @ > v g_text_hi @ <= and if v 1 - a! break end end
                again
            again
        end
    end
end

#wt-user-now [*] -> [*, address, hide | ok]
# ... of the thread whose registers g_regs has.
word wt-user-now rip g_hide @ rsp as ptr 512 g_base_rsp @ rsp - 8 / 0 max min 1 wt-user-at end

#wt-place-put [*, address | hide] -> [*]
# "at FILE:LINE (WORD)", or "in WORD".
word wt-place-put 2dup frame-line nip if "at " else "in " end put wt-line-put end

#wt-line-put [*, address | hide] -> [*]
# "FILE:LINE (WORD)", or "WORD".
word wt-line-put
    let a h in
        a h frame-line
        let f l in l if f file-shown put ":" put l say-int " (" put a h frame-name put ")" put else a h frame-name put end end
    end
end

#wt-from [*] -> [*]
# After the place of the thread whose registers g_regs has: the user's that led
# there, when it is another one.
word wt-from
    wt-user-now
    let a h ok in ok a rip != h g_hide @ != or and if ", called " put a h wt-place-put end end
end

# ---------------------------------------------------------------------------
#  A lock's name
# ---------------------------------------------------------------------------

#wt-sym-put [* | i] -> [*]
# The name of a variable as written.
word wt-sym-put
    g_elf @ swap elf_sym_name
    let a n in
        a n "_global" ends_with? not if a n put ret end
        "w_" a n 7 - str_cat
        let wa wn in wa wn elf_word_name 2dup put str_free wa wn str_free end
    end
end

#wt-name-put [* | address] -> [*]
# The variable that is there or holds the address, else the address, and what is
# known of it: "0x7f0010 (forks@ + 16)".
word wt-name-put
    let m in
        -1 4096 0
        let near by inside in
            g_elf @ elf_sym_count for i in
                g_elf @ i elf_sym_value
                let v in
                    v 0 == if continue end
                    g_elf @ i elf_sym_code? if continue end
                    v m == if i wt-sym-put ret end
                    g_elf @ i elf_sym_size
                    let size in
                        size 0 > if m v > m v size + < and if i near! m v - by! 1 inside! break end end
                        size 8 == size 0 == g_elf @ i elf_sym_name "_global" ends_with? and or if
                            v peek
                            let x in
                                x m == if i wt-sym-put ret end
                                x 0 != m x > and m x - by < and if i near! m x - by! end
                            end
                        end
                    end
                end
            end
            inside if near wt-sym-put " + " put by say-int ret end
            "at " put m say-hex
            near 0 >= if " (" put near wt-sym-put "@ + " put by say-int ")" put end
        end
    end
end

# ---------------------------------------------------------------------------
#  What each thread waits for
# ---------------------------------------------------------------------------

#wt-find [* | rt] -> [*]
# One more in g_wt_list: the thread, whose registers g_regs has.
word wt-find
    let t:Rt in
        R_RDI reg WT_FUTEX 0
        let m what free in
            rip g_text_lo @ >= rip g_text_hi @ < and if rip word-at rt-plain else "" end
            let a n in
                a n "__mutex_lock" streq if WT_MUTEX what!
                elif a n "__sem_wait" streq if WT_SEM what!
                elif a n "__cond_wait" streq if
                    # (rbx: the mutex, r14: the condition)
                    m R_RBX reg == if WT_MUTEX what! else R_R14 reg m! WT_COND what! R_RBX reg free! end
                elif t.did@ m t.arg@ >= and m t.arg@ 56 + < and if
                    t.did@ what! t.arg@ m! what WT_COND == if t.arg2@ free! end
                elif t.did@ WT_COND == m t.arg2@ >= and m t.arg2@ 40 + < and if WT_MUTEX what! t.arg2@ m! end
            end
            rt-set drop
            let s in
                s da_len for i in s i da_get let u:Rt in u.ctid@ m == if WT_END what! u.num@ m! end end end
            end
            # (a read-write lock is made of a mutex and a condition)
            wt-user-now 2drop drop
            g_wt_vian @ if g_wt_via @ g_wt_vian @ "rw_read_lock" streq g_wt_via @ g_wt_vian @ "rw_write_lock" streq or else 0 end if
                what WT_COND == if m 24 - m! WT_RW what!
                elif what WT_MUTEX == if m 16 - m! WT_RW what! end
            end
            g_wt_list @ t.num@ da_push what da_push m da_push free da_push g_wt_list!
        end
    end
end

#wt-of [* | num] -> [* | i]
# Where the thread is in g_wt_list (-1: it does not wait).
word wt-of
    let n in
        g_wt_list @ da_len WAITS_CELLS / for i in g_wt_list @ i WAITS_CELLS * da_get n == if i WAITS_CELLS * ret end end
        -1
    end
end

#wt-has? [* | i] -> [* | flag]
# The i-th lock asked for is held: not the one its thread waits for, nor
# given back while it waits for a condition.
word wt-has?
    let i in
        g_wt_held @ i HELD_CELLS * da_get g_wt_held @ i HELD_CELLS * 1 + da_get
        let num m in
            num wt-of
            let w in
                w 0 < if 1 ret end
                g_wt_list @ w 3 + da_get m == if 0 ret end
                g_wt_list @ w 2 + da_get m != if 1 ret end
            end
            # (the last time it asked is what it waits in)
            g_wt_held @ da_len HELD_CELLS / i - 1 - for k in
                g_wt_held @ i 1 + k + HELD_CELLS * da_get num == g_wt_held @ i 1 + k + HELD_CELLS * 1 + da_get m == and if 1 ret end
            end
            0
        end
    end
end

#wt-holders [*, num | lock] -> [* | n]
# ", which thread 3 holds since d.sl:10 (two)", or ", which thread 3 holds, taken in
# two": how many do.
word wt-holders
    let num m in
        0
        g_wt_held @ not if ret end
        g_wt_held @ da_len HELD_CELLS / for i in
            i HELD_CELLS *
            let e in
                g_wt_held @ e 1 + da_get m == if i wt-has? else 0 end if
                    dup 0 == if ", which " else " and " end put
                    1 +
                    g_wt_held @ e da_get
                    let who in
                        rt-set drop who rts-find
                        let there in
                            who num == if "it holds itself" else "thread " put who say-int there if " holds" else " (it has ended) holds" end end put
                        end
                    end
                    g_wt_held @ e 3 + da_get 0 g_wt_held @ da_data e 4 + 8 * + HELD_STACK 0 wt-user-at
                    let a h ok in ok if a h frame-line nip if " since " else ", taken in " end put a h wt-line-put end end
                end
            end
        end
    end
end

#wt-say [*, i | asked] -> [* | asked]
# The line of the i-th of g_wt_list, whose registers g_regs has (asked: more
# if the holder of a lock is not known).
word wt-say
    let i asked in
        "  thread " put g_wt_list @ i da_get say-int " waits" put
        wt-user-now let a h ok in ok if " " put a h wt-place-put else 0 g_wt_vian! end end
        g_wt_list @ i 1 + da_get g_wt_list @ i 2 + da_get
        let what m in
            g_wt_vian @ if WT_PLAIN g_wt_via @ g_wt_vian @ word-index 0 < what WT_RW != and if " in " put g_wt_via @ g_wt_vian @ put end end
            what WT_END == if " for the end of thread " put m say-int "" say asked ret end
            what
            match
                [WT_MUTEX] => " for the mutex "
                [WT_RW] => " for the read-write lock "
                [WT_COND] => " for the condition "
                [WT_SEM] => " for the semaphore "
                [_] => " for the futex "
            end put
            m wt-name-put
            what WT_MUTEX == what WT_RW == or if g_wt_list @ i da_get m wt-holders 0 == if
                g_rt_order @ if ", taken before the first thread started, or by code that is not known" put else 1 asked! end
            end end
            "" say
        end
        asked
    end
end

#wt-each [* | word] -> [*]
# The word called with each thread (an Rt), its registers in g_regs and its
# stacks' tops known.
word wt-each
    rt-set g_hide @ 216 alloc
    let w s n hide save in
        save g_regs @ 216 memcpy 2drop
        s da_len for i in
            s i da_get
            let t:Rt in
                t.num@ n != if g_regs @ t.regs@ 216 memcpy 2drop 0 g_hide! end
                t rt-tops
                t w call
                g_regs @ save 216 memcpy 2drop hide g_hide!
            end
        end
        save 216 free
        0 g_rt_viewed! rt-view hide g_hide!
    end
end

#wt-say-one [* | rt] -> [*]
word wt-say-one Rt.num@ wt-of 0 wt-say if 1 g_wt_asked! end end

global g_wt_asked               # a lock's holder was not known

global g_wt_sum                 # wt-sum's (a strbuf; 0: no deadlock was told)

#wt-sum [*] -> [*]
# The same in short: "thread 2 waits for a lock that thread 3 holds, thread 3 for one
# that thread 2 holds", or what they wait for when it is no lock.
word wt-sum
    g_wt_sum @ if g_wt_sum @ strbuf_free end
    64 strbuf_new 0
    let sb some in
        2 for round in
            g_wt_list @ da_len WAITS_CELLS / for k in
                g_wt_list @ k WAITS_CELLS * da_get g_wt_list @ k WAITS_CELLS * 1 + da_get g_wt_list @ k WAITS_CELLS * 2 + da_get
                let num what m in
                    what WT_MUTEX == what WT_RW == or if m wt-holder else 0 end
                    let h in
                        # (locks first; the others only when there is none)
                        round if some not what WT_END != and else h 0 != end if
                            sb some if ", " else "" end strbuf_append "thread " strbuf_append num strbuf_append_int sb!
                            sb some not if " waits" strbuf_append end " for " strbuf_append
                            h if some if "one" else "a lock" end strbuf_append " that " strbuf_append
                                h num == if "it holds itself" strbuf_append else
                                    "thread " strbuf_append h strbuf_append_int
                                    rt-set drop h rts-find not if ", which has ended," strbuf_append end " holds" strbuf_append
                                end
                            else
                                what match
                                    [WT_MUTEX] => "a lock" [WT_RW] => "a lock" [WT_COND] => "a condition" [WT_SEM] => "a semaphore"
                                    [_] => "a futex"
                                end strbuf_append
                            end sb!
                            1 some!
                        end
                    end
                end
            end
            some if break end
        end
        sb g_wt_sum!
    end
end

#wt-holder [* | lock] -> [* | num]
# A thread that holds it (0: it is not known).
word wt-holder
    let m in
        g_wt_held @ not if 0 ret end
        g_wt_held @ da_len HELD_CELLS / for i in
            g_wt_held @ i HELD_CELLS * 1 + da_get m == if i wt-has? else 0 end if g_wt_held @ i HELD_CELLS * da_get ret end
        end
        0
    end
end

#wt-tell [*] -> [*]
# All threads wait: a line for each, with what for.
word wt-tell
    64 da_new g_wt_list! 0 g_wt_asked!
    &wt-find wt-each &wt-say-one wt-each wt-sum
    g_wt_list @ da_free 0 g_wt_list!
    g_wt_asked @ if "  (with record order SEED it is known who holds a lock)" say end
end

# ---------------------------------------------------------------------------
#  thread N
# ---------------------------------------------------------------------------

#wt-look [* | num] -> [*]
# The thread is the one looked at, until the program is to go on.
word wt-look
    let num in
        wt-look-off
        rt-set
        let s n in
            s not if num 1 == if 0 g_hide! rip show-place else "no thread " put num say-int " (threads lists them)" say end ret end
            s num rts-find
            let t:Rt in
                t not if "no thread " put num say-int " (threads lists them)" say ret end
                num n == if rip show-place ret end
                t wt-look-at
                "thread " put num say-int ", where it stands (thread " put n say-int " is the one that goes on):" say
            end
        end
        thr-id g_said! 1 g_rc_marked!
        rip show-place
        0 g_rc_marked!
    end
end

#wt-look-at [* | rt] -> [*]
word wt-look-at
    let t:Rt in
        g_wt_regs @ not if 216 alloc g_wt_regs! end
        g_wt_regs @ g_regs @ 216 memcpy 2drop g_hide @ g_wt_hide! t.num@ g_wt_look!
        g_regs @ t.regs@ 216 memcpy 2drop
        t rt-tops 0 g_hide! frames-old
    end
end

#wt-look-off [*] -> [*]
# The thread that runs is looked at again.
word wt-look-off
    g_wt_look @ not if ret end
    g_regs @ g_wt_regs @ 216 memcpy 2drop 0 g_wt_look!
    frames-old 0 g_rt_viewed! rt-view g_wt_hide @ g_hide!
end
