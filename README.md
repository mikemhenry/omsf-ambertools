# omsf-ambertools: AmberTools 26 wheels

Unofficial, one-off redistribution of six AmberTools 26 command-line programs:
`antechamber`, `sqm`, `am1bcc`, `atomtype`, `bondtype`, and `parmchk2`.
The distribution name is `omsf-ambertools`; the Python import remains
`ambertools` and the six CLI names are unchanged.
This is not a full AmberTools distribution and there is no commitment to future
updates or support. The private `_amberhome` contains the executables, required
GAFF/GAFF2 and Antechamber data, license and build provenance. The launchers set
`AMBERHOME` and prepend the private `bin` to `PATH` before executing a program.

## Native build targets

| Target | GitHub runner | Wheel tag |
| --- | --- | --- |
| Linux x86-64 | `ubuntu-24.04` | `manylinux_2_28_x86_64` |
| Linux AArch64 | `ubuntu-24.04-arm` | `manylinux_2_28_aarch64` |
| Apple Silicon | `macos-15` | `macosx_15_0_arm64` |

All use `py3-none` (Python >=3.9, no CPython extension ABI). The macOS 15
minimum is deliberately conservative for the first CI iteration; older macOS
versions are not claimed supported. Linux x86-64 was validated using the
previous packaging implementation; the new pipeline and the two ARM targets
require native CI validation before publishing.

## Build locally

On native Linux, Docker is the only host build dependency. From fish:

```fish
./scripts/build-linux.sh
```

The wrapper chooses the native manylinux 2.28 image. It keeps the existing
local SHA-256-verified source download cache (`.cache/ambertools/`); no cache is
persisted across GitHub Actions runs. The old
`./scripts/build-linux-x86_64.fish` command is a compatibility alias.

On native Apple Silicon, provision GCC/GFortran 14, bison, flex, m4 and a Python
3.12 environment, then (from fish):

```fish
brew install gcc@14 bison flex m4
set -lx PATH (brew --prefix gcc@14)/bin (brew --prefix bison)/bin (brew --prefix flex)/bin (brew --prefix m4)/bin $PATH
python3 -m venv .venv
.venv/bin/python -m pip install 'cmake==3.31.6' 'ninja==1.11.1.4' 'build==1.3.0' 'setuptools==82.0.1'
set -lx PATH (pwd)/.venv/bin $PATH
set -lx PYTHON (pwd)/.venv/bin/python
./scripts/build-macos.sh
```

The validated wheel is copied into `wheelhouse/` only after auditing and the
installed-wheel smoke test pass. Native compilation uses CMake/Ninja and builds
only the six named targets; MPI, CUDA, OpenMP, GUI, Python and test installation
are disabled. `STATIC=TRUE` builds Amber libraries statically. On Linux we also
request static compiler runtimes and require only glibc system dependencies.
On macOS the initial build likewise requests static non-system dependencies;
if a Homebrew dylib remains, the audit fails rather than shipping a broken
wheel. Do not loosen that audit without implementing library relocation and
recursive dependency auditing.

The source is the AmberTools 26 release archive (named `rc7` upstream):

```text
https://ambermd.org/downloads/ambertools26_rc7.tar.bz2
sha256 5d46eef3c2bb7d5bf9e8c0c38add34406ea67e3f0e4097ac9d11d8a544538c9c
```

The scripts accept `AMBERTOOLS_SOURCE_URL` and `AMBERTOOLS_SOURCE_SHA256` for
local experiments. Never publish a different source under this version. The
package version is now declared only in `pyproject.toml`; there is no version
environment override, no `setup.py`, and no `MANIFEST.in`. Setuptools loads
small custom commands from `scripts/wheel_build.py` to verify staging and set
the platform wheel tag and install scheme. A direct wheel build requires an
explicit native `AMBERTOOLS_WHEEL_PLATFORM` and a staged payload; use the build
scripts for the full audit/test pipeline. This is a wheel-only release, not a
pip-buildable AmberTools source distribution.

## CI and release

`.github/workflows/build-wheels.yml` builds all three platforms independently
on manual dispatch. Failed jobs can be rerun. Logs are uploaded even on build
failure, and wheels only after the audit, installed-wheel smoke test, and
OpenFF integration test pass. There are no compiler caches, scheduled builds,
custom images, or upstream update bots. Build logs include actual compiler invocations, and each wheel records
the source URL/hash, compiler versions, native build environment and CI commit.

Manual dispatch builds without publishing. A push of `v26.0.0` publishes
to TestPyPI only, after all three native build jobs succeed. Before pushing
the release tag:

- Review `NOTICE.md`, the complete license inventory and corresponding-source
  availability for the exact linked components. Confirm public redistribution
  obligations have been satisfied; the copied upstream license alone is not
  proof of that.
- Verify all three native builds and exercise representative nontrivial
  molecules, charge/parameter output, and Linux baseline compatibility in
  clean runtime environments. A methane smoke test is not full validation.
- Review/pin GitHub Actions references to full commit SHAs and retain the
  release build logs and checksums permanently (Actions artifacts expire).
- Configure a [TestPyPI Trusted Publisher](https://test.pypi.org/manage/account/publishing/)
  for project `omsf-ambertools`, the actual repository, workflow
  `build-wheels.yml` and environment `testpypi`. Use environment/tag
  protections and approval if available. Then create and push `v26.0.0`.
  The publish job downloads exactly the three tested wheels from that run
  and uses OIDC and TestPyPI publish attestations; no API token is stored.
  Publish attestations identify the publishing workflow; they are not full
  build reproducibility proofs. Production PyPI publishing is not configured.

## Tests

Run Python launcher/unit tests from the source tree with pytest installed:

```fish
env PYTHONPATH=src python -m pytest -q
```

The native build runs `scripts/test-installed-wheel.sh` in a fresh venv whose
path contains spaces, with an intentionally invalid parent `AMBERHOME` and
library-path overrides cleared. It runs Antechamber AM1-BCC on methane and
`parmchk2`, and checks the output files and private data. Archive validation
also verifies the exact wheel tag, platlib metadata, contents, and executable
permissions. ELF/GLIBC and Mach-O audits catch dependency and architecture
errors, but do not prove every instruction or OS API is baseline-compatible.

### OpenFF integration test

Each CI matrix job also creates a fresh micromamba environment on the native
runner (outside manylinux Docker on Linux) using
`tests/integration/environment.yml`. It installs only the built wheel with
pip, without fetching dependencies from PyPI. `openff-toolkit-base` supplies
RDKit and the Toolkit without conda-forge AmberTools. The test checks package
ownership and PATH resolution for the six CLI launchers, then exercises
OpenFF's explicit AmberTools wrapper for AM1-BCC charges (ethanol and
methylammonium) and AM1-Wiberg fractional bond orders (benzene). Raw charge
sums are checked without normalization; the remaining numerical bounds are
broad sanity checks, not reference-result comparisons. The original methane
and parmchk2 test is retained. CI uploads the integration log even on failure,
and only uploads wheels after this test passes.

To run the same test on a local native machine with micromamba (from fish,
assuming exactly one matching wheel in `wheelhouse/`):

```fish
micromamba create -y -f tests/integration/environment.yml
set wheel (path resolve wheelhouse/omsf_ambertools-26.0.0-py3-none-*.whl)
micromamba run -n openff-test python -I -m pip install --no-index --no-deps "$wheel"
micromamba run -n openff-test env -u AMBERHOME -u PYTHONPATH -u LD_LIBRARY_PATH -u LD_PRELOAD -u DYLD_LIBRARY_PATH -u DYLD_FALLBACK_LIBRARY_PATH -u DYLD_INSERT_LIBRARIES python -I -u tests/integration/openff_smoke.py
```
