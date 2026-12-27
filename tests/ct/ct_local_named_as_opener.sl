# A compile-only word whose locals are named as words that open blocks (arr.sl's
# foreach and range) is read as one: --no-dce does not put it into the program.
import stdlib.sl
import arr.sl

#form [* | t] -> [* | t]
word form nil? if "none" else "some" end end
compile-only

#named [*, n | m] -> [* | t]
word named
    let range foreach in
        foreach if range foreach + form drop end
        range form
    end
end
compile-only

word say-it "\"" 1 2 named string-append "\" puts" string-append "<x>" ct-tokenizer-run ct-parser-inject end
immediate compile-only

word main say-it 0 end
