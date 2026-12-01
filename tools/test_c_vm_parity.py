#!/usr/bin/env python3
"""Every compile-time word main.c's VM implements behaves as in the
Python compiler.  Each snippet runs once in the Python CT VM (a word run with
`compile-time`) and once in the C VM (`eval_program`, which runs `main` at
compile time); the printed output must match.

Snippets are grouped per word; a snippet is (prelude, body): the prelude
holds helper definitions (immediate words for the parser words), the body
prints its results with puti/puts/cr."""

from __future__ import annotations

import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import l2_main

PRINT_TOKEN = 'consume-print'
PARSER_PRELUDE = """
word consume-print ct-parser-consume token-lexeme puts cr end
immediate compile-only
"""

# Immediate words that print the expansion frames of the token after them.
FRAME_PRELUDE = """
word inspect_next
  0 ct-parser-peek token-expansion-chain
  dup list-length puti cr
  list-last dup expansion-frame-kind puts cr expansion-frame-name puts cr
end
immediate compile-only
word inspect_site
  0 ct-parser-peek token-expansion-chain list-last expansion-frame-call-site
  dup source-origin-end swap source-origin-start - puti cr
end
immediate compile-only
word inspect_definition
  0 ct-parser-peek token-expansion-chain list-last expansion-frame-definition-origin nil? puti cr
end
immediate compile-only
word frame_target 0 end
"""

SNIPPETS = {
    # stack and return stack
    "dup": ("", "3 dup + puti cr"),
    "drop": ("", "1 2 drop puti cr"),
    "swap": ("", "1 2 swap - puti cr"),
    "over": ("", "1 2 over + + puti cr"),
    "rot": ("", "1 2 3 rot puti cr puti cr puti cr"),
    "pick": ("", "10 20 30 2 pick puti cr drop drop drop"),
    "rpick": ("", "5 >r 6 >r 1 rpick puti cr rdrop rdrop"),
    ">r": ("", "7 >r r> puti cr"),
    "r>": ("", "8 >r 9 >r r> r> - puti cr"),
    "rdrop": ("", "1 >r 2 >r rdrop r> puti cr"),
    "rswap": ("", "1 >r 2 >r rswap r> puti cr r> puti cr"),
    # arithmetic and comparisons (edges included)
    "+": ("", "9223372036854775807 1 + puti cr 2 3 + puti cr"),
    "-": ("", "5 7 - puti cr"),
    "*": ("", "-6 7 * puti cr 4294967296 4294967296 * puti cr"),
    "/": ("", "-7 2 / puti cr 7 -2 / puti cr"),
    "%": ("", "-7 2 % puti cr 7 -2 % puti cr"),
    "==": ("", "3 3 == puti cr 3 4 == puti cr"),
    "!=": ("", "3 3 != puti cr 3 4 != puti cr"),
    ">": ("", "3 4 > puti cr 4 3 > puti cr"),
    "<": ("", "-1 0 < puti cr 0 -1 < puti cr"),
    ">=": ("", "3 3 >= puti cr 2 3 >= puti cr"),
    "<=": ("", "3 3 <= puti cr 4 3 <= puti cr"),
    "not": ("", "0 not puti cr 5 not puti cr"),
    # nil
    "nil": ("", "nil nil? puti cr"),
    "nil?": ("", "nil nil? puti cr 0 nil? puti cr"),
    # strings
    "string-equal?": ("", '"ab" "ab" string-equal? puti cr "ab" "ac" string-equal? puti cr'),
    "string-length": ("", '"größe" string-length puti cr "" string-length puti cr'),
    "string-append": ("", '"ab" "cd" string-append puts cr'),
    "try-string>int": ("", '"42" try-string>int puti cr puti cr "x" try-string>int puti cr drop'),
    "string-contains?": ("", '"hello" "ell" string-contains? puti cr "hello" "z" string-contains? puti cr'),
    "string-starts-with?": ("", '"hello" "he" string-starts-with? puti cr "hello" "lo" string-starts-with? puti cr'),
    "string-ends-with?": ("", '"hello" "lo" string-ends-with? puti cr "hello" "he" string-ends-with? puti cr'),
    "int>string": ("", '-15 int>string puts cr'),
    "identifier?": ("", '"a_b" identifier? puti cr "1a" identifier? puti cr "größe" identifier? puti cr'),
    # lists
    "list-new": ("", "list-new list-length puti cr"),
    "list-append": ("", "list-new 1 list-append 2 list-append list-length puti cr"),
    "list-pop": ("", "list-new 4 list-append list-pop puti cr puti cr list-length puti cr"),
    "list-pop-front": ("", "list-new 4 list-append 5 list-append list-pop-front puti cr puti cr list-length puti cr"),
    "list-peek-front": ("", "list-new 9 list-append list-peek-front puti cr"),
    "list-push-front": ("", "list-new 1 list-append 0 list-push-front 0 list-get puti cr"),
    "list-reverse": ("", "list-new 1 list-append 2 list-append list-reverse 0 list-get puti cr"),
    "list-clear": ("", "list-new 1 list-append list-clear list-length puti cr"),
    "list-length": ("", "list-new 1 list-append 1 list-append list-length puti cr"),
    "list-empty?": ("", "list-new list-empty? puti cr list-new 1 list-append list-empty? puti cr"),
    "list-get": ("", "list-new 1 list-append 2 list-append -1 list-get puti cr"),
    "list-set": ("", "list-new 1 list-append 0 7 list-set 0 list-get puti cr"),
    "list-extend": ("", "list-new 1 list-append list-new 2 list-append list-extend list-length puti cr"),
    "list-last": ("", "list-new 1 list-append 2 list-append list-last puti cr"),
    "list-clone": ("", "list-new 5 list-append list-clone list-length puti cr"),
    # maps
    "map-new": ("", "map-new map-length puti cr"),
    "map-set": ("", 'map-new "a" 1 map-set "a" 2 map-set map-length puti cr'),
    "map-get": ("", 'map-new "a" 10 map-set "a" map-get puti cr puti cr map-new "z" map-get puti cr nil? puti cr'),
    "map-has?": ("", 'map-new "k" 0 map-set "k" map-has? puti cr map-new "k" map-has? puti cr'),
    "map-length": ("", 'map-new "a" 1 map-set "b" 2 map-set map-length puti cr'),
    "map-empty?": ("", 'map-new map-empty? puti cr'),
    "map-clear": ("", 'map-new "a" 1 map-set map-clear map-length puti cr'),
    "map-keys": ("", 'map-new "b" 1 map-set "a" 2 map-set map-keys 0 list-get puts cr'),
    "map-values": ("", 'map-new "b" 1 map-set "a" 2 map-set map-values 1 list-get puti cr'),
    # tokens and the parser
    "token-lexeme": (PARSER_PRELUDE, f"{PRINT_TOKEN} word-x"),
    "token-with-lexeme": (PARSER_PRELUDE + """
word retoken ct-parser-consume "renamed" token-with-lexeme token-lexeme puts cr end
immediate compile-only
""", "retoken x"),
    "token-line": (PARSER_PRELUDE + """
word line-of ct-parser-consume token-line 0 > puti cr end
immediate compile-only
""", "line-of x"),
    "token-column": (PARSER_PRELUDE + """
word col-of ct-parser-consume token-column 0 > puti cr end
immediate compile-only
""", "col-of x"),
    "ct-parser-consume": (PARSER_PRELUDE, f"{PRINT_TOKEN} a {PRINT_TOKEN} b"),
    "ct-parser-peek": ("""
word peek0 0 ct-parser-peek token-lexeme puts cr end
immediate compile-only
""", "peek0 drop-me drop"),
    "ct-parser-eof?": ("""
word at-end ct-parser-eof? puti cr end
immediate compile-only
""", "at-end"),
    "ct-parser-inject": ("""
word inject-2 list-new ct-parser-current "2" token-with-lexeme list-append ct-parser-inject end
immediate compile-only
""", "inject-2 puti cr"),
    "ct-parser-current": ("""
word current ct-parser-current token-lexeme puts cr end
immediate compile-only
""", "current"),
    "ct-parser-error": ("""
word fail "boom" ct-parser-error end
immediate compile-only
""", "fail"),
    # output buffers: only their stack effects are visible here
    "ct-output-append-data": ("", '"x: dq 1" ct-output-append-data 1 puti cr'),
    "ct-output-clear-data": ("", 'ct-output-clear-data 1 puti cr'),
    "ct-output-set-data": ("", 'list-new "x: dq 1" list-append ct-output-set-data 1 puti cr'),
    "ct-output-append-text-preamble": ("", '"; nothing" ct-output-append-text-preamble 1 puti cr'),
    "ct-output-clear-text-preamble": ("", 'ct-output-clear-text-preamble 1 puti cr'),
    "ct-output-set-text-preamble": ("", 'list-new ct-output-set-text-preamble 1 puti cr'),
    "ct-output-append-bss": ("", '"y: resq 1" ct-output-append-bss 1 puti cr'),
    "ct-output-clear-bss": ("", 'ct-output-clear-bss 1 puti cr'),
    "ct-output-set-bss": ("", 'list-new "y: resq 1" list-append ct-output-set-bss 1 puti cr'),
    # token hook
    "ct-parser-set-token-hook": ("""
word hook token-lexeme "skipme" string-equal? end
compile-only
word install "hook" ct-parser-set-token-hook end
immediate compile-only
word remove ct-parser-clear-token-hook end
immediate compile-only
""", "install skipme 5 remove puti cr"),
    "ct-parser-clear-token-hook": ("""
word hook token-lexeme "skipme" string-equal? end
compile-only
word install "hook" ct-parser-set-token-hook end
immediate compile-only
word remove ct-parser-clear-token-hook end
immediate compile-only
""", "install remove 6 puti cr"),
    # quotations and Syntax values
    "emit": ("""
word put-7 `7` emit end
immediate compile-only
""", "put-7 puti cr"),
    "list>syntax": ("", "`a b` syntax>list list>syntax syntax-length puti cr"),
    "syntax>list": ("", "`a b c` syntax>list list-length puti cr"),
    "syntax-length": ("", "`a b` syntax-length puti cr"),
    # macro forms
    "macro: quotation with parameters": ("macro add3 (a b c) `$a $b + $c +` emit ;", "add3 1 2 39 puti cr"),
    "macro: general body": ('macro pick-one (x) $x token-lexeme "0" string-equal? if `100` emit else `$x 1 +` emit end ;',
                            "pick-one 0 puti cr pick-one 6 puti cr"),
    "macro: quotation argument": ("macro twice (code) `$code $code` emit ;", "twice `3 4 +` + puti cr"),
    "macro: unquote and pasting": ("macro getter (n) `word get-$( $n token-lexeme ) $( 6 7 * ) end` emit ;\ngetter x",
                                   "get-x puti cr"),
    "macro: called from a macro": ("macro one `1` emit ;\nmacro one-plus (x) one `$x +` emit ;",
                                   "one-plus 41 puti cr"),
    "macro: const": ("const ANSWER 42", "ANSWER puti cr"),
    "float literals are IEEE bits": ("import float.sl", "1.5 2.25 f+ float>int puti cr 0.1 0.2 f< puti cr"),
    "ct-definition-prefer-l2-by-name": ("""
word twice dup + end
""", '"twice" ct-definition-prefer-l2-by-name puti cr'),
    # more stack words
    "nip": ("", "1 2 nip puti cr"),
    "tuck": ("", "1 2 tuck puti cr puti cr puti cr"),
    "-rot": ("", "1 2 3 -rot puti cr puti cr puti cr"),
    "2dup": ("", "1 2 2dup + puti cr + puti cr"),
    "2drop": ("", "1 2 3 2drop puti cr"),
    "r@": ("", "5 >r r@ puti cr r> puti cr"),
    # strings, names and Syntax values
    "string-replace": ("", '"a-b-c" "-" "+" string-replace puts cr "aaa" "a" "bb" string-replace puts cr'),
    "string-join": ("", 'list-new "x" list-append "y" list-append ", " string-join puts cr'),
    "string-split": ("", '"a,b,,c" "," string-split repr puts cr "abc" "," string-split list-length puti cr'),
    "string-strip": ("", '"  hi there \\t\\n" string-strip repr puts cr'),
    "string-lower": ("", '"MiXeD Größe" string-lower puts cr'),
    "string-upper": ("", '"MiXeD Größe" string-upper puts cr'),
    "string-utf8-length": ("", '"größe" string-utf8-length puti cr "" string-utf8-length puti cr'),
    "static-assert": ("", '1 static-assert 5 static-assert "ok" puts cr'),
    "repr": ("", 'map-new "k" list-new 1 list-append nil list-append "q\\"\\n" list-append map-set'
                 ' 2 "two" map-set nil 5 map-set "é😀" 1 map-set repr puts cr `a b` repr puts cr'),
    "token?": ("", '"zz" token? puti cr 1 token? puti cr'),
    "ct-definition-exists?": ("word my-word 1 end",
                              '"my-word" ct-definition-exists? puti cr "no-such-word-xyz" ct-definition-exists? puti cr'),
    "ct-definition-list-names": ("", 'ct-definition-list-names dup list-length 100 > puti cr'
                                     ' "list-new" list-contains? puti cr'),
    "ct-definition-list-names-prefix": ("", '"string-sp" ct-definition-list-names-prefix repr puts cr'),
    # lists and maps
    "list-contains?": ("", 'list-new 1 list-append list-new 2 list-append list-append dup'
                           ' list-new 2 list-append list-contains? puti cr "a" list-contains? puti cr'),
    "list-find": ("", 'list-new 5 list-append 7 list-append dup 7 list-find puti cr puti cr'
                      ' 9 list-find puti cr puti cr'),
    "list-insert": ("", 'list-new 1 list-append 3 list-append 1 2 list-insert 3 4 list-insert'
                        ' -1 0 list-insert repr puts cr'),
    "list-remove": ("", 'list-new 1 list-append 2 list-append 3 list-append -1 list-remove puti cr'
                        ' 0 list-remove puti cr repr puts cr'),
    "list-slice": ("", 'list-new 1 list-append 2 list-append 3 list-append dup 1 -1 list-slice repr puts cr'
                       ' dup -10 2 list-slice repr puts cr 3 1 list-slice repr puts cr'),
    "list-deep-clone": ("", 'list-new list-new 1 list-append list-append dup list-deep-clone'
                            ' dup 0 list-get 9 list-append drop repr puts cr repr puts cr'),
    "map-clone": ("", 'map-new "a" 1 map-set dup map-clone "b" 2 map-set map-length puti cr map-length puti cr'),
    "map-delete": ("", 'map-new "a" 1 map-set "b" 2 map-set "c" 3 map-set "b" map-delete puti cr'
                       ' "zz" map-delete puti cr map-keys repr puts cr'),
    "map-merge": ("", 'map-new "a" 1 map-set "b" 2 map-set map-new "b" 9 map-set "c" 3 map-set map-merge repr puts cr'),
    # tokens, the token stream, and macro records
    "lexeme": ("", '"abc" lexeme puts cr `xy` syntax>list 0 list-get lexeme puts cr'),
    "token-slice": ("", '`größe` syntax>list 0 list-get 1 4 token-slice token-lexeme puts cr'),
    "ct-parser-tail": ("""
word tail-count ct-parser-tail list-length 0 > puti cr ct-parser-tail 0 list-get token-lexeme puts cr end
immediate compile-only
""", "tail-count 5 drop"),
    "ct-parser-slice": ("""
word grab ct-parser-get-pos dup 2 + ct-parser-slice dup list-length puti cr 1 list-get token-lexeme puts cr end
immediate compile-only
""", "grab 5 6 2drop"),
    "ct-parser-expected": ("""
word exp "5" ct-parser-expected puti cr token-lexeme puts cr
  list-new "x" list-append "y" list-append ct-parser-expected puti cr nil? puti cr end
immediate compile-only
""", "exp 5 drop"),
    "ct-parser-error-at": ("", '"boom" 1 1 ct-parser-error-at'),
    "ct-macro-get-by-name": ("macro pm (a b) `$a $b +` emit ;",
                             '"pm" ct-macro-get-by-name puti cr dup "parameters" map-get drop repr puts cr'
                             ' dup "body" map-get drop syntax-length puti cr "metadata" map-get drop repr puts cr'
                             ' "nope" ct-macro-get-by-name puti cr nil? puti cr'),
    "ct-macro-set-by-name": ("macro pm (a b) `$a $b +` emit ;",
                             '"pm" map-new "metadata" map-new "doc" "adds" map-set map-set ct-macro-set-by-name puti cr'
                             ' "pm" ct-macro-get-by-name drop "metadata" map-get drop "doc" map-get drop puts cr'
                             ' "pm" map-new "body" `\\` \\$a \\$b * \\` emit` map-set ct-macro-set-by-name puti cr'
                             ' "pm" ct-macro-get-by-name drop "body" map-get drop syntax-length puti cr'
                             ' "nope" map-new ct-macro-set-by-name puti cr'),
    "ct-macro-set-by-name: the new body expands": ("""
macro pm (a b) `$a $b +` emit ;
word fix "pm" map-new "body" `\\` \\$a \\$b * \\` emit` map-set ct-macro-set-by-name drop end
immediate compile-only
""", "fix pm 3 4 puti cr"),
    # match over the input (macro bodies)
    "match: literals, captures, default": ("""
macro simp
    match
        [$x:int, +, 0] => `$x` emit
        [0, +, $x:int] => `$x` emit
        [$x:int, \\*, 1] => `$x` emit
        [_] =>
    end
;""", "simp 5 + 0 puti cr simp 0 + 6 puti cr simp 7 * 1 puti cr simp 8 puti cr"),
    "match: constraints and wildcard": ("""
macro kind
    match
        [$x:int] => `1` emit
        [$x:float] => `2` emit
        [$x:string] => `3` emit
        [$x:ident] => `4` emit
        [*] => `5` emit
    end
;""", 'kind 12 puti cr kind 1.5 puti cr kind "s" puti cr kind foo puti cr kind ; puti cr'),
    "match: a repeated name must match the same value": ("""
macro same
    match
        [$a, $a] => `1` emit
        [$a, $b] => `0` emit
    end
;""", "same x x puti cr same x y puti cr"),
    "match: a quotation is one syntax value": ("""
macro twice-q
    match
        [$s:syntax] => `$s $s +` emit
    end
;""", "twice-q `20` puti cr"),
    "match: no clause fits": ("""
macro only-int
    match
        [$x:int] => `$x` emit
    end
;""", "only-int foo"),
    "match: repetition groups": ("""
macro sum-all
    match
        [$( $x:int )*, \\;] => `0 $( $x + )*` emit
    end
;""", "sum-all 1 2 3 4 ; puti cr sum-all ; puti cr"),
    "match: repetition with a separator": ("""
macro listsum
    match
        [$( $x:int ),+, end] => `0 $( $x + )*` emit
    end
;""", "listsum 5 , 6 , 7 end puti cr"),
    "match: repetition defining words": ("""
macro pairs
    match
        [ $( $k, =, $v:int ),+, end ] => `$( word $k $v end )*` emit
    end
;
pairs aa = 1 , bb = 2 end""", "aa bb + puti cr"),
    "match: repetition gives back for the rest": ("""
macro last-is-7
    match
        [$( $x:int )*, 7, \\;] => `1` emit
        [_] => `0` emit
    end
;""", "last-is-7 1 2 7 ; puti cr"),
    "match: a repeated name needs its group": ("""
macro bad-splice
    match
        [$( $x:int )*, \\;] => `$x` emit
    end
;""", "bad-splice 1 2 ;"),
    "match: + needs one": ("""
macro one-plus
    match
        [$( $x:int )+, \\;] => `1` emit
        [\\;] => `0` emit
    end
;""", "one-plus ; puti cr one-plus 4 ; puti cr"),
    # random numbers (the same stream as Python's random.Random), diagnostics, event objects
    "ct-rng-seed": ("", '12345 ct-rng-seed 100 ct-rng-int puti cr 12345 ct-rng-seed 100 ct-rng-int puti cr'),
    "ct-rng-int": ("", '7 ct-rng-seed 10 ct-rng-int puti cr 1000000 ct-rng-int puti cr'
                       ' 1000000000000 ct-rng-int puti cr 1 ct-rng-int puti cr'),
    "ct-rng-int: a large seed": ("", '-5 ct-rng-seed 1000 ct-rng-int puti cr'
                                     ' 18446744073 ct-rng-seed 9223372036854775807 ct-rng-int puti cr'),
    "ct-rng-range": ("", '99 ct-rng-seed 5 9 ct-rng-range puti cr -10 -3 ct-rng-range puti cr 4 4 ct-rng-range puti cr'),
    "ct-rng-range: lo above hi": ("", '9 5 ct-rng-range puti cr'),
    "ct-diagnostic-warning": ("", '"careful" ct-diagnostic-warning 1 puti cr'),
    "ct-diagnostic-note": ("", '"fyi" ct-diagnostic-note 2 puti cr'),
    "ct-diagnostic-error": ("", '"stop" ct-diagnostic-error 3 puti cr'),
    "ct-diagnostic-error-at": ("", '"stop" 1 1 ct-diagnostic-error-at'),
    "event-new": ("", '"my.event" event-new repr puts cr'),
    "event-name": ("", '"my.event" event-new event-name puts cr'),
    "event-payload": ("", '"e" event-new "k" 5 event-payload-set event-payload repr puts cr'),
    "event-payload-get": ("", '"e" event-new "k" 5 event-payload-set dup "k" event-payload-get puti cr puti cr'
                              ' "z" event-payload-get puti cr nil? puti cr'),
    "event-payload-set": ("", '"e" event-new "a" 1 event-payload-set "b" "x" event-payload-set repr puts cr'),
    "event-timestamp": ("", '"e" event-new event-timestamp puti cr nil? puti cr'
                            ' map-new "event" "x" map-set "payload" map-new map-set "timestamp_ns" 42 map-set'
                            ' event-timestamp puti cr puti cr'),
    # tokenizer configuration, token origins
    "ct-tokenizer-get-config": ("", 'ct-tokenizer-get-config repr puts cr'),
    "ct-tokenizer-set-config": ("", 'ct-tokenizer-get-config map-new "separators" list-new "+" list-append "->" list-append'
                                    ' map-set ct-tokenizer-set-config ct-tokenizer-get-config repr puts cr'
                                    ' "a->b+c" "<t>" ct-tokenizer-run dup list-length puti cr 1 list-get token-lexeme puts cr'
                                    ' ct-tokenizer-set-config'),
    "ct-tokenizer-run": ("", '"ab cd\\n  éf" "<x>" ct-tokenizer-run dup list-length puti cr 2 list-get token-lexeme puts cr'),
    "token-origin": ("", '"ab cd\\n  éf" "<x>" ct-tokenizer-run 2 list-get token-origin dup source-origin-path puts cr'
                         ' dup source-origin-start puti cr dup source-origin-end puti cr'
                         ' dup source-origin-start-line puti cr dup source-origin-start-column puti cr'
                         ' dup source-origin-end-line puti cr source-origin-end-column puti cr'),
    "source-origin-path": ("", '"x y" "<p>" ct-tokenizer-run 1 list-get token-origin source-origin-path puts cr'),
    "source-origin-start": ("", '"x yz" "<p>" ct-tokenizer-run 1 list-get token-origin source-origin-start puti cr'),
    "source-origin-end": ("", '"x yz" "<p>" ct-tokenizer-run 1 list-get token-origin source-origin-end puti cr'),
    "source-origin-start-line": ("", '"x\\ny" "<p>" ct-tokenizer-run 1 list-get token-origin source-origin-start-line puti cr'),
    "source-origin-start-column": ("", '"x\\n  y" "<p>" ct-tokenizer-run 1 list-get token-origin source-origin-start-column puti cr'),
    "source-origin-end-line": ("", '"x\\ny" "<p>" ct-tokenizer-run 1 list-get token-origin source-origin-end-line puti cr'),
    "source-origin-end-column": ("", '"x\\n  yz" "<p>" ct-tokenizer-run 1 list-get token-origin source-origin-end-column puti cr'),
    # expansion frames: what made a token (macro, rewrite, token hook)
    "token-from-origin": ("", '"x yz" "<p>" ct-tokenizer-run 1 list-get token-origin "abc" swap token-from-origin'
                              ' dup token-lexeme puts cr dup token-column puti cr dup token-expansion-chain'
                              ' list-length puti cr token-origin source-origin-end puti cr'),
    "token-from-origin: empty lexeme": ("", '"x" "<p>" ct-tokenizer-run 0 list-get token-origin "" swap token-from-origin'),
    "token-expansion-chain": (FRAME_PRELUDE + """
macro probe_macro `inspect_next frame_target` emit ;
""", "probe_macro drop"),
    "token-expansion-chain: plain token": ("", '"x" "<p>" ct-tokenizer-run 0 list-get token-expansion-chain'
                                               ' list-length puti cr'),
    "expansion-frame-kind": (FRAME_PRELUDE + """
word frame_setup
  "frame_rule" list-new "frame_trigger" list-append
  list-new "inspect_next" list-append "frame_target" list-append
  ct-rewrite-add-grammar-named drop
end
compile-time frame_setup
""", "frame_trigger drop"),
    "expansion-frame-name": (FRAME_PRELUDE + """
word hook_probe
  dup token-lexeme "hook_trigger" string-equal? if
    list-new over "inspect_next" token-with-lexeme list-append over "frame_target" token-with-lexeme list-append
    ct-parser-inject drop 1
  else drop 0 end
end
compile-only
word install_hook "hook_probe" ct-parser-set-token-hook end
compile-time install_hook
""", "hook_trigger drop ct-parser-clear-token-hook"),
    "expansion-frame-call-site": (FRAME_PRELUDE + """
macro site_macro `inspect_site frame_target` emit ;
""", "site_macro drop"),
    "expansion-frame-definition-origin": (FRAME_PRELUDE + """
macro def_macro `inspect_definition frame_target` emit ;
""", "def_macro drop"),
    "expansion-frame-kind: not a frame": ("", "1 expansion-frame-kind"),
    "ct-macro-context": ("""
word ctx_name ct-macro-context "macro" map-get drop end compile-only
macro inner
  ct-macro-context dup "macro" map-get drop puts cr
  dup "expansion-trace" map-get drop list-length puti cr
  dup "call-site" map-get drop nil? puti cr
  "definition-origin" map-get drop nil? puti cr
;
macro outer ctx_name puts cr inner ;
""", "outer"),
    "ct-macro-context: outside a macro": ("", "ct-macro-context drop"),
    "ct-parser-collect-until": ("""
word grab "stop" ct-parser-collect-until puti cr list-length puti cr end
immediate compile-only
""", "grab a b c stop 7 puti cr"),
    # language packs and their token hooks (handles are compared by use, not printed)
    "ct-lang-create": ("", '"p1" ct-lang-create puti cr "p1" ct-lang-create puti cr'),
    "ct-lang-exists?": ("", '"p2" ct-lang-exists? puti cr "p2" ct-lang-create drop "p2" ct-lang-exists? puti cr'),
    "ct-lang-activate": ("", '"p3" ct-lang-create drop "p3" ct-lang-activate puti cr "p3" ct-lang-activate puti cr'),
    "ct-lang-deactivate": ("", '"p4" ct-lang-create drop "p4" ct-lang-deactivate puti cr'
                               ' "p4" ct-lang-activate drop "p4" ct-lang-deactivate puti cr'),
    "ct-lang-status": ("", '"p5" ct-lang-create drop "p5" ct-lang-status puti cr dup "name" map-get drop puts cr'
                           ' dup "active" map-get drop puti cr "token_hooks" map-get drop list-length puti cr'
                           ' "nope" ct-lang-status puti cr nil? puti cr'),
    "ct-lang-add-token-hook": ("""
word shout dup token-lexeme "yell" string-equal? if drop `99` syntax>list ct-parser-inject 1 else drop 0 end end
compile-only
word hook-on "p6" ct-lang-create drop "p6" "shout" ct-lang-add-token-hook drop "p6" ct-lang-activate drop end
immediate compile-only
""", "hook-on yell puti cr"),
    "ct-lang-remove-token-hook": ("""
word shout2 dup token-lexeme "yell" string-equal? if drop `7` syntax>list ct-parser-inject 1 else drop 0 end end
compile-only
word hooks-off "p7" ct-lang-create drop "p7" ct-lang-activate drop
  "p7" "shout2" ct-lang-add-token-hook dup ct-lang-remove-token-hook puti cr ct-lang-remove-token-hook puti cr end
immediate compile-only
""", "hooks-off 5 puti cr"),
    "ct-lang-register-macro": ("""
macro m8 `8` emit ;
word own "p8" ct-lang-create drop "p8" "m8" ct-lang-register-macro puti cr "p8" "nope" ct-lang-register-macro puti cr end
immediate compile-only
""", "own"),
    "ct-lang-register-word": ("""
word w9 9 end
word own9 "p9" ct-lang-create drop "p9" ct-lang-activate drop "p9" "w9" ct-lang-register-word puti cr end
immediate compile-only
""", "own9 w9 puti cr"),
    "ct-definition-set-effect": ("word two 1 2 end", '"two" 0 2 ct-definition-set-effect puti cr "nope" 1 1 ct-definition-set-effect puti cr'),
    "ct-definition-effect": ("word three 1 2 3 end", '"three" 0 3 ct-definition-set-effect drop "three" ct-definition-effect'
                             ' puti cr puti cr puti cr "nope" ct-definition-effect puti cr nil? puti cr nil? puti cr'),
    # the rewrite engine (handles are compared by use, not printed)
    "ct-rewrite-add-reader": ("""
word setup list-new "sq" list-append list-new "dup" list-append "*" list-append ct-rewrite-add-reader drop end
immediate compile-only
""", "setup 7 sq puti cr"),
    "ct-rewrite-add-reader-named": ("""
word setup "dbl" list-new "dbl" list-append list-new "2" list-append "*" list-append ct-rewrite-add-reader-named drop end
immediate compile-only
""", "setup 21 dbl puti cr"),
    "ct-rewrite-add-grammar": ("""
word setup list-new "$a" list-append "plus" list-append "$b" list-append
  list-new "$a" list-append "$b" list-append "+" list-append ct-rewrite-add-grammar drop end
immediate compile-only
""", "setup 2 plus 3 puti cr"),
    "ct-rewrite-add-grammar-named": ("""
word setup "swapper" list-new "$*xs" list-append "rev!" list-append list-new "$*xs" list-append "swap" list-append
  ct-rewrite-add-grammar-named drop end
immediate compile-only
""", "setup 1 2 rev! - puti cr"),
    "ct-rewrite-run-on-list": ("", '"grammar" list-new "$x:int" list-append "inc" list-append'
                                   ' list-new "$x" list-append "1" list-append "+" list-append ct-rewrite-add-grammar drop'
                                   ' "grammar" list-new "5" list-append "inc" list-append "a" list-append ct-rewrite-run-on-list'
                                   ' list-length puti cr repr puts cr'),
    "ct-rewrite-dry-run": ("", '"reader" list-new "x" list-append list-new "y" list-append ct-rewrite-add-reader-named drop'
                               ' "reader" list-new "x" list-append "x" list-append 1 ct-rewrite-dry-run'
                               ' 0 list-get dup "rule" map-get drop puts cr "after" map-get drop repr puts cr repr puts cr'),
    "ct-rewrite-remove": ("", 'list-new "q" list-append list-new "r" list-append ct-rewrite-add-reader'
                              ' dup ct-rewrite-remove puti cr ct-rewrite-remove puti cr'),
    "ct-rewrite-clear-reader": ("", 'list-new "q" list-append list-new "r" list-append ct-rewrite-add-reader drop'
                                    ' ct-rewrite-clear-reader puti cr ct-rewrite-clear-reader puti cr'),
    "ct-rewrite-clear-grammar": ("", 'list-new "q" list-append list-new "r" list-append ct-rewrite-add-grammar drop'
                                     ' ct-rewrite-clear-grammar puti cr'),
    "ct-rewrite-list-reader": ("", '"n1" list-new "q" list-append list-new "r" list-append ct-rewrite-add-reader-named drop'
                                   ' ct-rewrite-list-reader dup list-length puti cr 0 list-get "name" map-get drop puts cr'),
    "ct-rewrite-list-grammar": ("", 'ct-rewrite-list-grammar list-length puti cr'),
    "ct-rewrite-set-loop-detection": ("", '0 ct-rewrite-set-loop-detection ct-rewrite-loop-detection? puti cr'
                                          ' 1 ct-rewrite-set-loop-detection ct-rewrite-loop-detection? puti cr'),
    "ct-rewrite-loop-detection?": ("", 'ct-rewrite-loop-detection? puti cr'),
    "ct-rewrite-get-loop-reports": ("", 'ct-rewrite-get-loop-reports list-length puti cr'),
    "ct-rewrite-clear-loop-reports": ("", 'ct-rewrite-clear-loop-reports puti cr'),
    "ct-rewrite-set-max-steps": ("", '77 ct-rewrite-set-max-steps ct-rewrite-get-max-steps puti cr'),
    "ct-rewrite-get-max-steps": ("", 'ct-rewrite-get-max-steps puti cr'),
    "ct-rewrite-set-pipeline-active": ("", '"grammar" "extra" 1 ct-rewrite-set-pipeline-active'
                                           ' "grammar" ct-rewrite-list-active-pipelines repr puts cr'
                                           ' "grammar" "extra" 0 ct-rewrite-set-pipeline-active'
                                           ' "grammar" ct-rewrite-list-active-pipelines repr puts cr'),
    "ct-rewrite-list-active-pipelines": ("", '"reader" ct-rewrite-list-active-pipelines repr puts cr'),
    "ct-rewrite-scope-push": ("", 'ct-rewrite-scope-push puti cr "reader" "p" 1 ct-rewrite-set-pipeline-active'
                                  ' ct-rewrite-scope-pop puti cr "reader" ct-rewrite-list-active-pipelines repr puts cr'),
    "ct-rewrite-scope-pop": ("", 'ct-rewrite-scope-pop puti cr'),
    "ct-rewrite-rule-set-priority": ("", 'list-new "q" list-append list-new "r" list-append ct-rewrite-add-reader'
                                         ' dup 5 ct-rewrite-rule-set-priority puti cr ct-rewrite-rule-get-priority puti cr puti cr'),
    "ct-rewrite-rule-get-priority": ("", '"reader" "nope" ct-rewrite-rule-get-priority puti cr nil? puti cr'),
    "ct-rewrite-rule-set-enabled": ("", 'list-new "q" list-append list-new "r" list-append ct-rewrite-add-reader'
                                        ' dup 0 ct-rewrite-rule-set-enabled puti cr ct-rewrite-rule-get-enabled puti cr puti cr'),
    "ct-rewrite-rule-get-enabled": ("", '"r1" list-new "q" list-append list-new "r" list-append ct-rewrite-add-reader-named drop'
                                        ' "reader" "r1" ct-rewrite-rule-get-enabled puti cr puti cr'),
    "ct-rewrite-rule-set-pipeline": ("", 'list-new "q" list-append list-new "r" list-append ct-rewrite-add-reader'
                                         ' dup "side" ct-rewrite-rule-set-pipeline puti cr ct-rewrite-rule-get-pipeline puti cr puts cr'),
    "ct-rewrite-rule-get-pipeline": ("", '"r2" list-new "q" list-append list-new "r" list-append ct-rewrite-add-reader-named drop'
                                         ' "reader" "r2" ct-rewrite-rule-get-pipeline puti cr puts cr'),
    "ct-rewrite-rule-set-guard": ("""
word never drop 0 end
compile-only
word setup list-new "sq" list-append list-new "dup" list-append "*" list-append ct-rewrite-add-reader
  "never" ct-rewrite-rule-set-guard drop
  list-new "sq" list-append list-new "1" list-append "+" list-append ct-rewrite-add-reader drop end
immediate compile-only
""", "setup 7 sq puti cr"),
    "ct-rewrite-rule-get-guard": ("", 'list-new "q" list-append list-new "r" list-append ct-rewrite-add-reader'
                                      ' dup "g" ct-rewrite-rule-set-guard drop ct-rewrite-rule-get-guard puti cr puts cr'),
    "rewrites: a loop is detected": ("""
word setup list-new "a" list-append list-new "b" list-append ct-rewrite-add-grammar drop
  list-new "b" list-append list-new "a" list-append ct-rewrite-add-grammar drop end
immediate compile-only
""", "setup a"),
    "rewrites: the step budget": ("""
word setup 3 ct-rewrite-set-max-steps 0 ct-rewrite-set-loop-detection
  list-new "grow" list-append list-new "grow" list-append "x" list-append ct-rewrite-add-reader drop end
immediate compile-only
""", "setup grow"),
    "ct-lang-add-grammar-rewrite-named": ("""
word setup "pk" ct-lang-create drop "pk" "twice" list-new "$v" list-append "twice" list-append
  list-new "$v" list-append "2" list-append "*" list-append ct-lang-add-grammar-rewrite-named drop end
immediate compile-only
word on "pk" ct-lang-activate drop end
immediate compile-only
""", "setup on 4 twice puti cr"),
    "ct-lang-add-reader-rewrite-named": ("""
word setup "pk2" ct-lang-create drop "pk2" "seven" list-new "seven" list-append list-new "7" list-append
  ct-lang-add-reader-rewrite-named drop "pk2" ct-lang-status drop "reader_rewrites" map-get drop list-length puti cr end
immediate compile-only
""", "setup"),
    "ct-lang-active?": ("", '"pa" ct-lang-create drop "pa" ct-lang-active? puti cr "pa" ct-lang-activate drop "pa" ct-lang-active? puti cr'),
    "ct-parser-session-begin": ("""
word peek-then-undo ct-parser-session-begin ct-parser-consume token-lexeme puts cr ct-parser-session-rollback puti cr end
immediate compile-only
""", "peek-then-undo 9 puti cr"),
    "ct-parser-session-commit": ("""
word take ct-parser-session-begin ct-parser-consume drop ct-parser-session-commit puti cr end
immediate compile-only
""", "take 1 5 puti cr"),
    "ct-parser-session-rollback": ("""
word nested ct-parser-session-begin ct-parser-session-begin swap ct-parser-session-rollback puti cr
  ct-parser-session-rollback puti cr end
immediate compile-only
""", "nested"),
    "ct-parser-checkpoint": ("""
word back ct-parser-checkpoint ct-parser-consume drop ct-parser-restore puti cr end
immediate compile-only
""", "back 3 puti cr"),
    "ct-parser-restore": ("", 'map-new ct-parser-restore'),
    # more language-pack words
    "ct-lang-list": ("", '"zb" ct-lang-create drop "za" ct-lang-create drop ct-lang-list repr puts cr'),
    "ct-lang-list-active": ("", '"zc" ct-lang-create drop "zd" ct-lang-create drop "zd" ct-lang-activate drop'
                                ' ct-lang-list-active repr puts cr'),
    "ct-lang-set-meta": ("", '"m1" ct-lang-create drop "m1" map-new "v" 3 map-set ct-lang-set-meta puti cr'
                             ' "m1" ct-lang-get-meta puti cr repr puts cr'),
    "ct-lang-get-meta": ("", '"nope" ct-lang-get-meta puti cr nil? puti cr'),
    "ct-lang-set-token-hook-priority": ("""
word h-a drop 0 end
compile-only
word setup "hp" ct-lang-create drop "hp" "h-a" ct-lang-add-token-hook dup 7 ct-lang-set-token-hook-priority puti cr
  drop "hp" ct-lang-status drop "token_hooks" map-get drop 0 list-get "priority" map-get drop puti cr end
immediate compile-only
""", "setup"),
    "ct-lang-set-token-hook-enabled": ("""
word h-b drop 0 end
compile-only
word setup "he" ct-lang-create drop "he" "h-b" ct-lang-add-token-hook 0 ct-lang-set-token-hook-enabled puti cr
  "he" ct-lang-status drop "token_hooks" map-get drop 0 list-get "enabled?" map-get drop puti cr end
immediate compile-only
""", "setup"),
    "ct-lang-set-resource-priority": ("""
word rw 1 end
word setup "rp" ct-lang-create drop "rp" "rw" ct-lang-register-word drop "rp" "rw" 4 ct-lang-set-resource-priority
  puti cr "rp" "rw" ct-lang-get-resource-priority puti cr puti cr end
immediate compile-only
""", "setup"),
    "ct-lang-get-resource-priority": ("", '"rq" ct-lang-create drop "rq" "none" ct-lang-get-resource-priority puti cr nil? puti cr'),
    "ct-lang-unregister-resource": ("""
word gone 1 end
word setup "ur" ct-lang-create drop "ur" ct-lang-activate drop "ur" "gone" ct-lang-register-word drop
  "ur" "gone" ct-lang-unregister-resource puti cr "gone" ct-definition-exists? puti cr end
immediate compile-only
""", "setup"),
    "ct-lang-remove": ("", '"rm" ct-lang-create drop "rm" ct-lang-remove puti cr "rm" ct-lang-remove puti cr'
                           ' "rm" ct-lang-exists? puti cr'),
    # syntax values
    "syntax-get": ("", '`a b c` 1 syntax-get token-lexeme puts cr `a b c` -1 syntax-get token-lexeme puts cr'),
    "syntax-slice": ("", '`a b c d` 1 3 syntax-slice repr puts cr `a b c d` -2 10 syntax-slice syntax-length puti cr'),
    # source cursors
    "source-cursor-new": ("", '"ab\\nc" "<s>" source-cursor-new source-cursor-pos puti cr'),
    "source-cursor-read": ("", '"héllo" "<s>" source-cursor-new source-cursor-read puti cr source-cursor-read puti cr'
                               ' source-cursor-pos puti cr'),
    "source-cursor-peek": ("", '"xy" "<s>" source-cursor-new dup source-cursor-peek puti cr source-cursor-pos puti cr'),
    "source-cursor-eof?": ("", '"x" "<s>" source-cursor-new dup source-cursor-eof? puti cr source-cursor-read drop'
                               ' source-cursor-eof? puti cr'),
    "source-cursor-pos": ("", '"xyz" "<s>" source-cursor-new 2 source-cursor-set-pos source-cursor-pos puti cr'),
    "source-cursor-set-pos": ("", '"xyz" "<s>" source-cursor-new 9 source-cursor-set-pos'),
    "source-cursor-slice": ("", '"héllo world" "<s>" source-cursor-new 1 5 source-cursor-slice puts cr'),
    "source-cursor-span": ("", '"ab\\ncd" "<s>" source-cursor-new 3 5 source-cursor-span dup source-origin-start-line'
                               ' puti cr dup source-origin-start-column puti cr source-origin-end puti cr'),
    # diagnostic objects
    "diagnostic-new": ("", '"warning" "my-code" nil "my-phase" "careful" "x" "<p>" ct-tokenizer-run 0 list-get token-origin'
                           ' list-new diagnostic-new diagnostic-message puts cr'),
    "diagnostic-severity": ("", '"note" "c" nil nil "m" "x" "<p>" ct-tokenizer-run 0 list-get token-origin list-new'
                                ' diagnostic-new diagnostic-severity puts cr'),
    "diagnostic-code": ("", '"note" "c1" nil nil "m" "x" "<p>" ct-tokenizer-run 0 list-get token-origin list-new'
                            ' diagnostic-new diagnostic-code puts cr'),
    "diagnostic-category": ("", '"error" "c" "my_cat" nil "m" "x" "<p>" ct-tokenizer-run 0 list-get token-origin list-new'
                                ' diagnostic-new diagnostic-category puts cr'),
    "diagnostic-phase": ("", '"note" "c" nil "ph" "m" "x" "<p>" ct-tokenizer-run 0 list-get token-origin list-new'
                             ' diagnostic-new diagnostic-phase puts cr'),
    "diagnostic-message": ("", '"note" "c" nil nil "hello" "x" "<p>" ct-tokenizer-run 0 list-get token-origin list-new'
                               ' diagnostic-new diagnostic-message puts cr'),
    "diagnostic-primary": ("", '"note" "c" nil nil "m" "x yz" "<p>" ct-tokenizer-run 1 list-get token-origin list-new'
                               ' diagnostic-new diagnostic-primary source-origin-start puti cr'),
    "diagnostic-related": ("", '"note" "c" nil nil "m" "x" "<p>" ct-tokenizer-run 0 list-get token-origin'
                               ' list-new map-new "kind" "see" map-set "origin" "q" "<r>" ct-tokenizer-run 0 list-get'
                               ' token-origin map-set list-append diagnostic-new diagnostic-related dup list-length puti cr'
                               ' 0 list-get "kind" map-get drop puts cr'),
    "diagnostic-new: an error needs a category": ("", '"error" "c" nil nil "m" "x" "<p>" ct-tokenizer-run 0 list-get'
                                                      ' token-origin list-new diagnostic-new'),
    # error recovery (outside a dispatch: the limit, the restore points)
    "ct-recovery-get-retry-limit": ("", "ct-recovery-get-retry-limit puti cr"),
    "ct-recovery-set-retry-limit": ("", "3 ct-recovery-set-retry-limit puti cr ct-recovery-get-retry-limit puti cr "
                                        "8 ct-recovery-set-retry-limit drop"),
    "ct-recovery-set-retry-limit: not positive": ("", "0 ct-recovery-set-retry-limit"),
    "ct-recovery-list-restore-points": ("", "ct-recovery-list-restore-points list-length 0 > puti cr"),
    "ct-recovery-get-restore-point": ("", 'ct-recovery-list-restore-points 0 list-get "id" map-get drop '
                                          'ct-recovery-get-restore-point "stage" map-get drop puts cr'),
    "ct-recovery-get-restore-point: unknown": ("", "-5 ct-recovery-get-restore-point"),
    "ct-recovery-jump": ("", "1 ct-recovery-jump"),
    "ct-recovery-resume": ("", "ct-recovery-resume"),
    "ct-diagnostic-raise": ("", '"error" "c" "cat" nil "boom" "x" "<p>" ct-tokenizer-run 0 list-get token-origin list-new'
                                ' diagnostic-new ct-diagnostic-raise'),
    "ct-diagnostic-list": ("", 'ct-diagnostic-list list-length "w1" ct-diagnostic-warning ct-diagnostic-list list-length'
                               ' swap - puti cr ct-diagnostic-list -1 list-get dup "severity" map-get drop puts cr'
                               ' "message" map-get drop puts cr'),
    # user events
    "ct-event-subscribe": ("""
word on-ping "payload" map-get drop "n" map-get drop puti cr end
compile-only
""", '"user.ping" "on-ping" nil ct-event-subscribe drop "user.ping" map-new "n" 5 map-set ct-event-emit puti cr'),
    "ct-event-unsubscribe": ("""
word on-pong drop 99 puti cr end
compile-only
""", '"user.pong" "on-pong" nil ct-event-subscribe dup ct-event-unsubscribe puti cr ct-event-unsubscribe puti cr'
     ' "user.pong" nil ct-event-emit puti cr'),
    "ct-event-emit": ("""
word on-any "event" map-get drop puts cr end
compile-only
""", '"app.*" "on-any" nil ct-event-subscribe drop "app.start" nil ct-event-emit drop "other" nil ct-event-emit puti cr'),
    "ct-event-emit-object": ("""
word on-obj dup "timestamp_ns" map-get drop 123 != puti cr "payload" map-get drop "k" map-get drop puti cr end
compile-only
""", '"obj.e" "on-obj" nil ct-event-subscribe drop "obj.e" event-new "k" 8 event-payload-set'
     ' "timestamp_ns" 123 map-set ct-event-emit-object puti cr'),
    "ct-event-enabled?": ("", 'ct-event-enabled? puti cr'),
    "ct-event-set-enabled": ("", '0 ct-event-set-enabled puti cr ct-event-enabled? puti cr 1 ct-event-set-enabled puti cr'),
    "ct-event-stream-enabled?": ("", 'ct-event-stream-enabled? puti cr'),
    "ct-event-stream-set-enabled": ("", '0 ct-event-stream-set-enabled puti cr'),
    # definitions: records, bodies and changes (handles compared by use)
    "ct-definition-get-by-name": ("word dw 1 2 + end", '"dw" ct-definition-get-by-name puti cr dup "name" map-get drop puts cr'
                                  ' dup "kind" map-get drop puts cr dup "priority" map-get drop puti cr'
                                  ' "compile-only?" map-get drop puti cr "nope" ct-definition-get-by-name puti cr nil? puti cr'),
    "ct-definition-get": ("word dg 1 end", '"dg" ct-definition-get-by-name drop "handle" map-get drop'
                          ' ct-definition-get puti cr "name" map-get drop puts cr'),
    "ct-definition-candidates": ("word dc 1 end", '"dc" ct-definition-candidates dup list-length puti cr 0 list-get "name" map-get'
                                 ' drop puts cr "zzz" ct-definition-candidates list-length puti cr'),
    "ct-definition-body-by-name": ("word db 5 dup + end", '"db" ct-definition-body-by-name puti cr dup list-length puti cr'
                                   ' 0 list-get dup "op" map-get drop puts cr "data" map-get drop puti cr'),
    "ct-definition-body": ("word db2 7 end", '"db2" ct-definition-get-by-name drop "handle" map-get drop'
                           ' ct-definition-body puti cr 0 list-get "data" map-get drop puti cr'),
    "ct-definition-asm-by-name": (":asm da { nop } ;", '"da" ct-definition-asm-by-name puti cr string-strip puts cr'
                                  ' "dup" ct-definition-asm-by-name puti cr drop'),
    "ct-definition-asm": (":asm da2 { nop } ;", '"da2" ct-definition-get-by-name drop "handle" map-get drop'
                          ' ct-definition-asm puti cr string-strip puts cr'),
    "ct-definition-source-by-name": ("word ds 1 2 + end", '"ds" ct-definition-source-by-name puti cr puts cr'),
    "ct-definition-source": ("word ds2 3 end", '"ds2" ct-definition-get-by-name drop "handle" map-get drop'
                             ' ct-definition-source puti cr puts cr'),
    "ct-definition-set-priority-by-name": ("word dp 1 end", '"dp" 9 ct-definition-set-priority-by-name puti cr'
                                           ' "dp" ct-definition-get-by-name drop "priority" map-get drop puti cr'),
    "ct-definition-set-priority": ("word dp2 1 end", '"dp2" ct-definition-get-by-name drop "handle" map-get drop 4'
                                   ' ct-definition-set-priority puti cr "nope" 1 ct-definition-set-priority-by-name puti cr'),
    "ct-definition-set-flags-by-name": ("word df 1 end", '"df" map-new "inline" 1 map-set ct-definition-set-flags-by-name puti cr'
                                        ' "df" ct-definition-get-by-name drop "inline?" map-get drop puti cr'),
    "ct-definition-set-flags": ("word df2 1 end", '"df2" ct-definition-get-by-name drop "handle" map-get drop'
                                ' map-new "bogus" 1 map-set ct-definition-set-flags'),
    "ct-definition-set-asm-by-name": (":asm sa { nop } ;", '"sa" "mov rax, rax" ct-definition-set-asm-by-name puti cr'
                                      ' "sa" ct-definition-asm-by-name drop puts cr'),
    "ct-definition-set-asm": ("word notasm 1 end", '"notasm" ct-definition-get-by-name drop "handle" map-get drop'
                              ' "nop" ct-definition-set-asm'),
    "ct-definition-set-body-by-name": ("""
word target 1 end
word fix "target" `40 2 +` ct-definition-set-body-by-name drop end
immediate compile-only
""", "fix target puti cr"),
    "ct-definition-set-body": ("""
word target2 1 end
word fix2 "target2" ct-definition-get-by-name drop "handle" map-get drop `3 4 *` ct-definition-set-body puti cr end
immediate compile-only
""", "fix2 target2 puti cr"),
    "ct-definition-rename-by-name": ("""
word old-name 5 end
word ren "old-name" "new-name" ct-definition-rename-by-name drop end
immediate compile-only
""", '"old-name" ct-definition-exists? puti cr ren new-name puti cr'),
    "ct-definition-rename": ("word r1 1 end", '"r1" ct-definition-get-by-name drop "handle" map-get drop "r2"'
                             ' ct-definition-rename puti cr "r2" ct-definition-exists? puti cr'),
    "ct-definition-clone-by-name": ("""
word orig 6 end
word cl "orig" "copy" ct-definition-clone-by-name puti cr drop end
immediate compile-only
""", "cl copy orig + puti cr"),
    "ct-definition-clone": ("word c1 1 end", '"c1" ct-definition-get-by-name drop "handle" map-get drop "c2"'
                            ' ct-definition-clone puti cr drop "c2" ct-definition-exists? puti cr'),
    "ct-definition-unregister-by-name": ("word u1 1 end", '"u1" ct-definition-unregister-by-name puti cr'
                                         ' "u1" ct-definition-exists? puti cr "u1" ct-definition-unregister-by-name puti cr'),
    "ct-definition-unregister": ("word u2 1 end", '"u2" ct-definition-get-by-name drop "handle" map-get drop'
                                 ' ct-definition-unregister puti cr "u2" ct-definition-exists? puti cr'),
    "ct-definition-prefer-l2": ("word pl 1 end", '"pl" ct-definition-get-by-name drop "handle" map-get drop'
                                ' ct-definition-prefer-l2 puti cr "pl" ct-definition-get-by-name drop "prefer-l2?" map-get drop puti cr'),
    "ct-definition-register-source": ("""
word reg "word made 77 end" ct-definition-register-source list-length puti cr end
immediate compile-only
""", "reg made puti cr"),
    "ct-definition-predeclare-all": ("", 'ct-definition-predeclare-all 1 puti cr'),
    "i": ("""
word loop-i 3 for i puti cr end end
compile-only
""", "loop-i"),
    "ct-expansion-set-depth-limit": ("", '40 ct-expansion-set-depth-limit ct-expansion-get-depth-limit puti cr'),
    "ct-expansion-get-depth-limit": ("", '0 ct-expansion-set-depth-limit'),
    "ct-parser-unregister-block-opener": ("", '"blk" ct-parser-register-block-opener "blk" ct-parser-unregister-block-opener'
                                          ' 1 puti cr'),
    "ct-macro-get": ("macro mg (a) `$a` emit ;", '"mg" ct-definition-get-by-name drop "handle" map-get drop ct-macro-get'
                     ' puti cr "parameters" map-get drop repr puts cr'),
    "ct-macro-set": ("macro ms (a) `$a` emit ;", '"ms" ct-definition-get-by-name drop "handle" map-get drop'
                     ' map-new "metadata" map-new "k" 1 map-set map-set ct-macro-set puti cr'
                     ' "ms" ct-macro-get-by-name drop "metadata" map-get drop repr puts cr'),
    "gensym": ("", '"my-x" gensym dup "my_x_" string-starts-with? puti cr "my-x" gensym string-equal? puti cr'),
    "ct-label-new": ("", '"L" ct-label-new "L" ct-label-new string-equal? puti cr'),
    "syntax-concat": ("", "`a b` `c` syntax-concat syntax-length puti cr"),
    # control frames and the control stack
    "ct-control-frame-new": ("", '"if" ct-control-frame-new "type" ct-control-get? puts cr'),
    "ct-control-set": ("", '"if" ct-control-frame-new "k" 5 ct-control-set "k" ct-control-get? puti cr'),
    "ct-control-get": ("", '"if" ct-control-frame-new "k" 5 ct-control-set dup "k" ct-control-get puti cr puti cr'
                           ' "z" ct-control-get puti cr nil? puti cr'),
    "ct-control-get?": ("", '"if" ct-control-frame-new "z" ct-control-get? nil? puti cr'),
    "ct-control-add-close-op": ("", '"x" ct-control-frame-new "literal" 5 ct-control-add-close-op'
                                    ' "close_ops" ct-control-get? list-length puti cr'),
    "ct-control-push": ("", 'ct-control-depth "x" ct-control-frame-new ct-control-push'
                            ' ct-control-depth swap - puti cr ct-control-pop drop'),
    "ct-control-pop": ("", '"x" ct-control-frame-new ct-control-push ct-control-pop "type" ct-control-get? puts cr'),
    "ct-control-peek": ("", '"x" ct-control-frame-new ct-control-push'
                            ' ct-control-peek "type" ct-control-get? puts cr ct-control-pop drop'),
    "ct-control-depth": ("", 'ct-control-depth "x" ct-control-frame-new ct-control-push ct-control-pop drop'
                             ' ct-control-depth - puti cr'),
    "ct-control-register-override": ("", '"for" ct-control-register-override'
                                         ' "for" ct-control-unregister-override 1 puti cr'),
    "ct-control-unregister-override": ("", '"for" ct-control-unregister-override 2 puti cr'),
    # emitting ops and moving through the token stream
    "ct-op-emit": ("""
word put-9 "literal" 9 ct-op-emit end
immediate compile-only
""", "put-9 puti cr"),
    "ct-parser-last-line": ("""
word last-line ct-parser-last-line 0 > puti cr end
immediate compile-only
""", "last-line"),
    "ct-parser-register-block-opener": ("", '"myblock" ct-parser-register-block-opener 1 puti cr'),
    "ct-parser-get-pos": ("""
word step ct-parser-get-pos ct-parser-consume drop ct-parser-get-pos swap - puti cr end
immediate compile-only
""", "step x"),
    "ct-parser-set-pos": ("""
word rewind ct-parser-get-pos ct-parser-consume drop ct-parser-set-pos ct-parser-get-pos - puti cr end
immediate compile-only
""", "rewind 7 puti cr"),
    "ct-parser-remaining": ("""
word rem ct-parser-remaining 0 > puti cr end
immediate compile-only
""", "rem"),
    "ct-parser-collect-balanced": ("""
word coll "(" ")" ct-parser-collect-balanced puti cr list-length puti cr end
immediate compile-only
""", "coll a ( b ) c )"),
}

# Words main.c implements that are not CT API words of their own here.
# __meta-runtime-source is internal (behind stdlib meta-runtime-get-source;
# tools/c_ct_scenarios.py covers it).
NOT_COMPARED = {"eval_program", "__meta-runtime-source"}


def c_words() -> set:
    return set(re.findall(r'register_ct_intrinsic\(dict, "([^"]+)"', (ROOT / "main.c").read_text()))


def l2_string(text: str) -> str:
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def python_output(prelude: str, body: str, tmp: Path) -> str:
    path = tmp / "py.sl"
    path.write_text(f"import stdlib.sl\n{prelude}\nword __p {body} end\ncompile-time __p\nword main end\n",
                    encoding="utf-8")
    result = subprocess.run([sys.executable, str(ROOT / "main.py"), str(path), "--no-artifact"],
                            capture_output=True, text=True, cwd=ROOT)
    out = "".join(line + "\n" for line in result.stdout.splitlines() if not line.startswith("[info]"))
    return out if result.returncode == 0 else out + "<error>\n"


def c_outputs(snippets: dict, tmp: Path) -> dict:
    lines = ["extern eval_program 2 1", "import stdlib.sl", "word main"]
    for name, (prelude, body) in snippets.items():
        source = f"import stdlib.sl\n{prelude}\nword main {body} end\n"
        lines.append(f'  "@@{name}" puts')
        lines.append(f"  {l2_string(source)} eval_program 0 != if \"<error>\" puts end")
    lines += ['  "@@end" puts', "  0", "end"]
    host = tmp / "host.sl"
    host.write_text("\n".join(lines) + "\n", encoding="utf-8")
    exe = tmp / "host"
    subprocess.run([sys.executable, str(ROOT / "main.py"), "--no-daemon", str(host), "-o", str(exe),
                    "-l", str(ROOT / "build" / "libl2.so")], check=True, capture_output=True, cwd=ROOT)
    env = dict(os.environ, LD_LIBRARY_PATH=str(ROOT / "build"))
    result = subprocess.run([str(exe)], capture_output=True, text=True, env=env, cwd=ROOT)
    outputs = {}
    current = None
    for line in result.stdout.splitlines():
        if line.startswith("@@"):
            current = line[2:]
            outputs[current] = ""
        elif current is not None:
            outputs[current] += line + "\n"
    return outputs


@unittest.skipUnless((ROOT / "build" / "libl2.so").exists(), "build/libl2.so not built (tools/build_l2_lib.sh)")
class CVmParityTests(unittest.TestCase):
    def test_compile_time_only_words_match(self) -> None:
        # main.c's l2_ct_only_words is the set of its built-ins the Python
        # compiler marks compile-only (the others are runtime words there).
        table = re.search(r"l2_ct_only_words\[\] = \{(.*?)NULL", (ROOT / "main.c").read_text(), re.S).group(1)
        listed = set(re.findall(r'"((?:[^"\\]|\\.)*)"', table))
        dictionary = l2_main.Compiler().dictionary
        expected = set()
        for name in c_words():
            word = dictionary.lookup(name)
            if word is not None and word.compile_only:
                expected.add(name)
        self.assertEqual(sorted(listed ^ expected), [])

    def test_running_program_cannot_call_compile_time_words(self) -> None:
        source = ('extern eval 2 0\nextern l2_eval_last_failed 0 1\nimport stdlib.sl\n'
                  'word main\n'
                  '  "word f 3 for i drop end end f" eval l2_eval_last_failed puti cr\n'
                  '  "list-new drop" eval l2_eval_last_failed puti cr\n'
                  '  "1 2 + drop" eval l2_eval_last_failed puti cr\n'
                  '  0\nend\n')
        with tempfile.TemporaryDirectory(prefix="l2-ct-only-") as tmp:
            host = Path(tmp) / "host.sl"
            host.write_text(source, encoding="utf-8")
            exe = Path(tmp) / "host"
            subprocess.run([sys.executable, str(ROOT / "main.py"), "--no-daemon", str(host), "-o", str(exe),
                            "-l", str(ROOT / "build" / "libl2.a"), "-l", "c"], check=True, capture_output=True,
                           cwd=ROOT)
            result = subprocess.run([str(exe)], capture_output=True, text=True, cwd=ROOT)
        self.assertEqual(result.stdout, "1\n1\n0\n")
        self.assertIn("word 'i' is compile-time only and cannot be used at runtime", result.stderr)
        self.assertIn("word 'list-new' is compile-time only and cannot be used at runtime", result.stderr)

    def test_cimport_declarations_match(self) -> None:
        # cimport turns a header into the same extern, cstruct, cunion and
        # const lines in both compilers (main.c's parser is built into a
        # small harness).
        headers = [ROOT / "tests/general/cimport_structs.h"]
        headers += [Path("/usr/include") / name for name in ("math.h", "string.h", "stdio.h", "stdlib.h", "pthread.h")]
        headers += sorted((ROOT / "raylib").rglob("raylib.h"))[:1]
        compiler = l2_main.Compiler()
        with tempfile.TemporaryDirectory(prefix="l2-cimport-") as tmp:
            harness = Path(tmp) / "harness.c"
            harness.write_text(f'#include "{ROOT / "main.c"}"\n'
                               'int main(int argc, char **argv) {\n'
                               '    char *d = c_header_declarations(argv[1]);\n'
                               '    fputs(d ? d : "", stdout);\n'
                               '    return d ? 0 : 1;\n'
                               '}\n')
            exe = Path(tmp) / "harness"
            subprocess.run(["cc", "-w", "-DL2_AS_LIBRARY", str(harness), "-o", str(exe), "-ldl", "-lm"],
                           check=True, capture_output=True)
            for header in headers:
                if not header.exists():
                    continue
                with self.subTest(header=str(header)):
                    raw = header.read_text(errors="replace")
                    text = compiler._preprocess_c_header(header, raw)
                    expected = (l2_main._parse_c_header_externs(text) + l2_main._parse_c_header_structs(text)
                                + l2_main._parse_c_header_consts(raw, text))
                    result = subprocess.run([str(exe), str(header)], capture_output=True, text=True)
                    self.assertEqual([line for line in result.stdout.splitlines() if line], expected)

    def test_every_c_word_has_a_snippet(self) -> None:
        self.assertEqual(sorted(c_words() - set(SNIPPETS) - NOT_COMPARED), [])

    def test_stack_underflow_is_an_error_in_both(self) -> None:
        # An empty-stack pop fails before anything is printed (the Python VM
        # used to read past its stack for an :asm word such as puti; the C VM
        # used to pop nil, so `drop` passed).
        cases = {
            "puti on empty": ("", "puti cr"),
            "+ on empty": ("", "+ puti cr"),
            "+ on one": ("", "5 + puti cr"),
            "drop on empty": ("", "drop 1 puti cr"),
            "dup on empty": ("", "dup puti cr"),
            "valid": ("", "2 3 + puti cr"),
        }
        with tempfile.TemporaryDirectory(prefix="l2-parity-underflow-") as tmp:
            tmp_path = Path(tmp)
            c = c_outputs(cases, tmp_path)
            for name, (prelude, body) in cases.items():
                with self.subTest(case=name):
                    expected = "5\n" if name == "valid" else "<error>\n"
                    self.assertEqual(python_output(prelude, body, tmp_path), expected)
                    self.assertEqual(c.get(name), expected)

    def test_outputs_match(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-parity-") as tmp:
            tmp_path = Path(tmp)
            c = c_outputs(SNIPPETS, tmp_path)
            self.assertIn("end", c, "the C host program stopped early")
            for name, (prelude, body) in SNIPPETS.items():
                with self.subTest(word=name):
                    self.assertEqual(c.get(name), python_output(prelude, body, tmp_path),
                                     f"{name}: C (first) vs Python (second)")


if __name__ == "__main__":
    unittest.main()
