import stdlib.sl
import arr.sl
import math.sl

# upto and range loops; sort_by, sort_records, lower_bound and
# upper_bound; +!, cells, cell@, cell!; the sized loads and stores.

#desc [*, a | b] -> [* | order]
word desc swap cmp end

#by_first [*, p | q] -> [* | order]
# Records of two cells, compared by their first.
word by_first @ swap @ swap cmp end

#find_three [* | n] -> [* | index]
# The first index below n equal to 3, or -1: ret from inside upto.
word find_three
    upto dup 3 == if ret end drop end
    -1
end

word main
    5 upto puti space end cr
    3 7 range puti space end cr
    0 upto puti end -2 upto puti end 5 3 range puti end
    -2 2 range puti space end cr
    0 4 upto + end puti cr
    5 upto dup 2 % if drop continue end puti space end cr
    10 upto dup 4 == if drop break end puti space end cr
    2 upto 3 upto over 10 * + puti space end drop end cr
    10 find_three puti space 2 find_three puti cr
    3 for 2 upto drop end r@ puti space end cr

    [ 5 3 9 1 7 3 2 8 6 4 0 11 15 14 13 12 10 19 18 17 16 ] with l in
        l @ arr_data l @ arr_len q( desc ) sort_by
        l @ arr_len upto l @ arr_data swap cell@ puti space end cr
        12345 l @ arr_data l @ arr_len q( cmp ) sort_by puti cr
        l @ arr_len upto l @ arr_data swap cell@ puti space end cr
        l @ arr_data l @ arr_len 3 lower_bound puti space
        l @ arr_data l @ arr_len 3 upper_bound puti space
        l @ arr_data l @ arr_len -5 lower_bound puti space
        l @ arr_data l @ arr_len 99 upper_bound puti cr
        l @ arr_free
    end

    # records sort stably: equal keys keep their order
    6 2 * cells alloc with r in
        r @ 0 2 cell! r @ 1 100 cell!
        r @ 2 1 cell! r @ 3 101 cell!
        r @ 4 2 cell! r @ 5 102 cell!
        r @ 6 0 cell! r @ 7 103 cell!
        r @ 8 1 cell! r @ 9 104 cell!
        r @ 10 2 cell! r @ 11 105 cell!
        # (the sentinel shows the sort leaves the stack as it found it)
        12345 r @ 6 16 q( by_first ) sort_records puti space
        12 upto r @ swap cell@ puti space end cr
        r @ 12 cells free
    end

    16 alloc with b in
        b @ 5 +! b @ 3 +! b @ -10 +! b @ @ puti space
        b @ 1 7 cell! b @ 1 cell@ puti space 3 cells puti cr
        b @ 0x8001 u16! b @ u16@ puti space b @ i16@ puti space
        b @ 0xfffffffe u32! b @ u32@ puti space b @ i32@ puti space
        b @ 0xff c! b @ i8@ puti space b @ c@ puti cr
        0x1ff sext8 puti space 0x18000 sext16 puti space
        0x180000000 sext32 puti space -1 zext32 puti cr
        b @ 16 free
    end
    0
end
