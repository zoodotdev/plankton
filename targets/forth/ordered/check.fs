\ Dictionary addresses supply distinct identities for a facet and a key.
create panels 0 ,
create sidebar 0 ,

: push-panel { snapshot id rank value -- next }
  snapshot id panels rank sidebar value input insert-first ;
: panel@ ( snapshot -- value ) panels facet@ @ ;


variable openings
variable closings
: stopped ( -- ) 1 closings +! ;
: started ( -- cleanup ) 1 openings +! ['] stopped ;
: check-leases ( -- )
  0 openings ! 0 closings !
  ['] started leased-factory { feed }
  lease-scope { a } lease-scope { b }
  initial feed insert-first feed insert-first { twice }
  a twice scope-publish
  b twice scope-publish
  a twice remove-first scope-publish
  b scope-close b scope-close
  openings @ 1 <> closings @ 0<> or abort" wrong shared lifetime"
  a initial scope-publish
  a twice scope-publish
  a scope-close
  openings @ 2 <> closings @ 2 <> or abort" lease did not drain" ;

: check-example ( -- )
  check-leases
  initial 1 Normal 10 push-panel { original }
  original 2 High 20 push-panel { edited }
  edited remove-first { restored }
  edited panel@ 20 <> abort" override failed"
  restored panel@ 10 <> abort" hidden value was lost"
  original panel@ 10 <> abort" earlier snapshot changed"
  edited 2 Highest 30 push-panel { rejected }
  rejected revision# @ edited revision# @ <> abort" accepted duplicate"
  rejected panel@ 20 <> abort" rejected value leaked"
  depth abort" unbalanced example" ;
