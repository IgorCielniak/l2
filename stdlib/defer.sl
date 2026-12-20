# defer - words run when a function ends, the most recently deferred first
#
#   func copy_file
#       ... open a ... &close_a defer
#       ... open b ... &close_b defer
#       ...
#   fend                        # runs close_b, then close_a
#
# `func NAME` starts a word with a frame of deferred words, `fend` ends it
# running them; `defer` adds a word (a pointer, as `&name` gives) to the
# innermost frame.  Frames nest, one per running func.  A `ret` out of the
# middle of a func skips its `fend`: its deferred words do not run and its
# frame stays the innermost one, so leave a func only by its end.  `defer`
# outside every func has no frame to go to.

import stdlib.sl
import gvars.sl
import hma.sl

#defer_buf [*] -> [* | addr]
# The cell holding the running funcs' frames (a cell each), the thread's.
inline word defer_buf tls TLS_DEFER + end

#defer_count [*] -> [* | addr]
# The cell counting the running funcs (the thread block's cell 24, where
# except.sl's throw reads it).
inline word defer_count tls 24 + end

macro cur_frame `defer_buf @ defer_count @ 1 - 8 * +` emit ;

macro func (name) `word $name defer_frame` emit ;
macro fend `run_defers end` emit ;

#run_defers [*] -> [*]
# Runs the current frame's deferred words, the most recently deferred first
# (like Go and Zig), then frees the frame.
word run_defers
    cur_frame @ @ dup for
        cur_frame @ over 8 * + @ call 1 -
    end drop
    cur_frame @ hfree
    defer_count dup @ 1 - !
    defer_count @ 0 == if
        defer_buf @ hfree
        defer_buf 0 !
    else
        defer_buf @ defer_count @ 8 * hrealloc
        defer_buf swap !
    end
end

#defer_frame [*] -> [*]
# Starts a frame (with no deferred words yet) for the func being entered.
word defer_frame
    # (except.sl's throw runs the frames of the funcs it leaves with it)
    tls 32 + &run_defers !
    defer_count dup @ 1 + !
    # (a cell for each running func's frame)
    defer_buf @ defer_count @ 8 * hrealloc
    defer_buf swap !
    8 halloc dup 0 !
    cur_frame swap !
end

#defer [* | word_ptr] -> [*]
# Runs the word when the innermost func ends.
word defer
    cur_frame @ dup @ 1 + !
    cur_frame @ cur_frame @ @ 1 + 8 * hrealloc cur_frame over !
    cur_frame @ @ 8 * + swap !
end
