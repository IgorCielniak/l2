# log.sl: levels, logf's formats, the level and fd settings (no time, so
# the output is the same at each run).
import stdlib.sl
import log.sl
word main
    1 log_set_fd
    "hidden" log_debug "shown" log_info
    "disk" 93 "%s at %d%%" LOG_WARN logf
    "x" 1 "%s %d" LOG_DEBUG logf
    LOG_DEBUG log_set_level "now shown" log_debug
    LOG_ERROR log_set_level "no" log_warn "bad" log_error
    log_level puti cr
    0
end
