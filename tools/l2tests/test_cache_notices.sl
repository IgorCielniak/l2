# A compile that printed warnings or notes is not cached, so building the
# same program again prints them again, in the compiler under test
# (support.sl's compiler-path).
#
#   selfhost/l2s tools/l2tests/test_cache_notices.sl -o build/l2tests/test_cache_notices
#   build/l2tests/test_cache_notices

import ./tools_support.sl

test "a note is printed again"
    "notes.sl" "import stdlib.sl
word p 1 end
priority 2 word p 2 end
word main p drop 0 end
" write-scratch 2drop
    2 for
        "notes.sl --no-artifact --temp-dir c" comp ok
        err "[note] word p: using priority 2 over 0" assert-contains
    end
end

# The stack checkers' warnings count too.
test "stack check warnings are printed again"
    "fx.sl" "import stdlib.sl
word bad dup if 1 end drop end
word leaky 1 >r end
word main 1 bad drop leaky rdrop 0 end
" write-scratch 2drop
    2 for
        "fx.sl --no-artifact --check-rstack --temp-dir fx" comp
        err "warning[warning-stack-effect]: 'bad' leaves" assert-contains
        err "warning[warning-return-stack]: 'leaky'" assert-contains
    end
end
