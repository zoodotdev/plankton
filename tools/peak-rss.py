"""Run one benchmark executable and record its peak resident set in bytes."""

import os
import sys
from pathlib import Path


def main(output, *command):
    if sys.platform not in ("darwin", "linux"):
        raise SystemExit("Peak RSS measurement requires macOS or Linux")
    pid = os.posix_spawnp(command[0], command, os.environ)
    _, status, usage = os.wait4(pid, 0)
    code = os.waitstatus_to_exitcode(status)
    if code:
        raise SystemExit(code if code > 0 else 128 - code)
    # getrusage reports bytes on Darwin and KiB on Linux.
    scale = 1 if sys.platform == "darwin" else 1024
    Path(output).write_text(f"{usage.ru_maxrss * scale}\n", encoding="ascii")


if __name__ == "__main__":
    main(*sys.argv[1:])
