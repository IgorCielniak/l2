# syscall-names - a lint: a system call by its number that has a name
#
#   l2s -W syscall-names app.sl
#
# `fd buf len 3 1 syscall` and `... 1 syscall3` are `... syscall.write` of
# linux.sl.  Nothing is said of a call with another count of arguments than the
# name's, which takes other cells, nor of a number that has a name (a const).

import ../../core/core.sl
import ../../core/linux.sl as sys

[* | defs:any] -> [*]
word run
    numbered let defs names in
        defs list-length for i in
            defs i list-get let h in
                h "%int %int syscall" ct-def-find-ops let ms in
                    ms list-length for k in
                        ms k list-get let m in m 2 list-get m 1 list-get h written? if names m 0 list-get m 1 list-get " syscall" named end end
                    end
                end
                # (syscall1 and the others: the count is the macro's)
                h "%int %int _linux_swap syscall" ct-def-find-ops let ms in
                    ms list-length for k in
                        ms k list-get let m in m 3 list-get m 0 list-get h written? if names m 1 list-get m 0 list-get " syscallN" named end end
                    end
                end
            end
        end
    end
end
compile-only

[* | op:any] -> [* | value:any]
word data "data" map-get drop end
compile-only

# The number is written before the call in the word h: it is no const's, whose
# value is placed at the const, nor in a macro (as linux.sl's own).
[*, call:any, nr:any | h:any] -> [* | bool]
word written?
    let call nr h in
        nr ct-source-token nr data int>string string-equal? not if 0 ret end
        h ct-def-place "start_line" map-get drop nr line > if 0 ret end
        nr line call line > not
    end
end
compile-only

[* | op:any] -> [* | line:any]
word line "line" map-get drop end
compile-only

# The call told of, when it has a name.
[*, names:any, argc:any, nr:any | form:any] -> [*]
word named
    let names argc nr form in
        nr data int>string argc data int>string let n count in
            names n " " string-append count string-append map-get if
                "syscall-names"
                "`" form " syscall" string-equal? if count string-append " " string-append end
                n string-append form "N" count string-replace string-append "` is `" string-append
                rot string-append "` (linux.sl)" string-append
                nr ct-lint-warn
            else drop end
        end
    end
end
compile-only

# linux.sl's names by "NUMBER ARGUMENTS": syscall.NAME.num and .argc there.
[*] -> [* | map:any]
word numbered
    map-new map-new map-new ct-program-defs
    let m nums argcs defs in
        defs list-length for i in
            defs i list-get let d in
                d ct-def-name let name in
                    name "sys.syscall." string-contains? if
                        name "syscall." string-split dup list-length 1 - list-get
                        let last in
                            last ".num" string-ends-with? if nums last ".num" "" string-replace d constant map-set drop end
                            last ".argc" string-ends-with? if argcs last ".argc" "" string-replace d constant map-set drop end
                        end
                    end
                end
            end
        end
        nums map-keys let ks in
            ks list-length for i in
                ks i list-get let k in
                    argcs k map-get if
                        int>string nums k map-get drop int>string " " string-append swap string-append
                        m swap "syscall." k string-append map-set drop
                    else drop end
                end
            end
        end
        m
    end
end
compile-only

[* | h:any] -> [* | value:any]
word constant ct-def-ops 0 list-get data end
compile-only

[*] -> [*]
word plugin-init "syscall-names" "run" ct-lint-define end
compile-only
