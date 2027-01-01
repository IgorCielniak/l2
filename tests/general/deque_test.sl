import stdlib.sl
import deque.sl

# The ring-buffer deque: pushes and pops at both ends, indexing, growth
# while the contents wrap around the buffer end, iteration, clear, and
# popping an empty deque.

[* | int] -> [*]
word show puti 32 putc end

# Prints the length and the elements, front to back.
[* | dq:ptr] -> [* | dq:ptr]
word dump_dq
    dup dq_len puti ": " write_buf
    dup as Queue(int) foreach show end cr
end

word main
    2 dq_new
    dup dq_empty? puti cr                       # 1
    dup dq_cap puti cr                         # 8
    1 dq_push_back 2 dq_push_back 0 dq_push_front -1 dq_push_front
    dump_dq                                    # 4: -1 0 1 2
    dup dq_front puti 32 putc dup dq_back puti cr      # -1 2
    dup 2 dq_get puti cr                       # 1
    dup 2 100 dq_set_at dump_dq                # 4: -1 0 100 2
    dq_pop_front puti cr                       # -1
    dq_pop_back puti cr                        # 2
    dump_dq                                    # 2: 0 100
    # wrap around: push at the front past index 0, then grow
    10 dq_push_front 11 dq_push_front 12 dq_push_front
    20 dq_push_back 21 dq_push_back 22 dq_push_back
    dump_dq                                    # 8: 12 11 10 0 100 20 21 22
    dup dq_cap puti cr                         # 8: full, not grown yet
    13 dq_push_front 23 dq_push_back
    dump_dq                                    # 10: 13 12 11 10 0 100 20 21 22 23
    dup dq_cap puti cr                         # 16
    # a queue: push back, pop front, many times (the buffer is reused)
    0 while dup 1000 < do
        swap over dq_push_back dq_pop_front drop swap 1 +
    end drop
    dump_dq                                    # 10: 990 .. 999
    dup dq_cap puti cr                         # 16
    # a stack at the front: 100 pushes grow the buffer to 128
    0 while dup 100 < do swap over dq_push_front swap 1 + end drop
    dup dq_len puti 32 putc dup dq_cap puti 32 putc
    dup dq_front puti 32 putc dup dq_back puti cr      # 110 128 99 999
    0 over as Queue(int) foreach + end puti cr                  # 4950 + 9945
    dq_clear dump_dq                           # 0:
    dq_pop_front puti 32 putc dq_pop_back puti cr      # 0 0
    7 dq_push_front dump_dq                    # 1: 7
    dq_free
    0
end
