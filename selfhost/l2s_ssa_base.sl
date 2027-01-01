# Maps, strings, and what the text of an :asm body says.

[* | text:ptr] -> [* | r:int]
word hash_str
    0
    let text hash in
        1469598103934665603 hash!
        while text u8@ sx8 do
            hash text 1 text+! u8@ sx8 255 band bxor hash!
            hash 1099511628211 * hash!
        end
        hash ret
    end
end
wrapping

[* | map:StrMap] -> [*]
word strmap_init
    let map:StrMap in
        0 map.keys!
        0 map.values!
        0 map.cap!
        0 map.len!
    end
end

[* | map:StrMap] -> [*]
word strmap_grow
    0 0 0 0 0 0 0
    let map:StrMap new_cap new_keys new_vals i i_2 hash idx in
        map.cap@ if map.cap@ 2 * else 128 end new_cap!
        new_cap 8 * c-xmalloc new_keys!
        new_cap 8 * c-xmalloc new_vals!
        0 i!
        while i new_cap u< do
            new_keys i 3 shl + 0 !
            new_vals i 3 shl + 0 !
            1 i+!
        end
        map.keys@ if
            0 i_2!
            while i_2 map.cap@ u< do
                map.keys@ i_2 3 shl + @ not if
                    1 i_2+! continue
                end
                map.keys@ i_2 3 shl + @ hash_str hash!
                hash new_cap 1 - band idx!
                while new_keys idx 3 shl + @ do
                    idx 1 + new_cap 1 - band idx!
                end
                new_keys idx 3 shl + map.keys@ i_2 3 shl + @ !
                new_vals idx 3 shl + map.values@ i_2 3 shl + @ !
                1 i_2+!
            end
        end
        map.keys@ c-free
        map.values@ c-free
        new_keys map.keys!
        new_vals map.values!
        new_cap map.cap!
    end
end

[*, a:ptr | b:ptr] -> [* | r:bool]
word strmap_key_eq
    let a b in
        while a u8@ sx8 and-if a u8@ sx8 b u8@ sx8 == end do
            1 a+!
            1 b+!
        end
        a u8@ sx8 b u8@ sx8 == ret
    end
end

[*, map:StrMap, key:ptr | value:any] -> [*]
word strmap_set
    0 0
    let map:StrMap key value hash idx in
        map.cap@ not or-if map.len@ 1 + 3 * map.cap@ 2 * u>= end if
            map strmap_grow
        end
        key hash_str hash!
        hash map.cap@ 1 - band idx!
        while map.keys@ idx 3 shl + @ do
            map.keys@ idx 3 shl + @ key strmap_key_eq if
                map.values@ idx 3 shl + value !
                ret
            end
            idx 1 + map.cap@ 1 - band idx!
        end
        map.keys@ idx 3 shl + key str_dup !
        map.values@ idx 3 shl + value !
        1 map.len+!
    end
end
wrapping

[*, map:StrMap | key:ptr] -> [* | r:ptr]
word strmap_get
    0 0 0
    let map:StrMap key hash idx start in
        map.cap@ not if
            0 ret
        end
        key hash_str hash!
        hash map.cap@ 1 - band idx!
        idx start!
        while map.keys@ idx 3 shl + @ do
            map.keys@ idx 3 shl + @ key strmap_key_eq if
                map.values@ idx 3 shl + @ ret
            end
            idx 1 + map.cap@ 1 - band idx!
            idx start == if
                break
            end
        end
        0 ret
    end
end
wrapping

[*, map:StrMap | key:ptr] -> [* | r:bool]
word strmap_has
    let map:StrMap key in
        map key strmap_get 0 != ret
    end
end

[* | map:StrMap] -> [*]
word strmap_free
    let map:StrMap in
        map.keys@ c-free
        map.values@ c-free
        0 map.keys!
        0 map.values!
        0 map.cap!
        0 map.len!
    end
end

[* | map:StrMap] -> [*]
word strmap_free_keys
    0
    let map:StrMap i in
        0 i!
        while map.keys@ and-if i map.cap@ u< end do
            map.keys@ i 3 shl + @ c-free
            1 i+!
        end
        map strmap_free
    end
end

[* | src:ptr] -> [* | r:ptr]
word str_dup
    0 0
    let src len out_ in
        src not if
            0 ret
        end
        src c-strlen len!
        len 1 + c-xmalloc out_!
        out_ src len 1 + c-memcpy drop
        out_ ret
    end
end

[*, s:ptr | n:int] -> [* | r:ptr]
word ct_strndup
    0
    let s n out_ in
        n 1 + c-xmalloc out_!
        out_ s n c-memcpy drop
        out_ n + 0 u8!
        out_ ret
    end
end

[*, b:CBuf, s:ptr | n:int] -> [*]
word cbuf_putn
    let b:CBuf s n in
        b.len@ n + 1 + b.cap@ u> if
            b.len@ n + 1 + 2 * b.cap!
            b.data@ b.cap@ c-xrealloc b.data!
        end
        b.data@ b.len@ + s n c-memcpy drop
        n b.len+!
        b.data@ b.len@ + 0 u8!
    end
end

[*, b:CBuf | s:ptr] -> [*]
word cbuf_puts
    let b:CBuf s in
        b s s c-strlen cbuf_putn
    end
end

[* | body:ptr] -> [* | r:ptr]
word asm_body_key
    0 0 0 0 0 0 0 0 0 0 0
    let body n out_ k p eol end_ semi stop line_start space ch in
        body c-strlen n!
        n 1 + c-xmalloc out_!
        0 k!
        body p!
        while p u8@ sx8 do
            p 10 c-strchr eol!
            eol if eol else p p c-strlen + end end_!
            p 59 end_ p - c-memchr semi!
            semi if semi else end_ end stop!
            k line_start!
            0 space!
            p ch!
            while ch stop u< do
                ch u8@ sx8 255 band c-isspace if
                    k line_start u> space!
                else
                    space if
                        out_ k 1 k+! + 32 u8!
                    end
                    0 space!
                    out_ k 1 k+! + ch u8@ sx8 u8!
                end
                1 ch+!
            end
            k line_start u> if
                out_ k 1 k+! + 10 u8!
            end
            eol if eol 1 + else end_ end p!
        end
        k and-if out_ k 1 - + u8@ sx8 10 == end if
            -1 k+!
        end
        out_ k + 0 u8!
        out_ ret
    end
end

[* | v:int] -> [* | r:bool]
word sc_imm32
    let v in
        v -2147483648 >= and-if v 2147483647 <= end ret
    end
end

[* | word_:Word] -> [* | r:int]
word sc_word_op
    let word_:Word in
        word_.asm_def@ not or-if word_.definition@ 0 != end or-if word_.asm_def@ AsmDefinition.body@ not end if
            -1 ret
        end
        word_.inline_def@ or-if word_.asm_def@ asm_inline_text_ok 0 != end not if
            -1 ret
        end
        word_.asm_def@ asm_def_info
        word_.asm_def@ AsmDefinition.info_sc_op@ ret
    end
end

# The vector's last number, taken off it.
[* | v:IntVec] -> [* | any]
word ir_vec_pop
    let v:IntVec in
        -1 v.len+!
        v.data@ v.len@ 3 shl + @
    end
end

struct TextNum              # a text and what it stands for (a table's row)
    field text ptr
    field num int
end

struct FoldBody
    field text ptr
    field a int
    field b int
end

[* | key:ptr] -> [* | r:int]
word sc_body_op
    0
    let key i in
        0 i!
        while i 864 16 u/ u< do
            sc_bodies i TextNum.[] TextNum.text@ key c-strcmp 0 == if
                sc_bodies i TextNum.[] TextNum.num@ ret
            end
            1 i+!
        end
        -1 ret
    end
end

[* | key:ptr] -> [* | r:int]
word fold_body_index
    0
    let key i in
        0 i!
        while i 960 24 u/ u< do
            fold_bodies i FoldBody.[] FoldBody.text@ key c-strcmp 0 == if
                i sx32 ret
            end
            1 i+!
        end
        -1 ret
    end
end

[*, d:int, multiplier:ptr | shift:ptr] -> [*]
word division_magic
    0 0 0 0 0 0 0 0
    let d multiplier shift two63 anc p q1 r1 q2 r2 delta in
        -9223372036854775808 two63!
        two63 1 - two63 d u% - anc!
        63 p!
        two63 anc u/ q1!
        two63 anc u% r1!
        two63 d u/ q2!
        two63 d u% r2!
        begin
            1 p+!
            q1 2 * q1!
            r1 2 * r1!
            r1 anc u>= if
                1 q1+!
                r1 anc - r1!
            end
            q2 2 * q2!
            r2 2 * r2!
            r2 d u>= if
                1 q2+!
                r2 d - r2!
            end
            d r2 - delta!
            q1 delta u< if 1 elif q1 delta == if r1 0 == else 0 end not if
                break
            end
        again
        multiplier q2 1 + !
        shift p 64 - !
    end
end
wrapping

[* | c:int] -> [* | r:bool]
word ao_label_char
    let c in
        c 255 band c-isalnum or-if c 95 == end or-if c 46 == end or-if c 36 == end or-if c 64 == end ret
    end
end

[* | name:ptr] -> [* | r:bool]
word ao_is_gpr64
    0
    let name i in
        name u8@ sx8 114 != if
            0 ret
        end
        0 i!
        while i 128 8 u/ u< do
            ao_is_gpr64__regs i 3 shl + @ 1 + u8@ sx8 name 1 + u8@ sx8 == and-if ao_is_gpr64__regs i 3 shl + @ name c-strcmp 0 == end if
                1 ret
            end
            1 i+!
        end
        0 ret
    end
end

struct AoFamily             # a register's names, by size
    field names ptr 5
end

[* | name:ptr] -> [* | r:ptr]
word ao_reg_family
    0 0 0 0 0 0
    let name c i k i_2 n rest in
        name u8@ sx8 255 band c-tolower sx8 c!
        c 114 != and-if c 101 != end and-if c 97 != end and-if c 98 != end and-if c 99 != end and-if c 100 != end and-if c 115 != end or-if name c-strlen 4 u> end if
            0 ret
        end
        0 i!
        while i 320 40 u/ u< do
            0 k!
            while k 5 < do
                ao_reg_family__fam i AoFamily.[] k AoFamily.names@[] and-if ao_reg_family__fam i AoFamily.[] k AoFamily.names@[] u8@ sx8 c == end and-if ao_reg_family__fam i AoFamily.[] k AoFamily.names@[] name c-strncasecmp_all 0 == end if
                    ao_reg_family__fam i AoFamily.[] 0 AoFamily.names@[] ret
                end
                1 k+!
            end
            1 i+!
        end
        0 i_2!
        while i_2 64 8 u/ u< do
            ao_reg_family__high i_2 3 shl + @ c-strlen n!
            name ao_reg_family__high i_2 3 shl + @ n c-strncasecmp 0 != if
                1 i_2+! continue
            end
            name n + rest!
            rest u8@ sx8 not or-if rest u8@ sx8 100 == or-if rest u8@ sx8 119 == end or-if rest u8@ sx8 98 == end or-if rest u8@ sx8 68 == end or-if rest u8@ sx8 87 == end or-if rest u8@ sx8 66 == end and-if rest 1 + u8@ sx8 not end end if
                ao_reg_family__high i_2 3 shl + @ ret
            end
            1 i_2+!
        end
        0 ret
    end
end

[* | body:ptr] -> [* | r:bool]
word asm_returns_early
    0 0 0 0 0 0 0
    let body seen_ret p eol n code a b in
        0 seen_ret!
        body if body else "" drop end p!
        while p u8@ sx8 do
            p 10 c-strchr eol!
            eol if eol p - else p c-strlen end n!
            p ";\n" drop c-strcspn code!
            code n u> if
                n code!
            end
            0 a!
            code b!
            while a b u< and-if p a + u8@ sx8 255 band c-isspace 0 != end do
                1 a+!
            end
            while b a u> and-if p b 1 - + u8@ sx8 255 band c-isspace 0 != end do
                -1 b+!
            end
            b a u> if
                seen_ret if
                    1 ret
                end
                b a - 3 == and-if p a + "ret" drop 3 c-strncmp 0 == end if
                    1 seen_ret!
                end
            end
            eol if eol 1 + else p n + end p!
        end
        0 ret
    end
end

[*, line:ptr, n:int | start:ptr] -> [* | r:int]
word asm_label_prefix
    0 0
    let line n start a e in
        0 a!
        while a n u< and-if line a + u8@ sx8 255 band c-isspace 0 != end do
            1 a+!
        end
        a e!
        while e n u< and-if line e + u8@ sx8 ao_label_char 0 != end do
            1 e+!
        end
        e a == or-if e n u>= end or-if line e + u8@ sx8 58 != end if
            0 ret
        end
        start if
            start a !
        end
        e a - ret
    end
end

# 1: the line of :asm text reads [rsp ...] (an operand after its first);
# 2: it moves rsp (push, pop, call, enter, leave, or rsp its first
# operand); else 0.  (The line is changed: its comment cut.)
[* | line:ptr] -> [* | r:int]
word asm_line_rsp
    0 0 0 0 0
    let line semi a comma m op in
        line 59 c-strchr semi!
        semi if semi 0 u8! end
        line a!
        while a u8@ dup 32 == swap 9 == or do 1 a+! end
        a 44 c-strchr comma!
        a "[rsp" drop c-strstr m!
        m and-if comma and-if m comma u> end end if 1 ret end
        a "push" drop 4 c-strncmp 0 == if 2 ret end
        a "pop" drop 3 c-strncmp 0 == if 2 ret end
        a "call" drop 4 c-strncmp 0 == if 2 ret end
        a "enter" drop 5 c-strncmp 0 == if 2 ret end
        a "leave" drop 5 c-strncmp 0 == if 2 ret end
        a op!
        while op u8@ dup 0 != swap dup 32 != swap 9 != and and do 1 op+! end
        while op u8@ dup 32 == swap 9 == or do 1 op+! end
        op "rsp" drop 3 c-strncmp 0 == if
            op 3 + u8@ dup 0 == over 44 == or over 32 == or swap 9 == or if 2 ret end
        end
        0
    end
end

# Whether the text has a "[rsp" in it.
[* | text:ptr:rsi] -> [* | bool:rax]
:asm asm_has_rsp_operand {
    xor eax, eax
.next:
    movzx ecx, byte [rsi]
    test ecx, ecx
    jz .done
    inc rsi
    cmp ecx, 91
    jne .next
    cmp byte [rsi], 114
    jne .next
    cmp byte [rsi + 1], 115
    jne .next
    cmp byte [rsi + 2], 112
    jne .next
    mov eax, 1
.done:
} ;

# Whether :asm text reads its return address or the stack pointer it was
# called with ([rsp ...] read before rsp moves), as a setjmp's (jb-set,
# get_addr): a word that can return twice.
[* | text:ptr] -> [* | r:int]
word asm_saves_return
    0 0 0 0 0
    let text p eol n line r in
        text not if 0 ret end
        text asm_has_rsp_operand not if 0 ret end
        text p!
        while p u8@ sx8 do
            p 10 c-strchr eol!
            eol if eol p - else p c-strlen end n!
            p n ct_strndup line!
            line asm_line_rsp r!
            line c-free
            r 1 == if 1 ret end
            r 2 == if 0 ret end
            eol if eol 1 + else p n + end p!
        end
        0
    end
end

# asm_saves_return of an :asm definition's text, kept with the text it
# was found for.
[* | def:AsmDefinition] -> [* | r:int]
word asm_saves_return_cached
    let def:AsmDefinition in
        def.twice_body@ def.body@ != if
            def.body@ asm_saves_return def.twice!
            def.body@ def.twice_body!
        end
        def.twice@
    end
end

# Whether a call of the word can return twice: marked returns-twice, or
# an :asm word called (not copied in) whose text saves its return address.
[* | word_:ptr] -> [* | r:int]
word ir_returns_twice
    let word_:Word in
        word_.returns_twice@ if 1 ret end
        word_.asm_def@ and-if word_.definition@ not end and-if word_.inline_def@ not end and-if word_.asm_def@ AsmDefinition.body@ 0 != end if
            word_.asm_def@ asm_saves_return_cached ret
        end
        0
    end
end

[* | def:AsmDefinition] -> [* | r:bool]
word asm_auto_inline_ok
    let def:AsmDefinition in
        # (--leak-check: the :asm words stay calls, named in a report's chain)
        opt-leak @ if 0 ret end
        def asm_inline_text_ok ret
    end
end

# Whether an :asm word's text may be copied in (--leak-check or not: the
# stack ops, as pick, and the labels pushed are the form's own ops).
[* | def:AsmDefinition] -> [* | r:int]
word asm_inline_text_ok
    let def:AsmDefinition in
        def not or-if def.body@ not end if
            0 ret
        end
        def asm_def_info
        def.info_inline_ok@ ret
    end
end

[* | def:AsmDefinition] -> [* | r:bool]
word asm_auto_inline_ok_read
    0 0 0 0 0 0 0
    let def:AsmDefinition count p eol n a b k in
        def not or-if def.body@ not end if
            0 ret
        end
        def.body@ asm_returns_early if
            0 ret
        end
        0 count!
        def.body@ p!
        while p u8@ sx8 do
            p 10 c-strchr eol!
            eol if eol p - else p c-strlen end n!
            0 a!
            n b!
            while a b u< and-if p a + u8@ sx8 255 band c-isspace 0 != end do
                1 a+!
            end
            while b a u> and-if p b 1 - + u8@ sx8 255 band c-isspace 0 != end do
                -1 b+!
            end
            b a u> and-if b a - 3 == and-if p a + "ret" drop 3 c-strncmp 0 == end not end if
                p a + b a - 0 asm_label_prefix if
                    0 ret
                end
                # (a jump out of the body)
                p a + u8@ dup 'j' == swap 'J' == or if
                    0 ret
                end
                a k!
                while k 3 + b u<= do
                    p k + "rsp" drop 3 c-strncmp 0 == if
                        0 ret
                    end
                    1 k+!
                end
                1 count+! count 8 > if
                    0 ret
                end
            end
            eol if eol 1 + else p n + end p!
        end
        1 ret
    end
end

[*, word_:Word, in_:ptr | out_:ptr] -> [* | r:bool]
word fx_word_declared
    0
    let word_:Word in_ out_ fx:StackEffect in
        word_.definition@ if word_.definition@ Definition.fx.addr elif word_.asm_def@ if word_.asm_def@ AsmDefinition.fx.addr else 0 end fx!
        fx not or-if fx.exact@ not end or-if fx.has_in@ not end or-if fx.has_out@ not end if
            0 ret
        end
        in_ fx.in@ !
        out_ fx.out@ !
        1 ret
    end
end

[*, word_:Word, in_:ptr | out_:ptr] -> [* | r:bool]
word fx_word_comment
    0
    let word_:Word in_ out_ fx:StackEffect in
        0 fx!
        word_.definition@ and-if word_.definition@ Definition.compile_only@ not end and-if word_.definition@ Definition.immediate@ not end if
            word_.definition@ Definition.fx.addr fx!
        end
        word_.asm_def@ and-if word_.asm_def@ AsmDefinition.compile_only@ not end and-if word_.asm_def@ AsmDefinition.immediate@ not end if
            word_.asm_def@ AsmDefinition.fx.addr fx!
        end
        fx not or-if word_.compile_only@ 0 != end or-if word_.immediate@ 0 != end or-if fx.has_in@ not end or-if fx.has_out@ not end if
            0 ret
        end
        in_ fx.in@ !
        out_ fx.out@ !
        1 ret
    end
end

[*, inf:Fx|0, in_:ptr | out_:ptr] -> [* | r:bool]
word fx_inferred
    0
    let inf:Fx in_ out_ reads in
        inf not if
            0 ret
        end
        inf.needs@ 0 < if 0 else inf.needs@ end reads!
        in_ reads inf.net@ neg > if reads else inf.net@ neg end !
        out_ in_ @ inf.net@ + !
        1 ret
    end
end

[* | word_:Word] -> [* | r:bool]
word emit_word_undefined
    let word_:Word in
        word_.definition@ not and-if word_.asm_def@ not end and-if word_.is_extern@ not end and-if word_.macro_body@ not end and-if word_.macro_expansion@ not end and-if word_.ct_intrinsic@ not end or-if word_ c-ct_word_bare_operator 0 != end ret
    end
end

[*, labels:StrMap | label_:ptr] -> [* | r:int]
word fx_label_index
    0
    let labels:StrMap label_ v in
        label_ if labels label_ strmap_get else 0 end v!
        v as int ret
    end
end

[* | name:ptr] -> [* | r:IrRegWord]
word ir_reg_effect
    0 0
    let name rw:IrRegWord seen:IrRegWord in
        g_ir_reg name strmap_get rw!
        rw and-if rw.in@ 0 < end if
            0 rw!
        end
        g_ir_reg_log @ and-if g_ir_reg_log @ name strmap_has not end if
            16 c-xmalloc seen!
            rw if rw.in@ else -1 end seen.in!
            rw if rw.out@ else -1 end seen.out!
            g_ir_reg_log @ name seen strmap_set
        end
        rw ret
    end
end
