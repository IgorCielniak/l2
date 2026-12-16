import stdlib.sl
import pq.sl

# The priority queue pops the smallest priority first, and equal priorities
# in the order they were pushed; it grows past its initial capacity.
word main
    pq_new
    dup pq_empty? puti cr
    5 50 pq_push 1 10 pq_push 3 30 pq_push 1 11 pq_push 0 0 pq_push -2 -20 pq_push
    9 90 pq_push 3 31 pq_push 1 12 pq_push 7 70 pq_push 2 20 pq_push 4 40 pq_push
    dup pq_len puti cr
    dup pq_peek swap puti 32 putc puti cr
    dup pq_pop swap puti 32 putc puti cr
    dup pq_pop swap puti 32 putc puti cr
    # Pushes between pops keep the order.
    1 13 pq_push -5 -50 pq_push
    while dup pq_empty? not do
        dup pq_pop swap puti 32 putc puti cr
    end
    dup pq_empty? puti cr
    pq_free
    0
end
