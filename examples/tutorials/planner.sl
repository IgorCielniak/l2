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
import gvars.sl

struct Task
  field name ptr
  field len 8
  field priority 8        # 0: not described yet
  field waits 8           # how many needs are not done
  field users ptr         # the ids of the tasks that need this one
end

global tasks
global ids

#task [* | id] -> [* | task]
word task tasks @ swap da_get end

#task-name [* | id] -> [*, addr | len]
word task-name task dup Task.name@ swap Task.len@ end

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

#add-need [*, id | need] -> [*]
# id cannot start before need is done.
word add-need
  let id need in
    need task let t in t t Task.users@ id da_push Task.users! end
    id task let t in t t Task.waits@ 1 + Task.waits! end
  end
end

#read-task [*, addr | len] -> [*]
# One line of the input.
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
          needs strlist_foreach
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

#stuck [*] -> [*]
# Prints the tasks that still wait.
word stuck
  "waiting for each other:" write_buf
  tasks @ da_foreach i in
    Task.waits@ 0 > if space i task-name write_buf end
  end
  cr
end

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
