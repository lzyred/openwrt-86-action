#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Remove only preinstalled SDKs on a disposable GitHub-hosted runner.
if [[ ${RUNNER_ENVIRONMENT:-} == github-hosted ]]; then
    sudo rm -rf /usr/share/dotnet /usr/local/lib/android /opt/ghc /usr/local/share/boost /opt/hostedtoolcache/CodeQL
fi
if [[ -z ${LOCAL_FRESH_IMAGE:-} || ${GITHUB_ACTIONS:-} == true ]]; then
    docker build --pull --no-cache -t lede-fresh:bookworm .
    image=lede-fresh:bookworm
else
    image=$LOCAL_FRESH_IMAGE
fi
free=$(docker run --rm "$image" df -Pk /work | awk 'NR==2 {print $4}')
echo "Docker storage: $((free / 1048576)) GiB free"
(( free >= 32 * 1048576 )) || { echo 'Need 32 GiB of free Docker storage' >&2; exit 1; }
cache_args=(-e CCACHE_DISABLE=1)
case ${BUILD_CACHE:-off} in
    off) ;;
    downloads|ccache)
        mkdir -p .build-cache/dl
        if [[ $BUILD_CACHE == ccache ]]; then
            mkdir -p .build-cache/ccache
            cache_args=(-v "$PWD/.build-cache:/cache")
        else
            cache_args+=(-v "$PWD/.build-cache:/cache")
        fi
        ;;
    *) echo "Unknown cache mode" >&2; exit 2 ;;
esac
mkdir ci-out
if [[ $(uname) == Linux ]]; then
    builder=$(docker run --rm "$image" id -u)
    if [[ $builder != "$(id -u)" ]]; then
        sudo chown "$builder" ci-out
        if [[ ${BUILD_CACHE:-off} != off ]]; then
            sudo chown -Rh "$builder" .build-cache
            # The cache action archives as the host runner after the container exits.
            trap 'sudo chown -Rh "$(id -u)" .build-cache' EXIT
        fi
    fi
fi
echo "Requested cache: ${BUILD_CACHE:-off}"
docker run --rm --name lede-fresh \
    -v "$PWD:/inputs:ro" -v "$PWD/ci-out:/out" \
    -e JOBS="${JOBS:-4}" -e CHECK_ONLY="${CHECK_ONLY:-0}" \
    "${cache_args[@]}" -e BUILD_CACHE="${BUILD_CACHE:-off}" -e GITHUB_ACTIONS_CACHE=1 -e GIT_TERMINAL_PROMPT=0 \
    "$image" bash -ec '
        cp /inputs/{first-build.sh,rebuild.sh,clean.diffconfig,router.conf} .
        mkdir -p scripts
        cp /inputs/scripts/{customize.py,verify-image.py} scripts/
        cp /inputs/plan/feeds.lock .
        test ! -e lede
        bash first-build.sh --inside
    '
