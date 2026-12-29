\ Dictionary addresses supply distinct identities for a facet and a key.
create panels 0 ,
create sidebar 0 ,

: push-panel { snapshot id rank value -- next }
  snapshot 0 0 0 0 id panels rank sidebar value input cons splice cons commit ;
: panel@ ( snapshot -- value ) facets @ panels map@ @ ;

: demo ( -- )
  initial 1 Normal 10 push-panel { original }
  original 2 High 20 push-panel { edited }
  ." Original: " original panel@ . cr
  ." Override: " edited panel@ . cr
  ." Original again: " original panel@ . cr ;

: check-example ( -- )
  initial 1 Normal 10 push-panel { original }
  original 2 High 20 push-panel { edited }
  edited 0 0 1 0 splice cons commit { restored }
  edited panel@ 20 <> abort" override failed"
  restored panel@ 10 <> abort" hidden value was lost"
  original panel@ 10 <> abort" earlier snapshot changed"
  edited 2 Highest 30 push-panel { rejected }
  rejected revision# @ edited revision# @ <> abort" accepted duplicate"
  rejected panel@ 20 <> abort" rejected value leaked"
  depth abort" unbalanced example" ;
