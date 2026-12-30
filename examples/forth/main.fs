require ../../libraries/forth/plankton.fs

\ Dictionary addresses name the facet and the key. Values are executable words.
create panels 0 ,
create sidebar 0 ,
: help-panel ( -- ) ." Help" ;
: outline-panel ( -- ) ." Outline" ;
: show-panels ( snapshot -- )
  panels facet@ begin dup while dup @ execute tail dup if ." , " then repeat drop cr ;

: main ( -- )
  initial 1 panels Normal sidebar ['] help-panel input insert-first { original }
  original show-panels
  original 2 panels High sidebar ['] outline-panel input insert-first { edited }
  edited show-panels
  edited remove-first show-panels ;

main bye
