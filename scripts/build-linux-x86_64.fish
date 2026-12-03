#!/usr/bin/env fish
# Compatibility entry point; new builds select the native architecture.
set -l script_dir (path resolve (path dirname (status filename)))
exec "$script_dir/build-linux.sh"
