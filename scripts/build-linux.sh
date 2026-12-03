#!/bin/sh
# Native Linux host entry point; also used by GitHub Actions.
set -eu
PROJECT_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
case $(uname -m) in
    x86_64) ARCH=x86_64; DOCKER_PLATFORM=linux/amd64 ;;
    aarch64|arm64) ARCH=aarch64; DOCKER_PLATFORM=linux/arm64 ;;
    *) echo 'Unsupported Linux build architecture' >&2; exit 1 ;;
esac
[ "$(uname -s)" = Linux ] || { echo 'Run on a native Linux host' >&2; exit 1; }
IMAGE=${MANYLINUX_IMAGE:-quay.io/pypa/manylinux_2_28_$ARCH:latest}
command -v docker >/dev/null || { echo 'Docker is required' >&2; exit 1; }
mkdir -p "$PROJECT_ROOT/wheelhouse" "$PROJECT_ROOT/.cache/ambertools"
# Pull explicitly and record the resolved image; run that exact image ID.
docker pull --platform "$DOCKER_PLATFORM" "$IMAGE"
IMAGE_ID=$(docker image inspect --format '{{.Id}}' "$IMAGE")
IMAGE_DIGEST=$(docker image inspect --format '{{json .RepoDigests}}' "$IMAGE")
printf 'Build image: %s %s %s\n' "$IMAGE" "$IMAGE_ID" "$IMAGE_DIGEST"
exec docker run --rm --platform "$DOCKER_PLATFORM" \
    --volume "$PROJECT_ROOT:/project" \
    --volume "$PROJECT_ROOT/wheelhouse:/wheelhouse" \
    --volume "$PROJECT_ROOT/.cache/ambertools:/cache" \
    --workdir /project \
    --env AMBERTOOLS_SOURCE_URL --env AMBERTOOLS_SOURCE_SHA256 \
    --env CMAKE_BUILD_PARALLEL_LEVEL \
    --env GITHUB_SHA --env GITHUB_RUN_ID --env GITHUB_RUN_ATTEMPT \
    --env "AMBERTOOLS_BUILD_IMAGE=$IMAGE $IMAGE_ID $IMAGE_DIGEST" \
    "$IMAGE_ID" sh /project/scripts/inside-manylinux.sh
