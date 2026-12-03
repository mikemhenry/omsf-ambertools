#!/usr/bin/env python3
from __future__ import annotations

import argparse
import platform
import shutil
import stat
import subprocess
from pathlib import Path

PROGRAMS = ("antechamber", "sqm", "am1bcc", "atomtype", "bondtype", "parmchk2")


def is_native_binary(path: Path) -> bool:
    try:
        with path.open("rb") as handle:
            magic = handle.read(4)
            if platform.system() == "Darwin":
                return magic in (b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf")
            return magic == b"\x7fELF"
    except OSError:
        return False


def score_candidate(path: Path, build_dir: Path) -> tuple[int, int, str]:
    relative = path.relative_to(build_dir)
    parts = relative.parts
    score = 0
    if "bin" in parts:
        score -= 20
    if "test" in {part.lower() for part in parts}:
        score += 50
    if path.name.endswith(".exe"):
        score += 10
    return score, len(parts), str(relative)


def find_program(build_dir: Path, name: str) -> Path:
    candidates = [
        path
        for path in build_dir.rglob(name)
        if path.is_file() and is_native_binary(path)
    ]
    if not candidates:
        raise RuntimeError(f"Could not find a native executable named {name!r} under {build_dir}")
    candidates.sort(key=lambda item: score_candidate(item, build_dir))
    selected = candidates[0]
    print(f"stage: {name}: {selected.relative_to(build_dir)}")
    return selected


def copy_tree(source: Path, destination: Path) -> None:
    if not source.is_dir():
        raise RuntimeError(f"Required data directory is missing: {source}")
    shutil.copytree(source, destination, dirs_exist_ok=True, symlinks=False)


def copy_first_existing(source_root: Path, relative_paths: tuple[str, ...], destination: Path) -> None:
    for relative in relative_paths:
        source = source_root / relative
        if source.is_file():
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, destination)
            return
    raise RuntimeError("None of these required files exists: " + ", ".join(relative_paths))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--build", type=Path, required=True)
    parser.add_argument("--destination", type=Path, required=True)
    args = parser.parse_args()

    source = args.source.resolve()
    build = args.build.resolve()
    destination = args.destination.resolve()

    # Replace only runtime directories, not the tracked README/placeholders.
    for folder in ("bin", "dat", "licenses", "lib"):
        target_dir = destination / folder
        placeholder = (target_dir / ".gitkeep").is_file()
        if target_dir.exists():
            shutil.rmtree(target_dir)
        if folder != "lib" or placeholder:
            target_dir.mkdir(parents=True)
            if placeholder:
                (target_dir / ".gitkeep").touch()

    for name in PROGRAMS:
        source_binary = find_program(build, name)
        target = destination / "bin" / name
        shutil.copy2(source_binary, target)
        target.chmod(target.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
        if platform.system() == "Darwin":
            # Apple Silicon requires a valid (ad hoc is sufficient) signature.
            subprocess.run(["codesign", "--force", "--sign", "-", str(target)], check=True)
        else:
            subprocess.run(["strip", "--strip-unneeded", str(target)], check=True)

    copy_tree(source / "dat" / "antechamber", destination / "dat" / "antechamber")

    # parmchk2 defaults to GAFF. GAFF2 is included because users commonly select
    # it through antechamber/parmchk2 workflows.
    copy_first_existing(
        source,
        ("dat/leap/parm/gaff.dat", "AmberTools/dat/leap/parm/gaff.dat"),
        destination / "dat" / "leap" / "parm" / "gaff.dat",
    )
    copy_first_existing(
        source,
        ("dat/leap/parm/gaff2.dat", "AmberTools/dat/leap/parm/gaff2.dat"),
        destination / "dat" / "leap" / "parm" / "gaff2.dat",
    )

    license_candidates = (
        source / "LICENSE",
        source / "AmberTools" / "LICENSE",
    )
    copied = 0
    for index, license_path in enumerate(license_candidates, start=1):
        if license_path.is_file():
            name = "AmberTools-LICENSE" if copied == 0 else f"AmberTools-LICENSE-{index}"
            shutil.copy2(license_path, destination / "licenses" / name)
            copied += 1
    if copied == 0:
        raise RuntimeError("Could not find the AmberTools license file in the source archive")

    provenance = destination / "licenses" / "BUILD-PROVENANCE.txt"
    provenance.write_text(
        "This payload was built from source by the omsf-ambertools packaging project.\n"
        f"Source root during build: {source.name}\n"
        "Programs: " + ", ".join(PROGRAMS) + "\n",
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
