#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
case "$1" in
    first-build.sh|rebuild.sh) ;;
    *) exit 2 ;;
esac
mkdir -p output
docker build -t lede-local:bookworm .
docker run --rm --name lede-x86-clean-build \
    --cpus="${BUILD_CPUS:-4}" --memory="${BUILD_MEMORY:-10g}" \
    -v lede-x86-clean-work:/work \
    -v "$PWD:/inputs:ro" -v "$PWD/output:/out" \
    -e JOBS="${JOBS:-4}" -e CHECK_ONLY="${CHECK_ONLY:-0}" \
    lede-local:bookworm bash -ec '
        cp /inputs/{first-build.sh,rebuild.sh,clean.diffconfig,router.conf,customize.py,verify-image.py} .
        if [[ -f /inputs/feeds.lock && ! -f feeds.lock ]]; then
            cp /inputs/feeds.lock .
        elif [[ -f /out/feeds.lock && ! -f feeds.lock ]]; then
            cp /out/feeds.lock .
        fi
        bash "$1" --inside
    ' bash "$1"
