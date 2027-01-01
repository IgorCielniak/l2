# The library's variables of a session (see l2s_vars.sl).

var lib-ready                   # the session is made
var st-tab:NameAt:NameAt                      # the labels earlier evals placed: a hash
var st-n                        # table of NameAts
var st-cap
var ev-seq                      # the evals compiled (their run labels)
var ev-a                        # the text being compiled and its name
var ev-n
var ev-fname
var ev-flen
var m-nstrings
var m-nflt                      # the float literals before the text (theirs assembled before)
var m-nbss
var m-on
var m-ctdata
var m-ctbss
var m-ctpre
var m-nrefs
var m-ncalls
var m-nalias
var base-ndefs                  # the defines an eval starts with
var syscall-put                 # the syscall word's code is placed
var thunk-lo                    # the lowest thunk (0: none yet)
var ev-base                     # the cells ev-base-cell made (0: none yet)
var ev-prog-stack               # the program's data stack's bottom (ev-args)
