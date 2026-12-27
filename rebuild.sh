#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
LEDE_COMMIT=3ff819fe244345af306eb0bd14cc4531b1e48ee8
if [[ ${1:-} != --inside ]] && { [[ $(uname) == Darwin ]] || [[ ${USE_DOCKER:-0} == 1 ]]; }; then
    exec bash docker-build.sh "$(basename "$0")"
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
python3 ../customize.py
cp ../clean.diffconfig .config
make defconfig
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
if [[ ${1:-} == --inside && -d /out && -f /inputs/docker-build.sh ]]; then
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
source_dir=$PWD
cd bin/targets/x86/64
shopt -s nullglob
manifests=(*-x86-64-generic.manifest)
[[ ${#manifests[@]} == 1 ]] || { echo "Expected one generic manifest" >&2; exit 1; }
manifest=${manifests[0]}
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
    python3 "$source_dir/../verify-image.py" "$image" "$kernel" "$rootfs" | tee -a "$stage/partitions.txt"
    grep -F " *$image" sha256sums | sha256sum -c -
done
for disk in "${disks[@]}"; do
    grep -F " *$disk" sha256sums | sha256sum -c -
    qemu-img check -f vmdk "$disk"
    python3 "$source_dir/../verify-image.py" "$disk" "$kernel" "$rootfs" | tee -a "$stage/partitions.txt"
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
echo "Verified release: $release"
