import ../stdlib/linux.sl

# Uses only linux.sl, none of the rest of the stdlib.  Each syscall leaves its
# return value on the stack; this test ignores them (the `#drop` lines), but
# real code should check them or at least drop them.

word main
    1
    "hello"
    syscall.write
    #drop

    1
    " world"
    3
    syscall.write.num
    syscall
    #drop

    1
    "!\n"
    syscall.write.argc
    syscall.write.num
    syscall
    #drop

    1
    "(via syscall3)\n"
    syscall.write.num
    syscall3
    #drop

    0
end

# simplest version, works without any libraries:
# 1
# "hello"
# 3
# 1
# syscall
