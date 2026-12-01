# L2 Floating Point Library (Double Precision)

# Arithmetic

#f+ [*, x1 | x2] -> [* | x3]
# x1 + x2 for doubles.
:asm f+ {
    movq xmm0, [r12]
    add r12, 8
    movq xmm1, [r12]
    addsd xmm1, xmm0
    movq [r12], xmm1
} ;

#f- [*, x1 | x2] -> [* | x3]
# x1 - x2 for doubles.
:asm f- {
    movq xmm0, [r12]
    add r12, 8
    movq xmm1, [r12]
    subsd xmm1, xmm0
    movq [r12], xmm1
} ;

#f* [*, x1 | x2] -> [* | x3]
# x1 * x2 for doubles.
:asm f* {
    movq xmm0, [r12]
    add r12, 8
    movq xmm1, [r12]
    mulsd xmm1, xmm0
    movq [r12], xmm1
} ;

#f/ [*, x1 | x2] -> [* | x3]
# x1 / x2 for doubles.
:asm f/ {
    movq xmm0, [r12]
    add r12, 8
    movq xmm1, [r12]
    divsd xmm1, xmm0
    movq [r12], xmm1
} ;

#fneg [* | x] -> [* | -x]
# -x for a double (its sign bit flipped).
:asm fneg {
    movq xmm0, [r12]
    mov rax, 0x8000000000000000
    movq xmm1, rax
    xorpd xmm0, xmm1
    movq [r12], xmm0
} ;

# Comparison

#f== [*, x1 | x2] -> [* | flag]
# 1 if the double x1 == x2, else 0 (0 for a NaN).
:asm f== {
    movq xmm0, [r12]
    add r12, 8
    movq xmm1, [r12]
    ucomisd xmm0, xmm1
    mov rax, 0
    mov rcx, 0
    setz al
    setnp cl               ; unordered (a NaN) sets ZF and PF
    and rax, rcx
    mov [r12], rax
} ;

#f< [*, x1 | x2] -> [* | flag]
# 1 if the double x1 < x2, else 0 (0 for a NaN).
:asm f< {
    movq xmm0, [r12]      ; a
    add r12, 8
    movq xmm1, [r12]      ; b
    ucomisd xmm0, xmm1
    mov rax, 0
    seta al               ; Above (a > b) -> b < a
    mov [r12], rax
} ;

#f> [*, x1 | x2] -> [* | flag]
# 1 if the double x1 > x2, else 0 (0 for a NaN).
:asm f> {
    movq xmm0, [r12]      ; a
    add r12, 8
    movq xmm1, [r12]      ; b
    ucomisd xmm1, xmm0
    mov rax, 0
    seta al               ; b > a
    mov [r12], rax
} ;

# Conversion

#int>float [* | x] -> [* | xf]
# The integer x as a double (rounded when it needs more than 53 bits).
:asm int>float {
    cvtsi2sd xmm0, qword [r12]
    movq [r12], xmm0
} ;

#float>int [* | xf] -> [* | x]
# The double truncated toward zero to an integer.
:asm float>int {
    cvttsd2si rax, [r12]
    mov [r12], rax
} ;

# Output
# extern declarations are required for runtime linking
extern int printf(char* fmt, double x)
extern int fflush(void* stream)

#fput [* | xf] -> [*]
# Prints a double with printf's %f.
word fput
    "%f" drop swap printf drop
    0 fflush drop
end

#fputln [* | xf] -> [*]
# Prints a double with printf's %f, then a newline.
word fputln
    "%f\n" drop swap printf drop
    0 fflush drop
end