import stdlib.sl
word hv match [48..57] => 1 [97..102] => 2 [1 | 2] => 3 [1 | 3] => 4 [1 | 2] => 5 [7] when dup => 6 [7] => 7 [7] => 8 [_] => 0 end end
word main 50 hv puti 98 hv puti 0 end
