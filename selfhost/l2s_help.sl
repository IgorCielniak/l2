# Of l2s.sl, the compiler, which imports this file in its place: --help, from
# the table of the options (stdlib/meta/options.txt).

# How much of the option (a C string) --help OPTION looks it up by:
# --NAME=VALUE's --NAME, -Wl's, -O0 to -O3 as they are, -v's levels -v,
# another short option's first two characters.
[* | opt:ptr] -> [* | n:int]
word help-name-len
    dup strlen
    let o n in
        o 1 + u8@ '-' == if
            0 while dup n < and-if o over + u8@ '=' != end do 1 + end ret
        end
        n 3 >= if o 3 "-Wl" s= if 3 ret end end
        n 3 == o 1 + u8@ 'O' == and if
            o 2 + u8@ is? ['0'..'3'] if 3 ret end
        end
        n 2 min
    end
end

# --help OPTION: what the table says of the option (a C string), on stdout,
# and exit 0; an option there is none of: an error, exit 2.
[* | opt:ptr] -> [*]
word option-help
    dup help-name-len
    let na nn in
        # (--check-memory=full has an entry of its own)
        4096 strbuf_new na dup strlen "l2s" option_help
        not if na nn "l2s" option_help else 1 end
        let sb found in
            found if 1 sb strbuf_str write-all 0 exit end
        end
        ct-tb-n @
        let s in
            "[error] --help: no option " tb-append na nn tb-append " (--help lists them)\n" tb-append
            2 ct-tb s + ct-tb-n @ s - write-all
        end
        2 exit
    end
end

# The options, on stdout, and exit 0.
[*] -> [*]
word usage
    obuf errbuf ! on 0 !
    "usage: l2s [options] [SOURCE.sl] [-- program arguments]" say
    nl
    "selfhost/l2s.sl: L2's compiler written in L2. It compiles SOURCE.sl (stdin" say
    "without one) to NASM assembly and builds the program with its own" say
    "assembler and linker (others: --backend, --linker)." say
    nl
    "An option with a / after its dashes (--/help, -/o FILE) is commented out:" say
    "ignored, with the value it takes (before --)." say
    nl
ifdef L2S_FULL_EVAL
    "Built with L2S_FULL_EVAL: compile-time code calls l2s's own words as" say
    "l2s.NAME and compiles text into the program with l2s-eval." say
    nl
endif
    1 errbuf on @ write-all
    32768 strbuf_new options_help strbuf_str let a n in 1 a 1 + n 1 - write-all end
    1 "\n" write-all
    0 exit
end
