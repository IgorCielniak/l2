import stdlib.sl
# A count of 0 is allowed (as C's flexible array member: no room, its
# type's alignment); a count is a number after the type.
cstruct S
    cfield c u8
    cfield a i32 0
end
cstruct T
    cfield a i32 -1
end
word main S.size 0 end
