#!/bin/sh
# Native Apple Silicon build with static non-system dependencies.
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
. "$PROJECT_ROOT/scripts/common.sh"
WORK_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/ambertools-build.XXXXXX")
trap 'rm -rf "$WORK_ROOT"' EXIT
mkdir -p "$WORK_ROOT/source"
SOURCE_ARCHIVE=$WORK_ROOT/ambertools.tar.bz2
PAYLOAD=$PROJECT_ROOT/src/ambertools/_amberhome
BUILD_DIR=$WORK_ROOT/build
# GitHub macos-15 runners provide GCC/GFortran 14. Use a coherent GNU toolchain.
# Use the Homebrew formula directly, even if its bin directory is not in PATH.
command -v brew >/dev/null || { echo 'Homebrew GCC 14 is required' >&2; exit 1; }
GCC_BIN=$(brew --prefix gcc@14)/bin
CC=$GCC_BIN/gcc-14
CXX=$GCC_BIN/g++-14
FC=$GCC_BIN/gfortran-14
for compiler in "$CC" "$CXX" "$FC"; do
    [ -x "$compiler" ] || { echo 'Install GCC 14 with brew install gcc@14' >&2; exit 1; }
done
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
check_source_root
# GCC adds its own runtime search paths independently of CMake's RPATH settings.
# Keep the non-system runtimes static and suppress the GCC default runpaths.
LINK_FLAGS="-mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET -static-libgcc -static-libstdc++ -static-libgfortran -static-libquadmath -nodefaultrpaths"
# Match the known Linux options where applicable; Darwin-specific flags differ.
# Amber 26 TargetArch.cmake rejects explicit arm64 in its legacy Apple
# architecture list. This is a native arm64 build: let the compiler probe
# select the architecture and let audit_payload.py verify the Mach-O output.
build_ambertools "${CMAKE_BUILD_PARALLEL_LEVEL:-$(sysctl -n hw.logicalcpu)}" \
    -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX" -DCMAKE_Fortran_COMPILER="$FC" \
    -DCMAKE_OSX_SYSROOT="$SDK" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
    -DCMAKE_EXE_LINKER_FLAGS="$LINK_FLAGS"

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
