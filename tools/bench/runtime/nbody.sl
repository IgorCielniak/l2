import stdlib.sl
import float.sl

# Five bodies under gravity, 2,000,000 steps: doubles loaded, combined and
# stored in nested loops; it prints the energy's bits (tools/bench/c/nbody.c
# is the same program in C).
const PI 3.141592653589793
const DAYS 365.24
const STEPS 2000000

struct Body
    field x float
    field y float
    field z float
    field vx float
    field vy float
    field vz float
    field mass float
end

# The velocities are given per day, the mass in suns.
[*, float, y:float, z:float, vx:float, vy:float, vz:float, mass:float | b:ptr] -> [*]
word body!
    let x y z vx vy vz mass b in
        b x Body.x! b y Body.y! b z Body.z!
        b vx DAYS f* Body.vx! b vy DAYS f* Body.vy! b vz DAYS f* Body.vz!
        b mass 4.0 PI f* PI f* f* Body.mass!
    end
end

[*, bodies:ptr | dt:float] -> [*]
word advance
    let bs dt in
        0 while dup 5 < do
            dup Body.size * bs +
            let a in
                dup 1 + while dup 5 < do
                    dup Body.size * bs +
                    let b in
                        a Body.x@ b Body.x@ f- a Body.y@ b Body.y@ f- a Body.z@ b Body.z@ f-
                        let dx dy dz in
                            dx dx f* dy dy f* f+ dz dz f* f+
                            let d2 in
                                dt d2 d2 fsqrt f* f/
                                let mag in
                                    b Body.mass@ mag f* a Body.mass@ mag f*
                                    let mb ma in
                                        a a Body.vx@ dx mb f* f- Body.vx!
                                        a a Body.vy@ dy mb f* f- Body.vy!
                                        a a Body.vz@ dz mb f* f- Body.vz!
                                        b b Body.vx@ dx ma f* f+ Body.vx!
                                        b b Body.vy@ dy ma f* f+ Body.vy!
                                        b b Body.vz@ dz ma f* f+ Body.vz!
                                    end
                                end
                            end
                        end
                    end
                    1 +
                end drop
            end
            1 +
        end drop
        0 while dup 5 < do
            dup Body.size * bs +
            let a in
                a a Body.x@ dt a Body.vx@ f* f+ Body.x!
                a a Body.y@ dt a Body.vy@ f* f+ Body.y!
                a a Body.z@ dt a Body.vz@ f* f+ Body.z!
            end
            1 +
        end drop
    end
end

[* | bodies:ptr] -> [* | e:float]
word energy
    let bs in
        0.0
        0 while dup 5 < do
            dup Body.size * bs +
            let i a in
                a Body.vx@ dup f* a Body.vy@ dup f* f+ a Body.vz@ dup f* f+ a Body.mass@ f* 0.5 f* f+
                i 1 + while dup 5 < do
                    dup Body.size * bs +
                    let b in
                        swap
                        a Body.mass@ b Body.mass@ f*
                        a Body.x@ b Body.x@ f- dup f*
                        a Body.y@ b Body.y@ f- dup f* f+
                        a Body.z@ b Body.z@ f- dup f* f+ fsqrt
                        f/ f- swap
                    end
                    1 +
                end drop
                i
            end
            1 +
        end drop
    end
end

# The sun's velocity against the others' momentum.
[* | bodies:ptr] -> [*]
word offset
    let bs in
        0.0 0.0 0.0
        0 while dup 5 < do
            dup Body.size * bs +
            let px py pz i b in
                px b Body.vx@ b Body.mass@ f* f+
                py b Body.vy@ b Body.mass@ f* f+
                pz b Body.vz@ b Body.mass@ f* f+
                i 1 +
            end
        end drop
        let px py pz in
            bs px fneg bs Body.mass@ f/ Body.vx!
            bs py fneg bs Body.mass@ f/ Body.vy!
            bs pz fneg bs Body.mass@ f/ Body.vz!
        end
    end
end

word main
    5 Body.size * alloc
    let bs in
        0.0 0.0 0.0 0.0 0.0 0.0 1.0 bs body!
        4.84143144246472090 -1.16032004402742839 -0.103622044471123109
        0.00166007664274403694 0.00769901118419740425 -0.0000690460016972063023 0.000954791938424326609
        bs Body.size + body!
        8.34336671824457987 4.12479856412430479 -0.403523417114321381
        -0.00276742510726411831 0.00499852801234917238 0.0000230417297573763929 0.000285885980666130812
        bs Body.size 2 * + body!
        12.8943695621391310 -15.1111514016986312 -0.223307578892655734
        0.00296460137564761618 0.00237847173959480950 -0.0000296589568540237556 0.0000436624404335156298
        bs Body.size 3 * + body!
        15.3796971148509165 -25.9193146099879641 0.179258772950371181
        0.00268067772490389322 0.00162824170038242295 -0.0000951592254519715870 0.0000515138902046611451
        bs Body.size 4 * + body!
        bs offset
        bs energy as int puti 32 putc
        STEPS for bs 0.01 advance end
        bs energy as int puti cr
        bs 5 Body.size * free
    end
    0
end
