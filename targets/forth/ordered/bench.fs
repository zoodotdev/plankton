\ The timed region consumes a prebuilt log. Its base snapshot and input
\ records precede the reset point, and survive all eleven samples.
: sample-input { block j value -- row } block 4 * j + block Normal 0 value input ;
: mount { n -- snapshot }
  0 { rows }
  n 0 do
    n i - 1- { block }
    4 0 do rows block 3 i - 3 i - sample-input cons to rows loop
    rows block 0 owner cons to rows
  loop initial 0 0 0 rows splice cons commit ;
: single ( x -- list ) 0 swap cons ;
: one-edit { n mode j -- batch }
  mode 4 = if 1 0 n j + 0 j 100 + sample-input single else
  mode 5 = if 0 1 0 else
  mode 2 >= if
    mode 2 = if 0 else n 5 * 2/ then
    j 2 mod dup if 0 else 0 n 4 * j 100 + sample-input single then
  else
    mode if n 1- else 1 then j 2 mod * { block }
    block 5 * 1+ 1 block 0 j 100 + sample-input single
  then then then splice single ;
: make-log { n mode -- log }
  128 reserve { log }
  128 0 do n mode i one-edit log i cells + ! loop log ;
: run-log { s log -- result } 128 0 do s log i cells + @ commit to s loop s ;
: expect-value ( list value -- tail )
  over 0= abort" missing value" over @ <> abort" wrong value" tail ;
: check-four ( list first -- ) expect-value 1 expect-value 2 expect-value 3 expect-value abort" extra value" ;
: check-end { base-snapshot result n mode -- }
  result revision# @ 129 <> abort" rejected edit"
  base-snapshot facets @ 0 map@ 0 check-four
  result facets @ { outputs }
  mode 5 = if
    outputs 0 map@ abort" not removed"
    outputs 25 map@ 2 expect-value 3 expect-value abort" unexpected tail" exit
  then
  outputs 0 map@ mode 2 < if 226 else 0 then check-four
  mode 2 < if outputs mode if n 1- else 1 then map@ 227 check-four then
  mode 4 = if outputs n 127 + map@ 227 expect-value abort" extra growth" then ;
create timings 9 cells allot
: record-time { elapsed idx -- }
  begin idx while
    timings idx 1- cells + @ dup elapsed <= if drop elapsed timings idx cells + ! exit then
    timings idx cells + ! idx 1- to idx
  repeat elapsed timings idx cells + ! ;
: workload. ( mode -- )
  case
    0 of ." near " endof 1 of ." jump " endof
    2 of ." front " endof 3 of ." middle " endof
    4 of ." grow " endof 5 of ." shrink " endof
  endcase ;
: measure { n mode -- }
  arena cursor ! 79 seed !
  n mount { base-snapshot } n mode make-log { log }
  cursor @ { mark } seed @ { start-seed }
  11 0 do
    mark cursor ! start-seed seed !
    utime d>s { start }
    base-snapshot log run-log { result }
    utime d>s start - { elapsed }
    base-snapshot result n mode check-end
    i 2 >= if elapsed i 2 - record-time then
  loop
  ." Forth " n 5 * . mode workload. timings 4 cells + @ 0 .r cr
  depth abort" unbalanced benchmark" ;
: suite ( -- ) 3 0 do 6 0 do 64 j 2* lshift i measure loop loop ;
suite
