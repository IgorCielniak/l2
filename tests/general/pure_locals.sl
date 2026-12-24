import stdlib.sl

# pure words read and write their locals' cells with a string or here
# pushed between the local's address and the @ or !: no memory access.

#rd [* | x] -> [* | x]
word rd with x in x "abc" 2drop @ end end
pure

#wr [* | x] -> [* | y]
word wr with x in x 5 "abc" 2drop ! x @ end end
pure

#hr [* | x] -> [* | x]
word hr with x in x here 2drop @ end end
pure

word main 7 rd puti cr 7 wr puti cr 7 hr puti cr 0 end
