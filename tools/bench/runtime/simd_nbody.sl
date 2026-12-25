import stdlib.sl
import float.sl
import simd.sl

# nbody.sl with x and y in one vector and z in another: vectors in the
# fields of a struct (tools/bench/c/simd_nbody.c is the same program in C).
const PI 3.141592653589793
const DAYS 365.24
const STEPS 2000000

struct Body
    field xy v2f
    field z v2f
    field vxy v2f
    field vz v2f
    field mass float
    field pad int
end

#body! [*, x:float, y:float, z:float, vx:float, vy:float, vz:float, mass:float | b:Body] -> [*]
# The velocities are given per day, the mass in suns.
word body!
    let x y z vx vy vz mass b:Body in
        x y v2f_make b.xy! z 0.0 v2f_make b.z!
        vx DAYS f* vy DAYS f* v2f_make b.vxy! vz DAYS f* 0.0 v2f_make b.vz!
        mass 4.0 PI f* PI f* f* b.mass!
    end
end

#advance [*, bs:ptr | dt:float] -> [*]
word advance
    dup v2f_splat 0
    let bs dt dt2:v2f i in
        while i 5 < do
            bs i Body.size * + i 1 +
            let a:Body j in
                while j 5 < do
                    bs j Body.size * +
                    let b:Body in
                        a.xy@ b.xy@ v2f- a.z@ b.z@ v2f-
                        let d:v2f e:v2f in
                            d d v2f* v2f_sum e e v2f* v2f_0 f+
                            let d2 in
                                dt d2 d2 fsqrt f* f/
                                let mag in
                                    b.mass@ mag f* v2f_splat a.mass@ mag f* v2f_splat
                                    let mb:v2f ma:v2f in
                                        a.vxy@ d mb v2f* v2f- a.vxy!
                                        a.vz@ e mb v2f* v2f- a.vz!
                                        b.vxy@ d ma v2f* v2f+ b.vxy!
                                        b.vz@ e ma v2f* v2f+ b.vz!
                                    end
                                end
                            end
                        end
                    end
                    j 1 + j!
                end
            end
            i 1 + i!
        end
        0 i!
        while i 5 < do
            bs i Body.size * +
            let a:Body in
                a.xy@ dt2 a.vxy@ v2f* v2f+ a.xy!
                a.z@ dt2 a.vz@ v2f* v2f+ a.z!
            end
            i 1 + i!
        end
    end
end
noinline

#energy [* | bs:ptr] -> [* | e:float]
word energy
    0.0 0
    let bs e i in
        while i 5 < do
            bs i Body.size * + i 1 +
            let a:Body j in
                e a.vxy@ 2dup as v2f v2f* v2f_sum a.vz@ v2f_0 dup f* f+ a.mass@ f* 0.5 f* f+ e!
                while j 5 < do
                    bs j Body.size * +
                    let b:Body in
                        a.xy@ b.xy@ v2f- a.z@ b.z@ v2f-
                        let d:v2f f:v2f in
                            e a.mass@ b.mass@ f* d d v2f* v2f_sum f f v2f* v2f_0 f+ fsqrt f/ f- e!
                        end
                    end
                    j 1 + j!
                end
            end
            i 1 + i!
        end
        e
    end
end

#offset [* | bs:ptr] -> [*]
# The sun's velocity against the others' momentum.
word offset
    v2f_zero v2f_zero 0
    let bs p:v2f q:v2f i in
        while i 5 < do
            bs i Body.size * +
            let b:Body in
                b.mass@ v2f_splat let m:v2f in p b.vxy@ m v2f* v2f+ p! q b.vz@ m v2f* v2f+ q! end
            end
            i 1 + i!
        end
        bs let b:Body in
            b.mass@ v2f_splat let m:v2f in p v2f_neg m v2f/ b.vxy! q v2f_neg m v2f/ b.vz! end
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
        bs energy as int puti cr
        STEPS for bs 0.01 advance end
        bs energy as int puti cr
        bs 5 Body.size * free
    end
    0
end
