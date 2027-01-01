# stations - the least, mean and greatest temperature of each weather station
#
#   stations < measurements.txt
#
# A line is "STATION;TEMPERATURE", the temperature with one digit after the
# point: "Oslo;-12.3".  Prints a line for each station, sorted by name.
#
# The program of docs/tutorials/performance.md, in its fast form: nothing is
# allocated for a line, and temperatures are whole tenths.
#
#   l2 run --release examples/tutorials/stations.sl < examples/tutorials/stations.stdin

import stdlib.sl
import str.sl
import smap.sl
import float.sl
import fmt.sl
import fs.sl

# The temperatures in tenths: 12.3 is 123.
struct Station
  field min i64
  field max i64
  field sum i64
  field count i64
end

# The station's record, made when the name is new.
[*, map:ptr, name:ptr | name_len:int] -> [* | s:Station]
word station-of
  let map name:str in
    map name smap_find not if
      drop
      Station.size alloc let s:Station in
        10000 s.min!  -10000 s.max!  0 s.sum!  0 s.count!
        map name s smap_set drop
        s
      end
    end
  end
end

# "-12.3" as -123.
[*, addr:ptr | len:int] -> [* | n:int]
word tenths
  let s:str in
    0 s.len for i in
      s.ptr i + u8@ let c in
        c '0' >= c '9' <= and if 10 * c '0' - + end
      end
    end
    s.ptr u8@ '-' == if neg end
  end
end

[*, map:ptr, line:ptr | line_len:int] -> [*]
word add-line
  ';' str_cut drop let map name:str number:str in
    map name station-of
    number tenths
    let s:Station t in
      t s.min@ min s.min!
      t s.max@ max s.max!
      t s.sum+!
      1 s.count+!
    end
  end
end

[* | n:int] -> [* | float]
word tenth int>float 10.0 / end

[*, map:ptr, name:ptr | name_len:int] -> [*]
word print-station
  let map name:str in
    map name station-of let s:Station in
      name s.min@ tenth s.sum@ tenth s.count@ int>float / s.max@ tenth
      "%-12s %6.1f %6.1f %6.1f\n" printf
    end
  end
end

word main
  read_stdin if 2drop "cannot read" eputs 2 ret end
  16 smap_new let text:str map in
    text let rest:str in
      while rest.len do
        rest '\n' str_cut drop rest!
        let line:str in map line add-line end
      end
    end
    strlist_new map as Map(str Station) foreach drop strlist_push end strlist_sort let names in
      names strlist_len for i in map names i strlist_get print-station end
      names strlist_free
    end
    map as Map(str Station) foreach nip nip Station.size free end map smap_free
    text str_free
  end
  0
end
