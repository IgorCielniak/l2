# l2top_net - what each process sends and receives, for the system monitor
#
#   t top_net_open           # t.net_known@, or t.net_why@ says why not
#
# Linux keeps no such number, so two small BPF programs count (bpf_net.sl).  They are
# given to the kernel once, here, and each read of the Top looks at what they
# counted: p.send_rate@ and p.receive_rate@, which stay -1 (not known) without them.
# When this program ends, however it ends, they are gone.

import ./l2top.sl
import ./bpf_net.sl

# What each process had sent and received at the read before.
make NetHad Map(Pid NetUse)
global __net_had

#top_net_open [* | t:Top] -> [*]
# From now on the Top knows it, when the kernel lets us: that takes root, Linux
# 6.3, tracefs, and no process numbers of a container's own.
word top_net_open
    let t:Top in
        # (a copy of another machine's files)
        t.real@ not if ret end
        net_watch let err in
            err 0 < if err net_why t.net_why_len! t.net_why! ret end
        end
        1 t.net_known!
        __net_had 256 NetHad.new !
        t "programs' network" 1 q( top_net_read ) top_source
        # (counting begins now, not at the next read)
        t.sources@ TopSources.last t.now@ TopSource.last!
    end
end

#__net_grew [*, pid:Pid, sent:int | received:int] -> [*, sent:int | received:int]
# What came since the read before.
word __net_grew
    let pid sent received in
        __net_had @ as NetHad dup pid NetHad.find let had:NetUse known in
            known not if
                NetUse.size halloc as NetUse had! had NetUse.size memzero
                pid had NetHad.set
            end
            __net_had swap !
            sent had.sent@ - received had.received@ -
            sent had.sent! received had.received!
        end
    end
end

#__net_ended [* | pid:Pid] -> [*]
# Its number may be given again.
word __net_ended
    let pid in
        pid net_forget
        __net_had @ as NetHad dup pid NetHad.find if hfree else drop end
        pid NetHad.remove drop __net_had swap !
    end
end

#top_net_read [* | t:Top] -> [*]
word top_net_read
    let t:Top in
        t.procs@ ProcList.foreach let p:TopProc in 0 p.send_rate! 0 p.receive_rate! end end
        # (those that ended since the read before, also ones that no read saw)
        0 t.ended_send! 0 t.ended_receive!
        q( t | let pid sent received in
            t @ as Top let t:Top in
                t pid top_find let p:TopProc in
                    p if
                        pid sent received __net_grew
                        0 t.dt@ top_rate p.receive_rate! 0 t.dt@ top_rate p.send_rate!
                    elif pid net_there? not if
                        # (it may have sent until now)
                        pid pid net_use drop __net_grew
                        t.ended_receive@ + t.ended_receive! t.ended_send@ + t.ended_send!
                        pid __net_ended
                    end
                end
            end
        end )
        let q in q net_each q qfree end
        t.ended_send@ 0 t.dt@ top_rate t.ended_send! t.ended_receive@ 0 t.dt@ top_rate t.ended_receive!
        net_lost t.net_lost!
    end
end

#top_talkers [*, t:Top | n:int] -> [* | ps:ProcList]
# The n processes that send and receive the most now, the most first; those that
# do not are left out.
word top_talkers
    let t:Top n in
        n ProcList.new t.procs@ ProcList.foreach let p:TopProc in
            p.send_rate@ p.receive_rate@ + 0 > if p ProcList.push end
        end end
        q( let a:TopProc b:TopProc in b.send_rate@ b.receive_rate@ + a.send_rate@ a.receive_rate@ + - end )
        let ps q in ps q ProcList.sort_by q qfree end
        let ps in while ps ProcList.len n > do ps ProcList.pop drop ps! end ps end
    end
end
