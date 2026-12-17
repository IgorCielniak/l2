# url.sl: parsing URLs (user, IPv6 host, default ports, relative references, bad ports) and query strings.
import stdlib.sl
import url.sl
word q 124 putc write_buf end
word show 2dup url_parse dup 0 == if drop puts "  -> 0" puts ret end
  with u in u @ url_scheme q u @ url_user q u @ url_host q u @ url_port 124 putc puti u @ url_path q u @ url_query q u @ url_fragment q cr u @ url_free end 2drop end
word main
  "http://user:pw@example.com:8080/a/b?x=1&y=2#top" show
  "https://example.com" show
  "HTTP://[::1]:9000/x" show
  "ftp://h/p;q" show
  "/rel/path?q=1#f" show
  "page.html" show
  "mailto:joe@x.org" show
  "http://h:99999/" show
  "http://[::1/" show
  "http://h:/p" show
  "http://h:8a/" show
  "//cdn.example.com/lib.js" show
  "a=1&b=&c&d=4;e=5" with qa qn in
    qa @ qn @ "b" query_get puti q cr qa @ qn @ "c" query_get puti q cr qa @ qn @ "e" query_get puti q cr qa @ qn @ "zz" query_get puti q cr qa @ qn @ "a" query_get puti q cr
  end
  "http://x/?k=v%20w" url_parse dup "k" url_query_get puti q cr url_free
  0
end
