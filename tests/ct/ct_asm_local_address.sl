import stdlib.sl
import mem.sl

# Compile-time code hands a local's address to :asm words (+!, c@, c!,
# u32@, u16!): they read and write the local, as at run time.

#bump [* | n] -> [* | n]
word bump with i in i 1 +! i 10 +! i @ end end

#bytes [*] -> [* | n]
word bytes
    0x01020304 with v in
        v c@ v 1 + c@ +              # 4 + 3
        v 0xff c!
        v u32@ +                     # + 0x010203ff
        v 2 + 0x0a0b u16!
        v @ +                        # + 0x0a0b03ff
    end
end

#ct-check [*] -> [*]
word ct-check
    5 bump 16 == static-assert
    bytes 185403397 == static-assert
end compile-only
compile-time ct-check

word main 5 bump puti cr bytes puti cr 0 end
