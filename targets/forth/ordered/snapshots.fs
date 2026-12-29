\ Entry and splice constructors. Negative handle distinguishes an owner.
0 field: handle field: token field: precedence field: binding field: amount drop
: input ( id token rank key value -- entry ) 5 pack ;
: captures ( owner -- addr ) precedence ;
: owner ( name captures -- entry ) -1 -rot 3 pack ;
0 field: offset# field: removed field: inserted drop
: splice ( offset remove entries -- edit ) 3 pack ;

\ Only draft roots and work lists are mutable. Rejected batches return a
\ view of the original roots with no work, even after a partial edit.
0 field: revision# field: tape field: handles field: counts field: buckets
  field: facets field: births field: conflicts field: touched field: affected
constant /snapshot
: initial ( -- s ) /snapshot cell / reserve dup /snapshot erase ;
: draft { s -- d }
  initial { d } s d s touched s - move d ;
: reject ( s -- result ) draft ;
: publish ( d -- result )
  dup touched dup @ reverse-list swap !
  dup affected dup @ reverse-list swap !
  dup revision# 1 swap +! ;

: touch { addr k -- } addr @ k remember addr ! ;
: demand { d k delta -- }
  d affected k touch
  d counts @ k map@ delta + k d counts put-map ;
: register-owner { d row delta -- }
  row captures @ begin dup while d over @ delta demand tail repeat drop
  d row token @ delta demand ;
: register-id { d id delta -- }
  d handles @ id map@ { before }
  before delta + { after }
  before 1 > after 1 > - d conflicts +!
  after id d handles put-map ;

\ A bucket is a sorted, persistent list of (order key, contribution).
\ Copy its changed prefix only. Aggregation still visits the whole bucket.
: edit-bucket { xs k row delta -- ys }
  xs 0= if delta 0< abort" missing row" 0 k row 2 pack cons exit then
  xs @ @ { first }
  first k = if delta 0> abort" duplicate order key" xs tail exit then
  k first earlier? if delta 0< abort" missing order key" xs k row 2 pack cons exit then
  xs tail k row delta recurse xs @ cons ;
: index-row { d k row delta -- }
  row handle @ 0< if d row delta register-owner exit then
  d row handle @ delta register-id
  row token @ { name }
  d touched name touch
  d buckets @ name map@ k row delta edit-bucket name d buckets put-map ;

: apply-edit { d e -- }
  d tape @ { root }
  e offset# @ root size@ min { idx }
  e inserted @ { xs }
  e removed @ 1 = xs 0<> and idx root size@ < and if
    xs tail 0= if
      root idx at-rank { old }
      d old tag @ old payload @ -1 index-row
      d old tag @ xs @ 1 index-row
      root idx xs @ change-at d tape ! exit
    then
  then
  e removed @ root size@ idx - min 0 ?do
    root idx at-rank { old }
    d old tag @ old payload @ -1 index-row
    root idx 0 change-at to root
  loop
  root idx 1- key-at { left-key } root idx key-at { right-key }
  begin xs while
    left-key right-key between to left-key
    d left-key xs @ 1 index-row
    root idx left-key xs @ insert-at to root
    xs tail to xs idx 1+ to idx
  repeat root d tape ! ;

: select-inputs { rows -- values }
  0 { seen } 0 { result }
  #ranks 0 do
    rows begin dup while
      dup @ cell+ @ { row }
      row precedence @ i = if
        row binding @ { key }
        key seen key contains? keep? if
          key if seen key cons to seen then
          result row amount @ cons to result
        then
      then tail
    repeat drop
  loop result reverse-list ;
: refresh-facets { d -- }
  d touched @ begin dup while
    dup @ { name } d buckets @ name map@ select-inputs name d facets put-map tail
  repeat drop ;
: refresh-births { d -- }
  d affected @ begin dup while
    dup @ { name }
    d counts @ name map@ d births @ name map@ d revision# @ birth name d births put-map tail
  repeat drop ;
