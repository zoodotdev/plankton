\ A region owns all roots, including retained versions. Only rewind after
\ dropping every root that points into the suffix (between benchmark runs).
128 1024 * 1024 * constant capacity
capacity allocate throw constant arena
variable cursor  arena cursor !
: reserve ( n -- addr ) cells cursor @ swap over + dup arena - capacity > abort" full arena" cursor ! ;
: pack { n -- ptr } n reserve { p } n 0 ?do p n i - 1- cells + ! loop p ;
: cons ( tail head -- pair ) swap 2 pack ;
: tail ( pair -- next ) cell+ @ ;
: reverse-list ( list -- result ) 0 swap begin dup while swap over @ cons swap tail repeat drop ;
: contains? { list x -- flag }
  begin list while list @ x = if true exit then list tail to list repeat false ;
: remember ( list x -- list ) 2dup contains? if drop else cons then ;
: log-floor ( n -- log ) 0 swap begin dup 1 > while 2/ swap 1+ swap repeat drop ;

\ Path-copying treap. Tape nodes are addressed by rank. Dictionary nodes
\ use the same operations with a numeric key and a lower-bound search.
0 field: lhs field: rhs field: tag field: payload field: priority field: weight drop
: size@ ( tree -- n ) dup if weight @ then ;
variable seed  79 seed !
: random-priority ( -- n ) seed @ 16807 * 2147483647 mod dup seed ! ;
: make-node { l r k v p -- t } l r k v p l size@ r size@ + 1+ 6 pack ;
: rebuild { t l r -- t' } l r t tag @ t payload @ t priority @ make-node ;
: join-tree { l r -- t }
  l 0= if r exit then r 0= if l exit then
  l priority @ r priority @ < if
    l l lhs @ l rhs @ r recurse rebuild
  else r l r lhs @ recurse r rhs @ rebuild then ;
: split-tree { t idx -- l r }
  t 0= if 0 0 exit then
  t lhs @ size@ { n }
  idx n <= if
    t lhs @ idx recurse { b } t b t rhs @ rebuild
  else
    t rhs @ idx n - 1- recurse { a b } t t lhs @ a rebuild b
  then ;
: at-rank { t idx -- node }
  begin t while
    t lhs @ size@ { n }
    idx n = if t exit then
    idx n < if t lhs @ else idx n - 1- to idx t rhs @ then to t
  repeat 0 ;
: insert-at { t i k v -- t' }
  t i split-tree { l r } l 0 0 k v random-priority make-node join-tree r join-tree ;
: change-at { t idx v -- t' }
  t lhs @ size@ { n }
  idx n = if
    v if t lhs @ t rhs @ t tag @ v t priority @ make-node
    else t lhs @ t rhs @ join-tree then exit
  then
  idx n < if t t lhs @ idx v recurse t rhs @ rebuild
  else t t lhs @ t rhs @ idx n - 1- v recurse rebuild then ;
: map@ { t k -- v }
  begin t while
    t tag @ k = if t payload @ exit then
    t tag @ k < if t rhs else t lhs then @ to t
  repeat 0 ;
: put-map { v k addr -- }
  addr @ { t } 0 { idx }
  begin t while
    t tag @ k = if addr @ idx t lhs @ size@ + v change-at addr ! exit then
    t tag @ k < if idx t lhs @ size@ + 1+ to idx t rhs else t lhs then @ to t
  repeat v if addr @ idx k v insert-at addr ! then ;
