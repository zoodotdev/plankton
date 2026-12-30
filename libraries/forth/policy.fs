0 constant Highest
1 constant High
2 constant Normal
3 constant Low
4 constant Lowest
5 constant #ranks
32767 constant max-digit
16384 constant pivot
: decide { width pos idx prior -- credit }
  3 width log-floor 1 + * pos idx - 0 max idx pos - 0 max + < if prior pos idx - 0 max idx pos - 0 max + 3 width log-floor 1 + * - 0 max + else 0 then { cost }
  cost 2 width * 1 - 0 max < if cost else -1 then ;
: keep? { keyed seen -- flag } keyed if seen if false else true then else true then ;
: birth { live prior revision -- stamp } live if prior if prior else revision 1+ then else prior if 0 else 0 then then ;
