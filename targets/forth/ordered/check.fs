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

\ Start digits 1..4 follow registration. Stop digits 6..9 unwind it.
variable events
: record-event ( digit -- ) events @ 10 * + events ! ;
: stop-grid 9 record-event ;
: stop-left 8 record-event ;
: stop-right 7 record-event ;
: stop-top 6 record-event ;
: start-grid 1 record-event ['] stop-grid ;
: start-left 2 record-event ['] stop-left ;
: start-right 3 record-event ['] stop-right ;
: start-top 4 record-event ['] stop-top ;

: check-resources ( -- )
  0 events !
  new-registry { app }
  app ['] start-grid resource-factory { grid }
  app grid singleton ['] start-left resource-with { lhs }
  app grid singleton ['] start-right resource-with { rhs }
  app rhs singleton lhs cons ['] start-top resource-with { both }
  both singleton 0 factory { graph }
  new-registry { other }
  other grid singleton ['] start-left ['] resource-with catch
    0= abort" foreign resource accepted" 2drop drop
  other graph singleton ['] configure catch 0= abort" foreign group accepted" 2drop
  app graph singleton graph cons configure
  events @ 1234 <> abort" incorrect diamond startup"
  app registry@ { old }
  1 panels Normal sidebar 10 input singleton { rows }
  app rhs singleton rows factory singleton 0 rows factory cons ['] configure catch
    0= abort" duplicate handle accepted" 2drop
  app registry@ old <> events @ 1234 <> or abort" failed draft changed live graph"
  app rhs singleton 0 factory singleton configure
  events @ 123468 <> abort" retained branch was released"
  app lhs singleton 0 factory singleton configure
  events @ 12346872 <> abort" replacement did not retire before starting"
  app registry@ grid birth@ old grid birth@ <> abort" grid identity changed"
  app dispose-registry app dispose-registry
  events @ 1234687289 <> abort" grid must be released once, last" ;

: check-example ( -- )
  check-ownership
  check-resources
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
