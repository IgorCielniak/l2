# Function pointers that are L2 words' (NAME.cb): L2 calls C's calling
# convention and the word runs, in it another such call; one in a struct's
# field, one of C's (dlsym's), and the pointer's word itself, and an
# extern's, by their addresses and in a quotation.

import stdlib.sl
import arr.sl
import float.sl
struct Handler
  field on_event ptr
  field user ptr
end
extern int (*visit)(const char *name, size_t len, void *user)
extern double (*op)(double a, float b)
extern int (*sum9)(int a, int b, int c, int d, int e, int f, int g, int h, int i)
extern void* dlsym(void* h, const char* s)
extern long (*c_strlen)(const char* s)
word seen let a n u in a n write_buf " " write_buf u u @ 1 + ! n end end
callback int seen(const char *name, size_t len, void *user)
word mul let a:float b:float in a b f* end end
callback double mul(double a, float b)
word s9 + + + + + + + + end
callback int s9(int a, int b, int c, int d, int e, int f, int g, int h, int i)
word nested 1 - dup 0 > if dup 1 2 3 4 5 6 7 8 s9.cb sum9 swap drop else drop 5 end end
callback int nested(int n)
extern int (*nest)(int n)
extern long labs(long n)
word apply call end noinline
#fire [*, h:Handler | name:str] -> [* | r:int]
word fire let h:Handler name:str in name h.user@ h.on_event@ visit end end
word main
  8 alloc let cell in
    Handler.size alloc as Handler let h:Handler in
      seen.cb h.on_event!  cell h.user!
      h "Ann" fire drop h "Bob" fire drop cell @ puti cr
      "Eve" cell seen.cb &visit apply drop
      "Quo" cell seen.cb q( visit ) qcall drop cell @ puti cr
      h Handler.size free
    end
    cell 8 free
  end
  1.5 2.5 mul.cb op 0.25 f+ 100.0 f* float>int puti cr
  1 2 3 4 5 6 7 8 9 s9.cb sum9 puti cr
  3 nested.cb nest puti cr
  "hello" drop 0 "strlen" drop dlsym c_strlen puti cr
  -9 &labs apply puti cr
  depth puti cr
  0
end
