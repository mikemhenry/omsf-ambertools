#!/bin/sh
# Runs inside the native manylinux_2_28 image.
set -eu

PROJECT_ROOT=${PROJECT_ROOT:-/project}
WORK_ROOT=${WORK_ROOT:-/tmp/ambertools-wheel-build}
WHEELHOUSE=${WHEELHOUSE:-/wheelhouse}
PYTHON=${PYTHON:-/opt/python/cp312-cp312/bin/python}
SOURCE_URL=${AMBERTOOLS_SOURCE_URL:-https://ambermd.org/downloads/ambertools26_rc7.tar.bz2}
SOURCE_SHA256=${AMBERTOOLS_SOURCE_SHA256:-5d46eef3c2bb7d5bf9e8c0c38add34406ea67e3f0e4097ac9d11d8a544538c9c}
CACHE_ROOT=${CACHE_ROOT:-/cache}
SOURCE_ARCHIVE=$WORK_ROOT/source/ambertools.tar.bz2
CACHED_SOURCE=$CACHE_ROOT/ambertools-$SOURCE_SHA256.tar.bz2
SOURCE_EXTRACT=$WORK_ROOT/source/extracted
BUILD_DIR=$WORK_ROOT/build
PAYLOAD=$PROJECT_ROOT/src/ambertools/_amberhome
case $(uname -m) in
    x86_64) ARCH=x86_64 ;;
    aarch64) ARCH=aarch64 ;;
    *) echo 'Unsupported manylinux architecture' >&2; exit 1 ;;
esac
export AMBERTOOLS_WHEEL_PLATFORM=manylinux_2_28_$ARCH
export PROJECT_ROOT PYTHON

rm -rf "$WORK_ROOT"
mkdir -p "$WORK_ROOT/source" "$SOURCE_EXTRACT" "$BUILD_DIR" "$WHEELHOUSE" "$CACHE_ROOT"

# Build utilities only. The final executables must not depend on these packages.
dnf -y install bison flex patch perl file findutils diffutils which tar bzip2 curl bzip2-devel zlib-devel >/dev/null
dnf clean all >/dev/null

"$PYTHON" -m pip install --disable-pip-version-check --no-cache-dir --root-user-action=ignore \
    "cmake==3.31.6" "ninja==1.11.1.4" "build==1.3.0" \
    "setuptools==82.0.1" "auditwheel>=6.5.1,<7" >/dev/null
export PATH="$(dirname "$PYTHON"):$PATH"

for tool in gcc g++ gfortran strip readelf; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "Required manylinux toolchain program is missing: $tool" >&2
        exit 1
    fi
done

if [ -f "$CACHED_SOURCE" ] && echo "$SOURCE_SHA256  $CACHED_SOURCE" | sha256sum --check --strict >/dev/null 2>&1; then
    cp "$CACHED_SOURCE" "$SOURCE_ARCHIVE"
else
    rm -f "$CACHED_SOURCE.tmp"
    curl --fail --location --retry 5 --output "$CACHED_SOURCE.tmp" "$SOURCE_URL"
    echo "$SOURCE_SHA256  $CACHED_SOURCE.tmp" | sha256sum --check --strict
    mv "$CACHED_SOURCE.tmp" "$CACHED_SOURCE"
    cp "$CACHED_SOURCE" "$SOURCE_ARCHIVE"
fi

tar -xjf "$SOURCE_ARCHIVE" -C "$SOURCE_EXTRACT"
# The SHA-256-pinned AmberTools 26 archive has this top-level directory.
# Do not select an arbitrary nested CMake project based on locale sort order.
SOURCE_ROOT=$SOURCE_EXTRACT/ambertools26_src
if [ ! -f "$SOURCE_ROOT/CMakeLists.txt" ] ||
   [ ! -f "$SOURCE_ROOT/cmake/AmberBuildSystemInit.cmake" ] ||
   [ ! -d "$SOURCE_ROOT/AmberTools/src/antechamber" ]; then
    echo "Could not locate the AmberTools CMake source root: $SOURCE_ROOT" >&2
    exit 1
fi
printf 'AmberTools source root: %s\n' "$SOURCE_ROOT"

# Keep the GCC and Fortran runtimes out of DT_NEEDED. A fully static glibc binary
# is deliberately not attempted; the manylinux glibc baseline is the contract.
COMMON_RELEASE_FLAGS='-O2 -DNDEBUG -fno-plt -fno-semantic-interposition'
LINK_FLAGS='-static-libgcc -static-libstdc++ -static-libgfortran -Wl,--as-needed -Wl,--build-id=sha1'

gcc -Q -O3 -mtune=native --help=target > "$WORK_ROOT/gcc-target.txt"
grep -E -- '^[[:space:]]+-(march|mtune|mcpu)=' "$WORK_ROOT/gcc-target.txt" || true
if [ "$ARCH" = x86_64 ]; then
    grep -Eq '^[[:space:]]+-march=[[:space:]]+x86-64[[:space:]]*$' "$WORK_ROOT/gcc-target.txt"
fi

cmake -S "$SOURCE_ROOT" -B "$BUILD_DIR" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SKIP_RPATH=TRUE \
    -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
    -DCMAKE_C_COMPILER=gcc \
    -DCMAKE_CXX_COMPILER=g++ \
    -DCMAKE_Fortran_COMPILER=gfortran \
    -DCMAKE_C_FLAGS_RELEASE="$COMMON_RELEASE_FLAGS" \
    -DCMAKE_CXX_FLAGS_RELEASE="$COMMON_RELEASE_FLAGS" \
    -DCMAKE_Fortran_FLAGS_RELEASE='-O2 -DNDEBUG' \
    -DCMAKE_EXE_LINKER_FLAGS="$LINK_FLAGS" \
    -DCOMPILER=MANUAL \
    -DMPI=FALSE \
    -DCUDA=FALSE \
    -DOPENMP=FALSE \
    -DBUILD_GUI=FALSE \
    -DINSTALL_TESTS=FALSE \
    -DDOWNLOAD_MINICONDA=FALSE \
    -DSTATIC=TRUE \
    -DCHECK_UPDATES=FALSE \
    -DBUILD_PYTHON=FALSE \
    -DTRUST_SYSTEM_LIBS=FALSE

if ! grep -Eq '^STATIC:BOOL=(TRUE|ON|1)$' "$BUILD_DIR/CMakeCache.txt"; then
    echo "ERROR: Amber STATIC was not enabled" >&2
    exit 1
fi

cmake --build "$BUILD_DIR" --target help > "$WORK_ROOT/cmake-targets.txt"
for target in antechamber sqm am1bcc atomtype bondtype parmchk2; do
    if ! grep -Eq "(^|[[:space:]])$target(:|[[:space:]]|$)" "$WORK_ROOT/cmake-targets.txt"; then
        echo "Expected CMake target '$target' was not found." >&2
        echo "Target list saved at $WORK_ROOT/cmake-targets.txt" >&2
        exit 1
    fi
done

cmake --build "$BUILD_DIR" --verbose --parallel "${CMAKE_BUILD_PARALLEL_LEVEL:-$(nproc)}" --target \
    antechamber sqm am1bcc atomtype bondtype parmchk2

"$PYTHON" "$PROJECT_ROOT/scripts/stage_payload.py" \
    --source "$SOURCE_ROOT" \
    --build "$BUILD_DIR" \
    --destination "$PAYLOAD"

{
    printf 'Source URL: %s\n' "$SOURCE_URL"
    printf 'Source SHA-256: %s\n' "$SOURCE_SHA256"
    printf 'Build image: %s\n' "${AMBERTOOLS_BUILD_IMAGE:-manylinux_2_28_$ARCH}"
    printf 'Wheel platform: %s\n' "$AMBERTOOLS_WHEEL_PLATFORM"
    printf 'Git commit: %s\n' "${GITHUB_SHA:-local}"
    printf 'GitHub Actions run: %s/%s\n' "${GITHUB_RUN_ID:-local}" "${GITHUB_RUN_ATTEMPT:-local}"
    cat "$WORK_ROOT/gcc-target.txt"
    gcc --version | head -n 1
    gfortran --version | head -n 1
    cmake --version | head -n 1
} >> "$PAYLOAD/licenses/BUILD-PROVENANCE.txt"

sh "$PROJECT_ROOT/scripts/package-wheel.sh" "$WHEELHOUSE"
