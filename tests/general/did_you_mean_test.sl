# str.sl's nearest_in and did_you_mean, and argparse.sl's answer to a mistyped
# option.
import stdlib.sl
import str.sl
import argparse.sl

const NAMES "usage: x [--compiler PATH] [--root=DIR] (--check|--clean), build bench"

word near NAMES nearest_in "<" write_buf write_buf ">" puts end
word asked NAMES did_you_mean 2dup "<" write_buf write_buf ">" puts str_free end

word main
    "--compilr" near "--rot" near "--chek" near "biuld" near
    # (none near, two as near)
    "zzzzzz" near "" near "--cle" near "benld" near
    "--compilr=3" asked "--no" asked "bnech" asked
    "prog" "A program" ap_new
    let ap in
        ap "verbose" 'v' "says more" ap_flag drop
        ap "output" 'o' "the file" ap_option drop
        24 alloc let av in
            av "--outptu=x" drop ! ap av 1 ap_parse_args puti cr
            av "--zork" drop ! ap av 1 ap_parse_args puti cr
            av 24 free
        end
        ap ap_free
    end
    0
end
