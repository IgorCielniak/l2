# Of l2s.sl, the compiler: the words' code made by several processes.
#
# Most of a -O3 build is the optimizer's work on one word after the other, and what it
# makes of a word depends on nothing but the program.  So where processors are free the
# process forks once the program is known: each child (the team) takes the words no other
# has taken, and writes their code into memory all of them share; the process that forked
# puts the code together in the order of the definitions (see team-merge in l2s_team_write.sl).
# What one word has to know of another (whether it takes its arguments in registers, see
# ir_plan_rounds) the team finds in rounds: each looks at its own words, all meet
# (team-meet), and each then reads what the others found.
#
# The program is the same whoever made which word: a round's findings count from the next
# round on, for a process that works alone too, and a word's labels have the word's number.
#
# A child that fails in any way (an error to be told, too) is the end of the team: the
# process that forked makes the code alone, and tells what there is to tell.
#
# L2_JOBS: how many processes (1: no team; not given: one for each free processor).

# What the team shares, before its tables.
struct Team
    field arrived int       # how many are at the meeting point
    field round int         # the meetings so far (a futex)
    field doubles int       # a word with a double was seen
end

const TEAM_MOST 8           # the most processes
const TEAM_TEXT 0x40000000  # the room for the code of each (only what is used is there)

var team-n                  # how many (0 or 1: no team)
var team-me                 # which of them this is, from 1 (0: the one that forked)
var team-mem:Team
var team-owner:ptr          # a byte for each definition: who has it (0: no one yet)
var team-slots:TeamSlot     # where the code of each slot is
var team-texts 64           # the memory for each one's code (TEAM_MOST addresses)

# The code of a slot: in whose memory and where, the blocks it has (see CodeBlock) after
# it there, and the places in it of the definition's label (Entry.label) and of a register
# entry wr_NAME (AsmDecl.wrat; -1: none).
struct TeamSlot
    field who int
    field at int
    field len int
    field blocks int
    field label int
    field wrat int
end

# Adds n to the 4 bytes at addr: what they were.
[*, addr:ptr:rdi | n:int:rax] -> [* | before:int:rax]
:asm team-add { lock xadd [rdi], eax }
;

# The byte at addr made who when it is 0.
[*, addr:ptr:rdi | who:int:rcx] -> [* | done:bool:rax]
:asm team-take {
    xor eax, eax
    lock cmpxchg [rdi], cl
    sete al
    movzx eax, al
}
;

[* | entry:Entry] -> [* | n:int]
word entry-number as int dict as int - Entry.size / end

# The definition is this process's to do: taken by it, now or before.
[* | entry:Entry] -> [* | bool]
word team-mine?
    team-n @ 2 < if drop 1 ret end
    entry-number team-owner@ + let at in
        at u8@ 0 == and-if at team-me @ team-take end if 1 ret end
        at u8@ team-me @ ==
    end
end

# Waits until all of the team are here.
[*] -> [*]
word team-meet
    team-n @ 2 < if ret end
    team-mem@ let t:Team in
        t.round.addr u32@ let round in
            t.arrived.addr 1 team-add 1 + team-n @ == if
                t.arrived.addr 0 u32!
                t.round.addr 1 team-add drop
                # (1: FUTEX_WAKE)
                t.round.addr 1 team-n @ 0 0 0 syscall.futex drop
            else
                # (0: FUTEX_WAIT; it may return early)
                while t.round.addr u32@ round == do t.round.addr 0 round 0 0 0 syscall.futex drop end
            end
        end
    end
end

# The processors the process may run on (sched_getaffinity; 1: unknown).
[*] -> [* | n:int]
word np-cpus
    128 halloc
    let m in
        m 128 0 fill-bytes
        0 128 m syscall.sched_getaffinity
        dup 1 < if drop m hfree 1 ret end
        0 0
        let nb c i in
            while i nb < do
                m i + u8@
                while dup do dup 1 band c+! 1 shr end drop
                1 i+!
            end
            m hfree
            c 1 max
        end
    end
end

# How many processors no one runs on or waits for now, beside this process's
# (/proc/loadavg's "running/all"; not there: as the processors say).
[*] -> [* | n:int]
word processors-free
    np-cpus 64 halloc
    let cpus buf in
        defer buf hfree end
        cpus 2 < if 0 ret end
        "/proc/loadavg\0" drop 0 0 syscall.open
        dup 0 < if drop cpus 1 - ret end
        dup buf 63 syscall.read swap syscall.close drop
        0 max let n in
            buf n '/' index_of_byte
            let slash in
                slash 0 < if cpus 1 - ret end
                slash
                while dup 0 > and-if dup 1 - buf + u8@ '0' >= end do 1 - end
                buf over + slash rot - parse_int not if drop 1 end
                cpus swap - 0 max
            end
        end
    end
end
