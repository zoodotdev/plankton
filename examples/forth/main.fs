require ../../libraries/forth/plankton.fs

\ Dictionary addresses name the facet and the key. Values are executable words.
create notices 0 ,
create marquee 0 ,
: seed-swap ( -- ) ." Seed swap in the courtyard" ;
: free-charging ( -- ) ." Surplus solar! Charge your bike for free" ;
: show-notices ( snapshot -- )
  notices facet@ begin dup while dup @ execute tail dup if ." , " then repeat drop cr ;

: disconnect-grid ( -- ) ." Microgrid disconnected" cr ;
: connect-grid ( -- cleanup ) ." Microgrid connected" cr ['] disconnect-grid ;
: disconnect ( -- ) ." Solar feed disconnected" cr ;
: connect ( -- cleanup ) ." Solar feed connected" cr ['] disconnect ;

: main ( -- )
  new-registry { app }
  app ['] connect-grid resource-factory { grid }
  app grid singleton ['] connect resource-with { feed }
  feed singleton 1 notices Normal marquee ['] seed-swap input singleton factory { courtyard }
  feed singleton 2 notices High marquee ['] free-charging input singleton factory { bikes }

  app courtyard singleton configure
  app registry@ show-notices
  app bikes singleton courtyard cons configure
  app registry@ show-notices
  app courtyard singleton configure
  app registry@ show-notices
  app 0 configure
  app dispose-registry ;

main bye
