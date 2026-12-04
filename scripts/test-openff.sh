#!/bin/sh
# Run in the isolated Pixi openff environment on the native host.
set -eu
PROJECT_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$PROJECT_ROOT"
case "$(uname -s)/$(uname -m)" in
    Linux/x86_64) PLATFORM=manylinux_2_28_x86_64 ;;
    Linux/aarch64|Linux/arm64) PLATFORM=manylinux_2_28_aarch64 ;;
    Darwin/arm64)
        DEPLOYMENT_TARGET=${MACOSX_DEPLOYMENT_TARGET:-15.0}
        PLATFORM=macosx_${DEPLOYMENT_TARGET%.0}_0_arm64 ;;
    *) echo 'Unsupported native platform' >&2; exit 1 ;;
esac
unset PYTHONPATH AMBERHOME LD_LIBRARY_PATH LD_PRELOAD
unset DYLD_LIBRARY_PATH DYLD_FALLBACK_LIBRARY_PATH DYLD_INSERT_LIBRARIES
VERSION=$(python -I -c 'import tomllib; print(tomllib.load(open("pyproject.toml", "rb"))["project"]["version"])')
WHEEL=wheelhouse/omsf_ambertools-$VERSION-py3-none-$PLATFORM.whl
[ -f "$WHEEL" ] || { echo "Missing wheel: $WHEEL (run pixi run --locked build first)" >&2; exit 1; }
# A local Pixi environment can be reused after rebuilding the same version.
python -I -m pip install --disable-pip-version-check --no-index --no-deps --force-reinstall "$WHEEL"
exec python -I -u tests/integration/openff_smoke.py
