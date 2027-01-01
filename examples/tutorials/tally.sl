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
import dyn_arr.sl
import smap.sl
import fmt.sl
import lang/fill.sl

struct Entry
  field text str        # the first spelling (in the arena)
  field count int
end

# An entry for the line, its text copied into the arena, its count 0.
[*, pool:ptr, arena:ptr | line:str] -> [* | entry:Entry]
word new-entry
  let pool arena line:str in
    pool pool_alloc Entry{ text: arena line arena_strdup  count: 0 }
  end
end

# The line's entry: the one of its lower-case key, or a new one.
[*, map:Map(str Entry), list:List(Entry), pool:ptr, arena:ptr | line:str] -> [* | entry:Entry]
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
[* | list:List(Entry)] -> [*]
word report
  foreach let e:Entry in e.count@ e.text@ "%4d  %s\n" printf end end
end

# Counts the lines of the input and prints the report.
[*] -> [*]
word tally
  Entry.size pool_new 65536 arena_new let pool arena in
    defer pool pool_free end
    defer arena arena_free end
    16 arena arena_memory da_new_in 64 smap_new 0 4096 br_new
    let list:List(Entry) map:Map(str Entry) reader in
      defer map smap_free reader br_free end
      reader foreach trim let line:str in
        line.len 0 == if continue end
        map list pool arena line entry-for let e:Entry in 1 e.count+! end
      end end
      list report
    end
  end
end

word main
  halloc_count let before in
    tally
    halloc_count before - "heap blocks left: %d\n" printf
  end
  0
end
