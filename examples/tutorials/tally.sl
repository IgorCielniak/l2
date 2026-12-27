# tally - counts the distinct lines of its input, ignoring case
#
# Prints each distinct line once, spelled as it was first seen, in the
# order first seen, with the number of times it came (in any case).  At
# the end it checks that every heap block it took was given back.
#
# The program of docs/tutorials/memory.md.  Its memory:
#
#   - the entries are objects of one size, from a pool;
#   - the list of entries is a dyn_arr whose memory is an arena's;
#   - the first spellings are copies in the same arena;
#   - each line's lower-case key is made in an arena-scope, scratch memory
#     that is gone when the line is done;
#   - the map from keys to entries keeps its own copies of the keys, on
#     hma.sl's heap, freed with the map.
#
#   l2 run examples/tutorials/tally.sl < examples/tutorials/tally.stdin

import stdlib.sl
import str.sl
import bufio.sl
import arena.sl
import pool.sl
import blk.sl
import dyn_arr.sl
import smap.sl

struct Entry
  field text ptr        # the first spelling (in the arena)
  field len u32
  field count u32
end

# An entry for the line, its text copied into the arena, its count 0.
[*, pool:ptr, arena:ptr, addr:ptr | len:int] -> [* | entry:ptr]
word new-entry
  let pool arena s:str in
    pool pool_alloc
    let e in
      arena s arena_strdup
      e swap Entry.len!
      e swap Entry.text!
      e 0 Entry.count!
      e
    end
  end
end

# The line's entry: the one of its lower-case key, or a new one.
[*, map:ptr, list:ptr, pool:ptr, arena:ptr, addr:ptr | len:int] -> [* | entry:any]
word entry-for
  let map list pool arena line:str in
    arena-scope
      arena_current line arena_strdup to_lower!
      let key:str in
        map key smap_find if ret end
        drop
        pool arena line new-entry
        let e in
          list e da_push drop
          map key e smap_set drop
          e
        end
      end
    end
  end
end

# Each entry: its count and its first spelling.
[* | list:ptr] -> [*]
word report
  let list in
    list da_len for i in
      list i da_get
      let e in
        e Entry.count@ int>str 4 32 pad_left 2dup write_buf str_free
        "  " write_buf
        e Entry.text@ e Entry.len@ puts
      end
    end
  end
end

word main
  halloc_count
  Entry.size pool_new
  65536 arena_new
  let before pool arena in
    arena arena_allocator
    let A in
      16 A da_new_in
      64 smap_new
      let list map in
        0 4096 br_new
        let reader in
          while reader br_line do
            trim
            let line:str in
              line.len 0 == if continue end
              map list pool arena line entry-for
              dup Entry.count@ 1 + Entry.count!
            end
          end
          2drop
          reader br_free
        end
        list report
        map smap_free
        list da_free
      end
      A allocator_free
    end
    arena arena_free
    pool pool_free
    halloc_count before - "heap blocks left: " write_buf puti cr
  end
  0
end
