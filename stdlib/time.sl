import stdlib.sl
import math.sl
import strbuf.sl
import arr.sl

#nanosleep [* | ts_ptr:ptr] -> [*]
# Sleeps for the struct timespec (seconds, nanoseconds) at ts_ptr
# (nanosleep); a signal can end the sleep early.
:asm nanosleep [* | ts_ptr:ptr:rdi] -> [*] {
    ; nanosleep(ts_ptr, NULL)
    mov rax, 35
    xor rsi, rsi
    syscall
}
;

#sleep_ns [* | nanoseconds:int] -> [*]
# Sleeps for the given number of nanoseconds (none for 0 or less: a
# deadline already past), the rest of it after a signal's handler ran.
:asm sleep_ns [* | nanoseconds:int:rax] -> [*] {
    test rax, rax
    jle .done
    mov rcx, 1000000000
    xor rdx, rdx
    div rcx                 ; rax = sec, rdx = nsec
    sub rsp, 16
    mov [rsp], rax
    mov [rsp + 8], rdx
.again:
    mov rax, 35             ; nanosleep(&ts, &ts): what is left kept
    mov rdi, rsp
    mov rsi, rsp
    syscall
    cmp rax, -4             ; EINTR: on with the rest
    je .again
    add rsp, 16
.done:
}
;

#sleep_seconds [* | seconds:int] -> [*]
# Sleeps for the given number of seconds, the rest of them after a
# signal's handler ran.
:asm sleep_seconds [* | seconds:int:rax] -> [*] {
    sub rsp, 16
    mov [rsp], rax
    mov qword [rsp + 8], 0
.again:
    mov rax, 35             ; nanosleep(&ts, &ts): what is left kept
    mov rdi, rsp
    mov rsi, rsp
    syscall
    cmp rax, -4             ; EINTR: on with the rest
    je .again
    add rsp, 16
}
;

#monotonic_ns [*] -> [* | nanoseconds:int]
# The CLOCK_MONOTONIC time in nanoseconds, or a negative errno.
:asm monotonic_ns [*] -> [* | ns:int:rax] {
    sub rsp, 16
    mov rax, 228            ; clock_gettime
    mov rdi, 1              ; CLOCK_MONOTONIC
    mov rsi, rsp
    syscall
    cmp rax, 0
    jl .clock_fail
    mov rax, [rsp]
    imul rax, rax, 1000000000
    add rax, [rsp + 8]
.clock_fail:
    add rsp, 16
}
;

# ---------------------------------------------------------------------------
#  Wall clock, timers and calendar dates
#
#   timer_start  ... work ...  elapsed_ms puti      # milliseconds taken
#   realtime_ns 1000000000 / utc_string puts        # 2026-12-01 10:30:00
#   2000 2 29 days_from_civil weekday               # 2 (a Tuesday)
#
# Dates are proleptic Gregorian (every year, also before 1582, follows
# today's leap year rule), in UTC; times are seconds since 1970-01-01
# 00:00:00 UTC (negative before it), as Unix counts them (no leap seconds).
# ---------------------------------------------------------------------------

#realtime [*] -> [*, seconds:int | nanoseconds:int]
# The wall clock (CLOCK_REALTIME): seconds since 1970 and nanoseconds.
:asm realtime [*] -> [*, seconds:int:rax | ns:int:rcx] {
    sub rsp, 16
    mov rax, 228            ; clock_gettime
    xor edi, edi            ; CLOCK_REALTIME
    mov rsi, rsp
    syscall
    mov rax, [rsp]
    mov rcx, [rsp + 8]
    add rsp, 16
}
;

#realtime_ns [*] -> [* | nanoseconds:int]
# The wall clock in nanoseconds since 1970.
word realtime_ns
    realtime swap 1000000000 * +
end

#timer_start [*] -> [* | t0:int]
# A start time for elapsed_ns, elapsed_us and elapsed_ms (the monotonic
# clock, which wall clock changes do not move).
word timer_start monotonic_ns end

#elapsed_ns [* | t0:int] -> [* | nanoseconds:int]
# The time since timer_start gave t0.
word elapsed_ns monotonic_ns swap - end

#elapsed_us [* | t0:int] -> [* | microseconds:int]
# The microseconds since timer_start gave t0.
word elapsed_us elapsed_ns 1000 / end

#elapsed_ms [* | t0:int] -> [* | milliseconds:int]
# The milliseconds since timer_start gave t0.
word elapsed_ms elapsed_ns 1000000 / end

#sleep_us [* | microseconds:int] -> [*]
# Sleeps for the given number of microseconds (see sleep_ns).
word sleep_us 1000 * sleep_ns end

#sleep_ms [* | milliseconds:int] -> [*]
# Sleeps for the given number of milliseconds (see sleep_ns).
word sleep_ms 1000000 * sleep_ns end

#days_from_civil [*, year:int, month:int | day:int] -> [* | days:int]
# The number of days from 1970-01-01 to the date (month 1-12, day 1-31).
word days_from_civil
    with y m d in
        m @ 2 <= if y y @ 1 - ! end
        y @ 400 floordiv
        let era in
            y @ era 400 * -
            let yoe in
                m @ 2 > if m @ 3 - else m @ 9 + end 153 * 2 + 5 / d @ + 1 -
                let doy in
                    yoe 365 * yoe 4 / + yoe 100 / - doy +
                    era 146097 * + 719468 -
                end
            end
        end
    end
end

#civil_from_days [* | days:int] -> [*, year:int, month:int | day:int]
# The date that many days after 1970-01-01 (before it when negative).
word civil_from_days
    719468 +
    dup 146097 floordiv
    let z era in
        z era 146097 * -
        let doe in
            doe doe 1460 / - doe 36524 / + doe 146096 / - 365 /
            let yoe in
                doe yoe 365 * yoe 4 / + yoe 100 / - -
                let doy in
                    doy 5 * 2 + 153 /
                    let mp in
                        mp 10 < if mp 3 + else mp 9 - end
                        let m in
                            yoe era 400 * + m 2 <= +
                            m
                            doy mp 153 * 2 + 5 / - 1 +
                        end
                    end
                end
            end
        end
    end
end

#weekday [* | days:int] -> [* | weekday:int]
# The day of the week of a day count from civil_from_days: 0 is Sunday,
# 6 Saturday (1970-01-01 was a Thursday, 4).
word weekday
    4 + 7 % dup 0 < if 7 + end
end

#unix>utc [* | seconds:int] -> [*, year:int, month:int, day:int, hour:int, minute:int | second:int]
# The UTC date and time of a Unix time.
word unix>utc
    dup 86400 floordiv
    let t days in
        days civil_from_days
        t days 86400 * -
        dup 3600 / swap 3600 %
        dup 60 / swap 60 %
    end
end

#utc>unix [*, year:int, month:int, day:int, hour:int, minute:int | second:int] -> [* | seconds:int]
# The Unix time of a UTC date and time.
word utc>unix
    let h mi s in
        days_from_civil 86400 *
        h 3600 * + mi 60 * + s +
    end
end

#utc_format [*, buf:ptr | seconds:int] -> [*, addr:ptr | len:int]
# Writes the UTC time as "YYYY-MM-DD HH:MM:SS" at buf (19 bytes; a year
# past 9999 takes more digits, one before year 0 a '-' too: 32 bytes are
# always enough) and gives that text.
word utc_format
    unix>utc
    let buf y mo d h mi s in
        buf
        y 0 < if dup 45 c! 1 + y neg else y end 4 10 swap uint>buf
        dup 45 c! 1 + mo 2 10 swap uint>buf
        dup 45 c! 1 + d 2 10 swap uint>buf
        dup 32 c! 1 + h 2 10 swap uint>buf
        dup 58 c! 1 + mi 2 10 swap uint>buf
        dup 58 c! 1 + s 2 10 swap uint>buf
        buf tuck -
    end
end

# The buffer utc_string writes to, in .bss.
#__time_reserve [*] -> [*]
word __time_reserve
end
immediate compile-only
__time_reserve

#__time_utc_buf [*] -> [* | addr:ptr]
# The static 32-byte buffer utc_string writes to.
:asm __time_utc_buf [*] -> [* | addr:ptr:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 176
}
;

#utc_string [* | seconds:int] -> [*, addr:ptr | len:int]
# The UTC time as "YYYY-MM-DD HH:MM:SS", in a static buffer that the next
# call overwrites.
word utc_string
    __time_utc_buf swap utc_format
end

# ---------------------------------------------------------------------------
#  Formatting and parsing
# ---------------------------------------------------------------------------

#__tm_num [*, sb:ptr, n:int | width:int] -> [* | sb:ptr]
# Appends n in decimal with zeros before it up to width digits (a '-'
# first when n < 0).
word __tm_num
    with sb n w in
        n @ 0 < if sb @ 45 strbuf_append_char drop n @ neg n swap ! end
        1 n @ while dup 9 > do 10 / swap 1 + swap end drop
        w @ swap - dup 0 > if for sb @ 48 strbuf_append_char drop end else drop end
        sb @ n @ strbuf_append_uint
    end
end
wrapping

#__tm_name [*, sb:ptr, i:int, names:ptr | max:int] -> [* | sb:ptr]
# Appends name i of a table of names 9 bytes each (spaces after a shorter
# one dropped), at most max bytes of it.
word __tm_name
    let sb i names max in
        names i 9 * +
        9
        while dup 0 > if 2dup + 1 - c@ 32 == else 0 end do 1 - end
        max min
        sb -rot strbuf_append
    end
end

#__tm_wdays [*] -> [*, addr:ptr | len:int]
word __tm_wdays "Sunday   Monday   Tuesday  WednesdayThursday Friday   Saturday " end

#__tm_months [*] -> [*, addr:ptr | len:int]
word __tm_months "January  February March    April    May      June     July     August   SeptemberOctober  November December " end

#__tm_offset [*, sb:ptr, offset:int | colon:flag] -> [* | sb:ptr]
# Appends a UTC offset in seconds as +HHMM (+HH:MM when colon is nonzero).
word __tm_offset
    let sb off colon in
        sb off 0 < if 45 else 43 end strbuf_append_char
        off abs 60 /
        let m in
            m 60 / 2 __tm_num
            colon if 58 strbuf_append_char end
            m 60 % 2 __tm_num
        end
    end
end

#strbuf_append_time [*, sb:ptr, fmt_addr:ptr, fmt_len:int, seconds:int | offset:int] -> [* | sb:ptr]
# Appends a Unix time, shown offset seconds east of UTC (0 for UTC;
# local_offset for local time), as C's strftime does with the format:
#   %Y year      %m month 01-12   %d day 01-31   %e day, space-padded
#   %H hour 00-23 %I hour 01-12   %M minute      %S second    %p AM/PM
#   %y year % 100 %j day of the year 001-366     %s the Unix time
#   %a %A weekday (Mon, Monday)   %b %B month (Jan, January)
#   %u weekday 1-7 (Monday 1)     %w weekday 0-6 (Sunday 0)
#   %z offset +hhmm   %:z +hh:mm  %F %Y-%m-%d   %T %H:%M:%S   %R %H:%M
#   %n newline   %t tab   %% a %
# Any other byte, and % before one not in the list, is copied.
word strbuf_append_time
    with sb f fn t off in
        t @ off @ + unix>utc
        t @ off @ + 86400 floordiv
        with y mo d h mi s days in
            0
            with i in
                while i @ fn @ < do
                    f @ i @ + c@
                    dup 37 != i @ 1 + fn @ >= or if
                        sb @ swap strbuf_append_char drop i 1 +! continue
                    end
                    drop i 1 +!
                    f @ i @ + c@ i 1 +!
                    sb @ swap
                    dup 89 == if drop y @ 4 __tm_num
                    elif dup 109 == if drop mo @ 2 __tm_num
                    elif dup 100 == if drop d @ 2 __tm_num
                    elif dup 101 == if drop d @ 10 < if 32 strbuf_append_char end d @ strbuf_append_uint
                    elif dup 72 == if drop h @ 2 __tm_num
                    elif dup 73 == if drop h @ 11 + 12 % 1 + 2 __tm_num
                    elif dup 77 == if drop mi @ 2 __tm_num
                    elif dup 83 == if drop s @ 2 __tm_num
                    elif dup 112 == if drop h @ 12 < if "AM" else "PM" end strbuf_append
                    elif dup 121 == if drop y @ 100 floormod 2 __tm_num
                    elif dup 106 == if drop days @ y @ 1 1 days_from_civil - 1 + 3 __tm_num
                    elif dup 115 == if drop t @ 1 __tm_num
                    elif dup 97 == if drop days @ weekday __tm_wdays drop 3 __tm_name
                    elif dup 65 == if drop days @ weekday __tm_wdays drop 9 __tm_name
                    elif dup 98 == if drop mo @ 1 - __tm_months drop 3 __tm_name
                    elif dup 66 == if drop mo @ 1 - __tm_months drop 9 __tm_name
                    elif dup 117 == if drop days @ weekday dup 0 == if drop 7 end strbuf_append_uint
                    elif dup 119 == if drop days @ weekday strbuf_append_uint
                    elif dup 122 == if drop off @ 0 __tm_offset
                    elif dup 70 == if drop y @ 4 __tm_num 45 strbuf_append_char mo @ 2 __tm_num 45 strbuf_append_char d @ 2 __tm_num
                    elif dup 84 == if drop h @ 2 __tm_num 58 strbuf_append_char mi @ 2 __tm_num 58 strbuf_append_char s @ 2 __tm_num
                    elif dup 82 == if drop h @ 2 __tm_num 58 strbuf_append_char mi @ 2 __tm_num
                    elif dup 110 == if drop 10 strbuf_append_char
                    elif dup 116 == if drop 9 strbuf_append_char
                    elif dup 37 == if drop 37 strbuf_append_char
                    elif dup 58 == i @ fn @ < and if
                        f @ i @ + c@ 122 == if drop i 1 +! off @ 1 __tm_offset
                        else swap 37 strbuf_append_char swap strbuf_append_char end
                    else
                        swap 37 strbuf_append_char swap strbuf_append_char
                    end
                    drop
                end
            end
            sb @
        end
    end
end

#time_format [*, fmt_addr:ptr, fmt_len:int, seconds:int | offset:int] -> [*, addr:ptr | len:int]
# strbuf_append_time's text as a new string (free it with str_free).
word time_format
    with f fn t off in
        fn @ 16 + strbuf_new f @ fn @ t @ off @ strbuf_append_time strbuf_detach
    end
end

#rfc3339 [*, seconds:int | offset:int] -> [*, addr:ptr | len:int]
# The time as RFC 3339 text, offset seconds east of UTC: 2026-12-17T09:30:00Z
# for an offset of 0, 2026-12-17T10:30:00+01:00 for 3600; a new string
# (free it with str_free).
word rfc3339
    dup if "%Y-%m-%dT%H:%M:%S%:z" else "%Y-%m-%dT%H:%M:%SZ" end
    2swap time_format
end

#__tm_digits [*, addr:ptr, len:int, i:int | n:int] -> [* | value:int]
# The n decimal digits at addr + i, or -1 when the text is shorter or one
# of them is not a digit.
word __tm_digits
    let a len i n in
        i n + len > if -1 ret end
        0 n upto
            a i + + c@ 48 - dup 10 u< not if 2drop -1 ret end
            swap 10 * +
        end
    end
end

#iso8601>unix [*, addr:ptr | len:int] -> [*, seconds:int | ok:flag]
# Reads an ISO 8601 / RFC 3339 time: YYYY-MM-DD, then optionally T (or t,
# or a space) and HH:MM, :SS, a fraction of a second (dropped) and Z or an
# offset +HH:MM (+HHMM, +HH); a time without one is UTC.  ok is 0 (and
# seconds 0) for text of another form or fields out of range.
word iso8601>unix
    let a n in
        n 10 < if 0 0 ret end
        a n 0 4 __tm_digits a n 5 2 __tm_digits a n 8 2 __tm_digits
        0 0 0 0 10
        with y mo d h mi s off i in
            y @ 0 < mo @ 1 < or mo @ 12 > or d @ 1 < or d @ 31 > or
            a 4 + c@ 45 != or a 7 + c@ 45 != or if 0 0 ret end
            # the day must exist in its month
            y @ mo @ d @ days_from_civil civil_from_days d @ != nip nip if 0 0 ret end
            i @ n < if
                a i @ + c@ dup 84 == over 116 == or swap 32 == or not n 16 < or if 0 0 ret end
                a n 11 2 __tm_digits h swap !
                a n 14 2 __tm_digits mi swap !
                h @ 0 < h @ 23 > or mi @ 0 < or mi @ 59 > or
                a 13 + c@ 58 != or if 0 0 ret end
                i 16 !
                i @ n < if a i @ + c@ 58 == else 0 end if
                    a n 17 2 __tm_digits s swap !
                    s @ 0 < s @ 60 > or if 0 0 ret end
                    i 19 !
                    i @ n < if a i @ + c@ dup 46 == swap 44 == or else 0 end if
                        i 1 +!
                        i @ n < if a i @ + c@ 48 - 10 u< else 0 end not if 0 0 ret end
                        while i @ n < if a i @ + c@ 48 - 10 u< else 0 end do i 1 +! end
                    end
                end
                i @ n < if
                    a i @ + c@
                    dup 90 == over 122 == or if
                        drop i 1 +!
                    elif dup 43 == over 45 == or if
                        45 == if -1 else 1 end
                        let sign in
                            a n i @ 1 + 2 __tm_digits
                            dup 0 < over 23 > or if drop 0 0 ret end
                            3600 * off swap !
                            i 3 +!
                            i @ n < if a i @ + c@ 58 == if i 1 +! end end
                            i @ n < if
                                a n i @ 2 __tm_digits
                                dup 0 < over 59 > or if drop 0 0 ret end
                                60 * off swap +! i 2 +!
                            end
                            off @ sign * off swap !
                        end
                    else
                        drop 0 0 ret
                    end
                end
                i @ n != if 0 0 ret end
            end
            y @ mo @ d @ h @ mi @ s @ utc>unix off @ - 1
        end
    end
end
