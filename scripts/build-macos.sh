#!/bin/sh
# Initial native Apple Silicon build. No dependency bundling yet: fail closed.
set -eu
[ "$(uname -s)/$(uname -m)" = Darwin/arm64 ] || { echo 'Native Apple Silicon is required' >&2; exit 1; }
PROJECT_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PYTHON=${PYTHON:-python3}
# Start with the runner's OS baseline; lowering it needs separate validation.
MACOSX_DEPLOYMENT_TARGET=${MACOSX_DEPLOYMENT_TARGET:-15.0}
case "$MACOSX_DEPLOYMENT_TARGET" in
    11.0|12.0|13.0|14.0|15.0) ;;
    *) echo 'Use a supported whole-major macOS deployment target (11.0 through 15.0)' >&2; exit 1 ;;
esac
AMBERTOOLS_WHEEL_PLATFORM=macosx_${MACOSX_DEPLOYMENT_TARGET%.0}_0_arm64
export PROJECT_ROOT PYTHON MACOSX_DEPLOYMENT_TARGET AMBERTOOLS_WHEEL_PLATFORM
SOURCE_URL=${AMBERTOOLS_SOURCE_URL:-https://ambermd.org/downloads/ambertools26_rc7.tar.bz2}
SOURCE_SHA256=${AMBERTOOLS_SOURCE_SHA256:-5d46eef3c2bb7d5bf9e8c0c38add34406ea67e3f0e4097ac9d11d8a544538c9c}
WORK_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/ambertools-build.XXXXXX")
trap 'rm -rf "$WORK_ROOT"' EXIT
mkdir -p "$WORK_ROOT/source"
SOURCE_ARCHIVE=$WORK_ROOT/ambertools.tar.bz2
PAYLOAD=$PROJECT_ROOT/src/ambertools/_amberhome
BUILD_DIR=$WORK_ROOT/build
# GitHub macos-15 runners provide GCC/GFortran 14. Use a coherent GNU toolchain.
CC=$(command -v gcc-14)
CXX=$(command -v g++-14)
FC=$(command -v gfortran-14)
# Fail before downloading the source if the static quadmath runtime is absent.
QUADMATH_ARCHIVE=$("$FC" -print-file-name=libquadmath.a)
if [ "$QUADMATH_ARCHIVE" = libquadmath.a ] || [ ! -f "$QUADMATH_ARCHIVE" ]; then
    echo "Missing static libquadmath archive: $QUADMATH_ARCHIVE" >&2
    exit 1
fi
printf 'Static quadmath archive: %s\n' "$QUADMATH_ARCHIVE"
SDK=$(xcrun --sdk macosx --show-sdk-path)
for tool in bison flex m4 cmake ninja; do
    command -v "$tool" >/dev/null || { echo "Missing build tool: $tool" >&2; exit 1; }
done
curl --fail --location --retry 5 --output "$SOURCE_ARCHIVE" "$SOURCE_URL"
printf '%s  %s\n' "$SOURCE_SHA256" "$SOURCE_ARCHIVE" | shasum -a 256 -c -
tar -xjf "$SOURCE_ARCHIVE" -C "$WORK_ROOT/source"
# Match the verified source layout used by the Linux build.
SOURCE_ROOT=$WORK_ROOT/source/ambertools26_src
if [ ! -f "$SOURCE_ROOT/CMakeLists.txt" ] ||
   [ ! -f "$SOURCE_ROOT/cmake/AmberBuildSystemInit.cmake" ] ||
   [ ! -d "$SOURCE_ROOT/AmberTools/src/antechamber" ]; then
    echo "Could not locate the AmberTools CMake source root: $SOURCE_ROOT" >&2
    exit 1
fi
printf 'AmberTools source root: %s\n' "$SOURCE_ROOT"
# GCC adds its own runtime search paths independently of CMake's RPATH settings.
# Keep the non-system runtimes static and suppress the GCC default runpaths.
LINK_FLAGS="-mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET -static-libgcc -static-libstdc++ -static-libgfortran -static-libquadmath -nodefaultrpaths"
# Match the known Linux options where applicable; Darwin-specific flags differ.
# Amber 26 TargetArch.cmake rejects explicit arm64 in its legacy Apple
# architecture list. This is a native arm64 build: let the compiler probe
# select the architecture and let audit_payload.py verify the Mach-O output.
cmake -S "$SOURCE_ROOT" -B "$BUILD_DIR" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SKIP_RPATH=TRUE \
    -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
    -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX" -DCMAKE_Fortran_COMPILER="$FC" \
    -DCMAKE_OSX_SYSROOT="$SDK" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
    -DCMAKE_EXE_LINKER_FLAGS="$LINK_FLAGS" \
    -DCOMPILER=MANUAL \
    -DMPI=FALSE -DCUDA=FALSE -DOPENMP=FALSE -DBUILD_GUI=FALSE \
    -DINSTALL_TESTS=FALSE -DDOWNLOAD_MINICONDA=FALSE -DSTATIC=TRUE \
    -DCHECK_UPDATES=FALSE -DBUILD_PYTHON=FALSE -DTRUST_SYSTEM_LIBS=FALSE
if ! grep -Eq '^STATIC:BOOL=(TRUE|ON|1)$' "$BUILD_DIR/CMakeCache.txt"; then
    echo 'ERROR: Amber STATIC was not enabled' >&2; exit 1
fi
cmake --build "$BUILD_DIR" --target help > "$WORK_ROOT/cmake-targets.txt"
for target in antechamber sqm am1bcc atomtype bondtype parmchk2; do
    grep -Eq "(^|[[:space:]])$target(:|[[:space:]]|$)" "$WORK_ROOT/cmake-targets.txt" || { echo "Missing target: $target" >&2; exit 1; }
done
cmake --build "$BUILD_DIR" --verbose --parallel "${CMAKE_BUILD_PARALLEL_LEVEL:-$(sysctl -n hw.logicalcpu)}" --target \
    antechamber sqm am1bcc atomtype bondtype parmchk2
"$PYTHON" "$PROJECT_ROOT/scripts/stage_payload.py" --source "$SOURCE_ROOT" --build "$BUILD_DIR" --destination "$PAYLOAD"
{
    printf 'Source URL: %s\nSource SHA-256: %s\n' "$SOURCE_URL" "$SOURCE_SHA256"
    printf 'Git commit: %s\nGitHub Actions run: %s/%s\n' "${GITHUB_SHA:-local}" "${GITHUB_RUN_ID:-local}" "${GITHUB_RUN_ATTEMPT:-local}"
    printf 'Wheel platform: %s\nSDK: %s\nDeployment target: %s\n' "$AMBERTOOLS_WHEEL_PLATFORM" "$SDK" "$MACOSX_DEPLOYMENT_TARGET"
    sw_vers
    "$CC" --version | head -n 1
    "$FC" --version | head -n 1
    cmake --version | head -n 1
} >> "$PAYLOAD/licenses/BUILD-PROVENANCE.txt"
sh "$PROJECT_ROOT/scripts/package-wheel.sh" "$PROJECT_ROOT/wheelhouse"
