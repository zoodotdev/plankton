\ A persistent zipper keeps the nearest left value at the head of before#.
\ Once the generated travel budget expires, build a measured tree once for
\ that branch. Its leaves are boxed cells so zero is an ordinary value.
0 field: width# field: before# field: after# field: credit# field: position# drop
: zipper ( left right -- values )
  swap begin dup while swap over @ cons swap tail repeat drop ;
: balanced { xs n -- rest root }
  n 0= if xs 0 exit then
  n 2/ { half }
  xs half recurse { mid l }
  mid tail n half - 1- recurse { rest r }
  rest l r 0 mid 0 make-node ;
: adaptive-root { v -- root }
  v credit# @ 0< if v after# @ exit then
  v before# @ v after# @ zipper v width# @ balanced nip ;
: replace-one { v idx x -- next }
  v width# @ { n }
  idx n u>= if 0 exit then
  v position# @ { pos }
  v credit# @ 0< if -1 else n pos idx v credit# @ decide then { cost }
  cost 0< if n 0 v adaptive-root idx x 1 pack change-at -1 idx 5 pack exit then
  v before# @ { l } v after# @ { r }
  begin pos idx > while r l @ cons to r l tail to l pos 1- to pos repeat
  begin pos idx < while l r @ cons to l r tail to r pos 1+ to pos repeat
  n l r tail x cons cost pos 5 pack ;
: numbered { n -- version }
  0 { xs } n 0 ?do xs n i - 1- cons to xs loop
  n 0 xs 0 0 5 pack ;
