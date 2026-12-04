#!/bin/sh
# Runs inside the native manylinux_2_28 image.
set -eu

PROJECT_ROOT=${PROJECT_ROOT:-/project}
WORK_ROOT=${WORK_ROOT:-/tmp/ambertools-wheel-build}
WHEELHOUSE=${WHEELHOUSE:-/wheelhouse}
PYTHON=${PYTHON:-/opt/python/cp312-cp312/bin/python}
. "$PROJECT_ROOT/scripts/common.sh"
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
check_source_root

# Keep the GCC and Fortran runtimes out of DT_NEEDED. A fully static glibc binary
# is deliberately not attempted; the manylinux glibc baseline is the contract.
COMMON_RELEASE_FLAGS='-O2 -DNDEBUG -fno-plt -fno-semantic-interposition'
LINK_FLAGS='-static-libgcc -static-libstdc++ -static-libgfortran -Wl,--as-needed -Wl,--build-id=sha1'

gcc -Q -O3 -mtune=native --help=target > "$WORK_ROOT/gcc-target.txt"
grep -E -- '^[[:space:]]+-(march|mtune|mcpu)=' "$WORK_ROOT/gcc-target.txt" || true
if [ "$ARCH" = x86_64 ]; then
    grep -Eq '^[[:space:]]+-march=[[:space:]]+x86-64[[:space:]]*$' "$WORK_ROOT/gcc-target.txt"
fi

build_ambertools "${CMAKE_BUILD_PARALLEL_LEVEL:-$(nproc)}" \
    -DCMAKE_C_COMPILER=gcc \
    -DCMAKE_CXX_COMPILER=g++ \
    -DCMAKE_Fortran_COMPILER=gfortran \
    -DCMAKE_C_FLAGS_RELEASE="$COMMON_RELEASE_FLAGS" \
    -DCMAKE_CXX_FLAGS_RELEASE="$COMMON_RELEASE_FLAGS" \
    -DCMAKE_Fortran_FLAGS_RELEASE='-O2 -DNDEBUG' \
    -DCMAKE_EXE_LINKER_FLAGS="$LINK_FLAGS"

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
