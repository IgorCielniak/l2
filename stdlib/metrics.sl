# metrics - counters, gauges and histograms of what a program does
#
#   import metrics.sl
#
#   global requests   global took
#   word main
#       "http_requests_total" "Requests answered." counter_new requests!
#       "http_request_seconds" "Time to answer one." METRIC_NS histogram_new took!
#       ...
#       requests @ counter_inc
#       took @ q( answer ) timed                    # how long answer took
#       took @ 99.0 histogram_percentile            # -> ns: 99 % took no longer
#       sb metrics_text                             # all, as Prometheus reads it
#
# A counter only goes up; a gauge is a number that goes up and down; a
# histogram counts how often each size came (of times, of bytes).  They are
# made once, at the program's start: made again under its name, a metric is
# the one there is.
#
# Labels tell the parts of a metric apart.  `requests @ "status" "200"
# counter_with` is the counter http_requests_total{status="200"}, made when it
# is asked for the first time.  That is a search under a lock: where it
# counts often, keep what it gives.  Each different value is a metric of its
# own that stays until the program ends, so a value never comes from a client's text.
#
# Any thread counts whenever it likes: each counts in memory of its own (an
# add, no lock and no locked instruction, a nanosecond or so), and a read
# adds the threads' numbers up.  What a thread counted stays when it ends.  A read
# while others count sees each count or not yet; after a thread_join it sees
# all.  A gauge is one cell all threads share (a locked instruction).
#
# A histogram keeps sizes from 0 to 2^63: each below 32 exactly, larger
# ones in 16 steps for each power of two, so a percentile is within 3.2 % of
# the number it stands for, whatever the numbers are.  One takes 7.7 KB
# (METRIC_HISTOGRAM_BYTES) for each thread that counts in it.
#
# metrics_http.sl answers a server's /metrics; metrics_report draws them all
# for a terminal.

import stdlib.sl
import linux.sl
import strbuf.sl
import str.sl
import smap.sl
import float.sl
import quot.sl
import time.sl
import threads.sl
import chart.sl

# What a histogram's or a gauge's numbers are.  Times are given in
# nanoseconds and shown in seconds, as Prometheus wants them.
const METRIC_COUNT 0
const METRIC_NS 1
const METRIC_BYTES 2

kind Counter ptr
kind Gauge ptr
kind Histogram ptr

const __COUNTER 0
const __GAUGE 1
const __HISTOGRAM 2

struct __Metric
    field next __Metric*        # the next name, or the next with other labels
    field first __Metric*       # those with labels
    field last __Metric*
    field family __Metric*      # the one without labels
    field kind i64
    field unit i64
    field at i64                # where its cells are in each thread's block
    field value i64             # a gauge's
    field call ptr              # or what gives it
    field name ptr
    field name_len i64
    field help ptr
    field help_len i64
    field labels ptr            # `method="GET",status="200"`
    field labels_len i64
    field step flag             # more labels were put onto these
    field low i64               # the powers of two a histogram is told in
    field high i64
end

# A thread's block: where it counts.  (Pages of it nobody counted in take
# no memory.)
const __ROOM 4194304
const __CELL 49448             # where a thread's block (core.sl's tls) has the address of this
const __CELLS 64                # its cells start here
struct __Block
    field next __Block*
    field owner i64             # the thread's id
end

const __STEPS 16                # a power of two's
const __BUCKETS 960
const METRIC_HISTOGRAM_BYTES 7688

global __lock                   # a mutex: over all the names and the list of blocks
global __first                  # the metrics, in the order they were made
global __last
global __names                  # name{labels} -> its __Metric
global __blocks                 # the threads' blocks
global __used                   # how much of each is given to metrics

# ---------------------------------------------------------------------------
#  Counting
# ---------------------------------------------------------------------------

#__mine [*] -> [* | block:ptr]
# The running thread's block, or 0 when it has none yet.
inline :asm __mine [*] -> [* | block:ptr:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .here
    mov rax, [gs:8]
.here:
    mov rax, [rax + 49448]      ; (__CELL)
}
;

#__bump [*, addr:ptr | n:int] -> [*]
# Adds n to the cell, which only this thread writes: one instruction, so a
# signal's handler can count too.
inline :asm __bump [*, addr:ptr:rdi | n:int:rax] -> [*] { add [rdi], rax }
;

#__cells [*] -> [* | block:ptr]
word __cells __mine dup if ret end drop __block_new end

#__block_new [*] -> [* | block:ptr]
# A block for the running thread: one a thread that has ended left, its
# counts in it, or a new one.
word __block_new
    __lock mutex_lock
    defer __lock mutex_unlock end
    thread_self_id __blocks @ as __Block
    let me b:__Block in
        while b if b.owner@ me __ended? not else 0 end do b.next@ b! end
        b not if
            0 __ROOM PROT_READ PROT_WRITE bor MAP_PRIVATE MAP_ANONYMOUS bor 16384 bor -1 0 syscall.mmap
            dup 0 < if "error: metrics: no memory for a thread's counts" eputs 1 exit_process end
            as __Block b!
            b __ROOM "each thread counts in cells of its own, a reader may miss the last ones" thread_note_races
            __blocks @ as __Block b.next!
            b __blocks!
        end
        me b.owner!
        b tls __CELL + swap !
        b
    end
end

#__ended? [*, owner:int | me:int] -> [* | flag:flag]
# No thread of that id runs any more (or it is the one asking, which got
# the id of one that ended).
word __ended?
    let owner me in
        owner me == if 1 ret end
        syscall.getpid owner 0 syscall.tgkill -3 ==
    end
end

#counter_add [*, c:Counter | n:int] -> [*]
# n more (n is not below 0).
word counter_add swap as __Metric __Metric.at@ __cells + swap __bump end

#counter_inc [* | c:Counter] -> [*]
# One more.
word counter_inc as __Metric __Metric.at@ __cells + 1 __bump end

#gauge_set [*, g:Gauge | x:int] -> [*]
word gauge_set swap as __Metric __Metric.value.addr swap atomic_store end

#gauge_add [*, g:Gauge | n:int] -> [*]
# n more, or less when it is below 0.
word gauge_add swap as __Metric __Metric.value.addr swap atomic_add drop end

#__bucket [* | x:int] -> [* | i:int]
# The bucket a number is counted in: itself below 16, then 16 for each
# power of two.
inline :asm __bucket [* | x:int:rax] -> [* | i:int:rax] {
    cmp rax, 16
    jb .small
    bsr rcx, rax
    sub ecx, 4                  ; how often 16..31 is doubled
    shr rax, cl
    shl ecx, 4
    add rax, rcx
.small:
}
;

#histogram_observe [*, h:Histogram | x:int] -> [*]
# One more number of that size (below 0: 0).
word histogram_observe
    dup 0 < if drop 0 end
    swap as __Metric __Metric.at@ __cells +
    let x cells in
        cells x __bump
        x __bucket 8 * cells + 8 + 1 __bump
    end
end

# A timer reads the clock twice, which as a system call takes longer than
# what it often measures.  The kernel puts a clock_gettime for that into
# every program's memory (the vDSO, a small ELF file): it is looked for once.
global __clock                  # its address; 1: there is none; 0: not looked yet

#__clock_find [*] -> [* | addr:int]
word __clock_find
    # (the auxiliary vector follows the environment)
    envp while dup @ do 8 + end 8 +
    let aux in
        while aux @ if aux @ 33 != else 0 end do aux 16 + aux! end
        aux @ 0 == if 1 ret end
        aux 8 + @ 0 0 0 0
        let file dynamic slide names symbols in
            file 56 + u16@ for i in
                file file 32 + @ + i 56 * +
                let part in
                    part u32@ 2 == if file part 8 + @ + dynamic! end
                    part u32@ 1 == if file part 8 + @ + part 16 + @ - slide! end
                end
            end
            dynamic 0 == if 1 ret end
            while dynamic @ do
                dynamic @ 5 == if dynamic 8 + @ slide + names! end
                dynamic @ 6 == if dynamic 8 + @ slide + symbols! end
                dynamic 16 + dynamic!
            end
            names 0 == symbols 0 == or if 1 ret end
            # (its names come right after its symbols)
            while symbols names < do
                names symbols u32@ + dup strlen "__vdso_clock_gettime" streq symbols 8 + @ 0 != and if
                    symbols 8 + @ slide + ret
                end
                symbols 24 + symbols!
            end
            1
        end
    end
end

#__clock_call [* | addr:ptr] -> [* | ns:int]
:asm __clock_call [* | addr:ptr:rax] -> [* | ns:int:rax] {
    push rbp
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    mov rbp, rsp
    sub rsp, 32
    and rsp, -16
    mov rsi, rsp
    mov edi, 1                  ; CLOCK_MONOTONIC
    call rax
    imul rax, [rsp], 1000000000
    add rax, [rsp + 8]
    mov rsp, rbp
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbp
}
;

#metric_now [*] -> [* | ns:int]
# monotonic_ns, without the system call where the kernel offers that.
word metric_now
    __clock atomic_load let clock in
        clock 0 == if __clock_find dup clock! __clock swap atomic_store end
        clock 1 == if monotonic_ns else clock __clock_call end
    end
end

#histogram_since [*, h:Histogram | start:int] -> [*]
# The time since then (a metric_now or monotonic_ns) as one more number.
word histogram_since metric_now swap - histogram_observe end

#timed [*, h:Histogram | q:Quot] -> [*]
# Calls the quotation, which has the stack below for itself, and counts how
# long it took: `took @ q( path load_page ) timed`.  (Left by a throw it is
# not counted.)
word timed
    let h:Histogram q in
        metric_now let start in q qcall h start histogram_since end
    end
end

# ---------------------------------------------------------------------------
#  Making them
# ---------------------------------------------------------------------------

#__wrong [*, name:str, why:str] -> [*]
word __wrong
    let name:str why:str in
        "error: metrics: \"" ewrite_buf name ewrite_buf "\" " ewrite_buf why eputs 1 exit_process
    end
end

#__name? [*, text:str | colon:flag] -> [* | flag:flag]
# A letter or _, then also digits (and, in a metric's name, colons).
word __name?
    let text:str colon in
        text.len for i in
            text.ptr i + c@
            let b in
                b 32 bor 'a' >= b 32 bor 'z' <= and b '_' == or
                b '0' >= b '9' <= and i 0 > and or
                b ':' == colon and or
                not if 0 ret end
            end
        end
        text.len 0 >
    end
end

#__make [*, kind:int | unit:int] -> [* | m:__Metric]
# A record with its cells (__lock is held); 0 when the blocks are full.
word __make
    let kind unit in
        kind match [0] => 8 [1] => 0 [_] => METRIC_HISTOGRAM_BYTES end
        let bytes in
            __used @ 0 == if __CELLS __used! end
            __used @ bytes + __ROOM > if 0 ret end
            __Metric.size halloc as __Metric
            let m:__Metric in
                m __Metric.size memzero
                kind m.kind! unit m.unit!
                __used @ m.at!
                bytes __used+!
                m m.family!
                # (times from 8 us to 34 s, bytes from 64 to 16 G, else 1 to a million)
                unit match [1] => 13 35 [2] => 6 34 [_] => 0 20 end m.high! m.low!
                m
            end
        end
    end
end

#__new [*, name:str, help:str, kind:int | unit:int] -> [* | m:__Metric]
# The metric of that name, made when there is none.
word __new
    let name:str help:str kind unit in
        name 1 __name? not if name "is no name for a metric: letters, digits, _ and :" __wrong end
        __lock mutex_lock
        defer __lock mutex_unlock end
        __names @ 0 == if 32 smap_new __names! end
        __names @ name smap_get rot drop
        if
            as __Metric let m:__Metric in
                m.kind@ kind != if name "is a metric of another kind already" __wrong end
                m ret
            end
        end drop
        kind unit __make
        dup 0 == if name "is one metric too many" __wrong end
        let m:__Metric in
            name str_copy m.name_len! m.name!
            help str_copy m.help_len! m.help!
            # (published whole: others read the list without the lock)
            __last @ if __last @ as __Metric __Metric.next.addr else __first end m atomic_store
            m __last!
            __names @ name m smap_set __names!
            m
        end
    end
end

#counter_new [*, name:str | help:str] -> [* | c:Counter]
# A counter: "http_requests_total" "Requests answered.".  The name ends with
# _total by convention.
word counter_new __COUNTER METRIC_COUNT __new as Counter end

#gauge_new [*, name:str, help:str | unit:int] -> [* | g:Gauge]
# A gauge, 0 at first.
word gauge_new __GAUGE swap __new as Gauge end

#gauge_call [*, name:str, help:str, unit:int | q:Quot] -> [*]
# A gauge whose number the quotation ([*] -> [* | x:int]) gives whenever it is
# read, on the thread that reads: `"queue_length" "Jobs waiting."
# METRIC_COUNT q( jobs chan_len ) gauge_call`.
word gauge_call let q in __GAUGE swap __new let m:__Metric in q as ptr m.call! end end end

#histogram_new [*, name:str, help:str | unit:int] -> [* | h:Histogram]
# A histogram of numbers, times (METRIC_NS, the name ends with _seconds) or
# sizes (METRIC_BYTES, _bytes).
word histogram_new __HISTOGRAM swap __new as Histogram end

#histogram_range [*, h:Histogram, low:int | high:int] -> [*]
# Prometheus is told how many numbers are below each power of two from about
# low to about high: by itself for times from 8 us to 34 s, for sizes from 64
# bytes to 16 GiB, else from 1 to a million.  Before labels are given.
word histogram_range
    rot as __Metric let low high h:__Metric in
        0 while dup 1 swap 1 + shl low <= over 61 < and do 1 + end h.low!
        h.low@ while 1 over shl high < over 62 < and do 1 + end h.high!
    end
end

#__append_escaped [*, sb:ptr, text:str | quotes:flag] -> [* | sb:ptr]
# The text with \, line ends and (in a label's value) quotes escaped.
word __append_escaped
    let sb text:str quotes in
        text.len for i in
            text.ptr i + c@
            let b in
                b '\\' == if sb "\\\\" strbuf_append drop
                elif b 10 == if sb "\\n" strbuf_append drop
                elif b '"' == quotes and if sb "\\\"" strbuf_append drop
                else sb b strbuf_append_char drop end
            end
        end
        sb
    end
end

#__with [*, m:ptr, label:str, value:str] -> [* | m:__Metric]
# The metric with one label more, made when there is none.
word __with
    128 strbuf_new
    let m:__Metric label:str value:str sb in
        defer sb strbuf_free end
        label 0 __name? not if label "is no name for a label: letters, digits and _" __wrong end
        sb m.family@ __Metric.name@ m.family@ __Metric.name_len@ strbuf_append "{" strbuf_append strbuf_len
        let start in
            m.labels_len@ if sb m.labels@ m.labels_len@ strbuf_append "," strbuf_append drop end
            sb label strbuf_append "=\"" strbuf_append value 1 __append_escaped "\"" strbuf_append drop
            __lock mutex_lock
            defer __lock mutex_unlock end
            m.step.addr 1 atomic_store
            __names @ sb strbuf_str smap_get rot drop if as __Metric ret end drop
            m.kind@ m.unit@ __make
            # (no room: counted where there is)
            dup 0 == if drop m ret end
            m.family@
            let n:__Metric f:__Metric in
                f n.family! m.low@ n.low! m.high@ n.high!
                sb strbuf_str start - swap start + swap str_copy n.labels_len! n.labels!
                f.last@ if f.last@ __Metric.next.addr else f.first.addr end n atomic_store
                n f.last!
                __names @ sb strbuf_str n smap_set __names!
                n
            end
        end
    end
end

#counter_with [*, c:Counter, label:str, value:str] -> [* | c:Counter]
# The counter with that label: `requests @ "status" "200" counter_with`.  A
# second label goes onto what the first gave, always in the same order.
word counter_with __with as Counter end

#gauge_with [*, g:Gauge, label:str, value:str] -> [* | g:Gauge]
word gauge_with __with as Gauge end

#histogram_with [*, h:Histogram, label:str, value:str] -> [* | h:Histogram]
word histogram_with __with as Histogram end

#metrics_free [*] -> [*]
# Forgets every metric and frees all memory: at a program's end, when no
# other thread counts any more.  (Their Counters and so on are then none.)
word metrics_free
    __first @ as __Metric
    let m:__Metric in
        while m do
            m.first@
            let n:__Metric in while n do n n.next@ n! __metric_free end end
            m m.next@ m! __metric_free
        end
    end
    0 __first! 0 __last! 0 __used!
    __names @ if __names @ smap_free 0 __names! end
    __blocks @ as __Block
    let b:__Block in while b do b b.next@ b! __ROOM syscall.munmap drop end end
    0 __blocks!
    tls __CELL + 0 !
end

#__metric_free [* | m:__Metric] -> [*]
word __metric_free
    let m:__Metric in
        m.name@ if m.name@ hfree m.help@ hfree end
        m.labels@ if m.labels@ hfree end
        m hfree
    end
end

# ---------------------------------------------------------------------------
#  Reading
# ---------------------------------------------------------------------------

#__sum [* | at:int] -> [* | n:int]
# The threads' cells at that place, added up.
word __sum
    __lock mutex_lock
    0 __blocks @ as __Block
    let at n b:__Block in
        while b do n b at + atomic_load + n! b.next@ b! end
        __lock mutex_unlock
        n
    end
end

#counter_value [* | c:Counter] -> [* | n:int]
word counter_value as __Metric __Metric.at@ __sum end

#gauge_value [* | g:Gauge] -> [* | x:int]
word gauge_value
    as __Metric let g:__Metric in g.call@ if g.call@ qcall else g.value.addr atomic_load end end
end

#__copy [*, h:Histogram | to:ptr] -> [* | count:int]
# The buckets as they are now (__BUCKETS cells), and how many numbers.
word __copy
    0 rot as __Metric let to count h:__Metric in
        to __BUCKETS 8 * memzero
        __lock mutex_lock
        __blocks @ as __Block
        let b:__Block in
            while b do
                b h.at@ + 8 +
                let from in
                    __BUCKETS for i in
                        from i 8 * + atomic_load dup count + count! to i 8 * + swap +!
                    end
                end
                b.next@ b!
            end
        end
        __lock mutex_unlock
        count
    end
end

#__lowest [* | i:int] -> [* | x:int]
# The least number of bucket i.
word __lowest
    let i in i 32 < if i ret end i 15 band 16 + i 16 / 1 - shl end
end

#__middle [* | i:int] -> [* | x:int]
# The number a bucket stands for.
word __middle
    let i in i __lowest i 32 >= if 1 i 16 / 1 - shl 1 shr + end end
end

#__rank [*, buckets:ptr, count:int | p:float] -> [* | x:int]
# The number p percent are not above.
word __rank
    let buckets count p in
        count 0 == if 0 ret end
        p count int>float f* 100.0 f/ 0.0000001 f- fceil float>int 1 max count min 0
        let rank i in
            while rank buckets i cell@ - rank! rank 0 > do i 1 + i! end
            i __middle
        end
    end
end

#histogram_percentile [*, h:Histogram | p:float] -> [* | x:int]
# The number that p percent of all are not above (to 3.2 %): `took @ 99.0
# histogram_percentile`; 100.0 is the greatest, 50.0 the median.  0 when there
# are none.
word histogram_percentile
    __BUCKETS 8 * halloc
    let h:Histogram p buckets in
        buckets h buckets __copy p __rank
        buckets hfree
    end
end

#histogram_count [* | h:Histogram] -> [* | n:int]
# How many numbers it has.
word histogram_count
    __BUCKETS 8 * halloc let buckets in buckets __copy buckets hfree end
end

#histogram_sum [* | h:Histogram] -> [* | x:int]
# All of them added up (exactly).
word histogram_sum as __Metric __Metric.at@ __sum end

# ---------------------------------------------------------------------------
#  For Prometheus
# ---------------------------------------------------------------------------

#__series [*, m:__Metric | q:Quot] -> [*]
# Calls the quotation [* | m:__Metric] -> [*] with the metric and each that has
# labels, but not with one that was only a step to another's labels.
word __series
    let m:__Metric q in
        m __told? if m q qcall end
        # (the list as it is now: others may add to its end)
        m.first.addr atomic_load as __Metric
        let n:__Metric in
            while n do
                n __told? if n q qcall end
                n.next.addr atomic_load as __Metric n!
            end
        end
    end
end

#__told? [* | m:__Metric] -> [* | flag:flag]
word __told? let m:__Metric in m.step.addr atomic_load if m __used? else 1 end end end

#__used? [* | m:__Metric] -> [* | flag:flag]
word __used?
    let m:__Metric in
        m.kind@ match
            [0] => m as Counter counter_value
            [1] => m as Gauge gauge_value
            [_] => m as Histogram histogram_count
        end 0 !=
    end
end

#__each [* | q:Quot] -> [*]
# Calls the quotation with each name's metric.
word __each
    __first atomic_load as __Metric
    let q m:__Metric in while m do m q qcall m.next.addr atomic_load as __Metric m! end end
end

#__append_value [*, sb:ptr, x:int | unit:int] -> [* | sb:ptr]
word __append_value METRIC_NS == if 9 strbuf_append_fixed else strbuf_append_int end end

#__append_name [*, sb:ptr, m:__Metric, suffix:str] -> [* | sb:ptr]
# name_suffix{labels}, and a space.
word __append_name
    let sb m:__Metric suffix:str in
        sb m.family@ __Metric.name@ m.family@ __Metric.name_len@ strbuf_append suffix strbuf_append
        m.labels_len@ if "{" strbuf_append m.labels@ m.labels_len@ strbuf_append "}" strbuf_append end
        " " strbuf_append
    end
end

#__text_series [*, sb:ptr | m:__Metric] -> [* | sb:ptr]
word __text_series
    let sb m:__Metric in
        m.kind@ __HISTOGRAM == if sb m __text_histogram ret end
        sb m "" __append_name
        m.kind@ __COUNTER == if m as Counter counter_value else m as Gauge gauge_value end
        m.unit@ __append_value "\n" strbuf_append
    end
end

#__text_histogram [*, sb:ptr | m:__Metric] -> [* | sb:ptr]
# How many are at most 2^k - 1, for the powers it is told in; the sum and
# the count.
word __text_histogram
    __BUCKETS 8 * halloc
    let sb m:__Metric buckets in
        defer buckets hfree end
        m as Histogram buckets __copy 0 0
        let count below i in
            m.high@ 1 + m.low@ - for k in
                1 m.low@ k + shl
                let edge in
                    while i __BUCKETS < if i __lowest edge < else 0 end do below buckets i cell@ + below! i 1 + i! end
                    sb m edge 1 - __text_le below strbuf_append_int "\n" strbuf_append drop
                end
            end
            sb m -1 __text_le count strbuf_append_int "\n" strbuf_append
            m "_sum" __append_name m as Histogram histogram_sum m.unit@ __append_value "\n" strbuf_append
            m "_count" __append_name count strbuf_append_int "\n" strbuf_append
        end
    end
end

#__text_le [*, sb:ptr, m:__Metric | most:int] -> [* | sb:ptr]
# name_bucket{labels,le="most"} (-1: all there are).
word __text_le
    let sb m:__Metric most in
        sb m.family@ __Metric.name@ m.family@ __Metric.name_len@ strbuf_append "_bucket{" strbuf_append
        m.labels_len@ if m.labels@ m.labels_len@ strbuf_append "," strbuf_append end
        "le=\"" strbuf_append most 0 < if "+Inf" strbuf_append else most m.unit@ __append_value end
        "\"} " strbuf_append
    end
end

#metrics_text [* | sb:ptr] -> [* | sb:ptr]
# Every metric in the text format Prometheus reads (version 0.0.4), in the
# order they were made.
word metrics_text
    q(
        let sb m:__Metric in
            m.help_len@ if
                sb "# HELP " strbuf_append m.name@ m.name_len@ strbuf_append " " strbuf_append
                m.help@ m.help_len@ 0 __append_escaped "\n" strbuf_append drop
            end
            sb "# TYPE " strbuf_append m.name@ m.name_len@ strbuf_append
            m.kind@ match [0] => " counter\n" [1] => " gauge\n" [_] => " histogram\n" end strbuf_append
            m q( __text_series ) __series
        end
    ) __each
end

# ---------------------------------------------------------------------------
#  For a terminal
# ---------------------------------------------------------------------------

#__report_label [*, sb:ptr, m:__Metric | width:int] -> [* | sb:ptr]
# `  status="200"` in a column.
word __report_label
    let sb m:__Metric width in
        sb strbuf_len
        let start in
            sb "  " strbuf_append m.labels_len@ if m.labels@ m.labels_len@ strbuf_append end
            start width + 32 strbuf_pad_to
        end
    end
end

#__report_width [* | m:__Metric] -> [* | n:int]
word __report_width
    2 swap q( __Metric.labels_len@ 3 + max ) __series
end

#__report_numbers [*, sb:ptr, c:Chart | m:__Metric] -> [* | sb:ptr]
# The rows of a counter or gauge with labels, each with a bar.
word __report_numbers
    let sb c:Chart m:__Metric in
        0 m q( __number max ) __series m __report_width
        let most width in
            sb c most width m q(
                let sb c:Chart most width s:__Metric in
                    sb s width __report_label c s __number most 20 chart_gauge
                    " " strbuf_append s __report_number "\n" strbuf_append drop
                    sb c most width
                end
            ) __series
            2drop 2drop
        end
        sb
    end
end

#__report_number [*, sb:ptr | m:__Metric] -> [* | sb:ptr]
# (a plain number in full)
word __report_number
    let m:__Metric in
        m __number m.unit@ METRIC_COUNT == if strbuf_append_int else int>float m.unit@ strbuf_append_amount end
    end
end

#__number [* | m:__Metric] -> [* | x:int]
word __number
    let m:__Metric in m.kind@ __COUNTER == if m as Counter counter_value else m as Gauge gauge_value end end
end

#__report_cell [*, sb:ptr, x:int | unit:int] -> [* | sb:ptr]
# An amount in a column of 10.
word __report_cell
    let sb x unit in
        sb strbuf_len
        let start in
            sb x int>float unit strbuf_append_amount
            strbuf_len start - 10 swap - 1 max
            let pad in sb start "          " drop pad strbuf_insert end
        end
    end
end

#__report_count [*, sb:ptr | n:int] -> [* | sb:ptr]
word __report_count
    let sb n in
        n int>str let text:str in sb sb strbuf_len 10 + text.len - 32 strbuf_pad_to text strbuf_append end
    end
end

#__report_histogram [*, sb:ptr, c:Chart | m:__Metric] -> [* | sb:ptr]
# Its rows: the count, some percentiles and how the numbers lie, from the
# least to the greatest, by powers of two.
word __report_histogram
    let sb c:Chart m:__Metric in
        m __report_width
        let width in
            sb strbuf_len let start in sb start width + 32 strbuf_pad_to drop end
            sb "     count       50%       90%       99%      most\n" strbuf_append drop
            sb c width m q(
                __BUCKETS 8 * halloc
                let sb c:Chart width s:__Metric buckets in
                    s as Histogram buckets __copy
                    let count in
                        sb s width __report_label count __report_count
                        buckets count 50.0 __rank s.unit@ __report_cell
                        buckets count 90.0 __rank s.unit@ __report_cell
                        buckets count 99.0 __rank s.unit@ __report_cell
                        buckets count 100.0 __rank s.unit@ __report_cell
                        count if "  " strbuf_append c buckets __report_shape end
                        "\n" strbuf_append drop
                    end
                    buckets hfree
                    sb c width
                end
            ) __series
            drop 2drop
        end
        sb
    end
end

#__report_shape [*, sb:ptr, c:Chart | buckets:ptr] -> [* | sb:ptr]
# The buckets from the first to the last with a number, two for each power
# of two.
word __report_shape
    __BUCKETS 8 / 8 * halloc
    let sb c:Chart buckets halves in
        defer halves hfree end
        halves __BUCKETS memzero
        __BUCKETS for i in halves i 8 / 8 * + buckets i cell@ +! end
        0 __BUCKETS 8 / 1 -
        let from to in
            while halves from cell@ 0 == do from 1 + from! end
            while halves to cell@ 0 == do to 1 - to! end
            sb c halves from 8 * + to from - 1 + chart_spark
        end
    end
end

#metrics_report [*, sb:ptr | c:Chart] -> [* | sb:ptr]
# Every metric for a person: `chart_new q( metrics_report ) chart_print`,
# with the chart's width, colours and characters.
word metrics_report
    q(
        let sb c:Chart m:__Metric in
            c.color@ if sb SGR_BOLD strbuf_append_sgr drop end
            sb m.name@ m.name_len@ strbuf_append drop
            c.color@ if sb 0 strbuf_append_sgr drop end
            # (one without labels: its number beside its name)
            m.kind@ __HISTOGRAM != m.first@ 0 == and
            let alone in
                alone if sb " " strbuf_append m __report_number drop end
                m.help_len@ if sb "  " strbuf_append m.help@ m.help_len@ 10 str_cut drop 2drop strbuf_append drop end
                sb "\n" strbuf_append
                alone not if c m m.kind@ __HISTOGRAM == if __report_histogram else __report_numbers end end
            end
            c
        end
    ) __each
    drop
end
