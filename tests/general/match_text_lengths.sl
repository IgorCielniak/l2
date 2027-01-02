# A match on texts of every length: each is found, one with a byte changed is not, and
# nothing is read past a text's end (each stands at the end of a page, none behind it).
import stdlib.sl
import fmt.sl
import lang/gvars.sl

[*, a:ptr | n:int] -> [* | which:int]
word which
    match
        [""] => 1
        ["*"] => 2
        ["qw"] => 3
        ["7b3"] => 4
        ["pdkh"] => 5
        ["x4py8"] => 6
        ["g_pan0"] => 7
        ["rlykei*"] => 8
        ["*2iiaann"] => 9
        ["kksum8/nl"] => 10
        ["mytbx0kjqe"] => 11
        ["vt+-a+vetwt"] => 12
        ["4ul44ldqbwzb"] => 13
        ["90xy-a2cl*mhp"] => 14
        ["3w6w7q3g-xsc1f"] => 15
        ["nv6*xjvr8ftutlf"] => 16
        ["/jt4kdf+8zcp+wq3"] => 17
        ["0jd/c5vni_i/0gk1x"] => 18
        ["jd0sj3*k735u4rs4zj"] => 19
        ["hy8l/5vlf5r696xew-c"] => 20
        ["tx9r5qsvl-a49qur3s6w"] => 21
        ["wrw0wl2xv7j7kmx4sf0k*"] => 22
        ["-70t*9/rbmk-2*lol/c4ok"] => 23
        ["dihul4m9c03wy*e-npxawzr"] => 24
        ["0h9xc9*tgs86v-swi00_8x3j"] => 25
        ["k+y_4mi+fwaygu_*8ju/_y11o"] => 26
        ["5s4yyk++qt5q0but5sj4bh*2ps"] => 27
        ["ż"] => 28
        ["żó"] => 29
        ["żół"] => 30
        ["żółć"] => 31
        ["żółć€ßé"] => 32
        ["żółć€ßéüżół"] => 33
        ["żółć€ßéüżółć€ß"] => 34
        [_] => 0
    end
end

global page
global found
global wrong

[*, a:ptr, n:int | want:int] -> [*]
word one
    let a n want in
        page @ 4096 + n - let p in
            p a n memcpy 2drop
            p n which want == if found 1 +! else wrong 1 +! end
            n for i in
                8 for bit in
                    p i + dup u8@ 1 bit shl bxor u8!
                    p n which want == if wrong 1 +! end
                    p i + dup u8@ 1 bit shl bxor u8!
                end
            end
            n if p 1 + n 1 - which want == if wrong 1 +! end end
        end
    end
end

word main
    8192 alloc page swap !
    page @ 4096 + 4096 0 syscall.mprotect drop
    "" 1 one
    "*" 2 one
    "qw" 3 one
    "7b3" 4 one
    "pdkh" 5 one
    "x4py8" 6 one
    "g_pan0" 7 one
    "rlykei*" 8 one
    "*2iiaann" 9 one
    "kksum8/nl" 10 one
    "mytbx0kjqe" 11 one
    "vt+-a+vetwt" 12 one
    "4ul44ldqbwzb" 13 one
    "90xy-a2cl*mhp" 14 one
    "3w6w7q3g-xsc1f" 15 one
    "nv6*xjvr8ftutlf" 16 one
    "/jt4kdf+8zcp+wq3" 17 one
    "0jd/c5vni_i/0gk1x" 18 one
    "jd0sj3*k735u4rs4zj" 19 one
    "hy8l/5vlf5r696xew-c" 20 one
    "tx9r5qsvl-a49qur3s6w" 21 one
    "wrw0wl2xv7j7kmx4sf0k*" 22 one
    "-70t*9/rbmk-2*lol/c4ok" 23 one
    "dihul4m9c03wy*e-npxawzr" 24 one
    "0h9xc9*tgs86v-swi00_8x3j" 25 one
    "k+y_4mi+fwaygu_*8ju/_y11o" 26 one
    "5s4yyk++qt5q0but5sj4bh*2ps" 27 one
    "ż" 28 one
    "żó" 29 one
    "żół" 30 one
    "żółć" 31 one
    "żółć€ßé" 32 one
    "żółć€ßéüżół" 33 one
    "żółć€ßéüżółć€ß" 34 one
    found @ wrong @ "%d found, %d wrong\n" printf
    page @ 8192 free
    0
end
