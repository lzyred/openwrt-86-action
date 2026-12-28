#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
LEDE_COMMIT=3ff819fe244345af306eb0bd14cc4531b1e48ee8
if [[ ${1:-} != --inside ]] && { [[ $(uname) == Darwin ]] || [[ ${USE_DOCKER:-0} == 1 ]]; }; then
    exec bash scripts/docker-build.sh "$(basename "$0")"
fi
cd lede
[[ $(git rev-parse HEAD) == "$LEDE_COMMIT" ]] || exit 1
while read -r feed revision; do
    if [[ ! -d feeds/$feed/.git ]] || [[ $(git -C "feeds/$feed" rev-parse HEAD) != "$revision" ]]; then
        echo "Feed mismatch: $feed $revision" >&2
        exit 1
    fi
done < ../feeds.lock
if [[ ! -f .installed-feeds ]] || ! cmp -s ../feeds.lock .installed-feeds; then
    ./scripts/feeds install -a
    cp ../feeds.lock .installed-feeds
fi
case ${BUILD_CACHE:-off} in
    off|downloads|ccache) ;;
    *) echo "BUILD_CACHE must be off, downloads or ccache" >&2; exit 2 ;;
esac
if [[ ${BUILD_CACHE:-off} != off && ${GITHUB_ACTIONS_CACHE:-0} == 1 ]]; then
    test -w /cache/dl || { echo "Download cache is not writable" >&2; exit 1; }
    if [[ -d dl && ! -L dl ]]; then rmdir dl; fi
    if [[ ! -L dl ]]; then ln -s /cache/dl dl; fi
    [[ $(readlink dl) == /cache/dl ]] || { echo "Unexpected download cache link" >&2; exit 1; }
fi
python3 ../scripts/customize.py
cp ../clean.diffconfig .config
if [[ ${BUILD_CACHE:-off} == ccache ]]; then
    printf '\nCONFIG_DEVEL=y\nCONFIG_CCACHE=y\n' >> .config
    export CCACHE_MAXSIZE=2G
    if [[ ${GITHUB_ACTIONS_CACHE:-0} == 1 ]]; then
        test -w /cache/ccache || { echo "Compiler cache is not writable" >&2; exit 1; }
        echo 'CONFIG_CCACHE_DIR="/cache/ccache"' >> .config
    fi
fi
make defconfig
if [[ ${BUILD_CACHE:-off} == ccache ]]; then
    grep -Fxq 'CONFIG_CCACHE=y' .config || { echo "ccache was not selected" >&2; exit 1; }
fi
while read -r setting; do
    case "$setting" in
        CONFIG_*=*) grep -Fxq "$setting" .config || { echo "Missing: $setting" >&2; exit 1; } ;;
        '# CONFIG_'*) key=${setting#\# }
            if grep -q "^${key%% *}=" .config; then
                echo "Unexpected package: $key" >&2
                exit 1
            fi ;;
    esac
done < ../clean.diffconfig
sh -n files/etc/uci-defaults/zzzz-local-router
if [[ -f files/bin/config_generate ]]; then
    sh -n files/bin/config_generate
fi
export_dir=../output
if [[ ${1:-} == --inside && -d /out && -f /inputs/scripts/docker-build.sh ]]; then
    export_dir=/out
fi
mkdir -p "$export_dir"
export_dir=$(cd "$export_dir" && pwd)
if [[ ${CHECK_ONLY:-0} == 1 ]]; then
    mkdir -p "$export_dir/preflight"
    cp ../feeds.lock .config ../router.conf ../clean.diffconfig "$export_dir/preflight/"
    echo "Configuration verified"
    exit 0
fi
make -j"${JOBS:-2}" download
make -j"${JOBS:-2}" V=s
if [[ ${BUILD_CACHE:-off} == ccache ]]; then
    CCACHE_DIR=$PWD/.ccache
    if [[ ${GITHUB_ACTIONS_CACHE:-0} == 1 ]]; then CCACHE_DIR=/cache/ccache; fi
    CCACHE_DIR="$CCACHE_DIR" ccache -s || echo "Cache statistics unavailable" >&2
fi
source_dir=$PWD
cd bin/targets/x86/64
shopt -s nullglob
manifests=(*-x86-64-generic.manifest)
[[ ${#manifests[@]} == 1 ]] || { echo "Expected one generic manifest" >&2; exit 1; }
manifest=${manifests[0]}
if grep -Fxq 'CONFIG_PACKAGE_luci-app-autoreboot=y' "$source_dir/.config"; then
    grep -q '^luci-app-autoreboot ' "$manifest" || exit 1
    grep -q '^luci-i18n-autoreboot-zh-cn ' "$manifest" || exit 1
fi
for package in luci-app-homeproxy sing-box luci-app-vlmcsd luci-app-ddns ddns-scripts_aliyun; do
    grep -E "^$package " "$manifest" || exit 1
done
disks=("${manifest%.manifest}-squashfs-combined.vmdk" "${manifest%.manifest}-squashfs-combined-efi.vmdk")
images=("${manifest%.manifest}-squashfs-combined.img.gz" "${manifest%.manifest}-squashfs-combined-efi.img.gz")
for image in "${images[@]}" "${disks[@]}"; do
    [[ -s "$image" ]] || { echo "Missing $image" >&2; exit 1; }
done
grep -q '^luci-theme-argon ' "$manifest" || exit 1
if grep -q '^luci-theme-bootstrap ' "$manifest"; then exit 1; fi
kernel=$(sed -n 's/^CONFIG_TARGET_KERNEL_PARTSIZE=//p' "$source_dir/.config")
rootfs=$(sed -n 's/^CONFIG_TARGET_ROOTFS_PARTSIZE=//p' "$source_dir/.config")
stage=$(mktemp -d "$export_dir/.pending.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
for image in "${images[@]}"; do
    python3 "$source_dir/../scripts/verify-image.py" "$image" "$kernel" "$rootfs" | tee -a "$stage/partitions.txt"
    grep -F " *$image" sha256sums | sha256sum -c -
done
for disk in "${disks[@]}"; do
    grep -F " *$disk" sha256sums | sha256sum -c -
    qemu-img check -f vmdk "$disk"
    python3 "$source_dir/../scripts/verify-image.py" "$disk" "$kernel" "$rootfs" | tee -a "$stage/partitions.txt"
done
cp "${images[@]}" "${disks[@]}" "$manifest" "$source_dir"/{.config,../feeds.lock,../clean.diffconfig,../router.conf} "$stage/"
cd "$stage"
sha256sum .config * > sha256sums
sha256sum -c sha256sums
release="$export_dir/$(date -u +%Y%m%dT%H%M%SZ)-$(git -C "$source_dir" rev-parse --short HEAD)"
cd "$export_dir"
test ! -e "$release"
# The Actions runner exports files under a different uid from the builder.
chmod 755 "$stage"
chmod 644 "$stage"/.config "$stage"/*
mv "$stage" "$release"
trap - EXIT
# Only local builds maintain the shortcut. CI exports a single version directory.
if [[ $export_dir != /out || ${LOCAL_BUILD:-0} == 1 ]]; then
    if [[ -e latest && ! -L latest ]]; then
        echo "Preserving existing non-symlink at $export_dir/latest" >&2
        exit 1
    fi
    ln -s "${release##*/}" .latest."$$"
    mv -Tf .latest."$$" latest
fi
echo "Verified release: $release"
