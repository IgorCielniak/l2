# The typed containers (containers.sl): every word, of elements that are
# numbers and of structs with a hash, an order and an equality of their own
# (containers_O0, containers_O2 and containers_O3 run it at those levels).
import stdlib.sl
import derive.sl
import enum.sl
import containers.sl

struct Point field x i32 field y i32 end derive eq hash
#Point.less [*, a:Point | b:Point] -> [* | flag:flag]
word Point.less Point.x@ swap Point.x@ swap < end
enum Color red green blue end

make Ints Vec(int)
make Points Vec(Point)
make Line Queue(int)
make Ages Map(int int)
make Paint Map(Color Point)
make Grid Map(Point int)
make Names StrMap(int)
make Nums Set(int)
make Seen Set(Point)
make Least PriorityQueue(int)
make Jobs PriorityQueue(Point)

#point [*, x:int | y:int] -> [* | p:Point]
word point
    let x y in
        Point.size alloc let p:Point in x p.x! y p.y! p end
    end
end

#point-free [* | p:Point] -> [*]
word point-free Point.size free end

#sp [*] -> [*]
word sp " " write_buf end

#ints-show [* | v:Ints] -> [*]
word ints-show Ints.foreach puti sp end cr end

#bad [*, what:str | flag:flag] -> [*]
word bad not if write_buf " failed" puts else 2drop end end

#vecs [*] -> [*]
word vecs
    2 Ints.new dup Ints.empty? puti sp
    5 Ints.push 6 Ints.push 7 Ints.push 8 Ints.push let v in
        v Ints.len puti sp v 1 Ints.get puti sp v 9 -1 Ints.get_or puti sp v Ints.last puti sp v Ints.data @ puti cr
        v Ints.pop puti sp drop
        v 1 50 Ints.set_at
        v 0 4 Ints.insert v!
        v ints-show
        v 1 Ints.remove puti sp v! v 0 Ints.swap_remove puti cr v!
        v ints-show
        v Ints.clone let w in
            v w Ints.extend v!
            v Ints.reverse ints-show
            w Ints.free
        end
        v q( swap - ) Ints.sort_by ints-show
        v 1 3 Ints.slice dup ints-show Ints.free
        v q( 10 > ) Ints.filter dup ints-show Ints.free
        v 2 Ints.truncate ints-show
        v 100 Ints.reserve v!
        v Ints.foreach i in i puti ":" write_buf puti sp end cr
        0 v q( + ) Ints.each puti cr
        v Ints.clear Ints.len puti cr
        v Ints.free
    end
    1 Points.new 3 4 point Points.push 5 6 point Points.push let v in
        v Points.foreach dup Point.x@ puti sp point-free end cr
        v Points.free
    end
end

#queues [*] -> [*]
word queues
    2 Line.new 1 Line.push 2 Line.push 3 Line.push 0 Line.push_front let l in
        l Line.len puti sp l Line.front puti sp l Line.back puti sp l 1 Line.get puti sp
        l 1 9 Line.set_at
        l Line.pop puti sp Line.pop puti sp Line.pop_back puti cr drop
        l q( puti sp ) Line.each l Line.empty? puti sp l Line.clear Line.empty? puti cr
        l Line.free
    end
end

#maps [*] -> [*]
word maps
    8 Ages.new 1 10 Ages.set 2 20 Ages.set 1 11 Ages.set let m in
        m Ages.len puti sp m 1 Ages.find puti puti sp m 5 Ages.find puti puti sp
        m 2 -1 Ages.get_or puti sp m 3 -1 Ages.get_or puti sp
        m 2 Ages.contains? puti m 2 Ages.remove puti drop m 2 Ages.contains? puti m 2 Ages.remove puti drop sp
        m q( swap puti ":" write_buf puti sp ) Ages.each
        m Ages.clear Ages.empty? puti cr
        m Ages.free
    end
    8 Paint.new let m in
        1 2 point let p in
            m Color.blue p Paint.set m!
            m Color.blue Paint.find puti Point.y@ puti m Color.red Paint.contains? puti cr
            p point-free
        end
        m Paint.free
    end
    # (a struct's: over growth, removal and tombstones, against its fields)
    8 Grid.new 1000 Points.new let g ps in
        1000 for i in
            i 7 % i point let p in ps p Points.push ps! g p i Grid.set g! end
        end
        "len" g Grid.len 1000 == bad
        1000 for i in
            i 7 % i point let p in
                g p Grid.find let v found in "get" found v i == and bad end
                "get_or" g p -1 Grid.get_or i == bad
                "set" g p i 1 + Grid.set Grid.len 1000 == bad
                p point-free
            end
        end
        500 for i in
            i 7 % i point let p in
                "remove" g p Grid.remove nip bad
                "again" g p Grid.remove nip not bad
                "gone" g p Grid.find nip not bad
                p point-free
            end
        end
        300 for i in g ps i Points.get i Grid.set g! end
        "len after" g Grid.len 800 == bad
        0 g q( nip 0 * 1 + + ) Grid.each puti sp
        1000 for i in "has" g ps i Points.get Grid.contains? i 300 < i 500 >= or == bad end
        g Grid.len puti cr
        ps Points.foreach point-free end
        ps Points.free g Grid.free
    end
    4 Names.new "one" 1 Names.set "two" 2 Names.set "one" 11 Names.set let m in
        m Names.len puti sp m "one" Names.find puti puti sp m "six" -1 Names.get_or puti sp m "two" -1 Names.get_or puti sp
        m "two" Names.remove puti "two" Names.contains? puti cr
        m q( puti sp write_buf cr ) Names.each
        m Names.clear Names.empty? puti cr
        m Names.free
    end
end

#sets [*] -> [*]
word sets
    8 Nums.new let s in
        s 5 Nums.add puti 5 Nums.add puti 6 Nums.add puti dup 5 Nums.contains? puti 7 Nums.contains? puti sp
        s 6 Nums.remove puti 6 Nums.remove puti drop sp s Nums.len puti sp s q( puti ) Nums.each s Nums.clear Nums.empty? puti cr
        s Nums.free
    end
    8 Seen.new 1 2 point 1 2 point 1 3 point let s a b c in
        s a Seen.add puti b Seen.add puti dup c Seen.contains? puti c Seen.add puti c Seen.contains? puti sp
        s Seen.len puti s b Seen.remove puti a Seen.contains? puti sp
        s q( Point.y@ puti ) Seen.each cr
        s Seen.free a point-free b point-free c point-free
    end
end

#priorities [*] -> [*]
word priorities
    Least.new 5 Least.push 1 Least.push 3 Least.push let p in
        p Least.len puti sp p Least.peek puti sp p Least.pop puti Least.pop puti Least.pop puti Least.empty? puti cr
        p Least.free
    end
    Jobs.new let jobs in
        200 for i in jobs i 7919 * 200 % i point Jobs.push drop end
        "all" 0 jobs q( drop 1 + ) Jobs.each 200 == bad
        "peek" jobs Jobs.peek Point.x@ 0 == bad
        -1 200 for
            jobs Jobs.pop nip let last p:Point in "order" last p.x@ <= bad p.x@ p point-free end
        end drop
        # (equal ones in the order they were put in)
        jobs 5 1 point Jobs.push 5 2 point Jobs.push 4 3 point Jobs.push 5 4 point Jobs.push 4 5 point Jobs.push drop
        5 for jobs Jobs.pop nip dup Point.y@ puti point-free end sp
        jobs Jobs.clear Jobs.len puti cr
        jobs Jobs.free
    end
end

word main vecs queues maps sets priorities 0 end
