# The same private names as ns_lib_a.sl: each file's own.
import ../../../stdlib/stdlib.sl

word __h 2 end
private
    word helper 200 end
end
word b_value __h helper + end
