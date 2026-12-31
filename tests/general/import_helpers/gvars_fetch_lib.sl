import stdlib.sl
import lang/gvars.sl

private
global hidden
global open
end

word hidden-set 41 hidden! 6 open! end
word hidden-get hidden@ 1 + end
word open@ open @ 100 + end
