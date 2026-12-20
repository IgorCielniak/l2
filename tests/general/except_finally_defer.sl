import stdlib.sl
import except.sl
import defer.sl

# A throw runs the deferred words of every defer.sl func it leaves, the
# latest first, before the catch part; try ... finally runs its finally
# part either way and throws a pending error again at its end.

#close-a [*] -> [*]
word close-a "close a" puts end
#close-b [*] -> [*]
word close-b "close b" puts end
#close-c [*] -> [*]
word close-c "close c" puts end

func leaf
    &close-c defer
    -5 throw
fend

func middle
    &close-a defer
    &close-b defer
    leaf
fend

func quiet
    &close-a defer
    "quiet body" puts
fend

#guarded [*] -> [*]
word guarded
    try
        middle
    finally
        "finally after a throw" puts
    end
end

word main
    try guarded catch "caught " write_buf puti cr end
    try "no throw" puts finally "finally after the body" puts end
    # a func that ends normally inside a try runs its defers once
    try quiet 3 throw catch "caught " write_buf puti cr end
    # nested finally parts, the inner one rethrowing to the outer
    try
        try
            try 9 throw finally "inner finally" puts end
        finally
            "outer finally" puts
        end
    catch
        "caught " write_buf puti cr
    end
    exc_depth puti cr
    0
end
