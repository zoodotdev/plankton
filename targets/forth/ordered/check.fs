\ Dictionary addresses supply distinct identities for a facet and a key.
create panels 0 ,
create sidebar 0 ,

: push-panel { snapshot id rank value -- next }
  snapshot id panels rank sidebar value input insert-first ;
: panel@ ( snapshot -- value ) panels facet@ @ ;


: check-example ( -- )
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
