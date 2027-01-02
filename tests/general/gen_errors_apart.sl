# A generator that waits in a defer an error of its own runs keeps that error, whatever is
# thrown until it goes on: by another generator that is given up, in another try, by a task.
import stdlib.sl
import except.sl
import gen.sl
import lang/foreach.sl

[* | n:int] -> [*]
word show puti 32 putc end

# Yields 0 while its error is on the way.
[* | err:any] -> [*]
word failing let e in defer 0 gen_yield end e throw end end

[*] -> [*]
word given-up &failing 12 gen_new_arg dup foreach let z in z show break end end gen_free end

[*] -> [*]
word alone try given-up "nothing" puts catch show cr end end

[*] -> [*]
word inside
    try
        &failing 11 gen_new_arg let g in
            defer g gen_free end
            g foreach let y in y show given-up end end
        end
    catch show cr end
end

# The next gen_next is in another try, the first one is over.
[*] -> [*]
word elsewhere
    &failing 11 gen_new_arg let g in
        try g gen_next 2drop catch drop end
        try try 5 throw catch show end g gen_next 2drop catch show cr end
        g gen_done? show
        g gen_free
    end
end

# A defer of plain code that an error runs uses such a generator.
[*] -> [*]
word plain defer given-up end 21 throw end

# The generator is freed while it waits, another one given up in its next defer.
[* | err:any] -> [*]
word two-defers let e in defer given-up "last" puts end defer 1 gen_yield end e throw end end

[*] -> [*]
word freed
    &two-defers 31 gen_new_arg let g in
        try g gen_next show as int show catch drop end
        try g gen_free "freed" puts catch show cr end
    end
end

# A defer's own error takes the place of the first.
[* | err:any] -> [*]
word replaced let e in defer 0 gen_yield 42 throw end e throw end end

[*] -> [*]
word newer
    try
        &replaced 41 gen_new_arg let g in
            defer g gen_free end
            g foreach let y in y show given-up end end
        end
    catch show cr end
end

word main
    alone inside elsewhere
    try plain catch show cr end
    freed newer
    exc_depth show cr
    0
end
