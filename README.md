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

All use `py3-none` (Python >=3.9, no CPython extension ABI). All three native
targets have passed the build, audit, and OpenFF tests using Python 3.12.
Other supported Python versions and the oldest supported operating systems
have not been independently tested. The macOS 15 baseline remains conservative.

## Build locally

Install [Pixi](https://pixi.sh/) (the CI workflow uses version 0.78.0).
On native Linux, install Docker and ensure your user can run it.
On native Apple Silicon, install the Xcode Command Line Tools
(`xcode-select --install`) and Homebrew GCC 14 (`brew install gcc@14`).

Then, from a fresh clone:

```fish
git clone https://github.com/mikemhenry/omsf-ambertools.git
cd omsf-ambertools
pixi run --locked build
pixi run --locked -e openff test
```

The same commands are used on Linux and macOS in CI. Pixi chooses the native
build task and installs the locked host tools. On Linux, the build still runs
inside the native manylinux 2.28 Docker image; using a host Conda compiler
instead would not guarantee the same glibc baseline. The wrapper retains the
SHA-256-verified local source download cache (`.cache/ambertools/`). On macOS,
Pixi provides the Python/build tools, bison, flex and m4, while the compiler
and SDK come from Homebrew and Xcode. The `openff` environment is separate
from the build environment and does not install conda-forge AmberTools.

`pixi.lock` pins the two Pixi environments on all three platforms. It does
not pin the manylinux image, Homebrew GCC build, or Xcode SDK; those are
recorded separately in the build provenance. No Pixi or compiler cache is
persisted across GitHub Actions runs.

The validated wheel is copied into `wheelhouse/` only after auditing and the
installed-wheel smoke test pass. Native compilation uses CMake/Ninja and builds
only the six named targets; MPI, CUDA, OpenMP, GUI, Python and test installation
are disabled. `STATIC=TRUE` builds Amber libraries statically. On Linux we also
request static compiler runtimes and require only glibc system dependencies.
On macOS the build likewise requests static non-system dependencies;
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

Run Python launcher/unit tests from the source tree:

```fish
pixi run --locked unit
```

The native build runs `scripts/test-installed-wheel.sh` in a fresh venv whose
path contains spaces, with an intentionally invalid parent `AMBERHOME` and
library-path overrides cleared. It runs Antechamber AM1-BCC on methane and
`parmchk2`, and checks the output files and private data. Archive validation
also verifies the exact wheel tag, platlib metadata, contents, and executable
permissions. ELF/GLIBC and Mach-O audits catch dependency and architecture
errors, but do not prove every instruction or OS API is baseline-compatible.

### OpenFF integration test

Each CI matrix job also runs the locked Pixi `openff` environment on the native
runner (outside manylinux Docker on Linux). The test task installs the exact
native wheel for the declared project version using pip, without fetching
dependencies from PyPI. It force-reinstalls the wheel so local repeated tests
cannot accidentally exercise an older build of the same version. `openff-toolkit-base` supplies
RDKit and the Toolkit without conda-forge AmberTools. The test checks package
ownership and PATH resolution for the six CLI launchers, then exercises
OpenFF's explicit AmberTools wrapper for AM1-BCC charges (ethanol and
methylammonium) and AM1-Wiberg fractional bond orders (benzene). Raw charge
sums are checked without normalization; the remaining numerical bounds are
broad sanity checks, not reference-result comparisons. The original methane
and parmchk2 test is retained. CI uploads the integration log even on failure,
and only uploads wheels after this test passes.

To run the same test locally after building the wheel:

```fish
pixi run --locked -e openff test
```

For a local experimental macOS deployment target, use the same
`MACOSX_DEPLOYMENT_TARGET` value for both commands. The CI/release target is
unchanged at 15.0.
