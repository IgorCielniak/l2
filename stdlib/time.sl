import stdlib.sl
import math.sl
import strbuf.sl
import arr.sl
import lang/short_circuit.sl
import lang/is.sl

# Sleeps for the struct timespec (seconds, nanoseconds) at ts_ptr
# (nanosleep); a signal can end the sleep early.
[* | ts_ptr:ptr:rdi] -> [*]
:asm nanosleep {
    ; nanosleep(ts_ptr, NULL)
    mov rax, 35
    xor rsi, rsi
    syscall
}
;

# Sleeps for the given number of nanoseconds (none for 0 or less: a
# deadline already past), the rest of it after a signal's handler ran.
[* | nanoseconds:int:rax] -> [*]
:asm sleep_ns {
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

# Sleeps for the given number of seconds, the rest of them after a
# signal's handler ran.
[* | seconds:int:rax] -> [*]
:asm sleep_seconds {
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

# The CLOCK_MONOTONIC time in nanoseconds: some tens of them are what
# reading it takes (core.sl's clock_read).
[*] -> [* | nanoseconds:int]
word monotonic_ns 1 clock_read swap 1000000000 * + end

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

# The wall clock (CLOCK_REALTIME): seconds since 1970 and nanoseconds.
[*] -> [*, seconds:int | nanoseconds:int]
word realtime 0 clock_read end

# The wall clock in nanoseconds since 1970.
[*] -> [* | nanoseconds:int]
word realtime_ns
    realtime swap 1000000000 * +
end

# A start time for elapsed_ns, elapsed_us and elapsed_ms (the monotonic
# clock, which wall clock changes do not move).
[*] -> [* | t0:int]
word timer_start monotonic_ns end

# The time since timer_start gave t0.
[* | t0:int] -> [* | nanoseconds:int]
word elapsed_ns monotonic_ns swap - end

# The microseconds since timer_start gave t0.
[* | t0:int] -> [* | microseconds:int]
word elapsed_us elapsed_ns 1000 / end

# The milliseconds since timer_start gave t0.
[* | t0:int] -> [* | milliseconds:int]
word elapsed_ms elapsed_ns 1000000 / end

# Sleeps for the given number of microseconds (see sleep_ns).
[* | microseconds:int] -> [*]
word sleep_us 1000 * sleep_ns end

# Sleeps for the given number of milliseconds (see sleep_ns).
[* | milliseconds:int] -> [*]
word sleep_ms 1000000 * sleep_ns end

# The number of days from 1970-01-01 to the date (month 1-12, day 1-31).
[*, year:int, month:int | day:int] -> [* | days:int]
word days_from_civil
    let y m d in
        m 2 <= if -1 y+! end
        y 400 floordiv
        let era in
            y era 400 * -
            let yoe in
                m 2 > if m 3 - else m 9 + end 153 * 2 + 5 / d + 1 -
                let doy in
                    yoe 365 * yoe 4 / + yoe 100 / - doy +
                    era 146097 * + 719468 -
                end
            end
        end
    end
end

# The date that many days after 1970-01-01 (before it when negative).
[* | days:int] -> [*, year:int, month:int | day:int]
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

# The day of the week of a day count from civil_from_days: 0 is Sunday,
# 6 Saturday (1970-01-01 was a Thursday, 4).
[* | days:int] -> [* | weekday:int]
word weekday
    4 + 7 % dup 0 < if 7 + end
end

# The UTC date and time of a Unix time.
[* | seconds:int] -> [*, year:int, month:int, day:int, hour:int, minute:int | second:int]
word unix>utc
    dup 86400 floordiv
    let t days in
        days civil_from_days
        t days 86400 * -
        dup 3600 / swap 3600 %
        dup 60 / swap 60 %
    end
end

# The Unix time of a UTC date and time.
[*, year:int, month:int, day:int, hour:int, minute:int | second:int] -> [* | seconds:int]
word utc>unix
    let h mi s in
        days_from_civil 86400 *
        h 3600 * + mi 60 * + s +
    end
end

# Writes n, from 0 to 99, as two digits at addr.
[*, addr:ptr | n:int] -> [*]
inline word __tm_put2
    let n in
        n 103 * 10 shr let tens in tens n tens 10 * - 8 shl + 0x3030 + u16! end
    end
end

# Writes the UTC time as "YYYY-MM-DD HH:MM:SS" at buf (19 bytes; a year
# past 9999 takes more digits, one before year 0 a '-' too: 32 bytes are
# always enough) and gives that text.
[*, buf:ptr | seconds:int] -> [*, addr:ptr | len:int]
word utc_format
    unix>utc
    let buf y mo d h mi s in
        buf
        y 10000 u< if dup y 100 / __tm_put2 dup 2 + y 100 % __tm_put2 4 +
        else y 0 < if dup 45 u8! 1 + y neg else y end 4 10 swap uint>buf end
        let p in
            p 45 u8! p 1 + mo __tm_put2
            p 3 + 45 u8! p 4 + d __tm_put2
            p 6 + 32 u8! p 7 + h __tm_put2
            p 9 + 58 u8! p 10 + mi __tm_put2
            p 12 + 58 u8! p 13 + s __tm_put2
            buf p 15 + buf -
        end
    end
end

# The buffer utc_string writes to, in .bss.
[*] -> [*]
word __time_reserve
end
immediate compile-only
__time_reserve

# The static 32-byte buffer utc_string writes to.
[*] -> [* | addr:ptr:rax]
:asm __time_utc_buf {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 176
}
;

# The UTC time as "YYYY-MM-DD HH:MM:SS", in a static buffer that the next
# call overwrites.
[* | seconds:int] -> [*, tmp addr:ptr | len:int]
word utc_string
    __time_utc_buf swap utc_format
end

# ---------------------------------------------------------------------------
#  Formatting and parsing
# ---------------------------------------------------------------------------

# Appends n in decimal with zeros before it up to width digits (a '-'
# first when n < 0).
[*, sb:ptr, n:int | width:int] -> [* | sb:ptr]
word __tm_num
    let sb n w in
        # (most: two digits, or a year's four)
        n 100 u< w 2 == and if
            sb 8 + @ 2 + sb 16 + @ > if sb 2 strbuf_reserve drop end
            sb @ sb 8 + @ + n __tm_put2
            sb 8 + 2 +!
            sb ret
        end
        n 10000 u< w 4 == and if sb n 100 / 2 __tm_num n 100 % 2 __tm_num ret end
        n 0 < if sb 45 strbuf_append_char drop n neg n! end
        1 n while dup 9 > do 10 / swap 1 + swap end drop
        w swap - dup 0 > if for sb 48 strbuf_append_char drop end else drop end
        sb n strbuf_append_uint
    end
end
wrapping

# Appends name i of a table of names 9 bytes each (spaces after a shorter
# one dropped), at most max bytes of it.
[*, sb:ptr, i:int, names:ptr | max:int] -> [* | sb:ptr]
word __tm_name
    let sb i names max in
        names i 9 * +
        9
        while dup 0 > and-if 2dup + 1 - u8@ 32 == end do 1 - end
        max min
        sb -rot strbuf_append
    end
end

[*] -> [*, addr:ptr | len:int]
word __tm_wdays "Sunday   Monday   Tuesday  WednesdayThursday Friday   Saturday " end

[*] -> [*, addr:ptr | len:int]
word __tm_months "January  February March    April    May      June     July     August   SeptemberOctober  November December " end

# Appends a UTC offset in seconds as +HHMM (+HH:MM when colon is nonzero).
[*, sb:ptr, offset:int | colon:bool] -> [* | sb:ptr]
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
[*, sb:ptr, fmt_addr:ptr, fmt_len:int, seconds:int | offset:int] -> [* | sb:ptr]
word strbuf_append_time
    let sb f fn t off in
        t off + unix>utc
        t off + 86400 floordiv
        let y mo d h mi s days in
            0
            let i in
                while i fn < do
                    f i + u8@
                    dup 37 != i 1 + fn >= or if
                        sb swap strbuf_append_char drop 1 i+! continue
                    end
                    drop 1 i+!
                    f i + u8@ 1 i+!
                    sb swap
                    dup 89 == if drop y 4 __tm_num
                    elif dup 109 == if drop mo 2 __tm_num
                    elif dup 100 == if drop d 2 __tm_num
                    elif dup 101 == if drop d 10 < if 32 strbuf_append_char end d strbuf_append_uint
                    elif dup 72 == if drop h 2 __tm_num
                    elif dup 73 == if drop h 11 + 12 % 1 + 2 __tm_num
                    elif dup 77 == if drop mi 2 __tm_num
                    elif dup 83 == if drop s 2 __tm_num
                    elif dup 112 == if drop h 12 < if "AM" else "PM" end strbuf_append
                    elif dup 121 == if drop y 100 floormod 2 __tm_num
                    elif dup 106 == if drop days y 1 1 days_from_civil - 1 + 3 __tm_num
                    elif dup 115 == if drop t 1 __tm_num
                    elif dup 97 == if drop days weekday __tm_wdays drop 3 __tm_name
                    elif dup 65 == if drop days weekday __tm_wdays drop 9 __tm_name
                    elif dup 98 == if drop mo 1 - __tm_months drop 3 __tm_name
                    elif dup 66 == if drop mo 1 - __tm_months drop 9 __tm_name
                    elif dup 117 == if drop days weekday dup 0 == if drop 7 end strbuf_append_uint
                    elif dup 119 == if drop days weekday strbuf_append_uint
                    elif dup 122 == if drop off 0 __tm_offset
                    elif dup 70 == if drop y 4 __tm_num 45 strbuf_append_char mo 2 __tm_num 45 strbuf_append_char d 2 __tm_num
                    elif dup 84 == if drop h 2 __tm_num 58 strbuf_append_char mi 2 __tm_num 58 strbuf_append_char s 2 __tm_num
                    elif dup 82 == if drop h 2 __tm_num 58 strbuf_append_char mi 2 __tm_num
                    elif dup 110 == if drop 10 strbuf_append_char
                    elif dup 116 == if drop 9 strbuf_append_char
                    elif dup 37 == if drop 37 strbuf_append_char
                    elif dup 58 == i fn < and if
                        f i + u8@ 122 == if drop 1 i+! off 1 __tm_offset
                        else swap 37 strbuf_append_char swap strbuf_append_char end
                    else
                        swap 37 strbuf_append_char swap strbuf_append_char
                    end
                    drop
                end
            end
            sb
        end
    end
end

# strbuf_append_time's text as a new string (free it with str_free).
[*, fmt_addr:ptr, fmt_len:int, seconds:int | offset:int] -> [*, own addr:ptr | len:int]
word time_format
    let f fn t off in
        fn 16 + strbuf_new f fn t off strbuf_append_time strbuf_detach
    end
end

# The time as RFC 3339 text, offset seconds east of UTC: 2026-12-17T09:30:00Z
# for an offset of 0, 2026-12-17T10:30:00+01:00 for 3600; a new string
# (free it with str_free).
[*, seconds:int | offset:int] -> [*, own addr:ptr | len:int]
word rfc3339
    dup if "%Y-%m-%dT%H:%M:%S%:z" else "%Y-%m-%dT%H:%M:%SZ" end
    2swap time_format
end

# The n decimal digits at addr + i, or -1 when the text is shorter or one
# of them is not a digit.
[*, addr:ptr, len:int, i:int | n:int] -> [* | value:int]
word __tm_digits
    let a len i n in
        i n + len > if -1 ret end
        0 n for j in
            j a i + + u8@ 48 - dup 10 u< not if 2drop -1 ret end
            swap 10 * +
        end
    end
end

# Reads an ISO 8601 / RFC 3339 time: YYYY-MM-DD, then optionally T (or t,
# or a space) and HH:MM, :SS, a fraction of a second (dropped) and Z or an
# offset +HH:MM (+HHMM, +HH); a time without one is UTC.  ok is 0 (and
# seconds 0) for text of another form or fields out of range.
[*, addr:ptr | len:int] -> [*, seconds:int | ok:bool]
word iso8601>unix
    let a n in
        n 10 < if 0 0 ret end
        a n 0 4 __tm_digits a n 5 2 __tm_digits a n 8 2 __tm_digits
        0 0 0 0 10
        let y mo d h mi s off i in
            y 0 < mo 1 < or mo 12 > or d 1 < or d 31 > or
            a 4 + u8@ 45 != or a 7 + u8@ 45 != or if 0 0 ret end
            # the day must exist in its month
            d 28 > and-if y mo d days_from_civil civil_from_days d != nip nip end if 0 0 ret end
            i n < if
                a i + u8@ is? [84 | 116 | 32] not n 16 < or if 0 0 ret end
                a n 11 2 __tm_digits h!
                a n 14 2 __tm_digits mi!
                h 0 < h 23 > or mi 0 < or mi 59 > or
                a 13 + u8@ 58 != or if 0 0 ret end
                16 i!
                i n < and-if a i + u8@ 58 == end if
                    a n 17 2 __tm_digits s!
                    s 0 < s 60 > or if 0 0 ret end
                    19 i!
                    i n < and-if a i + u8@ is? [46 | 44] end if
                        1 i+!
                        i n < and-if a i + u8@ 48 - 10 u< end not if 0 0 ret end
                        while i n < and-if a i + u8@ 48 - 10 u< end do 1 i+! end
                    end
                end
                i n < if
                    a i + u8@
                    dup is? [90 | 122] if
                        drop 1 i+!
                    elif dup is? [43 | 45] if
                        45 == if -1 else 1 end
                        let sign in
                            a n i 1 + 2 __tm_digits
                            dup 0 < over 23 > or if drop 0 0 ret end
                            3600 * off!
                            3 i+!
                            i n < if a i + u8@ 58 == if 1 i+! end end
                            i n < if
                                a n i 2 __tm_digits
                                dup 0 < over 59 > or if drop 0 0 ret end
                                60 * off+! 2 i+!
                            end
                            off sign * off!
                        end
                    else
                        drop 0 0 ret
                    end
                end
                i n != if 0 0 ret end
            end
            y mo d h mi s utc>unix off - 1
        end
    end
end
