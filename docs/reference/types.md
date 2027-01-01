# Data types

Structs, globals, enums, bit sets and variants, the words that can be made for a
type, and templates: words and types written once for many types. (Part of the [language reference](README.md).)

- [`struct`, `cstruct` and `cunion`](#struct-cstruct-and-cunion)
  - [Fields of other types](#fields-of-other-types)
  - [A whole struct at once (`lang/fill.sl`)](#a-whole-struct-at-once-langfillsl)
  - [A struct's fields as locals: `let { x y }:T in`](#a-structs-fields-as-locals-let--x-y-t-in)
  - [Fixed data: `const NAME T{ ... }` and `const NAME [ ... ]`](#fixed-data-const-name-t---and-const-name---)
  - [An array of open length at the end](#an-array-of-open-length-at-the-end)
- [Globals](#globals)
- [Enums (`lang/enum.sl`)](#enums-langenumsl)
- [Bit sets (`bits`, `lang/enum.sl`)](#bit-sets-bits-langenumsl)
- [Variants (`variant`, `lang/enum.sl`)](#variants-variant-langenumsl)
- [Words made for a type (`lang/derive.sl`)](#words-made-for-a-type-langderivesl)
- [Types while the program runs (`lang/typeinfo.sl`)](#types-while-the-program-runs-langtypeinfosl)
  - [The table's format](#the-tables-format)
- [Templates (`lang/template.sl`)](#templates-langtemplatesl)
  - [Words a template needs](#words-a-template-needs)
  - [Makes](#makes)

## `struct`, `cstruct` and `cunion`

```
struct Point          cstruct Pair            cunion Num
  field x             cfield a char           cfield i long
  field y             cfield b long           cfield d double
end                   end                     end
```

`struct` lays its fields out one after the other, with no padding. `field NAME` alone is a
cell, 8 bytes of which the compiler knows no type. `field NAME
TYPE` says what it is, or `field NAME TYPE COUNT` for an array, TYPE a number of bytes, a type (`i8 u8
i16 u16 i32 u32 i64 u64 ptr f32 f64`) or one of those of [Fields of other
types](#fields-of-other-types). `cstruct` lays them out as C does (each field aligned to its type, the size
rounded up to the largest alignment); `cfield NAME TYPE`, or `cfield NAME TYPE COUNT`
for an array (a COUNT of 0 takes no room but aligns the field and the struct; for C's
flexible array member see [An array of open length at the
end](#an-array-of-open-length-at-the-end)). `cunion` is a `cstruct` with every field at offset 0. They define:

| Word | Effect |
|---|---|
| `Point.size` | `[*] -> [* \| bytes:any]` |
| `Pair.align` (cstruct and cunion only) | `[*] -> [* \| bytes:any]` |
| `Point.x.offset`, `Point.x.size` | `[*] -> [* \| bytes:any]` |
| `Point.x@` | `[* \| ptr] -> [* \| value:any]`: reads the field |
| `Point.x!` | `[*, ptr \| value:any] -> [*]`: writes the field |
| `Point.x.addr` (a `struct` field without `@` and `!`) | `[* \| ptr] -> [* \| addr:ptr]`: the field's address |

A `struct` field's `@` and `!` read and write its width. A field of 1, 2 or 4 bytes,
`u8`, `u16` or `u32`, is zero-extended when read; `i8`, `i16` and `i32` are
sign-extended; `f32` is read as a double and written from one (L2's floats are
doubles); a field of 8 bytes, `i64`, `u64`, `ptr` or `f64`, is a cell. `!` writes the
value's low bytes, and nothing past the field. A field of any other width (3 bytes, 16
bytes) has no `@` or `!`, only `NAME.FIELD.addr`. The words use `core/mem.sl`'s sized loads
and stores (`stdlib.sl` imports it). A `cstruct`'s
fields have the words of their C types: `char`, `short`, `int` and `long` are
sign-extended, the unsigned ones and `bool` zero-extended, `float` is read as a
double, and arrays and structs in it have the words of [Fields of other
types](#fields-of-other-types). A bit-field has none.

```
struct Packet
  field kind u8          # Packet.kind@ reads 1 byte, zero-extended
  field delta i16        # Packet.delta@ sign-extends 2 bytes
  field len u32
  field scale f32        # read and written as a double
  field payload 9        # Packet.payload.addr, no @ or !
end                      # Packet.size is 20
```

```l2
import stdlib.sl

struct Point
  field x
  field y
end

cstruct Pair
  cfield a char
  cfield b long
end

word main
  Point.size puti cr             # 16
  Pair.size puti cr              # 16: b is aligned to 8
  Pair.b.offset puti cr          # 8
  Point.size alloc
  dup 3 Point.x!
  dup 4 Point.y!
  dup Point.x@ over Point.y@ + puti cr
  Point.size free
  0
end
```

```output
16
16
8
7
```

### Fields of other types

A field of a `struct` may also be

- a `struct`, `cstruct` or `cunion` defined before: it lies in the struct, its whole size;
- `NAME*`, a pointer to a struct (8 bytes); NAME may be the struct itself or one defined
  later;
- a [kind](kinds.md) of one cell (made with `type`, `enum` or `bits`, or a variant's name): 8 bytes;
- a kind of two cells K when there are words `K@` (`[* | p:ptr] -> [* | v:K]`) and `K!`
  (`[*, p:ptr | v:K] -> [*]`): 16 bytes, read and written by these. The vectors of
  `simd.sl` are such kinds (`field pos v4f`);
- code with its effect: `(int int -> int)`, a quotation, or `ptr(int -> int)`, a word's address
  (8 bytes); what is stored in it is checked ([kinds.md](kinds.md#code-given-to-a-word));
- any of the types with a COUNT after it, a number or a `const`: that many of them, one after
  the other.

```l2
import stdlib.sl

struct Point field x i32 field y i32 end
type Fd int
struct Shape
    field pos Point            # a Point, 8 bytes
    field next Shape*          # a pointer to a Shape
    field fd Fd                # a cell, an Fd
    field tags u32 16          # an array
end

word main
    Shape.size alloc
    let s in
        s 3 Shape.pos.x!  s s Shape.next!  s 5 as Fd Shape.fd!
        s Shape.next@ Shape.pos.x@ puti cr          # 3
        Shape.pos.y.offset puti cr                  # 4
        s Shape.tags.addr s - puti cr               # 24
        Shape.tags.count puti cr                    # 16
        s Shape.size free
    end
    0
end
```

| Word | Effect |
|---|---|
| `S.f@`, `S.f!` | a pointer, a kind: the cell, of the field's kind |
| `S.f.addr` | `[* \| s:S] -> [* \| addr:ptr]`: the field's address (of an embedded struct, a pointer to that struct); any field has it |
| `S.f.size`, `S.f.offset` | the size of the whole field, its offset |
| `S.f.count` | an array's COUNT |
| `S.pos.x@`, `S.pos.x!`, `S.pos.x.addr`, ... | every word of a field of an embedded struct, at the two offsets together, at any depth |
| `S.tags@[]`, `S.tags![]` | `[*, s:S \| i:int] -> [* \| v:any]`, `[*, s:S, i:int \| v:any] -> [*]`: element i of an array |
| `S.tags[]` | `[*, s:S \| i:int] -> [* \| addr:ptr]`: its address (an array of structs has this one only) |
| `S.[]` | `[*, a:S \| i:int] -> [* \| b:S]`: struct i of an array of S that starts at a (S's `.size` apart) |

`s 3 Shape.tags@[]` reads element 3, `s 3 9 Shape.tags![]` sets it to 9; no index is checked.
The `@` or `!` stands before the brackets: `Shape.tags[]@` is an error that says so.
A `[]` right after a word, with nothing in it, is a part of the word anywhere in a program
(`foo[]` is one token; `foo [ ]` and `foo[1]` are not).

[`relptr.sl`](stdlib.md#relative-pointers-relptrsl) adds fields that are relative pointers
(`field next rel Node`), for structs that are saved to a file as they are.

These words are made when the program uses them: a word of your own with such a name,
wherever it is defined, is the one called. They take and leave the kinds of the fields, so
the stack check tells a `Point` from a `Shape`, and `+` of two `f32` fields adds floats.

`l2s --emit-structs FILE` lists a program's structs, a line each, `struct NAME SIZE ALIGN
FORM`, and a line for each field, `field NAME.FIELD OFFSET SIZE COUNT TYPE` (SIZE of the
whole field, COUNT `-` when it is no array, `...` when its length is open, SIZE one
element's then).

### A whole struct at once (`lang/fill.sl`)

`T{ FIELD: VALUE ... }` takes the address of a `T`, or of memory for one, sets every field
and leaves the address:

```l2
import stdlib.sl
import str.sl
import hma.sl
import lang/fill.sl

struct Point field x i32 = 0 field y i32 = 0 end
struct Server
    field host str = "localhost"
    field port int = 80
    field at Point
    field limits int 2 = [ 10 20 ]
end

word main
    Server.size halloc Server{ port: 8000 80 +  at: Point{ x: 3 } } let s:Server in
        s.host@ puts
        s.port@ puti cr
        s.at.x@ puti cr
        s.at.addr Point{ y: s.port@ } drop  # any Point's address will do
        s.at.y@ puti cr
        s hfree
    end
    0
end
```

```output
localhost
8080
3
8080
```

- A VALUE is code that leaves the field's value, up to the next `FIELD:` or the `}`.
- `= VALUE` after a field's type in the declaration is what it gets where it is not named:
  one token, a `[ ... ]` or a `T{ ... }`. A field without one has to be named: one added to
  the struct later is not forgotten anywhere.
- A field that is a struct takes `T{ ... }`, or the address of a struct, which is copied. An
  array takes `[ ... ]` with a token or a `T{ ... }` for each element, or 0 for all zeros.
- A `cunion` takes one of its fields; the bytes after that are 0. An array of open length is
  not set.

### A struct's fields as locals: `let { x y }:T in`

The other way round, also of `lang/fill.sl`: among a `let`'s names `{ FIELD ... }:T` takes the
address of a `T`, and each field named is a local.

```l2
import stdlib.sl
import str.sl
import lang/fill.sl

struct Point field x i32 field y i32 end
struct Server
    field host str = "localhost"
    field port int = 80
    field at Point
end
const HOME Server{ at: Point{ x: 3  y: 4 } }

[*, a:Point | b:Point] -> [* | distance:int]
word apart
    let { x y }:Point { x: x2  y: y2 }:Point in
        x x2 - abs y y2 - abs +
    end
end

word main
    HOME let { host port at }:Server in
        host puts
        port puti cr
        at.y@ puti cr
        at at apart puti cr
    end
    0
end
```

```output
localhost
80
4
0
```

- `x: across` gives the local another name.
- The locals are copies with the fields' types: `9 x!` sets the local and leaves the struct as it
  is. A field that is a struct or an array gives its address, so `9 at.y!` does write to it.
- The `{ ... }:T` may stand anywhere among the names and takes one value.

### Fixed data: `const NAME T{ ... }` and `const NAME [ ... ]`

With `lang/fill.sl` a `const` may be a struct or a list. It is made when the program is
compiled and lies in it: nothing is set up when the program starts and nothing is freed.
`NAME` leaves the address.

```l2
import stdlib.sl
import str.sl
import arr.sl
import lang/fill.sl

struct Page
    field path str
    field show ptr( -> )
end

[*] -> [*]
word front "the front page" puts end
[*] -> [*]
word help "the help" puts end

const DAYS [ 31 28 31 30 31 30 31 31 30 31 30 31 ]
const PAGES [
    Page{ path: "/"      show: &front }
    Page{ path: "/help"  show: &help }
]

word main
    DAYS 1 arr_get puti cr
    PAGES foreach let p:Page in
        p.path@ write_buf " " write_buf p.show@ call
    end end
    0
end
```

```output
28
/ the front page
/help the help
```

- The values are run by the compiler, so they may be any code it can run (`7 24 *`).
- A list is one of `arr.sl` (the number of elements, then a cell for each; a text takes two
  cells): `foreach`, `arr_len` and the other words for lists work with it. One of structs
  holds their addresses.
- A pointer in it may be 0, `&WORD`, a text's (`"abc" drop`; a 0 is after its bytes), a
  `T{ ... }`, a list or another such `const`. Any other address is one of the compiler's own
  memory, and an error.
- The data cannot be written to: a program that does ends with a segmentation fault. Copy it
  first.
- Compile-time code reads the same names.

### An array of open length at the end

A record is often a few fields and then as many elements as there are: a message and its
bytes, a table and its rows. The last field of a `struct` or `cstruct` is such an array with
`...` where its COUNT would be:

```l2
import stdlib.sl

struct Row field id i32 field size i64 end
struct Table
    field count i64
    field rows Row ...              # as many as there is room for
end

word main
    Table.size puti cr              # 8: without the rows
    3 Table.size_for puti cr        # 44: with 3 of them
    3 Table.size_for alloc as Table let t:Table in
        3 t.count!
        t.count@ for i in i t.rows[] let r:Row in i r.id! i 100 * r.size! end end
        2 t.rows[] Row.size@ puti cr
        t t.count@ Table.size_for free
    end
    0
end
```

```output
8
44
200
```

| Word | Effect |
|---|---|
| `S.size` | the size without the array |
| `S.size_for` | `[* \| n:int] -> [* \| bytes:any]`: the size with n elements, for `alloc`, `arena_alloc` and the like |
| `S.rows[]`, `S.rows@[]`, `S.rows![]`, `S.rows.addr`, `S.rows.offset` | as of any array |

The struct does not know how many there are: keep the number in a field, and copy or free
`n S.size_for` bytes, not `S.size`. For the same reason there is no `S.rows.count`,
`S.rows.size` or `S.[]`, and such a struct cannot be a field of another one, only its
address can (`S*`); each is an error that says so. `derive show` and `print_any` write the
array as `[...]`, the other `derive` words, `soa.sl` and `relptr.sl` refuse the struct.

In a `cstruct` it is C's flexible array member (`T rows[];`), at the same offset, with the
same `.size` and `.align`. `S.size_for` is C's `sizeof(struct S) + n * sizeof(T)`.
A COUNT of 0 gives the same layout and `S.size_for` too, without the errors: it may stand
anywhere and the struct may lie in another one, which C compilers allow as an extension.
`cimport` makes it of a header's `T rows[]`, because headers do that. In a `cstruct` you
write yourself take `...`.

## Globals

`stdlib/lang/gvars.sl` (not imported by `stdlib.sl`) defines `global NAME` and `global NAME:TYPE`, an 8-byte
variable, and `sized_global NAME BYTES`. Both start zeroed, at an address that is
a multiple of 8 (so either can hold a mutex of `threads.sl`). They are top-level
forms, and each defines these words:

| Word | Effect |
|---|---|
| `NAME` | `[*] -> [* \| addr:ptr]`: the variable's address |
| `NAME@` | `[*] -> [* \| v:any]`: its value, `NAME @` |
| `NAME!` | `[* \| v:any] -> [*]`: stores v in it (the first 8 bytes of a `sized_global`) |
| `NAME+!` | `[* \| n:int] -> [*]`: adds n to it |
| `NAME-!` | `[* \| n:int] -> [*]`: subtracts n from it |

`v NAME!` is `NAME v !`, and `n NAME+!` is `NAME n +!`, each one instruction
after the value. NAME can be any word name (`line-no`, `done?`, `café`): the
variable's data label is NAME made into a label as word labels are
(`line_2dno_global`). `NAME`, `NAME!` and `NAME+!` are definitions like any other,
so a global whose `NAME!` names an existing word replaces it (`global cell` would
replace core's `cell!`). `NAME@` and `NAME-!` are made only when they are used, and a word
of your own of such a name is the one that is called, before or after the global.

`global NAME:TYPE` says what the global holds, with a type as in an effect: `NAME@` gives one of that
type and `NAME!` takes one, so a wrong value is told, and a `let` name that is given
`NAME@` has the fields of its struct. `NAME+!` and `NAME-!` take an int. The type is one
cell: `int`, a struct, `List(Point)`, `ptr(int -> int)`; not a `str`, which is two. A global
starts as 0 whatever its type, and 0 may be stored in each; `|0` after the type says to who reads it that this
happens later too. Without a type `NAME@` is anything, and nothing is told.

```l2
import stdlib.sl
import lang/gvars.sl

struct Point
    field x int
    field y int
end

global here:Point
global on-move:ptr(int -> int)|0

[*] -> [* | code:int]
word main
    Point.size alloc here!
    here@ let p in 3 p.x! 4 p.y! end
    here@ Point.y@ puti cr
    on-move@ if "set" else "not set" end puts
    here@ Point.size free
    0
end
```

```output
4
not set
```

```l2
import stdlib.sl
import lang/gvars.sl

global counter

[*] -> [*]
word bump 1 counter+! end

word main
  bump bump bump
  counter@ puti cr
  10 counter!
  counter@ puti cr
  0
end
```

```output
3
10
```

## Enums (`lang/enum.sl`)

`stdlib/lang/enum.sl` (not imported by `stdlib.sl`) defines the top-level form

```
enum NAME MEMBER [VALUE] MEMBER [VALUE] ... end
```

Each member is a constant `NAME.MEMBER`; the first is 0 and each next one more than
the one before, and an integer after a member sets its value, the members after it
counting on from there: `enum Color red green 5 blue end` makes `Color.red` 0,
`Color.green` 5 and `Color.blue` 6. It also defines:

| Word | Effect |
|---|---|
| `NAME.count` | `[*] -> [* \| n:int]`: the number of members |
| `NAME.name` | `[* \| c:NAME] -> [* \| s:str]`: the member's name, a static string; `""` for a value that is no member's |

Members are identifiers (letters, digits and `_`, as `const` takes); a member twice,
two members of one value, an integer with no member before it, any other token, a
missing `end` (a word such as `word` before it) and a name already taken by an enum
are errors at the token (`ct-parser-error-raised`).

A `match` whose first clause names a member of an enum (`[Color.red]`) is checked:
when it has no `[_]` clause, the members no unguarded clause names are a warning at
its `end` ("match on Color (line 12) has no clause for blue and no [_] clause"). A
number, a character or a range (`[1..5]`) names the members with those values.

```l2
import stdlib.sl
import lang/enum.sl

enum Color red green 5 blue end

[* | c:Color] -> [* | bool]
word warm?
  match
    [Color.red] => 1
    [Color.green | Color.blue] => 0
  end
end

word main
  Color.green as int puti cr
  Color.blue Color.name puts
  Color.count puti cr
  Color.red warm? puti cr
  0
end
```

```output
5
blue
3
1
```

The generated words have [kinds](kinds.md): `Color.red` is a `Color`, `Color.name` takes
one, `Shape.rect` takes its fields' kinds and leaves a `Shape`.

The form records each type in `lang/ct_store.sl`'s store, for tools and the kinds:
`"enum.types"` lists the names, `"enum.type:NAME"` is a map (`form`, `name`,
`members`: maps of `name`, `full` and `value`), and `"enum.case:NAME.MEMBER"` names
the member's type.

## Bit sets (`bits`, `lang/enum.sl`)

```
bits NAME MEMBER [BIT] MEMBER [BIT] ... end
```

is an enum of bits: the members are 1, 2, 4 and on, and an integer after a member
sets its bit (a power of two up to 2^62), the members after it taking the next ones.
`bits Perm read write exec end` makes `Perm.read` 1, `Perm.write` 2 and `Perm.exec`
4. It also defines:

| Word | Effect |
|---|---|
| `NAME.all` | `[*] -> [* \| bits:any]`: every member's bit |
| `NAME.count` | `[*] -> [* \| n:int]`: the number of members |
| `NAME.bit` | `[* \| i:int] -> [*, bit:any, addr:ptr \| len:int]`: the i-th member's bit and name (0 and `""` past the last) |
| `NAME.name` | `[* \| p:NAME] -> [* \| s:str]`: the names of p's bits joined with `\|` (`read\|exec`), then any bits no member has as one hexadecimal number (`write\|0x108`); `0` for 0 |

`NAME.name` writes the text in a buffer of the type's (`NAME.name.buf`, a
`sized_global`), which its next call overwrites; copy it to keep it. `bor`, `band`
and `bxor` combine the bits; the record says they take two of the type and give one
(`ops` in `"enum.type:NAME"`), for the kinds. A bit not a power of two or past bit
62, a member past bit 62 and two members of one bit are errors, and the errors of
an enum's members.

```l2
import stdlib.sl
import lang/enum.sl

bits Perm read write exec end

word main
  Perm.read Perm.exec bor
  dup as int puti cr
  dup Perm.name puts
  Perm.write band 0 != puti cr
  Perm.all Perm.name puts
  Perm.all 8 bor Perm.write bxor Perm.name puts
  0
end
```

```output
5
read|exec
0
read|write|exec
read|exec|0x8
```

## Variants (`variant`, `lang/enum.sl`)

```
variant NAME case CASE FIELD ... case CASE FIELD ... end
```

defines a type whose value is one of several cases, each with its own fields. A
value is the address of a record: a cell with the case's tag (0 for the first case, 1
for the next), then a cell for each field. A field is `name` or `name:kind`, of a
kind that takes one cell (a `str` takes two: write a `ptr` and an `int`).
`variant Shape case circle r:int case rect w:int h:int end` defines:

| Word | Effect |
|---|---|
| `Shape.rect` | `[*, w:any \| h:any] -> [* \| s:any]`: a new record on the heap |
| `Shape.rect.at` | `[*, w:any, h:any \| ptr] -> [* \| ptr]`: the record written at ptr |
| `Shape.rect.w@`, `Shape.rect.w!` | `[* \| s:any] -> [* \| w:any]`, `[*, s:any \| w:any] -> [*]`: a field (the tag is not checked) |
| `Shape.rect.tag`, `Shape.rect.size` | the case's tag, and its record's bytes |
| `Shape.tag` | `[* \| s:any] -> [* \| tag:any]`: the tag of a value |
| `Shape.size`, `Shape.count` | the bytes of the largest case's record, and the number of cases |
| `Shape.free` | `[* \| s:any] -> [*]`: frees a record a constructor made (not the values its fields point to) |

On a `let` name with the variant's kind a field is `s.rect.w@` and `w s.rect.w!`, as a
struct's (see [`let` locals](locals.md#let-locals)): `let s:Shape in s.rect.w@ s.rect.h@ * end`.

A constructor allocates its own case's size; to write another case over a record,
give `.at` one of `Shape.size` bytes.

A `match` whose first clause names a case of a variant takes the value and goes by
its tag. `[Shape.rect w h] =>` binds all the case's fields, in their order, as `let`
locals of the clause (`_` skips one); `[Shape.rect] =>` binds none; `[Shape.circle |
Shape.dot] =>` takes several cases, without fields; `[_] =>` the rest, as the last
clause. A `when` guard is an error. Cases with no clause and no `[_]` are a warning,
as an enum's are, and a value of theirs does nothing.

```l2
import stdlib.sl
import lang/enum.sl

variant Shape
  case circle r:int
  case rect w:int h:int
  case dot
end

[* | s:Shape] -> [* | n:int]
word area
  match
    [Shape.circle r] => r r * 3 *
    [Shape.rect w h] => w h *
    [Shape.dot] => 0
  end
end

word main
  3 4 Shape.rect
  dup area puti cr
  dup 10 Shape.rect.w!
  dup area puti cr
  Shape.free
  0
end
```

```output
12
40
```

The record in the store has `form` `"variant"` and, for each case in `members`, its
`fields`: maps of `name` and `kind` (`""` when it has none).

An enum, a bit set or a variant declared in a `private` block, or with a name that starts
with `__`, is its file's own, so two files may each declare a type of one name, and
`import shapes.sl as P` gives `P.Shape`, matched as `[P.Shape.circle r] =>`. For this, and
for `import shapes.sl only Shape`, the declaration starts its line: at the line's first
column, or in a `private` block no further in than the block's first definition.

## Words made for a type (`lang/derive.sl`)

`derive` makes the text, equality, hash and JSON words of a type from its fields:

```l2
import stdlib.sl
import lang/enum.sl
import lang/derive.sl
import json.sl

enum Color red green blue end derive show json
struct Point field x i32 field y i32 field c Color end derive show eq hash json

word main
  Point.size alloc as Point 64 strbuf_new let p sb in
    3 p.x! -4 p.y! Color.blue p.c!
    sb p Point.show strbuf_str puts
    sb strbuf_free
    p Point.json let node in
      node json_to_str let text:str in text puts text str_free end
      node Point.from-json if let q in q p Point.eq puti cr q hfree end else drop end
      node json_free
    end
    p Point.size free
  end
  0
end
```

```output
Point(x: 3, y: -4, c: Color.blue)
{"x":3,"y":-4,"c":"blue"}
1
```

`derive NAME ... [for TYPE]` takes the names up to the end of its line and makes
their words for the type read last in the file, or for `TYPE`:

| Name | Word | Effect |
|---|---|---|
| `show` | `T.show` | `[*, sb:ptr \| v:T] -> [* \| sb:ptr]`: `v` appended to a `strbuf.sl` buffer: `Point(x: 1, y: 2)`, `Color.red`, `Perm.r\|Perm.w`, `Shape.rect(w: 3, h: 4)`, `[1, 2, 3]` for an array |
| `eq` | `T.eq` | `[*, a:T \| b:T] -> [* \| bool]`: every field equal; of a variant the case, then its fields |
| `hash` | `T.hash` | `[* \| v:T] -> [* \| hash:int]`: the same for equal values, never negative |
| `json` | `T.json` | `[* \| v:T] -> [* \| node:ptr]`: a `json.sl` node: an object of the fields, an enum's value by its name, a bit set as an array of names, a variant as `{"case":"rect","w":3,"h":4}` |
| | `T.from-json` | `[* \| node:ptr] -> [*, v:T \| ok:bool]`: and back; `0 0` when a field is missing, has another type or does not fit its type. A struct is on the heap (`hfree`) |
| | `T.from-json.at` | `[*, node:ptr \| p:T] -> [* \| ok:bool]`: fills the struct at `p` (structs only) |

`T` is a struct, a cstruct, an enum, a bits type, a variant or a kind made with `type`. A field
that is a struct, an enum, a bits type or a variant uses its type's word, which must
exist (`derive show for Vec`, or written by hand); one of another kind uses its
word when there is one, else what the kind is over. A pointer `T*` counts as its
address; JSON takes neither pointers nor bytes without a type (`field name 24`).
Doubles are compared as `f==` does. A record's address 0 is a value too:
`Point(nil)`, `null` in JSON.

The words are made once the program is read, so one the program defines itself is
kept, wherever it is (a note says so: `derive-kept`), and types may use each other
in any order. In an `eval` and in the REPL they are made at once. An error is
`derive-invalid`, at the name in the `derive` line. When `from-json` fails, the
variants it had made for the fields before are not freed.

`derive-register NAME WORD` adds a name. `WORD` is compile-time code
`[* | type:any] -> [* | text:any]`: it gets the type's map (as `ct-program-types` gives it; of a
kind `name`, `form` `"kind"` and `base`) and gives the source of the words it makes, or
`""`:

```l2
import stdlib.sl
import lang/derive.sl

word make-fields let t in
  "word " t "name" map-get drop string-append ".fields " string-append
  t "fields" map-get drop list-length int>string string-append " end" string-append
end end compile-only
derive-register fields make-fields

struct Pair field a field b end derive fields
word main Pair.fields puti cr 0 end
```

```output
2
```

## Types while the program runs (`lang/typeinfo.sl`)

A program knows nothing of its types once it is compiled. `type-info` keeps what you
ask for, as data the program (and other tools) can read:

```l2
import stdlib.sl
import lang/enum.sl
import lang/typeinfo.sl

enum Color red green blue end
struct Point field x i32 field y i32 field c Color end type-info

# A type's fields, a line each.
[* | T:TypeInfo] -> [*]
word fields
  let t in
    t type_len for i in
      t i type_member let m in
        m member_name write_buf " " write_buf m member_kind write_buf " at " write_buf m member_offset puti cr
      end
    end
  end
end

word main
  Point.size alloc as Point let p in
    3 p.x! -4 p.y! Color.blue p.c!
    p type-of Point print_any
    Color.green type-of Color print_any
    type-of Point fields
    "Point" type_find "y" type_member_find p swap 0 member_load puti cr
    p Point.size free
  end
  0
end
```

```output
Point(x: 3, y: -4, c: Color.blue)
Color.green
x i32 at 0
y i32 at 4
c Color at 8
-4
```

| Form or word | What it does |
|---|---|
| `type-info [NAME ...]` | the types named up to the line's end, or without a name the type read last, have type info, and so have the types their fields hold (`Color` above). A pointer (`Node*`) asks for nothing |
| `--type-info` | l2s's option: all types of the program's own files have it, without a line in the program |
| `type-of NAME` | the type's record, a `TypeInfo` |
| `type_find` | `[*, name:ptr \| len:int] -> [* \| T:TypeInfo]`: the type of a name known only now; 0 when it has no type info |
| `type_count`, `type_at` | all of them, by number |
| `print_any` | `[*, v:any \| T:TypeInfo] -> [*]`: the value (the address of a struct or a variant) as a line, written as `derive show` does |
| `show_any` | `[*, sb:ptr, v:any \| T:TypeInfo] -> [* \| sb:ptr]`: the same into a `strbuf.sl` buffer |
| `type_name`, `type_form`, `type_size`, `type_align`, `type_len` | of a type: its name, its form (`TF_STRUCT`, `TF_CSTRUCT`, `TF_CUNION`, `TF_ENUM`, `TF_BITS`, `TF_VARIANT`, `TF_CASE`), its bytes and alignment, how many members it has |
| `type_member`, `type_member_find`, `type_member_of` | a member (0: none) by number, by name, or by value (an enum's name, a variant's case by its tag) |
| `member_name`, `member_kind`, `member_type`, `member_what` | of a member: its name, its type as the source has it (`i32`, `Node*`), that type's record or 0, and what it holds (`TM_INT`, `TM_UINT`, `TM_FLOAT`, `TM_PTR`, `TM_TYPE`, `TM_STRUCT`, `TM_BYTES`) |
| `member_offset`, `member_size`, `member_count`, `member_value` | where a field is, its bytes (an element's), an array's length (-1: no array); an enum's value, a case's tag |
| `member_addr`, `member_load` | `[*, p, m \| i]`: the address or the value of a field of the struct at `p`; `i` is an array's element, else 0 |

A variant's members are its cases, and a case's fields are the members of its
`member_type`. A type is a struct, a cstruct, a cunion, an enum, a bits type or a
variant.

What is not asked for is not there. Without `type-info` and `--type-info` the program
is the same, byte for byte, as without the import (only `--debug` names the file). To use the table then is an error
(`type-info-invalid`), and so is `type-of` of a type that has no type info. The table takes about
30 bytes for each field and name, and the names' texts. In an `eval` and in the REPL the
table is made anew at each `type-info`.

### The table's format

The table is in the program's data, at the symbol `l2_type_info`. Its numbers are
little-endian. A *link* is an `i32`: the distance to what it names, from the start of the
record it is in; 0 is none. So the table needs no relocation and can be read from the file.
A name is its bytes and a NUL, with their count as a `u16` before them.

| Record | Fields |
|---|---|
| the table | `u32` magic `0x4954324c` (the bytes `L2TI`), `u32` version (1), `u32` the table's bytes, `u32` how many types, link to the list: a `u32` for each type, its distance from the table's start |
| a type, 24 bytes | `u32` form (1 struct, 2 cstruct, 3 cunion, 4 enum, 5 bits, 6 variant, 7 a variant's case), link to its name, `u32` size, `u32` alignment, `u32` how many members, `u32` 0; the members follow |
| a member, 32 bytes | link to its name, link to its kind's name, link to its type, `u32` what it holds (0 nothing, 1 a signed integer, 2 an unsigned one, 3 a float, 4 an address, 5 a value of its type, 6 a struct in place, 7 bytes), `i32` how many elements (-1: no array), `u32` the bytes of one, `i64` its offset, or its value |

`lang/typetable.sl` has the words that read a table at any address (`tt_count`, `tt_at`,
`tt_find`) or find it in a file's bytes (`tt_in_bytes`), those that build one while a program runs (`tt_new`, `tt_add`, `tt_member!`,
`tt_done`) and `type_show`, which shows a value with limits and with a word of yours that
reads the memory; `l2db` and the REPL use it.

## Templates (`lang/template.sl`)

A template is a set of definitions written once, for a type that is named later;
`make` compiles them for one:

```l2
import stdlib.sl
import lang/template.sl

template Stack(T)
  struct Stack field len i64 field cap i64 field data ptr end

  [* | cap:int] -> [* | s:Stack]
  word Stack.new
    Stack.size alloc as Stack let cap s in
      0 s.len! cap s.cap! cap 8 * alloc s.data! s
    end
  end

  # Puts v on top.
  [*, s:Stack | v:T] -> [*]
  word Stack.push
    let s:Stack v:T in
      s.len@ s.cap@ == if
        s.data@ s.cap@ 8 * s.cap@ 16 * realloc s.data! s.cap@ 2 * s.cap!
      end
      s.data@ s.len@ 8 * + v ! 1 s.len+!
    end
  end

  [* | s:Stack] -> [* | v:T]
  word Stack.pop let s:Stack in 1 s.len-! s.data@ s.len@ 8 * + @ as T end end

  [* | own s:Stack] -> [*]
  word Stack.free let s:Stack in s.data@ s.cap@ 8 * free s Stack.size free end end
end

struct Point field x i32 field y i32 end
make Points Stack(Point)
make Ints Stack(int)

[*] -> [* | code:int]
word main
  Point.size alloc as Point let p in 3 p.x! 7 p.y!
    2 Points.new let ps in ps p Points.push ps Points.pop Point.y@ puti cr ps Points.free end
    p Point.size free
  end
  2 Ints.new let is in 5 for i in is i Ints.push end is Ints.pop puti cr is Ints.free end
  0
end
```

```output
7
4
```

`template NAME(PARAM ...) [needs PARAM.WORD ...] DEFINITIONS end` keeps the
definitions and `make NEW NAME(ARGUMENT ...)` compiles them, both at the top level.
In the code and in the effects

- the template's name becomes the new one: `Stack`, `Stack.push`, `&Stack.push`,
  `s:Stack`, `Stack*`;
- a parameter becomes its argument: `T`, `v:T`, `T.size`, `&T.eq`, `T*`.

Strings stay as they are. The effect above a word gives each word made from it its kinds, so
`ps 5 as Fd Points.push` is an error. The comment above it is what the REPL's `:doc` and an
editor show for `Points.push`.

Everything a template defines has its name, `NAME` or `NAME.WORD`: a word called
otherwise would be defined again by each `make`, and is an error. The other words it
uses are those of the file the template is in, its private ones (`__x`) too, wherever
the `make` is. In a template there are definitions, `make`s among them (`make
Stack.Items Vec(T)`), but no `import`, `private` or `template`.

An argument is the name of a kind of one cell. A struct's is the address of one: a
`Points` holds addresses, and what they point to is the program's to keep and to free.
A field for one is a cell, `field v`: `field v T` has the struct itself in it when
`T` is one ([Fields of other types](#fields-of-other-types)), and is then no longer
one value to read. A `str` is two cells, so it cannot be an argument. A parameter the template uses only
as a number takes a number: `template Ring(T SIZE)`, `make Last Ring(int 16)`. An
argument is one name or number; for a container of containers, `make` the inner one
first and give its name.

### Words a template needs

`needs` names the words of its arguments a template calls:

```l2
import stdlib.sl
import lang/derive.sl
import lang/template.sl

template Pair(T) needs T.eq
  struct Pair field a field b end
  [* | p:Pair] -> [* | bool]
  word Pair.same? let p:Pair in p.a@ p.b@ T.eq end end
end

struct Point field x i32 field y i32 end derive eq
make Two Pair(Point)
make Ends Pair(int)

[*] -> [* | code:int]
word main
  Ends.size alloc as Ends let e in 5 e.a! 5 e.b! e Ends.same? puti cr e Ends.size free end
  0
end
```

```output
1
```

An argument without one is an error at the `make`, which says what is missing and how
to get it:

```
error[template-invalid]: template Pair needs Point.eq, which is not defined: `derive eq for Point` makes it (import lang/derive.sl), or define it (as int.eq [*, a:any | b:any] -> [* | bool])
```

A kind made with `type`, an `enum` or a `bits` type without a word of its own takes that of what it
is over. `lang/template.sl` has `int.eq`, `int.less` and `int.hash` (for any number), and
`ptr.eq` and `ptr.hash` (the same address); a program can define others, `ptr.less`
say. A word of the type's own must be defined before the `make` that would else take
the base's.

### Makes

A `make` with the same name, template and arguments as one before is accepted, in
another module too, so two modules can each make the `Ints` they use. The same name
for something else is an error. Words that are made and never called are not in the
program.

An error or a warning in a made word is shown where it is in the template, with a note
for the `make`; stack traces and debuggers show the template's lines, under the made
word's name. Errors of `template` and `make` themselves are `template-invalid`.
Templates work in the REPL, in `eval` and with `--live`.

[`containers.sl`](stdlib.md) has the usual ones: `Vec`,
`Queue`, `Map`, `StrMap`, `Set` and `PriorityQueue`. [`soa.sl`](stdlib.md#structs-of-arrays-soasl)
has `Soa`, which keeps an array of structs a field at a time.
