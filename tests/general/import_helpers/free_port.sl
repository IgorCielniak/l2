# A port for a server of a test that has to be known before it starts.
import stdlib.sl
import net.sl

# One that nobody has, from `from` up; every process begins at another one.  They are to be
# below 32768: those above are given to connections of other tests meanwhile.
[* | from:int] -> [* | port:int]
word free_port
    getpid as int 10000 % + let port in
        1000 for
            INADDR_LOOPBACK port 1 tcp_listen let fd in
                fd 0 >= if fd as Fd close ignore port ret end
            end
            port 7 + port!
        end
        port
    end
end
