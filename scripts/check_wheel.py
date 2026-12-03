"""Check the actual wheel archive, not just the staging directory."""
from __future__ import annotations

import sys
import zipfile
from email.parser import BytesParser
from pathlib import Path

from wheel_build import DATA, PROGRAMS


def check(wheel: Path, tag: str) -> None:
    expected_tag = f"py3-none-{tag}"
    if not wheel.name.endswith(f"-{expected_tag}.whl"):
        raise RuntimeError(f"Incorrect filename: {wheel.name}")
    prefix = "ambertools/_amberhome/"
    with zipfile.ZipFile(wheel) as archive:
        names = archive.namelist()
        meta, = [name for name in names if name.endswith(".dist-info/WHEEL")]
        metadata = BytesParser().parsebytes(archive.read(meta))
        if metadata["Root-Is-Purelib"] != "false" or metadata.get_all("Tag") != [expected_tag]:
            raise RuntimeError(f"Incorrect wheel metadata: {metadata}")
        for name in DATA + tuple(f"bin/{p}" for p in PROGRAMS):
            info = archive.getinfo(prefix + name)
            if info.file_size == 0:
                raise RuntimeError(f"Empty payload file: {name}")
            if name.startswith("bin/") and not (info.external_attr >> 16) & 0o111:
                raise RuntimeError(f"Executable mode lost: {name}")
        # Ensure every actual staged data/library/license file made it into the archive.
        payload = Path(__file__).resolve().parents[1] / "src/ambertools/_amberhome"
        for folder in ("bin", "dat", "lib", "licenses"):
            for path in (payload / folder).rglob("*"):
                if path.is_file() and path.name != ".gitkeep":
                    relative = path.relative_to(payload).as_posix()
                    if archive.read(prefix + relative) != path.read_bytes():
                        raise RuntimeError(f"Wheel differs from staging: {relative}")
        if archive.testzip() is not None:
            raise RuntimeError("Corrupt wheel archive")
    print(f"wheel: validated payload, executable modes and {expected_tag}")


if __name__ == "__main__":
    check(Path(sys.argv[1]), sys.argv[2])
