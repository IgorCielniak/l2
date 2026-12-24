# Compile-time metaprogramming toolkit: higher-level helpers for common
# macro and rewrite workflows, built on the ct-* words (it adds no aliases).
#
# Contents (each word has its stack effect next to its definition):
#   Source of definitions   meta-runtime-get-source, meta-runtime-get-source-embedded,
#                           ct-executing?
#   Lists and tokens        meta-list1/2/3, meta-token, meta-tokens
#   Reading the input       meta-next-lexeme, meta-peek-lexeme, meta-next-ident-lexeme,
#                           meta-expect-lexeme, meta-collect-until(-including),
#                           meta-parser-at-end?, meta-current-line, meta-current-column
#   Rewrites                meta-reader/grammar-replace-word, -upsert-word, -upsert-seq,
#                           -alias, meta-rewrite-drop-previous
#   Generating definitions  meta-define-const, meta-define-alias (and -if-missing),
#                           meta-macro-register-unary-op, meta-macro-register-binary-op,
#                           meta-word-drop-if-exists, meta-word-require
#   Injecting input         meta-inject-lexeme, meta-inject-lexeme-pair
#
# Retired (replaced by newer features): meta-emit-lexemes (use a quotation with
# $( ... ) and emit), meta-macro-register-0 (a one-quotation macro),
# meta-macro-register-alias and meta-macro-register-const (`const`, or
# `const $(name) $(value)` emitted from compile-time code), and
# meta-inject-word-call (meta-inject-lexeme).

# ---------------------------------------------------------------------------
#  Runtime helpers
# ---------------------------------------------------------------------------

# The catalog of selected-definition sources --source-embed puts in the
# program (l2_source_catalog: a count, then per definition its name, the
# name's length, its source and the source's length), read through a weak
# reference: 0 without one.  The lookup is the program's own code (as
# l2s's runtime has it), no library's.
#__meta-catalog-decl [*] -> [*]
word __meta-catalog-decl
	"extern l2_source_catalog:weak" ct-output-append-data
	"align 8\n__meta_source_catalog: dq l2_source_catalog" ct-output-append-data
end
compile-only
compile-time __meta-catalog-decl

#__meta-source-catalog [*] -> [* | catalog]
:asm __meta-source-catalog [*] -> [* | catalog:rax] { mov rax, [rel __meta_source_catalog] } ;

#meta-runtime-get-source-embedded [*, name_ptr:ptr | name_len:int] -> [*, src_ptr:ptr | src_len:int]
# The source of the definition named name_ptr/name_len, from the catalog
# embedded with --source-embed; 0 0 when the name or the catalog is
# missing.  The text is part of the program: do not free it.
word meta-runtime-get-source-embedded
	__meta-source-catalog
	let name len cat in
		cat 0 == if 0 0 ret end
		cat 8 + cat @
		for
			dup 8 + @ len == if
				dup @ len name len streq if
					dup 16 + @ swap 24 + @ ret
				end
			end
			32 +
		end
		drop 0 0
	end
end

# Runtime body of the compiler's internal source intrinsic; at compile time
# the intrinsic answers from the selected definition's retained source.
#_meta-runtime-source [*, name_ptr:ptr | name_len:int] -> [*, src_ptr:ptr | src_len:int]
word _meta-runtime-source
	meta-runtime-get-source-embedded
end

#ct-executing? [*] -> [* | flag]
# 1 in code running at compile time (in a compile-time word, or a program's
# main under --ct-run-main or --script), 0 in a running program: CT.
word ct-executing?
	CT
end

# The source of the final selected definition named name, as text: [*, name_ptr
# | name_len] -> [*, src_ptr | src_len] (0 0 when unavailable); the lookup
# needs --source-embed.  At compile time the name is one cell, [* | name] ->
# [*, src | src_len].
#meta-runtime-get-source [*, name_ptr:ptr | name_len:int] -> [*, src_ptr:ptr | src_len:int]
word meta-runtime-get-source
	CT 1 ==
	if
		_meta-runtime-source
	else
		meta-runtime-get-source-embedded
	end
end


# ---------------------------------------------------------------------------
#  Value / list constructors
# ---------------------------------------------------------------------------

# Build a one-element list from the top stack value.
#meta-list1 [* | a] -> [* | list]
word meta-list1
	list-new swap list-append
end
compile-only

# Build a two-element list preserving argument order.
#meta-list2 [*, a | b] -> [* | list]
word meta-list2
	swap meta-list1 swap list-append
end
compile-only

# Build a three-element list preserving argument order.
#meta-list3 [*, a, b | c] -> [* | list]
word meta-list3
	rot meta-list1 rot list-append swap list-append
end
compile-only

# Create a token from a lexeme anchored at the current parser token.
#meta-token [* | lexeme] -> [* | token]
word meta-token
	ct-parser-current swap token-with-lexeme
end
compile-only

# Tokens for a list of lexemes, all anchored at the current parser token
# (so errors in generated code point at the user's code).
#meta-tokens [* | lexemes] -> [* | tokens]
word meta-tokens
	list-new swap                       # out lexemes
	begin
		dup list-empty? if drop exit end
		list-pop-front drop meta-token  # out lexemes' token
		rot swap list-append swap       # out' lexemes'
	again
end
compile-only

# Consume the next parser token and return its lexeme.
#meta-next-lexeme [*] -> [* | lexeme]
word meta-next-lexeme
	ct-parser-consume token-lexeme
end
compile-only

# Read the next parser token lexeme without consuming it.
#meta-peek-lexeme [*] -> [* | lexeme]
word meta-peek-lexeme
	0 ct-parser-peek token-lexeme
end
compile-only

# The next token for meta-collect-until and -including; at the end of the input an error naming
# the stop lexeme, at the call.
#meta-consume-until-stop [* | stopLexeme] -> [* | token]
word meta-consume-until-stop
	ct-parser-eof? if
		"end of input before the stop lexeme '" swap string-append "'" string-append ct-parser-error
	end
	drop ct-parser-consume
end
compile-only

# Collect lexemes until stop token is reached (excluding the stop token).
#meta-collect-until [* | stopLexeme] -> [* | tokens]
word meta-collect-until
	>r
	list-new
	r@ meta-consume-until-stop
	dup token-lexeme r@ string-equal? not
	while do
		list-append
		r@ meta-consume-until-stop
		dup token-lexeme r@ string-equal? not
	end
	drop
	rdrop
end
compile-only

# Collect lexemes until stop token is reached (including the stop token).
#meta-collect-until-including [* | stopLexeme] -> [* | tokens]
word meta-collect-until-including
	>r
	list-new
	r@ meta-consume-until-stop
	dup token-lexeme r@ string-equal? not
	while do
		list-append
		r@ meta-consume-until-stop
		dup token-lexeme r@ string-equal? not
	end
	list-append
	rdrop
end
compile-only

# ---------------------------------------------------------------------------
#  Rewrite convenience API
# ---------------------------------------------------------------------------

# Register a named reader rewrite that replaces one lexeme with another.
#meta-reader-replace-word [*, name, from | to] -> [* | handle]
word meta-reader-replace-word
	meta-list1
	swap
	meta-list1
	swap
	ct-rewrite-add-reader-named
end
compile-only

# Register a named grammar rewrite that replaces one lexeme with another.
#meta-grammar-replace-word [*, name, from | to] -> [* | handle]
word meta-grammar-replace-word
	meta-list1
	swap
	meta-list1
	swap
	ct-rewrite-add-grammar-named
end
compile-only

# Remove a previous registration (a RewriteHandle, or nil for none).
#meta-rewrite-drop-previous [* | handle-or-nil] -> [*]
word meta-rewrite-drop-previous
	dup nil? if drop exit end
	ct-rewrite-remove drop
end
compile-only

# Replace a previously registered reader rewrite (handle or nil) with a
# one-lexeme rule.
#meta-reader-upsert-word [*, previous, name, from | to] -> [* | handle]
word meta-reader-upsert-word
	>r >r >r
	meta-rewrite-drop-previous
	r> r> r>
	meta-reader-replace-word
end
compile-only

# Replace a previously registered grammar rewrite (handle or nil) with a
# one-lexeme rule.
#meta-grammar-upsert-word [*, previous, name, from | to] -> [* | handle]
word meta-grammar-upsert-word
	>r >r >r
	meta-rewrite-drop-previous
	r> r> r>
	meta-grammar-replace-word
end
compile-only

# Create a reader-stage alias from alias lexeme to target lexeme.
#meta-reader-alias [*, alias | target] -> [* | handle]
word meta-reader-alias
	over swap
	meta-reader-replace-word
end
compile-only

# Create a grammar-stage alias from alias lexeme to target lexeme.
#meta-grammar-alias [*, alias | target] -> [* | handle]
word meta-grammar-alias
	over swap
	meta-grammar-replace-word
end
compile-only

# ---------------------------------------------------------------------------
#  Macro authoring helpers
# ---------------------------------------------------------------------------

# Define a two-parameter macro that expands to "$lhs $rhs <op>".
#meta-macro-register-binary-op [*, name | op] -> [*]
word meta-macro-register-binary-op
	`macro $(over meta-token) ( lhs rhs ) \` \$lhs \$rhs $(dup meta-token) \` emit ;` emit
	drop drop
end
compile-only

# ---------------------------------------------------------------------------
#  Dictionary and parser convenience
# ---------------------------------------------------------------------------

# Remove a word definition if it exists and return whether removal happened.
#meta-word-drop-if-exists [* | name] -> [* | flag]
word meta-word-drop-if-exists
	dup ct-definition-exists?
	if
		ct-definition-unregister-by-name
	else
		drop 0
	end
end
compile-only

# Assert that a word exists, otherwise raise a descriptive parse error.
#meta-word-require [* | name] -> [*]
word meta-word-require
	dup ct-definition-exists?
	if
		drop
	else
		"required word missing: " swap string-append ct-parser-error
	end
end
compile-only

# Emit the definition `word <name> <value> end`.
#meta-define-const [*, name | value] -> [*]
word meta-define-const
	`word $(over meta-token) $(dup meta-token) end` emit
	drop drop
end
compile-only

# Emit the alias definition `word <name> <target> end`.
#meta-define-alias [*, name | targetWord] -> [*]
word meta-define-alias
	meta-define-const
end
compile-only

# ---------------------------------------------------------------------------
#  High-level authoring helpers
# ---------------------------------------------------------------------------

# Inject one lexeme token at the current parser position.
#meta-inject-lexeme [* | lexeme] -> [*]
word meta-inject-lexeme
	meta-token
	meta-list1
	ct-parser-inject
end
compile-only

# Inject two lexeme tokens in order at the current parser position.
#meta-inject-lexeme-pair [*, first | second] -> [*]
word meta-inject-lexeme-pair
	meta-token
	swap
	meta-token
	list-new
	swap list-append
	swap list-append
	ct-parser-inject
end
compile-only

# Replace a previously registered reader rewrite (handle or nil) with a
# rule built from full pattern/replacement lists.
#meta-reader-upsert-seq [*, previous, name, patternList | replacementList] -> [* | handle]
word meta-reader-upsert-seq
	>r >r >r
	meta-rewrite-drop-previous
	r> r> r>
	ct-rewrite-add-reader-named
end
compile-only

# Replace a previously registered grammar rewrite (handle or nil) with a
# rule built from full pattern/replacement lists.
#meta-grammar-upsert-seq [*, previous, name, patternList | replacementList] -> [* | handle]
word meta-grammar-upsert-seq
	>r >r >r
	meta-rewrite-drop-previous
	r> r> r>
	ct-rewrite-add-grammar-named
end
compile-only

# Define a one-parameter macro that expands to "$x <op>".
#meta-macro-register-unary-op [*, name | op] -> [*]
word meta-macro-register-unary-op
	`macro $(over meta-token) ( x ) \` \$x $(dup meta-token) \` emit ;` emit
	drop drop
end
compile-only

# Define a constant word only when the target name is currently missing.
#meta-define-const-if-missing [*, name | value] -> [*]
word meta-define-const-if-missing
	>r
	dup ct-definition-exists?
	if
		drop
		rdrop
	else
		r>
		meta-define-const
	end
end
compile-only

# Define an alias word only when the target name is currently missing.
#meta-define-alias-if-missing [*, name | targetWord] -> [*]
word meta-define-alias-if-missing
	>r
	dup ct-definition-exists?
	if
		drop
		rdrop
	else
		r>
		meta-define-alias
	end
end
compile-only

# Return 1 when the parser has no remaining unread tokens.
#meta-parser-at-end? [*] -> [* | flag]
word meta-parser-at-end?
	ct-parser-remaining 0 ==
end
compile-only

# Return the source line of the current parser token.
#meta-current-line [*] -> [* | line]
word meta-current-line
	ct-parser-current token-line
end
compile-only

# Return the source column of the current parser token.
#meta-current-column [*] -> [* | column]
word meta-current-column
	ct-parser-current token-column
end
compile-only

# Consume the next lexeme and assert it is a valid identifier.
#meta-next-ident-lexeme [*] -> [* | identifierLexeme]
word meta-next-ident-lexeme
	meta-next-lexeme
	dup identifier?
	if
		# keep lexeme
	else
		"expected identifier, got: " swap string-append ct-parser-error
	end
end
compile-only

# Consume the next lexeme and assert it matches an expected token.
#meta-expect-lexeme [* | expected] -> [*]
word meta-expect-lexeme
	>r
	meta-next-lexeme
	dup r@ string-equal?
	if
		drop
		rdrop
	else
		"expected token: " r@ string-append
		", got: " string-append
		swap string-append
		ct-parser-error
	end
end
compile-only
