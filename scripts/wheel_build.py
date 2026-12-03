"""Setuptools commands declared in pyproject.toml; no setup.py is needed."""
from __future__ import annotations

import os
import platform
import re
import struct
from pathlib import Path

from setuptools.command.bdist_wheel import bdist_wheel
from setuptools.command.install import install

ROOT = Path(__file__).resolve().parents[1]
PAYLOAD = ROOT / "src" / "ambertools" / "_amberhome"
PROGRAMS = ("antechamber", "sqm", "am1bcc", "atomtype", "bondtype", "parmchk2")
DATA = (
    "dat/antechamber/ATOMTYPE_GFF.DEF",
    "dat/antechamber/ATOMTYPE_GFF2.DEF",
    "dat/antechamber/BCCPARM.DAT",
    "dat/antechamber/PARMCHK.DAT",
    "dat/leap/parm/gaff.dat",
    "dat/leap/parm/gaff2.dat",
    "licenses/AmberTools-LICENSE",
    "licenses/BUILD-PROVENANCE.txt",
)


def platform_tag() -> str:
    tag = os.environ.get("AMBERTOOLS_WHEEL_PLATFORM", "")
    system, machine = platform.system(), platform.machine()
    expected = {"x86_64": "manylinux_2_28_x86_64", "aarch64": "manylinux_2_28_aarch64"}
    if system == "Linux" and expected.get(machine) == tag and tag:
        return tag
    if system == "Darwin" and machine == "arm64" and re.fullmatch(r"macosx_(?:1[1-9]|[2-9][0-9])_0_arm64", tag):
        return tag
    raise RuntimeError(f"Set AMBERTOOLS_WHEEL_PLATFORM to the audited native target; got {tag!r} on {system}/{machine}")


def matches_native_executable(path: Path, tag: str) -> bool:
    """Cheap architecture guard even for direct PEP 517 wheel builds.

    The build scripts perform the full dependency/OS-version audit separately.
    """
    with path.open("rb") as handle:
        header = handle.read(64)
    if tag.startswith("manylinux_"):
        # ELF64, little endian, ET_EXEC or ET_DYN (PIE), native e_machine.
        machine = 62 if tag.endswith("x86_64") else 183
        return (len(header) == 64 and header[:6] == b"\x7fELF\x02\x01"
                and struct.unpack_from("<HH", header, 16)[0] in (2, 3)
                and struct.unpack_from("<H", header, 18)[0] == machine)
    # Thin, little-endian 64-bit ARM Mach-O executable (not a dylib/object).
    return (len(header) >= 32 and header[:4] == b"\xcf\xfa\xed\xfe"
            and struct.unpack_from("<I", header, 4)[0] == 0x0100000C
            and struct.unpack_from("<I", header, 12)[0] == 2)


def verify_payload(tag: str) -> None:
    missing = [name for name in DATA if not (PAYLOAD / name).is_file()]
    for name in PROGRAMS:
        path = PAYLOAD / "bin" / name
        if not path.is_file() or not os.access(path, os.X_OK):
            missing.append(f"bin/{name} (missing or not executable)")
        elif not matches_native_executable(path, tag):
            missing.append(f"bin/{name} (wrong native executable format/architecture)")
    if missing:
        raise RuntimeError("Stage AmberTools before building a wheel. Missing:\n  " + "\n  ".join(missing))


class PlatformWheel(bdist_wheel):
    def finalize_options(self):
        super().finalize_options()
        self.root_is_pure = False

    def get_tag(self):
        return "py3", "none", platform_tag()

    def run(self):
        verify_payload(platform_tag())
        super().run()


class PlatformInstall(install):
    """Install the entire package into platlib, not .data/purelib."""

    def finalize_options(self):
        if self.install_lib is None and self.install_platlib is not None:
            self.install_lib = self.install_platlib
        super().finalize_options()
