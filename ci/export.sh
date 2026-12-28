#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob
dirs=(ci-out/*-*)
[[ ${#dirs[@]} == 1 && -d ${dirs[0]} ]] || { echo "Expected one verified build directory" >&2; exit 1; }
[[ -r ${dirs[0]} && -x ${dirs[0]} ]] || { echo "Cannot read ${dirs[0]} as $(id -u)" >&2; exit 1; }
(cd "${dirs[0]}" && sha256sum -c sha256sums)
mkdir release
cp "${dirs[0]}"/* release/
cp "${dirs[0]}/.config" release/config.full
cmp plan/feeds.lock release/feeds.lock
cat plan/notes.md > release-notes.md
echo "缓存策略：${BUILD_CACHE:-off}" >> release-notes.md
echo "LEDE x86-64-2026.12.20-4.1 · 构建仓库 $GITHUB_SHA" >> release-notes.md
echo 'VMware：传统 BIOS 选 combined.vmdk，UEFI 选 combined-efi.vmdk。将现有磁盘挂载到 x86-64 虚拟机，首次启动请隔离网络。' >> release-notes.md
echo '### 与上次成功版本的软件包差异' >> release-notes.md
echo '```diff' >> release-notes.md
diff -U0 plan/*.manifest release/*.manifest > package.diff || [[ $? == 1 ]]
if [[ -s package.diff ]]; then
    head -150 package.diff >> release-notes.md
    echo '完整差异见附件 packages.diff。' >> release-notes.md
else
    echo '软件包名称及版本相同' >> release-notes.md
fi
echo '```' >> release-notes.md
mv package.diff release/packages.diff
cd release
printf 'repository %s\n' "$GITHUB_SHA" > build.txt
grep '^LEDE_COMMIT=' ../first-build.sh >> build.txt
echo "BUILD_CACHE=${BUILD_CACHE:-off}" >> build.txt
rm sha256sums
sha256sum * > sha256sums
sha256sum -c sha256sums
