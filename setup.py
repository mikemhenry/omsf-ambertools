from __future__ import annotations

import os
from pathlib import Path
from typing import Optional

from setuptools import Command, Distribution, find_packages, setup
from setuptools.command.build_py import build_py as _build_py
from wheel.bdist_wheel import bdist_wheel as _bdist_wheel

ROOT = Path(__file__).parent
PACKAGE_ROOT = ROOT / "src" / "ambertools" / "_amberhome"
PROGRAMS = ("antechamber", "sqm", "am1bcc", "atomtype", "bondtype", "parmchk2")


class VerifyPayload(Command):
    description = "verify that the staged AmberTools runtime payload is complete"
    user_options: list[tuple[str, Optional[str], str]] = []

    def initialize_options(self) -> None:
        pass

    def finalize_options(self) -> None:
        pass

    def run(self) -> None:
        missing = [str(PACKAGE_ROOT / "bin" / name) for name in PROGRAMS if not (PACKAGE_ROOT / "bin" / name).is_file()]
        if not (PACKAGE_ROOT / "dat" / "antechamber").is_dir():
            missing.append(str(PACKAGE_ROOT / "dat" / "antechamber"))
        if missing:
            joined = "\n  ".join(missing)
            raise RuntimeError(
                "AmberTools payload has not been staged. Missing:\n  " + joined +
                "\nRun scripts/build-linux-x86_64.fish (or the container build script) first."
            )


class BuildPy(_build_py):
    def run(self) -> None:
        self.run_command("verify_payload")
        super().run()


class BinaryDistribution(Distribution):
    def has_ext_modules(self) -> bool:
        # The distribution contains native ELF executables even though it has no
        # CPython extension module. This places the package in platlib.
        return True


class PlatformWheel(_bdist_wheel):
    def finalize_options(self) -> None:
        super().finalize_options()
        self.root_is_pure = False

    def get_tag(self) -> tuple[str, str, str]:
        platform_tag = os.environ.get("AMBERTOOLS_WHEEL_PLATFORM", "manylinux_2_28_x86_64")
        return "py3", "none", platform_tag


version = os.environ.get("AMBERTOOLS_PACKAGE_VERSION", "26.0.0.dev0")

setup(
    name="ambertools",
    version=version,
    description="Selected AmberTools command-line programs bundled for Python environments",
    long_description=(ROOT / "README.md").read_text(encoding="utf-8"),
    long_description_content_type="text/markdown",
    url="https://ambermd.org/AmberTools.php",
    license="GPL-3.0-or-later AND LGPL-3.0-or-later AND BSD-3-Clause AND MIT",
    python_requires=">=3.9",
    package_dir={"": "src"},
    packages=find_packages("src"),
    include_package_data=True,
    zip_safe=False,
    entry_points={
        "console_scripts": [
            "antechamber=ambertools._launcher:antechamber",
            "sqm=ambertools._launcher:sqm",
            "am1bcc=ambertools._launcher:am1bcc",
            "atomtype=ambertools._launcher:atomtype",
            "bondtype=ambertools._launcher:bondtype",
            "parmchk2=ambertools._launcher:parmchk2",
        ]
    },
    distclass=BinaryDistribution,
    cmdclass={
        "verify_payload": VerifyPayload,
        "build_py": BuildPy,
        "bdist_wheel": PlatformWheel,
    },
    classifiers=[
        "Environment :: Console",
        "Operating System :: POSIX :: Linux",
        "Programming Language :: Python :: 3",
        "Topic :: Scientific/Engineering :: Chemistry",
    ],
)
