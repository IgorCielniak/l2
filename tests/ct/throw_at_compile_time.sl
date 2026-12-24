# throw, try, catch and finally in code that runs at compile time.
import stdlib.sl
import except.sl
import gen.sl

#thr [* | err] -> [*]
word thr throw end

#deep [*, n | err] -> [*]
# Throws err from n calls, loops and return-stack cells down.
word deep
    over 0 == if thr end
    over >r 3 for over 1 - over deep end r> drop 2drop
end

# The catch part is given the error; the stacks are as at the try.
word caught
    11 22 >r
    try 33 >r 44 4 5 deep r> drop catch end
    r> + +
end
compile-only

word in-loop
    0
    5 for
        try r@ 2 % 0 == if r@ thr end 100 catch end +
    end
end
compile-only

word locals
    1 2 let a b in
        try 10 let a in a b + thr end 0 catch a! end
        a 100 * b +
    end
end
compile-only

word nested
    try
        try 1 thr catch 10 + rethrow end
        0
    catch
        5 +
    end
end
compile-only

word finallys
    0
    let n in
        try
            try 7 thr finally n 1 + n! end
        catch 10 * n + n! end
        try finally n 100 + n! end
        n
    end
end
compile-only

word messages
    try "a message" throw_msg "" catch err_msg end
end
compile-only

word codes
    try 3 "coded" err_new throw 0 catch err_code end
end
compile-only

word many
    # (more tries than there are records)
    0 1000 for try 1 thr 0 catch end + end
end
compile-only

#doubled [* | n] -> [*]
word doubled 2 * throw end

#run-word [*, ... | code] -> [*, ...]
:asm run-word {
    mov rax, [r12]
    add r12, 8
    call rax
}
;

# A word native code calls throws.
word pointer
    try 7 &doubled run-word 0 catch end
    300 for try 7 &doubled run-word 0 catch end max end
end
compile-only

#gives [*] -> [*]
word gives
    try 1 gen_yield finally 2 gen_yield end
    9 throw
end

# A generator's throw goes on from its gen_next.
word generator
    &gives gen_new
    dup gen_next drop swap
    dup gen_next drop swap
    try dup gen_next drop catch end
    swap gen_free
    + +
end
compile-only

word tries-open try exc_depth catch end exc_depth 10 * + end
compile-only

# An event handler left by an error inside its try, the error resumed: the
# try is gone.
word failing drop try "failed" ct-parser-error catch drop end end
compile-only
word resuming drop ct-recovery-resume drop end
compile-only
word resumed
    "app.*" "failing" nil ct-event-subscribe drop
    "compiler.error" "resuming" nil ct-event-subscribe drop
    try "app.one" nil ct-event-emit drop 6 thr 0 catch end
    exc_depth 10 * +
end
compile-only

#cleaned [* | cell] -> [*]
word cleaned
    let c in try 1 gen_yield finally c dup @ 1 + ! end end
end

# gen_free ends a suspended generator.
word freed
    8 alloc
    let c in
        &cleaned c gen_new_arg dup gen_next 2drop gen_free
        c @
        c 8 free
    end
end
compile-only

word checks
    caught 38 == static-assert
    in-loop 306 == static-assert
    locals 1202 == static-assert
    nested 16 == static-assert
    finallys 171 == static-assert
    codes 3 == static-assert
    many 1000 == static-assert
    pointer 14 == static-assert
    generator 12 == static-assert
    tries-open 1 == static-assert
    resumed 6 == static-assert
    freed 1 == static-assert
end
compile-only
compile-time checks

word main "ok" puts 0 end
