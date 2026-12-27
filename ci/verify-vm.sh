#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
folder=$(cd "${1:-release}" && pwd)
docker build --pull --no-cache -t lede-vm-check:bookworm -f ci/Dockerfile.vm .
docker run --rm --network none --cap-drop ALL --security-opt no-new-privileges \
    -v "$folder:/disks:ro" -v "$PWD/ci/boot-vmdk.py:/check.py:ro" \
    lede-vm-check:bookworm python3 /check.py /disks
