"""Time only the process tree inside the already running guest."""

import json
import os
import resource
import subprocess
import sys
import time
from pathlib import Path

root = Path(sys.argv[1])
mode = sys.argv[2]
env = dict(
    os.environ,
    TMPDIR=str(root),
    FSCRIPT_PYTHON_BINARY="/lab/tools/bridge.py",
    FSCRIPT_PREFETCH_CUTS="0" if mode == "serial" else "1",
    BLOOD_TASKS="fibers" if mode == "fibers" else "threads",
    BLOOD_FIBER_WORKERS="2",
)
cmd = [
    "/lib64/ld-linux-x86-64.so.2",
    "/cli",
    sys.argv[3],
    "--model",
    "ultra",
    "--lanes",
    "8",
    "--model-dir",
    "host",
    "--json",
    "--quiet",
    "-D",
    "--stdout",
]
start = time.perf_counter()
p = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, timeout=90, check=True)
wall = time.perf_counter() - start
usage = resource.getrusage(resource.RUSAGE_CHILDREN)
print(
    json.dumps(
        {
            "wall_s": wall,
            "guest_max_rss_kib": usage.ru_maxrss,
            "guest_cpu_s": usage.ru_utime + usage.ru_stime,
        }
    )
)
print(p.stdout.decode())
