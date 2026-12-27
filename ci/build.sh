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
mkdir ci-out
if [[ $(uname) == Linux ]]; then
    builder=$(docker run --rm "$image" id -u)
    if [[ $builder != "$(id -u)" ]]; then
        sudo chown "$builder" ci-out
    fi
fi
docker run --rm --name lede-fresh \
    -v "$PWD:/inputs:ro" -v "$PWD/ci-out:/out" \
    -e JOBS="${JOBS:-4}" -e CHECK_ONLY="${CHECK_ONLY:-0}" \
    -e CCACHE_DISABLE=1 -e GIT_TERMINAL_PROMPT=0 \
    "$image" bash -ec '
        cp /inputs/{first-build.sh,rebuild.sh,clean.diffconfig,router.conf,customize.py,verify-image.py} .
        cp /inputs/plan/feeds.lock .
        test ! -e lede
        bash first-build.sh --inside
    '
