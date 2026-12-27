# typeinfo.sl: any chosen type printed, a struct's fields walked, an enum's
# names and a variant's cases read, a field found by its name.
import stdlib/stdlib.sl
import stdlib/enum.sl
import stdlib/derive.sl
import stdlib/typeinfo.sl

enum Color red green 5 blue end
bits Perm r w x end
variant Shape
    case dot
    case circle r:int
    case rect w:int h:float c:Color
end
struct Vec field x f64 field y f32 end
struct Thing
    field id i16
    field tags u8 3
    field c Color
    field pos Vec
    field path Vec 2
    field pm Perm
    field sh Shape
    field pay 5
    field next Thing*
    field big u64
end
type-info Thing Shape
derive show for Color
derive show for Perm
derive show for Shape
derive show for Vec
derive show for Thing

#say-text [*, addr:ptr | len:int] -> [*]
word say-text write_buf " " write_buf end

#walk [* | T:TypeInfo] -> [*]
# A type's members, a line each.
word walk
    let t:TypeInfo in
        t type_name say-text t type_size puti cr
        t type_len for i in
            t i type_member let m:MemberInfo in
                "  " write_buf m member_name say-text m member_kind say-text
                m member_offset puti
                m member_what TM_NONE != if " " write_buf m member_size puti end
                m member_count 0 < not if " x" write_buf m member_count puti end
                m member_type dup if " of " write_buf type_name write_buf else drop end cr
            end
        end
    end
end

word main
    Thing.size halloc as Thing let p:Thing in
        p Thing.size memzero
        -3 p.id! p 1 200 p.tags![] Color.blue p.c! 1.5 p.pos.x! -0.5 p.pos.y! Perm.r Perm.x bor as Perm p.pm!
        2 2.25 Color.red Shape.rect p.sh! -1 p.big!
        p type-of Thing print_any
        # (the same text as derive's)
        256 strbuf_new p Thing.show let a in
            256 strbuf_new p type-of Thing show_any let b in
                a strbuf_str b strbuf_str streq puti cr
                b strbuf_free
            end
            a strbuf_free
        end
        0 type-of Thing print_any
        p.sh@ type-of Shape print_any
        9 as Color "Color" type_find print_any
        8 as Perm "Perm" type_find print_any
        # a field by a name the program is given
        type-of Thing "id" type_member_find p swap 0 member_load puti cr
        p.sh@ Shape.free p hfree
    end
    type_count for i in i type_at type_name say-text end cr
    type-of Vec walk
    type-of Thing walk
    type-of Shape walk
    type-of Shape 2 type_member member_type walk
    type-of Color 5 type_member_of member_name puts
    "Nope" type_find as int puti cr
    # (a value of no type, as what type_find gives for another name)
    5 "Nope" type_find print_any
    0
end
