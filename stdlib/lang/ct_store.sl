# Compile-time key/value store shared by every macro and compile-time word.
#
#   import ct_store.sl
#   macro remember (x) "last" $x ct-store-set ;
#   macro recall () `$( "last" ct-store-get drop )` emit ;
#
# Keys are strings. Values can be numbers, strings, nil, lists, maps, Tokens,
# and Syntax; handles (definition, event subscription, rewrite) cannot be
# stored. The store lives for one compilation. A read
# returns a copy of the stored value: a list or map read from the store and
# then changed is not changed in the store; ct-store-set it again to keep
# the change.
#
# The values are kept in the metadata map of a private macro, which macro
# metadata is designed to hold.

macro _ct-store-anchor () ;

[*] -> [* | map:any]
word __ct-store-map
	"_ct-store-anchor" ct-macro-get-by-name
	0 == if "ct_store.sl: the store's anchor macro is missing" ct-parser-error end
	"metadata" map-get drop
end
compile-only

[* | map:any] -> [*]
word _ct-store-save
	map-new swap "metadata" swap map-set
	"_ct-store-anchor" swap ct-macro-set-by-name
	0 == if "ct_store.sl: could not update the store" ct-parser-error end
end
compile-only

# Store a value under a key, replacing any earlier value.
[*, key:any | value:any] -> [*]
word ct-store-set
	"_ct-store-anchor" rot rot ct-macro-metadata-set
	0 == if "ct_store.sl: could not update the store" ct-parser-error end
end
compile-only

# The value stored under a key and 1, or nil and 0.
[* | key:any] -> [*, value:any | found:any]
word ct-store-get
	"_ct-store-anchor" swap ct-macro-metadata
end
compile-only

# The value stored under a key, or the given default.
[*, key:any | default:any] -> [* | value:any]
word ct-store-get-or
	swap ct-store-get if nip else drop end
end
compile-only

# Whether a key is stored.
[* | key:any] -> [* | bool]
word ct-store-has?
	"_ct-store-anchor" swap ct-macro-metadata nip
end
compile-only

# Remove a key (nothing happens when it is absent).
[* | key:any] -> [*]
word ct-store-remove
	__ct-store-map swap map-delete drop _ct-store-save
end
compile-only

# The stored keys, sorted.
[*] -> [* | keys:any]
word ct-store-keys
	__ct-store-map map-keys
end
compile-only

# Remove every key.
[*] -> [*]
word ct-store-clear
	map-new _ct-store-save
end
compile-only
