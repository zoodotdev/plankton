require ../../libraries/forth/plankton.fs

\ Dictionary addresses name the facet and the key. Values are executable words.
create notices 0 ,
create marquee 0 ,
: seed-swap ( -- ) ." Seed swap in the courtyard" ;
: free-charging ( -- ) ." Surplus solar! Charge your bike for free" ;
: show-notices ( snapshot -- )
  notices facet@ begin dup while dup @ execute tail dup if ." , " then repeat drop cr ;

create courtyard 0 ,
create bike-coop 0 ,
: show-feed { feed scope present -- next }
  scope courtyard = if ." Courtyard" else ." Bike co-op" then
  present if ."  joins" else ."  leaves" then ."  | Solar feed "
  feed scope present lease-move case
    lease-start of ." connected" endof
    lease-keep of ." still live" endof
    lease-stop of ." disconnected" endof
    lease-idle of ." offline" endof
  endcase cr ;

: main ( -- )
  initial 1 notices Normal marquee ['] seed-swap input insert-first { original }
  0 courtyard true show-feed
  original show-notices
  original 2 notices High marquee ['] free-charging input insert-first { edited }
  bike-coop true show-feed
  edited show-notices
  courtyard false show-feed
  edited remove-first show-notices
  bike-coop false show-feed drop ;

main bye
