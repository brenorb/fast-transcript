#!/usr/bin/python3
"""Forward the Linux CLI's worker protocol through a private shared folder."""

import os
import sys
import time
from pathlib import Path


def reply(index):
    response = root / f"{index}.reply"
    end = time.monotonic() + 45
    while not response.exists():
        if time.monotonic() > end:
            raise TimeoutError(response)
        time.sleep(0.001)
    print(response.read_text().strip(), flush=True)


root = Path(os.environ["TMPDIR"])
(root / "ready").touch()
reply(0)
for i, line in enumerate(sys.stdin, 1):
    temp = root / "pending"
    temp.write_text(line)
    temp.rename(root / f"{i}.request")
    reply(i)
