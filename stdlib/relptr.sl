# relptr - relative pointers: structures that lie in a file as they do in memory
#
#   import relptr.sl
#
#   relative struct Node
#       field key i64
#       field name rel str              # a string
#       field left rel Node             # a pointer to a Node
#       field right rel Node
#   end
#
#   n Node.left@    n m Node.left!      # as those of a field `left Node*`
#
# A relative pointer is kept as the distance from its own place, so a block of
# memory with a tree, a list or a table in it means the same at any address:
# it is written to a file as it is, and mapped into another program's memory
# and used, with nothing read or built first.
#
#   1 30 shl rel_new let b in                   # a block of up to 1 GiB
#       b Node.new_in let root in               # a zeroed Node in it
#           root b "ann" rel_str Node.name!     # a copy of the string in it
#           b root 1 "names.db" Node.save drop  # 0, or an error's number
#       end
#       b rel_free
#   end
#   "names.db" 1 Node.open let m in             # 1: the program's version of it
#       m 0 < if m rel_error eputs else m Node.root Node.name@ puts m rel_close end
#   end
#
# In a `relative struct` a field's type is one `struct` takes, or
#
#   rel T       a pointer to a T, 4 bytes: the two are less than 2 GiB apart
#   rel64 T     the same in 8 bytes, at any distance
#   rels T      a pointer to T one after the other and their number, 16 bytes
#   rel str     a string: its address and length, 16 bytes
#
# T is a relative struct (this one, or one defined later too), a struct
# defined before without addresses in it, or i8 ... f64.  `rel T 4` is an array
# of four, with `S.f@[]` and `S.f![]`.  The words `S.f@` and `S.f!` take and give
# addresses, with their kinds; nil is 0, and memory of zeros is all nil.
#
# A relative pointer is good only where it was written: a struct that has one
# is not copied with memcpy or put in a Soa.  A block moves as a whole.
#
# A struct S made so has also
#
#   S.new_in   [* | b] -> [* | s]                 a zeroed S in the block b
#   S.array_in [*, b | n] -> [* | s]              n of them, one after the other
#   S.save     [*, b, root, version | path] -> [* | err]    0 or an error
#   S.seal     [*, b, root | version] -> [*, addr | len]    the file's bytes
#   S.open     [*, path | version] -> [* | m]     the file mapped, or an error
#   S.open_checked  the same, with the checksum and every pointer checked
#   S.at       [*, addr, len | version] -> [* | m]  a file's bytes in memory
#   S.root     [* | m] -> [* | s]                 the struct saved as root
#   S.verify   [* | m] -> [* | flag]              every pointer stays inside
#   S.layout   [*] -> [* | hash]                  a hash of all fields' places
#
# Layout of a file (and of a block), all numbers little-endian:
#   [b + 0]   "L2RELPTR"
#   [b + 8]   1, this layout's number
#   [b + 16]  the program's version
#   [b + 24]  the hash of the root's struct and all it leads to
#   [b + 32]  the bytes in use, these 64 too: the file's size
#   [b + 40]  where the root is, from b
#   [b + 48]  the checksum (xxHash64) of what comes after these 64 bytes and
#             of the cells at 8 to 40
#   [b + 56]  a block being built: how many bytes it can have
#   [b + 64]  the structs
#
# S.open looks at these only: the file is of this kind, whole, of that version
# and made with the same structs.  That is enough for the program's own
# files.  One that may be damaged or made to do harm is opened by
# S.open_checked: after it no pointer leads out of the file.  What the other
# fields say is the program's to check, and a file others can write to can
# change after the check.

import stdlib.sl
import blk.sl
import dyn_arr.sl
import hashmap.sl
import hash.sl
import fs.sl
import errno.sl
import ct_store.sl

# A block being built (rel_new).
kind RelBlock ptr
# A file S.open mapped: its address, or the number of an error (below 0).
kind RelFile int

# What S.open gives for a file that is not opened (beside the errors of the
# system: -2 for no such file ...); rel_error says each in words.
const REL_SHORT -5001
const REL_MAGIC -5002
const REL_FORMAT -5003
const REL_VERSION -5004
const REL_LAYOUT -5005
const REL_SUM -5006
const REL_POINTER -5007

const __REL_HEAD 64
const __REL_MAGIC 0x5254504c4552324c           # "L2RELPTR"

# ---- One relative pointer -------------------------------------------------------
#
# What is kept is the target less the place less 1, so that 0 is nil and a
# pointer to its own place (a list's head that is its only element) is none.

ifdef __L2_CHECK_MEMORY_FULL
inline word rel@ dup i32@ dup if + 1 + else nip end as ptr end
inline word rel64@ dup @ dup if + 1 + else nip end as ptr end
elsedef
#rel@ [* | at:ptr] -> [* | p:ptr]
# The address the relative pointer of 4 bytes at `at` stands for (nil: 0).
:asm rel@ [* | at:ptr:rax] -> [* | p:ptr:rax] {
    movsxd rcx, dword [rax]
    inc rax
    add rax, rcx
    test rcx, rcx
    cmove rax, rcx
}
;

#rel64@ [* | at:ptr] -> [* | p:ptr]
# The same for one of 8 bytes.
:asm rel64@ [* | at:ptr:rax] -> [* | p:ptr:rax] {
    mov rcx, [rax]
    inc rax
    add rax, rcx
    test rcx, rcx
    cmove rax, rcx
}
;
endif

#__rel_far [*] -> [*]
word __rel_far
    "error: rel!: the pointer and what it points to are 2 GiB or more apart (are both in the block?)" eputs
    1 exit
end
noreturn
noinline

#rel! [*, at:ptr | p:ptr] -> [*]
# Makes the relative pointer of 4 bytes at `at` stand for the address p (0:
# nil).  Ends the program when they are 2 GiB or more apart.
word rel!
    dup if over - 1 - dup sext32 over != if __rel_far end end as int u32!
end

#rel64! [*, at:ptr | p:ptr] -> [*]
# The same for one of 8 bytes, at any distance.
word rel64! dup if over - 1 - end as int ! end

# (an address and how many: `rel str` and `rels T`)
kind _relpair (int int)

#_relpair@ [* | at:ptr] -> [*, p:ptr | n:int]
inline word _relpair@ dup rel64@ swap 8 + @ end

#_relpair! [*, at:ptr, p:ptr | n:int] -> [*]
inline word _relpair! 2 pick 8 + swap ! rel64! end

# ---- A block being built ----------------------------------------------------------

#rel_new [* | max:int] -> [* | own b:RelBlock]
# An empty block that can grow to max bytes. Only what is used takes memory,
# so max can be generous; the block never moves.
word rel_new
    __REL_HEAD max 4095 + -4096 band let max in
        # (MAP_PRIVATE, MAP_ANONYMOUS, MAP_NORESERVE)
        0 max 3 0x4022 -1 0 mmap let b in
            b 0 < if max "rel_new" _oom_die end
            b 32 + __REL_HEAD !
            b 56 + max !
            b as RelBlock
        end
    end
end
must-use

#rel_free [* | b:RelBlock] -> [*]
# Frees a block from rel_new, with all in it.
word rel_free dup 56 + @ munmap drop end

#rel_len [* | b:RelBlock] -> [* | bytes:int]
# How many bytes of the block are in use, its head's 64 too: the file's size.
word rel_len 32 + @ end

#__rel_full [* | b:ptr] -> [*]
word __rel_full
    "error: rel_alloc: the block is full (rel_new gave it at most " ewrite_buf 56 + @ int>str ewrite_buf " bytes)" eputs
    1 exit
end
noreturn
noinline

#rel_alloc [*, b:RelBlock | n:int] -> [* | p:ptr]
# n zeroed bytes in the block, at a multiple of 8. Ends the program when the
# block has no room for them.
word rel_alloc
    let b n in
        b 32 + @ let at in
            n b 56 + @ at - u> if b __rel_full end
            b 32 + at n + 7 + -8 band !
            b at +
        end
    end
end

#rel_str [*, b:RelBlock, s:str] -> [* | copy:str]
# A copy of the string in the block, a NUL after it.
word rel_str
    let b s:str in
        b s.len 1 + rel_alloc dup s memcpy nip
    end
end

# ---- Files -----------------------------------------------------------------------

#__rel_sum [* | b:ptr] -> [* | hash:int]
word __rel_sum
    let b in 0 b 8 + 40 xxh64_seed b __REL_HEAD + b 32 + @ __REL_HEAD - xxh64_seed end
end

#_rel_seal [*, b:RelBlock, root:ptr, version:int | layout:int] -> [*, addr:ptr | len:int]
word _rel_seal
    let b root version layout in
        b __REL_MAGIC !
        b 8 + 1 !
        b 16 + version !
        b 24 + layout !
        b 40 + root dup if b - end as int !
        b 48 + b __rel_sum !
        b b 32 + @
    end
end

#_rel_at [*, addr:ptr, len:int, version:int, layout:int | size:int] -> [* | m:int]
# The bytes of a file, looked at: their address, or what is wrong.
word _rel_at
    let b len version layout size in
        len __REL_HEAD < if REL_SHORT ret end
        b @ __REL_MAGIC != if REL_MAGIC ret end
        b 8 + @ 1 != if REL_FORMAT ret end
        b 32 + @ len != if REL_SHORT ret end
        b 16 + @ version != if REL_VERSION ret end
        b 24 + @ layout != if REL_LAYOUT ret end
        b 40 + @ let root in
            root if
                len __REL_HEAD - size < if REL_POINTER ret end
                root __REL_HEAD - len __REL_HEAD - size - u> if REL_POINTER ret end
            end
        end
        b as int
    end
end

#_rel_open [*, path:str, version:int, layout:int | size:int] -> [* | m:int]
word _rel_open
    let path:str version layout size in
        # (O_CLOEXEC)
        path 0x80000 0 open_file let fd in
            fd 0 < if fd as int ret end
            fd 0 2 syscall.lseek let len in
                len 0 < if len
                elif len 0 == if REL_SHORT
                else 0 len PROT_READ MAP_PRIVATE fd 0 mmap as int end
                fd syscall.close drop
                let m in
                    # (a directory's length is some number)
                    m 0 < if path is_dir? if -21 else m end ret end
                    m as ptr len version layout size _rel_at
                    dup 0 < if m as ptr len munmap drop end
                end
            end
        end
    end
end

#rel_close [* | m:RelFile] -> [*]
# Gives back a file S.open mapped (nothing for an error's number).
word rel_close
    dup 0 > if as ptr dup 32 + @ munmap end drop
end

#rel_sum_ok? [* | m:RelFile] -> [* | flag:flag]
# The checksum is that of the bytes: the file is as it was saved.
word rel_sum_ok? as ptr dup 48 + @ swap __rel_sum == end

#rel_error [* | err] -> [*, addr:ptr | len:int]
# What the error of S.open, S.save or S.at is, in words.
word rel_error
    dup match
        [REL_SHORT] => drop "the file is shorter or longer than it says"
        [REL_MAGIC] => drop "no file of relative pointers"
        [REL_FORMAT] => drop "a file of another format of relptr.sl"
        [REL_VERSION] => drop "a file of another version"
        [REL_LAYOUT] => drop "the file was made with other structs"
        [REL_SUM] => drop "the checksum is wrong"
        [REL_POINTER] => drop "a pointer leads out of the file"
        [_] => strerror
    end
end

# ---- The layout's hash --------------------------------------------------------------
# S.__layout [* | c:ptr] -> [*] adds S's description and has the structs its
# pointers lead to do the same, each once: c is [hash, a da_ of those done].

#_rel_layout [* | word:ptr] -> [* | hash:int]
word _rel_layout
    0 4 da_new let w h seen in
        # (a pair of cells on the heap: the words are called by their address)
        16 blk_alloc let c in
            c 0 ! c 8 + seen !
            c w call
            c @ c 8 + @ da_free c 16 blk_free
        end
    end
end

#_rel_layout_add [*, c:ptr, word:ptr, text:ptr | len:int] -> [* | new:flag]
# Adds the description of the struct with that word (0: it is there already).
word _rel_layout_add
    let c w text:str in
        c 8 + @ let seen in
            seen da_len for i in seen i da_get w == if 0 ret end end
            c 8 + seen w da_push !
        end
        c c @ text xxh64_seed !
        1
    end
end

# ---- Every pointer looked at ----------------------------------------------------------
# S.__visit [*, v:ptr | s:ptr] -> [*] calls _rel_see for each relative pointer
# of the struct at s.  What a pointer leads to is put on a list, once for each
# struct type and address, so a file whose pointers go in circles ends too.

struct __RelCheck
    field base 8 field len 8
    field ok 8
    field work 8                # a da_: visit word, address, visit word, address ...
    field types 8               # a da_: visit word, a bit for each byte of the block
    field arrays 8              # an hm_: arrays seen (type and place) -> how many elements
    field budget 8              # how many elements of arrays may still be looked at
end

#__rel_bits [* | v:__RelCheck] -> [* | bytes:int]
word __rel_bits __RelCheck.len@ 8 / 1 + end

#__rel_type [*, v:__RelCheck | visit:ptr] -> [*, bits:ptr | i:int]
# The struct type's bits, and its number.
word __rel_type
    let v visit in
        v __RelCheck.types@ let ts in
            ts da_len 2 / for i in ts i 2 * da_get visit == if ts i 2 * 1 + da_get i ret end end
            v __rel_bits map_alloc let bits in
                v ts visit da_push bits da_push __RelCheck.types!
                bits ts da_len 2 /
            end
        end
    end
end

#__rel_bad [* | v:__RelCheck] -> [*]
word __rel_bad 0 __RelCheck.ok! end

#__rel_todo [*, v:__RelCheck, visit:ptr, bits:ptr | off:int] -> [*]
# The struct at the offset is to be looked at, unless it was.
word __rel_todo
    let v visit bits off in
        bits off 3 shr + let at in
            at c@ 1 off 7 band shl let had bit in
                had bit band if ret end
                at had bit bor c!
            end
        end
        v v __RelCheck.work@ visit da_push v __RelCheck.base@ off + da_push __RelCheck.work!
    end
end

#__rel_see [*, v:__RelCheck, off:int, n:int, size:int | visit:ptr] -> [*]
# A pointer to n things of size bytes at the offset: they are inside, and are
# to be looked at when visit is a word.
word __rel_see
    let v off n size visit in
        v __RelCheck.len@ __REL_HEAD - let room in
            # (n below 2^60 / size, so that the product is right)
            n 0 < size 0 > if n room size / > else 0 end or if v __rel_bad ret end
            off __REL_HEAD - room n size * - u> if v __rel_bad ret end
        end
        visit 0 == n 0 == or if ret end
        v visit __rel_type let bits type in
            n 1 == if v visit bits off __rel_todo ret end
            v __RelCheck.arrays@ off 16 shl type bor hm_get if n >= if drop ret end else drop end drop
            v __RelCheck.budget@ n - let left in
                left 0 < if v __rel_bad ret end
                v left __RelCheck.budget!
            end
            v v __RelCheck.arrays@ off 16 shl type bor n hm_set __RelCheck.arrays!
            n for i in v visit bits off i size * + __rel_todo end
        end
    end
end

#__rel_offset [*, v:__RelCheck, at:ptr | d:int] -> [* | off:int]
# Where the distance d at `at` leads, from the block's start.
word __rel_offset rot __RelCheck.base@ rot swap - as int + 1 + end
wrapping

#_rel_see4 [*, v:__RelCheck, at:ptr, size:int | visit:ptr] -> [*]
# The pointer of 4 bytes at `at`, to size bytes.
word _rel_see4
    let v at size visit in
        at i32@ let d in d if v v at d __rel_offset 1 size visit __rel_see end end
    end
end

#_rel_see8 [*, v:__RelCheck, at:ptr, size:int | visit:ptr] -> [*]
word _rel_see8
    let v at size visit in
        at @ let d in d if v v at d __rel_offset 1 size visit __rel_see end end
    end
end

#_rel_see_many [*, v:__RelCheck, at:ptr, size:int | visit:ptr] -> [*]
# The pointer at `at` and the number after it. Nil has none.
word _rel_see_many
    let v at size visit in
        at @ let d in
            d if v v at d __rel_offset at 8 + @ size visit __rel_see
            elif at 8 + @ if v __rel_bad end
        end
    end
end

#_rel_verify [*, m:RelFile, size:int | visit:ptr] -> [* | flag:flag]
# Every pointer that can be reached from the root stays inside the file.
word _rel_verify
    rot as ptr -rot __RelCheck.size blk_alloc as __RelCheck let m size visit v in
        v m __RelCheck.base!
        v m 32 + @ __RelCheck.len!
        v 1 __RelCheck.ok!
        v 64 da_new __RelCheck.work!
        v 8 da_new __RelCheck.types!
        v 16 hm_new __RelCheck.arrays!
        # (arrays that lie on each other in many ways are no honest file's, and
        #  would take a time without a bound)
        v m 32 + @ 65536 + __RelCheck.budget!
        m 40 + @ if v m 40 + @ 1 size visit __rel_see end
        begin
            v __RelCheck.ok@ not v __RelCheck.work@ da_len 0 == or if break end
            v __RelCheck.work@ da_pop swap da_pop nip let s w in v s w call end
        again
        v __RelCheck.types@ let ts in
            ts da_len 2 / for i in ts i 2 * 1 + da_get v __rel_bits map_free end
            ts da_free
        end
        v __RelCheck.work@ da_free
        v __RelCheck.arrays@ hm_free
        v __RelCheck.ok@
        v __RelCheck.size blk_free
    end
end

#_rel_open_checked [*, m:RelFile, size:int | visit:ptr] -> [* | m:RelFile]
# The opened file, or what is wrong in it.
word _rel_open_checked
    let m size visit in
        m 0 < if m ret end
        m rel_sum_ok? if m size visit _rel_verify if m ret end REL_POINTER else REL_SUM end as RelFile
        m rel_close
    end
end

# ---- relative struct -------------------------------------------------------------------
# The store has at "relptr:S" the relative pointers of S, those of the structs
# in it too: maps of
#   path   the field's (`left`, `pos.next`), offset, count (-1: no array)
#   form   "rel", "rel64", "rels" or "str"
#   target T, size (code), visit (code: its word's address, or 0)
#   words? 0 for one in an array of structs, which has no words

#__rp-fail [*, message | token] -> [*]
# An error at the token.
word __rp-fail
    let msg tok in
        "error" "relptr-invalid" "ct_diagnostic" nil msg tok token-origin list-new diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__rp-join [*, nil, parts ... | last] -> [* | text]
# The strings from the nil on, joined.
word __rp-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

#__rp-get [*, map | key] -> [* | value]
word __rp-get map-get drop end
compile-only

#__rp-shown [* | name] -> [* | name]
# A name as the source has it: a private one is UNIT:NAME.
word __rp-shown ":" string-split list-last end
compile-only

#__rp-plain [* | name] -> [* | name]
# The name without the alias of an import: a layout is the same through each.
word __rp-plain __rp-shown "." string-split list-last end
compile-only

#__rp-fill [*, text | list] -> [* | text]
# The text with each `$1`, `$2` ... in it the list's first, second ... item.
word __rp-fill
    let t l in
        l list-length for i in t "$" i 1 + int>string string-append l i list-get string-replace t! end
        t
    end
end
compile-only

#__rp-type [* | name] -> [* | type]
# The struct of that name as ct-program-types has it, else nil.
word __rp-type
    ct-program-types let name l in
        l list-length for i in
            l i list-get let t in
                t "name" __rp-get name string-equal? if
                    "struct cstruct cunion" " " string-split t "form" __rp-get list-contains? if t ret end
                end
            end
        end
        nil
    end
end
compile-only

#__rp-scalar [* | type] -> [* | bytes]
# The bytes of a type of numbers, 0 for any other.
word __rp-scalar
    let t in
        "i8 u8 i16 u16 i32 u32 i64 u64 f32 f64" " " string-split t list-contains? not if 0 ret end
        t 1 t string-length string-slice try-string>int drop 8 /
    end
end
compile-only

#__rp-in-it? [* | field] -> [* | flag]
# The field is a struct in the struct (or an array of them).
word __rp-in-it? "holds" __rp-get "struct" string-equal? end
compile-only

#__rp-address? [* | field] -> [* | flag]
# The field's value is an address (or has one in it).
word __rp-address?
    let f in
        f "type" __rp-get string-strip "*" string-ends-with? if 1 ret end
        f "kind" __rp-get let k in
            begin
                k nil? if 0 ret end
                k ct-kind-info let info in
                    info nil? if 0 ret end
                    info "form" __rp-get let form in
                        "ptr pointer variant" " " string-split form list-contains? if 1 ret end
                        form "tuple" string-equal? if info "parts" __rp-get "ptr" list-contains? ret end
                        form "distinct" string-equal? not if 0 ret end
                    end
                    info "base" __rp-get k!
                end
            again
        end
    end
end
compile-only

#__rp-no-address [*, type, path | token] -> [*]
# An error when the struct, which is no relative one, has a field that is an
# address, or a relative struct in it (whose pointers nothing would check).
word __rp-no-address
    let t path tok in
        t "fields" __rp-get let fs in
            fs list-length for i in
                fs i list-get let f in
                    nil path "." f "name" __rp-get __rp-join let at in
                        f "open?" __rp-get if
                            nil at __rp-shown " is an array of open length, which has no count a file could be checked with" __rp-join tok __rp-fail
                        end
                        f __rp-in-it? if
                            nil "relptr:" f "kind" __rp-get __rp-join ct-store-has? if
                                nil at __rp-shown " has relative pointers, so the struct it is in must be a `relative struct` too" __rp-join tok __rp-fail
                            end
                            f "kind" __rp-get __rp-type at tok __rp-no-address
                        elif f __rp-address? if
                            nil at __rp-shown " is an address, which means nothing in a file: make it `rel T` (of a relative struct)" __rp-join tok __rp-fail
                        end
                    end
                end
            end
        end
    end
end
compile-only

#__rp-describe [*, type | pointers] -> [* | text]
# The struct's fields with their places, for the layout's hash.
word __rp-describe
    let t ps in
        "" t "fields" __rp-get let out fs in
            fs list-length for i in
                fs i list-get let f in
                    f "name" __rp-get let name in
                        nil out name "@" f "offset" __rp-get int>string "+" f "size" __rp-get int>string ":" __rp-join out!
                        f __rp-in-it? if
                            nil out "{" f "kind" __rp-get __rp-type list-new __rp-describe "}" __rp-join out!
                        else
                            f "type" __rp-get let type in
                                ps list-length for k in
                                    ps k list-get let p in
                                        p "path" __rp-get name string-equal? if
                                            nil p "form" __rp-get " " p "target" __rp-get __rp-plain __rp-join type!
                                        end
                                    end
                                end
                                nil out type __rp-plain __rp-join out!
                            end
                        end
                        out ";" string-append out!
                    end
                end
            end
            out
        end
    end
end
compile-only

#__rp-target [*, S, target | token] -> [*, size | visit]
# Code for the size of what a pointer leads to, and for the word that looks at
# its pointers (0: it has none). An error for one that cannot be in a file.
word __rp-target
    let S target tok in
        target "str" string-equal? if "1" "0" ret end
        target __rp-scalar let n in n if n int>string "0" ret end end
        nil target ".size" __rp-join nil "&" target ".__visit" __rp-join let size visit in
            target S string-equal? nil "relptr:" target __rp-join ct-store-has? or if size visit ret end
            target __rp-type let t in
                t nil? not if t target tok __rp-no-address size "0" ret end
            end
            target ct-kind-info nil? not target identifier? not or if
                nil "a relative pointer leads to a struct, a number type (i8 ... f64) or str, not to '" target __rp-shown "'" __rp-join tok __rp-fail
            end
            # (one defined later: a relative struct)
            "relptr.later" "relptr.later" list-new ct-store-get-or list-new target list-append tok list-append list-append ct-store-set
            size visit
        end
    end
end
compile-only

#__rp-pointers [*, S | asked] -> [* | pointers]
# The struct's relative pointers, from its fields and what the source has for
# them (asked: field -> [form, target, token]).
word __rp-pointers
    list-new let S asked out in
        S __rp-type "fields" __rp-get let fs in
            fs list-length for i in
                fs i list-get let f in
                    f "array?" __rp-get if f "count" __rp-get else -1 end f "name" __rp-get let count name in
                        asked name map-get let a found in
                            found if
                                S a 1 list-get a 2 list-get __rp-target let size visit in
                                    a 1 list-get "str" string-equal? if "str" else a 0 list-get end let form in
                                        out map-new "path" name map-set "offset" f "offset" __rp-get map-set "count" count map-set "words?" 1 map-set
                                        "form" form map-set "target" a 1 list-get map-set "size" size map-set "visit" visit map-set list-append drop
                                    end
                                end
                            end
                        end
                        f __rp-in-it? if
                            nil "relptr:" f "kind" __rp-get __rp-join list-new ct-store-get-or
                            f "size" __rp-get count 1 max / let ps step in
                                count 1 max for k in
                                    ps list-length for j in
                                        ps j list-get let p in
                                            out p map-clone "path" nil name "." p "path" __rp-get __rp-join map-set
                                            "offset" f "offset" __rp-get k step * + p "offset" __rp-get + map-set
                                            "words?" count 0 < p "words?" __rp-get and map-set list-append drop
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        out
    end
end
compile-only

#__rp-word [*, out, word, code, effect | doc] -> [*]
# One word: its source added to out, its kinds and documentation given.  It
# takes the place of the struct's, for the number that is kept in the field.
word __rp-word
    let out w code effect doc in
        w ct-definition-unregister-by-name drop
        w effect ct-definition-set-kinds drop
        w doc ct-definition-set-doc
        out nil "inline word " w " " code " end\n" __rp-join list-append drop
    end
end
compile-only

#__rp-words [*, out, S | pointer] -> [*]
# The words `@` and `!` of one relative pointer.
word __rp-words
    let out S p in
        p "form" __rp-get p "target" __rp-get let form target in
            form "rel" string-equal? form "rel64" string-equal? or let one in
                # (what it gives, in an effect, and the code that reads, writes and steps)
                target "str" string-equal? if "s:str"
                else
                    nil "p:" target __rp-scalar if "ptr" else target end __rp-join
                    one not if " | n:int" string-append end
                end
                form "rel" string-equal? if "4" "rel@" "rel!" elif one if "8" "rel64@" "rel64!" else "16" "_relpair@" "_relpair!" end
                let gives step load store in
                    list-new S list-append
                    gives list-append gives " | " ", " string-replace list-append
                    p "offset" __rp-get let at in at if nil at int>string " + " __rp-join else "" end end list-append
                    step list-append load list-append store list-append
                    one if gives else gives " | " string-contains? if nil "*, " gives __rp-join else nil "* | " gives __rp-join end end list-append
                    nil S "." p "path" __rp-get __rp-join
                    let names w in
                        p "count" __rp-get 0 < if
                            out w "@" string-append "$4$6" names __rp-fill
                            one if "[* | s:$1] -> [* | $2]" else "[* | s:$1] -> [$8]" end names __rp-fill
                            "What the field points to." __rp-word
                            out w "!" string-append one if "swap $4swap $7" else "rot $4-rot $7" end names __rp-fill
                            one if "[*, s:$1 | $2] -> [*]" else "[*, s:$1, $3] -> [*]" end names __rp-fill
                            "Makes the field point to it (nil: 0)." __rp-word
                            ret
                        end
                        out w "@[]" string-append "$5 * + $4$6" names __rp-fill
                        one if "[*, s:$1 | i:int] -> [* | $2]" else "[*, s:$1 | i:int] -> [$8]" end names __rp-fill
                        "What element i of the array points to." __rp-word
                        out w "![]" string-append one if "-rot $5 * + $4swap $7" else "2swap $5 * + $4-rot $7" end names __rp-fill
                        one if "[*, s:$1, i:int | $2] -> [*]" else "[*, s:$1, i:int, $3] -> [*]" end names __rp-fill
                        "Makes element i of the array point to it (nil: 0)." __rp-word
                    end
                end
            end
        end
    end
end
compile-only

#__rp-visits [* | pointers] -> [* | text]
# The body of S.__visit.
word __rp-visits
    "" let ps out in
        ps list-length for i in
            ps i list-get let p in
                p "form" __rp-get let form in
                    form "rel" string-equal? if "_rel_see4" 4 elif form "rel64" string-equal? if "_rel_see8" 8 else "_rel_see_many" 16 end
                    let see step in
                        p "count" __rp-get 1 max for k in
                            nil out "_v _s " p "offset" __rp-get k step * + int>string " + " p "size" __rp-get " " p "visit" __rp-get " " see " " __rp-join out!
                        end
                    end
                end
            end
        end
        out
    end
end
compile-only

#__rp-leads [* | pointers] -> [* | text]
# Code that adds the layouts of the structs the pointers lead to.
word __rp-leads
    "" list-new let ps out seen in
        ps list-length for i in
            ps i list-get let p in
                p "target" __rp-get let t in
                    seen t list-contains? t "str" string-equal? or t __rp-scalar or not if
                        seen t list-append drop
                        p "visit" __rp-get "0" string-equal? if
                            nil out "_c 0 \"" t __rp-plain "{" t __rp-type list-new __rp-describe "}\" _rel_layout_add drop " __rp-join out!
                        else nil out "_c " t ".__layout " __rp-join out! end
                    end
                end
            end
        end
        out
    end
end
compile-only

#__rp-own [*, out, name, code, effect | doc] -> [*]
# A word of the struct's own.
word __rp-own
    let out w code effect doc in
        w effect ct-definition-set-kinds drop
        w doc ct-definition-set-doc
        out nil "word " w " " code " end\n" __rp-join list-append drop
    end
end
compile-only

#_rel-words [*] -> [*]
# `_rel-words S`, after S's definition: its words.
word _rel-words
    ct-parser-consume let at in
        at token-lexeme "relptr.asked" ct-store-get drop "relptr.places" ct-store-get drop let S asked places in
            # (one the compiler refused has no fields)
            S __rp-type nil? if ret end
            S __rp-type S asked __rp-pointers list-new let t ps out in
                nil "relptr:" S __rp-join ps ct-store-set
                # (an address of a field that is no relative pointer)
                t "fields" __rp-get let fs in
                    fs list-length for i in
                        fs i list-get let f in
                            nil S "." f "name" __rp-get __rp-join places f "name" __rp-get __rp-get let w at in
                                f __rp-in-it? if
                                    nil "relptr:" f "kind" __rp-get __rp-join ct-store-has? not if f "kind" __rp-get __rp-type w at __rp-no-address end
                                elif f __rp-address? if
                                    nil w __rp-shown " is an address, which means nothing in a file: make it `rel T`" __rp-join at __rp-fail
                                end
                            end
                        end
                    end
                end
                ps list-length for i in ps i list-get dup "words?" __rp-get if out S rot __rp-words else drop end end
                list-new S list-append S __rp-plain list-append t ps __rp-describe list-append ps __rp-leads list-append ps __rp-visits list-append
                let names in
                    out nil "word " S ".__layout let _c in _c &$1.__layout \"$2{$3}\" _rel_layout_add if $4end end end\n" __rp-join names __rp-fill list-append
                    nil "word " S ".__visit let _v _s in $5end end\n" __rp-join names __rp-fill list-append drop
                    out S ".new_in" string-append "$1.size rel_alloc" names __rp-fill
                    "[* | b:RelBlock] -> [* | s:$1]" names __rp-fill "A zeroed one in the block." __rp-own
                    out S ".array_in" string-append "$1.size * rel_alloc" names __rp-fill
                    "[*, b:RelBlock | n:int] -> [* | s:$1]" names __rp-fill "n zeroed ones in the block, one after the other." __rp-own
                    out S ".layout" string-append "&$1.__layout _rel_layout" names __rp-fill
                    "[*] -> [* | hash:int]" "A hash of the places of all fields, of the structs its pointers lead to too." __rp-own
                    out S ".seal" string-append "$1.layout _rel_seal" names __rp-fill
                    "[*, b:RelBlock, root:$1 | version:int] -> [*, addr:ptr | len:int]" names __rp-fill
                    "The block as the bytes of a file, in place: root is what S.root gives." __rp-own
                    out S ".save" string-append "let _b _r _v _p:str in _p _b _r _v $1.seal file_write_atomic end" names __rp-fill
                    "[*, b:RelBlock, root:$1, version:int, path:str] -> [* | err:int]" names __rp-fill
                    "Writes the block to a file, whole or not at all: 0, or a negative errno." __rp-own
                    out S ".at" string-append "$1.layout $1.size _rel_at as RelFile" names __rp-fill
                    "[*, addr:ptr, len:int | version:int] -> [* | m:RelFile]" "A file's bytes in memory, looked at as by S.open: addr, or what is wrong (rel_error)." __rp-own
                    out S ".open" string-append "$1.layout $1.size _rel_open as RelFile" names __rp-fill
                    "[*, path:str | version:int] -> [* | m:RelFile]" "The file mapped, to read only, when its head says that it is of this version and these structs; else what is wrong, below 0 (rel_error)." __rp-own
                    out S ".open_checked" string-append "$1.open $1.size &$1.__visit _rel_open_checked" names __rp-fill
                    "[*, path:str | version:int] -> [* | m:RelFile]" "As S.open, with the checksum and every pointer checked." __rp-own
                    out S ".verify" string-append "$1.size &$1.__visit _rel_verify" names __rp-fill
                    "[* | m:RelFile] -> [* | flag:flag]" "Every pointer that can be reached from the root stays inside the file." __rp-own
                    out S ".root" string-append "as ptr dup 40 + @ dup if + else nip end" names __rp-fill
                    "[* | m:RelFile] -> [* | s:$1]" names __rp-fill "The struct saved as the root (0: none)." __rp-own
                end
                out "" string-join "<relptr.sl>" ct-tokenizer-run list-new let toks new in
                    toks list-length for i in new at toks i list-get token-lexeme token-with-lexeme list-append drop end
                    new ct-parser-inject
                end
            end
        end
    end
end
immediate
compile-only

#_rel-parsed [* | event] -> [*]
# Each target named before its definition is a relative struct by now.
word _rel-parsed
    drop
    "relptr.later" list-new ct-store-get-or let l in
        "relptr.later" list-new ct-store-set
        l list-length for i in
            l i list-get dup 0 list-get swap 1 list-get let target tok in
                nil "relptr:" target __rp-join ct-store-has? not if
                    nil "'" target __rp-shown "' is no struct" target __rp-type nil? if "" else " defined before this one, and no `relative struct`" end __rp-join tok __rp-fail
                end
            end
        end
    end
end
compile-only

#__rp-next [*, message | at] -> [* | token]
# The next token, the message when there is none.
word __rp-next
    ct-parser-eof? if __rp-fail nil ret end
    2drop ct-parser-consume
end
compile-only

#relative [*] -> [*]
# relative struct NAME field ... end: see the top.
word relative
    ct-parser-current list-new map-new map-new let at out asked places in
        ct-parser-definition nil? not if
            nil "relative stands at the top level, not in the definition of '" ct-parser-definition __rp-shown "'" __rp-join at __rp-fail
        end
        "relative goes before a struct: relative struct Node ... end" let usage in
            usage at __rp-next dup token-lexeme "struct" string-equal? not if usage at __rp-fail end
            usage at __rp-next let kw name in
                out kw list-append name list-append drop
                begin
                    nil "relative struct " name token-lexeme __rp-shown " has no end" __rp-join at __rp-next let tok in
                        out tok list-append drop
                        tok token-lexeme let s in
                            s "end" string-equal? if break end
                            s "..." string-equal? if "an array of open length has no count a file could be checked with: make the field `rels T`" tok __rp-fail end
                            s "field" string-equal? if
                                "a field needs a name and a type" tok __rp-next let f in
                                    out f list-append drop
                                    places f token-lexeme f map-set drop
                                    0 ct-parser-peek dup nil? if drop "" else token-lexeme end let form in
                                        "rel rel64 rels" " " string-split form list-contains? if
                                            ct-parser-consume drop
                                            nil form " needs what it points to: " form " Node" __rp-join let usage in
                                                usage f __rp-next dup token-lexeme "end field" " " string-split swap list-contains? if usage f __rp-fail end
                                            end
                                            let t in
                                                asked f token-lexeme list-new form list-append t token-lexeme list-append t list-append map-set drop
                                                t token-lexeme "str" string-equal? form "rel64" string-equal? and if
                                                    "a string is `rel str`, with an address of 8 bytes" t __rp-fail
                                                end
                                                t token-lexeme "str" string-equal? form "rels" string-equal? and if
                                                    "`rels str`: make a relative struct with a `rel str` in it, and `rels` of that" t __rp-fail
                                                end
                                                # (the type that has as many bytes)
                                                out t t token-lexeme "str" string-equal? form "rels" string-equal? or if "_relpair" elif form "rel" string-equal? if "i32" else "i64" end
                                                token-with-lexeme list-append drop
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                again
                "relptr.asked" asked ct-store-set
                "relptr.places" places ct-store-set
                out at "_rel-words" token-with-lexeme list-append name list-append ct-parser-inject
            end
        end
    end
    ct-program-events? if
        "relptr.on" ct-store-has? not if
            "relptr.on" 1 ct-store-set
            "program.parsed" "_rel-parsed" nil ct-event-subscribe drop
        end
    end
end
immediate
compile-only
