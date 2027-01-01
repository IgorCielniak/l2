# formats - well-known binary formats described with format.sl, for reading
# and writing them and for lev's :hex
#
#   "a.png" file_read ignore PngFile.parse let f:PngFile in
#       0 f.chunks[] let c:PngChunk in c.kind@ puts c.head@ PngHead.width@ ... end
#       f PngFile.free
#   end
#
# ELF (64 bits, little-endian), PNG, gzip's header, ZIP and DNS messages.
#
# formats_find tells which a file's first bytes are, and format_named finds
# one by its name, for tools.

import stdlib.sl
import hash.sl
import lang/enum.sl
import format.sl
import dns.sl
import lang/is.sl

# ---------------------------------------------------------------------------
#  ELF
# ---------------------------------------------------------------------------

enum ElfFileType none rel exec dyn core end
enum ElfMachine x86 3 arm 40 x86_64 62 aarch64 183 riscv 243 end
enum ElfSectionType null progbits symtab strtab rela hash dynamic note nobits rel dynsym 11 init_array 14 fini_array end
enum ElfSegmentType null load dynamic interp note phdr 6 tls end
bits ElfSegmentFlags x w r end
bits ElfSectionFlags write alloc exec merge 16 strings end

format ElfSegment
    field type   u32:ElfSegmentType
    field flags  u32:ElfSegmentFlags
    field offset u64
    field vaddr  u64
    field paddr  u64
    field filesz u64
    field memsz  u64
    field align  u64
end

format ElfSection
    field name    u32                   # where its name is in the names' section
    field type    u32:ElfSectionType
    field flags   u64:ElfSectionFlags
    field address u64
    field offset  u64
    field size    u64
    field link    u32
    field info    u32
    field align   u64
    field entsize u64
end

format ElfSymbol
    field name    u32
    field info    u8 ( type 4 bind 4 )
    field other   u8
    field section u16
    field value   u64
    field size    u64
end

format ElfFile
    field magic   bytes 4 = 0x7f454c46
    field class   u8 = 2                # 64 bits
    field data    u8 = 1                # little-endian
    field version u8 = 1
    field abi     u8
    field abi_version u8
    pad 7
    field type    u16:ElfFileType
    field machine u16:ElfMachine
    field version2 u32
    field entry   u64
    field phoff   u64
    field shoff   u64
    field flags   u32
    field ehsize  u16
    field phentsize u16
    field phnum   u16
    field shentsize u16
    field shnum   u16
    field shstrndx u16
    check ( phnum 0 == phentsize 56 == or ) "its program headers are not of 56 bytes"
    check ( shnum 0 == shentsize 64 == or ) "its section headers are not of 64 bytes"
    field segments ElfSegment phnum at phoff
    field sections ElfSection shnum at shoff
end

# ---------------------------------------------------------------------------
#  PNG
# ---------------------------------------------------------------------------

enum PngColor gray rgb 2 palette gray_alpha rgba 6 end

format PngHead big
    field width  u32
    field height u32
    field depth  u8
    field color  u8:PngColor
    field compression u8
    field filter u8
    field interlace u8
end

format PngChunk big
    field size u32
    field kind text 4
    match kind
        ["IHDR"] => field head PngHead within size
        [_]      => field data bytes size
    end
    field crc  u32 sum crc32 kind ..
end

format PngFile big
    field magic  bytes 8 = 0x89504e470d0a1a0a
    field chunks PngChunk rest
end

# ---------------------------------------------------------------------------
#  gzip and ZIP
# ---------------------------------------------------------------------------

# What is before the data of a gzip member; its CRC-32 and size are after it.
format GzipHead
    field magic  u16 = 0x8b1f
    field method u8 = 8                 # DEFLATE
    field flags  u8 ( text 1 hcrc 1 extra 1 name 1 comment 1 _ 3 )
    field time   u32
    field xfl    u8
    field os     u8
    if flags.extra
        field extra_size u16
        field extra bytes extra_size
    end
    if flags.name    field name cstr end
    if flags.comment field comment cstr end
    if flags.hcrc    field hcrc u16 sum crc32 magic .. end
end

enum ZipMethod stored deflate 8 deflate64 bzip2 12 lzma 14 zstd 93 end

format ZipLocal
    field magic   u32 = 0x04034b50
    field version u16
    field flags   u16
    field method  u16:ZipMethod
    field time    u16 ( seconds 5 minute 6 hour 5 )
    field date    u16 ( day 5 month 4 year 7 )
    field crc     u32
    field packed  u32
    field size    u32
    field name_size  u16
    field extra_size u16
    field name    text name_size
    field extra   bytes extra_size
end

format ZipEntry
    field magic   u32 = 0x02014b50
    field made    u16
    field version u16
    field flags   u16
    field method  u16:ZipMethod
    field time    u16 ( seconds 5 minute 6 hour 5 )
    field date    u16 ( day 5 month 4 year 7 )
    field crc     u32
    field packed  u32
    field size    u32
    field name_size    u16
    field extra_size   u16
    field comment_size u16
    field disk    u16
    field attributes u16
    field external u32
    field offset  u32                   # of its ZipLocal
    field name    text name_size
    field extra   bytes extra_size
    field comment text comment_size
end

# The end of the file, after the entries.
format ZipEnd
    field magic   u32 = 0x06054b50
    field disk    u16
    field entries_disk u16
    field entries_here u16
    field entries u16
    field entries_size u32
    field entries_at   u32
    field comment_size u16
    field comment text comment_size
end

# Where the ZipEnd of a ZIP file is: the last one of its signature (a comment
# may be after it), len when there is none.
[*, addr:ptr | len:int] -> [* | offset:int]
word zip_end_find
    let a n in
        n 22 - let i in
            while i 0 >= i n 65557 - >= and do
                a i + u32@ 0x06054b50 == if i ret end
                -1 i+!
            end
        end
        n
    end
end

# A whole file, for reading: its end first, which says where the entries are.
format ZipFile
    field tail    ZipEnd at ( here left zip_end_find )
    field entries ZipEntry ( tail ZipEnd.entries@ ) at ( tail ZipEnd.entries_at@ )
end

# ---------------------------------------------------------------------------
#  DNS
# ---------------------------------------------------------------------------

enum DnsType a 1 ns cname 5 soa ptr 12 mx 15 txt aaaa 28 srv 33 opt 41 https 65 any 255 end
enum DnsCode ok format server nxdomain notimpl refused end

format DnsQuestion big
    field name  bytes ( here left 0 dns_name_skip dup if nip else drop end )     # (dns_name_read reads it)
    field type  u16:DnsType
    field class u16
end

format DnsRecord big
    field name  bytes ( here left 0 dns_name_skip dup if nip else drop end )
    field type  u16:DnsType
    field class u16
    field ttl   u32
    field size  u16
    field data  bytes size
end

format DnsMessage big
    field id     u16
    field flags  u16 ( qr 1 opcode 4 aa 1 tc 1 rd 1 ra 1 z 3 rcode:DnsCode 4 )
    field qdcount u16
    field ancount u16
    field nscount u16
    field arcount u16
    field questions   DnsQuestion qdcount
    field answers     DnsRecord ancount
    field authorities DnsRecord nscount
    field additional  DnsRecord arcount
end

# ---------------------------------------------------------------------------
#  By name
# ---------------------------------------------------------------------------

# The T.fields of the format here of that name, or 0.
[*, name:ptr | len:int] -> [* | fields:ptr]
word format_named
    match
        ["ElfFile"] => &ElfFile.fields
        ["ElfSegment"] => &ElfSegment.fields
        ["ElfSection"] => &ElfSection.fields
        ["ElfSymbol"] => &ElfSymbol.fields
        ["PngFile"] => &PngFile.fields
        ["PngChunk"] => &PngChunk.fields
        ["PngHead"] => &PngHead.fields
        ["GzipHead"] => &GzipHead.fields
        ["ZipFile"] => &ZipFile.fields
        ["ZipLocal"] => &ZipLocal.fields
        ["ZipEntry"] => &ZipEntry.fields
        ["ZipEnd"] => &ZipEnd.fields
        ["DnsMessage"] => &DnsMessage.fields
        [_] => 0
    end
end

# The name of the format the bytes begin like, "" for none.
[*, addr:ptr | len:int] -> [*, name:ptr | len:int]
word formats_find
    4 < if drop "" ret end
    be32@ let x in
        x 0x7f454c46 == if "ElfFile" ret end
        x 0x89504e47 == if "PngFile" ret end
        x 16 shr 0x1f8b == if "GzipHead" ret end
        x is? [0x504b0304 | 0x504b0506] if "ZipFile" ret end
    end
    ""
end
