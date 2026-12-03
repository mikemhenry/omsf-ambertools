from __future__ import annotations

import os
import sys
from collections.abc import Mapping
from pathlib import Path
from typing import NoReturn, Optional

_PROGRAMS = frozenset({"antechamber", "sqm", "am1bcc", "atomtype", "bondtype", "parmchk2"})


def amberhome() -> Path:
    """Return the private, wheel-relative AmberTools installation root."""
    return Path(__file__).resolve().parent / "_amberhome"


def command_path(command: str, *, root: Optional[Path] = None) -> Path:
    if command not in _PROGRAMS:
        raise ValueError(f"Unsupported AmberTools command: {command!r}")
    path = (root or amberhome()) / "bin" / command
    if not path.is_file():
        raise RuntimeError(f"Bundled AmberTools executable is missing: {path}")
    if not os.access(path, os.X_OK):
        raise RuntimeError(f"Bundled AmberTools executable is not executable: {path}")
    return path


def child_environment(
    *, root: Optional[Path] = None, environ: Optional[Mapping[str, str]] = None
) -> dict[str, str]:
    home = root or amberhome()
    env = dict(os.environ if environ is None else environ)
    private_bin = str(home / "bin")
    private_lib = str(home / "lib")

    # Always override a caller's AMBERHOME: these executables and their data must
    # come from the same wheel payload.
    env["AMBERHOME"] = str(home)
    env["PATH"] = private_bin + os.pathsep + env.get("PATH", "")

    # Normally empty: the Linux build rejects non-system DT_NEEDED entries.
    # Keeping this permits a deliberately vendored library in a future revision.
    if sys.platform == "linux" and (home / "lib").is_dir():
        env["LD_LIBRARY_PATH"] = private_lib + os.pathsep + env.get("LD_LIBRARY_PATH", "")

    return env


def run(command: str) -> NoReturn:
    if sys.platform not in {"linux", "darwin"}:
        raise RuntimeError("This ambertools wheel supports Linux and macOS only")

    executable = command_path(command)
    argv = [command, *sys.argv[1:]]
    os.execve(executable, argv, child_environment())


def antechamber() -> NoReturn:
    return run("antechamber")


def sqm() -> NoReturn:
    return run("sqm")


def am1bcc() -> NoReturn:
    return run("am1bcc")


def atomtype() -> NoReturn:
    return run("atomtype")


def bondtype() -> NoReturn:
    return run("bondtype")


def parmchk2() -> NoReturn:
    return run("parmchk2")
