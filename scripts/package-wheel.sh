#!/bin/sh
# Shared packaging path. Always build into a fresh temporary output directory.
set -eu
[ "$#" -eq 1 ] || { echo "usage: $0 WHEELHOUSE" >&2; exit 2; }
PROJECT_ROOT=${PROJECT_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)}
PYTHON=${PYTHON:-python3}
export PROJECT_ROOT PYTHON
: "${AMBERTOOLS_WHEEL_PLATFORM:?set the audited platform tag}"
mkdir -p "$1"
WHEELHOUSE=$(CDPATH= cd -- "$1" && pwd)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
cd "$PROJECT_ROOT"
rm -rf build dist src/ambertools.egg-info src/omsf_ambertools.egg-info
"$PYTHON" scripts/audit_payload.py src/ambertools/_amberhome
"$PYTHON" -m build --wheel --no-isolation --outdir "$OUT"
set -- "$OUT"/*.whl
[ "$#" -eq 1 ] && [ -f "$1" ] || { echo 'Expected exactly one new wheel' >&2; exit 1; }
WHEEL=$1
"$PYTHON" scripts/check_wheel.py "$WHEEL" "$AMBERTOOLS_WHEEL_PLATFORM"
case "$AMBERTOOLS_WHEEL_PLATFORM" in
    manylinux_*)
        "$PYTHON" -m auditwheel show "$WHEEL" > "$OUT/auditwheel.txt"
        cat "$OUT/auditwheel.txt"
        # auditwheel show is informational; enforce its reported tag explicitly.
        ARCH=${AMBERTOOLS_WHEEL_PLATFORM#manylinux_2_28_}
        grep -Eq "consistent with the following platform tag: \"manylinux_2_([0-9]|1[0-9]|2[0-8])_$ARCH\"" "$OUT/auditwheel.txt" ;;
esac
sh scripts/test-installed-wheel.sh "$WHEEL"
cp "$WHEEL" "$WHEELHOUSE/"
printf 'Built wheel: %s/%s\n' "$WHEELHOUSE" "$(basename "$WHEEL")"
