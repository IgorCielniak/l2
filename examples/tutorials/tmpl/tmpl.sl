# tmpl - fills in the {names} of a text: a C library written in L2
#
#   cc -c -fPIC call.c -o call.o
#   l2s tmpl.sl call.o --artifact shared --c-abi --emit-header -o libtmpl.so
#
# The library of docs/tutorials/c_library.md.  card.c is a C program that uses it.

import stdlib.sl
import str.sl
import strbuf.sl
import enum.sl

# Calls lookup(name, len, user): see call.c.
extern const char* tmpl_call_lookup(void* lookup, const char* name, size_t len, void* user)

enum TmplStatus ok unclosed unknown end

# Where a text is wrong; both count from 1.
struct TmplError
  field line i64
  field column i64
end

#__set-place [*, err:TmplError, text, len | at] -> [*]
# The line and column of byte `at`, for an err that is not NULL.
word __set-place
  let err:TmplError text:str at in
    err not if ret end
    1 1 let line column in
      at for i in
        text.ptr i + c@ '\n' == if line 1 + line! 1 column! else column 1 + column! end
      end
      line err.line!  column err.column!
    end
  end
end

#tmpl-render [*, text:str, lookup:ptr, user:ptr | err:TmplError] -> [*, out:str | status:TmplStatus]
# The text with each {name} replaced by what lookup says, a new string for
# tmpl_free.  When the text is wrong, out is NULL and err says where.
word tmpl-render
  let text:str lookup user err:TmplError in
    text.len 64 + strbuf_new 0 let sb at in
      while at text.len < do
        text.ptr at + text.len at - '{' index_of_byte let open in
          open 0 < if text.len at - open! end
          sb text.ptr at + open strbuf_append sb!
          at open + at!
        end
        at text.len >= if break end
        # (at the {)
        text.ptr at + text.len at - '}' index_of_byte let close in
          close 0 < if
            err text at __set-place
            sb strbuf_free 0 0 TmplStatus.unclosed ret
          end
          lookup text.ptr at + 1 + close 1 - user tmpl_call_lookup let value in
            value not if
              err text at __set-place
              sb strbuf_free 0 0 TmplStatus.unknown ret
            end
            sb value dup strlen strbuf_append sb!
          end
          at close + 1 + at!
        end
      end
      sb strbuf_detach TmplStatus.ok
    end
  end
end

#tmpl-free [* | out:str] -> [*]
# Gives a string of tmpl_render back.
word tmpl-free
  over if str_free else 2drop end
end
