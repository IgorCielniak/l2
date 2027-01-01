# The build script of a small project: two programs and a library,
# compiled at once by l2s, and targets for building, testing and cleaning.
#
#   l2 build examples/build_demo                  # the first target: all
#   l2 build examples/build_demo -- test          # all, then the programs run
#   l2 build examples/build_demo -- all -j 1      # one compilation at a time
#   l2 build examples/build_demo -- --list        # the targets
#   l2 build examples/build_demo -- clean
#
# `l2 build` compiles this file and runs it in its directory, with the
# arguments after --.  The compilations run in parallel (-j N, the number
# of CPUs by default); their messages come out in the order they were
# added.  all is up to date, and skipped, when no output is older than a
# source.

import stdlib.sl
import build.sl

# A compilation of a program at -O2.
[*, src:ptr, src_len:int, out:ptr | out_len:int] -> [* | c:ptr]
word program
    let sa sn oa on in
        compilation-new sa sn compilation-add-file oa on compilation-output
        2 compilation-opt
    end
end

# The two programs and the library, compiled at once: the number that
# failed.
[*] -> [* | failed:int]
word compile-all
    "build" mkdir_p if "cannot make the directory build" die end
    4 da_new
    "src/hello.sl" "build/hello" program da_push
    "src/count.sl" "build/count" program da_push
    compilation-new "lib/shapes.sl" compilation-add-file
    "build/libshapes.a" compilation-output "static" compilation-artifact da_push
    let list in
        list build-jobs compilation-run-all
        list da_len for i in
            list i da_get
            let c in
                c compilation-ok? if
                    "built " write_buf c compilation-artifact-path path_base write_buf
                    " in " write_buf c compilation-ms int>str write_buf " ms" puts
                end
                c compilation-free
            end
        end
        list da_free
    end
end

# The shell command's output is the text.
[*, cmd:ptr, cmd_len:int, want:ptr | want_len:int] -> [* | ok:bool]
word expect
    let ca cn wa wn in
        ca cn shell_output
        let oa on code in
            code 0 == oa on wa wn streq and
            dup not if "unexpected output of " ca cn str_cat ": " str_cat oa on str_cat eputs end
            oa on str_free
        end
    end
end

# Runs the programs: 0 when their output is right.
[*] -> [* | code:bool]
word run-tests
    "build/hello" "Hello, world!\n" expect
    "build/hello ann bo" "Hello, ann!\nHello, bo!\n" expect and
    "build/count 2" "1\n2\nHello, counter!\n" expect and
    dup if "tests passed" puts end
    not
end

word main
    targets-new
    "all" q( compile-all ) target-add
    "src/*.sl" build-glob target-inputs "lib/*.sl" build-glob target-inputs
    "build/hello" target-output "build/count" target-output "build/libshapes.a" target-output
    "test" q( run-tests ) target-add "all" target-dep
    "clean" q( "build" rm_tree as int ) target-add
    targets-main
end
