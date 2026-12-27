import stdlib.sl

type Fd int
type Name str
struct Point field x 8 field w f64 end

[*, fd:Fd | s:str] -> [* | n:int]
word fd_w drop 2drop 1 end
[* | name:Name] -> [* | fd:Fd]
word open 2drop 3 end
[* | p:Point] -> [* | r:float]
word norm Point.x@ end
[* | p:Pint] -> [*]
word odd drop end

word main
    1 "ok" fd_w drop                       # a literal fits a type over int
    "a.txt" open "ok" fd_w drop
    let_n
    "ab" let s:str in s open drop end      # a str is no Name
    0 as Point let p:Point in
        p norm if 1 drop end               # a float tested
        p Point.w@ 2 * drop                # a float and an int
        5 "x" drop swap p! drop            # an int in a Point
    end
    0
end

word let_n 7 let n:int in n "no" fd_w drop end end
