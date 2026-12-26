# tz - time zones: the UTC offset at each moment
#
#   "Europe/Warsaw" tz_load                  # a zone from /usr/share/zoneinfo
#   dup realtime drop tz_offset ...          # its UTC offset now (seconds east)
#   tz_free
#   realtime drop unix>local                 # the local date and time now
#
# A tz is a time zone read from a TZif file (/usr/share/zoneinfo) or a
# POSIX TZ string such as "CET-1CEST,M3.5.0,M10.5.0/3": the UTC offset it
# has at each moment.  Layout (cells): [0] transitions, [8] their times
# (cells), [16] each one's type (bytes), [24] the types' offsets (cells),
# [32] types, then the rule for times after the last transition: [40]
# whether there is one, [48] the standard offset, [56] the summer offset,
# [64] whether there is summer time, [72..96] when it starts (form, month
# or day, week, weekday, time) and [112..144] when it ends; the arrays
# are in the same block, after 160.

import stdlib.sl
import hma.sl
import mem.sl
import time.sl
import fs.sl
import arr.sl

const __TZ_HEAD 160

#__tz_num [*, addr:ptr, len:int | i:int] -> [*, value:int, i':int | ok:flag]
# A number of up to 3 digits at i.
word __tz_num
    with a n i in
        0 0
        with v k in
            while i @ n @ < if a @ i @ + c@ 48 - 10 u< k @ 3 < and else 0 end do
                v @ 10 * a @ i @ + c@ 48 - + v swap ! i 1 +! k 1 +!
            end
            v @ i @ k @ 0 >
        end
    end
end

#__tz_hms [*, addr:ptr, len:int | i:int] -> [*, seconds:int, i':int | ok:flag]
# [+|-]hh[:mm[:ss]] at i.
word __tz_hms
    with a n i in
        1 i @ n @ < if
            a @ i @ + c@ dup 45 == if 2drop -1 i 1 +! elif 43 == if i 1 +! end
        end
        let sign in
            a @ n @ i @ __tz_num not if 2drop 0 i @ 0 ret end
            i swap ! 3600 *
            i @ 1 + n @ < if a @ i @ + c@ 58 == else 0 end if
                a @ n @ i @ 1 + __tz_num not if 2drop drop 0 i @ 0 ret end
                i swap ! 60 * +
                i @ 1 + n @ < if a @ i @ + c@ 58 == else 0 end if
                    a @ n @ i @ 1 + __tz_num not if 2drop drop 0 i @ 0 ret end
                    i swap ! +
                end
            end
            sign * i @ 1
        end
    end
end

#__tz_name [*, addr:ptr, len:int | i:int] -> [* | i':int]
# Skips a zone name at i: letters, or <...>.
word __tz_name
    with a n i in
        i @ n @ < if a @ i @ + c@ 60 == else 0 end if
            while i @ n @ < if a @ i @ + c@ 62 != else 0 end do i 1 +! end
            i @ n @ < if i @ 1 + else i @ end ret
        end
        while i @ n @ < if a @ i @ + c@ 32 bor dup 97 >= swap 122 <= and else 0 end do i 1 +! end
        i @
    end
end

#__tz_dotnum [*, addr:ptr, len:int | i:int] -> [*, value:int, i':int | ok:flag]
# A '.' at i, then a number.
word __tz_dotnum
    let a n i in
        i n < if a i + c@ 46 == else 0 end not if 0 i 0 ret end
        a n i 1 + __tz_num
    end
end

#__tz_date [*, tz:ptr, field:int, addr:ptr, len:int | i:int] -> [* | i':int]
# Reads one transition rule (Mm.w.d, Jn or n, then /time) into the five
# cells at tz + field; i' is -1 when it is wrong.
word __tz_date
    with tz fld a n i in
        tz @ fld @ + 32 + 7200 !
        i @ n @ >= if -1 ret end
        a @ i @ + c@
        dup 77 == if
            drop tz @ fld @ + 0 !
            a @ n @ i @ 1 + __tz_num not if 2drop -1 ret end i swap ! tz @ fld @ + 8 + swap !
            a @ n @ i @ __tz_dotnum not if 2drop -1 ret end i swap ! tz @ fld @ + 16 + swap !
            a @ n @ i @ __tz_dotnum not if 2drop -1 ret end i swap ! tz @ fld @ + 24 + swap !
        elif dup 74 == if
            drop tz @ fld @ + 1 !
            a @ n @ i @ 1 + __tz_num not if 2drop -1 ret end i swap ! tz @ fld @ + 8 + swap !
        else
            drop tz @ fld @ + 2 !
            a @ n @ i @ __tz_num not if 2drop -1 ret end i swap ! tz @ fld @ + 8 + swap !
        end
        i @ n @ < if a @ i @ + c@ 47 == else 0 end if
            a @ n @ i @ 1 + __tz_hms not if 2drop -1 ret end i swap !
            tz @ fld @ + 32 + swap !
        end
        i @
    end
end

#__tz_rule [*, tz:ptr, addr:ptr | len:int] -> [* | ok:flag]
# Reads a POSIX TZ string into tz's rule: std offset [dst [offset]
# [,start[/time],end[/time]]].  An offset there is west of UTC (CET-1 is an
# hour east).
word __tz_rule
    let tz a n in
        a n 0 __tz_name
        dup 0 == if drop 0 ret end
        a n rot __tz_hms not if 2drop 0 ret end
        with i in
            neg dup tz 48 + swap ! tz 56 + swap 3600 + !
            tz 64 + 0 !
            tz 40 + 1 !
            i @ n >= if 1 ret end
            a n i @ __tz_name
            dup i @ == if drop 0 ret end
            i swap !
            tz 64 + 1 !
            # M3.2.0,M11.1.0 (the US rule) when none is given
            tz 72 + 0 ! tz 80 + 3 ! tz 88 + 2 ! tz 96 + 0 ! tz 104 + 7200 !
            tz 112 + 0 ! tz 120 + 11 ! tz 128 + 1 ! tz 136 + 0 ! tz 144 + 7200 !
            i @ n < if a i @ + c@ 44 != else 0 end if
                a n i @ __tz_hms not if 2drop 0 ret end
                i swap ! neg tz 56 + swap !
            end
            i @ n >= if 1 ret end
            a i @ + c@ 44 != if 0 ret end
            tz 72 a n i @ 1 + __tz_date dup 0 < if drop 0 ret end i swap !
            i @ n < if a i @ + c@ 44 == else 0 end not if 0 ret end
            tz 112 a n i @ 1 + __tz_date dup 0 < if drop 0 ret end
            n ==
        end
    end
end

#__tz_day [*, tz:ptr, field:int | year:int] -> [* | days:int]
# The day (days_from_civil's count) a transition rule falls on in a year.
word __tz_day
    let tz fld y in
        tz fld + dup @ swap 8 + @
        let form v in
            form 0 == if
                tz fld + 16 + @ tz fld + 24 + @
                let w wd in
                    y v 1 days_from_civil
                    dup weekday wd swap - 7 floormod +
                    w 1 - 7 * +
                    # week 5: the last such weekday of the month
                    v 12 == if y 1 + 1 else y v 1 + end 1 days_from_civil
                    while 2dup >= do swap 7 - swap end drop
                end
            elif form 1 == if
                y 1 1 days_from_civil v + 1 -
                v 60 >= y 3 1 days_from_civil y 2 28 days_from_civil - 2 == and if 1 + end
            else
                y 1 1 days_from_civil v +
            end
        end
    end
end

#__tz_rule_offset [*, tz:ptr | seconds:int] -> [* | offset:int]
# The offset tz's rule gives a Unix time.
word __tz_rule_offset
    let tz t in
        tz 64 + @ not if tz 48 + @ ret end
        tz 48 + @ tz 56 + @
        let std dst in
            t std + 86400 floordiv civil_from_days 2drop
            let y in
                tz 72 y __tz_day 86400 * tz 104 + @ + std -
                tz 112 y __tz_day 86400 * tz 144 + @ + dst -
                let start stop in
                    start stop < if
                        t start >= t stop < and
                    else
                        t stop >= t start < and not
                    end
                    if dst else std end
                end
            end
        end
    end
end

#tz_offset [*, tz:ptr | seconds:int] -> [* | offset:int]
# The UTC offset (seconds east) the zone has at a Unix time.
word tz_offset
    let tz t in
        tz @ dup 0 == if drop
            tz 40 + @ if tz t __tz_rule_offset ret end
            tz 32 + @ if tz 24 + @ @ else 0 end ret
        end
        let n in
            tz 8 + @
            let times in
                t times @ < if tz 24 + @ @ ret end
                t times n 1 - cells + @ >= tz 40 + @ and if tz t __tz_rule_offset ret end
                # the last transition at or before t
                0 n
                while 2dup swap - 1 > do
                    2dup + 2 /
                    dup cells times + @ t <= if rot drop swap else nip end
                end
                drop
                tz 16 + @ + c@ cells tz 24 + @ + @
            end
        end
    end
end

#tz_free [* | tz:ptr] -> [*]
word tz_free hfree end

#tz_parse [*, addr:ptr | len:int] -> [* | tz:ptr]
# A zone from a POSIX TZ string (std offset [dst [offset] [,start,end]],
# e.g. "UTC0" or "EST5EDT,M3.2.0,M11.1.0"), or 0 when it is wrong.
word tz_parse
    __TZ_HEAD halloc dup __TZ_HEAD memzero
    dup 2swap __tz_rule not if hfree 0 end
end
must-use

#__tz_be32 [* | addr:ptr] -> [* | x:int]
# The big-endian 32-bit value at addr, sign-extended.
word __tz_be32 be32@ dup 2147483648 band if 4294967296 - end end

#__tz_counts? [*, head:ptr | n:int] -> [* | flag:flag]
# Whether the six counts of the TZif header at head can be those of a file of
# n bytes.
word __tz_counts?
    let head n in
        6 for i in
            head 20 + i 4 * + __tz_be32 let count in count 0 < count n > or if 0 ret end end
        end
        1
    end
end

#tz_from_tzif [*, addr:ptr | len:int] -> [* | tz:ptr]
# A zone from the bytes of a TZif file (version 1 to 4; the 64-bit part
# when there is one, and its footer's rule for later times), or 0 when
# they are not one.
word tz_from_tzif
    let a n in
        n 44 < if 0 ret end
        a "TZif" drop 4 memeq not if 0 ret end
        a n __tz_counts? not if 0 ret end
        a 4 + c@ 
        0 4 0
        with ver p tsize footer in
            ver @ 50 >= if
                # skip the 32-bit part
                a 32 + __tz_be32 5 * a 36 + __tz_be32 6 * + a 40 + __tz_be32 +
                a 28 + __tz_be32 8 * + a 24 + __tz_be32 + a 20 + __tz_be32 + 44 +
                p swap ! 8 tsize swap !
                p @ 44 + n > if 0 ret end
                a p @ + "TZif" drop 4 memeq not if 0 ret end
                a p @ + n __tz_counts? not if 0 ret end
            end
            a p @ + 
            dup 20 + __tz_be32 over 24 + __tz_be32 2 pick 28 + __tz_be32
            3 pick 32 + __tz_be32 4 pick 36 + __tz_be32 5 pick 40 + __tz_be32
            let h isut isstd leap tcnt tycnt ccnt in
                tycnt 1 < if 0 ret end
                h 44 +
                let q in
                    q tcnt tsize @ 1 + * + tycnt 6 * + ccnt +
                    leap tsize @ 4 + * + isstd + isut +
                    dup a n + > if drop 0 ret end
                    footer swap !
                    __TZ_HEAD tcnt 9 * + tycnt 8 * + halloc
                    dup __TZ_HEAD memzero
                    let tz in
                        tz tcnt !
                        tz __TZ_HEAD + tz 8 + swap !
                        tz __TZ_HEAD + tcnt cells + tz 16 + swap !
                        tz 16 + @ tcnt + tz 24 + swap !
                        tz 32 + tycnt !
                        tcnt upto
                            dup tsize @ * q +
                            tsize @ 8 == if be64@ else __tz_be32 end
                            swap cells tz 8 + @ + swap !
                        end
                        tcnt upto
                            dup q tcnt tsize @ * + + c@
                            dup tycnt >= if 2drop tz hfree 0 ret end
                            swap tz 16 + @ + swap c!
                        end
                        tycnt upto
                            dup 6 * q + tcnt tsize @ 1 + * + __tz_be32
                            swap cells tz 24 + @ + swap !
                        end
                        # the footer: \n rule \n
                        ver @ 50 >= footer @ a n + < and if
                            footer @ c@ 10 == if
                                footer @ 1 + a n + over - 10 index_of_byte
                                dup 0 > if
                                    tz footer @ 1 + rot __tz_rule not if tz 40 + 0 ! end
                                else drop end
                            end
                        end
                        tz
                    end
                end
            end
        end
    end
end

#tz_load [*, name_addr:ptr | name_len:int] -> [* | tz:ptr]
# The zone of a TZif file: a path, or a name under /usr/share/zoneinfo
# ("Europe/Warsaw"); 0 when it cannot be read.
word tz_load
    with a n in
        n @ 0 > if a @ c@ 47 == else 0 end if
            a @ n @ str_copy
        else
            "/usr/share/zoneinfo" a @ n @ path_join
        end
        2dup file_read
        with pa pn fa fn ok in
            pa @ pn @ str_free
            ok @ not if 0 ret end
            fa @ fn @ tz_from_tzif
            fa @ fn @ str_free
        end
    end
end

#tz_local [*] -> [* | tz:ptr]
# The program's zone: from TZ (a name, a path after ':', or a POSIX TZ
# string), else /etc/localtime; UTC when neither can be read.  A new tz
# (free it with tz_free).
word tz_local
    "TZ" getenv if
        dup 0 == if 2drop "UTC0" tz_parse ret end
        over c@ 58 == if 1 - swap 1 + swap end
        2dup tz_load dup if nip nip ret end drop
        2dup tz_parse dup if nip nip ret end drop
        2drop
    else 2drop end
    "/etc/localtime" tz_load dup if ret end drop
    "UTC0" tz_parse
end

#__time_tz_reserve [*] -> [*]
# The cell local_offset keeps its zone in, and the lock its first call
# takes (core.sl's _tls_lock), in .bss.
word __time_tz_reserve
    "alignb 8\ntime_local_tz: resq 2" ct-output-append-bss
end
immediate compile-only
__time_tz_reserve

#__time_tz [*] -> [* | addr:ptr]
# The cell holding the zone local_offset uses (0 until its first call).
:asm __time_tz [*] -> [* | addr:ptr:rax] { lea rax, [rel time_local_tz] }
;

#local_offset [* | seconds:int] -> [* | offset:int]
# The local UTC offset (seconds east) at a Unix time, from tz_local's zone,
# read at the first call.
word local_offset
    __time_tz @ 0 == if
        # (one thread reads the zone; another waits for it)
        __time_tz 8 + _tls_lock
        __time_tz @ 0 == if __time_tz tz_local ! end
        __time_tz 8 + _tls_unlock
    end
    __time_tz @ swap tz_offset
end

#unix>local [* | seconds:int] -> [*, year:int, month:int, day:int, hour:int, minute:int | second:int]
# The local date and time of a Unix time.
word unix>local dup local_offset + unix>utc end
