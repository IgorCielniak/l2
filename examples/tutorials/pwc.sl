# pwc - counts lines, words and bytes of many files at once
#
#   pwc [-j N] FILE...        N threads (default: one for each CPU)
#
# Prints what `wc` prints, in the order of the arguments.  A file that
# cannot be read is reported, and the exit status is then 1.
#
# The program of docs/tutorials/threads.md.  main puts one Job for each file
# into a channel and closes it.  Each worker takes jobs until the channel is
# empty, and writes only to the jobs it took.  main waits for all of them,
# then prints.

import stdlib.sl
import str.sl
import dyn_arr.sl
import fs.sl
import fmt.sl
import errno.sl
import argparse.sl
import threads.sl
import gvars.sl

struct Job
  field path ptr
  field path_len 8
  field lines 8
  field words 8
  field bytes 8
  field err 8             # 0, or the negative errno of the read
end

global queue            # the channel of jobs

#count [*, job, text | text_len] -> [*]
# Fills in the job from the file's text.
word count
  0 0 0
  let job text:str lines words inside in
    text.len for i in
      text.ptr i + u8@
      let c in
        c 10 == if lines 1 + lines! end
        c is_space? if 0 inside!
        elif inside not if 1 inside! words 1 + words!
        end
      end
    end
    job lines Job.lines!
    job words Job.words!
    job text.len Job.bytes!
  end
end

#work [* | job] -> [*]
word work
  let job in
    job Job.path@ job Job.path_len@ file_read if
      let text:str in job text count text str_free end
    else
      nip job swap Job.err!
    end
  end
end

#worker [* | arg] -> [* | n]
# A thread: does jobs until there are no more.  How many it did.
word worker
  drop 0
  let n in
    begin
      queue @ chan_get not if drop n ret end
      let job in
        job work
        n 1 + n!
      end
    again
  end
end

#row [*, lines, words, bytes, name | name_len] -> [*]
word row "%7d %7d %7d %s\n" printf end

#report [* | jobs] -> [* | status]
# The files in order, then the total: 1 when one could not be read.
word report
  0 0 0 0
  let jobs lines words bytes bad in
    jobs da_foreach
      let job in
        job Job.err@ 0 < if
          job Job.path@ job Job.path_len@ job Job.err@ strerror "pwc: %s: %s\n" eprintf
          1 bad!
          continue
        end
        job Job.lines@ job Job.words@ job Job.bytes@ job Job.path@ job Job.path_len@ row
        job Job.lines@ lines + lines!
        job Job.words@ words + words!
        job Job.bytes@ bytes + bytes!
      end
    end
    lines words bytes "total" row
    bad
  end
end

#run-workers [* | n] -> [*]
# Starts n workers and waits until all of them are done.
word run-workers
  dup da_new
  let n threads in
    n for
      &worker 0 thread_spawn
      dup 0 < if strerror "cannot start a thread: %s\n" dief end
      threads swap da_push threads!
    end
    threads da_foreach dup thread_join drop thread_free end
    threads da_free
  end
end

#new-job [*, path | path_len] -> [* | job]
word new-job
  let path:str in
    Job.size alloc                    # (all fields 0)
    let job in path job swap Job.path_len! job swap Job.path! job end
  end
end

word main
  "pwc" "Counts lines, words and bytes of files, in parallel." ap_new
  "jobs" 'j' "how many threads" ap_option
  "file" "a file; more may follow" ap_positional
  let ap in
    ap ap_parse match
      [AP_OK] =>
      [AP_HELP] => 0 ret
      [_] => 2 ret
    end
    ap "jobs" cpu_count ap_get_int not if drop "bad number of threads" die end
    ap ap_pos_len da_new
    let n jobs in
      ap ap_pos_len for i in jobs ap i ap_pos new-job da_push jobs! end
      jobs da_len chan_new queue!
      jobs da_foreach queue @ swap chan_put drop end
      queue @ chan_close
      n 1 max jobs da_len min run-workers
      queue @ chan_free
      jobs report
      jobs da_free
      ap ap_free
    end
  end
end
