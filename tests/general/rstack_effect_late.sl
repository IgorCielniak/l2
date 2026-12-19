import stdlib.sl

# --check-rstack with an R: effect declared after the word's code
# (rstack-effect): the run-time check allows what it declares, so gpush
# passes, and wrongly, which leaves one cell where it declares two, fails.

word gpush >r end
rstack-effect gpush 0 1
word wrongly >r end
rstack-effect wrongly 0 2

word main
    5 gpush r> puti cr
    6 wrongly rdrop
    "not reached" puts
    0
end
