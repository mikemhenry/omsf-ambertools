#!/usr/bin/env python3
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

PROGRAMS = ("antechamber", "sqm", "am1bcc", "atomtype", "bondtype", "parmchk2")
ALLOWED_NEEDED = {
    "libc.so.6",
    "libm.so.6",
    "libpthread.so.0",
    "libdl.so.2",
    "librt.so.1",
    "libutil.so.1",
    "ld-linux-x86-64.so.2",
}
DYNAMIC_PATH_RE = re.compile(r"\((?:RPATH|RUNPATH)\).*\[(.*?)\]")
NEEDED_RE = re.compile(r"\(NEEDED\).*\[(.*?)\]")
GLIBC_RE = re.compile(r"GLIBC_(\d+)\.(\d+)")


def output(*command: str) -> str:
    return subprocess.run(command, check=True, text=True, stdout=subprocess.PIPE).stdout


def audit_binary(path: Path) -> list[str]:
    failures: list[str] = []
    file_description = output("file", "-b", str(path)).strip()
    if "ELF 64-bit" not in file_description or "x86-64" not in file_description:
        failures.append(f"{path.name}: not an x86-64 ELF executable: {file_description}")

    dynamic = output("readelf", "-d", str(path))
    needed = set(NEEDED_RE.findall(dynamic))
    unexpected = sorted(needed - ALLOWED_NEEDED)
    if unexpected:
        failures.append(f"{path.name}: unexpected shared libraries: {', '.join(unexpected)}")

    for raw_path in DYNAMIC_PATH_RE.findall(dynamic):
        for entry in raw_path.split(":"):
            if entry and not entry.startswith("$ORIGIN"):
                failures.append(f"{path.name}: non-relative RPATH/RUNPATH entry: {entry}")

    version_info = output("readelf", "--version-info", str(path))
    glibc_versions = [(int(major), int(minor)) for major, minor in GLIBC_RE.findall(version_info)]
    if glibc_versions and max(glibc_versions) > (2, 28):
        failures.append(
            f"{path.name}: requires GLIBC_{max(glibc_versions)[0]}.{max(glibc_versions)[1]}, "
            "which exceeds manylinux_2_28"
        )

    # Dynamic linker resolution is useful diagnostics and catches a missing
    # system library before the wheel is assembled.
    ldd = output("ldd", str(path))
    if "not found" in ldd:
        failures.append(f"{path.name}: ldd reports an unresolved dependency\n{ldd}")

    print(f"audit: {path.name}: needed={sorted(needed)}")
    return failures


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("payload", type=Path)
    args = parser.parse_args()

    failures: list[str] = []
    for name in PROGRAMS:
        path = args.payload / "bin" / name
        if not path.is_file():
            failures.append(f"missing executable: {path}")
            continue
        failures.extend(audit_binary(path))

    if failures:
        print("Payload audit failed:", file=sys.stderr)
        for failure in failures:
            print(f"  - {failure}", file=sys.stderr)
        raise SystemExit(1)


if __name__ == "__main__":
    main()
