import stdlib.sl
import errno.sl
import str.sl
import except.sl

# except.sl's try ... catch ... end: a throw ends the innermost try's body
# from any depth, with the data stack, the return stack (for counters,
# with locals) and the native stack as they were at its try; the catch
# part gets the error.  Codes and records, rethrow, a try without catch.

#check [* | n] -> [* | m]
# Throws for 3 (a record) and 4 (a code); else ten times n.
word check
    dup 3 == if "three is not allowed" throw_msg end
    dup 4 == if ENOENT neg throw end
    10 *
end

#deep [* | n] -> [*]
# Recurses n times, then throws, a with frame and a for counter on each
# level.
word deep
    let n in
        n 0 == if "bottom" throw_msg end
        2 for n 1 - deep end
    end
end

#safe-check [* | n] -> [* | m]
# check's result, or -1 when it throws (the error's message printed):
# the catch part starts with n, as at try, under the error.
word safe-check
    try
        check
    catch
        dup err_msg puts err_free drop -1
    end
end

word main
    # (the body and the catch part leave the same depth)
    6 for r@ safe-check puti cr end
    try 100 deep catch err_msg puts end
    # values pushed in the body are gone after a throw
    7 try 1 2 3 99 throw catch puti cr end puti cr
    # a try in a catch part, rethrow to the try around
    try
        try 5 throw catch "inner " write_buf puti cr 6 rethrow end
    catch
        "outer " write_buf puti cr
    end
    # a try with no catch part drops the error
    try 4 check drop end
    "dropped" puts
    # codes and records
    ENOENT neg err? puti cr
    try "rec" throw_msg catch dup err? puti cr dup err_code puti cr err_free end
    ENOENT neg ENOENT neg err_is? puti cr err_msg puts
    ENOENT neg ENOENT err_is? puti cr drop
    42 "custom" err_new dup err_code puti cr dup err_msg puts err_free
    # a record with a copy of its text
    "made " "here" str_cat let s:str in 43 s err_copy s str_free end
    dup err_code puti cr dup err_msg puts err_free
    exc_depth puti cr
    try exc_depth puti cr 2 throw catch drop exc_depth puti cr end
    0
end
