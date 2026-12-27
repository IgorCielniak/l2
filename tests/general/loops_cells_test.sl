import stdlib.sl
import arr.sl
import math.sl

# for and range loops; sort_by, sort_records, lower_bound and
# upper_bound; +!, cells, cell@, cell!; the sized loads and stores.

[*, a:int | b:int] -> [* | order:int]
word desc swap cmp end

# Records of two cells, compared by their first.
[*, p:ptr | q:ptr] -> [* | order:int]
word by_first @ swap @ swap cmp end

# The first index below n equal to 3, or -1: ret from inside the loop.
[* | n:int] -> [* | index:int]
word find_three
    for j in j dup 3 == if ret end drop end
    -1
end

word main
    5 for j in j puti space end cr
    3 7 range j in j puti space end cr
    0 for j in j puti end -2 for j in j puti end 5 3 range j in j puti end
    -2 2 range j in j puti space end cr
    0 4 for j in j + end puti cr
    5 for j in j dup 2 % if drop continue end puti space end cr
    10 for j in j dup 4 == if drop break end puti space end cr
    2 for j in j 3 for k in k over 10 * + puti space end drop end cr
    10 find_three puti space 2 find_three puti cr
    3 for 2 for end r@ puti space end cr

    [ 5 3 9 1 7 3 2 8 6 4 0 11 15 14 13 12 10 19 18 17 16 ] let l in
        l arr_data l arr_len q( desc ) sort_by
        l arr_len for j in j l arr_data swap cell@ puti space end cr
        12345 l arr_data l arr_len q( cmp ) sort_by puti cr
        l arr_len for j in j l arr_data swap cell@ puti space end cr
        l arr_data l arr_len 3 lower_bound puti space
        l arr_data l arr_len 3 upper_bound puti space
        l arr_data l arr_len -5 lower_bound puti space
        l arr_data l arr_len 99 upper_bound puti cr
        l arr_free
    end

    # records sort stably: equal keys keep their order
    6 2 * cells alloc let r in
        r 0 2 cell! r 1 100 cell!
        r 2 1 cell! r 3 101 cell!
        r 4 2 cell! r 5 102 cell!
        r 6 0 cell! r 7 103 cell!
        r 8 1 cell! r 9 104 cell!
        r 10 2 cell! r 11 105 cell!
        # (the sentinel shows the sort leaves the stack as it found it)
        12345 r 6 16 q( by_first ) sort_records puti space
        12 for j in j r swap cell@ puti space end cr
        r 12 cells free
    end

    16 alloc let b in
        b 5 +! b 3 +! b -10 +! b @ puti space
        b 1 7 cell! b 1 cell@ puti space 3 cells puti cr
        b 0x8001 u16! b u16@ puti space b i16@ puti space
        b 0xfffffffe u32! b u32@ puti space b i32@ puti space
        b 0xff u8! b i8@ puti space b u8@ puti cr
        0x1ff sext8 puti space 0x18000 sext16 puti space
        0x180000000 sext32 puti space -1 zext32 puti cr
        b 16 free
    end
    0
end
