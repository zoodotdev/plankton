\ Load once at the start of a Gforth process. Relative includes resolve
\ beside this file, independently of the application's working directory.
require store.fs
require policy.fs
require order.fs
require adaptive.fs
require snapshots.fs
require commit.fs

: facet@ ( snapshot token -- values ) swap facets @ swap map@ ;
: birth@ ( snapshot identity -- stamp-or-zero ) swap births @ swap map@ ;
: singleton ( item -- list ) 0 swap cons ;
: insert-first ( snapshot input -- snapshot' ) singleton 0 0 rot splice singleton commit ;
: remove-first ( snapshot -- snapshot' ) 0 1 0 splice singleton commit ;
require registry.fs
