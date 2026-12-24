import stdlib.sl
import except.sl

# A throw runs the defers of every scope it leaves, the latest first,
# before the catch part; try ... finally runs its finally part either way
# and throws a pending error again at its end.

#close-a [*] -> [*]
word close-a "close a" puts end
#close-b [*] -> [*]
word close-b "close b" puts end
#close-c [*] -> [*]
word close-c "close c" puts end

word leaf
    defer close-c end
    -5 throw
end

word middle
    defer close-a end
    defer close-b end
    leaf
end

word quiet
    defer close-a end
    "quiet body" puts
end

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
    # (the error 1, and one with each bit, are errors as any other)
    try try 1 throw finally "f " write_buf end catch "caught " write_buf puti cr end
    try try -1 throw finally "f " write_buf end catch "caught " write_buf puti cr end
    exc_depth puti cr
    0
end
