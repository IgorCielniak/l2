# tz.sl: POSIX TZ strings (rules with M, J and day forms, offsets with
# minutes, quoted names) and their offsets around the changes.
import stdlib.sl
import arr.sl
import tz.sl
word show
    dup 0 == if puti cr ret end
    with tz in
        [ 0 1700000000 1711846799 1711846800 1729990799 1729990800 2000000000 4102444800 -2000000000 ] with l in
            l @ arr_len upto l @ arr_data swap cells + @ tz @ swap tz_offset puti 32 putc end
            l @ arr_free
        end cr tz @ tz_free
    end
end
word main
    "CET-1CEST,M3.5.0,M10.5.0/3" tz_parse show
    "EST5EDT" tz_parse show
    "EST5EDT,M3.2.0,M11.1.0" tz_parse show
    "AEST-10AEDT,M10.1.0,M4.1.0/3" tz_parse show
    "<+0530>-5:30" tz_parse show
    "IST-5:30" tz_parse show
    "UTC0" tz_parse show
    "XYZ" tz_parse show
    "" tz_parse show
    0
end
