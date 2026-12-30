require ../../libraries/forth/plankton.fs

\ Dictionary addresses name the facet and the key. Values are executable words.
create notices 0 ,
create marquee 0 ,
: seed-swap ( -- ) ." Seed swap in the courtyard" ;
: free-charging ( -- ) ." Surplus solar! Charge your bike for free" ;
: show-notices ( snapshot -- )
  notices facet@ begin dup while dup @ execute tail dup if ." , " then repeat drop cr ;

: main ( -- )
  initial 1 notices Normal marquee ['] seed-swap input insert-first { original }
  original show-notices
  original 2 notices High marquee ['] free-charging input insert-first { edited }
  edited show-notices
  edited remove-first show-notices ;

main bye
