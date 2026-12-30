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
: check-ownership ( -- )
  0 openings ! 0 closings !
  new-registry { app }
  app ['] started resource-factory { feed }
  feed singleton 0 factory { a }
  feed singleton 0 factory { b }
  app a singleton configure
  1 panels Normal sidebar 10 input singleton { rows }
  0 rows factory singleton 0 rows factory cons { invalid }
  app invalid ['] configure catch 0= abort" invalid roots accepted" 2drop
  openings @ 1 <> closings @ 0<> or abort" rejected graph ran cleanup"
  app b singleton configure
  app b singleton a cons a cons configure
  app a singleton configure
  openings @ 1 <> closings @ 0<> or abort" restarted common dependency"
  app 0 configure
  app a singleton configure
  app dispose-registry app dispose-registry
  openings @ 2 <> closings @ 2 <> or abort" wrong final cleanup" ;

: check-example ( -- )
  check-ownership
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
