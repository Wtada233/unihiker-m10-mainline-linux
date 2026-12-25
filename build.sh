#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
IMAGE="${IMAGE:-unihiker-mainline-kbuild:bookworm}"

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    docker build -t "$IMAGE" "$ROOT"
fi

"$ROOT/scripts/fetch-sources.sh"
mkdir -p "$ROOT/out"

docker run --rm \
    --user "$(id -u):$(id -g)" \
    -e HOME=/tmp \
    -v "$ROOT:/work" \
    -w /work \
    -e JOBS="${JOBS:-}" \
    "$IMAGE" bash /work/scripts/build-in-container.sh
