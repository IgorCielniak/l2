import stdlib/stdlib.sl
import lang/quot.sl

# qcall of a quotation whose word is known (a q( ... ) literal, `&W quot`)
# has that word's effect, the quotation taken first; moved by literals and
# stack words it is still known.

[*] -> [*, a:int | b:int]
word two 1 2 end

[* | a:int] -> [* | b:int]
word lit-ok q( 1 + ) qcall end

[* | a:any] -> [* | b:any]
word lit-wrong q( 1 2 ) qcall end

[* | a:any] -> [* | b:any]
word word-wrong &two quot qcall end

[* | a:any] -> [* | b:any]
word moved-wrong q( drop drop drop ) 5 swap qcall end

[* | a:int] -> [* | b:any]
word moved-ok q( + 2 ) 5 swap qcall drop end

# (qfree took a copy of it: what it leaves is known still)
[* | a:any] -> [* | b:any]
word unknown q( 1 2 ) dup qfree qcall end

word main 1 lit-ok moved-ok unknown drop 0 end
