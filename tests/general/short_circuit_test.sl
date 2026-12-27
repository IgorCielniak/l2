import stdlib.sl
import gvars.sl
import hma.sl
import short_circuit.sl

# and-if and or-if: the second half runs only when it matters.

global g_ran

#ran [* | v:int] -> [* | v:int]
# The value, and that it was looked at.
word ran g_ran@ 1 + g_ran! end

#told [* | v:int] -> [*]
# The value and how many halves ran.
word told puti '/' putc g_ran@ puti space 0 g_ran! end

#both [*, a:int | b:int] -> [* | r:int]
word both let a b in a and-if b ran end end end
#either [*, a:int | b:int] -> [* | r:int]
word either let a b in a or-if b ran end end end
#row [*, a:int, b:int | c:int] -> [* | r:int]
word row let a b c in a and-if b ran end or-if c ran end end end
#nested [*, a:int, b:int | c:int] -> [* | r:int]
word nested let a b c in a and-if b ran or-if c ran end end end end

#five? [* | p:ptr] -> [* | r:int]
word five? let p in p 0 != and-if p @ 5 == end if 1 else 0 end end end

#chain [* | n:int] -> [* | r:int]
# In the conditions of an if and its elifs.
word chain
    let n in
        n 9 > and-if n 20 < end if 1
        elif n 3 == or-if n 4 == end if 2
        elif n and-if n 2 % if n 7 < else 0 end end if 3
        else 4 end
    end
end

#digits [*, a:ptr | n:int] -> [* | k:int]
# In a while's condition: the byte is read only inside the text.
word digits
    let a n in
        0 while dup n < and-if dup a + u8@ let c in c '0' >= and-if c '9' <= end end end do 1 + end
    end
end

#early [* | n:int] -> [* | r:int]
# Leaving the word from inside.
word early let n in n and-if n 3 == if 100 ret end n 1 > end if 1 else 0 end end end

#loops [*] -> [* | n:int]
# break and continue inside.
word loops
    0 10 for i in
        i 2 % and-if i 7 == if break end 1 end if continue end
        i +
    end
end

word all
    2 for i in 2 for j in i j both told i j either told end end cr
    8 for i in i 4 / i 2 / 2 % i 2 % row told end cr
    8 for i in i 4 / i 2 / 2 % i 2 % nested told end cr
    0 five? puti 8 halloc let p in p 5 ! p five? puti p 6 ! p five? puti p hfree end cr
    21 for i in i chain puti end cr
    "123a" digits puti "" digits puti "77" digits puti cr
    5 for i in i early puti space end cr
    loops puti cr
end

word main all 0 end
