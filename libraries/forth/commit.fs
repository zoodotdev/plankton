: commit { old batch -- snapshot }
  batch -1 = if old reject exit then
  batch 0= if old draft publish exit then
  old draft { d } batch begin dup while dup @ { e } d e apply-edit tail repeat drop
  d conflicts @ if old reject exit then
  d refresh-facets d refresh-births d publish ;
