# The escapes of string and character literals, wherever a literal is read:
# in code, a const, a macro's text, a quotation, code run at compile time, and
# by the libraries that read literals themselves.
import stdlib.sl
import str.sl
import strbuf.sl
import lang/gvars.sl
import regex_words.sl
import peg.sl
import format.sl

const ALL "\a\b\t\n\v\f\r\e\0\"\\\x7f\xFF\x00!"
const WIDE "\u{41}\u{e9}\u{20AC}\u{1F600}\u{000042}"

macro twice (s) `$s $s` emit ;

[* | s:str] -> [*]
word bytes
    let s:str in
        s.len for i in s.ptr i + u8@ puti space end
        s.len puti space s.ptr s.len + u8@ puti cr     # its length, and the NUL after it
    end
end

word at-compile-time `"<\x1b[1m\u{20ac}\x5c\">"` emit end
immediate compile-only

word length-of "literal" "a\x1b\u{e9}\0z" string-length ct-op-emit end
immediate compile-only

regex Colour "\x1b\\[(?P<code>[0-9]+)m\u{2192}\xe2?"

grammar Esc
    rule main -> str = "\x1b" "\a\u{e9}" < [\x41-\x5a\b]+ >
end

format Head
    field magic bytes 6 = "\x7fELF\u{e9}"
    field n u8
end

word main
    ALL bytes
    WIDE bytes
    "\x1b7\x41b" bytes
    twice "\x5cn \x22" bytes bytes
    at-compile-time bytes
    length-of puti cr
    '\a' puti space '\b' puti space '\f' puti space '\v' puti space '\x1b' puti space '\xFF' puti cr
    '\u{1F600}' puti space '\u{e9}' puti space 'é' puti space '\u{7b}' puti space '\'' puti cr
    '\x1b' match ['\u{1b}'] => "esc" ['\x41'..'\x5a'] => "capital" [_] => "?" end puts
    "a\tb" match ["a\x09b"] => "tab" [_] => "?" end puts
    "\\u{20ac}\\x41\\e" str_unescape puti space 2dup bytes str_free
    "\\u{110000}" str_unescape puti 2drop space "\\u41" str_unescape puti 2drop space "\\u{}" str_unescape puti 2drop cr
    "x\e[31m→y" Colour.search let m:Colour in m if m.code@ puts else "no colour" puts end end
    "\e\a\u{e9}AZ\x08" Esc.parse 2drop nip puti cr
    64 strbuf_new let sb in
        Head.new let h:Head in 7 h.n! sb h Head.write drop h Head.free end
        sb strbuf_str bytes sb strbuf_free
    end
    0
end
