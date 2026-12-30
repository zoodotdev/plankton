\ Nonempty sequences of digits, prefixed by length. Null marks either
\ boundary. A singleton replacement keeps the displaced row's key.
: len ( key -- n ) dup if @ then ;
: digit { key idx -- d } idx key len >= if -1 else key cell+ idx cells + @ then ;
: prefix-len { a b -- n }
  0 begin dup a len b len min < while
    dup a swap digit over b swap digit <> if exit then 1+
  repeat ;
: earlier? { a b -- flag } a b prefix-len { p } a p digit b p digit < ;
: extend-key { key p d -- key' }
  p 2 + reserve { dst }
  p 1+ dst !
  p if key cell+ dst cell+ p cells move then
  d dst cell+ p cells + ! dst ;
: between { a b -- key }
  a b prefix-len { p }
  p a len = p b len < and if
    begin b p digit 0= while p 1+ to p repeat
    b p digit 1 = if b p 0 extend-key p 1+ pivot extend-key
    else b p b p digit 2/ extend-key then exit
  then
  p b len < if p 1+ to p then
  begin a p digit max-digit = while p 1+ to p repeat
  a p a p digit 0 max 1+ extend-key ;
: key-at ( tree idx -- key ) at-rank dup if tag @ then ;
