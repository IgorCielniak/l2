import stdlib.sl
import float.sl
import stack.sl

# stack.sl: stacks of the program's own: put, take, look, depth, clear, the
# cells themselves, a kind, a size that is a const, full to the last cell.

const ROOM 4

kind Fd int
struct Point field x i32 field y i32 end

stack todo 100
stack fds:Fd ROOM
stack path:Point 8
stack nums:float 0x10

#visit [* | n:int] -> [* | sum:int]
# The sum of the numbers a binary tree of n nodes has, without a recursion.
word visit
    let n in
        todo.clear
        1 >todo
        0
        while todo.depth do
            todo> let k in
                k n <= if
                    k +
                    k 2 * >todo
                    k 2 * 1 + >todo
                end
            end
        end
    end
end

word main
    7 >todo 8 >todo
    todo@ puti cr                             # 8
    todo.depth puti cr                        # 2
    todo> todo> 10 * + puti cr                # 78
    todo.depth puti cr                        # 0
    100 visit puti cr                         # 5050

    ROOM for i in i 10 + as Fd >fds end       # full
    fds.depth puti cr                         # 4
    ROOM for i in fds.data i 8 * + @ puti space end cr      # 10 11 12 13
    fds> as int puti cr                              # 13
    99 as Fd >fds
    fds@ as int puti cr                              # 99
    fds.clear
    fds.depth puti cr                         # 0

    3 >todo                                   # (beside the others)
    Point.size 2 * alloc let ps in
        ps as Point let p:Point in p 1 Point.x! p 2 Point.y! p >path end
        ps Point.size + as Point let p:Point in p 3 Point.x! p 4 Point.y! p >path end
        path@ Point.y@ puti cr                # 4
        path> Point.x@ path> Point.x@ + puti cr       # 4
        ps Point.size 2 * free
    end
    1.5 >nums 2.5 >nums
    nums> 2.5 == puti nums> 1.5 == puti cr      # 11
    todo> puti cr                             # 3
    0
end
