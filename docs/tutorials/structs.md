# Structs, variants and derive

This tutorial builds `scene`. It reads the shapes of a picture as JSON, leaves out the ones
that are there twice, adds up their area and writes the picture as SVG. You will describe your
data once, as types, and let the compiler write the words that print it, compare it and turn it
into JSON and back.

The whole program is [examples/tutorials/scene.sl](../../examples/tutorials/scene.sl). It uses
`let` and `match` ([control_flow.md](control_flow.md)) and memory ([memory.md](memory.md)).

## A record

A *struct* is a piece of memory with named parts. Each field has a type. On a `let` name of
the struct's type, `v.x@` reads a field, `5 v.x!` sets it, `5 v.x+!` adds to it and `5 v.x-!`
subtracts from it:

```l2
import stdlib.sl

struct Vec
  field x i32
  field y i32
end

word main
  Vec.size alloc let v:Vec in
    defer v Vec.size free end
    3 v.x!  4 v.y!
    v.x@ v.y@ + puti cr
    10 v.x+!
    v.x@ puti cr
  end
  Vec.size puti cr
  0
end
```

```output
7
13
8
```

`v` is the record's address, one cell. `alloc` gives the memory, and `Vec.size` is the number
of bytes a `Vec` takes. Memory of `alloc` is zeroed, that of `halloc` or a pool holds old
bytes: set every field.

The type of a field is `int`, `bool`, `float` or `ptr`, each a cell of 8 bytes, or the name of
another type. Where a record shall be small, take `i8`, `u8`, `i16`, `u16`, `i32`, `u32` or
`f32`. With `str.sl` imported a field can be a text, `field name str`: 16 bytes, its address
and its length. The fields lie one after the other, with nothing in between. (When C reads the
record too, use `cstruct`: see [calling_c.md](calling_c.md).)

Without a `let` name, the same words have the struct's name. The address comes first, then
the value: `v Vec.x@` and `v 5 Vec.x!`.

### Try it: read two fields

<!-- exercise: area -->

`area` gets the address of a `Rect` and shall leave its width times its height.

```l2 start
import stdlib.sl

struct Rect
  field w i32
  field h i32
end

[* | r:Rect] -> [* | n:int]
word area
  let r:Rect in
    r.w@
  end
end
```

```l2 tests
import test.sl

test "3 wide and 4 high is 12"
  Rect.size alloc let r:Rect in
    3 r.w! 4 r.h!
    r area 12 assert=
    r Rect.size free
  end
end
```

<details>
<summary>Hints</summary>

1. `r.w@` reads the width. The height is read the same way.
2. First push both, then multiply them.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

struct Rect
  field w i32
  field h i32
end

[* | r:Rect] -> [* | n:int]
word area
  let r:Rect in
    r.w@ r.h@ *
  end
end
```

Worth keeping: `r.w@` reads a field of a local, and `x r.w!` writes it.

</details>

## All fields at once

With `lang/fill.sl` you write a whole struct in one go. `Vec{ x: 3  y: 4 }` takes an address,
sets each field and leaves the address. After a colon stands any code that leaves the value:

```l2
import stdlib.sl
import str.sl
import fmt.sl
import lang/fill.sl

struct Server
  field host str = "localhost"
  field port int = 80
  field workers int
end

word main
  Server.size halloc Server{ port: 8000 80 +  workers: 4 } let s:Server in
    defer s hfree end
    s.host@ s.port@ s.workers@ "%s:%d, %d workers\n" printf
  end
  0
end
```

```output
localhost:8080, 4 workers
```

A field may have a value in the struct, after `=`, for where it is not named. One without is
never forgotten: leave out `workers`, and the compiler says `'Server' needs workers too`.

The other way round, `let { x y }:Vec in` takes the address of a struct and makes locals of
its fields. And `const NAME Vec{ ... }` is a struct that is made by the compiler and lies in
the program: nothing allocates it, frees it or writes to it.

```l2
import stdlib.sl
import lang/fill.sl

struct Vec field x i32 field y i32 end

const START Vec{ x: 3  y: 4 }

[* | v:Vec] -> [* | n:int]
word distance
  let { x y }:Vec in x abs y abs + end
end

word main
  START distance puti cr
  0
end
```

```output
7
```

The locals are copies: `5 x!` changes the local, not the struct.

### Try it: one more than the last

<!-- exercise: next -->

`next-version` gets a `Version` and shall leave a new one on the heap, with the same `major`
and a `minor` that is one higher. Use `let { ... }` and `Version{ ... }`.

```l2 start
import stdlib.sl
import hma.sl
import lang/fill.sl

struct Version field major int field minor int end

[* | v:Version] -> [* | own next:Version]
word next-version
  let { major minor }:Version in
    Version.size halloc
  end
end
```

```l2 tests
import test.sl

const OLD Version{ major: 2  minor: 9 }

test "after 2.9 comes 2.10"
  OLD next-version let v:Version in
    v.major@ 2 assert=
    v.minor@ 10 assert=
    v hfree
  end
end
```

<details>
<summary>Hints</summary>

1. The memory is there and its address on the stack. `Version{ ... }` comes right after it.
2. Both fields have to be named: `major: major`, and for `minor` the code that adds one.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import hma.sl
import lang/fill.sl

struct Version field major int field minor int end

[* | v:Version] -> [* | own next:Version]
word next-version
  let { major minor }:Version in
    Version.size halloc Version{ major: major  minor: minor 1 + }
  end
end
```

Worth keeping: `T{ ... }` sets every field, and the compiler tells which one you forgot.

</details>

## Words for a type

A *method* is a word like any other. Give it the type's name and a dot, and the type as the
type of its input:

```l2
import stdlib.sl
import lang/fill.sl

struct Vec field x i32 field y i32 end

[*, x:int | y:int] -> [* | own v:Vec]
word Vec.new
  let x y in Vec.size alloc Vec{ x: x  y: y } end
end

# Moves v.
[*, v:Vec | by:Vec] -> [*]
word Vec.add
  let v:Vec by:Vec in
    by.x@ v.x+!
    by.y@ v.y+!
  end
end

[* | own v:Vec] -> [*]
word Vec.free Vec.size free end

word main
  10 20 Vec.new 1 2 Vec.new let place step in
    defer place Vec.free step Vec.free end
    3 for place step Vec.add end
    place.x@ puti ' ' putc place.y@ puti cr
  end
  0
end
```

```output
13 26
```

The dot is only a letter of the name. But the types are checked: a `Box` given to
`Vec.add` is an error. `place` and `step` need no type in the `let`, as the compiler knows
what `Vec.new` leaves.

### Try it: change a field

<!-- exercise: grow -->

`Rect.grow` shall make the rectangle wider and higher by the number it gets. It leaves
nothing: the record itself is changed.

```l2 start
import stdlib.sl

struct Rect field w i32 field h i32 end

[*, r:Rect | by:int] -> [*]
word Rect.grow
  let r:Rect by in
    # your code goes here
  end
end
```

```l2 tests
import test.sl

test "3 x 4 by 2 is 5 x 6"
  Rect.size alloc let r:Rect in
    3 r.w! 4 r.h!
    r 2 Rect.grow
    r.w@ 5 assert=
    r.h@ 6 assert=
    r Rect.size free
  end
end
```

<details>
<summary>Hints</summary>

1. A field of a `let` name can be added to, as the name itself can.
2. `by r.w+!` makes it wider. Then the same for the height.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

struct Rect field w i32 field h i32 end

[*, r:Rect | by:int] -> [*]
word Rect.grow
  let r:Rect by in
    by r.w+!
    by r.h+!
  end
end
```

Worth keeping: A word gets the address of a record, so what it changes stays changed.

</details>

### Try it: make one

<!-- exercise: make -->

`3 4 Rect.new` shall leave a new `Rect` that is 3 wide and 4 high. The memory is there
already, and has the name `r`.

```l2 start
import stdlib.sl

struct Rect field w i32 field h i32 end

[*, w:int | h:int] -> [* | r:Rect]
word Rect.new
  Rect.size alloc
  let w h r:Rect in
    r
  end
end
```

```l2 tests
import test.sl

test "its width and its height"
  3 4 Rect.new let r:Rect in
    r.w@ 3 assert=
    r.h@ 4 assert=
    r Rect.size free
  end
end

test "two of them are two"
  1 1 Rect.new 2 2 Rect.new let a:Rect b:Rect in
    a.w@ 1 assert=
    b.w@ 2 assert=
    a Rect.size free b Rect.size free
  end
end
```

<details>
<summary>Hints</summary>

1. The fields of new memory are not set. Set them before the word leaves the address.
2. `w` is the number the word got, `r.w!` the store into the field: `w r.w!`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

struct Rect field w i32 field h i32 end

[*, w:int | h:int] -> [* | r:Rect]
word Rect.new
  Rect.size alloc
  let w h r:Rect in
    w r.w! h r.h!
    r
  end
end
```

Worth keeping: `NAME.size alloc` is the memory for one record. Then set every field, one by
one or with `NAME{ ... }`.

</details>

## A struct in a struct

A field whose type is a struct holds the whole struct. The dots go on, `b.min.x@`:

```l2
import stdlib.sl
import lang/fill.sl

struct Vec field x i32 field y i32 end

struct Box
  field min Vec
  field max Vec
end

[* | v:Vec] -> [*]
word Vec.print let { x y }:Vec in x puti ' ' putc y puti cr end end

word main
  Box.size alloc Box{ min: Vec{ x: 10  y: 20 }  max: Vec{ x: 50  y: 80 } } let b in
    defer b Box.size free end
    b.max.x@ b.min.x@ - puti cr
    b.max.addr Vec.print
  end
  Box.size puti cr
  0
end
```

```output
40
50 80
16
```

`b.max.addr` is the address of the inner `Vec`. It is a `Vec` like any other, so `Vec.print`
takes it. There is no `b.max@`: a whole struct does not fit in a cell, and the compiler says
so.

A field `next Node*` is different. It holds only the address of a `Node`, one cell, and may be
0. Use it for lists and trees, where a record points to others.

### Try it: one dot more

<!-- exercise: wide -->

A `Box` has two corners, and each is a `Vec`. `Box.width` shall leave how wide the box is:
the x of `max` less the x of `min`. There is only the effect yet. Write the whole word.

```l2 start
import stdlib.sl

struct Vec field x i32 field y i32 end

struct Box
  field min Vec
  field max Vec
end

[* | b:Box] -> [* | n:int]
```

```l2 tests
import test.sl

test "from 10 to 50 it is 40"
  Box.size alloc let b:Box in
    10 b.min.x! 20 b.min.y! 50 b.max.x! 80 b.max.y!
    b Box.width 40 assert=
    b Box.size free
  end
end
```

<details>
<summary>Hints</summary>

1. Give the box a name: `let b:Box in`. Then `b.max.x@` reads one of the two numbers.
2. `A B -` is A - B, so `max` comes first and `min` second.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

struct Vec field x i32 field y i32 end

struct Box
  field min Vec
  field max Vec
end

[* | b:Box] -> [* | n:int]
word Box.width
  let b:Box in
    b.max.x@ b.min.x@ -
  end
end
```

Worth keeping: `b.max.x@` goes through a record inside a record, in one step.

</details>

## Arrays

A number after the type makes the field an array. `i p.f@[]` reads element `i`, `i v p.f![]` sets
it, and `i p.f[]` gives its address:

```l2
import stdlib.sl

struct Vec field x i32 field y i32 end

struct Path
  field count i64
  field weight u8 4
  field points Vec 4
end

word main
  Path.size alloc
  let p:Path in
    p.points.count p.count!
    p.count@ for i in
      i 10 i * p.weight![]
      i p.points[] let v:Vec in i v.x! i i * v.y! end
    end
    3 p.weight@[] puti cr
    3 p.points[] Vec.y@ puti cr
    p Path.size free
  end
  0
end
```

```output
30
9
```

`p.points.count` is the size you wrote in the struct, 4. No index is checked, so stay below it.

For an array of structs with no struct around it, `Vec.[]` finds an element:

```l2
import stdlib.sl

struct Vec field x i32 field y i32 end

const N 1000

word main
  N Vec.size * alloc as Vec
  let all in
    N for i in all i Vec.[] let v:Vec in i v.x! 1 v.y! end end
    0 N for i in all i Vec.[] Vec.x@ + end puti cr
    all N Vec.size * free
  end
  0
end
```

```output
499500
```

When you do not know the number before, use the growing arrays of
[containers.md](containers.md).

When you know it as soon as you make the struct, the last field can be an array of open
length: `...` stands where the number would be. The struct and its elements are then one
piece of memory:

```l2
import stdlib.sl

struct Name
  field len i64
  field bytes u8 ...
end

[* | text:str] -> [* | own n:Name]
word Name.new
  let text:str in
    text.len Name.size_for alloc let n:Name in
      text.len n.len!
      n.bytes.addr text memcpy 2drop
      n
    end
  end
end

word main
  "Ada" Name.new let n:Name in
    n.bytes.addr n.len@ write_buf cr
    0 n.bytes@[] puti cr
    n n.len@ Name.size_for free
  end
  0
end
```

```output
Ada
65
```

`Name.size` is the size without the array, here 8, and `3 Name.size_for` the size with 3
elements, 11. Nothing but your own field `len` says how many there are.

### Try it: the sum of an array

<!-- exercise: week -->

A `Week` holds the hours somebody worked on each of 7 days. `Week.sum` shall leave the
hours of the whole week.

```l2 start
import stdlib.sl

struct Week
  field hours i64 7
end

[* | w:Week] -> [* | n:int]
word Week.sum
  0 let w:Week sum in
    7 for i in
      # your code goes here
    end
    sum
  end
end
```

```l2 tests
import test.sl

test "1 + 2 + ... + 7 is 28"
  Week.size alloc let w:Week in
    7 for i in i i 1 + w.hours![] end
    w Week.sum 28 assert=
    w Week.size free
  end
end
```

<details>
<summary>Hints</summary>

1. The number of the element comes first, then the field with `@[]`.
2. `i w.hours@[]` leaves the hours of day i. Add them to `sum` with `sum+!`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

struct Week
  field hours i64 7
end

[* | w:Week] -> [* | n:int]
word Week.sum
  0 let w:Week sum in
    7 for i in
      i w.hours@[] sum+!
    end
    sum
  end
end
```

Worth keeping: In an array field, the index comes first: `i w.hours@[]`.

</details>

### Try it: a list with its numbers in it

<!-- exercise: nums -->

`Nums.new` shall make a `Nums` with room for `n` numbers, its `count` n and the numbers 1, 2,
3 and so on. The memory it takes now has no room for them.

```l2 start
import stdlib.sl

struct Nums
  field count i64
  field all i64 ...
end

[* | n:int] -> [* | p:Nums]
word Nums.new
  let n in
    Nums.size alloc as Nums
    let p:Nums in
      n p.count!
      # your code goes here
      p
    end
  end
end
```

```l2 tests
import test.sl

test "3 numbers"
  3 Nums.new let p:Nums in
    p.count@ 3 assert=
    0 p.all@[] 1 assert=
    2 p.all@[] 3 assert=
    p 3 Nums.size_for free
  end
end

test "1000 numbers"
  1000 Nums.new let p:Nums in
    999 p.all@[] 1000 assert=
    p 1000 Nums.size_for free
  end
end
```

<details>
<summary>Hints</summary>

1. `n Nums.size_for` is the size with n numbers.
2. `n for i in ... end` counts from 0. Number `i` is `i 1 +`, and `i 1 +` goes where
   `i v p.all![]` has the `v`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

struct Nums
  field count i64
  field all i64 ...
end

[* | n:int] -> [* | p:Nums]
word Nums.new
  let n in
    n Nums.size_for alloc as Nums
    let p:Nums in
      n p.count!
      n for i in i i 1 + p.all![] end
      p
    end
  end
end
```

Worth keeping: `S.size` never counts an array of open length. Take `n S.size_for`, also for
`free`.

</details>

## Variants: one of several shapes

A circle has a radius, and a rectangle has a size. A *variant* is a type with several cases, and
each case has its own fields:

```l2
import stdlib.sl
import lang/enum.sl

variant Shape
  case circle r:int
  case rect w:int h:int
  case dot
end

[* | s:Shape] -> [* | n:int]
word Shape.area
  match
    [Shape.circle r] => r r * 314 * 100 /
    [Shape.rect w h] => w h *
    [Shape.dot] => 0
  end
end

word main
  10 Shape.circle dup Shape.area puti cr Shape.free
  3 4 Shape.rect dup Shape.area puti cr Shape.free
  0
end
```

```output
314
12
```

`Shape.rect` makes a value: a new record with the case and its fields. `match` looks at the case
and gives the fields names. `_` skips one. You cannot read the radius of a rectangle by mistake,
because the name `r` is only there in the clause of the circle.

And you cannot forget a case. Without the clause for `dot`:

<!-- file: shapes.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import lang/enum.sl

variant Shape
  case circle r:int
  case rect w:int h:int
  case dot
end

[* | s:Shape] -> [* | n:int]
word Shape.area
  match
    [Shape.circle r] => r r * 314 * 100 /
    [Shape.rect w h] => w h *
  end
end

word main 3 4 Shape.rect Shape.area puti cr 0 end
```

```bash
l2s shapes.sl -o shapes
```

```text
warning[ct-warning-raised]: match on Shape (line 13) has no clause for dot and no [_] clause
  --> /home/you/shapes.sl:16:3
     |
  16 |   end
     |   ^^^

1 warning(s) emitted
[info] built shapes
```

A field of a case is one cell. To put a struct there, use its name as the type. The cell is
then the struct's address. This is the type of `scene`:

```l2
# docs:skip-check (a part of examples/tutorials/scene.sl)
variant Shape
  case circle at:Vec r:int
  case rect at:Vec size:Vec
end
derive show eq json
```

### Try it: one case more

<!-- exercise: square -->

Shapes got a new case, a square with one side. The compiler warns that `Shape.area` does
not know it. Add the clause.

```l2 start
import stdlib.sl
import lang/enum.sl

variant Shape
  case rect w:int h:int
  case square side:int
end

[* | s:Shape] -> [* | n:int]
word Shape.area
  match
    [Shape.rect w h] => w h *
  end
end
```

```l2 tests
import test.sl

test "a rectangle of 3 x 4 is 12"
  3 4 Shape.rect dup Shape.area 12 assert= Shape.free
end

test "a square of 5 is 25"
  5 Shape.square dup Shape.area 25 assert= Shape.free
end
```

<details>
<summary>Hints</summary>

1. A clause is `[CASE names] => code`. The square's case has one field, so it needs one
   name.
2. The area of a square is its side times itself, as r is used in the example of the
   circle.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/enum.sl

variant Shape
  case rect w:int h:int
  case square side:int
end

[* | s:Shape] -> [* | n:int]
word Shape.area
  match
    [Shape.rect w h] => w h *
    [Shape.square side] => side side *
  end
end
```

Worth keeping: A `match` over a variant without `[_]` lets the compiler tell you when a
case is new.

</details>

## derive: words you do not write

The last line above asks the compiler for words. `lang/derive.sl` reads the fields of a type
and makes them:

| `derive` | makes | Effect |
|---|---|---|
| `show` | `T.show` | `[*, sb:ptr \| v:T] -> [* \| sb:ptr]`: the value as text, added to a string buffer |
| `eq` | `T.eq` | `[*, a:T \| b:T] -> [* \| bool]`: whether all fields are equal |
| `hash` | `T.hash` | `[* \| v:T] -> [* \| n:int]`: a number, the same for equal values |
| `json` | `T.json` | `[* \| v:T] -> [* \| node:ptr]`: a node of `json.sl` |
| | `T.from-json` | `[* \| node:ptr] -> [*, v:T \| ok:bool]`: a new value; `ok` is 0 when the JSON does not fit |

`printf` has `%v` for a value with a `show` word. You do not name the type: the compiler knows
it.

```l2
import stdlib.sl
import lang/derive.sl
import lang/fill.sl
import fmt.sl

struct Vec field x i32 field y i32 end derive show eq hash
struct Box field min Vec field max Vec end derive show

const A Vec{ x: 3  y: 4 }
const B Vec{ x: 3  y: 4 }
const BOX Box{ min: Vec{ x: 0  y: 0 }  max: Vec{ x: 7  y: 9 } }

word main
  A "a is %v\n" printf
  A B == A B Vec.eq "same address: %d, same fields: %d\n" printf
  A Vec.hash B Vec.hash == puti cr
  BOX "%v\n" printf
  0
end
```

```output
a is Vec(x: 3, y: 4)
same address: 0, same fields: 1
1
Box(min: Vec(x: 0, y: 0), max: Vec(x: 7, y: 9))
```

`==` compares the addresses, and `Vec.eq` what is there. `Box.show` calls `Vec.show`, so `Vec`
needs its own `derive show`. When you want another text, write the word `Vec.show` yourself:
`derive` keeps yours.

`scene` finds the shapes that are there twice with `Shape.eq`:

```l2
# docs:skip-check (a part of examples/tutorials/scene.sl)
[*, shapes:List(Shape) | s:Shape] -> [* | bool]
word known?
  let shapes s in
    shapes foreach s Shape.eq if 1 ret end end
  end
  0
end
```

### Try it: the same point

<!-- exercise: same -->

`same?` shall say whether two points are at the same place. But it compares their
addresses, and two records never have the same one. Let `derive` make the right word.

```l2 start
import stdlib.sl
import lang/derive.sl

struct Point field x i32 field y i32 end

[*, a:Point | b:Point] -> [* | yes:bool]
word same?
  ==
end
```

```l2 tests
import test.sl

[*, x:int | y:int] -> [* | p:Point]
word point Point.size alloc let x y p:Point in x p.x! y p.y! p end end

test "3,4 and 3,4 are the same"
  3 4 point 3 4 point same? 1 assert=
end

test "3,4 and 4,3 are not"
  3 4 point 4 3 point same? 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `derive` stands after the `end` of the struct. Which of its names in the table compares
   the fields?
2. `derive eq` makes the word `Point.eq`. Use it in place of `==`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/derive.sl

struct Point field x i32 field y i32 end derive eq

[*, a:Point | b:Point] -> [* | yes:bool]
word same?
  Point.eq
end
```

Worth keeping: `==` compares addresses. `derive eq` makes the word that compares what is
in the records.

</details>

## JSON in and out

`derive json` works in both directions:

```l2
import stdlib.sl
import lang/derive.sl
import json.sl
import fmt.sl

struct Vec field x i32 field y i32 end derive show json

[* | text:str] -> [*]
word try-vec
  json_parse let node in
    defer node json_free end
    node Vec.from-json let v ok in
      ok if v "%v\n" printf v hfree else "no Vec" puts end
    end
  end
end

word main
  "{\"x\": 1, \"y\": 2}" try-vec
  "{\"x\": 1}" try-vec
  "{\"x\": 1, \"y\": \"two\"}" try-vec
  "{\"x\": 1, \"y\": 5000000000}" try-vec
  0
end
```

```output
Vec(x: 1, y: 2)
no Vec
no Vec
no Vec
```

The last number does not fit an `i32`. So after `from-json` you have a complete `Vec`, or nothing:
no other check of the fields' types is needed. A struct that `from-json` made is on the heap, and
`hfree` frees it.

A shape owns the `Vec`s its fields point to. `scene` frees them with the shape:

```l2
# docs:skip-check (a part of examples/tutorials/scene.sl)
# Frees the shape and the Vecs it points to.
[* | s:Shape] -> [*]
word Shape.release
  let s:Shape in
    s match
      [Shape.circle at _] => at hfree
      [Shape.rect at size] => at hfree size hfree
    end
    s Shape.free
  end
end
```

## The whole program

Here is `scene` with a good picture and some bad shapes in it:

```bash
cat examples/tutorials/scene.stdin
l2s examples/tutorials/scene.sl -o scene
./scene < examples/tutorials/scene.stdin > picture.svg || echo "exit status $?"
cat picture.svg
```

```text
[
  {"case": "rect", "at": {"x": 10, "y": 10}, "size": {"x": 80, "y": 40}},
  {"case": "circle", "at": {"x": 100, "y": 50}, "r": 20},
  {"case": "circle", "at": {"x": 100, "y": 50}, "r": 20},
  {"case": "circle", "at": {"x": 30, "y": 60}, "r": -5},
  {"case": "star", "at": {"x": 1, "y": 1}}
]
[info] built scene
scene: Shape.rect(at: Vec(x: 10, y: 10), size: Vec(x: 80, y: 40))
scene: Shape.circle(at: Vec(x: 100, y: 50), r: 20)
scene: Shape.circle(at: Vec(x: 100, y: 50), r: 20) is there twice
scene: Shape.circle(at: Vec(x: 30, y: 60), r: -5) has no size
scene: element 4 is no shape
scene: Box(min: Vec(x: 10, y: 10), max: Vec(x: 120, y: 70))
scene: area 4456
exit status 1
<svg xmlns="http://www.w3.org/2000/svg" viewBox="10 10 110 60">
  <rect x="10" y="10" width="80" height="40"/>
  <circle cx="100" cy="50" r="20"/>
</svg>
```

Look at `load` in the source: `%v` prints any shape there, whatever its case. When you add a case
to `Shape`, the compiler goes with you. `derive` makes its text, its JSON and its comparison, and
each `match` without a clause for it is a warning.

## A derive of your own

`derive` can learn new names. Say that your structs often go into CSV files. `derive csv` shall
make a word `T.csv` that adds the fields to a string buffer, with commas between them.

The word that makes it runs while the program is compiled. It gets the type as a map, with
`name` and the list `fields`, and leaves the source of the new word as a string. `any` in its
effect is a value of the compiler's, and `compile-only` keeps the word out of the program.
`derive-register` gives it a name:

```l2
import stdlib.sl
import lang/derive.sl
import lang/fill.sl
import strbuf.sl

[* | type:any] -> [* | text:any]
word csv-of
  let type in
    type "name" map-get drop
    let name in
      "word " name ".csv let sb v in sb " string-append string-append
      type "fields" map-get drop
      let fields in
        fields list-length for i in
          i 0 > if "\",\" strbuf_append " string-append end
          "v " name "." fields i list-get "name" map-get drop "@ strbuf_append_int "
          string-append string-append string-append string-append string-append
        end
      end
      "end end" string-append
    end
  end
end
compile-only

derive-register csv csv-of

struct Vec field x i32 field y i32 end derive csv
struct Sale field day i32 field count i32 field cents i64 end derive csv

const PLACE Vec{ x: 3  y: 4 }
const SALE Sale{ day: 12  count: 2  cents: 599 }

word main
  64 strbuf_new PLACE Vec.csv "\n" strbuf_append SALE Sale.csv let sb in
    sb strbuf_str puts
    sb strbuf_free
  end
  0
end
```

```output
3,4
12,2,599
```

For `Vec` it leaves this text, and the compiler reads it as if you had written it:

```
word Vec.csv let sb v in sb v Vec.x@ strbuf_append_int "," strbuf_append v Vec.y@ strbuf_append_int end end
```

A field's map has `type`, `kind`, `size` and `offset` too, so a better `csv-of` can put quotes
around strings and leave out what it does not know. `csv-of` runs in the compiler, where text is
one value and not an address and a length: [macros.md](macros.md) tells more about such code.

## Templates: one text for many types

`derive` makes a few known words for a type. For words of your own that are the same
for every type, write a template. This one keeps the largest value it was given:

```l2
import stdlib.sl
import lang/template.sl

template Best(T) needs T.less
  struct Best field any i64 field v end

  [*] -> [* | b:Best]
  word Best.new Best.size alloc as Best dup 0 Best.any! end

  # Keeps v when it is the largest so far.
  [*, b:Best | v:T] -> [*]
  word Best.see
    let b:Best v:T in
      b.any@ if b.v@ as T v T.less else 1 end if b v Best.v! b 1 Best.any! end
    end
  end

  [* | b:Best] -> [* | v:T]
  word Best.get Best.v@ as T end

  [* | b:Best] -> [*]
  word Best.free Best.size free end
end

struct Player field name 16 field score i64 end

[*, a:Player | b:Player] -> [* | bool]
word Player.less let a:Player b:Player in a.score@ b.score@ < end end

make Highest Best(int)
make Winner Best(Player)

[* | score:int] -> [* | p:Player]
word player let n in Player.size alloc as Player let p in p n Player.score! p end end end

word main
  Highest.new let h in h 3 Highest.see h 9 Highest.see h 5 Highest.see h Highest.get puti cr h Highest.free end
  Winner.new 20 player 70 player let w ann bob in
    w ann Winner.see w bob Winner.see
    w Winner.get Player.score@ puti cr
    w Winner.free ann Player.size free bob Player.size free
  end
  0
end
```

```output
9
70
```

`make Winner Best(Player)` compiles the template's definitions with `Winner` for `Best`
and `Player` for `T`: `Winner.see` calls `Player.less`. `int.less` comes with
`lang/template.sl`. The value is a cell, `field v`, as a `Player` is the address of one;
`as T` says what it is when it is read. A mistake in the template is shown at its line,
with the `make` that made the word. [The reference](../reference/types.md#templates-langtemplatesl)
has the rules.

## Common mistakes

- **`v x v.x!`**. On a `let` name the value alone comes before the store: `x v.x!`. The long
  form takes the address first: `v x Vec.x!`.
- **A `let` name of no known type.** In `let v in v.x@` the compiler has to know what `v` is,
  else `v.x@` is an unknown word. Write `let v:Vec in`, or give the word that made the value
  an effect with `v:Vec`.
- **A field read before it was set.** `halloc` and pools do not clear the memory. `Vec{ ... }`
  sets every field.
- **`free` for what `from-json` or a variant's constructor made.** Structs of `from-json` go to
  `hfree`, and variants to `Shape.free`.

## Exercises

1. Write `Box.has?`, `[*, b:Box, x:int | y:int] -> [* | bool]`. Is the edge inside?
2. Add a case `line from:Vec to:Vec` to `scene`. Compile, and follow the warnings.
3. Write `derive zero`, which makes `T.zero [* | v:T] -> [*]`. It sets every field to 0.

### Solutions

1. With the edge inside:

```l2
import stdlib.sl
import lang/fill.sl

struct Vec field x i32 field y i32 end
struct Box field min Vec field max Vec end

const PAGE Box{ min: Vec{ x: 0  y: 0 }  max: Vec{ x: 10  y: 5 } }

[*, b:Box, x:int | y:int] -> [* | bool]
word Box.has?
  let b:Box x y in
    x b.min.x@ >= x b.max.x@ <= and
    y b.min.y@ >= and y b.max.y@ <= and
  end
end

word main
  PAGE 10 5 Box.has? puti PAGE 11 5 Box.has? puti cr
  0
end
```

```output
10
```

2. The compiler names five words: `Shape.area` (a line has none: 0), `Shape.ok?`,
   `Shape.into-box` (its two ends), `Shape.print-svg`, and `Shape.release`, which frees both
   ends. `load` and `known?` need no change.

3. The text of the word is a store for each field:

```l2
import stdlib.sl
import lang/derive.sl

[* | type:any] -> [* | text:any]
word zero-of
  let type in
    type "name" map-get drop
    let name in
      "word " name ".zero let v in " string-append string-append
      type "fields" map-get drop
      let fields in
        fields list-length for i in
          "v 0 " name "." fields i list-get "name" map-get drop "! "
          string-append string-append string-append string-append string-append
        end
      end
      "end end" string-append
    end
  end
end
compile-only

derive-register zero zero-of

struct Vec field x i32 field y i32 end derive zero

word main
  Vec.size alloc
  let v:Vec in v Vec.zero v.x@ v.y@ + puti cr v Vec.size free end
  0
end
```

```output
0
```

## Next steps

- [containers.md](containers.md): growing arrays and maps of records.
- [macros.md](macros.md): more code that runs in the compiler.
- [calling_c.md](calling_c.md): `cstruct`, for records that C reads.
