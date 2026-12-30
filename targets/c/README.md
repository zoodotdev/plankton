# C verification

Run `npm run verify -- c` or `npm run bench -- c` from the repository root.
Requires a C11 compiler (`CC` defaults to `cc`) and Python 3.9 or later.
The benchmark uses POSIX monotonic time. The application library only needs
standard C11.

The driver checks generated includes for drift and compiles the same
[library](../../libraries/c) as the native example. Python translates the
Lean JSON inputs into C initializers. The C executable retains and forks
each version. The common harness compares stdout with Lean. Separate
registry checks exercise rollback, shared dependencies, cycles, reentrant
writes and disposal. The benchmark keeps the baseline arena live and
discards a fresh fork arena after each sample. Peak RSS covers the process.
