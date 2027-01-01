# stdlib/formats.sl: a gzip, a ZIP and a PNG file made by other programs, a DNS
# message, each read, shown, written again; and what is wrong with a bad one.
import stdlib.sl
import strbuf.sl
import compress.sl
import dns.sl
import hash.sl
import encoding.sl
import format.sl
import formats.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

const GZIP "1f8b080800f1536502ff68656c6c6f2e74787400cb48cdc9c957c840905c003b7c8adf12000000"
const ZIP "504b03041400000008000539a658847a02e6050000001800000005000000612e7478744b4cc40e00504b03041400000000000539a65867ba8eeb0300000003000000050000006469722f6278797a504b010214031400000008000539a658847a02e60500000018000000050000000000000000000000800100000000612e747874504b010214031400000000000539a65867ba8eeb03000000030000000500000000000000000000008001280000006469722f62504b05060000000002000200660000004e00000009006120636f6d6d656e74"
const PNG "89504e470d0a1a0a0000000d49484452000000020000000108020000007b40e8dd0000000f49444154789c63f8cfc0c0f09f010007ff01ff017f89a70000000049454e44ae426082"

# What was written is what was read; frees it.
[*, sb:ptr, addr:ptr | len:int] -> [*]
word same
    let sb a n in
        sb strbuf_str a n streq if "written again: the same" else "written again: not the same" end puts
        sb strbuf_free
    end
end

[*, a:ptr | n:int] -> [*]
word gzips
    let a n in
        a n formats_find puts
        a n GzipHead.parse let h:GzipHead in
            h 0 == if format_error puts ret end
            64 strbuf_new h GzipHead.show dup strbuf_str puts strbuf_free
            h.name@ puts
            h.used puti cr
            64 strbuf_new h GzipHead.write drop a h.used same
            h GzipHead.free
        end
        a n gunzip drop 2dup write_buf str_free
    end
end

# A gzip file with every field of the header, its data stored as it is.
[*] -> [*]
word made_gzip
    GzipHead.new 64 strbuf_new let h:GzipHead sb in
        1 h.flags.extra! "extra" h.extra! 1 h.flags.name! "n" h.name! 1 h.flags.comment! "a comment" h.comment! 1 h.flags.hcrc!
        sb h GzipHead.write puti cr drop
        # (one stored block)
        sb 1 strbuf_append_char 3 strbuf_append_char 0 strbuf_append_char 252 strbuf_append_char 255 strbuf_append_char "abc" strbuf_append drop
        "abc" crc32 let x in 4 for i in sb x i 8 * shr 255 band strbuf_append_char drop end end
        sb 3 strbuf_append_char 0 strbuf_append_char 0 strbuf_append_char 0 strbuf_append_char drop
        sb strbuf_str gunzip puti 2dup puts str_free
        sb strbuf_str GzipHead.parse let g:GzipHead in 64 strbuf_new g GzipHead.show dup strbuf_str puts strbuf_free g GzipHead.free end
        # (its header damaged: its own check tells)
        sb strbuf_data 14 + 'E' u8!
        sb strbuf_str GzipHead.parse as int puti " " write_buf format_error puts
        h GzipHead.free sb strbuf_free
    end
end

[*, a:ptr | n:int] -> [*]
word zips
    let a n in
        a n formats_find puts
        a n ZipFile.parse let z:ZipFile in
            z 0 == if format_error puts ret end
            z.tail@ ZipEnd.comment@ puts
            z.entries.len for i in
                i z.entries[] let e:ZipEntry in
                    e.name@ write_buf " " write_buf e.method@ ZipMethod.name write_buf " " write_buf e.size@ puti " " write_buf
                    e.date.year@ 1980 + puti "-" write_buf e.date.month@ puti "-" write_buf e.date.day@ puti " " write_buf
                    a n e.offset@ let at in at - swap at + swap end ZipLocal.parse let l:ZipLocal in
                        l.name@ e.name@ streq puti " " write_buf
                        a e.offset@ + l.used + e.packed@ e.method@ ZipMethod.deflate == if inflate drop 2dup puts str_free else puts end
                        l ZipLocal.free
                    end
                end
            end
            z ZipFile.free
        end
        a n 40 - ZipFile.parse as int puti " " write_buf format_error puts
        a 10 ZipFile.parse as int puti " " write_buf format_error puts
    end
end

[*, a:ptr | n:int] -> [*]
word pngs
    let a n in
        a n formats_find puts
        a n PngFile.parse let f:PngFile in
            f 0 == if format_error puts ret end
            256 strbuf_new f PngFile.show dup strbuf_str puts strbuf_free
            0 f.chunks[] let c:PngChunk in c.head@ let h:PngHead in h.width@ puti "x" write_buf h.height@ puti " " write_buf h.color@ PngColor.name puts end end
            1 f.chunks[] let c:PngChunk in c.data@ zlib_decompress puti " " write_buf 2dup nip puti cr str_free end
            64 strbuf_new f PngFile.write puti cr a n same
            f PngFile.free
        end
        # (a byte of the second chunk's data)
        a 45 + let p in p p u8@ 1 bxor u8! end
        a n PngFile.parse as int puti " " write_buf format_error puts
        format_error_at puti cr
    end
end

# A query of dns.sl read, and an answer dns.sl reads.
[*] -> [*]
word dnses
    512 halloc 8 halloc 1 cells halloc let q out t in
        q 7 "l2.example" DNS_A dns_query_build ignore let n in
            q n DnsMessage.parse let m:DnsMessage in
                m 0 == if format_error puts q hfree out hfree t hfree ret end
                256 strbuf_new m DnsMessage.show dup strbuf_str puts strbuf_free
                DnsMessage.new DnsRecord.new 128 strbuf_new let r:DnsMessage a:DnsRecord sb in
                    7 r.id! 1 r.flags.qr! 1 r.flags.rd! 1 r.flags.ra!
                    m.questions@ r.questions!
                    # (its name: a pointer to the question's)
                    out 0xc00c be16! out 2 a.name!
                    DnsType.a a.type! 1 a.class! 60 a.ttl! "\n\0\0\t" a.data!
                    t a ! t 1 r.answers!
                    sb r DnsMessage.write puti cr drop
                    sb strbuf_str 7 DNS_A out 1 dns_answers either puti cr
                    out 4 for i in dup i + u8@ puti " " write_buf end drop cr
                    sb strbuf_str DnsMessage.parse let g:DnsMessage in
                        256 strbuf_new g DnsMessage.show dup strbuf_str puts strbuf_free g DnsMessage.free
                    end
                    sb strbuf_str 1 - DnsMessage.parse as int puti " " write_buf format_error puts
                    # (a name that does not end)
                    sb strbuf_data 12 + 63 u8!
                    sb strbuf_str DnsMessage.parse as int puti " " write_buf format_error puts
                    r DnsMessage.free a DnsRecord.free sb strbuf_free
                end
                m DnsMessage.free
            end
        end
        q hfree out hfree t hfree
    end
end

[*, hex:ptr | n:int] -> [*, a:ptr | n:int]
word decoded let s:str in s.ptr s.len s.len 2 / 1 + halloc hex_decode drop end end

word main
    GZIP decoded let a n in a n gzips a hfree end
    made_gzip
    ZIP decoded let a n in a n zips a hfree end
    PNG decoded let a n in a n pngs a hfree end
    dnses
    "Pngfile" format_named as int puti cr
    "PngFile" format_named &PngFile.fields == puti cr
    0
end
