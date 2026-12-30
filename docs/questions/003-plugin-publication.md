# Can Studio withdraw a dependent plugin chain in one publication?

**Open.** [The snapshot benchmark](../studio-snapshots.md) records 64
registry replacements when updating the root of a 32-plugin chain. Each
session withdraws its contributions and later publishes them again. All
these updates target the same account slot.

Suppose a parts library supplies a bill of materials plugin which supplies
an exporter. When the library stops, the host must immediately prevent
further calls into unavailable providers. Can it remove the three namespaces
with one slot replacement while keeping every callback safe until its
contributions have been withdrawn?

Start in Studio's publication queue. Compare today's sequence with a
draft that marks the reverse dependency closure unavailable synchronously
and withdraws its contributions together. Keep activation in dependency
order. Measure registry replacements, wall time until all sessions settle,
peak memory and observable command changes on chains and branching graphs.
Check revocation, unrelated concurrent updates, account cancellation,
failed startup and errors both before and after registry publication.
Define which intermediate states observers may see before considering
the two histories equivalent. Plankton's checkpoint proof covers individual
replacements and says nothing about removing intermediate publications.
