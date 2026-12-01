# flags: --lint
import stdlib.sl

#takes_c [* | s:cstr] -> [* | n:int]
word takes_c drop 0 end

word forever forever end
word dead 1 ret 2 end
word noop dup drop swap swap end
word conds 0 if 1 end while 1 do break end 3 for end end
word typed "abc" takes_c drop end
word never 5 end
word stops 1 die 3 end

#main [*] -> [* | a, b]
word main forever dead noop conds typed stops 300 exit 256 end
