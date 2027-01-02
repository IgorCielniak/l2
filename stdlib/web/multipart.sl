# web/multipart - a form with files (multipart/form-data), read piece by piece
#
#   import web/multipart.sl
#
#   # <form method="post" enctype="multipart/form-data">
#   #   <input name="title"> <input type="file" name="file" multiple>
#   [* | x:HttpExchange] -> [*]
#   word taken
#       let x:HttpExchange in
#           x multipart_open let m:Multipart in
#               while m multipart_next do
#                   m.name@ "title" streq if m 1000 multipart_text title!
#                   elif m.is_file@ if
#                       begin m buf 65536 multipart_read let n in n 0 == if break end fd buf n write_all end again
#                   end
#               end
#           end
#       end
#   end
#
#   multipart_open   [* | x:HttpExchange] -> [* | m:Multipart]
#   multipart_next   [* | m:Multipart] -> [* | bool]
#   multipart_read   [*, m:Multipart, buf:ptr | n:int] -> [* | n:int]
#   multipart_text   [*, m:Multipart | most:int] -> [* | s:str]
#
# The parts come in the order they were sent in, which is the form's: fields that
# say what to do with a file stand before it in the page.  Nothing is
# kept but 64 KB: how much may come is for the caller to say, who counts what
# multipart_read gives.  A file's name is what the sender says; it may hold
# anything ("../x" too), so no path is made of it unlooked at.
#
# A form that sends no file is one of web/routes.sl's form_field; a body that is not
# multipart/form-data is a 415, one that is broken or cut off a 400.
# Texts and the reader are good until the handler returns.

import ../stdlib.sl
import ../str.sl
import ../arena.sl
import ../blk.sl
import ../lang/short_circuit.sl
import server.sl

const __MP_ROOM 65536
const __MP_HEAD 8192            # the most bytes of a part's head,
const MULTIPART_PARTS 1000      # and so many parts

enum __MpAt between inside over end

struct Multipart
    field name str              # the field's
    field file_name str         # and the file's, "" when none was chosen
    field type str              # its Content-Type, or ""
    field is_file bool
    field x HttpExchange*
    field line str              # what stands between two parts
    field room ptr
    field start i64
    field have i64
    field clear i64             # so many bytes from start on are the part's
    field at __MpAt
    field parts i64
end

# The value of NAME=VALUE among what follows a header's first ; .  VALUE may
# stand in quotes, where \" is a quote.
[*, head:str | name:str] -> [*, value:str | found:bool]
word __mp_param
    0 0 0 let s:str name:str i from ours in
        while i s.len < do
            # (values in quotes are read below, so this ; is between two)
            while i s.len < and-if s.ptr i + u8@ ';' != end do 1 i+! end
            1 i+!
            i from!
            while i s.len < and-if s.ptr i + u8@ is? ['=' | ';'] not end do 1 i+! end
            i s.len >= if break end
            s.ptr i + u8@ ';' == if continue end
            s.ptr from + i from - trim name streq_ci ours!
            1 i+!
            i s.len < and-if s.ptr i + u8@ '"' == end if
                1 i+!
                # (memory for the one that is asked for only: a head may have thousands)
                ours if arena_current s.len arena_alloc else 0 end 0 let to n in
                    begin
                        i s.len >= if "" 0 ret end
                        s.ptr i + u8@ let c in
                            1 i+!
                            c '"' == if break end
                            c '\\' == i s.len < and and-if s.ptr i + u8@ is? ['"' | '\\'] end if s.ptr i + u8@ c! 1 i+! end
                            ours if to n + c u8! end 1 n+!
                        end
                    again
                    ours if to n 1 ret end
                end
            else
                i from!
                while i s.len < and-if s.ptr i + u8@ ';' != end do 1 i+! end
                ours if s.ptr from + i from - trim 1 ret end
            end
        end
        "" 0
    end
end

# Reads the head of the form.
[* | x:HttpExchange] -> [* | m:Multipart]
word multipart_open
    let x:HttpExchange in
        x "Content-Type" req_field drop let type:str in
            type ';' cut_char 2drop trim "multipart/form-data" streq_ci not if 415 http_refuse end
            type "boundary" __mp_param let line:str found in
                found not line.len 1 < or line.len 70 > or if 400 http_refuse end
                arena_current let memory in
                    memory Multipart.size arena_zalloc as Multipart let m:Multipart in
                        x m.x!  "" m.name!  "" m.file_name!  "" m.type!
                        memory line.len 4 + arena_alloc let at in
                            at "\r\n--" memcpy 2drop  at 4 + line memcpy 2drop
                            at line.len 4 + m.line!
                        end
                        # (the first line has no end of a line before it)
                        memory __MP_ROOM arena_alloc m.room!
                        m.room@ "\r\n" memcpy 2drop  2 m.have!
                        __MpAt.inside m.at!
                        m
                    end
                end
            end
        end
    end
end

# More of the body: a form that ends before its last line is a 400.
[* | m:Multipart] -> [*]
word __mp_fill
    let m:Multipart in
        m.start@ if
            m.room@ m.room@ m.start@ + m.have@ m.start@ - memmove
            m.have@ m.start@ - m.have!  0 m.start!
        end
        m.x@ m.room@ m.have@ + __MP_ROOM m.have@ - req_read let n in
            n 0 <= if 400 http_refuse end
            n m.have+!
        end
    end
end

# Up to n bytes of the part: how many, 0 at its end.
[*, m:Multipart, buf:ptr | n:int] -> [* | n:int]
word multipart_read
    let m:Multipart buf n in
        m.at@ __MpAt.inside != n 0 <= or if 0 ret end
        begin
            m.clear@ if
                n m.clear@ min let k in
                    buf m.room@ m.start@ + k memcpy 2drop
                    k m.start+!  k neg m.clear+!
                    k ret
                end
            end
            m.room@ m.start@ + m.have@ m.start@ - m.line@ index_of let i in
                i 0 == if
                    m.line@ nip m.start+!  __MpAt.between m.at!
                    0 ret
                end
                # (its last bytes may be the beginning of that line)
                i 0 > if i else m.have@ m.start@ - m.line@ nip 1 - - 0 max end m.clear!
            end
            m.clear@ not if m __mp_fill end
        again
    end
end

# A header's name and value.
[*, m:Multipart, name:str | value:str] -> [*]
word __mp_header
    let m:Multipart name:str value:str in
        name "Content-Disposition" streq_ci if
            value "name" __mp_param drop m.name!
            value "filename" __mp_param m.is_file! m.file_name!
        elif name "Content-Type" streq_ci if value m.type! end
    end
end

# Goes to the next part, over what is left of this one: 0 when there is none.
[* | m:Multipart] -> [* | bool]
word multipart_next
    let m:Multipart in
        m.at@ __MpAt.over == if 0 ret end
        4096 blk_alloc let buf in
            defer buf 4096 blk_free end
            while m buf 4096 multipart_read do end
        end
        # what comes after the line: -- at the end, else its end and the part's head
        while m.have@ m.start@ - 2 < do m __mp_fill end
        m.room@ m.start@ + 2 "--" streq if __MpAt.over m.at! 0 ret end
        m.parts@ MULTIPART_PARTS >= if 413 http_refuse end
        1 m.parts+!
        0 let len in
            begin
                m.room@ m.start@ + m.have@ m.start@ - "\r\n\r\n" index_of len!
                len 0 >= if break end
                m.have@ m.start@ - __MP_HEAD > if 400 http_refuse end
                m __mp_fill
            again
            m.room@ m.start@ + 2 "\r\n" streq not if 400 http_refuse end
            "" m.name!  "" m.file_name!  "" m.type!  0 m.is_file!
            # (a part without a head has the empty line at once)
            len if
                arena_current m.room@ m.start@ + 2 + len 2 - arena_strdup let head:str in
                    while head.len do
                        head '\n' cut_char let line:str rest:str in
                            rest head!
                            line ':' cut_char let name:str value:str in m name trim value trim __mp_header end
                        end
                    end
                end
            end
            len 4 + m.start+!
        end
        0 m.clear!
        __MpAt.inside m.at!
        1
    end
end

# The whole part as a text: 413 when it has more than `most` bytes.
[*, m:Multipart | most:int] -> [* | s:str]
word multipart_text
    let m:Multipart most in
        # (memory for what comes, not for the most that may)
        arena_current most 1 + 256 min 0 let memory room n in
            memory room 1 + arena_alloc let to in
                begin
                    m to n + room n - multipart_read let k in
                        k 0 == if break end
                        k n+!
                        n most > if 413 http_refuse end
                    end
                    n room == if
                        most 1 + room 4 * min room!
                        memory room 1 + arena_alloc to n memcpy drop to!
                    end
                again
                to n + 0 u8!
                to n
            end
        end
    end
end
