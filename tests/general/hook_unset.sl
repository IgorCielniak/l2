import stdlib.sl
import lang/hook.sl

# A hook without a handler ends the program with a line that names it; so does
# one that got its first handler back.

[* | code:int] -> [*]
hook on-error

[* | code:int] -> [*]
word show puti cr end

word main
    &show is on-error
    5 on-error
    &on-error.default is on-error
    6 on-error
    0
end
