#!/bin/sh
# Sourced by the two native builders; not a standalone build entry point.
SOURCE_URL=${AMBERTOOLS_SOURCE_URL:-https://ambermd.org/downloads/ambertools26_rc7.tar.bz2}
SOURCE_SHA256=${AMBERTOOLS_SOURCE_SHA256:-5d46eef3c2bb7d5bf9e8c0c38add34406ea67e3f0e4097ac9d11d8a544538c9c}

check_source_root() {
    if [ ! -f "$SOURCE_ROOT/CMakeLists.txt" ] ||
       [ ! -f "$SOURCE_ROOT/cmake/AmberBuildSystemInit.cmake" ] ||
       [ ! -d "$SOURCE_ROOT/AmberTools/src/antechamber" ]; then
        echo "Could not locate the AmberTools CMake source root: $SOURCE_ROOT" >&2
        exit 1
    fi
    printf 'AmberTools source root: %s\n' "$SOURCE_ROOT"
}

build_ambertools() {
    jobs=$1
    shift
    cmake -S "$SOURCE_ROOT" -B "$BUILD_DIR" -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_SKIP_RPATH=TRUE \
        -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
        -DCOMPILER=MANUAL \
        -DMPI=FALSE -DCUDA=FALSE -DOPENMP=FALSE -DBUILD_GUI=FALSE \
        -DINSTALL_TESTS=FALSE -DDOWNLOAD_MINICONDA=FALSE -DSTATIC=TRUE \
        -DCHECK_UPDATES=FALSE -DBUILD_PYTHON=FALSE -DTRUST_SYSTEM_LIBS=FALSE \
        "$@"
    if ! grep -Eq '^STATIC:BOOL=(TRUE|ON|1)$' "$BUILD_DIR/CMakeCache.txt"; then
        echo 'ERROR: Amber STATIC was not enabled' >&2
        exit 1
    fi
    set -- antechamber sqm am1bcc atomtype bondtype parmchk2
    cmake --build "$BUILD_DIR" --target help > "$WORK_ROOT/cmake-targets.txt"
    for target in "$@"; do
        if ! grep -Eq "(^|[[:space:]])$target(:|[[:space:]]|$)" "$WORK_ROOT/cmake-targets.txt"; then
            echo "Missing CMake target: $target" >&2
            exit 1
        fi
    done
    cmake --build "$BUILD_DIR" --verbose --parallel "$jobs" --target "$@"
}
