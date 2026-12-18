# eval_support - what test_c_frontend.sl and test_eval_parity.sl share:
# the eval host, an L2 program that runs a program's file through libl2's
# eval_file (the target's shared library), then its main (the HOST of
# tools/eval_parity.py, which stays as a tool of its own)
#
#   import ./eval_support.sl
#
#   before-all eval-host-prebuild end        # once, in the runner
#   test "runs a file"
#       eval-host cmd_new "prog.sl" scratch-path cmd_arg eval-env run
#       out "5\n" assert-str=
#   end

import ./support.sl
import gvars.sl

global __eh_exe
global __eh_exen
global __eh_log
global __eh_logn

#eval-host-source [*] -> [*, addr | len]
# The host program's source.
word eval-host-source
    "extern eval 2 0
extern eval_file 2 0
extern l2_eval_last_failed 0 1
extern l2_eval_program_mode 1 0
import stdlib.sl

# eval-host PATH: runs the program in PATH with eval_file (the compiler's
# eval, running code as a compiled program would: a string literal is its
# address and length; in program mode, so its compile-time output goes to
# stderr and its data starts as declared), then its main.  Exits 1 when an
# eval failed, else as a compiled program does: with the value main (or
# `exit`) left on top, 0 when it left none.  The program sees no
# arguments, as test.py runs it: argv starts one cell later (its argv[0]
# is PATH) and argc is one less, so envp, which follows argv, stays where
# it is.
:asm hide-args {
    add qword [rel sys_argv], 8
    dec qword [rel sys_argc]
} ;

word main
    1 l2_eval_program_mode
    depth >r
    1 argv@ hide-args dup strlen eval_file
    l2_eval_last_failed if
        rdrop 1
    else
        \"main\" eval
        l2_eval_last_failed if
            rdrop 1
        else
            depth r> > if else 0 end
        end
    end
end
"
end

#eval-host-prebuild [*] -> [*]
# Builds the host in the scratch directory with the compiler under test,
# linked with the target's libl2.so (not .a: eval'd code finds libl2's
# functions, eval, l2_compile, ..., with dlsym, as a program linking libl2
# does) and libc.  Its path is kept, or the build's output when it failed.
# It fails no test (before-all calls it in the runner): eval-host does.
word eval-host-prebuild
    __eh_exe @ if ret end
    l2c-path exists? not lib-so exists? not or if ret end
    "eval_host.sl" eval-host-source write-scratch
    with p pn in
        "eval_host" scratch-path
        with e en in
            l2c p @ pn @ cmd_arg "-o" cmd_arg e @ en @ cmd_arg "--no-cache" cmd_arg
            "-l" cmd_arg lib-so cmd_arg "-l" cmd_arg "c" cmd_arg run
            code 0 == if
                e @ en @ __eh_exen swap ! __eh_exe swap !
            else
                out+err __eh_logn swap ! __eh_log swap !
            end
        end
    end
end

#eval-host [*] -> [*, addr | len]
# The built host's path (built now unless eval-host-prebuild did).  The
# test is skipped (fails under L2_REQUIRE_TARGET=1) when the compiler or
# the library is not built, and fails when the host does not build.
word eval-host
    l2c-path "the compiler under test (L2C, or tools/build_l2_lib.sh)" require
    lib-so "the target's eval library (tools/build_l2_lib.sh)" require
    eval-host-prebuild
    __eh_exe @ 0 == if
        "the eval host did not build:\n" __eh_log @ __eh_logn @ str_cat fail-test
    end
    __eh_exe @ __eh_exen @
end

#eval-env [* | cmd] -> [* | cmd]
# The environment the host runs with: LD_LIBRARY_PATH is the build
# directory (a program that loads libl2 by name finds the checkout's).
word eval-env
    "LD_LIBRARY_PATH" "build" root-path cmd_env
end
