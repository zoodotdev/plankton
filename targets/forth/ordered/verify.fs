\ Symbols in the generated program arrive as UTF-8 octets. Zero remains
\ reserved for an absent binding. Even an empty string gets an identity.
variable symbols
: bytes@ ( p -- addr u ) dup cell+ swap @ ;
: intern { n -- p }
  n cell 1- + cell / 1+ reserve { p } n p !
  n 0 ?do p cell+ n i - 1- + c! loop
  symbols @ begin dup while
    dup @ bytes@ p bytes@ compare 0= if @ exit then tail
  repeat drop symbols @ p cons symbols ! p ;
97 1 intern constant facet-a   98 1 intern constant facet-b
120 1 intern constant name-x   121 1 intern constant name-y   122 1 intern constant name-z
: decimal. ( n -- ) 0 .r ;
: comma ( -- ) [char] , emit ;
: bar ( -- ) [char] | emit ;
: csv { xs action -- }
  begin xs while xs @ action execute xs tail to xs xs if comma then repeat ;
: symbol. ( id -- ) bytes@ type ;
: key. { key -- }
  key len 0 ?do i if comma then key i digit decimal. loop ;

: version. { v -- }
  v credit# @ dup 0< if drop ." tree" else decimal. then [char] : emit
  v adaptive-root { root }
  root size@ 0 ?do i if comma then root i at-rank payload @ @ decimal. loop cr ;
: adaptive-case { width edits -- }
  0 width numbered cons { history }
  1000 { value }
  begin edits while
    history history @ edits @ value replace-one cons to history
    edits tail to edits value 1+ to value
  repeat
  history reverse-list begin dup while
    dup @ { v } v version.
    v width 0 replace-one v -1 0 replace-one or abort" outside tape"
    v 0 2000 replace-one ?dup if version. then tail
  repeat drop ;

: facet. ( snapshot token -- ) swap facets @ swap map@ ['] decimal. csv ;
: stamp. ( snapshot name -- ) swap births @ swap map@ decimal. ;
: frame. { s -- }
  s revision# @ decimal. bar
  s touched @ ['] symbol. csv bar s affected @ ['] symbol. csv bar
  s facet-a facet. bar s facet-b facet. bar
  s name-x stamp. comma s name-y stamp. comma s name-z stamp. bar
  s tape @ { root } false { sep }
  root size@ 0 ?do
    root i at-rank payload @ handle @ dup 0< if drop else
      sep if comma then decimal. true to sep
    then
  loop bar
  root size@ 0 ?do i if [char] / emit then root i key-at key. loop cr ;
variable versions
: save-batch { batch -- }
  versions @ dup if dup @ else initial then batch commit cons versions ! ;
: replay { probe -- }
  versions @ reverse-list begin dup while
    dup @ dup frame. probe commit frame. tail
  repeat drop depth abort" unbalanced replay" ;
