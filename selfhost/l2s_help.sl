# Of l2s.sl, the compiler, which imports this file in its place: --help, from
# the table of the options (stdlib/meta/compiler_options.sl).

# --help OPTION: what the table says of the option (a C string), on stdout,
# and exit 0; an option there is none of: an error, exit 2.
[* | opt:ptr] -> [*]
word option-help
    dup strlen
    let a n in
        4096 strbuf_new a n "l2s" option_help if 1 swap strbuf_str write-all 0 exit end drop
        a n option_name let na nn in
            ct-tb-n @
            let s in
                "[error] --help: no option " tb-append na nn tb-append " (--help-all lists them)\n" tb-append
                2 ct-tb s + ct-tb-n @ s - write-all
            end
        end
        2 exit
    end
end

# The options of every day, or all there are, on stdout, and exit 0.
[* | all?:bool] -> [*]
word usage
    let all in
    obuf errbuf ! on 0 !
    "usage: l2s [options] [SOURCE.sl] [-- program arguments]" say
    nl
    all not if
        1 errbuf on @ write-all
        32768 strbuf_new options_help strbuf_str let a n in 1 a 1 + n 1 - write-all end
        1 "\nl2s --help-all lists the others, l2s --help OPTION tells all about one.\n" write-all
        0 exit
    end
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
    32768 strbuf_new options_help_all strbuf_str let a n in 1 a 1 + n 1 - write-all end
    1 "\n" write-all
    0 exit
    end
end
