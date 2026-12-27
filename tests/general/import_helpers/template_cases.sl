# Templates (template.sl): what a body can hold, needs of each kind of
# argument, numbers, makes in a template (template_O0, template_O2 and
# template_O3 run it at those levels).
import stdlib.sl
import enum.sl
import derive.sl
import template.sl

template Stack(T)
    struct Stack
        field len i64
        field cap i64
        field data ptr
    end

    #Stack.new [* | cap:int] -> [* | s:Stack]
    # An empty Stack with room for cap.
    word Stack.new
        Stack.size alloc let cap s:Stack in
            0 s.len! cap s.cap! cap 8 * alloc s.data! s
        end
    end

    #Stack.push [*, s:Stack | v:T] -> [*]
    word Stack.push
        let s:Stack v:T in
            s.data@ s.len@ 8 * + v !
            s.len@ 1 + s.len!
        end
    end

    #Stack.pop [* | s:Stack] -> [* | v:T]
    word Stack.pop
        let s:Stack in
            s.len@ 1 - s.len!
            s.data@ s.len@ 8 * + @
        end
    end

    #Stack.each [*, s:Stack | f:ptr] -> [*]
    # Calls f with each T, the first one put first.
    word Stack.each
        let s:Stack f in
            s.len@ for i in s.data@ i 8 * + @ f qcall end
        end
    end

    #Stack.push_all [*, s:Stack, a:ptr | n:int] -> [*]
    word Stack.push_all
        let s:Stack a n in
            n for i in s a i 8 * + @ Stack.push end
        end
    end

    #Stack.free [* | s:Stack] -> [*]
    word Stack.free
        let s:Stack in s.data@ s.cap@ 8 * free s Stack.size free end
    end
end

struct Point field x i32 field y i32 end
kind Meters int
enum Color red green blue end
derive eq hash for Point

make Points Stack(Point)
make Lengths Stack(Meters)
make Lengths Stack(Meters)

# (a parameter that is a number)
template Ring(T N)
    struct Ring field at int field data u64 N end
    #Ring.new [*] -> [* | r:Ring]
    word Ring.new Ring.size alloc dup Ring.size 0 memset end
    #Ring.put [*, r:Ring | v:T] -> [*]
    word Ring.put
        let r:Ring v:T in
            r r.at@ v Ring.data![]
            r.at@ 1 + N % r.at!
        end
    end
    #Ring.sum [* | r:Ring] -> [* | n:int]
    word Ring.sum let r:Ring in 0 N for i in r i Ring.data@[] + end end end
    word Ring.about "Ring N T " write_buf N puti end
end
make Three Ring(int 3)

# (needs: the argument's own word, or that of what it is over)
template Uniq(K) needs K.eq K.hash
    #Uniq.same [*, a:K | b:K] -> [* | f:flag]
    word Uniq.same
        let a:K b:K in a K.hash b K.hash == if a b K.eq else 0 end end
    end
end
make UniqPoint Uniq(Point)
make UniqInt Uniq(int)
make UniqColor Uniq(Color)
make UniqMeters Uniq(Meters)
make UniqPtr Uniq(ptr)
kind Odd int
#Odd.eq [*, a:Odd | b:Odd] -> [* | flag]
word Odd.eq 1 band swap 1 band == end
#Odd.hash [* | v:Odd] -> [* | hash]
word Odd.hash 1 band end
make UniqOdd Uniq(Odd)
template Best(T) needs T.less word Best.of let a b in a b T.less if b else a end end end end
make BestInt Best(int)

# (a make in a template)
template Pairs(K)
    make Pairs.U Uniq(K)
    make Pairs.S Stack(K)
    #Pairs.same [*, a:K, b:K | c:K] -> [* | f:flag]
    word Pairs.same let a b c in a b Pairs.U.same b c Pairs.U.same and end end
end
make IntPairs Pairs(int)

# (everything a body can hold)
template Kit(T)
    enum Kit.State idle busy end
    bits Kit.Perm read write end
    variant Kit.Val
        case num n:int
        case txt a:ptr
    end
    kind Kit.Id int
    const Kit.LIMIT 10
    global Kit.count
    extern double sqrt(double x)
    macro Kit.add (a b) `$a $b +` emit ;
    :asm Kit.nop [*] -> [*] { nop } ;
    inline :asm Kit.nop2 [*] -> [*] { nop } ;
    #Kit.loop [* | n:int] -> [* | m:int]
    word Kit.loop
        0 let n acc in
            while n 0 > do acc n + acc! n 1 - n! end
            begin acc 100 > if break end acc 1 + acc! again
            3 for i in acc i + acc! end
            n match
                [0] => acc 1 + acc!
                [_] => 0 acc!
            end
            acc 0 > if acc elif acc 0 < if 1 else 0 end
        end
    end
    #Kit.count_up [*] -> [* | n:int]
    word Kit.count_up Kit.count @ 1 + dup Kit.count swap ! end
    inline word Kit.name "Kit of T, end" write_buf end
    word Kit.state Kit.State.busy Kit.State.name write_buf Kit.LIMIT puti end
    word Kit.words &Kit.loop drop { 1 2 } drop Kit.add 3 4 end
end
make KitA Kit(int)
make KitB Kit(Meters)

word main
    4 Points.new Point.size alloc let ps p in
        p 42 Point.x! p 7 Point.y!
        ps p Points.push ps Points.pop dup Point.x@ puti " " write_buf Point.y@ puti cr
        p Point.size free ps Points.free
    end
    4 Lengths.new let s in
        s 7 as Meters Lengths.push s 8 as Meters Lengths.push
        s q( puti cr ) Lengths.each
        s Lengths.free
    end
    Three.new let r in
        5 for i in r i 1 + Three.put end
        r Three.sum puti cr Three.about cr
        r Three.size free
    end
    Point.size alloc Point.size alloc let p q in
        p 1 Point.x! p 2 Point.y! q 1 Point.x! q 2 Point.y!
        p q UniqPoint.same puti q 5 Point.y! p q UniqPoint.same puti
        p p UniqPtr.same puti p q UniqPtr.same puti
        p Point.size free q Point.size free
    end
    3 3 UniqInt.same puti 3 4 UniqInt.same puti
    Color.red Color.blue UniqColor.same puti
    4 as Meters 4 as Meters UniqMeters.same puti
    3 as Odd 5 as Odd UniqOdd.same puti cr
    3 9 BestInt.of puti 9 3 BestInt.of puti cr
    4 4 4 IntPairs.same puti 4 4 5 IntPairs.same puti cr
    10 KitA.loop puti " " write_buf KitA.name " " write_buf KitB.state KitB.words puti cr
    KitA.count_up KitA.count_up + KitB.count_up puti puti cr
    0
end
