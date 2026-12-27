#!/usr/bin/env bash
# 把官方 ImageBuilder 加上 107M 機型，kernel 沿用原版 107M release 的（不重編）。
#
# 用法: scripts/prepare-ib.sh <ImageBuilder 目錄> <原版 107m sysupgrade.bin> <vermagic> <overlay 輸出目錄>
#
#   1. 用同一支 patch-107m.sh 改 IB 內的 DTS / filogic.mk / board 腳本
#   2. 改過的 board 腳本另存到 overlay 目錄（make image 的 FILES=），蓋過官方 base-files 套件的版本
#   3. .targetinfo 加入 107m profile（IB 用它認 PROFILE=）
#   4. 從原版 sysupgrade.bin 取出 kernel FIT，放到 IB 預期的 <device>-kernel.bin
set -euo pipefail
die() { echo "::error::$*" >&2; exit 1; }
[ $# -eq 4 ] || die "用法: $0 <IB 目錄> <原版 sysupgrade.bin> <vermagic> <overlay 目錄>"
HERE=$(cd "$(dirname "$0")" && pwd)
IB=$(realpath "$1"); BASE=$(realpath "$2"); VERMAGIC=$3
mkdir -p "$4"; OVL=$(realpath "$4")
DEV=ruijie_rg-x60-pro-107m

echo "== vermagic =="
[[ "$VERMAGIC" =~ ^[0-9a-f]{32}$ ]] || die "vermagic 格式不對: $VERMAGIC"
ls "$IB"/packages/kernel-*"$VERMAGIC"*.apk 2>/dev/null \
  || die "IB 的 kernel 套件和原版 image 的 vermagic ($VERMAGIC) 不同，kmod 會載入失敗"

echo "== 套用 107M 修改 =="
bash "$HERE/patch-107m.sh" "$IB"

echo "== board 腳本 overlay =="
BF="$IB/target/linux/mediatek/filogic/base-files"
N=0
while IFS= read -r f; do
  rel=${f#"$BF"/}
  mkdir -p "$OVL/$(dirname "$rel")"
  cp -p "$f" "$OVL/$rel"
  echo "overlay: /$rel"; N=$((N + 1))
done < <(grep -rlF 'ruijie,rg-x60-pro-107m' "$BF")
[ "$N" -ge 1 ] || die "沒有任何 board 腳本含 107m"

echo "== .targetinfo profile =="
TI="$IB/.targetinfo"
if ! grep -qx "Target-Profile: DEVICE_$DEV" "$TI"; then
  awk -v dev="$DEV" '
    { print }
    /^Target-Profile: DEVICE_ruijie_rg-x60-pro$/ { grab = 1 }
    grab { buf = buf $0 "\n" }
    grab && /^@@$/ {
      gsub(/DEVICE_ruijie_rg-x60-pro\n/, "DEVICE_" dev "\n", buf)
      gsub(/Ruijie RG-X60 Pro\n/, "Ruijie RG-X60 Pro 107M\n", buf)
      gsub(/ruijie,rg-x60-pro\n/, "ruijie,rg-x60-pro-107m\n", buf)
      printf "\n%s", buf; grab = 0; buf = ""
    }' "$TI" > "$TI.new"
  mv "$TI.new" "$TI"
fi
rm -f "$IB/.profiles.mk"
[ "$(grep -cx "Target-Profile: DEVICE_$DEV" "$TI")" = 1 ] || die ".targetinfo 加入 profile 失敗"
[ "$(grep -cx 'Target-Profile-SupportedDevices: ruijie,rg-x60-pro-107m' "$TI")" = 1 ] || die ".targetinfo SupportedDevices 不對"
grep -A5 "^Target-Profile: DEVICE_$DEV$" "$TI"

echo "== kernel =="
KDIR=$(echo "$IB"/build_dir/target-*/linux-mediatek_filogic)
[ -d "$KDIR" ] || die "IB 內找不到 KDIR（上游結構變了？）"
[ -f "$KDIR/ruijie_rg-x60-pro-kernel.bin" ] || die "IB 沒有官方機型的 -kernel.bin，命名規則可能變了"
KPATH=$(tar -tf "$BASE" | grep -E '/kernel$' || true)
[ "$(echo "$KPATH" | grep -c .)" = 1 ] || die "原版 image 內的 kernel 數量不是 1: $KPATH"
tar -xOf "$BASE" "$KPATH" > "$KDIR/$DEV-kernel.bin"
[ -s "$KDIR/$DEV-kernel.bin" ] || die "取出的 kernel 是空的"
sha256sum "$KDIR/$DEV-kernel.bin"
echo "prepare-ib: 完成"
