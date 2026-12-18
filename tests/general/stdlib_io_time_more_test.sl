# Stdlib words no other test calls: fs.sl's mkdir_mode and read_stdin;
# io.sl's getc_buffer and ecr; fmt.sl's eprintf; log.sl's log_enabled?,
# log_msg, log_from_env and log_set_time; time.sl's nanosleep,
# sleep_seconds and time_format; tz.sl's tz_from_tzif and tz_load (a TZif
# file written here), tz_local, local_offset and unix>local (checked
# against unix>utc and the offset, whatever the machine's zone);
# process.sl's strbuf_append_shell_quoted and execve.
import stdlib.sl
import str.sl
import fs.sl
import fmt.sl
import log.sl
import time.sl
import tz.sl
import encoding.sl
import process.sl

#show [*, addr | len] -> [*]
# Prints the string and a newline.
word show write_buf cr end

#tmp-path [*, addr | len] -> [*, addr | len]
# /tmp/l2_stdlib_more_PID_NAME, a new string.
word tmp-path
    "/tmp/l2_stdlib_more_" getpid int>str str_cat "_" str_cat 2swap str_cat
end

word files
    "dir" tmp-path
    with p pn in
        p @ pn @ 448 mkdir_mode puti cr
        p @ pn @ file_mode 511 band puti cr
        p @ pn @ 448 mkdir_mode 0 < puti cr
        p @ pn @ rmdir puti cr
    end
    # the first byte through getc, then the rest of standard input
    getc getc_buffer c@ swap puti 32 putc puti cr
    read_stdin puti 32 putc 2dup show str_free
end

word errors
    42 "error %d here\n" eprintf
    "done" eputs ecr
end

#log-time-ok? [*, addr | len] -> [* | flag]
# Whether the text is "YYYY-MM-DDTHH:MM:SSZ INFO stamped\n".
word log-time-ok?
    with a n in
        n @ 34 != if 0 ret end
        a @ 4 + c@ 45 == a @ 10 + c@ 84 == and a @ 19 + c@ 90 == and
        a @ 21 + n @ 21 - "INFO stamped\n" streq and
    end
end

word logging
    1 log_set_fd
    LOG_DEBUG log_enabled? puti LOG_INFO log_enabled? puti LOG_ERROR log_enabled? puti cr
    LOG_WARN "warned" log_msg
    LOG_DEBUG "hidden" log_msg
    LOG_DEBUG log_set_level
    LOG_DEBUG log_enabled? puti cr
    LOG_DEBUG "shown" log_msg
    # (L2_LOG is not set: the level stays)
    log_from_env log_level puti cr
    LOG_INFO log_set_level
    open_pipe
    with r w in
        w @ log_set_fd 1 log_set_time
        "stamped" log_info
        0 log_set_time 1 log_set_fd
        w @ close drop
        r @ fd_read_all drop 2dup log-time-ok? puti cr str_free
        r @ close drop
    end
end

word times
    monotonic_ns
    16 alloc with ts in
        ts @ 0 ! ts @ 8 + 2000000 !
        ts @ nanosleep
        ts @ 16 free
    end
    0 sleep_seconds
    monotonic_ns swap - 2000000 >= puti cr
    "%Y-%m-%d %H:%M:%S %z" 0 3600 time_format 2dup show str_free
    "%F %T %%" 1700000000 0 time_format 2dup show str_free
end

#tzif [*] -> [*, addr | len]
# A TZif file: type 0 is +01:00 "AAA", type 1 +02:00 "BBB", one change to
# type 1 at the Unix time 1000 (69 bytes from alloc: free them).
word tzif
    "545a696600000000000000000000000000000000000000000000000000000000000000010000000200000008000003e80100000e10000000001c2001044141410042424200"
    dup 2 / alloc hex_decode drop
end

#offsets [* | tz] -> [*]
# Prints the zone's offsets at the times 0, 999, 1000 and 5000, and frees
# it.
word offsets
    dup 0 == if puti cr ret end
    with tz in
        tz @ 0 tz_offset puti 32 putc tz @ 999 tz_offset puti 32 putc
        tz @ 1000 tz_offset puti 32 putc tz @ 5000 tz_offset puti cr
        tz @ tz_free
    end
end

word zones
    tzif
    with a n in
        a @ n @ tz_from_tzif offsets
        "zone.tzif" tmp-path
        with p pn in
            p @ pn @ a @ n @ file_write puti cr
            p @ pn @ tz_load offsets
            p @ pn @ unlink drop
            p @ pn @ tz_load puti cr
        end
        a @ 4 tz_from_tzif puti cr
        a @ n @ free
    end
    tz_local dup 0 != puti cr tz_free
    1700000000
    with t in
        t @ unix>local
        t @ dup local_offset + unix>utc
        with y m d hh mm ss y2 m2 d2 hh2 mm2 ss2 in
            y @ y2 @ == m @ m2 @ == and d @ d2 @ == and
            hh @ hh2 @ == and mm @ mm2 @ == and ss @ ss2 @ == and puti cr
        end
    end
end

#argv3 [*, a, b | c] -> [* | argv]
# A NULL-terminated array of the three C strings.
word argv3
    32 alloc
    with a b c v in
        v @ a @ ! v @ 8 + b @ ! v @ 16 + c @ ! v @ 24 + 0 !
        v @
    end
end

word processes
    64 strbuf_new
    "abc" strbuf_append_shell_quoted 32 strbuf_append_char
    "a b" strbuf_append_shell_quoted 32 strbuf_append_char
    "it's" strbuf_append_shell_quoted 32 strbuf_append_char
    "" strbuf_append_shell_quoted
    dup strbuf_str show strbuf_free
    "/bin/sh" drop "-c" drop "exit 7" drop argv3
    with argv in
        fork dup 0 == if
            drop "/bin/sh" drop argv @ envp execve
            # (only when it failed)
            100 exit
        end
        wait_code puti cr
        "/nonexistent/program" drop argv @ envp execve puti cr
        argv @ 32 free
    end
end

word main files errors logging times zones processes 0 end
