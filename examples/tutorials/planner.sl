# planner - prints tasks in an order that respects what each one needs
#
# Each line of the input is  NAME PRIORITY : NEEDS...  where NEEDS are the
# names of tasks that must be done first.  Of the tasks that can start, the
# one with the smallest priority number comes first.  Tasks that wait for
# each other are reported, and the exit status is then 1.
#
# The program of docs/tutorials/containers.md.  Its containers:
#
#   tasks    an array of Task records: a task's index is its id
#   ids      an smap from a task's name to its id
#   users    in each task, an array of the ids of the tasks that need it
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
import lang/fill.sl
import lang/gvars.sl

struct Task
  field name str
  field priority int = 0  # 0: not described yet
  field waits int = 0     # how many needs are not done
  field users List(int)   # the ids of the tasks that need this one
end

global tasks:List(Task)
global ids:Map(str int)

[*] -> [* | List(Task)]
word all-tasks tasks@ end

[* | id:int] -> [* | t:Task]
word task all-tasks swap da_get end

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

# id cannot start before need is done.
[*, id:int | need:int] -> [*]
word add-need
  let id need in
    need task let t in t.users@ id da_push t.users! end
    id task let t in 1 t.waits+! end
  end
end

# One line of the input.
[* | line:str] -> [*]
word read-task
  ':' str_cut drop split_ws
  let head:str needs in
    defer needs strlist_free end
    head split_ws let parts in
      defer parts strlist_free end
      parts strlist_len 2 != if head "expected NAME PRIORITY: %s\n" dief end
      parts 0 strlist_get task-id
      parts 1 strlist_get parse_int not if head "bad priority: %s\n" dief end
      let id priority in
        id task let t in priority t.priority! end
        8 iset_new let seen in
          defer seen iset_free end
          needs foreach
            task-id let need in
              seen need iset_add nip if id need add-need end
            end
          end
        end
      end
    end
  end
end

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

# Prints the tasks that still wait.
[*] -> [*]
word stuck
  "waiting for each other:" write_buf
  all-tasks foreach let t in
    t.waits@ 0 > if space t.name@ write_buf end
  end end
  cr
end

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

word main
  16 da_new tasks!
  16 smap_new ids!
  defer free-tasks end
  0 4096 br_new let reader in
    defer reader br_free end
    reader foreach trim let line:str in
      line.len 0 == if continue end
      line "#" starts_with? if continue end
      line read-task
    end end
  end
  plan tasks@ da_len < if stuck 1 ret end
  0
end
