#!/usr/bin/env bash
set -euo pipefail
mkdir -p plan
# Always read both files from the same successful release.
tag=$(gh api "repos/$GITHUB_REPOSITORY/releases?per_page=100" \
    --jq '[.[] | select(.draft == false and .prerelease == false and (.tag_name | startswith("lede-x86-")))] | first | .tag_name // empty')
if [[ -n "$tag" ]]; then
    gh release download "$tag" -p feeds.lock -p '*.manifest' -D plan
    mv plan/feeds.lock plan/previous.lock
    echo "Previous release: $tag"
else
    cp ci/baseline.manifest plan/previous.manifest
fi
