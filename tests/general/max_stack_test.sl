# max_stack.sl's promises, trusts and stack-need: they hold in a build with any
# option.
import stdlib.sl
import lang/quot.sl
import except.sl
import threads.sl
import lang/max_stack.sl

trust fib max-nested 20
trust through max-stack data 128 return 256 native 512

word fib dup 2 < if ret end dup 1 - fib swap 2 - fib + end

# (each calls itself through the other)
trust even max-nested 12
trust odd max-nested 12
word even dup 0 == if drop 1 ret end 1 - odd end
word odd dup 0 == if drop 0 ret end 1 - even end

# What is called is not known.
[*, int | p:ptr] -> [* | y:any]
word through @ call end
word twice 2 * end

[* | q:ptr] -> [*]
word each_twice let q in 2 for i in i q call end end end
word show puti cr end

max-stack 8192 word early 5 fib show end
word known &show each_twice end max-stack 4096
word unknown 21 let x in 0 let cell_ in &twice cell_! x &cell_ through show end end end max-stack 4096
word guarded try 7 throw catch show end end max-stack 65536
word pair 20 even show end max-stack data 512 return 512 native 8192

[* | n:int] -> [* | sum:any]
word work
    let n in
        0 100 for i in i + end
        let total in
            defer total show end
            n fib total +
        end
    end
end max-stack 8192

word main
    early known unknown guarded pair
    &work 15 stack-need work thread_spawn_sized ignore
    dup thread_join show thread_free
    stack-need work let d r n in
        d 0 >= r 0 > and n 0 > and show
    end
    0
end
