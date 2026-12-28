import stdlib.sl
import dyn_arr.sl
import str.sl
import gen.sl
import containers.sl

# The one loop, foreach, over every kind of list: what it goes over is known
# from its type.

struct Person
    field age i64
    field friends List(Person)
end

make People Vec(Person)

[* | age:int] -> [* | p:Person]
word person Person.size halloc let p:Person in p.age! 2 da_new p.friends! p end end

[* | people:List(Person)] -> [* | sum:int]
word ages
    let people in
        0 let sum in people foreach let p:Person in p.age@ sum+! p.friends@ foreach Person.age@ sum+! end end end sum end
    end
end

[* | p:Person] -> [*]
word drop-person let p:Person in p.friends@ da_free p Person.size free end end

[* | n:int] -> [*]
word upto-yield for i in i gen_yield end end

# (an inline word's loops, one in the other, are read again where it is called)
[*] -> [*]
inline word pairs
    [ 1 2 ] dup foreach let a in
        &upto-yield 2 gen_new_arg dup foreach a 10 * + puti " " write_buf end gen_free
    end end arr_free
end

# A type of one's own.
struct Span
    field from i64
    field to i64
end
[* | s:Span] -> [* | n:int]
word span-len let s:Span in s.to@ s.from@ - end end
[*, s:Span | i:int] -> [* | n:int]
word span-get swap Span.from@ + end
each-with Span span-len span-get

global seen

# A global before the list is used: the list's type is still known.
[* | names:List(str)] -> [*]
word after-a-global seen 0 ! let names in names foreach nip seen @ + seen swap ! end seen @ puti cr end end

word main
    4 da_new 30 person da_push 40 person da_push let xs:List(Person) in
        5 person let kid:Person in xs 0 da_get let p:Person in p.friends@ kid da_push p.friends! end end
        xs ages puti cr
        xs foreach i in Person.age@ i + puti " " write_buf end cr
        xs foreach let p:Person in p.friends@ foreach drop-person end p.friends@ da_free p Person.size free end end
        xs da_free
    end
    "a b c" " " split let names in
        names foreach write_buf end cr
        names foreach i in i puti write_buf end cr
        names strlist_free
    end
    [ 7 8 9 ] dup foreach dup 8 == if drop continue end puti end cr arr_free
    { 4 5 6 } foreach i in i * puti " " write_buf end cr
    pairs cr
    2 People.new 1 person People.push 2 person People.push let v in
        v foreach Person.age@ puti end cr
        v foreach drop-person end
        v People.free
    end
    Span.size halloc as Span let s:Span in
        3 s.from! 6 s.to!
        s foreach puti end cr
        s foreach i in i 1 + * puti " " write_buf end cr
        s Span.size free
    end
    strlist_new "ab" strlist_push "cde" strlist_push dup after-a-global strlist_free
    0
end
