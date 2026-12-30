require ../../libraries/forth/plankton.fs

\ Dictionary addresses name the facet and the key. Values are executable words.
create notices 0 ,
create marquee 0 ,
: seed-swap ( -- ) ." Seed swap in the courtyard" ;
: free-charging ( -- ) ." Surplus solar! Charge your bike for free" ;
: show-notices ( snapshot -- )
  notices facet@ begin dup while dup @ execute tail dup if ." , " then repeat drop cr ;

: disconnect ( -- ) ." Solar feed disconnected" cr ;
: connect ( -- cleanup ) ." Solar feed connected" cr ['] disconnect ;
' connect leased-factory constant feed

: main ( -- )
  lease-scope { courtyard } lease-scope { bikes }
  initial feed insert-first
  1 notices Normal marquee ['] seed-swap input insert-first { morning }
  courtyard morning scope-publish
  ." Courtyard | " morning show-notices

  morning 2 notices High marquee ['] free-charging input insert-first { midday }
  bikes midday scope-publish
  ." Bike co-op | " midday show-notices

  courtyard scope-close
  midday remove-first { evening }
  bikes evening scope-publish
  ." Bike co-op | " evening show-notices
  bikes scope-close ;

main bye
