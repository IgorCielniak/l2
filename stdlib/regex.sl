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
import lang/gvars.sl
import lang/quot.sl
import lang/short_circuit.sl
import lang/is.sl

const REGEX_ICASE 1
const REGEX_MULTILINE 2
const REGEX_DOTALL 4
# (for regex_words.sl: the instructions without the matcher's own)
const _REGEX_STEPS 256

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
const __RE_RUN 18
const __RE_GIVE 19
const __RE_CAT 20
const __RE_ALT 21
const __RE_REP 22
const __RE_GROUP 23
const __RE_EMPTY 24
const __RE_LOOK 25
const __RE_LAZY 26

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
#              [re + 64], 2 at the start of a line, 3 at the start only, 4 with
#              a byte of the set at [re + 72] (256 bits); 8 more when
#              __rx_prepare found a quicker way to where one can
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
# Where the last mistake was found (for regex_words.sl).
[*] -> [* | addr:ptr]
inline word _re_error_at tls TLS_REGEX 48 + + end
# The number of the last mistake, 0 for none.
[*] -> [* | addr:ptr]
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
#   [re + 216]  how many bytes every match starts with (kind 1), 16 at most,
#   [re + 224]  and these bytes
#   [re + 240]  1: only a match of the whole text counts (regex_fullmatch)
# What is worth finding out about a regex only when it has searched a few
# thousand bytes (__rx_prepare), for text that is not in chunks:
#   [re + 248]  how many bytes until then
#   [re + 256]  the blocks it took, each one's first cell the next (0: none)
#   [re + 264]  tables by which bytes are passed over (__re_scan; 0: none)
#   [re + 280]  the bytes (256, bit 0) of the loop a match begins with, when a
#               match that failed from one of them fails from all (0: no such)
#   [re + 288]  a text every match has in it (__re_find_text; 0: none),
#   [re + 296]  where it is next (-1: not looked for yet),
#   [re + 304]  and where the first match that has that one can start
global __rx
[*] -> [* | any]
inline word __rx_sp __rx @ 80 + end
[*] -> [* | any]
inline word __rx_pc __rx @ 88 + end
[*] -> [* | any]
inline word __rx_top __rx @ 96 + end
[*] -> [* | any]
inline word __rx_floor __rx @ 104 + end
[*] -> [* | any]
inline word __rx_t __rx @ 112 + end
[*] -> [* | any]
inline word __rx_lo __rx @ 120 + end
[*] -> [* | any]
inline word __rx_size __rx @ 128 + end
[*] -> [* | any]
inline word __rx_n __rx @ 136 + end
[*] -> [* | any]
inline word __rx_steps __rx @ 144 + end
[*] -> [* | any]
inline word __rx_event __rx @ 152 + end
[*] -> [* | any]
inline word __rx_seen __rx @ 160 + end
[*] -> [* | any]
inline word __rx_prog __rx @ end
[*] -> [* | any]
inline word __rx_caps __rx @ 32 + end
[*] -> [* | any]
inline word __rx_limit __rx @ 184 + end
[*] -> [* | any]
inline word __rx_seen_size __rx @ 192 + end
[*] -> [* | any]
inline word __rx_start __rx @ 200 + end
[*] -> [* | any]
inline word __rx_must __rx @ 208 + end
[*] -> [* | any]
inline word __rx_whole __rx @ 240 + end
const __RX_SIZE 312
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

[* | n:int] -> [*, addr:ptr | len:int]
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

# Why the last regex_compile failed (an empty string when it did not).
[*] -> [*, addr:ptr | len:int]
word regex_error _re_error @ _re_message end

# Records the first mistake found in the pattern.
[* | n:int] -> [*]
word __re_fail
    _re_error @ 0 == if _re_error swap ! _re_error_at __re_i @ ! else drop end
end

[* | c:int] -> [* | bool]
word __re_isdigit is? ['0'..'9'] end

[* | c:int] -> [* | bool]
word __re_isalpha 32 bor is? ['a'..'z'] end

# Whether c is a letter, a digit or "_" (-1, no byte, is not).
[* | c:int] -> [* | bool]
word __re_isword
    dup '_' == if drop 1 ret end
    dup __re_isdigit if drop 1 ret end
    __re_isalpha
end

# ---------------------------------------------------------------------------
#  Parsing
# ---------------------------------------------------------------------------

# A node of the parsed pattern (5 cells: kind a b c d).  A sequence or
# alternatives are a node of the first and the rest, a chain as long as the
# pattern that is walked in a loop; what is inside a group or a repetition
# is a call deeper, and __re_deeper bounds that.
[*, kind:int, a:any | b:any] -> [* | node:ptr]
word __re_node
    let k a b in
        40 halloc
        dup k ! dup 8 + a ! dup 16 + b ! dup 24 + 0 ! dup 32 + 0 !
    end
end

[*] -> [* | node:ptr]
word __re_empty __RE_EMPTY 0 0 __re_node end

# Frees a parsed pattern (each instruction has a copy of its set).
[* | node:ptr] -> [*]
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

# The next byte of the pattern, -1 at its end or after a mistake.
[*] -> [* | c:int]
word __re_peek
    _re_error @ 0 > __re_i @ __re_n @ >= or if -1 ret end
    __re_p @ __re_i @ + u8@
end

# The byte after the next one, or -1.
[*] -> [* | c:int]
word __re_peek2
    _re_error @ 0 > __re_i @ 1 + __re_n @ >= or if -1 ret end
    __re_p @ __re_i @ + 1 + u8@
end

[*] -> [*]
word __re_adv __re_i dup @ 1 + ! end

# Takes the next byte (-1 at the end).
[*] -> [* | c:int]
word __re_next __re_peek __re_adv end

# An empty set of bytes (256 flags).
[*] -> [* | set:ptr]
word __re_newset 256 halloc dup 256 memzero end

# Adds a byte to the set being built (and its other case with
# REGEX_ICASE).
[* | c:int] -> [*]
word __re_set_add1
    dup __re_set @ + 1 u8!
    __re_flags @ REGEX_ICASE band if
        dup __re_isalpha if dup 32 bxor __re_set @ + 1 u8! end
    end
    drop
end

# Adds the bytes from lo to hi.
[*, lo:int | hi:int] -> [*]
word __re_set_range
    let lo hi in
        lo while dup hi <= do dup __re_set_add1 1 + end drop
    end
end

# Whether \c stands for a set: d D w W s S.
[* | c:int] -> [* | bool]
word __re_class_escape?
    32 bor is? ['d' | 'w' | 's']
end

# Adds the bytes from lo to hi, as they are.
[*, lo:int | hi:int] -> [*]
word __re_put_range over - 1 + swap __re_set @ + swap 1 memset_bytes end

# Adds the bytes of \e to the set being built.
[* | e:int] -> [*]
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

# The byte \c stands for (c after the backslash, taken).
[* | c:int] -> [* | byte:int]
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

# A node matching the byte (either case with REGEX_ICASE).
[* | c:int] -> [* | node:ptr]
word __re_lit
    __re_flags @ REGEX_ICASE band over __re_isalpha and if
        __re_newset __re_set!
        __re_set_add1
        __RE_CLASS __re_set @ 0 __re_node ret
    end
    __RE_CHAR swap 0 __re_node
end

# A byte of a set ([...]); \d and the like give -2 - the letter.
[*] -> [* | c:int]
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

# Adds a byte, a range or \d and the like to the set being built.
[*] -> [*]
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

# A set of bytes: [...] (the "[" taken).
[*] -> [* | node:ptr]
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

# \n, the text group n matched (a group opened before it).
[* | n:int] -> [* | node:ptr]
word __re_backref
    dup __re_ng @ >= if
        drop __RE_E_GROUP __re_fail __re_empty ret
    end
    __RE_BREF swap __re_flags @ REGEX_ICASE band 0 != __re_node
end

# What follows a backslash (taken).
[*] -> [* | node:ptr]
word __re_escape
    __re_next
    dup -1 == if drop __RE_E_ESCAPE __re_fail __re_empty ret end
    dup 'b' == if drop __RE_WORDB 0 0 __re_node ret end
    dup 'B' == if drop __RE_NWORDB 0 0 __re_node ret end
    dup 'A' == if drop __RE_STRBEG 0 0 __re_node ret end
    dup is? ['Z' | 'z'] if drop __RE_STREND 0 0 __re_node ret end
    dup is? ['1'..'9'] if '0' - __re_backref ret end
    dup __re_class_escape? if
        __re_newset __re_set! __re_add_escape
        __RE_CLASS __re_set @ 0 __re_node ret
    end
    __re_escape_char __re_lit
end

# The flag of an inline flag letter (0 for another byte).
[* | c:int] -> [* | bit:int]
word __re_flagbit
    dup 'i' == if drop REGEX_ICASE ret end
    dup 'm' == if drop REGEX_MULTILINE ret end
    dup 's' == if drop REGEX_DOTALL ret end
    drop 0
end

# Takes the ")" closing a group.
[* | node:ptr] -> [* | node:ptr]
word __re_close
    __re_peek ')' == if __re_adv else __RE_E_OPEN __re_fail end
end

# How many bytes the node matches, -1 when that varies.
[* | node:ptr] -> [* | width:int]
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
            nd 8 + @ __re_width dup 0 < if ret end
            nd 16 + @ *
            ret
        end
        0
    end
end

# One more level of groups, or one more repetition of a repetition in the
# pattern: 200 at most.
[*] -> [*]
word __re_deeper
    __re_deep @ 1 + dup __re_deep!
    200 > if __RE_E_DEEP __re_fail end
end

# A look-around (its "(?=", "(?!", "(?<=" or "(?<!" taken): kind 0
# ahead, 1 not ahead, 2 behind, 3 not behind.
[* | kind:int] -> [* | node:ptr]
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

# A numbered group, its "(" taken.
[*] -> [* | node:ptr]
word __re_capture
    __re_ng @ __re_ng dup @ 1 + !
    let idx in
        __re_alt __re_close
        __RE_GROUP swap idx __re_node
    end
end

# A group (the "(" taken).
[*] -> [* | node:ptr]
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

# A byte, a set, a group, an anchor or an escape.
[*] -> [* | node:ptr]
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
    dup is? ['*' | '+' | '?'] if drop __RE_E_NOTHING __re_fail __re_empty ret end
    dup -1 == if drop __re_empty ret end
    __re_lit
end

# A decimal number in the pattern and its number of digits (a value over
# 1000000 counts as 1000001: too large for a repetition anyway).
[*] -> [*, value:int | count:int]
word __re_digits
    0 0
    begin
        __re_peek dup __re_isdigit not if drop ret end
        '0' - rot 10 * + 1000001 min swap 1 + __re_adv
    again
end

# A repetition {n}, {n,}, {,m} or {n,m} (at the "{"); not one, the "{" is
# a byte of its own.
[*] -> [*, min:int, max:int | ok:bool]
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

# A repetition at the cursor, if any (max -1: no limit).
[*] -> [*, min:int, max:int | ok:bool]
word __re_quantifier
    __re_peek
    dup '*' == if drop __re_adv 0 -1 1 ret end
    dup '+' == if drop __re_adv 1 -1 1 ret end
    dup '?' == if drop __re_adv 0 1 1 ret end
    '{' == if __re_brace ret end
    0 0 0
end

# The repetition is one of *, + and ?, and not lazy.
[*, min:int, max:int | lazy:bool] -> [* | bool]
word __re_plain? let lo hi lazy in lazy not lo 1 u<= and hi -1 == lo 0 == hi 1 == and or and end end

# The node repeated (lazily when a "?" follows).
[*, node:ptr, min:int | max:int] -> [* | node:ptr]
word __re_rep
    let nd lo hi in
        hi 0 >= hi lo < and if __RE_E_ORDER __re_fail end
        lo 1000 > hi 1000 > or if __RE_E_COUNT __re_fail end
        __re_peek '?' == dup if __re_adv end let lazy in
            # (`x**` is x*, `(?:x+)?` too: one repetition, where each more made the
            # choices to try many times as many)
            nd @ __RE_REP == lo hi lazy __re_plain? and nd 16 + @ nd 24 + @ nd 32 + @ __re_plain? and if
                nd 16 + lo nd 16 + @ min !
                nd 24 + hi nd 24 + @ min !
                nd ret
            end
            __RE_REP nd lo __re_node
            dup 24 + hi !
            dup 32 + lazy !
        end
    end
end

# An atom and its repetitions.
[*] -> [* | node:ptr]
word __re_quant
    __re_atom 0
    let nd n in
        begin
            __re_quantifier
            not if 2drop nd ret end
            n if __re_deeper end
            1 n+!
            nd -rot __re_rep nd!
        again
    end
end

# Atoms one after another, up to a "|" or ")".
[*] -> [* | node:ptr]
word __re_cat
    0 0
    let first last in
        # (last: the chain's last node, 0: none yet)
        begin
            __re_peek is? [-1 | '|' | ')'] if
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

# Alternatives.
[*] -> [* | node:ptr]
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

# Adds an instruction.  After a mistake (too many instructions, no memory)
# none is added, and the index is 0's.
[*, op:int, a:any | b:any] -> [* | index:int]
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

[* | index:int] -> [* | addr:ptr]
word __re_ins 24 * __re_prog @ + end

# Points a SPLIT at the instruction after it and at out (out first when
# lazy).
[*, split:int, out:int | lazy:bool] -> [*]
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

# Whether the node can match nothing.
[* | node:ptr] -> [* | bool]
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

# The capture cell where the repetition's turns start, one for all its
# copies (kept in the node's d above the lazy flag); -1 when a turn cannot
# match nothing.
[* | node:ptr] -> [* | reg:int]
word __re_rep_reg
    let nd in
        nd 32 + @ 1 shr dup if 1 - ret end drop
        nd 8 + @ __re_nullable not if -1 ret end
        __re_ng @ 2 * __re_nreg @ +
        __re_nreg dup @ 1 + !
        dup 1 + 2 * nd 32 + @ + nd 32 + swap !
    end
end

# A repetition's instructions.
[* | node:ptr] -> [*]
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

# A node's instructions.
[* | node:ptr] -> [*]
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

# The first-byte set's walk (st: [0] visited bytes, [8] the stack of pcs, [16] its depth, [24] the
# set): queues an instruction not yet seen.
[*, st:ptr | pc:int] -> [*]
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

# Puts a byte in the set.
[*, st:ptr | byte:int] -> [*]
word __re_fs_bit
    let st b in
        st 24 + @ b 3 shr + dup u8@ 1 b 7 band shl bor u8!
    end
end

# Finds the set of bytes a match of the regex can start with (its kind 4 and a 32-byte bitset at
# 72), when the pattern has no single first byte and no match starts at an assertion, empty, or
# with a byte of any value.
[* | re:ptr] -> [*]
word __re_first_set
    let re in
        re 8 + @ let np in
            32 halloc dup 32 memzero
            np halloc dup np memzero
            np 8 * halloc
            0                                # the failure flag
            let set vis stk bad_ in
                32 halloc
                let st in
                    st vis !
                    st 8 + stk !
                    st 24 + set !
                    st 16 + 0 !
                    st 0 __re_fs_visit
                    while st 16 + @ 0 > bad_ 0 == and do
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
                                else 1 bad_! end
                            end
                        end
                    end
                    st hfree
                end
                vis hfree stk hfree
                bad_ if
                    set hfree
                else
                    re 72 + set !
                    re 56 + 4 !
                end
            end
        end
    end
end

# Whether the instruction takes one byte, whatever stands around it.
[* | ins:ptr] -> [* | bool]
word __re_one? u32@ __RE_CLASS <= end

# Whether an instruction that takes one byte takes that one.
[*, ins:ptr | c:int] -> [* | bool]
word __re_takes?
    let ins c in
        ins u32@ let op in
            op __RE_CHAR == if c ins 8 + @ ==
            elif op __RE_CLASS == if ins 8 + @ c + u8@ 0 !=
            elif op __RE_ANY == if c 10 !=
            else 1 end
        end
    end
end

# Whether no byte is in both sets (256 bytes, 0 or 1 each).
[*, a:ptr | b:ptr] -> [* | bool]
word __re_apart?
    let a b in
        32 for i in a i 8 * + @ b i 8 * + @ band if 0 ret end end
        1
    end
end

# Whether none of the bytes in the table is one that the instructions from pc on
# can start with (the end of the match or of the text is none).  For work: room
# for a byte and then a cell for each instruction.
[*, re:ptr, pc:int, table:ptr | work:ptr] -> [* | bool]
word __re_ends_run?
    let re from tab vis in
        re 8 + @ let np in
            vis np memzero
            vis np 7 + -8 band + dup from ! dup 8 + let base top in
                vis from + 1 u8!
                while top base > do
                    8 top-!
                    re @ top @ 24 * + let ins in
                        -1 -1 let a b in
                            # (no match: see __re_first_set)
                            ins u32@ let op in
                                op __RE_CHAR == if tab ins 8 + @ + u8@ if 0 ret end
                                elif op __RE_CLASS == if tab ins 8 + @ __re_apart? not if 0 ret end
                                elif op __RE_RUN == if
                                    tab ins 8 + @ __re_apart? not if 0 ret end
                                    ins 16 + @ a!
                                elif op __RE_SAVE == if top @ 1 + a!
                                elif op __RE_JMP == if ins 8 + @ a!
                                elif op __RE_SPLIT == if ins 8 + @ a! ins 16 + @ b!
                                elif op __RE_PROGRESS == if top @ 1 + a! ins 16 + @ b!
                                elif op __RE_EOL == if tab 10 + u8@ if 0 ret end
                                elif op __RE_MATCH != op __RE_STREND != and if 0 ret end
                            end
                            a 0 >= and-if vis a + u8@ 0 == end if vis a + 1 u8! top a ! 8 top+! end
                            b 0 >= and-if vis b + u8@ 0 == end if vis b + 1 u8! top b ! 8 top+! end
                        end
                    end
                end
            end
        end
        1
    end
end

# Makes the greedy loops over one byte (`[a-z]+`, `\d*`) whose bytes nothing after
# them can start with an __RE_RUN: it takes all that there are, and gives none
# back, as no match is to be had from fewer.
[* | re:ptr] -> [*]
word __re_note_runs
    0 let re work in
        re 8 + @ 3 - 0 max for i in
            re @ i 24 * + let ins in
                # SPLIT i+1 i+3, the byte, JMP i
                ins u32@ __RE_SPLIT ==
                and-if ins 8 + @ i 1 + == end and-if ins 16 + @ i 3 + == end
                and-if ins 24 + __re_one? end
                and-if ins 48 + u32@ __RE_JMP == end and-if ins 56 + @ i == end
                if
                    work 0 == if re 8 + @ 9 * 16 + halloc work! end
                    ins 24 + u32@ __RE_CLASS == let own in
                        own if ins 32 + @ else 256 halloc end let t in
                            own not if 256 for c in t c + ins 24 + c __re_takes? u8! end end
                            re i 3 + t work __re_ends_run? if
                                # (the class after it, which nothing runs any more, keeps the table)
                                ins __RE_RUN ! ins 8 + t ! ins 24 + __RE_CLASS ! ins 32 + t !
                            elif own not if t hfree end
                        end
                    end
                end
            end
        end
        work if work hfree re __re_head_run end
    end
end

# Notes at a run that the regex begins with (`[a-z]+`: the byte, and the run of
# it) that a match that failed after it fails from all its bytes: each of them
# would run to the same place.  Not where a back-reference could tell them
# apart, nor in a loop, where the run is not the first one.
[* | re:ptr] -> [*]
word __re_head_run
    0 let re pc in
        while re @ pc 24 * + u32@ __RE_SAVE == do 1 pc+! end
        pc let first in
            while re @ pc 24 * + __re_one? do 1 pc+! end
            re @ pc 24 * + let run in
                run u32@ __RE_RUN != if ret end
                pc first - for k in
                    re @ first k + 24 * + let ins in
                        ins u32@ __RE_CLASS == if
                            ins 8 + @ run 8 + @ 256 memeq not if ret end
                        else
                            256 for c in ins c __re_takes? run 8 + @ c + u8@ != if ret end end
                        end
                    end
                end
                re 8 + @ for i in
                    re @ i 24 * + let ins in
                        ins u32@ let op in
                            op __RE_BREF == if ret end
                            op __RE_JMP == op __RE_SPLIT == or and-if ins 8 + @ pc <= end and-if i pc 2 + != end if ret end
                            op __RE_SPLIT == op __RE_PROGRESS == or and-if ins 16 + @ pc <= end if ret end
                        end
                    end
                end
                run 4 + 1 u32!
            end
        end
    end
end

# How a match of the regex can start (for skipping positions in a search).
[* | re:ptr] -> [*]
word __re_start_kind
    let re in
        1
        # (a word's edge takes no byte)
        while dup __re_ins @ __RE_SAVE == or-if dup __re_ins @ __RE_WORDB == end do 1 + end
        dup __re_ins dup @
        dup __RE_CHAR == if
            drop 8 + @ re 64 + swap ! re 56 + 1 !
            # (and the bytes after it)
            0 let pc k in
                while k 16 < and-if pc k + __re_ins @ __RE_CHAR == end do
                    re 224 + k + pc k + __re_ins 8 + @ u8! 1 k+!
                end
                re 216 + k !
            end
            ret
        end
        __RE_BOL == if
            8 + @ if 2 else 3 end re 56 + swap ! drop ret
        end
        2drop
        re 56 + 0 !
        re __re_first_set
    end
end

# The one byte the instructions from pc on can start with, plus 1, or 0.
[* | pc:int] -> [* | b:int]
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

# Notes at each choice the bytes its two ways start with, in the upper half
# of the operation's cell (16 bits each).
[*] -> [*]
word __re_note_ways
    __re_nprog @ for j in
        j dup __re_ins let i ins in
            ins @ __RE_SPLIT == if
                ins 4 + ins 8 + @ __re_way ins 16 + @ __re_way 16 shl bor u32!
            end
        end
    end
    # (a loop's jump back to its choice is that choice)
    __re_nprog @ for j in
        j __re_ins let ins in
            ins @ __RE_JMP == if
                ins 8 + @ __re_ins let to in
                    to u32@ __RE_SPLIT == if ins to 24 memcpy 2drop end
                end
            end
        end
    end
end

# Compiles a pattern; flags: REGEX_ICASE, REGEX_MULTILINE, REGEX_DOTALL
# (or 0).  The result is 0 when the pattern is wrong (regex_error says
# why); free a regex with regex_free.
[*, pattern:ptr, pattern_len:int | flags:int] -> [* | own re:ptr]
word regex_compile
    _threads_on? if __regex_compile_locked else __regex_compile end
end noinline
must-use

# (the entry points a test and a jump: the locked calls words of their
# own, so that a caller's code holds no copy of them)
[*, pattern:ptr, pattern_len:int | flags:int] -> [* | re:ptr]
word __regex_compile_locked __re_lock _tls_lock __regex_compile __re_lock _tls_unlock end noinline

# regex_compile without the lock.
[*, pattern:ptr, pattern_len:int | flags:int] -> [* | re:ptr]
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
    dup 240 + 0 !
    dup 248 + 64 memzero
    dup 248 + __re_flags @ _REGEX_STEPS band if 0x7fffffffffffffff else 2048 end !
    dup __re_start_kind
    __re_flags @ _REGEX_STEPS band 0 == if dup __re_note_runs end
    __re_note_ways
end

# Frees a compiled regex (0 is ignored).
[* | own re:ptr] -> [*]
word regex_free
    dup 0 == if drop ret end
    let re in
        0 while dup re 8 + @ < do
            dup 24 * re @ +
            dup @ __RE_CLASS == if 8 + @ hfree else drop end
            1 +
        end drop
        re 72 + @ dup 0 != if hfree else drop end
        re 256 + @ while dup do dup @ swap hfree end drop
        re @ hfree re 32 + @ hfree re 40 + @ hfree re hfree
    end
end

# The number of groups, the whole match (group 0) included.
[* | re:ptr] -> [* | n:int]
word regex_groups 16 + @ end

# Where group i of the last match starts and ends (-1 -1 when it took no
# part in it).  Group 0 is the whole match.
[*, re:ptr | i:int] -> [*, start:int | end:int]
word regex_group
    over 16 + @ over <= over 0 < or if 2drop -1 -1 ret end
    2 * 8 * swap 32 + @ + dup @ swap 8 + @
end

# ---------------------------------------------------------------------------
#  Matching
# ---------------------------------------------------------------------------

# Makes room on the backtracking stack (0: no memory).
[*] -> [* | ok:bool]
word __rx_grow
    __rx @ 40 + @ __rx @ 48 + @ 32 * hrealloc
    dup 0 == if ret end
    __rx @ 40 + swap !
    __rx @ 48 + dup @ 2 * !
    1
end

# Pushes an entry on the backtracking stack.
[*, int | y:int] -> [*]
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

# The chunk holding the position (a position of the text).
[* | pos:int] -> [* | entry:ptr]
word __rx_cent
    let p in
        __rx_ch @ __rx_ci @ 24 * + let e in
            p e @ >= if p e @ e 16 + @ + < if e ret end end
        end
        0 __rx_cn @ 1 - let lo hi in
            while lo hi < do
                lo hi + 1 + 2 / let mid in
                    __rx_ch @ mid 24 * + @ p <= if mid lo! else mid 1 - hi! end
                end
            end
            lo __rx_ci!
        end
        __rx_ch @ __rx_ci @ 24 * +
    end
end

# The byte at a position of the chunked text.
[* | pos:int] -> [* | c:int]
word __rx_cbyte
    dup __rx_cent
    let p e in p e @ - e 8 + @ + u8@ end
end

# The byte at a position of the text (0 to its length - 1).
[* | pos:int] -> [* | c:int]
inline word __rx_byte
    __rx_ch @ if __rx_cbyte else __rx_t @ + u8@ end
end

# The byte at a position, -1 outside the text.
[* | pos:int] -> [* | c:int]
word __rx_slow
    dup 0 < over __rx_n @ >= or if drop -1 ret end
    __rx_byte
end

# The byte at the position, -1 at the end.
[*] -> [* | c:int]
word __rx_cur __rx_sp @ __rx_slow end

# The byte before the position, -1 at the start.
[*] -> [* | c:int]
word __rx_prev __rx_sp @ 1 - __rx_slow end

# A byte matched (1, on to the next instruction and byte) or not (0).
[* | ok:bool] -> [* | r:int]
word __rx_adv
    and-if __rx_pc dup @ 1 + ! __rx_sp dup @ 1 + ! 1 end
end

# A position matched (1, on to the next instruction) or not (0).
[* | ok:bool] -> [* | r:int]
word __rx_zw
    and-if __rx_pc dup @ 1 + ! 1 end
end

# The byte with an ASCII capital made small.
[* | c:int] -> [* | c:int]
word __rx_fold dup is? ['A'..'Z'] if 32 + end end

# A back-reference: the text group g matched is here (1, on past it), or
# the group took no part or the text differs (0).
[*, g:int | icase:bool] -> [* | r:int]
word __rx_bref
    let g ic in
        __rx_caps @ g 16 * + dup @ swap 8 + @
        let s e in
            s 0 < e s < or if 0 ret end
            e s - let len in
                __rx_sp @ len + __rx_n @ > if 0 ret end
                0 let i in
                    while i len < do
                        s i + __rx_byte __rx_sp @ i + __rx_byte
                        ic if __rx_fold swap __rx_fold swap end
                        != if 0 ret end
                        1 i+!
                    end
                end
                __rx_sp dup @ len + !
                __rx_pc dup @ 1 + !
                1
            end
        end
    end
end

# Runs an instruction that __rx_run left: 0 it failed, 1 go on.
[*] -> [* | r:int]
word __rx_step
    __rx_prog @ __rx_pc @ 24 * +
    dup 8 + @ over 16 + @ rot u32@
    let a b op in
        op match
            [__RE_CHAR] => __rx_cur a == __rx_adv
            [__RE_ANY] => __rx_cur dup 0 >= swap 10 != and __rx_adv
            [__RE_ANYNL] => __rx_cur 0 >= __rx_adv
            [__RE_CLASS] => __rx_cur dup 0 >= if a + u8@ else drop 0 end __rx_adv
            [__RE_BOL] => __rx_sp @ 0 == a if __rx_prev 10 == or end __rx_zw
            [__RE_EOL] =>
                __rx_sp @ __rx_n @ == or-if
                    a if __rx_cur 10 == else __rx_sp @ 1 + __rx_n @ == __rx_cur 10 == and end
                end
                __rx_zw
            [__RE_WORDB] => __rx_prev __re_isword __rx_cur __re_isword != __rx_zw
            [__RE_NWORDB] => __rx_prev __re_isword __rx_cur __re_isword == __rx_zw
            [__RE_LOOKI] => a b __rx_look
            [__RE_BREF] => a b __rx_bref
            [__RE_RUN] =>
                # (up to the window's end; __rx_run goes on)
                __rx_cur dup 0 >= if a + u8@ else drop 0 end if __rx_sp 1 +! else __rx_pc b ! end 1
            [_] => 0
        end
    end
end

# Puts __rx_run's state back in the regex and leaves r.
[*, re:ptr, sp:int, ins:ptr, top:ptr, steps:int | r:int] -> [* | r:int]
word __rx_leave
    let re sp ins top steps r in
        re 80 + sp !
        re 88 + ins re @ - 24 / !
        re 96 + top re 40 + @ - 16 / !
        re 144 + steps !
        r
    end
end

# Notes the choice at ins with the position sp in the bits of __rx_memo: 1 when
# it was noted before.
[*, re:ptr, sp:int | ins:ptr] -> [* | bool]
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
                        8 cells_+!
                        -1 regs+!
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

# Notes the choice at ins with each position from sp to last, up to one that
# was noted before: the last one before that (sp - 1 when sp was).
[*, re:ptr, sp:int, ins:ptr | last:int] -> [* | last:int]
word __rx_unseen
    let re sp ins last_ in
        begin
            re sp ins __rx_seen? if break end
            1 sp+!
            sp last_ > if break end
        again
        sp 1 -
    end
end

# The first position from pos whose byte is not in the table (bit 0), or n.
[*, text:ptr:rsi, n:int:rdx, table:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx]
:asm __re_span {
.loop:
    cmp rcx, rdx
    jge .end
    movzx eax, byte [rsi + rcx]
    test byte [rdi + rax], 1
    jz .end
    inc rcx
    jmp .loop
.end:
}
;

# The first position from pos whose byte is stop - 1, or n.
[*, text:ptr, n:int, stop:int | pos:int] -> [* | pos:int]
inline word __rx_span_to
    let text n stop pos in
        text pos + n pos - stop 1 - index_of_byte dup 0 < if drop n else pos + end
    end
end

# The first position from pos whose byte has not just bit 0 in the table, or n.
[*, text:ptr:rsi, n:int:rdx, table:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx]
:asm __re_span_lazy {
.loop:
    cmp rcx, rdx
    jge .end
    movzx eax, byte [rsi + rcx]
    cmp byte [rdi + rax], 1
    jne .end
    inc rcx
    jmp .loop
.end:
}
;

# The last position up to pos whose byte has bit 1 in the table, first - 1
# when none from first on has.
[*, text:ptr:rsi, first:int:rdx, table:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx]
:asm __re_span_back {
.loop:
    cmp rcx, rdx
    jl .end
    movzx eax, byte [rsi + rcx]
    test byte [rdi + rax], 2
    jnz .end
    dec rcx
    jmp .loop
.end:
}
;

# The place before the bytes from first to pos that all have bit 0 in the
# table: where the first of them is (pos + 1 when none has).
[*, text:ptr:rsi, first:int:rdx, table:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx]
:asm __re_span_while {
.loop:
    cmp rcx, rdx
    jl .end
    movzx eax, byte [rsi + rcx]
    test byte [rdi + rax], 1
    jz .end
    dec rcx
    jmp .loop
.end:
    inc rcx
}
;

# Tables for going on to where a match can start, by its first bytes:
#   [t +   0]  256 bytes: how far on the next place to look at is, by the byte
#              that is the last of the first [t + 520] (0: it fits)
#   [t + 256]  256 bytes: bit i says that the byte can be number i
#   [t + 512]  how many bytes of a match are known (8 at most)
#   [t + 520]  how many the first table is for
#   [t + 528]  which word is quickest: 0 __re_scan, 1 __re_scan_far, 2 __re_scan_near,
#              3 __re_scan_loop, for which only these two are: at [t + 536] the table of
#              the loop a match begins with, and [t + 520] is 1 when the loop can be all
#              there is before the text's end; 4 __re_scan_many, with tables of its own
#   [t + 544]  for __re_scan_near: the bytes the first can be, from the one to that
#              many after it, and another such pair, each 16 times
const __RE_SCAN_SIZE 608

# The first position from pos where a match can start, or n + 1: a place looked at
# tells how far on the next one is.
[*, text:ptr:rsi, n:int:rdx, tables:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx]
:asm __re_scan {
    mov r8, [rdi + 512]
    lea r10, [rdx + 1]
    sub rdx, r8
    mov r9, [rdi + 520]
    lea r9, [rsi + r9 - 1]
.loop:
    cmp rcx, rdx
    jg .none
    movzx eax, byte [r9 + rcx]
    movzx eax, byte [rdi + rax]
    add rcx, rax
    test eax, eax
    jnz .loop
    mov r11, r8
.more:
    sub r11, 1
    js .end
    lea rax, [rsi + r11]
    movzx eax, byte [rax + rcx]
    movzx eax, byte [rdi + rax + 256]
    bt eax, r11d
    jc .more
    inc rcx
    jmp .loop
.none:
    mov rcx, r10
.end:
}
;

# The same, for where nearly every place looked at has a byte that is nowhere in
# the first ones: the next one does not wait for the table.
[*, text:ptr:rsi, n:int:rdx, tables:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx]
:asm __re_scan_far {
    push rbx
    mov r8, [rdi + 512]
    lea r10, [rdx + 1]
    sub rdx, r8
    mov rbx, [rdi + 520]
    lea r9, [rsi + rbx - 1]
.loop:
    cmp rcx, rdx
    jg .none
    movzx eax, byte [r9 + rcx]
    movzx eax, byte [rdi + rax]
    cmp eax, ebx
    jne .near
    add rcx, rbx
    jmp .loop
.near:
    add rcx, rax
    test eax, eax
    jnz .loop
    mov r11, r8
.more:
    sub r11, 1
    js .end
    lea rax, [rsi + r11]
    movzx eax, byte [rax + rcx]
    movzx eax, byte [rdi + rax + 256]
    bt eax, r11d
    jc .more
    inc rcx
    jmp .loop
.none:
    mov rcx, r10
.end:
    pop rbx
}
;

# The same, for a match that begins with a loop that takes a byte at least: where one
# of its bytes has a byte after it that what follows can go on at, and back to the
# first of the loop's bytes there.
[*, text:ptr:rsi, n:int:rdx, tables:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx]
:asm __re_scan_loop {
    mov r8, [rdi + 536]
    lea r10, [rcx + 1]
    cmp rcx, rdx
    jge .none
    movzx eax, byte [rsi + rcx]
    movzx eax, byte [r8 + rax]
.loop:
    cmp r10, rdx
    jge .last
    movzx r11d, byte [rsi + r10]
    movzx r11d, byte [r8 + r11]
    inc r10
    add eax, eax            ; (bit 0 of this one, bit 1 of the next)
    and eax, r11d
    test al, 2
    jnz .found
    cmp r10, rdx
    jge .lastb
    movzx eax, byte [rsi + r10]
    movzx eax, byte [r8 + rax]
    inc r10
    add r11d, r11d
    and r11d, eax
    test r11b, 2
    jz .loop
.found:
    sub r10, 2
.back:
    dec r10
    cmp r10, rcx
    jl .first
    movzx eax, byte [rsi + r10]
    test byte [r8 + rax], 1
    jnz .back
.first:
    lea rcx, [r10 + 1]
    jmp .end
.lastb:
    mov eax, r11d
.last:
    and eax, [rdi + 520]
    jz .none
    dec r10
    jmp .back
.none:
    lea rcx, [rdx + 1]
.end:
}
;

# The same, for where the first byte is from one or two ranges: 16 places at a time.
[*, text:ptr:rsi, n:int:rdx, tables:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx]
:asm __re_scan_near {
    push rbx
    mov r8, [rdi + 512]
    lea r10, [rdx + 1]
    sub rdx, r8
    movdqu xmm2, [rdi + 544]
    movdqu xmm3, [rdi + 560]
    movdqu xmm4, [rdi + 576]
    movdqu xmm5, [rdi + 592]
.vec:
    lea rax, [rcx + 15]
    cmp rax, rdx
    jg .tail
    movdqu xmm0, [rsi + rcx]
    movdqa xmm1, xmm0
    psubb xmm0, xmm2
    psubb xmm1, xmm4
    movdqa xmm6, xmm0
    movdqa xmm7, xmm1
    pminub xmm0, xmm3
    pminub xmm1, xmm5
    pcmpeqb xmm0, xmm6
    pcmpeqb xmm1, xmm7
    por xmm0, xmm1
    pmovmskb r9d, xmm0
.bits:
    test r9d, r9d
    jz .next
    bsf ebx, r9d
    add rbx, rcx
    mov r11, r8
.more:
    sub r11, 1
    jz .found
    lea rax, [rsi + r11]
    movzx eax, byte [rax + rbx]
    movzx eax, byte [rdi + rax + 256]
    bt eax, r11d
    jc .more
    lea eax, [r9 - 1]
    and r9d, eax
    jmp .bits
.found:
    mov rcx, rbx
    jmp .end
.next:
    add rcx, 16
    jmp .vec
.tail:
    cmp rcx, rdx
    jg .none
    mov r11, r8
.tmore:
    sub r11, 1
    js .end
    lea rax, [rsi + r11]
    movzx eax, byte [rax + rcx]
    movzx eax, byte [rdi + rax + 256]
    bt eax, r11d
    jc .tmore
    inc rcx
    jmp .tail
.none:
    mov rcx, r10
.end:
    pop rbx
}
;

# The same, for a match that begins with many bytes of one set (at [t + 512] how many, bit
# 0 in the first table): as many places are passed over at a byte that is not in it.
[*, text:ptr:rsi, n:int:rdx, tables:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx]
:asm __re_scan_many {
    mov r8, [rdi + 512]
    sub rdx, r8
    mov r9, rcx                    ; the bytes from rcx to before it are in the set
.place:
    cmp rcx, rdx
    jg .none
    lea r10, [rcx + r8]
    mov r11, r10
.back:
    dec r11
    cmp r11, r9
    jl .end
    movzx eax, byte [rsi + r11]
    test byte [rdi + rax], 1
    jnz .back
    lea rcx, [r11 + 1]
    mov r9, r10
    jmp .place
.none:
    lea rcx, [rdx + r8 + 1]
.end:
}
;

# Runs a __RE_GIVE: all the bytes the loop can take, then back to one where what
# comes after it can go on.  The ways left are two entries: the first place, and
# the next one to try, as a negative position, with which this is run again.  How
# many steps it was; ins is 0 when there is no way.
[*, re:ptr, sp:int, ins:ptr | top:ptr] -> [*, sp:int, ins:ptr, top:ptr | steps:int]
word __rx_give
    0 3 pick 5 pick 112 + @ 6 pick 128 + @ 0 let re sp ins top steps first text size c in
        sp 0 < if
            -1 sp - c!
            -16 top+! top 8 + @ first!
        elif size re 136 + @ != if
            # (chunks: a choice as others)
            re 160 + @ and-if re sp ins __rx_seen? end if 0 0 top 1 ret end
            top ins 16 + @ ! top 8 + sp !
            sp re @ ins 16 + @ 2 - 24 * + top 16 + 1 ret
        else
            ins 4 + u32@ 8 shr let stop in
                stop if text size stop sp __rx_span_to else text size ins 8 + @ sp __re_span end c!
            end
            c sp - 1 + steps!
            re 160 + @ if re sp ins c __rx_unseen c! end
        end
        c size == and-if ins 4 + u32@ 1 band 0 == end if -1 c+! end
        c size < if text first ins 8 + @ c __re_span_back c! end
        c first < if 0 0 top steps ret end
        c first > if
            top 0 ! top 8 + first !
            top 16 + ins re @ - 24 / ! top 24 + 0 c - !
            32 top+!
        end
        c re @ ins 16 + @ 24 * + top steps
    end
end noinline

# Runs a __RE_LAZY: on to the next byte where what comes after the loop can go on.
[*, re:ptr, sp:int, ins:ptr | top:ptr] -> [*, sp:int, ins:ptr, top:ptr | steps:int]
word __rx_lazy
    2 pick 4 pick 112 + @ 5 pick 128 + @ 0 0 let re sp ins top first text size c b in
        size re 136 + @ != if
            re 160 + @ and-if re sp ins __rx_seen? end if 0 0 top 1 ret end
            top ins 16 + @ 2 - ! top 8 + sp !
            sp re @ ins 16 + @ 24 * + top 16 + 1 ret
        end
        text size ins 8 + @ sp __re_span_lazy c!
        re 160 + @ and-if re sp ins c __rx_unseen c != end if 0 0 top c first - 1 + ret end
        c size == if ins 4 + u32@ 2 * else ins 8 + @ text c + u8@ + u8@ end b!
        b 2 band 0 == if 0 0 top c first - 1 + ret end
        b 1 band if top ins re @ - 24 / ! top 8 + c 1 + ! 16 top+! end
        c re @ ins 16 + @ 24 * + top c first - 1 +
    end
end noinline

# Runs a __RE_BREF of the same case in text that is not in chunks: past what the
# group took; ins is 0 when that is not here, or the group took nothing.
[*, re:ptr, sp:int, ins:ptr | top:ptr] -> [*, sp:int, ins:ptr, top:ptr | steps:int]
word __rx_same
    let re sp ins top in
        re 32 + @ ins 8 + @ 16 * + dup @ swap 8 + @ re 112 + @ let from to text in
            from 0 >= to from >= and and-if sp to from - + re 136 + @ <= end
            and-if text from + text sp + to from - memeq end if
                sp to from - + ins 24 + top 0
            else
                0 0 as ptr top 0
            end
        end
    end
end noinline

# Runs an instruction that is not one of those __rx_run knows: where that leaves
# its state, and 1 to go on, 0 when it failed, else what __rx_run is to end with.
[*, re:ptr, sp:int, ins:ptr, top:ptr | steps:int] -> [*, sp:int, ins:ptr, top:ptr, steps:int | r:int]
word __rx_more
    0 let re sp ins top steps r in
        ins u32@ let op in
            op __RE_GIVE == op __RE_LAZY == or if
                top 16 + re 40 + @ re 48 + @ 16 * + u>= if 5 r! end
                steps re 152 + @ >= if 6 r! end
            elif op __RE_BREF == and-if re 128 + @ re 136 + @ == ins 16 + @ 0 == and end not if
                4 r!
            end
            r if re sp ins top steps r __rx_leave drop sp ins top steps r ret end
            re sp ins top
            op __RE_GIVE == if __rx_give elif op __RE_LAZY == if __rx_lazy else __rx_same end
            2 pick 0 != swap steps + swap
        end
    end
end noinline

# Runs the instructions from the state's, going back to the last choice when
# one fails, until: 0 no choice is left, 2 the regex matched, 3 a look-around's
# end, 4 an instruction for __rx_step (a look-around, a back-reference, or
# bytes outside the window), 5 the stack is full, 6 __rx_event's steps are
# done.
[* | re:ptr] -> [* | r:int]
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
                    if 1 sp+! 24 ins+! continue end
                elif sp re 136 + @ < if
                    re sp ins top steps 4 __rx_leave ret
                end
            elif op __RE_RUN == if
                ins 4 + u32@ op!
                sp lo - size u< if
                    op 255 > if
                        text lo size + op 8 shr sp __rx_span_to sp!
                    else
                        ins 8 + @ c! lo size + op!
                        while sp op < and-if c text sp + u8@ + u8@ end do 1 sp+! end
                        ins 4 + u32@ op!
                    end
                end
                sp lo - size u>= and-if sp re 136 + @ < end if re sp ins top steps 4 __rx_leave ret end
                op 1 band if re 200 + sp ! end
                prog ins 16 + @ 24 * + ins! continue
            elif op __RE_SPLIT == if
                top full u>= if re sp ins top steps 5 __rx_leave ret end
                steps re 152 + @ >= if re sp ins top steps 6 __rx_leave ret end
                1 steps+!
                re 160 + @ and-if re sp ins __rx_seen? end not if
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
                    top ins 16 + @ ! top 8 + sp ! 16 top+!
                    prog ins 8 + @ 24 * + ins!
                    continue
                end
            elif op __RE_SAVE == if
                top full u>= if re sp ins top steps 5 __rx_leave ret end
                ins 8 + @ op!
                top op 1 + neg ! top 8 + op 8 * caps + @ ! 16 top+!
                op 8 * caps + sp !
                24 ins+! continue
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
                sp 0 == if 24 ins+! continue end
            elif op __RE_STREND == if
                sp re 136 + @ == if 24 ins+! continue end
            elif op __RE_BOL == if
                sp 0 == if 24 ins+! continue end
                ins 8 + @ if
                    sp 1 - lo - size u>= if re sp ins top steps 4 __rx_leave ret end
                    text sp + 1 - u8@ 10 == if 24 ins+! continue end
                end
            elif op __RE_WORDB == op __RE_NWORDB == or if
                sp lo <= sp lo - size >= or if re sp ins top steps 4 __rx_leave ret end
                text sp + u8@ __re_isword text sp + 1 - u8@ __re_isword == op __RE_WORDB == != if
                    24 ins+! continue
                end
            elif op __RE_EOL == if
                sp re 136 + @ == if 24 ins+! continue end
                ins 8 + @ sp 1 + re 136 + @ == or if
                    sp lo - size u>= if re sp ins top steps 4 __rx_leave ret end
                    text sp + u8@ 10 == if 24 ins+! continue end
                end
            else
                re sp ins top steps __rx_more op! steps! top! ins! sp!
                op 1 > if op ret end
                op if continue end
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
                -16 top+!
                top @ op!
                op 0 >= if prog op 24 * + ins! top 8 + @ sp! break end
                caps op 1 + neg 8 * + top 8 + @ !
            again
        again
    end
end

# __rx_next_start after p for a regex that __rx_prepare found out something about.
[*, re:ptr | p:int] -> [* | start:int]
word __rx_far_start
    __rx_n @ let re p n in
        re 280 + @ if __rx_t @ n re 280 + @ p __re_span p! end
        p n < if
            re 288 + @ if re p 1 + __rx_text_skip else re 264 + @ p 1 + __rx_scan_skip end
        else n 1 + end p!
        p n > if re 200 + n ! -1 ret end
        re 200 + p ! p
    end
end noinline

# The next position where a match can start, noted as the one tried; -1 when
# there is none (in the window), or in a look-around.
[* | re:ptr] -> [* | start:int]
word __rx_next_start
    let re in
        re 200 + @ re 56 + @ re 120 + @ re 128 + @ +
        let p kind end_ in
            p 0 < kind 3 band or re 240 + @ or if -1 ret end
            # (the window has gone on since: the next one is before it)
            p 1 + re 120 + @ < if -1 ret end
            kind 8 >= and-if __rx_ch @ 0 == end if re p __rx_far_start ret end
            p 1 +
            kind 4 band if re 112 + @ end_ re 72 + @ 3 pick __re_set_skip nip end
            dup end_ < if dup re 200 + swap ! ret end
            # (the ones up to the window's end are no starts)
            drop re 200 + p end_ 1 - max ! -1
        end
    end
end

# Takes the backtracking stack down to top, undoing the captures made
# since (the choices left are dropped).
[* | top:int] -> [*]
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

# The search has taken many steps for its text: from here on it keeps a bit
# for each choice (an instruction at a position) it takes, as one taken again
# only fails again, so the steps are at most the instructions times the text.
# Not for a regex with back-references or with look-arounds that have choices
# or groups in them, whose choices can end in another way the next time; a repetition that checks its progress has
# a bit more for whether it took something.  0 when the search is out of
# steps.
[*] -> [* | ok:bool]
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
                1 pc+!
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

# Puts the window over the chunk of the position.
[*] -> [*]
word __rx_window
    __rx_ch @ 0 == if ret end
    __rx_sp @ dup 0 < over __rx_n @ >= or if drop ret end
    __rx_cent let e in
        __rx_t e 8 + @ e @ - !
        __rx_lo e @ !
        __rx_size e 16 + @ !
    end
end

# Runs instructions to a match, or to the end of a look-around's (at the
# position target, when that is not -1).
[* | target:int] -> [* | found:bool]
word __rx_go
    let target in
        begin
            __rx @ __rx_run let r in
                r 0 == if 0 ret end
                r 2 == if
                    __rx_sp @ __rx_must @ != and-if __rx_whole @ 0 == or-if __rx_sp @ __rx_n @ == end end if 1 ret end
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

# A look-around (how: its kind, plus 4 times its width behind): 1 when it
# holds (on at after, the position as it was), else 0.
[*, after:int | how:int] -> [* | r:int]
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
            and-if
                after __rx_pc swap ! 1
            end
        end
    end
end

# Resumes at the last choice left (undoing the captures made since); 0
# when there is none (above the floor a look-around started at).
[*] -> [* | ok:bool]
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

# Tries a match at the position (and maybe at some after it: __rx_start is
# the last one tried).
[* | start:int] -> [* | matched:bool]
word __rx_exec
    __rx @ let re in
        dup re 200 + swap !
        re 80 + swap ! re 88 + 0 ! re 96 + 0 ! re 104 + 0 !
        re 32 + @ dup re 24 + @ 8 * + let cell end_ in
            while cell end_ < do cell -1 ! 8 cell+! end
        end
    end
    __rx_ch @ if __rx_window end
    -1 __rx_go
end

# The first position from pos whose byte is in the 256-bit set, len + 1 when none is.
[*, text:ptr:rsi, len:int:rdx, set:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx]
:asm __re_set_skip {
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

# Where the bn bytes at b first occur in the n bytes at a (index_of's
# answer, 16 start positions at a time: the first and the last byte of
# the needle are compared, the rest where both match), or -1.
[*, a:any, n:int, b:any | bn:any] -> [* | at:any]
:asm _bytes_search {
    push rbx
    push rbp
    mov r9, [r12]
    mov rdx, [r12 + 8]
    mov r8, [r12 + 16]
    mov rsi, [r12 + 24]
    add r12, 24
    xor ecx, ecx
    test r9, r9
    jz .found
    cmp r8, r9
    jb .none
    movzx eax, byte [rdx]
    movd xmm0, eax
    punpcklbw xmm0, xmm0
    punpcklwd xmm0, xmm0
    pshufd xmm0, xmm0, 0
    movzx eax, byte [rdx + r9 - 1]
    movd xmm1, eax
    punpcklbw xmm1, xmm1
    punpcklwd xmm1, xmm1
    pshufd xmm1, xmm1, 0
    lea r10, [r9 - 1]
    mov r11, r8
    sub r11, r9
.vec:
    lea rax, [rcx + 15]
    cmp rax, r11
    ja .scalar
    movdqu xmm2, [rsi + rcx]
    pcmpeqb xmm2, xmm0
    lea rax, [rsi + rcx]
    movdqu xmm3, [rax + r10]
    pcmpeqb xmm3, xmm1
    pand xmm2, xmm3
    pmovmskb eax, xmm2
.bits:
    test eax, eax
    jz .nextvec
    bsf edi, eax
    push rax
    lea rbx, [rsi + rcx]
    add rbx, rdi
    xor ebp, ebp
.cmp:
    mov al, [rdx + rbp]
    cmp al, [rbx + rbp]
    jne .miss
    inc rbp
    cmp rbp, r9
    jb .cmp
    pop rax
    add rcx, rdi
    jmp .found
.miss:
    pop rax
    lea edi, [rax - 1]
    and eax, edi
    jmp .bits
.nextvec:
    add rcx, 16
    jmp .vec
.scalar:
    cmp rcx, r11
    ja .none
    lea rbx, [rsi + rcx]
    xor ebp, ebp
.scmp:
    mov al, [rdx + rbp]
    cmp al, [rbx + rbp]
    jne .snext
    inc rbp
    cmp rbp, r9
    jb .scmp
    jmp .found
.snext:
    inc rcx
    jmp .scalar
.none:
    mov rcx, -1
.found:
    pop rbp
    pop rbx
    mov [r12], rcx
}
;

# A text that is searched for 16 places at a time, by two of its bytes:
#   [t +  0]  the next block (re + 256)
#   [t +  8]  its length, 16 bytes at most
#   [t + 16]  which two (they may be one)
#   [t + 32]  the first of them, 16 times, with the bits of [t + 64]
#   [t + 48]  the second, with those of [t + 80]
#   [t + 64], [t + 80]  the bits not looked at: 32 where either case fits
#   [t + 96]  the bytes, and [t + 112] the bits not looked at in each
#   [t + 128] the bytes (a table of 256) that a match can have before it, or 0:
#             any
const __RE_TEXT_BEFORE 128
#   [t + 136] how far after where it starts a match does, when it is the text of a
#             `(?<=...)` that the pattern begins with, else 0
const __RE_TEXT_AFTER 136
const __RE_TEXT_SIZE 144

# Where the text t is next in the n bytes, from pos on, or -1.
[*, text:ptr:rsi, n:int:rdx, t:ptr:rdi | pos:int:rcx] -> [* | pos:int:rcx]
:asm __re_find_text {
    push rbx
    sub rdx, [rdi + 8]
    mov r10, [rdi + 16]
    mov r11, [rdi + 24]
    movdqu xmm2, [rdi + 32]
    movdqu xmm3, [rdi + 48]
    movdqu xmm4, [rdi + 64]
    movdqu xmm5, [rdi + 80]
    add r10, rsi
    add r11, rsi
.vec:
    lea rax, [rcx + 15]
    cmp rax, rdx
    jg .tail
    movdqu xmm0, [r10 + rcx]
    movdqu xmm1, [r11 + rcx]
    por xmm0, xmm4
    por xmm1, xmm5
    pcmpeqb xmm0, xmm2
    pcmpeqb xmm1, xmm3
    pand xmm0, xmm1
    pmovmskb r9d, xmm0
.bits:
    test r9d, r9d
    jz .next
    bsf r8d, r9d
    add r8, rcx
    add r8, rsi
    mov rbx, [rdi + 8]
.cmp:
    movzx eax, byte [r8 + rbx - 1]
    or al, [rdi + rbx + 111]
    cmp al, [rdi + rbx + 95]
    jne .miss
    dec rbx
    jnz .cmp
    mov rcx, r8
    sub rcx, rsi
    jmp .end
.miss:
    lea eax, [r9 - 1]
    and r9d, eax
    jmp .bits
.next:
    add rcx, 16
    jmp .vec
.tail:
    cmp rcx, rdx
    jg .none
    lea r8, [rsi + rcx]
    mov rbx, [rdi + 8]
.tcmp:
    movzx eax, byte [r8 + rbx - 1]
    or al, [rdi + rbx + 111]
    cmp al, [rdi + rbx + 95]
    jne .tnext
    dec rbx
    jnz .tcmp
    jmp .end
.tnext:
    inc rcx
    jmp .tail
.none:
    mov rcx, -1
.end:
    pop rbx
}
;

# ---------------------------------------------------------------------------
#  What is found out about a regex that searches much
# ---------------------------------------------------------------------------

# A block that goes with the regex, its first cell not to be written.
[*, re:ptr | size:int] -> [* | block:ptr]
word __rx_block
    halloc let re b in b re 256 + @ ! re 256 + b ! b end
end

# How common a byte is in texts, very roughly (of 224).
[* | byte:int] -> [* | n:int]
word __rx_common
    let c in
        c is? ['a'..'z'] if "\x08\x02\x04\x04\x0c\x03\x02\x04\x08\x01\x01\x05\x03\x07\x08\x03\x01\x07\x07\x0a\x04\x01\x02\x01\x02\x01" drop c + 'a' - u8@ ret end
        c 32 == if 20 ret end
        c 10 == if 4 ret end
        c is? [0..8] if 0 ret end
        c 128 < if 1 else 0 end
    end
end

# The two ways on from an instruction that is a choice, else -1 -1.  (A loop
# over one byte made a __RE_GIVE or __RE_LAZY starts two before where it ends.)
[* | ins:ptr] -> [*, a:int | b:int]
word __rx_ways
    let ins in
        ins u32@ let op in
            op __RE_SPLIT == if ins 8 + @ ins 16 + @ ret end
            op __RE_GIVE == op __RE_LAZY == or if ins 16 + @ dup 2 - ret end
            -1 -1
        end
    end
end

# The bytes a match can go on with at an instruction that takes one put in
# the table with the bit.
[*, ins:ptr, table:ptr | bit:int] -> [*]
word __rx_mark
    let ins tab bit in
        ins u32@ __RE_CHAR == if tab ins 8 + @ + dup u8@ bit bor u8! ret end
        256 for c in ins c __re_takes? if tab c + dup u8@ bit bor u8! end end
    end
end

# A walk over the instructions that can come next without a byte taken: the bytes
# that they can go on at get the bit in the table.
struct __RxGo
    field re ptr
    field table ptr
    field bit int
    field next ptr              # 0, or a list (its number, then a cell each) for the
                                # instructions after the ones that take a byte
    field work ptr              # a byte an instruction: seen; then room for their list
    field top ptr               # its end
end

# One more instruction to go through.
[*, g:__RxGo | pc:int] -> [*]
word __rx_go_to
    let g:__RxGo pc in
        g.work@ pc + dup u8@ if drop else 1 u8! g.top@ pc ! 8 g.top+! end
    end
end

# The walk over the list from base on: whether a match can end there, or what comes
# cannot be told (every byte has the bit then, unless a list is wanted).
[*, g:__RxGo | base:ptr] -> [* | end:bool]
word __rx_reach
    0 let g:__RxGo base end_ in
        while g.top@ base > do
            -8 g.top+!
            g.top@ @ dup 24 * g.re@ @ + let pc ins in
                ins u32@ let op in
                    op __RE_CLASS <= if
                        ins g.table@ g.bit@ __rx_mark
                        g.next@ if g.next@ dup @ 1 + 8 * + pc 1 + ! g.next@ 1 +! end
                    elif op __RE_RUN == if
                        256 for c in ins 8 + @ c + u8@ if g.table@ c + dup u8@ g.bit@ bor u8! end end
                        g.next@ if g.next@ dup @ 1 + 8 * + pc ! g.next@ 1 +! end
                        g ins 16 + @ __rx_go_to
                    elif op __RE_SPLIT == op __RE_GIVE == or op __RE_LAZY == or if
                        ins __rx_ways let a b in g a __rx_go_to g b __rx_go_to end
                    elif op __RE_JMP == if
                        g ins 8 + @ __rx_go_to
                    elif op __RE_LOOKI == if
                        # (`(?=...)` that is the pattern's end says what comes; else what is after it)
                        ins 8 + @ while dup 24 * g.re@ @ + u32@ __RE_SAVE == do 1 + end
                        24 * g.re@ @ + u32@ __RE_MATCH == ins 16 + @ 3 band 0 == and
                        g swap if pc 1 + else ins 8 + @ end __rx_go_to
                    elif op __RE_PROGRESS == if
                        g pc 1 + __rx_go_to g ins 16 + @ __rx_go_to
                    elif op __RE_MATCH == op __RE_LOOKEND == or op __RE_BREF == or if
                        1 end_!
                        g.next@ 0 == if 256 for c in g.table@ c + dup u8@ g.bit@ bor u8! end end
                    elif g.next@ 0 == op __RE_STREND == op __RE_EOL == or and if
                        1 end_!
                        op __RE_EOL == if g.table@ 10 + dup u8@ g.bit@ bor u8! end
                    else
                        g pc 1 + __rx_go_to
                    end
                end
            end
        end
        end_
    end
end

# The byte that is the only one without bit 0 in the table, plus 1, shifted by 8;
# 0 when there are more, or none.
[* | table:ptr] -> [* | stop:int]
word __rx_stop
    0 let t stop in
        256 for c in t c + u8@ 1 band 0 == if stop if 0 ret end c 1 + 8 shl stop! end end
        stop
    end
end

# Makes the loops over one byte that can give some back, or are lazy, a __RE_GIVE
# or __RE_LAZY: each has a table of the bytes it takes (bit 0) and of those that
# what comes after it can go on at (bit 1).
[*, re:ptr | g:__RxGo] -> [*]
word __rx_note_loops
    0 let re g:__RxGo made in
        re 8 + @ let np in
            g.work@ np + 7 + -8 band let base in
                np for i in
                    re @ i 24 * + let ins in
                        ins u32@ __RE_RUN == if ins 4 + dup u32@ ins 8 + @ __rx_stop bor u32! end
                        ins u32@ __RE_SPLIT == if
                            ins 8 + @ ins 16 + @ 2dup min let a b body in
                                a b - abs 2 == and-if re @ body 24 * + __re_one? end
                                and-if re @ body 1 + 24 * + let back in back u32@ __RE_SPLIT == and-if back 8 + @ a == back 16 + @ b == and end end end
                                # (the jump back stays a choice, for chunks)
                                made 64 < and i body 1 + != and if
                                    re 264 __rx_block 8 + let tab in
                                        tab 256 memzero
                                        re @ body 24 * + tab 1 __rx_mark
                                        g.work@ np memzero base g.top! tab g.table! 2 g.bit! 0 g.next!
                                        g body 2 + __rx_go_to
                                        g base __rx_reach let end_ in
                                            ins a b < if __RE_GIVE tab __rx_stop else __RE_LAZY 0 end end_ bor 32 shl bor !
                                        end
                                        ins 8 + tab ! ins 16 + body 2 + !
                                        1 made+!
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# Notes the loop a match begins with (`.*x`, `[a-z]+ing`), when a match that failed
# from one of its bytes fails from all there are: each of them goes on at the
# same places, or fewer.  Not where a back-reference could tell them apart, nor
# in another loop.
[* | re:ptr] -> [*]
word __rx_note_head
    0 let re pc in
        while re @ pc 24 * + u32@ __RE_SAVE == do 1 pc+! end
        pc let first in
            while re @ pc 24 * + __re_one? do 1 pc+! end
            re @ pc 24 * + let loop_ in
                loop_ u32@ dup __RE_GIVE == swap __RE_LAZY == or loop_ 16 + @ pc 3 + == and not if ret end
                pc first - for k in
                    re @ first k + 24 * + let ins in
                        256 for c in ins c __re_takes? loop_ 8 + @ c + u8@ 1 band != if ret end end
                    end
                end
                re 8 + @ for i in
                    re @ i 24 * + let ins in
                        ins u32@ __RE_BREF == if ret end
                        i pc != i pc 2 + != and if
                            ins __rx_ways let a b in a 0 >= a b min pc 1 + <= and if ret end end
                            ins u32@ dup __RE_JMP == swap __RE_LOOKI == or and-if ins 8 + @ pc 1 + <= end if ret end
                            ins u32@ __RE_PROGRESS == and-if ins 16 + @ pc 1 + <= end if ret end
                        end
                    end
                end
                re 280 + loop_ 8 + @ !
            end
        end
    end
end

# How far on the next place to look at is, when the last of a match's first know
# bytes would be c: 0 when it can be.
[*, sets:ptr, know:int | c:int] -> [* | n:int]
word __rx_far
    let sets know c in
        know for i in sets know 1 - i - 256 * + c + u8@ if i ret end end
        know
    end
end

# The bytes that bit 0 is set for in the 256 written as one or two ranges, the way
# __re_scan_near has them: whether that is possible.
[*, bytes:ptr | out:ptr] -> [* | ok:bool]
word __rx_ranges
    0 0 0 let t out n was from in
        257 for c in
            c 256 < if t c + u8@ 1 band else 0 end let is_ in
                is_ was 0 == and if c from! end
                is_ not was and if
                    n 2 == if 0 ret end
                    # (one range is there twice)
                    2 n - for k in
                        out n k + 32 * + 16 from memset_bytes out n k + 32 * + 16 + 16 c 1 - from - memset_bytes
                    end
                    1 n+!
                end
                is_ was!
            end
        end
        n 0 >
    end
end

# The tables for __re_scan_loop, when that is quicker than what looks at each of the loop's
# runs (best: what a byte takes that word, total: how common all bytes are together).
[*, re:ptr, g:__RxGo, total:int | best:int] -> [* | made:bool]
word __rx_note_pairs
    0 0 0 0 let re g:__RxGo total best takes after pc end_ in
        re 288 + @ if 0 ret end
        while re @ pc 24 * + u32@ __RE_SAVE == do 1 pc+! end
        # (a byte of its own before the loop: one is taken)
        re @ pc 24 * + __re_one? not if 0 ret end
        pc let first in
            while re @ pc 24 * + __re_one? do 1 pc+! end
            re @ pc 24 * + dup 4 + u32@ 1 band let loop_ flag in
                loop_ u32@ __RE_RUN == flag and re 280 + @ or not if 0 ret end
                loop_ 8 + @ loop_ u32@ __RE_RUN == if
                    re 264 __rx_block 8 + let run tab in
                        256 for c in tab c + run c + u8@ 0 != u8! end
                        re 8 + @ let np in
                            g.work@ np memzero
                            g.work@ np + 7 + -8 band let base in
                                base g.top! tab g.table! 2 g.bit! 0 g.next!
                                g loop_ 16 + @ __rx_go_to
                                g base __rx_reach end_!
                            end
                        end
                        tab
                    end
                else flag end_! end
                let tab in
                    pc first - for k in
                        256 for c in re @ first k + 24 * + c __re_takes? 0 != tab c + u8@ 1 band != if 0 ret end end
                    end
                    256 for c in
                        c __rx_common let w in
                            tab c + u8@ dup 1 band if w takes+! end 2 band if w after+! end
                        end
                    end
                    takes 1000 * total / takes! after 1000 * total / after!
                    # (some 80 cycles for a place to be tried)
                    after 600 > if 0 ret end
                    2000 80 takes * after * 1000 / + best 80 takes * 1000 takes - * 1000 / + >= if 0 ret end
                    re __RE_SCAN_SIZE 8 + __rx_block 8 + let how in
                        how __RE_SCAN_SIZE memzero
                        how 520 + end_ ! how 528 + 3 ! how 536 + tab !
                        re 264 + how !
                    end
                end
            end
        end
        1
    end
end

# The tables for __re_scan_many, when a match begins with more than 8 bytes of one set.
[* | re:ptr] -> [* | made:bool]
word __rx_note_many
    0 0 let re pc n in
        while re @ pc 24 * + u32@ __RE_SAVE == do 1 pc+! end
        re @ pc 24 * + let first in
            first __re_one? not if 0 ret end
            begin
                1 n+!
                first n 24 * + let ins in
                    ins u32@ first u32@ != if break end
                    ins 8 + @ first 8 + @ == or-if first u32@ __RE_CLASS == and-if ins 8 + @ first 8 + @ 256 memeq end end
                    not if break end
                end
            again
            n 8 <= if 0 ret end
            re __RE_SCAN_SIZE 8 + __rx_block 8 + let tab in
                tab __RE_SCAN_SIZE memzero
                first tab 1 __rx_mark
                tab 512 + n ! tab 528 + 4 !
                re 264 + tab !
            end
        end
        1
    end
end

# The tables of __re_scan, by up to 8 of a match's first bytes, and which of the
# words is quickest (in about a thousandth of a cycle for a byte of a text).
[*, re:ptr | g:__RxGo] -> [*]
word __rx_note_scan
    let re g:__RxGo in
        re 8 + @ let np in
            g.work@ np + 7 + -8 band 2048 halloc np 1 + 8 * halloc 0 let base sets next_ know in
                sets 2048 memzero
                next_ 1 ! next_ 8 + 0 !
                begin
                    # (what comes after the bytes before)
                    g.work@ np memzero base g.top!
                    next_ @ for i in g next_ i 1 + 8 * + @ __rx_go_to end
                    next_ 0 !
                    sets know 256 * + g.table! 1 g.bit! next_ g.next!
                    g base __rx_reach if break end
                    1 know+!
                    know 8 == next_ @ 0 == or if break end
                again
                0x7fffffffffffffff 0 0 0 1000 let best take how total every in
                    256 for c in c __rx_common total+! end
                    know for k in
                        0 0 0 0 let fits whole on can in
                            256 for c in
                                c __rx_common let w in
                                    sets k 1 + c __rx_far let d in
                                        d 0 == if w fits+! end
                                        d k 1 + == if w whole+! end
                                        d 1 max w * on+!
                                    end
                                    sets k 256 * + c + u8@ if w can+! end
                                end
                            end
                            every can * total / every!
                            total 11 * fits 20 * + 1000 * on / total 3 * total whole - 22 * + 1000 * on / let one two in
                                one two min best < if one two min best! k 1 + take! two one < how! end
                            end
                            # (16 at a time: some 30 cycles to begin with)
                            k 0 == and-if 500 can 50000 * total / + best < end if 2 how! end
                        end
                    end
                    # (the set of the first byte, when it is all there is, does as well where
                    # most places fit, or one at a time are looked at)
                    re 56 + @ 4 != if 800
                    elif re 280 + @ re 288 + @ or if 1001
                    elif know 1 == how 2 != and if 0
                    else 200 end
                    every > take and let worth in
                        re g total worth if best else 500 end __rx_note_pairs if 0 else worth end
                    end if
                        re __RE_SCAN_SIZE 8 + __rx_block 8 + let tab in
                            tab 512 memzero
                            how 2 == and-if sets tab 544 + __rx_ranges not end if take 1 == how! end
                            256 for c in
                                tab c + sets take c __rx_far u8!
                                know for i in sets i 256 * + c + u8@ if tab 256 + c + dup u8@ 1 i shl bor u8! end end
                            end
                            tab 512 + know ! tab 520 + take ! tab 528 + how !
                            re 264 + tab !
                        end
                    end
                end
                sets hfree next_ hfree
            end
        end
    end
end

# The letter of a set of its two cases, the small one, or -1.
[* | set:ptr] -> [* | c:int]
word __rx_letter
    0 -1 let set n low in
        256 for c in set c + u8@ if 1 n+! c low! n 1 == and-if c is? ['A'..'Z'] not end if -1 ret end end end
        n 2 == and-if low 32 - set + u8@ end if low else -1 end
    end
end

# How much a text is worth searching for: more when it is long and its bytes are
# rare.
[*, t:ptr | n:int] -> [* | worth:int]
word __rx_worth
    let t n in
        0 n for i in
            t i + u8@ __rx_common let w in w 10 >= if 1 elif w 5 >= if 2 elif w 2 >= if 3 else 5 end + end
        end
    end
end

# The bytes that the instructions before pc can take, 0 when that may be all.
[*, re:ptr | pc:int] -> [* | table:ptr]
word __rx_before
    let re pc in
        re 264 __rx_block 8 + let tab in
            tab 256 memzero
            pc for i in
                re @ i 24 * + let ins in
                    ins u32@ __RE_BREF == if 0 ret end
                    ins __re_one? if ins tab 1 __rx_mark end
                    ins u32@ __RE_RUN == if 256 for c in ins 8 + @ c + u8@ if tab c + 1 u8! end end end
                end
            end
            tab 256 0 index_of_byte 0 < if 0 else tab end
        end
    end
end

# The text of a `(?<=...)` that the pattern begins with, put in room (see __rx_note_text): its
# length, 0 when there is none.
[*, re:ptr | room:ptr] -> [* | len:int]
word __rx_behind_text
    0 0 let re room pc n in
        while re @ pc 24 * + u32@ __RE_SAVE == do 1 pc+! end
        re @ pc 24 * + let look in
            look u32@ __RE_LOOKI == and-if look 16 + @ 3 band 2 == end not if 0 ret end
            look 8 + @ 2 - pc - n!
            n 16 > if 0 ret end
            n for i in
                look i 1 + 24 * + let ins in
                    ins u32@ __RE_CHAR == if ins 8 + @
                    elif ins u32@ __RE_CLASS == if ins 8 + @ __rx_letter
                    else -1 end
                    let c in
                        c 0 < if 0 ret end
                        room i + c u8! room 16 + i + ins u32@ __RE_CLASS == if 32 else 0 end u8!
                    end
                end
            end
        end
        n
    end
end

# Finds the text worth most among those that every match has in it (the bytes of
# instructions no way goes around).
[* | re:ptr] -> [*]
word __rx_note_text
    96 halloc 0 0 0 0 0 0 0 let re room pc n from best bn bfrom behind in
        # (room: the text's bytes, the bits not looked at; the same of the best)
        re room __rx_behind_text n!
        n if
            room n __rx_worth best! n bn! n behind! 0 n!
            room 32 + room 32 memcpy 2drop
        end
        begin
            re @ pc 24 * + let ins in
                ins u32@ let op in
                    op __RE_CLASS == if ins 8 + @ __rx_letter elif op __RE_CHAR == if ins 8 + @ else -1 end let c in
                        c 0 >= n 16 < and if
                            n 0 == if pc from! end
                            room n + c u8! room 16 + n + op __RE_CLASS == if 32 else 0 end u8!
                            1 n+! 1 pc+! continue
                        end
                        # (a word's edge and the like take no byte)
                        op __RE_SAVE == op __RE_BOL >= op __RE_STREND <= and or if 1 pc+! continue end
                        op __RE_LOOKI == if ins 8 + @ pc! continue end
                        room n __rx_worth let worth in
                            n worth best > and if worth best! n bn! from bfrom! 0 behind! room 32 + room 32 memcpy 2drop end
                        end
                        0 n!
                        c 0 >= if continue end
                        op __RE_CLASS <= op __RE_BREF == or op __RE_PROGRESS == or if 1 pc+!
                        elif op __RE_RUN == if ins 16 + @ pc!
                        elif op __RE_SPLIT == if
                            # (other ways end with a jump on to where they all go on; one to a
                            # choice is a copy of it, that starts before its first way)
                            ins 8 + @ ins 16 + @ max dup 1 - 24 * re @ + let out last_ in
                                last_ u32@ __RE_JMP == if last_ 8 + @
                                elif last_ u32@ __RE_SPLIT == if last_ 8 + @ last_ 16 + @ min 1 -
                                else 0 end
                                out max pc!
                            end
                        elif op __RE_JMP == and-if ins 8 + @ pc > end if ins 8 + @ pc!
                        else break end
                    end
                end
            end
        again
        best 4 > if
            re __RE_TEXT_SIZE __rx_block let t in
                t 8 + bn !
                t 96 + room 32 + 32 memcpy 2drop
                0 1000 1000 0 let i least less j in
                    bn for k in
                        t 96 + k + u8@ __rx_common let w in
                            w least < if least less! i j! w least! k i!
                            elif w less < if w less! k j! end
                        end
                    end
                    bn 1 == if i j! end
                    t 16 + i ! t 24 + j !
                    16 for k in
                        t 32 + k + t 96 + i + u8@ u8! t 48 + k + t 96 + j + u8@ u8!
                        t 64 + k + t 112 + i + u8@ u8! t 80 + k + t 112 + j + u8@ u8!
                    end
                end
                t __RE_TEXT_AFTER + behind !
                t __RE_TEXT_BEFORE + behind if 0 else re bfrom __rx_before end !
                re 288 + t !
            end
        end
        room hfree
    end
end

# The regex has searched much: what is worth finding out about it.
[* | re:ptr] -> [*]
word __rx_prepare
    dup 8 + @ over 56 + @ let re np kind in
        np 4000 > if ret end
        kind 1 != kind 3 != and if re __rx_note_text end
        __RxGo.size halloc as __RxGo let g:__RxGo in
            re g.re! np 9 * 16 + halloc g.work!
            re g __rx_note_loops
            kind 3 band 0 == if re __rx_note_head re __rx_note_many not if re g __rx_note_scan end end
            re 264 + @ re 280 + @ or re 288 + @ or if re 56 + 8 +! end
            g.work@ hfree g hfree
        end
    end
end
# __rx_skip over text in chunks (kind 1, 2 or 4, p inside the text): each
# chunk from the one holding p is skipped in as the contiguous text is.
[*, re:ptr, kind:int | p:int] -> [* | pos:int]
word __rx_cskip
    let re kind p in
        p __rx_cent __rx_ci @
        let e i in
            p e @ - let loc in
                while i __rx_cn @ < do
                    __rx_ch @ i 24 * + e!
                    e 8 + @ loc + e 16 + @ loc -
                    let a len in
                        kind 4 == if
                            a len re 72 + @ 0 __re_set_skip
                            dup len < if e @ loc + + ret end drop
                        else
                            a len kind 1 == if re 64 + @ else 10 end index_of_byte
                            dup 0 >= if e @ loc + + kind 2 == if 1 + end ret end drop
                        end
                    end
                    0 loc!
                    1 i+!
                end
            end
        end
        __rx_n @ 1 +
    end
end

# __rx_skip by the tables of __re_scan (0: none).
[*, tables:ptr | p:int] -> [* | pos:int]
word __rx_scan_skip
    let tables p in
        tables 0 == if p ret end
        __rx_t @ __rx_n @ tables p
        tables 528 + @ let how in
            how 2 == if __re_scan_near elif how 3 == if __re_scan_loop elif how 4 == if __re_scan_many elif how if __re_scan_far else __re_scan end
        end
    end
end

# The first start of a line from pos on (past the end when there is none).
[* | pos:int] -> [* | pos:int]
word __rx_line_skip
    let p in
        p 0 == if 0 ret end
        __rx_t @ p + 1 - u8@ 10 == if p ret end
        __rx_t @ p + __rx_n @ p - 10 index_of_byte
        dup 0 < if drop __rx_n @ 1 + else p + 1 + end
    end
end

# __rx_skip for a regex whose matches all have a text in them: where that is
# next, and the first place before it a match can start at.
[*, re:ptr | p:int] -> [* | pos:int]
word __rx_text_skip
    let re p in
        # (not worth it for a short one)
        __rx_n @ p - 64 < if re 264 + @ p __rx_scan_skip ret end
        begin
            re 296 + @ p < if
                re 288 + @ __RE_TEXT_AFTER + @ let after in
                    __rx_t @ __rx_n @ re 288 + @ p after - 0 max __re_find_text let at in
                        at 0 < if __rx_n @ 1 + ret end
                        re 296 + at after + !
                        re 304 + after if at after +
                        else re 288 + @ __RE_TEXT_BEFORE + @ dup if __rx_t @ p rot at 1 - __re_span_while else drop p end end !
                    end
                end
            end
            re 304 + @ p max
            re 264 + @ if
                re 264 + @ swap __rx_scan_skip
            elif re 56 + @ 2 band and-if dup __rx_n @ < end if
                __rx_line_skip
            end
            p!
            p re 296 + @ <= p __rx_n @ > or if p ret end
        again
    end
end

# The first position from pos where a match can start (past the end when
# none can).
[*, re:ptr | pos:int] -> [* | pos:int]
word __rx_skip
    let re p in
        re 56 + @
        dup 0 == if drop p ret end
        dup 8 >= if
            __rx_ch @ 0 == if
                drop re 288 + @ if re p __rx_text_skip else re 264 + @ p __rx_scan_skip end ret
            end
            7 band dup 0 == if drop p ret end
        end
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
            __rx_t @ p + __rx_n @ p -
            re 216 + @ 1 > if re 224 + re 216 + @ _bytes_search else re 64 + @ index_of_byte end
            dup 0 < if drop __rx_n @ 1 + else p + end
        else
            p __rx_line_skip
        end
    end
end

# Whether a search can skip to where a match may start (its first byte, or a
# line start) instead of trying every position.
[* | re:ptr] -> [* | bool]
word regex_skips? 56 + @ 7 band is? [1 | 2 | 4] end

# Searches the text from the position start for the first match (see
# regex_group for where it is).
[*, re:ptr, text:ptr, text_len:int | start:int] -> [* | found:bool]
word regex_search_from
    _threads_on? if __regex_search_from_locked else __regex_search_from end
end noinline

[*, re:ptr, text:ptr, text_len:int | start:int] -> [* | found:bool]
word __regex_search_from_locked __re_lock _tls_lock __regex_search_from __re_lock _tls_unlock end noinline

# regex_search_from without the lock.
[*, re:ptr, text:ptr, text_len:int | start:int] -> [* | found:bool]
word __regex_search_from
    0 __rx_ch! __regex_search_run
end

# The search itself, over the text (or the chunks in __rx_ch).
[*, re:ptr, text:ptr, text_len:int | start:int] -> [* | found:bool]
word __regex_search_run
    let re t n st in
        re __rx!
        re 288 + @ if re 296 + -1 ! end
        re 248 + @ 0 > if re 248 + n st - 16 + neg +! re 248 + @ 0 <= if re __rx_prepare end end
        re 112 + t ! re 136 + n ! re 120 + 0 !
        re 128 + __rx_ch @ if 0 else n end !
        re 144 + 0 ! re 160 + 0 !
        re 168 + st !
        re 152 + n 4 * 2000 + !
        re 184 + n 64 * 50000000 + !
        0
        st
        begin
            re swap __rx_skip
            dup n > if drop break end
            dup __rx_exec if drop drop 1 break end
            re 240 + @ if drop break end
            re 144 + @ re 184 + @ >= if drop break end
            drop re 200 + @ 1 +
        again
        re 160 + @ if re 160 + @ re 192 + @ free end
    end
end

# regex_search_chunks over a chunk table (see __rx_ch), no lock.
[*, re:ptr, table:ptr, count:int, len:int | start:int] -> [* | found:bool]
word __regex_search_chunks
    let re tab cn len st in
        tab __rx_ch! cn __rx_cn! 0 __rx_ci!
        re 0 len st __regex_search_run
        0 __rx_ch!
    end
end

[*, re:ptr, table:ptr, count:int, len:int | start:int] -> [* | found:bool]
word __regex_search_chunks_locked __re_lock _tls_lock __regex_search_chunks __re_lock _tls_unlock end noinline

# The chunk table with room for one more chunk (0 when out of memory).
[* | tab:ptr] -> [* | tab:ptr]
word __rx_room
    dup @ over 16 + @ < if ret end
    dup 16 + @ 2 * 24 * 24 + hrealloc
    dup 0 == if ret end
    dup 16 + dup @ 2 * !
end

# Appends a chunk to a chunk table (header: the number of chunks, the total
# length, the capacity; then 3 cells a chunk).  An empty chunk is left out.
# 0 when out of memory.
[*, tab:ptr, addr:ptr | len:int] -> [* | tab:ptr]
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

# An empty chunk table (0 when out of memory).
[* | capacity:int] -> [* | tab:ptr]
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

# Searches the chunk table, frees it.
[*, re:ptr, tab:ptr | start:int] -> [* | found:bool]
word __rx_run_chunks
    let re tab st in
        tab 0 == if 0 ret end
        re tab 24 + tab @ tab 8 + @ st
        _threads_on? if __regex_search_chunks_locked else __regex_search_chunks end
        tab hfree
    end
end

# regex_search_from over text held in pieces: an array of count (address,
# length) pairs, 2 cells each, in text order (empty pieces are fine), as if
# they were joined, without joining them.  ^, $, \\b, look-behind,
# back-references and the first-byte skipping work across the borders of the
# pieces; regex_group gives positions in the joined text.  The pieces must
# stay as they are during the search.
[*, re:ptr, pieces:ptr, count:int | start:int] -> [* | found:bool]
word regex_search_pieces
    let re ps cn st in
        cn 1 max __rx_table
        let tab in
            cn for j in
                j tab over 16 * ps + dup @ swap 8 + @ __rx_put tab!
                drop
            end
            re tab st __rx_run_chunks
        end
    end
end

# regex_search_from over text a quotation hands out in chunks: reader is
# called as [* | i:int] -> [*, addr:ptr | len:int] for i = 0, 1, ... and gives an
# address of 0 past the last chunk (an empty chunk is skipped).  It runs
# once for each chunk before the search; the chunks must stay where they
# are until the search is done.  Otherwise as regex_search_pieces.
[*, re:ptr, reader:ptr | start:int] -> [* | found:bool]
word regex_search_chunks
    let re q st in
        8 __rx_table
        let tab in
            0 let i in
                while tab 0 != do
                    i q qcall
                    over 0 == if 2drop break end
                    tab -rot __rx_put tab!
                    1 i+!
                end
            end
            re tab st __rx_run_chunks
        end
    end
end

# Searches the text for the first match.
[*, re:ptr, text:ptr | text_len:int] -> [* | found:bool]
word regex_search 0 regex_search_from end

# Whether the regex matches the whole text, as Python's fullmatch: `a|ab` and
# `.*?` match "ab" so.
[*, re:ptr, text:ptr | text_len:int] -> [* | found:bool]
word regex_fullmatch
    let re text:str in
        re 240 + 1 !
        re text regex_search
        re 240 + 0 !
        # (the first place where a match can begin is another than the start)
        dup and-if re 0 regex_group drop 0 != end if drop 0 end
    end
end

# Whether the pattern (compiled with no flags) matches somewhere in the
# text; a wrong pattern matches nothing.
[*, text:ptr, text_len:int, pattern:ptr | pattern_len:int] -> [* | bool]
word regex_matches?
    0 regex_compile
    dup 0 == if nip nip ret end
    let re in
        re -rot regex_search
        re regex_free
    end
end

# Appends group g of the last match.
[*, sb:ptr, re:ptr, text:ptr | g:int] -> [* | sb:ptr]
word __re_repl_group
    let sb re t g in
        sb
        re g regex_group over 0 >= if over - t rot + swap strbuf_append else 2drop end
    end
end

# Appends the replacement of the last match.
[*, sb:ptr, re:ptr, text:ptr, repl:ptr | repl_len:int] -> [* | sb:ptr]
word __re_expand
    0
    let sb re t r rn i in
        begin
            i rn >= if break end
            r i + u8@ 1 i+!
            dup '\\' == i rn < and if
                drop r i + u8@ 1 i+!
                dup __re_isdigit if
                    '0' - >r sb re t r> __re_repl_group drop
                else
                    dup 'g' == if
                        drop 0
                        i rn < if
                            r i + u8@ '<' == if
                                1 i+!
                                while i rn < and-if r i + u8@ __re_isdigit end do
                                    10 * r i + u8@ '0' - + 1 i+!
                                end
                                i rn < if 1 i+! end
                            end
                        end
                        >r sb re t r> __re_repl_group drop
                    else
                        dup 'n' == if drop 10 end
                        dup 't' == if drop 9 end
                        sb swap strbuf_append_char drop
                    end
                end
            else
                sb swap strbuf_append_char drop
            end
        again
        sb
    end
end

# The next match from start, as Python's engine finds it: when must is
# nonzero (the last match was empty and ended at start) an empty match at
# start does not count: another way to match there does, or the search goes
# on from the next byte.
[*, re:ptr, text:ptr, text_len:int, start:int | must:int] -> [*, ms:int, me:int | found:bool]
word __re_next_match
    let re t n st must in
        st n > if 0 0 0 ret end
        must if re 208 + st ! end
        re t n st regex_search_from
        re 208 + -1 !
        if re 0 regex_group 1 else 0 0 0 end
    end
end

# A new string (free it with str_free): the text with every match replaced
# by repl, where \1 ... \9 and \g<N> stand for a group, \n and \t for a
# newline and a tab, \\ for a backslash.  The matches are those of
# regex_find_all, as in Python's re.sub.
[*, re:ptr, text:ptr, text_len:int, repl:ptr | repl_len:int] -> [*, own addr:ptr | len:int]
word regex_replace
    let re t n r rn in
        n 16 + strbuf_new 0 0 let sb pos must in
            begin
                re t n pos must __re_next_match not if 2drop break end
                let ms me in
                    sb t pos + ms pos - strbuf_append drop
                    sb re t r rn __re_expand drop
                    me ms == must!
                    me pos!
                end
            again
            sb t pos + n pos - strbuf_append strbuf_detach
        end
    end
end

# ---------------------------------------------------------------------------
#  Escaping, splitting and finding all
# ---------------------------------------------------------------------------

# 1 for the bytes Python's re.escape escapes: ( ) [ ] { } ? * + - | ^ $
# \ . & ~ # and white space.
[* | byte:int] -> [* | bool]
word __re_special?
    dup "()[]{}?*+-|^$\\.&~# \t\n\r" rot index_of_byte 0 >=
    over 11 == or swap 12 == or
end

# The text with a backslash before each byte a pattern gives a meaning to
# (as Python's re.escape), so that it matches only itself; a new string
# (free it with str_free).
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word regex_escape
    let a n in
        n 2 * 1 + strbuf_new
        n for j in
            j a + u8@
            dup __re_special? if swap 92 strbuf_append_char swap end
            strbuf_append_char
        end
        strbuf_detach
    end
end

# The parts of the text between the matches, as Python's re.split for a
# regex without groups: a string list (str.sl; free it with strlist_free)
# of pieces of the text.  An empty match splits too, but not twice at one
# place.
[*, re:ptr, text:ptr | text_len:int] -> [* | own sl:List(str)]
word regex_split
    let re t n in
        strlist_new 0 0 0
        let sl last_ pos must in
            begin
                re t n pos must __re_next_match not if 2drop break end
                let ms me in
                    sl t last_ + ms last_ - strlist_push sl!
                    me ms == must!
                    me last_! me pos!
                end
            again
            sl t last_ + n last_ - strlist_push
        end
    end
end

# Every match of the whole regex, left to right, not overlapping, as
# Python's re.findall for a regex without groups: a string list of pieces
# of the text (free it with strlist_free).
[*, re:ptr, text:ptr | text_len:int] -> [* | own sl:List(str)]
word regex_find_all
    let re t n in
        strlist_new 0 0
        let sl pos must in
            begin
                re t n pos must __re_next_match not if 2drop break end
                let ms me in
                    sl t ms + me ms - strlist_push sl!
                    me ms == must!
                    me pos!
                end
            again
            sl
        end
    end
end
