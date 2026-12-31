# planner - prints tasks in an order that respects what each one needs
#
# Each line of the input is  NAME PRIORITY : NEEDS...  where NEEDS are the
# names of tasks that must be done first.  Of the tasks that can start, the
# one with the smallest priority number comes first.  Tasks that wait for
# each other are reported, and the exit status is then 1.
#
# The program of docs/tutorials/containers.md.  Its containers:
#
#   tasks    a dyn_arr of Task records: a task's index is its id
#   ids      an smap from a task's name to its id
#   users    in each task, a dyn_arr of the ids of the tasks that need it
#   seen     a set of ids: the needs of a line, each counted once
#   ready    a priority queue of the tasks that can start
#
#   l2 run examples/tutorials/planner.sl < examples/tutorials/planner.stdin

import stdlib.sl
import str.sl
import fmt.sl
import bufio.sl
import dyn_arr.sl
import smap.sl
import set.sl
import pq.sl
import lang/gvars.sl

struct Task
  field name ptr
  field len
  field priority          # 0: not described yet
  field waits             # how many needs are not done
  field users ptr         # the ids of the tasks that need this one
end

global tasks
global ids

[* | id:int] -> [* | task:any]
word task tasks @ swap da_get end

[* | id:int] -> [*, addr:ptr | len:int]
word task-name task dup Task.name@ swap Task.len@ end

# The id of the name, a new one the first time it is seen.
[*, addr:ptr | len:int] -> [* | id:any]
word task-id
  let name:str in
    ids @ name smap_find if ret end
    drop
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

# id cannot start before need is done.
[*, id:int | need:int] -> [*]
word add-need
  let id need in
    need task let t in t t Task.users@ id da_push Task.users! end
    id task let t in t t Task.waits@ 1 + Task.waits! end
  end
end

# One line of the input.
[*, addr:ptr | len:int] -> [*]
word read-task
  ':' str_cut drop split_ws
  let head:str needs in
    head split_ws
    let parts in
      parts strlist_len 2 != if head "expected NAME PRIORITY: %s\n" dief end
      parts 0 strlist_get task-id
      parts 1 strlist_get parse_int not if head "bad priority: %s\n" dief end
      let id priority in
        id task priority Task.priority!
        8 iset_new
        let seen in
          needs foreach
            task-id
            let need in
              seen need iset_add nip if id need add-need end
            end
          end
          seen iset_free
        end
      end
      parts strlist_free
    end
    needs strlist_free
  end
end

# The task is done: those that waited only for it can start.
[*, ready:ptr | id:int] -> [* | ready:ptr]
word finish
  task Task.users@ as List foreach
    let user in
      user task
      let t in
        t t Task.waits@ 1 - Task.waits!
        t Task.waits@ 0 == if t Task.priority@ user pq_push end
      end
    end
  end
end

# Prints the tasks in order: how many there were.
[*] -> [* | done:any]
word plan
  0 pq_new
  let done ready in
    tasks @ as List foreach i in
      let t in
        t Task.waits@ 0 == if ready t Task.priority@ i pq_push drop end
      end
    end
    while ready pq_len 0 > do
      ready pq_pop
      let priority id in
        drop
        1 done+!
        done id task-name priority "%d. %s (priority %d)\n" printf
        ready id finish drop
      end
    end
    ready pq_free
    done
  end
end

# Prints the tasks that still wait.
[*] -> [*]
word stuck
  "waiting for each other:" write_buf
  tasks @ as List foreach i in
    Task.waits@ 0 > if space i task-name write_buf end
  end
  cr
end

# Gives back the records with what they point to, the array and the map.
[*] -> [*]
word free-tasks
  tasks @ as List foreach
    let t in
      t Task.name@ t Task.len@ str_free
      t Task.users@ da_free
      t Task.size free
    end
  end
  tasks @ da_free
  ids @ smap_free
end

word main
  16 da_new tasks!
  16 smap_new ids!
  defer free-tasks end
  0 4096 br_new
  let reader in
    while reader br_line do
      trim
      let line:str in
        line.len 0 == if continue end
        line "#" starts_with? if continue end
        line read-task
      end
    end
    2drop
    reader br_free
  end
  plan tasks @ da_len < if stuck 1 ret end
  0
end
