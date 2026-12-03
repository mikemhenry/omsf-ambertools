#!/bin/sh
set -eu

if [ "$#" -ne 1 ]; then
    echo "usage: $0 WHEEL" >&2
    exit 2
fi

WHEEL=$1
PROJECT_ROOT=${PROJECT_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)}
PYTHON=${PYTHON:-python3}
TEST_ROOT=$(mktemp -d '/tmp/ambertools wheel test.XXXXXX')
trap 'rm -rf "$TEST_ROOT"' EXIT HUP INT TERM
VENV=$TEST_ROOT/venv
WORK=$TEST_ROOT/work
mkdir -p "$WORK"

"$PYTHON" -m venv "$VENV"
"$VENV/bin/python" -m pip install --disable-pip-version-check --no-deps "$WHEEL" >/dev/null

# The launcher must ignore an unrelated or broken parent AMBERHOME.
export AMBERHOME=/definitely/not/the/wheel
unset LD_LIBRARY_PATH DYLD_LIBRARY_PATH DYLD_FALLBACK_LIBRARY_PATH
cd "$WORK"

"$VENV/bin/antechamber" -h >/dev/null 2>&1 || {
    status=$?
    # Some Amber command help modes return 1; a crash or command-not-found is not accepted.
    if [ "$status" -gt 1 ]; then
        exit "$status"
    fi
}
"$VENV/bin/parmchk2" -h >/dev/null 2>&1 || {
    status=$?
    if [ "$status" -gt 1 ]; then
        exit "$status"
    fi
}

cp "$PROJECT_ROOT/tests/data/methane.mol2" .
"$VENV/bin/antechamber" \
    -i methane.mol2 -fi mol2 \
    -o methane-bcc.mol2 -fo mol2 \
    -c bcc -at gaff2 -s 2

test -s methane-bcc.mol2
"$VENV/bin/parmchk2" -i methane-bcc.mol2 -f mol2 -s gaff2 -o frcmod.methane
test -s frcmod.methane

"$VENV/bin/python" - <<'PY'
from ambertools._launcher import amberhome
home = amberhome()
assert home.is_dir(), home
assert (home / "dat" / "antechamber").is_dir()
assert (home / "dat" / "leap" / "parm" / "gaff2.dat").is_file()
print(home)
PY
