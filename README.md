# ambertools Linux x86-64 wheel prototype

This repository builds six AmberTools programs from source and packages them in
a relocatable `py3-none-manylinux_2_28_x86_64` wheel:

- `antechamber`
- `sqm`
- `am1bcc`
- `atomtype`
- `bondtype`
- `parmchk2`

The private Amber installation is stored inside the Python package. Generated
console scripts set `AMBERHOME`, prepend its private `bin` directory to `PATH`,
and replace themselves with the requested executable.

## Build

Docker is the only host build dependency. From fish:

```fish
./scripts/build-linux-x86_64.fish
```

The wheel is written to `wheelhouse/`. The verified source archive is cached under `.cache/ambertools/`.

The default source is the AmberTools 26 RC7 archive supplied by David A. Case:

```text
https://ambermd.org/downloads/ambertools26_rc7.tar.bz2
sha256 5d46eef3c2bb7d5bf9e8c0c38add34406ea67e3f0e4097ac9d11d8a544538c9c
```

Override the source or package version from fish:

```fish
set -lx AMBERTOOLS_SOURCE_URL https://example.invalid/ambertools.tar.bz2
set -lx AMBERTOOLS_SOURCE_SHA256 expected_sha256
set -lx AMBERTOOLS_PACKAGE_VERSION 26.0.0
./scripts/build-linux-x86_64.fish
```

## Build boundary

The build runs in `quay.io/pypa/manylinux_2_28_x86_64`. CMake and Ninja are
installed only as build tools. AmberTools is configured without MPI, CUDA,
OpenMP, the GUI, tests, or Miniconda. Only the six named CMake targets are
built.

GCC, C++, and Fortran runtimes are requested statically with:

```text
-static-libgcc -static-libstdc++ -static-libgfortran
```

The executables continue to use the manylinux glibc contract. The audit rejects:

- a non-x86-64 ELF payload;
- a GLIBC requirement newer than 2.28;
- an absolute RPATH or RUNPATH;
- any `DT_NEEDED` library outside a small system-library allowlist;
- unresolved `ldd` dependencies.

## Runtime data

The initial runtime closure includes:

- `dat/antechamber/`
- `dat/leap/parm/gaff.dat`
- `dat/leap/parm/gaff2.dat`
- the upstream AmberTools license

The installed-wheel test runs a methane MOL2 through AM1-BCC and then through
`parmchk2`, from a path containing spaces and with an intentionally incorrect
parent `AMBERHOME`.

## Expected first-build adjustments

This is intentionally an initial implementation. The two most likely upstream
integration changes are:

1. AmberTools 26 may use different CMake target names. The build saves and
   validates `cmake --build --target help` before compiling.
2. The source archive may place GAFF data under a slightly different root. The
   staging script currently handles both root-level and `AmberTools/` layouts.

If CMake links an additional library, do not immediately add it to the allowlist.
First determine whether the feature can be disabled or the dependency can be
linked statically. Treat the audit failure as the intended design review point.

## What has been validated here

The Python launcher, payload validation, wheel tagging, staging logic, and audit
scripts are testable independently. A complete AmberTools compilation requires
Docker plus access to the upstream source URL; the generated workflow performs
that build and end-to-end test on GitHub Actions.
