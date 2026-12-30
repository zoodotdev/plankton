# Q002 · Can replacement skip retained children inside a branch?

**Open** · Registry acquisition

Replacing one leaf alongside 1,023 retained siblings revisits all 1,024
children. The replacement API accepts a complete child list. Even checking
that its prefix and suffix have stayed the same can take linear time.

## Experiment

Compare a persistent child sequence with a splice operation against today's
list replacement on a 1,024-child branch. Retain an unchanged consumer of
the removed child, then change which factory wins a shared key. Check
dependency selection, first paths, rollback and final release order against
full traversal. Count visits and record time and peak RSS as the unchanged
region grows. Can Lean characterize the boundary that makes cached
selections reusable when an edge crosses the splice?
