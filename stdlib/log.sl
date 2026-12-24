# log - leveled messages on stderr
#
#   LOG_DEBUG log_set_level
#   "starting" log_info                  # INFO starting
#   "disk" 93 "%s at %d%%" LOG_WARN logf  # WARN disk at 93%
#
# A message below the level (LOG_INFO at the start) is not written.  Each
# line is the level's name, a space and the message; with log_set_time 1
# the UTC time comes first (2026-12-17T08:30:00Z).  log_set_fd writes them
# somewhere else.  L2_LOG=debug (or info, warn, error, off) in the
# environment sets the level when the program calls log_from_env.

import stdlib.sl
import strbuf.sl
import fmt.sl
import time.sl

const LOG_DEBUG 0
const LOG_INFO 1
const LOG_WARN 2
const LOG_ERROR 3
const LOG_OFF 4

#__log_reserve [*] -> [*]
word __log_reserve
    "alignb 8\nlog_state: resq 3" ct-output-append-bss
end
immediate compile-only
__log_reserve

#__log_state [*] -> [* | addr:ptr]
# The level (+ 1, so that 0 is the default LOG_INFO), the descriptor (+ 1,
# 0 for stderr) and whether to write the time.
:asm __log_state [*] -> [* | addr:ptr:rax] { lea rax, [rel log_state] }
;

#log_level [*] -> [* | level:int]
# The level messages are written from.
word log_level __log_state @ dup 0 == if drop LOG_INFO else 1 - end end

#log_set_level [* | level:int] -> [*]
# Writes messages of this level and above (LOG_OFF: none).
word log_set_level 1 + __log_state swap ! end

#log_set_fd [* | fd:int] -> [*]
# Writes the messages to fd (2, stderr, at the start).
word log_set_fd 1 + __log_state 8 + swap ! end

#log_set_time [* | flag:flag] -> [*]
# Puts the UTC time before each message when flag is nonzero.
word log_set_time __log_state 16 + swap ! end

#log_from_env [*] -> [*]
# Sets the level from L2_LOG (debug, info, warn, error or off; anything
# else leaves it).
word log_from_env
    "L2_LOG" getenv not if 2drop ret end
    let a n in
        a n "debug" streq if LOG_DEBUG log_set_level ret end
        a n "info" streq if LOG_INFO log_set_level ret end
        a n "warn" streq if LOG_WARN log_set_level ret end
        a n "error" streq if LOG_ERROR log_set_level ret end
        a n "off" streq if LOG_OFF log_set_level ret end
    end
end

#log_enabled? [* | level:int] -> [* | flag:flag]
# Whether a message of this level would be written.
word log_enabled? log_level >= end

#__log_name [* | level:int] -> [*, addr:ptr | len:int]
word __log_name
    match
        [LOG_DEBUG] => "DEBUG"
        [LOG_INFO] => "INFO"
        [LOG_WARN] => "WARN"
        [_] => "ERROR"
    end
end

#__log_write [*, level:int | sb:ptr] -> [*]
# Writes the level's line with the message in sb (and frees sb).
word __log_write
    let level msg in
        64 strbuf_new
        __log_state 16 + @ if
            realtime drop 32 alloc
            let secs buf in
                buf secs utc_format
                # 2026-12-17 08:30:00 as 2026-12-17T08:30:00Z
                let ta tn in
                    ta 10 + 84 c!
                    ta tn strbuf_append 90 strbuf_append_char 32 strbuf_append_char
                end
                buf 32 free
            end
        end
        level __log_name strbuf_append 32 strbuf_append_char
        msg strbuf_str strbuf_append 10 strbuf_append_char
        __log_state 8 + @ dup 0 == if drop 2 else 1 - end
        over strbuf_str write_all ignore
        strbuf_free
        msg strbuf_free
    end
end

#log_msg [*, level:int, addr:ptr | len:int] -> [*]
# Writes the message at the level (when the level is enabled).
word log_msg
    2 pick log_enabled? not if 2drop drop ret end
    let level a n in
        level n 1 + strbuf_new a n strbuf_append __log_write
    end
end

#logf [*, args ..., fmt_addr:ptr, fmt_len:int | level:int] -> [*]
# Writes a message formatted as fmt.sl's sprintf, at the level.
word logf
    dup log_enabled? not if
        drop 2dup fmt_cells
        # drop the format and its arguments
        2 + for drop end
        ret
    end
    >r 64 strbuf_new dup >r _fmt_into r> r> swap __log_write
end

#log_debug [*, addr:ptr | len:int] -> [*]
word log_debug LOG_DEBUG -rot log_msg end

#log_info [*, addr:ptr | len:int] -> [*]
word log_info LOG_INFO -rot log_msg end

#log_warn [*, addr:ptr | len:int] -> [*]
word log_warn LOG_WARN -rot log_msg end

#log_error [*, addr:ptr | len:int] -> [*]
word log_error LOG_ERROR -rot log_msg end
