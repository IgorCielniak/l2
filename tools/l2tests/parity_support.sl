# parity_support - what the suites that took over tools/c_*_parity.py's
# checks share (test_c_diagnostics, test_c_leak_check, test_c_stack_check,
# test_c_ct_scenarios, test_c_flags, test_c_previews): a run's output as
# Python's subprocess gives it in text mode, cut into lines as
# str.splitlines does, so the recorded texts (tools/l2tests/data/goldens) still match;
# the test suite's files and their meta files; a regular expression
# substitution.
#
#   import ./parity_support.sl

import ./support.sl
import regex.sl
import lang/short_circuit.sl

# ---------------------------------------------------------------------------
#  Text as Python reads it
# ---------------------------------------------------------------------------

# Whether the string has a byte i, and it is in lo..hi.
[*, addr:ptr, len:int, i:int, lo:int | hi:int] -> [* | bool]
word __pt_in?
    let s n i lo hi in
        i n < and-if s i + u8@ dup lo >= swap hi <= and end
    end
end

# At byte i: the length of the well-formed UTF-8 sequence starting there
# (1 to 4), or minus the length of the ill-formed part Python's decoder
# turns into one U+FFFD (the longest start of a well-formed sequence, at
# least one byte: -1 to -3).
[*, addr:ptr, len:int | i:int] -> [* | size:int]
word __pt_seq
    let s n i in
        s i + u8@
        let c in
            c 128 < if 1 ret end
            c 194 < c 244 > or if -1 ret end
            # the second byte's range, and the sequence's length
            c 224 < if 128 191 2
            elif c 224 == if 160 191 3
            elif c 237 == if 128 159 3
            elif c 240 < if 128 191 3
            elif c 240 == if 144 191 4
            elif c 244 == if 128 143 4
            else 128 191 4 end
            let lo hi size in
                s n i 1 + lo hi __pt_in? not if -1 ret end
                2
                begin
                    dup size >= if break end
                    s n i 3 pick + 128 191 __pt_in? not if neg ret end
                    1 +
                again
            end
        end
    end
end

# The bytes as Python's subprocess gives a text mode run's output
# (errors="replace"): UTF-8, where each ill-formed part becomes U+FFFD, with
# \r\n and \r read as \n.  The string itself when there is nothing to
# change, else a new one.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word py-text
    0 0 let s n sb i in
        s n utf8_valid? s n "\r" contains? not and if s n ret end
        n 16 + strbuf_new sb!
        begin
            i n >= if break end
            s i + u8@ 13 == if
                sb 10 strbuf_append_char drop
                1 i+!
                s n i 10 10 __pt_in? if 1 i+! end
            else
                s n i __pt_seq
                dup 0 > if
                    sb s i + 2 pick strbuf_append drop
                else
                    neg
                    sb 239 strbuf_append_char 191 strbuf_append_char 189 strbuf_append_char drop
                end
                i+!
            end
        again
        sb strbuf_detach
    end
end

# The length of the line boundary str.splitlines sees at byte i of UTF-8
# text (\n, \r, \r\n, \v, \f, \x1c, \x1d, \x1e, U+0085, U+2028, U+2029), or
# 0.
[*, addr:ptr, len:int | i:int] -> [* | size:int]
word __pt_eol
    let s n i in
        s i + u8@
        let c in
            c 13 == if s n i 1 + 10 10 __pt_in? if 2 else 1 end ret end
            c 10 == c 11 == or c 12 == or c 28 >= c 30 <= and or if 1 ret end
            c 194 == if s n i 1 + 133 133 __pt_in? if 2 else 0 end ret end
            c 226 == if
                s n i 1 + 128 128 __pt_in? s n i 2 + 168 169 __pt_in? and
                if 3 else 0 end ret
            end
            0
        end
    end
end

# The lines of UTF-8 text as Python's str.splitlines gives them: parts of
# the text (a string list), split at each line boundary (__pt_eol), where
# one at the end does not start another line.
[*, addr:ptr | len:int] -> [* | sl:List(str)]
word py-splitlines
    0 0 0 let s n sl i start in
        strlist_new sl!
        begin
            i n >= if break end
            s n i __pt_eol
            dup if
                sl s start + i start - strlist_push sl!
                i + dup i! start!
            else
                drop 1 i+!
            end
        again
        start n < if sl s start + n start - strlist_push sl! end
        sl
    end
end

# Whether the code point is white space to Python's str.isspace (and so
# its rstrip and its regular expressions' \s).
[* | cp:int] -> [* | bool]
word py-space?
    let c in
        c 9 >= c 13 <= and
        c 28 >= c 32 <= and or
        c 133 == or c 160 == or c 5760 == or
        c 8192 >= c 8202 <= and or
        c 8232 == or c 8233 == or c 8239 == or c 8287 == or c 12288 == or
    end
end

# The UTF-8 string without white space at its end (Python's str.rstrip):
# a part of it.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word py-rstrip
    let s n in
        begin
            n 0 == if break end
            n 1 -
            # (back to the start of the last character)
            begin
                dup 0 == if break end
                dup s + u8@ 192 band 128 != if break end
                1 -
            again
            let j in
                s j + n j - utf8_decode drop py-space? not if break end
                j n!
            end
        again
        s n
    end
end

# A run's output as a Python test reads it: py-text, then py-splitlines.
[*, addr:ptr | len:int] -> [* | sl:List(str)]
word py-lines py-text py-splitlines end

# The strings of the list, each followed by a newline ("".join(line + "\n"
# for line in ...); a new string).
[* | sl:List(str)] -> [*, addr:ptr | len:int]
word join-lines
    let sl in
        64 strbuf_new
        sl strlist_len for j in j sl swap strlist_get strbuf_append 10 strbuf_append_char end
        strbuf_detach
    end
end

# Python's re.sub(pattern, repl, text): every match of the pattern replaced
# by repl (\1 for a group; a new string).
[*, addr:ptr, len:int, pattern:ptr, pattern_len:int, repl:ptr | repl_len:int] -> [*, addr:ptr | len:int]
word re-sub
    let s n p pn r rn in
        p pn 0 regex_compile
        dup 0 == if drop "a bad pattern: " p pn str_cat fail-test s n ret end
        dup s n r rn regex_replace rot regex_free
    end
end

# The text with the numbers of generated labels written as N
# (L_while_end_12 -> L_while_end_N; a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word labels "L_([a-z_]+)_\\d+" "L_\\1_N" re-sub end

# ---------------------------------------------------------------------------
#  The test suite's files
# ---------------------------------------------------------------------------

global __pt_found
global __pt_suffix
global __pt_suffixn

# walk's callback: keeps (a copy of) the path of a file whose name ends
# with the suffix.
[*, path:ptr, path_len:int | type:any] -> [*]
word __pt_collect
    let p pn type in
        type DT_DIR == if ret end
        p pn __pt_suffix @ __pt_suffixn @ ends_with? not if ret end
        __pt_found @ p pn "" str_cat strlist_push __pt_found!
    end
end

# The files under the directory (relative to the root; it is the working
# directory) whose names end with the suffix, at any depth, as paths from
# the root, sorted (Python's rglob("*SUFFIX")).
[*, dir:ptr, dir_len:int, suffix:ptr | suffix_len:int] -> [* | sl:List(str)]
word files-under
    __pt_suffixn! __pt_suffix!
    strlist_new __pt_found!
    q( __pt_collect ) walk ignore
    __pt_found @ strlist_sort
end

# Whether a directory of the path is named build ("build" in Python's
# path.parts).
[*, path:ptr | path_len:int] -> [* | bool]
word in-build?
    2dup "/build/" contains? -rot "build/" starts_with? or
end

# The files directly in the directory whose names end with the suffix, as
# paths from the root, sorted (Python's glob("*SUFFIX")).
[*, dir:ptr, dir_len:int, suffix:ptr | suffix_len:int] -> [* | sl:List(str)]
word files-in
    let d dn x xn in
        strlist_new
        d dn listdir
        dup 0 < if drop ret end
        let dl in
            dl dl_len for j in
                j dl swap dl_name
                2dup x xn ends_with? if
                    d dn 2swap path_join strlist_push
                else 2drop end
            end
            dl dl_free
        end
    end
end

# The path with its extension replaced by the suffix (Python's
# with_suffix: a/b.sl ".expected" -> a/b.expected; a new string).
[*, path:ptr, path_len:int, suffix:ptr | suffix_len:int] -> [*, addr:ptr | len:int]
word with-suffix
    2swap 2dup path_ext nip - 2swap str_cat
end

# Whether the JSON value is true to Python (not missing, null, false, 0,
# "", [] or {}).
[* | node:ptr] -> [* | bool]
word truthy?
    let j in
        j json_type match
            [JSON_BOOL] => j json_bool
            [JSON_INT] => j json_int 0 !=
            [JSON_NUMBER] => j json_str "0" streq not
            [JSON_STRING] => j json_str nip 0 !=
            [JSON_ARRAY] => j json_len 0 !=
            [JSON_OBJECT] => j json_len 0 !=
            [_] => 0
        end
    end
end

# A test's meta file (the source's .meta.json), parsed; an empty object
# when it has none.
[*, source:ptr | source_len:int] -> [* | node:ptr]
word meta-of
    ".meta.json" with-suffix
    file_read if json_parse else 2drop 0 end
    dup 0 == if drop json_new_object end
end

# Whether the meta file's key is true (truthy?).
[*, meta:ptr, key:ptr | key_len:int] -> [* | bool]
word meta? json_get truthy? end

# Whether item i is the shard's (of SHARDS that split a list among them).
[*, i:int, shard:int | shards:int] -> [* | bool]
word shard? let i sh n in i n % sh == end end

# ---------------------------------------------------------------------------
#  Recorded output
# ---------------------------------------------------------------------------

# support.sl's golden for one item of a loop: a key with nothing recorded
# is a failed check that does not end the test, so the loop's other items
# are still checked.
[*, name:ptr, name_len:int, key:ptr, key_len:int, text:ptr | text_len:int] -> [*]
word golden-each
    let nm nmn k kn t tn in
        "L2_UPDATE_GOLDENS" env-set? not if
            nm nmn golden-doc k kn json_get 0 == if
                "no recorded output for '" k kn str_cat "' in tools/l2tests/data/goldens/" str_cat
                nm nmn str_cat ".json (record it: L2_UPDATE_GOLDENS=1)" str_cat
                "" assert-str=
                ret
            end
        end
        nm nmn k kn t tn golden
    end
end
