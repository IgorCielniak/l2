# A cfield of a struct no cstruct defines (a pointer to one is a ptr).
import stdlib.sl
cstruct Node cfield next struct Node * end
cstruct A cfield x struct Nope end
word main 0 end
