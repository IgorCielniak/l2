# The words of selfhost/l2s.sl that pass at once over the tokens that change
# nothing (alias-dull-end), against its plain words (alias-next), on random
# texts that end right before a page that cannot be read (test_selfhost).
#
#   selfhost/l2s tools/l2tests/names_scan.sl -o /tmp/names_scan && /tmp/names_scan

import ../../selfhost/l2s.sl
import rand.sl
import short_circuit.sl

global sc-rng
global sc-page      # the page before the one that cannot be read
global sc-text      # the text built, at its start
global sc-len

word sc-rnd sc-rng @ swap rng_below end

#sc-put [*, addr:ptr | n:int] -> [*]
word sc-put
    let a n in
        sc-len @ n + 4096 <= if sc-page @ sc-len @ + a n memcpy 2drop n sc-len+! end
    end
end

#sc-piece [*] -> [*]
word sc-piece
    34 sc-rnd match
        [0] => "\n" [1] => "\n    " [2] => "\t" [3] => " # only private __a word bb\n" [4] => "\"a string __a bb\"" [5] => "\"open"
        [6] => "[* | bb]" [7] => "\nprivate\n" [8] => "\nend\n" [9] => "(" [10] => ")" [11] => "{ mov rax, [rel a] } ;" [12] => "[]"
        [13] => "'" [14] => "\nword a " [15] => "\nstruct S\n  field a int\nend\n" [16] => "\n#" [17] => "`&bb`" [18] => "\\`"
        [19] => "a" [20] => "bb " [21] => "__a " [22] => "a_name_of_16_byt " [23] => "&__a " [24] => "S.f[] " [25] => "é "
        [26] => "__a_name_of_more_than_32_bytes_x " [27] => "a.b.c " [28] => ">bb " [29] => "* " [30] => "[" [31] => "]"
        [_] => 255 sc-rnd 1 + sc-text @ swap u8! sc-text @ 1
    end
    sc-put
end

#sc-plain-end [*, stops:ptr, p:ptr, e:ptr | line?:flag] -> [* | p':ptr]
# What alias-dull-end does, a token at a time.
word sc-plain-end
    let stops p e line in
        begin
            p e alias-next
            let s t nm in
                s e >= if e ret end
                line if s 1 - u8@ '\n' == if s ret end end
                nm if
                    char-classes s u8@ + u8@ '0' != stops s u8@ + u8@ or if s ret end
                else
                    s u8@ single? not if s ret end
                end
                t p!
            end
        again
    end
end

#sc-check [*, stops:ptr, p:ptr, e:ptr | line?:flag] -> [*]
# Both come to the same token.
word sc-check
    let stops p e line in
        stops char-classes p e line alias-dull-end e alias-next
        stops p e line sc-plain-end e alias-next
        let s t nm s2 t2 nm2 in
            s s2 != t t2 != or nm nm2 != or if
                "not the same token in:" puts p e over - puts 1 exit
            end
        end
    end
end

priority 1
word main
    heap-init ct-init obuf code ! pool-free pool ! src-free srcbuf ! cs-free cs-base ! nseps -1 !
    0 8192 3 0x22 -1 0 syscall.mmap sc-page!
    sc-page @ 4096 + 4096 0 syscall.mprotect drop
    16 halloc sc-text!
    RNG_SIZE halloc 1 xs64_init sc-rng!
    # (the first use of the marks is this: an aliased cimport may come before
    # any file's names are looked for)
    "c" alias-len swap ! alias swap !
    "bb" 0 add-aname ns-alias-all
    "int bb" over + ns-rename-text over - "int c.bb" s= not if
        "an aliased text alone" puts 1 exit
    end
    200000 for
        0 sc-len!
        30 sc-rnd for sc-piece end
        # (moved to the page's end)
        sc-page @ 4096 + sc-len @ - sc-page @ sc-len @ memmove
        sc-page @ 4096 + dup sc-len @ -
        let e p in
            p e < and-if p u8@ '\n' == end if 1 p+! end
            p sc-page @ > if
                alias-stops p e 1 sc-check
                sc-rng @ rng_next sc-rng @ rng_next alias-stops-set p e 0 sc-check
            end
        end
    end
    "same" puts
    0 exit
end
