import stdlib.sl

# (outside a word: a comment) #: [* | n]
#area [*, w:int | h:int] -> [* | a:int]
word area
    over over    #: [*, w, h, w | h]
    * nip nip    #: [* | a:int]
end
#less [*, w:int | h:int] -> [* | a:int]
word less
    dup          #: [*, w | h]
    drop nip     #: [* | a:str]
    dup if #: [*
        1 +
    end          #: [* | a:ptr]
end

word main 2 3 area 4 less drop 0 end
