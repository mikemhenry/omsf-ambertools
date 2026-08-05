#!/usr/bin/env fish
# Host-side entry point. Requires Docker and runs the build in manylinux_2_28.
set -l script_dir (path resolve (path dirname (status filename)))
set -l project_root (path dirname $script_dir)
set -l image $MANYLINUX_IMAGE
if test -z "$image"
    set image quay.io/pypa/manylinux_2_28_x86_64:latest
end

if not command -q docker
    echo "docker is required" >&2
    exit 1
end

mkdir -p "$project_root/wheelhouse" "$project_root/.cache/ambertools"

docker run --rm --platform linux/amd64 \
    --volume "$project_root:/project" \
    --volume "$project_root/wheelhouse:/wheelhouse" \
    --volume "$project_root/.cache/ambertools:/cache" \
    --workdir /project \
    --env AMBERTOOLS_SOURCE_URL \
    --env AMBERTOOLS_SOURCE_SHA256 \
    --env AMBERTOOLS_PACKAGE_VERSION \
    $image \
    sh /project/scripts/inside-manylinux.sh
