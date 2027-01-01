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
import fmt.sl

# A compilation of a program at -O2.
[*, src:str | out:str] -> [* | c:ptr]
word program
    let src:str out:str in
        compilation-new src compilation-add-file out compilation-output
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
        list foreach
            let c in
                c compilation-ok? if
                    c compilation-artifact-path path_base c compilation-ms "built %s in %d ms\n" printf
                end
                c compilation-free
            end
        end
        list da_free
    end
end

# The shell command's output is the text.
[*, cmd:str | want:str] -> [* | ok:bool]
word expect
    let cmd:str want:str in
        cmd shell_output
        let out:str code in
            defer out str_free end
            code 0 == out want streq and
            dup not if cmd out "unexpected output of %s: %s\n" eprintf end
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
