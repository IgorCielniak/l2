import stdlib/stdlib.sl
import stdlib/quot.sl

# qcall of a quotation whose word is known (a q( ... ) literal, `&W quot`)
# has that word's effect, the quotation taken first; moved by literals and
# stack words it is still known.

#two [*] -> [*, a | b]
word two 1 2 end

#lit-ok [* | a] -> [* | b]
word lit-ok q( 1 + ) qcall end

#lit-wrong [* | a] -> [* | b]
word lit-wrong q( 1 2 ) qcall end

#word-wrong [* | a] -> [* | b]
word word-wrong &two quot qcall end

#moved-wrong [* | a] -> [* | b]
word moved-wrong q( drop drop drop ) 5 swap qcall end

#moved-ok [* | a] -> [* | b]
word moved-ok q( + 2 ) 5 swap qcall drop end

#unknown [* | a] -> [* | b]
# (qfree takes it: not known after)
word unknown q( 1 2 ) dup qfree qcall end

word main 1 lit-ok moved-ok unknown drop 0 end
