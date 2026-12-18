"""Child process entry point: compile one ANE program to model.hwx.

ANECCompile is private Apple code and can segfault instead of returning an error (seen in
ZinMirSetWorkUnitShape on a 9216 x 14336 bucket). ``runtime.compile_hwx_isolated`` runs this
module in a child so a native crash only kills the child; the worker sees the signal and falls
back to the GPU. Prints one JSON line with the compile seconds on success.
"""
from __future__ import annotations

import json
import shutil
import sys
from pathlib import Path


def main(argv):
    directory, hwx, flags = argv[1], Path(argv[2]), json.loads(argv[3])
    # A previous crashed compile may have left a partial model.hwx or additional weights file;
    # start from an empty output directory so ANECCompile cannot reuse either.
    shutil.rmtree(hwx.parent, ignore_errors=True)
    from .runtime import compile_hwx
    seconds = compile_hwx(directory, hwx, flags)
    print(json.dumps({"seconds": seconds}))


if __name__ == "__main__":
    main(sys.argv)
