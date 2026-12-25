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

`da_push` (`[*, arr | x] -> [* | arr]`) adds at the end. When the array is full it
moves to a larger block, so keep the address that `da_push` returns:

```l2
import stdlib.sl
import dyn_arr.sl

word main
  2 da_new                          # room for 2 to start
  let list in
    6 for i in list i i * da_push list! end
    list da_len puti " numbers" puts
    list 3 da_get puti cr           # index 3
    list da_foreach puti 32 putc end cr
    list da_pop puti cr drop        # [* | arr] -> [*, arr | x]
    list 100 0 da_set               # [*, arr, x | i]
    list da_sort da_foreach puti 32 putc end cr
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
`da_get_or` (`[*, arr, i | default] -> [* | x]`) does, and gives the default when
the index is outside.

`da_foreach BODY end` runs the body with each element on the stack. A name before
`in` is the index: `list da_foreach i in ... end`.

## Records in an array

A task is more than one cell. The array holds pointers to records:

```l2
# docs:skip-check (a part of examples/tutorials/planner.sl)
struct Task
  field name ptr
  field len 8
  field priority 8        # 0: not described yet
  field waits 8           # how many needs are not done
  field users ptr         # the ids of the tasks that need this one
end
```

`struct` defines a word to read each field (`Task.waits@`) and one to write it
(`Task.waits!`, `[*, task | value] -> [*]`). The index of a task in the array is
its id. Other containers hold ids. An id stays right when the array moves, and
it is easy to print.

## Finding a task by name

A task may be needed before its own line comes. So the program makes the record
the first time it sees the name, and finds it by name later. `smap.sl` maps
strings to cells. `smap_get` is `[*, sm, key | key_len] -> [*, sm, value | found]`:

```l2
import stdlib.sl
import smap.sl

#show [*, key, key_len | value] -> [*]
word show puti " " write_buf puts end

word main
  16 smap_new
  "apples" 3 smap_set
  "pears" 5 smap_set
  "apples" smap_get puti " " write_buf puti cr    # found, then the value
  "plums" smap_get puti " " write_buf puti cr
  "pears" 1 smap_set                              # a new value
  dup smap_len puti " keys" puts
  dup q( show ) smap_each
  smap_free
  0
end
```

```output
1 3
0 0
2 keys
3 apples
1 pears
```

The map keeps its own copies of the keys. `smap_each` calls a quotation with each
entry, in no useful order.

This is the planner's lookup. When the name is new, the record is made and its
index is stored:

```l2
# docs:skip-check (a part of examples/tutorials/planner.sl)
#task-id [*, addr | len] -> [* | id]
# The id of the name, a new one the first time it is seen.
word task-id
  let name:str in
    ids @ name smap_get if nip ret end
    2drop
    Task.size alloc
    let t in
      name str_copy t swap Task.len! t swap Task.name!
      t 4 da_new Task.users!
      tasks @ t da_push tasks!
    end
    tasks @ da_len 1 -
    ids @ name 3 pick smap_set drop
  end
end
```

`hashmap.sl` is the same for integer keys. Counting is its typical use. A key
that is missing gives 0, so the first count needs no special case:

```l2
import stdlib.sl
import arr.sl
import hashmap.sl

#count-it [*, hm | x] -> [* | hm]
word count-it
  let x in x hm_get drop 1 + x swap hm_set end
end

word main
  [ 3 1 4 1 5 1 ]
  let numbers in
    16 hm_new
    numbers foreach count-it end
    1 hm_get drop puti " ones" puts
    7 hm_has? puti " sevens" puts
    hm_free
    numbers arr_free
  end
  0
end
```

```output
3 ones
0 sevens
```

## Seen it before: sets

A line may name the same need twice: `test 2 : build build`. It must count once,
or `test` would wait for ever. `iset_add` (`[*, set | x] -> [*, set | added]`) says
whether the number was new:

```l2
import stdlib.sl
import set.sl

word main
  8 iset_new
  5 iset_add puti 32 putc
  7 iset_add puti 32 putc
  5 iset_add puti cr            # it was there already
  dup iset_len puti cr
  iset_free

  8 sset_new                    # the same for strings
  "red" sset_add puti 32 putc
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
  while dup pq_len 0 > do
    pq_pop                      # [* | pq] -> [*, pq, priority | value]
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
#finish [*, ready | id] -> [* | ready]
# The task is done: those that waited only for it can start.
word finish
  task Task.users@ da_foreach
    let user in
      user task
      let t in
        t t Task.waits@ 1 - Task.waits!
        t Task.waits@ 0 == if t Task.priority@ user pq_push end
      end
    end
  end
end

#plan [*] -> [* | done]
# Prints the tasks in order: how many there were.
word plan
  0 pq_new
  let done ready in
    tasks @ da_foreach i in
      let t in
        t Task.waits@ 0 == if ready t Task.priority@ i pq_push drop end
      end
    end
    while ready pq_len 0 > do
      ready pq_pop
      let priority id in
        drop
        done 1 + done!
        done id task-name priority "%d. %s (priority %d)\n" printf
        ready id finish drop
      end
    end
    ready pq_free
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
#free-tasks [*] -> [*]
# Gives back the records with what they point to, the array and the map.
word free-tasks
  tasks @ da_foreach
    let t in
      t Task.name@ t Task.len@ str_free
      t Task.users@ da_free
      t Task.size free
    end
  end
  tasks @ da_free
  ids @ smap_free
end
```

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

`da_sort` sorts numbers. `da_sort_by` (`[*, arr | cmp] -> [* | arr]`) sorts by a
quotation that compares two elements: negative when the first goes first. `cmp`
(math.sl) compares two numbers this way:

```l2
import stdlib.sl
import dyn_arr.sl
import math.sl

struct Player
  field id 8
  field score 8
end

#player [*, id | score] -> [* | player]
word player
  Player.size alloc
  let id score p in p id Player.id! p score Player.score! p end
end

#higher-score [*, a | b] -> [* | n]
word higher-score Player.score@ swap Player.score@ cmp end

word main
  4 da_new
  1 30 player da_push 2 50 player da_push 3 40 player da_push
  q( higher-score ) da_sort_by
  dup da_foreach dup Player.id@ puti ": " write_buf Player.score@ puti cr end
  dup da_foreach Player.size free end         # the records, then the array
  da_free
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

#show [*, key | value] -> [*]
word show swap puti "=" write_buf puti 32 putc end

word main
  sm_new
  30 300 sm_set 10 100 sm_set 20 200 sm_set
  dup q( show ) sm_each cr
  dup 15 sm_lower sm_node_key puti cr       # the first key >= 15
  sm_free
  0
end
```

```output
10=100 20=200 30=300 
20
```

## Queues

A `deque.sl` queue takes and gives at both ends. Use `dq_push_back` with
`dq_pop_front` for first in, first out:

```l2
import stdlib.sl
import deque.sl

word main
  8 dq_new
  1 dq_push_back 2 dq_push_back 3 dq_push_back
  while dup dq_empty? not do dq_pop_front puti 32 putc end cr
  dq_free
  0
end
```

```output
1 2 3 
```

## Containers of one type

A `da_` array takes any cell, so a number pushed on an array of records is found when
the program runs, if at all. `containers.sl` has the containers as templates: `make`
gives one a name and the type it holds, and the compiler then knows what goes in and
what comes out.

```l2
import stdlib.sl
import containers.sl
import derive.sl

struct Point field x i32 field y i32 end derive eq hash

make Points Vec(Point)
make Labels Map(Point int)

#point [*, x | y] -> [* | p:Point]
word point let x y in Point.size alloc as Point let p in p x Point.x! p y Point.y! p end end end

word main
  2 Points.new 3 4 point Points.push 5 6 point Points.push
  8 Labels.new 3 4 point 40 Labels.set
  let ps names in
    ps Points.foreach Point.y@ puti 32 putc end cr
    names 3 4 point let key in
      key Labels.get if puti else drop "none" write_buf end cr drop
      key Point.size free
    end
    names q( drop Point.size free ) Labels.each names Labels.free
    ps Points.foreach Point.size free end ps Points.free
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
`Queue`, `StrMap`, `Set` and `PriorityQueue`. [structs.md](structs.md#templates-one-text-for-many-types)
shows how to write a template of your own.

## Exercises

1. Find the first number that comes twice in a list. Write `first-twice`
   (`[* | list] -> [*, x | found]`) for a `[ ... ]` list, with a set.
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

#first-twice [* | list] -> [*, x | found]
word first-twice
  8 iset_new
  let list seen in
    list foreach
      let x in
        seen x iset_add nip not if seen iset_free x 1 ret end
      end
    end
    seen iset_free
  end
  0 0
end

#group-by-length [* | sl] -> [*]
word group-by-length
  sm_new
  let words groups in
    words strlist_foreach i in
      nip
      let len in
        groups len sm_get not if drop 4 da_new end   # the group so far
        i da_push
        len swap sm_set drop
      end
    end
    groups sm_first
    while dup 0 != do
      dup sm_node_key puti ":" write_buf
      dup sm_node_value
      dup da_foreach space words swap strlist_get write_buf end cr
      da_free
      sm_node_next
    end
    drop
    groups sm_free
  end
end

word main
  [ 4 8 1 8 4 ] dup first-twice puti 32 putc puti cr arr_free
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
#rank [* | task] -> [* | n]
word rank
  dup Task.priority@ 1000 * swap Task.users@ da_len -
end
```

## Next steps

- [data.md](data.md): structs in depth, JSON, regular expressions, quotations.
- [memory.md](memory.md#containers-in-an-allocator): containers in an arena.
- [errors.md](errors.md): what to do when something fails.
