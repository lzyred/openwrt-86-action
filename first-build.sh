#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
LEDE_COMMIT=3ff819fe244345af306eb0bd14cc4531b1e48ee8
if [[ ${1:-} != --inside ]] && { [[ $(uname) == Darwin ]] || [[ ${USE_DOCKER:-0} == 1 ]]; }; then
    exec bash scripts/docker-build.sh "$(basename "$0")"
fi
tag=x86-64-2026.12.20-4.1
if [[ ! -d lede/.git ]]; then
    git clone --depth 1 --branch "$tag" https://github.com/coolsnowwolf/lede.git lede
fi
cd lede
[[ $(git rev-parse HEAD) == "$LEDE_COMMIT" ]] || { echo "Unexpected LEDE commit" >&2; exit 1; }
if [[ ! -f ../feeds.lock ]]; then
    ./scripts/feeds update -a
    tmp=$(mktemp ../feeds.lock.XXXXXX)
    trap 'rm -f "$tmp"' EXIT
    awk '$1=="src-git" {print $2}' feeds.conf.default | while read -r feed; do
        revision=$(git -C "feeds/$feed" rev-parse HEAD)
        test -d "feeds/$feed/.git"
        echo "$feed $revision"
    done > "$tmp"
    test -s "$tmp"
    mv "$tmp" ../feeds.lock
elif [[ ! -d feeds/luci/.git ]]; then
    awk 'NR==FNR {rev[$1]=$2; next}
        $1=="src-git" && $2 in rev {sub(/;.*/, "", $3); $3=$3 "^" rev[$2]}
        {print}' ../feeds.lock feeds.conf.default > feeds.conf
    ./scripts/feeds update -a
fi
if [[ -d /out && -f /inputs/scripts/docker-build.sh ]]; then
    cp ../feeds.lock /out/
fi
cd ..
exec bash rebuild.sh --inside
