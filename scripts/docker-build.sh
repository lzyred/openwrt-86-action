#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "$1" in
    first-build.sh|rebuild.sh) ;;
    *) exit 2 ;;
esac
profile=${BUILD_PROFILE:-default}
[[ $profile =~ ^[a-z0-9][a-z0-9_-]{0,39}$ ]] || { echo "Invalid BUILD_PROFILE" >&2; exit 2; }
volume=lede-x86-clean-work
if [[ $profile != default ]]; then
    volume="lede-x86-profile-$profile"
fi
case ${BUILD_CACHE:-off} in
    off|ccache) ;;
    *) echo "Local Docker volumes already keep downloads. Use off or ccache." >&2; exit 2 ;;
esac
echo "Local workspace: $volume"
mkdir -p output
docker build -t lede-local:bookworm .
docker run --rm --name lede-x86-clean-build \
    --cpus="${BUILD_CPUS:-4}" --memory="${BUILD_MEMORY:-10g}" \
    -v "$volume:/work" \
    -v "$PWD:/inputs:ro" -v "$PWD/output:/out" \
    -e BUILD_CACHE="${BUILD_CACHE:-off}" -e LOCAL_BUILD=1 -e JOBS="${JOBS:-4}" -e CHECK_ONLY="${CHECK_ONLY:-0}" \
    lede-local:bookworm bash -ec '
        cp /inputs/{first-build.sh,rebuild.sh,clean.diffconfig,router.conf} .
        mkdir -p scripts
        cp /inputs/scripts/{customize.py,verify-image.py} scripts/
        if [[ -f /inputs/feeds.lock && -f feeds.lock ]] && ! cmp -s /inputs/feeds.lock feeds.lock; then
            echo "Different feeds.lock in this workspace. Select a fresh BUILD_PROFILE and run first-build.sh." >&2
            exit 1
        elif [[ -f /inputs/feeds.lock && ! -f feeds.lock ]]; then
            cp /inputs/feeds.lock .
        elif [[ -f /out/feeds.lock && ! -f feeds.lock && "$2" == default ]]; then
            cp /out/feeds.lock .
        fi
        bash "$1" --inside
    ' bash "$1" "$profile"
