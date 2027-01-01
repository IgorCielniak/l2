# ring.sl, strs.sl, scan.sl and users.sl
import stdlib.sl
import str.sl
import ring.sl
import strs.sl
import scan.sl
import users.sl
import arena.sl

[* | sl:List(str)] -> [*]
word show
    let sl:List(str) in sl foreach "<" write_buf write_buf ">" write_buf end " " write_buf sl strlist_len puti cr end
end

[*, vals:ptr | n:int] -> [*]
word show-cells let vals n in n for i in vals i cell@ puti " " write_buf end cr end end

word rings
    3 ring_new let r:Ring in
        r 5 ring_last show-cells
        r ring_newest puti cr
        5 for i in r i 10 * ring_add  2 ring_last show-cells end
        r 99 ring_last show-cells
        r 0 ring_get puti " " write_buf r 2 ring_get puti " " write_buf r 3 ring_get puti " " write_buf r -1 ring_get puti cr
        r ring_len puti r ring_cap puti r ring_newest puti cr
        r ring_reset ring_len puti cr
        r 7 ring_add 3 ring_last show-cells
        r ring_free
    end
    0 ring_new let r:Ring in r 1 ring_add 2 ring_add 9 ring_last show-cells r ring_free end
end

word lists
    strs_new "one" strs_push_copy "tw" "o" str_cat strs_push_own "three" strs_push_copy let sl in
        sl show
        sl 1 "second" strs_set_copy  sl 0 "fir" "st" str_cat strs_set_own  sl show
        sl 0 sl 0 strlist_get strs_set_copy sl 0 strlist_get puts
        sl 1 strs_take_at rot drop let s:str in s puts s str_free end  sl show
        sl 7 strs_take_at rot drop puti cr drop
        sl 0 strs_remove_at 5 strs_remove_at -1 strs_remove_at show
        sl strs_copy let other in
            sl strs_reset show
            sl "b" strs_push_copy "a" strs_push_copy strlist_sort sl!  sl show
            other show other strs_free
        end
        sl strs_free
    end
    # (the strings of a text that goes)
    "x,y,," str_copy let text:str in
        text "," split strs_own let sl in text.ptr 'z' u8! sl show text str_free sl show sl strs_free end
    end
    1024 arena_new let a in
        a arena_allocator let from in
            from strs_new_in "in an" strs_push_copy "arena" strs_push_copy let sl in sl 0 strs_remove_at show sl strs_free end
            from allocator_free
        end
        a arena_free
    end
end

word scans
    "  cpu0\t1200 -7kB +3 x\nnext" let s:str in
        s scan_word s! puts
        s scan_int puti s! " " write_buf puti cr
        s scan_int puti s! " " write_buf puti cr
        s scan_word s! puts
        s scan_int puti s! " " write_buf puti cr
        s scan_int puti s! " " write_buf puti cr
        s scan_space puts
    end
    "" scan_word let a:str b:str in a.len puti b.len puti cr end
    "  " scan_int puti puti cr 2drop
    "- 5" scan_int puti puts puti cr
    "a b c d" 2 scan_skip puts "a" 5 scan_skip puti cr drop  "a b" 9000000000000000000 scan_skip puti cr drop
    "one\r\ntwo" scan_line 2swap puts scan_line puti drop puts
    "key = value" "=:" scan_until puts puts
    "none" "=:" scan_until puti drop puts
end

word names
    "root:x:0:0::/:/bin/sh\nbad\nada:x:1000:7::/home/ada:/bin/sh\nempty:x::" let t:str in
        t 1000 id_name puti " " write_buf puts
        t 0 id_name puti " " write_buf puts
        t 7 id_name puti puti cr drop
        t "ada" name_id puti " " write_buf puti cr
        t "ad" name_id puti puti cr
        t "empty" name_id puti puti cr
    end
    -5 user_name 2dup puts str_free
    -6 group_name 2dup puts str_free
    "no such user:" user_id puti puti cr
end

word main rings lists scans names 0 end
