import stdlib.sl
import math.sl
import never.sl

# never.sl: an audio mixer whose inner words promise to take no memory, a
# logger that is vouched for, and a word handed to one that calls it.

extern long labs(long n)
trust labs no-alloc never puts

const SAMPLES 8

#clamp16 [* | n:int] -> [* | n:int]
no-alloc inline word clamp16 -32768 max 32767 min end

#mix_into [*, out:ptr, in:ptr | n:int] -> [*]
# Adds the n samples of in to out's.
word mix_into
    let out in_ n in
        n for i in
            out i 8 * + dup @ in_ i 8 * + @ + clamp16 !
        end
    end
end no-alloc never syscall

#each_sample [*, buf:ptr, n:int | f:ptr] -> [*]
# Calls f [* | sample] -> [* | sample] on each.
word each_sample
    let buf n f in
        n for i in buf i 8 * + dup @ f call ! end
    end
end
trust each_sample no-alloc never puts

#loud [* | s:int] -> [* | s:int]
word loud labs 2 * clamp16 end no-alloc

#render [* | buf:ptr] -> [*]
word render SAMPLES &loud each_sample end no-alloc never puts

word main
    { 1 -2 3 -4 5 -6 7 -8 } 8 +
    { 10 10 10 10 40000 10 10 -40000 } 8 +
    let a b in
        a b SAMPLES mix_into
        a render
        SAMPLES for i in a i 8 * + @ puti " " write_buf end cr
    end
    0
end
