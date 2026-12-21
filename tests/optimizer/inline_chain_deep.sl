import stdlib.sl

# Copies of words nested more than 64 deep: inline words, each copying the
# one before it, and small words copied into their callers (the optimizer's
# inlining); built as at every level.

inline word i0 1 + end
inline word i1 i0 1 + end
inline word i2 i1 1 + end
inline word i3 i2 1 + end
inline word i4 i3 1 + end
inline word i5 i4 1 + end
inline word i6 i5 1 + end
inline word i7 i6 1 + end
inline word i8 i7 1 + end
inline word i9 i8 1 + end
inline word i10 i9 1 + end
inline word i11 i10 1 + end
inline word i12 i11 1 + end
inline word i13 i12 1 + end
inline word i14 i13 1 + end
inline word i15 i14 1 + end
inline word i16 i15 1 + end
inline word i17 i16 1 + end
inline word i18 i17 1 + end
inline word i19 i18 1 + end
inline word i20 i19 1 + end
inline word i21 i20 1 + end
inline word i22 i21 1 + end
inline word i23 i22 1 + end
inline word i24 i23 1 + end
inline word i25 i24 1 + end
inline word i26 i25 1 + end
inline word i27 i26 1 + end
inline word i28 i27 1 + end
inline word i29 i28 1 + end
inline word i30 i29 1 + end
inline word i31 i30 1 + end
inline word i32 i31 1 + end
inline word i33 i32 1 + end
inline word i34 i33 1 + end
inline word i35 i34 1 + end
inline word i36 i35 1 + end
inline word i37 i36 1 + end
inline word i38 i37 1 + end
inline word i39 i38 1 + end
inline word i40 i39 1 + end
inline word i41 i40 1 + end
inline word i42 i41 1 + end
inline word i43 i42 1 + end
inline word i44 i43 1 + end
inline word i45 i44 1 + end
inline word i46 i45 1 + end
inline word i47 i46 1 + end
inline word i48 i47 1 + end
inline word i49 i48 1 + end
inline word i50 i49 1 + end
inline word i51 i50 1 + end
inline word i52 i51 1 + end
inline word i53 i52 1 + end
inline word i54 i53 1 + end
inline word i55 i54 1 + end
inline word i56 i55 1 + end
inline word i57 i56 1 + end
inline word i58 i57 1 + end
inline word i59 i58 1 + end
inline word i60 i59 1 + end
inline word i61 i60 1 + end
inline word i62 i61 1 + end
inline word i63 i62 1 + end
inline word i64 i63 1 + end
inline word i65 i64 1 + end

word w0 2 + end
word w1 w0 2 + end
word w2 w1 2 + end
word w3 w2 2 + end
word w4 w3 2 + end
word w5 w4 2 + end
word w6 w5 2 + end
word w7 w6 2 + end
word w8 w7 2 + end
word w9 w8 2 + end
word w10 w9 2 + end
word w11 w10 2 + end
word w12 w11 2 + end
word w13 w12 2 + end
word w14 w13 2 + end
word w15 w14 2 + end
word w16 w15 2 + end
word w17 w16 2 + end
word w18 w17 2 + end
word w19 w18 2 + end
word w20 w19 2 + end
word w21 w20 2 + end
word w22 w21 2 + end
word w23 w22 2 + end
word w24 w23 2 + end
word w25 w24 2 + end
word w26 w25 2 + end
word w27 w26 2 + end
word w28 w27 2 + end
word w29 w28 2 + end
word w30 w29 2 + end
word w31 w30 2 + end
word w32 w31 2 + end
word w33 w32 2 + end
word w34 w33 2 + end
word w35 w34 2 + end
word w36 w35 2 + end
word w37 w36 2 + end
word w38 w37 2 + end
word w39 w38 2 + end
word w40 w39 2 + end
word w41 w40 2 + end
word w42 w41 2 + end
word w43 w42 2 + end
word w44 w43 2 + end
word w45 w44 2 + end
word w46 w45 2 + end
word w47 w46 2 + end
word w48 w47 2 + end
word w49 w48 2 + end
word w50 w49 2 + end
word w51 w50 2 + end
word w52 w51 2 + end
word w53 w52 2 + end
word w54 w53 2 + end
word w55 w54 2 + end
word w56 w55 2 + end
word w57 w56 2 + end
word w58 w57 2 + end
word w59 w58 2 + end
word w60 w59 2 + end
word w61 w60 2 + end
word w62 w61 2 + end
word w63 w62 2 + end
word w64 w63 2 + end
word w65 w64 2 + end

word main
    0 i65 puti cr
    0 w65 puti cr
    0
end
