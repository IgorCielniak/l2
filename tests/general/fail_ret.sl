# fail-ret and ?ret: a word left with an error on top and zeros for its other
# results, wherever it is and whatever lies on the stack; without
# on_failure.sl too (tests/general/on_failure.sl has it with one).
import stdlib.sl
import errno.sl
import except.sl
import lang/quot.sl

[*, a:int, b:int | err:Err] -> [*]
word show3 as int let a b err in a puti " " write_buf b puti " " write_buf err puti cr end end

# ---- fail-ret ----

# With fewer values than the word leaves, as many, and more.
[* | n:int] -> [*, a:int, b:int | err:Err]
word three
    let n in
        n 0 == if ENOENT fail-ret end
        n 1 == if 7 -5 fail-ret end
        n 2 == if 7 8 0 fail-ret end
        n 3 == if 7 8 9 10 11 ENOSPC fail-ret end
        n n 10 * 0
    end
end

# The error of an input is under no other value.
[*, a:int | err:Err] -> [*, b:int | err:Err]
word passed dup if fail-ret end drop 1 + 0 end

# The word's other way out leaves its value: nothing after fail-ret is asked for.
[* | n:int] -> [* | err:any]
word chosen dup 5 < if 10 * else drop EPERM fail-ret end end

# In loops and frames: their cells are dropped.
[* | n:int] -> [* | err:Err]
word deep
    let n in
        defer "left" puts end
        3 for i in
            2 for k in
                i 10 * k + n == if 1 2 3 ENOSPC fail-ret end
            end
        end
    end
    0
end

# ---- ?ret ----

[*, n:int | err:int] -> [*, n:int | err:Err]
word gives as Err end noinline

# At a word's start, after others' values, and twice.
[*, a:int, ea:int, b:int | eb:int] -> [*, a:int, b:int | err:Err]
word both
    let a ea b eb in
        100 a ea gives ?ret 200 b eb gives ?ret
        let x a y b in a x + b y + 0 end
    end
end

# A word that leaves only the error.
[* | err:int] -> [* | err:Err]
word only 5 swap gives ?ret drop 0 end

# Nothing but the inputs is under it: they go too.
[*, a:int, b:int, c:int | err:int] -> [*, r:int | err:Err]
word sum gives ?ret + + 0 end

# In a match, a loop, a let in a let, and with defers.
[* | n:int] -> [*, r:int | err:Err]
word places
    defer "<word>" write_buf end
    1 let n sum in
        defer "<let>" write_buf end
        n match
            [0] => 10 0 gives ?ret sum!
            [1] => 10 -11 gives ?ret sum!
            [2..3] =>
                4 for i in
                    i let k in
                        defer "<" write_buf k puti ">" write_buf end
                        k n == if k -12 gives ?ret drop end
                        k sum+!
                    end
                end
            [4] => 9 >r 4 -13 gives r> drop ?ret drop
            [5] => begin 5 -14 gives ?ret drop again
            [_] => try 1 throw catch drop end 6 n gives ?ret drop
        end
        sum 0
    end
end

# In a quotation it leaves the quotation.
[*, n:int | q:(int -> int Err)] -> [*, r:int | err:Err]
word runs qcall end

[* | n:int] -> [*, r:int | err:Err]
word quoted
    let n in
        1 n q( let n in 4 n gives ?ret n + 0 end ) runs
        # (it has no effect above it: what its value is then, nothing says)
        let one r err in err if one err ret end r one + 0 end
    end
end

# An inline word is left, not its caller.
[* | n:int] -> [*, r:int | err:Err]
inline word half let n in 1 2 3 n n 2 % gives ?ret let a b c n in n 2 / 0 end end end

[* | n:int] -> [*, r:int, s:int | err:Err]
word halves
    let n in
        50 n half let fifty r err in err if fifty 0 err ret end r end
        half ?ret 1000 swap 0
    end
end

[* | n:int] -> [* | r:int]
word half_or let n in 7 n half if drop n neg end + end end

# Without an effect above them, the word's depth is the same at each way out.
inline word plain let n in n n gives ?ret 0 end end

# ---- At compile time ----

[* | n:int] -> [* | res:any]
word ct-half dup 2 % if drop EINVAL fail-ret end 2 / end
compile-only

[*, n:int | err:int] -> [*, a:any, b:any | err:Err]
word ct-two
    as Err let n err in
        1 2 3 err ?ret drop drop drop
        n 1 == if 5 6 7 8 EINTR fail-ret end
        n 2 == if EINTR fail-ret end
        n 9 0
    end
end
compile-only

word ct-check
    8 ct-half 4 == 7 ct-half -22 == and not if "fail-ret at compile time" ct-parser-error end
    44 3 0 ct-two 0 == swap 9 == and swap 3 == and swap 44 == and not if "?ret of 0 at compile time" ct-parser-error end
    44 3 -6 ct-two -6 == swap 0 == and swap 0 == and swap 44 == and not if "?ret at compile time" ct-parser-error end
    44 1 0 ct-two -4 == swap 0 == and swap 0 == and swap 44 == and not if "fail-ret over values at compile time" ct-parser-error end
    44 2 0 ct-two -4 == swap 0 == and swap 0 == and swap 44 == and not if "fail-ret under values at compile time" ct-parser-error end
end
compile-only
compile-time ct-check

word main
    # (a value under all of them, which stays)
    1234
    5 for i in i three show3 end
    5 0 as Err passed as int puti " " write_buf puti cr
    5 -9 as Err passed as int puti " " write_buf puti cr
    3 chosen as int puti cr 9 chosen as int puti cr
    11 deep as int puti cr 5 deep as int puti cr
    1 0 2 0 both show3 1 -3 2 0 both show3 1 0 2 -4 both show3 1 -3 2 -4 both show3
    0 only as int puti " " write_buf -8 only as int puti cr
    1 2 3 0 sum as int puti " " write_buf puti " " write_buf 1 2 3 -2 sum as int puti " " write_buf puti cr
    7 for i in i places as int puti " " write_buf puti cr end
    -20 places as int puti " " write_buf puti cr
    0 quoted as int puti " " write_buf puti cr -6 quoted as int puti " " write_buf puti cr
    8 halves show3 6 halves show3 5 halves show3
    8 half_or puti " " write_buf 5 half_or puti cr
    0 plain puti " " write_buf puti " " write_buf -3 plain as int puti drop cr
    &both let f in 1 0 2 -4 f call show3 end
    puti cr
    0
end
