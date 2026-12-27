import stdlib.sl

# pure words read and write their locals' cells with a string or here
# pushed between the local's address and the @ or !: no memory access.

[* | int] -> [* | int]
word rd let x in &x "abc" 2drop @ end end
pure

[* | int] -> [* | y:int]
word wr let x in 5 "abc" 2drop x! x end end
pure

[* | int] -> [* | int]
word hr let x in &x here 2drop @ end end
pure

word main 7 rd puti cr 7 wr puti cr 7 hr puti cr 0 end
