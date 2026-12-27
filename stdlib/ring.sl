# ring - the last N numbers of a series: a ring buffer that forgets the oldest
#
#   600 ring_new let cpu:Ring in
#       cpu 42 ring_add drop
#       cpu 60 ring_last let vals n in ... end    # the last 60, in one piece
#       cpu ring_free
#   end
#
# What a chart over time, an average of the last readings or a log of the last
# events needs: ring_add takes the same short time however long the series is,
# and nothing is allocated after ring_new.  ring_last gives the numbers as an
# array of cells, the oldest first, with no copy (each is kept twice, cap
# apart, so any run of them lies in one piece): it can be given to chart.sl,
# arr.sl's words or write.  For a queue that grows see deque.sl.

import stdlib.sl
import blk.sl

struct Ring
    field cap i64
    field pushed i64            # how many were pushed, all in all
    field allocator ptr         # where its memory comes from (0: blk.sl's)
end                             # (2 * cap cells follow)

#ring_new_in [*, cap:int | A:ptr] -> [* | own r:Ring]
# As ring_new, its memory from the allocator A (blk.sl; 0 is ring_new's own).
word ring_new_in
    let cap a in
        cap 1 max cap!
        a cap 16 * Ring.size + a_alloc as Ring let r:Ring in
            cap r.cap!  0 r.pushed!  a r.allocator!
            r
        end
    end
end
must-use

#ring_new [* | cap:int] -> [* | own r:Ring]
# An empty ring for the last cap cells (at least 1).
word ring_new 0 ring_new_in end
must-use

#ring_free [* | r:Ring] -> [*]
word ring_free let r:Ring in r.allocator@ r r.cap@ 16 * Ring.size + a_free end end

#ring_cap [* | r:Ring] -> [* | cap:int]
# How many cells it keeps.
word ring_cap let r:Ring in r.cap@ end end

#ring_len [* | r:Ring] -> [* | n:int]
# How many cells are in it: all that were pushed, at most its cap.
word ring_len let r:Ring in r.pushed@ r.cap@ min end end

#ring_reset [* | r:Ring] -> [* | r:Ring]
# Forgets them all.
word ring_reset let r:Ring in 0 r.pushed! r end end

#ring_add [*, r:Ring | x] -> [* | r:Ring]
# Adds a cell; a full ring forgets its oldest.
word ring_add
    let r:Ring x in
        r Ring.size + r.pushed@ r.cap@ % let vals i in
            vals i x cell!  vals i r.cap@ + x cell!
        end
        r.pushed@ 1 + r.pushed!
        r
    end
end

ifndef L2_NO_OLD_NAMES
#ring_clear [* | r:Ring] -> [*]
# ring_reset, by its older name and with the ring taken.
word ring_clear ring_reset drop end

#ring_push [*, r:Ring | x] -> [*]
# ring_add, by its older name and with the ring taken.
word ring_push ring_add drop end
endif

#ring_last [*, r:Ring | n:int] -> [*, vals:ptr | n:int]
# The last n cells, or as many as there are, the oldest first: an array that is
# good until the next push.
word ring_last
    let r:Ring n in
        n 0 max r ring_len min n!
        r Ring.size + r.pushed@ r.cap@ % r.cap@ + n - cells + n
    end
end

#ring_get [*, r:Ring | i:int] -> [* | x]
# Cell i, 0 the oldest that is kept; 0 for an i that is not there.
word ring_get
    let r:Ring i in
        r r.cap@ ring_last let vals n in i n u< if vals i cell@ else 0 end end
    end
end

#ring_newest [* | r:Ring] -> [* | x]
# The cell pushed last, 0 when there is none.
word ring_newest let r:Ring in r r ring_len 1 - ring_get end end
