# secret.sl, read in the code made of it: secret_wipe is there at every
# level where nothing reads the memory again, and secret_eq? jumps on the
# lengths and the count only, never on what it read.
#
#   tools/l2tests/run.sh tools/l2tests/test_secret.sl

import ./support.sl

const SRC "import stdlib.sl
import hma.sl
import gvars.sl
import secret.sl
sized_global key 32
#heap [*] -> [*]
word heap 32 halloc let b in b 7 ! b @ puti b 32 secret_wipe b hfree end end
#local [*] -> [*]
word local 0 with pin in 1234 pin swap ! pin @ puti pin 8 secret_wipe end end
#glob [*] -> [*]
word glob key 77 ! key @ puti key 32 secret_wipe end
word main heap local glob \"abc\" \"abd\" secret_eq? puti cr 0 end
"

#count [*, text:ptr, text_len:int, part:ptr | part_len:int] -> [* | n:int]
# How often the part is in the text.
word count
    let t tn p pn in
        0
        begin
            t tn p pn index_of let at in
                at 0 < if break end
                1 +
                t at + pn + tn at - pn - tn! t!
            end
        again
    end
end

#body [*, asm:ptr, asm_len:int, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
# The code of a word, from its label to its ret.
word body
    let a an n nn in
        a an "\n" n nn str_cat ":\n" str_cat index_of
        dup -1 > assert-true
        1 + let from in
            a from + an from -
            2dup "    ret\n" index_of nip
        end
    end
end

#jumps [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# The jumps of the code, their names one after the other.
word jumps
    lines let ls in
        64 strbuf_new
        ls strlist_len for i in
            ls i strlist_get trim
            2dup "j" starts_with? if ' ' split_char 0 strlist_get strbuf_append ' ' strbuf_append_char else 2drop end
        end
        strbuf_detach
    end
end

test-each "a wipe before the memory goes stays"
    ( "-O0" "w_" ) ( "-O1" "w_" ) ( "-O2" "w_" ) ( "-O3" "wr_" ) ( "--debug" "w_" ) ( "--fast-build" "w_" )
    let o on w wn in
        "s.sl" SRC write-scratch let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg o on args "-o" cmd_arg "s" cmd_arg run
            code 0 assert=
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg o on args "--emit-asm" cmd_arg "-o" cmd_arg "s.asm" cmd_arg run
            code 0 assert=
        end
        "s" scratch-path cmd_new run
        out "71234770\n" assert-str=
        "s.asm" read-scratch let a an in
            # (heap's, local's and glob's, called or jumped to at a word's end)
            a an "    call " w wn str_cat "secret_wipe\n" str_cat count
            a an "    jmp " w wn str_cat "secret_wipe\n" str_cat count +
            a an "    jmp  " w wn str_cat "secret_wipe\n" str_cat count + 3 assert=
            a an w wn "secret_wipe" str_cat body "    rep stosb\n" assert-contains
            a an w wn "secret_eq_3f" str_cat body jumps "jne jle jnz " assert-str=
        end
    end
end
