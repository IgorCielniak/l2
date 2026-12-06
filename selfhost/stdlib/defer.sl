import stdlib.sl
import gvars.sl
import hma.sl

sized_global defer_buf   8
sized_global defer_count 8

macro cur_frame `defer_buf @ defer_count @ 1 - 8 * +` emit ;

macro func (name) `word $name defer_frame` emit ;
macro fend `run_defers end` emit ;

# defer_frame [*] -> [*]
word defer_frame
    defer_count dup @ 1 + !
    defer_buf @ 0 == if
        8 halloc
        defer_buf swap !
    end
    cur_frame 8 halloc !
end

# defer [* | word_ptr] -> [*]
word defer
    cur_frame @ dup @ 1 + !
    cur_frame @ cur_frame @ @ 1 + 8 * hrealloc cur_frame over !
    cur_frame @ @ 8 * + swap !
end

# run_defers [*] -> [*]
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
