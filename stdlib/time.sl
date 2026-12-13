import stdlib.sl

#sleep [* | ts_ptr] -> [*]
# Sleeps for the struct timespec (seconds, nanoseconds) at ts_ptr
# (nanosleep); a signal can end the sleep early.
:asm sleep {
    mov r14, [r12]
    add r12, 8

    ; nanosleep(ts_ptr, NULL)
    mov rax, 35
    mov rdi, r14
    xor rsi, rsi
    syscall
}
;

#sleep_ns [* | nanoseconds] -> [*]
# Sleeps for the given number of nanoseconds (none for 0 or less: a
# deadline already past); a signal can end the sleep early.
:asm sleep_ns {
    mov rax, [r12]
    add r12, 8
    test rax, rax
    jle .done

    mov rcx, 1000000000
    xor rdx, rdx
    div rcx                 ; rax = sec, rdx = nsec

    sub rsp, 16
    mov [rsp], rax
    mov [rsp + 8], rdx

    mov rax, 35             ; nanosleep
    mov rdi, rsp
    xor rsi, rsi
    syscall

    add rsp, 16
.done:
}
;

#sleep_seconds [* | seconds] -> [*]
# Sleeps for the given number of seconds; a signal can end the sleep
# early.
:asm sleep_seconds {
    mov rax, [r12]
    add r12, 8

    sub rsp, 16
    mov [rsp], rax
    mov qword [rsp + 8], 0

    mov rax, 35             ; nanosleep
    mov rdi, rsp
    xor rsi, rsi
    syscall

    add rsp, 16
}
;

#monotonic_ns [*] -> [* | nanoseconds]
# The CLOCK_MONOTONIC time in nanoseconds, or a negative errno.
:asm monotonic_ns {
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
    add rsp, 16
    sub r12, 8
    mov [r12], rax
    ret

.clock_fail:
    add rsp, 16
    sub r12, 8
    mov [r12], rax
}
;

#wait [* | nanoseconds] -> [*]
# The same as sleep_ns.
word wait
    sleep_ns
end

#sleep_one_second [*] -> [*]
# Sleeps for one second.
word sleep_one_second
    1 sleep_seconds
end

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

#realtime [*] -> [*, seconds | nanoseconds]
# The wall clock (CLOCK_REALTIME): seconds since 1970 and nanoseconds.
:asm realtime {
    sub rsp, 16
    mov rax, 228            ; clock_gettime
    xor edi, edi            ; CLOCK_REALTIME
    mov rsi, rsp
    syscall
    mov rax, [rsp]
    mov rcx, [rsp + 8]
    add rsp, 16
    sub r12, 16
    mov [r12 + 8], rax
    mov [r12], rcx
}
;

#realtime_ns [*] -> [* | nanoseconds]
# The wall clock in nanoseconds since 1970.
word realtime_ns
    realtime swap 1000000000 * +
end

#timer_start [*] -> [* | t0]
# A start time for elapsed_ns, elapsed_us and elapsed_ms (the monotonic
# clock, which wall clock changes do not move).
word timer_start monotonic_ns end

#elapsed_ns [* | t0] -> [* | nanoseconds]
# The time since timer_start gave t0.
word elapsed_ns monotonic_ns swap - end

#elapsed_us [* | t0] -> [* | microseconds]
# The microseconds since timer_start gave t0.
word elapsed_us elapsed_ns 1000 / end

#elapsed_ms [* | t0] -> [* | milliseconds]
# The milliseconds since timer_start gave t0.
word elapsed_ms elapsed_ns 1000000 / end

#sleep_us [* | microseconds] -> [*]
# Sleeps for the given number of microseconds (see sleep_ns).
word sleep_us 1000 * sleep_ns end

#sleep_ms [* | milliseconds] -> [*]
# Sleeps for the given number of milliseconds (see sleep_ns).
word sleep_ms 1000000 * sleep_ns end

#__floordiv [*, a | b] -> [* | q]
# a / b rounded down (toward minus infinity), for b > 0.
word __floordiv
    over over / >r
    % 0 < if r> 1 - else r> end
end

#days_from_civil [*, year, month | day] -> [* | days]
# The number of days from 1970-01-01 to the date (month 1-12, day 1-31).
word days_from_civil
    with y m d in
        m @ 2 <= if y y @ 1 - ! end
        y @ 400 __floordiv
        with era in
            y @ era @ 400 * -
            with yoe in
                m @ 2 > if m @ 3 - else m @ 9 + end 153 * 2 + 5 / d @ + 1 -
                with doy in
                    yoe @ 365 * yoe @ 4 / + yoe @ 100 / - doy @ +
                    era @ 146097 * + 719468 -
                end
            end
        end
    end
end

#civil_from_days [* | days] -> [*, year, month | day]
# The date that many days after 1970-01-01 (before it when negative).
word civil_from_days
    719468 +
    dup 146097 __floordiv
    with z era in
        z @ era @ 146097 * -
        with doe in
            doe @ doe @ 1460 / - doe @ 36524 / + doe @ 146096 / - 365 /
            with yoe in
                doe @ yoe @ 365 * yoe @ 4 / + yoe @ 100 / - -
                with doy in
                    doy @ 5 * 2 + 153 /
                    with mp in
                        mp @ 10 < if mp @ 3 + else mp @ 9 - end
                        with m in
                            yoe @ era @ 400 * + m @ 2 <= +
                            m @
                            doy @ mp @ 153 * 2 + 5 / - 1 +
                        end
                    end
                end
            end
        end
    end
end

#weekday [* | days] -> [* | weekday]
# The day of the week of a day count from civil_from_days: 0 is Sunday,
# 6 Saturday (1970-01-01 was a Thursday, 4).
word weekday
    4 + 7 % dup 0 < if 7 + end
end

#unix>utc [* | seconds] -> [*, year, month, day, hour, minute | second]
# The UTC date and time of a Unix time.
word unix>utc
    dup 86400 __floordiv
    with t days in
        days @ civil_from_days
        t @ days @ 86400 * -
        dup 3600 / swap 3600 %
        dup 60 / swap 60 %
    end
end

#utc>unix [*, year, month, day, hour, minute | second] -> [* | seconds]
# The Unix time of a UTC date and time.
word utc>unix
    with h mi s in
        days_from_civil 86400 *
        h @ 3600 * + mi @ 60 * + s @ +
    end
end

#__time_digits [*, buf, n | width] -> [* | buf']
# Writes n (non-negative) in decimal with at least width digits (zeros in
# front) at buf; gives the address after them.
word __time_digits
    with buf n width in
        1 n @ while dup 10 >= do 10 / swap 1 + swap end drop
        width @ max
        with count in
            n @
            count @ for
                dup 10 % 48 + buf @ r@ 1 - + swap c!
                10 /
            end
            drop
            buf @ count @ +
        end
    end
end

#utc_format [*, buf | seconds] -> [*, addr | len]
# Writes the UTC time as "YYYY-MM-DD HH:MM:SS" at buf (19 bytes; a year
# past 9999 takes more digits, one before year 0 a '-' too: 32 bytes are
# always enough) and gives that text.
word utc_format
    unix>utc
    with buf y mo d h mi s in
        buf @
        y @ 0 < if dup 45 c! 1 + y @ neg else y @ end 4 __time_digits
        dup 45 c! 1 + mo @ 2 __time_digits
        dup 45 c! 1 + d @ 2 __time_digits
        dup 32 c! 1 + h @ 2 __time_digits
        dup 58 c! 1 + mi @ 2 __time_digits
        dup 58 c! 1 + s @ 2 __time_digits
        buf @ tuck -
    end
end

# The buffer utc_string writes to, in .bss.
#__time_reserve [*] -> [*]
word __time_reserve
    "time_utc_buf: resb 32" ct-output-append-bss
end
immediate compile-only
__time_reserve

#__time_utc_buf [*] -> [* | addr]
# The static 32-byte buffer utc_string writes to.
:asm __time_utc_buf {
    lea rax, [rel time_utc_buf]
    sub r12, 8
    mov [r12], rax
}
;

#utc_string [* | seconds] -> [*, addr | len]
# The UTC time as "YYYY-MM-DD HH:MM:SS", in a static buffer that the next
# call overwrites.
word utc_string
    __time_utc_buf swap utc_format
end
