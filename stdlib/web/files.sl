# web/files - files and packed answers for web/server.sl
#
#   import web/files.sl
#
#   ... in a handler:
#       x "public" path resp_from               # the file of that path in the folder "public"
#       x style_css "text/css" resp_embedded    # bytes the program has in itself (embed)
#       x resp_pack                             # what was written so far, packed with gzip
#
# resp_from answers as a browser likes it: with the file's type, a mark by which it asks
# next time only whether the file is another one (ETag, Last-Modified: 304), the part of
# it that was asked for (Range: a film that is wound forward, a download that goes on),
# and packed when it is a text that gets smaller.  A file beside it with .gz behind its name
# is taken for the packed one.
#
# Files that were asked for stay open, and small ones and what was packed stay in memory,
# 16 MB at the most.  A file is looked at again after a tenth of a second: a change is seen
# that much later at the most.
#
# Nothing outside the folder can be reached, whatever the path is: the kernel sees to it
# (openat2, Linux 5.6), also for symbolic links.  Names that begin with a dot are not
# there.  A folder's page is its index.html.
#
# A browser asks at each use whether a file has changed.  Where it need not, say so first:
#
#       x "Cache-Control" "public, max-age=86400" resp_header

import ../stdlib.sl
import server.sl
import ../core/linux.sl
import ../str.sl
import ../strbuf.sl
import ../time.sl
import ../smap.sl
import ../compress.sl
import ../errno.sl
import ../except.sl
import ../arena.sl
import ../fs.sl
import ../lang/short_circuit.sl
import ../lang/quot.sl
import ../lang/is.sl
import ../lang/enum.sl

# What is packed: from so many bytes, up to so many; and what is kept for all.
const HTTP_PACK_LEAST 1024
const HTTP_PACK_MOST 1048576
const __HF_KEPT_MOST 16777216

# ---------------------------------------------------------------------------
#  Packing
# ---------------------------------------------------------------------------

# Whether the client takes packed answers.
[* | x:HttpExchange] -> [* | bool]
word req_takes_gzip?
    "Accept-Encoding" req_field not if 2drop 0 ret end
    let all:str in
        while all.len do
            all ',' cut_char all! ';' cut_char let name:str how:str in
                name trim "gzip" streq_ci if
                    # (q=0: that it does not want)
                    how trim let q:str in
                        q "q=" starts_with? not if 1 ret end
                        q.ptr 2 + q.len 2 - let n:str in
                            n.len for i in n.ptr i + u8@ is? ['1'..'9'] if 1 ret end end
                        end
                    end
                    0 ret
                end
            end
        end
        0
    end
end

# Whether a file or an answer of that type gets smaller by packing.
[* | type:str] -> [* | bool]
word __hf_packs?
    let type:str in
        type "text/" starts_with? or-if type "json" contains? end or-if type "javascript" contains? end
        or-if type "xml" contains? end or-if type "wasm" contains? end
    end
end

# The value of a header that the handler has set; "" without it.
[*, x:HttpExchange | name:str] -> [* | value:str]
word __hf_header
    let x:HttpExchange name:str in
        x.headers@ strbuf_str let all:str in
            while all.len do
                all '\n' cut_char all! ':' cut_char let one:str value:str in one name streq_ci if value trim ret end end
            end
        end
        ""
    end
end

# Whether another site has made the browser ask: a page that has such a link or picture.
[* | x:HttpExchange] -> [* | bool]
word __hf_from_elsewhere?
    "Sec-Fetch-Site" req_field if is? ["same-origin" | "none"] not else 2drop 0 end
end

# Packs what was written of the answer so far, when the client takes that and it is worth
# it: a text of its type (resp_type), of HTTP_PACK_LEAST bytes or more.  Anything else stays
# as it is, so one word around all handlers can end with it:
#
#       word answer let x:HttpExchange in x site x resp_pack end end
#
# Packing takes about 3 ms for 100 KB, in which nothing else runs.
#
# From the length of a packed page one could guess a secret in it, when one can have it
# asked for again and again with guesses in it (BREACH).  So a page is not packed when
# another site made the browser ask.  Browsers from before 2023 do not say so: what
# another site asks for then comes without the login (SameSite cookies, as resp_cookie sets
# them), unless a link is followed.
[* | x:HttpExchange] -> [*]
word resp_pack
    let x:HttpExchange in
        x.answer@ HttpAnswer.waiting == x.body@ strbuf_len HTTP_PACK_LEAST >= and x.body@ strbuf_len HTTP_PACK_MOST <= and not if ret end
        x "Content-Type" __hf_header let type:str in type.len and-if type __hf_packs? not end if ret end end
        x "Content-Encoding" __hf_header nip if ret end
        x "Vary" "Accept-Encoding" resp_header
        x req_takes_gzip? not x __hf_from_elsewhere? or if ret end
        x.body@ strbuf_str gzip let packed:str in
            packed.len x.body@ strbuf_len < if
                x.body@ strbuf_reset packed strbuf_append drop
                x "Content-Encoding" "gzip" resp_header
            end
            packed str_free
        end
    end
end

struct __HfPacked field bytes str end

global __hf_kept:Map(str __HfPacked)  # by which file
global __hf_size

# What is kept under that name.
[* | which:str] -> [*, packed:str | there:bool]
word __hf_kept_as
    let which:str in
        __hf_kept@ if __hf_kept@ which smap_find if __HfPacked.bytes@ 1 ret end drop end
        "" 0
    end
end

# The bytes, packed; `which` names them for the next time.  "" when that is no smaller.
# They are good until another task runs.
[*, which:str | bytes:str] -> [* | packed:str]
word __hf_packed
    let which:str bytes:str in
        which __hf_kept_as if ret end 2drop
        __hf_kept@ not if 64 smap_new __hf_kept! end
        __hf_size @ __HF_KEPT_MOST > if
            # (all of it goes: what is used comes back at once)
            __hf_kept@ foreach let path:str packed in packed hfree end end  __hf_kept@ smap_free 64 smap_new __hf_kept!
            0 __hf_size!
        end
        bytes gzip let packed:str in
            packed.len bytes.len >= if packed str_free "" packed! end
            __HfPacked.size packed.len + halloc as __HfPacked let p:__HfPacked in
                p as ptr __HfPacked.size + packed memcpy 2drop
                packed.len if packed str_free end
                p as ptr __HfPacked.size + packed.len p.bytes!
                __hf_kept@ which p smap_set drop
                __hf_size packed.len which.len + 64 + +!
                p.bytes@
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Marks, dates, parts
# ---------------------------------------------------------------------------

# Whether a list of marks (If-None-Match) has this one.
[*, list:str | mark:str] -> [* | bool]
word __hf_marked?
    let list:str mark:str in
        while list.len do
            list ',' cut_char list! trim let one:str in
                one "*" streq if 1 ret end
                one "W/" starts_with? if one.ptr 2 + one.len 2 - one! end
                one mark streq if 1 ret end
            end
        end
        0
    end
end

# Whether the client has it already as it is: then the answer is 304.
[*, x:HttpExchange, mark:str | date:str] -> [* | bool]
word __hf_known?
    let x:HttpExchange mark:str date:str in
        x "If-None-Match" req_field if mark __hf_marked? ret end 2drop
        date.len 0 == if 0 ret end
        x "If-Modified-Since" req_field if date streq else 2drop 0 end
    end
end

# The number at the start of the text, -1 without one, and what is behind it.
[* | text:str] -> [*, rest:str | n:int]
word __hf_number
    let s:str in
        s.len 0 == or-if s.ptr u8@ is_digit? not end if s -1 ret end
        0 let n in
            while s.len and-if s.ptr u8@ is_digit? end do
                # (more than any file has: it stays there)
                n 100000000000000000 < if n 10 * s.ptr u8@ '0' - + n! end
                1 s.ptr+! -1 s.len+!
            end
            s n
        end
    end
end

# What part of `size` bytes "bytes=2-5", "bytes=2-" or "bytes=-5" is: the first and how many;
# how many is -1 when all is to be sent (no part, more than one, a mistake), 0 when there is
# no such part.
[*, size:int | text:str] -> [*, first:int | count:int]
word __hf_part
    let size s:str in
        s "bytes=" starts_with? not if 0 -1 ret end
        s.ptr 6 + s.len 6 - trim s!
        s __hf_number let rest:str from in
            rest "-" starts_with? not if 0 -1 ret end
            rest.ptr 1 + rest.len 1 - __hf_number let after:str to in
                after.len from 0 < to 0 < and or if 0 -1 ret end
                from 0 < if size to min let n in size n - n ret end end
                to 0 < if size 1 - to! elif to from < if 0 -1 ret end
                from size >= if 0 0 ret end
                from to size 1 - min from - 1 +
            end
        end
    end
end

# The type of a file by its name's ending.
[* | path:str] -> [* | type:str]
word http_type_of
    path_ext to_lower let low:str in
        defer low str_free end
        low match
            [".html" | ".htm"] => "text/html; charset=utf-8"
            [".css"] => "text/css; charset=utf-8"
            [".js" | ".mjs"] => "text/javascript; charset=utf-8"
            [".json" | ".map"] => "application/json"
            [".webmanifest"] => "application/manifest+json"
            [".txt" | ".md" | ".sl" | ".log" | ".csv"] => "text/plain; charset=utf-8"
            [".xml"] => "application/xml"
            [".wasm"] => "application/wasm"
            [".svg"] => "image/svg+xml"
            [".png"] => "image/png"
            [".jpg" | ".jpeg"] => "image/jpeg"
            [".gif"] => "image/gif"
            [".webp"] => "image/webp"
            [".avif"] => "image/avif"
            [".ico"] => "image/x-icon"
            [".woff2"] => "font/woff2"
            [".woff"] => "font/woff"
            [".ttf"] => "font/ttf"
            [".otf"] => "font/otf"
            [".mp3"] => "audio/mpeg"
            [".ogg" | ".oga" | ".opus"] => "audio/ogg"
            [".wav"] => "audio/wav"
            [".flac"] => "audio/flac"
            [".mp4" | ".m4v"] => "video/mp4"
            [".webm"] => "video/webm"
            [".pdf"] => "application/pdf"
            [".zip"] => "application/zip"
            [".gz"] => "application/gzip"
            [_] => "application/octet-stream"
        end
    end
end

# The headers of a thing that has a mark (without its quotes) and maybe a date: 1 when that is
# all of the answer, since the client has it.
[*, x:HttpExchange, type:str, mark:str | date:str] -> [* | done:bool]
word __hf_head
    let x:HttpExchange type:str mark:str date:str in
        x "ETag" mark resp_header
        date.len if x "Last-Modified" date resp_header end
        x "Cache-Control" __hf_header nip not if x "Cache-Control" "no-cache" resp_header end
        x mark date __hf_known? if x 304 resp_status 1 ret end
        x "Content-Type" __hf_header nip not if x type resp_type end
        0
    end
end

# "\"TEXT\"" of numbers.
[*, a:int, b:int | end_:str] -> [* | own mark:str]
word __hf_mark
    64 strbuf_new let a b end_:str sb in
        sb '"' strbuf_append_char a strbuf_append_hex '-' strbuf_append_char b strbuf_append_hex end_ strbuf_append '"' strbuf_append_char
    end strbuf_detach
end

# When a file was changed, as a header says it.
[* | ns:int] -> [* | own date:str]
word __hf_date
    32 strbuf_new let ns sb in
        sb "%a, %d %b %Y %H:%M:%S GMT" ns 1000000000 / 0 strbuf_append_time
    end strbuf_detach
end

# Which part it is: "bytes 2-5/10", or "bytes */10" for none.
[*, x:HttpExchange, first:int, count:int | size:int] -> [*]
word __hf_range
    64 strbuf_new let x:HttpExchange first count size sb in
        defer sb strbuf_free end
        sb "bytes " strbuf_append
        count if first strbuf_append_int '-' strbuf_append_char first count + 1 - strbuf_append_int else '*' strbuf_append_char end
        '/' strbuf_append_char size strbuf_append_int drop
        x "Content-Range" sb strbuf_str resp_header
    end
end

# Two texts as one, in the arena.
[*, a:ptr, s:str | t:str] -> [* | s:str]
word __hf_joined
    let a s:str t:str in
        a s.len t.len + 1 + arena_alloc let p in
            p s memcpy 2drop p s.len + t memcpy 2drop
            p s.len t.len +
        end
    end
end

# Only GET and HEAD are for what is there already.
[* | x:HttpExchange] -> [*]
word __hf_reads
    let x:HttpExchange in
        x req_method is? ["GET" | "HEAD"] not if x 405 resp_status x "Allow" "GET, HEAD" resp_header x "This can only be read.\n" resp_write http_done end
    end
end

# ---------------------------------------------------------------------------
#  Answers
# ---------------------------------------------------------------------------

# Answers with bytes that stay as they are for as long as the program runs, such as an
# `embed`: with a mark, packed when the client takes that.
[*, x:HttpExchange, bytes:str | type:str] -> [*]
word resp_embedded
    let x:HttpExchange bytes:str type:str in
        x __hf_reads
        type __hf_packs? bytes.len HTTP_PACK_LEAST >= and bytes.len HTTP_PACK_MOST <= and let may_pack in
            may_pack if x "Vary" "Accept-Encoding" resp_header end
            may_pack and-if x req_takes_gzip? end let packs in
                bytes crc32c bytes.len packs if "-g" else "" end __hf_mark let mark:str in
                    defer mark str_free end
                    x type mark "" __hf_head if ret end
                    packs if
                        bytes.ptr as int bytes.len "" __hf_mark let which:str in which bytes __hf_packed which str_free end let packed:str in
                            packed.len if x "Content-Encoding" "gzip" resp_header packed bytes! end
                        end
                    end
                    x bytes resp_write
                end
            end
        end
    end
end

struct __HfHow field flags i64 field mode i64 field resolve i64 end

# Opens the file of that path below the folder.
[*, folder:str | path:str] -> [*, file:Fd | err:Err]
word __hf_open
    4096 halloc __HfHow.size blk_alloc as __HfHow let folder:str path:str buf how:__HfHow in
        defer buf hfree how __HfHow.size blk_free end
        folder.len 4095 > path.len 4095 > or if ENAMETOOLONG fail-ret end
        buf folder memcpy 2drop buf folder.len + 0 u8!
        buf O_PATH O_DIRECTORY bor O_CLOEXEC bor 0 syscall.open checked ?ret let at:Fd in
            defer at close ignore end
            buf path memcpy 2drop buf path.len + 0 u8!
            # (NONBLOCK: a pipe is not waited for)
            O_CLOEXEC O_NONBLOCK bor how.flags!  0 how.mode!
            # (RESOLVE_BENEATH and RESOLVE_NO_MAGICLINKS)
            10 how.resolve!
            # (EAGAIN: something was renamed somewhere while a `..` was followed, so the
            # kernel cannot say that it stays below the folder: asked again)
            EAGAIN neg 0 let got tries in
                while got EAGAIN neg == tries 1000 < and do
                    at buf how __HfHow.size syscall.openat2 got! 1 tries+!
                end
                got checked
            end
        end
    end
end

# A path no part of which begins with a dot, or is empty but for the last one.
[* | path:str] -> [* | ok:bool]
word __hf_path?
    let path:str in
        path "/" starts_with? if 0 ret end
        path 0 index_of_byte 0 >= if 0 ret end
        while path.len do
            path '/' cut_char path! let part:str in
                part.len 0 == or-if part.ptr u8@ '.' == end if 0 ret end
            end
        end
        1
    end
end

# A folder was asked for without a / at the end, where the links of its page would lead
# beside it: its last part with one.  (Relative, so it leads nowhere else.)
[* | x:HttpExchange] -> [*]
word __hf_to_folder
    64 strbuf_new let x:HttpExchange sb in
        defer sb strbuf_free end
        x req_path let at:str in
            at '/' last_index_of_byte 1 + let from in
                sb "./" strbuf_append at.ptr from + at.len from - strbuf_append '/' strbuf_append_char drop
            end
        end
        x req_query let q:str in q.len if sb '?' strbuf_append_char q strbuf_append drop end end
        x sb strbuf_str resp_redirect
    end
end

# What the kernel says of an open file.
struct __HfLook
    field file Fd
    field kind i64              # 8: a file, 4: a folder
    field size i64
    field changed i64           # ns since 1970
    field device i64
    field inode i64
end

# Closes it, if there is one.
[* | l:__HfLook] -> [*]
word __hf_unlook __HfLook.file@ let file:Fd in file 0 >= if file close ignore end end end

[*, l:__HfLook | file:Fd] -> [*]
word __hf_look
    144 blk_alloc let l:__HfLook file:Fd st in
        defer st 144 blk_free end
        file l.file!
        file 0 < if ret end
        file st syscall.fstat dup 0 < if file close ignore throw end drop
        st 24 + u32@ 12 shr 15 band l.kind!
        st 48 + @ l.size!
        st 88 + @ 1000000000 * st 96 + @ + l.changed!
        st @ l.device!  st 8 + @ l.inode!
    end
end

[*, a:__HfLook | b:__HfLook] -> [* | bool]
word __hf_same?
    let a:__HfLook b:__HfLook in
        a.inode@ b.inode@ == a.device@ b.device@ == and a.size@ b.size@ == and a.changed@ b.changed@ == and a.kind@ b.kind@ == and
    end
end

enum __HfPacks unknown bytes file none end

# A file that was asked for.  It stays open, with what an answer says of it, for the next ones.
struct __HfFile
    field main __HfLook
    field gz __HfLook           # the packed one beside it, for one that gets smaller
    field looked i64            # when it was seen to be the same (monotonic ms)
    field users i64             # answers that send it now
    field old bool              # it is not among the kept ones: it goes with its last user
    field type str
    field may_pack bool
    field packs __HfPacks       # what is sent to a client that takes packed ones:
    field packed str            # these bytes, the file `gz`, or the same as to others
    field mark str
    field packed_mark str
    field date str
    field about str             # the headers of an answer with it,
    field packed_about str      # and of a packed one
    field bytes str             # all of it, when it is small
end

# How long a file is taken for what it was when it was looked at.
const __HF_LOOK_MS 100
# So many files are kept, and of those of so many bytes the bytes too.
const __HF_FILES 256
const __HF_SMALL 16384

global __hf_files:Map(str __HfFile)  # by the folder and the path
global __hf_files_size               # of all bytes that the files have in memory

[* | f:__HfFile] -> [*]
word __hf_free
    let f:__HfFile in
        f.main.addr __hf_unlook  f.gz.addr __hf_unlook
        __hf_files_size f.packed@ nip f.bytes@ nip + neg +!
        # (one that is not there is 0)
        f.packed@ str_free  f.mark@ str_free  f.packed_mark@ str_free  f.date@ str_free
        f.about@ str_free  f.packed_about@ str_free  f.bytes@ str_free
        f hfree
    end
end

# An answer has sent it.
[* | f:__HfFile] -> [*]
word __hf_left
    let f:__HfFile in
        f.users.addr -1 +!
        f.old@ f.users@ 0 == and if f __hf_free end
    end
end

# It is none of the kept ones any more.
[* | f:__HfFile] -> [*]
word __hf_drop
    let f:__HfFile in
        1 f.old!
        f.users@ 0 == if f __hf_free end
    end
end

[*] -> [*]
word __hf_drop_all
    __hf_files@ foreach let path:str file in file __hf_drop end end
    __hf_files@ smap_clear drop
end

# The headers of an answer with that mark.
[*, f:__HfFile | mark:str] -> [* | about:str]
word __hf_about
    256 strbuf_new let f:__HfFile mark:str sb in
        sb "ETag: " strbuf_append mark strbuf_append "\r\nLast-Modified: " strbuf_append f.date@ strbuf_append "\r\n" strbuf_append
        f.may_pack@ if "Vary: Accept-Encoding\r\n" strbuf_append end
        strbuf_detach
    end
end

# All of an open file; 0 0 when it is another size by now.
[* | l:__HfLook] -> [* | own bytes:str]
word __hf_all
    let l:__HfLook in
        l.size@ 1 + halloc 0 let buf n in
            while n l.size@ < do
                l.file@ buf n + l.size@ n - n syscall.pread64 let got in got 0 <= if buf hfree 0 as ptr 0 ret end got n+! end
            end
            buf n + 0 u8!
            buf n
        end
    end
end

# The file of that path below the folder as it is now.
[*, x:HttpExchange, folder:str | path:str] -> [*, f:__HfFile|0 | err:Err]
word __hf_file_new
    let x:HttpExchange folder:str path:str in
        folder path __hf_open ?ret let file:Fd in
            __HfFile.size halloc as __HfFile let f:__HfFile in
                f __HfFile.size memzero
                f.gz.addr -1 as Fd __hf_look
                f.main.addr file __hf_look
                f.main.kind@ 8 != if f 0 ret end
                path http_type_of f.type!
                f.type@ __hf_packs? f.may_pack!
                f.main.changed@ f.main.size@ "" __hf_mark f.mark!
                f.main.changed@ f.main.size@ "-g" __hf_mark f.packed_mark!
                f.main.changed@ __hf_date f.date!
                f f.mark@ __hf_about f.about!
                f f.packed_mark@ __hf_about f.packed_about!
                # (one that somebody packed already, not older than the file)
                f.may_pack@ if
                    folder x.memory@ path ".gz" __hf_joined __hf_open let gz:Fd err in
                        f.gz.addr err if -1 as Fd else gz end __hf_look
                        err 0 == if
                            f.gz.kind@ 8 == f.gz.changed@ f.main.changed@ >= and if __HfPacks.file f.packs! end
                        end
                    end
                end
                f.main.size@ __HF_SMALL <= if f.main.addr __hf_all f.bytes! __hf_files_size f.bytes@ nip +! end
                f 0
            end
        end
    end
end

# The file of that path below the folder, or an errno.  It is good until __hf_left: see `users`.
[*, x:HttpExchange, folder:str | path:str] -> [*, f:__HfFile|0 | err:Err]
word __hf_file
    let x:HttpExchange folder:str path:str in
        __hf_files@ not if __HF_FILES smap_new __hf_files! end
        x.memory@ folder.len path.len + 1 + arena_alloc folder.len path.len + 1 + let key:str in
            key.ptr folder memcpy 2drop  key.ptr folder.len + 0 u8!  key.ptr folder.len + 1 + path memcpy 2drop
            __hf_files@ key smap_find monotonic_ns 1000000 / let f:__HfFile kept now in
                kept and-if now f.looked@ - __HF_LOOK_MS < end if f 0 ret end
                x folder path __hf_file_new let new:__HfFile err in
                    err as int neg is? [ENFILE | EMFILE] if
                        # (the kept ones hold descriptors)
                        __hf_drop_all 0 kept! x folder path __hf_file_new err! new!
                    end
                    err 0 == kept and if
                        new.main.addr f.main.addr __hf_same? new.gz.addr f.gz.addr __hf_same? and if
                            new __hf_free  now f.looked!  f 0 ret
                        end
                    end
                    kept if __hf_files@ key smap_remove drop drop f __hf_drop end
                    err ?ret
                    now new.looked!
                    new.main.kind@ 8 != if 1 new.old! new 0 ret end
                    __hf_files@ smap_len __HF_FILES >= if __hf_drop_all end
                    __hf_files@ key new smap_set drop
                    new 0
                end
            end
        end
    end
end

# Packs the file, once.
[* | f:__HfFile] -> [*]
word __hf_pack
    let f:__HfFile in
        f.packs@ __HfPacks.unknown != if ret end
        __HfPacks.none f.packs!
        f.main.size@ HTTP_PACK_LEAST < f.main.size@ HTTP_PACK_MOST > or if ret end
        f.bytes@ let bytes:str in
            bytes.len not if f.main.addr __hf_all bytes! end
            bytes.len if
                bytes gzip let packed:str in
                    packed.len bytes.len >= if packed str_free else
                        # (all go, this one with its last answer: what is used comes back at once)
                        __hf_files_size @ packed.len + __HF_KEPT_MOST > if __hf_drop_all end
                        packed f.packed!  __hf_files_size packed.len +!  __HfPacks.bytes f.packs!
                    end
                end
            end
            f.bytes@ nip not if bytes str_free end
        end
    end
end

# Whether the client has it already: then the answer is 304, with these headers.
[*, x:HttpExchange, about:str, mark:str | date:str] -> [* | done:bool]
word __hf_begin
    let x:HttpExchange about:str mark:str date:str in
        # (none that the handler has set: nothing to look for)
        x.headers@ strbuf_len 0 == or-if x "Cache-Control" __hf_header nip not end if x.headers@ "Cache-Control: no-cache\r\n" strbuf_append drop end
        x.headers@ about strbuf_append drop
        x mark date __hf_known? if x 304 resp_status 1 else 0 end
    end
end

# Answers with the file.
[*, x:HttpExchange | f:__HfFile] -> [*]
word __hf_send
    let x:HttpExchange f:__HfFile in
        x "Range" req_field let range:str asked in
            f.may_pack@ asked not and and-if f.packs@ __HfPacks.none != and-if x req_takes_gzip? end end let packs in
                x packs if f.packed_about@ f.packed_mark@ else f.about@ f.mark@ end f.date@ __hf_begin if ret end
                x.typed@ not if x f.type@ resp_type end
                packs if
                    f __hf_pack
                    f.packs@ __HfPacks.none != if x.headers@ "Content-Encoding: gzip\r\n" strbuf_append drop end
                    f.packs@ match
                        [__HfPacks.bytes] => x f.packed@ resp_write ret
                        [__HfPacks.file] => x f.gz.file@ 0 f.gz.size@ resp_file ret
                        [_] =>
                    end
                end
                x.headers@ "Accept-Ranges: bytes\r\n" strbuf_append drop
                # (a part is no use to one that has another version of the rest)
                asked and-if x "If-Range" req_field if let has:str in has f.mark@ streq has f.date@ streq or end else 2drop 1 end end if
                    f.main.size@ range __hf_part let first count in
                        count 0 >= if x first count f.main.size@ __hf_range end
                        count 0 == if x 416 resp_status ret end
                        count 0 > if x 206 resp_status x f.main.file@ first count resp_file ret end
                    end
                end
                f.bytes@ nip f.main.size@ == if x f.bytes@ resp_write else x f.main.file@ 0 f.main.size@ resp_file end
            end
        end
    end
end

# Answers with the file of that path in the folder; 404 when there is none.  The path is
# as a program has it (not percent-encoded) and begins without a /: with web/routes.sl a route's
# last value, else what req_path has after the part that stands for the folder.
#
# A file that is another one now is seen a tenth of a second after the last answer with it
# at the latest: until then it is not looked for again.
[*, x:HttpExchange, folder:str | path:str] -> [*]
word resp_from
    let x:HttpExchange folder:str path:str in
        x __hf_reads
        path __hf_path? not if 404 http_refuse end
        path.len 0 == or-if path "/" ends_with? end if x.memory@ path "index.html" __hf_joined path! end
        x folder path __hf_file let f:__HfFile err in
            err if
                err as int neg is? [ENOENT | ENOTDIR | EXDEV | ELOOP | EACCES | ENAMETOOLONG | ENXIO] if 404 http_refuse end
                err as int throw
            end
            f.users.addr 1 +!
            defer f __hf_left end
            f.main.kind@ 4 == if x __hf_to_folder ret end
            f.main.kind@ 8 != if 404 http_refuse end
            x f __hf_send
        end
    end
end
