# What test_python runs with the module made of shapes.sl: each line of output is compared.
import resource, threading
import shapes as g


def raises(call):
    try:
        print("no error:", call())
    except Exception as e:
        print(type(e).__name__, "|", e)


print(g.area(3, 4), g.divmod(7, 2), g.PI, g.N, g.S, g.nn.__doc__)
print(repr(g.twice("ab\0ż")), g.twice(b"\xff").encode("utf-8", "surrogateescape"), repr(g.twice("")))
print(g.even_(4), g.even_(3), repr(g.next_color(g.Color.blue)), repr(g.more(g.F.b)), g.many(), g.many2())
raises(lambda: g.slurp("/nowhere"))
with open(__file__) as f:
    print(g.slurp(__file__) == f.read())
p = g.point_new(3, 4)
print(p, p.len2(), g.Point(x=1, y=2).len2(), g.maybe(p))
g.point_free(p)
raises(lambda: g.point_free(p))
raises(lambda: g.point_free(g.Point()))
raises(lambda: g.area("x", 1))
raises(lambda: g.divmod(1 << 70, 1))
raises(lambda: g.twice(3))
raises(lambda: g.Point_len2(g.Color.red) if False else g.Point_len2("p"))
raises(lambda: g.fails(-5000))
raises(lambda: g.fails(-13))
raises(lambda: g.check(9))
raises(lambda: g.nix())
raises(lambda: g.torn("a", 1))
raises(lambda: g.torn("a", 2))
raises(lambda: g.deep("", 9))
print(g.check(2), g.torn("a", 0), g.deep("", 1), g.fails(0))
n = g.Name(c=g.Color.green, sc=1.5, fl=2.0)
n.p.x = 10
n.first = "zażółć"
n.arr[1] = 9
print(n.sum(), n.label(1), n.first, list(n.arr), n.p, hasattr(n, "rows"))
xs = [3, 1, 2]
g.sort_it(xs)
print(xs, g.total(range(10)), g.total([]), g.joined(["ab", "", "ż"]), g.halves(4), g.words(" a  bc d "))
b = bytearray(b"xyz")
g.poke(b)
print(b, g.eats("hello"), g.mixed(1, 2), g.shape(3) > 0, hasattr(g, "apply"))


def work():
    for i in range(3000):
        assert g.twice("a" * 50) == "a" * 100
        assert g.words("x y") == ["x", "y"]
        try:
            g.check(6 + i)
        except g.L2Error:
            pass


threads = [threading.Thread(target=work) for _ in range(6)]
[t.start() for t in threads]
[t.join() for t in threads]
before = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
for i in range(30000):
    g.halves(40)
    g.twice("x" * 2000)
    g.torn("y" * 2000, 0)
    g.total(xs)
print("grew", resource.getrusage(resource.RUSAGE_SELF).ru_maxrss - before > 3000)
