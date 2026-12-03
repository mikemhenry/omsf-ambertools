#!/usr/bin/env python3
"""Reject non-system dependencies and incorrectly tagged native executables."""
from __future__ import annotations

import argparse
import os
import platform
import re
import subprocess
import sys
from pathlib import Path

PROGRAMS = ("antechamber", "sqm", "am1bcc", "atomtype", "bondtype", "parmchk2")
ALLOWED_NEEDED = {
    "libc.so.6", "libm.so.6", "libmvec.so.1", "libpthread.so.0",
    "libdl.so.2", "librt.so.1", "libutil.so.1",
}
DYNAMIC_PATH_RE = re.compile(r"\((?:RPATH|RUNPATH)\).*\[(.*?)\]")
NEEDED_RE = re.compile(r"\(NEEDED\).*\[(.*?)\]")
GLIBC_RE = re.compile(r"GLIBC_(\d+)\.(\d+)")


def output(*command: str) -> str:
    result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            env={**os.environ, "LC_ALL": "C"})
    if result.returncode:
        raise RuntimeError(f"{command!r} exited {result.returncode}:\n{result.stdout}")
    return result.stdout


def audit_elf(path: Path, arch: str) -> list[str]:
    failures: list[str] = []
    description = output("file", "-b", str(path)).strip()
    machine = {"x86_64": "Advanced Micro Devices X86-64", "aarch64": "AArch64"}[arch]
    header = output("readelf", "-h", str(path))
    if ("ELF 64-bit" not in description or "executable" not in description
            or not re.search(r"^\s*Machine:\s*" + re.escape(machine) + r"\s*$", header, re.M)):
        return [f"{path.name}: not a native {arch} ELF executable: {description}"]
    dynamic = output("readelf", "-d", str(path))
    needed = set(NEEDED_RE.findall(dynamic))
    loader = {"x86_64": "ld-linux-x86-64.so.2", "aarch64": "ld-linux-aarch64.so.1"}[arch]
    unexpected = sorted(needed - ALLOWED_NEEDED - {loader})
    if unexpected:
        failures.append(f"unexpected shared libraries: {', '.join(unexpected)}")
    for raw_path in DYNAMIC_PATH_RE.findall(dynamic):
        for entry in raw_path.split(":"):
            if not (entry == "$ORIGIN" or entry.startswith("$ORIGIN/")):
                failures.append(f"non-relative RPATH/RUNPATH entry: {entry!r}")
    versions = [(int(a), int(b)) for a, b in GLIBC_RE.findall(output("readelf", "--version-info", str(path)))]
    if versions and max(versions) > (2, 28):
        failures.append(f"requires GLIBC_{'.'.join(map(str, max(versions)))} (above 2.28)")
    if arch == "x86_64":
        notes = output("readelf", "-n", str(path))
        if re.search(r"x86 ISA needed:.*x86-64-v[234]", notes):
            failures.append("ELF declares an ISA requirement above baseline x86-64")
    if needed or re.search(r"\bINTERP\b", output("readelf", "-l", str(path))):
        ldd = output("ldd", str(path))
        if "not found" in ldd:
            failures.append(f"unresolved dependency:\n{ldd}")
    print(f"audit: {path.name}: arch={arch}, needed={sorted(needed)}")
    return [f"{path.name}: {failure}" for failure in failures]


def version_tuple(value: str) -> tuple[int, ...]:
    return tuple(int(x) for x in value.split(".")) + (0,) * (3 - len(value.split(".")))


def audit_macho(path: Path, deployment_target: str) -> list[str]:
    failures: list[str] = []
    description = output("file", "-b", str(path)).strip()
    if "Mach-O 64-bit executable" not in description or output("lipo", "-archs", str(path)).strip() != "arm64":
        return [f"{path.name}: not a native ARM64 Mach-O executable: {description}"]
    dependencies = []
    for line in output("otool", "-L", str(path)).splitlines()[1:]:
        dep = line.strip().split(" (compatibility version", 1)[0]
        if not dep:
            continue
        dependencies.append(dep)
        if not dep.startswith(("/usr/lib/", "/System/Library/")):
            failures.append(f"non-system dylib: {dep}")
    # For the first macOS build, deliberately require static non-system libraries.
    # Do not silently allow a Homebrew path or unresolved @rpath dependency.
    commands = output("otool", "-l", str(path))
    minimums = []
    for block in re.split(r"(?m)^Load command \d+\s*$", commands):
        if re.search(r"\bcmd LC_BUILD_VERSION\b", block):
            match = re.search(r"\bminos\s+(\d+(?:\.\d+)+)", block)
            if match:
                minimums.append(match.group(1))
        elif re.search(r"\bcmd LC_VERSION_MIN_MACOSX\b", block):
            match = re.search(r"\bversion\s+(\d+(?:\.\d+)+)", block)
            if match:
                minimums.append(match.group(1))
        elif re.search(r"\bcmd LC_RPATH\b", block):
            match = re.search(r"\bpath (.+?) \(offset", block)
            failures.append(f"unexpected LC_RPATH: {match.group(1) if match else block.strip()}")
    if not minimums:
        failures.append("no minimum macOS version found")
    elif any(version_tuple(v) > version_tuple(deployment_target) for v in minimums):
        failures.append(f"minimum macOS {minimums} exceeds wheel target {deployment_target}")
    output("codesign", "--verify", "--strict", str(path))
    print(f"audit: {path.name}: arm64, minos={minimums}, needed={dependencies}")
    return [f"{path.name}: {failure}" for failure in failures]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("payload", type=Path)
    args = parser.parse_args()
    system, arch = platform.system(), platform.machine()
    tag = os.environ.get("AMBERTOOLS_WHEEL_PLATFORM", "")
    if system == "Linux" and arch in {"x86_64", "aarch64"} and tag == f"manylinux_2_28_{arch}":
        audit = lambda path: audit_elf(path, arch)
    elif system == "Darwin" and arch == "arm64" and re.fullmatch(r"macosx_\d+_0_arm64", tag):
        target = tag.split("_")[1] + ".0"
        audit = lambda path: audit_macho(path, target)
    else:
        raise RuntimeError(f"Unsupported or mismatched native build: {system}/{arch}, tag={tag!r}")
    failures: list[str] = []
    for name in PROGRAMS:
        path = args.payload / "bin" / name
        if not path.is_file() or not os.access(path, os.X_OK):
            failures.append(f"missing or non-executable: {path}")
            continue
        failures.extend(audit(path))
    # No extra native libraries are shipped by this initial static-link strategy.
    libdir = args.payload / "lib"
    if libdir.exists() and any(p.is_file() for p in libdir.rglob("*")):
        failures.append("Unexpected bundled libraries; add recursive dependency auditing before shipping them")
    if failures:
        print("Payload audit failed:\n  " + "\n  ".join(failures), file=sys.stderr)
        raise SystemExit(1)


if __name__ == "__main__":
    main()
