import stdlib.sl
import time.sl

# The wall clock against time(), timers around a sleep, and calendar
# conversions: known Unix times as UTC text, dates before 1970 and past
# 9999, leap years (2000 is one, 2100 is not), weekdays, and round trips
# through utc>unix and days_from_civil.

#show_time [* | seconds] -> [*]
word show_time dup puti 32 putc utc_string puts end

#show_date [* | days] -> [*]
# Prints the date and weekday of a day count.
word show_date
    dup civil_from_days
    with days y m d in
        y @ puti 45 putc m @ puti 45 putc d @ puti
        "  weekday " write_buf days @ weekday puti cr
    end
end

word main
    # the wall clock agrees with time() to a second
    realtime drop time - abs 1 <= puti cr
    realtime_ns 1000000000 / time - abs 1 <= puti cr
    realtime nip dup 0 >= swap 1000000000 < and puti cr

    # timers
    timer_start
    20 sleep_ms
    dup elapsed_ms 20 >= puti cr
    dup elapsed_us 20000 >= puti cr
    dup elapsed_ns 20000000 >= puti cr
    elapsed_ms 5000 < puti cr
    timer_start 1500 sleep_us elapsed_us 1500 >= puti cr
    # a duration below 0 (a deadline past) does not sleep
    timer_start -5 sleep_ms -1 sleep_ns elapsed_us 100000 < puti cr

    0 show_time
    -1 show_time
    86399 show_time
    86400 show_time
    951782400 show_time
    951868800 show_time
    1700000000 show_time
    2147483647 show_time
    4102444800 show_time
    253402300799 show_time
    253402300800 show_time
    -62135596800 show_time
    -62167219200 show_time
    -62167219201 show_time

    0 show_date
    -1 show_date
    11016 show_date
    2000 2 29 days_from_civil dup puti cr show_date
    2100 2 28 days_from_civil 1 + show_date
    2024 2 28 days_from_civil 1 + show_date
    1900 1 1 days_from_civil show_date
    1 1 1 days_from_civil show_date

    # round trips
    1700000000 unix>utc utc>unix puti cr
    -86401 unix>utc utc>unix puti cr
    1999 12 31 23 59 59 utc>unix dup puti cr 1 + utc_string puts
    0
    2000 for
        r@ 211 * 73 - 3 * dup civil_from_days days_from_civil != +
    end
    puti cr

    # a buffer of one's own
    32 alloc dup 1234567890 utc_format puts 32 free
    0
end
