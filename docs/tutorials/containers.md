# Containers: arrays, maps, sets and queues

This tutorial builds `planner`. It reads tasks and what each one needs, and
prints an order in which to do them. It needs four containers: an array of the
tasks, a map from names to tasks, a set, and a priority queue of the tasks that
can start.

The whole program is
[examples/tutorials/planner.sl](../../examples/tutorials/planner.sl). Its text
handling is explained in [strings.md](strings.md).

## Which container

A container holds cells: numbers, or pointers to records and strings.

| Module | What it is | Good for |
|---|---|---|
| `arr.sl` | a fixed list, `[ 3 1 2 ]` | a list you know when you write it |
| `dyn_arr.sl` | an array that grows | things in order, reached by index |
| `hashmap.sl` | integer key to value | counting, looking up by id or pointer |
| `smap.sl` | string key to value | looking up by name |
| `sortedmap.sl` | a map in key order | ranges, printing in order |
| `set.sl` | integers (`iset_`) or strings (`sset_`) | "have I seen this?" |
| `pq.sl` | a priority queue | "what is next?" |
| `deque.sl` | a queue with two ends | first in, first out |
| `intern.sl` | string to a small id and back | giving names numbers |

They follow the same rules. `X_new` makes one; most take a size to start with, and
they all grow. `X_free` frees it. The words that change one take it and give it
back, so calls chain. A lookup in a map or a set leaves it on the stack, below the
result. `da_get`, `da_len` and the other `_len` words take the container.

## An array that grows

`da_push` (`[*, arr:List(a) | a] -> [* | arr:List(a)]`) adds at the end. `List(a)` is an array
whose elements are of the type `a`. When the array is full it moves to a larger block, so keep
the address that `da_push` leaves:

```l2
import stdlib.sl
import dyn_arr.sl

word main
  2 da_new                          # room for 2 to start
  let list in
    6 for i in list i i * da_push list! end
    list da_len puti " numbers" puts
    list 3 da_get puti cr           # index 3
    list foreach puti ' ' putc end cr
    list da_pop puti cr drop        # leaves the array and the element
    list 0 100 da_set_at            # index 0 is 100 now
    list da_sort foreach puti ' ' putc end cr
    list da_free
  end
  0
end
```

```output
6 numbers
9
0 1 4 9 16 25 
25
1 4 9 16 100 
```

The usual mistake is to forget the `list!`. The program then goes on with the
old block, which has been freed. `da_get` does not check the index either.
`da_get_or` (`[*, arr:List(a), i:int | default:a] -> [* | a]`) does, and gives the default when
the index is outside.

`foreach BODY end` runs the body with each element on the stack. A name before
`in` is the index: `list foreach i in ... end`.

`foreach` goes over every kind of list: these arrays, `[1 2 3]`, lists of strings, maps, sets
and queues, and the lines of a file. It knows which one it has from the type. A word that takes
a list says so in its effect, `[* | list:List(int)]`, and the compiler checks what goes in and
knows what comes out. Where the type is not known, say it: `list as List(int) foreach`.

## Say what is in it: `List(Person)`

To the program an array is cells, whatever they are. To you it is an array of people. Say
so, and the compiler keeps you to it:

```l2
import stdlib.sl
import str.sl
import dyn_arr.sl
import lang/fill.sl

struct Person
  field name str
  field age int
end

[*, name:str | age:int] -> [* | own p:Person]
word person
  let name:str age in Person.size alloc Person{ name: name  age: age } end
end

[* | people:List(Person)] -> [* | sum:int]
word ages
  0 swap foreach let p in p.age@ + end end
end

word main
  2 da_new as List(Person)
  "Ada" 36 person da_push
  "Bo" 7 person da_push
  let people in
    people foreach i in let p in i 1 + puti ". " write_buf p.name@ puts end end
    people 0 da_get let first in first.age@ puti cr end
    people ages puti cr
    people foreach Person.size free end
    people da_free
  end
  0
end
```

```output
1. Ada
2. Bo
36
43
```

The type is said once, where the array is made. From there the compiler knows that `p` and
`first` are a `Person`. And something else does not get in:

<!-- file: adopt.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import str.sl
import dyn_arr.sl

struct Person field name str field age int end
struct Dog field name str end

[*, people:List(Person) | d:Dog] -> [* | people:List(Person)]
word adopt da_push end

word main 0 end
```

```bash
l2s adopt.sl -o adopt
```

```text
error[warning-kinds]: 'da_push' puts a Dog where Person belongs
  --> /home/you/adopt.sl:10:12
     |
  10 | word adopt da_push end
     |            ^^^^^^^

1 error(s) emitted
```

A list of strings is a `List(str)`, a `[ 1 2 3 ]` list an `Arr(int)`, and a map says both of its
types: `Map(str int)` is a `smap` from names to numbers. The types cost nothing when the
program runs. A plain `List` is allowed too: then the compiler knows neither what goes in nor
what comes out. `List(any)` says that this is meant.

### Try it: the oldest

<!-- exercise: oldest -->

`oldest` shall leave the age of the oldest person in the list, and 0 for an empty list.

```l2 start
import stdlib.sl
import dyn_arr.sl

struct Person
  field id int
  field age int
end

[* | people:List(Person)] -> [* | age:int]
```

```l2 tests
import test.sl

[*, id:int | age:int] -> [* | p:Person]
word person
  let id age in
    Person.size alloc as Person
    let p:Person in id p.id! age p.age! p end
  end
end

[*, people:List(Person) | want:int] -> [*]
word oldest-is
  let people:List(Person) want in
    people oldest want assert=
    people foreach Person.size free end
    people da_free
  end
end

test "three people"
  4 da_new as List(Person) 1 36 person da_push 2 71 person da_push 3 7 person da_push
  71 oldest-is
end

test "nobody"
  4 da_new as List(Person) 0 oldest-is
end
```

<details>
<summary>Hints</summary>

1. Begin with a 0 below the list: `0 swap foreach ... end`. The body then has the best age so
   far and a `Person`.
2. `Person.age@` reads the age, and `max` keeps the larger of two numbers.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import dyn_arr.sl

struct Person
  field id int
  field age int
end

[* | people:List(Person)] -> [* | age:int]
word oldest
  0 swap foreach Person.age@ max end
end
```

Worth keeping: say `List(Person)` once in the effect, and every `foreach` and `da_get` in the word
knows it.

</details>

### Try it: the squares

<!-- exercise: squares -->

`squares` shall leave a new array with the first n squares: 0, 1, 4, 9 and so on. The array
is there, but empty.

```l2 start
import stdlib.sl
import dyn_arr.sl

[* | n:int] -> [* | own arr:List(int)]
word squares
  4 da_new
  let n arr in
    n for i in
      # your code goes here
    end
    arr
  end
end
```

```l2 tests
import test.sl

test "there are five of them"
  5 squares dup da_len 5 assert= da_free
end

test "the last one of five is 16"
  5 squares dup 4 0 da_get_or 16 assert= da_free
end

test "a hundred have room too"
  100 squares dup 99 0 da_get_or 9801 assert= da_free
end
```

<details>
<summary>Hints</summary>

1. `da_push` adds a value at the end of the array. The value is `i i *`.
2. The array may move when it grows, so keep the address that `da_push` leaves:
   `arr VALUE da_push arr!`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import dyn_arr.sl

[* | n:int] -> [* | own arr:List(int)]
word squares
  4 da_new
  let n arr in
    n for i in
      arr i i * da_push arr!
    end
    arr
  end
end
```

Worth keeping: `arr x da_push` may move the array, so keep what it leaves: `arr!`.

</details>

### Try it: the largest

<!-- exercise: largest -->

`largest` shall leave the largest number of an array that is not empty.
There is only the effect yet. Write the whole word.

```l2 start
import stdlib.sl
import dyn_arr.sl

[* | arr:List(int)] -> [* | int]
```

```l2 tests
import test.sl

test "of 3 9 4 it is 9"
  2 da_new 3 da_push 9 da_push 4 da_push
  dup largest 9 assert= da_free
end

test "numbers below zero"
  2 da_new -7 da_push -2 da_push -5 da_push
  dup largest -2 assert= da_free
end
```

<details>
<summary>Hints</summary>

1. Keep the best number so far in a local. It begins with the first element,
   `arr 0 da_get`. Then go over all of them.
2. In the body of `foreach` the element is on the stack. `max` leaves the larger of two
   numbers: `best max best!`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import dyn_arr.sl

[* | arr:List(int)] -> [* | int]
word largest
  dup 0 da_get
  let arr best in
    arr foreach
      best max best!
    end
    best
  end
end
```

Worth keeping: Begin with the first element, not with 0: all numbers may be below 0.

</details>

## Records in an array

A task is more than one cell. The array holds pointers to records:

```l2
# docs:skip-check (a part of examples/tutorials/planner.sl)
struct Task
  field name str
  field priority int = 0  # 0: not described yet
  field waits int = 0     # how many needs are not done
  field users List(int)   # the ids of the tasks that need this one
end
```

The index of a task in the array is its id. Other containers hold ids. An id stays right when
the array moves, and it is easy to print.

## Finding a task by name

A task may be needed before its own line comes. So the program makes the record
the first time it sees the name, and finds it by name later. `smap.sl` maps
strings to cells. `smap_find` is `[*, sm:Map(str v) | key:str] -> [*, value:v | found:bool]`:

```l2
import stdlib.sl
import smap.sl

word main
  16 smap_new "apples" 3 smap_set "pears" 5 smap_set let stock:Map(str int) in
    defer stock smap_free end
    stock "apples" smap_find if puti cr else drop "no apples" puts end
    stock "plums" smap_find if puti cr else drop "no plums" puts end
    stock "pears" 1 smap_set drop                   # a new value
    stock smap_len puti " keys" puts
    stock foreach let key:str count in count puti " " write_buf key puts end end
  end
  0
end
```

```output
3
no plums
2 keys
3 apples
1 pears
```

The map keeps its own copies of the keys. `foreach` goes over a map too: it gives the key
and the value of each entry, in no useful order.

This is the planner's lookup. When the name is new, the record is made and its
index is stored:

```l2
# docs:skip-check (a part of examples/tutorials/planner.sl)
# The id of the name, a new one the first time it is seen.
[* | name:str] -> [* | id:int]
word task-id
  let name:str in
    ids@ name smap_find if ret end
    drop
    all-tasks Task.size alloc Task{ name: name str_copy  users: 4 da_new } da_push tasks!
    all-tasks da_len 1 - let id in
      ids@ name id smap_set drop
      id
    end
  end
end
```

`all-tasks` leaves the array, which is in the global `tasks`.

`hashmap.sl` is the same for integer keys. Counting is its typical use. A key
that is missing gives 0, so the first count needs no special case:

```l2
import stdlib.sl
import arr.sl
import hashmap.sl

[*, counts:Map(int int) | x:int] -> [* | counts:Map(int int)]
word count-it
  let counts x in
    counts x  counts x hm_find drop 1 +  hm_set
  end
end

word main
  16 hm_new [ 3 1 4 1 5 1 ] let counts numbers in
    defer counts hm_free numbers arr_free end
    numbers foreach counts swap count-it counts! end
    counts 1 hm_find drop puti " ones" puts
    counts 7 hm_contains? puti " sevens" puts
  end
  0
end
```

```output
3 ones
0 sevens
```

### Try it: what does it cost

<!-- exercise: cost -->

`cost` looks up a name in a map from names to prices. It shall leave the price, and -1 for
a name the map does not have.

```l2 start
import stdlib.sl
import smap.sl

[*, prices:Map(str int) | name:str] -> [* | n:int]
word cost
  smap_find
  # now the stack is: price, found
  drop
end
```

```l2 tests
import test.sl

[*] -> [* | own prices:Map(str int)]
word shop 8 smap_new "tea" 3 smap_set "coffee" 5 smap_set end

test "coffee costs 5"
  shop dup "coffee" cost 5 assert= smap_free
end

test "there is no milk"
  shop dup "milk" cost -1 assert= smap_free
end
```

<details>
<summary>Hints</summary>

1. The flag on top says whether the name was there. The `drop` throws it away.
2. An `if` takes the flag: `not if drop -1 end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import smap.sl

[*, prices:Map(str int) | name:str] -> [* | n:int]
word cost
  smap_find
  # now the stack is: price, found
  not if drop -1 end
end
```

Worth keeping: A lookup leaves a value and whether it was found. Ask before you use the
value.

</details>

## Seen it before: sets

A line may name the same need twice: `test 2 : build build`. It must count once,
or `test` would wait for ever. `iset_add` (`[*, set:Set(a) | x:a] -> [*, set:Set(a) | added:bool]`)
says whether the number was new:

```l2
import stdlib.sl
import set.sl

word main
  8 iset_new
  5 iset_add puti ' ' putc
  7 iset_add puti ' ' putc
  5 iset_add puti cr            # it was there already
  dup iset_len puti cr
  iset_free

  8 sset_new                    # the same for strings
  "red" sset_add puti ' ' putc
  "red" sset_add puti cr
  sset_free
  0
end
```

```output
1 1 0
2
1 0
```

### Try it: how many different ones

<!-- exercise: different -->

`different` shall leave how many different numbers an array has. A set knows each number
only once.

```l2 start
import stdlib.sl
import dyn_arr.sl
import set.sl

[* | arr:List(int)] -> [* | n:int]
word different
  8 iset_new
  let arr seen in
    # put each element into the set
    seen iset_len
    seen iset_free
  end
end
```

```l2 tests
import test.sl

test "3 5 3 3 5 has two"
  4 da_new 3 da_push 5 da_push 3 da_push 3 da_push 5 da_push
  dup different 2 assert= da_free
end

test "an empty array has none"
  4 da_new dup different 0 assert= da_free
end
```

<details>
<summary>Hints</summary>

1. `arr foreach ... end` runs once for each element, with the element on the stack. The
   set has to be below it for `iset_add`.
2. `seen swap iset_add` puts it in. It leaves two cells, the set and whether the number was
   new. The loop needs neither: `2drop`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import dyn_arr.sl
import set.sl

[* | arr:List(int)] -> [* | n:int]
word different
  8 iset_new
  let arr seen in
    arr foreach
      seen swap iset_add 2drop
    end
    seen iset_len
    seen iset_free
  end
end
```

Worth keeping: A set answers "how many different ones" without a loop inside a loop.

</details>

## What is next: a priority queue

`pq.sl` keeps pairs of a priority and a value. `pq_pop` takes out the pair with the
smallest priority. Equal priorities come out in the order they went in:

```l2
import stdlib.sl
import pq.sl

word main
  pq_new
  5 100 pq_push
  1 200 pq_push
  5 300 pq_push
  while dup pq_len do
    pq_pop                      # leaves the queue, the priority and the value
    puti " (priority " write_buf puti ")" puts
  end
  pq_free
  0
end
```

```output
200 (priority 1)
100 (priority 5)
300 (priority 5)
```

The plan is a loop over this queue. At the start, every task that needs nothing
goes in. Then the program takes out the best one, prints it, and tells the tasks
that waited for it. A task that waits for nothing more goes into the queue:

```l2
# docs:skip-check (a part of examples/tutorials/planner.sl)
# The task is done: those that waited only for it can start.
[*, ready:PriorityQueue(int) | id:int] -> [* | ready:PriorityQueue(int)]
word finish
  task Task.users@ foreach
    let user in
      user task let t in
        1 t.waits-!
        t.waits@ 0 == if t.priority@ user pq_push end
      end
    end
  end
end

# Prints the tasks in order: how many there were.
[*] -> [* | done:int]
word plan
  0 pq_new let done ready in
    defer ready pq_free end
    all-tasks foreach id in
      let t in
        t.waits@ 0 == if ready t.priority@ id pq_push drop end
      end
    end
    while ready pq_len do
      ready pq_pop let priority id in
        drop
        1 done+!
        done id task Task.name@ priority "%d. %s (priority %d)\n" printf
        ready id finish drop
      end
    end
    done
  end
end
```

In `finish`, the queue stays on the stack below the loop. The loop keeps its
own state elsewhere, so the body can use the caller's cells. Unlike a `dyn_arr`,
the queue does not change its address when it grows.

An array frees only its own cells. The records it points to are the program's, with their
names and `users` arrays. `main` calls this word in a `defer`, right after it made the
containers, so it runs on every way out:

```l2
# docs:skip-check (a part of examples/tutorials/planner.sl)
# Gives back the records with what they point to, the array and the map.
[*] -> [*]
word free-tasks
  all-tasks foreach let t in
    t.name@ str_free
    t.users@ da_free
    t Task.size free
  end end
  tasks@ da_free
  ids@ smap_free
end
```

### Try it: the most urgent first

<!-- exercise: urgent -->

A hospital treats the most urgent patient first, 1 before 5. But this queue has the two
numbers of each patient the wrong way round. Look up what `pq_push` takes, and mend `arrive`.

```l2 start
import stdlib.sl
import pq.sl

[*, queue:ptr, patient:int | urgency:int] -> [* | queue:ptr]
word arrive
  pq_push
end

# Prints the next patient's number.
[* | queue:ptr] -> [* | queue:ptr]
word treat pq_pop puti cr drop end

word main
  pq_new
  101 3 arrive
  102 1 arrive
  103 5 arrive
  treat treat treat
  pq_free
  0
end
```

It shall print:

```output
102
101
103
```

<details>
<summary>Hints</summary>

1. In the example, `5 100 pq_push` puts in the value 100 with the priority 5. Which one of
   the two is on top?
2. The priority has to be below, and the value on top. One stack word turns them round.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import pq.sl

[*, queue:ptr, patient:int | urgency:int] -> [* | queue:ptr]
word arrive
  swap pq_push
end

# Prints the next patient's number.
[* | queue:ptr] -> [* | queue:ptr]
word treat pq_pop puti cr drop end

word main
  pq_new
  101 3 arrive
  102 1 arrive
  103 5 arrive
  treat treat treat
  pq_free
  0
end
```

Worth keeping: `pq_pop` gives the entry with the smallest number first.

</details>

## Run it

```bash
l2 run examples/tutorials/planner.sl < examples/tutorials/planner.stdin
```

```text
1. design (priority 1)
2. build (priority 1)
3. test (priority 2)
4. docs (priority 4)
5. announce-draft (priority 5)
6. ship (priority 9)
```

When tasks need each other, none of them gets into the queue. The number of tasks
printed is then too small, and `planner` lists the ones that still wait:

```bash
printf 'a 1 : b\nb 1 : a\nc 1 :\n' > circle.txt
l2 run examples/tutorials/planner.sl < circle.txt; echo "exit $?"
```

```text
1. c (priority 1)
waiting for each other: a b
exit 1
```

## Sorting

`da_sort` sorts numbers. `da_sort_by` sorts by code that compares two elements and leaves a
number: negative when the first one goes first. `q( ... )` is code as a value, here of a word
that compares two players. `cmp` (math.sl) compares two numbers this way:

```l2
import stdlib.sl
import dyn_arr.sl
import math.sl
import lang/fill.sl

struct Player
  field id int
  field score int
end

[*, id:int | score:int] -> [* | own p:Player]
word player
  let id score in Player.size alloc Player{ id: id  score: score } end
end

[*, a:Player | b:Player] -> [* | n:int]
word higher-score let a b in b.score@ a.score@ cmp end end

word main
  4 da_new as List(Player)
  1 30 player da_push 2 50 player da_push 3 40 player da_push
  q( higher-score ) da_sort_by let players in
    players foreach let p in p.id@ puti ": " write_buf p.score@ puti cr end end
    players foreach Player.size free end         # the records, then the array
    players da_free
  end
  0
end
```

```output
2: 50
3: 40
1: 30
```

A `sortedmap.sl` map is always in order. It can also answer "the first key from here
on":

```l2
import stdlib.sl
import sortedmap.sl

word main
  sm_new
  30 300 sm_set 10 100 sm_set 20 200 sm_set
  dup foreach let key value in key puti "=" write_buf value puti ' ' putc end end cr
  dup 15 sm_lower sm_node_key puti cr       # the first key >= 15
  sm_free
  0
end
```

```output
10=100 20=200 30=300 
20
```

### Try it: the shortest first

<!-- exercise: shortest -->

The songs shall be printed by length, the shortest first. `da_sort_by` is there, but its
word `shorter-first` says that all songs are equal.

```l2 start
import stdlib.sl
import dyn_arr.sl
import math.sl

struct Song
  field id
  field seconds
end

[*, id:int | seconds:int] -> [* | s:Song]
word song Song.size alloc let id seconds s:Song in id s.id! seconds s.seconds! s end end

# Below 0 when a comes first, above 0 when b does.
[*, a:Song | b:Song] -> [* | n:int]
word shorter-first
  let a:Song b:Song in
    0
  end
end

word main
  4 da_new 1 240 song da_push 2 95 song da_push 3 180 song da_push
  q( shorter-first ) da_sort_by
  dup foreach let s:Song in s.id@ puti ": " write_buf s.seconds@ puti cr end end
  dup foreach Song.size free end
  da_free
  0
end
```

It shall print:

```output
2: 95
3: 180
1: 240
```

<details>
<summary>Hints</summary>

1. Compare the two lengths, not the songs. `cmp` leaves a number of the right sign for two
   numbers.
2. `x y cmp` is below 0 when x is the smaller one. So the length of `a` comes first.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import dyn_arr.sl
import math.sl

struct Song
  field id
  field seconds
end

[*, id:int | seconds:int] -> [* | s:Song]
word song Song.size alloc let id seconds s:Song in id s.id! seconds s.seconds! s end end

# Below 0 when a comes first, above 0 when b does.
[*, a:Song | b:Song] -> [* | n:int]
word shorter-first
  let a:Song b:Song in
    a.seconds@ b.seconds@ cmp
  end
end

word main
  4 da_new 1 240 song da_push 2 95 song da_push 3 180 song da_push
  q( shorter-first ) da_sort_by
  dup foreach let s:Song in s.id@ puti ": " write_buf s.seconds@ puti cr end end
  dup foreach Song.size free end
  da_free
  0
end
```

Worth keeping: A comparison is a subtraction: `a - b` below 0 puts a first.

</details>

## Queues

A `deque.sl` queue takes and gives at both ends. Use `dq_push_back` with
`dq_pop_front` for first in, first out:

```l2
import stdlib.sl
import deque.sl

word main
  8 dq_new
  1 dq_push_back 2 dq_push_back 3 dq_push_back
  while dup dq_empty? not do dq_pop_front puti ' ' putc end cr
  dq_free
  0
end
```

```output
1 2 3 
```

### Try it: back to the end of the line

<!-- exercise: again -->

Players take turns: who has played goes to the back of the line. `turn` shall take the
player at the front, print the number, and put the player back at the end.

```l2 start
import stdlib.sl
import deque.sl

[* | line:ptr] -> [* | line:ptr]
word turn
  dq_pop_front
  puti cr
end

word main
  4 dq_new 1 dq_push_back 2 dq_push_back 3 dq_push_back
  turn turn turn turn
  dq_free
  0
end
```

It shall print:

```output
1
2
3
1
```

<details>
<summary>Hints</summary>

1. `puti` takes the number off the stack, but you need it once more.
2. After `dq_pop_front dup puti cr` the stack is the line and the number. That is just what
   `dq_push_back` takes.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import deque.sl

[* | line:ptr] -> [* | line:ptr]
word turn
  dq_pop_front
  dup puti cr
  dq_push_back
end

word main
  4 dq_new 1 dq_push_back 2 dq_push_back 3 dq_push_back
  turn turn turn turn
  dq_free
  0
end
```

Worth keeping: Take from the front, push at the back: that is a queue.

</details>

## A stack of your own

Last in, first out is a stack. For small ones with a known size `stack.sl` has something
simpler than an array: `stack NAME N` makes room for N cells, and words named after it.
`>NAME` puts a cell on it, `NAME>` takes the top one off, `NAME@` reads it, and `NAME.depth`
says how many there are:

```l2
import stdlib.sl
import lang/is.sl
import stack.sl

stack undo 100

word main
  1 >undo 2 >undo 3 >undo
  undo> puti cr
  undo@ puti cr
  undo.depth puti cr
  0
end
```

```output
3
2
2
```

It takes nothing from the heap, and each word is a few instructions. Its size is not looked at
in a normal build. With `--debug` the program stops and says so when the stack is full or empty.

### Try it: the brackets

<!-- exercise: balanced -->

`balanced?` shall tell whether each bracket of a text is closed by its own kind, in the right
order: "f(a[1])" is, "(]" and "((" are not. Every opening bracket goes on the stack `open`.
What a closing one has to do is missing.

```l2 start
import stdlib.sl
import lang/is.sl
import stack.sl

stack open 100

# The bracket that opens for a closing one, 0 for any other byte.
[* | c:int] -> [* | c:int]
word opener match [')'] => '(' [']'] => '[' ['}'] => '{' [_] => 0 end end

[* | text:str] -> [* | bool]
word balanced?
  open.clear
  let text:str in
    text.len for i in
      text.ptr i + u8@ let c in
        c is? ['(' | '[' | '{'] if c >open end
        c opener let want in
          # when want is not 0: it must be on top. Take it off, or leave 0.
        end
      end
    end
  end
  open.depth 0 ==
end
```

```l2 tests
import test.sl

test-each "balanced?" ( "f(a[1])" 1 ) ( "" 1 ) ( "{()[]}" 1 ) ( "(]" 0 ) ( "((" 0 ) ( ")" 0 ) ( "([)]" 0 )
  let text:str want in text balanced? want assert= end
end
```

<details>
<summary>Hints</summary>

1. Two things can be wrong: the stack is empty, or another bracket is on top. Ask for the first
   one first. In both cases `0 ret`.
2. In code:

   ```
   want if
     open.depth 0 == if 0 ret end
     open> want != if 0 ret end
   end
   ```

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/is.sl
import stack.sl

stack open 100

# The bracket that opens for a closing one, 0 for any other byte.
[* | c:int] -> [* | c:int]
word opener match [')'] => '(' [']'] => '[' ['}'] => '{' [_] => 0 end end

[* | text:str] -> [* | bool]
word balanced?
  open.clear
  let text:str in
    text.len for i in
      text.ptr i + u8@ let c in
        c is? ['(' | '[' | '{'] if c >open end
        c opener let want in
          want if
            open.depth 0 == if 0 ret end
            open> want != if 0 ret end
          end
        end
      end
    end
  end
  open.depth 0 ==
end
```

Worth keeping: what was opened last is closed first: that asks for a stack.

</details>

## Containers of one type

`List(Person)` and `Map(str int)` are enough for most programs. `containers.sl` goes one step
further. It has the containers as templates: `make` gives one a name and the type it holds, and
writes words for just that type. A map can then have a struct as its key.

```l2
import stdlib.sl
import containers.sl
import lang/derive.sl
import lang/fill.sl

struct Point field x i32 field y i32 end derive eq hash

make Points Vec(Point)
make Labels Map(Point int)

[*, x:int | y:int] -> [* | own p:Point]
word point let x y in Point.size alloc Point{ x: x  y: y } end end

word main
  2 Points.new 3 4 point Points.push 5 6 point Points.push
  8 Labels.new 3 4 point 40 Labels.set
  let ps names in
    ps foreach Point.y@ puti ' ' putc end cr
    names 3 4 point let key in
      key Labels.find if puti else drop "none" write_buf end cr
      key Point.size free
    end
    names foreach drop Point.size free end names Labels.free
    ps foreach Point.size free end ps Points.free
  end
  0
end
```

```output
4 6 
40
```

`Points.push`, `Points.get`, `Points.pop` ... take what `da_push`, `da_get` and
`da_pop` take, in the same order, and cost the same. `Labels` finds a point by what is
in it, not by its address: that is what `derive eq hash` is for. With

```l2
# docs:skip-check (it has a mistake on purpose)
    ps 7 as Labels Points.push drop
```

the compiler says ``'Points.push' takes x:Point, but gets a Labels``. The others are
`Queue`, `StrMap`, `Set` and `PriorityQueue`, and `foreach` goes over all of them.
[structs.md](structs.md#templates-one-text-for-many-types) shows how to write a template of
your own.

## `foreach` over a type of your own

A type of yours can be a list too. `each-with TYPE LEN GET` names two words: LEN leaves how many
elements a value has, and GET the one with an index.

```l2
import stdlib.sl
import lang/fill.sl
import lang/foreach.sl

# The numbers from one to another, both of them in it.
struct Span field from int field to int end

[* | s:Span] -> [* | n:int]
word Span.len let { from to }:Span in to from - 1 + 0 max end end

[*, s:Span | i:int] -> [* | n:int]
word Span.get let s i in s.from@ i + end end

each-with Span Span.len Span.get

const WEEKEND Span{ from: 6  to: 7 }

word main
  WEEKEND foreach puti ' ' putc end cr
  WEEKEND foreach i in i puti ": " write_buf puti cr end
  0
end
```

```output
6 7 
0: 6
1: 7
```

For a type without numbered places, a tree or a linked list, there are other ways to say how to
go on: see [the reference](../reference/control.md#a-type-of-your-own-each-with).

### Try it: a countdown

<!-- exercise: countdown -->

A `Countdown` has only its start: one from 3 is 3, 2, 1. Both words are there, but `foreach` does
not know them yet, and one of them counts in the wrong direction.

```l2 start
import stdlib.sl
import lang/fill.sl
import lang/foreach.sl

struct Countdown field start int end

[* | c:Countdown] -> [* | n:int]
word Countdown.len let c in c.start@ end end

[*, c:Countdown | i:int] -> [* | n:int]
word Countdown.get let c i in i 1 + end end

# say here how foreach goes over it
```

```l2 tests
import test.sl

const THREE Countdown{ start: 3 }
const ZERO Countdown{ start: 0 }

test "from 3 it is 3 2 1"
  capture-stdout ( THREE foreach puti end ) "321" assert-str=
end

test "from 0 there is nothing"
  capture-stdout ( ZERO foreach puti end ) "" assert-str=
end
```

<details>
<summary>Hints</summary>

1. The line for `foreach` is like the one of `Span`, with the names of this type.
2. Number 0 is the start itself, number 1 one less: `c.start@ i -`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/fill.sl
import lang/foreach.sl

struct Countdown field start int end

[* | c:Countdown] -> [* | n:int]
word Countdown.len let c in c.start@ end end

[*, c:Countdown | i:int] -> [* | n:int]
word Countdown.get let c i in c.start@ i - end end

each-with Countdown Countdown.len Countdown.get
```

Worth keeping: two words and a line `each-with`, and `foreach` goes over a type of yours.

</details>

## Exercises

1. Find the first number that comes twice in a list. Write `first-twice`
   (`[* | list:Arr(int)] -> [*, n:int | found:bool]`) for a `[ ... ]` list, with a set.
2. Write `group-by-length`: given a string list, print the strings grouped by
   their length, shortest first. Use a sorted map from a length to a `dyn_arr` of
   indexes.
3. `planner` prints the tasks of equal priority in the order they became ready.
   Make it prefer the task that the most others need.

### Solutions

1. and 2.:

```l2
import stdlib.sl
import arr.sl
import str.sl
import dyn_arr.sl
import set.sl
import sortedmap.sl

[* | list:Arr(int)] -> [*, n:int | found:bool]
word first-twice
  8 iset_new let list seen in
    defer seen iset_free end
    list foreach let x in
      seen x iset_add nip not if x 1 ret end
    end end
  end
  0 0
end

[* | sl:List(str)] -> [*]
word group-by-length
  sm_new
  let words groups in
    words foreach i in
      nip
      let len in
        groups dup len sm_find not if drop 4 da_new end   # the group so far
        i da_push
        len swap sm_set drop
      end
    end
    groups sm_first
    while dup 0 != do
      dup sm_node_key puti ":" write_buf
      dup sm_node_value
      dup as List(int) foreach space words swap strlist_get write_buf end cr
      da_free
      sm_node_next
    end
    drop
    groups sm_free
  end
end

word main
  [ 4 8 1 8 4 ] dup first-twice puti ' ' putc puti cr arr_free
  "to be or not to be that is" split_ws
  dup group-by-length strlist_free
  0
end
```

```output
1 8
2: to be or to be is
3: not
4: that
```

3. The queue compares one number. Put both facts into it: the priority counts more,
so it is multiplied, and the number of users is taken off. In `finish` and in
`plan`, the priority to push is:

```l2
# docs:skip-check (an addition to examples/tutorials/planner.sl)
[* | t:Task] -> [* | n:int]
word rank
  let t in t.priority@ 1000 * t.users@ da_len - end
end
```

## Next steps

- [data.md](data.md): regular expressions, quotations and JSON.
- [memory.md](memory.md#containers-in-an-allocator): containers in an arena.
- [errors.md](errors.md): what to do when something fails.
