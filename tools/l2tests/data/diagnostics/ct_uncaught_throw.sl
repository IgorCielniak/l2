# An error compile-time code throws and does not catch: at the call that
# threw it, not in except.sl.
import stdlib.sl
import except.sl

word refused dup 0 < if throw end end
compile-only

word config
    try 3 refused drop catch drop end
    "no such setting" throw_msg
end
compile-only
compile-time config

word main 0 end
