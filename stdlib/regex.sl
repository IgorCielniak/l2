# regex - regular expressions (a backtracking matcher)
#
#   "^(\\w+)=(\\d+)$" REGEX_MULTILINE regex_compile    # re, or 0 (see regex_error)
#   dup "x=1\nlimit=42\n" regex_search if
#       dup 2 regex_group ...                         # start end of the digits
#   end
#   regex_free
#
#   "limit=42" "=\\d+$" regex_matches?                # 1
#
# A pattern that stands in the source is better made into words with code of
# its own, by regex_words.sl.
#
# Text held in pieces is searched without joining them: regex_search_pieces
# (an array of address, length pairs) and regex_search_chunks (a quotation
# that hands the chunks out), both as regex_search_from.
#
# The syntax is Python's re module's, on bytes:
#   .            any byte but a newline (any byte with REGEX_DOTALL)
#   [abc] [a-z] [^...]   a set of bytes (escapes and \d \w \s inside)
#   \d \w \s     a digit, a word byte (letter, digit, _), white space;
#   \D \W \S     their complements
#   \b \B        a word boundary, not one; \A \Z the start, the end
#   \1 to \9    what group 1 to 9 matched (it fails when the group took no
#                part in the match; with REGEX_ICASE either case)
#   \n \t \r \f \v \0 \xHH   those bytes; \ before any other byte: the byte
#   ^ $          the start and the end (before a final newline too), or of
#                any line with REGEX_MULTILINE
#   (...)        a group (numbered from 1 by its "("); (?P<name>...) one
#                too (the name is not kept); (?:...) one without a
#                number; (?i) (?m) (?s) at the start set REGEX_ICASE,
#                REGEX_MULTILINE, REGEX_DOTALL
#   (?=...) (?!...)    what follows matches, does not match (taking none
#                of it)
#   (?<=...) (?<!...)  what comes before matches, does not match (a part of
#                a fixed width: "look-behind requires fixed-width pattern"
#                else); the groups in a look-around keep no place
#   a|b          either
#   * + ? {n} {n,} {,m} {n,m}   repetition, greedy; followed by ? lazy
#
# Matching backtracks, as Python's does; a repetition whose part matches
# nothing stops repeating.  A search that takes long for its text notes the
# choices that failed and takes none twice, so (a*)*b is no slower than
# the text is long; with a back-reference, or a look-around that has a choice
# or a group in it, it cannot, and gives up (finds nothing) after 50 million
# choices and 64 more for each byte of the text.  A pattern that
# would make over 100000 instructions (repetitions of repetitions), or one
# with groups over 200 deep, is refused.  A compiled regex is not for two threads at once.

import stdlib.sl
import hma.sl
import strbuf.sl
import str.sl
import arr.sl
import gvars.sl
import quot.sl

const REGEX_ICASE 1
const REGEX_MULTILINE 2
const REGEX_DOTALL 4

# Instructions (3 cells: the operation and its two operands) and the nodes
# of a parsed pattern share the numbers of the operations that match a byte
# or a position.
# (a choice's cell holds more: __re_note_ways)
const __RE_CHAR 0
const __RE_ANY 1
const __RE_ANYNL 2
const __RE_CLASS 3
const __RE_SPLIT 4
const __RE_JMP 5
const __RE_SAVE 6
const __RE_MATCH 7
const __RE_BOL 8
const __RE_EOL 9
const __RE_WORDB 10
const __RE_NWORDB 11
const __RE_STRBEG 12
const __RE_STREND 13
const __RE_PROGRESS 14
const __RE_LOOKI 15
const __RE_LOOKEND 16
const __RE_BREF 17
const __RE_CAT 20
const __RE_ALT 21
const __RE_REP 22
const __RE_GROUP 23
const __RE_EMPTY 24
const __RE_LOOK 25

# A compiled regex (heap allocated, 10 cells and the matcher's):
#   [re +  0]  the instructions
#   [re +  8]  their number
#   [re + 16]  the number of groups, the whole match (group 0) included
#   [re + 24]  the number of capture cells (2 per group, then 1 for each
#              repetition that has to check its progress)
#   [re + 32]  the capture cells
#   [re + 40]  the backtracking stack (2 cells an entry)
#   [re + 48]  its capacity in entries
#   [re + 56]  how a match can start: 0 anywhere, 1 with the byte at
#              [re + 64], 2 at the start of a line, 3 at the start only
#
# The compiler's state are the program's cells, and so are a few of the
# matcher's, so once threads run,
# regex_compile and regex_search_from take a lock: threads compile and
# search one at a time (each with regexes of its own: a regex keeps its
# captures).  The last error (regex_error) is each thread's.

global __re_p
# (the lock: core.sl's _tls_lock)
global __re_lock
global __re_n
global __re_i
global __re_flags
global __re_ng
global __re_nreg
global __re_deep                # the groups the cursor is in, and the repetitions of repetitions so far
#_re_error_at [*] -> [* | addr:ptr]
# Where the last mistake was found (for regex_words.sl).
inline word _re_error_at tls TLS_REGEX 48 + + end
#_re_error [*] -> [* | addr:ptr]
# The number of the last mistake, 0 for none.
inline word _re_error tls TLS_REGEX 56 + + end
global __re_prog
global __re_nprog
global __re_cap
global __re_set

# The matcher's state is in the cells after a regex's own (its instructions,
# captures and stack are the cells above; __rx is the regex):
#   [re +  80]  the position in the text
#   [re +  88]  the next instruction's number
#   [re +  96]  the entries on the backtracking stack
#   [re + 104]  where a look-around's entries start
#   [re + 112]  the window: a byte at p, 0 <= p - lo < size, is at this + p
#   [re + 120]  lo
#   [re + 128]  size
#   [re + 136]  the length of the text
#   [re + 144]  the steps taken (choices), and when to stop for them
#   [re + 152]    (see __rx_memo)
#   [re + 160]  the bits of the choices taken (see __rx_memo; 0: none)
#   [re + 168]  the position of the first of them
#   [re + 176]  how many repetitions check their progress
#   [re + 184]  the steps after which a search gives up
#   [re + 192]  the size of the bits in bytes
#   [re + 200]  where the match being tried starts (-1: in a look-around)
#   [re + 208]  where a match of nothing does not count (-1: nowhere)
global __rx
inline word __rx_sp __rx @ 80 + end
inline word __rx_pc __rx @ 88 + end
inline word __rx_top __rx @ 96 + end
inline word __rx_floor __rx @ 104 + end
inline word __rx_t __rx @ 112 + end
inline word __rx_lo __rx @ 120 + end
inline word __rx_size __rx @ 128 + end
inline word __rx_n __rx @ 136 + end
inline word __rx_steps __rx @ 144 + end
inline word __rx_event __rx @ 152 + end
inline word __rx_seen __rx @ 160 + end
inline word __rx_prog __rx @ end
inline word __rx_caps __rx @ 32 + end
inline word __rx_limit __rx @ 184 + end
inline word __rx_seen_size __rx @ 192 + end
inline word __rx_start __rx @ 200 + end
inline word __rx_must __rx @ 208 + end
const __RX_SIZE 216
# The text in chunks (0 for contiguous text): 3 cells a chunk (where it starts in
# the text, its address, its length), their number, the one found last.
global __rx_ch
global __rx_cn
global __rx_ci

# The mistakes a pattern can have.  (Numbers, not texts: a text is one value
# where regex_words.sl runs the parser, in compile-time code.)
const __RE_E_HEX 1
const __RE_E_SET 2
const __RE_E_RANGE 3
const __RE_E_GROUP 4
const __RE_E_ESCAPE 5
const __RE_E_OPEN 6
const __RE_E_DEEP 7
const __RE_E_BEHIND 8
const __RE_E_NAME 9
const __RE_E_SYNTAX 10
const __RE_E_NOTHING 11
const __RE_E_ORDER 12
const __RE_E_COUNT 13
const __RE_E_LARGE 14
const __RE_E_MEMORY 15
const __RE_E_CLOSE 16

#_re_message [* | n:int] -> [*, addr:ptr | len:int]
word _re_message
    let n in
        n __RE_E_HEX == if "bad escape \\x" ret end
        n __RE_E_SET == if "unterminated character set" ret end
        n __RE_E_RANGE == if "bad character range" ret end
        n __RE_E_GROUP == if "invalid group reference" ret end
        n __RE_E_ESCAPE == if "bad escape (end of pattern)" ret end
        n __RE_E_OPEN == if "missing ), unterminated subpattern" ret end
        n __RE_E_DEEP == if "pattern nested too deep (over 200)" ret end
        n __RE_E_BEHIND == if "look-behind requires fixed-width pattern" ret end
        n __RE_E_NAME == if "missing >, unterminated name" ret end
        n __RE_E_SYNTAX == if "unsupported group syntax after (?" ret end
        n __RE_E_NOTHING == if "nothing to repeat" ret end
        n __RE_E_ORDER == if "min repeat greater than max repeat" ret end
        n __RE_E_COUNT == if "repetition count too large (over 1000)" ret end
        n __RE_E_LARGE == if "pattern too large (over 100000 instructions)" ret end
        n __RE_E_MEMORY == if "out of memory" ret end
        n __RE_E_CLOSE == if "unbalanced parenthesis" ret end
        ""
    end
end

#regex_error [*] -> [*, addr:ptr | len:int]
# Why the last regex_compile failed (an empty string when it did not).
word regex_error _re_error @ _re_message end

#__re_fail [* | n:int] -> [*]
# Records the first mistake found in the pattern.
word __re_fail
    _re_error @ 0 == if _re_error swap ! _re_error_at __re_i @ ! else drop end
end

#__re_isdigit [* | c:int] -> [* | flag:flag]
word __re_isdigit dup '0' >= swap '9' <= and end

#__re_isalpha [* | c:int] -> [* | flag:flag]
word __re_isalpha 32 bor dup 'a' >= swap 'z' <= and end

#__re_isword [* | c:int] -> [* | flag:flag]
# Whether c is a letter, a digit or "_" (-1, no byte, is not).
word __re_isword
    dup '_' == if drop 1 ret end
    dup __re_isdigit if drop 1 ret end
    __re_isalpha
end

# ---------------------------------------------------------------------------
#  Parsing
# ---------------------------------------------------------------------------

#__re_node [*, kind:int, a | b] -> [* | node:ptr]
# A node of the parsed pattern (5 cells: kind a b c d).  A sequence or
# alternatives are a node of the first and the rest, a chain as long as the
# pattern that is walked in a loop; what is inside a group or a repetition
# is a call deeper, and __re_deeper bounds that.
word __re_node
    let k a b in
        40 halloc
        dup k ! dup 8 + a ! dup 16 + b ! dup 24 + 0 ! dup 32 + 0 !
    end
end

#__re_empty [*] -> [* | node:ptr]
word __re_empty __RE_EMPTY 0 0 __re_node end

#__re_free_node [* | node:ptr] -> [*]
# Frees a parsed pattern (each instruction has a copy of its set).
word __re_free_node
    begin
        dup 0 == if drop ret end
        let nd in
            nd @ nd 8 + @ nd 16 + @ nd hfree
            let k a b in
                k __RE_CLASS == if a hfree end
                k __RE_REP == k __RE_GROUP == or k __RE_LOOK == or k __RE_CAT == or k __RE_ALT == or if
                    a __re_free_node
                end
                k __RE_CAT == k __RE_ALT == or not if ret end
                b
            end
        end
    again
end

#__re_peek [*] -> [* | c:int]
# The next byte of the pattern, -1 at its end or after a mistake.
word __re_peek
    _re_error @ 0 > __re_i @ __re_n @ >= or if -1 ret end
    __re_p @ __re_i @ + u8@
end

#__re_peek2 [*] -> [* | c:int]
# The byte after the next one, or -1.
word __re_peek2
    _re_error @ 0 > __re_i @ 1 + __re_n @ >= or if -1 ret end
    __re_p @ __re_i @ + 1 + u8@
end

#__re_adv [*] -> [*]
word __re_adv __re_i dup @ 1 + ! end

#__re_next [*] -> [* | c:int]
# Takes the next byte (-1 at the end).
word __re_next __re_peek __re_adv end

#__re_newset [*] -> [* | set:ptr]
# An empty set of bytes (256 flags).
word __re_newset 256 halloc dup 256 memzero end

#__re_set_add1 [* | c:int] -> [*]
# Adds a byte to the set being built (and its other case with
# REGEX_ICASE).
word __re_set_add1
    dup __re_set @ + 1 u8!
    __re_flags @ REGEX_ICASE band if
        dup __re_isalpha if dup 32 bxor __re_set @ + 1 u8! end
    end
    drop
end

#__re_set_range [*, lo:int | hi:int] -> [*]
# Adds the bytes from lo to hi.
word __re_set_range
    let lo hi in
        lo while dup hi <= do dup __re_set_add1 1 + end drop
    end
end

#__re_class_escape? [* | c:int] -> [* | flag:flag]
# Whether \c stands for a set: d D w W s S.
word __re_class_escape?
    32 bor dup 'd' == over 'w' == or swap 's' == or
end

#__re_put_range [*, lo:int | hi:int] -> [*]
# Adds the bytes from lo to hi, as they are.
word __re_put_range over - 1 + swap __re_set @ + swap 1 memset_bytes end

#__re_add_escape [* | e:int] -> [*]
# Adds the bytes of \e to the set being built.
word __re_add_escape
    let e in
        e 'd' == if '0' '9' __re_put_range
        elif e 'D' == if 0 47 __re_put_range 58 255 __re_put_range
        elif e 'w' == if
            '0' '9' __re_put_range 'A' 'Z' __re_put_range '_' '_' __re_put_range 'a' 'z' __re_put_range
        elif e 'W' == if
            0 47 __re_put_range 58 64 __re_put_range 91 94 __re_put_range 96 96 __re_put_range 123 255 __re_put_range
        elif e 's' == if 9 13 __re_put_range 32 32 __re_put_range
        else 0 8 __re_put_range 14 31 __re_put_range 33 255 __re_put_range end
    end
end

#__re_escape_char [* | c:int] -> [* | byte:byte]
# The byte \c stands for (c after the backslash, taken).
word __re_escape_char
    dup 'n' == if drop 10 ret end
    dup 't' == if drop 9 ret end
    dup 'r' == if drop 13 ret end
    dup 'f' == if drop 12 ret end
    dup 'v' == if drop 11 ret end
    dup 'a' == if drop 7 ret end
    dup '0' == if drop 0 ret end
    dup 'x' == if
        drop
        __re_peek hex_digit_value __re_peek2 hex_digit_value
        2dup 0 >= swap 0 >= and if __re_adv __re_adv swap 16 * + ret end
        2drop __RE_E_HEX __re_fail 0 ret
    end
end

#__re_lit [* | c:int] -> [* | node:ptr]
# A node matching the byte (either case with REGEX_ICASE).
word __re_lit
    __re_flags @ REGEX_ICASE band over __re_isalpha and if
        __re_newset __re_set!
        __re_set_add1
        __RE_CLASS __re_set @ 0 __re_node ret
    end
    __RE_CHAR swap 0 __re_node
end

#__re_class_atom [*] -> [* | c:int]
# A byte of a set ([...]); \d and the like give -2 - the letter.
word __re_class_atom
    __re_next
    dup '\\' == if
        drop __re_next
        dup -1 == if ret end
        dup __re_class_escape? if 2 + neg ret end
        # (\b in a set is a backspace)
        dup 'b' == if drop 8 ret end
        __re_escape_char
    end
end

#__re_class_item [*] -> [*]
# Adds a byte, a range or \d and the like to the set being built.
word __re_class_item
    __re_class_atom
    dup -1 == if drop __RE_E_SET __re_fail ret end
    dup 0 < if neg 2 - __re_add_escape ret end
    __re_peek '-' == __re_peek2 ']' != and __re_peek2 -1 != and if
        __re_adv __re_class_atom
        dup 0 < if 2drop __RE_E_RANGE __re_fail ret end
        2dup > if 2drop __RE_E_RANGE __re_fail ret end
        __re_set_range
    else
        dup __re_set_range
    end
end

#__re_class [*] -> [* | node:ptr]
# A set of bytes: [...] (the "[" taken).
word __re_class
    __re_newset __re_set!
    0
    __re_peek '^' == if __re_adv drop 1 end
    __re_peek ']' == if __re_adv ']' __re_set_add1 end
    begin
        __re_peek
        dup -1 == if drop __RE_E_SET __re_fail break end
        ']' == if __re_adv break end
        __re_class_item
    again
    if
        0 while dup 256 < do
            __re_set @ over + dup u8@ 1 bxor u8!
            1 +
        end drop
    end
    __RE_CLASS __re_set @ 0 __re_node
end

#__re_backref [* | n:int] -> [* | node:ptr]
# \n, the text group n matched (a group opened before it).
word __re_backref
    dup __re_ng @ >= if
        drop __RE_E_GROUP __re_fail __re_empty ret
    end
    __RE_BREF swap __re_flags @ REGEX_ICASE band 0 != __re_node
end

#__re_escape [*] -> [* | node:ptr]
# What follows a backslash (taken).
word __re_escape
    __re_next
    dup -1 == if drop __RE_E_ESCAPE __re_fail __re_empty ret end
    dup 'b' == if drop __RE_WORDB 0 0 __re_node ret end
    dup 'B' == if drop __RE_NWORDB 0 0 __re_node ret end
    dup 'A' == if drop __RE_STRBEG 0 0 __re_node ret end
    dup 'Z' == over 'z' == or if drop __RE_STREND 0 0 __re_node ret end
    dup '1' >= over '9' <= and if '0' - __re_backref ret end
    dup __re_class_escape? if
        __re_newset __re_set! __re_add_escape
        __RE_CLASS __re_set @ 0 __re_node ret
    end
    __re_escape_char __re_lit
end

#__re_flagbit [* | c:int] -> [* | bit:int]
# The flag of an inline flag letter (0 for another byte).
word __re_flagbit
    dup 'i' == if drop REGEX_ICASE ret end
    dup 'm' == if drop REGEX_MULTILINE ret end
    dup 's' == if drop REGEX_DOTALL ret end
    drop 0
end

#__re_close [* | node:ptr] -> [* | node:ptr]
# Takes the ")" closing a group.
word __re_close
    __re_peek ')' == if __re_adv else __RE_E_OPEN __re_fail end
end

#__re_width [* | node:ptr] -> [* | width:int]
# How many bytes the node matches, -1 when that varies.
word __re_width
    dup @
    let nd k in
        k __RE_CHAR == k __RE_ANY == or k __RE_ANYNL == or k __RE_CLASS == or if 1 ret end
        k __RE_BREF == if -1 ret end
        k __RE_CAT == if
            0
            while nd @ __RE_CAT == do
                nd 8 + @ __re_width dup 0 < if nip ret end
                + nd 16 + @ nd!
            end
            nd __re_width dup 0 < if nip else + end
            ret
        end
        k __RE_ALT == if
            nd 8 + @ __re_width
            while nd @ __RE_ALT == do
                nd 16 + @ nd!
                nd @ __RE_ALT == if nd 8 + @ else nd end __re_width
                over != if drop -1 ret end
            end
            ret
        end
        k __RE_GROUP == if nd 8 + @ __re_width ret end
        k __RE_REP == if
            nd 16 + @ nd 24 + @ != if -1 ret end
            nd 8 + @ __re_width ?ret
            nd 16 + @ *
            ret
        end
        0
    end
end

#__re_deeper [*] -> [*]
# One more level of groups, or one more repetition of a repetition in the
# pattern: 200 at most.
word __re_deeper
    __re_deep @ 1 + dup __re_deep!
    200 > if __RE_E_DEEP __re_fail end
end

#__re_look [* | kind:int] -> [* | node:ptr]
# A look-around (its "(?=", "(?!", "(?<=" or "(?<!" taken): kind 0
# ahead, 1 not ahead, 2 behind, 3 not behind.
word __re_look
    __re_alt __re_close
    let kind child in
        __RE_LOOK child kind __re_node
        kind 2 >= if
            child __re_width
            dup 0 < if drop __RE_E_BEHIND __re_fail 0 end
            over 24 + swap !
        end
    end
end

#__re_capture [*] -> [* | node:ptr]
# A numbered group, its "(" taken.
word __re_capture
    __re_ng @ __re_ng dup @ 1 + !
    let idx in
        __re_alt __re_close
        __RE_GROUP swap idx __re_node
    end
end

#__re_group [*] -> [* | node:ptr]
# A group (the "(" taken).
word __re_group
    __re_peek '?' == if
        __re_adv
        __re_peek ':' == if __re_adv __re_alt __re_close ret end
        __re_peek '=' == if __re_adv 0 __re_look ret end
        __re_peek '!' == if __re_adv 1 __re_look ret end
        __re_peek '<' == __re_peek2 '=' == and if __re_adv __re_adv 2 __re_look ret end
        __re_peek '<' == __re_peek2 '!' == and if __re_adv __re_adv 3 __re_look ret end
        __re_peek 'P' == __re_peek2 '<' == and if
            __re_adv __re_adv
            0
            while __re_peek dup 0 >= swap '>' != and do __re_adv 1 + end
            __re_peek '>' != swap 0 == or if __RE_E_NAME __re_fail __re_empty ret end
            __re_adv __re_capture ret
        end
        0
        begin
            __re_peek __re_flagbit dup 0 == if drop break end
            bor __re_adv
        again
        __re_peek ')' == over 0 != and if
            __re_adv __re_flags @ bor __re_flags! __re_empty ret
        end
        drop __RE_E_SYNTAX __re_fail __re_empty ret
    end
    __re_capture
end

#__re_atom [*] -> [* | node:ptr]
# A byte, a set, a group, an anchor or an escape.
word __re_atom
    __re_next
    dup '(' == if drop __re_deeper __re_group __re_deep dup @ 1 - ! ret end
    dup '[' == if drop __re_class ret end
    dup '.' == if
        drop __re_flags @ REGEX_DOTALL band if __RE_ANYNL else __RE_ANY end 0 0 __re_node ret
    end
    dup '^' == if drop __RE_BOL __re_flags @ REGEX_MULTILINE band 0 __re_node ret end
    dup '$' == if drop __RE_EOL __re_flags @ REGEX_MULTILINE band 0 __re_node ret end
    dup '\\' == if drop __re_escape ret end
    dup '*' == over '+' == or over '?' == or if drop __RE_E_NOTHING __re_fail __re_empty ret end
    dup -1 == if drop __re_empty ret end
    __re_lit
end

#__re_digits [*] -> [*, value | count:int]
# A decimal number in the pattern and its number of digits (a value over
# 1000000 counts as 1000001: too large for a repetition anyway).
word __re_digits
    0 0
    begin
        __re_peek dup __re_isdigit not if drop ret end
        '0' - rot 10 * + 1000001 min swap 1 + __re_adv
    again
end

#__re_brace [*] -> [*, min:int, max:int | ok:flag]
# A repetition {n}, {n,}, {,m} or {n,m} (at the "{"); not one, the "{" is
# a byte of its own.
word __re_brace
    __re_i @
    let save in
        __re_adv
        __re_digits
        let lo nlo in
            __re_peek '}' == nlo 0 > and if __re_adv lo lo 1 ret end
            __re_peek ',' == if
                __re_adv __re_digits
                let hi nhi in
                    __re_peek '}' == if
                        __re_adv
                        lo nhi 0 > if hi else -1 end 1 ret
                    end
                end
            end
        end
        save __re_i!
        0 0 0
    end
end

#__re_quantifier [*] -> [*, min:int, max:int | ok:flag]
# A repetition at the cursor, if any (max -1: no limit).
word __re_quantifier
    __re_peek
    dup '*' == if drop __re_adv 0 -1 1 ret end
    dup '+' == if drop __re_adv 1 -1 1 ret end
    dup '?' == if drop __re_adv 0 1 1 ret end
    '{' == if __re_brace ret end
    0 0 0
end

#__re_rep [*, node:ptr, min:int | max:int] -> [* | node:ptr]
# The node repeated (lazily when a "?" follows).
word __re_rep
    let nd lo hi in
        hi 0 >= hi lo < and if __RE_E_ORDER __re_fail end
        lo 1000 > hi 1000 > or if __RE_E_COUNT __re_fail end
        __RE_REP nd lo __re_node
        dup 24 + hi !
        __re_peek '?' == if __re_adv dup 32 + 1 ! end
    end
end

#__re_quant [*] -> [* | node:ptr]
# An atom and its repetitions.
word __re_quant
    __re_atom 0
    let nd n in
        begin
            __re_quantifier
            not if 2drop nd ret end
            n if __re_deeper end
            n 1 + n!
            nd -rot __re_rep nd!
        again
    end
end

#__re_cat [*] -> [* | node:ptr]
# Atoms one after another, up to a "|" or ")".
word __re_cat
    0 0
    let first last in
        # (last: the chain's last node, 0: none yet)
        begin
            __re_peek dup -1 == over '|' == or swap ')' == or if
                first if first else __re_empty end ret
            end
            __re_quant
            let nd in
                first 0 == if
                    nd first!
                elif last if
                    __RE_CAT last 16 + @ nd __re_node
                    dup last 16 + swap ! last!
                elif first @ __RE_EMPTY == if
                    first hfree nd first!
                else
                    __RE_CAT first nd __re_node dup first! last!
                end
            end
        again
    end
end

#__re_alt [*] -> [* | node:ptr]
# Alternatives.
word __re_alt
    __re_cat 0
    let first last in
        begin
            __re_peek '|' != if first ret end
            __re_adv
            __RE_ALT last if last 16 + @ else first end __re_cat __re_node
            last if dup last 16 + swap ! else dup first! end last!
        again
    end
end

# ---------------------------------------------------------------------------
#  Code
# ---------------------------------------------------------------------------

#__re_emit [*, op:int, a | b] -> [* | index:int]
# Adds an instruction.  After a mistake (too many instructions, no memory)
# none is added, and the index is 0's.
word __re_emit
    _re_error @ if 2drop drop 0 ret end
    __re_nprog @ 100000 >= if
        2drop drop __RE_E_LARGE __re_fail 0 ret
    end
    __re_nprog @ __re_cap @ >= if
        __re_prog @ __re_cap @ 2 * 24 * hrealloc
        dup 0 == if drop 2drop drop __RE_E_MEMORY __re_fail 0 ret end
        __re_prog!
        __re_cap dup @ 2 * !
    end
    __re_nprog @ 24 * __re_prog @ +
    let op a b ins in
        ins op ! ins 8 + a ! ins 16 + b !
    end
    __re_nprog @ dup 1 + __re_nprog!
end

#__re_ins [* | index:int] -> [* | addr:ptr]
word __re_ins 24 * __re_prog @ + end

#__re_patch_split [*, split:int, out:int | lazy:flag] -> [*]
# Points a SPLIT at the instruction after it and at out (out first when
# lazy).
word __re_patch_split
    let s out lazy in
        s __re_ins
        lazy if
            dup 8 + out ! 16 + s 1 + !
        else
            dup 8 + s 1 + ! 16 + out !
        end
    end
end

#__re_nullable [* | node:ptr] -> [* | flag:flag]
# Whether the node can match nothing.
word __re_nullable
    begin
        dup @
        let nd k in
            k __RE_CHAR == k __RE_ANY == or k __RE_ANYNL == or k __RE_CLASS == or if 0 ret end
            k __RE_CAT == if
                nd 8 + @ __re_nullable not if 0 ret end
                nd 16 + @
            elif k __RE_ALT == if
                nd 8 + @ __re_nullable if 1 ret end
                nd 16 + @
            elif k __RE_REP == if
                nd 16 + @ 0 == if 1 ret end
                nd 8 + @
            elif k __RE_GROUP == if
                nd 8 + @
            else
                1 ret
            end
        end
    again
end

#__re_rep_reg [* | node:ptr] -> [* | reg:int]
# The capture cell where the repetition's turns start, one for all its
# copies (kept in the node's d above the lazy flag); -1 when a turn cannot
# match nothing.
word __re_rep_reg
    let nd in
        nd 32 + @ 1 shr dup if 1 - ret end drop
        nd 8 + @ __re_nullable not if -1 ret end
        __re_ng @ 2 * __re_nreg @ +
        __re_nreg dup @ 1 + !
        dup 1 + 2 * nd 32 + @ + nd 32 + swap !
    end
end

#__re_gen_rep [* | node:ptr] -> [*]
# A repetition's instructions.
word __re_gen_rep
    dup 8 + @ over 16 + @ 2 pick 24 + @ 3 pick 32 + @ 1 band
    let nd child lo hi lazy in
        lo for _re_error @ 0 == if child __re_gen end end
        hi -1 == if
            nd __re_rep_reg
            __RE_SPLIT 0 0 __re_emit
            let reg s in
                reg 0 >= if __RE_SAVE reg 0 __re_emit drop end
                child __re_gen
                # (an iteration that matched nothing goes on after the loop)
                reg 0 >= if __RE_PROGRESS reg 0 __re_emit else -1 end
                __RE_JMP s 0 __re_emit drop
                dup 0 >= if __re_ins 16 + __re_nprog @ ! else drop end
                s __re_nprog @ lazy __re_patch_split
            end
            ret
        end
        hi lo - dup 0 > if
            dup 16 * halloc over 1 > if nd __re_rep_reg else -1 end
            let cnt arr reg in
                # (a turn that matched nothing is the last: on after them all)
                0 while dup cnt < do
                    __RE_SPLIT 0 0 __re_emit
                    arr 2 pick 16 * + swap !
                    dup cnt 1 - == if -1 reg! end
                    reg 0 >= if __RE_SAVE reg 0 __re_emit drop end
                    _re_error @ 0 == if child __re_gen end
                    reg 0 >= if __RE_PROGRESS reg 0 __re_emit else -1 end
                    arr 2 pick 16 * + 8 + swap !
                    1 +
                end drop
                0 while dup cnt < do
                    arr over 16 * + dup @ __re_nprog @ lazy __re_patch_split
                    8 + @ dup 0 >= if __re_ins 16 + __re_nprog @ ! else drop end
                    1 +
                end drop
                arr hfree
            end
        else
            drop
        end
    end
end

#__re_gen [* | node:ptr] -> [*]
# A node's instructions.
word __re_gen
    _re_error @ if drop ret end
    dup @
    let nd k in
        k __RE_CLASS == if
            __RE_CLASS 256 halloc dup nd 8 + @ 256 memcpy 2drop 0 __re_emit drop ret
        end
        k __RE_BREF == if __RE_BREF nd 8 + @ nd 16 + @ __re_emit drop ret end
        k __RE_CAT < if k nd 8 + @ 0 __re_emit drop ret end
        k __RE_CAT == if
            while nd @ __RE_CAT == do nd 8 + @ __re_gen nd 16 + @ nd! end
            nd __re_gen ret
        end
        k __RE_ALT == if
            -1      # (the last way's jump to the end; each names the one before)
            while nd @ __RE_ALT == do
                __RE_SPLIT 0 0 __re_emit
                dup __re_ins 8 + __re_nprog @ !
                nd 8 + @ __re_gen
                swap __RE_JMP swap 0 __re_emit
                swap __re_ins 16 + __re_nprog @ !
                nd 16 + @ nd!
            end
            nd __re_gen
            _re_error @ if drop ret end
            while dup 0 >= do
                __re_ins 8 + dup @ swap __re_nprog @ !
            end drop
            ret
        end
        k __RE_GROUP == if
            __RE_SAVE nd 16 + @ 2 * 0 __re_emit drop
            nd 8 + @ __re_gen
            __RE_SAVE nd 16 + @ 2 * 1 + 0 __re_emit drop
            ret
        end
        k __RE_REP == if nd __re_gen_rep end
        k __RE_LOOK == if
            # (the part after it: where to go on when it holds)
            __RE_LOOKI 0 nd 16 + @ nd 24 + @ 4 * + __re_emit
            let at in
                nd 8 + @ __re_gen
                __RE_LOOKEND 0 0 __re_emit drop
                at __re_ins 8 + __re_nprog @ !
            end
        end
    end
end

#__re_fs_visit [*, st:ptr | pc:int] -> [*]
# The first-byte set's walk (st: [0] visited bytes, [8] the stack of pcs, [16] its depth, [24] the
# set): queues an instruction not yet seen.
word __re_fs_visit
    let st pc in
        st @ pc + dup u8@ 0 == if
            1 u8!
            st 8 + @ st 16 + @ 8 * + pc !
            st 16 + dup @ 1 + !
        else
            drop
        end
    end
end

#__re_fs_bit [*, st:ptr | byte:byte] -> [*]
# Puts a byte in the set.
word __re_fs_bit
    let st b in
        st 24 + @ b 3 shr + dup u8@ 1 b 7 band shl bor u8!
    end
end

#__re_first_set [* | re:ptr] -> [*]
# Finds the set of bytes a match of the regex can start with (its kind 4 and a 32-byte bitset at
# 72), when the pattern has no single first byte and no match starts at an assertion, empty, or
# with a byte of any value.
word __re_first_set
    let re in
        re 8 + @ let np in
            32 halloc dup 32 memzero
            np halloc dup np memzero
            np 8 * halloc
            0                                # the failure flag
            with set vis stk bad in
                32 halloc
                let st in
                    st vis @ !
                    st 8 + stk @ !
                    st 24 + set @ !
                    st 16 + 0 !
                    st 0 __re_fs_visit
                    while st 16 + @ 0 > bad @ 0 == and do
                        st 16 + @ 1 - dup st 16 + swap !
                        st 8 + @ swap 8 * + @
                        24 * re @ + let ins in
                            # (no match: regex_words.sl runs this when it compiles, where
                            # a match reads the source)
                            ins @ let op in
                                op __RE_SAVE == if st ins re @ - 24 / 1 + __re_fs_visit
                                elif op __RE_JMP == if st ins 8 + @ __re_fs_visit
                                elif op __RE_SPLIT == if
                                    st ins 8 + @ __re_fs_visit
                                    st ins 16 + @ __re_fs_visit
                                elif op __RE_CHAR == if st ins 8 + @ __re_fs_bit
                                elif op __RE_CLASS == if
                                    256 for ch in
                                        ins 8 + @ ch + u8@ if st ch __re_fs_bit end
                                    end
                                else bad 1 ! end
                            end
                        end
                    end
                    st hfree
                end
                vis @ hfree stk @ hfree
                bad @ if
                    set @ hfree
                else
                    re 72 + set @ !
                    re 56 + 4 !
                end
            end
        end
    end
end

#__re_start_kind [* | re:ptr] -> [*]
# How a match of the regex can start (for skipping positions in a search).
word __re_start_kind
    let re in
        1
        while dup __re_ins @ __RE_SAVE == do 1 + end
        __re_ins dup @
        dup __RE_CHAR == if drop 8 + @ re 64 + swap ! re 56 + 1 ! ret end
        __RE_BOL == if
            8 + @ if 2 else 3 end re 56 + swap ! ret
        end
        drop
        re 56 + 0 !
        re __re_first_set
    end
end

#__re_way [* | pc:int] -> [* | b:int]
# The one byte the instructions from pc on can start with, plus 1, or 0.
word __re_way
    begin
        dup __re_ins let pc ins in
            ins @ __RE_SAVE == if pc 1 +
            elif ins @ __RE_JMP == if ins 8 + @
            elif ins @ __RE_CHAR == if ins 8 + @ 1 + ret
            else 0 ret end
        end
    again
end

#__re_note_ways [*] -> [*]
# Notes at each choice the bytes its two ways start with, in the upper half
# of the operation's cell (16 bits each).
word __re_note_ways
    __re_nprog @ upto
        dup __re_ins let i ins in
            ins @ __RE_SPLIT == if
                ins 4 + ins 8 + @ __re_way ins 16 + @ __re_way 16 shl bor u32!
            end
        end
    end
    # (a loop's jump back to its choice is that choice)
    __re_nprog @ upto
        __re_ins let ins in
            ins @ __RE_JMP == if
                ins 8 + @ __re_ins let to in
                    to u32@ __RE_SPLIT == if ins to 24 memcpy 2drop end
                end
            end
        end
    end
end

#regex_compile [*, pattern:ptr, pattern_len:int | flags:int] -> [* | own re:ptr]
# Compiles a pattern; flags: REGEX_ICASE, REGEX_MULTILINE, REGEX_DOTALL
# (or 0).  The result is 0 when the pattern is wrong (regex_error says
# why); free a regex with regex_free.
word regex_compile
    _threads_on? if __regex_compile_locked else __regex_compile end
end noinline
must-use

# (the entry points a test and a jump: the locked calls words of their
# own, so that a caller's code holds no copy of them)
#__regex_compile_locked [*, pattern:ptr, pattern_len:int | flags:int] -> [* | re:ptr]
word __regex_compile_locked __re_lock _tls_lock __regex_compile __re_lock _tls_unlock end noinline

#__regex_compile [*, pattern:ptr, pattern_len:int | flags:int] -> [* | re:ptr]
# regex_compile without the lock.
word __regex_compile
    __re_flags! __re_n! __re_p!
    0 __re_i! 1 __re_ng! 0 __re_nreg! 0 __re_deep! _re_error 0 !
    __re_alt
    __re_i @ __re_n @ < _re_error @ 0 == and if __RE_E_CLOSE __re_fail end
    _re_error @ if __re_free_node 0 ret end
    64 __re_cap! 64 24 * halloc __re_prog! 0 __re_nprog!
    __RE_SAVE 0 0 __re_emit drop
    dup __re_gen
    __re_free_node
    __RE_SAVE 1 0 __re_emit drop
    __RE_MATCH 0 0 __re_emit drop
    _re_error @ if
        0 while dup __re_nprog @ < do
            dup __re_ins dup @ __RE_CLASS == if 8 + @ hfree else drop end
            1 +
        end drop
        __re_prog @ hfree 0 ret
    end
    __RX_SIZE halloc
    dup __re_prog @ !
    dup 8 + __re_nprog @ !
    dup 16 + __re_ng @ !
    dup 24 + __re_ng @ 2 * __re_nreg @ + !
    dup 32 + over 24 + @ 8 * halloc !
    dup 48 + 256 !
    dup 40 + 256 16 * halloc !
    dup 72 + 0 !
    dup 208 + -1 !
    dup __re_start_kind
    __re_note_ways
end

#regex_free [* | re:ptr] -> [*]
# Frees a compiled regex (0 is ignored).
word regex_free
    dup 0 == if drop ret end
    let re in
        0 while dup re 8 + @ < do
            dup 24 * re @ +
            dup @ __RE_CLASS == if 8 + @ hfree else drop end
            1 +
        end drop
        re 72 + @ dup 0 != if hfree else drop end
        re @ hfree re 32 + @ hfree re 40 + @ hfree re hfree
    end
end

#regex_groups [* | re:ptr] -> [* | n:int]
# The number of groups, the whole match (group 0) included.
word regex_groups 16 + @ end

#regex_group [*, re:ptr | i:int] -> [*, start:int | end:int]
# Where group i of the last match starts and ends (-1 -1 when it took no
# part in it).  Group 0 is the whole match.
word regex_group
    over 16 + @ over <= over 0 < or if 2drop -1 -1 ret end
    2 * 8 * swap 32 + @ + dup @ swap 8 + @
end

# ---------------------------------------------------------------------------
#  Matching
# ---------------------------------------------------------------------------

#__rx_grow [*] -> [* | ok:flag]
# Makes room on the backtracking stack (0: no memory).
word __rx_grow
    __rx @ 40 + @ __rx @ 48 + @ 32 * hrealloc
    dup 0 == if ret end
    __rx @ 40 + swap !
    __rx @ 48 + dup @ 2 * !
    1
end

#__rx_push [*, x:int | y:int] -> [*]
# Pushes an entry on the backtracking stack.
word __rx_push
    let x y in
        __rx_top @ __rx @ 48 + @ >= if
            # (no memory: the search ends, as when out of steps)
            __rx_grow not if __rx_steps __rx_limit ! ret end
        end
        __rx @ 40 + @ __rx_top @ 16 * + dup x ! 8 + y !
        __rx_top 1 +!
    end
end

#__rx_cent [* | pos:int] -> [* | entry:ptr]
# The chunk holding the position (a position of the text).
word __rx_cent
    let p in
        __rx_ch @ __rx_ci @ 24 * + let e in
            p e @ >= if p e @ e 16 + @ + < if e ret end end
        end
        0 __rx_cn @ 1 - with lo hi in
            while lo @ hi @ < do
                lo @ hi @ + 1 + 2 / let mid in
                    __rx_ch @ mid 24 * + @ p <= if lo mid ! else hi mid 1 - ! end
                end
            end
            lo @ __rx_ci!
        end
        __rx_ch @ __rx_ci @ 24 * +
    end
end

#__rx_cbyte [* | pos:int] -> [* | c:int]
# The byte at a position of the chunked text.
word __rx_cbyte
    dup __rx_cent
    let p e in p e @ - e 8 + @ + u8@ end
end

#__rx_byte [* | pos:int] -> [* | c:int]
# The byte at a position of the text (0 to its length - 1).
inline word __rx_byte
    __rx_ch @ if __rx_cbyte else __rx_t @ + u8@ end
end

#__rx_slow [* | pos:int] -> [* | c:int]
# The byte at a position, -1 outside the text.
word __rx_slow
    dup 0 < over __rx_n @ >= or if drop -1 ret end
    __rx_byte
end

#__rx_cur [*] -> [* | c:int]
# The byte at the position, -1 at the end.
word __rx_cur __rx_sp @ __rx_slow end

#__rx_prev [*] -> [* | c:int]
# The byte before the position, -1 at the start.
word __rx_prev __rx_sp @ 1 - __rx_slow end

#__rx_adv [* | ok:flag] -> [* | r:int]
# A byte matched (1, on to the next instruction and byte) or not (0).
word __rx_adv
    if __rx_pc dup @ 1 + ! __rx_sp dup @ 1 + ! 1 else 0 end
end

#__rx_zw [* | ok:flag] -> [* | r:int]
# A position matched (1, on to the next instruction) or not (0).
word __rx_zw
    if __rx_pc dup @ 1 + ! 1 else 0 end
end

#__rx_fold [* | c:int] -> [* | c':int]
# The byte with an ASCII capital made small.
word __rx_fold dup 'A' >= over 'Z' <= and if 32 + end end

#__rx_bref [*, g:int | icase:flag] -> [* | r:int]
# A back-reference: the text group g matched is here (1, on past it), or
# the group took no part or the text differs (0).
word __rx_bref
    let g ic in
        __rx_caps @ g 16 * + dup @ swap 8 + @
        let s e in
            s 0 < e s < or if 0 ret end
            e s - let len in
                __rx_sp @ len + __rx_n @ > if 0 ret end
                0 with i in
                    while i @ len < do
                        s i @ + __rx_byte __rx_sp @ i @ + __rx_byte
                        ic if __rx_fold swap __rx_fold swap end
                        != if 0 ret end
                        i i @ 1 + !
                    end
                end
                __rx_sp dup @ len + !
                __rx_pc dup @ 1 + !
                1
            end
        end
    end
end

#__rx_step [*] -> [* | r:int]
# Runs an instruction that __rx_run left: 0 it failed, 1 go on.
word __rx_step
    __rx_prog @ __rx_pc @ 24 * +
    dup 8 + @ over 16 + @ rot @
    let a b op in
        op match
            [__RE_CHAR] => __rx_cur a == __rx_adv
            [__RE_ANY] => __rx_cur dup 0 >= swap 10 != and __rx_adv
            [__RE_ANYNL] => __rx_cur 0 >= __rx_adv
            [__RE_CLASS] => __rx_cur dup 0 >= if a + u8@ else drop 0 end __rx_adv
            [__RE_BOL] => __rx_sp @ 0 == a if __rx_prev 10 == or end __rx_zw
            [__RE_EOL] =>
                __rx_sp @ __rx_n @ == if
                    1
                else
                    a if __rx_cur 10 == else __rx_sp @ 1 + __rx_n @ == __rx_cur 10 == and end
                end
                __rx_zw
            [__RE_WORDB] => __rx_prev __re_isword __rx_cur __re_isword != __rx_zw
            [__RE_NWORDB] => __rx_prev __re_isword __rx_cur __re_isword == __rx_zw
            [__RE_LOOKI] => a b __rx_look
            [__RE_BREF] => a b __rx_bref
            [_] => 0
        end
    end
end

#__rx_leave [*, re:ptr, sp:int, ins:ptr, top:ptr, steps:int | r:int] -> [* | r:int]
# Puts __rx_run's state back in the regex and leaves r.
word __rx_leave
    let re sp ins top steps r in
        re 80 + sp !
        re 88 + ins re @ - 24 / !
        re 96 + top re 40 + @ - 16 / !
        re 144 + steps !
        r
    end
end

#__rx_seen? [*, re:ptr, sp:int | ins:ptr] -> [* | flag:flag]
# Notes the choice at ins with the position sp in the bits of __rx_memo: 1 when
# it was noted before.
word __rx_seen?
    let re sp ins in
        sp re 168 + @ - re 8 + @ * ins re @ - 24 / +
        # a bit more for each repetition that checks its progress: whether it
        # has taken something
        re 176 + @ let regs in
            regs if
                re 32 + @ re 16 + @ 16 * + let cells_ in
                    begin
                        2 * cells_ @ sp != if 1 + end
                        cells_ 8 + cells_!
                        regs 1 - regs!
                        regs 0 == if break end
                    again
                end
            end
        end
        let bit in
            re 160 + @ bit 6 shr 8 * + 1 bit 63 band shl let cell mask in
                cell @ mask band if 1 ret end
                cell cell @ mask bor !
                0
            end
        end
    end
end
wrapping

#__rx_run [* | re:ptr] -> [* | r:int]
# Runs the instructions from the state's, going back to the last choice when
# one fails, until: 0 no choice is left, 2 the regex matched, 3 a look-around's
# end, 4 an instruction for __rx_step (a look-around, a back-reference, or
# bytes outside the window), 5 the stack is full, 6 __rx_event's steps are
# done.
word __rx_run
    dup @ over 32 + @ 2 pick 112 + @ 3 pick 120 + @ 4 pick 128 + @
    5 pick 40 + @ 6 pick 80 + @ 7 pick 144 + @ 0 0 0 0 0 0
    # (one let for all: without -O3 a name of an outer one takes longer)
    let re prog caps text lo size stk sp steps ins top floor_ full op c in
        prog re 88 + @ 24 * + ins!
        stk re 96 + @ 16 * + top!
        stk re 104 + @ 16 * + floor_!
        stk re 48 + @ 16 * + full!
        begin
            ins u32@ op!
            op __RE_CLASS <= if
                # an instruction that takes a byte
                sp lo - size u< if
                    text sp + u8@ c!
                    op __RE_CHAR == if c ins 8 + @ ==
                    elif op __RE_CLASS == if ins 8 + @ c + u8@
                    elif op __RE_ANY == if c 10 !=
                    else 1 end
                    if sp 1 + sp! ins 24 + ins! continue end
                elif sp re 136 + @ < if
                    re sp ins top steps 4 __rx_leave ret
                end
            elif op __RE_SPLIT == if
                top full u>= if re sp ins top steps 5 __rx_leave ret end
                steps re 152 + @ >= if re sp ins top steps 6 __rx_leave ret end
                steps 1 + steps!
                re 160 + @ if re sp ins __rx_seen? else 0 end not if
                    # a way that starts with another byte than the one here is
                    # none
                    ins 4 + u32@ op!
                    op if
                        sp lo - size u< if
                            text sp + u8@ 1 + c!
                            op 65535 band if
                                op 65535 band c != if prog ins 16 + @ 24 * + ins! continue end
                            end
                            op 16 shr if
                                op 16 shr c != if prog ins 8 + @ 24 * + ins! continue end
                            end
                        end
                    end
                    top ins 16 + @ ! top 8 + sp ! top 16 + top!
                    prog ins 8 + @ 24 * + ins!
                    continue
                end
            elif op __RE_SAVE == if
                top full u>= if re sp ins top steps 5 __rx_leave ret end
                ins 8 + @ op!
                top op 1 + neg ! top 8 + op 8 * caps + @ ! top 16 + top!
                op 8 * caps + sp !
                ins 24 + ins! continue
            elif op __RE_JMP == if
                prog ins 8 + @ 24 * + ins! continue
            elif op __RE_MATCH == if
                re sp ins top steps 2 __rx_leave ret
            elif op __RE_LOOKEND == if
                re sp ins top steps 3 __rx_leave ret
            elif op __RE_PROGRESS == if
                caps ins 8 + @ 8 * + @ sp != if ins 24 + else prog ins 16 + @ 24 * + end
                ins! continue
            elif op __RE_STRBEG == if
                sp 0 == if ins 24 + ins! continue end
            elif op __RE_STREND == if
                sp re 136 + @ == if ins 24 + ins! continue end
            elif op __RE_BOL == if
                sp 0 == if ins 24 + ins! continue end
                ins 8 + @ if
                    sp 1 - lo - size u>= if re sp ins top steps 4 __rx_leave ret end
                    text sp + 1 - u8@ 10 == if ins 24 + ins! continue end
                end
            elif op __RE_WORDB == op __RE_NWORDB == or if
                sp lo <= sp lo - size >= or if re sp ins top steps 4 __rx_leave ret end
                text sp + u8@ __re_isword text sp + 1 - u8@ __re_isword == op __RE_WORDB == != if
                    ins 24 + ins! continue
                end
            elif op __RE_EOL == if
                sp re 136 + @ == if ins 24 + ins! continue end
                ins 8 + @ sp 1 + re 136 + @ == or if
                    sp lo - size u>= if re sp ins top steps 4 __rx_leave ret end
                    text sp + u8@ 10 == if ins 24 + ins! continue end
                end
            else
                re sp ins top steps 4 __rx_leave ret
            end
            # it failed: back to the last choice, the captures made since undone
            begin
                top floor_ u<= if
                    # none is left: on to the next start, when a match can start
                    # anywhere or with a byte of a set
                    re __rx_next_start sp!
                    sp 0 < if re sp ins top steps 0 __rx_leave ret end
                    prog ins! break
                end
                top 16 - top!
                top @ op!
                op 0 >= if prog op 24 * + ins! top 8 + @ sp! break end
                caps op 1 + neg 8 * + top 8 + @ !
            again
        again
    end
end

#__rx_next_start [* | re:ptr] -> [* | start:int]
# The next position of the window where a match can start, noted as the one
# tried, for a regex that can start anywhere or with a byte of its set; -1
# when there is none in the window, or in a look-around.
word __rx_next_start
    let re in
        re 200 + @ re 56 + @ re 120 + @ re 128 + @ +
        let p kind end_ in
            p 0 < kind 3 band or if -1 ret end
            p 1 +
            kind if re 112 + @ end_ re 72 + @ 3 pick __re_set_skip nip end
            dup end_ < if dup re 200 + swap ! ret end
            # (the ones up to the window's end are no starts)
            drop re 200 + p end_ 1 - max ! -1
        end
    end
end

#__rx_unwind [* | top:int] -> [*]
# Takes the backtracking stack down to top, undoing the captures made
# since (the choices left are dropped).
word __rx_unwind
    let t0 in
        while __rx_top @ t0 > do
            __rx_top -1 +!
            __rx_top @ 16 * __rx @ 40 + @ + dup @ swap 8 + @
            over 0 < if
                swap neg 1 - 8 * __rx_caps @ + swap !
            else
                2drop
            end
        end
    end
end

#__rx_memo [*] -> [* | ok:flag]
# The search has taken many steps for its text: from here on it keeps a bit
# for each choice (an instruction at a position) it takes, as one taken again
# only fails again, so the steps are at most the instructions times the text.
# Not for a regex with back-references or with look-arounds that have choices
# or groups in them, whose choices can end in another way the next time; a repetition that checks its progress has
# a bit more for whether it took something.  0 when the search is out of
# steps.
word __rx_memo
    __rx_steps @ __rx_limit @ >= if 0 ret end
    __rx_event __rx_limit @ !
    __rx @ 24 + @ __rx @ 16 + @ 2 * - __rx @ 8 + @
    let regs np in
        regs 4 > if 1 ret end
        0 0 let pc end_ in
            # (end_: the end of the look-around pc is in)
            while pc np < do
                pc 24 * __rx_prog @ + let ins in
                    ins u32@ let op in
                        op __RE_BREF == pc end_ < op __RE_SPLIT == op __RE_SAVE == or op __RE_LOOKI == or and or if 1 ret end
                        op __RE_LOOKI == if ins 8 + @ end_! end
                    end
                end
                pc 1 + pc!
            end
        end
        __rx_n @ __rx @ 168 + @ - 1 + np * regs shl 64 / 1 + 8 *
        let size in
            size 0 <= size 67108864 > or if 1 ret end
            size alloc __rx_seen swap !
            __rx @ 176 + regs !
            __rx_seen_size size !
        end
        1
    end
end

#__rx_window [*] -> [*]
# Puts the window over the chunk of the position.
word __rx_window
    __rx_ch @ 0 == if ret end
    __rx_sp @ dup 0 < over __rx_n @ >= or if drop ret end
    __rx_cent let e in
        __rx_t e 8 + @ e @ - !
        __rx_lo e @ !
        __rx_size e 16 + @ !
    end
end

#__rx_go [* | target:int] -> [* | found:flag]
# Runs instructions to a match, or to the end of a look-around's (at the
# position target, when that is not -1).
word __rx_go
    let target in
        begin
            __rx @ __rx_run let r in
                r 0 == if 0 ret end
                r 2 == if
                    __rx_sp @ __rx_must @ != if 1 ret end
                    __rx_backtrack
                elif r 3 == if
                    target 0 < __rx_sp @ target == or if 1 ret end
                    __rx_backtrack
                elif r 5 == if
                    __rx_grow
                elif r 6 == if
                    __rx_memo
                else
                    __rx_window
                    __rx_step dup 0 == if drop __rx_backtrack end
                end
                not if 0 ret end
            end
        again
    end
end

#__rx_look [*, after:int | how:int] -> [* | r:int]
# A look-around (how: its kind, plus 4 times its width behind): 1 when it
# holds (on at after, the position as it was), else 0.
word __rx_look
    dup 3 band swap 4 /
    let after kind w in
        __rx_pc @ __rx_sp @ __rx_floor @ __rx_top @ __rx_start @
        let pc0 sp0 floor0 top0 start0 in
            __rx_start -1 !
            sp0 kind 2 >= if w - end
            dup 0 < if
                drop 0
            else
                __rx_sp swap ! pc0 1 + __rx_pc swap ! top0 __rx_floor swap !
                kind 2 >= if sp0 else -1 end __rx_go
            end
            top0 __rx_unwind
            start0 __rx_start swap ! floor0 __rx_floor swap ! sp0 __rx_sp swap !
            kind 1 band if not end
            if
                after __rx_pc swap ! 1
            else
                0
            end
        end
    end
end

#__rx_backtrack [*] -> [* | ok:flag]
# Resumes at the last choice left (undoing the captures made since); 0
# when there is none (above the floor a look-around started at).
word __rx_backtrack
    begin
        __rx_top @ __rx_floor @ <= if 0 ret end
        __rx_top -1 +!
        __rx_top @ 16 * __rx @ 40 + @ + dup @ swap 8 + @
        over 0 < if
            swap neg 1 - 8 * __rx_caps @ + swap !
        else
            __rx_sp swap ! __rx_pc swap ! 1 ret
        end
    again
end

#__rx_exec [* | start:int] -> [* | matched:flag]
# Tries a match at the position (and maybe at some after it: __rx_start is
# the last one tried).
word __rx_exec
    dup __rx_start swap !
    __rx_sp swap ! __rx_pc 0 ! __rx_top 0 ! __rx_floor 0 !
    __rx @ 24 + @ for __rx_caps @ r@ 1 - 8 * + -1 ! end
    __rx_window
    -1 __rx_go
end

#__re_set_skip [*, text:ptr, len:int, set:ptr | pos:int] -> [* | pos:int]
# The first position from pos whose byte is in the 256-bit set, len + 1 when none is.
:asm __re_set_skip [*, text:ptr:rsi, len:int:rdx, set:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx] {
.loop:
    cmp rcx, rdx
    jge .none
    movzx eax, byte [rsi + rcx]
    mov r8, rax
    shr r8, 3
    movzx r8d, byte [rdi + r8]
    and eax, 7
    bt r8d, eax
    jc .found
    inc rcx
    jmp .loop
.none:
    lea rcx, [rdx + 1]
.found:
}
;

#__rx_cskip [*, re:ptr, kind:int | p:int] -> [* | pos:int]
# __rx_skip over text in chunks (kind 1, 2 or 4, p inside the text): each
# chunk from the one holding p is skipped in as the contiguous text is.
word __rx_cskip
    let re kind p in
        p __rx_cent __rx_ci @
        with e i in
            p e @ @ - with loc in
                while i @ __rx_cn @ < do
                    e __rx_ch @ i @ 24 * + !
                    e @ 8 + @ loc @ + e @ 16 + @ loc @ -
                    let a len in
                        kind 4 == if
                            a len re 72 + @ 0 __re_set_skip
                            dup len < if e @ @ loc @ + + ret end drop
                        else
                            a len kind 1 == if re 64 + @ else 10 end index_of_byte
                            dup 0 >= if e @ @ loc @ + + kind 2 == if 1 + end ret end drop
                        end
                    end
                    loc 0 !
                    i i @ 1 + !
                end
            end
        end
        __rx_n @ 1 +
    end
end

#__rx_skip [*, re:ptr | pos:int] -> [* | pos:int]
# The first position from pos where a match can start (past the end when
# none can).
word __rx_skip
    let re p in
        re 56 + @
        dup 0 == if drop p ret end
        dup 3 == if drop p 0 == if 0 else __rx_n @ 1 + end ret end
        p __rx_n @ >= if drop p ret end
        __rx_ch @ if
            dup 2 == if
                p 0 == if drop 0 ret end
                p 1 - __rx_byte 10 == if drop p ret end
            end
            re swap p __rx_cskip ret
        end
        dup 4 == if drop __rx_t @ __rx_n @ re 72 + @ p __re_set_skip ret end
        1 == if
            __rx_t @ p + __rx_n @ p - re 64 + @ index_of_byte
            dup 0 < if drop __rx_n @ 1 + else p + end
        else
            p 0 == if 0 ret end
            __rx_t @ p + 1 - u8@ 10 == if p ret end
            __rx_t @ p + __rx_n @ p - 10 index_of_byte
            dup 0 < if drop __rx_n @ 1 + else p + 1 + end
        end
    end
end

#regex_skips? [* | re:ptr] -> [* | flag:flag]
# Whether a search can skip to where a match may start (its first byte, or a
# line start) instead of trying every position.
word regex_skips? 56 + @ dup 1 == swap dup 2 == swap 4 == or or end

#regex_search_from [*, re:ptr, text:ptr, text_len:int | start:int] -> [* | found:flag]
# Searches the text from the position start for the first match (see
# regex_group for where it is).
word regex_search_from
    _threads_on? if __regex_search_from_locked else __regex_search_from end
end noinline

#__regex_search_from_locked [*, re:ptr, text:ptr, text_len:int | start:int] -> [* | found:flag]
word __regex_search_from_locked __re_lock _tls_lock __regex_search_from __re_lock _tls_unlock end noinline

#__regex_search_from [*, re:ptr, text:ptr, text_len:int | start:int] -> [* | found:flag]
# regex_search_from without the lock.
word __regex_search_from
    0 __rx_ch! __regex_search_run
end

#__regex_search_run [*, re:ptr, text:ptr, text_len:int | start:int] -> [* | found:flag]
# The search itself, over the text (or the chunks in __rx_ch).
word __regex_search_run
    let re t n st in
        re __rx!
        __rx_t t ! __rx_n n ! __rx_lo 0 !
        __rx_size __rx_ch @ if 0 else n end !
        __rx_steps 0 ! __rx_seen 0 !
        re 168 + st !
        __rx_event n 4 * 2000 + !
        __rx_limit n 64 * 50000000 + !
        0
        st
        begin
            re swap __rx_skip
            dup n > if drop break end
            dup __rx_exec if drop drop 1 break end
            __rx_steps @ __rx_limit @ >= if drop break end
            drop __rx_start @ 1 +
        again
        __rx_seen @ if __rx_seen @ __rx_seen_size @ free end
    end
end

#__regex_search_chunks [*, re:ptr, table:ptr, count:int, len:int | start:int] -> [* | found:flag]
# regex_search_chunks over a chunk table (see __rx_ch), no lock.
word __regex_search_chunks
    let re tab cn len st in
        tab __rx_ch! cn __rx_cn! 0 __rx_ci!
        re 0 len st __regex_search_run
        0 __rx_ch!
    end
end

#__regex_search_chunks_locked [*, re:ptr, table:ptr, count:int, len:int | start:int] -> [* | found:flag]
word __regex_search_chunks_locked __re_lock _tls_lock __regex_search_chunks __re_lock _tls_unlock end noinline

#__rx_room [* | tab:ptr] -> [* | tab':ptr]
# The chunk table with room for one more chunk (0 when out of memory).
word __rx_room
    dup @ over 16 + @ < if ret end
    dup 16 + @ 2 * 24 * 24 + hrealloc
    dup 0 == if ret end
    dup 16 + dup @ 2 * !
end

#__rx_put [*, tab:ptr, addr:ptr | len:int] -> [* | tab':ptr]
# Appends a chunk to a chunk table (header: the number of chunks, the total
# length, the capacity; then 3 cells a chunk).  An empty chunk is left out.
# 0 when out of memory.
word __rx_put
    let tab0 a l in
        l 0 > not if tab0 ret end
        tab0 __rx_room dup 0 == if ret end
        let tab in
            tab @ 24 * tab 24 + +
            let e in
                e tab 8 + @ ! e 8 + a ! e 16 + l !
            end
            tab dup @ 1 + !
            tab 8 + dup @ l + !
            tab
        end
    end
end

#__rx_table [* | capacity:int] -> [* | tab:ptr]
# An empty chunk table (0 when out of memory).
word __rx_table
    let cap in
        cap 24 * 24 + halloc
        dup 0 == if ret end
        let tab in
            tab 0 ! tab 8 + 0 ! tab 16 + cap !
            tab
        end
    end
end

#__rx_run_chunks [*, re:ptr, tab:ptr | start:int] -> [* | found:flag]
# Searches the chunk table, frees it.
word __rx_run_chunks
    let re tab st in
        tab 0 == if 0 ret end
        re tab 24 + tab @ tab 8 + @ st
        _threads_on? if __regex_search_chunks_locked else __regex_search_chunks end
        tab hfree
    end
end

#regex_search_pieces [*, re:ptr, pieces:ptr, count:int | start:int] -> [* | found:flag]
# regex_search_from over text held in pieces: an array of count (address,
# length) pairs, 2 cells each, in text order (empty pieces are fine), as if
# they were joined, without joining them.  ^, $, \\b, look-behind,
# back-references and the first-byte skipping work across the borders of the
# pieces; regex_group gives positions in the joined text.  The pieces must
# stay as they are during the search.
word regex_search_pieces
    let re ps cn st in
        cn 1 max __rx_table
        with tab in
            cn upto
                tab @ over 16 * ps + dup @ swap 8 + @ __rx_put tab swap !
                drop
            end
            re tab @ st __rx_run_chunks
        end
    end
end

#regex_search_chunks [*, re:ptr, reader:ptr | start:int] -> [* | found:flag]
# regex_search_from over text a quotation hands out in chunks: reader is
# called as [* | i] -> [*, addr | len] for i = 0, 1, ... and gives an
# address of 0 past the last chunk (an empty chunk is skipped).  It runs
# once for each chunk before the search; the chunks must stay where they
# are until the search is done.  Otherwise as regex_search_pieces.
word regex_search_chunks
    let re q st in
        8 __rx_table
        with tab in
            0 with i in
                while tab @ 0 != do
                    i @ q qcall
                    over 0 == if 2drop break end
                    tab @ -rot __rx_put tab swap !
                    i i @ 1 + !
                end
            end
            re tab @ st __rx_run_chunks
        end
    end
end

#regex_search [*, re:ptr, text:ptr | text_len:int] -> [* | found:flag]
# Searches the text for the first match.
word regex_search 0 regex_search_from end

#regex_fullmatch [*, re:ptr, text:ptr | text_len:int] -> [* | found:flag]
# Whether the regex matches the whole text (its first match from the start
# that ends at the end; with backtracking that ends early, an anchored
# pattern "\A(?:...)\Z" is exact).
word regex_fullmatch
    2 pick 2 pick 2 pick regex_search if
        nip swap 0 regex_group rot == swap 0 == and
    else
        2drop drop 0
    end
end

#regex_matches? [*, text:ptr, text_len:int, pattern:ptr | pattern_len:int] -> [* | flag:flag]
# Whether the pattern (compiled with no flags) matches somewhere in the
# text; a wrong pattern matches nothing.
word regex_matches?
    0 regex_compile
    dup 0 == if nip nip ret end
    let re in
        re -rot regex_search
        re regex_free
    end
end

#__re_repl_group [*, sb:ptr, re:ptr, text:ptr | g:int] -> [* | sb:ptr]
# Appends group g of the last match.
word __re_repl_group
    let sb re t g in
        sb
        re g regex_group over 0 >= if over - t rot + swap strbuf_append else 2drop end
    end
end

#__re_expand [*, sb:ptr, re:ptr, text:ptr, repl:ptr | repl_len:int] -> [* | sb:ptr]
# Appends the replacement of the last match.
word __re_expand
    0
    with sb re t r rn i in
        begin
            i @ rn @ >= if break end
            r @ i @ + u8@ i @ 1 + i swap !
            dup '\\' == i @ rn @ < and if
                drop r @ i @ + u8@ i @ 1 + i swap !
                dup __re_isdigit if
                    '0' - >r sb @ re @ t @ r> __re_repl_group drop
                else
                    dup 'g' == if
                        drop 0
                        i @ rn @ < if
                            r @ i @ + u8@ '<' == if
                                i @ 1 + i swap !
                                while i @ rn @ < if r @ i @ + u8@ __re_isdigit else 0 end do
                                    10 * r @ i @ + u8@ '0' - + i @ 1 + i swap !
                                end
                                i @ rn @ < if i @ 1 + i swap ! end
                            end
                        end
                        >r sb @ re @ t @ r> __re_repl_group drop
                    else
                        dup 'n' == if drop 10 end
                        dup 't' == if drop 9 end
                        sb @ swap strbuf_append_char drop
                    end
                end
            else
                sb @ swap strbuf_append_char drop
            end
        again
        sb @
    end
end

#regex_replace [*, re:ptr, text:ptr, text_len:int, repl:ptr | repl_len:int] -> [*, own addr:ptr | len:int]
# A new string (free it with str_free): the text with every match replaced
# by repl, where \1 ... \9 and \g<N> stand for a group, \n and \t for a
# newline and a tab, \\ for a backslash.  After a match of nothing the
# next byte is kept and the search goes on after it.
word regex_replace
    let re t n r rn in
        n 16 + strbuf_new
        0
        with sb pos in
            begin
                pos @ n > if break end
                re t n pos @ regex_search_from not if break end
                re 0 regex_group
                let ms me in
                    sb @ t pos @ + ms pos @ - strbuf_append drop
                    sb @ re t r rn __re_expand drop
                    me ms == if
                        me n < if sb @ t me + u8@ strbuf_append_char drop end
                        me 1 + pos swap !
                    else
                        me pos swap !
                    end
                end
            again
            pos @ n < if sb @ t pos @ + n pos @ - strbuf_append drop end
            sb @ strbuf_detach
        end
    end
end

# ---------------------------------------------------------------------------
#  Escaping, splitting and finding all
# ---------------------------------------------------------------------------

#__re_special? [* | byte:byte] -> [* | flag:flag]
# 1 for the bytes Python's re.escape escapes: ( ) [ ] { } ? * + - | ^ $
# \ . & ~ # and white space.
word __re_special?
    dup "()[]{}?*+-|^$\\.&~# \t\n\r" rot index_of_byte 0 >=
    over 11 == or swap 12 == or
end

#regex_escape [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# The text with a backslash before each byte a pattern gives a meaning to
# (as Python's re.escape), so that it matches only itself; a new string
# (free it with str_free).
word regex_escape
    let a n in
        n 2 * 1 + strbuf_new
        n upto
            a + u8@
            dup __re_special? if swap 92 strbuf_append_char swap end
            strbuf_append_char
        end
        strbuf_detach
    end
end

#__re_next_match [*, re:ptr, text:ptr, text_len:int, start:int | must:int] -> [*, ms:int, me:int | found:flag]
# The next match from start, as Python's engine finds it: when must is
# nonzero (the last match was empty and ended at start) an empty match at
# start does not count: another way to match there does, or the search goes
# on from the next byte.
word __re_next_match
    let re t n st must in
        st n > if 0 0 0 ret end
        must if re 208 + st ! end
        re t n st regex_search_from
        re 208 + -1 !
        if re 0 regex_group 1 else 0 0 0 end
    end
end

#regex_split [*, re:ptr, text:ptr | text_len:int] -> [* | own sl:ptr]
# The parts of the text between the matches, as Python's re.split for a
# regex without groups: a string list (str.sl; free it with strlist_free)
# of pieces of the text.  An empty match splits too, but not twice at one
# place.
word regex_split
    let re t n in
        strlist_new 0 0 0
        with sl last pos must in
            begin
                re t n pos @ must @ __re_next_match not if 2drop break end
                let ms me in
                    sl @ t last @ + ms last @ - strlist_push sl swap !
                    me ms == must swap !
                    me last swap ! me pos swap !
                end
            again
            sl @ t last @ + n last @ - strlist_push
        end
    end
end

#regex_find_all [*, re:ptr, text:ptr | text_len:int] -> [* | own sl:ptr]
# Every match of the whole regex, left to right, not overlapping, as
# Python's re.findall for a regex without groups: a string list of pieces
# of the text (free it with strlist_free).
word regex_find_all
    let re t n in
        strlist_new 0 0
        with sl pos must in
            begin
                re t n pos @ must @ __re_next_match not if 2drop break end
                let ms me in
                    sl @ t ms + me ms - strlist_push sl swap !
                    me ms == must swap !
                    me pos swap !
                end
            again
            sl @
        end
    end
end
